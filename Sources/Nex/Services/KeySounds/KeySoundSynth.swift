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

    /// Where a key sits across the board, -1 at the left edge to 1 at the
    /// right, for an ANSI layout; keys not listed sit in the middle.
    static func position(of keyCode: Int64?) -> Double {
        guard let keyCode else { return 0 }
        let rows: [[Int64]] = [
            [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 51],
            [48, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42],
            [57, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 36],
            [56, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 60],
        ]
        for row in rows {
            if let index = row.firstIndex(of: keyCode) {
                return Double(index) / Double(row.count - 1) * 2 - 1
            }
        }
        return 0
    }
}

/// A switch type, synthesized: a sharp click on top of a short resonant
/// body. Nothing is recorded, so nothing needs a licence, and every pack
/// costs a few kilobytes of memory.
enum KeySoundPack: String, CaseIterable, Identifiable {
    case cream, blue, brown, typewriter, bubble, soft
    case holyPanda, topre, alps, black, membrane, marble
    /// Recordings the person chose, one file per key group.
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cream: "Cream (linear, deep)"
        case .blue: "Blue (clicky)"
        case .brown: "Brown (tactile)"
        case .typewriter: "Typewriter"
        case .bubble: "Bubble"
        case .soft: "Soft"
        case .holyPanda: "Holy Panda (tactile thock)"
        case .topre: "Topre (rubber dome)"
        case .alps: "Alps (crisp click)"
        case .black: "Black (heavy linear)"
        case .membrane: "Membrane (laptop)"
        case .marble: "Marble (bright clack)"
        case .custom: "My own sounds"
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
        case .holyPanda: voice = Voice(body: 165, bodyDecay: 32, click: 0.5, clickDecay: 650, duration: 0.11, gain: 0.95)
        case .topre: voice = Voice(body: 140, bodyDecay: 45, click: 0.2, clickDecay: 1000, duration: 0.09, gain: 0.85)
        case .alps: voice = Voice(body: 560, bodyDecay: 55, click: 1.1, clickDecay: 520, duration: 0.07, gain: 0.65)
        case .black: voice = Voice(body: 120, bodyDecay: 28, click: 0.3, clickDecay: 800, duration: 0.12, gain: 0.95)
        case .membrane: voice = Voice(body: 210, bodyDecay: 90, click: 0.1, clickDecay: 1600, duration: 0.05, gain: 0.5)
        case .marble: voice = Voice(body: 900, bodyDecay: 40, click: 0.8, clickDecay: 380, duration: 0.09, gain: 0.6)
        case .custom: voice = Voice(body: 190, bodyDecay: 38, click: 0.35, clickDecay: 900, duration: 0.09, gain: 0.9)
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
        if self == .custom, let recorded = KeySoundCustomPack.buffer(group, format: format) { return recorded }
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


/// A folder of recordings: key, space, enter (or return), backspace (or
/// delete) and modifier, as .wav, .aif, .mp3 or .m4a. A missing group
/// falls back to the key sound.
enum KeySoundCustomPack {
    static var folder: URL? {
        UserDefaults.standard.string(forKey: DefaultsKey.keySoundsCustomFolder).map { URL(fileURLWithPath: $0) }
    }

    private static func names(_ group: KeySoundGroup) -> [String] {
        switch group {
        case .key: ["key"]
        case .space: ["space", "key"]
        case .enter: ["enter", "return", "key"]
        case .backspace: ["backspace", "delete", "key"]
        case .modifier: ["modifier", "key"]
        }
    }

    static func buffer(_ group: KeySoundGroup, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let folder else { return nil }
        for name in names(group) {
            for ext in ["wav", "aif", "aiff", "mp3", "m4a", "caf"] {
                let url = folder.appendingPathComponent("\(name).\(ext)")
                if let buffer = load(url, as: format) { return buffer }
            }
        }
        return nil
    }

    /// Reads a file and converts it to the engine's mono format, capped at
    /// half a second so a long file can never stall typing.
    static func load(_ url: URL, as format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let frames = AVAudioFrameCount(min(file.length, Int64(file.processingFormat.sampleRate * 0.5)))
        guard frames > 0, let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
              (try? file.read(into: source, frameCount: frames)) != nil,
              let converter = AVAudioConverter(from: file.processingFormat, to: format) else { return nil }
        let ratio = format.sampleRate / file.processingFormat.sampleRate
        guard let output = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(Double(frames) * ratio) + 1024) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if fed {
                status.pointee = .endOfStream
                return nil
            }
            fed = true
            status.pointee = .haveData
            return source
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }
}
