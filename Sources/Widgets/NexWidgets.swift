import AppIntents
import SwiftUI
import WidgetKit

/// Written by the app (Sources/Nex/Services/Widgets/WidgetBridge.swift), read here.
struct WidgetState: Codable {
    var cpu: Double?        // 0...1
    var memory: Double?     // 0...1
    var battery: Int?       // percent
    var charging = false
    var keepAwake = false
    var updated = Date()

    static let toggleNotification = Notification.Name("com.nex.app.widget.toggleKeepAwake")

    /// The sandboxed extension's NSHomeDirectory is a container, so ask passwd.
    static var url: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home + "/Library/Application Support/Nex/widget-state.json")
    }

    static func load() -> WidgetState {
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder.iso.decode(WidgetState.self, from: data) else { return WidgetState() }
        return state
    }
}

extension JSONDecoder { static var iso: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d } }

// MARK: Widgets

struct StateEntry: TimelineEntry { let date: Date; let state: WidgetState }

struct StateProvider: TimelineProvider {
    func placeholder(in context: Context) -> StateEntry { StateEntry(date: .now, state: WidgetState(cpu: 0.3, memory: 0.5, battery: 80)) }
    func getSnapshot(in context: Context, completion: @escaping (StateEntry) -> Void) {
        completion(StateEntry(date: .now, state: WidgetState.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StateEntry>) -> Void) {
        completion(Timeline(entries: [StateEntry(date: .now, state: WidgetState.load())],
                            policy: .after(.now.addingTimeInterval(60))))
    }
}

struct Gauge1: View {
    let title: String, value: Double?
    var body: some View {
        VStack(spacing: 2) {
            Gauge(value: value ?? 0) { Text(title) } currentValueLabel: {
                Text(value.map { "\(Int($0 * 100))%" } ?? "–")
            }.gaugeStyle(.accessoryCircular)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct SummaryView: View {
    let state: WidgetState
    var body: some View {
        HStack {
            Gauge1(title: "CPU", value: state.cpu)
            Gauge1(title: "Memory", value: state.memory)
            Gauge1(title: state.charging ? "Charging" : "Battery", value: state.battery.map { Double($0) / 100 })
        }
    }
}

struct SummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.nex.app.widget.summary", provider: StateProvider()) { entry in
            SummaryView(state: entry.state).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Nex System")
        .description("CPU, memory and battery.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct KeepAwakeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.nex.app.widget.keepawake", provider: StateProvider()) { entry in
            Button(intent: ToggleKeepAwakeIntent(value: !entry.state.keepAwake)) {
                VStack(spacing: 6) {
                    Image(systemName: entry.state.keepAwake ? "cup.and.saucer.fill" : "cup.and.saucer").font(.largeTitle)
                    Text(entry.state.keepAwake ? "Awake" : "Keep awake").font(.headline)
                }
            }
            .buttonStyle(.plain)
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Keep Awake")
        .description("Toggle Keep Awake.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Keep-awake toggle (widget button and Control Center control)

struct ToggleKeepAwakeIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Toggle Keep Awake"
    @Parameter(title: "Keep awake") var value: Bool
    init() {}
    init(value: Bool) { self.value = value }

    func perform() async throws -> some IntentResult {
        // The app owns the power assertion; ask it to flip (it ignores no-ops).
        DistributedNotificationCenter.default().postNotificationName(
            WidgetState.toggleNotification, object: nil,
            userInfo: ["on": value], deliverImmediately: true)
        return .result()
    }
}

struct KeepAwakeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.nex.app.control.keepawake", provider: Provider()) { on in
            ControlWidgetToggle("Keep Awake", isOn: on, action: ToggleKeepAwakeIntent()) { isOn in
                Label(isOn ? "On" : "Off", systemImage: "cup.and.saucer")
            }
        }
        .displayName("Keep Awake")
        .description("Stop the Mac from sleeping.")
    }
    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }
        func currentValue() async throws -> Bool { WidgetState.load().keepAwake }
    }
}

@main
struct NexWidgetsBundle: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        KeepAwakeWidget()
        KeepAwakeControl()
    }
}
