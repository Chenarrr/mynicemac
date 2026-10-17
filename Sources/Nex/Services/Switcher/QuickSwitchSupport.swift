import Foundation

/// What opens Quick Switch.
enum QuickSwitchTrigger: String, CaseIterable, Identifiable {
    case middleButton, rightCommand, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .middleButton: "Middle mouse button"
        case .rightCommand: "Right ⌘ tap"
        case .both: "Both"
        }
    }
    var usesMouse: Bool { self != .rightCommand }
    var usesRightCommand: Bool { self != .middleButton }
}

enum QuickSwitchLayout: String, CaseIterable, Identifiable {
    case list, row, fan
    var id: String { rawValue }
    var title: String {
        switch self {
        case .list: "List"
        case .row: "Row"
        case .fan: "Fan"
        }
    }
}

enum QuickSwitchPlacement: String, CaseIterable, Identifiable {
    case pointer, center
    var id: String { rawValue }
    var title: String { self == .pointer ? "At the pointer" : "Center of the screen" }
}

/// How often and how lately an app was brought forward.
struct QuickSwitchUsage: Codable, Equatable {
    var count: Int
    var lastUsed: Date

    /// Grows slowly with use and fades over a few days, so today's habits
    /// beat last month's without one burst dominating forever.
    func score(at now: Date) -> Double {
        let hours = max(0, now.timeIntervalSince(lastUsed) / 3600)
        return log2(1 + Double(count)) * 20 + 100 / (1 + hours / 6)
    }
}

/// Matching typed letters against app names: first letter,
/// letters inside the name, initials, or the letters in order anywhere.
enum QuickSwitchMatcher {
    /// nil when the name does not match at all. Higher is better.
    static func score(name: String, query: String, letter: String? = nil) -> Double? {
        let query = query.lowercased()
        guard !query.isEmpty else { return 0 }
        let name = name.lowercased()
        if let letter, letter.lowercased() == query { return 2000 }
        if name.hasPrefix(query) { return 1000 - Double(name.count - query.count) }
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let initials = String(words.compactMap(\.first))
        if initials.hasPrefix(query) { return 850 }
        if words.contains(where: { $0.hasPrefix(query) }) { return 750 }
        if name.contains(query) { return 500 }
        return isSubsequence(query, of: name) ? 300 : nil
    }

    static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var index = haystack.startIndex
        for character in needle {
            guard let found = haystack[index...].firstIndex(of: character) else { return false }
            index = haystack.index(after: found)
        }
        return true
    }

    /// Typing the same letter again cycles through what that letter
    /// matches, instead of narrowing to nothing: "sss" is the third "s".
    static func cycle(_ query: String) -> (letter: String, step: Int)? {
        guard query.count > 1, let first = query.first, query.allSatisfy({ $0 == first }) else { return nil }
        return (String(first), query.count - 1)
    }
}
