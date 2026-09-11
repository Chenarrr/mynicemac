import AppKit

/// App icons by path, kept once they have been asked for.
///
/// `NSWorkspace.icon(forFile:)` is not free: it opens the bundle and picks a
/// representation every call. Asked from inside a SwiftUI `body` it runs on every
/// render — a hover over one tile in a grid of a hundred re-fetched all hundred.
/// Views that show many app icons take them from here instead.
enum AppIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        // NSCache only sheds under system memory pressure, which is too late;
        // the cost ceiling keeps the set inside a few megabytes on its own.
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    static func icon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        let cost = Int(icon.size.width * icon.size.height * 4)
        cache.setObject(icon, forKey: key, cost: max(cost, 1))
        return icon
    }

    /// Drop everything; an app was installed or removed since the last look.
    static func invalidate() {
        cache.removeAllObjects()
    }
}
