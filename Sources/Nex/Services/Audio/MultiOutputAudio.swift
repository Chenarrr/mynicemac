import CoreAudio
import Foundation
import SwiftUI

/// Plays the Mac's sound through several outputs at once (speakers and
/// AirPods, two Bluetooth speakers...), the way Audio MIDI Setup's
/// Multi-Output Device does, without opening it. Nex creates a private
/// stacked device, makes it the output, and removes it again on Stop or
/// quit, handing the output back to what it was.
final class MultiOutputAudio: ObservableObject {
    static let shared = MultiOutputAudio()

    @Published private(set) var isActive = false
    @Published var selection: Set<String> = []
    @Published private(set) var error: String?

    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var previousOutput = AudioObjectID(kAudioObjectUnknown)
    private static let uid = "com.nex.multi-output"

    private init() {
        selection = Set(UserDefaults.standard.stringArray(forKey: DefaultsKey.multiOutputDevices) ?? [])
    }

    func toggle(_ uid: String) {
        if selection.contains(uid) { selection.remove(uid) } else { selection.insert(uid) }
        UserDefaults.standard.set(Array(selection), forKey: DefaultsKey.multiOutputDevices)
    }

    func start() {
        guard !isActive else { return }
        guard selection.count >= 2 else {
            error = "Pick at least two outputs"
            return
        }
        stop()
        previousOutput = Self.defaultOutput()
        // The first chosen device keeps the clock; the others follow it with
        // drift correction so they stay in sync.
        let ordered = selection.sorted()
        let subdevices: [[String: Any]] = ordered.enumerated().map { index, uid in
            [kAudioSubDeviceUIDKey: uid, kAudioSubDeviceDriftCompensationKey: index == 0 ? 0 : 1]
        }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Nex Multi-Output",
            kAudioAggregateDeviceUIDKey: Self.uid,
            kAudioAggregateDeviceSubDeviceListKey: subdevices,
            kAudioAggregateDeviceMainSubDeviceKey: ordered[0],
            kAudioAggregateDeviceIsStackedKey: 1,
            kAudioAggregateDeviceIsPrivateKey: 1,
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &device)
        guard status == noErr, device != kAudioObjectUnknown else {
            error = "macOS refused the combined output (\(status))"
            return
        }
        aggregate = device
        guard Self.setDefaultOutput(device) == noErr else {
            stop()
            error = "Could not switch to the combined output"
            return
        }
        error = nil
        withAnimation(AppAppearanceController.shared.motion.spring) { isActive = true }
    }

    func stop() {
        if previousOutput != kAudioObjectUnknown, isActive {
            _ = Self.setDefaultOutput(previousOutput)
        }
        if aggregate != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregate)
            aggregate = AudioObjectID(kAudioObjectUnknown)
        }
        if isActive {
            withAnimation(AppAppearanceController.shared.motion.spring) { isActive = false }
        }
    }

    private static func defaultOutput() -> AudioObjectID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    private static func setDefaultOutput(_ device: AudioObjectID) -> OSStatus {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value = device
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioObjectID>.size), &value)
    }
}
