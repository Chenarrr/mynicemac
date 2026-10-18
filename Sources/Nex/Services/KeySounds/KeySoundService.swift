import AppKit
import ApplicationServices
import AVFoundation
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

    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [KeySoundGroup: [AVAudioPCMBuffer]] = [:]
    private var builtPack: KeySoundPack?
    private var builtFolder: String?
    private var lastKeyAt = Date.distantPast
    private var idleTimer: DispatchSourceTimer?
    private let audioQueue = DispatchQueue(label: "com.nex.key-sounds", qos: .userInteractive)

    private static let pitches = [0.94, 0.97, 1.0, 1.03, 1.06]

    private init() {
        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
    }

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
        audioQueue.async { [weak self] in
            guard let self else { return }
            self.engine.mainMixerNode.outputVolume = Float(UserDefaults.standard.double(forKey: DefaultsKey.keySoundsVolume))
            if !wanted { self.sleepEngine() }
        }
    }

    /// Plays one key now, for the pack picker in Settings.
    func preview(_ group: KeySoundGroup = .key) {
        audioQueue.async { [weak self] in
            guard let self else { return }
            self.engine.mainMixerNode.outputVolume = Float(UserDefaults.standard.double(forKey: DefaultsKey.keySoundsVolume))
            self.play(group, release: false)
        }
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
            let group = KeySoundGroup.of(keyCode: event.getIntegerValueField(.keyboardEventKeycode))
            audioQueue.async { [weak self] in self?.play(group, release: false) }
        case .keyUp:
            guard UserDefaults.standard.bool(forKey: DefaultsKey.keySoundsRelease) else { return }
            let group = KeySoundGroup.of(keyCode: event.getIntegerValueField(.keyboardEventKeycode))
            audioQueue.async { [weak self] in self?.play(group, release: true) }
        case .flagsChanged:
            guard UserDefaults.standard.bool(forKey: DefaultsKey.keySoundsModifiers) else { return }
            audioQueue.async { [weak self] in self?.play(.modifier, release: false) }
        default:
            break
        }
    }

    // MARK: - Audio (audio queue only)

    private func play(_ group: KeySoundGroup, release: Bool) {
        let pack = self.pack
        let folder = UserDefaults.standard.string(forKey: DefaultsKey.keySoundsCustomFolder)
        if builtPack != pack || (pack == .custom && builtFolder != folder) {
            builtFolder = folder
            buffers = Dictionary(uniqueKeysWithValues: KeySoundGroup.allCases.map { group in
                (group, Self.pitches.compactMap { pack.buffer(group, pitch: $0, format: format) })
            })
            builtPack = pack
        }
        guard let choices = buffers[group], let buffer = choices.randomElement() else { return }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
            scheduleIdleCheck()
        }
        lastKeyAt = Date()
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        let variation = UserDefaults.standard.double(forKey: DefaultsKey.keySoundsVariation)
        player.volume = Float(release ? 0.35 : 1 - variation * Double.random(in: 0...0.35))
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    /// The engine holds the audio device open while it runs; a few seconds
    /// after the last key it lets go, so silence costs nothing.
    private func scheduleIdleCheck() {
        idleTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: audioQueue)
        timer.schedule(deadline: .now() + 10, repeating: 10, leeway: .seconds(2))
        timer.setEventHandler { [weak self] in
            guard let self, Date().timeIntervalSince(self.lastKeyAt) > 15 else { return }
            self.sleepEngine()
        }
        timer.resume()
        idleTimer = timer
    }

    private func sleepEngine() {
        idleTimer?.cancel()
        idleTimer = nil
        players.forEach { $0.stop() }
        if engine.isRunning { engine.stop() }
    }
}
