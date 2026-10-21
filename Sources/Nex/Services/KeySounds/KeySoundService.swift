import AppKit
import ApplicationServices
import AVFoundation
import CoreAudio
import CoreGraphics

/// Mechanical keyboard sounds while you type: every key
/// group has its own voice, pitch drifts a little from press to press, and
/// the audio engine sleeps when you stop typing.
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
    private var builtPack: KeySoundPack?
    private var builtFolder: String?
    private var lastKeyAt = Date.distantPast
    private let audioQueue = DispatchQueue(label: "com.nex.key-sounds", qos: .userInteractive)

    private static let pitches = [0.94, 0.97, 1.0, 1.03, 1.06]

    private init() {}

    var isEnabled: Bool {
        AppFeature.keySounds.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.keySoundsEnabled)
    }

    var pack: KeySoundPack {
        KeySoundPack(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.keySoundsPack) ?? "") ?? .cream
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

    // MARK: - Tap

    private func startTap() {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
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
            guard UserDefaults.standard.bool(forKey: DefaultsKey.keySoundsRelease) else { return }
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

    private func play(_ group: KeySoundGroup, release: Bool, keyCode: Int64? = nil) {
        let defaults = UserDefaults.standard
        if keyCode != nil, defaults.bool(forKey: DefaultsKey.keySoundsQuietInCalls), microphoneInUse() { return }
        let pack = self.pack
        let folder = UserDefaults.standard.string(forKey: DefaultsKey.keySoundsCustomFolder)
        if builtPack != pack || (pack == .custom && builtFolder != folder) {
            builtFolder = folder
            buffers = Dictionary(uniqueKeysWithValues: KeySoundGroup.allCases.map { group in
                (group, Self.pitches.compactMap { pack.buffer(group, pitch: $0, format: mixer.format) })
            })
            builtPack = pack
        }
        guard let choices = buffers[group], let buffer = choices.randomElement() else { return }
        let now = Date()
        let gap = now.timeIntervalSince(lastKeyAt)
        lastKeyAt = now
        let variation = defaults.double(forKey: DefaultsKey.keySoundsVariation)
        var volume = release ? 0.35 : 1 - variation * Double.random(in: 0...0.35)
        // A fast run is lighter than a deliberate press, as on a real board.
        if !release, defaults.bool(forKey: DefaultsKey.keySoundsDynamics) {
            volume *= 0.72 + 0.28 * min(1, max(0, (gap - 0.06) / 0.24))
        }
        let pan = defaults.bool(forKey: DefaultsKey.keySoundsStereo) ? Float(KeySoundGroup.position(of: keyCode) * 0.55) : 0
        mixer.play(buffer, volume: Float(volume), pan: pan)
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
