import Foundation

public struct PowerState: Equatable, Sendable {
    public let onBattery: Bool
    public let lowPowerMode: Bool
    public let batteryFraction: Double

    public init(onBattery: Bool, lowPowerMode: Bool, batteryFraction: Double) {
        self.onBattery = onBattery
        self.lowPowerMode = lowPowerMode
        self.batteryFraction = batteryFraction
    }
}

public struct PlaybackRules: Codable, Equatable, Sendable {
    public var pauseWhenCovered: Bool
    public var pauseOnBattery: Bool
    public var pauseInLowPowerMode: Bool
    public var pauseBelowBatteryFraction: Double
    /// A wallpaper is the one process on the machine that should yield first.
    public var pauseWhenHot: Bool

    public init(pauseWhenCovered: Bool = true,
                pauseOnBattery: Bool = false,
                pauseInLowPowerMode: Bool = true,
                pauseBelowBatteryFraction: Double = 0.2,
                pauseWhenHot: Bool = true) {
        self.pauseWhenCovered = pauseWhenCovered
        self.pauseOnBattery = pauseOnBattery
        self.pauseInLowPowerMode = pauseInLowPowerMode
        self.pauseBelowBatteryFraction = pauseBelowBatteryFraction
        self.pauseWhenHot = pauseWhenHot
    }

    /// Rules written before these fields existed must still load.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pauseWhenCovered = try container.decodeIfPresent(Bool.self,
                                                         forKey: .pauseWhenCovered) ?? true
        pauseOnBattery = try container.decodeIfPresent(Bool.self, forKey: .pauseOnBattery) ?? false
        pauseInLowPowerMode = try container.decodeIfPresent(Bool.self,
                                                            forKey: .pauseInLowPowerMode) ?? true
        pauseBelowBatteryFraction = try container.decodeIfPresent(
            Double.self, forKey: .pauseBelowBatteryFraction) ?? 0.2
        pauseWhenHot = try container.decodeIfPresent(Bool.self, forKey: .pauseWhenHot) ?? true
    }
}

public enum PlaybackDecision: Equatable, Sendable {
    case play
    case pause(reason: String)

    public var isPlaying: Bool { self == .play }

    public var reason: String? {
        if case let .pause(reason) = self { return reason }
        return nil
    }
}

/// Decides whether a wallpaper should be decoding frames right now.
public enum PlaybackPolicy {
    public static func decide(rules: PlaybackRules,
                              power: PowerState,
                              isCovered: Bool,
                              thermal: ProcessInfo.ThermalState = .nominal) -> PlaybackDecision {
        if isCovered && rules.pauseWhenCovered {
            return .pause(reason: "desktop covered")
        }
        if rules.pauseWhenHot && (thermal == .serious || thermal == .critical) {
            return .pause(reason: "machine is hot")
        }
        if power.lowPowerMode && rules.pauseInLowPowerMode {
            return .pause(reason: "low power mode")
        }
        if power.onBattery && rules.pauseOnBattery {
            return .pause(reason: "on battery")
        }
        if power.onBattery && power.batteryFraction < rules.pauseBelowBatteryFraction {
            return .pause(reason: "battery below \(Int(rules.pauseBelowBatteryFraction * 100))%")
        }
        return .play
    }
}
