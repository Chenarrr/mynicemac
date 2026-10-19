import SwiftUI

/// The only colour a reading wears by default: none until it nears its
/// limit, then the system orange, then red. Everything else stays plain.
enum NexTone {
    /// Which end of a reading is the bad one.
    enum Rule {
        /// Usage, heat, a limit: full is bad.
        case high
        /// Charge left: empty is bad.
        case low
        /// Never warns.
        case none
    }

    static func state(_ fraction: Double?, rule: Rule = .high) -> Color? {
        guard let fraction else { return nil }
        switch rule {
        case .high:
            if fraction >= 0.95 { return .red }
            if fraction >= 0.8 { return .orange }
        case .low:
            if fraction <= 0.1 { return .red }
            if fraction <= 0.2 { return .orange }
        case .none:
            break
        }
        return nil
    }

    /// A bar or ring fill: the state colour, else the plain one.
    static func fill(_ fraction: Double?, rule: Rule = .high, base: Color = .primary) -> Color {
        state(fraction, rule: rule) ?? base
    }
}
