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
/// Claude Code writes that item with the `security` command line tool, and the
/// same tool reads it back with no password dialog. Asking the keychain API in
/// process would raise one (the item is not ours), so that path is only a
/// fallback, tried at most once per launch. The panel polls as often as every
/// 15 seconds (`ClaudeUsageStore.interval`); the token is read once and reused
/// until it expires, so a poll does not spawn a process. Once it has expired
/// the next poll reads again on its own — Claude Code renews the token in
/// place, and nobody has to press anything.
enum ClaudeCodeCredentialReader {
    static let service = "Claude Code-credentials"

    /// Re-read this long before the token actually expires, so a poll never
    /// spends its round trip on a token that dies in flight.
    private static let expiryMargin: TimeInterval = 60

    /// The dialog-free read. A stored property so the cache around it can be
    /// exercised without a keychain.
    static var keychainRead: () -> (token: String, expiresAt: Date?)? = readKeychain

    /// The in-process read, used only when `keychainRead` comes back empty.
    /// This is the one that can raise the password dialog. Injected by tests.
    static var fallbackRead: () -> (token: String, expiresAt: Date?)? = readKeychainInProcess

    /// Set once the fallback has been tried this launch, whatever it returned:
    /// a declined dialog is not asked again until the app next opens. Tests
    /// reset it directly; so does `forgetCachedToken()`.
    static var fallbackTriedThisLaunch = false

    private static let lock = NSLock()
    private static var cachedToken: String?
    private static var cachedUntil: Date?

    static func token(now: Date = Date()) -> String? {
        lock.lock()
        defer { lock.unlock() }

        if let token = cachedToken, let until = cachedUntil, now < until {
            return token
        }
        cachedToken = nil
        cachedUntil = nil

        var read = keychainRead()
        if read == nil, !fallbackTriedThisLaunch {
            fallbackTriedThisLaunch = true
            read = fallbackRead()
        }
        // An expired token would only earn a 401; skip the round trip and let
        // the next poll read again, by which time Claude Code may have renewed it.
        guard let read, let expiresAt = read.expiresAt,
              expiresAt > now.addingTimeInterval(expiryMargin) else { return nil }
        cachedToken = read.token
        cachedUntil = expiresAt.addingTimeInterval(-expiryMargin)
        return read.token
    }

    /// Drops the cache so the next poll reads the keychain again, and lets the
    /// fallback try once more. Used when the person has just signed into
    /// Claude Code and wants the panel to notice.
    static func forgetCachedToken() {
        lock.lock()
        defer { lock.unlock() }
        cachedToken = nil
        cachedUntil = nil
        fallbackTriedThisLaunch = false
    }

    /// `security find-generic-password -w` prints the item's data and nothing
    /// else on success; a missing item is a nonzero exit.
    private static func readKeychain() -> (token: String, expiresAt: Date?)? {
        let result = Shell.run("/usr/bin/security", ["find-generic-password", "-s", service, "-w"])
        guard result.status == 0 else { return nil }
        return parse(Data(result.output.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
    }

    private static func readKeychainInProcess() -> (token: String, expiresAt: Date?)? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ] as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return parse(data)
    }

    private static func parse(_ data: Data) -> (token: String, expiresAt: Date?)? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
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
        case 429:
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw ClaudeUsageError.rateLimited(retryAfter: retry)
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
