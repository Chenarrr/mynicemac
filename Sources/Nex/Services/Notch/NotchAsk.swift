import AppKit
import Security

/// Ask Claude from the notch: a question typed (or summoned with a
/// shortcut) streams its answer into the open notch, a few words at a time.
/// It talks to the Claude API with the person's own key, kept in the
/// keychain; there is no account here and nothing else leaves the Mac.
///
/// ponytail: one plain-text conversation, kept until cleared or quit; add
/// saved threads when someone asks for them.
@MainActor
final class NotchAsk: ObservableObject {
    static let shared = NotchAsk()

    struct Turn: Identifiable, Equatable {
        enum Role: String { case user, assistant }
        let id = UUID()
        let role: Role
        var text: String
        /// A line under the answer: declined, cut short, failed.
        var note: String?
    }

    @Published private(set) var turns: [Turn] = []
    @Published private(set) var isStreaming = false
    @Published private(set) var hasKey = AskKeychain.read() != nil
    /// Bumped to put the caret in the question field.
    @Published private(set) var focusRequest = 0

    private var task: Task<Void, Never>?
    private let hotkey = QuickToolHotkey(id: 90)
    @Published private(set) var shortcutRegistrationFailed = false

    private init() {
        hotkey.onPress = { NotchService.shared.openAsk() }
    }

    // MARK: Shortcut

    func syncWithPreferences(notchRunning: Bool) {
        let enabled = notchRunning && UserDefaults.standard.bool(forKey: DefaultsKey.notchAskShortcutEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.notchAskShortcut, fallback: .askClaudeDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut)
        if !notchRunning { stop() }
    }

    func requestFocus() { focusRequest &+= 1 }

    // MARK: Key

    /// Saves the key, or removes it when empty.
    func saveKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        AskKeychain.write(trimmed.isEmpty ? nil : trimmed)
        hasKey = AskKeychain.read() != nil
    }

    // MARK: Conversation

    func ask(_ question: String) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        guard let key = AskKeychain.read() else {
            hasKey = false
            return
        }
        turns.append(Turn(role: .user, text: text))
        turns.append(Turn(role: .assistant, text: ""))
        let history = ClaudeStream.history(turns.dropLast().map { (role: $0.role.rawValue, text: $0.text) })

        var request = URLRequest(url: ClaudeStream.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(ClaudeStream.apiVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue(ClaudeStream.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        request.httpBody = ClaudeStream.body(history: history)

        isStreaming = true
        task = Task { [weak self] in
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else {
                    var body = Data()
                    for try await byte in bytes {
                        body.append(byte)
                        if body.count > 64 * 1024 { break }
                    }
                    self?.finish(note: ClaudeStream.errorMessage(status: status, body: body))
                    return
                }
                for try await line in bytes.lines {
                    guard let self, let event = ClaudeStream.event(fromDataLine: line) else { continue }
                    self.apply(event)
                }
                self?.finish(note: nil)
            } catch is CancellationError {
                self?.finish(note: nil)
            } catch let error as URLError where error.code == .cancelled {
                self?.finish(note: nil)
            } catch {
                self?.finish(note: "Could not reach Claude: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if isStreaming { finish(note: nil) }
    }

    func clear() {
        stop()
        turns.removeAll()
    }

    private func apply(_ event: ClaudeStreamEvent) {
        guard let index = turns.indices.last, turns[index].role == .assistant else { return }
        switch event {
        case let .text(chunk):
            turns[index].text += chunk
        case let .stop(reason):
            switch reason {
            case "refusal": turns[index].note = "Claude declined to answer this."
            case "max_tokens": turns[index].note = "The answer was cut short."
            default: break
            }
        case let .error(message):
            turns[index].note = message
        case .fallback, .other:
            break
        }
    }

    private func finish(note: String?) {
        if let note, let index = turns.indices.last, turns[index].role == .assistant {
            turns[index].note = note
        }
        isStreaming = false
        task = nil
    }
}

/// The API key's one keychain item, apart from every other secret Nex keeps.
enum AskKeychain {
    private static var service: String { (Bundle.main.bundleIdentifier ?? "com.nex.app") + ".ask" }
    private static let account = "anthropic-api-key"

    static func read() -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { return nil }
        return key
    }

    static func write(_ key: String?) {
        let base: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let key else { return }
        var attributes = base
        attributes[kSecValueData] = Data(key.utf8)
        attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
