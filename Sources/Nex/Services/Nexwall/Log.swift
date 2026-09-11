import Foundation
import OSLog

/// Diagnostics that survive a quit.
///
/// `log stream --predicate ...` works, but nobody attaching a bug report runs it. This
/// keeps the same lines in a small rotating file the Settings pane can point at.
enum Log {
    static let subsystem = "krd.nexdev.nexwall"
    private static let logger = Logger(subsystem: subsystem, category: "wallpaper")

    /// `MOTIONWALL_DEBUG=1 Nexwall` also mirrors to stderr for terminal runs.
    private static let echoesToStderr =
        ProcessInfo.processInfo.environment["MOTIONWALL_DEBUG"] == "1"

    static var fileURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Logs/Nexwall.log")
    }

    /// Rotate at a megabyte. A wallpaper app has no business owning a large log file.
    private static let maximumBytes = 1 << 20
    private static let queue = DispatchQueue(label: "\(subsystem).log")

    static func write(_ message: String) {
        logger.info("\(message, privacy: .public)")
        if echoesToStderr {
            FileHandle.standardError.write(Data("[nexwall] \(message)\n".utf8))
        }

        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        queue.async {
            let url = fileURL
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            rotateIfNeeded(url)
            guard let handle = try? FileHandle(forWritingTo: url) else {
                try? Data(line.utf8).write(to: url)
                return
            }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }

    private static func rotateIfNeeded(_ url: URL) {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        guard let size, size > maximumBytes else { return }
        let previous = url.deletingPathExtension().appendingPathExtension("1.log")
        try? FileManager.default.removeItem(at: previous)
        try? FileManager.default.moveItem(at: url, to: previous)
    }
}
