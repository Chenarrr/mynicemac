import AppKit

/// Nex's own actions, offered anywhere an action is picked: a ring's click,
/// a wheel slice, the closed notch. Stored as `rawValue` inside a
/// `RadialMenuItem` of kind `.nex`, so raw values never change.
enum NexCommand: Hashable, Identifiable {
    case keepAwake, focus, playPause, openNotch, nextWallpaper, toggleNexwall, toggleEdgeRail, settings
    case panel(PanelSectionID)
    case notch(NotchModule)

    static var allCases: [NexCommand] {
        [.keepAwake, .focus, .playPause, .openNotch, .nextWallpaper, .toggleNexwall, .toggleEdgeRail, .settings]
            + PanelSectionID.allCases.map(NexCommand.panel)
            + NotchModule.allCases.map(NexCommand.notch)
    }

    var id: String { rawValue }

    init?(rawValue: String) {
        if rawValue.hasPrefix("panel.") {
            guard let section = PanelSectionID(rawValue: String(rawValue.dropFirst(6))) else { return nil }
            self = .panel(section)
            return
        }
        if rawValue.hasPrefix("notch.") {
            guard let module = NotchModule(rawValue: String(rawValue.dropFirst(6))) else { return nil }
            self = .notch(module)
            return
        }
        switch rawValue {
        case "keepAwake": self = .keepAwake
        case "focus": self = .focus
        case "playPause": self = .playPause
        case "openNotch": self = .openNotch
        case "nextWallpaper": self = .nextWallpaper
        case "toggleNexwall": self = .toggleNexwall
        case "toggleEdgeRail": self = .toggleEdgeRail
        case "settings": self = .settings
        default: return nil
        }
    }

    var rawValue: String {
        switch self {
        case .keepAwake: "keepAwake"
        case .focus: "focus"
        case .playPause: "playPause"
        case .openNotch: "openNotch"
        case .nextWallpaper: "nextWallpaper"
        case .toggleNexwall: "toggleNexwall"
        case .toggleEdgeRail: "toggleEdgeRail"
        case .settings: "settings"
        case .panel(let section): "panel." + section.rawValue
        case .notch(let module): "notch." + module.rawValue
        }
    }

    var title: String {
        switch self {
        case .keepAwake: "Keep Awake on or off"
        case .focus: "Start or stop focus"
        case .playPause: "Play or pause"
        case .openNotch: "Open the notch"
        case .nextWallpaper: "Next wallpaper"
        case .toggleNexwall: "Wallpaper on or off"
        case .toggleEdgeRail: "Edge Rail on or off"
        case .settings: "Nex Settings"
        case .panel(let section): "Menu bar · " + section.title(L10n.shared.s)
        case .notch(let module): "Notch · " + module.title
        }
    }

    var symbolName: String {
        switch self {
        case .keepAwake: "cup.and.heat.waves"
        case .focus: "timer"
        case .playPause: "playpause.fill"
        case .openNotch: "rectangle.topthird.inset.filled"
        case .nextWallpaper: "forward.frame"
        case .toggleNexwall: "play.rectangle.on.rectangle"
        case .toggleEdgeRail: "sidebar.right"
        case .settings: "gearshape"
        case .panel(let section): section.symbolName
        case .notch(let module): module.symbol
        }
    }

    @MainActor
    func run() {
        let delegate = NSApp.delegate as? AppDelegate
        switch self {
        case .keepAwake: KeepAwakeManager.shared.toggle()
        case .focus:
            let notch = NotchService.shared
            if let ends = notch.focus.endsAt, ends > Date() { notch.stopFocus() } else { notch.startFocus() }
        case .playPause: NotchService.shared.media(.playPause)
        // Opened from elsewhere: it stays until let go, wherever the pointer is.
        case .openNotch: NotchService.shared.expand(pinned: true)
        case .nextWallpaper: NexwallService.shared.model?.rotateNow()
        case .toggleNexwall:
            guard let model = NexwallService.shared.model else { return NSSound.beep() }
            model.setEnabled(!model.isEnabled)
        case .toggleEdgeRail:
            let defaults = UserDefaults.standard
            defaults.set(!defaults.bool(forKey: DefaultsKey.edgeRailEnabled), forKey: DefaultsKey.edgeRailEnabled)
            EdgeRailService.shared.syncWithPreferences()
        case .settings: delegate?.openSettingsWindow()
        case .panel(let section): delegate?.showPanel(section: section)
        case .notch(let module):
            NotchService.shared.select(module)
            NotchService.shared.expand(pinned: true)
        }
    }
}

extension RadialMenuItem {
    var nexCommand: NexCommand? {
        kind == .nex ? NexCommand(rawValue: payload) : nil
    }

    /// An item that runs one of Nex's own actions, wearing its symbol.
    init(command: NexCommand) {
        self.init(kind: .nex, symbolName: command.symbolName, payload: command.rawValue)
    }
}
