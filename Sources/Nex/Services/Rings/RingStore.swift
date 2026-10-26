import AppKit
import Combine
import AudioToolbox
import CoreAudio
import SwiftUI

/// The readings behind every ring, shared by the Edge Rail and the notch.
/// Each surface says which rings it has on screen; with none on screen
/// nothing is read and no timer runs.
@MainActor
final class RingStore: ObservableObject {
    static let shared = RingStore()

    @Published private(set) var readings: [RingGauge: RingReading] = [:]
    /// Bumped when a colour changes, so every ring repaints.
    @Published private(set) var colorsRaw = UserDefaults.standard.string(forKey: DefaultsKey.ringColors) ?? ""
    @Published private(set) var colorMode = RingStore.storedColorMode
    @Published private(set) var prefs = RingPrefs.decode(UserDefaults.standard.string(forKey: DefaultsKey.ringPrefs))

    private var clients: [String: Set<RingGauge>] = [:]
    private var tick: Timer?
    private var monitorClient = false
    private var cancellables = Set<AnyCancellable>()
    private var codex: NotchDeveloper.CodexLimits?
    private var slowReadAt = Date.distantPast
    private var disk: (total: Int, free: Int64)?

    private init() {
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    let raw = UserDefaults.standard.string(forKey: DefaultsKey.ringColors) ?? ""
                    if self?.colorsRaw != raw { self?.colorsRaw = raw }
                    let mode = RingStore.storedColorMode
                    if self?.colorMode != mode { self?.colorMode = mode }
                    let prefs = RingPrefs.decode(UserDefaults.standard.string(forKey: DefaultsKey.ringPrefs))
                    if self?.prefs != prefs { self?.prefs = prefs }
                }
            }
            .store(in: &cancellables)
    }

    private static var storedColorMode: RingColorMode {
        RingColorMode(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.ringColorMode) ?? "") ?? .mono
    }

    /// A ring's colour right now: its state colour near a limit, else the mode's.
    func color(_ gauge: RingGauge) -> Color {
        if let state = NexTone.state(readings[gauge]?.fraction, rule: gauge.toneRule) { return state }
        switch colorMode {
        // The text colour of wherever the ring sits: white on the notch, ink on a light panel.
        case .mono: return Color.primary.opacity(0.92)
        case .accent: return Theme.accent
        case .custom: return Color(hex: RingColors.hex(for: gauge, raw: colorsRaw))
        }
    }

    private var wanted: Set<RingGauge> { clients.values.reduce(into: []) { $0.formUnion($1) } }

    /// A surface's rings on screen right now; an empty set is "none".
    func setClient(_ name: String, gauges: Set<RingGauge>) {
        guard clients[name] != gauges else { return }
        clients[name] = gauges.isEmpty ? nil : gauges
        let wanted = wanted
        let needsMonitor = wanted.contains { $0.needsSystemMonitor }
        if needsMonitor != monitorClient {
            monitorClient = needsMonitor
            needsMonitor ? SystemMonitor.shared.panelDidAppear() : SystemMonitor.shared.panelDidDisappear()
        }
        if wanted.isEmpty {
            tick?.invalidate()
            tick = nil
            subscriptions.removeAll()
            return
        }
        if tick == nil { start() }
        slowReadAt = .distantPast
        update()
    }

    /// Forgets every surface whose name starts with this, for a window that
    /// closes without its views ever disappearing (Settings, the panel).
    func dropClients(prefix: String) {
        for name in clients.keys where name.hasPrefix(prefix) { setClient(name, gauges: []) }
    }

    private func start() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
        if subscriptions.isEmpty {
            ClaudeUsageStore.shared.objectWillChange
                .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
                .store(in: &subscriptions)
            SystemMonitor.shared.$snapshot
                .throttle(for: .milliseconds(500), scheduler: RunLoop.main, latest: true)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
                .store(in: &subscriptions)
        }
    }

    private var subscriptions = Set<AnyCancellable>()

    // MARK: - Actions

    func style(_ gauge: RingGauge) -> RingStyle { prefs[gauge]?.style ?? .ring }

    /// A click on a ring: the action the person picked for it (⌥ held picks
    /// the second one), else what the ring stands for.
    func activate(_ gauge: RingGauge) {
        NexHaptic.tap()
        let pref = prefs[gauge]
        let alternate = NSEvent.modifierFlags.contains(.option)
        if let item = alternate ? pref?.altClick ?? pref?.click : pref?.click {
            RadialMenuService.shared.run(item)
            return
        }
        if let section = gauge.panelSection, gauge.isShortcut || gauge == .network {
            return Self.delegate?.showPanel(section: section) ?? ()
        }
        switch gauge {
        case .claude: NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/usage")!)
        case .codex: NSWorkspace.shared.open(URL(string: "https://chatgpt.com/codex/settings/usage")!)
        case .cpu, .memory, .gpu, .cpuTemp, .fan:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .battery:
            SettingsRouter.shared.page = .batteryCare
            Self.delegate?.openSettingsWindow()
        case .disk:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
        case .volume: Self.delegate?.showPanel(section: .mixer)
        case .keepAwake: KeepAwakeManager.shared.toggle()
        case .media: NotchService.shared.media(.playPause)
        case .focus:
            let notch = NotchService.shared
            if let ends = notch.focus.endsAt, ends > Date() { notch.stopFocus() } else { notch.startFocus() }
        case .clock, .date, .nextEvent:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        case .weather:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Weather.app"))
        case .devices:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
        case .uptime:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .clipboard: ClipboardHistoryService.shared.showHistoryWindow()
        case .shelf: ShelfService.shared.summon()
        case .recording: ScreenRecorderService.shared.toggle()
        default: break
        }
        update()
    }

    private static var delegate: AppDelegate? { NSApp.delegate as? AppDelegate }

    // MARK: - Readings

    private func update() {
        let wanted = wanted
        guard !wanted.isEmpty else { return }
        if Date().timeIntervalSince(slowReadAt) > 30 { readSlow(wanted) }
        var next = readings
        for gauge in wanted { next[gauge] = reading(gauge) }
        if next != readings { withAnimation(.easeOut(duration: 0.35)) { readings = next } }
    }

    /// Codex's log and the disk change slowly: a look every 30 seconds, off
    /// the main thread.
    private func readSlow(_ wanted: Set<RingGauge>) {
        slowReadAt = Date()
        let wantsCodex = wanted.contains(.codex), wantsDisk = wanted.contains(.disk)
        if wanted.contains(.weather) { NotchWeather.shared.refreshIfStale() }
        if wanted.contains(.nextEvent) { NotchService.shared.refreshEvents() }
        guard wantsCodex || wantsDisk else { return }
        Task.detached(priority: .utility) {
            let limits = wantsCodex ? NotchDeveloper.latestCodexLimits() : nil
            let values = wantsDisk ? try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
                .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
            ]) : nil
            let total = values?.volumeTotalCapacity, free = values?.volumeAvailableCapacityForImportantUsage
            await MainActor.run {
                if wantsCodex { self.codex = limits }
                if let total, let free {
                    self.disk = (total, free)
                }
                self.update()
            }
        }
    }

    private func reading(_ gauge: RingGauge) -> RingReading {
        let now = Date()
        let snapshot = SystemMonitor.shared.snapshot
        switch gauge {
        case .claude:
            let store = ClaudeUsageStore.shared
            guard let account = store.accounts.first, let usage = store.states[account.id]?.snapshot else {
                return RingReading(fraction: nil, headline: "Claude Usage",
                                   rows: [.init(label: "Add an account in Settings", value: "")])
            }
            let session = usage.session.percent(at: now) / 100
            let weekly = usage.weekly.percent(at: now) / 100
            return RingReading(fraction: RingReading.clamp(session), headline: "Claude Usage", rows: [
                .init(label: "Current session", value: Self.resets(usage.session.resetsAt, now), fraction: session),
                .init(label: "\(Int(session * 100))% used", value: ""),
                .init(label: "All models", value: Self.resets(usage.weekly.resetsAt, now), fraction: weekly),
                .init(label: "\(Int(weekly * 100))% used", value: ""),
            ])
        case .codex:
            guard let codex else {
                return RingReading(fraction: nil, headline: "Codex", rows: [.init(label: "No Codex session found", value: "")])
            }
            let session = codex.sessionPercent / 100, weekly = codex.weeklyPercent / 100
            return RingReading(fraction: RingReading.clamp(session), headline: "Codex", rows: [
                .init(label: "5-hour limit", value: Self.resets(codex.sessionResets, now), fraction: session),
                .init(label: "\(Int(session * 100))% used", value: ""),
                .init(label: "Weekly", value: Self.resets(codex.weeklyResets, now), fraction: weekly),
                .init(label: "\(Int(weekly * 100))% used", value: ""),
            ])
        case .cpu:
            let usage = snapshot.cpuUsage
            var rows = [RingReading.Row(label: "In use", value: usage.map { "\(Int($0 * 100))%" } ?? "–", fraction: usage)]
            if let temp = snapshot.cpuTemperature { rows.append(.init(label: "Temperature", value: "\(Int(temp))°C")) }
            return RingReading(fraction: usage.map(RingReading.clamp), headline: "CPU", rows: rows)
        case .gpu:
            let usage = snapshot.gpuUsage
            var rows = [RingReading.Row(label: "In use", value: usage.map { "\(Int($0 * 100))%" } ?? "–", fraction: usage)]
            if let temp = snapshot.gpuTemperature { rows.append(.init(label: "Temperature", value: "\(Int(temp))°C")) }
            return RingReading(fraction: usage.map(RingReading.clamp), headline: "GPU", rows: rows)
        case .memory:
            guard let used = snapshot.memoryUsed, let total = snapshot.memoryTotal, total > 0 else {
                return RingReading(fraction: nil, headline: "Memory")
            }
            let fraction = Double(used) / Double(total)
            return RingReading(fraction: RingReading.clamp(fraction), headline: "Memory", rows: [
                .init(label: "Used", value: "\(Self.bytes(used)) of \(Self.bytes(total))", fraction: fraction),
                .init(label: "Pressure", value: "\(snapshot.memoryPressure)".capitalized),
            ])
        case .battery:
            guard let power = snapshot.power, power.hasBattery, let percent = power.chargePercent else {
                return RingReading(fraction: nil, headline: "Battery", rows: [.init(label: "No battery", value: "")])
            }
            var rows = [RingReading.Row(label: power.isCharging ? "Charging" : power.externalConnected ? "Plugged in" : "On battery",
                                        value: "\(percent)%", fraction: Double(percent) / 100)]
            if let seconds = power.timeRemainingSeconds, seconds > 0, !power.externalConnected {
                rows.append(.init(label: "Time left", value: Self.duration(seconds)))
            }
            if let watts = power.systemWatts { rows.append(.init(label: "Using", value: String(format: "%.1f W", locale: .current, watts))) }
            if let health = power.healthPercent { rows.append(.init(label: "Health", value: "\(Int(health))%")) }
            if let cycles = power.cycleCount { rows.append(.init(label: "Cycles", value: "\(cycles)")) }
            return RingReading(fraction: Double(percent) / 100, headline: "Battery", rows: rows)
        case .disk:
            guard let disk, disk.total > 0 else { return RingReading(fraction: nil, headline: "Disk") }
            let used = Double(Int64(disk.total) - disk.free) / Double(disk.total)
            return RingReading(fraction: RingReading.clamp(used), headline: "Disk", rows: [
                .init(label: "Used", value: "\(Int(used * 100))%", fraction: used),
                .init(label: "Free", value: ByteCountFormatter.string(fromByteCount: disk.free, countStyle: .file)),
            ])
        case .network:
            let down = snapshot.netDownBytesPerSec ?? 0, up = snapshot.netUpBytesPerSec ?? 0
            return RingReading(fraction: RingReading.speedFraction(down), headline: "Network",
                               short: RingReading.compactSpeed(down), rows: [
                .init(label: "Download", value: Self.speed(down), fraction: RingReading.speedFraction(down)),
                .init(label: "Upload", value: Self.speed(up), fraction: RingReading.speedFraction(up)),
            ])
        case .cpuTemp:
            guard let temp = snapshot.cpuTemperature else { return RingReading(fraction: nil, headline: "CPU temperature") }
            return RingReading(fraction: RingReading.clamp(temp / 105), headline: "CPU temperature",
                               short: "\(Int(temp))°", rows: [.init(label: "Now", value: "\(Int(temp))°C", fraction: temp / 105)])
        case .fan:
            guard let rpm = snapshot.fanSpeeds.max() else {
                return RingReading(fraction: nil, headline: "Fan", rows: [.init(label: "No fan reading", value: "")])
            }
            return RingReading(fraction: RingReading.clamp(rpm / 6000), headline: "Fan",
                               short: rpm >= 1000 ? String(format: "%.1fk", locale: .current, rpm / 1000) : "\(Int(rpm))",
                               rows: snapshot.fanSpeeds.enumerated().map { .init(label: "Fan \($0 + 1)", value: "\(Int($1)) rpm", fraction: $1 / 6000) })
        case .volume:
            let (level, muted) = Self.outputVolume()
            return RingReading(fraction: muted ? 0 : level, headline: "Volume", short: muted ? "Mute" : nil,
                               rows: [.init(label: muted ? "Muted" : "Output", value: "\(Int(level * 100))%", fraction: level)])
        case .keepAwake:
            let keep = KeepAwakeManager.shared
            guard keep.isActive else {
                return RingReading(fraction: 0, headline: "Keep Awake", short: "Off", rows: [.init(label: "Click to keep the Mac awake", value: "")])
            }
            guard let end = keep.endDate else {
                return RingReading(fraction: 1, headline: "Keep Awake", short: "On", rows: [.init(label: "Until you stop it", value: "")])
            }
            let left = max(0, end.timeIntervalSince(now))
            return RingReading(fraction: 1, headline: "Keep Awake", short: Self.minutes(left),
                               rows: [.init(label: "Time left", value: Self.duration(left))])
        case .media:
            let notch = NotchService.shared
            guard let playing = notch.nowPlaying, playing.title != nil else {
                return RingReading(fraction: nil, headline: "Music", short: "–", rows: [.init(label: "Nothing playing", value: "")])
            }
            let position = playing.position(at: now, playing: notch.isPlaying)
            let fraction = (position ?? 0) / max(1, playing.duration ?? 0)
            return RingReading(fraction: playing.duration == nil ? nil : RingReading.clamp(fraction), headline: "Music",
                               short: notch.isPlaying ? "▶︎" : "❚❚", rows: [
                .init(label: playing.title ?? "", value: "", fraction: playing.duration == nil ? nil : fraction),
                .init(label: playing.artist ?? "", value: position.map { Self.clock($0) } ?? ""),
            ])
        case .focus:
            let focus = NotchService.shared.focus
            guard let end = focus.endsAt, end > now else {
                return RingReading(fraction: 0, headline: "Focus timer", short: "\(focus.minutes)m",
                                   rows: [.init(label: "Click to start \(focus.minutes) minutes", value: ""),
                                          .init(label: "Sessions today", value: "\(focus.sessionsToday)")])
            }
            let left = end.timeIntervalSince(now)
            return RingReading(fraction: RingReading.clamp(left / Double(max(1, focus.minutes * 60))), headline: "Focus timer",
                               short: Self.clock(left), rows: [.init(label: "Left", value: Self.clock(left)),
                                                               .init(label: "Sessions today", value: "\(focus.sessionsToday)")])
        case .display, .mixer, .utilities, .controls, .toggles, .nexwall:
            return RingReading(fraction: nil, headline: gauge.title, short: "", rows: [.init(label: "Click to open", value: "")])
        case .clock:
            // The hand of a 12-hour dial.
            let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
            let fraction = (Double((parts.hour ?? 0) % 12) + Double(parts.minute ?? 0) / 60) / 12
            return RingReading(fraction: fraction, headline: now.formatted(.dateTime.weekday(.wide).day().month(.wide)),
                               // No AM or PM: it has to fit a wing of the closed notch.
                               short: now.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()),
                               rows: [.init(label: "Time", value: now.formatted(.dateTime.hour().minute().second()))])
        case .date:
            let calendar = Calendar.current
            let days = Double(calendar.range(of: .day, in: .month, for: now)?.count ?? 30)
            let day = calendar.component(.day, from: now)
            return RingReading(fraction: Double(day) / days, headline: now.formatted(.dateTime.weekday(.wide)),
                               short: now.formatted(.dateTime.day().month(.abbreviated)),
                               rows: [.init(label: now.formatted(.dateTime.day().month(.wide).year()), value: ""),
                                      .init(label: "Week", value: "\(calendar.component(.weekOfYear, from: now))")])
        case .nextEvent:
            guard let event = NotchService.shared.events.first(where: { $0.endDate > now }) else {
                return RingReading(fraction: nil, headline: "Next event", short: "–",
                                   rows: [.init(label: "Nothing in the next two days", value: "")])
            }
            let until = event.startDate.timeIntervalSince(now)
            // Fills over the last hour before it starts.
            let fraction = until <= 0 ? 1 : RingReading.clamp(1 - until / 3600)
            return RingReading(fraction: fraction, headline: event.title ?? "Event",
                               short: until <= 0 ? "Now" : Self.minutes(until),
                               rows: [.init(label: event.startDate.formatted(.dateTime.weekday().hour().minute()),
                                            value: event.location ?? "")])
        case .weather:
            let weather = NotchWeather.shared
            guard let reading = weather.reading else {
                return RingReading(fraction: nil, headline: "Weather", short: "–",
                                   rows: [.init(label: weather.status ?? "Loading", value: "")])
            }
            let look = NotchWeather.describe(reading.code, isDay: reading.isDay)
            let span = max(1, reading.high - reading.low)
            return RingReading(fraction: RingReading.clamp((reading.temperature - reading.low) / span), headline: reading.place,
                               short: "\(Int(reading.temperature.rounded()))°", rows: [
                .init(label: look.text, value: "\(Int(reading.temperature.rounded()))°"),
                .init(label: "High and low", value: "\(Int(reading.high.rounded()))° / \(Int(reading.low.rounded()))°"),
                .init(label: "Humidity", value: "\(Int(reading.humidity.rounded()))%"),
            ])
        case .devices:
            let devices = snapshot.peripheralBatteries
            guard let lowest = devices.min(by: { $0.percent < $1.percent }) else {
                return RingReading(fraction: nil, headline: "Devices", short: "–",
                                   rows: [.init(label: "No device reporting its battery", value: "")])
            }
            return RingReading(fraction: Double(lowest.percent) / 100, headline: "Devices",
                               rows: devices.map { .init(label: $0.name, value: "\($0.percent)%", fraction: Double($0.percent) / 100) })
        case .uptime:
            let up = ProcessInfo.processInfo.systemUptime
            let days = Int(up / 86_400), hours = Int(up.truncatingRemainder(dividingBy: 86_400) / 3600)
            // A week of uptime fills the ring: time to restart.
            return RingReading(fraction: RingReading.clamp(up / (7 * 86_400)), headline: "Uptime",
                               short: days > 0 ? "\(days)d" : "\(hours)h",
                               rows: [.init(label: "Up for", value: Self.duration(up))])
        case .clipboard:
            let entries = ClipboardHistoryService.shared.entries
            return RingReading(fraction: nil, headline: "Clipboard", short: "\(entries.count)",
                               rows: entries.prefix(3).map { .init(label: $0.preview, value: "") }
                                   .ifEmpty([.init(label: "Nothing copied yet", value: "")]))
        case .shelf:
            let items = ShelfService.shared.items
            return RingReading(fraction: nil, headline: "Shelf", short: "\(items.count)",
                               rows: [.init(label: items.isEmpty ? "Drop files on the notch to keep them here"
                                                                 : "\(items.count) waiting", value: "")])
        case .recording:
            let recorder = ScreenRecorderService.shared
            guard recorder.isRecording else {
                return RingReading(fraction: 0, headline: "Screen recording", short: "Off",
                                   rows: [.init(label: "Click to record", value: "")])
            }
            let seconds = TimeInterval(recorder.elapsedSeconds)
            return RingReading(fraction: 1, headline: "Recording", short: Self.clock(seconds),
                               rows: [.init(label: "Click to stop", value: Self.clock(seconds))])
        }
    }

    // MARK: - Formatting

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

    private static func speed(_ value: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file) + "/s"
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private static func minutes(_ seconds: TimeInterval) -> String {
        seconds >= 3600 ? "\(Int(seconds / 3600))h" : "\(Int(seconds / 60))m"
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// The default output's volume and mute, read straight from Core Audio.
    private static func outputVolume() -> (Double, Bool) {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
        else { return (0, false) }
        var volume = Float32(0)
        size = UInt32(MemoryLayout<Float32>.size)
        address = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                             mScope: kAudioDevicePropertyScopeOutput,
                                             mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume)
        var mute = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyMute
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &mute)
        return (Double(volume), mute != 0)
    }

    // MARK: - Snapshot

    func loadSnapshotPreview() {
        readings = [
            .claude: RingReading(fraction: 0.73, headline: "Claude Usage", rows: [
                .init(label: "Current session", value: "Resets in 51 min", fraction: 0.73),
                .init(label: "73% used", value: ""),
                .init(label: "All models", value: "Resets Thu 12:00", fraction: 0.07),
                .init(label: "7% used", value: ""),
            ]),
            .codex: RingReading(fraction: 0.21, headline: "Codex"),
            .cpu: RingReading(fraction: 0.52, headline: "CPU"),
            .memory: RingReading(fraction: 0.64, headline: "Memory"),
            .battery: RingReading(fraction: 0.88, headline: "Battery"),
            .volume: RingReading(fraction: 0.4, headline: "Volume"),
            .network: RingReading(fraction: 0.5, headline: "Network", short: "2.4M"),
            .focus: RingReading(fraction: 0.6, headline: "Focus timer", short: "14:58"),
        ]
    }
}

private extension Array {
    func ifEmpty(_ fallback: [Element]) -> [Element] { isEmpty ? fallback : self }
}
