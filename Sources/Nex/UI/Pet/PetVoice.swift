import AppKit
import AVFoundation

/// The pet's little sounds.
enum PetSound: String, CaseIterable, Identifiable {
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

/// Plays the pet's sounds: chirps made in code, so nothing is recorded and
/// nothing needs a licence. Each friend has its own voice: Sprocket clanks
/// like a little machine, Bleep beeps in soft sines, Dot Matrix chirps in
/// square-wave chiptune. A file in the sounds folder named after a sound
/// (hello.wav, poke.m4a…) plays instead, whoever is chosen.
final class PetVoice {
    static let shared = PetVoice()

    private let mixer = SoundMixer(label: "com.nex.pet-voice", maxVoices: 1, idleSeconds: 5)
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private let lock = NSLock()

    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Nex/Pet Sounds", isDirectory: true)
    }

    func play(_ sound: PetSound, as character: PetCharacter? = nil) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: DefaultsKey.petSounds) as? Bool ?? true else { return }
        let volume = Float(defaults.object(forKey: DefaultsKey.petVolume) as? Double ?? 0.5)
        if let custom = Self.customFile(for: sound), let file = NSSound(contentsOf: custom, byReference: true) {
            file.volume = volume
            file.play()
            return
        }
        let voice = character ?? PetCharacter(rawValue: defaults.string(forKey: DefaultsKey.petCharacter) ?? "") ?? .fallback
        let key = "\(voice.rawValue).\(sound.rawValue)"
        lock.lock()
        let buffer = buffers[key] ?? synthesize(sound, voice)
        buffers[key] = buffer
        lock.unlock()
        mixer.play(buffer, volume: volume, interrupting: true)
    }

    private static func customFile(for sound: PetSound) -> URL? {
        for ext in ["wav", "aif", "aiff", "mp3", "m4a", "caf"] {
            let url = folder.appendingPathComponent("\(sound.rawValue).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    /// The same melody in each friend's voice.
    private func synthesize(_ sound: PetSound, _ voice: PetCharacter) -> AVAudioPCMBuffer {
        let format = mixer.format
        let rate = format.sampleRate
        // Sprocket sits lower; Dot Matrix steps between notes like an old console.
        let pitch = voice == .sprocket ? 0.72 : 1.0
        let total = sound.notes.reduce(0) { $0 + $1.seconds }
        let frames = AVAudioFrameCount(total * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let out = buffer.floatChannelData![0]
        var index = 0
        var phase = 0.0
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func noise() -> Double {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Double(seed % 10_000) / 5_000 - 1
        }
        for note in sound.notes {
            let count = Int(note.seconds * rate)
            for i in 0..<count {
                let x = Double(i) / Double(count)
                var frequency = (note.from + (note.to - note.from) * x) * pitch
                if voice == .dotMatrix, note.from != note.to {
                    // Glides become quick steps.
                    frequency = (x < 0.5 ? note.from : note.to) * pitch
                }
                let wobble = sound == .dizzy ? sin(x * 2 * .pi * 9) * 40
                    : sound == .zap ? sin(x * 2 * .pi * 60) * 260 : 0
                phase += 2 * .pi * (frequency + wobble) / rate
                var sample = 0.0
                if frequency != 0 {
                    switch voice {
                    case .bleep:
                        // Soft sine with a touch of the second harmonic, so it sounds like a voice.
                        let envelope = min(1, x * 25) * pow(1 - x, 1.6)
                        sample = (sin(phase) + 0.18 * sin(2 * phase)) * envelope * 0.32
                    case .sprocket:
                        // Odd harmonics for a buzzy, mechanical tone, and a click at each note's start.
                        let envelope = min(1, x * 30) * pow(1 - x, 1.2)
                        let tone = sin(phase) + sin(3 * phase) / 3 + sin(5 * phase) / 6
                        let click = i < Int(rate * 0.008) ? noise() * (1 - Double(i) / (rate * 0.008)) * 0.5 : 0
                        sample = (tone * envelope * 0.24) + click * 0.35
                    case .dotMatrix:
                        // A plain square wave, quick to start and quick to stop.
                        let envelope = min(1, x * 60) * pow(1 - x, 0.6)
                        sample = (sin(phase) >= 0 ? 1 : -1) * envelope * 0.12
                    }
                }
                if index < Int(frames) { out[index] = Float(sample) }
                index += 1
            }
        }
        return buffer
    }
}
