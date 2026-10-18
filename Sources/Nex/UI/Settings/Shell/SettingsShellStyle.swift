import AppKit
import SwiftUI

/// The Settings window's few colours, one light and one dark value each:
/// a unified window ground, the floating sidebar card a step lighter, and
/// the cards the pages group their rows in.
/// How the Settings window and the panel are drawn: a dark ground with
/// the accent glow, pure black, or frosted glass over the desktop.
enum NexWindowStyle: String, CaseIterable, Identifiable {
    case glow, black, glass
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glow: "Glow"
        case .black: "Black"
        case .glass: "Glass"
        }
    }

    static var current: NexWindowStyle {
        NexWindowStyle(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.windowStyle) ?? "") ?? .glow
    }
}

/// The Settings window's few colours, one light and one dark value each:
/// a unified window ground, the floating sidebar card a step lighter, and
/// the cards the pages group their rows in. Black and Glass change the dark
/// values; light mode stays the same.
enum SettingsShellStyle {
    static let sidebarWidth: CGFloat = 230
    static let sidebarRadius: CGFloat = 20

    static let windowBackgroundNS = dynamic(light: NSColor(srgbRed: 0.945, green: 0.947, blue: 0.955, alpha: 1),
                                            dark: NSColor(srgbRed: 0.078, green: 0.082, blue: 0.094, alpha: 1))
    static let windowBackground = Color(nsColor: windowBackgroundNS)
    static var sidebarFill: Color {
        switch NexWindowStyle.current {
        case .glow: Color(nsColor: dynamic(light: .white, dark: NSColor(srgbRed: 0.118, green: 0.122, blue: 0.137, alpha: 1)))
        case .black: Color(nsColor: dynamic(light: .white, dark: NSColor(srgbRed: 0.055, green: 0.055, blue: 0.06, alpha: 1)))
        case .glass: Color(nsColor: dynamic(light: NSColor(white: 1, alpha: 0.55), dark: NSColor(white: 1, alpha: 0.07)))
        }
    }
    static var cardFill: Color {
        switch NexWindowStyle.current {
        case .glow: Color(nsColor: dynamic(light: .white, dark: NSColor(white: 1, alpha: 0.05)))
        case .black: Color(nsColor: dynamic(light: .white, dark: NSColor(white: 1, alpha: 0.045)))
        case .glass: Color(nsColor: dynamic(light: NSColor(white: 1, alpha: 0.6), dark: NSColor(white: 1, alpha: 0.08)))
        }
    }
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

/// The window ground: the accent glow, pure black, or the desktop
/// frosted through the window.
struct SettingsShellBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(DefaultsKey.windowStyle) private var styleRaw = NexWindowStyle.glow.rawValue

    var body: some View {
        Group {
            switch NexWindowStyle(rawValue: styleRaw) ?? .glow {
            case .glow:
                SettingsShellStyle.windowBackground
                    .overlay {
                        RadialGradient(colors: [Theme.accent.opacity(colorScheme == .dark ? 0.22 : 0.12), .clear],
                                       center: .topTrailing, startRadius: 0, endRadius: 560)
                    }
            case .black:
                (colorScheme == .dark ? Color.black : SettingsShellStyle.windowBackground)
            case .glass:
                ShellGlass()
                    .overlay(Color.black.opacity(colorScheme == .dark ? 0.25 : 0))
                    .overlay {
                        RadialGradient(colors: [Theme.accent.opacity(0.14), .clear],
                                       center: .topTrailing, startRadius: 0, endRadius: 560)
                    }
            }
        }
        .ignoresSafeArea()
    }
}

/// The desktop, blurred, behind the whole window.
private struct ShellGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
