import SwiftUI

/// The design system's dials: how round, how dense, how much glass, how much
/// motion. Each is a stored choice the person makes in Settings › General;
/// every shared surface (cards, panels, HUDs) reads them, so a change repaints
/// the whole app at once. Raw values are stored, so cases can be added but
/// never renamed.
///
/// ponytail: English only, like the rest of what this fork adds.
enum NexCornerStyle: String, CaseIterable, Identifiable {
    case sharp, standard, round

    var id: String { rawValue }
    var title: String {
        switch self {
        case .sharp: "Sharp"
        case .standard: "Standard"
        case .round: "Round"
        }
    }

    /// Cards and panel sections.
    var card: CGFloat {
        switch self {
        case .sharp: 3
        case .standard: 12
        case .round: 22
        }
    }

    /// Floating panels and HUDs, a step rounder than what sits inside them so
    /// the corners nest the way the system's own windows do.
    var panel: CGFloat { card + 6 }
}

enum NexDensity: String, CaseIterable, Identifiable {
    case compact, standard, spacious

    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: "Compact"
        case .standard: "Standard"
        case .spacious: "Spacious"
        }
    }

    /// Multiplies every padding the shared surfaces use.
    var scale: CGFloat {
        switch self {
        case .compact: 0.7
        case .standard: 1
        case .spacious: 1.35
        }
    }

    var controlSize: ControlSize {
        switch self {
        case .compact: .small
        case .standard: .regular
        case .spacious: .large
        }
    }
}

enum NexGlassStyle: String, CaseIterable, Identifiable {
    case clear, regular, solid

    var id: String { rawValue }
    var title: String {
        switch self {
        case .clear: "Clear"
        case .regular: "Glass"
        case .solid: "Solid"
        }
    }
}

enum NexMotion: String, CaseIterable, Identifiable {
    case off, fast, standard

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "Off"
        case .fast: "Fast"
        case .standard: "Standard"
        }
    }

    /// Speeds every animation under a root view up, or removes it; Reduce
    /// Motion always wins and takes them away.
    func apply(to transaction: inout Transaction, reduceMotion: Bool) {
        if reduceMotion || self == .off {
            transaction.animation = nil
            transaction.disablesAnimations = true
        } else {
            // Snappier than SwiftUI's stock timings everywhere.
            transaction.animation = transaction.animation?.speed(self == .fast ? 1.8 : 1.3)
        }
    }

    /// The spring new code animates with, already matched to the choice.
    var spring: Animation? {
        switch self {
        case .off: nil
        // Critically damped: no overshoot on things that only appear or
        // change, the default Apple ships for interface motion.
        case .fast: .spring(response: 0.18, dampingFraction: 1)
        case .standard: .spring(response: 0.26, dampingFraction: 1)
        }
    }
}

extension View {
    /// Puts the design choices into effect for a whole window or panel: the
    /// accent, the control size and the motion. Root views call it once.
    func nexDesign() -> some View {
        modifier(NexDesignModifier())
    }
}

private struct NexDesignModifier: ViewModifier {
    @ObservedObject private var appearance = AppAppearanceController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .tint(appearance.accent)
            .controlSize(appearance.density.controlSize)
            .transaction { appearance.motion.apply(to: &$0, reduceMotion: reduceMotion) }
            // Sizes, corners and spacing are read as views draw; a new choice
            // redraws everything, the notch and the menu panel included.
            .id("\(appearance.textSize.rawValue)·\(appearance.cornerStyle.rawValue)·\(appearance.density.rawValue)")
    }
}

/// A radius drawn at the standard style, scaled to the person's corner
/// choice, so every hand-picked radius in the app follows the one setting.
enum NexRadius {
    static func scaled(_ standard: CGFloat) -> CGFloat {
        standard * AppAppearanceController.shared.cornerStyle.card / NexCornerStyle.standard.card
    }
}

/// The glass a surface should wear right now, or nil for the solid fallback:
/// macOS 26 with glass switched on, Reduce Transparency off, and the person
/// not having asked for solid surfaces.
enum NexGlass {
    static func wanted(reduceTransparency: Bool) -> NexGlassStyle? {
        guard LiquidGlassSupport.isSupported, !reduceTransparency else { return nil }
        let appearance = AppAppearanceController.shared
        guard appearance.liquidGlassEnabled, appearance.glassStyle != .solid else { return nil }
        return appearance.glassStyle
    }

#if compiler(>=6.2)
    @available(macOS 26.0, *)
    static func glass(_ style: NexGlassStyle) -> Glass {
        style == .clear ? .clear : .regular
    }
#endif
}

/// The design rows in Settings › General.
struct NexDesignSettingsRows: View {
    @ObservedObject private var appearance = AppAppearanceController.shared
    @AppStorage(DefaultsKey.windowStyle) private var windowStyle = NexWindowStyle.depth.rawValue
    @AppStorage(DefaultsKey.designHaptics) private var haptics = true

    var body: some View {
        NexSettingsRow("Corners", icon: "square.on.circle", subtitle: "How round every card and panel is") {
            NexSegmented(options: NexCornerStyle.allCases.map { ($0, $0.title) }, selection: $appearance.cornerStyle)
        }
        NexSettingsRow("Text size", icon: "textformat.size", subtitle: "Every label in the app") {
            NexSegmented(options: NexTextSize.allCases.map { ($0, $0.title) }, selection: $appearance.textSize)
        }
        NexSettingsRow("Density", icon: "rectangle.compress.vertical", subtitle: "Room around controls") {
            NexSegmented(options: NexDensity.allCases.map { ($0, $0.title) }, selection: $appearance.density)
        }
        if LiquidGlassSupport.isSupported, appearance.liquidGlassEnabled {
            NexSettingsRow("Surfaces", icon: "drop.halffull", subtitle: "Clear glass, frosted glass or solid") {
                NexSegmented(options: NexGlassStyle.allCases.map { ($0, $0.title) }, selection: $appearance.glassStyle)
            }
        }
        NexSettingsRow("Window style", icon: "macwindow", subtitle: "Settings and the panel: depth, accent glow, pure black or frosted glass") {
            NexSegmented(options: NexWindowStyle.allCases.map { ($0.rawValue, $0.title) }, selection: $windowStyle)
        }
        NexSettingsRow("Haptics", icon: "hand.tap", subtitle: "A light tap on a Force Touch trackpad when a choice lands") {
            Toggle("", isOn: $haptics).labelsHidden().toggleStyle(.nexSwitch)
        }
        NexSettingsRow("Animations", icon: "wand.and.stars", subtitle: "Reduce Motion always wins") {
            NexSegmented(options: NexMotion.allCases.map { ($0, $0.title) }, selection: $appearance.motion)
        }
    }
}

/// The system switch, plus the light tap a Force Touch trackpad gives when a
/// control settles, the way the system's own switches feel.
struct NexSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        NexSwitch(configuration: configuration)
    }
}

/// The switch drawn by hand so it reads the same on every macOS: an accent
/// track and a white knob with a soft shadow that springs across, sized by
/// the density choice. The label, when there is one, sits on the left.
private struct NexSwitch: View {
    let configuration: ToggleStyleConfiguration
    @ObservedObject private var appearance = AppAppearanceController.shared
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @State private var pressed = false

    var body: some View {
        let height: CGFloat = controlSize == .small || controlSize == .mini ? 18 : controlSize == .large ? 28 : 23
        let width = height * 1.72
        let on = configuration.isOn
        HStack(spacing: 8) {
            configuration.label
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.16)))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(on ? 0 : 0.08)))
                Capsule()
                    .fill(.white)
                    .frame(width: (height - 4) + (pressed ? 5 : 0), height: height - 4)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .padding(2)
            }
            .frame(width: width, height: height)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
            .onTapGesture {
                withAnimation(appearance.motion.spring ?? .default) { configuration.isOn.toggle() }
                NexHaptic.align()
            }
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in withAnimation(.spring(response: 0.2, dampingFraction: 1)) { pressed = true } }
                .onEnded { _ in withAnimation(.spring(response: 0.2, dampingFraction: 1)) { pressed = false } })
            .animation(appearance.motion.spring, value: on)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(on ? "On" : "Off")
            .accessibilityAction { configuration.isOn.toggle() }
        }
    }
}

extension ToggleStyle where Self == NexSwitchToggleStyle {
    static var nexSwitch: NexSwitchToggleStyle { NexSwitchToggleStyle() }
}

/// A plain button that answers the instant it is pressed: a slight shrink
/// and dim on press, back on release, the way the system's own controls
/// respond on touch-down rather than on click.
struct NexPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 1), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == NexPressButtonStyle {
    static var nexPress: NexPressButtonStyle { NexPressButtonStyle() }
}
