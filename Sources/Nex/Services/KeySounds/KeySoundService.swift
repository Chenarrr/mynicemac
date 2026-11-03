import AppKit
import ApplicationServices
import AVFoundation
import CoreAudio
import CoreGraphics

/// Mechanical keyboard sounds while you type, from recordings of real
/// switches: each row of keys, the space bar, return and backspace have
/// their own sound, pressed and let go, and the audio engine sleeps when you
/// stop typing.
///
/// The tap only listens. It never changes or delays a key.
final class KeySoundService: ObservableObject {
    static let shared = KeySoundService()

    private let lock = NSLock()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    /// Six keys can ring at once; the device is let go 15 s after the last.
    private let mixer = SoundMixer(label: "com.nex.key-sounds.mixer", maxVoices: 6, idleSeconds: 15)
    private var buffers: [KeySoundGroup: [AVAudioPCMBuffer]] = [:]
    private var releases: [KeySoundGroup: [AVAudioPCMBuffer]] = [:]
    /// The pack and folder the buffers were loaded for.
    private var built: String?
    private var lastKeyAt = Date.distantPast
    private let audioQueue = DispatchQueue(label: "com.nex.key-sounds", qos: .userInteractive)

    private init() {}

    var isEnabled: Bool {
        AppFeature.keySounds.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.keySoundsEnabled)
    }

    var pack: KeySoundPack {
        KeySoundPack(stored: UserDefaults.standard.string(forKey: DefaultsKey.keySoundsPack))
    }

    func syncWithPreferences() {
        let wanted = isEnabled && AXIsProcessTrusted()
        lock.lock()
        let running = tap != nil
        lock.unlock()
        if wanted, !running { startTap() }
        if !wanted, running { stopTap() }
        mixer.setVolume(Float(UserDefaults.standard.double(forKey: DefaultsKey.keySoundsVolume)))
        if !wanted { mixer.sleep() }
    }

    /// Plays one key now, for the pack picker in Settings.
    func preview(_ group: KeySoundGroup = .key) {
        mixer.setVolume(Float(UserDefaults.standard.double(forKey: DefaultsKey.keySoundsVolume)))
        audioQueue.async { [weak self] in self?.play(group, release: false) }
    }

    /// Types a short line at a person's pace, presses and releases, so a
    /// switch can be heard the way it sounds in use.
    func previewTyping() {
        mixer.setVolume(Float(UserDefaults.standard.double(forKey: DefaultsKey.keySoundsVolume)))
        // "hello world" and return, as key codes, with the gaps a hand leaves.
        let line: [(Int64, Double)] = [(4, 0), (14, 0.13), (37, 0.11), (37, 0.16), (31, 0.12), (49, 0.17),
                                      (13, 0.14), (31, 0.12), (15, 0.1), (37, 0.15), (2, 0.12), (36, 0.3)]
        var at = 0.0
        for (code, gap) in line {
            at += gap
            let group = KeySoundGroup.of(keyCode: code)
            audioQueue.asyncAfter(deadline: .now() + at) { [weak self] in
                self?.play(group, release: false, keyCode: code, preview: true)
            }
            audioQueue.asyncAfter(deadline: .now() + at + 0.07) { [weak self] in
                self?.play(group, release: true, keyCode: code, preview: true)
            }
        }
    }

    // MARK: - Tap

    private func startTap() {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let tap = NexEventTap.create(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                Unmanaged<KeySoundService>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
        lock.lock()
        self.tap = tap
        self.source = source
        lock.unlock()
        PointerTapRunLoop.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopTap() {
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
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            lock.lock()
            let tap = self.tap
            lock.unlock()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown:
            guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let group = KeySoundGroup.of(keyCode: code)
            audioQueue.async { [weak self] in self?.play(group, release: false, keyCode: code) }
        case .keyUp:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let group = KeySoundGroup.of(keyCode: code)
            audioQueue.async { [weak self] in self?.play(group, release: true, keyCode: code) }
        case .flagsChanged:
            guard UserDefaults.standard.bool(forKey: DefaultsKey.keySoundsModifiers) else { return }
            audioQueue.async { [weak self] in self?.play(.modifier, release: false) }
        default:
            break
        }
    }

    // MARK: - Audio (audio queue only)

    private func play(_ group: KeySoundGroup, release: Bool, keyCode: Int64? = nil, preview: Bool = false) {
        let defaults = UserDefaults.standard
        if keyCode != nil, !preview, defaults.bool(forKey: DefaultsKey.keySoundsQuietInCalls), microphoneInUse() { return }
        build()
        // Your own recordings have no release; they play their press, softly.
        let own = pack == .custom
        guard let choices = (release && !own ? releases : buffers)[group], !choices.isEmpty else { return }
        // An ordinary key plays its own row's recording, as each row of a
        // real board sounds a little different.
        let row = min(KeySoundGroup.row(of: keyCode), choices.count - 1)
        let buffer = choices.count > 1 ? choices[keyCode == nil ? Int.random(in: 0..<choices.count) : row] : choices[0]
        let now = Date()
        let gap = now.timeIntervalSince(lastKeyAt)
        if !release { lastKeyAt = now }
        let variation = defaults.double(forKey: DefaultsKey.keySoundsVariation)
        var volume = release ? (own ? 0.35 : 0.9) : 1 - variation * Double.random(in: 0...0.3)
        // A fast run is lighter than a deliberate press, as on a real board.
        if !release, defaults.bool(forKey: DefaultsKey.keySoundsDynamics) {
            volume *= 0.72 + 0.28 * min(1, max(0, (gap - 0.06) / 0.24))
        }
        let pan = defaults.bool(forKey: DefaultsKey.keySoundsStereo) ? Float(KeySoundGroup.position(of: keyCode) * 0.55) : 0
        mixer.play(buffer, volume: Float(volume), pan: pan)
    }

    /// Loads every recording of the current pack, once per change.
    private func build() {
        let pack = self.pack
        let folder = UserDefaults.standard.string(forKey: DefaultsKey.keySoundsCustomFolder) ?? ""
        let wanted = "\(pack.rawValue)|\(folder)"
        guard built != wanted else { return }
        buffers = Dictionary(uniqueKeysWithValues: KeySoundGroup.allCases.map {
            ($0, pack.takes($0, release: false, format: mixer.format))
        })
        releases = Dictionary(uniqueKeysWithValues: KeySoundGroup.allCases.map {
            ($0, pack.takes($0, release: true, format: mixer.format))
        })
        built = wanted
    }

    // MARK: - Calls

    private var micCheckedAt = Date.distantPast
    private var micBusy = false

    /// Whether any app is recording from the default input: a call, a
    /// voice memo, a dictation. Asked at most every two seconds.
    private func microphoneInUse() -> Bool {
        guard Date().timeIntervalSince(micCheckedAt) > 2 else { return micBusy }
        micCheckedAt = Date()
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { micBusy = false; return false }
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running)
        micBusy = running != 0
        return micBusy
    }
}
