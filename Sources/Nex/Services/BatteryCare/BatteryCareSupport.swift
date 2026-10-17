import Foundation

/// What the battery and charger look like right now.
struct BatteryCareReading: Equatable {
    var percent: Int
    var pluggedIn: Bool
    var isCharging: Bool
    var temperature: Double?
    var health: Int?
    var cycles: Int?
    var watts: Double?
}

/// The choices that steer charging.
struct BatteryCarePolicy: Equatable {
    var enabled: Bool
    var limit: Int
    /// How far the charge may drift below the limit before charging starts
    /// again, so the battery is not topped up a percent at a time.
    var sailing: Int
    var discharge: Bool
    var topUp: Bool
    var heatProtection: Bool
    var heatLimit: Double
}

/// What the charger should be told.
struct BatteryCareCommand: Equatable {
    var allowCharging: Bool
    var adapterEnabled: Bool

    static let normal = BatteryCareCommand(allowCharging: true, adapterEnabled: true)
}

enum BatteryCareDecision {
    /// Pure: the same reading and policy always give the same answer, and
    /// `currentlyInhibited` only matters inside the sailing range.
    static func command(for reading: BatteryCareReading, policy: BatteryCarePolicy,
                        currentlyInhibited: Bool) -> BatteryCareCommand {
        guard policy.enabled else { return .normal }
        if policy.topUp { return .normal }
        let limit = min(100, max(20, policy.limit))
        if policy.heatProtection, let temperature = reading.temperature, temperature >= policy.heatLimit {
            return BatteryCareCommand(allowCharging: false, adapterEnabled: true)
        }
        if policy.discharge, reading.pluggedIn, reading.percent > limit {
            return BatteryCareCommand(allowCharging: false, adapterEnabled: false)
        }
        if limit >= 100 { return .normal }
        if reading.percent >= limit {
            return BatteryCareCommand(allowCharging: false, adapterEnabled: true)
        }
        if reading.percent <= limit - max(0, policy.sailing) {
            return .normal
        }
        return BatteryCareCommand(allowCharging: !currentlyInhibited, adapterEnabled: true)
    }

    /// A short state line.
    static func state(for reading: BatteryCareReading, command: BatteryCareCommand, policy: BatteryCarePolicy) -> String {
        if !policy.enabled { return reading.isCharging ? "Charging" : (reading.pluggedIn ? "Plugged in" : "On battery") }
        if policy.topUp { return "Topping up to 100%" }
        if !command.adapterEnabled { return "Discharging to \(policy.limit)%" }
        if policy.heatProtection, let temperature = reading.temperature, temperature >= policy.heatLimit {
            return "Paused: battery is warm"
        }
        if !reading.pluggedIn { return "On battery" }
        if !command.allowCharging { return "Holding at \(policy.limit)%" }
        return reading.isCharging ? "Charging to \(policy.limit)%" : "Plugged in"
    }
}
