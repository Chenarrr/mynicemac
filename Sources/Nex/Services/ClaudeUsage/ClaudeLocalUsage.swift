import Foundation

/// Token usage read from Claude Code's own session logs on this Mac.
///
/// Every assistant turn is appended to `~/.claude/projects/*/*.jsonl` with its
/// token counts and a timestamp, so a rolling five hour and seven day total
/// can be built without a password or a network round trip. It is not the
/// plan's percentage — only the API knows the allowance — but it is always
/// available, which the keychain path is not.
///
/// ponytail: whole-file scan, cached per file by modification date. The logs
/// run to a few hundred files and tens of megabytes; a first pass takes a
/// moment off the main thread, later ones only touch files that changed.
actor ClaudeLocalUsage {
    static let shared = ClaudeLocalUsage()

    struct Summary: Equatable {
        var fiveHourTokens: Int
        var sevenDayTokens: Int
        var newestTurn: Date?
    }

    struct Turn { let at: Date; let tokens: Int }
    private var cache: [URL: (modified: Date, turns: [Turn])] = [:]

    private static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects", isDirectory: true)

    func summary(now: Date = Date()) -> Summary? {
        guard let files = try? FileManager.default.subpathsOfDirectory(atPath: Self.root.path) else {
            return nil
        }
        var turns: [Turn] = []
        for relative in files where relative.hasSuffix(".jsonl") {
            let url = Self.root.appendingPathComponent(relative)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            if let hit = cache[url], hit.modified == modified {
                turns += hit.turns
                continue
            }
            let parsed = Self.parse(url)
            cache[url] = (modified, parsed)
            turns += parsed
        }
        guard !turns.isEmpty else { return nil }
        let fiveHours = now.addingTimeInterval(-5 * 3600)
        let sevenDays = now.addingTimeInterval(-7 * 24 * 3600)
        return Summary(
            fiveHourTokens: turns.filter { $0.at >= fiveHours }.reduce(0) { $0 + $1.tokens },
            sevenDayTokens: turns.filter { $0.at >= sevenDays }.reduce(0) { $0 + $1.tokens },
            newestTurn: turns.map(\.at).max()
        )
    }

    /// One JSON object per line; only assistant turns carry `usage`.
    static func parse(_ url: URL) -> [Turn] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        var result: [Turn] = []
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard line.count > 40,
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  object["type"] as? String == "assistant",
                  let message = object["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any],
                  let stamp = object["timestamp"] as? String,
                  let at = Self.date(stamp) else { continue }
            let tokens = ["input_tokens", "output_tokens",
                          "cache_creation_input_tokens", "cache_read_input_tokens"]
                .reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
            result.append(Turn(at: at, tokens: tokens))
        }
        return result
    }

    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let whole: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    static func date(_ text: String) -> Date? { fractional.date(from: text) ?? whole.date(from: text) }

    /// 1.2M, 340k, 900 — the way a token count reads at a glance.
    static func compact(_ tokens: Int) -> String {
        switch tokens {
        case 1_000_000...: return String(format: "%.1fM", locale: .current, Double(tokens) / 1_000_000)
        case 1_000...: return String(format: "%.0fk", locale: .current, Double(tokens) / 1_000)
        default: return "\(tokens)"
        }
    }
}
