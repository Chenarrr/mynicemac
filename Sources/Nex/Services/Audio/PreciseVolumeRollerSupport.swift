
import Foundation

enum PreciseVolumeRollerDirection: Equatable {
    case up, down
}

struct PreciseVolumeRollerGate {
    var minimumSpacing: TimeInterval = 0.03
    var reversalWindow: TimeInterval = 0.30
    var reversalConfirmations = 2

    private var lastAcceptedAt: TimeInterval?
    private var lastDirection: PreciseVolumeRollerDirection?
    private var reversalDirection: PreciseVolumeRollerDirection?
    private var reversalCount = 0

    mutating func reset() {
        lastAcceptedAt = nil
        lastDirection = nil
        reversalDirection = nil
        reversalCount = 0
    }

    mutating func accepts(_ direction: PreciseVolumeRollerDirection,
                          at time: TimeInterval) -> Bool {
        if let lastAcceptedAt, time - lastAcceptedAt <= minimumSpacing {
            return false
        }

        if let lastDirection, direction != lastDirection,
           let lastAcceptedAt, time - lastAcceptedAt < reversalWindow {
            if reversalDirection == direction {
                reversalCount += 1
            } else {
                reversalDirection = direction
                reversalCount = 1
            }
            guard reversalCount > reversalConfirmations else { return false }
        } else {
            reversalDirection = nil
            reversalCount = 0
        }

        lastDirection = direction
        lastAcceptedAt = time
        reversalDirection = nil
        reversalCount = 0
        return true
    }
}

enum PreciseVolumeMediaKey: Int32 {
    case volumeUp = 0
    case volumeDown = 1
    case mute = 7
    case play = 16

    var rollerDirection: PreciseVolumeRollerDirection? {
        switch self {
        case .volumeUp: return .up
        case .volumeDown: return .down
        case .mute, .play: return nil
        }
    }
}

/// The volume keys as the notch answers them: the system's sixteen steps, or
/// sixty-four with Shift and Option held, each landing on the step's grid so
/// a level set elsewhere snaps back in line on the next press.
enum VolumeKeyStep {
    static func stepped(_ level: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        let position = min(1, max(0, level)) * steps
        let next = up ? floor(position + 0.001) + 1 : ceil(position - 0.001) - 1
        return min(1, max(0, next / steps))
    }

    /// A media key's code, whether it went down, and whether it is the
    /// keyboard repeating it while held.
    static func press(data1: Int) -> (key: PreciseVolumeMediaKey, isDown: Bool, isRepeat: Bool)? {
        guard let key = PreciseVolumeMediaKey(rawValue: Int32((data1 >> 16) & 0xffff)), key != .play else { return nil }
        let state = (data1 >> 8) & 0xff
        guard state == 0x0a || state == 0x0b else { return nil }
        return (key, state == 0x0a, data1 & 1 == 1)
    }
}
