import SwiftUI

/// Settings › Wallpaper: the whole living-wallpaper feature on one page, in the
/// same window and the same look as everything else in Nex. The library and
/// what each display shows, the lock screen, and when playback rests.
struct WallpaperSettings: View {
    @ObservedObject private var service = NexwallService.shared
    @AppStorage(DefaultsKey.nexwallShortcutEnabled) private var shortcutEnabled = true
    @AppStorage(DefaultsKey.nexwallShortcut) private var shortcutRaw = GlobalShortcut.nexwallDefault.storageValue
    @State private var tab = Tab.wallpapers
    @State private var filter = LibraryFilter()
    @State private var shortcutError: String?
    @State private var isDropTargeted = false

    enum Tab: Hashable { case wallpapers, lockScreen, playback }

    private var shortcut: GlobalShortcut {
        GlobalShortcut(storageValue: shortcutRaw) ?? .nexwallDefault
    }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.wallpaper),
                        subtitle: SettingsPageSubtitles.subtitle(for: .wallpaper) ?? "") {
            if let reason = service.blockedReason {
                NexSettingsGroup {
                    NexSettingsRow("One moment", icon: "arrow.triangle.2.circlepath", subtitle: reason) {
                        ProgressView().controlSize(.small)
                    }
                }
            } else if let model = service.model {
                content(model)
                    .environment(model)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .onAppear { service.syncWithPreferences() }
    }

    @ViewBuilder
    private func content(_ model: AppModel) -> some View {
        NexSettingsGroup {
            NexToggleRow(title: "Play wallpapers", icon: AppFeature.nexwall.symbolName,
                         subtitle: model.isEnabled ? "Playing on every display" : "Paused",
                         isOn: Binding(get: { model.isEnabled }, set: { model.setEnabled($0) }))
            if model.library.entries.count > 1 {
                NexSettingsRow("Next wallpaper", icon: "forward.end") {
                    Button("Next") { model.rotateNow() }
                }
            }
            NexToggleRow(title: "Play or pause with a shortcut", icon: "keyboard", isOn: $shortcutEnabled)
                .onChange(of: shortcutEnabled) { _, _ in service.syncWithPreferences() }
            ShortcutRecorderRow(shortcut: shortcut, enabled: shortcutEnabled, role: .nexwall,
                                error: $shortcutError,
                                save: { shortcutRaw = $0.storageValue; service.syncWithPreferences() },
                                reset: { shortcutRaw = GlobalShortcut.nexwallDefault.storageValue
                                         service.syncWithPreferences() },
                                isDefault: shortcut == .nexwallDefault)
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { model.lastError != nil },
                                    set: { if !$0 { model.lastError = nil } })) {
            Button("OK") { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }

        NexSegmented(options: [(Tab.wallpapers, "Wallpapers"), (.lockScreen, "Lock Screen"),
                               (.playback, "Playback")],
                     selection: $tab)
            .frame(maxWidth: .infinity, alignment: .center)

        switch tab {
        case .wallpapers:
            VStack(alignment: .leading, spacing: 16) {
                finder(model)
                WallpapersPane(filter: $filter)
            }
            // Drop anywhere on the library: it lands in it.
            .dropDestination(for: URL.self) { urls, _ in
                let media = urls.filter { MediaKind.of($0) != nil }
                guard !media.isEmpty else { return false }
                Task { await model.importMedia(at: media) }
                return true
            } isTargeted: { isDropTargeted = $0 }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
                        .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                        .allowsHitTesting(false)
                }
            }
        case .lockScreen:
            LockScreenPane()
        case .playback:
            GeneralPane()
        }

        if model.isRendering {
            NexSettingsGroup {
                NexSettingsRow(model.renderLabel.isEmpty ? "Fitting to your displays" : model.renderLabel,
                               icon: "wand.and.stars", subtitle: "\(Int(model.renderProgress * 100))%") {
                    HStack(spacing: 10) {
                        ProgressView(value: model.renderProgress).frame(width: 140)
                        Button("Stop") { model.renders.cancelAll() }
                    }
                }
            }
        }
    }

    /// Search and tags, above the library.
    private func finder(_ model: AppModel) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search wallpapers", text: $filter.query)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(SettingsShellStyle.cardFill, in: .rect(cornerRadius: NexRadius.scaled(10)))
            .overlay {
                RoundedRectangle(cornerRadius: NexRadius.scaled(10)).strokeBorder(SettingsShellStyle.edge)
            }
            if !model.library.allTags.isEmpty {
                Menu {
                    Button("All Tags") { filter.tag = nil }
                    Divider()
                    ForEach(model.library.allTags, id: \.self) { tag in
                        Button(tag) { filter.tag = tag }
                    }
                } label: {
                    Label(filter.tag ?? "Tags", systemImage: "tag")
                }
                .fixedSize()
            }
        }
    }
}
