import AppKit

/// One icon in the menu bar, read live from the window server: whatever apps
/// this Mac runs, with the picture it shows right now.
struct MenuBarEntry: Identifiable, Equatable {
    let id: CGWindowID
    /// What the system calls it: an app's own name for the item, or a
    /// module's ("WiFi", "Battery").
    let name: String
    /// In global display points, top-left origin, as mouse events use.
    let frame: CGRect
    var image: NSImage?

    /// The clock and Control Center stay where macOS puts them.
    var isFixed: Bool { name == "Clock" || name.hasPrefix("BentoBox") }

    /// A readable name for a tooltip.
    var title: String {
        switch name {
        case "BentoBox-0", "BentoBox": "Control Center"
        case "WiFi": "Wi-Fi"
        case "UserSwitcher": "Fast User Switching"
        case "NexMenuBarItem": "Nex"
        case "nex.nexpad": "Nexpad"
        case "nex.claude-usage": "Claude usage"
        case "nex.displays": "Displays"
        case "nex.windowlayout": "Window layout"
        case "nex.battery-care": "Battery Care"
        default: name.hasPrefix("Item-") ? "An app's icon" : name
        }
    }

    static func == (lhs: MenuBarEntry, rhs: MenuBarEntry) -> Bool {
        lhs.id == rhs.id && lhs.frame == rhs.frame && lhs.name == rhs.name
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
    /// with its picture when Screen Recording is allowed.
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
        if withImages {
            for index in entries.indices {
                guard let image = WindowPreviewProvider.captureViaWindowServer(entries[index].id) else { continue }
                entries[index].image = NSImage(cgImage: image, size: entries[index].frame.size)
            }
        }
        // Left of the line is out of sight; everything else is in the bar.
        let edge = layout.divider?.maxX ?? -.infinity
        layout.hidden = entries.filter { $0.frame.maxX <= edge + 1 }
        layout.shown = entries.filter { $0.frame.maxX > edge + 1 }
        return layout
    }

    /// ⌘-drags an icon to a point in the menu bar, then puts the pointer
    /// back where it was. Runs off the main thread: the drag takes a moment.
    static func drag(from start: CGPoint, to end: CGPoint) {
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
        usleep(120_000)
        let steps = 14
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y))
            usleep(14_000)
        }
        usleep(60_000)
        post(.leftMouseUp, CGPoint(x: end.x, y: start.y))
        usleep(60_000)
        if let resting { CGWarpMouseCursorPosition(resting) }
    }
}
