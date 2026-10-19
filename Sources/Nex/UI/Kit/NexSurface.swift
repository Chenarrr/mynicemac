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
            .stroke(LinearGradient(colors: [.white.opacity(0.22 * strength), .white.opacity(0.05 * strength),
                                            .white.opacity(0.02 * strength)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            .allowsHitTesting(false)
    }
}

/// The ink surface: near black with a faint sheen at the top and the rim
/// light, used by the notch, the Edge Rail, its callout, HUDs and Quick
/// Switch, so all of them read as one material.
struct NexInk<S: Shape>: View {
    let shape: S
    var elevation: NexElevation = .floating

    var body: some View {
        shape
            .fill(Color.black)
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.06), .clear],
                                               startPoint: .top, endPoint: .center)))
            .overlay(NexRimLight(shape: shape))
            .shadow(color: .black.opacity(elevation.opacity), radius: elevation.radius, y: elevation.y)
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
            shape.fill(LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.05)],
                                      startPoint: .top, endPoint: .bottom))
                .overlay(NexRimLight(shape: shape, strength: 0.6))
        )
    }
}
