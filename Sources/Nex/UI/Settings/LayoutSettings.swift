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
    @AppStorage(DefaultsKey.menuBarHiderEnabled) private var arrow = false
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
                    NexToggleRow(title: "Hiding arrow", icon: "chevron.compact.left", isOn: $arrow)
                    MenuBarLayoutEditor(arrow: arrow)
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

/// The menu bar of this Mac, read live. With the arrow, a click hides or
/// shows an icon and its − takes it out; without, a click takes it out. An
/// icon under Off comes back with a click.
struct MenuBarLayoutEditor: View {
    let arrow: Bool
    @State private var layout = MenuBarItems.Layout()
    @State private var off: [OffIcon] = []
    /// Apps with a switch under System Settings › Menu Bar: those can go.
    @State private var tracked: Set<String> = []
    /// Clicks waiting their turn: each move is a real ⌘-drag in the bar, one at a time.
    @State private var queue: [(entry: MenuBarEntry, hidden: Bool)] = []
    @State private var busy = false
    @Namespace private var icons
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("Shown", busy: busy) {
                ForEach(layout.shown) { entry in
                    if arrow {
                        MenuBarIconButton(entry: entry, help: "Hide", remove: removal(for: entry)) { toggle(entry, hide: true) }
                            .matchedGeometryEffect(id: entry.id, in: icons)
                    } else {
                        let remove = removal(for: entry)
                        MenuBarIconButton(entry: entry, help: remove == nil ? nil : "Remove", remove: nil) { remove?() }
                            .matchedGeometryEffect(id: entry.id, in: icons)
                    }
                }
            }
            if arrow {
                row("Hidden") {
                    ForEach(layout.hidden) { entry in
                        MenuBarIconButton(entry: entry, help: "Show", remove: removal(for: entry)) { toggle(entry, hide: false) }
                            .matchedGeometryEffect(id: entry.id, in: icons)
                    }
                }
            }
            row("Off") {
                ForEach(off) { icon in OffIconButton(icon: icon) { add(icon) } }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .onAppear { refresh() }
        .onChange(of: arrow) { _, _ in
            MenuBarHider.shared.syncWithPreferences()
            refresh(after: 0.5)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refresh(after: 1.5)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refresh(after: 0.5)
        }
    }

    private func row<Content: View>(_ title: String, busy: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(.nex(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                if busy { ProgressView().controlSize(.mini) }
            }
            // A full menu bar is wider than the page: it scrolls sideways
            // inside its strip instead of stretching the page past the window.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) { content() }.padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .fill(Color.gray.opacity(colorScheme == .dark ? 0.32 : 0.4)))
        }
    }

    // MARK: Hide and show

    /// Moves the icon on the page at once, then in the menu bar behind it.
    private func toggle(_ entry: MenuBarEntry, hide: Bool) {
        guard !entry.isFixed else { return }
        withAnimation(.snappy(duration: 0.22)) {
            drop(entry)
            // Hidden icons sit just left of the line; shown ones just right of the arrow.
            if hide { layout.hidden.append(entry) } else { layout.shown.insert(entry, at: 0) }
        }
        queue.append((entry, hide))
        if !busy { next() }
    }

    private func next() {
        guard !queue.isEmpty else {
            busy = false
            return refresh()
        }
        let job = queue.removeFirst()
        busy = true
        MenuBarHider.shared.move(job.entry, hidden: job.hidden) { next() }
    }

    // MARK: Off and on

    /// How an icon leaves the bar, when it can: Nex's own by their setting,
    /// Control Center's by its own, any other app's by its switch under
    /// System Settings › Menu Bar, which takes all that app's icons.
    private func removal(for entry: MenuBarEntry) -> (() -> Void)? {
        guard !entry.isFixed, !entry.isNexMain else { return nil }
        let leave: (() -> Void, TimeInterval)?
        if let own = NexMenuBarIcon(rawValue: entry.name) {
            leave = ({ own.set(false) }, 0.3)
        } else if entry.name.hasPrefix("nex.") {
            leave = nil
        } else if let module = SystemMenuBarModule(rawValue: entry.name) {
            leave = ({ module.set(false) }, 1.5)
        } else if let app = entry.bundleID, app != "com.apple.controlcenter", tracked.contains(app) {
            leave = ({ MenuBarAllowList.set(app, allowed: false) }, 1.5)
        } else {
            leave = nil
        }
        guard let (action, settle) = leave else { return nil }
        return {
            withAnimation(.snappy(duration: 0.22)) { drop(entry) }
            action()
            refresh(after: settle)
        }
    }

    private func add(_ icon: OffIcon) {
        withAnimation(.snappy(duration: 0.22)) { off.removeAll { $0.id == icon.id } }
        icon.add()
        refresh(after: icon.settle)
    }

    private func drop(_ entry: MenuBarEntry) {
        layout.shown.removeAll { $0.id == entry.id }
        layout.hidden.removeAll { $0.id == entry.id }
    }

    /// What could be in the bar and is not: Nex's icons switched off,
    /// Control Center's left out, and apps switched off in System Settings.
    private static func offIcons(in layout: MenuBarItems.Layout) -> [OffIcon] {
        let names = Set((layout.shown + layout.hidden).map(\.name))
        let symbol = { (name: String) in NSImage(systemSymbolName: name, accessibilityDescription: nil) }
        let nex = NexMenuBarIcon.allCases.filter { $0.isAvailable && !$0.isOn }.map { icon in
            OffIcon(id: icon.rawValue, title: icon.title, image: symbol(icon.symbol), template: true, settle: 0.3) { icon.set(true) }
        }
        // Without the icons' names (no Screen Recording) every module would look missing.
        let system = !names.contains("Clock") ? [] : SystemMenuBarModule.allCases.filter { !names.contains($0.rawValue) }.map { module in
            OffIcon(id: module.rawValue, title: module.title, image: symbol(module.symbol), template: true, settle: 1.5) { module.set(true) }
        }
        let apps = MenuBarAllowList.blocked().compactMap { app -> OffIcon? in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return nil }
            return OffIcon(id: app, title: FileManager.default.displayName(atPath: url.path),
                           image: NSWorkspace.shared.icon(forFile: url.path), template: false, settle: 1.5) {
                MenuBarAllowList.set(app, allowed: true)
            }
        }
        return nex + system + apps
    }

    private func refresh(after delay: TimeInterval = 0) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
            let read = MenuBarItems.read()
            let tracked = MenuBarAllowList.tracked()
            DispatchQueue.main.async {
                // Mid-move the bar is half way; the page already shows the end.
                guard !busy else { return }
                withAnimation(.snappy(duration: 0.22)) {
                    layout = read
                    off = Self.offIcons(in: read)
                }
                self.tracked = tracked
            }
        }
    }
}

/// An icon that could be in the bar and is not.
private struct OffIcon: Identifiable {
    let id: String
    let title: String
    let image: NSImage?
    /// A symbol, tinted like the bar; else an app icon in colour.
    let template: Bool
    /// How long the bar takes to show it: Control Center restarts for its own and apps'.
    let settle: TimeInterval
    let add: () -> Void
}

/// A small round badge in an icon's corner, shown on hover.
private struct CornerBadge: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.black.opacity(0.75))
        }
        .buttonStyle(.plain)
        .help(help)
        .offset(x: 4, y: -2)
    }
}

/// One icon, exactly as the menu bar draws it. A click hides or shows it;
/// its − takes it out of the bar.
private struct MenuBarIconButton: View {
    let entry: MenuBarEntry
    /// What a click does; nil when it does nothing.
    let help: String?
    let remove: (() -> Void)?
    let action: () -> Void
    @State private var hovering = false

    private var inert: Bool { entry.isFixed || help == nil }
    /// Behind the arrow every icon is off screen on purpose.
    private var hiddenRow: Bool { help == "Show" }

    var body: some View {
        Button(action: action) {
            picture
                .padding(.horizontal, 4)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(hovering && !inert ? 0.14 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(inert)
        .opacity(inert ? 0.5 : 1)
        // No room in the bar: macOS dropped it under the notch.
        .opacity(entry.isOnScreen || hiddenRow ? 1 : 0.35)
        .overlay(alignment: .topTrailing) {
            if hovering, let remove { CornerBadge(symbol: "minus.circle.fill", help: "Remove", action: remove) }
        }
        .onHover { hovering = $0 }
        .help((entry.isOnScreen || hiddenRow ? "" : "No room · ") + (inert ? entry.title : "\(entry.title) · \(help ?? "")"))
        .accessibilityLabel(entry.title)
    }

    @ViewBuilder
    private var picture: some View {
        if let image = entry.image {
            // Scaled into its slot: a capture can come back larger than the
            // item (a Retina capture read as points), and drawn as is it
            // spread over its neighbours and widened the whole page.
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: entry.frame.width, height: entry.frame.height).clipped()
        } else {
            Text(entry.title).font(.nex(size: 11)).padding(.horizontal, 6)
        }
    }
}

/// An icon under Off: a click puts it in the bar.
private struct OffIconButton: View {
    let icon: OffIcon
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if let image = icon.image {
                    if icon.template {
                        Image(nsImage: image).renderingMode(.template).font(.system(size: 14, weight: .medium))
                    } else {
                        Image(nsImage: image).resizable().interpolation(.high).frame(width: 20, height: 20)
                    }
                } else {
                    Text(icon.title).font(.nex(size: 11))
                }
            }
            .foregroundStyle(.secondary)
            .frame(width: 34, height: 32)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.14 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if hovering { CornerBadge(symbol: "plus.circle.fill", help: "Add", action: action) }
        }
        .onHover { hovering = $0 }
        .help("\(icon.title) · Add")
        .accessibilityLabel(icon.title)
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
        NexSettingsRow("When idle, left", icon: "rectangle.lefthalf.inset.filled") {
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
