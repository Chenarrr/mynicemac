import Foundation

/// What opens Quick Switch.
enum QuickSwitchTrigger: String, CaseIterable, Identifiable {
    // Raw values are stored; "both" stays the middle button with right ⌘.
    case middleAndOption, rightOption, middleButton, rightCommand, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .middleAndOption: "Middle button or right ⌥ tap"
        case .rightOption: "Right ⌥ tap"
        case .middleButton: "Middle mouse button"
        case .rightCommand: "Right ⌘ tap"
        case .both: "Middle button or right ⌘ tap"
        }
    }
    var usesMouse: Bool { self == .middleButton || self == .both || self == .middleAndOption }
    var usesRightCommand: Bool { self == .rightCommand || self == .both }
    var usesRightOption: Bool { self == .rightOption || self == .middleAndOption }
}

/// A modifier whose double tap also opens Quick Switch.
enum QuickSwitchDoubleTap: String, CaseIterable, Identifiable {
    case none, option, control, shift
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Off"
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .shift: "⇧ Shift"
        }
    }

    /// Left and right key codes.
    var keyCodes: Set<Int64> {
        switch self {
        case .none: []
        case .option: [58, 61]
        case .control: [59, 62]
        case .shift: [56, 60]
        }
    }
}

/// Two quick taps of the same modifier, nothing pressed in between.
struct DoubleTapDetector {
    var lastTapEnd: TimeInterval = 0
    var downAt: TimeInterval?
    var spoiled = false

    static let tapLength: TimeInterval = 0.3
    static let gap: TimeInterval = 0.35

    /// Feeds one modifier change; true when it completes a double tap.
    mutating func modifier(down: Bool, at time: TimeInterval) -> Bool {
        if down {
            downAt = time
            spoiled = false
            return false
        }
        guard let start = downAt else { return false }
        downAt = nil
        guard !spoiled, time - start < Self.tapLength else {
            lastTapEnd = 0
            return false
        }
        if lastTapEnd > 0, start - lastTapEnd < Self.gap {
            lastTapEnd = 0
            return true
        }
        lastTapEnd = time
        return false
    }

    /// Any other key cancels the tap in progress.
    mutating func otherKey() {
        spoiled = true
        lastTapEnd = 0
    }
}

enum QuickSwitchLayout: String, CaseIterable, Identifiable {
    case wheel, list, row, fan
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wheel: "Wheel"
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
