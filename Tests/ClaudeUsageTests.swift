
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
        defer {
            ClaudeCodeCredentialReader.keychainRead = saved
            ClaudeCodeCredentialReader.forgetCachedToken()
        }

        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var reads = 0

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
        // ...and is retried once the backoff is over.
        _ = ClaudeCodeCredentialReader.token(
            now: now.addingTimeInterval(ClaudeCodeCredentialReader.failureBackoff + 1))
        expect(reads == 2, "the backoff should expire, got \(reads)")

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
        expect(reads <= 10, "an expired token should back off too, got \(reads)")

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

}
