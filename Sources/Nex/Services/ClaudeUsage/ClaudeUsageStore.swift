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

/// Polls every account and, when asked, reopens a finished session window.
@MainActor
final class ClaudeUsageStore: ObservableObject {
    static let shared = ClaudeUsageStore()

    @Published private(set) var accounts: [ClaudeAccount] = []
    @Published private(set) var states: [String: ClaudeAccountState] = [:]

    private var timer: Timer?
    private let client = ClaudeUsageClient()
    private let defaults = UserDefaults.standard
    /// Guards against a burst of auto-starts if a poll reports an unopened
    /// window twice before the first message lands.
    private var lastAutoStart: [String: Date] = [:]
    private var observingSession = false

    private init() { accounts = Self.loadAccounts(from: defaults) }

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

    func credential(for account: ClaudeAccount) -> ClaudeCredential? {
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
        let stored = defaults.double(forKey: DefaultsKey.claudeRefreshInterval)
        return stored >= 15 ? stored : 60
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
    /// straight away; whether that reaches the keychain is still the cadence's
    /// call, so this adds no extra password dialogs.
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

    private static let dueFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    func refreshAll() async {
        for account in accounts { await refresh(account) }
    }

    func refresh(_ account: ClaudeAccount) async {
        guard let credential = credential(for: account) else {
            let message: String
            if account.kind != .claudeCode {
                message = "No session key"
            } else if ClaudeCodeCredentialReader.declinedThisLaunch {
                message = "Keychain access was declined · press ↻ or reopen Nex to ask again"
            } else if ClaudeCodeCredentialReader.keychainIsManual {
                message = "Keychain asked only on ↻ · press it to read now"
            } else if let due = ClaudeCodeCredentialReader.nextKeychainRead() {
                // The month is not up: not an error, just the local numbers
                // until the next ask — or until the person presses refresh.
                message = "Keychain next asked \(Self.dueFormatter.string(from: due)) · press ↻ to ask now"
            } else {
                message = "Claude Code is not signed in"
            }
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
            await autoStartIfNeeded(account, snapshot: snapshot, credential: credential)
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
        guard account.autoStart, case .claudeCode(let token) = credential else { return }
        guard ClaudeAutoStartPolicy.shouldStart(snapshot: snapshot, lastStart: lastAutoStart[account.id], now: now) else { return }
        lastAutoStart[account.id] = now
        do {
            try await client.startSession(token: token)
            if let snapshot = try? await client.usage(for: credential) {
                states[account.id] = ClaudeAccountState(snapshot: snapshot, error: nil, isLoading: false, isStale: false)
            }
        } catch {
            let message = (error as? ClaudeUsageError)?.message ?? "Could not start session"
            var state = states[account.id] ?? ClaudeAccountState()
            state.error = message
            states[account.id] = state
        }
    }

}
