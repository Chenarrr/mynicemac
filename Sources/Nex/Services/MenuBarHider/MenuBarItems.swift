import AppKit
import ApplicationServices

/// One icon in the menu bar, read live from the window server: whatever apps
/// this Mac runs, with the picture it shows right now.
struct MenuBarEntry: Identifiable, Equatable {
    let id: CGWindowID
    /// The item's own name, the one macOS files its place and visibility
    /// under in its app's settings ("WiFi", "Item-0", "nex.nexpad").
    let name: String
    /// In global display points, top-left origin, as mouse events use.
    let frame: CGRect
    /// False for an icon the bar has no room for: macOS drops the leftmost
    /// ones under the notch, or off the edge.
    var isOnScreen = true
    var image: NSImage?
    /// The app the icon belongs to, and what Accessibility calls the icon.
    var bundleID: String?
    var appName: String?
    var label: String?

    /// The clock and Control Center stay where macOS puts them.
    var isFixed: Bool { name == "Clock" || name.hasPrefix("BentoBox") }
    /// Nex's own icon is the way into Nex; it can hide, never go.
    /// The name carries a placement generation after a recovery ("NexMenuBarItem.1").
    var isNexMain: Bool { name.hasPrefix(StatusItemPlacementSupport.mainAutosaveName) }

    /// A readable name: the icon's own label, else its app's name.
    var title: String {
        if let label, !label.isEmpty { return label }
        if isNexMain { return "Nex" }
        return appName ?? name
    }

    static func == (lhs: MenuBarEntry, rhs: MenuBarEntry) -> Bool {
        lhs.id == rhs.id && lhs.frame == rhs.frame && lhs.name == rhs.name && lhs.title == rhs.title
            && lhs.isOnScreen == rhs.isOnScreen
    }
}

/// Nex's own icons, each switched on and off by its own setting.
enum NexMenuBarIcon: String, CaseIterable, Identifiable {
    case nexpad = "nex.nexpad", claude = "nex.claude-usage", displays = "nex.displays"
    case windowLayout = "nex.windowlayout", batteryCare = "nex.battery-care", worldClock = "nex.world-clock"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nexpad: "Nexpad"
        case .claude: "Claude usage"
        case .displays: "Displays"
        case .windowLayout: "Window layout"
        case .batteryCare: "Battery Care"
        case .worldClock: "World clock"
        }
    }

    var symbol: String {
        switch self {
        case .nexpad: "square.grid.3x3.fill"
        case .claude: "sparkle"
        case .displays: "display"
        case .windowLayout: "rectangle.split.2x1"
        case .batteryCare: "battery.75percent"
        case .worldClock: "globe"
        }
    }

    private var key: String {
        switch self {
        case .nexpad: DefaultsKey.nexpadMenuBarButton
        case .claude: DefaultsKey.claudeMenuBarEnabled
        case .displays: DefaultsKey.displayMenuBar
        case .windowLayout: DefaultsKey.windowLayoutMenuBarItem
        case .batteryCare: DefaultsKey.batteryCareMenuBar
        case .worldClock: DefaultsKey.worldClockMenuBar
        }
    }

    private var feature: AppFeature {
        switch self {
        case .nexpad: .nexpad
        case .claude: .claudeUsage
        case .displays: .brightness
        case .windowLayout: .windowLayout
        case .batteryCare: .batteryCare
        case .worldClock: .worldClock
        }
    }

    var isAvailable: Bool { feature.isAvailable }

    var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? (self == .claude || self == .displays || self == .windowLayout)
    }

    @MainActor
    func set(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: key)
        switch self {
        case .nexpad: NexpadService.shared.syncWithPreferences()
        case .claude: ClaudeUsageService.shared.syncWithPreferences()
        case .displays: DisplaysStatusItem.shared.sync()
        case .windowLayout: WindowLayoutService.shared.syncWithPreferences()
        case .batteryCare: BatteryCareStatusItem.shared.sync()
        case .worldClock: WorldClockStatusItem.shared.sync()
        }
    }
}

/// Control Center's own icons. Each is shown or not by a number in its
/// per-Mac settings: 18 puts it in the menu bar, 24 keeps it in Control
/// Center only. Control Center reads them as it starts.
enum SystemMenuBarModule: String, CaseIterable {
    case wifi = "WiFi", bluetooth = "Bluetooth", sound = "Sound", battery = "Battery", display = "Display"
    case nowPlaying = "NowPlaying", focus = "FocusModes", airDrop = "AirDrop", mirroring = "ScreenMirroring"
    case keyboardBrightness = "KeyboardBrightness", userSwitcher = "UserSwitcher", spotlight = "Spotlight"
    case weather = "Weather"

    var title: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .nowPlaying: "Now Playing"
        case .focus: "Focus"
        case .mirroring: "Screen Mirroring"
        case .keyboardBrightness: "Keyboard Brightness"
        case .userSwitcher: "Fast User Switching"
        default: rawValue
        }
    }

    var symbol: String {
        switch self {
        case .wifi: "wifi"
        case .bluetooth: "antenna.radiowaves.left.and.right"
        case .sound: "speaker.wave.2.fill"
        case .battery: "battery.75percent"
        case .display: "sun.max.fill"
        case .nowPlaying: "play.fill"
        case .focus: "moon.fill"
        case .airDrop: "dot.radiowaves.up.forward"
        case .mirroring: "rectangle.on.rectangle"
        case .keyboardBrightness: "light.max"
        case .userSwitcher: "person.crop.circle"
        case .spotlight: "magnifyingglass"
        case .weather: "cloud.sun.fill"
        }
    }

    func set(_ on: Bool) {
        let domain = "com.apple.controlcenter" as CFString
        CFPreferencesSetValue(rawValue as CFString, (on ? 18 : 24) as CFNumber, domain,
                              kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        MenuBarAllowList.restartControlCenter()
    }
}

/// System Settings › Menu Bar › Allow in the Menu Bar (macOS 26): one switch
/// per app, kept by Control Center as key and value pairs in one array.
enum MenuBarAllowList {
    private static let domain = (NSHomeDirectory()
        + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter") as CFString
    private static let key = "trackedApplications" as CFString

    private static func pairs() -> [Any]? {
        guard let data = CFPreferencesCopyAppValue(key, domain) as? Data else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any]
    }

    private static func bundleID(_ any: Any) -> String? {
        ((any as? [String: Any])?["bundle"] as? [String: Any])?["_0"] as? String
    }

    /// Each app with its switch, and the apps whose icons it covers.
    private static func entries(_ list: [Any]) -> [(index: Int, app: String?, items: [String], allowed: Bool)] {
        stride(from: 0, to: list.count - 1, by: 2).compactMap { index in
            guard let value = list[index + 1] as? [String: Any], let allowed = value["isAllowed"] as? Bool else { return nil }
            let items = (value["menuItemLocations"] as? [Any] ?? []).compactMap(bundleID)
            return (index, bundleID(list[index]), items, allowed)
        }
    }

    /// Every app with a switch, and every app its icons come from.
    static func tracked() -> Set<String> {
        Set(entries(pairs() ?? []).flatMap { [$0.app].compactMap { $0 } + $0.items })
    }

    /// The apps switched off.
    static func blocked() -> [String] {
        entries(pairs() ?? []).filter { !$0.allowed }.compactMap(\.app)
    }

    /// Switches an app's icons on or off, all of them, as System Settings does.
    static func set(_ bundle: String, allowed: Bool) {
        guard var list = pairs() else { return }
        let all = entries(list)
        // The app's own switch; else the switch of whoever its icons belong to (Docker's helper).
        var hits = all.filter { $0.app == bundle }
        if hits.isEmpty { hits = all.filter { $0.items.contains(bundle) } }
        guard !hits.isEmpty else { return }
        for hit in hits {
            guard var value = list[hit.index + 1] as? [String: Any] else { continue }
            value["isAllowed"] = allowed
            list[hit.index + 1] = value
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0) else { return }
        CFPreferencesSetAppValue(key, data as CFData, domain)
        CFPreferencesAppSynchronize(domain)
        restartControlCenter()
    }

    /// Control Center draws every icon and reads its settings only as it
    /// starts; macOS starts it again at once.
    static func restartControlCenter() {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first?.forceTerminate()
    }
}

/// The menu bar of the main display, split at the hiding line, and the one
/// way to move an icon that the system offers any app: a ⌘-drag, the same
/// as a person does by hand.
enum MenuBarItems {
    struct Layout {
        var shown: [MenuBarEntry] = []
        var hidden: [MenuBarEntry] = []
        var divider: CGRect?
        var arrow: CGRect?
    }

    /// The old Removed row took icons out with a ⌘-drag, which on macOS 26
    /// switches off every icon of that app under System Settings › Menu Bar.
    /// Its list goes; other apps' icons come back from System Settings.
    static func retireRemovedList() {
        UserDefaults.standard.removeObject(forKey: DefaultsKey.menuBarRemovedIcons)
    }

    /// Every icon in the main display's menu bar, off-screen ones included,
    /// with its app and its picture when the permissions allow.
    static func read(withImages: Bool = true) -> Layout {
        guard let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]
        else { return Layout() }
        // The main display's top edge is y = 0 in window-server points.
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        var layout = Layout()
        var entries: [MenuBarEntry] = []
        for window in windows where window[kCGWindowLayer as String] as? Int == statusLevel {
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let y = bounds["Y"], let width = bounds["Width"], let height = bounds["Height"],
                  height < 40, width > 0, abs(y) < 2,
                  let number = window[kCGWindowNumber as String] as? Int else { continue }
            let name = window[kCGWindowName as String] as? String ?? ""
            let frame = CGRect(x: x, y: y, width: width, height: height)
            switch name {
            case MenuBarHider.dividerName: layout.divider = frame
            case MenuBarHider.arrowName: layout.arrow = frame
            default:
                var entry = MenuBarEntry(id: CGWindowID(number), name: name, frame: frame)
                entry.isOnScreen = window[kCGWindowIsOnscreen as String] as? Bool ?? true
                entries.append(entry)
            }
        }
        entries.sort { $0.frame.minX < $1.frame.minX }
        let owners = extras()
        for index in entries.indices {
            let frame = entries[index].frame
            if let owner = owners.first(where: { frame.contains(CGPoint(x: $0.frame.midX, y: frame.midY)) }) {
                entries[index].bundleID = owner.bundleID
                entries[index].appName = owner.appName
                entries[index].label = owner.label
            }
            if withImages {
                entries[index].image = picture(of: entries[index])
            }
        }
        // Left of the line is out of sight; everything else is in the bar.
        let edge = layout.divider?.maxX ?? -.infinity
        layout.hidden = entries.filter { $0.frame.maxX <= edge + 1 }
        layout.shown = entries.filter { $0.frame.maxX > edge + 1 }
        return layout
    }

    /// An icon behind the line is off every screen and cannot be captured,
    /// so each picture is kept from the last time its icon was in sight.
    private static let pictureLock = NSLock()
    private static var pictures: [String: NSImage] = {
        let stored = UserDefaults.standard.dictionary(forKey: DefaultsKey.menuBarIconPictures) as? [String: Data] ?? [:]
        return stored.compactMapValues(NSImage.init(data:))
    }()

    private static func picture(of entry: MenuBarEntry) -> NSImage? {
        let key = "\(entry.bundleID ?? "") \(entry.name)"
        pictureLock.lock()
        defer { pictureLock.unlock() }
        guard entry.frame.maxX > 0, let captured = WindowPreviewProvider.captureViaWindowServer(entry.id) else {
            return pictures[key]
        }
        let image = NSImage(cgImage: captured, size: entry.frame.size)
        if pictures[key] == nil, let png = NSBitmapImageRep(cgImage: captured).representation(using: .png, properties: [:]) {
            var stored = UserDefaults.standard.dictionary(forKey: DefaultsKey.menuBarIconPictures) as? [String: Data] ?? [:]
            stored[key] = png
            UserDefaults.standard.set(stored, forKey: DefaultsKey.menuBarIconPictures)
        }
        pictures[key] = image
        return image
    }

    /// Who owns each icon: every running app's menu bar extras, through
    /// Accessibility. Since macOS 26 the windows all belong to Control
    /// Center, so this is the only way to tell them apart.
    private static func extras() -> [(frame: CGRect, bundleID: String, appName: String, label: String?)] {
        guard AXIsProcessTrusted() else { return [] }
        var found: [(CGRect, String, String, String?)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            guard let bundleID = app.bundleIdentifier else { continue }
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.1)
            var bar: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &bar) == .success,
                  let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children)
            for child in children as? [AXUIElement] ?? [] {
                var position: CFTypeRef?, size: CFTypeRef?, description: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &position)
                AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &size)
                AXUIElementCopyAttributeValue(child, kAXDescriptionAttribute as CFString, &description)
                var origin = CGPoint.zero, extent = CGSize.zero
                if let position, CFGetTypeID(position) == AXValueGetTypeID() { AXValueGetValue(position as! AXValue, .cgPoint, &origin) }
                if let size, CFGetTypeID(size) == AXValueGetTypeID() { AXValueGetValue(size as! AXValue, .cgSize, &extent) }
                guard extent.width > 0 else { continue }
                found.append((CGRect(origin: origin, size: extent), bundleID, app.localizedName ?? bundleID,
                              description as? String))
            }
        }
        return found
    }

    /// ⌘-drags an icon to a point in the menu bar, then puts the pointer
    /// back where it was. Runs off the main thread: the drag takes a moment.
    static func drag(from start: CGPoint, to end: CGPoint) {
        press(at: start) { post in
            for step in 1...14 {
                let t = CGFloat(step) / 14
                post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y))
                usleep(14_000)
            }
            usleep(60_000)
            return CGPoint(x: end.x, y: start.y)
        }
    }

    private static func press(at start: CGPoint, moves: ((CGEventType, CGPoint) -> Void) -> CGPoint) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let resting = CGEvent(source: nil)?.location
        func post(_ type: CGEventType, _ point: CGPoint) {
            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
        post(.mouseMoved, start)
        usleep(30_000)
        post(.leftMouseDown, start)
        usleep(150_000)
        let end = moves(post)
        post(.leftMouseUp, end)
        usleep(80_000)
        if let resting { CGWarpMouseCursorPosition(resting) }
    }
}
