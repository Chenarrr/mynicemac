import Foundation

/// How Nex plugs into Claude Code: command hooks in ~/.claude/settings.json
/// that pipe each event through curl to a Unix socket in a folder only this
/// user can open, so no other account on the Mac can stand in for Nex and
/// answer a permission request. Nex's own entries are known by the marker
/// in their command, so they can be added and removed without touching any
/// hook the person wrote.
enum AgentHookSupport {
    static let path = "/nex-hook"
    static let marker = "nex-hook"

    /// The events Nex listens to, and how long Claude Code waits for each.
    /// A permission waits for a click; the rest only report.
    static let events: [(name: String, timeout: Int)] = [
        ("SessionStart", 5), ("UserPromptSubmit", 5), ("PreToolUse", 5), ("PermissionRequest", 120),
        ("Notification", 5), ("Stop", 5), ("SessionEnd", 5),
    ]

    /// The hook's command: the event on stdin goes to Nex, Nex's answer
    /// comes back on stdout. With Nex quit, curl fails quietly and Claude
    /// Code carries on as if there were no hook.
    static func command(socket: String, token: String, timeout: Int) -> String {
        "curl -s --max-time \(timeout) --unix-socket '\(socket)' -H 'X-Nex-Token: \(token)' --data-binary @- http://localhost\(path)"
    }

    static func isNexHandler(_ handler: Any) -> Bool {
        guard let handler = handler as? [String: Any] else { return false }
        if let command = handler["command"] as? String { return command.contains("--unix-socket") && command.hasSuffix(path) }
        // The first version posted over HTTP to a loopback port.
        if let url = handler["url"] as? String { return url.hasPrefix("http://127.0.0.1:") && url.hasSuffix(path) }
        return false
    }

    /// The settings with Nex's hooks removed, every other hook kept, and
    /// groups or events left empty by that removal dropped.
    static func removing(from settings: [String: Any]) -> [String: Any] {
        var settings = settings
        guard var hooks = settings["hooks"] as? [String: Any] else { return settings }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let kept: [[String: Any]] = groups.compactMap { group in
                var group = group
                let handlers = (group["hooks"] as? [Any]) ?? []
                let others = handlers.filter { !isNexHandler($0) }
                if others.count == handlers.count { return group }
                guard !others.isEmpty else { return nil }
                group["hooks"] = others
                return group
            }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        return settings
    }

    /// The settings with Nex's hooks added once, after any already there.
    static func installing(into settings: [String: Any], socket: String, token: String) -> [String: Any] {
        var settings = removing(from: settings)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events {
            var groups = hooks[event.name] as? [[String: Any]] ?? []
            groups.append([
                "matcher": "*",
                "hooks": [[
                    "type": "command",
                    "command": command(socket: socket, token: token, timeout: event.timeout),
                    "timeout": event.timeout + 5,
                ] as [String: Any]],
            ])
            hooks[event.name] = groups
        }
        settings["hooks"] = hooks
        return settings
    }

    static func isInstalled(in settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { value in
            ((value as? [[String: Any]]) ?? []).contains { group in
                ((group["hooks"] as? [Any]) ?? []).contains(where: isNexHandler)
            }
        }
    }

    /// A short line for what a tool is doing: the command, or the file.
    static func summary(tool: String, input: [String: Any]) -> String {
        if let command = input["command"] as? String { return command }
        for key in ["file_path", "notebook_path", "path"] {
            if let path = input[key] as? String { return "\(tool) \((path as NSString).lastPathComponent)" }
        }
        if let pattern = input["pattern"] as? String { return "\(tool) \(pattern)" }
        if let url = input["url"] as? String { return "\(tool) \(url)" }
        return tool
    }

    /// Everything a request would run, in full, for the person to read
    /// before allowing it: the whole command, the whole path, or the input.
    static func detail(tool: String, input: [String: Any]) -> String {
        if let command = input["command"] as? String { return command }
        for key in ["file_path", "notebook_path", "path"] {
            if let path = input[key] as? String { return path }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]) else { return tool }
        return String(decoding: data, as: UTF8.self)
    }

    /// The suggestions Nex can show in full: allow rules and a mode change.
    /// Anything else Claude Code suggests is never sent with "Always".
    static func shown(_ suggestions: [Any]) -> [Any] {
        suggestions.filter { suggestion in
            guard let suggestion = suggestion as? [String: Any], let type = suggestion["type"] as? String else { return false }
            return (type == "addRules" && suggestion["behavior"] as? String ?? "allow" == "allow") || type == "setMode"
        }
    }

    /// The rules "Always" would add, as Claude Code writes them: Bash(npm test).
    static func rules(in suggestions: [Any]) -> [String] {
        shown(suggestions).flatMap { suggestion -> [String] in
            guard let suggestion = suggestion as? [String: Any] else { return [] }
            if let rules = suggestion["rules"] as? [[String: Any]] {
                return rules.compactMap { rule in
                    guard let tool = rule["toolName"] as? String else { return nil }
                    return (rule["ruleContent"] as? String).map { "\(tool)(\($0))" } ?? tool
                }
            }
            if let mode = suggestion["mode"] as? String { return ["mode: \(mode)"] }
            return []
        }
    }

    /// The answer to a permission request. "Always" also applies the rules
    /// Claude Code itself suggested for this request.
    static func permissionDecision(allow: Bool, always suggestions: [Any]? = nil) -> [String: Any] {
        var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if allow, let suggestions, !suggestions.isEmpty { decision["updatedPermissions"] = suggestions }
        if !allow { decision["message"] = "Denied from the Nex notch." }
        return ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
    }
}
