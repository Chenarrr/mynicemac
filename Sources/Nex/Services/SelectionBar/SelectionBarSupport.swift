import CoreGraphics
import Foundation

/// The pure half of the selection bar: which apps it stays out of, whether a
/// selection is a link, and where the bar goes.
enum SelectionBarSupport {
    static func excluded(_ defaults: UserDefaults) -> Set<String> {
        Set((defaults.string(forKey: DefaultsKey.selectionBarExcludedApps) ?? "").split(separator: ",").map(String.init))
    }

    /// A selection that is one web address, and nothing else.
    static func link(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(" "), trimmed.count < 2_000,
              let url = URL(string: trimmed.hasPrefix("www.") ? "https://" + trimmed : trimmed),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil
        else { return nil }
        return url
    }

    /// Just above the selection, centred on it, kept on its screen; under the
    /// pointer when the app does not say where the selection is. Selection
    /// bounds arrive top-left based; panels are placed bottom-left based.
    static func origin(for size: CGSize, selection: CGRect?, pointer: CGPoint,
                       screens: [CGRect], mainHeight: CGFloat) -> CGPoint {
        var origin: CGPoint
        if let selection, mainHeight > 0 {
            let top = mainHeight - selection.minY
            origin = CGPoint(x: selection.midX - size.width / 2, y: top + 8)
        } else {
            origin = CGPoint(x: pointer.x - size.width / 2, y: pointer.y + 14)
        }
        let anchor = CGPoint(x: origin.x + size.width / 2, y: origin.y)
        if let screen = screens.first(where: { $0.insetBy(dx: -1, dy: -40).contains(anchor) }) ?? screens.first {
            origin.x = min(max(origin.x, screen.minX + 6), screen.maxX - size.width - 6)
            if origin.y + size.height > screen.maxY { origin.y = (selection.map { mainHeight - $0.maxY } ?? pointer.y) - size.height - 8 }
            origin.y = max(origin.y, screen.minY + 6)
        }
        return origin
    }
}
