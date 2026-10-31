import Darwin
import Foundation

/// Gives memory the app has freed back to the system. The allocator keeps
/// freed pages for reuse, so a busy moment (launch building every surface,
/// Settings open on a long page) leaves the footprint at its high-water mark
/// long after the work is done. One pass returns those pages; it runs off
/// the main thread, a moment after the work, never on a timer.
enum MemoryRelief {
    private static var pending: DispatchWorkItem?

    /// Asks for one pass after `delay` seconds; asking again before then
    /// moves it later, so a burst of closes costs one pass.
    static func soon(after delay: TimeInterval = 2) {
        pending?.cancel()
        let work = DispatchWorkItem {
            DispatchQueue.global(qos: .utility).async { _ = malloc_zone_pressure_relief(nil, 0) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
