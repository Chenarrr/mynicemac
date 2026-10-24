import AVFoundation

enum KeySoundTests {
    static func run(expect: (Bool, String) -> Void) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let root = URL(fileURLWithPath: "Resources/KeySounds", isDirectory: true)
        expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("LICENSE").path),
               "the recordings ship with their licence")
        // Every switch has a recording for every key group, pressed and let
        // go, that decodes to a real sound.
        for pack in KeySoundPack.allCases where pack != .custom {
            for group in KeySoundGroup.allCases {
                for release in [false, true] {
                    let found = KeySoundPack.files(group, release: release).first {
                        FileManager.default.fileExists(atPath: root.appendingPathComponent("\(pack.rawValue)/\($0).mp3").path)
                    }
                    guard let found else {
                        expect(false, "\(pack) has no recording for \(group), release \(release)")
                        continue
                    }
                    let buffer = KeySoundCustomPack.load(root.appendingPathComponent("\(pack.rawValue)/\(found).mp3"),
                                                         as: format)
                    let peak = buffer.map { buffer in
                        UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
                            .map(abs).max() ?? 0
                    } ?? 0
                    expect(peak > 0.01, "\(pack) \(group) release \(release) is a real sound, peak \(peak)")
                }
            }
        }
        // Each row of keys has its own recording.
        expect(KeySoundPack.files(.key, release: false).count == 5, "five rows, five recordings")
        expect(KeySoundGroup.row(of: 18) == 0 && KeySoundGroup.row(of: 12) == 1 && KeySoundGroup.row(of: 0) == 2
               && KeySoundGroup.row(of: 6) == 3 && KeySoundGroup.row(of: 55) == 4,
               "1, Q, A, Z and Command sit in rows 0 to 4")
        // Older choices land on the recording closest to them.
        expect(KeySoundPack(stored: "typewriter") == .bucklingSpring, "a typewriter becomes the buckling spring")
        expect(KeySoundPack(stored: "red") == .redInk, "red becomes Red Ink")
        expect(KeySoundPack(stored: "holyPanda") == .holyPanda, "a current choice stays")
        expect(KeySoundPack(stored: nil) == .cream, "nothing chosen is Cream")
    }
}
