import Foundation

/// Where the passwords come from. Bitwarden's two clouds and a self-hosted
/// Vaultwarden speak the same protocol and share the vault code; 1Password is
/// read through its own command line tool; Apple's Passwords app has no API
/// for other apps, so it is only opened. Raw values are stored, so cases can
/// be added but never renamed.
enum PasswordsSource: String, CaseIterable, Identifiable {
    case bitwarden, bitwardenEU, selfHosted, onePassword, apple

    var id: String { rawValue }

    var usesBitwarden: Bool {
        switch self {
        case .bitwarden, .bitwardenEU, .selfHosted: true
        case .onePassword, .apple: false
        }
    }

    /// The server a cloud source always uses; nil for one the person types.
    var fixedServer: String? {
        switch self {
        case .bitwarden: "https://vault.bitwarden.com"
        case .bitwardenEU: "https://vault.bitwarden.eu"
        case .selfHosted, .onePassword, .apple: nil
        }
    }

    /// The stored choice, or, before there was one, what the saved server
    /// says: a server that is not Bitwarden's is self-hosted.
    static func current(defaults: UserDefaults = .standard) -> PasswordsSource {
        if let raw = defaults.string(forKey: DefaultsKey.passwordsSource),
           let stored = PasswordsSource(rawValue: raw) {
            return stored
        }
        return inferred(fromServer: defaults.string(forKey: DefaultsKey.passwordsServerURL) ?? "")
    }

    static func inferred(fromServer text: String) -> PasswordsSource {
        let host = PasswordsServer(text: text)?.base.host?.lowercased() ?? ""
        if text.trimmingCharacters(in: .whitespaces).isEmpty || host.hasSuffix("bitwarden.com") { return .bitwarden }
        if host.hasSuffix("bitwarden.eu") { return .bitwardenEU }
        return .selfHosted
    }
}

/// Reads `op item list --format json`: one entry per login, with the
/// username in `additional_information` and the sites in `urls`. Secrets are
/// not in the list; they are asked for one item at a time when used.
enum OnePasswordParser {
    static func items(from data: Data) -> [PasswordItem] {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard let id = entry["id"] as? String else { return nil }
            let urls = (entry["urls"] as? [[String: Any]] ?? []).compactMap { $0["href"] as? String }
            return PasswordItem(id: id,
                                name: entry["title"] as? String ?? "",
                                username: entry["additional_information"] as? String ?? "",
                                password: "",
                                totp: nil,
                                uris: urls.map { PasswordURI(uri: $0, match: nil) },
                                folderID: (entry["vault"] as? [String: Any])?["id"] as? String,
                                favorite: entry["favorite"] as? Bool ?? false,
                                reprompt: false,
                                isOrganization: false,
                                external: true)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
