import AppKit
import Combine
import CryptoKit

/// Saves a video from a page link, through yt-dlp, the open-source engine
/// most video downloaders are built on. It is found where Homebrew puts it,
/// installed through Homebrew when that is there, and otherwise fetched from
/// its own releases into Nex's folder. Nothing runs until a link is given.
///
/// ponytail: English only, like the rest of the newest features.
@MainActor
final class VideoDownloader: ObservableObject {
    static let shared = VideoDownloader()

    enum State: Equatable {
        case idle
        case installing
        case downloading(fraction: Double, title: String, detail: String)
        case done(URL)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// The last files saved, newest first, that are still where they landed.
    @Published private(set) var recent: [URL] = []
    /// The engine's own version, once asked.
    @Published private(set) var engineVersion: String?
    private var process: Process?
    private var errorTail = ""

    private static let releaseURL = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos")!
    private static let sumsURL = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS")!

    private static var ownCopy: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nex/Tools/yt-dlp")
    }

    /// Where files are saved: the folder chosen in Settings, else Downloads.
    static var folder: URL {
        if let path = UserDefaults.standard.string(forKey: DefaultsKey.downloaderFolder), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    private init() {
        recent = (UserDefaults.standard.stringArray(forKey: DefaultsKey.downloaderRecent) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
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
        // The release's own checksum list first: a file that does not match
        // it is never made runnable.
        URLSession.shared.dataTask(with: Self.sumsURL) { sums, _, _ in
            let expected = sums.flatMap { String(data: $0, encoding: .utf8) }
                .flatMap { VideoDownloadSupport.checksum(for: "yt-dlp_macos", in: $0) }
            Self.fetchEngine(expected: expected) { ok in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.state = ok ? .idle : .failed("The downloader could not be fetched or did not check out.")
                    }
                }
            }
        }.resume()
    }

    /// Sites change, and the engine keeps up with them: a newer one through
    /// Homebrew, or the latest release again for Nex's own copy.
    func update() {
        guard !isBusy else { return }
        guard let tool = Self.find("yt-dlp") else { return install() }
        state = .installing
        if tool.hasPrefix("/opt/homebrew") || tool.hasPrefix("/usr/local"), let brew = Self.find("brew") {
            run(brew, ["upgrade", "yt-dlp"]) { [weak self] _ in
                self?.state = .idle
                self?.readVersion()
            }
        } else {
            state = .idle
            install()
        }
    }

    func readVersion() {
        guard !isBusy, let tool = Self.find("yt-dlp") else { return }
        run(tool, ["--version"], line: { [weak self] line in
            if !line.isEmpty { self?.engineVersion = line.trimmingCharacters(in: .whitespaces) }
        }) { _ in }
    }

    nonisolated private static func fetchEngine(expected: String?, done: @escaping (Bool) -> Void) {
        guard let expected else { return done(false) }
        URLSession.shared.downloadTask(with: releaseURL) { file, _, error in
            let result: Result<Void, Error> = Result {
                if let error { throw error }
                guard let file else { throw URLError(.cannotOpenFile) }
                let data = try Data(contentsOf: file, options: .mappedIfSafe)
                let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard actual == expected else { throw URLError(.cannotDecodeContentData) }
                let target = Self.ownCopy
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: file, to: target)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            }
            if case .failure = result { done(false) } else { done(true) }
        }.resume()
    }

    func download(_ page: URL, format: VideoDownloadFormat) {
        guard !isBusy, let tool = Self.find("yt-dlp") else { return }
        let folder = Self.folder
        let arguments = VideoDownloadSupport.arguments(for: page, format: format, folder: folder,
                                                       canMerge: Self.find("ffmpeg") != nil)
        state = .downloading(fraction: 0, title: page.host ?? "", detail: "")
        errorTail = ""
        var finished: URL?
        run(tool, arguments, line: { [weak self] line in
            if let progress = VideoDownloadSupport.progress(from: line) {
                self?.state = .downloading(fraction: progress.fraction, title: progress.title, detail: progress.detail)
            } else if let file = VideoDownloadSupport.finishedFile(from: line) {
                finished = file
            }
        }) { [weak self] ok in
            guard let self else { return }
            if ok, let finished {
                self.state = .done(finished)
                self.remember(finished)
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

    private func remember(_ file: URL) {
        recent = Array(([file] + recent.filter { $0 != file }).prefix(6))
        UserDefaults.standard.set(recent.map(\.path), forKey: DefaultsKey.downloaderRecent)
    }

    func forgetRecent() {
        recent = []
        UserDefaults.standard.removeObject(forKey: DefaultsKey.downloaderRecent)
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
