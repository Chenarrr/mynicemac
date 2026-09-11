import Foundation

/// A wallpaper for the light system appearance and one for dark. Either may be missing.
public struct AppearancePair: Codable, Equatable, Sendable {
    public var light: UUID?
    public var dark: UUID?

    public init(light: UUID? = nil, dark: UUID? = nil) {
        self.light = light
        self.dark = dark
    }

    public var isPaired: Bool { light != nil && dark != nil }
}

/// Which half of a pair belongs on screen.
///
/// macOS already decides when it is night — following its appearance means sunrise,
/// sunset, manual override and schedules all work without asking for a location or
/// carrying a solar-position calculation.
public enum Appearance {
    public static func entry(for pair: AppearancePair, isDark: Bool) -> UUID? {
        isDark ? (pair.dark ?? pair.light) : (pair.light ?? pair.dark)
    }
}
