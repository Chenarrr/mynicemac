import SwiftUI

/// Panel section showing each Claude account's five hour and weekly limits.
///
/// ponytail: English only, like the rest of this feature. Every string here
/// would otherwise need thirteen translations for a section only we use.
struct ClaudeSection: View {
    @ObservedObject private var store = ClaudeUsageStore.shared
    @State private var isAddingAccount = false
    @State private var pastedKey = ""
    @State private var newLabel = ""
    @State private var addError: String?
    @State private var isVerifying = false
    @State private var local: ClaudeLocalUsage.Summary?
    @State private var cadence = ClaudeKeychainCadence.stored()
    @AppStorage(DefaultsKey.claudeRefreshInterval) private var pollInterval = 60.0
    var collapsible = true

    var body: some View {
        PanelSection(.claude, title: "Claude", collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if store.accounts.isEmpty {
                    emptyState
                } else {
                    ForEach(store.accounts) { account in
                        accountCard(account)
                    }
                }
                addAccountControls
                if !store.accounts.isEmpty {
                    pollIntervalPicker
                }
                if store.accounts.contains(where: { $0.kind == .claudeCode }) {
                    keychainCadencePicker
                }
            }
            .panelCard()
            .onAppear { Task { await store.refreshAll() } }
            .task { local = await ClaudeLocalUsage.shared.summary() }
        }
    }

    /// What the session logs on this Mac say, for a Claude Code account with
    /// nothing from the API — no sign-in, no network, or the monthly keychain
    /// ask not yet due. Tokens, not percent: the allowance is the API's to know.
    @ViewBuilder
    private func localRows(_ summary: ClaudeLocalUsage.Summary) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "internaldrive")
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text("From this Mac's session logs")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        HStack {
            Text("Last 5 hours")
                .font(.system(size: 10.5))
            Spacer()
            Text("\(ClaudeLocalUsage.compact(summary.fiveHourTokens)) tokens")
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        }
        HStack {
            Text("Last 7 days")
                .font(.system(size: 10.5))
            Spacer()
            Text("\(ClaudeLocalUsage.compact(summary.sevenDayTokens)) tokens")
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        }
    }

    // MARK: Account card

    private func accountCard(_ account: ClaudeAccount) -> some View {
        let state = store.states[account.id]
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(account.label)
                    .font(.system(size: 11, weight: .semibold))
                if state?.isStale == true {
                    Text("stale")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    // Asking by hand is the one moment a keychain dialog is
                    // expected, so it clears any backoff a refused read left.
                    ClaudeCodeCredentialReader.forgetCachedToken()
                    Task { await store.refresh(account) }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 9, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Refresh now")
                Button {
                    store.remove(account)
                } label: {
                    Image(systemName: "trash").font(.system(size: 9))
                }
                .buttonStyle(.plain)
                .help("Remove this account")
            }

            if state?.snapshot == nil, account.kind == .claudeCode, let local {
                localRows(local)
            }
            if let snapshot = state?.snapshot {
                bar(title: "Session", subtitle: "5-hour rolling window",
                    percent: snapshot.session.percent(at: Date()), resetsAt: snapshot.session.resetsAt)
                bar(title: "All models", subtitle: "Weekly",
                    percent: snapshot.weekly.percent(at: Date()), resetsAt: snapshot.weekly.resetsAt)
                ForEach(snapshot.models.prefix(3), id: \.name) { model in
                    bar(title: model.name, subtitle: "Weekly",
                        percent: model.percent, resetsAt: model.resetsAt)
                }
            } else if state?.isLoading == true {
                Text("Loading…").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }

            if let error = state?.error {
                Text(error).font(.system(size: 10)).foregroundStyle(.red)
            }

            HStack(spacing: 10) {
                Toggle("Menu bar", isOn: binding(for: account, keyPath: \.showsInMenuBar))
                    .toggleStyle(.switch).controlSize(.mini)
                    .font(.system(size: 10))
                if account.supportsAutoStart {
                    Toggle("Auto-start", isOn: binding(for: account, keyPath: \.autoStart))
                        .toggleStyle(.switch).controlSize(.mini)
                        .font(.system(size: 10))
                        .help("Opens the next 5-hour window on its own, as soon as the old one resets.")
                }
            }
            .padding(.top, 2)

            if !account.supportsAutoStart {
                Text("Auto-start needs the Claude Code login; a session key cannot open a window.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func bar(title: String, subtitle: String, percent: Double, resetsAt: Date?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 10.5, weight: .medium))
                Text(subtitle).font(.system(size: 9)).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(color(for: percent))
                    .monospacedDigit()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(color(for: percent))
                        .frame(width: max(0, min(1, percent / 100)) * geometry.size.width)
                }
            }
            .frame(height: 4)
            if let resetsAt {
                Text("Resets \(Self.resetFormatter.string(from: resetsAt))")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Green until the allowance is mostly gone, then amber, then red — the
    /// same reading as the battery indicator.
    private func color(for percent: Double) -> Color {
        switch percent {
        case ..<80: return .green
        case ..<95: return .orange
        default: return .red
        }
    }

    private static let resetFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    private func binding(for account: ClaudeAccount,
                         keyPath: WritableKeyPath<ClaudeAccount, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.accounts.first { $0.id == account.id }?[keyPath: keyPath] ?? false },
            set: { newValue in
                guard var updated = store.accounts.first(where: { $0.id == account.id }) else { return }
                updated[keyPath: keyPath] = newValue
                store.update(updated)
            }
        )
    }

    /// How often the panel asks the API. The numbers move slowly, so the
    /// default is gentle; the panel refreshes on open whatever this says.
    private var pollIntervalPicker: some View {
        HStack(spacing: 6) {
            Text("Refresh every")
                .font(.system(size: 10))
            Picker("", selection: $pollInterval) {
                Text("15 seconds").tag(15.0)
                Text("30 seconds").tag(30.0)
                Text("1 minute").tag(60.0)
                Text("5 minutes").tag(300.0)
                Text("15 minutes").tag(900.0)
            }
            .labelsHidden()
            .controlSize(.mini)
            .font(.system(size: 10))
            .frame(maxWidth: 130)
            .onChange(of: pollInterval) { _, _ in
                // The timer is built from the interval, so it is rebuilt.
                store.start()
            }
        }
    }

    /// How often the Claude Code keychain item may be read. Every read can
    /// raise the system password dialog, so this is the person's own trade
    /// between a fresh reading and a quiet Mac.
    private var keychainCadencePicker: some View {
        HStack(spacing: 6) {
            Text("Ask keychain")
                .font(.system(size: 10))
            Picker("", selection: $cadence) {
                ForEach(ClaudeKeychainCadence.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .labelsHidden()
            .controlSize(.mini)
            .font(.system(size: 10))
            .frame(maxWidth: 130)
            .onChange(of: cadence) { _, value in
                ClaudeKeychainCadence.store(value)
                Task { await store.refreshAll() }
            }
        }
        .help("Between asks the panel uses the local session logs, which need no password. Refresh (↻) always reads now.")
    }

    // MARK: Adding accounts

    private var emptyState: some View {
        Text("No accounts yet. Add the one Claude Code is signed into, or paste a claude.ai session key for another.")
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var addAccountControls: some View {
        Divider()
        if !store.accounts.contains(where: { $0.kind == .claudeCode }) {
            Button("Add this Mac's Claude Code account") {
                store.add(ClaudeAccount(label: "Claude Code", kind: .claudeCode, autoStart: false))
            }
            .font(.system(size: 10.5))
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }

        if isAddingAccount {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Name", text: $newLabel)
                    .textFieldStyle(.roundedBorder).controlSize(.small)
                SecureField("claude.ai sessionKey cookie", text: $pastedKey)
                    .textFieldStyle(.roundedBorder).controlSize(.small)
                if let addError {
                    Text(addError).font(.system(size: 9)).foregroundStyle(.red)
                }
                HStack {
                    Button(isVerifying ? "Checking…" : "Add") { verifyAndAdd() }
                        .controlSize(.small)
                        .disabled(isVerifying || pastedKey.isEmpty)
                    Button("Cancel") { resetAddForm() }
                        .controlSize(.small)
                }
            }
        } else {
            Button("Add another account…") { isAddingAccount = true }
                .font(.system(size: 10.5))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
        }
    }

    /// The session key is checked before it is stored: an account that cannot
    /// read its own organization would only show an error row forever.
    private func verifyAndAdd() {
        isVerifying = true
        addError = nil
        let key = pastedKey
        let label = newLabel
        Task {
            do {
                let organizations = try await ClaudeUsageClient().organizations(sessionKey: key)
                guard let organization = organizations.first else {
                    addError = "That key sees no account"
                    isVerifying = false
                    return
                }
                store.add(ClaudeAccount(label: label.isEmpty ? organization.name : label,
                                        kind: .sessionKey,
                                        organizationId: organization.id),
                          sessionKey: key)
                resetAddForm()
            } catch {
                addError = (error as? ClaudeUsageError)?.message ?? "Could not reach claude.ai"
                isVerifying = false
            }
        }
    }

    private func resetAddForm() {
        isAddingAccount = false
        isVerifying = false
        pastedKey = ""
        newLabel = ""
        addError = nil
    }
}
