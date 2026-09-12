import SwiftUI

/// NexwallStyle.Dev tokens, light and dark.
///
/// The app deliberately uses **native macOS controls** (`Form`, `List`, `Toggle`,
/// `Picker`, bordered buttons) rather than reimplementing chrome — that is what makes it
/// read as a Mac app. Nex contributes the palette, the accent, the type scale and the
/// spacing rhythm; AppKit contributes the controls.
enum NexwallStyle {

    /// The only accent. Volt. Fixed in both appearances — it is the brand.
    static var accent: Color { Theme.accent }
    static var accentSoft: Color { Theme.accent.opacity(0.10) }

    /// Resolved per view rather than at launch, so a window follows the system between
    /// light and dark without the app watching for a notification.
    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }

    // Porcelain (light) / Graphite (dark)
    static let bg = dynamic(light: 0xF7F8FA, dark: 0x15161A)
    static let bg2 = dynamic(light: 0xEEF0F4, dark: 0x1D1F24)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x24262C)
    static let line = dynamic(light: 0xC5CCD8, dark: 0x3A3D45)
    static let fg = dynamic(light: 0x121318, dark: 0xF2F3F5)
    static let muted = dynamic(light: 0x687078, dark: 0x9AA1AB)
    static let dim = dynamic(light: 0x8C949E, dark: 0x757C86)

    // Device screens stay dark whatever the page does, per DESIGN.md §2.
    static let screen = Color(hex: 0x0D0E12)

    static let error = Color(hex: 0xB3261E)
    static let success = Color(hex: 0x1B7F4B)

    // 8px rhythm
    static let space1: CGFloat = 8
    static let space2: CGFloat = 16
    static let space3: CGFloat = 24
    static let space4: CGFloat = 40

    static let cardRadius: CGFloat = 16
    static let windowWidth: CGFloat = 880
    static let windowHeight: CGFloat = 600
    static let sidebarWidth: CGFloat = 190

    /// cubic-bezier(0.16, 1, 0.3, 1)
    static let ease = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.3)
}

extension Font {
    /// Geist when installed, otherwise the documented system fallback.
    static func nexSans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        NSFont(name: "Geist", size: size) != nil
            ? .custom("Geist", size: size).weight(weight)
            : .system(size: size, weight: weight)
    }

    static func nexMono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        NSFont(name: "Geist Mono", size: size) != nil
            ? .custom("Geist Mono", size: size).weight(weight)
            : .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Mono, uppercase, tracked — the system's label voice, used sparingly.
struct Eyebrow: View {
    var text: String
    var tint: Color = NexwallStyle.muted

    var body: some View {
        Text(text.uppercased())
            .font(.nexMono(9, weight: .medium))
            .tracking(1.3)
            .foregroundStyle(tint)
    }
}

/// Bordered mono tag, as on the system's work cards.
struct Tag: View {
    var text: String
    var tint: Color = NexwallStyle.muted

    var body: some View {
        Text(text.uppercased())
            .font(.nexMono(9, weight: .medium))
            .tracking(0.9)
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(tint.opacity(0.45), lineWidth: 1)
            }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
