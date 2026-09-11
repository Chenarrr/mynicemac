import Foundation

/// What changed between two sets of displays.
///
/// Attaching a second monitor should not interrupt the first one. Rebuilding every
/// window on any change is simple but visibly restarts playback everywhere, so the
/// controller asks this what actually moved and touches only that.
public struct ScreenDiff: Equatable, Sendable {
    /// Displays that appeared, or whose geometry changed and so need a fresh window.
    public let added: [DisplayTarget]
    /// Display ids whose windows must go away.
    public let removed: [UInt32]
    /// Displays that are unchanged — leave their windows and players alone.
    public let kept: [DisplayTarget]

    public init(added: [DisplayTarget], removed: [UInt32], kept: [DisplayTarget]) {
        self.added = added
        self.removed = removed
        self.kept = kept
    }

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty }

    /// A display counts as unchanged only when its id *and* its pixel geometry match.
    /// A resolution switch keeps the id but needs a different variant, so it is treated
    /// as a removal plus an addition.
    public static func between(existing: [DisplayTarget],
                               current: [DisplayTarget]) -> ScreenDiff {
        let existingByID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let currentByID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        var added: [DisplayTarget] = []
        var kept: [DisplayTarget] = []
        for target in current {
            if let previous = existingByID[target.id], previous == target {
                kept.append(target)
            } else {
                added.append(target)
            }
        }

        var removed: [UInt32] = []
        for target in existing {
            guard let now = currentByID[target.id] else {
                removed.append(target.id)
                continue
            }
            if now != target { removed.append(target.id) }
        }

        return ScreenDiff(added: added, removed: removed, kept: kept)
    }
}
