import AVFoundation
import Foundation

/// Which part of the keyboard a key belongs to; each gets its own sound,
/// the way a real board's space bar and return key sound different.
enum KeySoundGroup: CaseIterable {
    case key, space, enter, backspace, modifier

    static func of(keyCode: Int64) -> KeySoundGroup {
        switch keyCode {
        case 49: .space
        case 36, 76: .enter
        case 51, 117: .backspace
        case 54...63: .modifier
        default: .key
        }
    }
}

/// A switch type, synthesized: a sharp click on top of a short resonant
/// body. Nothing is recorded, so nothing needs a licence, and every pack
/// costs a few kilobytes of memory.
enum KeySoundPack: String, CaseIterable, Identifiable {
    case cream, blue, brown, typewriter, bubble, soft

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cream: "Cream (linear, deep)"
        case .blue: "Blue (clicky)"
        case .brown: "Brown (tactile)"
        case .typewriter: "Typewriter"
        case .bubble: "Bubble"
        case .soft: "Soft"
        }
    }

    struct Voice {
        /// Body resonance in hertz, and how fast it dies away (per second).
        var body: Double
        var bodyDecay: Double
        /// Bright transient on top: loudness and decay.
        var click: Double
        var clickDecay: Double
        var duration: Double
        var gain: Double
    }

    func voice(_ group: KeySoundGroup) -> Voice {
        var voice: Voice
        switch self {
        case .cream: voice = Voice(body: 190, bodyDecay: 38, click: 0.35, clickDecay: 900, duration: 0.09, gain: 0.9)
        case .blue: voice = Voice(body: 420, bodyDecay: 60, click: 1.0, clickDecay: 420, duration: 0.07, gain: 0.7)
        case .brown: voice = Voice(body: 300, bodyDecay: 48, click: 0.6, clickDecay: 700, duration: 0.08, gain: 0.8)
        case .typewriter: voice = Voice(body: 650, bodyDecay: 30, click: 0.9, clickDecay: 300, duration: 0.12, gain: 0.75)
        case .bubble: voice = Voice(body: 520, bodyDecay: 22, click: 0.05, clickDecay: 1500, duration: 0.1, gain: 0.8)
        case .soft: voice = Voice(body: 240, bodyDecay: 70, click: 0.15, clickDecay: 1200, duration: 0.06, gain: 0.55)
        }
        switch group {
        case .key: break
        case .space:
            voice.body *= 0.7
            voice.bodyDecay *= 0.7
            voice.duration *= 1.5
            voice.gain *= 1.1
        case .enter:
            voice.body *= 0.8
            voice.click *= 1.2
            voice.duration *= 1.4
            voice.gain *= 1.15
        case .backspace:
            voice.body *= 0.9
            voice.duration *= 1.2
        case .modifier:
            voice.gain *= 0.6
            voice.click *= 0.6
        }
        return voice
    }

    /// One mono buffer. `pitch` nudges the body so repeated keys never
    /// sound machine-identical.
    func buffer(_ group: KeySoundGroup, pitch: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let voice = voice(group)
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(voice.duration * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        var generator = SystemRandomNumberGenerator()
        let body = voice.body * pitch
        let bubble = self == .bubble
        for frame in 0..<Int(frames) {
            let t = Double(frame) / rate
            // A bubble glides up in pitch; everything else holds still.
            let frequency = bubble ? body * (1 + 2.5 * t / voice.duration) : body
            let resonance = sin(2 * .pi * frequency * t) * exp(-voice.bodyDecay * t)
            let overtone = 0.35 * sin(2 * .pi * frequency * 2.7 * t) * exp(-voice.bodyDecay * 2 * t)
            let noise = Double.random(in: -1...1, using: &generator)
            let click = voice.click * noise * exp(-voice.clickDecay * t)
            // 1 ms fade-in keeps the start from popping.
            let attack = min(1, t / 0.001)
            channel[frame] = Float((resonance + overtone + click) * voice.gain * 0.5 * attack)
        }
        return buffer
    }
}
