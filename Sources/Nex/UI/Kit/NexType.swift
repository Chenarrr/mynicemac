import SwiftUI

/// How big the app's text is, on top of the type scale. Raw values are
/// stored, so cases can be added but never renamed.
enum NexTextSize: String, CaseIterable, Identifiable {
    case small, standard, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: "Small"
        case .standard: "Default"
        case .large: "Large"
        }
    }

    var factor: CGFloat {
        switch self {
        case .small: 0.92
        case .standard: 1
        case .large: 1.12
        }
    }
}

/// The type scale every view draws from. A size asked for between two steps
/// lands on the nearer one, so the app never mixes 12.8 and 13 on one screen.
enum NexType {
    static let scale: [CGFloat] = [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 20, 22, 24, 28, 30, 34, 44, 54]

    static func snapped(_ size: CGFloat) -> CGFloat {
        scale.min { abs($0 - size) < abs($1 - size) } ?? size
    }

    /// Read when a view draws; the root view rebuilds on a change, so the
    /// new size reaches everything already on screen.
    static var factor: CGFloat {
        NexTextSize(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.designTextSize) ?? "")?.factor ?? 1
    }
}

extension Font {
    /// The app's font: the system face at a step of the type scale, sized by
    /// the person's text size choice. Same arguments as `.system(size:)`.
    static func nex(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font {
        .system(size: NexType.snapped(size) * NexType.factor, weight: weight ?? .regular, design: design ?? .default)
    }
}
