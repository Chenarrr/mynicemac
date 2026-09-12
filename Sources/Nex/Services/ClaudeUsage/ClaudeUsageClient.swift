import Foundation

/// How one account proves who it is.
enum ClaudeCredential: Equatable {
    /// The OAuth token Claude Code keeps in the login keychain. It refreshes
    /// itself, so this account needs no setup and never expires on us.
    case claudeCode(token: String)
    /// A claude.ai `sessionKey` cookie, pasted once. The only way to read an
    /// account that is not the one Claude Code is signed into.
    case sessionKey(key: String, organizationId: String)
}

/// Reads the OAuth token Claude Code stores in the login keychain.
///
/// The keychain item belongs to Claude Code, not to us, so every read can raise
/// the system password dialog. The panel polls as often as every 15 seconds
/// (`ClaudeUsageStore.interval`), and one dialog per poll is the grind this
/// cache exists to end: a token is read once and reused until it expires, and
/// the keychain itself is asked at most once a month.
enum ClaudeCodeCredentialReader {
    static let service = "Claude Code-credentials"

    /// Re-read this long before the token actually expires, so a poll never
    /// spends its round trip on a token that dies in flight.
    private static let expiryMargin: TimeInterval = 60

    /// The one call that can raise the password dialog. A stored property so
    /// the cache and backoff around it can be exercised without a keychain.
    static var keychainRead: () -> (token: String, expiresAt: Date?)? = readKeychain

    /// The keychain is asked at most this often. Each ask can be a password
    /// dialog, and a person who never clicks "Always Allow" should still see
    /// one a month, not one an hour. Between asks the panel falls back to the
    /// local session logs, which need no password at all.
    static let keychainReadInterval: TimeInterval = 30 * 24 * 60 * 60

    /// When the keychain was last actually read. Persisted so a relaunch does
    /// not restart the month. Tests set it directly.
    static var lastKeychainRead: Date? {
        get { UserDefaults.standard.object(forKey: lastReadKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastReadKey) }
    }
    private static let lastReadKey = "claudeKeychainLastRead"

    /// When the keychain may next be asked, or nil when it may be asked now.
    static func nextKeychainRead(now: Date = Date()) -> Date? {
        guard let last = lastKeychainRead else { return nil }
        let due = last.addingTimeInterval(keychainReadInterval)
        return now < due ? due : nil
    }

    /// Set when a read came back empty this launch — the dialog was declined,
    /// or Claude Code is not signed in. Deliberately not persisted: the next
    /// time the app opens it asks once more. Tests reset it directly.
    static var declinedThisLaunch = false

    private static let lock = NSLock()
    private static var cachedToken: String?
    private static var cachedUntil: Date?

    static func token(now: Date = Date()) -> String? {
        lock.lock()
        defer { lock.unlock() }

        if let token = cachedToken, let until = cachedUntil, now < until {
            return token
        }
        // An allowed read starts the month; until it runs out the keychain is
        // left alone. A declined dialog starts nothing — it goes quiet for the
        // rest of this launch and asks again when the app next opens.
        if let last = lastKeychainRead, now < last.addingTimeInterval(keychainReadInterval) {
            return nil
        }
        if declinedThisLaunch { return nil }

        guard let (token, expiresAt) = keychainRead() else {
            cachedToken = nil
            cachedUntil = nil
            declinedThisLaunch = true
            return nil
        }
        lastKeychainRead = now

        // An expired token would only earn a 401; skip the round trip. Claude
        // Code renews it in place; the next ask is a month out either way.
        guard let expiresAt, expiresAt > now.addingTimeInterval(expiryMargin) else {
            cachedToken = nil
            cachedUntil = nil
            return nil
        }
        cachedToken = token
        cachedUntil = expiresAt.addingTimeInterval(-expiryMargin)
        return token
    }

    /// Drops the cache so the next poll asks the keychain again. Used when the
    /// person has just signed into Claude Code and wants the panel to notice.
    static func forgetCachedToken() {
        lock.lock()
        defer { lock.unlock() }
        cachedToken = nil
        cachedUntil = nil
        // A person asking by hand is the one moment the dialog is welcome.
        lastKeychainRead = nil
        declinedThisLaunch = false
    }

    private static func readKeychain() -> (token: String, expiresAt: Date?)? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ] as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String else { return nil }
        let expiresAt = (oauth["expiresAt"] as? Double).map {
            Date(timeIntervalSince1970: $0 / 1000)
        }
        return (token, expiresAt)
    }
}

/// Fetches usage for one account. Stateless: the caller owns scheduling.
struct ClaudeUsageClient {
    var session: URLSession = .shared

    func usage(for credential: ClaudeCredential) async throws -> ClaudeUsageSnapshot {
        let data = try await fetch(credential)
        return try ClaudeUsageParser.snapshot(from: data)
    }

    private func fetch(_ credential: ClaudeCredential) async throws -> Data {
        var request: URLRequest
        switch credential {
        case .claudeCode(let token):
            request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        case .sessionKey(let key, let organizationId):
            let url = URL(string: "https://claude.ai/api/organizations/\(organizationId)/usage")!
            request = URLRequest(url: url)
            request.setValue("sessionKey=\(key)", forHTTPHeaderField: "Cookie")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("https://claude.ai", forHTTPHeaderField: "Referer")
        }
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeUsageError.malformedResponse }
        switch http.statusCode {
        case 200: return data
        case 401, 403: throw ClaudeUsageError.unauthorized
        default: throw ClaudeUsageError.http(http.statusCode)
        }
    }

    /// Lists the organizations a session key can see, so the account's id can
    /// be discovered instead of typed.
    func organizations(sessionKey key: String) async throws -> [(id: String, name: String)] {
        var request = URLRequest(url: URL(string: "https://claude.ai/api/organizations")!)
        request.setValue("sessionKey=\(key)", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://claude.ai", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeUsageError.malformedResponse }
        guard http.statusCode == 200 else {
            throw http.statusCode == 401 || http.statusCode == 403
                ? ClaudeUsageError.unauthorized : ClaudeUsageError.http(http.statusCode)
        }
        let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let id = entry["uuid"] as? String else { return nil }
            return (id, entry["name"] as? String ?? id)
        }
    }

    /// Opens a fresh five hour window by spending the smallest amount of the
    /// allowance that still counts: one token from the cheapest model.
    ///
    /// ponytail: only the OAuth credential can do this. A session-key account
    /// would need the whole claude.ai conversation dance (create, post,
    /// delete); the panel says so instead of pretending it works.
    func startSession(token: String) async throws {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        // Both headers are required: without anthropic-version the call is a
        // 400, and an OAuth token is only accepted for the CLI's own identity,
        // which is what the system block declares.
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "claude-haiku-4-5-20251001",
            "max_tokens": 1,
            "messages": [["role": "user", "content": "."]],
            "system": [["type": "text",
                        "text": "You are Claude Code, Anthropic's official CLI for Claude."]],
        ])
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeUsageError.malformedResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw http.statusCode == 401 || http.statusCode == 403
                ? ClaudeUsageError.unauthorized : ClaudeUsageError.http(http.statusCode)
        }
    }
}
