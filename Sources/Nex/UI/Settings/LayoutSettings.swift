import SwiftUI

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
    }

    @AppStorage("layoutSettingsSurface") private var surfaceRaw = Surface.panel.rawValue
    @AppStorage(DefaultsKey.edgeRailEnabled) private var railEnabled = false
    @AppStorage(DefaultsKey.edgeRailItems) private var railItems = RingGauge.railDefault

    var body: some View {
        NexSettingsPage(title: "Layout", subtitle: "What sits where, what each thing does, and how it looks") {
            NexSegmented(options: Surface.allCases.map { ($0.rawValue, $0.title) }, selection: $surfaceRaw)
                .frame(maxWidth: .infinity, alignment: .center)
            switch Surface(rawValue: surfaceRaw) ?? .panel {
            case .panel:
                NexSettingsGroup("Menu bar panel") {
                    NexSettingsNote("The panel's sections, top to bottom. Drag to move, the eye to hide.")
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
