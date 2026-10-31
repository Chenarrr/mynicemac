import Foundation

/// A city on the world clock: the time zone it keeps, and the name it shows by.
struct WorldCity: Codable, Hashable, Identifiable {
    let zone: String
    var name: String

    var id: String { zone }
    var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }

    /// Three letters for tight places: a name of several words by its
    /// initials (New York, NY), one word by its first letters (London, LON).
    var short: String {
        let words = name.split(separator: " ")
        if words.count > 1 { return String(words.prefix(3).compactMap(\.first)).uppercased() }
        return String(name.prefix(3)).uppercased()
    }
}

/// The cities the person keeps an eye on, and the arithmetic between their
/// times. Empty until cities are added: nothing about where anyone lives or
/// works is assumed.
///
/// ponytail: English only, like the rest of what this fork adds.
enum WorldClock {
    static func load(_ defaults: UserDefaults = .standard) -> [WorldCity] {
        guard let data = defaults.string(forKey: DefaultsKey.worldClockCities)?.data(using: .utf8),
              let cities = try? JSONDecoder().decode([WorldCity].self, from: data) else { return [] }
        return cities.filter { TimeZone(identifier: $0.zone) != nil }
    }

    static func save(_ cities: [WorldCity], _ defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(cities) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: DefaultsKey.worldClockCities)
    }

    /// Places matching what was typed, from every time zone this Mac knows,
    /// by the city in its name: "sao" finds São Paulo, "nova york" New York.
    static func search(_ query: String, limit: Int = 8) -> [WorldCity] {
        let folded = CommandBarSearch.normalized(query.trimmingCharacters(in: .whitespaces))
        guard !folded.isEmpty else { return [] }
        var seen = Set<String>()
        return CommandBarDates.zonesByCity
            .filter { $0.key.hasPrefix(folded) || $0.key.contains(" " + folded) }
            .sorted { $0.key.count != $1.key.count ? $0.key.count < $1.key.count : $0.key < $1.key }
            .compactMap { _, zone -> WorldCity? in
                guard seen.insert(zone.identifier).inserted,
                      let city = zone.identifier.split(separator: "/").last else { return nil }
                return WorldCity(zone: zone.identifier, name: city.replacingOccurrences(of: "_", with: " "))
            }
            .prefix(limit)
            .map { $0 }
    }

    /// How far a city is from here: "+3 h", "−4:30", "Same time".
    static func offset(of zone: TimeZone, from home: TimeZone = .current, at date: Date) -> String {
        let seconds = zone.secondsFromGMT(for: date) - home.secondsFromGMT(for: date)
        guard seconds != 0 else { return "Same time" }
        let sign = seconds > 0 ? "+" : "−"
        let minutes = abs(seconds) / 60
        return minutes % 60 == 0 ? "\(sign)\(minutes / 60) h" : String(format: "%@%d:%02d", sign, minutes / 60, minutes % 60)
    }

    /// Whether it is already tomorrow there (1), still yesterday (−1), or the
    /// same day as here (0).
    static func dayShift(of zone: TimeZone, from home: TimeZone = .current, at date: Date) -> Int {
        var there = Calendar(identifier: .gregorian)
        there.timeZone = zone
        var here = Calendar(identifier: .gregorian)
        here.timeZone = home
        let a = there.dateComponents([.year, .month, .day], from: date)
        let b = here.dateComponents([.year, .month, .day], from: date)
        guard let dayThere = there.date(from: a), let dayHere = there.date(from: b) else { return 0 }
        return there.dateComponents([.day], from: dayHere, to: dayThere).day ?? 0
    }

    static func dayWord(_ shift: Int) -> String? {
        switch shift {
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: nil
        }
    }

    /// The time there, written the way this Mac writes times.
    static func time(_ date: Date, in zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    /// A planned moment: now moved by whole quarter hours.
    static func planned(_ now: Date, quarters: Int) -> Date {
        now.addingTimeInterval(TimeInterval(quarters) * 15 * 60)
    }
}
