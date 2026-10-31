import Foundation

/// Token usage read from Claude Code's own session logs on this Mac.
///
/// Every assistant turn is appended to `~/.claude/projects/*/*.jsonl` with its
/// token counts and a timestamp, so a rolling five hour and seven day total
/// can be built without a password or a network round trip. It is not the
/// plan's percentage — only the API knows the allowance — but it is always
/// available, which the keychain path is not.
///
/// The logs are append-only and can run to hundreds of megabytes for
/// someone who lives in Claude Code, so nothing is read twice: a file last
/// changed before the seven day window is never opened, a file is read from
/// where the last pass stopped, a megabyte at a time, and only lines that
/// carry token counts are parsed at all.
actor ClaudeLocalUsage {
    static let shared = ClaudeLocalUsage()

    struct Summary: Equatable {
        var fiveHourTokens: Int
        var sevenDayTokens: Int
        var newestTurn: Date?
    }

    struct Turn { let at: Date; let tokens: Int }
    /// Per file: how far it has been read, and the turns found so far.
    private var cache: [URL: (offset: UInt64, turns: [Turn])] = [:]

    private static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects", isDirectory: true)

    func summary(now: Date = Date()) -> Summary? {
        guard let files = try? FileManager.default.subpathsOfDirectory(atPath: Self.root.path) else {
            return nil
        }
        let sevenDays = now.addingTimeInterval(-7 * 24 * 3600)
        var turns: [Turn] = []
        var seen = Set<URL>()
        for relative in files where relative.hasSuffix(".jsonl") {
            let url = Self.root.appendingPathComponent(relative)
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            // Nothing in a file untouched for a week can count.
            guard let modified = values?.contentModificationDate, modified >= sevenDays else { continue }
            seen.insert(url)
            let size = UInt64(values?.fileSize ?? 0)
            var entry = cache[url] ?? (0, [])
            if size < entry.offset { entry = (0, []) }      // rewritten, not appended to
            if size > entry.offset {
                let read = Self.parse(url, from: entry.offset)
                entry.turns += read.turns
                entry.offset = read.offset
            }
            entry.turns.removeAll { $0.at < sevenDays }
            cache[url] = entry
            turns += entry.turns
        }
        cache = cache.filter { seen.contains($0.key) }
        guard !turns.isEmpty else { return nil }
        let fiveHours = now.addingTimeInterval(-5 * 3600)
        return Summary(
            fiveHourTokens: turns.filter { $0.at >= fiveHours }.reduce(0) { $0 + $1.tokens },
            sevenDayTokens: turns.reduce(0) { $0 + $1.tokens },
            newestTurn: turns.map(\.at).max()
        )
    }

    /// Every turn in a whole file.
    static func parse(_ url: URL) -> [Turn] { parse(url, from: 0, takingUnfinishedLine: true).turns }

    /// The turns after `offset`, and where the next pass starts: after the
    /// last whole line, so a line still being written is read next time.
    static func parse(_ url: URL, from offset: UInt64,
                      takingUnfinishedLine: Bool = false) -> (turns: [Turn], offset: UInt64) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return ([], offset) }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil else { return ([], offset) }
        var result: [Turn] = []
        var consumed = offset
        var carry = Data()
        while true {
            let more: Bool = autoreleasepool {
                guard let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
                carry.append(chunk)
                let used = carry.withUnsafeBytes { raw -> Int in
                    guard let base = raw.baseAddress else { return 0 }
                    var start = 0
                    while start < raw.count, let hit = memchr(base + start, 0x0A, raw.count - start) {
                        let end = base.distance(to: UnsafeRawPointer(hit))
                        if let turn = turn(UnsafeRawBufferPointer(rebasing: raw[start..<end])) { result.append(turn) }
                        start = end + 1
                    }
                    return start
                }
                consumed += UInt64(used)
                carry.removeSubrange(0..<used)
                return true
            }
            if !more { break }
        }
        if takingUnfinishedLine, !carry.isEmpty,
           let turn = carry.withUnsafeBytes({ turn(UnsafeRawBufferPointer($0)) }) {
            result.append(turn)
        }
        return (result, consumed)
    }

    private static let usageKey = Array(#""usage":"#.utf8)
    private static let assistantKey = Array(#""type":"assistant""#.utf8)
    private static let timestampKey = Array(#""timestamp":""#.utf8)

    /// A turn from one line, read without parsing the whole line: an
    /// assistant line carries its entire message, and only the small usage
    /// object and the timestamp are wanted from it.
    static func turn(_ line: UnsafeRawBufferPointer) -> Turn? {
        guard line.count > 40, let usage = find(usageKey, in: line), find(assistantKey, in: line) != nil,
              let stampStart = find(timestampKey, in: line) else { return nil }
        // The usage object, braces balanced from its opening one.
        let open = usage + usageKey.count
        guard open < line.count, line[open] == UInt8(ascii: "{") else { return nil }
        var depth = 0, close = open
        while close < line.count {
            if line[close] == UInt8(ascii: "{") { depth += 1 }
            if line[close] == UInt8(ascii: "}") { depth -= 1; if depth == 0 { break } }
            close += 1
        }
        guard close < line.count,
              let object = try? JSONSerialization.jsonObject(with: Data(line[open...close])) as? [String: Any]
        else { return nil }
        let valueStart = stampStart + timestampKey.count
        guard let valueEnd = line[valueStart...].firstIndex(of: UInt8(ascii: "\"")),
              let stamp = String(bytes: line[valueStart..<valueEnd], encoding: .utf8),
              let at = date(stamp) else { return nil }
        let tokens = ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
            .reduce(0) { $0 + (object[$1] as? Int ?? 0) }
        return Turn(at: at, tokens: tokens)
    }

    private static func find(_ needle: [UInt8], in haystack: UnsafeRawBufferPointer) -> Int? {
        guard let base = haystack.baseAddress, haystack.count >= needle.count else { return nil }
        return needle.withUnsafeBytes { key -> Int? in
            guard let hit = memmem(base, haystack.count, key.baseAddress, key.count) else { return nil }
            return base.distance(to: UnsafeRawPointer(hit))
        }
    }

    /// One JSON line as data, for callers that hold one.
    static func turn(_ line: Data) -> Turn? {
        line.withUnsafeBytes { turn(UnsafeRawBufferPointer($0)) }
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
