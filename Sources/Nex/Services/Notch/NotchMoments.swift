import AppKit
import Combine
import IOBluetooth
import IOKit.ps

/// Short moments the closed notch flashes for a few seconds: power plugged
/// in or out, a device connecting, a meeting about to start, a Claude limit
/// nearly used, something landing on the Shelf. Each one has its own switch;
/// with the notch off nothing here watches anything.
@MainActor
final class NotchMoments: NSObject {
    static let shared = NotchMoments()

    enum Moment: String, CaseIterable, Identifiable {
        case charging, devices, focusDone, events, claude, shelf, mic
        var id: String { rawValue }

        var key: String {
            switch self {
            case .charging: DefaultsKey.notchMomentCharging
            case .devices: DefaultsKey.notchMomentDevices
            case .focusDone: DefaultsKey.notchMomentFocusDone
            case .events: DefaultsKey.notchMomentEvents
            case .claude: DefaultsKey.notchMomentClaude
            case .shelf: DefaultsKey.notchMomentShelf
            case .mic: DefaultsKey.notchMomentMic
            }
        }

        var title: String {
            switch self {
            case .charging: "Power plugged in or out"
            case .devices: "AirPods and devices connecting"
            case .focusDone: "Focus session done"
            case .events: "Event in five minutes"
            case .claude: "Claude limit nearly used"
            case .shelf: "Something added to the Shelf"
            case .mic: "Microphone muted or back on"
            }
        }

        var symbol: String {
            switch self {
            case .charging: "bolt.fill"
            case .devices: "airpodspro"
            case .focusDone: "checkmark.circle.fill"
            case .events: "calendar.badge.clock"
            case .claude: "sparkle"
            case .shelf: "tray.and.arrow.down.fill"
            case .mic: "mic.slash.fill"
            }
        }

        var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    }

    private var powerSource: CFRunLoopSource?
    private var onAC: Bool?
    private var connectNote: IOBluetoothUserNotification?
    /// One per connected device, so its leaving shows too.
    private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]
    /// Registering reports every device already connected; those are not
    /// news, so the first moments after it are let pass.
    private var connectWatchSince = Date.distantPast
    private var eventTimer: Timer?
    private var flashedEvents = Set<String>()
    private var claudeWarned = false
    private var shelfCount = 0
    private var cancellables = Set<AnyCancellable>()

    /// Starts or stops each watcher to match the switches.
    func sync(running: Bool) {
        let wants = { (moment: Moment) in running && moment.isOn }

        if wants(.charging), powerSource == nil {
            onAC = Self.isOnAC()
            let context = Unmanaged.passUnretained(self).toOpaque()
            powerSource = IOPSNotificationCreateRunLoopSource({ context in
                guard let context else { return }
                let moments = Unmanaged<NotchMoments>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async { MainActor.assumeIsolated { moments.powerChanged() } }
            }, context)?.takeRetainedValue()
            if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        } else if !wants(.charging), let source = powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = nil
        }

        // Only once Bluetooth is allowed: asked for in Notch settings, never
        // at launch (see `BluetoothPermission`).
        if wants(.devices), connectNote == nil, BluetoothPermission.isAllowed {
            connectWatchSince = Date()
            connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        } else if !wants(.devices) {
            connectNote?.unregister()
            connectNote = nil
            disconnectNotes.values.forEach { $0.unregister() }
            disconnectNotes = [:]
        }

        if wants(.events), eventTimer == nil {
            let timer = Timer(timeInterval: 30, repeats: true) { _ in
                MainActor.assumeIsolated { NotchMoments.shared.checkEvents() }
            }
            timer.tolerance = 10
            RunLoop.main.add(timer, forMode: .common)
            eventTimer = timer
        } else if !wants(.events) {
            eventTimer?.invalidate()
            eventTimer = nil
        }

        cancellables.removeAll()
        // Each of these follows another feature, read only while it is
        // installed: a moment never wakes a feature someone removed.
        if wants(.claude), AppFeature.claudeUsage.isAvailable {
            ClaudeUsageStore.shared.objectWillChange
                .debounce(for: .seconds(1), scheduler: RunLoop.main)
                .sink { _ in MainActor.assumeIsolated { NotchMoments.shared.checkClaude() } }
                .store(in: &cancellables)
        }
        if wants(.mic), AppFeature.micMute.isAvailable {
            MicMuteService.shared.$isMuted
                .dropFirst()
                .removeDuplicates()
                .receive(on: RunLoop.main)
                .sink { muted in
                    MainActor.assumeIsolated {
                        NotchMoments.shared.flash(.mic, symbol: muted ? "mic.slash.fill" : "mic.fill",
                                                  text: muted ? "Mic off" : "Mic on", warn: muted, duration: 1.8)
                    }
                }
                .store(in: &cancellables)
        }
        if wants(.shelf), AppFeature.shelf.isAvailable {
            shelfCount = ShelfService.shared.items.count
            ShelfService.shared.$items
                .map(\.count)
                .removeDuplicates()
                .receive(on: RunLoop.main)
                .sink { count in MainActor.assumeIsolated { NotchMoments.shared.shelfChanged(count) } }
                .store(in: &cancellables)
        }
    }

    /// Asks for Bluetooth, then starts watching devices once it is allowed.
    func askForBluetooth() {
        BluetoothPermission.shared.ask { NotchMoments.shared.sync(running: NotchService.shared.isEnabled) }
    }

    /// Called by the focus timer as a session ends.
    func focusFinished(sessionsToday: Int) {
        guard Moment.focusDone.isOn else { return }
        flash(.focusDone, text: "Done · \(sessionsToday) today", duration: 4)
    }

    // MARK: - Watchers

    private func powerChanged() {
        let now = Self.isOnAC()
        defer { onAC = now }
        guard let before = onAC, before != now else { return }
        let percent = Self.chargePercent().map { " \($0)%" } ?? ""
        flash(.charging, symbol: now ? "bolt.fill" : "battery.75percent",
              text: (now ? "Charging" : "On battery") + percent, duration: 3)
    }

    /// IOBluetooth calls this on a thread of its own; the notch's windows may
    /// only be touched on the main thread, so the moment is handed over there.
    /// The device's own picture, its name and its battery as a ring: what
    /// the system's Bluetooth menu would show, beside the camera.
    @objc nonisolated private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let name = device.name ?? "Device"
        let symbol = NotchBluetooth.symbol(for: device)
        let address = device.addressString ?? name
        // Paired headphones report their battery a moment after connecting.
        let battery = NotchBluetooth.battery(of: device)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let moments = NotchMoments.shared
                if moments.disconnectNotes[address] == nil {
                    moments.disconnectNotes[address] = device.register(
                        forDisconnectNotification: moments, selector: #selector(NotchMoments.deviceDisconnected(_:device:)))
                }
                guard Date().timeIntervalSince(moments.connectWatchSince) > 3 else { return }
                moments.flashDevice(symbol: symbol, name: name, battery: battery, detail: nil)
                if battery == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        guard let later = NotchBluetooth.battery(of: device) else { return }
                        moments.flashDevice(symbol: symbol, name: name, battery: later, detail: nil)
                    }
                }
            }
        }
    }

    @objc nonisolated private func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let name = device.name ?? "Device"
        let symbol = NotchBluetooth.symbol(for: device)
        let address = device.addressString ?? name
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let moments = NotchMoments.shared
                moments.disconnectNotes.removeValue(forKey: address)?.unregister()
                moments.flashDevice(symbol: symbol, name: name, battery: nil, detail: "Disconnected")
            }
        }
    }

    /// The system's own island already announces devices and power; saying
    /// it twice in the same spot is noise.
    private func systemSays(_ moment: Moment) -> Bool {
        NotchService.shared.geometry?.systemIsland == true && (moment == .devices || moment == .charging)
    }

    private func flashDevice(symbol: String, name: String, battery: Int?, detail: String?) {
        guard Moment.devices.isOn, !systemSays(.devices) else { return }
        if detail == nil { PetBrain.shared.reactToMoment(.happy, for: 3, sound: .happy) }
        NotchService.shared.flash(NotchHUD(kind: .note(symbol: symbol, warn: false), muted: detail != nil, text: name,
                                           battery: battery, detail: detail),
                                  duration: 3)
    }

    private func checkEvents() {
        let now = Date()
        NotchService.shared.refreshEvents()
        for event in NotchService.shared.events {
            let until = event.startDate.timeIntervalSince(now)
            guard until > 0, until <= 5 * 60, let id = event.eventIdentifier, flashedEvents.insert(id).inserted else { continue }
            flash(.events, text: event.title ?? "Event", duration: 8)
            return
        }
    }

    private func checkClaude() {
        let store = ClaudeUsageStore.shared
        guard let account = store.accounts.first, let usage = store.states[account.id]?.snapshot else { return }
        let session = usage.session.percent(at: Date())
        if session >= 90, !claudeWarned {
            claudeWarned = true
            flash(.claude, text: "Claude \(Int(session))%", warn: true, duration: 4)
        } else if session < 80 {
            claudeWarned = false
        }
    }

    private func shelfChanged(_ count: Int) {
        defer { shelfCount = count }
        guard count > shelfCount else { return }
        flash(.shelf, text: "\(count) on Shelf", duration: 2.5)
    }

    private func flash(_ moment: Moment, symbol: String? = nil, text: String, until: Date? = nil,
                       warn: Bool = false, duration: TimeInterval) {
        guard moment.isOn, !systemSays(moment) else { return }
        switch moment {
        case .claude: PetBrain.shared.reactToMoment(.alert, for: duration, sound: .alert)
        case .events: PetBrain.shared.reactToMoment(.alert, for: duration, sound: .alert)
        case .mic: PetBrain.shared.reactToMoment(warn ? .sleepy : .idle, for: duration)
        case .charging:
            // Plugged in, the pet charges up; unplugged, it just carries on.
            if symbol == "bolt.fill" { PetBrain.shared.reactToMoment(.charging, for: duration + 1, sound: .zap) }
        case .focusDone, .devices, .shelf: PetBrain.shared.reactToMoment(.happy, for: duration, sound: .happy)
        }
        NotchService.shared.flash(NotchHUD(kind: .note(symbol: symbol ?? moment.symbol, warn: warn), text: text, until: until),
                                  duration: duration)
    }

    // MARK: - Power

    private static func isOnAC() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return type == kIOPMACPowerKey
    }

    private static func chargePercent() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return current * 100 / max
        }
        return nil
    }
}
