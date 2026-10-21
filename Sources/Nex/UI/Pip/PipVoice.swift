import AppKit
import AVFoundation

/// Pip's little sounds.
enum PipSound: String, CaseIterable, Identifiable {
    case hello, happy, alert, poke, dizzy, zap, snap
    var id: String { rawValue }

    /// The notes: frequency at the start and end of each, and how long.
    fileprivate var notes: [(from: Double, to: Double, seconds: Double)] {
        switch self {
        case .hello: [(1046, 1568, 0.09), (1568, 1760, 0.07)]
        case .happy: [(1318, 1318, 0.06), (1568, 1568, 0.06), (2093, 2093, 0.11)]
        case .alert: [(880, 880, 0.06), (0, 0, 0.05), (880, 880, 0.07)]
        case .poke: [(900, 480, 0.13)]
        case .dizzy: [(820, 380, 0.42)]
        case .zap: [(2400, 900, 0.05), (1900, 600, 0.07)]
        case .snap: [(3200, 2600, 0.025), (0, 0, 0.035), (2600, 1500, 0.06)]
        }
    }
}

/// Plays Pip's sounds: chirps made in code, so nothing is recorded and
/// nothing needs a licence. A file in the sounds folder named after a sound
/// (hello.wav, poke.m4a…) plays instead.
final class PipVoice {
    static let shared = PipVoice()

    private let mixer = SoundMixer(label: "com.nex.pip-voice", maxVoices: 1, idleSeconds: 5)
    private var buffers: [PipSound: AVAudioPCMBuffer] = [:]
    private let lock = NSLock()

    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Nex/Pip Sounds", isDirectory: true)
    }

    func play(_ sound: PipSound) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: DefaultsKey.pipSounds) as? Bool ?? true else { return }
        let volume = Float(defaults.object(forKey: DefaultsKey.pipVolume) as? Double ?? 0.5)
        if let custom = Self.customFile(for: sound), let file = NSSound(contentsOf: custom, byReference: true) {
            file.volume = volume
            file.play()
            return
        }
        lock.lock()
        let buffer = buffers[sound] ?? synthesize(sound)
        buffers[sound] = buffer
        lock.unlock()
        mixer.play(buffer, volume: volume, interrupting: true)
    }

    private static func customFile(for sound: PipSound) -> URL? {
        for ext in ["wav", "aif", "aiff", "mp3", "m4a", "caf"] {
            let url = folder.appendingPathComponent("\(sound.rawValue).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    /// Soft sine chirps: a quick attack, a rounded fall, a touch of a
    /// second harmonic so it sounds like a voice and not a test tone.
    private func synthesize(_ sound: PipSound) -> AVAudioPCMBuffer {
        let format = mixer.format
        let rate = format.sampleRate
        let total = sound.notes.reduce(0) { $0 + $1.seconds }
        let frames = AVAudioFrameCount(total * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let out = buffer.floatChannelData![0]
        var index = 0
        var phase = 0.0
        for note in sound.notes {
            let count = Int(note.seconds * rate)
            for i in 0..<count {
                let x = Double(i) / Double(count)
                let frequency = note.from + (note.to - note.from) * x
                let wobble = sound == .dizzy ? sin(x * 2 * .pi * 9) * 40
                    : sound == .zap ? sin(x * 2 * .pi * 60) * 260 : 0
                phase += 2 * .pi * (frequency + wobble) / rate
                let envelope = min(1, x * 25) * pow(1 - x, 1.6)
                let sample = frequency == 0 ? 0 : (sin(phase) + 0.18 * sin(2 * phase)) * envelope * 0.32
                if index < Int(frames) { out[index] = Float(sample) }
                index += 1
            }
        }
        return buffer
    }
}
