import AppKit
import Network
import SwiftUI

/// Claude Code, live: every session on this Mac, what it is doing, and its
/// permission requests answered from the notch.
///
/// Claude Code's hooks hand each event to a small server Nex runs on a Unix
/// socket in a folder only this user can open, guarded by a token written
/// beside the hooks. No other account on the Mac can reach it or pose as it.
/// A permission request is held open until Allow, Deny or Terminal is
/// clicked, or until it falls back to the terminal by itself. With Nex
/// quit, Claude Code asks in the terminal as it always did.
@MainActor
final class AgentBridge: ObservableObject {
    static let shared = AgentBridge()

    struct Session: Identifiable, Equatable {
        enum State: Equatable { case idle, working, needsYou, done }
        let id: String
        var project: String
        var state: State
        var activity: String
        var updated: Date
        /// The last few tools it ran, oldest first; the last one is still
        /// running while the session works.
        var steps: [Step] = []

        struct Step: Equatable {
            var tool: String
            var done: Bool
        }
    }

    struct Approval: Identifiable {
        let id = UUID()
        let session: String
        let project: String
        let tool: String
        let summary: String
        /// The whole command or path, never cut short.
        let detail: String
        let suggestions: [Any]
        /// What "Always" would add, word for word.
        var rules: [String] { AgentHookSupport.rules(in: suggestions) }
        let respond: (Data) -> Void
    }

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var approvals: [Approval] = []
    @Published private(set) var listening = false
    @Published private(set) var problem: String?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.nex.agent-bridge")
    /// The terminal takes over a request nobody answered here in time,
    /// shortly before Claude Code itself would give up on the hook.
    private static let answerWindow: TimeInterval = 110

    private init() {}

    var isEnabled: Bool {
        AppFeature.notch.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.agentBridgeEnabled)
    }

    /// ~/Library/Application Support/Nex/agent.sock, in a folder set to 0700.
    static var socketPath: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent(Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true ? "Nex Dev" : "Nex",
                                                    isDirectory: true)
        return folder.appendingPathComponent("agent.sock").path
    }

    static var token: String {
        if let token = UserDefaults.standard.string(forKey: DefaultsKey.agentBridgeToken), token.count >= 32 { return token }
        let token = UUID().uuidString + UUID().uuidString
        UserDefaults.standard.set(token, forKey: DefaultsKey.agentBridgeToken)
        return token
    }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        isEnabled ? start() : stop()
    }

    private func start() {
        guard listener == nil else { return }
        let path = Self.socketPath
        let folder = (path as NSString).deletingLastPathComponent
        let manager = FileManager.default
        try? manager.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        // A socket left by a Nex that did not quit cleanly.
        try? manager.removeItem(atPath: path)
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .unix(path: path)
        do {
            let listener = try NWListener(using: parameters)
            let token = Self.token
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection, token: token)
            }
            listener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        switch state {
                        case .ready: self?.listening = true; self?.problem = nil
                        case .failed(let error):
                            self?.listening = false
                            self?.problem = "Could not listen for Claude Code: \(error.localizedDescription)"
                            self?.listener = nil
                        case .cancelled: self?.listening = false
                        default: break
                        }
                    }
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            problem = error.localizedDescription
        }
    }

    private func stop() {
        if listener != nil { try? FileManager.default.removeItem(atPath: Self.socketPath) }
        listener?.cancel()
        listener = nil
        listening = false
        for approval in approvals { approval.respond(Data("{}".utf8)) }
        approvals = []
        sessions = []
    }

    // MARK: - Connecting Claude Code

    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    static func readSettings() -> [String: Any]? {
        guard let data = try? Data(contentsOf: settingsURL) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    var isConnected: Bool { Self.readSettings().map(AgentHookSupport.isInstalled) ?? false }

    /// Adds Nex's hooks to ~/.claude/settings.json, after a copy of the file
    /// as it was is kept beside it. A file that does not parse is left alone.
    func connect() {
        guard let settings = Self.readSettings() else {
            problem = "~/.claude/settings.json is not valid JSON, so Nex left it alone."
            return
        }
        write(AgentHookSupport.installing(into: settings, socket: Self.socketPath, token: Self.token))
        UserDefaults.standard.set(true, forKey: DefaultsKey.agentBridgeEnabled)
        syncWithPreferences()
        objectWillChange.send()
    }

    func disconnect() {
        if let settings = Self.readSettings() { write(AgentHookSupport.removing(from: settings)) }
        UserDefaults.standard.set(false, forKey: DefaultsKey.agentBridgeEnabled)
        syncWithPreferences()
        objectWillChange.send()
    }

    private func write(_ settings: [String: Any]) {
        let url = Self.settingsURL
        let manager = FileManager.default
        try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if manager.fileExists(atPath: url.path) {
            let backup = url.deletingLastPathComponent().appendingPathComponent("settings.json.nex-backup")
            try? manager.removeItem(at: backup)
            try? manager.copyItem(at: url, to: backup)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: settings,
                                                     options: [.prettyPrinted, .withoutEscapingSlashes]) else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            problem = "Could not write ~/.claude/settings.json: \(error.localizedDescription)"
        }
    }

    // MARK: - Answers

    func answer(_ approval: Approval, allow: Bool, always: Bool = false) {
        let decision = AgentHookSupport.permissionDecision(allow: allow,
                                                           always: always ? AgentHookSupport.shown(approval.suggestions) : nil)
        finish(approval, with: (try? JSONSerialization.data(withJSONObject: decision)) ?? Data("{}".utf8))
        NexHaptic.align()
        if allow { PipBrain.shared.react(.happy, for: 1.2) }
    }

    /// Hands the question back to Claude Code's own prompt in the terminal.
    func answerInTerminal(_ approval: Approval) {
        finish(approval, with: Data("{}".utf8))
    }

    private func finish(_ approval: Approval, with data: Data) {
        guard approvals.contains(where: { $0.id == approval.id }) else { return }
        approvals.removeAll { $0.id == approval.id }
        approval.respond(data)
        update(approval.session) { $0.state = .working }
    }

    // MARK: - Events

    private func handle(_ event: [String: Any], respond: @escaping (Data) -> Void) {
        let empty = Data("{}".utf8)
        guard let name = event["hook_event_name"] as? String, let id = event["session_id"] as? String else {
            return respond(empty)
        }
        let cwd = event["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "Claude Code" : (cwd as NSString).lastPathComponent
        let tool = event["tool_name"] as? String ?? ""
        let input = event["tool_input"] as? [String: Any] ?? [:]

        switch name {
        case "SessionStart":
            upsert(id, project: project) { $0.state = .idle; $0.activity = "Ready" }
        case "UserPromptSubmit":
            let prompt = (event["prompt"] as? String ?? "").prefix(80)
            upsert(id, project: project) { $0.state = .working; $0.activity = String(prompt); $0.steps = [] }
        case "PreToolUse":
            upsert(id, project: project) {
                $0.state = .working
                $0.activity = AgentHookSupport.summary(tool: tool, input: input)
                // An MCP tool's own name, not its server's prefix.
                let name = tool.components(separatedBy: "__").last ?? tool
                $0.steps = Array(($0.steps.map { AgentBridge.Session.Step(tool: $0.tool, done: true) }
                    + [AgentBridge.Session.Step(tool: name, done: false)]).suffix(6))
            }
        case "PermissionRequest":
            let approval = Approval(session: id, project: project, tool: tool,
                                    summary: AgentHookSupport.summary(tool: tool, input: input),
                                    detail: AgentHookSupport.detail(tool: tool, input: input),
                                    suggestions: event["permission_suggestions"] as? [Any] ?? [], respond: respond)
            upsert(id, project: project) { $0.state = .needsYou; $0.activity = approval.summary }
            approvals.append(approval)
            needsYou(project: project)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerWindow) { [weak self] in
                self?.answerInTerminal(approval)
            }
            return
        case "Notification":
            let kind = event["notification_type"] as? String ?? ""
            if kind == "idle_prompt" || kind == "agent_needs_input" || kind == "elicitation_dialog" {
                upsert(id, project: project) { $0.state = .needsYou; $0.activity = event["message"] as? String ?? "Waiting for you" }
                needsYou(project: project)
            }
        case "Stop":
            guard event["stop_hook_active"] as? Bool != true else { break }
            upsert(id, project: project) {
                $0.state = .done
                $0.activity = "Finished"
                $0.steps = $0.steps.map { AgentBridge.Session.Step(tool: $0.tool, done: true) }
            }
            if UserDefaults.standard.object(forKey: DefaultsKey.notchMomentAgents) as? Bool ?? true {
                PipBrain.shared.react(.happy, for: 2.5, sound: .happy)
                NotchService.shared.flash(NotchHUD(kind: .note(symbol: "checkmark.circle.fill", warn: false),
                                                   text: "\(project) done"), duration: 3)
            }
        case "SessionEnd":
            sessions.removeAll { $0.id == id }
        default:
            break
        }
        respond(empty)
    }

    private func needsYou(project: String) {
        PipBrain.shared.react(.alert, for: 3, sound: .alert)
        let notch = NotchService.shared
        if UserDefaults.standard.object(forKey: DefaultsKey.agentBridgeOpensNotch) as? Bool ?? true,
           notch.modules.contains(.agents) {
            notch.select(.agents)
            notch.expand()
        } else {
            notch.flash(NotchHUD(kind: .note(symbol: "hand.raised.fill", warn: true), text: "\(project) needs you"), duration: 4)
        }
    }

    private func upsert(_ id: String, project: String, _ change: (inout Session) -> Void) {
        var session = sessions.first { $0.id == id } ?? Session(id: id, project: project, state: .idle, activity: "", updated: Date())
        change(&session)
        session.updated = Date()
        withAnimation(AppAppearanceController.shared.motion.spring) {
            if let index = sessions.firstIndex(where: { $0.id == id }) { sessions[index] = session } else { sessions.insert(session, at: 0) }
        }
    }

    private func update(_ id: String, _ change: (inout Session) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[index])
    }

    var working: Int { sessions.filter { $0.state == .working }.count }

    /// Three sessions and a waiting request, for `--snapshot` renders only.
    func loadSnapshotPreview() {
        let now = Date()
        typealias Step = Session.Step
        sessions = [
            Session(id: "a", project: "nex", state: .needsYou, activity: "./build.sh --dev", updated: now.addingTimeInterval(-40),
                    steps: [Step(tool: "Read", done: true), Step(tool: "Edit", done: true), Step(tool: "Bash", done: false)]),
            Session(id: "b", project: "website", state: .working, activity: "Edit Hero.tsx", updated: now.addingTimeInterval(-6),
                    steps: [Step(tool: "Grep", done: true), Step(tool: "Edit", done: false)]),
            Session(id: "c", project: "api", state: .done, activity: "Finished", updated: now.addingTimeInterval(-600),
                    steps: [Step(tool: "Read", done: true), Step(tool: "Bash", done: true)]),
        ]
        approvals = [Approval(session: "a", project: "nex", tool: "Bash", summary: "./build.sh --dev",
                              detail: "./build.sh --dev && open \"build/stage/Nex (Developer).app\"",
                              suggestions: [["type": "addRules", "behavior": "allow",
                                             "rules": [["toolName": "Bash", "ruleContent": "./build.sh --dev"]]]],
                              respond: { _ in })]
    }

    // MARK: - HTTP

    /// A deliberately small HTTP/1.1 reader: one POST per connection, a
    /// token header, a body of at most 2 MB, then the connection closes.
    nonisolated private func accept(_ connection: NWConnection, token: String) {
        connection.start(queue: queue)
        receive(connection, buffer: Data(), token: token)
    }

    nonisolated private func receive(_ connection: NWConnection, buffer: Data, token: String) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let data { buffer.append(data) }
            guard buffer.count < 2_000_000, error == nil else { return Self.reply(connection, status: 413, body: Data()) }
            guard let split = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                return complete ? connection.cancel() : self.receive(connection, buffer: buffer, token: token)
            }
            let head = String(decoding: buffer[..<split.lowerBound], as: UTF8.self)
            var headers: [String: String] = [:]
            for line in head.split(separator: "\r\n").dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            let length = Int(headers["content-length"] ?? "") ?? 0
            let body = buffer[split.upperBound...]
            if body.count < length, !complete { return self.receive(connection, buffer: buffer, token: token) }
            guard head.hasPrefix("POST \(AgentHookSupport.path) "), headers["x-nex-token"] == token else {
                return Self.reply(connection, status: 403, body: Data())
            }
            guard let event = (try? JSONSerialization.jsonObject(with: Data(body.prefix(length)))) as? [String: Any] else {
                return Self.reply(connection, status: 400, body: Data())
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.handle(event) { reply in Self.reply(connection, status: 200, body: reply) }
                }
            }
        }
    }

    nonisolated private static func reply(_ connection: NWConnection, status: Int, body: Data) {
        let reason = [200: "OK", 400: "Bad Request", 403: "Forbidden", 413: "Too Large"][status] ?? "Error"
        var data = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        data.append(body)
        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
    }
}
