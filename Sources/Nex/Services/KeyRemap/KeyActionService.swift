import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Carries out per-key actions. The mapping table sends a bound key as a
/// spare key on its own keyboard only; this tap swallows the spare key and
/// posts what the binding says for the modifiers held. Other keyboards never
/// send a spare key, so they pass through untouched.
///
/// Like every event tap it is blind in password fields, where macOS turns on
/// secure input; plain swaps live in the mapping table and still hold there.
final class KeyActionService {
    static let shared = KeyActionService()

    /// Marks the events this service posts, so its own tap lets them through.
    private static let syntheticMarker: Int64 = 0x4E45_584B_4559 // "NEXKEY"

    private let lock = NSLock()
    private var actions: [Int64: KeyActionEntry] = [:]
    /// What each held spare key went down as, so its key-up matches even when
    /// the modifiers change in between.
    private var pressed: [Int64: KeyActionResolution] = [:]
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?

    private init() {}

    /// Whether the tap can run at all; the mapping table only sends spare keys
    /// while this holds, so a key never goes dead.
    var canRun: Bool {
        AXIsProcessTrusted() && SessionActivity.shared.isActive
    }

    /// Installs the actions and starts or stops the tap to match. Called by
    /// the remap service whenever it writes the table.
    func update(actions: [Int64: KeyActionEntry]) {
        lock.withLock {
            self.actions = actions
            pressed = pressed.filter { actions[$0.key] != nil }
        }
        if actions.isEmpty || !canRun {
            stop()
        } else {
            start()
        }
    }

    /// Drops every action and stops the tap; the remap service takes the
    /// spare keys out of the table alongside.
    func suspend() {
        update(actions: [:])
    }

    // MARK: - Tap lifecycle

    private func start() {
        let thread: Thread? = lock.withLock {
            guard tapThread == nil else { return nil }
            let thread = Thread { [weak self] in self?.runTap() }
            thread.name = "Nex Key Actions"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func stop() {
        let snapshot = lock.withLock { () -> (CFMachPort?, CFRunLoop?) in
            pressed.removeAll()
            return (tap, tapRunLoop)
        }
        if let tap = snapshot.0 {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let runLoop = snapshot.1 {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        }
    }

    private func runTap() {
        autoreleasepool {
            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
                | CGEventMask(1 << CGEventType.keyUp.rawValue)
            guard let tap = NexEventTap.create(
                tap: .cghidEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<KeyActionService>.fromOpaque(userInfo).takeUnretainedValue()
                    return service.handle(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                lock.withLock { tapThread = nil }
                return
            }
            let runLoop = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            lock.withLock {
                self.tap = tap
                tapRunLoop = runLoop
            }

            CFRunLoopRun()

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            // A start that came in while this thread wound down finds the
            // thread still set and returns; run it now that the slot is free.
            let restart = lock.withLock { () -> Bool in
                self.tap = nil
                tapRunLoop = nil
                tapThread = nil
                return !actions.isEmpty
            }
            if restart, canRun { start() }
        }
    }

    // MARK: - Events

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = lock.withLock({ tap }), canRun {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.eventSourceUserData) != Self.syntheticMarker
        else { return Unmanaged.passUnretained(event) }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let isDown = type == .keyDown
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let resolution: KeyActionResolution? = lock.withLock {
            guard let entry = actions[keyCode] else { return nil }
            if isDown {
                let resolved = isRepeat ? (pressed[keyCode] ?? KeyActionSupport.resolve(entry, flags: event.flags))
                    : KeyActionSupport.resolve(entry, flags: event.flags)
                pressed[keyCode] = resolved
                return resolved
            }
            return pressed.removeValue(forKey: keyCode) ?? KeyActionResolution.none
        }
        guard let resolution else { return Unmanaged.passUnretained(event) }
        perform(resolution, down: isDown, repeat: isRepeat)
        return nil
    }

    private func perform(_ resolution: KeyActionResolution, down: Bool, repeat isRepeat: Bool) {
        switch resolution {
        case .key(let keyCode, let flags):
            // A key mirrors the press: down with down, up with up, repeats as
            // repeats, so holding it behaves like holding the real key.
            post(keyCode: keyCode, down: down, flags: flags, isRepeat: isRepeat)
        case .text(let text):
            guard down else { return }
            type(text)
        case .aux(let auxType):
            guard down else { return }
            postAux(auxType, down: true)
            postAux(auxType, down: false)
        case .open(let target):
            guard down, !isRepeat else { return }
            DispatchQueue.main.async { Self.open(target) }
        case .run(let command):
            guard down, !isRepeat else { return }
            Self.run(command)
        case .none:
            break
        }
    }

    // MARK: - Posting

    private static func source() -> CGEventSource? {
        let source = CGEventSource(stateID: .privateState)
        source?.userData = syntheticMarker
        return source
    }

    private func post(keyCode: Int64, down: Bool, flags: CGEventFlags, isRepeat: Bool) {
        guard let event = CGEvent(keyboardEventSource: Self.source(),
                                  virtualKey: CGKeyCode(keyCode),
                                  keyDown: down) else { return }
        event.flags = flags
        if isRepeat { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        event.post(tap: .cghidEventTap)
    }

    /// Types text as characters, not keys, so it comes out the same whatever
    /// the input source. Events carry at most 20 UTF-16 units each.
    private func type(_ text: String) {
        let units = Array(text.utf16)
        var start = 0
        while start < units.count {
            var end = min(start + 20, units.count)
            // Never split a surrogate pair across two events.
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
            let chunk = Array(units[start..<end])
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: Self.source(), virtualKey: 0, keyDown: down)
                else { continue }
                event.flags = []
                chunk.withUnsafeBufferPointer {
                    event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: $0.baseAddress)
                }
                event.post(tap: .cghidEventTap)
            }
            start = end
        }
    }

    /// Media and brightness keys post as aux-button events, the same as the
    /// keys on an Apple keyboard (NX_KEYTYPE_*).
    private func postAux(_ type: Int32, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = (Int(type) << 16) | ((down ? 0xA : 0xB) << 8)
        guard let event = NSEvent.otherEvent(with: .systemDefined,
                                             location: .zero,
                                             modifierFlags: flags,
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: 0,
                                             context: nil,
                                             subtype: 8,
                                             data1: data1,
                                             data2: -1)
        else { return }
        event.cgEvent?.post(tap: .cghidEventTap)
    }

    /// A login shell, so PATH and the person's own setup are there, off the
    /// tap thread so a slow command never stalls the keyboard.
    private static func run(_ command: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", command]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
        }
    }

    /// A URL with a scheme opens in its app; anything else is a path.
    private static func open(_ target: String) {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.scheme != nil, !trimmed.hasPrefix("/") {
            NSWorkspace.shared.open(url)
        } else {
            let path = (trimmed as NSString).expandingTildeInPath
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }
}
