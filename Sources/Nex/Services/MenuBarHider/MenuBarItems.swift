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
    }
}

/// An icon taken out of the menu bar from Nex, kept so it can come back.
struct RemovedMenuBarIcon: Codable, Identifiable, Equatable {
    var bundleID: String
    var name: String
    var title: String
    var png: Data?
    var id: String { "\(bundleID) \(name)" }

    var image: NSImage? { png.flatMap(NSImage.init(data:)) }

    static func load() -> [RemovedMenuBarIcon] {
        guard let data = UserDefaults.standard.data(forKey: DefaultsKey.menuBarRemovedIcons) else { return [] }
        return (try? JSONDecoder().decode([RemovedMenuBarIcon].self, from: data)) ?? []
    }

    static func save(_ icons: [RemovedMenuBarIcon]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(icons), forKey: DefaultsKey.menuBarRemovedIcons)
    }
}

/// Nex's own icons, each switched on and off by its own setting.
enum NexMenuBarIcon: String, CaseIterable, Identifiable {
    case nexpad = "nex.nexpad", claude = "nex.claude-usage", displays = "nex.displays"
    case windowLayout = "nex.windowlayout", batteryCare = "nex.battery-care"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nexpad: "Nexpad"
        case .claude: "Claude usage"
        case .displays: "Displays"
        case .windowLayout: "Window layout"
        case .batteryCare: "Battery Care"
        }
    }

    var symbol: String {
        switch self {
        case .nexpad: "square.grid.3x3.fill"
        case .claude: "sparkle"
        case .displays: "display"
        case .windowLayout: "rectangle.split.2x1"
        case .batteryCare: "battery.75percent"
        }
    }

    private var key: String {
        switch self {
        case .nexpad: DefaultsKey.nexpadMenuBarButton
        case .claude: DefaultsKey.claudeMenuBarEnabled
        case .displays: DefaultsKey.displayMenuBar
        case .windowLayout: DefaultsKey.windowLayoutMenuBarItem
        case .batteryCare: DefaultsKey.batteryCareMenuBar
        }
    }

    private var feature: AppFeature {
        switch self {
        case .nexpad: .nexpad
        case .claude: .claudeUsage
        case .displays: .brightness
        case .windowLayout: .windowLayout
        case .batteryCare: .batteryCare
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
        }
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
            default: entries.append(MenuBarEntry(id: CGWindowID(number), name: name, frame: frame))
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

    /// ⌘-drags an icon down off the bar and holds it there until macOS
    /// shows "Remove", the way an icon is taken out by hand.
    static func dragOff(from start: CGPoint) {
        let end = CGPoint(x: start.x, y: start.y + 160)
        press(at: start) { post in
            for step in 1...16 {
                let t = CGFloat(step) / 16
                post(.leftMouseDragged, CGPoint(x: start.x, y: start.y + (end.y - start.y) * t))
                usleep(16_000)
            }
            for _ in 0..<10 {
                post(.leftMouseDragged, end)
                usleep(100_000)
            }
            return end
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

    /// Undoes a removal: the flag macOS wrote into the app's own settings
    /// goes back on, and the app starts again to read it. Control Center's
    /// icons come back when Control Center restarts, which it does at once.
    static func restore(_ icon: RemovedMenuBarIcon) {
        let key = "NSStatusItem VisibleCC \(icon.name)" as CFString
        CFPreferencesSetAppValue(key, kCFBooleanTrue, icon.bundleID as CFString)
        CFPreferencesAppSynchronize(icon.bundleID as CFString)
        // A sandboxed app reads its settings from its container.
        let container = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(icon.bundleID)/Data/Library/Preferences/\(icon.bundleID).plist")
        if FileManager.default.fileExists(atPath: container.path) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            process.arguments = ["write", container.deletingPathExtension().path, key as String, "-bool", "true"]
            try? process.run()
            process.waitUntilExit()
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: icon.bundleID).first else { return }
        if icon.bundleID == "com.apple.controlcenter" {
            app.forceTerminate()
            return
        }
        let url = app.bundleURL
        app.terminate()
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 1.5) {
            guard let url else { return }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
    }
}
