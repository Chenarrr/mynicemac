import ApplicationServices
import CoreGraphics
import Foundation

/// A tap on either Command key, alone, opens Mission Control. Command stays
/// exactly what it is everywhere else: this only listens, it never remaps
/// the key, so Command-click and every Command shortcut keep working.
final class CommandTapService {
    static let shared = CommandTapService()

    private let lock = NSLock()
    private var detector = CommandTapDetector()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    var isEnabled: Bool {
        AppFeature.superKey.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.commandTapMissionControl)
    }

    func syncWithPreferences() {
        let wanted = isEnabled && SessionActivity.shared.isActive && AXIsProcessTrusted()
        lock.lock()
        let running = tap != nil
        lock.unlock()
        if wanted, !running { start() }
        if !wanted, running { stop() }
    }

    func suspend() { stop() }

    private func start() {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.otherMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let tap = NexEventTap.create(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                Unmanaged<CommandTapService>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
        lock.lock()
        self.tap = tap
        self.source = source
        detector = CommandTapDetector()
        lock.unlock()
        PointerTapRunLoop.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stop() {
        lock.lock()
        let tap = self.tap
        let source = self.source
        self.tap = nil
        self.source = nil
        lock.unlock()
        guard let tap, let source else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        PointerTapRunLoop.remove(source, invalidating: tap)
    }

    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = self.tap
            lock.unlock()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let fire: Bool
        lock.lock()
        if type == .flagsChanged {
            let flags = event.flags
            let others: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]
            fire = detector.flagsChanged(commandDown: flags.contains(.maskCommand),
                                         otherModifiersDown: !flags.intersection(others).isEmpty,
                                         at: ProcessInfo.processInfo.systemUptime)
        } else {
            detector.otherEvent()
            fire = false
        }
        lock.unlock()
        if fire {
            DispatchQueue.main.async { SuperKeyService.showMissionControl() }
        }
    }
}
