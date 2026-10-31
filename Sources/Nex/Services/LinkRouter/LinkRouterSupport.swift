import Foundation

/// One rule: links matching the pattern (and, when set, clicked in one app)
/// open in one browser.
struct LinkRule: Codable, Hashable, Identifiable {
    var id = UUID()
    /// A host, with or without a path: "figma.com" also covers
    /// "www.figma.com"; "github.com/work" only that part of the site.
    var pattern: String
    /// The app the link was clicked in, by bundle identifier; nil for any.
    var sourceApp: String?
    /// The browser it opens in, by bundle identifier.
    var browser: String
}

/// The router's decisions, kept pure: which rule a link meets, if any.
enum LinkRouterSupport {
    static func load(_ defaults: UserDefaults = .standard) -> [LinkRule] {
        guard let data = defaults.string(forKey: DefaultsKey.linkRouterRules)?.data(using: .utf8),
              let rules = try? JSONDecoder().decode([LinkRule].self, from: data) else { return [] }
        return rules
    }

    static func save(_ rules: [LinkRule], _ defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: DefaultsKey.linkRouterRules)
    }

    static func matches(_ rule: LinkRule, url: URL, source: String?) -> Bool {
        if let app = rule.sourceApp, !app.isEmpty, app != source { return false }
        let pattern = rule.pattern.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        guard !pattern.isEmpty else { return rule.sourceApp != nil }
        guard let host = url.host?.lowercased() else { return false }
        let parts = pattern.split(separator: "/", maxSplits: 1).map(String.init)
        let wantedHost = parts[0].hasPrefix("*.") ? String(parts[0].dropFirst(2)) : parts[0]
        guard host == wantedHost || host.hasSuffix("." + wantedHost) else { return false }
        guard parts.count > 1 else { return true }
        return url.path.lowercased().hasPrefix("/" + parts[1])
    }

    /// The browser the first matching rule names, if any.
    static func browser(for url: URL, source: String?, rules: [LinkRule]) -> String? {
        rules.first { matches($0, url: url, source: source) }?.browser
    }
}
