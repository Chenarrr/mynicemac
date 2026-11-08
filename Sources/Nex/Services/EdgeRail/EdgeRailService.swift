import AppKit
import Combine
import SwiftUI

/// A slim bar on the side of the screen with the rings the person picked
/// and a callout with the details beside whichever ring the pointer is on.
///
/// In peek mode only a thin tab sits on the edge until the pointer reaches
/// it, and nothing is read while it is folded away.
@MainActor
final class EdgeRailService: ObservableObject {
    static let shared = EdgeRailService()

    @Published private(set) var expanded = false
    @Published private(set) var hovered: RingGauge?
    /// What the card shows: the last ring hovered, kept while the card goes,
    /// so it never flashes another ring's details on the way out.
    @Published private(set) var cardGauge: RingGauge?
    @Published private(set) var gauges: [RingGauge] = RingGauge.parse(nil, fallback: RingGauge.railDefault)
    /// One ring's height: room for its value, shrunk so every ring fits the screen.
    @Published private(set) var slot: CGFloat = 66

    private var panel: EdgeRailPanel?
    private var callout: EdgeRailPanel?
    private var calloutHost: NSHostingView<AnyView>?
    private var collapseWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    private init() {
        // Mission Control: the rail fades out of its way and back, as the notch does.
        MissionControlWatch.shared.onChange { [weak self] active in
            guard let panel = self?.panel else { return }
            let instant = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                || AppAppearanceController.shared.motion == .off
            NSAnimationContext.runAnimationGroup { context in
                context.duration = instant ? 0 : active ? 0.18 : 0.3
                context.timingFunction = CAMediaTimingFunction(name: active ? .easeOut : .easeInEaseOut)
                panel.animator().alphaValue = active ? 0 : 1
            }
        }
    }

    var isEnabled: Bool {
        AppFeature.edgeRail.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.edgeRailEnabled)
    }

    private static var defaults: UserDefaults { .standard }

    static var side: EdgeRailSide {
        EdgeRailSide(rawValue: defaults.string(forKey: DefaultsKey.edgeRailSide) ?? "") ?? .right
    }

    static var visibility: EdgeRailVisibility {
        EdgeRailVisibility(rawValue: defaults.string(forKey: DefaultsKey.edgeRailVisibility) ?? "") ?? .peek
    }

    static var scale: CGFloat {
        let value = defaults.double(forKey: DefaultsKey.edgeRailScale)
        return value > 0 ? CGFloat(min(1.5, max(0.7, value))) : 1
    }

    static var thickness: CGFloat {
        let value = defaults.double(forKey: DefaultsKey.ringThickness)
        return value > 0 ? CGFloat(min(7, max(2, value))) : 3.5
    }

    static var showsValues: Bool {
        defaults.object(forKey: DefaultsKey.edgeRailShowValues) as? Bool ?? true
    }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        gauges = RingGauge.shown(UserDefaults.standard.string(forKey: DefaultsKey.edgeRailItems),
                                 fallback: RingGauge.railDefault)
        guard isEnabled, !gauges.isEmpty else { return tearDown() }
        if panel == nil { setUp() }
        if Self.visibility == .always {
            expanded = true
        } else if expanded, hovered == nil {
            // Switched from Always to Peek: fold now, not on the next visit.
            expanded = false
        }
        layout()
        syncReading()
        syncFullScreen()
    }

    private func setUp() {
        let panel = EdgeRailPanel(clickable: true)
        panel.contentView = NotchHostingView(rootView: AnyView(EdgeRailView().environmentObject(self)))
        panel.orderFrontRegardless()
        self.panel = panel

        let callout = EdgeRailPanel(clickable: false)
        let calloutHost = NSHostingView(rootView: AnyView(EdgeRailCallout().environmentObject(self)))
        callout.contentView = calloutHost
        self.callout = callout
        self.calloutHost = calloutHost

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.layout() } }
            .store(in: &cancellables)
        let workspace = NSWorkspace.shared.notificationCenter
        Publishers.Merge(workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification),
                         workspace.publisher(for: NSWorkspace.didActivateApplicationNotification))
            // The space's windows settle a beat after the switch.
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.syncFullScreen() } }
            .store(in: &cancellables)
    }

    // MARK: - Full screen

    private var hiddenForFullScreen = false

    /// Out of the way of a full screen video, game or slide show on its
    /// screen; back as soon as that space is left.
    private func syncFullScreen() {
        guard let panel, let screen else { return }
        let wantsHide = UserDefaults.standard.object(forKey: DefaultsKey.edgeRailHideInFullScreen) as? Bool ?? true
        let hide = wantsHide && Self.frontAppIsFullScreen(on: screen)
        guard hide != hiddenForFullScreen else { return }
        hiddenForFullScreen = hide
        if hide {
            panel.orderOut(nil)
            callout?.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private static func frontAppIsFullScreen(on screen: NSScreen) -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        // Window bounds are top-left based, from the primary screen's top.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let frame = screen.frame
        let target = CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        // On a notched screen a full screen window can start below the notch.
        let notch = screen.safeAreaInsets.top
        return windows.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return abs(rect.minX - target.minX) < 1 && abs(rect.width - target.width) < 1
                && abs(rect.maxY - target.maxY) < 1 && rect.height >= target.height - notch - 1
        }
    }

    // MARK: - Dragging

    private var dragOffset: CGFloat?

    /// The rail follows the pointer up and down its edge; where it is let go
    /// is kept.
    func drag(ended: Bool) {
        guard let panel, let screen else { return }
        let pointer = NSEvent.mouseLocation.y
        if dragOffset == nil { dragOffset = pointer - panel.frame.minY }
        let visible = screen.visibleFrame
        let room = max(1, visible.height - panel.frame.height)
        let position = min(1, max(0, (pointer - (dragOffset ?? 0) - visible.minY) / room))
        UserDefaults.standard.set(Double(position), forKey: DefaultsKey.edgeRailPosition)
        layout()
        if ended {
            dragOffset = nil
            NexHaptic.align()
        }
    }

    private func tearDown() {
        collapseWork?.cancel()
        cancellables.removeAll()
        panel?.orderOut(nil)
        callout?.orderOut(nil)
        panel = nil
        callout = nil
        calloutHost = nil
        expanded = false
        hovered = nil
        hiddenForFullScreen = false
        RingStore.shared.setClient("rail", gauges: [])
    }

    // MARK: - Pointer

    func pointer(inside: Bool) {
        collapseWork?.cancel()
        if inside {
            guard !expanded else { return }
            withAnimation(AppAppearanceController.shared.motion.spring) { expanded = true }
            layout()
            syncReading()
            return
        }
        // Out of the rail: the card goes at once, the rail folds a moment later.
        hover(nil)
        guard Self.visibility == .peek else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(AppAppearanceController.shared.motion.spring) {
                self.expanded = false
            } completion: {
                // The window shrinks only once the fold has played, not under it.
                guard !self.expanded else { return }
                self.layout()
                self.syncReading()
            }
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    func hover(_ gauge: RingGauge?) {
        guard hovered != gauge else { return }
        // Not animated: the card's window moves and resizes in one step, and
        // content still animating inside it would be clipped. The rings
        // animate their own growth.
        hovered = gauge
        guard gauge != nil else { return placeCallout() }
        cardGauge = gauge
        // After SwiftUI has drawn the new card, so its size is current.
        DispatchQueue.main.async { [weak self] in self?.placeCallout() }
    }

    // MARK: - Geometry

    static let tabWidth: CGFloat = 6

    /// Space above the first ring and below the last.
    static var padding: CGFloat { 11 * scale }

    /// A ring's height when there is room for all of them.
    static var fullSlot: CGFloat { (showsValues ? 66 : 50) * scale }

    var railSize: NSSize {
        NSSize(width: 58 * Self.scale, height: CGFloat(gauges.count) * slot + 2 * Self.padding)
    }

    /// The ring at a height in the rail, top-left origin.
    func gauge(at y: CGFloat) -> RingGauge? {
        let index = Int(((y - Self.padding) / slot).rounded(.down))
        return gauges.indices.contains(index) ? gauges[index] : nil
    }

    var screenFrame: CGRect? { screen?.frame }

    private var screen: NSScreen? {
        let choice = NotchScreenChoice(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.edgeRailScreen) ?? "") ?? .main
        return choice == .main ? NSScreen.screens.first : NotchGeometry.screen(for: choice)
    }

    private func layout() {
        guard let panel, let screen else { return }
        let visible = screen.visibleFrame
        let fitted = max(24, min(Self.fullSlot, (visible.height - 2 * Self.padding) / CGFloat(max(1, gauges.count))))
        if fitted != slot { slot = fitted }
        let size = railSize
        let position = UserDefaults.standard.object(forKey: DefaultsKey.edgeRailPosition) as? Double ?? 0.5
        let y = visible.minY + max(0, visible.height - size.height) * CGFloat(min(1, max(0, position)))
        let width = expanded ? size.width : Self.tabWidth
        let x = Self.side == .right ? screen.frame.maxX - width : screen.frame.minX
        panel.setFrame(NSRect(x: x, y: y, width: width, height: size.height), display: true)
        placeCallout()
    }

    private func placeCallout() {
        guard let callout, let calloutHost, let panel else { return }
        guard expanded, !hiddenForFullScreen, let gauge = hovered, let index = gauges.firstIndex(of: gauge) else {
            callout.orderOut(nil)
            return
        }
        let centre = Self.padding + slot * (CGFloat(index) + 0.5)
        calloutHost.layoutSubtreeIfNeeded()
        let size = calloutHost.fittingSize
        let rail = panel.frame
        let midY = rail.maxY - centre
        let x = Self.side == .right ? rail.minX - size.width - 4 : rail.maxX + 4
        callout.setFrame(NSRect(x: x, y: midY - size.height / 2, width: size.width, height: size.height), display: true)
        callout.orderFrontRegardless()
    }

    /// Readings run only while the rings are on screen.
    private func syncReading() {
        RingStore.shared.setClient("rail", gauges: panel != nil && expanded ? Set(gauges) : [])
    }

    // MARK: - Snapshot

    func loadSnapshotPreview() {
        gauges = [.claude, .codex, .cpu, .memory, .battery, .network, .focus]
        expanded = true
        hovered = .claude
        RingStore.shared.loadSnapshotPreview()
    }
}

/// The rail's and the callout's window: borderless, never key, on every
/// space and over full screen apps.
final class EdgeRailPanel: NSPanel {
    init(clickable: Bool) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = !clickable
        acceptsMouseMovedEvents = clickable
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
