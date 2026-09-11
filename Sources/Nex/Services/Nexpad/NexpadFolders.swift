import Foundation

// Folder behaviour, page padding and the drop rules in this file are adapted
// from Old Launchpad by Artur (https://github.com/netsvetaev/Old-Launchpad),
// used under the BSD 3-Clause License. See NOTICES.md.

/// A folder of apps, made by dropping one icon onto another.
struct NexpadFolder: Identifiable, Equatable, Codable {
    var id: String = UUID().uuidString
    var name: String
    var items: [NexpadItem]
}

/// What occupies one cell of the grid.
enum NexpadElement: Identifiable, Equatable {
    case app(NexpadItem)
    case folder(NexpadFolder)
    /// Padding so a page keeps its shape while a drag is in flight.
    case empty(String)

    var id: String {
        switch self {
        case .app(let app): return app.id
        case .folder(let folder): return folder.id
        case .empty(let id): return id
        }
    }

    var app: NexpadItem? {
        if case .app(let app) = self { return app }
        return nil
    }
}

/// The arrangement, including folders. Pure, so every drop rule is testable.
enum NexpadArrangement {
    /// Drops one element onto another.
    ///
    /// App onto app makes a folder named after the target; app onto folder
    /// joins it; anything else is a plain move. A drop onto itself is
    /// ignored rather than making a folder of one.
    static func drop(_ elements: [NexpadElement],
                     dragged: String,
                     onto target: String) -> [NexpadElement] {
        guard dragged != target,
              let from = elements.firstIndex(where: { $0.id == dragged }),
              let to = elements.firstIndex(where: { $0.id == target }) else { return elements }
        var result = elements

        switch (result[from], result[to]) {
        case (.app(let moving), .app(let existing)):
            result[to] = .folder(NexpadFolder(name: existing.name, items: [existing, moving]))
            result.remove(at: from)
        case (.app(let moving), .folder(var folder)):
            guard !folder.items.contains(where: { $0.id == moving.id }) else { return elements }
            folder.items.append(moving)
            result[to] = .folder(folder)
            result.remove(at: from)
        default:
            let moving = result.remove(at: from)
            result.insert(moving, at: min(to, result.count))
        }
        return result
    }

    /// Takes one app back out of a folder and drops it beside it. A folder
    /// left with a single app stops being a folder; an empty one disappears.
    static func removeFromFolder(_ elements: [NexpadElement],
                                 folderID: String,
                                 appID: String) -> [NexpadElement] {
        guard let index = elements.firstIndex(where: { $0.id == folderID }),
              case .folder(var folder) = elements[index],
              let appIndex = folder.items.firstIndex(where: { $0.id == appID }) else { return elements }
        var result = elements
        let app = folder.items.remove(at: appIndex)
        switch folder.items.count {
        case 0:
            result[index] = .app(app)
        case 1:
            result[index] = .app(folder.items[0])
            result.insert(.app(app), at: index + 1)
        default:
            result[index] = .folder(folder)
            result.insert(.app(app), at: index + 1)
        }
        return result
    }

    /// Splits into pages, padding the last one so its rows keep their shape.
    static func pages(_ elements: [NexpadElement], columns: Int, rows: Int) -> [[NexpadElement]] {
        let perPage = max(1, columns * rows)
        guard !elements.isEmpty else { return [[]] }
        var pages = stride(from: 0, to: elements.count, by: perPage).map {
            Array(elements[$0..<min($0 + perPage, elements.count)])
        }
        if var last = pages.last, last.count < perPage {
            while last.count < perPage { last.append(.empty("pad.\(last.count)")) }
            pages[pages.count - 1] = last
        }
        return pages
    }

    /// Rebuilds the arrangement against what is installed now: folders keep
    /// the apps that still exist, apps that vanished drop out, and anything
    /// newly installed lands at the end.
    static func merged(saved: [NexpadElement], installed: [NexpadItem]) -> [NexpadElement] {
        let byID = Dictionary(installed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var placed = Set<String>()
        var result: [NexpadElement] = []

        for element in saved {
            switch element {
            case .app(let app):
                guard let live = byID[app.id], placed.insert(app.id).inserted else { continue }
                result.append(.app(live))
            case .folder(var folder):
                folder.items = folder.items.compactMap { item in
                    guard let live = byID[item.id], placed.insert(item.id).inserted else { return nil }
                    return live
                }
                switch folder.items.count {
                case 0: continue
                case 1: result.append(.app(folder.items[0]))
                default: result.append(.folder(folder))
                }
            case .empty:
                continue
            }
        }

        let newcomers = installed
            .filter { !placed.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return result + newcomers.map { NexpadElement.app($0) }
    }

    /// Search looks inside folders too: typing a name finds the app even when
    /// it is filed away, and the results are a flat grid of apps.
    static func filtered(_ elements: [NexpadElement], query: String) -> [NexpadElement] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return elements }
        let apps = elements.flatMap { element -> [NexpadItem] in
            switch element {
            case .app(let app): return [app]
            case .folder(let folder): return folder.items
            case .empty: return []
            }
        }
        return NexpadLayout.filtered(apps, query: trimmed).map { NexpadElement.app($0) }
    }
}

/// Codable mirror of the arrangement, so folders survive a relaunch.
extension NexpadElement: Codable {
    private enum CodingKeys: String, CodingKey { case kind, app, folder }
    private enum Kind: String, Codable { case app, folder }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .app: self = .app(try container.decode(NexpadItem.self, forKey: .app))
        case .folder: self = .folder(try container.decode(NexpadFolder.self, forKey: .folder))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .app(let app):
            try container.encode(Kind.app, forKey: .kind)
            try container.encode(app, forKey: .app)
        case .folder(let folder):
            try container.encode(Kind.folder, forKey: .kind)
            try container.encode(folder, forKey: .folder)
        case .empty:
            // Padding is regenerated per page; it is never persisted.
            try container.encode(Kind.app, forKey: .kind)
            try container.encode(NexpadItem(id: "", name: "", path: "", isSystem: false), forKey: .app)
        }
    }
}
