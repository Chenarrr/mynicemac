import Foundation

/// How Nex plugs into Claude Code: HTTP hooks in ~/.claude/settings.json
/// that post each event to Nex on this Mac. Nex's own entries are known by
/// their URL path, so they can be added and removed without touching any
/// hook the person wrote.
enum AgentHookSupport {
    static let path = "/nex-hook"

    /// The events Nex listens to, and how long Claude Code waits for each.
    /// A permission waits for a click; the rest only report.
    static let events: [(name: String, timeout: Int)] = [
        ("SessionStart", 5), ("UserPromptSubmit", 5), ("PreToolUse", 5), ("PermissionRequest", 120),
        ("Notification", 5), ("Stop", 5), ("SessionEnd", 5),
    ]

    static func url(port: Int) -> String { "http://127.0.0.1:\(port)\(path)" }

    static func isNexHandler(_ handler: Any) -> Bool {
        guard let handler = handler as? [String: Any], let url = handler["url"] as? String else { return false }
        return url.hasPrefix("http://127.0.0.1:") && url.hasSuffix(path)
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
    static func installing(into settings: [String: Any], port: Int, token: String) -> [String: Any] {
        var settings = removing(from: settings)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events {
            var groups = hooks[event.name] as? [[String: Any]] ?? []
            groups.append([
                "matcher": "*",
                "hooks": [[
                    "type": "http",
                    "url": url(port: port),
                    "timeout": event.timeout,
                    "headers": ["X-Nex-Token": token],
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

    /// The answer to a permission request. "Always" also applies the rules
    /// Claude Code itself suggested for this request.
    static func permissionDecision(allow: Bool, always suggestions: [Any]? = nil) -> [String: Any] {
        var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if allow, let suggestions, !suggestions.isEmpty { decision["updatedPermissions"] = suggestions }
        if !allow { decision["message"] = "Denied from the Nex notch." }
        return ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
    }
}
