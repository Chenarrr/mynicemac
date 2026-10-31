
import Foundation

enum ClaudeUsageTests {
    static func run(expect: (Bool, String) -> Void) {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let now = iso.date(from: "2026-09-09T12:00:00.000000+00:00")!

        // The shape the endpoint actually returns: legacy windows plus the
        // limits array that supersedes them.
        let payload = """
        {
          "five_hour": {"utilization": 2.0, "resets_at": "2026-09-09T16:00:00.762515+00:00"},
          "seven_day": {"utilization": 71.0, "resets_at": "2026-09-10T09:00:00.762540+00:00"},
          "seven_day_opus": null,
          "limits": [
            {"kind": "session", "percent": 2, "resets_at": "2026-09-09T16:00:00.762515+00:00", "scope": null, "is_active": false},
            {"kind": "weekly_all", "percent": 71, "resets_at": "2026-09-10T09:00:00.762540+00:00", "scope": null, "is_active": true},
            {"kind": "weekly_scoped", "percent": 32, "resets_at": "2026-09-10T08:59:59.762738+00:00",
             "scope": {"model": {"id": null, "display_name": "Fable"}}, "is_active": true},
            {"kind": "weekly_scoped", "percent": 9, "resets_at": null,
             "scope": {"model": {"id": null, "display_name": "Opus"}}, "is_active": true}
          ]
        }
        """.data(using: .utf8)!

        guard let snapshot = try? ClaudeUsageParser.snapshot(from: payload, now: now) else {
            expect(false, "usage payload should parse")
            return
        }
        expect(snapshot.session.percent == 2, "session percent should be 2, got \(snapshot.session.percent)")
        expect(snapshot.weekly.percent == 71, "weekly percent should be 71, got \(snapshot.weekly.percent)")
        expect(snapshot.session.isActive == false, "session window should read as not yet opened")
        expect(snapshot.weekly.isActive, "weekly window should read as active")
        expect(snapshot.models.count == 2, "both scoped models should survive, got \(snapshot.models.count)")
        expect(snapshot.models.first?.name == "Fable", "models should be ordered by percent")
        expect(snapshot.session.resetsAt == iso.date(from: "2026-09-09T16:00:00.762515+00:00"),
               "session reset time should parse")

        // A window past its reset reads as empty rather than showing a stale
        // percentage until the next poll lands.
        let afterReset = iso.date(from: "2026-09-09T16:00:01.000000+00:00")!
        expect(snapshot.session.percent(at: afterReset) == 0, "expired session window should read 0")
        expect(snapshot.session.percent(at: now) == 2, "live session window should keep its percent")

        // Older responses without the limits array still produce a snapshot.
        let legacyOnly = """
        {"five_hour": {"utilization": "13.5", "resets_at": "2026-09-09T16:00:00+00:00"},
         "seven_day": {"utilization": 40, "resets_at": null}}
        """.data(using: .utf8)!
        guard let legacy = try? ClaudeUsageParser.snapshot(from: legacyOnly, now: now) else {
            expect(false, "legacy payload should parse")
            return
        }
        expect(legacy.session.percent == 13.5, "string utilization should parse, got \(legacy.session.percent)")
        expect(legacy.weekly.resetsAt == nil, "a null reset time should stay nil")
        expect(legacy.session.resetsAt != nil, "reset times without fractional seconds should parse")

        // A response missing both sources is an error, not a silent zero.
        expect((try? ClaudeUsageParser.snapshot(from: Data("{}".utf8), now: now)) == nil,
               "an empty payload should throw rather than report 0%")

        // Auto-start: only when the window is genuinely closed.
        let closed = ClaudeUsageSnapshot(
            session: ClaudeUsageWindow(percent: 0, resetsAt: now.addingTimeInterval(-60), isActive: false),
            weekly: ClaudeUsageWindow(percent: 71, resetsAt: nil, isActive: true),
            models: [], fetchedAt: now)
        expect(ClaudeAutoStartPolicy.shouldStart(snapshot: closed, lastStart: nil, now: now),
               "a closed window with weekly room should start")
        expect(!ClaudeAutoStartPolicy.shouldStart(snapshot: closed,
                                                  lastStart: now.addingTimeInterval(-60), now: now),
               "a start a minute ago should not fire again")
        expect(ClaudeAutoStartPolicy.shouldStart(snapshot: closed,
                                                 lastStart: now.addingTimeInterval(-3600), now: now),
               "an hour-old start should not block the next window")

        // A window with usage in it is left alone even when the API claims
        // the window is not active, which it has been seen to do.
        let open = ClaudeUsageSnapshot(
            session: ClaudeUsageWindow(percent: 12, resetsAt: now.addingTimeInterval(3600), isActive: false),
            weekly: ClaudeUsageWindow(percent: 71, resetsAt: nil, isActive: true),
            models: [], fetchedAt: now)
        expect(!ClaudeAutoStartPolicy.shouldStart(snapshot: open, lastStart: nil, now: now),
               "a window already counting should not be restarted")

        let weeklySpent = ClaudeUsageSnapshot(
            session: ClaudeUsageWindow(percent: 0, resetsAt: nil, isActive: false),
            weekly: ClaudeUsageWindow(percent: 100, resetsAt: nil, isActive: true),
            models: [], fetchedAt: now)
        expect(!ClaudeAutoStartPolicy.shouldStart(snapshot: weeklySpent, lastStart: nil, now: now),
               "a spent weekly allowance should not buy a new session window")
    }

    /// The token is read once and reused until it expires; polling every 15
    /// seconds must not mean a process every 15 seconds. The in-process read,
    /// the one that can raise a password dialog, is tried at most once per
    /// launch and only when the dialog-free read came back empty.
    static func runCredentialCache(expect: (Bool, String) -> Void) {
        let savedRead = ClaudeCodeCredentialReader.keychainRead
        let savedFallback = ClaudeCodeCredentialReader.fallbackRead
        defer {
            ClaudeCodeCredentialReader.keychainRead = savedRead
            ClaudeCodeCredentialReader.fallbackRead = savedFallback
            ClaudeCodeCredentialReader.forgetCachedToken()
        }

        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var reads = 0
        var fallbacks = 0
        ClaudeCodeCredentialReader.fallbackRead = {
            fallbacks += 1
            return nil
        }

        // A live token is read once and reused for the rest of its life.
        ClaudeCodeCredentialReader.forgetCachedToken()
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return ("live", now.addingTimeInterval(3600))
        }
        for step in 0..<40 {
            let t = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(Double(step) * 15))
            expect(t == "live", "a live token should be served from cache")
        }
        expect(reads == 1, "40 polls should cost 1 keychain read, got \(reads)")
        expect(fallbacks == 0, "a successful read never touches the fallback, got \(fallbacks)")

        // Once the token has expired the next poll re-reads on its own: no
        // refresh press, no relaunch.
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(3600 - 30))
        expect(reads == 2, "an expired cache is re-read on the next poll, got \(reads)")

        // An expired token is not handed out, and is read again each poll so a
        // renewal by Claude Code is picked up as soon as it lands.
        ClaudeCodeCredentialReader.forgetCachedToken()
        reads = 0
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return ("stale", now.addingTimeInterval(-1))
        }
        expect(ClaudeCodeCredentialReader.token(now: now) == nil, "an expired token should not be used")
        expect(ClaudeCodeCredentialReader.token(now: now) == nil, "an expired token should not be used")
        expect(reads == 2, "an expired token is re-read each poll, got \(reads)")
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return ("renewed", now.addingTimeInterval(3600))
        }
        expect(ClaudeCodeCredentialReader.token(now: now) == "renewed", "a renewed token is picked up")

        // The fallback runs once per launch, only when the primary read fails,
        // and is not retried however long the launch lasts.
        ClaudeCodeCredentialReader.forgetCachedToken()
        reads = 0
        fallbacks = 0
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return nil
        }
        for step in 0..<40 {
            expect(ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(Double(step) * 15)) == nil,
                   "a failed read should report no token")
        }
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(30 * 24 * 3600))
        expect(reads == 41, "a failed primary read is retried each poll, got \(reads)")
        expect(fallbacks == 1, "the fallback is tried once per launch, got \(fallbacks)")
        expect(ClaudeCodeCredentialReader.fallbackTriedThisLaunch, "the fallback attempt is remembered")

        // A relaunch tries the fallback once more…
        ClaudeCodeCredentialReader.fallbackTriedThisLaunch = false
        _ = ClaudeCodeCredentialReader.token(now: now)
        expect(fallbacks == 2, "a relaunch tries the fallback again, got \(fallbacks)")
        // …and so does pressing refresh.
        ClaudeCodeCredentialReader.forgetCachedToken()
        _ = ClaudeCodeCredentialReader.token(now: now)
        expect(fallbacks == 3, "a refresh press lets the fallback try again, got \(fallbacks)")

        // What the fallback returns is cached like any other token.
        ClaudeCodeCredentialReader.forgetCachedToken()
        reads = 0
        fallbacks = 0
        ClaudeCodeCredentialReader.fallbackRead = {
            fallbacks += 1
            return ("from-fallback", now.addingTimeInterval(3600))
        }
        for step in 0..<40 {
            expect(ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(Double(step) * 15)) == "from-fallback",
                   "a token from the fallback is served from cache")
        }
        expect(reads == 1 && fallbacks == 1, "one primary miss, one fallback, then cache; got \(reads)/\(fallbacks)")
    }


    /// A hidden bundle in an applications folder is a support piece, except
    /// when it is the link macOS uses to expose a system app. Getting this
    /// backwards either litters the grid with driver stubs or loses Safari.
    static func runInstalledAppsFilter(expect: (Bool, String) -> Void) {
        // .Karabiner-VirtualHIDDevice-Manager.app: hidden, a real directory.
        expect(!InstalledApps.isUserFacingBundle(isHidden: true, isSymbolicLink: false),
               "a hidden real bundle should not be listed")
        // /Applications/Safari.app -> ../System/Cryptexes/App/…
        expect(InstalledApps.isUserFacingBundle(isHidden: true, isSymbolicLink: true),
               "a hidden link to a system app should still be listed")
        expect(InstalledApps.isUserFacingBundle(isHidden: false, isSymbolicLink: false),
               "an ordinary app should be listed")
        expect(InstalledApps.isUserFacingBundle(isHidden: false, isSymbolicLink: true),
               "a visible link should be listed")
    }


    /// The local session logs: one JSON object per line, only assistant turns
    /// carry usage, and the totals are the four token counters added up.
    static func runLocalUsage(expect: (Bool, String) -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nex-local-usage-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("session.jsonl")
        let lines = [
            #"{"type":"user","timestamp":"2026-09-11T09:00:00.000Z","message":{"role":"user"}}"#,
            #"{"type":"assistant","timestamp":"2026-09-11T09:26:20.854Z","message":{"usage":{"input_tokens":2,"output_tokens":499,"cache_creation_input_tokens":1749,"cache_read_input_tokens":74346}}}"#,
            #"{"type":"assistant","timestamp":"2026-09-11T10:00:00Z","message":{"usage":{"input_tokens":10,"output_tokens":20}}}"#,
            "not json at all",
        ]
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let turns = ClaudeLocalUsage.parse(file)
        expect(turns.count == 2, "only assistant turns with usage count, got \(turns.count)")
        expect(turns.first?.tokens == 2 + 499 + 1749 + 74346,
               "all four token counters add up, got \(turns.first?.tokens ?? -1)")
        expect(turns.last?.tokens == 30, "a turn without cache counters still counts")
        // Appended to, a log is read only from where the last pass stopped,
        // and a line still being written waits for its end.
        let growing = dir.appendingPathComponent("growing.jsonl")
        try? (lines[1] + "\n").write(to: growing, atomically: true, encoding: .utf8)
        let first = ClaudeLocalUsage.parse(growing, from: 0)
        if let handle = try? FileHandle(forWritingTo: growing) {
            handle.seekToEndOfFile()
            handle.write(Data((lines[2] + "\n" + #"{"type":"assistant","message":{"usage""#).utf8))
            try? handle.close()
        }
        let second = ClaudeLocalUsage.parse(growing, from: first.offset)
        expect(first.turns.count == 1 && second.turns.count == 1 && second.turns.first?.tokens == 30
               && second.offset < UInt64((try? Data(contentsOf: growing))?.count ?? 0),
               "a growing log is read once, from where the last pass stopped, whole lines only")
        expect(ClaudeLocalUsage.date("2026-09-11T10:00:00Z") != nil,
               "timestamps without fractional seconds parse too")
        expect(ClaudeLocalUsage.compact(76_596) == "77k" && ClaudeLocalUsage.compact(2_100_000) == "2.1M"
                && ClaudeLocalUsage.compact(900) == "900",
               "token counts read at a glance")
    }
}
