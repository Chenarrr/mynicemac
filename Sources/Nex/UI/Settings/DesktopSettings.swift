import SwiftUI

/// Settings for the two desktop features: the app grid and the living
/// wallpaper. Everything here used to be reachable only by editing defaults.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DesktopSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var nexwall = NexwallService.shared

    @AppStorage(DefaultsKey.nexpadShortcutEnabled) private var nexpadShortcutEnabled = true
    @AppStorage(DefaultsKey.nexpadShortcut) private var nexpadShortcutRaw = GlobalShortcut.nexpadDefault.storageValue
    @AppStorage(DefaultsKey.nexpadMenuBarButton) private var nexpadMenuBarButton = false
    @AppStorage(DefaultsKey.nexwallShortcutEnabled) private var nexwallShortcutEnabled = true
    @AppStorage(DefaultsKey.nexwallShortcut) private var nexwallShortcutRaw = GlobalShortcut.nexwallDefault.storageValue

    @State private var nexpadError: String?
    @State private var nexwallError: String?

    private var nexpadShortcut: GlobalShortcut {
        GlobalShortcut(storageValue: nexpadShortcutRaw) ?? .nexpadDefault
    }
    private var nexwallShortcut: GlobalShortcut {
        GlobalShortcut(storageValue: nexwallShortcutRaw) ?? .nexwallDefault
    }

    var body: some View {
        Form {
            if AppFeature.nexpad.isAvailable {
                Section("Nexpad") {
                    Toggle("Open with a shortcut", isOn: $nexpadShortcutEnabled)
                        .onChange(of: nexpadShortcutEnabled) { _, _ in NexpadService.shared.syncWithPreferences() }
                    shortcutRow(shortcut: nexpadShortcut, enabled: nexpadShortcutEnabled,
                                role: .nexpad, error: $nexpadError,
                                save: { nexpadShortcutRaw = $0.storageValue; NexpadService.shared.syncWithPreferences() },
                                reset: { nexpadShortcutRaw = GlobalShortcut.nexpadDefault.storageValue
                                         NexpadService.shared.syncWithPreferences() },
                                isDefault: nexpadShortcut == .nexpadDefault)
                    Toggle("Extra menu bar button", isOn: $nexpadMenuBarButton)
                        .onChange(of: nexpadMenuBarButton) { _, _ in NexpadService.shared.syncWithPreferences() }
                    Text("The grid is already in the panel under Utilities; this adds its own icon beside Nex.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Open Nexpad") { NexpadService.shared.show() }
                }
            }

            if AppFeature.nexwall.isAvailable {
                Section("Nexwall") {
                    if let reason = nexwall.blockedReason {
                        Text(reason).font(.caption).foregroundStyle(.orange)
                    } else if let model = nexwall.model {
                        Toggle("Play wallpapers", isOn: Binding(get: { model.isEnabled },
                                                                set: { model.setEnabled($0) }))
                    }
                    Toggle("Play or pause with a shortcut", isOn: $nexwallShortcutEnabled)
                        .onChange(of: nexwallShortcutEnabled) { _, _ in NexwallService.shared.syncWithPreferences() }
                    shortcutRow(shortcut: nexwallShortcut, enabled: nexwallShortcutEnabled,
                                role: .nexwall, error: $nexwallError,
                                save: { nexwallShortcutRaw = $0.storageValue; NexwallService.shared.syncWithPreferences() },
                                reset: { nexwallShortcutRaw = GlobalShortcut.nexwallDefault.storageValue
                                         NexwallService.shared.syncWithPreferences() },
                                isDefault: nexwallShortcut == .nexwallDefault)
                    Button("Open Nexwall") { NexwallService.shared.show() }
                    Text("Import wallpapers and choose one per display in the Nexwall window.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { NexwallService.shared.syncWithPreferences() }
    }

    /// One recorder row, the same shape the other feature pages use, with the
    /// same conflict checks so two features never fight over one combination.
    @ViewBuilder
    private func shortcutRow(shortcut: GlobalShortcut, enabled: Bool, role: GlobalShortcutRole,
                             error: Binding<String?>,
                             save: @escaping (GlobalShortcut) -> Void,
                             reset: @escaping () -> Void,
                             isDefault: Bool) -> some View {
        HStack(spacing: 8) {
            Text("Shortcut")
            Spacer()
            ShortcutRecorderButton(
                shortcut: shortcut,
                isEnabled: enabled,
                waitingTitle: l10n.s.shortcutPressKeys,
                notCapturedAction: { error.wrappedValue = l10n.s.shortcutNotCaptured },
                recordingChanged: { recording in if recording { error.wrappedValue = nil } },
                invalidAction: { error.wrappedValue = l10n.s.shortcutInvalid },
                captureAction: { candidate in
                    if let conflict = GlobalShortcutRole.conflict(for: candidate, excluding: role) {
                        error.wrappedValue = String(format: l10n.s.shortcutConflictFormat, conflict.title(l10n.s))
                        return
                    }
                    if candidate.conflictsWithSystemShortcut {
                        error.wrappedValue = String(format: l10n.s.shortcutConflictFormat, "macOS")
                        return
                    }
                    error.wrappedValue = nil
                    save(candidate)
                }
            )
            .frame(width: 108)
            .disabled(!enabled)
            Button(l10n.s.shortcutReset) { reset(); error.wrappedValue = nil }
                .disabled(!enabled || isDefault)
        }
        if let message = error.wrappedValue {
            Text(message).font(.caption).foregroundStyle(.red)
        }
    }
}
