
import SwiftUI

struct ClipboardSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var history = ClipboardHistoryService.shared
    @ObservedObject private var pastePlain = PastePlainService.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.pastePlainEnabled) private var pastePlainEnabled = false
    @AppStorage(DefaultsKey.clipboardHistoryEnabled) private var enabled = false
    @AppStorage(DefaultsKey.clipboardHistoryLimit) private var limit = 50
    @AppStorage(DefaultsKey.clipboardHistorySkipSensitive) private var skipSensitive = true
    @AppStorage(DefaultsKey.clipboardHistoryIncludeImagesFiles) private var includeImagesFiles = true
    @AppStorage(DefaultsKey.clipboardHistoryShortcutEnabled) private var shortcutEnabled = true
    @AppStorage(DefaultsKey.panelUtilityClipboard) private var showInPanel = true
    @AppStorage(DefaultsKey.finderPasteImageAsFile) private var pasteImageAsFile = false
    @AppStorage(DefaultsKey.clipboardAutoClearOnDelay) private var autoClearOnDelay = false
    @AppStorage(DefaultsKey.clipboardAutoClearDelay)
    private var autoClearDelay = Defaults.defaultClipboardAutoClearDelay
    @AppStorage(DefaultsKey.clipboardAutoClearOnSleep) private var autoClearOnSleep = false
    @AppStorage(DefaultsKey.clipboardAutoClearOnDisplaySleep) private var autoClearOnDisplaySleep = false
    @AppStorage(DefaultsKey.clipboardAutoClearOnScreenLock) private var autoClearOnScreenLock = false
    @AppStorage(DefaultsKey.clipboardHistoryOCR) private var recognizeText = true
    @AppStorage(DefaultsKey.clipboardQuickPasteKeys) private var quickPasteKeys = true
    @AppStorage(DefaultsKey.clipboardSaveScreenshots) private var saveScreenshots = false

    private var text: ClipboardFeatureStrings {
        FeatureStrings.clipboard(l10n.language)
    }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.clipboard), subtitle: SettingsPageSubtitles.pageSubtitle(.clipboard)) {
            if AppFeature.clipboardHistory.isAvailable {
                NexSettingsGroup {
                    NexToggleRow(title: text.enable, icon: "text.alignleft", subtitle: text.caption, isOn: $enabled)
                        .onChange(of: enabled) { _, _ in
                            ClipboardHistoryService.shared.syncWithPreferences()
                        }
                    Text(text.localNote)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    if enabled, history.isRunning {
                        Label(text.active, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                .settingsSectionAnchor(.clipboardHistory)

                clipboardShortcutSection

                NexSettingsGroup {
                    NexToggleRow(title: text.includeImagesFiles, icon: "photo", subtitle: text.includeImagesFilesCaption, isOn: $includeImagesFiles)
                        .disabled(!enabled)
                    NexToggleRow(title: text.skipSensitive, icon: "lock", subtitle: text.skipSensitiveCaption, isOn: $skipSensitive)
                        .disabled(!enabled)
                    // ponytail: English only, like the rest of what this fork adds.
                    NexToggleRow(title: "Read text in copied images", icon: "photo", subtitle: "Screenshots and images become searchable by the words in them. Done on this Mac.", isOn: $recognizeText)
                        .disabled(!enabled)
                    NexToggleRow(title: "Paste with ⌃⌘1 to ⌃⌘9", icon: "doc.on.clipboard", subtitle: "Pastes the first nine clips straight into the app in front. Search with @link, @image, @color, @code or @ and an app name.", isOn: $quickPasteKeys)
                        .disabled(!enabled)
                        .onChange(of: quickPasteKeys) { _, _ in ClipboardQuickPasteHotkeys.shared.syncWithPreferences() }
                    NexToggleRow(title: "Save screenshots to the history", icon: "camera.viewfinder",
                                 subtitle: "Every screenshot macOS takes lands here too, searchable by its text. ⌃⌘↓ pastes clips one after another.",
                                 isOn: $saveScreenshots)
                        .disabled(!enabled)
                        .onChange(of: saveScreenshots) { _, _ in ScreenshotHistoryWatcher.shared.syncWithPreferences() }
                    ClipboardIgnoredAppsList()
                        .disabled(!enabled)
                    NexSettingsRow(text.limit, icon: "text.alignleft") {
                        Picker("", selection: $limit) {
                            ForEach(Defaults.allowedClipboardHistoryLimits, id: \.self) { value in
                                Text(value == 0 ? text.limitUnlimited : "\(value)").tag(value)
                            }
                        }
                            .labelsHidden()
                            .frame(width: 200)
                        .disabled(!enabled)
                    }
                }

                // Its own section because it is the one setting here that keeps
                // working with capture off: the panel entry stays, saying so,
                // and still opens the saved items. Sitting among the disabled
                // rows it read as one that had been missed.
                NexSettingsGroup {
                    NexToggleRow(title: text.showInPanel, icon: "rectangle.on.rectangle", isOn: $showInPanel)
                }

                clipboardAutoClearSection
            }

            if AppFeature.finderCutPaste.isAvailable {
                NexSettingsGroup {
                    NexToggleRow(title: text.pasteImageAsFile, icon: "doc.on.clipboard", subtitle: text.pasteImageAsFileCaption, isOn: $pasteImageAsFile)
                        .onChange(of: pasteImageAsFile) { _, _ in
                            FinderCutPaste.shared.syncWithPreferences()
                        }
                    if pasteImageAsFile, !permissions.accessibility {
                        PermissionRow(kind: .accessibility)
                    }
                }
            }

            if AppFeature.pastePlain.isAvailable {
                NexSettingsGroup {
                    NexToggleRow(title: l10n.s.pastePlainName, icon: "doc.on.clipboard", subtitle: l10n.s.pastePlainCaption, isOn: $pastePlainEnabled)
                        .onChange(of: pastePlainEnabled) { _, _ in
                            PastePlainService.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .pastePlain,
                                          isEnabled: pastePlainEnabled) {
                        PastePlainService.shared.syncWithPreferences()
                    }
                    if pastePlainEnabled, pastePlain.shortcutRegistrationFailed {
                        NexSettingsNote(l10n.s.shortcutUnavailable, color: .orange)
                    }
                    if pastePlainEnabled, !permissions.accessibility {
                        PermissionRow(kind: .accessibility)
                    }
                } header: {
                    Text(l10n.s.pastePlainName)
                }
                .settingsSectionAnchor(.pastePlain)
            }

            if AppFeature.clipboardHistory.isAvailable {
                clipboardStatsSection
            }
        }
        .onAppear {
            limit = Defaults.sanitizedClipboardHistoryLimit(limit)
            autoClearDelay = Defaults.sanitizedClipboardAutoClearDelay(autoClearDelay)
        }
        .onChange(of: limit) { _, value in
            let sanitized = Defaults.sanitizedClipboardHistoryLimit(value)
            if sanitized != value { limit = sanitized }
            ClipboardHistoryService.shared.trimToLimit()
        }
        // No syncWithPreferences() here, unlike the auto-clear toggles: the
        // running poll reads this value from UserDefaults on every tick, so a
        // new delay takes effect on the next one. Syncing would just tear the
        // timer down and restart the wait.
        .onChange(of: autoClearDelay) { _, value in
            let sanitized = Defaults.sanitizedClipboardAutoClearDelay(value)
            if sanitized != value { autoClearDelay = sanitized }
        }
    }

    @ViewBuilder
    private var clipboardShortcutSection: some View {
        NexSettingsGroup(text.shortcut) {
            NexToggleRow(title: text.shortcut, icon: "keyboard", isOn: $shortcutEnabled)
                .onChange(of: shortcutEnabled) { _, _ in
                    ClipboardHistoryService.shared.syncHotkey()
                }
                .disabled(!enabled)
            ShortcutPreferenceRow(role: .clipboard,
                                  isEnabled: enabled && shortcutEnabled,
                                  additionalConflict: WindowLayoutService.shared.shortcutConflictTitle) {
                ClipboardHistoryService.shared.syncHotkey()
            }
            if enabled, shortcutEnabled, history.shortcutRegistrationFailed {
                NexSettingsNote(l10n.s.shortcutUnavailable, color: .orange)
            }
            NexSettingsNote(text.shortcutCaption)
            Button {
                ClipboardHistoryService.shared.showHistoryWindow()
            } label: {
                Label(text.shortcut, systemImage: "doc.on.clipboard")
            }
            .disabled(history.entries.isEmpty)
        }
    }

    // Never disabled by the capture toggle, unlike the sections above it:
    // emptying the pasteboard is a security setting in its own right, and
    // someone who keeps no history is exactly who reaches for it.
    @ViewBuilder
    private var clipboardAutoClearSection: some View {
        NexSettingsGroup {
            HStack {
                NexToggleRow(title: text.autoClearEnable, icon: "trash", isOn: $autoClearOnDelay)
                    .onChange(of: autoClearOnDelay) { _, _ in
                        ClipboardAutoClearService.shared.syncWithPreferences()
                    }
                TextField("", value: $autoClearDelay, formatter: Self.delayFieldFormatter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                    .disabled(!autoClearOnDelay)
                Text(text.autoClearSecondsSuffix)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            NexToggleRow(title: text.autoClearOnSleep, icon: "trash", isOn: $autoClearOnSleep)
                .onChange(of: autoClearOnSleep) { _, _ in
                    ClipboardAutoClearService.shared.syncWithPreferences()
                }
            NexToggleRow(title: text.autoClearOnDisplaySleep, icon: "trash", isOn: $autoClearOnDisplaySleep)
                .onChange(of: autoClearOnDisplaySleep) { _, _ in
                    ClipboardAutoClearService.shared.syncWithPreferences()
                }
            NexToggleRow(title: text.autoClearOnScreenLock, icon: "trash", subtitle: text.autoClearCaption, isOn: $autoClearOnScreenLock)
                .onChange(of: autoClearOnScreenLock) { _, _ in
                    ClipboardAutoClearService.shared.syncWithPreferences()
                }
        }
    }

    private static let delayFieldFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = NSNumber(value: Defaults.allowedClipboardAutoClearDelayRange.lowerBound)
        formatter.maximum = NSNumber(value: Defaults.allowedClipboardAutoClearDelayRange.upperBound)
        formatter.usesGroupingSeparator = false
        return formatter
    }()

    private var clipboardStatsSection: some View {
            NexSettingsGroup {
                HStack {
                    Text("\(history.pinnedEntries.count)")
                    Text(text.pinned)
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("\(history.recentEntries.count)")
                    Text(text.recent)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(text.clearRecent) {
                        history.clearRecent()
                    }
                    .disabled(history.recentEntries.isEmpty)
                    Button(text.clearAll) {
                        history.clearAll()
                    }
                    .disabled(history.recentEntries.isEmpty)
                }
            }
    }
}
