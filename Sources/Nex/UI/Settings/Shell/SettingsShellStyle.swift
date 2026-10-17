import AppKit
import SwiftUI

/// The Settings window's few colours, one light and one dark value each:
/// a unified window ground, the floating sidebar card a step lighter, and
/// the cards the pages group their rows in.
enum SettingsShellStyle {
    static let sidebarWidth: CGFloat = 230
    static let sidebarRadius: CGFloat = 20

    static let windowBackgroundNS = dynamic(light: NSColor(srgbRed: 0.945, green: 0.947, blue: 0.955, alpha: 1),
                                            dark: NSColor(srgbRed: 0.078, green: 0.082, blue: 0.094, alpha: 1))
    static let windowBackground = Color(nsColor: windowBackgroundNS)
    static let sidebarFill = Color(nsColor: dynamic(light: .white,
                                                    dark: NSColor(srgbRed: 0.118, green: 0.122, blue: 0.137, alpha: 1)))
    static let cardFill = Color(nsColor: dynamic(light: .white,
                                                 dark: NSColor(white: 1, alpha: 0.05)))
    static let hairline = Color(nsColor: dynamic(light: NSColor(white: 0, alpha: 0.07),
                                                 dark: NSColor(white: 1, alpha: 0.07)))
    static let track = Color(nsColor: dynamic(light: NSColor(white: 0, alpha: 0.07),
                                              dark: NSColor(white: 1, alpha: 0.09)))

    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

/// The window ground with a soft accent glow in the top-right corner.
struct SettingsShellBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SettingsShellStyle.windowBackground
            .overlay {
                RadialGradient(colors: [Theme.accent.opacity(colorScheme == .dark ? 0.22 : 0.12), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 560)
            }
            .ignoresSafeArea()
    }
}
