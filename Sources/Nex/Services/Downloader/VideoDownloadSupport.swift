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

    /// The format choice for the downloader. H.264 comes first, ahead of
    /// size: it plays in QuickTime, Finder previews and every editor, where
    /// VP9 or AV1 in an MP4 plays almost nowhere on a Mac. Without a tool to
    /// join video and sound, only files that already carry both are asked for.
    func selector(canMerge: Bool) -> [String] {
        let height: String = switch self {
        case .best, .audio: ""
        case .fullHD: "[height<=1080]"
        case .hd: "[height<=720]"
        }
        if self == .audio { return ["-f", "ba[ext=m4a]/ba"] }
        let sort = ["-S", "vcodec:h264,res,acodec:m4a"]
        if canMerge {
            return ["-f", "bv*\(height)+ba/b\(height)"] + sort + ["--merge-output-format", "mp4"]
        }
        return ["-f", "b\(height)[ext=mp4]/b\(height)"] + sort
    }
}

enum VideoDownloadSupport {
    /// The template every progress line follows, so it can be read back.
    static let progressTemplate =
        "download:nexprogress %(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s|%(info.title)s"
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

    /// "nexprogress  42.3%|3.10MiB/s|00:12|Title" as (0.423, "Title",
    /// "3.10MiB/s · 00:12"). A speed or time the engine does not know yet is
    /// left out; a title may hold the separator itself.
    static func progress(from line: String) -> (fraction: Double, title: String, detail: String)? {
        guard let range = line.range(of: "nexprogress") else { return nil }
        let parts = line[range.upperBound...].split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let value = Double(parts[0].replacingOccurrences(of: "%", with: "")) else { return nil }
        let detail = parts.dropFirst().prefix(2)
            .filter { !$0.isEmpty && !$0.contains("Unknown") && $0 != "NA" && $0 != "N/A" }
            .joined(separator: " · ")
        return (min(max(value / 100, 0), 1), parts.count > 3 ? parts[3] : "", detail)
    }

    /// The finished file's path, from the line printed after the move.
    static func finishedFile(from line: String) -> URL? {
        guard line.hasPrefix(fileMarker) else { return nil }
        let path = String(line.dropFirst(fileMarker.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : URL(fileURLWithPath: path)
    }

    static func arguments(for page: URL, format: VideoDownloadFormat, folder: URL, canMerge: Bool) -> [String] {
        // Four pieces at once: most sites hand out a video in fragments.
        ["--newline", "--progress", "--no-playlist", "--no-warnings", "--concurrent-fragments", "4",
         "--progress-template", progressTemplate,
         "--print", "after_move:\(fileMarker)%(filepath)s",
         "-o", folder.appendingPathComponent("%(title).150B.%(ext)s").path]
            // After "--" the link is only ever a link, never an option.
            + format.selector(canMerge: canMerge) + ["--", page.absoluteString]
    }
}
