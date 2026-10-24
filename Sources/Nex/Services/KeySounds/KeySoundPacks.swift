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

    /// The rows of an ANSI board, numbers to the bottom row's letters.
    private static let rows: [[Int64]] = [
        [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 51],
        [48, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42],
        [57, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 36],
        [56, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 60],
    ]

    /// Where a key sits across the board, -1 at the left edge to 1 at the
    /// right; keys not listed sit in the middle.
    static func position(of keyCode: Int64?) -> Double {
        guard let keyCode else { return 0 }
        for row in rows {
            if let index = row.firstIndex(of: keyCode) {
                return Double(index) / Double(row.count - 1) * 2 - 1
            }
        }
        return 0
    }

    /// Which row a key sits in, 0 for the numbers to 4 for the bottom row
    /// of modifiers: a recording has each row's own sound.
    static func row(of keyCode: Int64?) -> Int {
        guard let keyCode else { return 2 }
        if let row = rows.firstIndex(where: { $0.contains(keyCode) }) { return row }
        switch keyCode {
        case 54...63, 179: return 4
        case 53, 96...122: return 0
        default: return 2
        }
    }
}

/// A switch, recorded: every row's keys, the space bar, return and
/// backspace, each pressed and each let go, on a real board. The files are
/// in the app's resources, with their licence.
enum KeySoundPack: String, CaseIterable, Identifiable {
    case cream, alpaca, black, blackInk, redInk, turquoise
    case holyPanda, brown
    case blue, boxNavy, alps, bucklingSpring
    case topre
    /// Recordings the person chose, one file per key group.
    case custom

    var id: String { rawValue }

    /// A choice saved by an earlier version, made sound-alike.
    init(stored: String?) {
        switch stored ?? "" {
        case "red", "optical", "scissor", "butterfly": self = .redInk
        case "jade", "marble": self = .boxNavy
        case "boba": self = .holyPanda
        case "membrane": self = .topre
        case "typewriter": self = .bucklingSpring
        case "silent", "soft", "bubble": self = .cream
        case let raw: self = KeySoundPack(rawValue: raw) ?? .cream
        }
    }

    var title: String {
        switch self {
        case .cream: "Cream"
        case .alpaca: "Alpaca"
        case .black: "MX Black"
        case .blackInk: "Black Ink"
        case .redInk: "Red Ink"
        case .turquoise: "Tealios"
        case .holyPanda: "Holy Panda"
        case .brown: "MX Brown"
        case .blue: "MX Blue"
        case .boxNavy: "Box Navy"
        case .alps: "Blue Alps"
        case .bucklingSpring: "Buckling Spring"
        case .topre: "Topre"
        case .custom: "My Own"
        }
    }

    var detail: String {
        switch self {
        case .cream: "Linear · deep, smooth"
        case .alpaca: "Linear · soft, creamy"
        case .black: "Linear · heavy"
        case .blackInk: "Linear · low, smooth"
        case .redInk: "Linear · light, quick"
        case .turquoise: "Linear · clean"
        case .holyPanda: "Tactile · round thock"
        case .brown: "Tactile · light bump"
        case .blue: "Clicky · classic"
        case .boxNavy: "Clicky · loud, crisp"
        case .alps: "Clicky · bright"
        case .bucklingSpring: "Clicky · old IBM"
        case .topre: "Rubber dome · soft thock"
        case .custom: "Your recordings"
        }
    }

    /// The pack's folder inside the app.
    var folder: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("KeySounds/\(rawValue)", isDirectory: true)
    }

    /// The files a group plays, by name. A press of an ordinary key has one
    /// per row; anything missing falls back to the row in the middle.
    static func files(_ group: KeySoundGroup, release: Bool) -> [String] {
        if release {
            switch group {
            case .space: return ["release/SPACE", "release/GENERIC"]
            case .enter: return ["release/ENTER", "release/GENERIC"]
            case .backspace: return ["release/BACKSPACE", "release/GENERIC"]
            case .key, .modifier: return ["release/GENERIC"]
            }
        }
        switch group {
        case .space: return ["press/SPACE", "press/GENERIC_R4"]
        case .enter: return ["press/ENTER", "press/GENERIC_R2"]
        case .backspace: return ["press/BACKSPACE", "press/GENERIC_R0"]
        case .modifier: return ["press/GENERIC_R4"]
        case .key: return (0..<5).map { "press/GENERIC_R\($0)" }
        }
    }

    /// Every take a group plays: for an ordinary key one per row, numbers
    /// first; for anything else its own sound.
    func takes(_ group: KeySoundGroup, release: Bool, format: AVAudioFormat) -> [AVAudioPCMBuffer] {
        if self == .custom {
            return release ? [] : KeySoundCustomPack.buffer(group, format: format).map { [$0] } ?? []
        }
        guard let folder else { return [] }
        let load = { (name: String) in KeySoundCustomPack.load(folder.appendingPathComponent("\(name).mp3"), as: format) }
        let names = Self.files(group, release: release)
        if group == .key, !release {
            let rows = names.map(load)
            let fallback = rows.compactMap { $0 }.first
            return rows.compactMap { $0 ?? fallback }
        }
        return names.lazy.compactMap(load).first.map { [$0] } ?? []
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
