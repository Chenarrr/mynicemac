import Foundation

public struct RotationSettings: Codable, Equatable, Sendable {
    /// Seconds between changes. Zero means never rotate.
    public var interval: Double
    public var isShuffled: Bool
    /// Fixes the shuffle so a restart does not reshuffle the whole list under the user.
    public var seed: UInt64

    public init(interval: Double = 0, isShuffled: Bool = false, seed: UInt64 = 0) {
        self.interval = interval
        self.isShuffled = isShuffled
        self.seed = seed
    }

    public var isActive: Bool { interval > 0 }
}

/// Which wallpaper comes next on a display.
///
/// Deterministic on purpose: given the same list, seed and current item, the answer is
/// always the same, so the rule is testable without a timer and the order survives a
/// relaunch.
public enum Rotation {
    public static func order(of entries: [UUID], settings: RotationSettings) -> [UUID] {
        guard settings.isShuffled, entries.count > 1 else { return entries }

        // Splitmix64 over the seed: reproducible across launches, and not dependent on
        // the standard library's generator, which cannot be seeded.
        var state = settings.seed
        func nextRandom() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        var shuffled = entries
        for index in stride(from: shuffled.count - 1, to: 0, by: -1) {
            shuffled.swapAt(index, Int(nextRandom() % UInt64(index + 1)))
        }
        return shuffled
    }

    public static func next(after current: UUID?,
                            in entries: [UUID],
                            settings: RotationSettings) -> UUID? {
        let sequence = order(of: entries, settings: settings)
        guard !sequence.isEmpty else { return nil }
        guard let current, let index = sequence.firstIndex(of: current) else {
            return sequence[0]
        }
        return sequence[(index + 1) % sequence.count]
    }
}
