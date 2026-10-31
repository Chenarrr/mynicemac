import AppKit
import Combine

/// Saves a video from a page link, through yt-dlp, the open-source engine
/// most video downloaders are built on. It is found where Homebrew puts it,
/// installed through Homebrew when that is there, and otherwise fetched from
/// its own releases into Nex's folder. Nothing runs until a link is given.
///
/// ponytail: English only, like the rest of what this fork adds.
@MainActor
final class VideoDownloader: ObservableObject {
    static let shared = VideoDownloader()

    enum State: Equatable {
        case idle
        case installing
        case downloading(fraction: Double, title: String)
        case done(URL)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    private var process: Process?
    private var errorTail = ""

    private static let releaseURL = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos")!

    private static var ownCopy: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nex/Tools/yt-dlp")
    }

    static func find(_ name: String) -> String? {
        let places = ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"] + (name == "yt-dlp" ? [ownCopy.path] : [])
        return places.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var isInstalled: Bool { Self.find("yt-dlp") != nil }

    var isBusy: Bool {
        switch state {
        case .installing, .downloading: true
        default: false
        }
    }

    /// Through Homebrew when it is there, else the engine's own release.
    func install() {
        guard !isBusy else { return }
        state = .installing
        if let brew = Self.find("brew") {
            run(brew, ["install", "yt-dlp"]) { [weak self] ok in
                self?.state = ok && self?.isInstalled == true ? .idle : .failed("Homebrew could not install the downloader.")
            }
            return
        }
        URLSession.shared.downloadTask(with: Self.releaseURL) { file, _, error in
            let result: Result<Void, Error> = Result {
                if let error { throw error }
                guard let file else { throw URLError(.cannotOpenFile) }
                let target = Self.ownCopy
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: file, to: target)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if case .failure = result { self.state = .failed("The downloader could not be fetched.") } else { self.state = .idle }
                }
            }
        }.resume()
    }

    func download(_ page: URL, format: VideoDownloadFormat) {
        guard !isBusy, let tool = Self.find("yt-dlp") else { return }
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let arguments = VideoDownloadSupport.arguments(for: page, format: format, folder: folder,
                                                       canMerge: Self.find("ffmpeg") != nil)
        state = .downloading(fraction: 0, title: page.host ?? "")
        errorTail = ""
        var finished: URL?
        run(tool, arguments, line: { [weak self] line in
            if let progress = VideoDownloadSupport.progress(from: line) {
                self?.state = .downloading(fraction: progress.fraction, title: progress.title)
            } else if let file = VideoDownloadSupport.finishedFile(from: line) {
                finished = file
            }
        }) { [weak self] ok in
            guard let self else { return }
            if ok, let finished {
                self.state = .done(finished)
                NotchService.shared.flash(NotchHUD(kind: .note(symbol: "arrow.down.circle.fill", warn: false),
                                                   text: "Video saved"), duration: 3)
            } else if case .downloading = self.state {
                let reason = self.errorTail.split(separator: "\n").last.map(String.init) ?? ""
                self.state = .failed(reason.isEmpty ? "That link could not be downloaded." : reason)
            }
        }
    }

    func cancel() {
        process?.terminate()
        process = nil
        state = .idle
    }

    func reset() {
        if !isBusy { state = .idle }
    }

    /// One process, its output read line by line as it comes.
    private func run(_ path: String, _ arguments: [String], line: ((String) -> Void)? = nil,
                     done: @escaping (Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        process.environment = environment
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        var pending = ""
        output.fileHandleForReading.readabilityHandler = { handle in
            let text = String(decoding: handle.availableData, as: UTF8.self)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    pending += text
                    while let end = pending.firstIndex(of: "\n") {
                        line?(String(pending[..<end]))
                        pending.removeSubrange(...end)
                    }
                }
            }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let text = String(decoding: handle.availableData, as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.errorTail = String(((self?.errorTail ?? "") + text).suffix(600)) } }
        }
        process.terminationHandler = { finished in
            output.fileHandleForReading.readabilityHandler = nil
            errors.fileHandleForReading.readabilityHandler = nil
            let ok = finished.terminationStatus == 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if !pending.isEmpty { line?(pending) }
                    done(ok)
                }
            }
        }
        do {
            try process.run()
            self.process = process
        } catch {
            state = .failed("The downloader could not start.")
        }
    }
}
