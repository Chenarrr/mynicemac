import Foundation

/// One usage window as the API reports it: a percentage of the plan's
/// allowance and the moment it goes back to zero.
struct ClaudeUsageWindow: Equatable {
    var percent: Double
    var resetsAt: Date?
    /// The API's own flag for "this window has usage in it". A session window
    /// that is not active has not been opened yet, which is what the
    /// auto-start scheduler waits for.
    var isActive: Bool

    /// A window whose reset moment has passed reads as empty until the next
    /// poll confirms it, so the panel never shows a stale 98%.
    func percent(at now: Date) -> Double {
        if let resetsAt, resetsAt <= now { return 0 }
        return percent
    }
}

/// A per-model weekly window (Opus, Sonnet, Fable…), reported alongside the
/// overall weekly limit.
struct ClaudeModelUsage: Equatable {
    var name: String
    var percent: Double
    var resetsAt: Date?
}

/// Everything one account reports at a moment in time.
struct ClaudeUsageSnapshot: Equatable {
    var session: ClaudeUsageWindow
    var weekly: ClaudeUsageWindow
    var models: [ClaudeModelUsage]
    var fetchedAt: Date
}

enum ClaudeUsageParser {
    /// `utilization` and `percent` arrive as a number in practice, but the
    /// field has been seen as a string; both are accepted rather than
    /// silently reading zero.
    static func percent(_ value: Any?) -> Double? {
        switch value {
        case let number as Double: return number
        case let number as Int: return Double(number)
        case let text as String: return Double(text)
        default: return nil
        }
    }

    static func date(_ value: Any?, formatter: ISO8601DateFormatter) -> Date? {
        guard let text = value as? String else { return nil }
        return formatter.date(from: text)
    }

    /// Parses the payload of `/api/oauth/usage`.
    ///
    /// The `limits` array is the current source of truth: it carries the
    /// session window, the overall weekly window and one entry per model.
    /// The older top-level `five_hour` / `seven_day` objects are read first
    /// so a response that predates `limits` still produces a snapshot.
    static func snapshot(from data: Data, now: Date = Date()) throws -> ClaudeUsageSnapshot {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeUsageError.malformedResponse
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plainFormatter = ISO8601DateFormatter()
        plainFormatter.formatOptions = [.withInternetDateTime]

        func parseDate(_ value: Any?) -> Date? {
            date(value, formatter: formatter) ?? date(value, formatter: plainFormatter)
        }

        func legacyWindow(_ key: String) -> ClaudeUsageWindow? {
            guard let object = json[key] as? [String: Any],
                  let value = percent(object["utilization"]) else { return nil }
            return ClaudeUsageWindow(percent: value,
                                     resetsAt: parseDate(object["resets_at"]),
                                     isActive: value > 0)
        }

        var session = legacyWindow("five_hour")
        var weekly = legacyWindow("seven_day")
        var models: [ClaudeModelUsage] = []

        for limit in json["limits"] as? [[String: Any]] ?? [] {
            guard let value = percent(limit["percent"]) else { continue }
            let resetsAt = parseDate(limit["resets_at"])
            let isActive = limit["is_active"] as? Bool ?? (value > 0)
            let window = ClaudeUsageWindow(percent: value, resetsAt: resetsAt, isActive: isActive)

            switch limit["kind"] as? String {
            case "session":
                session = window
            case "weekly_all":
                weekly = window
            case "weekly_scoped":
                let scope = limit["scope"] as? [String: Any]
                let model = scope?["model"] as? [String: Any]
                guard let name = model?["display_name"] as? String else { continue }
                models.append(ClaudeModelUsage(name: name, percent: value, resetsAt: resetsAt))
            default:
                continue
            }
        }

        guard let session, let weekly else { throw ClaudeUsageError.malformedResponse }
        return ClaudeUsageSnapshot(session: session,
                                   weekly: weekly,
                                   models: models.sorted { $0.percent > $1.percent },
                                   fetchedAt: now)
    }
}

enum ClaudeUsageError: Error, Equatable {
    case malformedResponse
    case unauthorized
    case http(Int)
    case noCredential
    /// 429: the usage endpoint is shared by every app reading the account, so
    /// a busy minute is normal. Carries the server's Retry-After, if any.
    case rateLimited(retryAfter: TimeInterval?)

    var message: String {
        switch self {
        case .malformedResponse: return "Unexpected response"
        case .unauthorized: return "Sign in again"
        case .http(let code): return "Error \(code)"
        case .noCredential: return "No credential"
        case .rateLimited: return "Busy, retrying shortly"
        }
    }
}

/// When a finished five hour window should be reopened on its own.
///
/// Kept pure and away from the store so the rule that spends the allowance is
/// the easiest part of the feature to test.
enum ClaudeAutoStartPolicy {
    /// Start only when the window is empty, the weekly allowance still has
    /// room to spend, and the last attempt is old enough that it cannot be
    /// the same window twice.
    ///
    /// The percentage is the signal, not the API's `is_active` flag: a window
    /// with usage in it was observed still reporting `is_active: false`, so
    /// trusting that flag would restart a window that is already counting.
    static func shouldStart(snapshot: ClaudeUsageSnapshot,
                            lastStart: Date?,
                            now: Date,
                            minimumGap: TimeInterval = 5 * 60) -> Bool {
        if let lastStart, now.timeIntervalSince(lastStart) < minimumGap { return false }
        if snapshot.weekly.percent(at: now) >= 100 { return false }
        return snapshot.session.percent(at: now) == 0
    }
}
