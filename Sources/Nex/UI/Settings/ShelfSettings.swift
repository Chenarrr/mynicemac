
import SwiftUI

struct ShelfSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var shelf = ShelfService.shared
    @AppStorage(DefaultsKey.shelfEnabled) private var enabled = false
    @AppStorage(DefaultsKey.shelfShortcutEnabled) private var shortcutEnabled = true
    @AppStorage(DefaultsKey.shelfShakeToOpen) private var shake = true
    @AppStorage(DefaultsKey.shelfDropZoneEnabled) private var dropZone = true
    @AppStorage(DefaultsKey.shelfEdgeDragEnabled) private var edgeDrag = false
    @AppStorage(DefaultsKey.shelfCloseAfterDrop) private var closeAfterDrop = false
    @AppStorage(DefaultsKey.shelfRemoveAfterDrop) private var removeAfterDrop = true
    @AppStorage(DefaultsKey.shelfClearOnClose) private var clearOnClose = false
    @State private var showingAppPicker = false

    var body: some View {
        NexSettingsPage(title: l10n.s.shelfName,
                        subtitle: SettingsPageSubtitles.subtitle(for: .shelf) ?? "") {
            NexSettingsGroup {
                NexToggleRow(title: l10n.s.shelfEnable, icon: "tray.full",
                             subtitle: l10n.s.shelfEnableCaption, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in
                        ShelfService.shared.syncWithPreferences()
                    }
                NexSettingsRow(l10n.s.shelfNoPermission, icon: "checkmark.shield") { EmptyView() }
            }

            NexSettingsGroup(l10n.s.shelfHowTitle) {
                VStack(alignment: .leading, spacing: 10) {
                    bullet("1", l10n.s.shelfStep1)
                    bullet("2", l10n.s.shelfStep2)
                    bullet("3", l10n.s.shelfStep3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }

            if enabled {
                NexSettingsGroup {
                    NexToggleRow(title: l10n.s.shelfShortcutToggle, icon: "keyboard",
                                 isOn: $shortcutEnabled)
                        .onChange(of: shortcutEnabled) { _, _ in
                            ShelfService.shared.syncHotkey()
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        ShortcutPreferenceRow(role: .shelf, isEnabled: shortcutEnabled) {
                            ShelfService.shared.syncHotkey()
                        }
                        if shortcutEnabled, shelf.hotkeyRegistrationFailed {
                            Text(l10n.s.shortcutUnavailable)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    NexToggleRow(title: l10n.s.shelfShakeToggle, icon: "hand.draw",
                                 subtitle: l10n.s.shelfShakeCaption, isOn: $shake)
                        .onChange(of: shake) { _, _ in
                            ShelfService.shared.syncDragMonitor()
                        }
                    NexToggleRow(title: l10n.s.shelfDropZoneToggle, icon: "square.dashed",
                                 subtitle: l10n.s.shelfDropZoneCaption, isOn: $dropZone)
                        .onChange(of: dropZone) { _, _ in
                            ShelfService.shared.syncDragMonitor()
                        }
                    NexToggleRow(title: l10n.s.shelfEdgeToggle, icon: "rectangle.righthalf.inset.filled",
                                 subtitle: l10n.s.shelfEdgeCaption, isOn: $edgeDrag)
                        .onChange(of: edgeDrag) { _, _ in
                            ShelfService.shared.syncDragMonitor()
                        }
                    NexSettingsRow(l10n.s.shelfOpenNow, icon: "tray.and.arrow.down") {
                        Button(l10n.s.shelfOpenNow) {
                            ShelfService.shared.summon()
                        }
                    }
                }

                NexSettingsGroup(l10n.s.shelfBehaviorTitle) {
                    NexToggleRow(title: l10n.s.shelfCloseAfterDrop, icon: "xmark.square",
                                 subtitle: l10n.s.shelfCloseAfterDropCaption, isOn: $closeAfterDrop)
                    NexToggleRow(title: l10n.s.shelfRemoveAfterDrop, icon: "tray.and.arrow.up",
                                 subtitle: l10n.s.shelfRemoveAfterDropCaption, isOn: $removeAfterDrop)
                    NexToggleRow(title: l10n.s.shelfClearOnClose, icon: "trash",
                                 subtitle: l10n.s.shelfClearOnCloseCaption, isOn: $clearOnClose)
                }

                NexSettingsGroup(l10n.s.shelfExclusionsTitle) {
                    if sortedExclusions.isEmpty {
                        NexSettingsRow(l10n.s.shelfExclusionsEmpty, icon: "app.dashed") { EmptyView() }
                    } else {
                        ForEach(sortedExclusions, id: \.self) { bundleID in
                            NexSettingsRow(InstalledApps.name(for: bundleID),
                                           image: InstalledApps.icon(for: bundleID)) {
                                Button {
                                    shelf.removeAutomaticExclusion(bundleID)
                                } label: {
                                    Image(systemName: "minus.circle.fill").accessibilityLabel("Remove")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.nexPress)
                            }
                        }
                    }
                    NexSettingsRow(l10n.s.autoQuitAddApp, icon: "plus.app",
                                   subtitle: l10n.s.shelfExclusionsCaption) {
                        Button {
                            showingAppPicker = true
                        } label: {
                            Label(l10n.s.autoQuitAddApp, systemImage: "plus")
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingAppPicker) {
            appPickerSheet
        }
    }

    private var sortedExclusions: [String] {
        shelf.automaticExclusions.sorted {
            InstalledApps.name(for: $0)
                .localizedCaseInsensitiveCompare(InstalledApps.name(for: $1)) == .orderedAscending
        }
    }

    private var appPickerSheet: some View {
        let excluded = Set(shelf.automaticExclusions)
        return AppPickerView {
            showingAppPicker = false
        } onSelect: { url in
            showingAppPicker = false
            guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
            shelf.addAutomaticExclusion(bundleID)
        } loadApps: {
            InstalledApps.installedBundleApplications(excluding: excluded)
        }
    }

    private func bullet(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.nex(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.primary.opacity(0.12)))
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
