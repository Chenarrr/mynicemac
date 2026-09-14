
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

    /// The keychain read is what raises the system password dialog, so the
    /// count of reads is the thing worth asserting: polling every 15 seconds
    /// must not mean a dialog every 15 seconds.
    static func runCredentialCache(expect: (Bool, String) -> Void) {
        let saved = ClaudeCodeCredentialReader.keychainRead
        let savedCadence = ClaudeKeychainCadence.stored()
        ClaudeKeychainCadence.store(.monthly)
        defer {
            ClaudeCodeCredentialReader.keychainRead = saved
            ClaudeKeychainCadence.store(savedCadence)
            ClaudeCodeCredentialReader.forgetCachedToken()
        }
        let month = ClaudeKeychainCadence.monthly.interval!

        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var reads = 0

        // The keychain is asked at most once a month. An expired cache inside
        // the month reads nothing; the manual refresh is the one way past it.
        ClaudeCodeCredentialReader.forgetCachedToken()
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return ("live", now.addingTimeInterval(3600))
        }
        _ = ClaudeCodeCredentialReader.token(now: now)
        expect(reads == 1, "the first ask reads the keychain, got \(reads)")
        let later = now.addingTimeInterval(2 * 3600)   // token expired, month not up
        expect(ClaudeCodeCredentialReader.token(now: later) == nil,
               "inside the month an expired token is not re-read")
        expect(reads == 1, "no keychain read inside the month, got \(reads)")
        expect(ClaudeCodeCredentialReader.nextKeychainRead(now: later) != nil,
               "the panel can say when the next ask is due")
        let nextMonth = now.addingTimeInterval(month + 1)
        _ = ClaudeCodeCredentialReader.token(now: nextMonth)
        expect(reads == 2, "a month later the keychain is asked again, got \(reads)")
        ClaudeCodeCredentialReader.forgetCachedToken()
        _ = ClaudeCodeCredentialReader.token(now: nextMonth.addingTimeInterval(60))
        expect(reads == 3, "refresh by hand asks regardless of the month, got \(reads)")
        reads = 0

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

        // A refused read backs off instead of asking again on the next poll.
        ClaudeCodeCredentialReader.forgetCachedToken()
        reads = 0
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return nil
        }
        for step in 0..<40 {
            expect(ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(Double(step) * 15)) == nil,
                   "a refused read should report no token")
        }
        expect(reads == 1, "a refusal should not be retried each poll, got \(reads)")
        // A declined dialog stays quiet for this launch, however long it runs…
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(24 * 3600))
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(month + 1))
        expect(reads == 1, "a declined dialog is not retried during the same launch, got \(reads)")
        expect(ClaudeCodeCredentialReader.declinedThisLaunch, "the decline is remembered for the launch")
        // …and asks again the next time the app opens.
        ClaudeCodeCredentialReader.declinedThisLaunch = false
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(25 * 3600))
        expect(reads == 2, "a relaunch asks again, got \(reads)")

        // An expired token is not handed out, and does not storm either.
        ClaudeCodeCredentialReader.forgetCachedToken()
        reads = 0
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return ("stale", now.addingTimeInterval(-1))
        }
        for step in 0..<40 {
            expect(ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(Double(step) * 15)) == nil,
                   "an expired token should not be used")
        }
        expect(reads == 1, "an expired token is read once, then left for the month, got \(reads)")

        // Asking by hand clears the backoff on the spot.
        ClaudeCodeCredentialReader.forgetCachedToken()
        reads = 0
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return nil
        }
        _ = ClaudeCodeCredentialReader.token(now: now)
        ClaudeCodeCredentialReader.forgetCachedToken()
        _ = ClaudeCodeCredentialReader.token(now: now)
        expect(reads == 2, "a manual refresh should bypass the backoff, got \(reads)")

        // The cadence from Settings is what the interval follows: a week is a
        // week, and "only when I ask" never reads on its own.
        expect(ClaudeKeychainCadence.weekly.interval == 7 * 24 * 3600, "weekly is seven days")
        expect(ClaudeKeychainCadence.manual.interval == nil, "manual has no interval")
        ClaudeKeychainCadence.store(.weekly)
        ClaudeCodeCredentialReader.forgetCachedToken()
        reads = 0
        ClaudeCodeCredentialReader.keychainRead = {
            reads += 1
            return ("live", now.addingTimeInterval(3600))
        }
        _ = ClaudeCodeCredentialReader.token(now: now)
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(6 * 24 * 3600))
        expect(reads == 1, "inside the week the keychain is left alone, got \(reads)")
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(7 * 24 * 3600 + 1))
        expect(reads == 2, "a week later the keychain is asked again, got \(reads)")

        ClaudeKeychainCadence.store(.manual)
        ClaudeCodeCredentialReader.forgetCachedToken()   // one press worth of permission
        reads = 0
        _ = ClaudeCodeCredentialReader.token(now: now)
        expect(reads == 1, "a refresh press reads even on the manual cadence, got \(reads)")
        _ = ClaudeCodeCredentialReader.token(now: now.addingTimeInterval(400 * 24 * 3600))
        expect(reads == 1, "the manual cadence never reads on its own, got \(reads)")
        expect(ClaudeCodeCredentialReader.keychainIsManual, "the panel can say the cadence is manual")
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
        expect(ClaudeLocalUsage.date("2026-09-11T10:00:00Z") != nil,
               "timestamps without fractional seconds parse too")
        expect(ClaudeLocalUsage.compact(76_596) == "77k" && ClaudeLocalUsage.compact(2_100_000) == "2.1M"
                && ClaudeLocalUsage.compact(900) == "900",
               "token counts read at a glance")
    }
}
