import AppKit
import QuartzCore

/// Nexfold: as the lid closes, the built-in display appears to hinge
/// forward over a desktop that never moves, blurring and darkening with the
/// real hinge angle. Watches the sensor, keeps a fresh screenshot ready as
/// the lid nears the start angle, puts the picture up the moment it
/// crosses, and drives it every frame until the lid reopens far enough.
///
/// Ported from LidFold (MIT). The pure geometry, curve, spring and state
/// machine live beside this file; this class is the only thing that touches
/// the sensor, the screen and the window.
@MainActor
final class NexfoldService: ObservableObject {
    static let shared = NexfoldService()

    enum Status: Equatable {
        case noSensor
        case needsPermission
        case ready
        case off
    }

    /// The live hinge angle, for Settings to show.
    @Published private(set) var angle: Double = 0
    @Published private(set) var isActive = false
    @Published private(set) var sensorAvailable = false

    var status: Status {
        if !sensorAvailable { return .noSensor }
        if !Self.screenRecordingGranted { return .needsPermission }
        return Self.isEnabled ? .ready : .off
    }

    /// The three knobs on the Desktop page, read fresh each time so a
    /// slider moving mid-fold changes the next frame.
    static var effect: FoldAppearanceModel {
        let defaults = UserDefaults.standard
        var model = FoldAppearanceModel()
        model.startAngle = defaults.double(forKey: DefaultsKey.nexfoldStartAngle)
        model.blurRadius = defaults.double(forKey: DefaultsKey.nexfoldFrost)
        model.dimAmount = defaults.double(forKey: DefaultsKey.nexfoldDarkness)
        return model
    }

    private static var isEnabled: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.nexfoldEnabled) }
    private static var screenRecordingGranted: Bool { CGPreflightScreenCaptureAccess() }

    private var monitor: HingeAngleMonitor?
    private let capture = NexfoldScreenCaptureService()
    private let overlay = FoldOverlayWindow()
    private var decider = FoldDecider(startAngle: 92)
    private var spring = DampedSpring(frequency: 11)
    private var displayLink: CADisplayLink?
    private var lastFrameTime: CFTimeInterval = 0
    private var captureTimer: Timer?
    private var captureInFlight = false
    private var isSuspended = false
    private var isPreviewing = false
    private var drewSettledFrame = false
    private var observers: [NSObjectProtocol] = []
    private var running = false

    private init() {}

    // MARK: Lifecycle

    /// The one entry point the feature runtime and Settings call. Installed
    /// and switched on starts the sensor; anything else tears it all down,
    /// so an uninstalled feature polls nothing.
    func syncWithPreferences() {
        guard AppFeature.nexfold.isAvailable, Self.isEnabled else { return stop() }
        start()
    }

    private func start() {
        guard !running else { return }
        running = true
        // Opening the HID device is the only cost of probing; do it once.
        let monitor = HingeAngleMonitor()
        self.monitor = monitor
        sensorAvailable = monitor.isAvailable
        overlay.warmUp()
        observeSystemSleep()
        guard sensorAvailable else { return }
        monitor.onSample = { [weak self] tracker, time in self?.handle(tracker: tracker, at: time) }
        monitor.start()
        angle = monitor.tracker.angle
        syncBuiltInScreen()
        // ScreenCaptureKit's own APIs trigger the system permission prompt
        // the moment they're called — only touch them once permission is
        // already granted, so launching the app never asks on its own.
        if Self.screenRecordingGranted {
            Task { await capture.warm() }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        monitor?.stop()
        monitor = nil
        stopDisplayLink()
        overlay.dismiss(animated: false)
        stopWarming()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        observers = []
        isActive = false
        isPreviewing = false
        parked = false
        decider.forceIdle()
    }

    /// The built-in screen is the one that folds. With the lid shut and only
    /// other displays in use there is nothing to fold, so the sensor rests
    /// until the built-in screen is back.
    private var parked = false

    private static var builtInScreenIsOn: Bool {
        NSScreen.screens.contains { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number.map { CGDisplayIsBuiltin($0.uint32Value) != 0 } ?? false
        }
    }

    private func syncBuiltInScreen() {
        guard running, sensorAvailable, !isSuspended else { return }
        let park = !Self.builtInScreenIsOn
        guard park != parked else { return }
        parked = park
        if park { monitor?.stop() } else { monitor?.start() }
    }

    /// Plays one close-and-reopen without the lid actually moving.
    func preview() {
        guard running, let monitor, !isActive, Self.screenRecordingGranted else { return }
        let startAngle = Self.effect.startAngle
        let sweep = SimulatedFoldSweep(
            startedAt: CACurrentMediaTime() + 0.05,
            openAngle: min(startAngle + 30, 135),
            closedAngle: max(startAngle - FoldPhysicsConstants.span * 1.1, 8)
        )
        isPreviewing = true
        monitor.override = { time in sweep.angle(at: time) }
        monitor.setRate(.active)
        decider.forceIdle()
    }

    // MARK: Sampling

    private func handle(tracker: HingeAngleTracker, at time: CFTimeInterval) {
        guard !isSuspended else { return }
        angle = tracker.angle

        guard let monitor else { return }
        if isPreviewing, monitor.override == nil {
            isPreviewing = false
            monitor.resetBaseline()
            decider.forceIdle()
            endFold()
            return
        }

        decider.startAngle = Self.effect.startAngle
        let previousPhase = decider.phase
        let phase = decider.update(tracker: tracker, enabled: Self.isEnabled, time: time)

        switch (previousPhase, phase) {
        case (_, .active) where !isActive:
            beginFold()
        case (.active, .idle), (.active, .armed):
            endFold()
        case (_, .armed):
            startWarming()
        case (.armed, .idle):
            stopWarming()
        default:
            break
        }
        if isActive, !overlay.isVisible, !captureInFlight {
            present()
        }
        if isActive, overlay.isVisible, displayLink == nil {
            startDisplayLink()
        }

        let farFromStart = angle > Self.effect.startAngle + 40
        monitor.setRate(isPreviewing || isActive || phase == .armed ? .active : (farFromStart ? .resting : .idle))
    }

    // MARK: Warm-up

    /// While the lid is approaching the start angle, keep a fresh
    /// screenshot on hand so the fold can appear the instant it triggers.
    private func startWarming() {
        guard Self.screenRecordingGranted, captureTimer == nil else { return }
        Task { _ = await capture.capture() }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { _ = await self.capture.capture() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        captureTimer = timer
    }

    private func stopWarming() {
        captureTimer?.invalidate()
        captureTimer = nil
        capture.discard()
    }

    // MARK: Fold

    private func beginFold() {
        guard Self.screenRecordingGranted else {
            decider.forceIdle()
            return
        }
        isActive = true
        drewSettledFrame = false
        // Ease in from the start angle, so a lid already past it doesn't pop.
        spring.snap(to: max(monitor?.tracker.angle ?? Self.effect.startAngle, Self.effect.startAngle))
        captureTimer?.invalidate()
        captureTimer = nil
        present()
    }

    private func endFold() {
        guard isActive else { return }
        isActive = false
        stopDisplayLink()
        overlay.dismiss(animated: true)
        capture.discard()
    }

    /// Hands the still to the overlay, or ends this fold if there is no
    /// built-in screen, no Metal, or the capture failed. Without that the
    /// sample loop would call back in here every 20 ms until the lid
    /// reopens, rebuilding the capture filter each time.
    private func present() {
        guard let screen = NSScreen.builtIn, overlay.warmUp() else { return endFold() }
        if let image = capture.image {
            show(image, on: screen)
            return
        }
        captureInFlight = true
        Task { [weak self] in
            guard let self else { return }
            let image = await self.capture.capture()
            self.captureInFlight = false
            guard self.isActive, !self.overlay.isVisible else { return }
            guard let image, let screen = NSScreen.builtIn else { return self.endFold() }
            self.show(image, on: screen)
        }
    }

    private func show(_ image: CGImage, on screen: NSScreen) {
        overlay.show(image, on: screen) { [weak self] in self?.startDisplayLink() }
        // The overlay owns the picture from here; the full-size still has no
        // reason to stay resident for the rest of the fold.
        capture.discard()
    }

    // MARK: Frame loop

    private func startDisplayLink() {
        stopDisplayLink()
        guard let window = overlay.hostWindow else { return }
        let link = window.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        lastFrameTime = CACurrentMediaTime()
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastFrameTime, 1.0 / 240), 1.0 / 20)
        lastFrameTime = now
        guard let monitor else { return }
        let target = monitor.tracker.extrapolatedAngle(at: now)
        let wasSettled = spring.isSettled(at: target, tolerance: 0.02)
        spring.advance(toward: target, dt: dt)
        // A lid held perfectly still needs no more redraws.
        if wasSettled, spring.isSettled(at: target, tolerance: 0.02), drewSettledFrame { return }
        drewSettledFrame = spring.isSettled(at: target, tolerance: 0.02)
        overlay.render(FrameParameters.make(angle: spring.value, screenSize: overlay.screenSize, settings: Self.effect))
    }

    // MARK: System sleep

    private func observeSystemSleep() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspend() }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isActive { self.endFold() }
                self.capture.invalidateFilter()
                self.syncBuiltInScreen()
            }
        })
    }

    private func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        stopDisplayLink()
        overlay.dismiss(animated: false)
        stopWarming()
        monitor?.override = nil
        isPreviewing = false
        isActive = false
        captureInFlight = false
        decider.forceIdle()
    }

    private func resume() {
        guard isSuspended else { return }
        isSuspended = false
        guard !parked else { return }
        monitor?.resetBaseline()
        monitor?.setRate(.idle)
    }
}
