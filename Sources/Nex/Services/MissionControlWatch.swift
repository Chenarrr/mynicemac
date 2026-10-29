import AppKit
import ApplicationServices
import os

/// Mission Control and App Exposé opening and closing, so the windows Nex
/// keeps above everything can step out of their way.
///
/// Opening is told by the window server's own notice (read through SkyLight
/// at runtime, so a macOS without it simply goes without) and by the Dock's
/// accessibility notices, which macOS 26 and earlier post; whichever comes
/// first wins. Closing is read from the screen instead of the Dock's exit
/// notice, which a trackpad swipe sends while Mission Control stays open:
/// exactly while it shows, the Dock owns a surface at window layer 18 (on
/// macOS 27, WindowManager at layer 19). That is looked for ten times a
/// second, and only while Mission Control is open.
@MainActor
final class MissionControlWatch {
    static let shared = MissionControlWatch()

    private(set) var isActive = false
    private static let log = Logger(subsystem: "com.nex.app", category: "mission-control")
    private var listeners: [(Bool) -> Void] = []
    private var observer: AXObserver?
    private var poll: Timer?
    /// Polls since opening without the surface showing up, and polls in a
    /// row without it once it has.
    private var waited = 0
    private var misses = 0
    private var seen = false
    private var started = false

    private init() {}

    func onChange(_ listener: @escaping (Bool) -> Void) {
        listeners.append(listener)
        guard !started else { return }
        started = true
        listenToWindowServer()
        observeDock()
        // The Dock restarts now and then; its notices come from the new one.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { note in
            guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier == "com.apple.dock" else { return }
            MainActor.assumeIsolated { MissionControlWatch.shared.observeDock() }
        }
    }

    private func opened(by source: StaticString) {
        waited = 0
        misses = 0
        seen = false
        if !isActive {
            Self.log.log("opened (\(source, privacy: .public))")
            isActive = true
            listeners.forEach { $0(true) }
        }
        guard poll == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { MissionControlWatch.shared.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    private func check() {
        if Self.surfaceShows() {
            seen = true
            misses = 0
            return
        }
        // A notice with no Mission Control behind it lets go after a second;
        // a real one gone stays gone for a couple of looks before it counts.
        waited += 1
        misses += 1
        guard seen ? misses >= 2 : waited >= 10 else { return }
        poll?.invalidate()
        poll = nil
        Self.log.log("closed (\(self.seen ? "surface gone" : "no surface", privacy: .public))")
        isActive = false
        listeners.forEach { $0(false) }
    }

    private static func surfaceShows() -> Bool {
        let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first?
            .processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        return list.contains { window in
            let pid = window[kCGWindowOwnerPID as String] as? pid_t
            let layer = window[kCGWindowLayer as String] as? Int
            return (pid == dock && layer == 18) || (pid == manager && layer == 19)
        }
    }

    private func observeDock() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        observer = nil
        guard AXIsProcessTrusted(),
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?
                .processIdentifier else { return }
        let callback: AXObserverCallback = { _, _, notification, _ in
            let exit = (notification as String) == "AXExposeExit"
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let watch = MissionControlWatch.shared
                    // Exit is only a hint; the screen says when it is over.
                    if !exit { watch.opened(by: "dock") }
                }
            }
        }
        var created: AXObserver?
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        let dock = AXUIElementCreateApplication(pid)
        for name in ["AXExposeShowAllWindows", "AXExposeShowFrontWindows", "AXExposeExit"] {
            AXObserverAddNotification(created, dock, name as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        observer = created
    }

    /// The window server's notice 1204, sent as Mission Control starts.
    private func listenToWindowServer() {
        typealias Handler = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void
        typealias Register = @convention(c) (Int32, Handler, UInt32, UnsafeMutableRawPointer?) -> Int32
        typealias Connection = @convention(c) () -> Int32
        let all = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connection = dlsym(all, "SLSMainConnectionID") ?? dlsym(all, "CGSMainConnectionID"),
              let register = dlsym(all, "SLSRegisterConnectionNotifyProc") ?? dlsym(all, "CGSRegisterConnectionNotifyProc")
        else { return }
        let handler: Handler = { _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { MissionControlWatch.shared.opened(by: "window server") } }
        }
        _ = unsafeBitCast(register, to: Register.self)(unsafeBitCast(connection, to: Connection.self)(), handler, 1204, nil)
    }
}
