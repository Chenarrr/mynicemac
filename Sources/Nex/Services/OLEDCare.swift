import AppKit
import Combine

/// Keeps what Nex leaves on screen from marking an OLED panel: everything
/// that stays put drifts by a point every few minutes and dims while the Mac
/// sits idle. Automatic looks after screens that call themselves OLED, the
/// PROLED panels and OLED monitors; nothing runs while there are none.
@MainActor
final class OLEDCare: ObservableObject {
    static let shared = OLEDCare()

    enum Mode: String, CaseIterable, Identifiable {
        case automatic, on, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: "Automatic"
            case .on: "On"
            case .off: "Off"
            }
        }
    }

    @Published private(set) var offset = CGSize.zero
    @Published private(set) var resting = false

    /// A slow square orbit around the true spot, one step every few minutes.
    private static let orbit = [(0, 0), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
        .map { CGSize(width: $0.0, height: $0.1) }
    private static let restAfter: TimeInterval = 120
    private var timer: Timer?
    private var wake: Any?
    private var ticks = 0

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { OLEDCare.shared.sync() }
        }
    }

    static var mode: Mode {
        Mode(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.oledCare) ?? "") ?? .automatic
    }

    static func isOLED(_ screen: NSScreen) -> Bool {
        screen.localizedName.localizedCaseInsensitiveContains("OLED")
    }

    /// Whether what sits on the screen at this frame should drift and dim.
    func applies(to screenFrame: CGRect?) -> Bool {
        switch Self.mode {
        case .off: return false
        case .on: return true
        case .automatic:
            guard let screenFrame else { return false }
            return NSScreen.screens.first { $0.frame == screenFrame }.map(Self.isOLED) ?? false
        }
    }

    /// Runs while some screen needs it; call when displays or the setting change.
    func sync() {
        let needed = switch Self.mode {
        case .off: false
        case .on: true
        case .automatic: NSScreen.screens.contains(where: Self.isOLED)
        }
        guard needed != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard needed else {
            offset = .zero
            setResting(false)
            return
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        ticks += 1
        if ticks % 3 == 0 { offset = Self.orbit[(ticks / 3) % Self.orbit.count] }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle > Self.restAfter { setResting(true) }
    }

    /// Dimmed until the first sign of the person coming back, not until the
    /// next tick.
    private func setResting(_ on: Bool) {
        guard on != resting else { return }
        resting = on
        if let wake { NSEvent.removeMonitor(wake) }
        wake = nil
        guard on else { return }
        wake = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel]) { _ in
            MainActor.assumeIsolated { OLEDCare.shared.setResting(false) }
        }
    }
}
