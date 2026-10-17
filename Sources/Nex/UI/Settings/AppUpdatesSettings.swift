
import SwiftUI

struct AppUpdatesSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var updates = AppUpdatesService.shared
    @AppStorage(DefaultsKey.appUpdatesCheckFrequency)
    private var frequencyRaw = AppUpdatesSupport.CheckFrequency.off.rawValue
    @AppStorage(DefaultsKey.appUpdatesNotify) private var notify = true
    @AppStorage(DefaultsKey.appUpdatesIncludeHomebrewApps) private var includeHomebrewApps = true
    @AppStorage(DefaultsKey.appUpdatesIncludeAppStore) private var includeAppStore = true
    @AppStorage(DefaultsKey.appUpdatesIncludeOnlineCatalog)
    private var includeOnlineCatalog = true
    @AppStorage(DefaultsKey.panelUtilityAppUpdates) private var showInPanel = true

    private var text: AppUpdateStrings { FeatureStrings.appUpdates(l10n.language) }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.appUpdates), subtitle: SettingsPageSubtitles.pageSubtitle(.appUpdates)) {
            NexSettingsGroup(text.pageTitle) {
                NexSettingsNote(text.caption)
                AppUpdatesListView()
                    .padding(.vertical, 2)
            }

            NexSettingsGroup(text.frequencyLabel) {
                NexSettingsRow(text.frequencyLabel, icon: "text.alignleft") {
                    Picker("", selection: frequencyBinding) {
                        Text(text.frequencyOff).tag(AppUpdatesSupport.CheckFrequency.off)
                        Text(text.frequencyDaily).tag(AppUpdatesSupport.CheckFrequency.daily)
                        Text(text.frequencyWeekly).tag(AppUpdatesSupport.CheckFrequency.weekly)
                    }
                        .labelsHidden()
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
                if let next = updates.nextCheck {
                    NexSettingsNote(String(format: text.nextCheckFormat, nextCheckText(next)))
                }
                NexToggleRow(title: text.notifyToggle, icon: "bell", isOn: $notify)
                    .disabled(AppUpdatesSupport.CheckFrequency.sanitized(frequencyRaw) == .off)
                    .onChange(of: notify) { _, value in
                        guard value else { return }
                        Notifier.requestPermission()
                    }
            }

            NexSettingsGroup(text.sourcesTitle) {
                NexToggleRow(title: text.includeHomebrewToggle, icon: "text.alignleft", isOn: $includeHomebrewApps)
                    .disabled(includeHomebrewApps && enabledSourceCount == 1)
                    .onChange(of: includeHomebrewApps) { _, _ in
                        updates.sourceSelectionDidChange()
                    }
                NexToggleRow(title: text.includeStoreToggle, icon: "text.alignleft", subtitle: text.includeStoreCaption, isOn: $includeAppStore)
                    .disabled(includeAppStore && enabledSourceCount == 1)
                    .onChange(of: includeAppStore) { _, _ in
                        updates.sourceSelectionDidChange()
                    }
                NexToggleRow(title: text.includeOnlineToggle, icon: "text.alignleft", subtitle: text.includeOnlineCaption, isOn: $includeOnlineCatalog)
                    .disabled(includeOnlineCatalog && enabledSourceCount == 1)
                    .onChange(of: includeOnlineCatalog) { _, _ in
                        updates.sourceSelectionDidChange()
                    }
            }

            NexSettingsGroup {
                NexToggleRow(title: text.showInPanel, icon: "rectangle.on.rectangle", isOn: $showInPanel)
            }
        }
        .onAppear { updates.checkIfNeeded() }
    }

    private var frequencyBinding: Binding<AppUpdatesSupport.CheckFrequency> {
        Binding {
            AppUpdatesSupport.CheckFrequency.sanitized(frequencyRaw)
        } set: { frequency in
            frequencyRaw = frequency.rawValue
            AppUpdatesService.shared.syncWithPreferences()
            if frequency != .off, notify { Notifier.requestPermission() }
        }
    }

    private var enabledSourceCount: Int {
        [includeHomebrewApps, includeAppStore, includeOnlineCatalog].filter { $0 }.count
    }

    private func nextCheckText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.locale = .current
        return formatter.string(from: date)
    }
}
