import SwiftUI

/// How far a surface floats above what is under it.
enum NexElevation {
    case flat, raised, floating

    var radius: CGFloat {
        switch self {
        case .flat: 0
        case .raised: 6
        case .floating: 18
        }
    }

    var y: CGFloat {
        switch self {
        case .flat: 0
        case .raised: 2
        case .floating: 8
        }
    }

    var opacity: Double {
        switch self {
        case .flat: 0
        case .raised: 0.25
        case .floating: 0.45
        }
    }
}

/// The light catching the top edge of a dark surface: a hairline that is
/// brightest at the top and fades out down the sides. What makes black
/// read as a material instead of a hole.
struct NexRimLight<S: Shape>: View {
    let shape: S
    var strength: Double = 1

    var body: some View {
        shape
            .stroke(LinearGradient(colors: [.white.opacity(0.12 * strength), .white.opacity(0.04 * strength),
                                            .white.opacity(0.02 * strength)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            .allowsHitTesting(false)
    }
}

/// The ink surface: near black with a faint sheen at the top and the rim
/// light, used by the Edge Rail, its callout, HUDs and Quick Switch, so all
/// of them read as one material. With Liquid Glass on it becomes dark glass,
/// as clear or as solid as Settings › General asks, like every other panel.
/// What an ink surface is made of: whatever the app wears, or a choice of
/// its own. Raw values are stored.
enum NexInkLook: String, CaseIterable, Identifiable {
    case app, glass, clear, solid

    var id: String { rawValue }
    var title: String {
        switch self {
        case .app: "Like the app"
        case .glass: "Liquid Glass"
        case .clear: "Clear"
        case .solid: "Solid"
        }
    }
}

struct NexInk<S: Shape>: View {
    let shape: S
    var elevation: NexElevation = .floating
    var look: NexInkLook = .app
    @ObservedObject private var appearance = AppAppearanceController.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        surface
            .overlay(NexRimLight(shape: shape))
            .shadow(color: .black.opacity(elevation.opacity), radius: elevation.radius, y: elevation.y)
    }

    @ViewBuilder
    private var surface: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), let style = glassStyle {
            // Darkened enough that white type reads over any wallpaper: clear
            // glass gets at least the 35% dimming the system's guidelines ask
            // for over bright content.
            shape.fill(Color.clear)
                .glassEffect(NexGlass.glass(style), in: shape)
                .overlay(shape.fill(Color.black.opacity(style == .clear ? 0.35 : 0.42)))
        } else {
            shape.fill(Color.black)
        }
#else
        shape.fill(Color.black)
#endif
    }

    private var glassStyle: NexGlassStyle? {
        guard LiquidGlassSupport.isSupported, !reduceTransparency else { return nil }
        switch look {
        case .app: return NexGlass.wanted(reduceTransparency: reduceTransparency)
        case .glass: return .regular
        case .clear: return .clear
        case .solid: return nil
        }
    }
}

extension View {
    /// A heads-up display: ink in the given shape, always dark, the one
    /// look every HUD and overlay shares with the notch.
    func nexHUD<S: Shape>(_ shape: S) -> some View {
        background(NexInk(shape: shape, elevation: .floating))
            .environment(\.colorScheme, .dark)
    }

    /// A card on an ink surface: a slightly lighter well with its own rim.
    func nexInkCard(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(
            shape.fill(Color.white.opacity(0.07))
                .overlay(NexRimLight(shape: shape, strength: 0.6))
        )
    }
}
