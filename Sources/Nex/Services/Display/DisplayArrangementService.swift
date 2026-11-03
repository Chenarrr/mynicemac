import AppKit
import Combine
import CoreGraphics
import IOKit

/// One display as the arrangement controls see it.
struct DisplayArrangement: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let name: String
    let isBuiltIn: Bool
    /// True when this display is the one carrying the menu bar.
    let isMain: Bool
    /// The display this one is mirroring, or nil when it shows its own picture.
    let mirrorsDisplay: CGDirectDisplayID?
    /// Degrees, as CoreGraphics reports them: 0, 90, 180 or 270.
    let rotation: Int
    let bounds: CGRect
}

/// Mirroring, which display is the main one, and screen rotation.
///
/// Mirroring and the main display are public CoreGraphics, applied inside a
/// display configuration transaction — the same thing System Settings does, so
/// a change that cannot be completed reverts on its own.
///
/// Rotation is not: no public API sets it, and the IOKit route below is the
/// one every tool has used since IOGraphics. It answers only for displays
/// whose framebuffer still exposes `IODisplayConnect`, which on Apple silicon
/// is close to none of them — so `canRotate` is asked before anything is
/// offered, and a display that cannot rotate says so instead of failing
/// silently.
@MainActor
final class DisplayArrangementService: ObservableObject {
    static let shared = DisplayArrangementService()

    @Published private(set) var displays: [DisplayArrangement] = []
    /// The last thing that went wrong, for the panel to show.
    @Published var lastError: String?

    private init() {}

    func refresh() {
        let main = CGMainDisplayID()
        let online = Self.onlineDisplays()
        rotatableDisplayIDs = Set(online.filter { id in
            guard let service = Self.framebufferService(for: id) else { return false }
            IOObjectRelease(service)
            return true
        })
        displays = online.map { id in
            let mirrors = CGDisplayMirrorsDisplay(id)
            return DisplayArrangement(
                id: id,
                name: Self.name(for: id),
                isBuiltIn: CGDisplayIsBuiltin(id) != 0,
                isMain: id == main,
                mirrorsDisplay: mirrors == kCGNullDirectDisplay ? nil : mirrors,
                rotation: Int(CGDisplayRotation(id).rounded()),
                bounds: CGDisplayBounds(id)
            )
        }
    }

    // MARK: Mirroring

    /// Mirrors every other display onto the main one.
    @discardableResult
    func mirrorAll() -> Bool {
        let main = CGMainDisplayID()
        return configure { config in
            for id in Self.onlineDisplays() where id != main {
                CGConfigureDisplayMirrorOfDisplay(config, id, main)
            }
        }
    }

    /// Gives every display its own picture again.
    @discardableResult
    func extendAll() -> Bool {
        configure { config in
            for id in Self.onlineDisplays() {
                CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay)
            }
        }
    }

    /// Mirrors one display onto another, or stops it mirroring when `source`
    /// is nil.
    @discardableResult
    func mirror(_ id: CGDirectDisplayID, onto source: CGDirectDisplayID?) -> Bool {
        configure { config in
            CGConfigureDisplayMirrorOfDisplay(config, id, source ?? kCGNullDirectDisplay)
        }
    }

    // MARK: The main display

    /// Moves the arrangement so this display sits at the origin, which is what
    /// makes it the main one — the menu bar follows.
    @discardableResult
    func makeMain(_ id: CGDirectDisplayID) -> Bool {
        let origin = CGDisplayBounds(id).origin
        guard origin != .zero else { return true }
        return configure { config in
            for other in Self.onlineDisplays() {
                let bounds = CGDisplayBounds(other)
                CGConfigureDisplayOrigin(config,
                                         other,
                                         Int32(bounds.origin.x - origin.x),
                                         Int32(bounds.origin.y - origin.y))
            }
        }
    }

    // MARK: Keeping the main display

    /// macOS picks the main display again whenever displays come and go, and
    /// often picks the laptop. A monitor chosen here is made main again each
    /// time it is back, until the choice is cleared.
    func keepsMain(_ id: CGDirectDisplayID) -> Bool {
        UserDefaults.standard.string(forKey: DefaultsKey.displayKeepMain) == DisplaySharpModeSupport.identity(of: id)
    }

    func setKeepsMain(_ on: Bool, for id: CGDirectDisplayID) {
        UserDefaults.standard.set(on ? DisplaySharpModeSupport.identity(of: id) : nil,
                                  forKey: DefaultsKey.displayKeepMain)
        objectWillChange.send()
        if on { makeMain(id) }
        syncWithPreferences()
    }

    func syncWithPreferences() {
        guard AppFeature.brightness.isAvailable,
              UserDefaults.standard.string(forKey: DefaultsKey.displayKeepMain) != nil else {
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
            return
        }
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // After macOS and sharp mode have settled the new arrangement.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { self?.enforceKeptMain() }
            }
        }
        enforceKeptMain()
    }

    private var screenObserver: NSObjectProtocol?

    private func enforceKeptMain() {
        guard let kept = UserDefaults.standard.string(forKey: DefaultsKey.displayKeepMain),
              let monitor = Self.onlineDisplays().first(where: { DisplaySharpModeSupport.identity(of: $0) == kept })
        else { return }
        // A sharpened monitor shows its stand-in, which is the one to keep main.
        let mirrored = CGDisplayMirrorsDisplay(monitor)
        let target = mirrored != kCGNullDirectDisplay ? mirrored : monitor
        if target != CGMainDisplayID() { makeMain(target) }
    }

    // MARK: Position

    /// Puts each display at its new place, all in one change. The main display
    /// stays main: everything moves so it keeps the origin.
    @discardableResult
    func arrange(_ origins: [CGDirectDisplayID: CGPoint]) -> Bool {
        let placed = DisplayArrangementSupport.normalized(origins, main: CGMainDisplayID())
        return configure { config in
            for (id, origin) in placed {
                CGConfigureDisplayOrigin(config, id, Int32(origin.x), Int32(origin.y))
            }
        }
    }

    // MARK: Rotation

    /// Whether this display's framebuffer will take a rotation request at all.
    ///
    /// Answered from the last scan, not by asking IOKit: the question is read
    /// on every pass of a SwiftUI body, and matching an IOKit service means
    /// walking every display service on the Mac. Displays change on
    /// reconfiguration, which is when `refresh()` runs anyway.
    func canRotate(_ id: CGDirectDisplayID) -> Bool { rotatableDisplayIDs.contains(id) }

    private var rotatableDisplayIDs: Set<CGDirectDisplayID> = []

    /// Rotates a display to an absolute angle. Returns false, with `lastError`
    /// set, when the display's framebuffer refuses — which is what a Mac with
    /// no `IODisplayConnect` service does, Apple silicon included.
    @discardableResult
    func rotate(_ id: CGDirectDisplayID, to degrees: Int) -> Bool {
        guard let option = DisplayRotationSupport.option(for: degrees) else {
            lastError = "\(degrees)° is not one of the four angles a display can take."
            return false
        }
        guard let service = Self.framebufferService(for: id) else {
            lastError = "This display does not offer rotation. macOS only rotates displays whose driver exposes it, which on Apple silicon is rare."
            return false
        }
        defer { IOObjectRelease(service) }
        let status = IOServiceRequestProbe(service, option)
        guard status == KERN_SUCCESS else {
            lastError = "The display refused the rotation (IOKit error \(String(status, radix: 16)))."
            return false
        }
        lastError = nil
        refresh()
        return true
    }

    /// The IOKit framebuffer behind a CoreGraphics display id, matched the way
    /// `CGDisplayIOServicePort` used to before it was removed: by the vendor,
    /// model and serial the display reports.
    private static func framebufferService(for id: CGDirectDisplayID) -> io_service_t? {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("IODisplayConnect"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        let vendor = CGDisplayVendorNumber(id)
        let model = CGDisplayModelNumber(id)
        let serial = CGDisplaySerialNumber(id)
        while case let service = IOIteratorNext(iterator), service != 0 {
            guard let info = IODisplayCreateInfoDictionary(
                service, IOOptionBits(kIODisplayOnlyPreferredName)).takeRetainedValue() as? [String: Any]
            else {
                IOObjectRelease(service)
                continue
            }
            let matches = (info[kDisplayVendorID] as? UInt32) == vendor
                && (info[kDisplayProductID] as? UInt32) == model
                && (info[kDisplaySerialNumber] as? UInt32 ?? 0) == serial
            if matches { return service }
            IOObjectRelease(service)
        }
        return nil
    }

    // MARK: Plumbing

    /// Every change goes through one transaction: applied together, reverted
    /// together, and `.permanently` so it survives a restart the way the same
    /// change made in System Settings does.
    private func configure(_ body: (CGDisplayConfigRef) -> Void) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            lastError = "macOS would not start a display change."
            return false
        }
        body(config)
        let result = CGCompleteDisplayConfiguration(config, .permanently)
        if result != .success {
            lastError = "The display change did not go through."
            return false
        }
        lastError = nil
        refresh()
        return true
    }

    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private static func name(for id: CGDirectDisplayID) -> String {
        func screenName(_ id: CGDirectDisplayID) -> String? {
            NSScreen.screens.first { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
                    .uint32Value == id
            }?.localizedName
        }
        // A sharpened monitor mirrors its stand-in and has no screen of its
        // own; the stand-in carries the monitor's name.
        let master = CGDisplayMirrorsDisplay(id)
        let standIn = master != 0 && DisplaySharpModeSupport.isTwin(master) ? screenName(master) : nil
        return screenName(id) ?? standIn ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display")
    }
}
