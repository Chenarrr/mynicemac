import SwiftUI

/// A new login, encrypted here and sent to the server, so the other Bitwarden
/// apps see it too.
struct PasswordsNewItemSheet: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var store = PasswordsStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var username = ""
    @State private var password = ""
    @State private var uri = ""
    @State private var totp = ""
    @State private var saving = false

    private var strings: PasswordsStrings { FeatureStrings.passwords(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                BrandMark(width: 18, tint: .primary)
                Text(strings.newItem).font(.system(size: 15, weight: .semibold))
            }
            Form {
                TextField(strings.nameLabel, text: $name)
                TextField(strings.uriLabel, text: $uri)
                TextField(strings.usernameLabel, text: $username)
                HStack {
                    TextField(strings.passwordLabel, text: $password)
                        .font(.system(.body, design: .monospaced))
                    Button(strings.generate) { password = PasswordsCrypto.generatedPassword() }
                }
                TextField(strings.totpLabel, text: $totp)
            }
            .formStyle(.grouped)
            if let error = store.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button(strings.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(strings.save) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || password.isEmpty || saving)
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await store.createLogin(name: name, username: username, password: password,
                                            uri: uri.isEmpty ? nil : uri, totp: totp.isEmpty ? nil : totp)
                dismiss()
            } catch {}
        }
    }
}
