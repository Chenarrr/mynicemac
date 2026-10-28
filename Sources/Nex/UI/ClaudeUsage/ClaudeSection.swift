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
            }
            .panelCard()
            .onAppear { Task { await store.refreshIfStale() } }
            .task { local = await ClaudeLocalUsage.shared.summary() }
        }
    }

    /// What the session logs on this Mac say, for a Claude Code account with
    /// nothing from the API yet — no sign-in, or no network. Tokens, not
    /// percent: the allowance is the API's to know.
    @ViewBuilder
    private func localRows(_ summary: ClaudeLocalUsage.Summary) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "internaldrive")
                .font(.nex(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text("From this Mac's session logs")
                .font(.nex(size: 10))
                .foregroundStyle(.secondary)
        }
        HStack {
            Text("Last 5 hours")
                .font(.nex(size: 11))
            Spacer()
            Text("\(ClaudeLocalUsage.compact(summary.fiveHourTokens)) tokens")
                .font(.nex(size: 11, weight: .semibold).monospacedDigit())
        }
        HStack {
            Text("Last 7 days")
                .font(.nex(size: 11))
            Spacer()
            Text("\(ClaudeLocalUsage.compact(summary.sevenDayTokens)) tokens")
                .font(.nex(size: 11, weight: .semibold).monospacedDigit())
        }
    }

    // MARK: Account card

    /// One account: the session ring and its status first, the weekly
    /// allowances below, the controls last, so the most important reading is
    /// the most obvious one.
    private func accountCard(_ account: ClaudeAccount) -> some View {
        let state = store.states[account.id]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(account.label)
                    .font(.nex(size: 12, weight: .semibold))
                Spacer()
                Menu {
                    Button("Refresh Now") {
                        // A fresh sign-in is picked up now, not when the old
                        // token would have expired.
                        ClaudeCodeCredentialReader.forgetCachedToken()
                        Task { await store.refresh(account) }
                    }
                    if account.supportsAutoStart {
                        Button("Start a Session Now") { Task { await store.startWindow(account) } }
                    }
                    Divider()
                    Button("Remove Account", role: .destructive) { store.remove(account) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.nex(size: 13))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Account actions")
            }

            if let snapshot = state?.snapshot {
                sessionHero(account, snapshot: snapshot, stale: state?.isStale == true)
                VStack(spacing: 8) {
                    bar(title: "Weekly · all models",
                        percent: snapshot.weekly.percent(at: Date()), resetsAt: snapshot.weekly.resetsAt)
                    ForEach(snapshot.models.prefix(3), id: \.name) { model in
                        bar(title: "Weekly · \(model.name)", percent: model.percent, resetsAt: model.resetsAt)
                    }
                }
            } else if account.kind == .claudeCode, let local {
                localRows(local)
            } else if state?.isLoading == true {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Reading usage…").font(.nex(size: 11)).foregroundStyle(.secondary)
                }
            } else if state?.error == nil {
                // Never an empty card: say what is missing and offer the one step.
                HStack(spacing: 8) {
                    Text("No reading yet").font(.nex(size: 11)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Refresh") {
                        ClaudeCodeCredentialReader.forgetCachedToken()
                        Task { await store.refresh(account) }
                    }
                    .controlSize(.small)
                }
            }

            if let error = state?.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.nex(size: 11))
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 14) {
                if account.supportsAutoStart {
                    Toggle("Auto-start", isOn: binding(for: account, keyPath: \.autoStart))
                        .help("Starts the next 5-hour session the moment the current one resets.")
                }
                Toggle("Menu bar", isOn: binding(for: account, keyPath: \.showsInMenuBar))
            }
            .toggleStyle(.nexSwitch)
            .controlSize(.mini)
            .font(.nex(size: 11))
        }
        .padding(.vertical, 2)
        .animation(AppAppearanceController.shared.motion.spring, value: store.phases[account.id])
    }

    /// The ring, the number and one sentence saying what happens next.
    private func sessionHero(_ account: ClaudeAccount, snapshot: ClaudeUsageSnapshot, stale: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let percent = snapshot.session.percent(at: context.date)
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.1), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: max(0.001, min(1, percent / 100)))
                        .stroke(color(for: percent),
                                style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(percent.rounded()))%")
                        .font(.nex(size: 17, weight: .semibold, design: .rounded))
                        .tracking(-0.3)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: percent))
                }
                .frame(width: 64, height: 64)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Session \(Int(percent.rounded())) percent used")

                VStack(alignment: .leading, spacing: 3) {
                    Text("5-hour session")
                        .font(.nex(size: 11, weight: .semibold))
                    statusLine(account, snapshot: snapshot, now: context.date)
                    if stale {
                        Text("Showing the last reading")
                            .font(.nex(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// Status in one line, with the symbol for its kind: counting, about to
    /// start, starting, started, or failed.
    @ViewBuilder
    private func statusLine(_ account: ClaudeAccount, snapshot: ClaudeUsageSnapshot, now: Date) -> some View {
        let phase = store.phases[account.id]
        switch phase {
        case .starting:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("Starting a new session…")
            }
            .font(.nex(size: 11))
            .foregroundStyle(Theme.accent)
        case .started(let at) where now.timeIntervalSince(at) < 15 * 60:
            Label("New session started", systemImage: "checkmark.circle.fill")
                .symbolEffect(.bounce, value: at)
                .font(.nex(size: 11))
                .foregroundStyle(.primary)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill")
                .font(.nex(size: 11))
                .foregroundStyle(.red)
        default:
            if let resetsAt = snapshot.session.resetsAt, resetsAt > now {
                let soon = resetsAt.timeIntervalSince(now) <= 5 * 60
                Label(soon && account.autoStart
                        ? "Next session starts in \(Self.countdown(to: resetsAt, from: now))"
                        : "Resets in \(Self.countdown(to: resetsAt, from: now))",
                      systemImage: soon ? "clock.badge.exclamationmark" : "clock")
                    .font(.nex(size: 11))
                    .foregroundStyle(soon ? .orange : .secondary)
            } else {
                Label(account.autoStart ? "Starts with your next reset" : "No session running",
                      systemImage: "moon.zzz")
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    static func countdown(to date: Date, from now: Date) -> String {
        let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
        if minutes < 1 { return "under a minute" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    private func bar(title: String, percent: Double, resetsAt: Date?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).font(.nex(size: 11, weight: .medium))
                Spacer()
                Text("\(Int(percent.rounded()))%")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(color(for: percent))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: percent))
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(color(for: percent))
                        .frame(width: max(0, min(1, percent / 100)) * geometry.size.width)
                }
            }
            .frame(height: 5)
            if let resetsAt {
                Text("Resets \(resetsAt.formatted(.relative(presentation: .named)))")
                    .font(.nex(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Plain until the allowance is mostly gone, then orange, then red.
    private func color(for percent: Double) -> Color {
        NexTone.fill(percent / 100)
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
                .font(.nex(size: 10))
            Picker("", selection: $pollInterval) {
                Text("1 minute").tag(60.0)
                Text("5 minutes").tag(300.0)
                Text("15 minutes").tag(900.0)
            }
            .labelsHidden()
            .controlSize(.mini)
            .font(.nex(size: 10))
            .frame(maxWidth: 130)
            .onAppear { if pollInterval < 60 { pollInterval = 60 } }
            .onChange(of: pollInterval) { _, _ in
                // The timer is built from the interval, so it is rebuilt.
                store.start()
            }
        }
    }

    // MARK: Adding accounts

    private var emptyState: some View {
        Text("No accounts yet. Add the one Claude Code is signed into, or paste a claude.ai session key for another.")
            .font(.nex(size: 11))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var addAccountControls: some View {
        Divider()
        if !store.accounts.contains(where: { $0.kind == .claudeCode }) {
            Button("Add this Mac's Claude Code account") {
                store.add(ClaudeAccount(label: "Claude Code", kind: .claudeCode, autoStart: false))
            }
            .font(.nex(size: 11))
            .buttonStyle(.nexPress)
            .foregroundStyle(Theme.accent)
        }

        if isAddingAccount {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Name", text: $newLabel)
                    .textFieldStyle(.roundedBorder).controlSize(.small)
                SecureField("claude.ai sessionKey cookie", text: $pastedKey)
                    .textFieldStyle(.roundedBorder).controlSize(.small)
                if let addError {
                    Text(addError).font(.nex(size: 10)).foregroundStyle(.red)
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
                .font(.nex(size: 11))
                .buttonStyle(.nexPress)
                .foregroundStyle(Theme.accent)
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
