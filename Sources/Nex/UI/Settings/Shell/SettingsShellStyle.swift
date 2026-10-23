import AppKit
import SwiftUI

/// The Settings window's few colours, one light and one dark value each:
/// a unified window ground, the floating sidebar card a step lighter, and
/// the cards the pages group their rows in.
/// How the Settings window and the panel are drawn: the desktop frosted
/// under graphite that deepens toward the bottom, a dark ground with the
/// accent glow, pure black, or plain frosted glass.
enum NexWindowStyle: String, CaseIterable, Identifiable {
    case depth, glow, black, glass
    var id: String { rawValue }
    var title: String {
        switch self {
        case .depth: "Depth"
        case .glow: "Glow"
        case .black: "Black"
        case .glass: "Glass"
        }
    }

    static var current: NexWindowStyle {
        NexWindowStyle(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.windowStyle) ?? "") ?? .depth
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
        case .depth: Color(nsColor: dynamic(light: NSColor(white: 1, alpha: 0.5), dark: NSColor(white: 1, alpha: 0.055)))
        case .glow: Color(nsColor: dynamic(light: .white, dark: NSColor(srgbRed: 0.118, green: 0.122, blue: 0.137, alpha: 1)))
        case .black: Color(nsColor: dynamic(light: .white, dark: NSColor(srgbRed: 0.055, green: 0.055, blue: 0.06, alpha: 1)))
        case .glass: Color(nsColor: dynamic(light: NSColor(white: 1, alpha: 0.55), dark: NSColor(white: 1, alpha: 0.07)))
        }
    }
    static var cardFill: Color {
        switch NexWindowStyle.current {
        case .depth: Color(nsColor: dynamic(light: NSColor(white: 1, alpha: 0.62), dark: NSColor(white: 1, alpha: 0.06)))
        case .glow: Color(nsColor: dynamic(light: .white, dark: NSColor(white: 1, alpha: 0.05)))
        case .black: Color(nsColor: dynamic(light: .white, dark: NSColor(white: 1, alpha: 0.045)))
        case .glass: Color(nsColor: dynamic(light: NSColor(white: 1, alpha: 0.6), dark: NSColor(white: 1, alpha: 0.08)))
        }
    }
    static let hairline = Color(nsColor: dynamic(light: NSColor(white: 0, alpha: 0.07),
                                                 dark: NSColor(white: 1, alpha: 0.07)))
    /// A card's outline. Depth lights it from above, so cards and the
    /// sidebar read as raised panes rather than flat outlines.
    static var edge: AnyShapeStyle {
        guard NexWindowStyle.current == .depth else { return AnyShapeStyle(hairline) }
        return AnyShapeStyle(LinearGradient(colors: [Color(nsColor: dynamic(light: NSColor(white: 1, alpha: 0.9),
                                                                            dark: NSColor(white: 1, alpha: 0.13))),
                                                     Color(nsColor: dynamic(light: NSColor(white: 0, alpha: 0.08),
                                                                            dark: NSColor(white: 1, alpha: 0.035)))],
                                            startPoint: .top, endPoint: .bottom))
    }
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
    @AppStorage(DefaultsKey.windowStyle) private var styleRaw = NexWindowStyle.depth.rawValue

    var body: some View {
        Group {
            switch NexWindowStyle(rawValue: styleRaw) ?? .depth {
            case .depth:
                // The desktop's own colours, frosted, under graphite that
                // deepens toward the bottom, with soft light from the top.
                ShellGlass()
                    .overlay {
                        LinearGradient(colors: colorScheme == .dark
                                           ? [Color(red: 0.15, green: 0.155, blue: 0.17).opacity(0.6),
                                              Color(red: 0.06, green: 0.064, blue: 0.074).opacity(0.9)]
                                           : [Color.white.opacity(0.42),
                                              Color(red: 0.92, green: 0.925, blue: 0.935).opacity(0.78)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .overlay {
                        RadialGradient(colors: [Color.white.opacity(colorScheme == .dark ? 0.07 : 0.3), .clear],
                                       center: UnitPoint(x: 0.75, y: 0), startRadius: 0, endRadius: 640)
                    }
            case .glow:
                SettingsShellStyle.windowBackground
                    .overlay {
                        RadialGradient(colors: [Theme.accent.opacity(colorScheme == .dark ? 0.07 : 0.04), .clear],
                                       center: .topTrailing, startRadius: 0, endRadius: 560)
                    }
            case .black:
                (colorScheme == .dark ? Color.black : SettingsShellStyle.windowBackground)
            case .glass:
                ShellGlass()
                    .overlay(Color.black.opacity(colorScheme == .dark ? 0.25 : 0))
                    .overlay {
                        RadialGradient(colors: [Theme.accent.opacity(0.05), .clear],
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
