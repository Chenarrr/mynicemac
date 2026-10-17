import SwiftUI

/// Settings for the desktop features: the app grid, the living wallpaper
/// and the lid fold. Everything here used to be reachable only by editing defaults.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DesktopSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var nexwall = NexwallService.shared
    @ObservedObject private var nexfold = NexfoldService.shared
    @ObservedObject private var permissions = Permissions.shared

    @AppStorage(DefaultsKey.nexpadShortcutEnabled) private var nexpadShortcutEnabled = true
    @AppStorage(DefaultsKey.nexpadShortcut) private var nexpadShortcutRaw = GlobalShortcut.nexpadDefault.storageValue
    @AppStorage(DefaultsKey.nexpadMenuBarButton) private var nexpadMenuBarButton = false
    @AppStorage(DefaultsKey.nexwallShortcutEnabled) private var nexwallShortcutEnabled = true
    @AppStorage(DefaultsKey.nexwallShortcut) private var nexwallShortcutRaw = GlobalShortcut.nexwallDefault.storageValue
    @AppStorage(DefaultsKey.nexfoldEnabled) private var nexfoldEnabled = true
    @AppStorage(DefaultsKey.nexfoldStartAngle) private var nexfoldStartAngle = 92.0
    @AppStorage(DefaultsKey.nexfoldFrost) private var nexfoldFrost = 125.0
    @AppStorage(DefaultsKey.nexfoldDarkness) private var nexfoldDarkness = 1.0

    @State private var nexpadError: String?
    @State private var nexwallError: String?

    private var nexpadShortcut: GlobalShortcut {
        GlobalShortcut(storageValue: nexpadShortcutRaw) ?? .nexpadDefault
    }
    private var nexwallShortcut: GlobalShortcut {
        GlobalShortcut(storageValue: nexwallShortcutRaw) ?? .nexwallDefault
    }

    var body: some View {
        NexSettingsPage(title: "Desktop",
                        subtitle: SettingsPageSubtitles.subtitle(for: .desktop) ?? "") {
            if AppFeature.nexpad.isAvailable {
                NexSettingsGroup("Nexpad") {
                    NexToggleRow(title: "Open with a shortcut", icon: "keyboard", isOn: $nexpadShortcutEnabled)
                        .onChange(of: nexpadShortcutEnabled) { _, _ in NexpadService.shared.syncWithPreferences() }
                    shortcutRow(shortcut: nexpadShortcut, enabled: nexpadShortcutEnabled,
                                role: .nexpad, error: $nexpadError,
                                save: { nexpadShortcutRaw = $0.storageValue; NexpadService.shared.syncWithPreferences() },
                                reset: { nexpadShortcutRaw = GlobalShortcut.nexpadDefault.storageValue
                                         NexpadService.shared.syncWithPreferences() },
                                isDefault: nexpadShortcut == .nexpadDefault)
                    NexToggleRow(title: "Extra menu bar button", icon: "menubar.rectangle",
                                 subtitle: "Nexpad opens its own settings from the grid. This adds an icon beside Nex.",
                                 isOn: $nexpadMenuBarButton)
                        .onChange(of: nexpadMenuBarButton) { _, _ in NexpadService.shared.syncWithPreferences() }
                    NexSettingsRow("Open Nexpad", icon: "square.grid.3x3") {
                        Button("Open Nexpad") { NexpadService.shared.show() }
                    }
                }
            }

            if AppFeature.nexwall.isAvailable {
                NexSettingsGroup("Nexwall") {
                    if let reason = nexwall.blockedReason {
                        NexSettingsRow("Play wallpapers", icon: "exclamationmark.triangle", subtitle: reason) {
                            EmptyView()
                        }
                        .foregroundStyle(.orange)
                    } else if let model = nexwall.model {
                        NexToggleRow(title: "Play wallpapers", icon: "play.rectangle",
                                     isOn: Binding(get: { model.isEnabled },
                                                   set: { model.setEnabled($0) }))
                    }
                    NexToggleRow(title: "Play or pause with a shortcut", icon: "keyboard",
                                 isOn: $nexwallShortcutEnabled)
                        .onChange(of: nexwallShortcutEnabled) { _, _ in NexwallService.shared.syncWithPreferences() }
                    shortcutRow(shortcut: nexwallShortcut, enabled: nexwallShortcutEnabled,
                                role: .nexwall, error: $nexwallError,
                                save: { nexwallShortcutRaw = $0.storageValue; NexwallService.shared.syncWithPreferences() },
                                reset: { nexwallShortcutRaw = GlobalShortcut.nexwallDefault.storageValue
                                         NexwallService.shared.syncWithPreferences() },
                                isDefault: nexwallShortcut == .nexwallDefault)
                    NexSettingsRow("Open Nexwall", icon: "photo.on.rectangle",
                                   subtitle: "Import wallpapers and choose one per display in the Nexwall window.") {
                        Button("Open Nexwall") { NexwallService.shared.show() }
                    }
                }
            }

            if AppFeature.nexfold.isAvailable {
                NexSettingsGroup("Nexfold") {
                    NexToggleRow(title: "Fold the screen as the lid closes", icon: "laptopcomputer",
                                 isOn: $nexfoldEnabled)
                        .onChange(of: nexfoldEnabled) { _, _ in NexfoldService.shared.syncWithPreferences() }
                    switch nexfold.status {
                    case .noSensor:
                        NexSettingsRow("No lid angle sensor", icon: "exclamationmark.triangle",
                                       subtitle: "This Mac has no lid angle sensor. Nexfold needs a MacBook Air (M2 or later), a 14/16-inch MacBook Pro (2021 or later) or the 2019 16-inch MacBook Pro.") {
                            EmptyView()
                        }
                        .foregroundStyle(.orange)
                    case .needsPermission:
                        NexSettingsRow("Screen Recording", icon: "exclamationmark.triangle",
                                       subtitle: "Screen Recording is needed to see the desktop it folds. Nothing is stored.") {
                            Button("Grant…") { permissions.requestScreenRecording() }
                        }
                        .foregroundStyle(.orange)
                    case .ready, .off:
                        EmptyView()
                    }
                    NexSettingsRow("Starts at", icon: "angle") {
                        sliderControl("\(Int(nexfoldStartAngle))°") {
                            Slider(value: $nexfoldStartAngle, in: 60...120, step: 1) { Text("Starts at") }
                        }
                    }
                    NexSettingsRow("Frost", icon: "snowflake") {
                        sliderControl("\(Int(nexfoldFrost))") {
                            Slider(value: $nexfoldFrost, in: 0...250, step: 5) { Text("Frost") }
                        }
                    }
                    NexSettingsRow("Darkness", icon: "moon") {
                        sliderControl("\(Int(nexfoldDarkness * 100))%") {
                            Slider(value: $nexfoldDarkness, in: 0...1, step: 0.05) { Text("Darkness") }
                        }
                    }
                    NexSettingsRow("Preview Fold", icon: "play.circle",
                                   subtitle: "Close the lid slowly to see it. Preview plays one close-and-reopen without touching the lid.") {
                        HStack {
                            if nexfold.sensorAvailable {
                                Text("Lid at \(Int(nexfold.angle))°").font(.caption).foregroundStyle(.secondary)
                            }
                            Button("Preview Fold") { NexfoldService.shared.preview() }
                                .disabled(nexfold.status != .ready || nexfold.isActive)
                        }
                    }
                }
            }
        }
        .onAppear {
            NexwallService.shared.syncWithPreferences()
            NexfoldService.shared.syncWithPreferences()
        }
    }

    private func sliderControl<S: View>(_ value: String, @ViewBuilder slider: () -> S) -> some View {
        HStack(spacing: 12) {
            slider().labelsHidden().frame(width: 180)
            Text(value).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
    }

    /// One recorder row, the same shape the other feature pages use, with the
    /// same conflict checks so two features never fight over one combination.
    @ViewBuilder
    private func shortcutRow(shortcut: GlobalShortcut, enabled: Bool, role: GlobalShortcutRole,
                             error: Binding<String?>,
                             save: @escaping (GlobalShortcut) -> Void,
                             reset: @escaping () -> Void,
                             isDefault: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NexSettingsRow("Shortcut", icon: "command") {
                HStack(spacing: 8) {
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
            }
            if let message = error.wrappedValue {
                Text(message).font(.caption).foregroundStyle(.red)
                    .padding(.leading, 50).padding(.trailing, 14).padding(.bottom, 10)
            }
        }
    }
}
