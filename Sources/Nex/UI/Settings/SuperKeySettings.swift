
import SwiftUI

struct SuperKeySettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var superKey = SuperKeyService.shared
    @AppStorage(DefaultsKey.superKeyEnabled) private var enabled = false
    @AppStorage(DefaultsKey.superKeySource) private var sourceRaw = SuperKeySource.capsLock.rawValue
    @AppStorage(DefaultsKey.superKeyModifiers) private var modifierStorage =
        SuperKeySupport.defaultModifierStorageValue
    @AppStorage(DefaultsKey.superKeySoloAction) private var soloActionRaw = SuperKeySoloAction.none.rawValue
    @AppStorage(DefaultsKey.commandTapMissionControl) private var commandTapMissionControl = false

    private var text: SuperKeyStrings { FeatureStrings.superKey(l10n.language) }

    private struct ModifierChoice: Identifiable {
        let modifier: GlobalShortcutModifiers
        let symbol: String
        let name: String
        var id: String { name }
    }

    private let modifierChoices = [
        ModifierChoice(modifier: .shift, symbol: "⇧", name: "Shift"),
        ModifierChoice(modifier: .control, symbol: "⌃", name: "Control"),
        ModifierChoice(modifier: .option, symbol: "⌥", name: "Option"),
        ModifierChoice(modifier: .command, symbol: "⌘", name: "Command"),
    ]

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.superKey), subtitle: SettingsPageSubtitles.pageSubtitle(.superKey)) {
            NexSettingsGroup(text.pageTitle) {
                NexToggleRow(title: text.enableToggle, icon: "command", isOn: $enabled)
                    .onChange(of: enabled) { _, value in
                        SuperKeyService.shared.syncWithPreferences()
                        guard value, !permissions.accessibility else { return }
                        permissions.requestAccessibility()
                        permissions.openAccessibilitySettings()
                    }
                NexSettingsRow(text.sourceKey, icon: "keyboard", subtitle: text.enableCaption) {
                    Picker("", selection: sourceBinding) {
                        ForEach(SuperKeySource.allCases) { source in
                            Text(text.sourceLabel(source)).tag(source)
                        }
                    }
                        .labelsHidden()
                        .frame(width: 200)
                }
                Label(text.modifierKeysNote, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                diagram
                if enabled, let failure = superKey.mappingFailure {
                    Label(text.mappingFailure(failure),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if enabled, superKey.isPausedForApplication {
                    Label(FeatureStrings.mouseExceptions(l10n.language).pausedSuperKey,
                          systemImage: "pause.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if enabled, superKey.isRunning {
                    Label(text.activeNow, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            // No remapping behind this one: the key is only listened to, so
            // Command stays Command for clicks and every shortcut.
            NexSettingsGroup(text.bothCommandsKey) {
                NexToggleRow(title: text.soloMissionControl, icon: "rectangle.3.group", isOn: $commandTapMissionControl)
                    .onChange(of: commandTapMissionControl) { _, _ in
                        CommandTapService.shared.syncWithPreferences()
                    }
            }

            NexSettingsGroup(text.soloSection) {
                NexSettingsRow(text.soloSection, icon: "hand.tap", subtitle: text.soloCaption) {
                    Picker("", selection: soloBinding) {
                        Text(text.soloNothing).tag(SuperKeySoloAction.none)
                        Text(text.soloCapsLock).tag(SuperKeySoloAction.capsLock)
                        Text(text.soloInputSource).tag(SuperKeySoloAction.inputSource)
                        Text(text.soloEscape).tag(SuperKeySoloAction.escape)
                        Text(text.soloMissionControl).tag(SuperKeySoloAction.missionControl)
                    }
                    // A menu: hidden labels would also hide every radio button's name.
                    .labelsHidden()
                    .frame(width: 200)
                }
            }
            .disabled(!enabled)

            if enabled {
                MouseExceptionsList(scope: .superKey)
            }

            if enabled, !permissions.accessibility {
                NexSettingsGroup(l10n.s.permissionRequired) {
                    PermissionRow(kind: .accessibility)
                }
            }
        }
    }

    /// The whole feature in one line: the key you hold, and the keys it stands
    /// for. Dimmed while the feature is off, so the page reads the same
    /// either way without pretending to be active.
    private var diagram: some View {
        HStack(spacing: 10) {
            VStack(spacing: 3) {
                keyCap(text.sourceLabel(source),
                       symbol: source == .capsLock ? "capslock" : nil,
                       wide: true)
                Text(text.holdHint)
                    .font(.nex(size: 10))
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "arrow.right")
                .font(.nex(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 14)
            HStack(spacing: 5) {
                ForEach(modifierChoices) { choice in
                    modifierKeyCap(choice)
                }
            }
            .padding(.bottom, 14)
        }
        .opacity(enabled ? 1 : 0.5)
        .animation(.easeInOut(duration: 0.18), value: enabled)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 4)
    }

    private func keyCap(_ title: String, symbol: String?, wide: Bool) -> some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.nex(size: 11, weight: .semibold))
            }
            Text(title)
                .font(.nex(size: 12, weight: .medium))
        }
        .frame(minWidth: wide ? 84 : 30, minHeight: 30)
        .background(
            RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12))
        )
    }

    private func modifierKeyCap(_ choice: ModifierChoice) -> some View {
        let selected = selectedModifiers.contains(choice.modifier)
        return Button {
            toggle(choice.modifier)
        } label: {
            Text(choice.symbol)
                .font(.nex(size: 12, weight: .medium))
                .frame(minWidth: 30, minHeight: 30)
                .foregroundStyle(selected ? Theme.accent : Color.secondary)
                .background(
                    RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                        .fill(selected
                            ? Theme.accent.opacity(0.14)
                            : Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                        .strokeBorder(selected
                            ? Theme.accent.opacity(0.45)
                            : Color.primary.opacity(0.1))
                )
        }
        .buttonStyle(.nexPress)
        .disabled(!enabled || (selected && !canRemove(choice.modifier)))
        .help(choice.name)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var selectedModifiers: GlobalShortcutModifiers {
        SuperKeySupport.modifiers(from: modifierStorage)
    }

    private var source: SuperKeySource { SuperKeySource.sanitized(sourceRaw) }

    private var sourceBinding: Binding<SuperKeySource> {
        Binding {
            source
        } set: { source in
            sourceRaw = source.rawValue
            SuperKeyService.shared.syncWithPreferences()
        }
    }

    private func toggle(_ modifier: GlobalShortcutModifiers) {
        var next = selectedModifiers
        if next.contains(modifier) {
            next.remove(modifier)
        } else {
            next.insert(modifier)
        }
        guard next.hasPrimaryModifier else { return }
        modifierStorage = SuperKeySupport.storageValue(for: next)
        SuperKeyService.shared.syncWithPreferences()
    }

    private func canRemove(_ modifier: GlobalShortcutModifiers) -> Bool {
        var remaining = selectedModifiers
        remaining.remove(modifier)
        return remaining.hasPrimaryModifier
    }

    private var soloBinding: Binding<SuperKeySoloAction> {
        Binding {
            SuperKeySoloAction.sanitized(soloActionRaw)
        } set: { action in
            soloActionRaw = action.rawValue
            SuperKeyService.shared.syncWithPreferences()
        }
    }
}
