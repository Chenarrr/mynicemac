import Foundation

/// One tile on the grid. Kept free of AppKit so the arrangement rules can be
/// tested without a screen.
struct NexpadItem: Identifiable, Equatable, Codable {
    /// Stable across launches and across an app moving on disk: the bundle id
    /// when there is one, the path otherwise.
    let id: String
    let name: String
    let path: String
    let isSystem: Bool
}

/// Arrangement rules for the grid: which apps show, in what order, split into
/// pages. Pure on purpose — this is the part that quietly goes wrong.
enum NexpadLayout {
    /// Merges the order the user dragged into with what is actually installed.
    ///
    /// Saved positions come first so a rearranged grid stays rearranged;
    /// apps installed since the last run follow in alphabetical order rather
    /// than landing in the middle of the arrangement. Apps that have been
    /// uninstalled drop out without leaving a hole.
    static func ordered(_ items: [NexpadItem], savedOrder: [String]) -> [NexpadItem] {
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var placed: [NexpadItem] = []
        var seen = Set<String>()
        for id in savedOrder {
            guard let item = byID[id], seen.insert(id).inserted else { continue }
            placed.append(item)
        }
        let rest = items
            .filter { !seen.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return placed + rest
    }

    /// Filters by a typed query. A name that starts with the query outranks
    /// one that merely contains it, and a match on a word boundary ("photo"
    /// finding "Adobe Photoshop") outranks a match inside a word.
    static func filtered(_ items: [NexpadItem], query: String) -> [NexpadItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !trimmed.isEmpty else { return items }
        var scored: [(item: NexpadItem, rank: Int, position: Int)] = []
        for (position, item) in items.enumerated() {
            let name = item.name.lowercased()
            guard let range = name.range(of: trimmed) else { continue }
            let rank: Int
            if range.lowerBound == name.startIndex {
                rank = 0
            } else if name[name.index(before: range.lowerBound)] == " " {
                rank = 1
            } else {
                rank = 2
            }
            scored.append((item, rank, position))
        }
        return scored
            .sorted { ($0.rank, $0.position) < ($1.rank, $1.position) }
            .map(\.item)
    }

    /// Splits into pages of `columns * rows`. Always at least one page, so an
    /// empty result still has somewhere to draw "nothing found".
    static func pages(_ items: [NexpadItem], columns: Int, rows: Int) -> [[NexpadItem]] {
        let perPage = max(1, columns * rows)
        guard !items.isEmpty else { return [[]] }
        return stride(from: 0, to: items.count, by: perPage).map {
            Array(items[$0..<min($0 + perPage, items.count)])
        }
    }

    /// Moves an item to a new index, the way a drag lands it.
    static func reorder(_ items: [NexpadItem], moving id: String, to destination: Int) -> [NexpadItem] {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return items }
        var result = items
        let item = result.remove(at: from)
        result.insert(item, at: max(0, min(destination, result.count)))
        return result
    }
}
