import AppKit
import Combine
import CoreGraphics

/// HiDPI on a monitor that has none, at once and with no restart.
///
/// A virtual display with up to twice the monitor's pixels takes its place,
/// and the monitor mirrors it: macOS draws the desktop at a HiDPI size and the
/// monitor shows it scaled to its own panel, so text is as sharp as the panel
/// allows at any size from its native resolution halved to the full one.
///
/// Turning it on starts a short trial that reverts by itself unless it is
/// kept, so a monitor that cannot show the result is never left dark. A kept
/// monitor is remembered by its vendor, model and serial and set up again
/// whenever it connects. The virtual display dies with the app, and macOS
/// then puts the monitor back exactly as it was.
@MainActor
final class DisplaySharpModeService: ObservableObject {
    static let shared = DisplaySharpModeService()

    struct Trial: Equatable {
        let id: CGDirectDisplayID
        var secondsLeft: Int
    }

    /// Each sharpened monitor and the virtual display standing in for it.
    @Published private(set) var twins: [CGDirectDisplayID: CGDirectDisplayID] = [:]
    /// The point size each sharpened monitor runs at.
    @Published private(set) var sizes: [CGDirectDisplayID: DisplayResolution] = [:]
    /// The sizes each sharpened monitor can run at, smallest first.
    @Published private(set) var offers: [CGDirectDisplayID: [DisplayResolution]] = [:]
    @Published private(set) var trial: Trial?
    @Published var lastError: String?

    static let trialSeconds = 15

    private var handles: [CGDirectDisplayID: NSObject] = [:]
    /// The refresh rate each monitor ran at on its own.
    private var rates: [CGDirectDisplayID: Double] = [:]
    /// Kept monitors by identity, with the point size each runs at ("2048x858").
    private var kept: [String: String]
    private var trialTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var pendingSync: DispatchWorkItem?
    /// Monitors whose stand-in is still coming up.
    private var starting = Set<CGDirectDisplayID>()
    /// Each monitor's real size, read before it mirrors its stand-in: while it
    /// mirrors, macOS reports the stand-in's made-up size for it instead.
    private var physicalSizes: [CGDirectDisplayID: CGSize] = [:]

    /// A monitor's physical size in millimetres, right even while sharpened.
    func screenSize(_ id: CGDirectDisplayID) -> CGSize {
        physicalSizes[id] ?? CGDisplayScreenSize(id)
    }

    private init() {
        kept = UserDefaults.standard.dictionary(forKey: DefaultsKey.displaySharpMode) as? [String: String] ?? [:]
    }

    static var isSupported: Bool { VirtualDisplayBridge.isAvailable }

    /// A real external monitor, not one of the displays made here, without
    /// HiDPI sizes of its own worth working at: one that has them runs them
    /// natively, with no stand-in between the desktop and the panel.
    func canSharpen(_ id: CGDirectDisplayID) -> Bool {
        isMonitor(id) && !DisplayResolutionService.shared.roomyHiDPI.contains(id)
    }

    private func isMonitor(_ id: CGDirectDisplayID) -> Bool {
        Self.isSupported && CGDisplayIsBuiltin(id) == 0 && !DisplaySharpModeSupport.isMadeHere(id)
    }

    func isSharp(_ id: CGDirectDisplayID) -> Bool { twins[id] != nil || starting.contains(id) }

    /// The display whose picture a monitor shows: the stand-in while it is
    /// sharpened, else the monitor itself.
    func resolutionSource(for id: CGDirectDisplayID) -> CGDirectDisplayID { twins[id] ?? id }

    func setSharp(_ on: Bool, for id: CGDirectDisplayID) {
        if on {
            guard !isSharp(id), let points = Self.currentPoints(id) else { return }
            offers[id] = nil
            rates[id] = CGDisplayCopyDisplayMode(id).map { $0.refreshRate > 0 ? $0.refreshRate : 60 } ?? 60
            start(id, points: points) { [weak self] ok in
                if ok { self?.beginTrial(id) }
            }
        } else {
            if trial?.id == id { endTrial() }
            stop(id)
            kept[DisplaySharpModeSupport.identity(of: id)] = nil
            persist()
        }
    }

    /// Runs a sharpened monitor at another size. The stand-in is made again
    /// at that size: a virtual display has one HiDPI size it can run at.
    func setSize(_ size: DisplayResolution, for id: CGDirectDisplayID) {
        guard twins[id] != nil, sizes[id] != size else { return }
        // A size the monitor offers as HiDPI itself needs no stand-in.
        if let native = DisplayResolutionService.shared.nativeHiDPI(id, width: size.width, height: size.height) {
            setSharp(false, for: id)
            // Once macOS has handed the monitor back its own desktop.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                DisplayResolutionService.shared.apply(native, to: id)
            }
            return
        }
        stop(id)
        start(id, points: (size.width, size.height)) { [weak self] ok in
            guard let self, ok, self.trial?.id != id else { return }
            if self.kept[DisplaySharpModeSupport.identity(of: id)] != nil { self.remember(id) }
        }
    }

    /// Keeps the display on trial sharpened, now and on every connect.
    func keep() {
        guard let id = trial?.id else { return }
        endTrial()
        remember(id)
    }

    /// Ends the trial early and puts the monitor back.
    func revert() {
        guard let id = trial?.id else { return }
        endTrial()
        stop(id)
    }

    // MARK: Lifecycle

    func syncWithPreferences() {
        guard !RenderOnly.active else { return }
        guard AppFeature.brightness.isAvailable, Self.isSupported else {
            stopAll()
            return
        }
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleSync() }
            }
        }
        let online = Set(DisplaySharpModeSupport.onlineDisplays())
        // A monitor that left takes its stand-in with it.
        for physical in Array(handles.keys) where !online.contains(physical) {
            starting.remove(physical)
            handles[physical] = nil
            twins[physical] = nil
            sizes[physical] = nil
            physicalSizes[physical] = nil
        }
        guard !kept.isEmpty else { return }
        // A kept monitor that now offers HiDPI sizes of its own (an override,
        // or a newer macOS) runs its kept size natively and leaves sharp mode.
        DisplayResolutionService.shared.refresh()
        for id in online where !isSharp(id) && isMonitor(id) && !canSharpen(id) {
            let identity = DisplaySharpModeSupport.identity(of: id)
            guard let saved = kept[identity] else { continue }
            if let points = DisplaySharpModeSupport.points(from: saved),
               let native = DisplayResolutionService.shared.nativeHiDPI(id, width: points.width, height: points.height) {
                DisplayResolutionService.shared.apply(native, to: id)
            }
            kept[identity] = nil
            persist()
        }
        for id in online where !isSharp(id) && canSharpen(id) {
            guard let saved = kept[DisplaySharpModeSupport.identity(of: id)],
                  let points = DisplaySharpModeSupport.points(from: saved) else { continue }
            offers[id] = nil
            rates[id] = CGDisplayCopyDisplayMode(id).map { $0.refreshRate > 0 ? $0.refreshRate : 60 } ?? 60
            start(id, points: points) { _ in }
        }
    }

    func stopAll() {
        endTrial()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        pendingSync?.cancel()
        pendingSync = nil
        for id in Array(handles.keys) { stop(id) }
    }

    private func scheduleSync() {
        pendingSync?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.syncWithPreferences() }
        }
        pendingSync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    // MARK: Making the stand-in

    private func start(_ id: CGDirectDisplayID, points: (width: Int, height: Int),
                       done: @escaping (Bool) -> Void) {
        guard canSharpen(id), twins[id] == nil, !starting.contains(id),
              let native = DisplayResolutionService.nativePixelSize(of: id) else {
            lastError = "This display does not report its size."
            return done(false)
        }
        let pixels = DisplayHiDPIOverride.standInModes(points: points)
        let rate = rates[id] ?? 60
        // One serial per monitor and size, so macOS remembers each one's
        // place on its own.
        let serial = (CGDisplaySerialNumber(id) ^ CGDisplayModelNumber(id)) &* 31
            &+ UInt32(points.width) &* 7 &+ UInt32(points.height)
        guard let made = VirtualDisplayBridge.make(
            name: DisplaySharpModeSupport.name(of: id),
            productID: DisplaySharpModeSupport.twinProductID, serial: serial,
            pixelSizes: pixels, refreshRate: rate,
            millimeters: DisplayHiDPIOverride.standInMillimeters(pixelWidth: pixels[0].width,
                                                                 pixelHeight: pixels[0].height),
            hiDPI: true)
        else {
            lastError = "macOS would not make the HiDPI display."
            return done(false)
        }
        if CGDisplayMirrorsDisplay(id) == 0 {
            let real = CGDisplayScreenSize(id)
            if real.width > 0, real.height > 0 { physicalSizes[id] = real }
        }
        handles[id] = made.handle
        starting.insert(id)
        let size = DisplayResolution(width: points.width, height: points.height,
                                     pixelWidth: pixels[0].width, pixelHeight: pixels[0].height, refreshRate: rate)
        // Worked out once per sharpening, so the size the monitor started at
        // stays on offer after a change.
        if offers[id] == nil {
            offers[id] = DisplayHiDPIOverride.standInSizes(nativeWidth: native.width, nativeHeight: native.height,
                                                            keeping: points).map {
                DisplayResolution(width: $0.width, height: $0.height, pixelWidth: $0.width * 2,
                                  pixelHeight: $0.height * 2, refreshRate: rate)
            }
        }
        mirror(id, onto: made.displayID, size: size, attempt: 0, done: done)
    }

    /// A new virtual display takes a moment to come up; the monitor mirrors
    /// it once it has.
    private func mirror(_ id: CGDirectDisplayID, onto twin: CGDirectDisplayID, size: DisplayResolution,
                        attempt: Int, done: @escaping (Bool) -> Void) {
        guard let handle = handles[id],
              handle.value(forKey: "displayID") as? CGDirectDisplayID == twin else { return done(false) }
        guard CGDisplayCopyDisplayMode(twin) != nil else {
            guard attempt < 30 else {
                lastError = "The HiDPI display did not come up."
                abandon(id)
                return done(false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                MainActor.assumeIsolated {
                    self?.mirror(id, onto: twin, size: size, attempt: attempt + 1, done: done)
                }
            }
            return
        }
        // The stand-in takes the monitor's place, menu bar included, and the
        // monitor mirrors it. One transaction, so a failure reverts as a whole.
        let bounds = CGDisplayBounds(id)
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            abandon(id)
            return done(false)
        }
        CGConfigureDisplayOrigin(config, twin, Int32(bounds.minX), Int32(bounds.minY))
        CGConfigureDisplayMirrorOfDisplay(config, id, twin)
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success,
              CGDisplayMirrorsDisplay(id) == twin else {
            lastError = "macOS would not mirror the monitor."
            abandon(id)
            return done(false)
        }
        starting.remove(id)
        twins[id] = twin
        sizes[id] = size
        lastError = nil
        DisplayResolutionService.shared.refresh()
        DisplayArrangementService.shared.refresh()
        done(true)
    }

    private func abandon(_ id: CGDirectDisplayID) {
        starting.remove(id)
        handles[id] = nil
    }

    private func stop(_ id: CGDirectDisplayID) {
        guard twins[id] != nil || handles[id] != nil else { return }
        var config: CGDisplayConfigRef?
        if twins[id] != nil, CGBeginDisplayConfiguration(&config) == .success, let config {
            CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay)
            CGCompleteDisplayConfiguration(config, .forSession)
        }
        // Releasing the object removes the display.
        starting.remove(id)
        handles[id] = nil
        twins[id] = nil
        sizes[id] = nil
        DisplayResolutionService.shared.refresh()
        DisplayArrangementService.shared.refresh()
    }

    // MARK: Trial

    private func beginTrial(_ id: CGDirectDisplayID) {
        endTrial()
        trial = Trial(id: id, secondsLeft: Self.trialSeconds)
        trialTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, var trial = self.trial else { return }
                trial.secondsLeft -= 1
                if trial.secondsLeft <= 0 {
                    self.revert()
                } else {
                    self.trial = trial
                }
            }
        }
    }

    private func endTrial() {
        trialTimer?.invalidate()
        trialTimer = nil
        trial = nil
    }

    private func remember(_ id: CGDirectDisplayID) {
        guard let size = sizes[id] else { return }
        kept[DisplaySharpModeSupport.identity(of: id)] = "\(size.width)x\(size.height)"
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(kept, forKey: DefaultsKey.displaySharpMode)
    }

    /// The point size a monitor runs at on its own.
    private static func currentPoints(_ id: CGDirectDisplayID) -> (width: Int, height: Int)? {
        CGDisplayCopyDisplayMode(id).map { ($0.width, $0.height) }
    }
}

/// The pure parts of sharp mode, so the sizes can be checked without a
/// monitor attached.
enum DisplaySharpModeSupport {
    /// The product id every stand-in reports, so any list of displays can
    /// tell one apart with nothing but CoreGraphics.
    static let twinProductID: UInt32 = 0xEE01

    static func isMadeHere(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayVendorNumber(id) == VirtualDisplayBridge.vendorID
    }

    static func isTwin(_ id: CGDirectDisplayID) -> Bool {
        isMadeHere(id) && CGDisplayModelNumber(id) == twinProductID
    }

    /// The monitor showing a stand-in, for anything that has to reach the
    /// real hardware; any other display is its own answer.
    static func monitor(behind id: CGDirectDisplayID) -> CGDirectDisplayID {
        guard isTwin(id) else { return id }
        return onlineDisplays().first { CGDisplayMirrorsDisplay($0) == id } ?? id
    }

    /// Who a monitor is, stable across reconnects and restarts.
    static func identity(of id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    static func name(of id: CGDirectDisplayID) -> String {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }?.localizedName ?? "Display"
    }

    /// "2048x858" back to a size.
    static func points(from saved: String) -> (width: Int, height: Int)? {
        let parts = saved.split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
        return (parts[0], parts[1])
    }

    static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }
}
