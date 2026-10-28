import AppKit
import CoreLocation
import EventKit
import IOBluetooth
import IOKit
import SwiftUI

// The notch modules that need data of their own. Each is its own small
// observable, so a weather update never redraws the music card.

// MARK: - Weather

/// Current weather from Open-Meteo (no key, no account), for the place the
/// Mac is, or a city the user typed. Fetched when the module shows and at
/// most every 20 minutes.
@MainActor
final class NotchWeather: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = NotchWeather()

    struct Reading: Equatable {
        var temperature: Double
        var high: Double
        var low: Double
        var code: Int
        var wind: Double
        var humidity: Double
        var place: String
        var isDay: Bool
    }

    @Published private(set) var reading: Reading?
    @Published private(set) var status: String?
    /// The location was never asked for; the card offers to, instead of a
    /// prompt appearing just because the notch opened.
    @Published private(set) var needsPermission = false

    private let location = CLLocationManager()
    private var lastFetch = Date.distantPast
    private var fetching = false

    private override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    var usesFahrenheit: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.notchWeatherFahrenheit) }

    /// A made-up sky for `--snapshot` renders, so they never show where this Mac is.
    func loadSnapshotPreview() {
        reading = Reading(temperature: 21, high: 24, low: 14, code: 2, wind: 9, humidity: 48, place: "Cupertino", isDay: true)
        status = nil
        lastFetch = Date()
    }

    func refreshIfStale() {
        guard !fetching, Date().timeIntervalSince(lastFetch) > 20 * 60 || reading == nil else { return }
        refresh()
    }

    /// `asking` is true only for the person's own tap: the system's location
    /// prompt never appears on its own.
    func refresh(asking: Bool = false) {
        let city = (UserDefaults.standard.string(forKey: DefaultsKey.notchWeatherCity) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        needsPermission = false
        if !city.isEmpty {
            fetching = true
            Task { await geocodeAndFetch(city) }
            return
        }
        switch location.authorizationStatus {
        case .notDetermined:
            if asking {
                location.requestWhenInUseAuthorization()
            } else {
                needsPermission = true
                status = "Use your location, or type a city in Notch settings"
            }
        case .denied, .restricted:
            status = "Allow Location, or type a city in Notch settings"
        default:
            fetching = true
            location.requestLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in
            await self.fetch(latitude: coordinate.latitude, longitude: coordinate.longitude, place: nil)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.fetching = false
            self.status = "Location unavailable"
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorizedAlways { self.refresh() }
        }
    }

    private func geocodeAndFetch(_ city: String) async {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["results"] as? [[String: Any]])?.first,
              let latitude = first["latitude"] as? Double, let longitude = first["longitude"] as? Double else {
            fetching = false
            status = "City not found"
            return
        }
        await fetch(latitude: latitude, longitude: longitude, place: first["name"] as? String)
    }

    private func fetch(latitude: Double, longitude: Double, place: String?) async {
        defer { fetching = false }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,wind_speed_10m,relative_humidity_2m,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "temperature_unit", value: usesFahrenheit ? "fahrenheit" : "celsius"),
        ]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let daily = json["daily"] as? [String: Any] else {
            status = "Weather unavailable"
            return
        }
        var name = place ?? ""
        if name.isEmpty, let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: latitude, longitude: longitude)).first {
            // The town, else the wider area; never `name`, which can be a
            // street address or a building number.
            name = mark.locality ?? mark.subAdministrativeArea ?? mark.administrativeArea ?? mark.country ?? ""
        }
        let next = Reading(
            temperature: current["temperature_2m"] as? Double ?? 0,
            high: (daily["temperature_2m_max"] as? [Double])?.first ?? 0,
            low: (daily["temperature_2m_min"] as? [Double])?.first ?? 0,
            code: current["weather_code"] as? Int ?? 0,
            wind: current["wind_speed_10m"] as? Double ?? 0,
            humidity: current["relative_humidity_2m"] as? Double ?? 0,
            place: name,
            isDay: (current["is_day"] as? Int ?? 1) == 1)
        lastFetch = Date()
        status = nil
        withAnimation(AppAppearanceController.shared.motion.spring) { reading = next }
    }

    /// WMO weather codes as SF Symbols and words.
    static func describe(_ code: Int, isDay: Bool) -> (symbol: String, text: String) {
        switch code {
        case 0: return (isDay ? "sun.max.fill" : "moon.stars.fill", "Clear")
        case 1, 2: return (isDay ? "cloud.sun.fill" : "cloud.moon.fill", "Partly cloudy")
        case 3: return ("cloud.fill", "Cloudy")
        case 45, 48: return ("cloud.fog.fill", "Fog")
        case 51...57: return ("cloud.drizzle.fill", "Drizzle")
        case 61...67, 80...82: return ("cloud.rain.fill", "Rain")
        case 71...77, 85, 86: return ("cloud.snow.fill", "Snow")
        case 95...99: return ("cloud.bolt.rain.fill", "Thunderstorm")
        default: return ("cloud.fill", "—")
        }
    }
}

// MARK: - Reminders

/// The open to-dos from Reminders: tick one off or add a new one without
/// leaving the notch.
@MainActor
final class NotchReminders: ObservableObject {
    static let shared = NotchReminders()

    @Published private(set) var items: [EKReminder] = []
    /// Every open reminder, not only the few listed.
    @Published private(set) var openCount = 0
    @Published private(set) var access = EKEventStore.authorizationStatus(for: .reminder)

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func requestAccess() {
        store.requestFullAccessToReminders { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        access = EKEventStore.authorizationStatus(for: .reminder)
        guard access == .fullAccess else { return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] found in
            let sorted = (found ?? []).sorted {
                ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
            }
            Task { @MainActor in
                guard let self else { return }
                withAnimation(AppAppearanceController.shared.motion.spring) {
                    self.items = Array(sorted.prefix(8))
                    self.openCount = sorted.count
                }
            }
        }
    }

    func complete(_ reminder: EKReminder) {
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
        withAnimation(AppAppearanceController.shared.motion.spring) {
            items.removeAll { $0.calendarItemIdentifier == reminder.calendarItemIdentifier }
            openCount = max(0, openCount - 1)
        }
        // The next one waiting moves up into the list.
        refresh()
    }

    func add(_ title: String) {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let calendar = store.defaultCalendarForNewReminders() else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = text
        reminder.calendar = calendar
        try? store.save(reminder, commit: true)
        refresh()
    }
}

// MARK: - Developer

/// What a developer glances at: the last Xcode build, Codex limits next to
/// Claude's, running Docker containers and open pull requests. Every part
/// reads a local file or CLI the person already has; nothing is asked for.
@MainActor
final class NotchDeveloper: ObservableObject {
    static let shared = NotchDeveloper()

    struct XcodeBuild: Equatable {
        var project: String
        var succeeded: Bool
        var warnings: Int
        var errors: Int
        var finishedAt: Date
    }

    struct CodexLimits: Equatable {
        var sessionPercent: Double
        var weeklyPercent: Double
        var sessionResets: Date?
        var weeklyResets: Date?
    }

    /// A container list, or nil when the daemon is not running.
    struct Container: Identifiable, Equatable {
        let id: String
        let name: String
        let status: String
    }

    struct PullRequest: Identifiable, Equatable {
        var id: String { url }
        let title: String
        let repository: String
        let url: String
    }

    @Published private(set) var xcode: XcodeBuild?
    @Published private(set) var codex: CodexLimits?
    @Published private(set) var containers: [Container]?
    @Published private(set) var pullRequests: [PullRequest]?
    /// False until the first read lands, so "not found" never flashes.
    @Published private(set) var loaded = false

    private let queue = DispatchQueue(label: "com.nex.notch-developer", qos: .utility)
    private var xcodeStream: FSEventStreamRef?
    private var lastReported: Date?
    /// Called with a finished build so the closed notch can say so.
    var onBuildFinished: ((XcodeBuild) -> Void)?

    private init() {}

    func refresh() {
        let defaults = UserDefaults.standard
        queue.async { [weak self] in
            let xcode = defaults.bool(forKey: DefaultsKey.notchDevXcode) ? Self.latestXcodeBuild() : nil
            let codex = defaults.bool(forKey: DefaultsKey.notchDevCodex) ? Self.latestCodexLimits() : nil
            let containers = defaults.bool(forKey: DefaultsKey.notchDevDocker) ? Self.dockerContainers() : nil
            let pulls = defaults.bool(forKey: DefaultsKey.notchDevGitHub) ? Self.openPullRequests() : nil
            DispatchQueue.main.async {
                guard let self else { return }
                withAnimation(AppAppearanceController.shared.motion.spring) {
                    self.xcode = xcode
                    self.codex = codex
                    self.containers = containers
                    self.pullRequests = pulls
                    self.loaded = true
                }
            }
        }
    }

    // MARK: Xcode

    nonisolated static var derivedData: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true)
    }

    /// Watches DerivedData for builds finishing, so a build result can show
    /// in the closed notch. A directory watch costs nothing between builds.
    func syncXcodeWatch() {
        let wanted = AppFeature.notch.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.notchEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.notchDevXcode)
            && UserDefaults.standard.bool(forKey: DefaultsKey.notchXcodeActivity)
        if !wanted {
            if let xcodeStream {
                FSEventStreamStop(xcodeStream)
                FSEventStreamInvalidate(xcodeStream)
                FSEventStreamRelease(xcodeStream)
            }
            xcodeStream = nil
            return
        }
        guard xcodeStream == nil, FileManager.default.fileExists(atPath: Self.derivedData.path) else { return }
        // Build logs land two folders down (Project-xxxx/Logs/Build), which
        // a plain folder watch never sees; FSEvents follows the whole tree
        // and batches bursts into one call every few seconds.
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let names = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            guard names.prefix(count).contains(where: { $0.contains("/Logs/Build") }) else { return }
            Unmanaged<NotchDeveloper>.fromOpaque(info).takeUnretainedValue().checkForNewBuild()
        }
        guard let stream = FSEventStreamCreate(nil, callback, &context, [Self.derivedData.path] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2.0,
                                               FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes)) else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        xcodeStream = stream
        lastReported = Self.latestXcodeBuild()?.finishedAt
    }

    nonisolated fileprivate func checkForNewBuild() {
        // Xcode touches the project folder as the build log lands.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let build = Self.latestXcodeBuild() else { return }
            DispatchQueue.main.async {
                guard let self, build.finishedAt != self.lastReported,
                      Date().timeIntervalSince(build.finishedAt) < 120 else { return }
                self.lastReported = build.finishedAt
                self.xcode = build
                self.onBuildFinished?(build)
            }
        }
    }

    /// The newest build across every project, read from each project's
    /// LogStoreManifest.plist (no log decompression needed).
    nonisolated static func latestXcodeBuild() -> XcodeBuild? {
        let fm = FileManager.default
        guard let projects = try? fm.contentsOfDirectory(at: derivedData, includingPropertiesForKeys: nil) else { return nil }
        var best: XcodeBuild?
        for project in projects {
            let manifest = project.appendingPathComponent("Logs/Build/LogStoreManifest.plist")
            guard let plist = NSDictionary(contentsOf: manifest) as? [String: Any],
                  let logs = plist["logs"] as? [String: [String: Any]] else { continue }
            for log in logs.values {
                guard let stopped = log["timeStoppedRecording"] as? Double else { continue }
                let date = Date(timeIntervalSinceReferenceDate: stopped)
                guard best.map({ date > $0.finishedAt }) ?? true else { continue }
                let summary = log["primaryObservable"] as? [String: Any]
                // "S" success, "W" warnings, "E" errors.
                let status = summary?["highLevelStatus"] as? String ?? "S"
                let name = log["schemeIdentifier-schemeName"] as? String
                    ?? project.lastPathComponent.components(separatedBy: "-").first ?? "Project"
                best = XcodeBuild(project: name,
                                  succeeded: status != "E",
                                  warnings: summary?["totalNumberOfWarnings"] as? Int ?? 0,
                                  errors: summary?["totalNumberOfErrors"] as? Int ?? 0,
                                  finishedAt: date)
            }
        }
        return best
    }

    // MARK: Codex

    /// Codex CLI writes its rate limits into every session log; the newest
    /// line that has them is the current state.
    nonisolated static func latestCodexLimits() -> CodexLimits? {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions", isDirectory: true)
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var newest: (url: URL, date: Date)?
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if newest.map({ date > $0.date }) ?? true { newest = (url, date) }
        }
        guard let file = newest?.url, let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() where line.contains("rate_limits") {
            guard let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let limits = Self.find("rate_limits", in: json) as? [String: Any] else { continue }
            let primary = limits["primary"] as? [String: Any]
            let secondary = limits["secondary"] as? [String: Any]
            // Older logs give the seconds left at the time of the line, so
            // they count from the line's own timestamp, not from now.
            let stamp = (json["timestamp"] as? String).flatMap { ISO8601DateFormatter.fractional.date(from: $0) }
                ?? (json["timestamp"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
            func resets(_ window: [String: Any]?) -> Date? {
                if let at = window?["resets_at"] as? Double { return Date(timeIntervalSince1970: at) }
                if let seconds = window?["resets_in_seconds"] as? Double {
                    return (stamp ?? Date()).addingTimeInterval(seconds)
                }
                return nil
            }
            return CodexLimits(sessionPercent: primary?["used_percent"] as? Double ?? 0,
                               weeklyPercent: secondary?["used_percent"] as? Double ?? 0,
                               sessionResets: resets(primary), weeklyResets: resets(secondary))
        }
        return nil
    }

    nonisolated private static func find(_ key: String, in value: Any) -> Any? {
        if let dictionary = value as? [String: Any] {
            if let found = dictionary[key] { return found }
            for child in dictionary.values { if let found = find(key, in: child) { return found } }
        } else if let array = value as? [Any] {
            for child in array { if let found = find(key, in: child) { return found } }
        }
        return nil
    }

    // MARK: Docker and GitHub

    nonisolated private static func tool(_ name: String) -> String? {
        ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/Applications/Docker.app/Contents/Resources/bin/\(name)"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    nonisolated static func dockerContainers() -> [Container]? {
        guard let docker = tool("docker") else { return nil }
        let result = Shell.run(docker, ["ps", "--format", "{{.ID}}\t{{.Names}}\t{{.Status}}"], timeout: 4)
        // The command is there but the daemon is not: say so, not "none".
        guard result.status == 0 else { return [Container(id: "", name: "", status: "stopped")] }
        return result.output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3 else { return nil }
            return Container(id: parts[0], name: parts[1], status: parts[2])
        }
    }

    nonisolated static func openPullRequests() -> [PullRequest]? {
        guard let gh = tool("gh") else { return nil }
        let result = Shell.run(gh, ["search", "prs", "--author=@me", "--state=open", "--limit", "8",
                                    "--json", "title,url,repository"], timeout: 8)
        guard result.status == 0, let data = result.output.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let title = row["title"] as? String, let url = row["url"] as? String else { return nil }
            let repository = (row["repository"] as? [String: Any])?["nameWithOwner"] as? String ?? ""
            return PullRequest(title: title, repository: repository, url: url)
        }
    }
}

// MARK: - Apps

/// The apps the person reaches for most, ranked by Quick Switch's learned
/// usage, then by what is running.
enum NotchApps {
    static func favorites(limit: Int = 8) -> [(name: String, icon: NSImage, url: URL)] {
        let usage = (UserDefaults.standard.data(forKey: DefaultsKey.quickSwitchUsage))
            .flatMap { try? JSONDecoder().decode([String: QuickSwitchUsage].self, from: $0) } ?? [:]
        let now = Date()
        var ids = usage.sorted { $0.value.score(at: now) > $1.value.score(at: now) }.map(\.key)
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, !ids.contains(id), id != Bundle.main.bundleIdentifier { ids.append(id) }
        }
        return ids.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return (FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                    NSWorkspace.shared.icon(forFile: url.path), url)
        }
        .prefix(limit).map { $0 }
    }
}

// MARK: - Drop actions

/// What a file dropped on the notch can become.
enum NotchDropAction: String, CaseIterable, Identifiable {
    case shelf, airDrop, zip, png, trash
    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelf: "Shelf"
        case .airDrop: "AirDrop"
        case .zip: "Zip"
        case .png: "To PNG"
        case .trash: "Trash"
        }
    }

    var symbol: String {
        switch self {
        case .shelf: "tray.and.arrow.down.fill"
        case .airDrop: "airplayaudio"
        case .zip: "doc.zipper"
        case .png: "photo.on.rectangle"
        case .trash: "trash.fill"
        }
    }

    /// Runs the action on the dropped files. Zips and conversions land next
    /// to the originals; the Trash keeps everything restorable.
    @MainActor
    func perform(on urls: [URL]) {
        guard !urls.isEmpty else { return }
        switch self {
        case .shelf:
            _ = ShelfService.shared.accept(providers: urls.map { NSItemProvider(object: $0 as NSURL) })
        case .airDrop:
            NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
        case .zip:
            DispatchQueue.global(qos: .userInitiated).async {
                let folder = urls[0].deletingLastPathComponent()
                let name = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "Archive"
                var target = folder.appendingPathComponent("\(name).zip")
                var index = 2
                while FileManager.default.fileExists(atPath: target.path) {
                    target = folder.appendingPathComponent("\(name) \(index).zip")
                    index += 1
                }
                if urls.count == 1 {
                    _ = Shell.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", urls[0].path, target.path],
                                  timeout: 600)
                } else {
                    _ = Shell.run("/usr/bin/zip", ["-r", "-q", target.path] + urls.map(\.lastPathComponent), timeout: 600)
                }
                DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([target]) }
            }
        case .png:
            var made: [URL] = []
            for url in urls {
                guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
                let target = url.deletingPathExtension().appendingPathExtension("png")
                let finalTarget = target == url ? url.deletingPathExtension().appendingPathExtension("copy.png") : target
                if (try? png.write(to: finalTarget)) != nil { made.append(finalTarget) }
            }
            if !made.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(made) }
        case .trash:
            for url in urls { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            NSSound(named: "Purr")?.play()
        }
    }

    /// Pulls file URLs out of a drop.
    static func fileURLs(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()
        for provider in providers where provider.hasItemConformingToTypeIdentifier("public.file-url") {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { lock.withLock { urls.append(url) } }
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(urls) }
    }
}

// MARK: - Small things

enum NotchQuotes {
    static let all = [
        "Simplicity is the ultimate sophistication.", "Make it work, make it right, make it fast.",
        "The best way out is always through.", "Done is better than perfect.",
        "Small steps every day.", "Focus is saying no to a thousand things.",
        "What gets measured gets managed.", "Stay hungry, stay foolish.",
        "Well begun is half done.", "Quality is not an act, it is a habit.",
        "Less, but better.", "Ship it.", "Slow is smooth, smooth is fast.",
        "The details are not the details. They make the design.",
    ]

    static var today: String {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return all[day % all.count]
    }
}

/// How far through the day, from wake to midnight, for a progress ring.
enum NotchDayProgress {
    static func fraction(at date: Date = Date(), calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: date)
        return min(1, max(0, date.timeIntervalSince(start) / 86_400))
    }
}

extension ISO8601DateFormatter {
    /// ISO 8601 with fractional seconds, the shape CLI logs write.
    static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

// MARK: - Lyrics

/// Time-synced lyrics from LRCLIB, an open lyrics database (no key). One
/// request per track, kept for the session.
@MainActor
final class NotchLyrics: ObservableObject {
    static let shared = NotchLyrics()

    typealias Line = NotchLyricsParser.Line

    @Published private(set) var lines: [Line] = []
    private var loadedFor: String?
    private var cache: [String: [Line]] = [:]

    func load(title: String?, artist: String?, duration: Double?) {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.notchLyrics),
              let title, !title.isEmpty else {
            // Forget the song too, so it loads again when it comes back.
            loadedFor = nil
            if !lines.isEmpty { lines = [] }
            return
        }
        let key = "\(title)\u{1}\(artist ?? "")"
        guard key != loadedFor else { return }
        loadedFor = key
        if let cached = cache[key] {
            lines = cached
            return
        }
        lines = []
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [URLQueryItem(name: "track_name", value: title),
                                 URLQueryItem(name: "artist_name", value: artist ?? "")]
        if let duration, duration.isFinite, (1...604_800).contains(duration) {
            components.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        guard let url = components.url else { return }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Nex (\(AppInfo.repositoryURL.absoluteString))", forHTTPHeaderField: "User-Agent")
        Task {
            var parsed: [Line] = []
            let reply = try? await URLSession.shared.data(for: request)
            let status = (reply?.1 as? HTTPURLResponse)?.statusCode
            if let data = reply?.0, status == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let synced = json["syncedLyrics"] as? String {
                parsed = Self.parse(synced)
            }
            // A song without lyrics stays known; a dropped connection is
            // tried again the next time the song plays.
            if status == 200 || status == 404 { cache[key] = parsed }
            if loadedFor == key {
                withAnimation(AppAppearanceController.shared.motion.spring) { lines = parsed }
            }
        }
    }

    nonisolated static func parse(_ lrc: String) -> [Line] { NotchLyricsParser.parse(lrc) }

    nonisolated static func current(_ lines: [Line], at position: Double) -> Line? {
        NotchLyricsParser.current(lines, at: position)
    }
}

// MARK: - Bluetooth

/// Paired Bluetooth devices, connected with a click. Connecting blocks
/// while the radio talks, so it runs off the main thread.
@MainActor
final class NotchBluetooth: ObservableObject {
    static let shared = NotchBluetooth()

    struct Device: Identifiable, Equatable {
        let id: String
        let name: String
        let connected: Bool
        let symbol: String
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var busy: Set<String> = []

    private let queue = DispatchQueue(label: "com.nex.notch-bluetooth", qos: .userInitiated)

    /// The first call into IOBluetooth waits for the system's Bluetooth
    /// permission check, so the list is read off the main thread.
    func refresh() {
        queue.async {
            let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
            let found = paired.compactMap { device -> Device? in
                guard let address = device.addressString else { return nil }
                return Device(id: address, name: device.name ?? address, connected: device.isConnected(),
                              symbol: Self.symbol(for: device))
            }
            .sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard found != self.devices else { return }
                    withAnimation(AppAppearanceController.shared.motion.spring) { self.devices = found }
                }
            }
        }
    }

    func toggle(_ device: Device) {
        guard !busy.contains(device.id) else { return }
        busy.insert(device.id)
        let address = device.id
        let connect = !device.connected
        DispatchQueue.global(qos: .userInitiated).async {
            if let target = IOBluetoothDevice(addressString: address) {
                _ = connect ? target.openConnection() : target.closeConnection()
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy.remove(address)
                    self.refresh()
                }
            }
        }
    }

    /// The device's picture from its name first (AirPods Pro, Beats, a Magic
    /// Mouse), then its class: 4 is audio, 5 peripherals, 2 phones.
    nonisolated static func symbol(for device: IOBluetoothDevice) -> String {
        let byClass: String
        switch device.deviceClassMajor {
        case 4: byClass = "headphones"
        case 5: byClass = "keyboard.fill"
        case 2: byClass = "iphone"
        default: byClass = "dot.radiowaves.left.and.right"
        }
        return NotchDeviceSymbols.drawable(NotchDeviceSymbols.candidates(forName: device.name ?? ""), fallback: byClass)
    }

    /// A device's battery, when it tells: headphones through their own
    /// properties (the average of both buds), Magic accessories through the
    /// I/O registry.
    nonisolated static func battery(of device: IOBluetoothDevice) -> Int? {
        func read(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)),
                  let value = device.value(forKey: key) as? Int, value > 0, value <= 100 else { return nil }
            return value
        }
        let buds = [read("batteryPercentLeft"), read("batteryPercentRight")].compactMap { $0 }
        if !buds.isEmpty { return buds.reduce(0, +) / buds.count }
        if let single = read("batteryPercentSingle") ?? read("batteryPercentCombined") { return single }
        guard let address = device.addressString else { return nil }
        return registryBattery(address: address)
    }

    nonisolated private static func registryBattery(address: String) -> Int? {
        let wanted = address.replacingOccurrences(of: "-", with: ":").uppercased()
        for className in ["AppleDeviceManagementHIDEventService", "AppleBluetoothHIDKeyboard", "BNBTrackpadDevice",
                          "BNBMouseDevice"] {
            var iterator = io_iterator_t()
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
            else { continue }
            defer { IOObjectRelease(iterator) }
            while case let service = IOIteratorNext(iterator), service != 0 {
                defer { IOObjectRelease(service) }
                func property(_ key: String) -> Any? {
                    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                }
                guard let percent = property("BatteryPercent") as? Int, percent > 0, percent <= 100,
                      let found = property("DeviceAddress") as? String,
                      found.replacingOccurrences(of: "-", with: ":").uppercased() == wanted else { continue }
                return percent
            }
        }
        return nil
    }
}

// MARK: - Screen Time

/// How long each app was in front today, counted from app switches only:
/// no polling, no screenshots, nothing sent anywhere. Pauses while the Mac
/// sleeps or the screen is locked.
@MainActor
final class NotchScreenTime: ObservableObject {
    static let shared = NotchScreenTime()

    @Published private(set) var today: [String: Double] = [:]
    private var current: (id: String, since: Date)?
    private var observers: [NSObjectProtocol] = []
    /// Screen lock and unlock come through the distributed centre.
    private var lockObservers: [NSObjectProtocol] = []
    private var dayKey = ""

    var isRunning: Bool { !observers.isEmpty }

    func sync(enabled: Bool) {
        if enabled, observers.isEmpty { start() }
        if !enabled, !observers.isEmpty { stop() }
    }

    private func start() {
        load()
        if let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier { current = (app, Date()) }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.switchTo(id) }
        })
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.switchTo(nil) }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.switchTo(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) }
            })
        }
        let distributed = DistributedNotificationCenter.default()
        lockObservers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"),
                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.switchTo(nil) }
        })
        lockObservers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"),
                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.switchTo(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) }
        })
    }

    private func stop() {
        switchTo(nil)
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        lockObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        lockObservers = []
    }

    private func switchTo(_ id: String?) {
        let now = Date()
        rollDayIfNeeded()
        if let current {
            // A stretch that began yesterday counts only from midnight.
            let since = max(current.since, Calendar.current.startOfDay(for: now))
            today[current.id, default: 0] += max(0, now.timeIntervalSince(since))
            save()
        }
        current = id.map { ($0, now) }
    }

    /// Today's totals, including the app in front right now.
    func totals(at now: Date = Date()) -> [(id: String, seconds: Double)] {
        // Past midnight with no switch yet, yesterday's totals are not today's.
        var totals = Self.key(for: now) == dayKey ? today : [:]
        if let current {
            let since = max(current.since, Calendar.current.startOfDay(for: now))
            totals[current.id, default: 0] += max(0, now.timeIntervalSince(since))
        }
        return totals.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }

    private static func key(for date: Date) -> String { NotchFocusState.dayFormatter.string(from: date) }

    private func rollDayIfNeeded() {
        let key = Self.key(for: Date())
        if key != dayKey {
            dayKey = key
            today = [:]
        }
    }

    private func load() {
        dayKey = Self.key(for: Date())
        let saved = UserDefaults.standard.dictionary(forKey: DefaultsKey.notchScreenTime) ?? [:]
        today = (saved["day"] as? String) == dayKey ? (saved["apps"] as? [String: Double] ?? [:]) : [:]
    }

    private func save() {
        UserDefaults.standard.set(["day": dayKey, "apps": today], forKey: DefaultsKey.notchScreenTime)
    }
}
