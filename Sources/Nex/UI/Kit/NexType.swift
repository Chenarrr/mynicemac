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

/// The type scale every view draws from: the steps of the Mac's own text
/// styles (10, 11, 12, 13, 15, 17, 22, 26) with room for big readouts, and
/// 8 and 9 for symbols tucked into small shapes. A size between two steps
/// lands on the nearer one; halfway, bold type goes up and regular down, so
/// a 14 pt heading reads as 15 and 14 pt body text as 13.
enum NexType {
    static let scale: [CGFloat] = [8, 9, 10, 11, 12, 13, 15, 17, 20, 22, 26, 28, 34, 44, 54]

    static func snapped(_ size: CGFloat, weight: Font.Weight? = nil) -> CGFloat {
        let heavy = [Font.Weight.semibold, .bold, .heavy, .black].contains(weight ?? .regular)
        return scale.min {
            let a = abs($0 - size), b = abs($1 - size)
            return a == b ? (heavy ? $0 > $1 : $0 < $1) : a < b
        } ?? size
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
        .system(size: NexType.snapped(size, weight: weight) * NexType.factor, weight: weight ?? .regular, design: design ?? .default)
    }
}
