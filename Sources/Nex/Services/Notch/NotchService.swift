import AppKit
import Combine
import AudioToolbox
import CoreAudio
import EventKit
import SwiftUI

/// The notch as a control centre: a black island drawn over the camera
/// housing that opens on hover into a row of modules (media, calendar,
/// shelf, clipboard, system, focus timer, Claude), and carries live
/// activities while closed.
///
/// At rest it costs nothing but a tracking area: the big panel ignores the
/// mouse until the small hit window under the notch is entered, and the
/// Now Playing poll only runs while something is shown that needs it.
@MainActor
final class NotchService: ObservableObject {
    static let shared = NotchService()

    @Published private(set) var isExpanded = false
    /// The open notch's pages, a run loop turn behind `isExpanded`: the
    /// shape starts to open in one frame, and the heavier pages are built
    /// while it is already on its way.
    @Published private(set) var showsContent = false
    /// Opened by a click, or kept open with a click on the pet: the pointer
    /// leaving and clicks elsewhere leave it open. The pet, Esc or the notch's
    /// own click let it go.
    @Published private(set) var isPinned = false
    /// Pinned because Claude Code asked for permission; answering lets go.
    private var pinnedForApproval = false
    @Published var activeModule: NotchModule = .home
    /// Which way the last page change went along the tabs: 1 forward, -1
    /// back. The new page slides in from that side.
    @Published private(set) var pageDirection: CGFloat = 1
    /// The pointer is on the closed notch and it is about to open (or, set
    /// to open on a click, waiting for one): the notch swells a little to
    /// say so, the way a button answers a finger before it is pressed.
    @Published private(set) var isAnticipating = false
    @Published private(set) var geometry: NotchGeometry?
    @Published private(set) var nowPlaying: RadialNowPlayingSnapshot?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var calendarAccess: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var focus: NotchFocusState
    /// Bumped on every preference change, so the views re-read defaults.
    @Published private(set) var preferencesRevision = 0
    /// True while a drag is over the notch.
    @Published private(set) var isDropTargeted = false
    /// A volume or brightness change, shown beside the camera for a moment.
    @Published private(set) var hud: NotchHUD?
    /// Offscreen renders only: the closed notch as if this were running.
    private var snapshotActivity: NotchActivityKind?

    private var panel: NotchPanel?
    /// The panel's black body and the mask over its content, both moved by
    /// the window server; synced once per run loop turn after any change.
    private var surface: NotchSurfaceView?
    /// The page's view, faded in Core Animation as the notch opens and closes.
    private var contentHost: NSView?
    private var surfaceWatch: AnyCancellable?
    private var surfaceSyncQueued = false
    private var tracking: NotchTrackingView?
    /// When a tab was last picked: the page under it may have just shrunk
    /// away from the pointer, which should not close the notch.
    private var selectedAt = Date.distantPast
    private var hitWindow: NotchHitWindow?
    /// One more hover spot per extra display, when the notch is on all of
    /// them; the panel moves to whichever is hovered.
    private var extraHits: [NotchHitWindow] = []
    private var extraGeometries: [NotchGeometry] = []
    /// The closed notch drawn on every display when the notch is on all of
    /// them. Each draws nothing while the panel itself is on its screen.
    private var mirrors: [NotchPanel] = []
    /// The displays the windows above were made for; they are only made again
    /// when that changes, not on every close.
    private var extraSignature = ""
    /// The screen the notch lives on; it visits others for a hover there or a
    /// level shown where the person is working, and comes back after.
    private var homeFrame: CGRect?
    private var collapseWork: DispatchWorkItem?
    private var expandWork: DispatchWorkItem?
    private var mediaTimer: Timer?
    private var focusTimer: Timer?
    private var outsideClickMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var activityWatch: AnyCancellable?
    private var distributedObservers: [NSObjectProtocol] = []
    private let eventStore = EKEventStore()
    private var lastArtworkData: Data?
    private var keyMonitor: Any?
    private var hudWork: DispatchWorkItem?
    private let volumeWatcher = NotchVolumeWatcher()
    private let eventQueue = DispatchQueue(label: "com.nex.notch-events", qos: .userInitiated)

    private init() {
        let defaults = UserDefaults.standard
        focus = NotchFocusState(
            endsAt: defaults.object(forKey: DefaultsKey.notchFocusEndsAt) as? Date,
            minutes: max(1, defaults.integer(forKey: DefaultsKey.notchFocusMinutes)),
            sessionsToday: defaults.integer(forKey: DefaultsKey.notchFocusSessionsToday),
            lastSessionDay: defaults.string(forKey: DefaultsKey.notchFocusLastDay) ?? "",
            streak: defaults.integer(forKey: DefaultsKey.notchFocusStreak))
        MissionControlWatch.shared.onChange { [weak self] active in self?.missionControl(active) }
    }

    /// Mission Control and App Exposé: the notch fades out of their way as
    /// they open, on every display, and fades back as they close.
    private func missionControl(_ active: Bool) {
        guard let panel else { return }
        if active, isExpanded { collapse(animated: false) }
        (extraHits + [hitWindow].compactMap { $0 }).forEach { $0.ignoresMouseEvents = active }
        let instant = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || AppAppearanceController.shared.motion == .off
        NSAnimationContext.runAnimationGroup { context in
            context.duration = instant ? 0 : active ? 0.18 : 0.3
            context.timingFunction = CAMediaTimingFunction(name: active ? .easeOut : .easeInEaseOut)
            ([panel] + mirrors).forEach { $0.animator().alphaValue = active ? 0 : 1 }
        }
    }

    // MARK: - Preferences

    var isEnabled: Bool {
        AppFeature.notch.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.notchEnabled)
    }

    var background: NotchBackground {
        NotchBackground(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.notchBackground) ?? "") ?? .auto
    }

    var modules: [NotchModule] {
        let defaults = UserDefaults.standard
        let hidden = NotchModuleOrder.hidden(defaults.string(forKey: DefaultsKey.notchHiddenModules))
        return NotchModuleOrder.decode(defaults.string(forKey: DefaultsKey.notchModuleOrder))
            .filter { !hidden.contains($0) && $0.isAvailable }
    }

    var openTrigger: NotchOpenTrigger {
        NotchOpenTrigger(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.notchOpenTrigger) ?? "") ?? .hover
    }

    private var activityOrder: [NotchActivityKind] { NotchActivityKind.order() }

    var showsMusicActivity: Bool { activityOrder.contains(.music) }

    private func isRunning(_ kind: NotchActivityKind) -> Bool {
        switch kind {
        case .hud: hud != nil
        case .focus: focus.endsAt.map { $0 > Date() } ?? false
        case .music: isPlaying && nowPlaying != nil
        // Only what is installed is asked: a removed feature stays asleep.
        case .recording: AppFeature.screenRecorder.isAvailable && ScreenRecorderService.shared.isRecording
        case .keepAwake: AppFeature.keepAwake.isAvailable && KeepAwakeManager.shared.isActive
        case .agents: AgentBridge.shared.isEnabled
            && AgentBridge.shared.sessions.contains { $0.state == .working || $0.state == .needsYou }
        }
    }

    private var focusRunning: Bool { isRunning(.focus) }

    /// The activity the closed notch shows: a level change, else the first
    /// one running in the person's order.
    var closedActivity: NotchActivityKind? {
        if hud != nil { return .hud }
        if let snapshotActivity { return snapshotActivity }
        return activityOrder.first(where: isRunning)
    }

    /// Swipes on the closed notch: sideways skips a track, down opens it.
    private func swiped(_ direction: Int) {
        guard UserDefaults.standard.object(forKey: DefaultsKey.notchGestures) as? Bool ?? true else { return }
        NexHaptic.tap()
        switch direction {
        case 0: expand()
        case let step: media(step < 0 ? .previousTrack : .nextTrack)
        }
    }

    /// A click on the closed notch, as the person set it: any Nex action,
    /// or one of the three it offered before.
    /// Right-click on the closed notch: the short way to change it, or to
    /// take it out of Nex altogether.
    private func closedMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Open") { [weak self] in self?.expand(pinned: true) })
        menu.addItem(ClosureMenuItem("Notch Settings…") {
            SettingsRouter.shared.page = .notch
            appDelegate()?.openSettingsWindow()
        })
        if AppFeature.pet.isAvailable {
            let shown = UserDefaults.standard.object(forKey: DefaultsKey.petEnabled) as? Bool ?? true
            menu.addItem(ClosureMenuItem(shown ? "Hide Your Pet in the Notch" : "Show Your Pet in the Notch") { [weak self] in
                UserDefaults.standard.set(!shown, forKey: DefaultsKey.petEnabled)
                self?.syncWithPreferences()
            })
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Remove the Notch") { FeatureRuntime.shared.setAvailable(.notch, false) })
        return menu
    }

    /// A press held on the closed notch: the wheel when it is installed,
    /// else the notch, kept open.
    private func longPressed() {
        NexHaptic.tap()
        if AppFeature.radialMenu.isAvailable {
            RadialMenuService.shared.presentPreview()
        } else {
            expand(pinned: true)
        }
    }

    func closedClick() {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.notchClosedClick) ?? ""
        if let command = NexCommand(rawValue: raw) { return command.run() }
        switch NotchClosedClick(rawValue: raw) ?? .open {
        // A click means "I want this open": it stays until let go.
        case .open: expand(pinned: true)
        case .playPause: media(.playPause)
        case .focus: focusRunning ? stopFocus() : startFocus()
        }
    }

    /// The closed notch only grows for an activity when there is one, or
    /// for the pet, who rests there whenever it is installed and wanted.
    var hasLiveActivity: Bool {
        closedActivity != nil || petRests || idleLeft != nil || idleRight != nil
    }

    var petRests: Bool {
        AppFeature.pet.isAvailable && (UserDefaults.standard.object(forKey: DefaultsKey.petEnabled) as? Bool ?? true)
    }

    /// What sits beside the camera while nothing runs, if the person picked
    /// anything: a clock, the battery, any ring.
    var idleLeft: RingGauge? { Self.idleGauge(DefaultsKey.notchIdleLeft) }
    var idleRight: RingGauge? { Self.idleGauge(DefaultsKey.notchIdleRight) }

    private static func idleGauge(_ key: String) -> RingGauge? {
        RingGauge(rawValue: UserDefaults.standard.string(forKey: key) ?? "").flatMap { $0.isAvailable ? $0 : nil }
    }

    /// How far each side of the closed notch reaches out: as far as what it
    /// shows needs, so words and times are never cut short.
    var wingWidth: CGFloat {
        guard hasLiveActivity else { return 0 }
        switch closedActivity {
        case nil:
            let gauges = idleRight != nil || (idleLeft != nil && !petRests)
            return gauges ? NotchMetrics.idleWing : NotchMetrics.activityWing
        case .hud:
            // A device's battery ring sits beside its name.
            if let text = hud?.text, hud?.until == nil { return Self.wing(for: text) + (hud?.battery != nil ? 24 : 0) }
            return NotchMetrics.hudWing
        case .agents: return NotchMetrics.activityWing
        case .music:
            let title = UserDefaults.standard.string(forKey: DefaultsKey.notchMusicRight) == NotchMusicRight.title.rawValue
            return title ? NotchMetrics.noteWing : NotchMetrics.activityWing
        case .focus, .recording, .keepAwake: return NotchMetrics.timeWing
        }
    }

    /// The open notch's size for the page on show: the page's own, grown or
    /// shrunk to what it holds, never past the size set in Settings. With
    /// pages fitted off, every page is that size.
    var openSize: CGSize {
        let limit = NotchMetrics.expandedSize
        guard UserDefaults.standard.bool(forKey: DefaultsKey.notchFitPages) else { return limit }
        var size = activeModule.naturalSize
        switch activeModule {
        case .home:
            let cards = NotchHomeCard.decode(UserDefaults.standard.string(forKey: DefaultsKey.notchHomeCards))
            size.width = cards.reduce(52 + 40) { $0 + $1.minWidth } + CGFloat(max(0, cards.count - 1)) * 22
        case .shelf:
            let count = ShelfService.shared.items.count
            if count > 0 { size.width = 52 + CGFloat(count) * 82 }
        case .clipboard:
            // Two clips to a row; up to three rows before it scrolls.
            let rows = max(1, min(3, (ClipboardHistoryService.shared.entries.count + 1) / 2))
            size.height = 112 + CGFloat(rows) * 62
        case .agents:
            if AgentBridge.shared.approvals.isEmpty { size = CGSize(width: 560, height: 200) }
        default:
            break
        }
        return CGSize(width: min(max(size.width, 460), limit.width), height: min(max(size.height, 160), limit.height))
    }

    /// The height a page gets under the camera's row.
    var contentHeight: CGFloat { openSize.height - 54 }

    /// Where the open notch and its tab bar are, in the panel's own top-down
    /// points. Only this part counts as inside; the rest of the panel is
    /// see-through and lets the pointer go.
    func setVisibleFrame(_ frame: CGRect) {
        guard let tracking, frame.width > 0 else { return }
        let height = tracking.bounds.height
        tracking.activeRect = CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
            .insetBy(dx: -4, dy: -4)
    }

    /// The visible notch on screen, for checks against the pointer.
    private var visibleScreenFrame: CGRect? {
        guard let panel else { return nil }
        guard let rect = tracking?.activeRect else { return panel.frame }
        return rect.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
    }

    /// The pointer left the open notch. Right after a tab is picked the page
    /// may have shrunk out from under it; look again a moment later instead.
    private func pointerLeft() {
        guard !isPinned else { return }
        let since = Date().timeIntervalSince(selectedAt)
        guard since < 1.2 else { return scheduleCollapse() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2 - since) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isExpanded, let frame = self.visibleScreenFrame,
                      !frame.contains(NSEvent.mouseLocation) else { return }
                self.scheduleCollapse()
            }
        }
    }

    /// A moment's wing: as wide as its words at the closed notch's type size,
    /// from a level bar's width up to 180 points.
    private static func wing(for text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: NexType.snapped(11) * NexType.factor, weight: .semibold)
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        return min(max(ceil(width) + 24, NotchMetrics.hudWing), 180)
    }

    func syncWithPreferences() {
        guard !RenderOnly.active else { return }
        preferencesRevision &+= 1
        guard isEnabled else {
            tearDown()
            return
        }
        if panel == nil { build() }
        reposition()
        panel?.sharingType = UserDefaults.standard.bool(forKey: DefaultsKey.notchHideInCaptures) ? .none : .readOnly
        (mirrors + extraHits).forEach { $0.sharingType = panel?.sharingType ?? .readOnly }
        syncHUDWatchers()
        syncEyeBreak()
        syncWaterReminder()
        NotchAsk.shared.syncWithPreferences(notchRunning: true)
        syncActivityWatch()
        NotchMoments.shared.sync(running: true)
        RingStore.shared.setClient("notch.idle", gauges: Set([idleLeft, idleRight].compactMap { $0 }))
        NotchDeveloper.shared.syncXcodeWatch()
        NotchScreenTime.shared.sync(enabled: modules.contains(.screenTime))
        hitWindow?.sharingType = panel?.sharingType ?? .readOnly
        scheduleMediaPolling()
        scheduleFocusTick()
    }

    /// The live activities other features bring, watched only while those
    /// features are installed, so the notch never wakes one that was removed.
    private func syncActivityWatch() {
        // Each source speaks only when what the closed notch shows changes:
        // a session's every step is the agents page's business, not this one's.
        var sources: [AnyPublisher<Void, Never>] = []
        if AppFeature.screenRecorder.isAvailable {
            sources.append(ScreenRecorderService.shared.$isRecording.removeDuplicates()
                .map { _ in () }.eraseToAnyPublisher())
        }
        if AppFeature.keepAwake.isAvailable {
            sources.append(KeepAwakeManager.shared.$isActive.removeDuplicates()
                .map { _ in () }.eraseToAnyPublisher())
        }
        if AgentBridge.shared.isEnabled {
            sources.append(AgentBridge.shared.$sessions
                .map { sessions in
                    "\(sessions.filter { $0.state == .working }.count) \(sessions.contains { $0.state == .needsYou })"
                }
                .removeDuplicates()
                .map { _ in () }.eraseToAnyPublisher())
        }
        activityWatch = Publishers.MergeMany(sources)
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                MainActor.assumeIsolated {
                    self?.objectWillChange.send()
                    self?.updateHitFrame()
                }
            }
    }

    // MARK: - Windows

    private func build() {
        let panel = NotchPanel()
        let host = NotchHostingView(rootView: AnyView(NotchRootView(panelDriven: true).environmentObject(self)))
        host.sizingOptions = []
        let container = NotchTrackingView(frame: .zero)
        container.wantsLayer = true
        container.onExit = { [weak self] in self?.pointerLeft() }
        container.onEnter = { [weak self] in self?.collapseWork?.cancel() }
        // The body under the content, and the content in a view the body's
        // outline masks: Core Animation runs both, so the notch opens and
        // closes without the app drawing a frame of it.
        let surface = NotchSurfaceView(frame: .zero)
        let clip = NSView(frame: .zero)
        clip.wantsLayer = true
        clip.layer?.mask = surface.maskLayer
        container.addSubview(surface)
        container.addSubview(clip)
        clip.addSubview(host)
        for (view, parent) in [(surface, container), (clip, container), (host, clip)] as [(NSView, NSView)] {
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
                view.topAnchor.constraint(equalTo: parent.topAnchor),
                view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            ])
        }
        self.surface = surface
        contentHost = host
        surfaceWatch = objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.surfaceSyncQueued else { return }
                self.surfaceSyncQueued = true
                DispatchQueue.main.async { MainActor.assumeIsolated { self.syncSurface() } }
            }
        }
        panel.contentView = container
        tracking = container
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        self.panel = panel

        let hit = NotchHitWindow()
        hit.hitView.onEnter = { [weak self] in
            guard let self else { return }
            // Set to open on a click, the notch still answers the pointer.
            guard self.openTrigger != .click else { return self.setAnticipating(true) }
            self.hoverBegan()
        }
        hit.hitView.onExit = { [weak self] in
            self?.expandWork?.cancel()
            self?.setAnticipating(false)
        }
        hit.hitView.onClick = { [weak self] in self?.closedClick() }
        hit.hitView.onMenu = { [weak self] in self?.closedMenu() ?? NSMenu() }
        hit.hitView.onSwipe = { [weak self] direction in self?.swiped(direction) }
        hit.hitView.onLongPress = { [weak self] in self?.longPressed() }
        hit.hitView.onDragEnter = { [weak self] in
            guard let self else { return }
            self.isDropTargeted = true
            if self.modules.contains(.shelf) { self.activeModule = .shelf }
            self.expand()
        }
        hit.orderFrontRegardless()
        hitWindow = hit

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.panel?.orderFrontRegardless(); self?.hitWindow?.orderFrontRegardless() }
        })
        // Players announce track changes; refresh at once instead of
        // waiting for the next poll.
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged",
                     "com.apple.iTunes.playerInfo"] {
            distributedObservers.append(distributed.addObserver(forName: Notification.Name(name),
                                                                object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshNowPlaying() }
            })
        }
        observers.append(center.addObserver(forName: .nexBrightnessDidChange, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let level = note.userInfo?["level"] as? Double else { return }
                // Named for the display that changed, which need not be the
                // one the level shows on.
                let id = note.userInfo?["display"] as? CGDirectDisplayID
                let name = NSScreen.screens.first { $0.displayID == id }?.localizedName
                    ?? BrightnessService.shared.displays.first { $0.id == id }?.name
                    ?? NSScreen.withMouse?.localizedName
                self?.showHUD(NotchHUD(kind: .brightness, level: level, muted: false, title: name))
            }
        })
        volumeWatcher.onChange = { [weak self] level, muted in
            MainActor.assumeIsolated {
                let name = VolumeDevice.defaultOutput()?.name
                self?.showHUD(NotchHUD(kind: .volume, level: level, muted: muted, title: name,
                                       image: NotchDeviceSymbols.output(named: name)))
            }
        }
        syncHUDWatchers()
        syncEyeBreak()
        syncActivityWatch()
        NotchDeveloper.shared.onBuildFinished = { [weak self] build in self?.showBuild(build) }
        NotchDeveloper.shared.syncXcodeWatch()
        refreshNowPlaying()
    }

    private var showsSystemHUD: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.notchSystemHUD)
    }

    /// The outline the panel's body and mask wear now, laid out exactly as
    /// NotchRootView lays out the notch, with the band the tab bar floats in.
    private func syncSurface() {
        surfaceSyncQueued = false
        guard let surface else { return }
        let defaults = UserDefaults.standard
        let notchSize = geometry?.notchRect.size ?? CGSize(width: 190, height: 32)
        let open = openSize
        let closed = CGSize(width: notchSize.width + drawnWing * 2 + anticipationGrowth.width,
                            height: notchSize.height + levelDrop + anticipationGrowth.height)
        let size = isExpanded ? open : closed
        let top = geometry?.islandInset ?? 0
        let island = top > 0
        let radius = isExpanded ? NotchMetrics.expandedCornerRadius
            : island ? notchSize.height / 2 : NotchMetrics.closedCornerRadius
        let outline = NotchOutline(width: size.width, height: size.height, bottomRadius: radius,
                                   shoulder: island ? 0 : isExpanded ? 14 : 6, top: top, topRadius: island ? radius : 0)
        let glass = (isExpanded || showsContent) && NotchBackgroundView.showsGlass(
            defaults.string(forKey: DefaultsKey.notchBackground) ?? "",
            reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        let stepsAside = geometry?.systemIsland == true && !isExpanded && !hasLiveActivity
        let shadow = defaults.object(forKey: DefaultsKey.notchShadow) as? Bool ?? true
        let panelSize = NotchMetrics.panelSize
        let bandTop = top + open.height
        let band = CGRect(x: 0, y: bandTop, width: panelSize.width,
                          height: isExpanded && NotchMetrics.floatingTabs ? max(0, panelSize.height - bandTop) : 0)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        surface.apply(outline, band: band, filled: !glass && !stepsAside,
                      shadowOpacity: isExpanded && shadow ? 0.35 : 0,
                      spring: still ? nil : AppAppearanceController.shared.motion.morphSpring)
    }

    private func syncHUDWatchers() {
        showsSystemHUD ? volumeWatcher.start() : volumeWatcher.stop()
        // The keys come to the notch, or go back to the system and its overlay.
        VolumeKeysService.shared.sync()
        PreciseVolumeRollerService.shared.syncWithPreferences()
        BrightnessService.shared.syncKeyTap()
    }

    /// How far the closed notch drops below the camera for a level: room for
    /// what is being set and a full-width bar.
    var levelDrop: CGFloat {
        guard !isExpanded, closedActivity == .hud, let hud, hud.isLevel else { return 0 }
        return NotchMetrics.levelDrop
    }

    /// How much the closed notch swells while the pointer rests on it.
    var anticipationGrowth: CGSize {
        isAnticipating && !isExpanded ? CGSize(width: 12, height: 3) : .zero
    }

    private func setAnticipating(_ on: Bool) {
        guard isAnticipating != on else { return }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || AppAppearanceController.shared.motion == .off
        isAnticipating = on && !still
    }

    /// The page fades in a beat after the shape starts to open, and out as
    /// it starts to close, in the window server like the shape itself.
    private func fadeContent(to opacity: Float, duration: CFTimeInterval, delay: CFTimeInterval = 0) {
        guard let host = contentHost, let layer = host.layer else { return }
        let motion = AppAppearanceController.shared.motion
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || motion == .off
        let from = layer.presentation()?.opacity ?? layer.opacity
        // The view's own alpha is the model value, so AppKit never puts the
        // layer back to an older one; only the move between runs in CA.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.alphaValue = CGFloat(opacity)
        CATransaction.commit()
        layer.removeAnimation(forKey: "nex.fade")
        guard !still, from != opacity else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = opacity
        let speed = motion == .fast ? 1.3 : 1
        fade.duration = duration / speed
        fade.beginTime = CACurrentMediaTime() + delay / speed
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "nex.fade")
    }

    /// A moment from outside the notch (power, a device, the calendar).
    func flash(_ hud: NotchHUD, duration: TimeInterval) { showHUD(hud, duration: duration) }

    /// Widens the closed notch with the new level for a moment. Ignored
    /// while the notch is open, where the change is visible anyway.
    private func showHUD(_ next: NotchHUD, duration: TimeInterval = 1.6) {
        let systemLevel = next.kind == .volume || next.kind == .brightness
        guard !isExpanded, !systemLevel || showsSystemHUD else { return }
        hudWork?.cancel()
        // A level stands in for the system's overlay, so it shows where that
        // would have: on the screen in use, an external monitor included,
        // whether or not the notch lives there.
        if systemLevel, let screen = NSScreen.withMouse, screen.frame != geometry?.screenFrame {
            moveFor(screen)
        }
        withAnimation(AppAppearanceController.shared.motion.spring) { hud = next }
        updateHitFrame()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                withAnimation(AppAppearanceController.shared.motion.spring) { self.hud = nil }
                self.updateHitFrame()
                self.returnHome()
            }
        }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    // MARK: - Eye break and builds

    private var eyeBreakTimer: Timer?

    /// Every few minutes the notch asks you to look 20 feet away for 20
    /// seconds, the 20-20-20 rule.
    private func syncEyeBreak() {
        eyeBreakTimer?.invalidate()
        eyeBreakTimer = nil
        guard panel != nil, UserDefaults.standard.bool(forKey: DefaultsKey.notchEyeBreak) else { return }
        let minutes = max(5, UserDefaults.standard.integer(forKey: DefaultsKey.notchEyeBreakMinutes))
        let timer = Timer(timeInterval: TimeInterval(minutes * 60), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // Nobody to remind while the Mac sits idle or locked.
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                   eventType: CGEventType(rawValue: ~0)!)
                guard let self, SessionActivity.shared.isActive, idle < 300 else { return }
                NSSound(named: "Tink")?.play()
                self.showHUD(NotchHUD(kind: .eyeBreak, text: "Look away", until: Date().addingTimeInterval(20)),
                             duration: 20)
            }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        eyeBreakTimer = timer
    }

    private var waterTimer: Timer?

    /// A nudge to drink, every so often in waking hours until the day's
    /// goal is met. Each glass logged starts the wait over.
    private func syncWaterReminder() {
        waterTimer?.invalidate()
        waterTimer = nil
        let defaults = UserDefaults.standard
        guard panel != nil, defaults.bool(forKey: DefaultsKey.notchWaterReminder) else { return }
        let minutes = max(15, defaults.integer(forKey: DefaultsKey.notchWaterMinutes))
        let timer = Timer(timeInterval: TimeInterval(minutes * 60), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                   eventType: CGEventType(rawValue: ~0)!)
                guard let self, SessionActivity.shared.isActive, idle < 300 else { return }
                let defaults = UserDefaults.standard
                let now = Date()
                let calendar = Calendar.current
                let count = NotchWaterLog.count(stored: defaults.string(forKey: DefaultsKey.notchWaterLog),
                                                today: NotchWaterLog.dayKey(now, calendar: calendar))
                let goal = max(1, defaults.integer(forKey: DefaultsKey.notchWaterGoal))
                guard NotchWaterLog.reminderDue(count: count, goal: goal,
                                                hour: calendar.component(.hour, from: now)) else { return }
                NSSound(named: "Tink")?.play()
                self.showHUD(NotchHUD(kind: .note(symbol: "drop.fill", warn: false),
                                      text: "Time for water · \(count)/\(goal)"), duration: 6)
            }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        waterTimer = timer
    }

    /// One more glass today, from the Home card.
    func drankWater() {
        let defaults = UserDefaults.standard
        let today = NotchWaterLog.dayKey(Date(), calendar: .current)
        let count = NotchWaterLog.count(stored: defaults.string(forKey: DefaultsKey.notchWaterLog), today: today)
        defaults.set(NotchWaterLog.encode(count: count + 1, day: today), forKey: DefaultsKey.notchWaterLog)
        syncWaterReminder()
    }

    /// Opens on Ask Claude with the caret in its field, from the shortcut.
    /// Pressed again while it is open there, it closes.
    func openAsk() {
        guard panel != nil else { return }
        if isExpanded, activeModule == .ask, panel?.isKeyWindow == true {
            collapse()
            return
        }
        // The shortcut is a clear ask for the page, even one taken out of the tabs.
        let defaults = UserDefaults.standard
        var hidden = NotchModuleOrder.hidden(defaults.string(forKey: DefaultsKey.notchHiddenModules))
        if hidden.remove(.ask) != nil {
            defaults.set(NotchModuleOrder.encode(NotchModuleOrder.standard.filter(hidden.contains)),
                         forKey: DefaultsKey.notchHiddenModules)
            objectWillChange.send()
        }
        if isExpanded { select(.ask) } else { activeModule = .ask }
        expand(pinned: true)
        // A non-activating panel takes the keys without taking the app in
        // front out of focus.
        panel?.makeKey()
        NotchAsk.shared.requestFocus()
    }

    private func showBuild(_ build: NotchDeveloper.XcodeBuild) {
        showHUD(NotchHUD(kind: .build(succeeded: build.succeeded),
                         text: build.succeeded ? "Built" : "\(build.errors) error\(build.errors == 1 ? "" : "s")"),
                duration: 3.5)
    }

    private func tearDown() {
        collapse(animated: false)
        mediaTimer?.invalidate()
        mediaTimer = nil
        nowPlayingWatch?.stop()
        nowPlayingWatch = nil
        focusTimer?.invalidate()
        focusTimer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        distributedObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers = []
        distributedObservers = []
        volumeWatcher.stop()
        // The keys go back to the system, and to the fine roller if it is on.
        VolumeKeysService.shared.sync()
        PreciseVolumeRollerService.shared.syncWithPreferences()
        BrightnessService.shared.syncKeyTap()
        NotchScreenTime.shared.sync(enabled: false)
        eyeBreakTimer?.invalidate()
        eyeBreakTimer = nil
        waterTimer?.invalidate()
        waterTimer = nil
        NotchAsk.shared.syncWithPreferences(notchRunning: false)
        NotchMoments.shared.sync(running: false)
        RingStore.shared.setClient("notch.idle", gauges: [])
        NotchDeveloper.shared.syncXcodeWatch()
        hudWork?.cancel()
        hud = nil
        panel?.orderOut(nil)
        hitWindow?.orderOut(nil)
        extraHits.forEach { $0.orderOut(nil) }
        mirrors.forEach { $0.orderOut(nil) }
        extraHits = []
        extraGeometries = []
        mirrors = []
        extraSignature = ""
        panel = nil
        surface = nil
        surfaceWatch = nil
        tracking = nil
        hitWindow = nil
    }

    private func reposition() {
        let choice = NotchScreenChoice(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.notchScreen) ?? "") ?? .builtIn
        guard let screen = NotchGeometry.screen(for: choice) else { return }
        let geometry = NotchGeometry.resolve(for: screen)
        self.geometry = geometry
        homeFrame = geometry.screenFrame
        panel?.setFrame(Self.panelFrame(on: geometry), display: true)
        updateHitFrame()
        syncExtraHits(primary: screen)
    }

    private static func panelFrame(on geometry: NotchGeometry) -> CGRect {
        let size = NotchMetrics.panelSize
        return CGRect(x: geometry.screenFrame.midX - size.width / 2, y: geometry.screenFrame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    private func syncExtraHits(primary: NSScreen) {
        let screens = UserDefaults.standard.bool(forKey: DefaultsKey.notchAllScreens) ? NSScreen.screens : []
        let signature = screens.map { "\($0.displayID) \($0.frame) \($0.safeAreaInsets.top)" }.joined(separator: ",")
            + "|\(primary.displayID)|\(NotchStyle.stored.rawValue)|\(NotchMetrics.panelSize)"
        guard signature != extraSignature else { return }
        extraSignature = signature
        (extraHits + mirrors).forEach { $0.orderOut(nil) }
        extraHits = []
        extraGeometries = []
        mirrors = []
        for screen in screens {
            let geometry = NotchGeometry.resolve(for: screen)
            let mirror = NotchPanel()
            let host = NotchHostingView(rootView: AnyView(NotchRootView(screen: geometry).environmentObject(self)))
            host.sizingOptions = []
            mirror.contentView = host
            mirror.ignoresMouseEvents = true
            mirror.setFrame(Self.panelFrame(on: geometry), display: false)
            mirror.sharingType = panel?.sharingType ?? .readOnly
            mirror.orderFrontRegardless()
            mirrors.append(mirror)
            guard screen.displayID != primary.displayID else { continue }
            let hit = NotchHitWindow()
            hit.hitView.onEnter = { [weak self] in self?.hover(on: screen) }
            hit.hitView.onExit = { [weak self] in self?.expandWork?.cancel() }
            hit.hitView.onClick = { [weak self] in
                self?.moveFor(screen)
                self?.closedClick()
            }
            hit.hitView.onSwipe = { [weak self] direction in
                self?.moveFor(screen)
                self?.swiped(direction)
            }
            hit.hitView.onLongPress = { [weak self] in
                self?.moveFor(screen)
                self?.longPressed()
            }
            hit.setFrame(geometry.hoverRect(wing: drawnWing), display: false)
            hit.sharingType = panel?.sharingType ?? .readOnly
            hit.orderFrontRegardless()
            extraHits.append(hit)
            extraGeometries.append(geometry)
        }
    }

    private func hover(on screen: NSScreen) {
        guard !isExpanded, openTrigger != .click else { return }
        moveFor(screen)
        hoverBegan()
    }

    /// Back to the notch's own screen once the close animation is done, if a
    /// hover or a level took it to another.
    private func returnHome() {
        guard geometry?.screenFrame != homeFrame else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isExpanded, self.hud == nil else { return }
                self.reposition()
            }
        }
    }

    /// Puts the panel under another display's notch before it opens there.
    private func moveFor(_ screen: NSScreen) {
        let geometry = NotchGeometry.resolve(for: screen)
        self.geometry = geometry
        panel?.setFrame(Self.panelFrame(on: geometry), display: true)
    }

    /// The hit window covers the closed notch, wings included while an
    /// activity shows, plus a little slack below so a flick upward lands.
    /// The wing as the closed notch draws it: however long a moment's words,
    /// the closed notch stays inside its panel.
    var drawnWing: CGFloat {
        let notchWidth = geometry?.notchRect.width ?? 190
        return min(wingWidth, max(0, (NotchMetrics.panelSize.width - notchWidth) / 2 - 4))
    }

    private func updateHitFrame() {
        guard let geometry else { return }
        // Hover opens the notch only where it is drawn; a fingertip gets
        // more room around it than a pointer.
        let slack: CGFloat = AppAppearanceController.shared.touchActive ? 14 : 0
        hitWindow?.setFrame(geometry.hoverRect(wing: drawnWing + slack, below: 4 + slack), display: false)
        for (hit, other) in zip(extraHits, extraGeometries) {
            hit.setFrame(other.hoverRect(wing: drawnWing + slack, below: 4 + slack), display: false)
        }
    }

    // MARK: - Open and close

    private func hoverBegan() {
        expandWork?.cancel()
        // A pointer arriving with the button held is carrying a window to
        // the layouts, or a selection; files come in through the drop path.
        guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
        setAnticipating(true)
        let delay = UserDefaults.standard.double(forKey: DefaultsKey.notchHoverDelay)
        guard delay > 0 else {
            expand()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.expand() }
        }
        expandWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Whether the shelf lives in the notch here; when it does, it shows only there.
    var showsShelf: Bool { panel != nil && modules.contains(.shelf) }

    /// Opens on the shelf. Without the notch, the shelf comes to the pointer.
    func openShelf() {
        guard panel != nil, modules.contains(.shelf) else { ShelfService.shared.summon(); return }
        activeModule = .shelf
        expand(pinned: true)
    }

    func expand(pinned: Bool = false) {
        collapseWork?.cancel()
        if pinned { isPinned = true }
        guard !isExpanded, let panel else { return }
        NexSpeed.measure("notch", budgetMS: 80)
        if !modules.contains(activeModule) { activeModule = modules.first ?? .home }
        panel.ignoresMouseEvents = false
        // The closed notch's hover window sits above the open notch's top
        // edge. Left catching the pointer there, it made the open notch read
        // the pointer as gone and close under it a second after opening.
        hitWindow?.ignoresMouseEvents = true
        extraHits.forEach { $0.ignoresMouseEvents = true }
        if UserDefaults.standard.bool(forKey: DefaultsKey.notchHaptics) {
            NexHaptic.align()
        }
        isAnticipating = false
        withAnimation(AppAppearanceController.shared.motion.spring) { isExpanded = true }
        // The shape's spring goes to the window server before the page is
        // built, so building it can never hold the opening back.
        syncSurface()
        // Reopened before the last close finished: the page never left.
        if showsContent { fadeContent(to: 1, duration: 0.16) }
        CATransaction.flush()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isExpanded, !self.showsContent else { return }
                // The page arrives once the shape has room for it: a fade,
                // never a scale, so its text is drawn once and not per frame.
                self.fadeContent(to: 0, duration: 0)
                withAnimation(AppAppearanceController.shared.motion.spring) { self.showsContent = true }
                self.fadeContent(to: 1, duration: 0.2, delay: 0.04)
            }
        }
        refreshNowPlaying()
        refreshEvents()
        updateMonitorNeeds()
        scheduleMediaPolling()
        // A flick across the notch opens it without the pointer ever landing
        // inside; close again if it is not there a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isExpanded, !self.isPinned, let frame = self.visibleScreenFrame else { return }
                if !frame.contains(NSEvent.mouseLocation) { self.scheduleCollapse() }
            }
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isPinned else { return }
                self.collapse()
            }
        }
        // Esc closes it, wherever the keyboard focus is.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.collapse() }
        }
    }

    func collapse(animated: Bool = true) {
        collapseWork?.cancel()
        isDropTargeted = false
        isPinned = false
        pinnedForApproval = false
        guard isExpanded else { return }
        // Keys go back to the app in front, not to a page no longer shown.
        if let panel, panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        panel?.ignoresMouseEvents = true
        hitWindow?.ignoresMouseEvents = false
        extraHits.forEach { $0.ignoresMouseEvents = false }
        isAnticipating = false
        if animated {
            withAnimation(AppAppearanceController.shared.motion.spring) { isExpanded = false }
            syncSurface()
            // The page dims as the shape starts to close over it, so nothing
            // is seen cut off by the shrinking outline.
            fadeContent(to: 0, duration: 0.12)
            CATransaction.flush()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.isExpanded else { return }
                    self.showsContent = false
                    // What the closed notch shows comes back in softly.
                    self.fadeContent(to: 1, duration: 0.16)
                }
            }
        } else {
            isExpanded = false
            showsContent = false
            fadeContent(to: 1, duration: 0)
        }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        returnHome()
        SystemMonitor.shared.setMenuPanelNeeds(.none)
        scheduleMediaPolling()
    }

    /// The pet in the open notch is its pin: one click keeps the notch open
    /// whatever the pointer does, the next lets it close once the pointer
    /// leaves, as hovering always does.
    func togglePin() {
        isPinned.toggle()
        pinnedForApproval = false
        if !isPinned { closeIfPointerAway() }
    }

    /// Claude Code's question was answered: a notch it opened lets go.
    func approvalsAnswered() {
        guard pinnedForApproval else { return }
        pinnedForApproval = false
        isPinned = false
        closeIfPointerAway()
    }

    /// Opened for a permission Claude Code asks for, and kept open until it
    /// is answered: the pointer is usually somewhere else when it opens.
    func expandForApproval() {
        let wasOpen = isExpanded
        expand(pinned: true)
        if !wasOpen || pinnedForApproval { pinnedForApproval = true }
    }

    private func closeIfPointerAway() {
        guard isExpanded else { return }
        if let frame = visibleScreenFrame, frame.contains(NSEvent.mouseLocation) { return }
        scheduleCollapse()
    }

    private func scheduleCollapse() {
        collapseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isPinned else { return }
                // Typing in it: the words stay put while the pointer wanders.
                if self.panel?.isKeyWindow == true { return }
                // A leave reported while the notch was still growing or a page
                // was changing size, with the pointer on it all along.
                if let frame = self.visibleScreenFrame, frame.contains(NSEvent.mouseLocation) { return }
                self.collapse()
            }
        }
        collapseWork = work
        let delay = UserDefaults.standard.double(forKey: DefaultsKey.notchCloseDelay)
        DispatchQueue.main.asyncAfter(deadline: .now() + min(1.5, max(0.05, delay)), execute: work)
    }

    /// Takes a page out of the notch, from a tab's right-click menu. The
    /// last page stays.
    func hide(_ module: NotchModule) {
        guard modules.count > 1 else { return }
        let defaults = UserDefaults.standard
        var hidden = NotchModuleOrder.hidden(defaults.string(forKey: DefaultsKey.notchHiddenModules))
        hidden.insert(module)
        defaults.set(NotchModuleOrder.encode(NotchModuleOrder.standard.filter(hidden.contains)), forKey: DefaultsKey.notchHiddenModules)
        objectWillChange.send()
        if activeModule == module, let first = modules.first { select(first) }
    }

    func select(_ module: NotchModule) {
        selectedAt = Date()
        let order = modules
        if let from = order.firstIndex(of: activeModule), let to = order.firstIndex(of: module), from != to {
            pageDirection = to > from ? 1 : -1
        }
        withAnimation(AppAppearanceController.shared.motion.spring) { activeModule = module }
        updateMonitorNeeds()
        if module == .calendar || module == .home { refreshEvents() }
    }

    func dropEnded() {
        isDropTargeted = false
    }

    // MARK: - System readings

    private func updateMonitorNeeds() {
        guard isExpanded, activeModule == .home || activeModule == .system else {
            SystemMonitor.shared.setMenuPanelNeeds(.none)
            return
        }
        var needs = SystemMonitorPanelNeeds()
        needs.cpu = true
        needs.memory = true
        needs.battery = true
        needs.power = true
        needs.peripheralBattery = true
        needs.cpuTemperature = activeModule == .system
        SystemMonitor.shared.setMenuPanelNeeds(needs)
    }

    // MARK: - Now Playing

    /// Fast while open, slow while only the closed activity needs it, and
    /// not at all otherwise.
    /// The reader that stays and reports each change; nil while nothing needs
    /// Now Playing, or after it failed and the timer took over.
    private var nowPlayingWatch: NowPlayingWatch?
    private var nowPlayingWatchFailed = false

    /// Now Playing is followed while the notch can show it: open, or closed
    /// with the music activity on. One reader process that sleeps until
    /// something changes does it; should it fail, a timer asks every few
    /// seconds instead, a new process each time.
    private func scheduleMediaPolling() {
        mediaTimer?.invalidate()
        mediaTimer = nil
        guard panel != nil, isExpanded || showsMusicActivity else {
            nowPlayingWatch?.stop()
            nowPlayingWatch = nil
            return
        }
        if nowPlayingWatch == nil, !nowPlayingWatchFailed {
            nowPlayingWatch = NowPlayingWatch { [weak self] snapshot, playing in
                MainActor.assumeIsolated { self?.apply(snapshot, playing: playing) }
            }
            nowPlayingWatch?.onExit = { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.nowPlayingWatch = nil
                    self.nowPlayingWatchFailed = true
                    self.scheduleMediaPolling()
                }
            }
        }
        guard nowPlayingWatch == nil else { return }
        let interval: TimeInterval = isExpanded ? 1.5 : 5
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshNowPlaying() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        mediaTimer = timer
    }

    /// One fresh read. The watching reader already hears every change, so
    /// while it runs this has nothing to add.
    func refreshNowPlaying() {
        guard nowPlayingWatch == nil else { return }
        RadialNowPlayingService.shared.fetchSession { [weak self] snapshot, playing in
            MainActor.assumeIsolated { self?.apply(snapshot, playing: playing) }
        }
    }

    private func apply(_ snapshot: RadialNowPlayingSnapshot?, playing: Bool) {
        let hadActivity = hasLiveActivity
        if nowPlaying != snapshot { nowPlaying = snapshot }
        if isPlaying != playing { isPlaying = playing }
        if snapshot?.artworkData != lastArtworkData {
            lastArtworkData = snapshot?.artworkData
            artwork = snapshot?.artworkData.flatMap(NSImage.init(data:))
        }
        if hadActivity != hasLiveActivity { updateHitFrame() }
    }

    func media(_ key: RadialMenuMediaKey) {
        RadialMenuService.postMediaKey(key)
        if key == .playPause {
            withAnimation(AppAppearanceController.shared.motion.spring) { isPlaying.toggle() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    /// Jumps the track to a moment, then reads Now Playing again.
    func seek(to seconds: Double) {
        NowPlayingSeek.seek(to: seconds) { [weak self] in
            MainActor.assumeIsolated { self?.refreshNowPlaying() }
        }
    }

    func openPlayer() {
        guard let nowPlaying else { return }
        RadialNowPlayingApplication.open(nowPlaying)
        collapse()
    }

    // MARK: - Calendar

    func requestCalendarAccess() {
        eventStore.requestFullAccessToEvents { [weak self] _, _ in
            Task { @MainActor in
                self?.calendarAccess = EKEventStore.authorizationStatus(for: .event)
                self?.refreshEvents()
            }
        }
    }

    func refreshEvents() {
        // Set only on a change: each set redraws the whole notch, and this
        // runs in the same moment the notch starts to open.
        let access = EKEventStore.authorizationStatus(for: .event)
        if calendarAccess != access { calendarAccess = access }
        guard access == .fullAccess else {
            if !events.isEmpty { events = [] }
            return
        }
        // Reading the store can take a while on a big calendar; the notch
        // opens first and the events slide in.
        let store = eventStore
        eventQueue.async { [weak self] in
            let now = Date()
            guard let end = Calendar.current.date(byAdding: .day, value: 2,
                                                  to: Calendar.current.startOfDay(for: now)) else { return }
            let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
            let upcoming = Array(store.events(matching: predicate)
                .filter { !$0.isAllDay && $0.endDate > now }
                .sorted { $0.startDate < $1.startDate }
                .prefix(4))
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.events.map(\.eventIdentifier) != upcoming.map(\.eventIdentifier) else { return }
                    withAnimation(AppAppearanceController.shared.motion.spring) { self.events = upcoming }
                }
            }
        }
    }

    // MARK: - Focus timer

    func startFocus(minutes: Int? = nil) {
        if let minutes { focus.minutes = minutes }
        focus.endsAt = Date().addingTimeInterval(TimeInterval(focus.minutes * 60))
        persistFocus()
        scheduleFocusTick()
        updateHitFrame()
    }

    func stopFocus() {
        focus.endsAt = nil
        persistFocus()
        scheduleFocusTick()
        updateHitFrame()
    }

    private func scheduleFocusTick() {
        focusTimer?.invalidate()
        focusTimer = nil
        guard let endsAt = focus.endsAt else { return }
        let remaining = endsAt.timeIntervalSinceNow
        guard remaining > 0 else {
            finishFocus()
            return
        }
        let timer = Timer(fire: endsAt, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishFocus() }
        }
        RunLoop.main.add(timer, forMode: .common)
        focusTimer = timer
    }

    private func finishFocus() {
        focus.completeSession(at: Date())
        persistFocus()
        updateHitFrame()
        Notifier.post(title: "Focus session done", body: "\(focus.sessionsToday) today · \(focus.streak) day streak")
        NSSound(named: "Glass")?.play()
        NotchMoments.shared.focusFinished(sessionsToday: focus.sessionsToday)
    }

    private func persistFocus() {
        let defaults = UserDefaults.standard
        defaults.set(focus.endsAt, forKey: DefaultsKey.notchFocusEndsAt)
        defaults.set(focus.minutes, forKey: DefaultsKey.notchFocusMinutes)
        defaults.set(focus.sessionsToday, forKey: DefaultsKey.notchFocusSessionsToday)
        defaults.set(focus.lastSessionDay, forKey: DefaultsKey.notchFocusLastDay)
        defaults.set(focus.streak, forKey: DefaultsKey.notchFocusStreak)
    }

    /// Puts the notch open on one module with a stand-in camera, for
    /// `--snapshot` renders only.
    func loadSnapshotPreview(module: NotchModule, expanded: Bool) {
        geometry = NotchGeometry.resolve(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                         visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
                                         safeAreaTop: 32,
                                         leftArea: CGRect(x: 0, y: 950, width: 660, height: 32),
                                         rightArea: CGRect(x: 852, y: 950, width: 660, height: 32),
                                         style: .stored)
        NotchWeather.shared.loadSnapshotPreview()
        if module == .clipboard { ClipboardHistoryService.shared.loadSnapshotPreview() }
        snapshotActivity = nil
        hud = nil
        nowPlaying = RadialNowPlayingSnapshot(title: "Late Night Drive", artist: "Nex Radio",
                                              album: nil, artworkData: nil, appBundleIdentifier: nil, appPID: nil)
        isPlaying = true
        activeModule = module
        isExpanded = expanded
        showsContent = expanded
    }

    /// The closed notch for an offscreen render, showing one activity or
    /// one moment.
    func loadSnapshotClosed(_ kind: NotchActivityKind?, hud: NotchHUD? = nil) {
        loadSnapshotPreview(module: .home, expanded: false)
        snapshotActivity = kind
        self.hud = hud
        // At rest means nothing playing either.
        if kind == nil, hud == nil { isPlaying = false }
        focus.endsAt = kind == .focus ? Date().addingTimeInterval(24 * 60 + 59) : nil
    }

    // MARK: - Clipboard and shelf

    func paste(_ entry: ClipboardHistoryEntry) {
        collapse()
        ClipboardHistoryService.shared.copy(entry) { copied in
            guard copied else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                ClipboardHistoryService.postPasteShortcut()
            }
        }
    }

    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        defer { isDropTargeted = false }
        return ShelfService.shared.accept(providers: providers)
    }
}

// MARK: - Windows

/// The big transparent panel the open notch draws in. It takes the keyboard
/// only when a click lands in something to type into (Notes, to-dos), and
/// never activates the app, so the app in front keeps its own focus.
private final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// Esc while typing in the notch: the global monitor never hears keys
    /// sent to Nex's own window, so the panel closes the notch itself.
    override func cancelOperation(_ sender: Any?) { NotchService.shared.collapse() }
}

/// A tiny window under the closed notch that only notices the pointer and
/// drags; it is what wakes the notch up.
private final class NotchHitWindow: NSPanel {
    let hitView = NotchHitView(frame: .zero)

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
        contentView = hitView
    }

    override var canBecomeKey: Bool { false }
}

final class NotchHitView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var onClick: (() -> Void)?
    var onDragEnter: (() -> Void)?
    /// A two-finger swipe on the closed notch: sideways is -1 (back) or 1
    /// (forward), down is 0.
    var onSwipe: ((Int) -> Void)?
    /// What a right-click on the closed notch offers.
    var onMenu: (() -> NSMenu)?
    /// A press held still for half a second.
    var onLongPress: (() -> Void)?
    private var swipe = CGSize.zero
    /// Where the press started, until it ends or turns into a long press.
    private var pressedAt: NSPoint?
    private var longPress: DispatchWorkItem?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
    // A finger on a touchscreen arrives as a press, a drag and a release, so
    // the gesture is read when it ends: a tap clicks, a drag sideways skips
    // a track, a drag down opens, a press held still asks for more.
    override func mouseDown(with event: NSEvent) {
        pressedAt = NSEvent.mouseLocation
        longPress?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pressedAt != nil else { return }
            self.pressedAt = nil
            self.onLongPress?()
        }
        longPress = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressedAt else { return }
        let now = NSEvent.mouseLocation
        if hypot(now.x - start.x, now.y - start.y) > 8 { longPress?.cancel() }
    }

    override func mouseUp(with event: NSEvent) {
        longPress?.cancel()
        guard let start = pressedAt else { return }
        pressedAt = nil
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x, dy = now.y - start.y
        if abs(dx) > 40, abs(dx) > abs(dy) * 2 {
            onSwipe?(dx > 0 ? -1 : 1)
        } else if dy < -30, abs(dy) > abs(dx) * 2 {
            onSwipe?(0)
        } else {
            onClick?()
        }
    }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu?() }

    override func scrollWheel(with event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
        if event.phase == .began { swipe = .zero }
        swipe.width += event.scrollingDeltaX
        swipe.height += event.scrollingDeltaY
        guard event.phase == .ended else { return }
        // One gesture, one step; a short or diagonal brush does nothing.
        if abs(swipe.width) > 40, abs(swipe.width) > abs(swipe.height) * 2 {
            onSwipe?(swipe.width > 0 ? -1 : 1)
        } else if swipe.height < -30, abs(swipe.height) > abs(swipe.width) * 2 {
            onSwipe?(0)
        }
        swipe = .zero
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragEnter?()
        return .copy
    }
}

/// A menu item that runs a closure, for menus built in code.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func fire() { run() }
}

/// Takes the first click straight away: the panel never becomes key, and
/// without this every button would need a click to wake it first.
final class NotchHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// What the closed notch shows for a moment after a volume or brightness
/// change.
struct NotchHUD: Equatable {
    enum Kind: Equatable {
        case volume, brightness, build(succeeded: Bool), eyeBreak
        /// A moment: its symbol on the left, its words on the right.
        case note(symbol: String, warn: Bool)
    }
    let kind: Kind
    var level: Double = 0
    var muted = false
    /// Words for the right wing instead of a level bar.
    var text: String?
    /// Counts down to this moment in the right wing.
    var until: Date?
    /// What a level belongs to, such as the speakers or the display.
    var title: String?
    /// A device's battery, as a ring beside its name.
    var battery: Int?
    /// A second line under the words, such as "Disconnected".
    var detail: String?
    /// The device's own picture in place of the level's speaker.
    var image: String?

    var isLevel: Bool { kind == .volume || kind == .brightness }

    var symbol: String {
        switch kind {
        case let .build(succeeded): return succeeded ? "hammer.fill" : "xmark.octagon.fill"
        case .eyeBreak: return "eye.fill"
        case let .note(symbol, _): return symbol
        case .brightness: return level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if muted || level <= 0.001 { return "speaker.slash.fill" }
            if let image { return image }
            return level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }
}

/// Listens to the default output device's volume and mute, and follows the
/// default device when it changes. CoreAudio calls back only on a change,
/// so it costs nothing while the volume sits still.
final class NotchVolumeWatcher {
    var onChange: ((Double, Bool) -> Void)?
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var running = false
    private let queue = DispatchQueue.main

    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.rebind()
    }
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.report()
    }

    private static var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    func start() {
        guard !running else { return }
        running = true
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress,
                                            queue, deviceListener)
        bind()
    }

    func stop() {
        guard running else { return }
        running = false
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress,
                                               queue, deviceListener)
        unbind()
    }

    private func rebind() {
        unbind()
        bind()
    }

    private func bind() {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress,
                                         0, nil, &size, &id) == noErr, id != kAudioObjectUnknown else { return }
        device = id
        AudioObjectAddPropertyListenerBlock(id, &Self.volumeAddress, queue, volumeListener)
        AudioObjectAddPropertyListenerBlock(id, &Self.muteAddress, queue, volumeListener)
    }

    private func unbind() {
        guard device != kAudioObjectUnknown else { return }
        AudioObjectRemovePropertyListenerBlock(device, &Self.volumeAddress, queue, volumeListener)
        AudioObjectRemovePropertyListenerBlock(device, &Self.muteAddress, queue, volumeListener)
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func report() {
        guard device != kAudioObjectUnknown else { return }
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        AudioObjectGetPropertyData(device, &Self.volumeAddress, 0, nil, &size, &volume)
        var mute = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(device, &Self.muteAddress, 0, nil, &size, &mute)
        onChange?(Double(volume), mute != 0)
    }
}

/// Hosts the open notch and reports the pointer leaving it. The pointer is
/// usually already inside when the notch opens, so the area assumes it is.
final class NotchTrackingView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    /// The part the open notch and its tab bar cover; the whole panel until
    /// the notch reports where it is.
    var activeRect: NSRect? {
        didSet { if activeRect != oldValue { updateTrackingAreas() } }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: activeRect ?? bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .assumeInside],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
}
