import AppKit

/// One page of the open notch. The raw value is persisted in the module
/// order, so cases can be added but never renamed.
enum NotchModule: String, CaseIterable, Identifiable {
    case home, media, calendar, shelf, clipboard, system, timer, claude
    case todos, weather, notes, apps, developer, translate
    case screenTime, bluetooth
    case agents
    case displays, windows
    case ask

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .media: "Media"
        case .calendar: "Calendar"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .system: "System"
        case .timer: "Focus"
        case .claude: "Claude"
        case .todos: "To-dos"
        case .weather: "Weather"
        case .notes: "Notes"
        case .apps: "Apps"
        case .developer: "Developer"
        case .translate: "Translate"
        case .screenTime: "Screen Time"
        case .bluetooth: "Bluetooth"
        case .agents: "Claude Code"
        case .displays: "Displays"
        case .windows: "Windows"
        case .ask: "Ask Claude"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .media: "music.note"
        case .calendar: "calendar"
        case .shelf: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .system: "cpu.fill"
        case .timer: "timer"
        case .claude: "gauge.with.needle.fill"
        case .todos: "checklist"
        case .weather: "cloud.sun.fill"
        case .notes: "note.text"
        case .apps: "square.grid.2x2.fill"
        case .developer: "hammer.fill"
        case .translate: "character.bubble.fill"
        case .screenTime: "hourglass"
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .agents: "terminal"
        case .displays: "sun.max.fill"
        case .windows: "rectangle.split.2x1.fill"
        case .ask: "sparkles"
        }
    }

    /// The size a page opens at for what it holds: small for one control,
    /// wide for a row of things, tall for a list. Shelf, Clipboard, Home and
    /// Claude Code then grow or shrink with their contents, and the size
    /// set in Settings is the most any page reaches.
    var naturalSize: CGSize {
        switch self {
        case .home: CGSize(width: 680, height: 200)
        case .media: CGSize(width: 500, height: 186)
        case .calendar: CGSize(width: 680, height: 196)
        case .shelf: CGSize(width: 520, height: 186)
        case .clipboard: CGSize(width: 660, height: 236)
        case .system: CGSize(width: 600, height: 186)
        case .timer: CGSize(width: 560, height: 196)
        case .claude: CGSize(width: 540, height: 176)
        case .todos: CGSize(width: 600, height: 230)
        case .weather: CGSize(width: 480, height: 176)
        case .notes: CGSize(width: 560, height: 236)
        case .apps: CGSize(width: 680, height: 176)
        case .developer: CGSize(width: 700, height: 236)
        case .translate: CGSize(width: 640, height: 220)
        case .screenTime: CGSize(width: 560, height: 196)
        case .bluetooth: CGSize(width: 540, height: 176)
        case .agents: CGSize(width: 700, height: 236)
        case .displays: CGSize(width: 560, height: 186)
        case .windows: CGSize(width: 620, height: 196)
        case .ask: CGSize(width: 640, height: 248)
        }
    }

    /// The pet rides in the header of the pages it has something to do on:
    /// music to dance to, a session to watch, files to carry.
    /// The pet sits small in the header of every page, except Claude Code's,
    /// where it is the page's big pet instead.
    var showsPet: Bool { self != .agents }

    /// Modules that only make sense while the feature behind them is
    /// installed in the hub.
    var isAvailable: Bool {
        switch self {
        case .shelf: AppFeature.shelf.isAvailable
        case .clipboard: AppFeature.clipboardHistory.isAvailable
        case .claude: AppFeature.claudeUsage.isAvailable
        case .agents: UserDefaults.standard.bool(forKey: DefaultsKey.agentBridgeEnabled)
        case .displays: AppFeature.brightness.isAvailable
        case .windows: AppFeature.windowLayout.isAvailable
        default: true
        }
    }
}

enum NotchModuleOrder {
    static let standard = NotchModule.allCases

    /// The saved order, with unknown names dropped and modules added after
    /// the save appended, so an update never hides a new page.
    static func decode(_ raw: String?) -> [NotchModule] {
        let saved = (raw ?? "").split(separator: ",").compactMap { NotchModule(rawValue: String($0)) }
        var seen = Set<NotchModule>()
        let ordered = saved.filter { seen.insert($0).inserted }
        return ordered + standard.filter { !seen.contains($0) }
    }

    static func encode(_ modules: [NotchModule]) -> String {
        modules.map(\.rawValue).joined(separator: ",")
    }

    static func hidden(_ raw: String?) -> Set<NotchModule> {
        Set((raw ?? "").split(separator: ",").compactMap { NotchModule(rawValue: String($0)) })
    }
}

enum NotchBackground: String, CaseIterable, Identifiable {
    /// Whatever the app wears: glass while Liquid Glass is on.
    case auto
    case glass, solid
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glass: "Liquid Glass"
        case .solid: "Solid"
        case .auto: "Like the app"
        }
    }
}

/// What the closed notch shows on each side of the camera for an activity,
/// and what a click on it does. Raw values are stored.
enum NotchFocusLeft: String, CaseIterable, Identifiable {
    case ring, icon, none
    var id: String { rawValue }
    var title: String { self == .ring ? "Ring" : self == .icon ? "Icon" : "Nothing" }
}

enum NotchFocusRight: String, CaseIterable, Identifiable {
    case time, none
    var id: String { rawValue }
    var title: String { self == .time ? "Time left" : "Nothing" }
}

enum NotchMusicLeft: String, CaseIterable, Identifiable {
    case artwork, icon, none
    var id: String { rawValue }
    var title: String { self == .artwork ? "Artwork" : self == .icon ? "Icon" : "Nothing" }
}

enum NotchMusicRight: String, CaseIterable, Identifiable {
    case waveform, title, none
    var id: String { rawValue }
    var title: String { self == .waveform ? "Waveform" : self == .title ? "Song" : "Nothing" }
}

enum NotchActivityKind: String, CaseIterable, Identifiable {
    case hud, focus, music, recording, keepAwake, agents
    var id: String { rawValue }

    /// The ones the person puts in order; a level change always comes first.
    static let orderable: [NotchActivityKind] = [.agents, .focus, .music, .recording, .keepAwake]

    var title: String {
        switch self {
        case .hud: "Volume and brightness"
        case .focus: "Focus timer"
        case .music: "Music"
        case .recording: "Screen recording"
        case .keepAwake: "Keep Awake"
        case .agents: "Claude Code"
        }
    }

    var symbol: String {
        switch self {
        case .hud: "speaker.wave.2"
        case .focus: "timer"
        case .music: "music.note"
        case .recording: "record.circle"
        case .keepAwake: "moon.zzz.fill"
        case .agents: "terminal"
        }
    }

    /// Which activities the closed notch shows, first wins. Before the list
    /// existed there were two switches and a "which wins" choice; a Mac that
    /// still has those gets the same behaviour, plus the recording.
    static func order(_ defaults: UserDefaults = .standard) -> [NotchActivityKind] {
        if let raw = defaults.string(forKey: DefaultsKey.notchActivityOrder) {
            var seen = Set<NotchActivityKind>()
            return raw.split(separator: ",").compactMap { NotchActivityKind(rawValue: String($0)) }
                .filter { orderable.contains($0) && seen.insert($0).inserted }
        }
        var list: [NotchActivityKind] = defaults.string(forKey: DefaultsKey.notchActivityFirst) == "music"
            ? [.music, .focus] : [.focus, .music]
        if defaults.object(forKey: DefaultsKey.notchFocusActivity) as? Bool == false { list.removeAll { $0 == .focus } }
        if defaults.object(forKey: DefaultsKey.notchMusicActivity) as? Bool == false { list.removeAll { $0 == .music } }
        return [.agents] + list + [.recording]
    }

    static func setOrder(_ list: [NotchActivityKind], _ defaults: UserDefaults = .standard) {
        defaults.set(list.map(\.rawValue).joined(separator: ","), forKey: DefaultsKey.notchActivityOrder)
    }
}

enum NotchClosedClick: String, CaseIterable, Identifiable {
    case open, playPause, focus
    var id: String { rawValue }
    var title: String {
        switch self {
        case .open: "Open the notch"
        case .playPause: "Play or pause"
        case .focus: "Start or stop focus"
        }
    }
}

/// Which display carries the notch.
enum NotchScreenChoice: String, CaseIterable, Identifiable {
    case builtIn, main, cursor
    var id: String { rawValue }
    var title: String {
        switch self {
        case .builtIn: "Built-in display"
        case .main: "Main display"
        case .cursor: "Display with the pointer"
        }
    }
}

/// The notch's look: hugging the top edge like the camera housing, or an
/// island floating just under it, the way a phone's does. Automatic follows
/// the hardware: a camera in a small cutout gets an island, a camera housing
/// a notch, and a screen without either the notch.
enum NotchStyle: String, CaseIterable, Identifiable {
    case automatic, notch, island
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .notch: "Notch"
        case .island: "Island"
        }
    }

    static var stored: NotchStyle {
        NotchStyle(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.notchStyle) ?? "") ?? .automatic
    }
}

/// Where the hardware notch is, or where a notch would be on a screen
/// without one, in global screen coordinates.
struct NotchGeometry: Equatable {
    let screenFrame: CGRect
    /// The camera housing (or the stand-in for it); for an island, the
    /// island itself, below the screen's top edge.
    let notchRect: CGRect
    let hasHardwareNotch: Bool
    /// How far an island floats below the top edge; zero for a notch.
    var islandInset: CGFloat = 0
    /// The system draws an island of its own here (macOS 27 on a Mac whose
    /// camera sits in a cutout): at rest this one steps aside for it.
    var systemIsland = false

    var isIsland: Bool { islandInset > 0 }

    /// Where hovering opens it: the closed notch with its wings, a little
    /// slack below, and up to the screen's edge, so a flick to the top lands.
    func hoverRect(wing: CGFloat, below: CGFloat = 4) -> CGRect {
        let rect = notchRect.insetBy(dx: -wing - 6, dy: 0)
        return CGRect(x: rect.minX, y: rect.minY - below, width: rect.width,
                      height: screenFrame.maxY - rect.minY + below)
    }

    /// The menu bar height a notchless screen gets when the menu bar is
    /// hidden and the visible frame cannot tell.
    static let fallbackBarHeight: CGFloat = 24
    /// A stand-in notch on a screen without one: about the width of the
    /// real one on a 14-inch MacBook Pro.
    static let notchlessWidth: CGFloat = 190
    /// Narrower than any camera housing a Mac has had (about 185 points and
    /// up), wider than a camera in a cutout of its own.
    static let cutoutWidth: CGFloat = 120
    /// An island at rest, about a phone's.
    static let islandWidth: CGFloat = 126

    static func resolve(screenFrame: CGRect, visibleFrame: CGRect, safeAreaTop: CGFloat,
                        leftArea: CGRect?, rightArea: CGRect?, style: NotchStyle = .automatic,
                        systemDrawsIslands: Bool = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27)
        -> NotchGeometry {
        var housing: CGFloat?
        if safeAreaTop > 0, let leftArea, let rightArea, rightArea.minX > leftArea.maxX {
            housing = rightArea.minX - leftArea.maxX
        }
        let gap = screenFrame.maxY - visibleFrame.maxY
        let island = switch style {
        case .notch: false
        case .island: true
        // A top inset with no housing, or one too narrow for a notch: the
        // camera sits in a cutout, and the system's own island is there.
        case .automatic: safeAreaTop > 0 && (housing ?? 0) < cutoutWidth
        }
        if island {
            let cutout = safeAreaTop > 0 && (housing ?? 0) < cutoutWidth
            let bar = safeAreaTop > 0 ? safeAreaTop : (16...64).contains(gap) ? gap : fallbackBarHeight
            let inset = max(3, (bar * 0.13).rounded())
            let height = bar - inset * 2
            let width = max(islandWidth, (housing ?? 0) + height * 2)
            let rect = CGRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - inset - height,
                              width: width, height: height)
            return NotchGeometry(screenFrame: screenFrame, notchRect: rect, hasHardwareNotch: safeAreaTop > 0,
                                 islandInset: inset, systemIsland: cutout && systemDrawsIslands)
        }
        if let width = housing {
            let rect = CGRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - safeAreaTop,
                              width: width, height: safeAreaTop)
            return NotchGeometry(screenFrame: screenFrame, notchRect: rect, hasHardwareNotch: true)
        }
        let height = (16...64).contains(gap) ? gap : fallbackBarHeight
        let rect = CGRect(x: screenFrame.midX - notchlessWidth / 2, y: screenFrame.maxY - height,
                          width: notchlessWidth, height: height)
        return NotchGeometry(screenFrame: screenFrame, notchRect: rect, hasHardwareNotch: false)
    }

    static func resolve(for screen: NSScreen) -> NotchGeometry {
        resolve(screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
                safeAreaTop: screen.safeAreaInsets.top,
                leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea,
                style: .stored)
    }

    static func screen(for choice: NotchScreenChoice) -> NSScreen? {
        let screens = NSScreen.screens
        switch choice {
        case .builtIn:
            return screens.first { $0.safeAreaInsets.top > 0 }
                ?? screens.first { screen in
                    let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
                    return id.map { CGDisplayIsBuiltin($0) != 0 } ?? false
                }
                // Lid closed, external displays only: the one with the menu
                // bar, which stays put, not the one with the key window.
                ?? screens.first
        case .main:
            return screens.first
        case .cursor:
            let point = NSEvent.mouseLocation
            return screens.first { $0.frame.contains(point) } ?? screens.first
        }
    }
}

/// The open notch's size, and how much the closed one grows for a live
/// activity on either side of the camera.
enum NotchMetrics {
    /// The open notch's size, as chosen in Settings.
    static var expandedSize: CGSize {
        let defaults = UserDefaults.standard
        let width = defaults.double(forKey: DefaultsKey.notchWidth)
        let height = defaults.double(forKey: DefaultsKey.notchHeight)
        return CGSize(width: width >= 520 ? min(width, 900) : 640, height: height >= 160 ? min(height, 300) : 196)
    }
    static let activityWing: CGFloat = 34
    static let hudWing: CGFloat = 64
    /// What a volume or brightness level adds below the camera: one row of
    /// the device's picture, the bar and the number.
    static let levelDrop: CGFloat = 40
    /// A song's title beside the camera.
    static let noteWing: CGFloat = 104
    /// Room for a ring's symbol and value while nothing runs.
    static let idleWing: CGFloat = 58
    /// A countdown or a clock reading, such as 24:59 or 1:02:33.
    static let timeWing: CGFloat = 56
    static let closedCornerRadius: CGFloat = 8
    /// The tab bar that floats under the open notch, and the gap above it.
    static let tabBarHeight: CGFloat = 44
    static let tabBarGap: CGFloat = 8
    static var floatingTabs: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.notchFloatingTabs) }
    /// The panel the notch draws in: the open notch, plus the floating tab
    /// bar beneath it when the tabs float.
    /// Room above the notch for an island's gap under the screen's edge.
    static let islandRoom: CGFloat = 8
    static var panelSize: CGSize {
        let size = expandedSize
        return CGSize(width: size.width,
                      height: size.height + islandRoom + (floatingTabs ? tabBarHeight + tabBarGap : 0))
    }
    static var expandedCornerRadius: CGFloat {
        let value = UserDefaults.standard.double(forKey: DefaultsKey.notchCornerRadius)
        return value > 0 ? min(value, 48) : 26
    }
}

/// A focus timer's state, persisted so it survives a relaunch.
struct NotchFocusState: Equatable {
    var endsAt: Date?
    var minutes: Int
    var sessionsToday: Int
    var lastSessionDay: String
    var streak: Int

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// A finished session counts toward today; a gap of more than a day
    /// resets the streak.
    mutating func completeSession(at now: Date, calendar: Calendar = .current) {
        let today = Self.dayFormatter.string(from: now)
        if lastSessionDay != today {
            let yesterday = calendar.date(byAdding: .day, value: -1, to: now).map(Self.dayFormatter.string(from:))
            streak = lastSessionDay == yesterday ? streak + 1 : 1
            sessionsToday = 0
            lastSessionDay = today
        }
        sessionsToday += 1
        endsAt = nil
    }
}

/// Reads LRC lyrics: `[mm:ss.xx] text` per line.
enum NotchLyricsParser {
    struct Line: Equatable {
        let time: Double
        let text: String
    }

    /// `[mm:ss.xx] text` lines, in order; untimed lines are skipped.
    static func parse(_ lrc: String) -> [Line] {
        lrc.split(separator: "\n").compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
            let stamp = line[line.index(after: line.startIndex)..<close]
            let parts = stamp.split(separator: ":")
            guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
            let text = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
            return Line(time: minutes * 60 + seconds, text: text)
        }
        .sorted { $0.time < $1.time }
    }

    /// The line being sung at `position`, if any.
    static func current(_ lines: [Line], at position: Double) -> Line? {
        lines.last { $0.time <= position + 0.2 }
    }
}

/// How the notch opens.
enum NotchOpenTrigger: String, CaseIterable, Identifiable {
    case hover, click, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hover: "Hover"
        case .click: "Click"
        case .both: "Hover or click"
        }
    }
}

/// A card Home can show; the person picks which and in what order.
enum NotchHomeCard: String, CaseIterable, Identifiable {
    case media, week, weather, focus, day, todos, battery, rings, worldClock
    case water, moon, countdown
    var id: String { rawValue }
    var title: String {
        switch self {
        case .media: "Music"
        case .week: "Calendar week"
        case .weather: "Weather"
        case .focus: "Focus timer"
        case .day: "Day and quote"
        case .todos: "Next to-dos"
        case .battery: "Battery and system"
        case .rings: "Rings"
        case .worldClock: "World clock"
        case .water: "Water"
        case .moon: "Moon"
        case .countdown: "Countdown"
        }
    }

    var symbol: String {
        switch self {
        case .media: "music.note"
        case .week: "calendar"
        case .weather: "cloud.sun"
        case .focus: "timer"
        case .day: "quote.opening"
        case .todos: "checklist"
        case .battery: "battery.75percent"
        case .rings: "circle.circle"
        case .worldClock: "globe"
        case .water: "drop.fill"
        case .moon: "moon.stars"
        case .countdown: "hourglass"
        }
    }

    static let standard: [NotchHomeCard] = [.media, .week, .weather]

    static func decode(_ raw: String?) -> [NotchHomeCard] {
        guard let raw, !raw.isEmpty else { return standard }
        var seen = Set<NotchHomeCard>()
        let cards = raw.split(separator: ",").compactMap { NotchHomeCard(rawValue: String($0)) }.filter { seen.insert($0).inserted }
        return Array(cards.prefix(4))
    }

    static func encode(_ cards: [NotchHomeCard]) -> String { cards.map(\.rawValue).joined(separator: ",") }
}

/// Whether the notch shows volume and brightness changes. While it does, the
/// keys come to Nex and the system's own overlay never draws: one change,
/// one place it shows.
enum NotchLevels {
    static var shown: Bool {
        let defaults = UserDefaults.standard
        return AppFeature.notch.isAvailable && defaults.bool(forKey: DefaultsKey.notchEnabled)
            && defaults.bool(forKey: DefaultsKey.notchSystemHUD)
    }
}

/// A device's picture, from the words in its name: AirPods, Beats, a Magic
/// Keyboard, a game controller. Most specific names first, so "AirPods Pro"
/// never lands on plain "AirPods". Symbols a macOS release lacks fall back to
/// the next match, then to the device's class.
enum NotchDeviceSymbols {
    static let byName: [(words: [String], symbols: [String], battery: Bool)] = [
        (["macbook"], ["laptopcomputer"], false),
        (["imac"], ["desktopcomputer"], false),
        (["mac mini"], ["macmini.fill"], false),
        (["mac studio"], ["macstudio.fill"], false),
        (["mac pro"], ["macpro.gen3.fill"], false),
        (["studio display", "apple display", "display audio"], ["display"], false),
        (["iphone"], ["iphone"], false),
        (["ipad"], ["ipad"], false),
        (["apple watch"], ["applewatch"], false),
        (["vision pro"], ["visionpro"], false),
        (["apple tv"], ["appletv.fill", "tv"], false),
        (["magic keyboard"], ["keyboard.fill"], true),
        (["magic mouse"], ["magicmouse.fill", "computermouse.fill"], true),
        (["magic trackpad"], ["magictrackpad.fill", "rectangle.and.hand.point.up.left.fill"], true),
        (["apple pencil"], ["applepencil"], true),
        (["airtag"], ["airtag.fill"], true),
        (["airpods max"], ["airpods.max", "airpodsmax", "headphones"], true),
        (["airpods pro"], ["airpods.pro", "airpodspro"], true),
        (["airpods 4"], ["airpods.gen4", "airpods.gen3", "airpods"], true),
        (["airpods 3"], ["airpods.gen3", "airpods"], true),
        (["airpods"], ["airpods"], true),
        (["earpods"], ["earpods"], false),
        (["homepod mini"], ["homepod.mini.fill", "homepodmini.fill", "homepod.fill"], false),
        (["homepod"], ["homepod.fill"], false),
        (["beats fit pro"], ["beats.fitpro", "earbuds"], true),
        (["studio buds +", "studio buds plus"], ["beats.studiobuds.plus", "beats.studiobuds", "earbuds"], true),
        (["studio buds"], ["beats.studiobuds", "earbuds"], true),
        (["solo buds"], ["beats.solobuds", "earbuds"], true),
        (["powerbeats pro 2"], ["beats.powerbeats.pro.2", "beats.powerbeats.pro", "earbuds"], true),
        (["powerbeats pro"], ["beats.powerbeats.pro", "earbuds"], true),
        (["powerbeats"], ["beats.powerbeats", "earbuds"], true),
        (["beats pill"], ["beats.pill", "hifispeaker.fill"], true),
        (["beats flex", "beats x", "beatsx", "beats earphones"], ["beats.earphones", "earbuds"], true),
        (["beats solo", "beats studio", "beats headphones"], ["beats.headphones", "headphones"], true),
        (["pixel buds", "galaxy buds", "buds"], ["earbuds", "headphones"], true),
        (["linkbuds", "earbuds", "earphones", "freebuds", "in-ear"], ["earbuds", "headphones"], true),
        (["wh-", "qc ", "quietcomfort", "momentum", "headphones", "headset", "over-ear"],
         ["headphones.over.ear", "headphones"], true),
        (["dualsense", "dualshock", "xbox", "controller", "joy-con", "gamepad"], ["gamecontroller.fill"], true),
        (["mouse", "mx master", "mx anywhere"], ["computermouse.fill"], true),
        (["trackpad"], ["rectangle.and.hand.point.up.left.fill"], true),
        (["keyboard", "keychron", "nuphy"], ["keyboard.fill"], true),
        (["echo", "speaker", "soundbar", "jbl", "soundcore", "sonos", "bose"], ["hifispeaker.fill"], false),
        (["microphone", "shure", "mic"], ["mic.fill"], false),
        (["printer"], ["printer.fill"], false),
    ]

    /// The symbols to try for a name, best first; empty when nothing matches.
    static func candidates(forName name: String) -> [String] {
        let lowered = name.lowercased()
        return byName.first { entry in entry.words.contains { lowered.contains($0) } }?.symbols ?? []
    }

    /// Whether a device by this name has a battery worth showing, when known.
    static func hasBattery(name: String) -> Bool? {
        let lowered = name.lowercased()
        return byName.first { entry in entry.words.contains { lowered.contains($0) } }?.battery
    }

    /// The first of these this Mac draws, or the fallback.
    static func drawable(_ candidates: [String], fallback: String) -> String {
        candidates.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? fallback
    }

    /// The picture for a sound output by its name; nil for the Mac's own
    /// speakers, which keep the level's speaker.
    static func output(named name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        let lowered = name.lowercased()
        if lowered.contains("macbook") && lowered.contains("speakers") { return nil }
        if lowered.contains("speakers") && (lowered.contains("mac") || lowered.contains("built-in")) { return nil }
        let found = candidates(forName: name)
        return found.isEmpty ? nil : drawable(found, fallback: "hifispeaker.fill")
    }
}
