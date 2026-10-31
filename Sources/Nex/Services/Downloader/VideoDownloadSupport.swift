import Foundation

/// What a video download is asked for and what the downloader says back,
/// kept apart from the process so it can be checked.
enum VideoDownloadFormat: String, CaseIterable, Identifiable {
    case best, fullHD, hd, audio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .best: "Best"
        case .fullHD: "1080p"
        case .hd: "720p"
        case .audio: "Audio"
        }
    }

    /// The format choice for the downloader. Without a tool to join video
    /// and sound, only files that already carry both are asked for.
    func selector(canMerge: Bool) -> [String] {
        let height: String = switch self {
        case .best, .audio: ""
        case .fullHD: "[height<=1080]"
        case .hd: "[height<=720]"
        }
        if self == .audio { return ["-f", "ba[ext=m4a]/ba"] }
        if canMerge {
            return ["-f", "bv*\(height)[ext=mp4]+ba[ext=m4a]/b\(height)[ext=mp4]/b\(height)", "--merge-output-format", "mp4"]
        }
        return ["-f", "b\(height)[ext=mp4]/b\(height)"]
    }
}

enum VideoDownloadSupport {
    /// The template every progress line follows, so it can be read back.
    static let progressTemplate = "download:nexprogress %(progress._percent_str)s %(info.title)s"
    static let fileMarker = "nexfile "

    /// The checksum a release's SHA2-256SUMS gives for one file, if listed.
    static func checksum(for file: String, in sums: String) -> String? {
        for line in sums.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count == 2, parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "*")) == file,
               parts[0].count == 64 {
                return parts[0].lowercased()
            }
        }
        return nil
    }

    /// "nexprogress  42.3% Title" as (0.423, "Title").
    static func progress(from line: String) -> (fraction: Double, title: String)? {
        guard let range = line.range(of: "nexprogress") else { return nil }
        let rest = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
        guard let percent = rest.split(separator: "%", maxSplits: 1).first,
              let value = Double(percent.trimmingCharacters(in: .whitespaces)) else { return nil }
        let title = rest.split(separator: "%", maxSplits: 1).dropFirst().first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return (min(max(value / 100, 0), 1), title)
    }

    /// The finished file's path, from the line printed after the move.
    static func finishedFile(from line: String) -> URL? {
        guard line.hasPrefix(fileMarker) else { return nil }
        let path = String(line.dropFirst(fileMarker.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : URL(fileURLWithPath: path)
    }

    static func arguments(for page: URL, format: VideoDownloadFormat, folder: URL, canMerge: Bool) -> [String] {
        ["--newline", "--progress", "--no-playlist", "--no-warnings", "--progress-template", progressTemplate,
         "--print", "after_move:\(fileMarker)%(filepath)s",
         "-o", folder.appendingPathComponent("%(title).150B.%(ext)s").path]
            // After "--" the link is only ever a link, never an option.
            + format.selector(canMerge: canMerge) + ["--", page.absoluteString]
    }
}
