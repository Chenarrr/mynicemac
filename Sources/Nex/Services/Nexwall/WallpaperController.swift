import AVFoundation
import Cocoa
import OSLog
import IOKit.ps

/// Owns every window, player and AppKit notification. The only part of Nexwall that
/// needs a real screen.
///
/// Display changes are applied *incrementally*: attaching a monitor builds one window and
/// leaves the others playing, so nothing flickers or restarts.
@MainActor
final class WallpaperController {
    /// Diagnostics: `log stream --predicate 'subsystem == "krd.nexdev.nexwall"'`,
    /// or `~/Library/Logs/Nexwall.log`, or the Copy Diagnostics button in Settings.
    private static func debug(_ message: String) { Log.write(message) }

    /// Injected by `AppModel`: which file belongs on this display, and whether it moves.
    var resolve: (DisplayTarget) -> (url: URL, kind: MediaKind)? = { _ in nil }
    var rules = PlaybackRules()

    /// Short status per display, mirrored into the UI.
    private(set) var statusByDisplay: [UInt32: String] = [:]
    var onStatusChange: (() -> Void)?
    /// Fired when the set of displays actually changed, so the model can fit variants.
    var onDisplaysChanged: (([DisplayTarget]) -> Void)?
    /// Fired when thermal pressure changes, so the render queue can widen or narrow.
    var onThermalChange: (() -> Void)?

    private struct Wall {
        let target: DisplayTarget
        let window: PlayerWindow
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var sourceURL: URL
    }

    private var walls: [UInt32: Wall] = [:]
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var isRunning = false
    private var debounce: Task<Void, Never>?
    private var evaluateDebounce: Task<Void, Never>?
    /// Whether each display was last told to play; a decision that does not
    /// change is not applied again.
    private var playing: [UInt32: Bool] = [:]

    // MARK: - Display enumeration

    static func currentTargets() -> [DisplayTarget] {
        NSScreen.screens.compactMap(target(for:))
    }

    /// The arrangement in pixels, for cutting one source across every screen.
    static func panoramaDisplays() -> [PanoramaDisplay] {
        NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            let scale = screen.backingScaleFactor
            return PanoramaDisplay(
                id: number.uint32Value,
                originX: Int((screen.frame.origin.x * scale).rounded()),
                originY: Int((screen.frame.origin.y * scale).rounded()),
                pixelWidth: Int((screen.frame.width * scale).rounded()),
                pixelHeight: Int((screen.frame.height * scale).rounded()))
        }
    }

    static func target(for screen: NSScreen) -> DisplayTarget? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        let scale = screen.backingScaleFactor
        return DisplayTarget(
            id: number.uint32Value,
            name: screen.localizedName,
            pixelWidth: Int((screen.frame.width * scale).rounded()),
            pixelHeight: Int((screen.frame.height * scale).rounded()),
            // Headroom above 1.0 is what "this panel can show HDR" means to AppKit.
            supportsHDR: screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1.0
        )
    }

    private static func screen(for id: UInt32) -> NSScreen? {
        NSScreen.screens.first {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            return ($0.deviceDescription[key] as? NSNumber)?.uint32Value == id
        }
    }

    // MARK: - Lifecycle

    var isActive: Bool { isRunning }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        installObservers()
        sync()
    }

    func stop() {
        isRunning = false
        debounce?.cancel()
        for id in walls.keys { teardown(id) }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
        statusByDisplay.removeAll()
        onStatusChange?()
    }

    /// Full refresh of every display — used when the library changes underneath us.
    func rebuild() {
        guard isRunning else { return }
        for id in walls.keys { teardown(id) }
        sync()
    }

    /// Applies only what changed. Safe to call as often as you like.
    func sync() {
        guard isRunning else { return }

        let current = Self.currentTargets()
        let diff = ScreenDiff.between(existing: walls.values.map(\.target), current: current)

        Self.debug("sync: added=\(diff.added.count) removed=\(diff.removed.count) "
                   + "kept=\(diff.kept.count) running=\(isRunning)")
        for id in diff.removed { teardown(id) }
        for target in diff.added { build(target) }

        // A kept display can still need a different file — the user may have reassigned it.
        for target in diff.kept { refreshSource(of: target) }

        // Windows follow a screen that only moved in the arrangement.
        for (id, wall) in walls {
            if let screen = Self.screen(for: id), wall.window.frame != screen.frame {
                wall.window.setFrame(screen.frame, display: true)
            }
        }

        onStatusChange?()
        if !diff.isEmpty { onDisplaysChanged?(current) }
    }

    func apply(rules newRules: PlaybackRules) {
        rules = newRules
        evaluateAll()
    }

    // MARK: - Building and tearing down one display

    private func build(_ target: DisplayTarget) {
        guard let screen = Self.screen(for: target.id) else { return }
        guard let media = resolve(target) else {
            Self.debug("build \(target.id): resolve returned nil")
            statusByDisplay[target.id] = "Nothing set"
            return
        }
        guard FileManager.default.fileExists(atPath: media.url.path) else {
            Self.debug("build \(target.id): missing file \(media.url.path)")
            statusByDisplay[target.id] = "Nothing set"
            return
        }
        Self.debug("build \(target.id): \(media.kind.rawValue) \(media.url.lastPathComponent)")

        let window = PlayerWindow(screen: screen, displayID: target.id, hdr: target.supportsHDR)
        var wall = Wall(target: target, window: window, sourceURL: media.url)

        switch media.kind {
        case .image:
            window.playerView.showStill(media.url)
            statusByDisplay[target.id] = "Image"
        case .video:
            let (player, looper) = Self.makePlayer(for: media.url)
            window.playerView.showVideo(player)
            wall.player = player
            wall.looper = looper
        }

        window.orderBack(nil)
        walls[target.id] = wall
        if media.kind == .video { startWhenReady(target.id) }
    }

    private func teardown(_ id: UInt32) {
        guard let wall = walls[id] else { return }
        wall.window.playerView.clear()
        wall.window.orderOut(nil)
        walls[id] = nil
        playing[id] = nil
        statusByDisplay[id] = nil
    }

    /// Swaps the file on a display in place, without rebuilding its window.
    private func refreshSource(of target: DisplayTarget) {
        guard var wall = walls[target.id] else {
            build(target)
            return
        }
        guard let media = resolve(target),
              FileManager.default.fileExists(atPath: media.url.path) else {
            teardown(target.id)
            statusByDisplay[target.id] = "Nothing set"
            return
        }
        guard media.url != wall.sourceURL else { return }

        switch media.kind {
        case .image:
            wall.window.playerView.showStill(media.url)
            wall.player = nil
            wall.looper = nil
            statusByDisplay[target.id] = "Image"
        case .video:
            let (player, looper) = Self.makePlayer(for: media.url)
            wall.window.playerView.showVideo(player)
            wall.player = player
            wall.looper = looper
        }
        wall.sourceURL = media.url
        walls[target.id] = wall
        if media.kind == .video { startWhenReady(target.id) }
    }

    /// The player must start **empty**.
    ///
    /// `AVPlayerLooper` owns the queue: it enqueues its own copies of the template item and
    /// keeps refilling them. Handing the same item to `AVQueuePlayer(items:)` as well makes
    /// the looper flush that queue and never refill it — `rate` stays 1.0 with zero items,
    /// so the wallpaper is a black rectangle at 0% CPU.
    private static func makePlayer(for url: URL) -> (AVQueuePlayer, AVPlayerLooper) {
        let player = AVQueuePlayer()
        player.isMuted = true
        // A wallpaper is not a film being watched: the display still sleeps
        // on its own schedule, and the screen saver still starts.
        player.preventsDisplaySleepDuringVideoPlayback = false
        // A file on this Mac never stalls; waiting to buffer only delays the
        // first frame.
        player.automaticallyWaitsToMinimizeStalling = false
        let looper = AVPlayerLooper(player: player,
                                    templateItem: AVPlayerItem(url: url))
        return (player, looper)
    }

    // MARK: - Play / pause decisions

    private func evaluate(_ id: UInt32) {
        guard let wall = walls[id] else { return }
        guard let player = wall.player else {
            statusByDisplay[id] = "Image"
            return
        }
        let covered = !wall.window.occlusionState.contains(.visible)
        switch PlaybackPolicy.decide(rules: rules,
                                    power: Self.powerState(),
                                    isCovered: covered,
                                    thermal: ProcessInfo.processInfo.thermalState) {
        case .play:
            guard playing[id] != true || player.rate == 0 else { return }
            playing[id] = true
            player.play()
            Self.debug("play \(id): rate=\(player.rate) status=\(player.status.rawValue) "
                       + "items=\(player.items().count) "
                       + "err=\(String(describing: player.currentItem?.error))")
            statusByDisplay[id] = "Playing"
        case .pause(let reason):
            guard playing[id] != false else { return }
            playing[id] = false
            player.pause()
            Self.debug("pause \(id): \(reason)")
            statusByDisplay[id] = "Paused — \(reason)"
        }
    }

    private func evaluateAll() {
        for id in walls.keys { evaluate(id) }
        onStatusChange?()
    }

    /// `AVPlayerLooper` fills the queue asynchronously after the template item's asset
    /// loads. Calling `play()` before that leaves the player at rate 1.0 with no items and
    /// nothing on screen, so wait for the first item and start then.
    ///
    /// Waiting for `currentItem != nil` is not enough. That only says the looper enqueued
    /// something; the item still cannot draw. Pausing at that point — which is what every
    /// rule in `PlaybackRules` does, and `pauseOnBattery` is on by default — left the layer
    /// showing the *previous* wallpaper's last frame, because nothing had replaced it. The
    /// user sets a new wallpaper, the app reports it applied, and the old one stays on
    /// screen. So wait for the item to be renderable, then force one frame out before
    /// asking the policy whether to keep going.
    private func startWhenReady(_ id: UInt32) {
        Task { @MainActor [weak self] in
            for _ in 0..<120 {
                guard let self, let wall = self.walls[id], let player = wall.player else { return }
                if player.currentItem?.status == .readyToPlay {
                    await Self.presentFirstFrame(player)
                    self.evaluate(id)
                    self.onStatusChange?()
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            self?.evaluate(id)
        }
    }

    /// Puts one frame on screen without starting playback. A seek presents its target
    /// frame whatever the rate is, which is the only way a paused wallpaper shows the
    /// video the user actually chose.
    private static func presentFirstFrame(_ player: AVQueuePlayer) async {
        _ = await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: - Observers

    private func installObservers() {
        let center = NotificationCenter.default

        // macOS fires this several times while displays settle; coalesce so we rebuild once.
        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSync() }
        })

        // Only the wallpaper windows' own occlusion matters. Listening to every
        // window (the notch, the rail, the panel) flipped play and pause many
        // times a second, which is what made the video stutter.
        observers.append(center.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            guard note.object is PlayerWindow else { return }
            MainActor.assumeIsolated { self?.scheduleEvaluate() }
        })

        observers.append(center.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluateAll() }
        })

        // A wallpaper should be the first thing to yield when the machine gets hot.
        observers.append(center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.evaluateAll()
                self?.onThermalChange?()
            }
        })

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspaceObservers.append(workspace.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleSync() }
            })
        }
    }

    /// Coalesces occlusion changes: a window passing over the desktop must
    /// not pause and resume the wallpaper on every frame it moves.
    private func scheduleEvaluate() {
        evaluateDebounce?.cancel()
        evaluateDebounce = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.evaluateAll()
        }
    }

    private func scheduleSync() {
        debounce?.cancel()
        debounce = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            self?.sync()
        }
    }

    // MARK: - Power

    /// Reads AC/battery state from IOKit instead of shelling out to pmset.
    static func powerState() -> PowerState {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let first = sources.first,
              let info = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue()
                  as? [String: Any]
        else {
            return PowerState(onBattery: false, lowPowerMode: lowPower, batteryFraction: 1)
        }

        let state = info[kIOPSPowerSourceStateKey] as? String
        let capacity = info[kIOPSCurrentCapacityKey] as? Int ?? 100
        let maximum = info[kIOPSMaxCapacityKey] as? Int ?? 100

        return PowerState(onBattery: state == kIOPSBatteryPowerValue,
                          lowPowerMode: lowPower,
                          batteryFraction: maximum > 0 ? Double(capacity) / Double(maximum) : 1)
    }
}
