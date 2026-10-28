
import AppKit
import SwiftUI

/// System-Settings-style window: a sidebar of pages on the left, the selected
/// page on the right. Scales cleanly as features are added, and gives each
/// feature a page of its own with room for examples and advanced options.
struct SettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var router = SettingsRouter.shared
    @ObservedObject private var features = FeatureRuntime.shared
    /// Read so the sidebar's New badge leaves as soon as the hub is seen.
    @AppStorage(DefaultsKey.featuresSeen) private var featuresSeen: String?
    @AppStorage(DefaultsKey.superKeySource) private var superKeySourceRaw =
        SuperKeySource.capsLock.rawValue
    @State private var searchQuery = ""
    @State private var activeSearchIndex: Int?
    @FocusState private var sidebarSearchFocused: Bool
    @Namespace private var sidebarSelection
    /// Read so a window style change redraws the sidebar card at once.
    @AppStorage(DefaultsKey.windowStyle) private var windowStyle = NexWindowStyle.depth.rawValue
    /// Corners and density reshape the sidebar the moment they change.
    @ObservedObject private var appearance = AppAppearanceController.shared

    private struct SearchResultsSnapshot: Equatable {
        let query: String
        let groups: [SettingsSearchGroup]

        var isBlank: Bool {
            query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        var items: [SettingsSearchSuggestion] {
            groups.flatMap { group in
                (group.parentMatches ? [group.parentSuggestion] : []) + group.suggestions
            }
        }

        var ids: [SettingsSearchSuggestion.ID] { items.map(\.id) }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.query == rhs.query && lhs.ids == rhs.ids
        }
    }

    /// The one map of pages, shared with the command bar (SettingsDirectory).
    private var sidebarSections: [(title: String, items: [SettingsDirectoryItem])] {
        SettingsDirectory.sections(
            l10n.s,
            language: l10n.language,
            superKeySource: SuperKeySource.sanitized(superKeySourceRaw)
        )
    }

    var body: some View {
        let searchResults = SearchResultsSnapshot(
            query: searchQuery,
            groups: SettingsSearchSupport.groupedMatchingItems(
                query: searchQuery,
                items: SettingsDirectory.searchItems(l10n.s, language: l10n.language),
                isAvailable: { features.isAvailable($0) })
        )

        ZStack(alignment: .top) {
            SettingsShellBackground()
            VStack(spacing: 0) {
                SettingsTitlePill(pageTitle: pageTitle ?? AppInfo.name)
                    .frame(height: 46)
                HStack(spacing: 0) {
                    sidebarCard(searchResults: searchResults)
                        .frame(width: SettingsShellStyle.sidebarWidth)
                        .padding(.leading, 12)
                        .padding(.bottom, 12)
                    // The detail must report the space it was given, never the
                    // height of its content: a page with a few hundred rows
                    // (Kill Process) would otherwise grow the whole window.
                    GeometryReader { geometry in
                        VStack(spacing: 0) {
                            if !SettingsPageSubtitles.drawsOwnHeader(router.page), let title = pageTitle {
                                SettingsPageHeader(title: title,
                                                   subtitle: SettingsPageSubtitles.subtitle(for: router.page))
                            }
                            detail
                                // Forms show the window's glow through, so
                                // every page sits on the same ground.
                                .scrollContentBackground(.hidden)
                        }
                            .environment(\.settingsPage, router.page)
                            .settingsSectionFocus(for: router.page)
                            .id(router.page)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)),
                                                    removal: .opacity))
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                    }
                    .animation(AppAppearanceController.shared.motion.spring, value: router.page)
                }
            }
        }
        .frame(minWidth: 772, maxWidth: .infinity, minHeight: 528, maxHeight: .infinity)
        .onAppear { ensureVisiblePage() }
        .onChange(of: features.revision) { _, _ in ensureVisiblePage() }
        .onChange(of: searchResults, initial: true) { previous, current in
            updateSearchSelection(previous: previous, current: current)
        }
        .onChange(of: router.requestID) { _, _ in
            searchQuery = ""
            activeSearchIndex = nil
            ensureVisiblePage()
        }
    }

    /// The sidebar's own name for the page, so title and sidebar always agree.
    private var pageTitle: String? {
        sidebarSections.lazy.flatMap(\.items).first { $0.page == router.page }?.title
    }

    private var hasSearchQuery: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// A floating card: the app, the search field, then every page grouped
    /// under small capital headers. Rows are drawn here rather than by a
    /// List so the selection can slide between them.
    private func sidebarCard(searchResults: SearchResultsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsBrandHeader { router.page = .about }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)
            SidebarSearchField(query: $searchQuery, isFocused: $sidebarSearchFocused)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        if hasSearchQuery {
                            searchResultRows(searchResults)
                        } else {
                            pageRows
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.never)
                .onChange(of: activeSearchIndex) { _, index in
                    guard let index, searchResults.items.indices.contains(index) else { return }
                    withAnimation(AppAppearanceController.shared.motion.spring) {
                        proxy.scrollTo(searchResults.items[index].id)
                    }
                }
            }
            .background {
                SearchKeyMonitor(customSearchFocused: sidebarSearchFocused) { keyCode in
                    handleSearchKey(keyCode, searchResults: searchResults.items)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: NexRadius.scaled(SettingsShellStyle.sidebarRadius), style: .continuous)
                .fill(SettingsShellStyle.sidebarFill)
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NexRadius.scaled(SettingsShellStyle.sidebarRadius), style: .continuous)
                .strokeBorder(SettingsShellStyle.edge)
        )
    }

    @ViewBuilder
    private var pageRows: some View {
        ForEach(sidebarSections, id: \.title) { section in
            let items = section.items.filter {
                FeatureVisibilitySupport.isPageVisible($0.page) { $0.isAvailable }
            }
            if !items.isEmpty {
                SidebarSectionHeader(title: section.title)
                ForEach(items) { item in
                    SidebarPageRow(title: item.title, icon: item.icon,
                                   isSelected: router.page == item.page, namespace: sidebarSelection,
                                   badge: item.page == .features && featuresSeen != nil && AppFeature.hasNew
                                       ? "New" : nil) {
                        withAnimation(AppAppearanceController.shared.motion.spring) {
                            router.page = item.page
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func searchResultRows(_ searchResults: SearchResultsSnapshot) -> some View {
        if searchResults.groups.isEmpty {
            Text(l10n.s.settingsSearchPlaceholder)
                .font(.nex(size: 12))
                .foregroundStyle(.secondary)
                .padding(10)
        }
        ForEach(searchResults.groups) { group in
            searchRow(group.parentSuggestion, title: group.pageItem.title, icon: group.pageItem.icon,
                      indent: false, searchResults: searchResults)
            ForEach(group.suggestions) { suggestion in
                searchRow(suggestion, title: suggestion.title, icon: suggestion.icon,
                          indent: true, searchResults: searchResults)
            }
        }
    }

    private func searchRow(_ suggestion: SettingsSearchSuggestion, title: String, icon: String,
                           indent: Bool, searchResults: SearchResultsSnapshot) -> some View {
        let isSelected = searchResults.items.firstIndex { $0.id == suggestion.id } == activeSearchIndex
        return SidebarPageRow(title: title, icon: icon, isSelected: isSelected, namespace: sidebarSelection,
                              emphasized: !indent) {
            requestSearchItem(suggestion)
        }
        .padding(.leading, indent ? 16 : 0)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .id(suggestion.id)
    }

    private func handleSearchKey(_ keyCode: UInt16,
                                  searchResults: [SettingsSearchSuggestion]) -> Bool {
        switch keyCode {
        case 126: // Up
            guard !searchResults.isEmpty else { return false }
            activeSearchIndex = SettingsSearchSupport.moveSelection(
                index: activeSearchIndex, delta: -1, count: searchResults.count)
            return true
        case 125: // Down
            guard !searchResults.isEmpty else { return false }
            activeSearchIndex = SettingsSearchSupport.moveSelection(
                index: activeSearchIndex, delta: 1, count: searchResults.count)
            return true
        case 36, 76: // Return / Keypad Enter
            guard let index = activeSearchIndex,
                  searchResults.indices.contains(index) else { return false }
            requestSearchItem(searchResults[index])
            return true
        default:
            return false
        }
    }

    private func updateSearchSelection(previous: SearchResultsSnapshot,
                                       current: SearchResultsSnapshot) {
        guard !current.isBlank, !current.items.isEmpty else {
            activeSearchIndex = nil
            return
        }
        if previous.query != current.query {
            activeSearchIndex = 0
        } else if previous.ids != current.ids {
            activeSearchIndex = SettingsSearchSupport.reconciledSelection(
                index: activeSearchIndex,
                previousIDs: previous.ids,
                resultIDs: current.ids)
        }
    }

    private struct SearchKeyMonitor: NSViewRepresentable {
        var customSearchFocused: Bool
        var handleKey: (UInt16) -> Bool

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            context.coordinator.install(for: view)
            return view
        }

        func updateNSView(_ nsView: NSView, context: Context) {
            context.coordinator.customSearchFocused = customSearchFocused
            context.coordinator.handleKey = handleKey
        }

        func makeCoordinator() -> Coordinator {
            Coordinator(customSearchFocused: customSearchFocused, handleKey: handleKey)
        }

        static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
            coordinator.removeMonitor()
        }

        final class Coordinator: NSObject {
            var customSearchFocused: Bool
            var handleKey: (UInt16) -> Bool
            private var monitor: Any?

            init(customSearchFocused: Bool, handleKey: @escaping (UInt16) -> Bool) {
                self.customSearchFocused = customSearchFocused
                self.handleKey = handleKey
            }

            func install(for view: NSView) {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
                    [weak self, weak view] event in
                    guard let self, let view, let window = view.window,
                          event.window === window,
                          Self.isNavigationKey(event),
                          let editor = window.firstResponder as? NSTextView,
                          editor.isFieldEditor,
                          (customSearchFocused || Self.isSidebarSearchEditor(editor, near: view)),
                          !editor.hasMarkedText() else { return event }
                    return handleKey(event.keyCode) ? nil : event
                }
            }

            func removeMonitor() {
                guard let monitor else { return }
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }

            private static func isNavigationKey(_ event: NSEvent) -> Bool {
                let blockedModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
                guard event.modifierFlags.intersection(blockedModifiers).isEmpty else { return false }
                return [UInt16(126), 125, 36, 76].contains(event.keyCode)
            }

            private static func isSidebarSearchEditor(_ editor: NSTextView,
                                                      near monitorView: NSView) -> Bool {
                guard let searchField = editor.delegate as? NSSearchField else { return false }
                let searchMidX = searchField.convert(searchField.bounds, to: nil).midX
                let sidebarFrame = monitorView.convert(monitorView.bounds, to: nil)
                return sidebarFrame.minX...sidebarFrame.maxX ~= searchMidX
            }
        }
    }

    private func requestSearchItem(_ suggestion: SettingsSearchSuggestion) {
        activeSearchIndex = nil
        let routed = SettingsSearchSupport.route(for: suggestion)
        router.request(routed.destination, targetFeature: routed.targetFeature)
    }

    /// The selected page can leave the sidebar when its last feature is
    /// switched off in the hub; fall back to the hub itself, where the
    /// feature can be brought back.
    private func ensureVisiblePage() {
        if !FeatureVisibilitySupport.isPageVisible(router.page, isAvailable: { $0.isAvailable }) {
            router.page = .features
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch router.page {
        case .general: GeneralSettings()
        case .features: FeatureHubSettings()
        case .textSnippets: TextSnippetsSettings()
        case .radialMenu: RadialMenuSettings()
        case .commandBar: CommandBarSettings()
        case .desktop: DesktopSettings()
        case .wallpaper: WallpaperSettings()
        case .notch: NotchSettings()
        case .quickSwitch: QuickSwitchSettings()
        case .keySounds: KeySoundSettings()
        case .batteryCare: BatteryCareSettings()
        case .edgeRail: EdgeRailSettings()
        case .layout: LayoutSettings()
        case .dictation: DictationSettings()
        case .pip: PipSettings()
        case .energy: EnergySettings()
        case .monitor: MonitorSettings()
        case .displays: DisplaySettings()
        case .mouse: MouseSettings()
        case .switcher: SwitcherSettings()
        case .keyDebounce: KeyboardDebounceSettings()
        case .keyRemap: KeyRemapSettings()
        case .passwords: PasswordsSettings()
        case .superKey: SuperKeySettings()
        case .cutPaste: CutPasteSettings()
        case .autoQuit: AutoQuitSettings()
        case .quitProtection: QuitProtectionSettings()
        case .uninstaller: UninstallerView()
        case .killProcess: KillProcessView()
        case .urlCleaner: URLCleanerSettings()
        case .cleaner: CleanerSettings()
        case .homebrew: HomebrewSettings()
        case .appUpdates: AppUpdatesSettings()
        case .media: MediaSettings()
        case .clipboard: ClipboardSettings()
        case .quickTools: QuickToolsSettings()
        case .screenshot: ScreenCaptureSettings()
        case .windowLayout: WindowLayoutSettings()
        case .shelf: ShelfSettings()
        case .shortcuts: ShortcutsSettings()
        case .advanced: AdvancedSettings()
        case .about: AboutSettings()
        case .releaseNotes: ReleaseNotesSettings()
        case .support: SupportSettings()
        }
    }
}

// MARK: - General

struct GeneralSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var appearance = AppAppearanceController.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var hotkeys = HotkeyManager.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?
    @AppStorage(DefaultsKey.hotkeyEnabled) private var hotkeyEnabled = true
    @AppStorage(DefaultsKey.musicBlockEnabled) private var musicBlockEnabled = false
    @AppStorage(DefaultsKey.musicBlockReplacementPath) private var musicBlockReplacementPath = ""

    private var appearanceStrings: AppearanceStrings { FeatureStrings.appearance(l10n.language) }
    private var feedbackStrings: FeedbackStrings { FeatureStrings.feedback(l10n.language) }

    var body: some View {
        NexSettingsPage(title: l10n.s.tabGeneral, subtitle: SettingsPageSubtitles.pageSubtitle(.general)) {
            NexSettingsGroup("Startup") {
                NexSettingsRow(l10n.s.launchAtLogin, icon: "power", subtitle: loginError) {
                    Toggle("", isOn: $launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.nexSwitch)
                        .onChange(of: launchAtLogin) { _, enabled in
                            do {
                                try LaunchAtLogin.setEnabled(enabled)
                                loginError = nil
                            } catch {
                                loginError = error.localizedDescription
                                launchAtLogin = LaunchAtLogin.isEnabled
                            }
                        }
                        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
                }
                NexSettingsRow(l10n.s.languageLabel, icon: "globe") {
                    Picker("", selection: $l10n.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }
            }
            // How Nex looks, then how it feels: two short groups instead of
            // one long list, the way System Settings splits Appearance.
            NexSettingsGroup(appearanceStrings.label) {
                NexSettingsRow("Theme", icon: "circle.lefthalf.filled", subtitle: "Follow the system or pick a side") {
                    NexSegmented(options: AppAppearance.allCases.map { ($0, $0.title(appearanceStrings)) },
                                 selection: $appearance.appearance)
                }
                AccentPickerRow()
                AppIconPickerRow()
            }
            NexSettingsGroup("Interface") {
#if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    NexToggleRow(title: appearanceStrings.liquidGlass, icon: "drop.fill",
                                 subtitle: "Glass panels and controls on macOS 26",
                                 isOn: $appearance.liquidGlassEnabled)
                }
#endif
                NexDesignSettingsRows()
            }
            NexSettingsGroup(l10n.s.menuBarSection) {
                NexSettingsRow("Menu bar icon", icon: "menubar.rectangle", subtitle: l10n.s.showMenuBarIconCaption) {
                    Button(l10n.s.showMenuBarIcon) {
                        appDelegate()?.reshowStatusItem()
                    }
                    .buttonStyle(.bordered)
                }
            }
            // The panel hosts more than monitoring, so its layout editor lives
            // here with the app-wide options rather than on the Monitor page
            // (which the hub can hide entirely).
            NexSettingsGroup(l10n.s.monitorOrderSection) {
                PanelOrderEditor()
                    .nexGroupInset()
                NexSettingsNote(l10n.s.monitorOrderHint)
            }
            .settingsSectionAnchor(.panelConfiguration)
            if AppFeature.keepAwake.isAvailable {
                NexSettingsGroup(l10n.s.globalHotkeySection) {
                    NexSettingsRow(l10n.s.hotkeyToggle, icon: "keyboard", subtitle: l10n.s.hotkeyCaption) {
                        Toggle("", isOn: $hotkeyEnabled)
                            .labelsHidden()
                            .toggleStyle(.nexSwitch)
                            .onChange(of: hotkeyEnabled) { _, enabled in
                                HotkeyManager.shared.setEnabled(enabled)
                            }
                    }
                    ShortcutPreferenceRow(role: .keepAwake, isEnabled: hotkeyEnabled) {
                        HotkeyManager.shared.syncWithPreferences()
                    }
                    .nexGroupInset()
                    if hotkeyEnabled, hotkeys.registrationFailed {
                        NexSettingsNote(l10n.s.shortcutUnavailable, color: .orange)
                    }
                }
            }
            if AppFeature.musicBlock.isAvailable {
                NexSettingsGroup(l10n.s.musicBlockSection) {
                    NexSettingsRow(l10n.s.musicBlockTitle, icon: "music.note", subtitle: l10n.s.musicBlockCaption) {
                        Toggle("", isOn: $musicBlockEnabled)
                            .labelsHidden()
                            .toggleStyle(.nexSwitch)
                            .onChange(of: musicBlockEnabled) { _, _ in
                                MusicLaunchBlocker.shared.syncWithPreferences()
                            }
                    }
                    if musicBlockEnabled {
                        NexSettingsRow(l10n.s.musicBlockReplacementLabel, icon: "arrow.triangle.swap") {
                            HStack {
                                Text(musicBlockReplacementName)
                                    .foregroundStyle(.secondary)
                                Button(l10n.s.musicBlockChooseApp) { chooseMusicReplacement() }
                                if !musicBlockReplacementPath.isEmpty {
                                    Button {
                                        musicBlockReplacementPath = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                    }
                                    .buttonStyle(.nexPress)
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .settingsSectionAnchor(.musicBlocking)
            }
            NexSettingsGroup(feedbackStrings.sectionTitle) {
                NexSettingsRow(feedbackStrings.openButton, icon: "bubble.left.and.text.bubble.right",
                               subtitle: feedbackStrings.sectionCaption) {
                    Button("Open") { appDelegate()?.openFeedbackWindow() }
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    private var musicBlockReplacementName: String {
        guard !musicBlockReplacementPath.isEmpty else { return l10n.s.musicBlockReplacementNone }
        let name = FileManager.default.displayName(atPath: musicBlockReplacementPath)
        return (name as NSString).deletingPathExtension
    }

    private func chooseMusicReplacement() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Picking the blocked app itself would start a launch-and-kill loop.
        if let bundleID = Bundle(url: url)?.bundleIdentifier,
           MusicLaunchBlocker.blockedBundleIDs.contains(bundleID) { return }
        musicBlockReplacementPath = url.path
    }
}

// MARK: - Updates

struct UpdatesView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var updates = UpdateService.shared
    @AppStorage(DefaultsKey.autoCheckUpdates) private var autoCheck = true
    @AppStorage(DefaultsKey.includeBetaUpdates) private var includeBetas = AppInfo.isBeta

    var body: some View {
        Section(l10n.s.updatesSection) {
            Toggle(l10n.s.autoCheckToggle, isOn: $autoCheck)
                .onChange(of: autoCheck) { _, value in
                    UpdateService.shared.autoCheckEnabled = value
                }

            VStack(alignment: .leading, spacing: 4) {
                Toggle(l10n.s.includeBetaUpdatesToggle, isOn: $includeBetas)
                    .onChange(of: includeBetas) { _, value in
                        UpdateService.shared.includeBetaUpdates = value
                    }
                SettingsCaptionText(l10n.s.includeBetaUpdatesCaption)
            }

            statusRow

            HStack {
                Button(l10n.s.checkNowButton) {
                    updates.check(manual: true)
                }
                .disabled(isBusy)

                if case .available = updates.state {
                    Button(l10n.s.updateInstallButton) {
                        appDelegate()?.showUpdatePreview()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if let lastChecked = updates.lastChecked {
                Text("\(l10n.s.updateLastChecked) \(Self.format(lastChecked))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch updates.state {
        case .idle:
            EmptyView()
        case .checking:
            label(l10n.s.updateChecking, system: "arrow.triangle.2.circlepath", tint: .secondary)
        case .upToDate:
            label(l10n.s.updateUpToDate, system: "checkmark.circle.fill", tint: .green)
        case let .available(version):
            label("\(l10n.s.updateAvailablePrefix) \(version)", system: "arrow.down.circle.fill", tint: Theme.accent)
        case let .downloading(progress):
            if let progress {
                label("\(l10n.s.updateDownloading) \(Int(progress * 100))%",
                      system: "arrow.down.circle", tint: .secondary)
            } else {
                label(l10n.s.updateDownloading, system: "arrow.down.circle", tint: .secondary)
            }
        case .installing:
            label(l10n.s.updateInstalling, system: "gearshape.2.fill", tint: .secondary)
        case let .failed(reason):
            label("\(l10n.s.updateFailedPrefix) \(reason)", system: "exclamationmark.triangle.fill", tint: .orange)
        }
    }

    private func label(_ text: String, system: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: system).foregroundStyle(tint)
            Text(text).font(.callout)
            Spacer()
        }
    }

    private var isBusy: Bool {
        switch updates.state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    private static func format(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: date)
    }
}

// MARK: - Energy

struct EnergySettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var awake = KeepAwakeManager.shared
    @AppStorage(DefaultsKey.keepAwakeClosedLidHotkey) private var closedLidHotkey = true
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var extraBrightness = ExtraBrightnessService.shared
    @ObservedObject private var brightness = BrightnessService.shared
    @AppStorage(DefaultsKey.brightnessControlEnabled) private var brightnessEnabled = false
    @AppStorage(DefaultsKey.brightnessKeysEnabled) private var brightnessKeysEnabled = false
    @AppStorage(DefaultsKey.brightnessOSDEnabled) private var brightnessOSDEnabled = false
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var extraBrightnessEnabled = false
    @AppStorage(DefaultsKey.extraBrightnessLevel) private var extraBrightnessLevel = 100
    @AppStorage(DefaultsKey.bluetoothSleepEnabled) private var bluetoothSleepEnabled = false
    @AppStorage(DefaultsKey.bluetoothSleepRestoreOnWake) private var bluetoothSleepRestoreOnWake = true
    @AppStorage(DefaultsKey.defaultDuration) private var defaultDuration = 0
    @AppStorage(DefaultsKey.batteryLimit) private var batteryLimit = 10
    @AppStorage(DefaultsKey.keepAwakeAutoStart) private var keepAwakeAutoStart = false
    @AppStorage(DefaultsKey.keepAwakeRightClickToggle) private var keepAwakeRightClickToggle = false
    @AppStorage(DefaultsKey.keepAwakeAllowDisplaySleep) private var keepAwakeAllowDisplaySleep = false
    @AppStorage(DefaultsKey.keepAwakePauseWhenLocked) private var keepAwakePauseWhenLocked = false
    @AppStorage(DefaultsKey.showCountdown) private var showCountdown = false
    @AppStorage(DefaultsKey.keepAwakeIconTint) private var keepAwakeIconTint = KeepAwakeIconTint.orange.rawValue
    @AppStorage(DefaultsKey.keepAwakeActiveIcon) private var keepAwakeActiveIcon = KeepAwakeActiveIcon.nex.rawValue
    @AppStorage(DefaultsKey.keepAwakeMouseJiggleEnabled) private var keepAwakeMouseJiggle = false
    @AppStorage(DefaultsKey.keepAwakeMouseJiggleInterval) private var keepAwakeMouseJiggleInterval = 5

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.energy), subtitle: SettingsPageSubtitles.pageSubtitle(.energy)) {
            if AppFeature.keepAwake.isAvailable {
                NexSettingsGroup(l10n.s.sessionSection) {
                    NexSettingsRow(l10n.s.defaultDurationLabel, icon: "timer") {
                        Picker("", selection: $defaultDuration) {
                            Text(l10n.s.minutes15).tag(15)
                            Text(l10n.s.minutes30).tag(30)
                            Text(l10n.s.hour1).tag(60)
                            Text(l10n.s.hours2).tag(120)
                            Text(l10n.s.hours4).tag(240)
                            Text(l10n.s.hours8).tag(480)
                            Text(l10n.s.indefinite).tag(0)
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }
                    SettingsToggleWithCaption(title: l10n.s.keepAwakeAutoStart,
                                              caption: l10n.s.keepAwakeAutoStartCaption,
                                              icon: "power",
                                              isOn: $keepAwakeAutoStart)
                    SettingsToggleWithCaption(title: l10n.s.keepAwakeRightClickToggle,
                                              caption: l10n.s.keepAwakeRightClickToggleCaption,
                                              icon: "cursorarrow.click.2",
                                              isOn: $keepAwakeRightClickToggle)
                    // The countdown is a Keep Awake session readout, so it sits
                    // with the session options. Under the General page's menu
                    // bar section the label gave no clue which time it meant.
                    NexToggleRow(title: l10n.s.showCountdown, icon: "clock", isOn: $showCountdown)
                    SettingsToggleWithCaption(title: displaySleepStrings.allowDisplaySleep,
                                              caption: displaySleepStrings.allowDisplaySleepCaption,
                                              icon: "display",
                                              isOn: $keepAwakeAllowDisplaySleep)
                }
                .settingsSectionAnchor(.keepAwake)
                NexSettingsGroup(automationStrings.automationSection) {
                    SettingsCaptionText(automationStrings.automationCaption)
                    KeepAwakeAutomationEditor()
                        .nexGroupInset()
                    SettingsToggleWithCaption(title: automationStrings.pauseWhenLockedToggle,
                                              caption: automationStrings.pauseWhenLockedCaption,
                                              icon: "lock",
                                              isOn: $keepAwakePauseWhenLocked)
                }
                if PowerSampler.hasInternalBattery {
                    NexSettingsGroup(l10n.s.batteryProtectionSection) {
                        NexSettingsRow(l10n.s.batteryDisableBelow, icon: "battery.25percent",
                                       subtitle: l10n.s.batteryProtectionCaption) {
                            NexSegmented(options: [(0, l10n.s.batteryNever), (5, "5%"), (10, "10%"),
                                                   (15, "15%"), (20, "20%")],
                                         selection: $batteryLimit)
                        }
                    }
                }
                NexSettingsGroup(l10n.s.keepAwakeTitle) {
                    KeepAwakeIconPicker(iconValue: $keepAwakeActiveIcon,
                                        tintValue: $keepAwakeIconTint)
                        .nexGroupInset()
                    SettingsToggleWithCaption(title: l10n.s.keepAwakeMouseJiggle,
                                              caption: l10n.s.keepAwakeMouseJiggleCaption,
                                              icon: "computermouse",
                                              isOn: $keepAwakeMouseJiggle)
                    if keepAwakeMouseJiggle {
                        NexSettingsRow(l10n.s.keepAwakeMouseJiggleInterval, icon: "arrow.left.and.right") {
                            Picker("", selection: $keepAwakeMouseJiggleInterval) {
                                ForEach(Defaults.allowedKeepAwakeMouseJiggleIntervals, id: \.self) { minutes in
                                    Text(KeepAwakeMouseJiggleIntervalPicker.label(for: minutes)).tag(minutes)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 160)
                        }
                        if !permissions.accessibility {
                            PermissionRow(kind: .accessibility)
                                .nexGroupInset()
                        }
                    }
                }
                NexSettingsGroup(l10n.s.clamshellSection) {
                    SettingsToggleWithCaption(
                        title: l10n.s.clamshellTitle,
                        caption: FeatureStrings.keepAwakeClamshell(l10n.language).caption,
                        icon: "laptopcomputer",
                        isOn: $awake.clamshellPreferred
                    )
                    .disabled(awake.clamshellSetupInProgress)
                    NexToggleRow(title: FeatureStrings.keepAwakeClamshell(l10n.language).hotkeyToggle,
                                 icon: "keyboard", isOn: $closedLidHotkey)
                        .onChange(of: closedLidHotkey) { _, _ in awake.syncWithPreferences() }
                    if awake.clamshellSetupInProgress {
                        NexSettingsNote(l10n.s.configuring)
                    } else if awake.clamshellSetupFailed {
                        NexSettingsNote(l10n.s.sudoersFailed, color: .red)
                    }
                }
            }
            if AppFeature.brightness.isAvailable {
                let strings = FeatureStrings.brightness(l10n.language)
                NexSettingsGroup(strings.pageTitle) {
                    SettingsToggleWithCaption(title: strings.enable,
                                              caption: strings.enableCaption,
                                              icon: "sun.max",
                                              isOn: $brightnessEnabled)
                        .onChange(of: brightnessEnabled) { _, _ in
                            BrightnessService.shared.syncWithPreferences()
                        }
                    if brightnessEnabled {
                        if brightness.displays.isEmpty {
                            SettingsCaptionText(strings.noDisplays)
                        } else {
                            ForEach(brightness.displays) { display in
                                brightnessRow(display)
                                    .nexGroupInset()
                            }
                        }
                        if let failure = brightness.displayControlFailure {
                            SettingsCaptionText(displayControlFailureText(failure, strings: strings))
                                .foregroundStyle(.red)
                        }
                        SettingsToggleWithCaption(title: strings.keysToggle,
                                                  caption: strings.keysCaption,
                                                  icon: "keyboard",
                                                  isOn: $brightnessKeysEnabled)
                            .onChange(of: brightnessKeysEnabled) { _, isOn in
                                if isOn { Permissions.shared.requestAccessibility() }
                                BrightnessService.shared.syncWithPreferences()
                            }
                        if brightness.brightnessOSDSupported {
                            SettingsToggleWithCaption(title: strings.osdToggle,
                                                      caption: strings.osdCaption,
                                                      icon: "rectangle.inset.filled",
                                                      isOn: $brightnessOSDEnabled)
                                .onChange(of: brightnessOSDEnabled) { _, isOn in
                                    if isOn { Permissions.shared.requestAccessibility() }
                                    BrightnessService.shared.syncWithPreferences()
                                }
                        }
                        if (brightnessKeysEnabled || brightnessOSDEnabled),
                           !permissions.accessibility {
                            PermissionRow(kind: .accessibility)
                                .nexGroupInset()
                        }
                        SettingsCaptionText(strings.externalCaption)
                    }
                }
                .settingsSectionAnchor(.brightness)
            }
            if AppFeature.extraBrightness.isAvailable {
                NexSettingsGroup(l10n.s.extraBrightnessName) {
                    if extraBrightness.supported {
                        SettingsToggleWithCaption(title: l10n.s.extraBrightnessName,
                                                  caption: l10n.s.extraBrightnessCaption,
                                                  icon: "sun.max.fill",
                                                  isOn: $extraBrightnessEnabled)
                            .onChange(of: extraBrightnessEnabled) { _, _ in
                                ExtraBrightnessService.shared.syncWithPreferences()
                            }
                        if extraBrightnessEnabled {
                            NexSettingsRow(l10n.s.extraBrightnessLevelLabel, icon: "slider.horizontal.3") {
                                HStack(spacing: 12) {
                                    Slider(value: extraBrightnessLevelBinding, in: 10...100, step: 5)
                                        .frame(width: 200)
                                    Text("\(extraBrightnessLevel)%")
                                        .font(.nex(size: 13, weight: .medium).monospacedDigit())
                                        .frame(width: 44, alignment: .trailing)
                                        .contentTransition(.numericText())
                                }
                            }
                        }
                    } else {
                        SettingsCaptionText(l10n.s.extraBrightnessUnsupported)
                    }
                }
                .settingsSectionAnchor(.extraBrightness)
            }
            if AppFeature.bluetoothSleep.isAvailable {
                let strings = FeatureStrings.bluetoothSleep(l10n.language)
                NexSettingsGroup(strings.pageTitle) {
                    if BluetoothSleepService.isSupported {
                        SettingsToggleWithCaption(title: strings.enable,
                                                  caption: strings.enableCaption,
                                                  icon: "wave.3.right.circle",
                                                  isOn: $bluetoothSleepEnabled)
                            .onChange(of: bluetoothSleepEnabled) { _, on in
                                // Switched on: the one moment to ask for Bluetooth.
                                if on { BluetoothPermission.shared.ask() }
                                BluetoothSleepService.shared.syncWithPreferences()
                            }
                        if bluetoothSleepEnabled {
                            SettingsToggleWithCaption(title: strings.restoreToggle,
                                                      caption: strings.restoreCaption,
                                                      icon: "sunrise",
                                                      isOn: $bluetoothSleepRestoreOnWake)
                        }
                    } else {
                        SettingsCaptionText(strings.unsupported)
                    }
                }
                .settingsSectionAnchor(.bluetoothSleep)
            }
        }
        .onAppear {
            defaultDuration = Defaults.sanitizedDefaultDuration(defaultDuration)
            batteryLimit = Defaults.sanitizedBatteryLimit(batteryLimit)
            keepAwakeIconTint = Defaults.sanitizedKeepAwakeIconTint(keepAwakeIconTint).rawValue
            keepAwakeActiveIcon = Defaults.sanitizedKeepAwakeActiveIcon(keepAwakeActiveIcon).rawValue
            keepAwakeMouseJiggleInterval = Defaults.sanitizedKeepAwakeMouseJiggleInterval(keepAwakeMouseJiggleInterval)
            awake.refreshPasswordlessStatus()
            // Displays may have changed since launch (docked, clamshell);
            // re-check so the section never shows a stale availability.
            ExtraBrightnessService.shared.syncWithPreferences()
            BrightnessService.shared.refresh()
        }
    }

    private func brightnessRow(_ display: BrightnessDisplay) -> some View {
        HStack(spacing: 10) {
            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(display.name)
                .lineLimit(1)
                .truncationMode(.middle)
            if display.isActive, display.method != nil {
                Slider(value: Binding(get: { display.brightness },
                                      set: { BrightnessService.shared.setBrightness(
                                          $0, for: display.id,
                                          showOSD: brightnessOSDEnabled) }),
                       in: 0...1)
                    .disabled(brightness.isDisplayPending(display.id))
                    .accessibilityLabel(display.name)
                Text("\(Int((display.brightness * 100).rounded()))%")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            } else {
                Spacer()
                if !display.isActive {
                    Text(FeatureStrings.brightness(l10n.language).displayOff)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }
            }
            DisplayPowerButton(display: display)
        }
    }

    private var extraBrightnessLevelBinding: Binding<Double> {
        Binding(get: { Double(extraBrightnessLevel) },
                set: { newValue in
                    extraBrightnessLevel = Int(newValue)
                    ExtraBrightnessService.shared.levelDidChange()
                })
    }

    private var automationStrings: KeepAwakeAutomationStrings {
        FeatureStrings.keepAwakeAutomation(l10n.language)
    }

    private var displaySleepStrings: KeepAwakeDisplaySleepStrings {
        FeatureStrings.keepAwakeDisplaySleep(l10n.language)
    }
}

// MARK: - Mouse

struct MouseSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var inverter = ScrollInverter.shared
    @ObservedObject private var smoothScroll = SmoothScrollService.shared
    @ObservedObject private var mouseNavigation = MouseNavigationService.shared
    @ObservedObject private var middleClick = MiddleClickService.shared
    @AppStorage(DefaultsKey.scrollInverterEnabled) private var invertVertical = false
    @AppStorage(DefaultsKey.scrollInverterHorizontalEnabled) private var invertHorizontal = false
    @AppStorage(DefaultsKey.focusFollowsMouseEnabled) private var focusFollowsMouseEnabled = false
    @AppStorage(DefaultsKey.focusFollowsMouseDelay) private var focusFollowsMouseDelay =
        FocusFollowsMouseSupport.defaultDelayMilliseconds
    @AppStorage(DefaultsKey.smoothScrollEnabled) private var smoothScrollEnabled = false
    @AppStorage(DefaultsKey.smoothScrollStep) private var smoothScrollStep = SmoothScrollSupport.defaultStep
    @AppStorage(DefaultsKey.mouseAccelerationDisabled) private var mouseAccelerationDisabled = false
    @AppStorage(DefaultsKey.smoothScrollResponse) private var smoothScrollResponse =
        SmoothScrollSupport.defaultResponse
    @AppStorage(DefaultsKey.mouseNavigationEnabled) private var mouseNavigationEnabled = false
    @AppStorage(DefaultsKey.mouseButtonShortcutsEnabled) private var mouseButtonShortcutsEnabled = false
    @AppStorage(DefaultsKey.mouseSpacesGestureEnabled) private var spacesEnabled = false
    @AppStorage(DefaultsKey.middleClickEnabled) private var middleClickEnabled = false
    @AppStorage(DefaultsKey.middleClickTapFingers) private var middleClickTapFingers = 0
    @AppStorage(DefaultsKey.mouseClickDebounceEnabled) private var mouseClickDebounceEnabled = false
    @AppStorage(DefaultsKey.mouseClickDebounceWindowMs) private var mouseClickDebounceWindow =
        Defaults.defaultMouseClickDebounceWindowMs
    @State private var smoothScrollMoreOptionsExpanded = false
    @State private var mouseClickDebounceMoreOptionsExpanded = false

    private var mouseClickDebounceText: MouseClickDebounceStrings {
        FeatureStrings.mouseClickDebounce(l10n.language)
    }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.mouse), subtitle: SettingsPageSubtitles.pageSubtitle(.mouse)) {
            if AppFeature.scrollInverter.isAvailable {
                NexSettingsGroup(l10n.s.scrollSection) {
                    NexToggleRow(title: l10n.s.invertVerticalScroll, icon: "arrow.up.arrow.down", isOn: $invertVertical)
                        .onChange(of: invertVertical) { _, _ in
                            ScrollInverter.shared.syncWithPreferences()
                            if scrollDirectionEnabled { permissions.requestAccessibility() }
                        }
                    NexToggleRow(title: l10n.s.invertHorizontalScroll, icon: "arrow.up.arrow.down", isOn: $invertHorizontal)
                        .onChange(of: invertHorizontal) { _, _ in
                            ScrollInverter.shared.syncWithPreferences()
                            if scrollDirectionEnabled { permissions.requestAccessibility() }
                        }
                    if scrollDirectionEnabled, inverter.isRunning {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            NexSettingsNote(l10n.s.scrollActiveNow, color: .green)
                        }
                    }
                    NexSettingsNote(l10n.s.scrollTrackpadNote)
                    if scrollDirectionEnabled {
                        MouseExceptionsList(scope: .scrollDirection)
                    }
                }
                .settingsSectionAnchor(.scrollDirection)
            }
            if AppFeature.focusFollowsMouse.isAvailable {
                NexSettingsGroup(l10n.s.focusFollowsMouseName) {
                    NexToggleRow(title: l10n.s.focusFollowsMouseName, icon: "scope", subtitle: l10n.s.focusFollowsMouseCaption, isOn: $focusFollowsMouseEnabled)
                        .onChange(of: focusFollowsMouseEnabled) { _, enabled in
                            FocusFollowsMouseService.shared.syncWithPreferences()
                            if enabled { Permissions.shared.requestAccessibility() }
                        }
                    if focusFollowsMouseEnabled {
                        HStack {
                            Slider(value: focusFollowsMouseDelayBinding,
                                   in: Double(FocusFollowsMouseSupport.delayRange.lowerBound)
                                       ... Double(FocusFollowsMouseSupport.delayRange.upperBound),
                                   step: 50) {
                                Text(l10n.s.focusFollowsMouseDelay)
                            }
                            Text("\(focusFollowsMouseDelay) ms")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 68, alignment: .trailing)
                        }
                        MouseExceptionsList(scope: .focusFollowsMouse)
                    }
                }
                .settingsSectionAnchor(.focusFollowsMouse)
            }
            if AppFeature.smoothScroll.isAvailable {
                NexSettingsGroup(l10n.s.smoothScrollName) {
                    NexToggleRow(title: l10n.s.smoothScrollName, icon: "scroll", subtitle: l10n.s.smoothScrollCaption, isOn: $smoothScrollEnabled)
                        .onChange(of: smoothScrollEnabled) { _, enabled in
                            SmoothScrollService.shared.syncWithPreferences()
                            if enabled { permissions.requestAccessibility() }
                        }
                    if smoothScrollEnabled {
                        HStack {
                            Slider(value: smoothScrollStepBinding,
                                   in: Double(SmoothScrollSupport.stepRange.lowerBound)...Double(SmoothScrollSupport.stepRange.upperBound),
                                   step: 10) {
                                Text(l10n.s.smoothScrollStepLabel)
                            }
                            Text("\(SmoothScrollSupport.sanitizedStep(smoothScrollStep))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 34, alignment: .trailing)
                        }
                        DisclosureGroup(isExpanded: $smoothScrollMoreOptionsExpanded) {
                            HStack {
                                Slider(value: smoothScrollResponseBinding,
                                       in: Double(SmoothScrollSupport.responseRange.lowerBound)
                                           ... Double(SmoothScrollSupport.responseRange.upperBound),
                                       step: 5) {
                                    Text(l10n.s.smoothScrollResponseLabel)
                                }
                                Text("\(SmoothScrollSupport.sanitizedResponse(smoothScrollResponse))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 42, alignment: .trailing)
                            }
                            .padding(.top, 4)
                        } label: {
                            Text(mouseClickDebounceText.moreOptions)
                        }
                        MouseExceptionsList(scope: .smoothScroll)
                    }
                }
                .settingsSectionAnchor(.smoothScroll)
            }
            if AppFeature.mouseAcceleration.isAvailable {
                NexSettingsGroup(l10n.s.mouseAccelerationName) {
                    NexToggleRow(title: l10n.s.mouseAccelerationName, icon: "speedometer", subtitle: l10n.s.mouseAccelerationCaption, isOn: $mouseAccelerationDisabled)
                        .onChange(of: mouseAccelerationDisabled) { _, _ in
                            MouseAccelerationService.shared.syncWithPreferences()
                        }
                }
                .settingsSectionAnchor(.mouseAcceleration)
            }
            if AppFeature.mouseNavigation.isAvailable {
                NexSettingsGroup(l10n.s.mouseNavigationSection) {
                    NexToggleRow(title: l10n.s.mouseNavigationEnable, icon: "arrow.left.arrow.right", subtitle: l10n.s.mouseNavigationCaption, isOn: $mouseNavigationEnabled)
                        .onChange(of: mouseNavigationEnabled) { _, enabled in
                            MouseNavigationService.shared.syncWithPreferences()
                            if enabled { permissions.requestAccessibility() }
                        }
                    if mouseNavigationEnabled, mouseNavigation.isRunning {
                        Label(l10n.s.mouseNavigationActiveNow, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    if mouseNavigationEnabled {
                        MouseExceptionsList(scope: .navigation)
                    }
                }
                .settingsSectionAnchor(.mouseNavigation)
            }
            if AppFeature.mouseButtonShortcuts.isAvailable {
                MouseButtonShortcutsSection()
            }
            if AppFeature.mouseClickDebounce.isAvailable {
                NexSettingsGroup(mouseClickDebounceText.title) {
                    NexToggleRow(title: mouseClickDebounceText.title, icon: "hand.tap", subtitle: mouseClickDebounceText.caption, isOn: $mouseClickDebounceEnabled)
                        .onChange(of: mouseClickDebounceEnabled) { _, enabled in
                            MouseClickDebounceService.shared.syncWithPreferences()
                            if enabled { permissions.requestAccessibility() }
                        }
                    if mouseClickDebounceEnabled {
                        DisclosureGroup(isExpanded: $mouseClickDebounceMoreOptionsExpanded) {
                            Stepper(value: mouseClickDebounceWindowBinding,
                                    in: Defaults.allowedMouseClickDebounceWindowRange,
                                    step: 5) {
                                HStack {
                                    Text(mouseClickDebounceText.windowLabel)
                                    Spacer()
                                    Text("\(Defaults.sanitizedMouseClickDebounceWindow(mouseClickDebounceWindow)) ms")
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                            SettingsCaptionText(mouseClickDebounceText.windowCaption)
                        } label: {
                            Text(mouseClickDebounceText.moreOptions)
                        }
                    }
                }
                .settingsSectionAnchor(.mouseClickDebounce)
            }
            if AppFeature.middleClick.isAvailable {
                NexSettingsGroup(l10n.s.middleClickSection) {
                    NexToggleRow(title: l10n.s.middleClickEnable, icon: "computermouse", subtitle: l10n.s.middleClickEnableCaption, isOn: $middleClickEnabled)
                        .onChange(of: middleClickEnabled) { _, enabled in
                            MiddleClickService.shared.syncWithPreferences()
                            if enabled { permissions.requestAccessibility() }
                        }
                    if middleClickEnabled {
                        NexSettingsRow(l10n.s.middleClickTapPicker, icon: "computermouse", subtitle: l10n.s.middleClickTapCaption) {
                            Picker("", selection: $middleClickTapFingers) {
                                Text(l10n.s.middleClickTapOff).tag(0)
                                Text(l10n.s.middleClickTapThreeFingers).tag(3)
                                Text(l10n.s.middleClickTapFourFingers).tag(4)
                            }
                                .labelsHidden()
                                .frame(width: 200)
                            .onChange(of: middleClickTapFingers) { _, _ in
                                MiddleClickService.shared.syncWithPreferences()
                            }
                        }
                    }
                    if middleClickEnabled, middleClick.systemDragGestureConflict {
                        NexSettingsNote(l10n.s.middleClickDragConflict, color: .orange)
                    }
                    if middleClickEnabled {
                        MouseExceptionsList(scope: .middleClick)
                    }
                }
                .settingsSectionAnchor(.middleClick)
            }
            if accessibilityNoteVisible {
                NexSettingsGroup(l10n.s.permissionRequired) {
                    PermissionRow(kind: .accessibility)
                }
            }
        }
        .onAppear {
            MiddleClickService.shared.refreshDragGestureConflict()
        }
    }

    /// Only features that are on AND still available can ask for the
    /// permission note; a hub-disabled one no longer needs anything.
    private var accessibilityNoteVisible: Bool {
        let anyEngaged = (scrollDirectionEnabled && AppFeature.scrollInverter.isAvailable)
            || (focusFollowsMouseEnabled && AppFeature.focusFollowsMouse.isAvailable)
            || (smoothScrollEnabled && AppFeature.smoothScroll.isAvailable)
            || (mouseNavigationEnabled && AppFeature.mouseNavigation.isAvailable)
            || ((mouseButtonShortcutsEnabled || spacesEnabled)
                && AppFeature.mouseButtonShortcuts.isAvailable)
            || (mouseClickDebounceEnabled && AppFeature.mouseClickDebounce.isAvailable)
            || (middleClickEnabled && AppFeature.middleClick.isAvailable)
        return anyEngaged && !permissions.accessibility
    }

    private var scrollDirectionEnabled: Bool {
        invertVertical || invertHorizontal
    }

    private var smoothScrollStepBinding: Binding<Double> {
        Binding(
            get: { Double(SmoothScrollSupport.sanitizedStep(smoothScrollStep)) },
            set: { smoothScrollStep = Int($0) }
        )
    }

    private var smoothScrollResponseBinding: Binding<Double> {
        Binding(
            get: { Double(SmoothScrollSupport.sanitizedResponse(smoothScrollResponse)) },
            set: { smoothScrollResponse = Int($0) }
        )
    }

    private var focusFollowsMouseDelayBinding: Binding<Double> {
        Binding(
            get: { Double(FocusFollowsMouseSupport.sanitizedDelay(focusFollowsMouseDelay)) },
            set: {
                focusFollowsMouseDelay = Int($0)
                FocusFollowsMouseService.shared.preferencesDidChange()
            }
        )
    }

    private var mouseClickDebounceWindowBinding: Binding<Int> {
        Binding(
            get: { Defaults.sanitizedMouseClickDebounceWindow(mouseClickDebounceWindow) },
            set: {
                mouseClickDebounceWindow = Defaults.sanitizedMouseClickDebounceWindow($0)
                MouseClickDebounceService.shared.syncWithPreferences()
            }
        )
    }
}

// MARK: - Switcher

struct SwitcherSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var dockPreview = DockPreviewService.shared
    @AppStorage(DefaultsKey.switcherEnabled) private var switcherEnabled = true
    @AppStorage(DefaultsKey.switcherTakeOverSystemShortcuts) private var switcherTakeOverSystemShortcuts = false
    @AppStorage(DefaultsKey.switcherShortcut) private var switcherShortcutStorage = GlobalShortcut.switcherDefault.storageValue
    @AppStorage(DefaultsKey.switcherIconRowMode) private var switcherIconRowMode = false
    @AppStorage(DefaultsKey.switcherSimpleMode) private var switcherSimpleMode = false
    @AppStorage(DefaultsKey.switcherMergeTabs) private var switcherMergeTabs = false
    @AppStorage(DefaultsKey.switcherWindowlessApps) private var switcherWindowlessApps = SwitcherWindowlessApps.fallback.rawValue
    @AppStorage(DefaultsKey.switcherMinimizedPlacement) private var switcherMinimizedPlacement = WindowSwitchMinimizedPlacement.normal.rawValue
    @AppStorage(DefaultsKey.switcherShowFullscreenWindows) private var switcherShowFullscreenWindows = true
    @AppStorage(DefaultsKey.switcherScreenPlacement) private var switcherScreenPlacement = SwitcherScreenPlacement.fallback.rawValue
    @AppStorage(DefaultsKey.switcherCurrentDisplayOnly) private var switcherCurrentDisplayOnly = false
    @AppStorage(DefaultsKey.switcherCurrentSpaceOnly) private var switcherCurrentSpaceOnly = false
    @AppStorage(DefaultsKey.switcherSearchPinEnabled) private var switcherSearchPinEnabled = false
    @AppStorage(DefaultsKey.switcherShowShortcutHints) private var switcherShowShortcutHints = true
    @AppStorage(DefaultsKey.switcherAppearanceDelay) private var switcherAppearanceDelay = SwitcherSupport.defaultAppearanceDelayMilliseconds
    @AppStorage(DefaultsKey.dockPreviewEnabled) private var dockPreviewEnabled = false
    @AppStorage(DefaultsKey.dockPreviewBackgroundOpacity) private var dockPreviewBackgroundOpacity = 1.0
    @AppStorage(DefaultsKey.dockPreviewOpenDelay) private var dockPreviewOpenDelay = DockPreviewSupport.defaultOpenDelayMilliseconds
    @AppStorage(DefaultsKey.dockPreviewQuitAppOnClose) private var dockPreviewQuitAppOnClose = false
    @AppStorage(DefaultsKey.dockClickMinimize) private var dockClickMinimize = false
    @AppStorage(DefaultsKey.dockClickHide) private var dockClickHide = false
    @AppStorage(DefaultsKey.dockClickCycleWindows) private var dockClickCycleWindows = false
    @AppStorage(DefaultsKey.minimalWindowPreviews) private var minimalPreviews = false
    @AppStorage(DefaultsKey.previewSize) private var previewSize = "normal"

    private var switcherEngaged: Bool { switcherEnabled && AppFeature.switcher.isAvailable }
    private var dockPreviewEngaged: Bool { dockPreviewEnabled && AppFeature.dockPreview.isAvailable }
    private var switcherShortcutDisplayString: String {
        (GlobalShortcut(storageValue: switcherShortcutStorage) ?? .switcherDefault).displayString
    }
    private var switcherWindowlessAppsSelection: Binding<String> {
        Binding(
            get: {
                SwitcherWindowlessApps.mode(
                    storedValue: switcherWindowlessApps,
                    takeOverSystemShortcuts: switcherTakeOverSystemShortcuts).rawValue
            },
            set: { value in
                if !switcherTakeOverSystemShortcuts { switcherWindowlessApps = value }
            }
        )
    }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.switcher), subtitle: SettingsPageSubtitles.pageSubtitle(.switcher)) {
            if AppFeature.switcher.isAvailable {
                NexSettingsGroup(l10n.s.switcherSection) {
                    NexToggleRow(title: l10n.s.switcherEnable, icon: "power", subtitle: l10n.s.switcherEnableCaption, isOn: $switcherEnabled)
                        .onChange(of: switcherEnabled) { _, _ in
                            AppSwitcher.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .switcher,
                                          isEnabled: switcherEnabled,
                                          label: l10n.s.switcherShortcutHintApps) {
                        AppSwitcher.shared.syncWithPreferences()
                    }
                    ShortcutPreferenceRow(role: .switcherWindow,
                                          isEnabled: switcherEnabled,
                                          label: l10n.s.switcherShortcutHintWindows) {
                        AppSwitcher.shared.syncWithPreferences()
                    }
                    NexSettingsNote(l10n.s.switcherWindowShortcutCaption)
                    Toggle(l10n.s.switcherTakeOverSystemShortcuts,
                           isOn: $switcherTakeOverSystemShortcuts)
                        .disabled(!switcherEnabled)
                        .onChange(of: switcherTakeOverSystemShortcuts) { _, _ in
                            AppSwitcher.shared.syncWithPreferences()
                        }
                    NexSettingsNote(l10n.s.switcherTakeOverSystemShortcutsCaption)
                    Text(String(format: l10n.s.switcherUsageHintFormat,
                                GlobalShortcutRole.switcher.savedShortcut.displayString))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        Text(l10n.s.switcherAppearanceDelay)
                        Slider(value: switcherAppearanceDelayBinding,
                               in: Double(SwitcherSupport.appearanceDelayMillisecondsRange.lowerBound)
                                   ... Double(SwitcherSupport.appearanceDelayMillisecondsRange.upperBound),
                               step: 25)
                            .disabled(!switcherEnabled)
                        Text("\(sanitizedSwitcherAppearanceDelay) ms")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 72, alignment: .trailing)
                    }
                    SettingsCaptionText(l10n.s.switcherAppearanceDelayCaption)

                    NexToggleRow(title: l10n.s.switcherSearchPin, icon: "magnifyingglass", subtitle: l10n.s.switcherSearchPinCaption, isOn: $switcherSearchPinEnabled)
                        .disabled(!switcherEnabled)

                    NexToggleRow(title: l10n.s.switcherSimpleMode, icon: "slider.horizontal.3", subtitle: l10n.s.switcherSimpleModeCaption, isOn: $switcherSimpleMode)
                        .disabled(!switcherEnabled)
                        .onChange(of: switcherSimpleMode) { _, _ in
                            AppSwitcher.shared.syncWithPreferences()
                        }

                    Toggle(String(format: l10n.s.switcherIconRowMode, switcherShortcutDisplayString),
                           isOn: $switcherIconRowMode)
                        .disabled(!switcherEnabled || switcherSimpleMode)
                        .onChange(of: switcherIconRowMode) { _, _ in
                            AppSwitcher.shared.syncWithPreferences()
                        }
                    NexSettingsNote(l10n.s.switcherIconRowModeCaption)

                    if switcherSimpleMode || switcherIconRowMode {
                        Toggle(l10n.s.switcherShowShortcutHints,
                               isOn: $switcherShowShortcutHints)
                            .disabled(!switcherEnabled)
                        NexSettingsNote(l10n.s.switcherShowShortcutHintsCaption)
                    }

                    NexToggleRow(title: l10n.s.switcherMergeTabs, icon: "slider.horizontal.3", subtitle: l10n.s.switcherMergeTabsCaption, isOn: $switcherMergeTabs)
                        .disabled(!switcherEnabled)

                    NexSettingsRow(l10n.s.switcherMinimizedPlacementLabel, icon: "slider.horizontal.3") {

                        Picker("", selection: $switcherMinimizedPlacement) {
                            Text(l10n.s.switcherMinimizedPlacementNormal).tag(WindowSwitchMinimizedPlacement.normal.rawValue)
                            Text(l10n.s.switcherMinimizedPlacementEnd).tag(WindowSwitchMinimizedPlacement.end.rawValue)
                            Text(l10n.s.switcherMinimizedPlacementHidden).tag(WindowSwitchMinimizedPlacement.hidden.rawValue)
                        }

                            .labelsHidden()

                            .frame(width: 200)
                        .disabled(!switcherEnabled)
                        .onChange(of: switcherMinimizedPlacement) { _, _ in
                            AppSwitcher.shared.syncWithPreferences()
                        }

                    }

                    NexToggleRow(title: l10n.s.switcherShowFullscreenWindows, icon: "macwindow", isOn: $switcherShowFullscreenWindows)
                        .disabled(!switcherEnabled)
                        .onChange(of: switcherShowFullscreenWindows) { _, _ in
                            AppSwitcher.shared.syncWithPreferences()
                        }

                    NexSettingsRow(l10n.s.switcherScreenPlacementLabel, icon: "display", subtitle: l10n.s.switcherScreenPlacementCaption) {

                        Picker("", selection: $switcherScreenPlacement) {
                            Text(l10n.s.switcherScreenPlacementPointer).tag(SwitcherScreenPlacement.pointer.rawValue)
                            Text(l10n.s.switcherScreenPlacementMenuBar).tag(SwitcherScreenPlacement.menuBar.rawValue)
                            Text(l10n.s.switcherScreenPlacementActiveWindow).tag(SwitcherScreenPlacement.activeWindow.rawValue)
                        }

                            .labelsHidden()

                            .frame(width: 200)
                        .disabled(!switcherEnabled)

                    }

                    NexToggleRow(title: l10n.s.switcherCurrentDisplayOnly, icon: "display", subtitle: l10n.s.switcherCurrentDisplayOnlyCaption, isOn: $switcherCurrentDisplayOnly)
                        .disabled(!switcherEnabled)

                    NexToggleRow(title: l10n.s.switcherCurrentSpaceOnly, icon: "square.split.2x1", subtitle: l10n.s.switcherCurrentSpaceOnlyCaption, isOn: $switcherCurrentSpaceOnly)
                        .disabled(!switcherEnabled)

                    Picker(l10n.s.switcherWindowlessApps,
                           selection: switcherWindowlessAppsSelection) {
                        Text(l10n.s.switcherWindowlessAppsOff).tag(SwitcherWindowlessApps.off.rawValue)
                        Text(l10n.s.switcherWindowlessAppsFinder).tag(SwitcherWindowlessApps.finder.rawValue)
                        Text(l10n.s.switcherWindowlessAppsAll).tag(SwitcherWindowlessApps.all.rawValue)
                    }
                    .disabled(!switcherEnabled || switcherTakeOverSystemShortcuts)
                    NexSettingsNote(l10n.s.switcherWindowlessAppsCaption)
                    SwitcherAppRulesList()
                }
                .settingsSectionAnchor(.switcher)
            }
            if AppFeature.dockPreview.isAvailable {
                NexSettingsGroup {
                    do {
                        NexToggleRow(title: l10n.s.dockPreviewEnable, icon: "eye", isOn: $dockPreviewEnabled)
                            .onChange(of: dockPreviewEnabled) { _, _ in
                                DockPreviewService.shared.syncWithPreferences()
                            }
                        Text(dockPreviewCaption)
                            .font(.caption)
                            .foregroundStyle(dockPreviewWarning ? .orange : .secondary)
                        if dockPreviewEnabled {
                            HStack {
                                Text(l10n.s.dockPreviewOpenDelay)
                                Spacer()
                                TextField("", value: dockPreviewOpenDelayBinding,
                                          formatter: Self.dockPreviewOpenDelayFormatter)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 64)
                                Stepper("", value: dockPreviewOpenDelayBinding,
                                        in: DockPreviewSupport.openDelayMillisecondsRange,
                                        step: 50)
                                    .labelsHidden()
                                Text(verbatim: "ms")
                                    .foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            SettingsCaptionText(l10n.s.dockPreviewOpenDelayCaption)
                            HStack {
                                Text(l10n.s.dockPreviewBackgroundOpacity)
                                Slider(value: dockPreviewBackgroundOpacityBinding,
                                       in: DockPreviewSupport.backgroundOpacityRange,
                                       step: 0.05)
                                Text("\(dockPreviewBackgroundOpacityPercent)%")
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                            SettingsCaptionText(l10n.s.dockPreviewBackgroundOpacityCaption)
                            Toggle(l10n.s.dockPreviewQuitAppOnClose,
                                   isOn: $dockPreviewQuitAppOnClose)
                            SettingsCaptionText(l10n.s.dockPreviewQuitAppOnCloseCaption)
                        }
                    }
                } header: {
                    Text(l10n.s.dockPreviewName)
                }
                .settingsSectionAnchor(.dock)
            }
            // Clicking a Dock icon is its own installable feature in the hub, so
            // it gets its own section here. It used to sit under the Dock Preview
            // header, which named one feature over the controls of two.
            if AppFeature.dockClick.isAvailable {
                NexSettingsGroup {
                    do {
                        NexToggleRow(title: l10n.s.dockClickMinimize, icon: "cursorarrow.click", subtitle: l10n.s.dockClickMinimizeCaption, isOn: $dockClickMinimize)
                            .onChange(of: dockClickMinimize) { _, enabled in
                                if enabled { dockClickHide = false }
                                DockClickService.shared.syncWithPreferences()
                            }
                        NexToggleRow(title: l10n.s.dockClickHide, icon: "cursorarrow.click", subtitle: l10n.s.dockClickHideCaption, isOn: $dockClickHide)
                            .onChange(of: dockClickHide) { _, enabled in
                                if enabled { dockClickMinimize = false }
                                DockClickService.shared.syncWithPreferences()
                            }
                        NexToggleRow(title: l10n.s.dockClickCycleWindows, icon: "cursorarrow.click", subtitle: l10n.s.dockClickCycleWindowsCaption, isOn: $dockClickCycleWindows)
                            .onChange(of: dockClickCycleWindows) { _, _ in
                                DockClickService.shared.syncWithPreferences()
                            }
                    }
                } header: {
                    Text(FeatureStrings.hub(l10n.language).titleDockClick)
                }
                .settingsSectionAnchor(.dockClick)
            }
            if AppFeature.switcher.isAvailable || AppFeature.dockPreview.isAvailable {
                NexSettingsGroup {
                    NexSettingsRow(l10n.s.previewSizeLabel, icon: "eye") {
                        NexSegmented(options: [("small", l10n.s.previewSizeSmall), ("normal", l10n.s.previewSizeNormal), ("large", l10n.s.previewSizeLarge), ("xlarge", l10n.s.previewSizeXLarge)], selection: $previewSize)
                        .onChange(of: previewSize) { _, _ in
                            AppSwitcher.shared.syncWithPreferences()
                        }
                    }
                    NexToggleRow(title: l10n.s.minimalWindowPreviews, icon: "eye", subtitle: l10n.s.minimalWindowPreviewsCaption, isOn: $minimalPreviews)
                    WindowPreviewExclusionsList()
                } header: {
                    Text(FeatureStrings.windowPreviewExclusions(l10n.language).sectionTitle)
                }
            }
            if switcherEngaged || dockPreviewEngaged {
                if !permissions.accessibility {
                    NexSettingsGroup(l10n.s.permissionRequired) {
                        PermissionRow(kind: .accessibility)
                    }
                }
                if !permissions.screenRecording,
                   SwitcherSupport.needsScreenRecording(switcherEnabled: switcherEngaged,
                                                        simpleMode: switcherSimpleMode,
                                                        dockPreviewEnabled: dockPreviewEngaged) {
                    NexSettingsGroup {
                        PermissionRow(kind: .screenRecording)
                    }
                }
            }
        }
    }

    private var dockPreviewCaption: String {
        guard dockPreviewEnabled else { return l10n.s.dockPreviewEnableCaption }
        if !permissions.accessibility { return "\(l10n.s.permissionRequired): \(l10n.s.permissionAccessibility)" }
        if !permissions.screenRecording { return "\(l10n.s.permissionRequired): \(l10n.s.permissionScreenRecording)" }
        switch dockPreview.blockedReason {
        case .dockUnavailable: return l10n.s.dockPreviewDockUnavailable
        default:
            return l10n.s.dockPreviewEnableCaption
        }
    }

    private var dockPreviewWarning: Bool {
        dockPreviewEnabled && dockPreview.blockedReason != nil
    }

    private var dockPreviewBackgroundOpacityBinding: Binding<Double> {
        Binding(
            get: { DockPreviewSupport.sanitizedBackgroundOpacity(dockPreviewBackgroundOpacity) },
            set: { dockPreviewBackgroundOpacity = DockPreviewSupport.sanitizedBackgroundOpacity($0) }
        )
    }

    private var sanitizedSwitcherAppearanceDelay: Int {
        SwitcherSupport.sanitizedAppearanceDelay(milliseconds: switcherAppearanceDelay)
    }

    private var switcherAppearanceDelayBinding: Binding<Double> {
        Binding(
            get: { Double(sanitizedSwitcherAppearanceDelay) },
            set: {
                switcherAppearanceDelay = SwitcherSupport.sanitizedAppearanceDelay(
                    milliseconds: Int($0.rounded()))
            }
        )
    }

    private var dockPreviewBackgroundOpacityPercent: Int {
        Int((DockPreviewSupport.sanitizedBackgroundOpacity(dockPreviewBackgroundOpacity) * 100).rounded())
    }

    private var dockPreviewOpenDelayBinding: Binding<Int> {
        Binding(
            get: { DockPreviewSupport.sanitizedOpenDelay(milliseconds: dockPreviewOpenDelay) },
            set: { dockPreviewOpenDelay = DockPreviewSupport.sanitizedOpenDelay(milliseconds: $0) }
        )
    }

    /// Bounded here as well as in the binding: the field rejects an out-of-range
    /// number as it is typed rather than silently snapping it afterwards.
    private static let dockPreviewOpenDelayFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = NSNumber(value: DockPreviewSupport.openDelayMillisecondsRange.lowerBound)
        formatter.maximum = NSNumber(value: DockPreviewSupport.openDelayMillisecondsRange.upperBound)
        formatter.usesGroupingSeparator = false
        return formatter
    }()
}

// MARK: - About

struct AboutSettings: View {
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        Form {
            Section {
                aboutContent
            }

            if UpdateService.hasReleaseChannel {
                UpdatesView()
            } else {
                // ponytail: English only, like the rest of what this fork adds.
                Section(l10n.s.updatesSection) {
                    SettingsCaptionText("Updates arrive with the first release. Until then, build from the repository.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var aboutContent: some View {
        VStack(spacing: 14) {
            BrandBadge(size: 76)
            VStack(spacing: 3) {
                Text(AppInfo.name)
                    .font(.title2.bold())
                HStack(spacing: 6) {
                    Text("\(l10n.s.versionPrefix) \(AppInfo.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if AppInfo.isBeta {
                        Text(l10n.s.betaBadgeLabel)
                            .font(.nex(size: 10, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.1))
                            .foregroundStyle(.secondary)
                            .clipShape(Capsule())
                    }
                }
                if AppInfo.isDeveloperBuild, let commit = AppInfo.buildCommit {
                    // Dev-only: which source commit this build came from. Never shipped.
                    Text(commit)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            Text(l10n.s.aboutDescription)
                .font(.nex(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button(l10n.s.reviewIntro) {
                    appDelegate()?.showOnboarding()
                }
                Button(l10n.s.reviewHighlights) {
                    appDelegate()?.showUpdateHighlights()
                }
                Link(l10n.s.viewOnGitHub, destination: AppInfo.repositoryURL)
            }
            Text(AppInfo.copyright)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

// MARK: - Release notes

struct ReleaseNotesSettings: View {
    @ObservedObject private var l10n = L10n.shared
    private let notes = ReleaseNotes.current

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(l10n.s.obWhatsNewTitle)
                    .font(.title2.bold())
                Text(versionLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if notes.sections.isEmpty {
                        fallbackNote
                    } else {
                        ForEach(Array(notes.sections.enumerated()), id: \.offset) { _, section in
                            releaseSection(section)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var versionLine: String {
        if let date = notes.date {
            return "v\(notes.version) · \(date)"
        }
        return "v\(notes.version)"
    }

    private var fallbackNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "checkmark.circle.fill")
                .font(.nex(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 18, alignment: .center)
            Text(l10n.s.obWhatsNewFallback)
                .font(.nex(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func releaseSection(_ section: ReleaseNoteSection) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if !section.title.isEmpty {
                Text(section.title)
                    .font(.nex(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                releaseItem(item, sectionTitle: section.title)
            }
        }
    }

    @ViewBuilder
    private func releaseItem(_ item: ReleaseNoteItem, sectionTitle: String) -> some View {
        switch item {
        case let .paragraph(text):
            Text(text)
                .font(.nex(size: 12.8))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        case let .bullet(text):
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: iconName(for: sectionTitle))
                    .font(.nex(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 18, alignment: .center)
                Text(text)
                    .font(.nex(size: 13))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case let .image(image):
            if let nsImage = releaseNoteImage(image) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(.quaternary, lineWidth: 1)
                    )
                    .accessibilityLabel(image.alt)
                    .padding(.leading, 27)
            }
        }
    }

    private func releaseNoteImage(_ image: ReleaseNoteImage) -> NSImage? {
        var path = image.path
        if let resourcesRange = path.range(of: "Resources/") {
            path = String(path[resourcesRange.lowerBound...])
        }
        if path.hasPrefix("Resources/") {
            path.removeFirst("Resources/".count)
        }
        let nsPath = path as NSString
        let ext = nsPath.pathExtension
        let name = (nsPath.deletingPathExtension as NSString).lastPathComponent
        let directory = nsPath.deletingLastPathComponent
        guard !name.isEmpty, !ext.isEmpty else { return nil }
        let subdirectory = directory.isEmpty || directory == "." ? nil : directory
        guard let url = Bundle.main.url(forResource: name,
                                        withExtension: ext,
                                        subdirectory: subdirectory) else { return nil }
        return NSImage(contentsOf: url)
    }

    private func iconName(for title: String) -> String {
        switch title.lowercased() {
        case "added": return "plus.circle.fill"
        case "changed": return "slider.horizontal.3"
        case "fixed": return "checkmark.circle.fill"
        default: return "circle.fill"
        }
    }
}

// MARK: - Support and community

struct SupportSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                BrandBadge(size: 78)

                VStack(spacing: 7) {
                    Text(l10n.s.supportIntroTitle)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(l10n.s.supportIntroStarMessage)
                        .font(.nex(size: 14))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 460)
                }

                Button {
                    openURL(AppInfo.repositoryURL)
                } label: {
                    Label(l10n.s.supportIntroStarButton, systemImage: "star.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text(l10n.s.donateThanks)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.vertical, 26)
        }
    }
}

// MARK: - Shared settings rows

/// A grey line of explanation, inset like a row inside a card.
private struct SettingsCaptionText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        NexSettingsNote(text)
    }
}

/// A switch row with its explanation underneath.
private struct SettingsToggleWithCaption: View {
    let title: String
    let caption: String
    var icon = "switch.2"
    @Binding var isOn: Bool

    var body: some View {
        NexToggleRow(title: title, icon: icon, subtitle: caption, isOn: $isOn)
    }
}

// MARK: - Shared permission row

enum PermissionKind {
    case accessibility
    case screenRecording
    case microphone
}

/// Status + actions for one TCC permission; shared by Settings and onboarding.
struct PermissionRow: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @State private var pollingDemandID = UUID()
    let kind: PermissionKind

    private var granted: Bool {
        switch kind {
        case .accessibility: return permissions.accessibility
        case .screenRecording: return permissions.screenRecording
        case .microphone: return permissions.microphone == .granted
        }
    }

    private var monitorsActivePermission: Bool {
        switch kind {
        case .accessibility, .screenRecording: return true
        case .microphone: return false
        }
    }

    private var name: String {
        switch kind {
        case .accessibility: return l10n.s.permissionAccessibility
        case .screenRecording: return l10n.s.permissionScreenRecording
        case .microphone:
            return FeatureStrings.recorder(l10n.language).microphonePermissionName
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(granted ? .green : .orange)
                Text(name)
                Spacer()
                Text(granted ? l10n.s.permissionGranted : l10n.s.permissionMissing)
                    .font(.caption)
                    .foregroundStyle(granted ? .green : .orange)
            }
            if !granted {
                HStack(spacing: 8) {
                    Button(l10n.s.permissionRequest) {
                        switch kind {
                        case .accessibility:
                            permissions.requestAccessibility()
                        case .screenRecording:
                            permissions.requestScreenRecording()
                        case .microphone:
                            permissions.requestMicrophone()
                        }
                    }
                    Button(l10n.s.permissionOpenSettings) {
                        switch kind {
                        case .accessibility:
                            permissions.openAccessibilitySettings()
                        case .screenRecording:
                            permissions.openScreenRecordingSettings()
                        case .microphone:
                            permissions.openMicrophoneSettings()
                        }
                    }
                }
                .controlSize(.small)
            }
        }
        .onAppear {
            if monitorsActivePermission {
                permissions.setActivePermissionSurface(pollingDemandID, visible: true)
            }
        }
        .onDisappear {
            permissions.setActivePermissionSurface(pollingDemandID, visible: false)
        }
    }
}

/// The mark, the name and the version at the top of the sidebar. A click
/// lands on About, where the same badge sits large.
private struct SettingsBrandHeader: View {
    let onOpenAbout: () -> Void

    var body: some View {
        Button(action: onOpenAbout) {
            HStack(spacing: 12) {
                BrandBadge(size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(AppInfo.name)
                        .font(.nex(size: 17, weight: .semibold))
                    Text(AppInfo.version)
                        .font(.nex(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .accessibilityLabel("\(AppInfo.name) \(AppInfo.version)")
    }
}

/// The sidebar's search field: a rounded well with a magnifier. Esc and the
/// clear button empty the query, matching the system field.
private struct SidebarSearchField: View {
    @ObservedObject private var l10n = L10n.shared
    @Binding var query: String
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.nex(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(l10n.s.settingsSearchPlaceholder, text: $query)
                .textFieldStyle(.plain)
                .font(.nex(size: 13))
                .focused(isFocused)
                .onExitCommand { query = "" }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.nexPress)
                .accessibilityLabel(l10n.s.urlCleanerClearButton)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(SettingsShellStyle.track)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isFocused.wrappedValue ? Theme.accent.opacity(0.6) : SettingsShellStyle.hairline)
        )
        .animation(AppAppearanceController.shared.motion.spring, value: query.isEmpty)
        .animation(AppAppearanceController.shared.motion.spring, value: isFocused.wrappedValue)
    }
}

/// A quiet section name, the way Finder and System Settings group a sidebar.
private struct SidebarSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.nex(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One page in the sidebar. The selected page reads in the accent, over a
/// faint pill that slides from row to row.
private struct SidebarPageRow: View {
    @ObservedObject private var appearance = AppAppearanceController.shared
    let title: String
    let icon: String
    let isSelected: Bool
    let namespace: Namespace.ID
    var emphasized = false
    /// A word after the title, for something waiting on that page.
    var badge: String?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.nex(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .frame(width: 20)
                Text(title)
                    .font(.nex(size: 13.5, weight: isSelected || emphasized ? .semibold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.nex(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7 * AppAppearanceController.shared.density.scale)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: NexRadius.scaled(9), style: .continuous)
                        .fill(Color.primary.opacity(0.09))
                        .matchedGeometryEffect(id: "sidebarSelection", in: namespace)
                } else if hovered {
                    RoundedRectangle(cornerRadius: NexRadius.scaled(9), style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The capsule at the top centre of the window: the page in view, the
/// appearance switch and help.
private struct SettingsTitlePill: View {
    let pageTitle: String
    @ObservedObject private var appearance = AppAppearanceController.shared

    var body: some View {
        HStack(spacing: 14) {
            Text("\(AppInfo.name) Settings")
                .font(.nex(size: 13, weight: .semibold))
            Divider().frame(height: 14)
            Button {
                withAnimation(appearance.motion.spring) {
                    let all = AppAppearance.allCases
                    let index = all.firstIndex(of: appearance.appearance) ?? 0
                    appearance.appearance = all[(index + 1) % all.count]
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.nex(size: 14, weight: .medium))
                    Text(appearance.appearance.rawValue.capitalized)
                        .font(.nex(size: 12))
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
            }
            .buttonStyle(.nexPress)
            .help("Switch between System, Light and Dark")
            Button {
                SettingsRouter.shared.page = .support
            } label: {
                Image(systemName: "questionmark.circle")
                    .font(.nex(size: 15, weight: .medium))
            }
            .buttonStyle(.nexPress)
            .help("Help")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Capsule().fill(SettingsShellStyle.sidebarFill))
        .overlay(Capsule().strokeBorder(SettingsShellStyle.hairline))
        .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
        .padding(.top, 8)
    }
}
