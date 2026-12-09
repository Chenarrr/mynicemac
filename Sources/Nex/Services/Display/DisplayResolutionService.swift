import AppKit
import Combine
import CoreGraphics

/// Reads and changes the resolution a display is running at.
///
/// Everything here is public CoreGraphics: the mode list comes from
/// `CGDisplayCopyAllDisplayModes` (asking for the low-resolution duplicates so
/// the scaled sizes appear) and the switch goes through a display
/// configuration transaction, which is what System Settings itself does.
@MainActor
final class DisplayResolutionService: ObservableObject {
    static let shared = DisplayResolutionService()

    /// Selectable resolutions per display, newest scan.
    @Published private(set) var resolutions: [CGDirectDisplayID: [DisplayResolution]] = [:]
    @Published private(set) var current: [CGDirectDisplayID: DisplayResolution] = [:]
    /// The rates each display can run its current size at, highest first.
    @Published private(set) var refreshRates: [CGDirectDisplayID: [Double]] = [:]
    /// The two heights a notched panel offers at its current width.
    @Published private(set) var notchModes: [CGDirectDisplayID: DisplayNotchModes] = [:]
    /// Every size each display offers, one per point size, HiDPI or not and
    /// none thinned out: the long list a menu can scroll through.
    @Published private(set) var everySize: [CGDirectDisplayID: [DisplayResolution]] = [:]
    /// The size macOS picks for each display.
    @Published private(set) var defaultSizes: [CGDirectDisplayID: DisplayResolution] = [:]
    /// Each panel's own pixel size.
    @Published private(set) var nativeSizes: [CGDirectDisplayID: CGSize] = [:]
    /// The displays whose own HiDPI sizes reach a size worth working at.
    @Published private(set) var roomyHiDPI: Set<CGDirectDisplayID> = []

    private init() {}

    /// Whether to hide the sizes that would run at 1x and look soft.
    var hiDPIOnly: Bool {
        get { UserDefaults.standard.object(forKey: DefaultsKey.displayHiDPIOnly) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: DefaultsKey.displayHiDPIOnly)
            refresh()
        }
    }

    /// Whether the list reaches past the sizes macOS offers, to every mode
    /// the display reports — including the ones it marks unusable for the
    /// desktop, which on some monitors is where the sharp sizes hide.
    var showsEveryMode: Bool {
        get { UserDefaults.standard.bool(forKey: DefaultsKey.displayShowsEveryMode) }
        set {
            UserDefaults.standard.set(newValue, forKey: DefaultsKey.displayShowsEveryMode)
            refresh()
        }
    }

    func refresh() {
        var found: [CGDirectDisplayID: [DisplayResolution]] = [:]
        var active: [CGDirectDisplayID: DisplayResolution] = [:]
        var rates: [CGDirectDisplayID: [Double]] = [:]
        var notches: [CGDirectDisplayID: DisplayNotchModes] = [:]
        var natives: [CGDirectDisplayID: CGSize] = [:]
        var every: [CGDirectDisplayID: [DisplayResolution]] = [:]
        var defaults: [CGDirectDisplayID: DisplayResolution] = [:]
        var roomy: Set<CGDirectDisplayID> = []
        for id in Self.onlineDisplays() {
            let all = Self.modes(for: id)
            if DisplayModesSupport.hasRoomyHiDPI(all.map(\.resolution)) { roomy.insert(id) }
            if let native = all.map(\.resolution).first(where: \.isNative)
                ?? all.map(\.resolution).max(by: { $0.pixelWidth < $1.pixelWidth }) {
                natives[id] = CGSize(width: native.pixelWidth, height: native.pixelHeight)
            }
            let live = CGDisplayCopyDisplayMode(id).map {
                Self.resolution(from: $0, builtIn: CGDisplayIsBuiltin(id) != 0)
            }
            if let live {
                rates[id] = DisplayModesSupport.refreshRates(all.map(\.resolution), at: live)
                if CGDisplayIsBuiltin(id) != 0 {
                    notches[id] = DisplayModesSupport.notchModes(all.map(\.resolution), at: live)
                }
            }
            defaults[id] = all.map(\.resolution).filter(\.isDefault).max { $0.pixelWidth < $1.pixelWidth }
            every[id] = DisplayModesSupport.selectable(all.map(\.resolution), hiDPIOnly: false,
                                                      keeping: live, thins: false)
            found[id] = DisplayModesSupport.selectable(all.map(\.resolution),
                                                      hiDPIOnly: hiDPIOnly && !showsEveryMode,
                                                      keeping: live,
                                                      thins: !showsEveryMode)
            if let live { active[id] = live }
        }
        resolutions = found
        current = active
        refreshRates = rates
        notchModes = notches
        nativeSizes = natives
        everySize = every
        defaultSizes = defaults
        roomyHiDPI = roomy
        rescanOverrides(Self.onlineDisplays())
    }

    /// The HiDPI mode a display itself offers at this point size, if any.
    func nativeHiDPI(_ id: CGDirectDisplayID, width: Int, height: Int) -> DisplayResolution? {
        DisplayModesSupport.hiDPIMode(Self.modes(for: id).map(\.resolution), width: width, height: height)
    }

    // MARK: Keeping sizes

    /// Whether each display goes back to its size when macOS changes it on a reconnect.
    var keepsSizes: Bool {
        get { UserDefaults.standard.object(forKey: DefaultsKey.displayKeepSizes) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: DefaultsKey.displayKeepSizes)
            // Sizes saved before it was switched off may be long out of date.
            UserDefaults.standard.removeObject(forKey: DefaultsKey.displayKeptSizes)
            UserDefaults.standard.removeObject(forKey: DefaultsKey.displayKeptSizesSet)
            objectWillChange.send()
            syncWithPreferences()
        }
    }

    private var screenObserver: NSObjectProtocol?
    private var pendingCheck: DispatchWorkItem?

    func syncWithPreferences() {
        guard AppFeature.brightness.isAvailable, keepsSizes else {
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
            pendingCheck?.cancel()
            return
        }
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        }
        // Sharp mode may still be making its stand-ins; check once they are up.
        scheduleCheck()
    }

    private func scheduleCheck() {
        pendingCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.checkSizes() }
        }
        pendingCheck = work
        // After macOS and sharp mode have settled the new arrangement.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// Puts back each display macOS changed while the set of displays changed,
    /// and remembers any size a person changed while it did not. The set is
    /// kept on disk, so a change made while the app was not running counts.
    private func checkSizes() {
        let online = Self.onlineDisplays()
        // Stand-ins count toward the set: making one is a change macOS answers
        // with an old arrangement. Their own size is sharp mode's to keep.
        let signature = DisplaySizeKeeper.signature(online.map { DisplaySharpModeSupport.identity(of: $0) })
        let changed = signature != UserDefaults.standard.string(forKey: DefaultsKey.displayKeptSizesSet)
        UserDefaults.standard.set(signature, forKey: DefaultsKey.displayKeptSizesSet)
        var kept = UserDefaults.standard.dictionary(forKey: DefaultsKey.displayKeptSizes) as? [String: String] ?? [:]
        for id in online where !DisplaySharpModeSupport.isMadeHere(id) && CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay {
            guard let mode = CGDisplayCopyDisplayMode(id) else { continue }
            let live = Self.resolution(from: mode, builtIn: CGDisplayIsBuiltin(id) != 0)
            let identity = DisplaySharpModeSupport.identity(of: id)
            switch DisplaySizeKeeper.action(kept: kept[identity], live: live, displaysChanged: changed) {
            case .leave:
                break
            case .remember:
                kept[identity] = DisplaySizeKeeper.key(live)
            case .restore:
                let offered = Self.modes(for: id)
                guard let saved = kept[identity],
                      let wanted = DisplaySizeKeeper.mode(for: saved, in: offered.map(\.resolution)),
                      let target = offered.first(where: { $0.resolution.id == wanted.id })?.mode else { continue }
                _ = switchMode(target, of: id)
            }
        }
        UserDefaults.standard.set(kept, forKey: DefaultsKey.displayKeptSizes)
    }

    /// Switches one display, inside a configuration transaction so the change
    /// applies atomically and reverts on its own if it cannot be completed.
    @discardableResult
    func apply(_ resolution: DisplayResolution, to id: CGDirectDisplayID) -> Bool {
        guard let mode = Self.modes(for: id).first(where: { $0.resolution.id == resolution.id })?.mode else {
            return false
        }
        return switchMode(mode, of: id)
    }

    /// Runs the current size at another refresh rate.
    @discardableResult
    func setRefreshRate(_ rate: Double, for id: CGDirectDisplayID) -> Bool {
        guard let live = current[id],
              let mode = Self.modes(for: id).first(where: {
                  $0.resolution.width == live.width && $0.resolution.height == live.height
                      && $0.resolution.pixelWidth == live.pixelWidth && abs($0.resolution.refreshRate - rate) < 0.01
              })?.mode else { return false }
        return switchMode(mode, of: id)
    }

    /// Whether the desktop stops below the camera notch, leaving the strip
    /// beside it black, as a full-screen video does.
    func isNotchHidden(_ id: CGDirectDisplayID) -> Bool {
        guard let pair = notchModes[id], let live = current[id] else { return false }
        return live.height == pair.below.height
    }

    @discardableResult
    func setNotchHidden(_ hidden: Bool, for id: CGDirectDisplayID) -> Bool {
        guard let pair = notchModes[id] else { return false }
        return apply(hidden ? pair.below : pair.full, to: id)
    }

    private func switchMode(_ mode: CGDisplayMode, of id: CGDirectDisplayID) -> Bool {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        CGConfigureDisplayWithDisplayMode(configuration, id, mode, nil)
        let result = CGCompleteDisplayConfiguration(configuration, .permanently)
        refresh()
        return result == .success
    }

    // MARK: Forcing HiDPI

    /// Whether this display can be given an override at all: the built-in
    /// panel is already HiDPI and has no vendor/product pair to name a file
    /// after.
    func canForceHiDPI(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayIsBuiltin(id) == 0 && CGDisplayVendorNumber(id) != 0 && CGDisplayModelNumber(id) != 0
    }

    /// Writes the display override that makes macOS offer HiDPI sizes on a
    /// monitor that hides them, and says whether it was written. The file
    /// needs an administrator, and macOS only reads it at startup — so the
    /// caller tells the person to restart. The password prompt waits off the
    /// main thread, so the app and its event taps keep running while it is
    /// up; `completion` runs on the main thread.
    ///
    /// ponytail: one `tee` under sudo rather than a privileged helper. It is a
    /// single file, written at the person's explicit request, and the app
    /// already prompts this way for its other administrator work.
    func forceHiDPI(on id: CGDirectDisplayID, name: String, completion: @escaping (Bool) -> Void) {
        guard canForceHiDPI(id) else { return completion(false) }
        let vendor = CGDisplayVendorNumber(id)
        let product = CGDisplayModelNumber(id)
        let native = Self.modes(for: id).map(\.resolution).first(where: \.isNative)
            ?? Self.modes(for: id).map(\.resolution).max(by: { $0.pixelWidth < $1.pixelWidth })
        guard let native else { return completion(false) }
        let sizes = DisplayHiDPIOverride.suggestedSizes(nativeWidth: native.pixelWidth,
                                                        nativeHeight: native.pixelHeight)
        guard !sizes.isEmpty else { return completion(false) }
        let path = DisplayHiDPIOverride.path(vendorID: vendor, productID: product)
        let contents = DisplayHiDPIOverride.plist(name: name, vendorID: vendor,
                                                  productID: product, sizes: sizes)
        // Base64 so no quoting of the plist survives the trip through
        // AppleScript and the shell.
        let encoded = Data(contents.utf8).base64EncodedString()
        let command = "/bin/mkdir -p '\(URL(fileURLWithPath: path).deletingLastPathComponent().path)' "
            + "&& /bin/echo '\(encoded)' | /usr/bin/base64 -d > '\(path)' "
            + "&& /bin/chmod 644 '\(path)'"
        AdminShell.run(command, prompt: "Nex needs your password to add a display override for \(name).") { written in
            DispatchQueue.main.async {
                if written { self.overriddenDisplayIDs.insert(id) }
                completion(written)
            }
        }
    }

    /// Deletes the override, so the next restart is back to what the monitor
    /// itself offers. `completion` runs on the main thread.
    func removeHiDPIOverride(from id: CGDirectDisplayID, name: String, completion: @escaping (Bool) -> Void) {
        guard canForceHiDPI(id) else { return completion(false) }
        let path = DisplayHiDPIOverride.path(vendorID: CGDisplayVendorNumber(id), productID: CGDisplayModelNumber(id))
        AdminShell.run("/bin/rm -f '\(path)'",
                       prompt: "Nex needs your password to remove the display override for \(name).") { removed in
            DispatchQueue.main.async {
                if removed { self.overriddenDisplayIDs.remove(id) }
                completion(removed)
            }
        }
    }

    /// Whether an override is already in place for this display. Answered from
    /// the last scan rather than by touching the disk: a SwiftUI body asks this
    /// on every pass, and the file changes only when the button below writes it.
    func hasHiDPIOverride(_ id: CGDirectDisplayID) -> Bool { overriddenDisplayIDs.contains(id) }

    @Published private(set) var overriddenDisplayIDs: Set<CGDirectDisplayID> = []

    private func rescanOverrides(_ ids: [CGDirectDisplayID]) {
        overriddenDisplayIDs = Set(ids.filter { id in
            guard canForceHiDPI(id) else { return false }
            return FileManager.default.fileExists(atPath: DisplayHiDPIOverride.path(
                vendorID: CGDisplayVendorNumber(id), productID: CGDisplayModelNumber(id)))
        })
    }

    // MARK: Reading CoreGraphics

    /// The panel's own pixel size: the mode IOKit flags native, else the
    /// largest one it offers.
    static func nativePixelSize(of id: CGDirectDisplayID) -> (width: Int, height: Int)? {
        let all = modes(for: id).map(\.resolution)
        guard let native = all.first(where: \.isNative) ?? all.max(by: { $0.pixelWidth < $1.pixelWidth }) else {
            return nil
        }
        return (native.pixelWidth, native.pixelHeight)
    }

    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private static func modes(for id: CGDirectDisplayID) -> [(mode: CGDisplayMode, resolution: DisplayResolution)] {
        // The scaled sizes macOS offers are the "duplicate low resolution"
        // modes; without this option only the panel's native size comes back.
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let list = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] else { return [] }
        let builtIn = CGDisplayIsBuiltin(id) != 0
        let everyMode = UserDefaults.standard.bool(forKey: DefaultsKey.displayShowsEveryMode)
        return list.filter { everyMode || $0.isUsableForDesktopGUI() }
            .map { ($0, resolution(from: $0, builtIn: builtIn)) }
    }

    /// kDisplayModeNativeFlag from IOGraphicsTypes.h — the panel's own timing.
    private static let nativeModeFlag: UInt32 = 0x02000000
    /// kDisplayModeDefaultFlag: the size macOS calls Default.
    private static let defaultModeFlag: UInt32 = 0x00000004

    private static func resolution(from mode: CGDisplayMode, builtIn: Bool = false) -> DisplayResolution {
        // A built-in Retina panel's 1x native mode is sharp and unreadable —
        // 2560 points of tiny text. Its HiDPI native keeps the pin; the 1x one
        // is only worth pinning on an external panel, where 1x is the real thing.
        let native = mode.ioFlags & Self.nativeModeFlag != 0
        let hiDPI = mode.pixelWidth >= mode.width * 2
        return DisplayResolution(width: mode.width,
                                 height: mode.height,
                                 pixelWidth: mode.pixelWidth,
                                 pixelHeight: mode.pixelHeight,
                                 refreshRate: mode.refreshRate == 0 ? 60 : mode.refreshRate,
                                 isNative: native && (hiDPI || !builtIn),
                                 isDefault: mode.ioFlags & Self.defaultModeFlag != 0)
    }
}
