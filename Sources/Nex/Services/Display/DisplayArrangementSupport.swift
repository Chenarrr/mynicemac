import CoreGraphics

/// Where a dragged display lands: against the nearest edge of another
/// display, never on top of one and never apart from them all, the way
/// macOS keeps every desktop joined. Pure geometry, in global display points.
enum DisplayArrangementSupport {
    /// Within this many points an edge lines up exactly with the edge beside
    /// it, so tops and sides can be matched without pixel hunting.
    static let alignment: CGFloat = 40

    static func snap(_ moving: CGRect, to others: [CGRect]) -> CGPoint {
        var best: (origin: CGPoint, distance: CGFloat)?
        for other in others {
            // Slide along the edge, keeping at least a point of shared border.
            let y = aligned(clamp(moving.minY, other.minY - moving.height + 1, other.maxY - 1),
                            size: moving.height, to: other.minY, other.maxY)
            let x = aligned(clamp(moving.minX, other.minX - moving.width + 1, other.maxX - 1),
                            size: moving.width, to: other.minX, other.maxX)
            let candidates = [CGPoint(x: other.maxX, y: y), CGPoint(x: other.minX - moving.width, y: y),
                              CGPoint(x: x, y: other.maxY), CGPoint(x: x, y: other.minY - moving.height)]
            for origin in candidates {
                let placed = CGRect(origin: origin, size: moving.size)
                guard !others.contains(where: { $0.intersects(placed.insetBy(dx: 1, dy: 1)) }) else { continue }
                let distance = hypot(origin.x - moving.minX, origin.y - moving.minY)
                if best.map({ distance < $0.distance }) ?? true { best = (origin, distance) }
            }
        }
        return best?.origin ?? moving.origin
    }

    /// Moves every origin so the main display sits at zero: the main display
    /// is the one at the origin, so this keeps it main whichever one moved.
    static func normalized(_ origins: [CGDirectDisplayID: CGPoint],
                           main: CGDirectDisplayID) -> [CGDirectDisplayID: CGPoint] {
        guard let anchor = origins[main] else { return origins }
        return origins.mapValues { CGPoint(x: ($0.x - anchor.x).rounded(), y: ($0.y - anchor.y).rounded()) }
    }

    private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), high)
    }

    /// Lines the start or the end of a span up with the other display's,
    /// when it is already close.
    private static func aligned(_ start: CGFloat, size: CGFloat, to low: CGFloat, _ high: CGFloat) -> CGFloat {
        if abs(start - low) < alignment { return low }
        if abs(start + size - high) < alignment { return high - size }
        return start
    }
}
