import AppKit
import AudioToolbox
import CoreAudio

/// The volume and mute keys, answered by Nex while the notch shows levels:
/// the key never reaches the system, so its own overlay never draws, and the
/// notch is the only place the change shows. A device the system can't set
/// (a monitor over HDMI) keeps the system's own handling.
///
/// The tap sits at the HID point, ahead of every app's session tap, so
/// another app that answers media keys and keeps putting its tap back at the
/// head of the session can never take a key first. It is served on the input
/// thread, and the level is set on a queue of its own: a Bluetooth headset
/// can take a while to answer, and the key must never wait for it, or for
/// whatever the main thread is drawing.
final class VolumeKeysService {
    static let shared = VolumeKeysService()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Touched only by the tap callback, on the input thread.
    private var rollerGate = PreciseVolumeRollerGate()
    private let levels = DispatchQueue(label: "com.nex.volume-keys", qos: .userInteractive)
    private lazy var feedback = NSSound(contentsOfFile:
        "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff", byReference: true)

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.sync() }
    }

    /// Whether the keys come here: the notch shows levels, and the tap can run.
    static var wanted: Bool { NotchLevels.shown }

    func sync() {
        if SessionActivitySupport.tapShouldRun(featureWanted: Self.wanted,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            start()
        } else {
            stop()
        }
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { PointerTapRunLoop.remove(source, invalidating: tap) }
        self.tap = nil
        source = nil
    }

    private func start() {
        if let tap {
            if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        // No callback runs yet, so the gate can be cleared from here.
        rollerGate.reset()
        let systemDefined = CGEventType(rawValue: CleaningSystemKeyEvent.systemDefinedEventTypeRawValue)!
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            return Unmanaged<VolumeKeysService>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
        }
        guard let created = NexEventTap.create(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                              eventsOfInterest: CGEventMask(1 << systemDefined.rawValue),
                                              callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return }
        tap = created
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        if let source { PointerTapRunLoop.add(source) }
        CGEvent.tapEnable(tap: created, enable: true)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == CleaningSystemKeyEvent.systemDefinedEventTypeRawValue,
              let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8,
              let press = VolumeKeyStep.press(data1: nsEvent.data1),
              let device = VolumeDevice.defaultOutput(), device.canSet(press.key)
        else { return Unmanaged.passUnretained(event) }
        // Both halves are kept from the system, or it draws its overlay on the release.
        guard press.isDown else { return nil }
        let fineKeys = event.flags.contains(.maskAlternate) && event.flags.contains(.maskShift)
        let up = press.key == .volumeUp
        if press.key != .mute {
            // A volume wheel sends bursts: with the fine roller on, each burst
            // is one small step, as the roller does on its own.
            let roller = AppFeature.mixer.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.preciseVolumeRollerEnabled)
            if roller, !fineKeys, !rollerGate.accepts(up ? .up : .down, at: ProcessInfo.processInfo.systemUptime) {
                return nil
            }
            let fine = fineKeys || roller
            let click = !press.isRepeat && Self.playsFeedback && !event.flags.contains(.maskShift)
            levels.async { [weak self] in
                device.setLevel(VolumeKeyStep.stepped(device.level, up: up, fine: fine))
                if device.muted, up { device.setMuted(false) }
                self?.show(device, click: click)
            }
        } else if !press.isRepeat {
            levels.async { [weak self] in
                device.setMuted(!device.muted)
                self?.show(device, click: false)
            }
        }
        return nil
    }

    /// At either end the level does not change, so the watcher stays quiet:
    /// the notch is told directly that a key was pressed.
    private func show(_ device: VolumeDevice, click: Bool) {
        let level = device.level, muted = device.muted, name = device.name
        DispatchQueue.main.async { [weak self] in
            if click { self?.feedback?.stop(); self?.feedback?.play() }
            MainActor.assumeIsolated {
                NotchService.shared.flash(NotchHUD(kind: .volume, level: level, muted: muted, title: name,
                                                   image: NotchDeviceSymbols.output(named: name)),
                                          duration: 1.6)
            }
        }
    }

    /// Sound settings › Play feedback when volume is changed.
    private static var playsFeedback: Bool {
        UserDefaults(suiteName: ".GlobalPreferences")?.integer(forKey: "com.apple.sound.beep.feedback") == 1
    }
}

/// The default output device, read and set the way the system's keys do.
/// Safe from any thread: every call works on its own copy of the address.
struct VolumeDevice {
    let id: AudioObjectID

    private static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    static func defaultOutput() -> VolumeDevice? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return VolumeDevice(id: id)
    }

    func canSet(_ key: PreciseVolumeMediaKey) -> Bool {
        var settable = DarwinBoolean(false)
        var address = key == .mute ? Self.muteAddress : Self.volumeAddress
        return AudioObjectHasProperty(id, &address)
            && AudioObjectIsPropertySettable(id, &address, &settable) == noErr && settable.boolValue
    }

    var level: Double {
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = Self.volumeAddress
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &volume)
        return Double(volume)
    }

    var muted: Bool {
        var mute = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = Self.muteAddress
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &mute)
        return mute != 0
    }

    var name: String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }

    func setLevel(_ level: Double) {
        var volume = Float32(min(1, max(0, level)))
        var address = Self.volumeAddress
        AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)
    }

    func setMuted(_ on: Bool) {
        var mute = UInt32(on ? 1 : 0)
        var address = Self.muteAddress
        AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &mute)
    }
}
