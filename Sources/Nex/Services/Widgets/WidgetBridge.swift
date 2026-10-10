import Combine
import Foundation

/// Feeds the Nex widgets: writes a small JSON file the sandboxed widget
/// extension reads (it has a read-only home-relative exception for this folder,
/// so no app group is needed) and flips Keep Awake when the widget asks.
/// Call `WidgetBridge.shared.start()` once at launch.
final class WidgetBridge {
    static let shared = WidgetBridge()
    private var bag = Set<AnyCancellable>()
    private var observer: NSObjectProtocol?
    private let toggleName = Notification.Name("com.nex.app.widget.toggleKeepAwake")

    private struct State: Codable {
        var cpu: Double?, memory: Double?, battery: Int?
        var charging: Bool, keepAwake: Bool, updated: Date
    }

    func start() {
        guard bag.isEmpty else { return }
        // ponytail: rewrites at most every 5 s; widgets refresh per minute anyway.
        SystemMonitor.shared.$snapshot.map { _ in () }
            .merge(with: KeepAwakeManager.shared.$isActive.map { _ in () })
            .throttle(for: 5, scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] in self?.write() }.store(in: &bag)
        observer = DistributedNotificationCenter.default().addObserver(
            forName: toggleName, object: nil, queue: .main) { note in
            let wantOn = (note.userInfo?["on"] as? Bool) ?? true
            if KeepAwakeManager.shared.isActive != wantOn { KeepAwakeManager.shared.toggle() }
        }
    }

    private func write() {
        let s = SystemMonitor.shared.snapshot
        let b = SystemInfo.batterySnapshot()
        var mem: Double?
        if let used = s.memoryUsed, let total = s.memoryTotal, total > 0 { mem = Double(used) / Double(total) }
        let state = State(cpu: s.cpuUsage, memory: mem, battery: b?.percent, charging: b?.isCharging ?? false,
                          keepAwake: KeepAwakeManager.shared.isActive, updated: Date())
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Nex")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(state) { try? data.write(to: dir.appendingPathComponent("widget-state.json"), options: .atomic) }
    }
}
