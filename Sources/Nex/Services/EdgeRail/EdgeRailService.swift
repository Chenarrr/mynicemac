import AppKit
import Combine
import SwiftUI

/// A slim bar on the side of the screen with a ring per gauge — Claude and
/// Codex limits, CPU, memory, battery, disk — and a callout with the
/// details beside whichever ring the pointer is on.
///
/// In peek mode only a thin tab sits on the edge until the pointer reaches
/// it, and nothing is read while it is folded away.
@MainActor
final class EdgeRailService: ObservableObject {
    static let shared = EdgeRailService()

    @Published private(set) var expanded = false
    @Published private(set) var hovered: EdgeRailItem?
    @Published private(set) var readings: [EdgeRailItem: EdgeRailReading] = [:]
    @Published private(set) var items: [EdgeRailItem] = EdgeRailItem.parse(nil)

    private var panel: EdgeRailPanel?
    private var callout: EdgeRailPanel?
    private var calloutHost: NSHostingView<AnyView>?
    private var collapseWork: DispatchWorkItem?
    private var refreshTimer: Timer?
    private var monitorClient = false
    private var cancellables = Set<AnyCancellable>()
    private var codex: NotchDeveloper.CodexLimits?
    private var codexReadAt = Date.distantPast
    /// Each ring's centre, in the rail's own coordinates (top-left origin).
    var itemCentres: [EdgeRailItem: CGFloat] = [:]

    private init() {}

    var isEnabled: Bool {
        AppFeature.edgeRail.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.edgeRailEnabled)
    }

    static var side: EdgeRailSide {
        EdgeRailSide(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.edgeRailSide) ?? "") ?? .right
    }

    static var visibility: EdgeRailVisibility {
        EdgeRailVisibility(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.edgeRailVisibility) ?? "") ?? .peek
    }

    static var scale: CGFloat {
        let value = UserDefaults.standard.double(forKey: DefaultsKey.edgeRailScale)
        return value > 0 ? CGFloat(min(1.5, max(0.7, value))) : 1
    }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        items = EdgeRailItem.parse(UserDefaults.standard.string(forKey: DefaultsKey.edgeRailItems))
        guard isEnabled, !items.isEmpty else { return tearDown() }
        if panel == nil { setUp() }
        expanded = Self.visibility == .always || expanded
        layout()
        syncReading()
    }

    private func setUp() {
        let panel = EdgeRailPanel(clickable: true)
        let host = NotchHostingView(rootView: AnyView(EdgeRailView().environmentObject(self)))
        panel.contentView = host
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
        ClaudeUsageStore.shared.objectWillChange
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.updateReadings() } }
            .store(in: &cancellables)
        SystemMonitor.shared.$snapshot
            .throttle(for: .seconds(1), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.updateReadings() } }
            .store(in: &cancellables)
    }

    private func tearDown() {
        collapseWork?.cancel()
        refreshTimer?.invalidate()
        refreshTimer = nil
        cancellables.removeAll()
        panel?.orderOut(nil)
        callout?.orderOut(nil)
        panel = nil
        callout = nil
        calloutHost = nil
        expanded = false
        hovered = nil
        setMonitorClient(false)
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
        guard Self.visibility == .peek else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hover(nil)
            withAnimation(AppAppearanceController.shared.motion.spring) { self.expanded = false }
            // Let the fold play before the window shrinks under it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                guard !self.expanded else { return }
                self.layout()
                self.syncReading()
            }
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    func hover(_ item: EdgeRailItem?) {
        guard hovered != item else { return }
        withAnimation(.easeOut(duration: 0.14)) { hovered = item }
        // After SwiftUI has drawn the new card, so its size is current.
        DispatchQueue.main.async { [weak self] in self?.placeCallout() }
    }

    func open(_ item: EdgeRailItem) {
        switch item {
        case .claude: NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/usage")!)
        case .codex: NSWorkspace.shared.open(URL(string: "https://chatgpt.com/codex/settings/usage")!)
        case .cpu, .memory:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .battery:
            SettingsRouter.shared.page = .batteryCare
            (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
        case .disk:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
        }
    }

    // MARK: - Geometry

    static let tabWidth: CGFloat = 6

    static func railSize(items: Int) -> NSSize {
        let s = scale
        return NSSize(width: 58 * s, height: (CGFloat(items) * 66 + 22) * s)
    }

    private var screen: NSScreen? { NSScreen.screens.first }

    private func layout() {
        guard let panel, let screen else { return }
        let visible = screen.visibleFrame
        let size = Self.railSize(items: items.count)
        let position = UserDefaults.standard.object(forKey: DefaultsKey.edgeRailPosition) as? Double ?? 0.5
        let y = visible.minY + (visible.height - size.height) * CGFloat(min(1, max(0, position)))
        let width = expanded ? size.width : Self.tabWidth
        let x = Self.side == .right ? screen.frame.maxX - width : screen.frame.minX
        panel.setFrame(NSRect(x: x, y: y, width: width, height: size.height), display: true)
        placeCallout()
    }

    private func placeCallout() {
        guard let callout, let calloutHost, let panel else { return }
        guard expanded, let item = hovered, let centre = itemCentres[item] else {
            callout.orderOut(nil)
            return
        }
        calloutHost.layoutSubtreeIfNeeded()
        let size = calloutHost.fittingSize
        let rail = panel.frame
        let midY = rail.maxY - centre
        let x = Self.side == .right ? rail.minX - size.width - 4 : rail.maxX + 4
        callout.setFrame(NSRect(x: x, y: midY - size.height / 2, width: size.width, height: size.height), display: true)
        callout.orderFrontRegardless()
    }

    // MARK: - Readings

    private var needsSystem: Bool {
        items.contains { [.cpu, .memory, .battery].contains($0) }
    }

    /// Readings run only while the rings are on screen.
    private func syncReading() {
        let live = panel != nil && expanded
        setMonitorClient(live && needsSystem)
        if live, refreshTimer == nil {
            let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSlow() }
            }
            RunLoop.main.add(timer, forMode: .common)
            refreshTimer = timer
            refreshSlow()
        } else if !live {
            refreshTimer?.invalidate()
            refreshTimer = nil
        }
        updateReadings()
    }

    private func setMonitorClient(_ on: Bool) {
        guard on != monitorClient else { return }
        monitorClient = on
        on ? SystemMonitor.shared.panelDidAppear() : SystemMonitor.shared.panelDidDisappear()
    }

    /// Codex's log and the disk change slowly; a look every 30 seconds.
    private func refreshSlow() {
        guard items.contains(.codex), Date().timeIntervalSince(codexReadAt) > 25 else { return updateReadings() }
        codexReadAt = Date()
        Task.detached(priority: .utility) {
            let limits = NotchDeveloper.latestCodexLimits()
            await MainActor.run {
                self.codex = limits
                self.updateReadings()
            }
        }
    }

    private func updateReadings() {
        var next: [EdgeRailItem: EdgeRailReading] = [:]
        for item in items { next[item] = reading(item) }
        if next != readings { withAnimation(.easeOut(duration: 0.35)) { readings = next } }
    }

    private func reading(_ item: EdgeRailItem) -> EdgeRailReading {
        let now = Date()
        let snapshot = SystemMonitor.shared.snapshot
        switch item {
        case .claude:
            let store = ClaudeUsageStore.shared
            guard let account = store.accounts.first, let usage = store.states[account.id]?.snapshot else {
                return EdgeRailReading(fraction: nil, headline: "Claude Usage",
                                       rows: [.init(label: "Add an account in Settings", value: "")])
            }
            let session = usage.session.percent(at: now) / 100
            let weekly = usage.weekly.percent(at: now) / 100
            return EdgeRailReading(fraction: EdgeRailReading.clamp(session), headline: "Claude Usage", rows: [
                .init(label: "Current session", value: Self.resets(usage.session.resetsAt, now), fraction: session),
                .init(label: "\(Int(session * 100))% used", value: ""),
                .init(label: "All models", value: Self.resets(usage.weekly.resetsAt, now), fraction: weekly),
                .init(label: "\(Int(weekly * 100))% used", value: ""),
            ])
        case .codex:
            guard let codex else {
                return EdgeRailReading(fraction: nil, headline: "Codex",
                                       rows: [.init(label: "No Codex session found", value: "")])
            }
            let session = codex.sessionPercent / 100
            let weekly = codex.weeklyPercent / 100
            return EdgeRailReading(fraction: EdgeRailReading.clamp(session), headline: "Codex", rows: [
                .init(label: "5-hour limit", value: Self.resets(codex.sessionResets, now), fraction: session),
                .init(label: "\(Int(session * 100))% used", value: ""),
                .init(label: "Weekly", value: Self.resets(codex.weeklyResets, now), fraction: weekly),
                .init(label: "\(Int(weekly * 100))% used", value: ""),
            ])
        case .cpu:
            let usage = snapshot.cpuUsage
            var rows = [EdgeRailReading.Row(label: "In use", value: usage.map { "\(Int($0 * 100))%" } ?? "–", fraction: usage)]
            if let temp = snapshot.cpuTemperature { rows.append(.init(label: "Temperature", value: "\(Int(temp))°C")) }
            return EdgeRailReading(fraction: usage.map(EdgeRailReading.clamp), headline: "CPU", rows: rows)
        case .memory:
            guard let used = snapshot.memoryUsed, let total = snapshot.memoryTotal, total > 0 else {
                return EdgeRailReading(fraction: nil, headline: "Memory")
            }
            let fraction = Double(used) / Double(total)
            return EdgeRailReading(fraction: EdgeRailReading.clamp(fraction), headline: "Memory", rows: [
                .init(label: "Used", value: "\(Self.bytes(used)) of \(Self.bytes(total))", fraction: fraction),
                .init(label: "Pressure", value: "\(snapshot.memoryPressure)".capitalized),
            ])
        case .battery:
            guard let power = snapshot.power, power.hasBattery, let percent = power.chargePercent else {
                return EdgeRailReading(fraction: nil, headline: "Battery", rows: [.init(label: "No battery", value: "")])
            }
            var rows = [EdgeRailReading.Row(label: power.isCharging ? "Charging" : power.externalConnected ? "Plugged in" : "On battery",
                                            value: "\(percent)%", fraction: Double(percent) / 100)]
            if let seconds = power.timeRemainingSeconds, seconds > 0, !power.externalConnected {
                rows.append(.init(label: "Time left", value: Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))))
            }
            if let health = power.healthPercent { rows.append(.init(label: "Health", value: "\(Int(health))%")) }
            if let cycles = power.cycleCount { rows.append(.init(label: "Cycles", value: "\(cycles)")) }
            return EdgeRailReading(fraction: Double(percent) / 100, headline: "Battery", rows: rows)
        case .disk:
            let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
                .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
            ])
            guard let total = values?.volumeTotalCapacity, total > 0,
                  let free = values?.volumeAvailableCapacityForImportantUsage else {
                return EdgeRailReading(fraction: nil, headline: "Disk")
            }
            let used = Double(Int64(total) - free) / Double(total)
            return EdgeRailReading(fraction: EdgeRailReading.clamp(used), headline: "Disk", rows: [
                .init(label: "Used", value: "\(Int(used * 100))%", fraction: used),
                .init(label: "Free", value: Self.bytes(UInt64(max(0, free)))),
            ])
        }
    }

    private static func resets(_ date: Date?, _ now: Date) -> String {
        guard let date, date > now else { return "" }
        let minutes = Int(date.timeIntervalSince(now) / 60)
        if minutes < 60 { return "Resets in \(max(1, minutes)) min" }
        if minutes < 24 * 60 { return "Resets in \(minutes / 60) h \(minutes % 60) min" }
        return "Resets " + date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }

    // MARK: - Snapshot

    func loadSnapshotPreview() {
        items = EdgeRailItem.allCases
        expanded = true
        hovered = .claude
        readings = [
            .claude: EdgeRailReading(fraction: 0.73, headline: "Claude Usage", rows: [
                .init(label: "Current session", value: "Resets in 51 min", fraction: 0.73),
                .init(label: "73% used", value: ""),
                .init(label: "All models", value: "Resets Thu 12:00", fraction: 0.07),
                .init(label: "7% used", value: ""),
            ]),
            .codex: EdgeRailReading(fraction: 0.21, headline: "Codex"),
            .cpu: EdgeRailReading(fraction: 0.52, headline: "CPU"),
            .memory: EdgeRailReading(fraction: 0.64, headline: "Memory"),
            .battery: EdgeRailReading(fraction: 0.88, headline: "Battery"),
            .disk: EdgeRailReading(fraction: 0.41, headline: "Disk"),
        ]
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
