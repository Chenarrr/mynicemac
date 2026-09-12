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

    private init() {}

    /// Whether to hide the sizes that would run at 1x and look soft.
    var hiDPIOnly: Bool {
        get { UserDefaults.standard.object(forKey: DefaultsKey.displayHiDPIOnly) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: DefaultsKey.displayHiDPIOnly)
            refresh()
        }
    }

    func refresh() {
        var found: [CGDirectDisplayID: [DisplayResolution]] = [:]
        var active: [CGDirectDisplayID: DisplayResolution] = [:]
        for id in Self.onlineDisplays() {
            let all = Self.modes(for: id)
            let live = CGDisplayCopyDisplayMode(id).map {
                Self.resolution(from: $0, builtIn: CGDisplayIsBuiltin(id) != 0)
            }
            found[id] = DisplayModesSupport.selectable(all.map(\.resolution),
                                                      hiDPIOnly: hiDPIOnly,
                                                      keeping: live)
            if let live { active[id] = live }
        }
        resolutions = found
        current = active
    }

    /// Switches one display, inside a configuration transaction so the change
    /// applies atomically and reverts on its own if it cannot be completed.
    @discardableResult
    func apply(_ resolution: DisplayResolution, to id: CGDirectDisplayID) -> Bool {
        guard let mode = Self.modes(for: id).first(where: { $0.resolution.id == resolution.id })?.mode else {
            return false
        }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        CGConfigureDisplayWithDisplayMode(configuration, id, mode, nil)
        let result = CGCompleteDisplayConfiguration(configuration, .permanently)
        refresh()
        return result == .success
    }

    // MARK: Reading CoreGraphics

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
        return list.filter { $0.isUsableForDesktopGUI() }.map { ($0, resolution(from: $0, builtIn: builtIn)) }
    }

    /// kDisplayModeNativeFlag from IOGraphicsTypes.h — the panel's own timing.
    private static let nativeModeFlag: UInt32 = 0x02000000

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
                                 isNative: native && (hiDPI || !builtIn))
    }
}
