import Foundation

/// What an incoming `nexwall://` URL is allowed to ask for.
///
/// An allow-list, not a router: anything unrecognised parses to nil rather than being
/// dispatched. A URL can arrive from any app on the machine, so nothing here removes
/// files, writes to the aerial store, or takes a filesystem path from the caller.
public enum URLCommand: Equatable, Sendable {
    case set(name: String)
    case play
    case pause
    case next

    public static let scheme = "nexwall"

    public static func parse(_ url: URL) -> URLCommand? {
        guard url.scheme == scheme else { return nil }
        switch url.host {
        case "play": return .play
        case "pause": return .pause
        case "next": return .next
        case "set":
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            guard let name = items?.first(where: { $0.name == "name" })?.value,
                  !name.isEmpty else { return nil }
            return .set(name: name)
        default: return nil
        }
    }
}
