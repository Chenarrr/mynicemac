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

/// The calibration cycle: full, down to 10%, full again, then an
/// hour resting at 100% before the limit returns.
enum BatteryCalibrationPhase: String, Codable, Equatable {
    case chargeFull, discharge, rechargeFull, hold

    var title: String {
        switch self {
        case .chargeFull: "Charging to 100%"
        case .discharge: "Discharging to 10%"
        case .rechargeFull: "Charging back to 100%"
        case .hold: "Resting at 100%"
        }
    }

    /// The phase that follows once this one's target is reached, nil when
    /// the cycle is over. `holdDone` tells whether the resting hour passed.
    func next(percent: Int, holdDone: Bool) -> BatteryCalibrationPhase?? {
        switch self {
        case .chargeFull: return percent >= 100 ? .some(.discharge) : .none
        case .discharge: return percent <= 10 ? .some(.rechargeFull) : .none
        case .rechargeFull: return percent >= 100 ? .some(.hold) : .none
        case .hold: return holdDone ? .some(nil) : .none
        }
    }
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
    var calibration: BatteryCalibrationPhase? = nil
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
        // Calibration drives the charger itself and skips heat protection,
        // so the cycle can finish.
        if let phase = policy.calibration {
            return phase == .discharge ? BatteryCareCommand(allowCharging: false, adapterEnabled: false) : .normal
        }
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
        if let phase = policy.calibration { return "Calibrating: \(phase.title.lowercased())" }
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

/// The charge over the last seven days, one sample every ten minutes at
/// most, kept as "unixTime:percent" pairs: about a thousand numbers, so a
/// plain string in the preferences holds it.
enum BatteryHistory {
    static let window: TimeInterval = 7 * 86_400
    static let spacing: TimeInterval = 600

    static func decode(_ raw: String?) -> [(time: TimeInterval, percent: Int)] {
        (raw ?? "").split(separator: ",").compactMap { pair in
            let parts = pair.split(separator: ":")
            guard parts.count == 2, let time = TimeInterval(parts[0]), let percent = Int(parts[1]) else { return nil }
            return (time, percent)
        }
    }

    /// The history with this reading added, if the last one is old enough,
    /// and anything older than the window dropped.
    static func appending(_ percent: Int, at now: TimeInterval, to raw: String?) -> String {
        var samples = decode(raw).filter { now - $0.time <= window }
        if let last = samples.last, now - last.time < spacing { return encode(samples) }
        samples.append((now, min(100, max(0, percent))))
        return encode(samples)
    }

    static func encode(_ samples: [(time: TimeInterval, percent: Int)]) -> String {
        samples.map { "\(Int($0.time)):\($0.percent)" }.joined(separator: ",")
    }
}
