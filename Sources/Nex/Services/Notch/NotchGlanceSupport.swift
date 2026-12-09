import Foundation

// Pure helpers behind the notch's glance cards and its Ask page: no AppKit,
// no network, so the test harness can pin each one down.
//
// ponytail: English only, like the rest of what this fork adds.

// MARK: - Moon

/// Tonight's moon, worked out from the date alone: how far into the
/// synodic month it is, how much of it is lit, and what that phase is
/// called. Good to well under a day, which is all a glance needs.
enum MoonPhase {
    /// Mean length of one cycle, new moon to new moon, in days.
    static let synodicMonth = 29.530588853
    /// A new moon to count from: 6 January 2000, 18:14 UTC.
    static let referenceNewMoon = Date(timeIntervalSince1970: 947_182_440)

    enum Name: String, CaseIterable {
        case new = "New moon"
        case waxingCrescent = "Waxing crescent"
        case firstQuarter = "First quarter"
        case waxingGibbous = "Waxing gibbous"
        case full = "Full moon"
        case waningGibbous = "Waning gibbous"
        case lastQuarter = "Last quarter"
        case waningCrescent = "Waning crescent"

        var symbol: String {
            switch self {
            case .new: "moonphase.new.moon"
            case .waxingCrescent: "moonphase.waxing.crescent"
            case .firstQuarter: "moonphase.first.quarter"
            case .waxingGibbous: "moonphase.waxing.gibbous"
            case .full: "moonphase.full.moon"
            case .waningGibbous: "moonphase.waning.gibbous"
            case .lastQuarter: "moonphase.last.quarter"
            case .waningCrescent: "moonphase.waning.crescent"
            }
        }
    }

    /// Days since the last new moon, 0 up to one synodic month.
    static func age(at date: Date) -> Double {
        let days = date.timeIntervalSince(referenceNewMoon) / 86_400
        let age = days.truncatingRemainder(dividingBy: synodicMonth)
        return age < 0 ? age + synodicMonth : age
    }

    /// The lit share of the disc: 0 at new moon, 1 at full.
    static func illumination(at date: Date) -> Double {
        (1 - cos(2 * .pi * age(at: date) / synodicMonth)) / 2
    }

    /// One of the eight named phases, each centred on its moment.
    static func name(at date: Date) -> Name {
        let index = Int((age(at: date) / synodicMonth * 8).rounded()) % 8
        return Name.allCases[index]
    }

    /// Whole days until the next full moon; 0 on the night itself.
    static func daysUntilFull(at date: Date) -> Int {
        let age = age(at: date)
        let full = synodicMonth / 2
        let left = age <= full ? full - age : synodicMonth - age + full
        return Int(left.rounded())
    }
}

// MARK: - Countdown

/// The countdown card's target: a day the person named, or the next New
/// Year's Day while none is set.
enum NotchCountdown {
    struct Target: Equatable {
        let title: String
        let date: Date
    }

    /// `timestamp` 0 means nothing was chosen.
    static func target(title: String?, timestamp: Double, now: Date, calendar: Calendar) -> Target {
        guard timestamp > 0 else {
            return Target(title: "New Year", date: nextNewYear(after: now, calendar: calendar))
        }
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Target(title: name.isEmpty ? "Countdown" : name, date: Date(timeIntervalSince1970: timestamp))
    }

    static func nextNewYear(after now: Date, calendar: Calendar) -> Date {
        let year = calendar.component(.year, from: now)
        return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? now
    }

    /// Calendar days from today to the target's day: 0 on the day, negative
    /// once it has gone by.
    static func days(from now: Date, to target: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                to: calendar.startOfDay(for: target)).day ?? 0
    }
}

// MARK: - Water

/// Glasses of water today, kept as "day|count" so a new day starts at zero
/// without anything having to run at midnight.
enum NotchWaterLog {
    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func count(stored: String?, today: String) -> Int {
        guard let stored else { return 0 }
        let parts = stored.split(separator: "|")
        guard parts.count == 2, parts[0] == today, let count = Int(parts[1]) else { return 0 }
        return max(0, count)
    }

    static func encode(count: Int, day: String) -> String { "\(day)|\(max(0, count))" }

    /// Whether a reminder may speak: in waking hours and short of the goal.
    /// The timer that asks restarts with every glass, so the interval itself
    /// needs no check here.
    static func reminderDue(count: Int, goal: Int, hour: Int) -> Bool {
        (8..<22).contains(hour) && count < goal
    }
}
