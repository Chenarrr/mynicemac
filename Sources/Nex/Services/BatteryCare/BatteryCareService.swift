import AppKit
import IOKit
import IOKit.ps
import SwiftUI

/// Keeps the battery at a chosen charge: stops charging at
/// the limit, lets it drift down a sailing range before charging again,
/// can run the Mac from the battery while plugged in to bring the charge
/// down, tops up to 100% once on request, and pauses charging when the
/// battery runs warm.
///
/// The charger is switched through `nex-battery`, a tiny root tool copied to
/// /Library/PrivilegedHelperTools (root only) with a sudoers rule for its
/// four commands. Charging is
/// always handed back to the system when the feature is turned off or the
/// app quits.
final class BatteryCareService: ObservableObject {
    static let shared = BatteryCareService()

    /// Every folder above it is root owned and closed to everyone else, so
    /// the binary the rule names cannot be swapped by the user.
    static let toolDirectory = "/Library/PrivilegedHelperTools"
    static let toolPath = "/Library/PrivilegedHelperTools/com.nex.battery"
    static let rulePath = "/etc/sudoers.d/nex-battery"
    /// Bumped whenever the tool learns a command the sudoers rule must
    /// allow; an older setup asks to be refreshed.
    static let setupVersion = 2

    @Published private(set) var reading: BatteryCareReading?
    @Published private(set) var command = BatteryCareCommand.normal
    @Published private(set) var isInstalled = false
    @Published private(set) var isSupported = true
    @Published private(set) var lastError: String?

    private let queue = DispatchQueue(label: "com.nex.battery-care", qos: .utility)
    private var runLoopSource: CFRunLoopSource?
    private var timer: Timer?
    /// What was last sent to the charger, so nothing is re-sent needlessly.
    private var applied: BatteryCareCommand?
    private var appliedLED: String?
    private var sleepObservers: [NSObjectProtocol] = []
    private var asleep = false

    var needsSetupUpdate: Bool {
        isInstalled && UserDefaults.standard.integer(forKey: DefaultsKey.batteryCareSetupVersion) < Self.setupVersion
    }

    var calibration: BatteryCalibrationPhase? {
        UserDefaults.standard.string(forKey: DefaultsKey.batteryCareCalibration).flatMap(BatteryCalibrationPhase.init)
    }

    func startCalibration() {
        UserDefaults.standard.set(BatteryCalibrationPhase.chargeFull.rawValue, forKey: DefaultsKey.batteryCareCalibration)
        UserDefaults.standard.removeObject(forKey: DefaultsKey.batteryCareCalibrationHoldUntil)
        objectWillChange.send()
        evaluate()
    }

    func stopCalibration() {
        UserDefaults.standard.removeObject(forKey: DefaultsKey.batteryCareCalibration)
        objectWillChange.send()
        evaluate()
    }

    private init() {}

    var policy: BatteryCarePolicy {
        let defaults = UserDefaults.standard
        return BatteryCarePolicy(
            enabled: AppFeature.batteryCare.isAvailable && defaults.bool(forKey: DefaultsKey.batteryCareEnabled),
            limit: defaults.integer(forKey: DefaultsKey.batteryCareLimit),
            sailing: defaults.integer(forKey: DefaultsKey.batteryCareSailing),
            discharge: defaults.bool(forKey: DefaultsKey.batteryCareDischarge),
            topUp: defaults.bool(forKey: DefaultsKey.batteryCareTopUp),
            heatProtection: defaults.bool(forKey: DefaultsKey.batteryCareHeatProtection),
            heatLimit: defaults.double(forKey: DefaultsKey.batteryCareHeatLimit),
            calibration: calibration)
    }

    var stateLine: String {
        guard let reading else { return "No battery" }
        return BatteryCareDecision.state(for: reading, command: command, policy: policy)
    }

    func syncWithPreferences() {
        isInstalled = Self.toolIsInstalled
        let active = AppFeature.batteryCare.isAvailable
        if active, runLoopSource == nil { startWatching() }
        if !active { stopWatching() }
        evaluate()
        BatteryCareStatusItem.shared.sync()
    }

    // MARK: - Watching

    private func startWatching() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<BatteryCareService>.fromOpaque(context).takeUnretainedValue().evaluate()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
        // Temperature has no notification of its own; a slow look covers
        // heat protection and the readout.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.evaluate() }
        timer.tolerance = 15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        let workspace = NSWorkspace.shared.notificationCenter
        sleepObservers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.willSleep()
        })
        sleepObservers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.asleep = false
            self?.evaluate()
        })
    }

    /// "Stop charging when sleeping": a Mac left plugged in overnight
    /// stays where it is instead of creeping up to the limit.
    private func willSleep() {
        asleep = true
        guard policy.enabled, isInstalled, calibration == nil, !policy.topUp,
              UserDefaults.standard.bool(forKey: DefaultsKey.batteryCareStopWhenSleeping) else { return }
        let hold = BatteryCareCommand(allowCharging: false, adapterEnabled: true)
        guard applied != hold else { return }
        applied = hold
        // Synchronous: the Mac may be asleep before an async write runs.
        _ = Self.run(["charge", "off"])
    }

    private func stopWatching() {
        sleepObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        sleepObservers = []
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode) }
        runLoopSource = nil
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Deciding

    func evaluate() {
        guard let reading = Self.readBattery() else {
            self.reading = nil
            return
        }
        self.reading = reading
        let defaults = UserDefaults.standard
        defaults.set(BatteryHistory.appending(reading.percent, at: Date().timeIntervalSince1970,
                                              to: defaults.string(forKey: DefaultsKey.batteryCareHistory)),
                     forKey: DefaultsKey.batteryCareHistory)
        var policy = self.policy
        if policy.topUp, reading.percent >= 100 {
            UserDefaults.standard.set(false, forKey: DefaultsKey.batteryCareTopUp)
            policy.topUp = false
        }
        if let phase = policy.calibration {
            let defaults = UserDefaults.standard
            if phase == .hold, defaults.object(forKey: DefaultsKey.batteryCareCalibrationHoldUntil) == nil {
                defaults.set(Date().addingTimeInterval(3600), forKey: DefaultsKey.batteryCareCalibrationHoldUntil)
            }
            let holdUntil = defaults.object(forKey: DefaultsKey.batteryCareCalibrationHoldUntil) as? Date
            if let next = phase.next(percent: reading.percent, holdDone: holdUntil.map { Date() >= $0 } ?? false) {
                if let next {
                    defaults.set(next.rawValue, forKey: DefaultsKey.batteryCareCalibration)
                } else {
                    defaults.removeObject(forKey: DefaultsKey.batteryCareCalibration)
                    defaults.removeObject(forKey: DefaultsKey.batteryCareCalibrationHoldUntil)
                    Notifier.post(title: "Battery calibrated", body: "Back to your \(policy.limit)% limit.")
                }
                policy.calibration = next
                objectWillChange.send()
            }
        }
        let next = BatteryCareDecision.command(for: reading, policy: policy,
                                               currentlyInhibited: !(applied ?? .normal).allowCharging)
        if command != next {
            withAnimation(AppAppearanceController.shared.motion.spring) { command = next }
        }
        updateLED(reading: reading, command: next, policy: policy)
        BatteryCareStatusItem.shared.refresh()
        // While asleep the sleep hold stands; wake re-evaluates.
        if asleep { return }
        guard isInstalled, next != applied else { return }
        // Nothing to undo when the feature is off and nothing was changed.
        if !policy.enabled, applied == nil { return }
        apply(next)
    }

    private func apply(_ next: BatteryCareCommand) {
        applied = next
        queue.async { [weak self] in
            let charge = Self.run(["charge", next.allowCharging ? "on" : "off"])
            let adapter = Self.run(["adapter", next.adapterEnabled ? "on" : "off"])
            DispatchQueue.main.async {
                guard let self else { return }
                if charge && adapter {
                    self.lastError = nil
                } else {
                    self.lastError = "The charger did not accept the change. Set up Battery Care again."
                    self.applied = nil
                }
                if next == .normal, !self.policy.enabled { self.applied = nil }
            }
        }
    }

    /// The MagSafe light: green once the limit holds, orange
    /// while charging or discharging toward it; off or left to the system
    /// when chosen.
    private func updateLED(reading: BatteryCareReading, command: BatteryCareCommand, policy: BatteryCarePolicy) {
        guard isInstalled, !needsSetupUpdate, reading.pluggedIn else { return }
        let mode = UserDefaults.standard.string(forKey: DefaultsKey.batteryCareLED) ?? "system"
        let wanted: String
        switch mode {
        case "off": wanted = "off"
        case "limit" where policy.enabled:
            let holding = !command.allowCharging && command.adapterEnabled
            wanted = holding || reading.percent >= 100 ? "green" : "orange"
        default: wanted = "auto"
        }
        guard wanted != appliedLED else { return }
        appliedLED = wanted
        queue.async { _ = Self.run(["led", wanted]) }
    }

    /// Hands charging back to the system before the app goes away.
    func restoreBeforeTermination() {
        if appliedLED != nil, appliedLED != "auto" { _ = Self.run(["led", "auto"]) }
        guard applied != nil, applied != .normal else { return }
        _ = Self.run(["charge", "on"])
        _ = Self.run(["adapter", "on"])
        applied = nil
    }

    func topUpNow() {
        UserDefaults.standard.set(true, forKey: DefaultsKey.batteryCareTopUp)
        evaluate()
    }

    // MARK: - Setup

    static var toolIsInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: toolPath) && FileManager.default.fileExists(atPath: rulePath)
    }

    /// Copies the tool to a root-owned place and allows exactly its four
    /// commands without a password. One administrator prompt.
    func install(completion: @escaping (Bool) -> Void) {
        guard let bundled = Bundle.main.privateFrameworksURL?.appendingPathComponent("nex-battery").path,
              FileManager.default.isExecutableFile(atPath: bundled), !bundled.contains("'") else {
            completion(false)
            return
        }
        let tool = Self.toolPath
        let commands = ["charge on", "charge off", "adapter on", "adapter off",
                        "led auto", "led off", "led green", "led orange"]
        let rule = "#\(getuid()) ALL=(root) NOPASSWD: " + commands.map { "\(tool) \($0)" }.joined(separator: ", ")
        let directory = Self.toolDirectory
        let command = "mkdir -p \(directory) && chown root:wheel \(directory) && chmod 1755 \(directory)"
            + " && rm -f \(tool) && cp '\(bundled)' \(tool) && chown root:wheel \(tool) && chmod 0755 \(tool)"
            + " && mkdir -p /etc/sudoers.d && echo '\(rule)' > \(Self.rulePath) && chmod 0440 \(Self.rulePath)"
            + " && /usr/sbin/visudo -c -f \(Self.rulePath) || { rm -f \(Self.rulePath); exit 1; }"
        AdminShell.run(command, prompt: "Nex wants to set up Battery Care so it can stop charging at your limit.") { [weak self] ok in
            DispatchQueue.main.async {
                if ok { UserDefaults.standard.set(Self.setupVersion, forKey: DefaultsKey.batteryCareSetupVersion) }
                self?.isInstalled = Self.toolIsInstalled
                self?.refreshSupport()
                self?.evaluate()
                completion(ok)
            }
        }
    }

    func uninstall(completion: @escaping (Bool) -> Void) {
        restoreBeforeTermination()
        AdminShell.run("rm -f \(Self.toolPath) \(Self.rulePath)",
                       prompt: "Nex wants to remove Battery Care.") { [weak self] ok in
            DispatchQueue.main.async {
                self?.isInstalled = Self.toolIsInstalled
                completion(ok)
            }
        }
    }

    func refreshSupport() {
        queue.async { [weak self] in
            let status = Shell.run(Self.toolPath, ["status"])
            let supported = status.status == 0 && status.output.contains(#""supported":true"#)
            DispatchQueue.main.async { self?.isSupported = supported || !Self.toolIsInstalled }
        }
    }

    private static func run(_ arguments: [String]) -> Bool {
        Shell.run("/usr/bin/sudo", ["-n", toolPath] + arguments).status == 0
    }

    // MARK: - Reading

    static func readBattery() -> BatteryCareReading? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = unmanaged?.takeRetainedValue() as? [String: Any],
              (properties["BatteryInstalled"] as? Bool) ?? true else { return nil }
        let current = properties["CurrentCapacity"] as? Int ?? 0
        let max = properties["MaxCapacity"] as? Int ?? 100
        // Apple Silicon reports percent directly; older Macs report mAh.
        let percent = max <= 100 ? current : Int((Double(current) / Double(Swift.max(1, max)) * 100).rounded())
        let design = properties["DesignCapacity"] as? Int
        let rawMax = properties["AppleRawMaxCapacity"] as? Int ?? properties["NominalChargeCapacity"] as? Int
        let health = design.flatMap { design in rawMax.map { Int((Double($0) / Double(Swift.max(1, design)) * 100).rounded()) } }
        let amperage = properties["InstantAmperage"] as? Int ?? properties["Amperage"] as? Int
        let voltage = properties["Voltage"] as? Int
        let watts = amperage.flatMap { amps in voltage.map { Double(amps) * Double($0) / 1_000_000 } }
        return BatteryCareReading(
            percent: Swift.min(100, Swift.max(0, percent)),
            pluggedIn: properties["ExternalConnected"] as? Bool ?? false,
            isCharging: properties["IsCharging"] as? Bool ?? false,
            temperature: (properties["Temperature"] as? Int).map { Double($0) / 100 },
            health: health.map { Swift.min(100, $0) },
            cycles: properties["CycleCount"] as? Int,
            watts: watts)
    }
}
