import SwiftUI
import UniformTypeIdentifiers

/// Settings › Layout: every surface Nex draws, and what sits on it, on one
/// page. Each surface's own page carries the same editors.
///
/// ponytail: English only, like the rest of what this fork adds.
struct LayoutSettings: View {
    enum Surface: String, CaseIterable, Identifiable {
        case panel, notch, closed, rail, wheel
        var id: String { rawValue }
        var title: String {
            switch self {
            case .panel: "Menu bar"
            case .notch: "Notch"
            case .closed: "Closed notch"
            case .rail: "Edge Rail"
            case .wheel: "Wheel"
            }
        }

        /// A surface whose feature is not installed has nothing to arrange.
        var isAvailable: Bool {
            switch self {
            case .panel: true
            case .notch, .closed: AppFeature.notch.isAvailable
            case .rail: AppFeature.edgeRail.isAvailable
            case .wheel: AppFeature.radialMenu.isAvailable
            }
        }
    }

    @AppStorage("layoutSettingsSurface") private var surfaceRaw = Surface.panel.rawValue
    @AppStorage(DefaultsKey.edgeRailEnabled) private var railEnabled = false
    @AppStorage(DefaultsKey.edgeRailItems) private var railItems = RingGauge.railDefault

    var body: some View {
        NexSettingsPage(title: "Layout", subtitle: "What sits where, what each thing does, and how it looks") {
            NexSettingsGroup {
                NexSettingsRow("Start from", icon: "wand.and.stars",
                               subtitle: "Sets every surface at once; change anything after") {
                    HStack(spacing: 8) {
                        Menu("Starter") {
                            ForEach(LayoutPreset.allCases) { preset in
                                Button(preset.title) { preset.apply() }
                            }
                        }
                        .fixedSize()
                        Button("Export…") { LayoutPreset.export() }
                        Button("Import…") { LayoutPreset.importFile() }
                    }
                }
            }
            let surfaces = Surface.allCases.filter(\.isAvailable)
            let surface = Surface(rawValue: surfaceRaw).flatMap { surfaces.contains($0) ? $0 : nil } ?? .panel
            if surfaces.count > 1 {
                NexSegmented(options: surfaces.map { ($0.rawValue, $0.title) },
                             selection: Binding { surface.rawValue } set: { surfaceRaw = $0 })
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            switch surface {
            case .panel:
                NexSettingsGroup("Nex in the menu bar") {
                    NexSettingsNote("Each icon Nex puts in the menu bar. With the notch and the Edge Rail none is needed: Nex opens from Spotlight and the Dock, and its icon comes back while its panel is open.")
                    MenuBarIconsEditor()
                }
                NexSettingsGroup("Other apps' icons") {
                    MenuBarHiderRows()
                }
                NexSettingsGroup("Pinned rings") {
                    NexSettingsNote("Rings over the panel's tabs, live while it is open. Leave empty for none.")
                    RingListEditor(key: DefaultsKey.panelRingItems, fallback: "", limit: 6)
                }
                NexSettingsGroup("Menu bar panel") {
                    NexSettingsNote("The panel's tabs, left to right. Drag to move, the eye to hide. Right-click a tab in the panel for the same.")
                    PanelOrderEditor()
                }
            case .notch:
                NexSettingsGroup("Tabs") {
                    NexSettingsNote("Left to right. Drag one to move it.")
                    NotchTabsEditor()
                }
                NexSettingsGroup("Home") {
                    NexSettingsNote("Up to four cards.")
                    NotchHomeEditor()
                }
                NexSettingsGroup("Rings card") {
                    RingListEditor(key: DefaultsKey.notchRingItems, fallback: RingGauge.notchDefault, limit: 6)
                }
            case .closed:
                NexSettingsGroup("Live activities") {
                    NexSettingsNote("Shown beside the camera while they run. When two run, the first one wins.")
                    NotchActivitiesEditor()
                }
                NexSettingsGroup("Idle and click") {
                    NotchIdleAndClickRows()
                }
            case .rail:
                NexSettingsGroup("Edge Rail") {
                    NexToggleRow(title: "Edge Rail", icon: "sidebar.right", isOn: $railEnabled)
                    RingListEditor(key: DefaultsKey.edgeRailItems, fallback: RingGauge.railDefault)
                }
            case .wheel:
                NexSettingsGroup("Wheel") {
                    NexSettingsNote("The wheel around the pointer has its own editor, with profiles, a shortcut and a mouse button each.")
                    Button("Open the wheel editor") { SettingsRouter.shared.page = .radialMenu }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
            }
        }
        .onChange(of: "\(railEnabled)\(railItems)") { _, _ in EdgeRailService.shared.syncWithPreferences() }
    }
}

// MARK: - Menu bar

/// A switch for every icon Nex can put in the menu bar, whatever page it
/// otherwise lives on.
struct MenuBarIconsEditor: View {
    @AppStorage(DefaultsKey.menuBarIconHidden) private var mainHidden = false
    @AppStorage(DefaultsKey.nexpadMenuBarButton) private var nexpad = false
    @AppStorage(DefaultsKey.claudeMenuBarEnabled) private var claude = true
    @AppStorage(DefaultsKey.displayMenuBar) private var displays = false
    @AppStorage(DefaultsKey.windowLayoutMenuBarItem) private var windowLayout = true
    @AppStorage(DefaultsKey.batteryCareMenuBar) private var batteryCare = false

    var body: some View {
        NexToggleRow(title: "Nex", icon: "", subtitle: "The panel, Keep Awake and the readings",
                     isOn: Binding { !mainHidden } set: { mainHidden = !$0 })
        if AppFeature.nexpad.isAvailable {
            NexToggleRow(title: "Nexpad", icon: "", isOn: synced($nexpad) { NexpadService.shared.syncWithPreferences() })
        }
        if AppFeature.claudeUsage.isAvailable {
            NexToggleRow(title: "Claude usage", icon: "", isOn: synced($claude) { ClaudeUsageService.shared.syncWithPreferences() })
        }
        if AppFeature.brightness.isAvailable {
            NexToggleRow(title: "Displays", icon: "", isOn: synced($displays) { DisplaysStatusItem.shared.sync() })
        }
        if AppFeature.windowLayout.isAvailable {
            NexToggleRow(title: "Window layout", icon: "", isOn: synced($windowLayout) { WindowLayoutService.shared.syncWithPreferences() })
        }
        if AppFeature.batteryCare.isAvailable {
            NexToggleRow(title: "Battery Care", icon: "", isOn: synced($batteryCare) { BatteryCareStatusItem.shared.sync() })
        }
    }

    /// The stored switch, and the item following it at once.
    private func synced(_ value: Binding<Bool>, _ apply: @escaping () -> Void) -> Binding<Bool> {
        Binding { value.wrappedValue } set: {
            value.wrappedValue = $0
            apply()
        }
    }
}

/// The divider that hides other apps' icons, and the way to see them.
struct MenuBarHiderRows: View {
    @AppStorage(DefaultsKey.menuBarHiderEnabled) private var enabled = false

    var body: some View {
        NexToggleRow(title: "Hide icons behind a line", icon: "",
                     subtitle: "A line and an arrow join the menu bar. ⌘-drag any icon left of the line to hide it; click the arrow to see them for ten seconds.",
                     isOn: Binding { enabled } set: {
                         enabled = $0
                         MenuBarHider.shared.syncWithPreferences()
                     })
        if enabled {
            NexSettingsRow("Hidden icons", icon: "", subtitle: "Out of sight until the arrow is clicked") {
                Button("Show for a moment") { MenuBarHider.shared.reveal() }
            }
        }
    }
}

// MARK: - Notch editors, shared with Settings › Notch

/// The notch's tabs in order; the hidden ones keep their place after them.
struct NotchTabsEditor: View {
    @AppStorage(DefaultsKey.notchModuleOrder) private var orderRaw = ""
    @AppStorage(DefaultsKey.notchHiddenModules) private var hiddenRaw = ""

    var body: some View {
        NexChipEditor(shown: shown, all: NotchModule.allCases.filter(\.isAvailable), minimum: 1,
                      title: \.title, symbol: \.symbol) { _ in EmptyView() }
            .padding(.horizontal, 14)
    }

    private var shown: Binding<[NotchModule]> {
        Binding {
            let hidden = NotchModuleOrder.hidden(hiddenRaw)
            return NotchModuleOrder.decode(orderRaw).filter { !hidden.contains($0) && $0.isAvailable }
        } set: { shown in
            let rest = NotchModule.allCases.filter { !shown.contains($0) }
            // A tab whose feature is not installed keeps whatever it had.
            let wasHidden = NotchModuleOrder.hidden(hiddenRaw)
            orderRaw = NotchModuleOrder.encode(shown + rest)
            hiddenRaw = NotchModuleOrder.encode(rest.filter { $0.isAvailable || wasHidden.contains($0) })
            NotchService.shared.syncWithPreferences()
        }
    }
}

/// Up to four cards on the notch's Home.
struct NotchHomeEditor: View {
    @AppStorage(DefaultsKey.notchHomeCards) private var raw = NotchHomeCard.encode(NotchHomeCard.standard)

    var body: some View {
        NexChipEditor(shown: Binding(get: { NotchHomeCard.decode(raw) }, set: { raw = NotchHomeCard.encode($0) }),
                      all: NotchHomeCard.allCases, limit: 4, minimum: 1,
                      title: \.title, symbol: \.symbol) { _ in EmptyView() }
            .padding(.horizontal, 14)
    }
}

/// Which live activities the closed notch shows, first wins.
struct NotchActivitiesEditor: View {
    @AppStorage(DefaultsKey.notchActivityOrder) private var raw: String?

    var body: some View {
        NexChipEditor(shown: Binding(get: { _ = raw; return NotchActivityKind.order() },
                                     set: { NotchActivityKind.setOrder($0); NotchService.shared.syncWithPreferences() }),
                      all: NotchActivityKind.orderable,
                      title: \.title, symbol: \.symbol) { _ in EmptyView() }
            .padding(.horizontal, 14)
    }
}

/// What the closed notch shows while nothing runs, and what a click does.
struct NotchIdleAndClickRows: View {
    @AppStorage(DefaultsKey.notchIdleLeft) private var idleLeft = ""
    @AppStorage(DefaultsKey.notchIdleRight) private var idleRight = ""
    @AppStorage(DefaultsKey.notchClosedClick) private var click = NotchClosedClick.open.rawValue

    var body: some View {
        NexSettingsRow("When idle, left", icon: "rectangle.lefthalf.inset.filled",
                       subtitle: "Shown while nothing runs; the notch stays a little wider") {
            picker($idleLeft)
        }
        NexSettingsRow("When idle, right", icon: "rectangle.righthalf.inset.filled") {
            picker($idleRight)
        }
        NexSettingsRow("Click", icon: "cursorarrow.click", subtitle: "What a click on the closed notch does") {
            Menu(clickTitle) {
                ForEach(NexCommand.allCases) { command in
                    Button { click = command.rawValue } label: {
                        Label(command.title, systemImage: command.symbolName)
                    }
                }
            }
            .fixedSize()
        }
        .onChange(of: idleLeft + "|" + idleRight) { _, _ in NotchService.shared.syncWithPreferences() }
    }

    private var clickTitle: String {
        if let command = NexCommand(rawValue: click) { return command.title }
        return NotchClosedClick(rawValue: click)?.title ?? NexCommand.openNotch.title
    }

    private func picker(_ selection: Binding<String>) -> some View {
        Picker("", selection: selection) {
            Text("Nothing").tag("")
            Divider()
            ForEach(RingGauge.allCases.filter { !$0.isShortcut }) { gauge in
                Label(gauge.title, systemImage: gauge.symbol).tag(gauge.rawValue)
            }
        }
        .labelsHidden()
        .frame(width: 190)
    }
}

// MARK: - Starters and sharing

/// Three starting layouts, and a layout saved to a file and read back: the
/// keys below are the whole of "what sits where", nothing else.
enum LayoutPreset: String, CaseIterable, Identifiable {
    case minimal, developer, creator
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    static var keys: [String] {
        [DefaultsKey.panelSectionOrder, DefaultsKey.panelRingItems, DefaultsKey.notchModuleOrder, DefaultsKey.notchHiddenModules,
         DefaultsKey.notchHomeCards, DefaultsKey.notchRingItems, DefaultsKey.edgeRailItems, DefaultsKey.ringPrefs,
         DefaultsKey.ringColorMode, DefaultsKey.ringColors, DefaultsKey.notchActivityOrder, DefaultsKey.notchIdleLeft,
         DefaultsKey.notchIdleRight, DefaultsKey.notchClosedClick]
            + PanelSectionID.allCases.map(\.visibilityKey)
    }

    private var panel: [PanelSectionID] {
        switch self {
        case .minimal: [.keepAwake, .mixer, .system, .power]
        case .developer: [.claude, .system, .network, .utilities, .controls, .keepAwake]
        case .creator: [.keepAwake, .brightness, .mixer, .nexwall, .utilities]
        }
    }

    private var tabs: [NotchModule] {
        switch self {
        case .minimal: [.home, .media, .calendar, .shelf]
        case .developer: [.home, .claude, .developer, .media, .calendar, .clipboard, .shelf]
        case .creator: [.home, .media, .shelf, .clipboard, .apps, .notes]
        }
    }

    private var home: [NotchHomeCard] {
        switch self {
        case .minimal: [.media, .week, .weather]
        case .developer: [.media, .week, .rings]
        case .creator: [.media, .focus, .weather]
        }
    }

    private var rail: [RingGauge] {
        switch self {
        case .minimal: [.battery, .cpu, .memory]
        case .developer: [.claude, .codex, .cpu, .memory, .network, .battery]
        case .creator: [.battery, .disk, .media, .focus, .recording]
        }
    }

    private var activities: [NotchActivityKind] {
        switch self {
        case .minimal: [.focus, .music]
        case .developer: [.recording, .focus, .music]
        case .creator: [.recording, .music, .focus, .keepAwake]
        }
    }

    @MainActor
    func apply() {
        let defaults = UserDefaults.standard
        PanelLayout.setOrder(panel + PanelSectionID.allCases.filter { !panel.contains($0) })
        for section in PanelSectionID.allCases { PanelLayout.setShown(panel.contains(section), for: section) }
        let rest = NotchModule.allCases.filter { !tabs.contains($0) }
        defaults.set(NotchModuleOrder.encode(tabs + rest), forKey: DefaultsKey.notchModuleOrder)
        defaults.set(NotchModuleOrder.encode(rest), forKey: DefaultsKey.notchHiddenModules)
        defaults.set(NotchHomeCard.encode(home), forKey: DefaultsKey.notchHomeCards)
        defaults.set(RingGauge.serialize(rail), forKey: DefaultsKey.edgeRailItems)
        NotchActivityKind.setOrder(activities, defaults)
        defaults.set(self == .developer ? RingGauge.clock.rawValue : "", forKey: DefaultsKey.notchIdleLeft)
        defaults.set(self == .developer ? RingGauge.battery.rawValue : "", forKey: DefaultsKey.notchIdleRight)
        Self.applied()
    }

    static func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Nex Layout.plist"
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let defaults = UserDefaults.standard
        let values = keys.reduce(into: [String: Any]()) { result, key in
            if let value = defaults.object(forKey: key) { result[key] = value }
        }
        (values as NSDictionary).write(to: url, atomically: true)
    }

    @MainActor
    static func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url,
              let values = NSDictionary(contentsOf: url) as? [String: Any] else { return }
        // Only layout keys are taken from the file, whatever else it holds,
        // and only as the plain text or switch each one is.
        let allowed = Set(keys)
        for (key, value) in values where allowed.contains(key) {
            if key == DefaultsKey.ringPrefs, let raw = value as? String {
                UserDefaults.standard.set(safeRingPrefs(raw), forKey: key)
            } else if value is String || value is Bool {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
        applied()
    }

    /// A layout file from someone else must not make a ring open an app, a
    /// file, a link or press keys: those clicks are dropped, Nex's own
    /// actions and the looks are kept.
    static func safeRingPrefs(_ raw: String) -> String {
        var prefs = RingPrefs.decode(raw)
        let safe: Set<RadialMenuItem.Kind> = [.nex, .tool, .quickToggle, .media, .windowLayout]
        for (gauge, var pref) in prefs {
            if let kind = pref.click?.kind, !safe.contains(kind) { pref.click = nil }
            if let kind = pref.altClick?.kind, !safe.contains(kind) { pref.altClick = nil }
            prefs[gauge] = pref
        }
        return RingPrefs.encode(prefs)
    }

    @MainActor
    private static func applied() {
        NexHaptic.level()
        NotchService.shared.syncWithPreferences()
        EdgeRailService.shared.syncWithPreferences()
    }
}
