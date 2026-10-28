import SwiftUI
import UniformTypeIdentifiers

/// Settings › Layout: every surface Nex draws, and what sits on it, on one
/// page. Each surface's own page carries the same editors.
///
/// ponytail: English only, like the rest of what this fork adds.
struct LayoutSettings: View {
    enum Surface: String, CaseIterable, Identifiable {
        case menuBar, panel, notch, closed, rail, wheel
        var id: String { rawValue }
        var title: String {
            switch self {
            case .menuBar: "Menu bar"
            case .panel: "Panel"
            case .notch: "Notch"
            case .closed: "Closed notch"
            case .rail: "Edge Rail"
            case .wheel: "Wheel"
            }
        }

        /// A surface whose feature is not installed has nothing to arrange.
        var isAvailable: Bool {
            switch self {
            case .menuBar, .panel: true
            case .notch, .closed: AppFeature.notch.isAvailable
            case .rail: AppFeature.edgeRail.isAvailable
            case .wheel: AppFeature.radialMenu.isAvailable
            }
        }
    }

    @AppStorage("layoutSettingsSurface") private var surfaceRaw = Surface.menuBar.rawValue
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
            let surface = Surface(rawValue: surfaceRaw).flatMap { surfaces.contains($0) ? $0 : nil } ?? .menuBar
            if surfaces.count > 1 {
                NexSegmented(options: surfaces.map { ($0.rawValue, $0.title) },
                             selection: Binding { surface.rawValue } set: { surfaceRaw = $0 })
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            switch surface {
            case .menuBar:
                NexSettingsGroup("Menu bar") {
                    NexSettingsNote("Your menu bar as it is right now, every app's icons included. Drag an icon down to hide it behind the arrow, up to bring it back. ⌘-dragging in the menu bar itself does the same.")
                    MenuBarLayoutEditor()
                }
            case .panel:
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

/// The menu bar of this Mac, read live: what is in the bar and what hides
/// behind the arrow, each icon as it looks right now.
struct MenuBarLayoutEditor: View {
    @State private var layout = MenuBarItems.Layout()
    @State private var moving = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("In the menu bar", items: layout.shown, hidden: false)
            row("Hidden behind the arrow", items: layout.hidden, hidden: true)
            HStack {
                if moving {
                    ProgressView().controlSize(.small)
                    Text("Moving…").font(.nex(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if !layout.hidden.isEmpty {
                    Button("Show hidden for a moment") { MenuBarHider.shared.reveal() }
                }
                Button("Refresh") { refresh() }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .onAppear(perform: refresh)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { refresh() }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { refresh() }
        }
    }

    private func row(_ title: String, items: [MenuBarEntry], hidden: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.nex(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 0) {
                ForEach(items) { entry in
                    icon(entry)
                        .draggable(String(entry.id))
                        .contextMenu {
                            if !entry.isFixed {
                                Button(hidden ? "Show in the Menu Bar" : "Hide Behind the Arrow") { move(entry, hidden: !hidden) }
                            }
                        }
                }
                if items.isEmpty {
                    Text(hidden ? "Drag icons here to hide them" : "Drag icons here to show them")
                        .font(.nex(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 36)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .fill(Color.gray.opacity(colorScheme == .dark ? 0.32 : 0.4)))
            .dropDestination(for: String.self) { ids, _ in
                let all = layout.shown + layout.hidden
                guard let id = ids.first.flatMap(UInt32.init), let entry = all.first(where: { $0.id == id }),
                      hidden != layout.hidden.contains(entry) else { return false }
                move(entry, hidden: hidden)
                return true
            }
        }
    }

    /// The icon exactly as the menu bar draws it, or its name when the
    /// picture cannot be read.
    @ViewBuilder
    private func icon(_ entry: MenuBarEntry) -> some View {
        Group {
            if let image = entry.image {
                Image(nsImage: image)
                    .frame(width: entry.frame.width, height: entry.frame.height)
            } else {
                Text(entry.title)
                    .font(.nex(size: 11))
                    .padding(.horizontal, 6)
                    .frame(height: entry.frame.height)
            }
        }
        .opacity(entry.isFixed ? 0.6 : 1)
        .help(entry.isFixed ? "\(entry.title) stays where macOS puts it" : entry.title)
        .accessibilityLabel(entry.title)
    }

    private func move(_ entry: MenuBarEntry, hidden: Bool) {
        guard !moving else { return }
        moving = true
        MenuBarHider.shared.move(entry, hidden: hidden) {
            moving = false
            refresh()
        }
    }

    private func refresh() {
        DispatchQueue.global(qos: .userInitiated).async {
            let read = MenuBarItems.read()
            DispatchQueue.main.async { layout = read }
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
