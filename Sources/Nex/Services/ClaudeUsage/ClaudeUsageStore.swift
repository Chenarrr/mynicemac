import AppKit
import Combine
import Foundation

/// One Claude account the panel tracks.
struct ClaudeAccount: Identifiable, Equatable, Codable {
    enum Kind: String, Codable {
        /// Reads the token Claude Code already holds. One per Mac.
        case claudeCode
        /// A pasted claude.ai session key, for any other account.
        case sessionKey
    }

    var id: String = UUID().uuidString
    var label: String
    var kind: Kind
    /// Only meaningful for `.sessionKey` accounts.
    var organizationId: String = ""
    /// Whether this account reopens its five hour window on its own.
    var autoStart: Bool = false
    /// Whether this account's percentage appears in the menu bar.
    var showsInMenuBar: Bool = true

    var supportsAutoStart: Bool { kind == .claudeCode }
}

/// Session keys are secrets, so they live in the keychain and never in
/// UserDefaults next to the rest of the account record.
enum ClaudeAccountSecrets {
    private static let service = "com.nex.app.claude-session-key"

    static func key(for accountId: String) -> String? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: accountId,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ] as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func setKey(_ key: String?, for accountId: String) {
        let query = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: accountId,
        ] as CFDictionary
        SecItemDelete(query)
        guard let key, !key.isEmpty else { return }
        SecItemAdd([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: accountId,
            kSecValueData: Data(key.utf8),
        ] as CFDictionary, nil)
    }
}

/// What the panel shows for one account.
struct ClaudeAccountState: Equatable {
    var snapshot: ClaudeUsageSnapshot?
    var error: String?
    /// True while a fetch is in flight and nothing has arrived yet.
    var isLoading: Bool = false
    /// Set when the last fetch failed but an older reading is still shown.
    var isStale: Bool = false
}

/// Where an account's five hour window stands, for the panel to say plainly.
enum ClaudeSessionPhase: Equatable {
    /// Counting down to its reset.
    case counting(resetsAt: Date)
    /// Five minutes or less left; the next one starts on its own at reset.
    case startingSoon(resetsAt: Date)
    case starting
    case started(at: Date)
    case failed(String)
}

/// Polls every account and, when asked, reopens a finished session window.
@MainActor
final class ClaudeUsageStore: ObservableObject {
    static let shared = ClaudeUsageStore()

    @Published private(set) var accounts: [ClaudeAccount] = []
    @Published private(set) var states: [String: ClaudeAccountState] = [:]
    @Published private(set) var phases: [String: ClaudeSessionPhase] = [:]
    /// One timer for the five minute warning and one for the reset itself,
    /// per account, so the next window starts on the minute rather than on
    /// whichever poll happens to come after it.
    private var resetTimers: [String: [DispatchWorkItem]] = [:]

    private var timer: Timer?
    private let client = ClaudeUsageClient()
    private let defaults = UserDefaults.standard
    /// Guards against a burst of auto-starts if a poll reports an unopened
    /// window twice before the first message lands.
    private var lastAutoStart: [String: Date] = [:]
    private var observingSession = false
    /// Per account: no request before this moment. Set by a 429 and grown
    /// on each one in a row, so a rate-limited account is left alone instead
    /// of being asked again every poll, which only extends the limit.
    private var notBefore: [String: Date] = [:]
    private var backoff: [String: TimeInterval] = [:]
    private var lastSuccess: [String: Date] = [:]

    private init() {
        accounts = Self.loadAccounts(from: defaults)
        // Auto-start is the point of the Claude Code account; switch it on
        // once for accounts made before it was the default.
        if !defaults.bool(forKey: DefaultsKey.claudeAutoStartDefaulted) {
            accounts = accounts.map { account in
                var account = account
                if account.supportsAutoStart { account.autoStart = true }
                return account
            }
            defaults.set(true, forKey: DefaultsKey.claudeAutoStartDefaulted)
            persist()
        }
    }

    // MARK: Accounts

    static func loadAccounts(from defaults: UserDefaults) -> [ClaudeAccount] {
        guard let data = defaults.data(forKey: DefaultsKey.claudeAccounts),
              let decoded = try? JSONDecoder().decode([ClaudeAccount].self, from: data) else { return [] }
        return decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        defaults.set(data, forKey: DefaultsKey.claudeAccounts)
    }

    func add(_ account: ClaudeAccount, sessionKey: String? = nil) {
        var account = account
        if account.supportsAutoStart { account.autoStart = true }
        accounts.append(account)
        if let sessionKey { ClaudeAccountSecrets.setKey(sessionKey, for: account.id) }
        persist()
        Task { await refresh(account) }
    }

    func update(_ account: ClaudeAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index] = account
        persist()
    }

    func remove(_ account: ClaudeAccount) {
        accounts.removeAll { $0.id == account.id }
        states[account.id] = nil
        ClaudeAccountSecrets.setKey(nil, for: account.id)
        persist()
    }

    /// Both reads can touch the keychain or spawn `security`, so they run off
    /// the main actor; the account record is a value copy, safe to carry over.
    nonisolated static func credential(for account: ClaudeAccount) -> ClaudeCredential? {
        switch account.kind {
        case .claudeCode:
            guard let token = ClaudeCodeCredentialReader.token() else { return nil }
            return .claudeCode(token: token)
        case .sessionKey:
            guard let key = ClaudeAccountSecrets.key(for: account.id) else { return nil }
            return .sessionKey(key: key, organizationId: account.organizationId)
        }
    }

    // MARK: Polling

    /// Seconds between polls. The usage numbers move slowly, so the default is
    /// gentle; the panel refreshes on open regardless.
    var interval: TimeInterval {
        // The endpoint rate-limits hard below a minute, and other apps reading
        // the same account share the budget.
        let stored = defaults.double(forKey: DefaultsKey.claudeRefreshInterval)
        return max(stored, 60)
    }

    func start() {
        stop()
        observeSessionIfNeeded()
        guard !accounts.isEmpty else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshAll() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Task { await refreshAll() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Waking the Mac and logging back in are the two moments a person looks
    /// at the panel expecting today's numbers, not last night's. Both refresh
    /// straight away. The keychain read is dialog-free, so this costs nothing
    /// but a cached token check.
    private func observeSessionIfNeeded() {
        guard !observingSession else { return }
        observingSession = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.screensDidWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.refreshAll() }
            }
        }
    }

    func refreshAll() async {
        for account in accounts { await refresh(account) }
    }

    /// For the panel opening: only accounts whose reading is older than a
    /// minute, so opening it repeatedly does not burn the rate limit.
    func refreshIfStale() async {
        let now = Date()
        for account in accounts where (lastSuccess[account.id].map { now.timeIntervalSince($0) > 60 } ?? true) {
            await refresh(account)
        }
    }

    func refresh(_ account: ClaudeAccount) async {
        if let wait = notBefore[account.id], Date() < wait { return }
        guard let credential = await Task.detached(operation: { Self.credential(for: account) }).value else {
            let message = account.kind == .claudeCode ? "Claude Code is not signed in" : "No session key"
            states[account.id] = ClaudeAccountState(
                snapshot: states[account.id]?.snapshot,
                error: message,
                isStale: states[account.id]?.snapshot != nil
            )
            return
        }
        var state = states[account.id] ?? ClaudeAccountState()
        state.isLoading = state.snapshot == nil
        states[account.id] = state

        do {
            let snapshot = try await client.usage(for: credential)
            states[account.id] = ClaudeAccountState(snapshot: snapshot, error: nil, isLoading: false, isStale: false)
            lastSuccess[account.id] = Date()
            backoff[account.id] = nil
            notBefore[account.id] = nil
            scheduleReset(account, snapshot: snapshot)
            await autoStartIfNeeded(account, snapshot: snapshot, credential: credential)
        } catch ClaudeUsageError.rateLimited(let retryAfter) {
            // Two minutes, doubling to a quarter hour, unless the server says.
            let next = retryAfter ?? min((backoff[account.id] ?? 60) * 2, 900)
            backoff[account.id] = next
            notBefore[account.id] = Date().addingTimeInterval(next)
            // The last reading stays up, marked as not fresh; no red error for
            // a limit that clears on its own.
            states[account.id] = ClaudeAccountState(snapshot: state.snapshot,
                                                    error: state.snapshot == nil ? ClaudeUsageError.rateLimited(retryAfter: nil).message : nil,
                                                    isLoading: false,
                                                    isStale: state.snapshot != nil)
        } catch {
            let message = (error as? ClaudeUsageError)?.message ?? "Offline"
            states[account.id] = ClaudeAccountState(snapshot: state.snapshot,
                                                    error: message,
                                                    isLoading: false,
                                                    isStale: state.snapshot != nil)
        }
    }

    // MARK: Auto start

    /// Reopens the five hour window as soon as the old one has rolled over, so
    /// the next window is already counting without a message being sent by
    /// hand. Skipped when the weekly allowance is spent, since the window
    /// would buy nothing.
    private func autoStartIfNeeded(_ account: ClaudeAccount,
                                   snapshot: ClaudeUsageSnapshot,
                                   credential: ClaudeCredential,
                                   now: Date = Date()) async {
        guard account.autoStart, case .claudeCode = credential else { return }
        guard ClaudeAutoStartPolicy.shouldStart(snapshot: snapshot, lastStart: lastAutoStart[account.id], now: now) else { return }
        await startWindow(account)
    }

    /// Opens the next five hour window: one minimal request with the Claude
    /// Code login, then a fresh reading so the new reset time shows at once.
    func startWindow(_ account: ClaudeAccount) async {
        guard account.supportsAutoStart else { return }
        if let last = lastAutoStart[account.id], Date().timeIntervalSince(last) < 60 { return }
        lastAutoStart[account.id] = Date()
        phases[account.id] = .starting
        guard let credential = await Task.detached(operation: { Self.credential(for: account) }).value,
              case .claudeCode(let token) = credential else {
            phases[account.id] = .failed("Claude Code is not signed in")
            return
        }
        do {
            try await client.startSession(token: token)
            phases[account.id] = .started(at: Date())
            notBefore[account.id] = nil
            if let snapshot = try? await client.usage(for: credential) {
                states[account.id] = ClaudeAccountState(snapshot: snapshot, error: nil, isLoading: false, isStale: false)
                lastSuccess[account.id] = Date()
                scheduleReset(account, snapshot: snapshot)
            }
            let until = states[account.id]?.snapshot?.session.resetsAt
            Notifier.post(title: "New Claude session started",
                          body: until.map { "\(account.label) · runs until \(Self.timeFormatter.string(from: $0))" }
                            ?? account.label)
        } catch {
            let message = (error as? ClaudeUsageError)?.message ?? "Could not start the session"
            phases[account.id] = .failed(message)
            Notifier.post(title: "Claude session did not start", body: "\(account.label) · \(message)")
        }
    }

    /// Arms the five minute warning and the start at the reset moment.
    private func scheduleReset(_ account: ClaudeAccount, snapshot: ClaudeUsageSnapshot) {
        resetTimers[account.id]?.forEach { $0.cancel() }
        resetTimers[account.id] = nil
        guard let resetsAt = snapshot.session.resetsAt, resetsAt > Date(),
              snapshot.session.percent(at: Date()) > 0 else {
            if case .starting = phases[account.id] { return }
            if case .started = phases[account.id] { return }
            phases[account.id] = nil
            return
        }
        let warnAt = resetsAt.addingTimeInterval(-5 * 60)
        phases[account.id] = warnAt <= Date() ? .startingSoon(resetsAt: resetsAt) : .counting(resetsAt: resetsAt)
        guard account.autoStart else { return }
        var items: [DispatchWorkItem] = []
        if warnAt > Date() {
            let warn = DispatchWorkItem { [weak self] in
                self?.phases[account.id] = .startingSoon(resetsAt: resetsAt)
                Notifier.post(title: "Claude session ends in 5 minutes",
                              body: "\(account.label) · Nex starts the next one at \(Self.timeFormatter.string(from: resetsAt))")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + warnAt.timeIntervalSinceNow, execute: warn)
            items.append(warn)
        }
        // A few seconds past the reset, so the server agrees the old window
        // has closed.
        let start = DispatchWorkItem { [weak self] in
            guard let self, let current = self.accounts.first(where: { $0.id == account.id }),
                  current.autoStart else { return }
            Task { await self.startWindow(current) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + resetsAt.timeIntervalSinceNow + 5, execute: start)
        items.append(start)
        resetTimers[account.id] = items
    }

    /// Sample account and reading for `--snapshot`, so the design can be
    /// reviewed without a network call. Never used by the running app.
    func loadSnapshotPreview() {
        let account = ClaudeAccount(label: "Claude Code", kind: .claudeCode, autoStart: true)
        accounts = [account]
        let now = Date()
        states[account.id] = ClaudeAccountState(snapshot: ClaudeUsageSnapshot(
            session: ClaudeUsageWindow(percent: 49, resetsAt: now.addingTimeInterval(2 * 3600 + 14 * 60), isActive: true),
            weekly: ClaudeUsageWindow(percent: 31, resetsAt: now.addingTimeInterval(3 * 86_400), isActive: true),
            models: [ClaudeModelUsage(name: "Opus", percent: 62, resetsAt: now.addingTimeInterval(3 * 86_400))],
            fetchedAt: now))
        phases[account.id] = .counting(resetsAt: now.addingTimeInterval(2 * 3600 + 14 * 60))
    }

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

}
