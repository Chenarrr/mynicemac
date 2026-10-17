import AppKit
import SwiftUI

/// Passwords: the account, the lock, the shortcut. Signing in runs as a
/// sheet with the second step inside it.
struct PasswordsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var store = PasswordsStore.shared
    @ObservedObject private var service = PasswordsService.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.passwordsEnabled) private var enabled = false
    @AppStorage(DefaultsKey.passwordsLockTimeoutMinutes) private var lockTimeout = 15
    @AppStorage(DefaultsKey.passwordsLockOnSleep) private var lockOnSleep = true
    @AppStorage(DefaultsKey.passwordsLockOnScreenLock) private var lockOnScreenLock = true
    @AppStorage(DefaultsKey.passwordsTouchIDEnabled) private var touchID = false
    @AppStorage(DefaultsKey.passwordsPressReturnAfterFill) private var pressReturn = false

    @State private var showingLogin = false
    @State private var showingNewItem = false
    @State private var touchIDError: String?

    private var strings: PasswordsStrings { FeatureStrings.passwords(l10n.language) }
    private var sourceStrings: PasswordsSourceStrings { FeatureStrings.passwordsSource(l10n.language) }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.passwords), subtitle: SettingsPageSubtitles.pageSubtitle(.passwords)) {
            NexSettingsGroup {
                HStack(spacing: 10) {
                    BrandMark(width: 22, tint: .primary)
                    Text(strings.pageTitle).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    NexToggleRow(title: "", icon: "slider.horizontal.3", isOn: $enabled)
                        .labelsHidden()
                        .toggleStyle(.nexSwitch)
                        .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
                }
                caption(strings.enableCaption)
            }
            if enabled {
                sourceSection
                switch store.source {
                case .onePassword: onePasswordSection
                case .apple: appleSection
                default: accountSection
                }
                if store.state != .signedOut, store.source.usesBitwarden { lockSection }
                NexSettingsGroup(strings.shortcutSection) {
                    ShortcutPreferenceRow(role: .passwords, isEnabled: enabled) {
                        service.syncWithPreferences()
                    }
                    if service.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable).font(.caption).foregroundStyle(.orange)
                    }
                    NexToggleRow(title: strings.pressReturnAfterFill, icon: "slider.horizontal.3", isOn: $pressReturn)
                    caption(strings.commandBarNote)
                }
                if !permissions.accessibility {
                    NexSettingsGroup(l10n.s.permissionRequired) { PermissionRow(kind: .accessibility) }
                }
            }
        }
        .sheet(isPresented: $showingLogin) { PasswordsLoginSheet() }
        .sheet(isPresented: $showingNewItem) { PasswordsNewItemSheet() }
    }

    private var sourceSection: some View {
        NexSettingsGroup {
            Picker(sourceStrings.sourceLabel, selection: Binding(
                get: { store.source },
                set: { store.setSource($0) }
            )) {
                ForEach(PasswordsSource.allCases) { source in
                    Text(sourceTitle(source)).tag(source)
                }
            }
        }
    }

    private func sourceTitle(_ source: PasswordsSource) -> String {
        switch source {
        case .bitwarden: sourceStrings.sourceBitwarden
        case .bitwardenEU: sourceStrings.sourceBitwardenEU
        case .selfHosted: sourceStrings.sourceSelfHosted
        case .onePassword: sourceStrings.sourceOnePassword
        case .apple: sourceStrings.sourceApple
        }
    }

    private var onePasswordSection: some View {
        NexSettingsGroup(sourceStrings.sourceOnePassword) {
            caption(sourceStrings.onePasswordCaption)
            if store.state == .unlocked {
                HStack {
                    Text(String(format: strings.itemsCountFormat, store.items.count)).foregroundStyle(.secondary)
                    Spacer()
                    if store.isBusy { ProgressView().controlSize(.small) }
                    Button(strings.syncNow) { Task { try? await store.sync() } }.disabled(store.isBusy)
                    Button(strings.lockNow) { store.lock() }
                }
            } else {
                PasswordsUnlockView()
            }
        }
    }

    private var appleSection: some View {
        NexSettingsGroup(sourceStrings.sourceApple) {
            caption(sourceStrings.appleCaption)
            Button(sourceStrings.openApplePasswords) {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Passwords.app"))
            }
        }
    }

    private var accountSection: some View {
        NexSettingsGroup(strings.serverSection) {
            if store.state == .signedOut {
                LabeledContent(strings.serverLabel) {
                    Text(store.serverText.isEmpty ? strings.serverPlaceholder : store.serverText)
                        .foregroundStyle(.secondary)
                }
                Button(strings.signIn) { showingLogin = true }
            } else {
                LabeledContent(strings.serverLabel) { Text(store.serverText).foregroundStyle(.secondary) }
                Text(String(format: strings.signedInAsFormat, store.email))
                HStack {
                    Text(store.lastSync.map { String(format: strings.lastSyncFormat, $0.formatted(date: .abbreviated, time: .shortened)) }
                        ?? strings.neverSynced)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if store.isBusy { ProgressView().controlSize(.small) }
                    Button(strings.syncNow) { Task { try? await store.sync() } }
                        .disabled(store.state != .unlocked || store.isBusy)
                }
                if store.sessionExpired {
                    Text(strings.sessionExpired).font(.caption).foregroundStyle(.orange)
                    Button(strings.signIn) { showingLogin = true }
                }
                if store.state == .unlocked {
                    HStack {
                        Text(String(format: strings.itemsCountFormat, store.items.count))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(strings.newItem) { showingNewItem = true }
                        Button(strings.lockNow) { store.lock() }
                    }
                } else {
                    PasswordsUnlockView()
                }
                if let error = store.lastError, store.state == .unlocked {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                Button(strings.signOut, role: .destructive) { store.signOut() }
            }
        }
    }

    private var lockSection: some View {
        NexSettingsGroup(strings.lockSection) {
            NexSettingsRow(strings.lockTimeout, icon: "lock") {
                Picker("", selection: $lockTimeout) {
                    ForEach([1, 5, 15, 30, 60], id: \.self) { minutes in
                        Text(String(format: strings.minutesFormat, minutes)).tag(minutes)
                    }
                    Text(strings.lockNever).tag(0)
                }
                    .labelsHidden()
                    .frame(width: 200)
            }
            NexToggleRow(title: strings.lockOnSleep, icon: "moon", isOn: $lockOnSleep)
            NexToggleRow(title: strings.lockOnScreenLock, icon: "lock", isOn: $lockOnScreenLock)
            Toggle(strings.touchIDToggle, isOn: Binding(
                get: { touchID },
                set: { wanted in
                    let status = store.setBiometricUnlock(wanted)
                    touchIDError = status == errSecSuccess ? nil : strings.touchIDUnavailable
                }
            ))
            .disabled(!PasswordsSecrets.biometricsAvailable || (store.state != .unlocked && !touchID))
            if let touchIDError {
                Text(touchIDError).font(.caption).foregroundStyle(.orange)
            } else if !PasswordsSecrets.biometricsAvailable {
                caption(strings.touchIDUnavailable)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}

/// Server, email, master password, then whatever second step the server asks
/// for, in one sheet.
private struct PasswordsLoginSheet: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var store = PasswordsStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var server = ""
    @State private var email = ""
    @State private var password = ""
    @State private var step: LoginStep?
    @State private var code = ""
    @State private var provider = 0
    @State private var remember = true
    @State private var emailSent = false
    @State private var creating = false
    @State private var name = ""

    private var strings: PasswordsStrings { FeatureStrings.passwords(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                BrandMark(width: 18, tint: .primary)
                Text(step == nil ? (creating ? strings.createAccount : strings.signIn) : title)
                    .font(.system(size: 15, weight: .semibold))
            }
            Form {
                switch step {
                case nil:
                    if store.source == .selfHosted {
                        TextField(strings.serverLabel, text: $server, prompt: Text(strings.serverPlaceholder))
                    }
                    TextField(strings.emailLabel, text: $email)
                    if creating {
                        TextField(strings.nameLabel, text: $name)
                    }
                    SecureField(strings.masterPasswordLabel, text: $password)
                        .onSubmit(begin)
                    if creating {
                        if !password.isEmpty,
                           password.count < PasswordsCrypto.minimumMasterPasswordLength {
                            Text(strings.masterPasswordTooShort).font(.caption).foregroundStyle(.orange)
                        }
                        Text(strings.createAccountCaption).font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle(strings.createAccount, isOn: $creating)
                case .twoFactor(let providers, let hint):
                    if providers.count > 1 {
                        Picker(strings.twoFactorTitle, selection: $provider) {
                            if providers.contains(0) { Text(strings.twoFactorAuthenticator).tag(0) }
                            if providers.contains(1) { Text(strings.twoFactorEmail).tag(1) }
                        }
                    }
                    if provider == 1 {
                        if emailSent || providers == [1] {
                            Text(hint.map { "\(strings.twoFactorEmailSent) (\($0))" } ?? strings.twoFactorEmailSent)
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Button(strings.twoFactorSendEmail) {
                                Task { try? await store.requestEmailCode(); emailSent = true }
                            }
                        }
                    }
                    TextField(strings.twoFactorCode, text: $code)
                        .font(.system(.body, design: .monospaced))
                        .onSubmit(submitSecond)
                    Toggle(strings.rememberDevice, isOn: $remember)
                case .newDeviceOTP:
                    Text(strings.newDeviceCaption).font(.caption).foregroundStyle(.secondary)
                    TextField(strings.twoFactorCode, text: $code)
                        .font(.system(.body, design: .monospaced))
                        .onSubmit(submitSecond)
                case .done:
                    EmptyView()
                }
            }
            .formStyle(.grouped)
            if let error = store.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if store.isBusy { ProgressView().controlSize(.small) }
                Spacer()
                Button(strings.cancel) { store.cancelLogin(); dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(step == nil ? (creating ? strings.createAccount : strings.signIn) : strings.continueButton) {
                    step == nil ? begin() : submitSecond()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(store.isBusy || (step == nil
                    ? (email.isEmpty || password.isEmpty
                        || (creating && password.count < PasswordsCrypto.minimumMasterPasswordLength))
                    : code.isEmpty))
            }
        }
        .padding(18)
        .frame(width: 440)
        .onAppear {
            server = store.serverText
            email = store.email
        }
    }

    private var title: String {
        switch step {
        case .newDeviceOTP: strings.newDeviceTitle
        default: strings.twoFactorTitle
        }
    }

    private func begin() {
        Task {
            do {
                let next = creating
                    ? try await store.createAccount(serverText: server, email: email, name: name, masterPassword: password)
                    : try await store.beginLogin(serverText: server, email: email, masterPassword: password)
                handle(next)
            } catch {}
        }
    }

    private func submitSecond() {
        Task {
            do {
                let next: LoginStep
                if case .newDeviceOTP = step {
                    next = try await store.submitNewDeviceOTP(code: code)
                } else {
                    next = try await store.submitTwoFactor(code: code, provider: provider, remember: remember)
                }
                handle(next)
            } catch {}
        }
    }

    private func handle(_ next: LoginStep) {
        switch next {
        case .done:
            password = ""
            dismiss()
        case .twoFactor(let providers, _):
            provider = providers.contains(0) ? 0 : (providers.first ?? 0)
            emailSent = providers == [1]
            code = ""
            step = next
        case .newDeviceOTP:
            code = ""
            step = next
        }
    }
}
