import SwiftUI

/// The picker panel: search, the logins for what is in front, the rest, and
/// the keys along the bottom. Selection lives in the service so the key
/// monitor and the mouse agree.
struct PasswordsPanelView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var panel = PasswordsPanelService.shared
    @ObservedObject private var store = PasswordsStore.shared
    @ObservedObject private var service = PasswordsService.shared
    @FocusState private var searchFocused: Bool

    private var strings: PasswordsStrings { FeatureStrings.passwords(l10n.language) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: 460)
        .background(HUDBackdrop(cornerRadius: NexRadius.scaled(22), contrast: .high))
        .clipShape(RoundedRectangle(cornerRadius: NexRadius.scaled(22), style: .continuous))
        .onChange(of: panel.presentationID) { _, _ in searchFocused = true }
        .onChange(of: panel.query) { _, _ in panel.refreshPanelLayout() }
        .onChange(of: store.state) { _, _ in panel.refreshPanelLayout() }
        .onChange(of: store.items) { _, _ in panel.ensureSelection() }
        .onChange(of: panel.repromptItem) { _, _ in panel.refreshPanelLayout() }
        .onAppear { searchFocused = true }
    }

    private var header: some View {
        HStack(spacing: 10) {
            BrandMark(width: 16, tint: .primary)
            if store.state == .unlocked, panel.repromptItem == nil {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(strings.searchPlaceholder, text: $panel.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($searchFocused)
                if !panel.query.isEmpty {
                    Button { panel.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.nexPress)
                }
            } else {
                Text(strings.pageTitle)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    @ViewBuilder
    private var content: some View {
        if store.state != .unlocked {
            PasswordsUnlockView(compact: true)
                .padding(16)
        } else if let item = panel.repromptItem {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.name).font(.system(size: 13, weight: .semibold))
                PasswordsUnlockView(repromptFor: item, onVerified: { verified in
                    panel.completeReprompt(verified)
                }, compact: true)
            }
            .padding(16)
        } else if store.items.isEmpty {
            Text(strings.noItems)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(28)
        } else {
            list
        }
    }

    private var list: some View {
        let sections = panel.sections(matchesTitle: strings.matchesHeaderFormat, allTitle: strings.allItems)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if sections.allSatisfy({ $0.items.isEmpty }) {
                        Text(strings.noResults)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                    ForEach(sections) { section in
                        if let title = section.title {
                            Text(title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                                .padding(.horizontal, 14)
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                        }
                        ForEach(section.items) { item in
                            row(item).id(item.id)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .frame(height: 300)
            .onChange(of: panel.selectedID) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private func row(_ item: PasswordItem) -> some View {
        let selected = panel.selectedID == item.id
        return Button {
            if selected { panel.fill(item, mode: .both) } else { panel.select(item.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.isOrganization ? "person.2.fill" : (item.reprompt ? "lock.fill" : "key.fill"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.isOrganization ? strings.sharedItem : item.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if !item.username.isEmpty {
                        Text(item.username)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                // A reprompt item keeps its code behind the master password too.
                if !item.reprompt, let totp = item.totp, let params = TOTPGenerator.parse(totp) {
                    TOTPBadge(params: params)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .disabled(item.isOrganization)
        .contextMenu {
            Button(strings.fill) { panel.fill(item, mode: .both) }
            Button(strings.fillPasswordOnly) { panel.fill(item, mode: .passwordOnly) }
            Divider()
            Button(strings.copyUsername) { panel.copy(item, .username) }
            Button(strings.copyPassword) { panel.copy(item, .password) }
            if item.totp != nil { Button(strings.copyCode) { panel.copy(item, .code) } }
        }
    }

    private var footer: some View {
        HStack {
            Text(panel.notice ?? strings.footerHint)
                .font(.system(size: 11))
                .foregroundStyle(panel.notice == nil ? .secondary : .primary)
                .lineLimit(1)
            Spacer()
            if store.state == .unlocked {
                Text(String(format: strings.itemsCountFormat, store.items.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

/// The six digits and the ring that empties as they expire.
struct TOTPBadge: View {
    let params: TOTPGenerator.Params
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let remaining = TOTPGenerator.secondsRemaining(period: params.period, at: now)
        HStack(spacing: 6) {
            Text(TOTPGenerator.code(params, at: now))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
            Circle()
                .trim(from: 0, to: CGFloat(remaining) / CGFloat(params.period))
                .stroke(remaining <= 5 ? Color.red : Theme.accent, lineWidth: 2)
                .rotationEffect(.degrees(-90))
                .frame(width: 12, height: 12)
        }
        .onReceive(timer) { now = $0 }
        .accessibilityLabel("\(TOTPGenerator.code(params, at: now)), \(remaining)")
    }
}
