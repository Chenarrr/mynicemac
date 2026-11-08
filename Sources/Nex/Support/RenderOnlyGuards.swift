import AppKit
import CoreGraphics

/// A process started only to draw (`--snapshot`, `--pet-bench`) runs beside
/// the real Nex. It must never act on the Mac: a second scroll inverter undoes
/// the first, a second set of menu bar items doubles every icon, a second
/// shelf floats over the desktop. Every event tap and status item goes
/// through here, and a drawing-only process gets none.
enum RenderOnly {
    static let active = isActive(arguments: CommandLine.arguments)

    static func isActive(arguments: [String]) -> Bool {
        arguments.contains("--snapshot") || arguments.contains("--pet-bench")
    }
}

enum NexEventTap {
    static func create(tap: CGEventTapLocation, place: CGEventTapPlacement, options: CGEventTapOptions,
                       eventsOfInterest: CGEventMask, callback: CGEventTapCallBack,
                       userInfo: UnsafeMutableRawPointer?) -> CFMachPort? {
        guard !RenderOnly.active else { return nil }
        return CGEvent.tapCreate(tap: tap, place: place, options: options, eventsOfInterest: eventsOfInterest,
                                 callback: callback, userInfo: userInfo)
    }
}

enum NexStatusBar {
    /// Do not create an item that callers could make visible again.
    /// `name` is the autosave name macOS files the item's place under.
    static func item(withLength length: CGFloat, name: String? = nil) -> NSStatusItem? {
        guard !RenderOnly.active else { return nil }
        if let name { StatusItemPlacementSupport.placeInSight(name) }
        let item = NSStatusBar.system.statusItem(withLength: length)
        if let name { item.autosaveName = name }
        return item
    }
}
