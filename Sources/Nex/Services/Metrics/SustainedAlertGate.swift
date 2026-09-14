
import Foundation

/// Decides when a reading over its limit deserves a notification.
///
/// A single sample proves nothing: a short burst can push the hottest core
/// sensor or the CPU load past the limit and be gone again before the panel
/// is even open. The alert waits for the reading to hold across separate
/// samples, one gate per metric.
struct SustainedAlertGate {
    /// How long the reading has to hold, by default.
    static let sustainedSeconds: TimeInterval = 12
    /// The waits a person can choose between. Zero alerts on the first
    /// reading over the limit, which is the impatient end of the same idea.
    static let sustainedChoices: [TimeInterval] = [0, 5, 12, 30, 60]

    static func sustainedTitle(_ seconds: TimeInterval) -> String {
        switch seconds {
        case 0: return "Straight away"
        case 60: return "After a minute"
        default: return "After \(Int(seconds)) seconds"
        }
    }

    /// The chosen wait, or the default when nothing sensible is stored.
    static func storedSustainedSeconds(_ defaults: UserDefaults = .standard) -> TimeInterval {
        // Unset is not zero: zero is a real choice here ("straight away"), so
        // the key's absence has to be asked about rather than read as a number.
        guard let stored = (defaults.object(forKey: DefaultsKey.monitorAlertSustainedSeconds)
                            as? NSNumber)?.doubleValue else { return sustainedSeconds }
        return sustainedChoices.contains(stored) ? stored : sustainedSeconds
    }

    /// A wait of this gate's own. Nil means the one chosen in Settings, read
    /// as each reading arrives so a change applies without a relaunch.
    var holdFor: TimeInterval?

    private var heldSince: TimeInterval?
    private var lastReadingAt: TimeInterval?

    /// `readAt` is when the metric was actually read. The monitor keeps
    /// serving the last reading in between reads, and counting those repeats
    /// would let one burst age into an alert on its own. It comes from the
    /// system uptime clock, which stops while the Mac sleeps, so a sleep in
    /// the middle cannot pass for a long sustained stretch either.
    mutating func shouldAlert(reading: Double?,
                              threshold: Double,
                              readAt: TimeInterval?) -> Bool {
        guard let reading, let readAt, reading >= threshold else {
            reset()
            return false
        }
        guard readAt != lastReadingAt else { return false }
        lastReadingAt = readAt
        guard let since = heldSince else {
            heldSince = readAt
            return false
        }
        return readAt - since >= (holdFor ?? Self.storedSustainedSeconds())
    }

    mutating func reset() {
        heldSince = nil
        lastReadingAt = nil
    }
}
