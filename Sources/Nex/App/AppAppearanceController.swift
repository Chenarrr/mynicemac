
import AppKit
import Combine
import SwiftUI

/// Applies the user's light/dark choice to every window the app owns.
///
/// One assignment covers the whole app: panels, Settings, overlays and any
/// window opened later inherit it, so there is nothing to observe and nothing
/// to keep running. The menu bar item is deliberately left out: measured on
/// macOS 27, status bar windows keep the appearance the system gives them
/// (vibrant, tied to the menu bar) and ignore the app override, so the icon and
/// the readings keep following the menu bar over any wallpaper.
final class AppAppearanceController: ObservableObject {
    static let shared = AppAppearanceController()

    @Published var appearance: AppAppearance {
        didSet {
            guard appearance != oldValue else { return }
            UserDefaults.standard.set(appearance.rawValue, forKey: DefaultsKey.appearance)
            apply()
        }
    }

    @Published var liquidGlassEnabled: Bool {
        didSet {
            guard liquidGlassEnabled != oldValue else { return }
            UserDefaults.standard.set(liquidGlassEnabled, forKey: DefaultsKey.liquidGlassEnabled)
        }
    }

    /// The one accent, as six hex digits. Volt purple by default; the person
    /// picks any other from Settings and every tint in the app follows.
    @Published var accentHex: String {
        didSet {
            let clean = Self.sanitizedHex(accentHex)
            if clean != accentHex { accentHex = clean; return }
            guard accentHex != oldValue else { return }
            UserDefaults.standard.set(accentHex, forKey: DefaultsKey.accentColor)
            // The Dock icon wears the accent too.
            Task { @MainActor in AppIconVariant.applyStored() }
        }
    }

    @Published var cornerStyle: NexCornerStyle {
        didSet { UserDefaults.standard.set(cornerStyle.rawValue, forKey: DefaultsKey.designCornerStyle) }
    }

    @Published var density: NexDensity {
        didSet { UserDefaults.standard.set(density.rawValue, forKey: DefaultsKey.designDensity) }
    }

    @Published var touchMode: NexTouchMode {
        didSet { UserDefaults.standard.set(touchMode.rawValue, forKey: DefaultsKey.designTouch) }
    }

    /// A touchscreen is connected; looked at again whenever displays change,
    /// since touch monitors come and go with them.
    @Published private(set) var touchScreen = TouchScreens.connected

    var touchActive: Bool {
        switch touchMode {
        case .automatic: touchScreen
        case .on: true
        case .off: false
        }
    }

    /// The density everything is laid out at: at least Spacious under a
    /// fingertip, whatever was picked for the pointer.
    var layoutDensity: NexDensity { touchActive ? .spacious : density }

    @Published var textSize: NexTextSize {
        didSet { UserDefaults.standard.set(textSize.rawValue, forKey: DefaultsKey.designTextSize) }
    }

    @Published var glassStyle: NexGlassStyle {
        didSet { UserDefaults.standard.set(glassStyle.rawValue, forKey: DefaultsKey.designGlassStyle) }
    }

    @Published var motion: NexMotion {
        didSet { UserDefaults.standard.set(motion.rawValue, forKey: DefaultsKey.designMotion) }
    }

    static let defaultAccentHex = "7C5CFF"

    static func sanitizedHex(_ value: String?) -> String {
        let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "").uppercased()
        guard trimmed.count == 6, trimmed.allSatisfy(\.isHexDigit) else { return defaultAccentHex }
        return trimmed
    }

    var accentValue: UInt32 { UInt32(accentHex, radix: 16) ?? 0x7C5CFF }
    var accent: Color { Color(hex: accentValue) }
    var accentNSColor: NSColor { NSColor(hex: accentValue) }

    /// Six hex digits from a colour the picker handed back.
    static func hex(from color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = Int(round(rgb.redComponent * 255)), g = Int(round(rgb.greenComponent * 255)),
            b = Int(round(rgb.blueComponent * 255))
        return String(format: "%02X%02X%02X", r, g, b)
    }

    private init() {
        appearance = AppAppearance.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.appearance)
        )
        liquidGlassEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.liquidGlassEnabled)
        accentHex = Self.sanitizedHex(UserDefaults.standard.string(forKey: DefaultsKey.accentColor))
        let defaults = UserDefaults.standard
        cornerStyle = defaults.string(forKey: DefaultsKey.designCornerStyle).flatMap(NexCornerStyle.init) ?? .standard
        density = defaults.string(forKey: DefaultsKey.designDensity).flatMap(NexDensity.init) ?? .standard
        textSize = defaults.string(forKey: DefaultsKey.designTextSize).flatMap(NexTextSize.init) ?? .standard
        glassStyle = defaults.string(forKey: DefaultsKey.designGlassStyle).flatMap(NexGlassStyle.init) ?? .regular
        motion = defaults.string(forKey: DefaultsKey.designMotion).flatMap(NexMotion.init) ?? .standard
        touchMode = defaults.string(forKey: DefaultsKey.designTouch).flatMap(NexTouchMode.init) ?? .automatic
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            let connected = TouchScreens.connected
            if self?.touchScreen != connected { self?.touchScreen = connected }
        }
    }

    /// The panel is a popover anchored to the menu bar item, so it takes its
    /// appearance from that status bar window instead of from the app and has
    /// to be told separately. Measured on macOS 27.
    private weak var panel: NSPopover?

    /// Called once at launch, before any window exists, and again on every
    /// change from Settings.
    func apply() {
        NSApp.appearance = nsAppearance
        panel?.appearance = nsAppearance
    }

    /// Registers the menu bar panel so it follows the choice too.
    func follow(panel popover: NSPopover) {
        panel = popover
        popover.appearance = nsAppearance
    }

    private var nsAppearance: NSAppearance? {
        switch appearance {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}
