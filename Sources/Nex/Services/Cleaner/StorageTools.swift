import AppKit
import Combine

/// Disk tool: sizes the children of one folder so the biggest space users
/// show first, and lets the user drill down. Read only until the user trashes
/// a row, and that is always a reversible move to the Trash.
final class DiskAnalyzer: ObservableObject {
    static let shared = DiskAnalyzer()

    struct Entry: Identifiable, Equatable {
        let url: URL
        let size: Int64
        let isDirectory: Bool
        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    @Published private(set) var folder = URL(fileURLWithPath: NSHomeDirectory())
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var scanning = false
    @Published private(set) var failed = 0

    private var token = UUID()
    private init() {}

    var largest: Int64 { entries.first?.size ?? 0 }
    var total: Int64 { entries.reduce(0) { $0 + $1.size } }
    var canGoUp: Bool { folder.path != "/" }

    func scan(_ url: URL? = nil) {
        let target = (url ?? folder).standardizedFileURL
        let mine = UUID()
        token = mine
        folder = target
        entries = []
        scanning = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fm = FileManager.default
            let children = (try? fm.contentsOfDirectory(
                at: target, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [])) ?? []
            var result = [Entry?](repeating: nil, count: children.count)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: children.count) { index in
                let child = children[index]
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                // A link is shown at its own size and never followed.
                let isLink = values?.isSymbolicLink ?? false
                let isDir = !isLink && (values?.isDirectory ?? false)
                let size = isDir ? JunkCleaner.directorySize(of: child, fm: fm) : Self.linkOrFileSize(child)
                lock.lock(); result[index] = Entry(url: child, size: size, isDirectory: isDir); lock.unlock()
            }
            let sorted = result.compactMap { $0 }.sorted { $0.size > $1.size }
            DispatchQueue.main.async {
                guard let self, self.token == mine else { return }
                self.entries = sorted
                self.scanning = false
            }
        }
    }

    func goUp() { scan(folder.deletingLastPathComponent()) }

    /// Moves one row to the Trash. Roots and anything shallow are refused.
    @discardableResult
    func trash(_ entry: Entry) -> Bool {
        guard StorageToolsSupport.isSafeToRemove(entry.url.standardizedFileURL.path) else {
            failed += 1
            return false
        }
        do {
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
            entries.removeAll { $0.id == entry.id }
            return true
        } catch {
            failed += 1
            return false
        }
    }

    func reveal(_ entry: Entry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    private static func linkOrFileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
    }
}

/// Projects tool: finds rebuildable folders (node_modules, target, Pods…)
/// inside project directories, shows size and age, and trashes what the user
/// confirms. Recently touched projects start unchecked.
final class ProjectPurger: ObservableObject {
    static let shared = ProjectPurger()

    enum Phase: Equatable {
        case idle, scanning, results, cleaning
        case done(freed: Int64, failed: Int)
    }

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let project: String
        let size: Int64
        let modified: Date?
        var include: Bool
        var name: String { url.lastPathComponent }
    }

    @Published private(set) var phase: Phase = .idle
    @Published var items: [Item] = []
    @Published private(set) var roots: [URL] = []

    private var token = UUID()
    private init() { roots = Self.defaultRoots() }

    var selectedSize: Int64 { items.filter(\.include).reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedCount: Int { items.filter(\.include).count }

    static func defaultRoots() -> [URL] {
        let home = NSHomeDirectory()
        return ["Developer", "Projects", "Code", "dev", "src", "Work", "repos", "GitHub", "workspace"]
            .map { URL(fileURLWithPath: home + "/" + $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func addRoot(_ url: URL) {
        let url = url.standardizedFileURL
        if !roots.contains(url) { roots.append(url) }
    }

    func setInclude(_ include: Bool, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].include = include
    }

    func reset() {
        token = UUID()
        items = []
        phase = .idle
    }

    func scan() {
        guard phase != .scanning else { return }
        let mine = UUID()
        token = mine
        items = []
        phase = .scanning
        let roots = roots
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var found: [Item] = []
            let fm = FileManager.default
            for root in roots { Self.walk(root, depth: 0, fm: fm, into: &found) }
            found.sort { $0.size > $1.size }
            DispatchQueue.main.async {
                guard let self, self.token == mine else { return }
                self.items = found
                self.phase = .results
            }
        }
    }

    private static func walk(_ dir: URL, depth: Int, fm: FileManager, into found: inout [Item]) {
        guard depth <= StorageToolsSupport.maxWalkDepth,
              let children = try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey,
                                                      .contentModificationDateKey],
                options: []) else { return }
        let siblings = Set(children.map(\.lastPathComponent))
        for child in children {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey,
                                                             .contentModificationDateKey])
            guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
            let name = child.lastPathComponent
            if StorageToolsSupport.isArtifact(name: name, siblings: siblings) {
                let size = JunkCleaner.directorySize(of: child, fm: fm)
                guard size > 0 else { continue }
                let modified = values?.contentModificationDate
                found.append(Item(url: child, project: dir.lastPathComponent, size: size,
                                  modified: modified,
                                  include: !StorageToolsSupport.isRecent(modified)))
            } else if !StorageToolsSupport.skippedWalkNames.contains(name) {
                walk(child, depth: depth + 1, fm: fm, into: &found)
            }
        }
    }

    func cleanSelected() {
        let chosen = items.filter(\.include)
        guard !chosen.isEmpty else { return }
        phase = .cleaning
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fm = FileManager.default
            var freed: Int64 = 0
            var failed = 0
            for item in chosen {
                let path = item.url.standardizedFileURL.path
                guard StorageToolsSupport.isSafeToRemove(path),
                      !UninstallerSupport.isSymbolicLink(item.url) else { failed += 1; continue }
                do {
                    try fm.trashItem(at: item.url, resultingItemURL: nil)
                    freed += item.size
                } catch { failed += 1 }
            }
            DispatchQueue.main.async {
                guard let self, self.phase == .cleaning else { return }
                self.items = []
                self.phase = .done(freed: freed, failed: failed)
            }
        }
    }
}

/// Optimize tool: a short list of user level maintenance tasks, each one safe
/// and reversible or self repairing, run only when the user presses Run.
/// Nothing here asks for administrator rights.
final class SystemOptimizer: ObservableObject {
    static let shared = SystemOptimizer()

    enum Job: String, CaseIterable, Identifiable {
        case thumbnails, savedStates, dns, launchServices, networkDSStore, restartDock, restartFinder
        var id: String { rawValue }

        func title(_ t: StorageToolsStrings) -> String {
            switch self {
            case .thumbnails: return t.text(.jobThumbnails)
            case .savedStates: return t.text(.jobSavedStates)
            case .dns: return t.text(.jobDNS)
            case .launchServices: return t.text(.jobLaunchServices)
            case .networkDSStore: return t.text(.jobNetworkDSStore)
            case .restartDock: return t.text(.jobRestartDock)
            case .restartFinder: return t.text(.jobRestartFinder)
            }
        }

        func detail(_ t: StorageToolsStrings) -> String {
            switch self {
            case .thumbnails: return t.text(.jobThumbnailsInfo)
            case .savedStates: return t.text(.jobSavedStatesInfo)
            case .dns: return t.text(.jobDNSInfo)
            case .launchServices: return t.text(.jobLaunchServicesInfo)
            case .networkDSStore: return t.text(.jobNetworkDSStoreInfo)
            case .restartDock: return t.text(.jobRestartDockInfo)
            case .restartFinder: return t.text(.jobRestartFinderInfo)
            }
        }

        var symbol: String {
            switch self {
            case .thumbnails: return "photo.on.rectangle"
            case .savedStates: return "clock.arrow.circlepath"
            case .dns: return "network"
            case .launchServices: return "arrow.up.forward.app"
            case .networkDSStore: return "externaldrive.badge.xmark"
            case .restartDock: return "dock.rectangle"
            case .restartFinder: return "folder"
            }
        }
    }

    enum Outcome: Equatable { case pending, running, ok(String), failed(String) }

    @Published private(set) var outcomes: [Job: Outcome] = [:]
    @Published private(set) var running = false
    private init() {}

    func outcome(_ task: Job) -> Outcome { outcomes[task] ?? .pending }

    func run(_ tasks: [Job]) {
        guard !running, !tasks.isEmpty else { return }
        running = true
        for task in tasks { outcomes[task] = .running }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for task in tasks {
                let result = Self.perform(task)
                DispatchQueue.main.async { self?.outcomes[task] = result }
            }
            DispatchQueue.main.async { self?.running = false }
        }
    }

    private static func exec(_ path: String, _ args: [String], timeout: TimeInterval = 60) -> Outcome {
        guard FileManager.default.isExecutableFile(atPath: path) else { return .failed(StorageToolsStrings.current.text(.outToolMissing)) }
        let result = BoundedProcessRunner.run(path, args, timeout: timeout, maxOutputBytes: 4_096)
        if result.timedOut { return .failed(StorageToolsStrings.current.text(.outTimedOut)) }
        return result.status == 0 ? .ok(StorageToolsStrings.current.text(.outDone))
            : .failed(StorageToolsStrings.current.text(.outExit, n: Int(result.status)))
    }

    private static func perform(_ task: Job) -> Outcome {
        switch task {
        case .thumbnails:
            return exec("/usr/bin/qlmanage", ["-r", "cache"])
        case .dns:
            return exec("/usr/bin/dscacheutil", ["-flushcache"])
        case .launchServices:
            return exec("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
                        ["-kill", "-r", "-domain", "local", "-domain", "user"], timeout: 180)
        case .networkDSStore:
            return exec("/usr/bin/defaults",
                        ["write", "com.apple.desktopservices", "DSDontWriteNetworkStores", "-bool", "true"])
        case .restartDock:
            return exec("/usr/bin/killall", ["Dock"])
        case .restartFinder:
            return exec("/usr/bin/killall", ["Finder"])
        case .savedStates:
            let dir = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Saved Application State")
            let fm = FileManager.default
            let cutoff = Date().addingTimeInterval(-Double(StorageToolsSupport.savedStateDays) * 86_400)
            let children = (try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [])) ?? []
            var moved = 0
            for child in children where child.pathExtension == "savedState" {
                let modified = (try? child.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate
                guard let modified, modified < cutoff,
                      !UninstallerSupport.isSymbolicLink(child) else { continue }
                if (try? fm.trashItem(at: child, resultingItemURL: nil)) != nil { moved += 1 }
            }
            return .ok(StorageToolsStrings.current.text(.outMoved, n: moved))
        }
    }
}

/// Installers tool: leftover .dmg/.pkg files in Downloads and Desktop.
/// Installers older than a week start checked; newer ones start unchecked.
final class InstallerCleaner: ObservableObject {
    static let shared = InstallerCleaner()

    enum Phase: Equatable {
        case idle, scanning, results, cleaning
        case done(freed: Int64, failed: Int)
    }

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let size: Int64
        let modified: Date?
        var include: Bool
        var name: String { url.lastPathComponent }
    }

    @Published private(set) var phase: Phase = .idle
    @Published var items: [Item] = []
    private var token = UUID()
    private init() {}

    var selectedSize: Int64 { items.filter(\.include).reduce(0) { $0 + $1.size } }
    var selectedCount: Int { items.filter(\.include).count }

    func setInclude(_ include: Bool, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].include = include
    }

    func reset() { token = UUID(); items = []; phase = .idle }

    func scan() {
        guard phase != .scanning else { return }
        let mine = UUID()
        token = mine
        items = []
        phase = .scanning
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fm = FileManager.default
            var found: [Item] = []
            for folder in ["Downloads", "Desktop"] {
                let dir = URL(fileURLWithPath: NSHomeDirectory() + "/" + folder)
                let children = (try? fm.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles])) ?? []
                for file in children where StorageToolsSupport.isInstaller(file.lastPathComponent) {
                    let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isSymbolicLinkKey])
                    guard values?.isSymbolicLink != true else { continue }
                    let size = JunkCleaner.directorySize(of: file, fm: fm)
                    let modified = values?.contentModificationDate
                    found.append(Item(url: file, size: size, modified: modified,
                                      include: !StorageToolsSupport.isRecent(modified)))
                }
            }
            found.sort { $0.size > $1.size }
            DispatchQueue.main.async {
                guard let self, self.token == mine else { return }
                self.items = found
                self.phase = .results
            }
        }
    }

    func cleanSelected() {
        let chosen = items.filter(\.include)
        guard !chosen.isEmpty else { return }
        phase = .cleaning
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var freed: Int64 = 0
            var failed = 0
            for item in chosen {
                guard StorageToolsSupport.isInstaller(item.name),
                      StorageToolsSupport.isSafeToRemove(item.url.standardizedFileURL.path),
                      !UninstallerSupport.isSymbolicLink(item.url) else { failed += 1; continue }
                do {
                    try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                    freed += item.size
                } catch { failed += 1 }
            }
            DispatchQueue.main.async {
                guard let self, self.phase == .cleaning else { return }
                self.items = []
                self.phase = .done(freed: freed, failed: failed)
            }
        }
    }
}

/// Touch ID for sudo: one line in /etc/pam.d/sudo_local. Turning it on or off
/// asks for the administrator password through the standard system prompt.
enum TouchIDSudo {
    static let path = "/etc/pam.d/sudo_local"
    static let line = "auth       sufficient     pam_tid.so"

    static var supported: Bool {
        FileManager.default.fileExists(atPath: "/etc/pam.d/sudo_local.template")
    }

    static var enabled: Bool {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
        return StorageToolsSupport.touchIDEnabled(in: text)
    }

    /// Returns an error text, or nil on success.
    static func set(_ on: Bool) -> String? {
        let shell = on
            ? "printf '%s\\n' '\(line)' > \(path) && chmod 444 \(path)"
            : "rm -f \(path)"
        let script = "do shell script \"\(shell)\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        return error?[NSAppleScript.errorMessage] as? String
    }
}
