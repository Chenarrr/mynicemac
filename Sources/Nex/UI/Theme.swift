
import SwiftUI

/// Shared look & feel: brand colors, card styling and the brand mark.
enum Theme {
    /// The app's accent, as chosen in Settings. Views that show it observe
    /// `AppAppearanceController.shared` so a change repaints them.
    static var accent: Color { AppAppearanceController.shared.accent }

    /// Near-black background behind the brand mark. Neutral greys into black, no
    /// colour cast, with just a hint of depth so the badge does not read as flat.
    static let spaceGradient = LinearGradient(
        colors: [Color(white: 0.10),
                 Color(white: 0.04),
                 Color.black],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Metric colours. Only trouble has a hue (yellow, orange, red); the rest
/// read in the label colour at two strengths, so a pair (down and up, read
/// and write) still tells apart without painting the panel.
enum PanelMetricColor {
    static func green(for scheme: ColorScheme) -> Color { Color.primary.opacity(0.85) }

    static func cyan(for scheme: ColorScheme) -> Color { Color.primary.opacity(0.85) }

    static func mint(for scheme: ColorScheme) -> Color { Color.primary.opacity(0.5) }

    static func yellow(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.56, green: 0.36, blue: 0.00) : .yellow
    }

    static func red(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.68, green: 0.08, blue: 0.10) : .red
    }

    static func orange(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.68, green: 0.30, blue: 0.00) : .orange
    }

    static func pink(for scheme: ColorScheme) -> Color { Color.primary.opacity(0.5) }
}

enum PanelSurface {
    static func baseFill(for scheme: ColorScheme) -> Color {
        scheme == .light
            ? Color.white.opacity(0.72)
            : NexWindowStyle.current == .black
                ? Color.black.opacity(0.94)
                : Color(red: 0.078, green: 0.082, blue: 0.094).opacity(NexWindowStyle.current == .glow ? 0.78 : 0.45)
    }

    static func cardFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.white.opacity(0.62) : Color.white.opacity(0.065)
    }

    static func controlFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.black.opacity(0.055) : Color.white.opacity(0.085)
    }

    /// Raised contrast is asked for by someone who cannot see a hairline at a
    /// tenth of an opacity, so the outlines that separate one card from the
    /// next are the ones that answer. A panel is rebuilt every time it opens,
    /// which is when a change to this setting shows.
    /// Cards and tiles are plain fills on the panel. An outline on each one,
    /// inside the popover's own outline, reads as a box in a box, so edges
    /// come back only when Increase Contrast asks for them.
    static func border(for scheme: ColorScheme) -> Color {
        guard NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast else { return .clear }
        return scheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.28)
    }

    /// A control that sits ON a glass surface rather than in it: the system's
    /// own round toggles read as physical because they are lighter than what
    /// is behind them and carry their own shadow.
    static func raisedFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.white.opacity(0.88) : Color.white.opacity(0.14)
    }

    static func raisedBorder(for scheme: ColorScheme) -> Color {
        let raised = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        return scheme == .light
            ? Color.black.opacity(raised ? 0.22 : 0.07)
            : Color.white.opacity(raised ? 0.32 : 0.16)
    }

    static func raisedShadow(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.black.opacity(0.14) : Color.black.opacity(0.38)
    }

    /// The lit edge of a glass surface: bright where the light comes from,
    /// gone by the bottom. Without it a translucent panel reads as paper.
    static func rimHighlight(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(colors: [Color.white.opacity(scheme == .light ? 0.95 : 0.30),
                                Color.white.opacity(scheme == .light ? 0.12 : 0.04)],
                       startPoint: .top,
                       endPoint: .bottom)
    }
}

func sectionTitle(_ text: String) -> some View {
    Text(text)
        .font(.nex(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
}

extension View {
    /// The rounded card background used by every panel section.
    func panelCard() -> some View {
        modifier(PanelCardModifier())
    }

    /// Rows inside lose their own cards and share this one, split by thin
    /// lines, the way the system groups a list of settings.
    func panelGroup() -> some View {
        environment(\.panelGrouped, true).modifier(PanelCardModifier(padding: 0))
    }

    /// A restrained glass base for the menu panel: still translucent, but with a
    /// stable tint so text and controls do not depend too much on the wallpaper.
    /// It reaches the popover's arrow; see PanelGlassSurface.
    func panelGlassSurface() -> some View {
        background(PanelGlassSurface())
    }
}

private struct PanelGroupedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Set by `panelGroup()`: a row's own card gives way to the group's.
    var panelGrouped: Bool {
        get { self[PanelGroupedKey.self] }
        set { self[PanelGroupedKey.self] = newValue }
    }
}

private struct PanelCardModifier: ViewModifier {
    var padding: CGFloat = 10
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.panelGrouped) private var grouped
    @ObservedObject private var appearance = AppAppearanceController.shared

    /// A section sits straight on the panel, no tile of its own: a box
    /// inside the popover's box is what this panel avoids. Sections part by
    /// space and a hairline under each; Increase Contrast brings edges back.
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: appearance.cornerStyle.card, style: .continuous)
        if grouped && padding > 0 {
            content.padding(.horizontal, 10 * appearance.layoutDensity.scale)
                .padding(.vertical, 8 * appearance.layoutDensity.scale)
        } else {
            content
                .padding(.horizontal, padding * appearance.layoutDensity.scale)
                .padding(.vertical, padding * 0.6 * appearance.layoutDensity.scale)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.07)).frame(height: 1)
                        .padding(.horizontal, padding * appearance.layoutDensity.scale)
                }
                .overlay(shape.strokeBorder(PanelSurface.border(for: colorScheme), lineWidth: 0.7))
        }
    }
}

private struct PanelGlassSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var appearance = AppAppearanceController.shared

    var body: some View {
        // AppKit hands the hosted panel a safe area for the popover's border and
        // arrow, so a surface that stopped at the panel would leave the tip in the
        // plain system material. The panel content keeps that inset and never sits
        // under the arrow; only this background bleeds into it. The popover clips
        // it to its own balloon, so the surface is a plain rectangle: rounding would
        // expose the system material at the corners, while stroking would duplicate
        // the outline AppKit already draws.
        ZStack {
            surface.ignoresSafeArea()
            // The same soft accent glow the Settings window has.
            RadialGradient(colors: [Theme.accent.opacity(colorScheme == .dark ? 0.07 : 0.04), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 420)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var surface: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), let style = NexGlass.wanted(reduceTransparency: reduceTransparency) {
            Rectangle()
                .fill(Color.clear)
                .glassEffect(NexGlass.glass(style), in: Rectangle())
                .overlay(
                    Rectangle()
                        .fill(PanelSurface.baseFill(for: colorScheme).opacity(colorScheme == .light ? 0.35 : 0.45))
                )
        } else {
            standardSurface
        }
#else
        standardSurface
#endif
    }

    @ViewBuilder
    private var standardSurface: some View {
        Rectangle()
            .fill(.regularMaterial)
            .overlay(Rectangle().fill(PanelSurface.baseFill(for: colorScheme)))
    }
}

func appDelegate() -> AppDelegate? {
    NSApp.delegate as? AppDelegate
}

/// The Nex mark as geometry: the slash and the accent dot from
/// Nex.dev/assets/nex-app-icon.svg, in a unit square the view scales.
///
/// Drawn rather than loaded so it is crisp at 22pt in the command bar and at
/// 150pt in onboarding from the same source, and so it can be animated —
/// a bitmap can only fade.
struct NexSlash: Shape {
    // The single definition of the slash geometry. The SVG
    // (Resources/Brand/AppIcon.icon/Assets/nex-brandmark.svg) and the icon
    // scripts (Tools/MakeIcon.swift, Tools/MakeBrandAssets.swift) mirror these
    // numbers exactly; change them here first.
    //
    // In the source's 100-unit frame (on the 1024 canvas: translate 212 212,
    // scale 6), clockwise from the top-left corner:
    //   corners          (56,10) (84,10) (44,90) (16,90)
    //   corner radius    4.5  (27 px on the icon; 5.4% of the 83-unit mark height)
    // Each corner is cut by a tangent-continuous arc between these points
    // (arc in -> corner -> arc out), the obtuse corners 2.781 along each edge,
    // the acute ones 7.281:
    //   (54.756,12.488) -> (56,10) -> (58.781,10)
    //   (76.719,10)     -> (84,10) -> (80.744,16.512)
    //   (45.244,87.512) -> (44,90) -> (41.219,90)
    //   (23.281,90)     -> (16,90) -> (19.256,83.488)
    // The mark's bounds are x 16...93, y 10...93 (the dot ends it at 93,93), so
    // the normalised corners below are (x-16)/77 and (y-10)/83.
    static let corners: [(CGFloat, CGFloat)] = [
        (0.5195, 0), (0.8831, 0), (0.3636, 0.9639), (0, 0.9639),
    ]
    /// Corner radius as a fraction of the mark height (4.5 / 83).
    static let cornerRadius: CGFloat = 0.0542

    func path(in rect: CGRect) -> Path {
        let points = Self.corners.map {
            CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height)
        }
        let radius = rect.height * Self.cornerRadius
        var path = Path()
        // Start mid-way along the last edge so every corner is an arc.
        path.move(to: CGPoint(x: (points[3].x + points[0].x) / 2,
                              y: (points[3].y + points[0].y) / 2))
        for index in points.indices {
            path.addArc(tangent1End: points[index],
                        tangent2End: points[(index + 1) % points.count],
                        radius: radius)
        }
        path.closeSubpath()
        return path
    }
}

/// The official mark, tintable for light or dark surfaces. The slash takes the
/// tint; the dot stays the brand accent, which is the one colour that never
/// changes with the surface. Pass `animated: true` for the entrance the
/// onboarding and About badge use: the slash sweeps in, then the dot lands.
struct BrandMark: View {
    var width: CGFloat
    var tint: Color = .white
    /// The dot's colour; nil is the accent.
    var dot: Color? = nil
    var animated: Bool = false

    /// The mark's own proportions: 462 wide by 498 tall in the source.
    static let aspect: CGFloat = 462.0 / 498.0
    static var accent: Color { Theme.accent }

    // Watched so every mark repaints the moment the accent changes.
    @ObservedObject private var appearance = AppAppearanceController.shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false

    var body: some View {
        let height = width / Self.aspect
        let dotSide = width * 0.1818
        let shown = entered || !animated || reduceMotion
        ZStack(alignment: .bottomTrailing) {
            NexSlash()
                .fill(tint)
                .offset(x: shown ? 0 : -width * 0.25)
                .opacity(shown ? 1 : 0)
            Circle()
                .fill(dot ?? appearance.accent)
                .frame(width: dotSide, height: dotSide)
                // No offset: in the source the dot's right and bottom edges
                // ARE the mark's own bounds (centre 86,86 radius 7 in a mark
                // that ends at 93,93), so bottom-trailing already places it
                // exactly. Nudging it further pushed the dot low and out of
                // the mark, which is the whole reason it read wrong.
                .scaleEffect(shown ? 1 : 0.2)
                .opacity(shown ? 1 : 0)
        }
        .frame(width: width, height: height)
        .onAppear {
            guard animated, !reduceMotion else { return }
            withAnimation(AppAppearanceController.shared.motion.spring) { entered = true }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.62).delay(0.22),
                   value: entered)
        .accessibilityLabel("Nex")
    }
}

/// The app's face in Settings, About and onboarding: the app icon the
/// person picked, in their accent.
struct BrandBadge: View {
    var size: CGFloat
    @AppStorage(DefaultsKey.appIconVariant) private var variantRaw = AppIconVariant.standard.rawValue

    var body: some View {
        AppIconTile(variant: AppIconVariant(rawValue: variantRaw) ?? .standard, size: size, animated: true)
    }
}

/// Wraps a window's root view in the chosen accent and repaints it when the
/// accent changes — `.tint` alone is evaluated once at creation.
struct AccentTinted<Content: View>: View {
    @ObservedObject private var appearance = AppAppearanceController.shared
    @ViewBuilder var content: () -> Content

    var body: some View {
        content().nexDesign()
    }
}

/// The accent picker: eight swatches and a free colour well. Lives on the
/// General page beside the light/dark choice.
///
/// ponytail: English only, like the rest of what this fork adds.
struct AccentPickerRow: View {
    @ObservedObject private var appearance = AppAppearanceController.shared

    private static let swatches: [(name: String, hex: String)] = [
        ("Volt", "7C5CFF"), ("Blue", "3B82F6"), ("Teal", "14B8A6"), ("Green", "22C55E"),
        ("Amber", "F59E0B"), ("Orange", "F97316"), ("Red", "EF4444"), ("Pink", "EC4899"),
    ]

    var body: some View {
        NexSettingsRow("Accent", icon: "paintpalette", subtitle: "Highlights, switches, the mark's dot and Wallpaper") {
            HStack(spacing: 6) {
                ForEach(Self.swatches, id: \.hex) { swatch in
                    let selected = appearance.accentHex == swatch.hex
                    Button {
                        withAnimation(appearance.motion.spring) { appearance.accentHex = swatch.hex }
                    } label: {
                        Circle()
                            .fill(Color(hex: UInt32(swatch.hex, radix: 16) ?? 0))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(.white.opacity(selected ? 0.95 : 0), lineWidth: 2))
                            .scaleEffect(selected ? 1.15 : 1)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.nexPress)
                    .help(swatch.name)
                    .accessibilityLabel(swatch.name)
                }
                ColorPicker("", selection: Binding(
                    get: { appearance.accent },
                    set: { if let hex = AppAppearanceController.hex(from: $0) { appearance.accentHex = hex } }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Any colour")
            }
        }
    }
}

