import AppKit
import os

/// How long a surface takes from the request to its first drawn frame,
/// logged against a budget so a slow open shows up in Console:
/// `log stream --predicate 'subsystem == "com.nex.speed"'`.
enum NexSpeed {
    private static let log = Logger(subsystem: "com.nex.speed", category: "open")

    /// When `main` began, for the launch reading.
    nonisolated(unsafe) static var processStarted: CFTimeInterval = 0

    /// From the process starting to the first frame with the menu bar icon,
    /// logged against a budget like any surface.
    static func measureLaunch(budgetMS: Double) {
        let start = processStarted
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            let ms = (CACurrentMediaTime() - start) * 1000
            log.notice("launch \(ms, format: .fixed(precision: 1)) ms, budget \(budgetMS, format: .fixed(precision: 0)) ms")
        }
        CATransaction.commit()
    }

    /// Call where the surface is asked for; the reading lands once the
    /// frame this run loop builds is committed.
    static func measure(_ name: String, budgetMS: Double) {
        let start = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            let ms = (CACurrentMediaTime() - start) * 1000
            if ms > budgetMS {
                log.notice("\(name, privacy: .public) took \(ms, format: .fixed(precision: 1)) ms, budget \(budgetMS, format: .fixed(precision: 0)) ms")
            } else {
                log.debug("\(name, privacy: .public) \(ms, format: .fixed(precision: 1)) ms")
            }
        }
        CATransaction.commit()
    }
}
