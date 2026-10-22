import Combine
import Foundation
import IOKit
import IOKit.hid

/// Why a remap could not be written.
enum KeyRemapFailure: Equatable {
    /// Another app already maps that key on that keyboard.
    case foreignMapping
    /// hidutil refused the read, the write, or the readback.
    case systemRefused
}

/// Key remapping: a key on one keyboard arrives as another key, through the
/// system's own `hidutil` table. Rewriting happens below every app, so it
/// holds in password fields and inside apps that handle keys themselves,
/// which an event tap cannot do.
///
/// The table is shared with the super key, which owns its own entry on every
/// keyboard. Entries neither feature wrote are left untouched, and a rule that
/// wants a key somebody else already claimed is dropped rather than applied.
final class KeyRemapService: ObservableObject {
    static let shared = KeyRemapService()

    @Published private(set) var devices: [KeyRemapDevice] = []
    @Published private(set) var failure: KeyRemapFailure?
    /// Bound keys left without a spare key, all of them being taken.
    @Published private(set) var overflowCount = 0
    /// Bound keys exist but the event tap cannot run (no Accessibility, or
    /// the session is switched away), so they act as their plain keys.
    @Published private(set) var actionsWaiting = false

    private let hidutilPath = "/usr/bin/hidutil"
    private let queue = DispatchQueue(label: "com.nex.app.key-remap")
    private var notifyPort: IONotificationPortRef?
    private var matchedIterator: io_iterator_t = 0
    private var terminatedIterator: io_iterator_t = 0
    private var pendingApply: DispatchWorkItem?
    private var superKeyObserver: NSObjectProtocol?

    private init() {
        // Bound keys only send spare keys while the tap can answer them.
        SessionActivity.shared.onChange { [weak self] _ in
            DispatchQueue.main.async { self?.syncWithPreferences() }
        }
    }

    // MARK: - Preferences

    var rules: [KeyRemapRule] {
        KeyRemapSupport.decodeRules(
            UserDefaults.standard.string(forKey: DefaultsKey.keyRemapRules) ?? "")
    }

    /// Rules only take effect while the feature is installed and switched on.
    private var wantsMapping: Bool {
        AppFeature.keyRemap.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.keyRemapEnabled)
    }

    var twins: [String: [UInt64: UInt64]] {
        KeyRemapSupport.decodeTwins(UserDefaults.standard.string(forKey: DefaultsKey.keyRemapTwins) ?? "")
    }

    var bindings: [KeyRemapBinding] {
        KeyActionSupport.decodeBindings(
            UserDefaults.standard.string(forKey: DefaultsKey.keyRemapBindings) ?? "")
    }

    func setRules(_ rules: [KeyRemapRule]) {
        UserDefaults.standard.set(KeyRemapSupport.encodeRules(rules),
                                  forKey: DefaultsKey.keyRemapRules)
        syncWithPreferences()
    }

    func setRules(_ rules: [KeyRemapRule], bindings: [KeyRemapBinding]) {
        UserDefaults.standard.set(KeyRemapSupport.encodeRules(rules),
                                  forKey: DefaultsKey.keyRemapRules)
        UserDefaults.standard.set(KeyActionSupport.encodeBindings(bindings),
                                  forKey: DefaultsKey.keyRemapBindings)
        syncWithPreferences()
    }

    /// What the table and the tap should hold right now.
    private func currentPlan() -> KeyActionPlan {
        guard wantsMapping else { return KeyActionPlan() }
        return KeyActionSupport.plan(rules: rules,
                                     bindings: bindings,
                                     tapAvailable: KeyActionService.shared.canRun,
                                     twins: twins)
    }

    /// For quitting: bound keys go back to their plain keys, since nothing
    /// will be left to answer their spare keys. Launch puts them back.
    func dropActionsNow() {
        pendingApply?.cancel()
        pendingApply = nil
        KeyActionService.shared.suspend()
        let fallback = wantsMapping
            ? KeyActionSupport.plan(rules: rules, bindings: bindings, tapAvailable: false, twins: twins).hidRules
            : []
        queue.sync { _ = self.applyNow(rules: fallback) }
    }

    func syncWithPreferences() {
        let enabled = wantsMapping
        if enabled {
            startDeviceMonitoring()
        } else {
            stopDeviceMonitoring()
        }
        refreshDevices()
        scheduleApply()
    }

    /// Removes every entry this feature wrote, and waits for it. For the
    /// uninstaller: quitting on its own leaves the rules in place on purpose.
    func clearNow() {
        KeyActionService.shared.suspend()
        stopDeviceMonitoring()
        pendingApply?.cancel()
        pendingApply = nil
        queue.sync { _ = self.applyNow(rules: []) }
    }

    /// Entries an earlier run wrote and still owes a removal.
    static var hasAppliedRules: Bool {
        !KeyRemapSupport.decodeRules(
            UserDefaults.standard.string(forKey: DefaultsKey.keyRemapAppliedRules) ?? "").isEmpty
    }

    /// The mapping table lives in the driver, so it survives the app but not a
    /// restart. Applying at launch is what carries the rules across a reboot,
    /// and it also writes over whatever a crash left behind.
    func applyAtLaunch() {
        syncWithPreferences()
    }

    // MARK: - Devices

    func refreshDevices() {
        // Walking the IO registry is a chain of Mach calls; it runs on the
        // service queue so launch and every keyboard plug stay off the main
        // thread, and only the result is published there.
        queue.async {
            let found = Self.connectedKeyboards()
            DispatchQueue.main.async {
                if self.devices != found { self.devices = found }
            }
        }
    }

    /// Every keyboard in the IO registry, read straight from its properties.
    /// No HID device is opened, so this needs no Input Monitoring permission.
    private static func connectedKeyboards() -> [KeyRemapDevice] {
        guard let matching = IOServiceMatching("IOHIDDevice") else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var result: [KeyRemapDevice] = []
        var seen = Set<String>()
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard isKeyboard(service) else { continue }
            // The built-in keyboard publishes no vendor or product id at all,
            // and `hidutil` matches it as vendor 0, product 0. Dropping it for
            // a missing property is what kept it out of the list.
            let vendor = number(service, kIOHIDVendorIDKey) ?? 0
            let product = number(service, kIOHIDProductIDKey) ?? 0
            let id = KeyRemapSupport.deviceID(vendorID: vendor, productID: product)
            guard seen.insert(id).inserted else { continue }
            let name = string(service, kIOHIDProductKey) ?? "Keyboard \(id)"
            let builtIn = number(service, kIOHIDBuiltInKey) == 1
            result.append(KeyRemapDevice(vendorID: vendor,
                                         productID: product,
                                         name: name,
                                         isBuiltIn: builtIn))
        }
        // Built-in first, then by name, so the list does not reshuffle when a
        // keyboard reconnects.
        return result.sorted {
            $0.isBuiltIn != $1.isBuiltIn ? $0.isBuiltIn : $0.name < $1.name
        }
    }

    /// A keyboard is one that reports the keyboard usage, as its primary
    /// usage or anywhere in its usage pairs. Combo devices (a keyboard whose
    /// media keys come first) only say so in the pairs.
    private static func isKeyboard(_ service: io_service_t) -> Bool {
        if number(service, kIOHIDPrimaryUsagePageKey) == 1,
           number(service, kIOHIDPrimaryUsageKey) == 6 { return true }
        let pairs = IORegistryEntryCreateCFProperty(
            service, kIOHIDDeviceUsagePairsKey as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [[String: Int]] ?? []
        return pairs.contains {
            $0[kIOHIDDeviceUsagePageKey] == 1 && $0[kIOHIDDeviceUsageKey] == 6
        }
    }

    private static func number(_ service: io_service_t, _ key: String) -> Int? {
        let value = IORegistryEntryCreateCFProperty(service, key as CFString,
                                                    kCFAllocatorDefault, 0)
        return (value?.takeRetainedValue() as? NSNumber)?.intValue
    }

    private static func string(_ service: io_service_t, _ key: String) -> String? {
        let value = IORegistryEntryCreateCFProperty(service, key as CFString,
                                                    kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? String
    }

    // MARK: - Device monitoring

    private func startDeviceMonitoring() {
        if superKeyObserver == nil {
            // The super key writes the same table across every keyboard, which
            // drops the per-keyboard entries. Its own write announces itself,
            // and the rules go back on top.
            superKeyObserver = NotificationCenter.default.addObserver(
                forName: SuperKeyService.mappingDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleApply()
            }
        }
        guard notifyPort == nil else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)

        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let callback: IOServiceMatchingCallback = { context, iterator in
            // The iterator must be drained or the notification never fires again.
            while case let service = IOIteratorNext(iterator), service != 0 {
                IOObjectRelease(service)
            }
            guard let context else { return }
            let service = Unmanaged<KeyRemapService>.fromOpaque(context).takeUnretainedValue()
            service.refreshDevices()
            service.scheduleApply()
        }

        for (type, iterator) in [(kIOMatchedNotification, \KeyRemapService.matchedIterator),
                                 (kIOTerminatedNotification, \KeyRemapService.terminatedIterator)] {
            guard let matching = IOServiceMatching("IOHIDDevice") else { continue }
            var handle: io_iterator_t = 0
            let status = IOServiceAddMatchingNotification(
                port, type, matching, callback, context, &handle)
            guard status == KERN_SUCCESS else { continue }
            self[keyPath: iterator] = handle
            while case let service = IOIteratorNext(handle), service != 0 {
                IOObjectRelease(service)
            }
        }
    }

    private func stopDeviceMonitoring() {
        if let superKeyObserver {
            NotificationCenter.default.removeObserver(superKeyObserver)
            self.superKeyObserver = nil
        }
        for iterator in [matchedIterator, terminatedIterator] where iterator != 0 {
            IOObjectRelease(iterator)
        }
        matchedIterator = 0
        terminatedIterator = 0
        if let notifyPort {
            IONotificationPortDestroy(notifyPort)
            self.notifyPort = nil
        }
    }

    // MARK: - Applying

    /// A keyboard announces itself before its driver has published the
    /// mapping property, and a burst of rule edits should write once.
    private func scheduleApply() {
        pendingApply?.cancel()
        let plan = currentPlan()
        let wanted = plan.hidRules
        // The tap learns the new spare keys first, so a spare key the table
        // starts sending is never left unanswered.
        KeyActionService.shared.update(actions: plan.actions)
        overflowCount = plan.overflow.count
        actionsWaiting = wantsMapping && !bindings.isEmpty && !KeyActionService.shared.canRun
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.queue.async {
                let failure = self.applyNow(rules: wanted)
                DispatchQueue.main.async { self.failure = failure }
            }
        }
        pendingApply = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Writes the wanted table to every keyboard, and answers with the reason
    /// it could not be done. `rules` empty clears what this feature owns.
    private func applyNow(rules: [KeyRemapRule]) -> KeyRemapFailure? {
        let applied = KeyRemapSupport.decodeRules(
            UserDefaults.standard.string(forKey: DefaultsKey.keyRemapAppliedRules) ?? "")
        guard !rules.isEmpty || !applied.isEmpty else { return nil }

        let shared = Self.superKeyEntries()
        var failure: KeyRemapFailure?
        for device in Self.connectedKeyboards() {
            if let deviceFailure = write(rules: rules,
                                         applied: applied,
                                         shared: shared,
                                         device: device) {
                failure = deviceFailure
            }
        }
        // Write-ahead is pointless here: the table lives in the driver, not on
        // disk, so the next launch re-reads it anyway. The marker only says
        // which entries may be removed as ours.
        UserDefaults.standard.set(KeyRemapSupport.encodeRules(rules),
                                  forKey: DefaultsKey.keyRemapAppliedRules)
        return failure
    }

    private func write(rules: [KeyRemapRule],
                       applied: [KeyRemapRule],
                       shared: [SuperKeyMapping],
                       device: KeyRemapDevice) -> KeyRemapFailure? {
        let matching = KeyRemapSupport.matchingArgument(vendorID: device.vendorID,
                                                        productID: device.productID)
        let report = Shell.run(hidutilPath,
                               ["property", "--matching", matching,
                                "--get", SuperKeySupport.userMappingProperty])
        guard report.status == 0 else { return .systemRefused }
        let current = SuperKeySupport.parseMappings(report.output)

        // Ours: what this feature has written on this keyboard, or is about to.
        let ownSources = Set(
            KeyRemapSupport.rules(rules, forDevice: device.id).map(\.source)
                + KeyRemapSupport.rules(applied, forDevice: device.id).map(\.source))
        let sharedSources = Set(shared.map(\.source))
        let foreign = current.filter {
            !ownSources.contains($0.source) && !sharedSources.contains($0.source)
        }
        let wanted = KeyRemapSupport.entries(rules: rules,
                                             deviceID: device.id,
                                             sharedEntries: shared,
                                             foreignEntries: foreign)
        let dropped = KeyRemapSupport.rules(rules, forDevice: device.id).contains { rule in
            foreign.contains { $0.source == rule.source }
        }
        if SuperKeySupport.mappingsMatch(current, wanted) {
            return dropped ? .foreignMapping : nil
        }

        let write = Shell.run(hidutilPath,
                              ["property", "--matching", matching,
                               "--set", SuperKeySupport.mappingArgument(wanted)])
        guard write.status == 0 else { return .systemRefused }
        let readback = Shell.run(hidutilPath,
                                 ["property", "--matching", matching,
                                  "--get", SuperKeySupport.userMappingProperty])
        guard readback.status == 0,
              SuperKeySupport.mappingsMatch(SuperKeySupport.parseMappings(readback.output), wanted)
        else { return .systemRefused }
        return dropped ? .foreignMapping : nil
    }

    /// The super key's entry, which belongs on every keyboard while it is on.
    /// Read from the marker it writes, so this never has to reach into its
    /// service and its state stays the one authority.
    private static func superKeyEntries() -> [SuperKeyMapping] {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.superKeyMappingApplied),
              let raw = UserDefaults.standard.string(forKey: DefaultsKey.superKeyMappedSource),
              let source = SuperKeySource(rawValue: raw)
        else { return [] }
        return [SuperKeyMapping(source: source.usage, destination: SuperKeySupport.triggerUsage)]
    }
}
