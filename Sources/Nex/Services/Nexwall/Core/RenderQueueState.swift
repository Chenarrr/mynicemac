import Foundation

/// One unit of encoding work, identified by what it produces rather than when it was asked
/// for — the same entry at the same geometry is the same job however many times it is
/// requested.
public struct RenderRequest: Hashable, Sendable, Identifiable {
    public let id: String
    public let entryID: UUID
    public let geometryKey: String
    public let displayID: UInt32
    /// True when a display is currently showing nothing, or a fallback of the wrong shape.
    /// Blocking work is what the user is looking at; it goes first.
    public let isBlocking: Bool

    public init(id: String, entryID: UUID, geometryKey: String,
                displayID: UInt32, isBlocking: Bool) {
        self.id = id
        self.entryID = entryID
        self.geometryKey = geometryKey
        self.displayID = displayID
        self.isBlocking = isBlocking
    }

    public static func id(entry: UUID, geometryKey: String) -> String {
        "\(entry.uuidString)-\(geometryKey)"
    }
}

/// Which render runs next, and what a cancel means. Pure: it schedules nothing and
/// encodes nothing, so every ordering rule is testable without a video file.
///
/// This replaces the `isRendering` boolean, which answered "is something encoding?" with
/// yes and then threw the second request away.
public struct RenderQueueState: Sendable {
    public private(set) var pending: [RenderRequest] = []
    public private(set) var running: [RenderRequest] = []

    public init() {}

    public var isBusy: Bool { !running.isEmpty || !pending.isEmpty }

    /// False when this exact output is already queued or running.
    @discardableResult
    public mutating func enqueue(_ request: RenderRequest) -> Bool {
        guard !running.contains(where: { $0.id == request.id }),
              !pending.contains(where: { $0.id == request.id }) else { return false }
        pending.append(request)
        return true
    }

    /// Blocking work first, otherwise first in first out. Nil when `limit` jobs are
    /// already running or nothing is waiting.
    public mutating func startNext(limit: Int = 1) -> RenderRequest? {
        guard running.count < limit else { return nil }
        let index = pending.firstIndex(where: \.isBlocking) ?? pending.indices.first
        guard let index else { return nil }
        let next = pending.remove(at: index)
        running.append(next)
        return next
    }

    public mutating func finish(_ id: String) {
        running.removeAll { $0.id == id }
    }

    /// True when something was actually cancelled. A cancelled *running* job is dropped
    /// from `running` — the caller still has to cancel its `Task`.
    @discardableResult
    public mutating func cancel(_ id: String) -> Bool {
        let before = running.count + pending.count
        running.removeAll { $0.id == id }
        pending.removeAll { $0.id == id }
        return running.count + pending.count != before
    }

    public mutating func cancelAll() {
        pending.removeAll()
        running.removeAll()
    }
}
