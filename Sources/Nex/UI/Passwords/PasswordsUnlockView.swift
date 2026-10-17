import SwiftUI

/// The master password field and, where it is on, the Touch ID button. The
/// panel shows it when locked; Settings shows it too; a login that asks for
/// the master password before use shows it once more.
struct PasswordsUnlockView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var store = PasswordsStore.shared
    @State private var password = ""
    @FocusState private var focused: Bool

    /// nil unlocks the vault; a value only checks the password and calls back.
    var repromptFor: PasswordItem?
    var onVerified: ((PasswordItem) -> Void)?
    var compact = false

    private var strings: PasswordsStrings { FeatureStrings.passwords(l10n.language) }
    private var sourceStrings: PasswordsSourceStrings { FeatureStrings.passwordsSource(l10n.language) }

    var body: some View {
        if repromptFor == nil, store.source == .onePassword {
            onePasswordUnlock
        } else {
            masterPasswordUnlock
        }
    }

    /// 1Password approves on its side; Nex only asks it for the list.
    private var onePasswordUnlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                Text(strings.locked).font(.system(size: compact ? 12 : 13, weight: .semibold))
            }
            if OnePasswordCLI.path == nil {
                Text(sourceStrings.onePasswordMissing)
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                HStack(spacing: 8) {
                    Button {
                        Task { await store.connectOnePassword() }
                    } label: {
                        Label(sourceStrings.onePasswordUnlock, systemImage: "touchid")
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(store.isBusy)
                    if store.isBusy { ProgressView().controlSize(.small) }
                }
            }
            if let error = store.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var masterPasswordUnlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                Text(repromptFor == nil ? strings.locked : strings.repromptTitle)
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
            }
            if repromptFor == nil, !store.canUnlock {
                Text(strings.signInAgain)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                SecureField(strings.masterPasswordLabel, text: $password)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(submit)
                    .disabled(store.isBusy)
                Button(strings.unlock, action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty || store.isBusy
                        || (repromptFor == nil && !store.canUnlock))
                if store.isBusy {
                    ProgressView().controlSize(.small)
                }
            }
            if repromptFor == nil, store.biometricUnlockAvailable {
                Button {
                    Task { try? await store.unlockWithBiometrics() }
                } label: {
                    Label(strings.useTouchID, systemImage: "touchid")
                }
                .buttonStyle(.link)
            }
            if let error = store.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { focused = true }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        let entered = password
        Task {
            if let item = repromptFor {
                if await store.verify(masterPassword: entered) {
                    password = ""
                    onVerified?(item)
                }
            } else {
                try? await store.unlock(masterPassword: entered)
                if store.state == .unlocked { password = "" }
            }
        }
    }
}
