import SwiftUI
import UniformTypeIdentifiers

/// Settings › Layout: every surface Nex draws, and what sits on it, on one
/// page. Each surface's own page carries the same editors.
///
/// ponytail: English only, like the rest of what this fork adds.
struct LayoutSettings: View {
    enum Surface: String, CaseIterable, Identifiable {
        case menuBar, panel, notch, rail, wheel
        var id: String { rawValue }
        var title: String {
            switch self {
            case .menuBar: "Menu bar"
            case .panel: "Panel"
            case .notch: "Notch"
            case .rail: "Edge Rail"
            case .wheel: "Wheel"
            }
        }

        /// A surface whose feature is not installed has nothing to arrange.
        var isAvailable: Bool {
            switch self {
            case .menuBar, .panel: true
            case .notch: AppFeature.notch.isAvailable
            case .rail: AppFeature.edgeRail.isAvailable
            case .wheel: AppFeature.radialMenu.isAvailable
            }
        }
    }

    @AppStorage("layoutSettingsSurface") private var surfaceRaw = Surface.menuBar.rawValue
    @AppStorage(DefaultsKey.edgeRailEnabled) private var railEnabled = false
    @AppStorage(DefaultsKey.edgeRailItems) private var railItems = RingGauge.railDefault
    /// Bumped by a starter or an import, so every editor reads the new layout.
    @State private var revision = 0

    var body: some View {
        NexSettingsPage(title: "Layout", subtitle: "What sits where, what each thing does, and how it looks") {
            NexSettingsGroup {
                NexSettingsRow("Start from", icon: "wand.and.stars",
                               subtitle: "Sets every surface at once; change anything after") {
                    HStack(spacing: 8) {
                        Menu("Starter") {
                            ForEach(LayoutPreset.allCases) { preset in
                                Button(preset.title) { preset.apply(); revision += 1 }
                            }
                        }
                        .fixedSize()
                        Button("Export…") { LayoutPreset.export() }
                        Button("Import…") { LayoutPreset.importFile(); revision += 1 }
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
            Group {
            switch surface {
            case .menuBar:
                NexSettingsGroup("Menu bar") {
                    NexSettingsNote("Your menu bar as it is right now, every app's icons included. Drag an icon between the rows to show it, hide it behind the arrow, or take it out; drag it back up to add it again. Right-click an icon for the same.")
                    MenuBarLayoutEditor()
                }
            case .panel:
                NexSettingsGroup("Tabs") {
                    NexSettingsNote("The panel's tabs, left to right. Drag one to move it, click it to remove it, click a dashed one to add it.")
                    PanelTabsEditor()
                }
                NexSettingsGroup("Pinned rings") {
                    NexSettingsNote("Rings over the panel's tabs, live while it is open. Leave empty for none.")
                    RingListEditor(key: DefaultsKey.panelRingItems, fallback: "", limit: 6)
                }
            case .notch:
                NexSettingsGroup("Open notch: tabs") {
                    NexSettingsNote("Left to right. Drag one to move it, click it to remove it, click a dashed one to add it.")
                    NotchTabsEditor()
                }
                NexSettingsGroup("Open notch: Home") {
                    NexSettingsNote("Up to four cards.")
                    NotchHomeEditor()
                }
                NexSettingsGroup("Open notch: rings card") {
                    RingListEditor(key: DefaultsKey.notchRingItems, fallback: RingGauge.notchDefault, limit: 6)
                }
                NexSettingsGroup("Closed notch: live activities") {
                    NexSettingsNote("Shown beside the camera while they run. When two run, the first one wins.")
                    NotchActivitiesEditor()
                }
                NexSettingsGroup("Closed notch: idle and click") {
                    NotchIdleAndClickRows()
                }
            case .rail:
                NexSettingsGroup("Edge Rail") {
                    NexToggleRow(title: "Edge Rail", icon: "sidebar.right", isOn: $railEnabled)
                    RingListEditor(key: DefaultsKey.edgeRailItems, fallback: RingGauge.railDefault)
                }
            case .wheel:
                RadialMenuSettings(embedded: true)
            }
            }
            .id(revision)
        }
        .onChange(of: "\(railEnabled)\(railItems)") { _, _ in EdgeRailService.shared.syncWithPreferences() }
    }
}

// MARK: - Menu bar

/// The menu bar of this Mac, read live: what is in the bar, what hides
/// behind the arrow and what was taken out, each icon as it looks.
struct MenuBarLayoutEditor: View {
    private enum Row { case shown, hidden, removed }

    @State private var layout = MenuBarItems.Layout()
    @State private var removed = RemovedMenuBarIcon.load()
    @State private var nexOff: [NexMenuBarIcon] = []
    @State private var busy = false
    @State private var problem: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("In the menu bar", .shown) { ForEach(layout.shown) { barIcon($0, in: .shown) } }
            row("Hidden behind the arrow", .hidden) { ForEach(layout.hidden) { barIcon($0, in: .hidden) } }
            row("Removed", .removed) {
                ForEach(removed) { removedIcon($0) }
                ForEach(nexOff) { nexIcon($0) }
            }
            if let problem {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    Text(problem).font(.nex(size: 12)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Open Menu Bar Settings") { Self.openMenuBarSettings() }
                }
            }
            HStack {
                if busy {
                    ProgressView().controlSize(.small)
                    Text("Moving…").font(.nex(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if !layout.hidden.isEmpty {
                    Button("Show Hidden") {
                        MenuBarHider.shared.reveal()
                        refresh(after: 0.6)
                    }
                    .help("Brings the hidden icons into the menu bar for ten seconds")
                }
                Button("More in System Settings…") { Self.openMenuBarSettings() }
                    .help("System icons and the apps allowed in the menu bar")
                Button("Refresh") { refresh() }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .onAppear { refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refresh(after: 1.5)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refresh(after: 0.5)
        }
    }

    private var empty: [Row: String] {
        [.shown: "Drag icons here to show them", .hidden: "Drag icons here to hide them",
         .removed: "Drag icons here to take them out of the menu bar"]
    }

    private func row<Content: View>(_ title: String, _ row: Row, @ViewBuilder content: () -> Content) -> some View {
        let isEmpty = switch row {
        case .shown: layout.shown.isEmpty
        case .hidden: layout.hidden.isEmpty
        case .removed: removed.isEmpty && nexOff.isEmpty
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.nex(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            // A full menu bar is wider than the page: it scrolls sideways
            // inside its strip instead of stretching the page past the window.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    content()
                    if isEmpty {
                        Text(empty[row] ?? "")
                            .font(.nex(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 36)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .fill(Color.gray.opacity(colorScheme == .dark ? 0.32 : 0.4)))
            .dropDestination(for: String.self) { payloads, _ in
                guard let payload = payloads.first else { return false }
                drop(payload, on: row)
                return true
            }
        }
    }

    /// An icon in the bar or behind the arrow, exactly as the menu bar draws it.
    private func barIcon(_ entry: MenuBarEntry, in row: Row) -> some View {
        picture(entry.image, title: entry.title, size: entry.frame.size)
            .opacity(entry.isFixed ? 0.6 : 1)
            .help(entry.isFixed ? "\(entry.title) stays where macOS puts it" : entry.title)
            .draggable("bar:\(entry.id)")
            .contextMenu {
                if !entry.isFixed {
                    Button(row == .hidden ? "Show in the Menu Bar" : "Hide Behind the Arrow") { move(entry, hidden: row != .hidden) }
                    if !entry.isNexMain {
                        Button("Remove from the Menu Bar") { remove(entry) }
                    }
                }
            }
    }

    private func removedIcon(_ icon: RemovedMenuBarIcon) -> some View {
        picture(icon.image, title: icon.title, size: CGSize(width: max(32, icon.image?.size.width ?? 32), height: 24))
            .opacity(0.75)
            .help("\(icon.title): drag it up, or right-click, to bring it back")
            .draggable("removed:\(icon.id)")
            .contextMenu { Button("Add to the Menu Bar") { add(icon) } }
    }

    private func nexIcon(_ icon: NexMenuBarIcon) -> some View {
        Image(systemName: icon.symbol)
            .font(.nex(size: 14, weight: .medium))
            .frame(width: 36, height: 24)
            .opacity(0.75)
            .help("\(icon.title): drag it up, or right-click, to bring it back")
            .draggable("nex:\(icon.rawValue)")
            .contextMenu { Button("Add to the Menu Bar") { icon.set(true); refresh(after: 0.6) } }
            .accessibilityLabel(icon.title)
    }

    @ViewBuilder
    private func picture(_ image: NSImage?, title: String, size: CGSize) -> some View {
        Group {
            if let image {
                // Scaled into its slot: a capture can come back larger than the
                // item (a Retina capture read as points), and drawn as is it
                // spread over its neighbours and widened the whole page.
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: size.width, height: size.height).clipped()
            } else {
                Text(title).font(.nex(size: 11)).padding(.horizontal, 6).frame(height: size.height)
            }
        }
        .accessibilityLabel(title)
    }

    private func drop(_ payload: String, on row: Row) {
        let parts = payload.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        switch (parts[0], row) {
        case ("bar", _):
            guard let id = UInt32(parts[1]),
                  let entry = (layout.shown + layout.hidden).first(where: { $0.id == id }) else { return }
            let hidden = layout.hidden.contains(entry)
            switch row {
            case .removed: remove(entry)
            case .hidden where !hidden: move(entry, hidden: true)
            case .shown where hidden: move(entry, hidden: false)
            default: break
            }
        case ("removed", .shown), ("removed", .hidden):
            if let icon = removed.first(where: { $0.id == parts[1] }) { add(icon) }
        case ("nex", .shown), ("nex", .hidden):
            NexMenuBarIcon(rawValue: parts[1])?.set(true)
            refresh(after: 0.6)
        default:
            break
        }
    }

    private func move(_ entry: MenuBarEntry, hidden: Bool) {
        guard !busy else { return }
        busy = true
        problem = nil
        MenuBarHider.shared.move(entry, hidden: hidden) {
            busy = false
            refresh()
        }
    }

    private func remove(_ entry: MenuBarEntry) {
        guard !busy else { return }
        if entry.isNexMain {
            problem = "Nex's own icon can hide behind the arrow, but stays: it is the way into Nex."
            return
        }
        busy = true
        problem = nil
        MenuBarHider.shared.remove(entry) { gone in
            busy = false
            if !gone {
                problem = "\(entry.title) keeps its icon. Switch it off in the app, or under System Settings › Menu Bar."
            }
            refresh()
        }
    }

    private func add(_ icon: RemovedMenuBarIcon) {
        problem = nil
        MenuBarHider.shared.restore(icon)
        removed = RemovedMenuBarIcon.load()
        refresh(after: 3)
    }

    private func refresh(after delay: TimeInterval = 0) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
            let read = MenuBarItems.read()
            DispatchQueue.main.async {
                if read.hidden.isEmpty { MenuBarHider.shared.tidy() }
                layout = read
                removed = RemovedMenuBarIcon.load()
                nexOff = NexMenuBarIcon.allCases.filter { $0.isAvailable && !$0.isOn }
            }
        }
    }

    /// System Settings › Menu Bar: the system's own icons, and which apps
    /// may show one at all.
    static func openMenuBarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Panel

/// The panel's tabs as chips: in order, drag to move, click to remove; the
/// dashed ones are added with a click.
struct PanelTabsEditor: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var revision = 0

    var body: some View {
        let available = PanelLayout.order.filter(\.isAvailable)
        NexChipEditor(shown: Binding {
            _ = revision
            return available.filter(PanelLayout.isShown)
        } set: { shown in
            let rest = available.filter { !shown.contains($0) }
            PanelLayout.setOrder(shown + rest + PanelLayout.order.filter { !$0.isAvailable })
            for id in available { PanelLayout.setShown(shown.contains(id), for: id) }
            revision += 1
        }, all: available, minimum: 1, title: { $0.title(l10n.s) }, symbol: \.symbolName) { _ in EmptyView() }
            .padding(.horizontal, 14)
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
         DefaultsKey.notchIdleRight, DefaultsKey.notchClosedClick, DefaultsKey.edgeRailEnabled,
         DefaultsKey.nexpadMenuBarButton, DefaultsKey.claudeMenuBarEnabled, DefaultsKey.displayMenuBar,
         DefaultsKey.windowLayoutMenuBarItem, DefaultsKey.batteryCareMenuBar]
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

    /// Nex's own menu bar icons; the notch and the rail carry the rest.
    private var menuBarIcons: [NexMenuBarIcon] {
        switch self {
        case .minimal: []
        case .developer: [.claude]
        case .creator: [.displays]
        }
    }

    private var panelRings: [RingGauge] {
        switch self {
        case .minimal: [.battery, .cpu]
        case .developer: [.claude, .cpu, .memory, .network]
        case .creator: [.battery, .disk, .media]
        }
    }

    private var notchRings: [RingGauge] {
        switch self {
        case .minimal: [.battery, .cpu, .memory]
        case .developer: [.claude, .codex, .cpu, .memory]
        case .creator: [.battery, .disk, .focus]
        }
    }

    /// The wheel's first profile takes this set of actions.
    private var wheel: RadialMenuProfilePreset {
        switch self {
        case .minimal: .general
        case .developer: .tools
        case .creator: .media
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
        defaults.set(RingGauge.serialize(panelRings), forKey: DefaultsKey.panelRingItems)
        defaults.set(RingGauge.serialize(notchRings), forKey: DefaultsKey.notchRingItems)
        // A rail with nothing on it is no help: minimal keeps the screen's edge clear.
        defaults.set(self != .minimal && AppFeature.edgeRail.isAvailable, forKey: DefaultsKey.edgeRailEnabled)
        for icon in NexMenuBarIcon.allCases where icon.isAvailable {
            icon.set(menuBarIcons.contains(icon))
        }
        if AppFeature.radialMenu.isAvailable {
            var profiles = RadialMenuSupport.decodeProfiles(defaults.data(forKey: DefaultsKey.radialMenuProfiles))
            let made = wheel.createProfile()
            if profiles.isEmpty { profiles = [made] } else { profiles[0].items = made.items }
            defaults.set(RadialMenuSupport.encodeProfiles(profiles), forKey: DefaultsKey.radialMenuProfiles)
            RadialMenuService.shared.syncWithPreferences()
        }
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
