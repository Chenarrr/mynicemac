import SwiftUI

/// The panel's world clock: every city's time, how far it is from here and
/// whether its day has turned, with a slider to plan a time across them all.
///
/// ponytail: English only, like the rest of what this fork adds.
struct WorldClockSection: View {
    var collapsible = true
    @AppStorage(DefaultsKey.worldClockCities) private var citiesRaw = ""
    @State private var quarters = 0

    var body: some View {
        PanelSection(.worldClock, title: "World Clock", collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                let cities = WorldClock.load()
                if cities.isEmpty {
                    Button("Add cities in Settings…") {
                        SettingsRouter.shared.page = .worldClock
                        appDelegate()?.openSettingsWindow()
                    }
                    .buttonStyle(.link)
                    .font(.nex(size: 12))
                } else {
                    TimelineView(.everyMinute) { context in
                        let moment = WorldClock.planned(context.date, quarters: quarters)
                        VStack(spacing: 6) {
                            ForEach(cities) { WorldClockRow(city: $0, moment: moment) }
                        }
                    }
                    planner
                }
            }
            .panelCard()
            .id(citiesRaw)
        }
    }

    /// Slide to see every city at a time from now, a quarter hour at a step.
    private var planner: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.2.circlepath")
                .font(.nex(size: 11))
                .foregroundStyle(.secondary)
            Slider(value: Binding(get: { Double(quarters) }, set: { quarters = Int($0.rounded()) }), in: -48...48)
                .controlSize(.small)
            Text(quarters == 0 ? "Now" : plannedLabel)
                .font(.nex(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .trailing)
                .onTapGesture { quarters = 0 }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Plan a time")
    }

    private var plannedLabel: String {
        let minutes = abs(quarters) * 15
        let text = minutes % 60 == 0 ? "\(minutes / 60) h" : String(format: "%d:%02d", minutes / 60, minutes % 60)
        return quarters > 0 ? "in \(text)" : "\(text) ago"
    }
}

private struct WorldClockRow: View {
    let city: WorldCity
    let moment: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(city.name)
                    .font(.nex(size: 12, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(WorldClock.offset(of: city.timeZone, at: moment))
                    if let day = WorldClock.dayWord(WorldClock.dayShift(of: city.timeZone, at: moment)) {
                        Text("· \(day)")
                    }
                }
                .font(.nex(size: 10))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(WorldClock.time(moment, in: city.timeZone))
                .font(.nex(size: 17, weight: .semibold).monospacedDigit())
                .contentTransition(.numericText())
        }
    }
}

/// The notch Home card: up to three cities and their times.
struct NotchWorldClockCard: View {
    var body: some View {
        let cities = WorldClock.load().prefix(3)
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 6) {
                if cities.isEmpty {
                    Text("Add cities in Settings")
                        .font(.nex(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                }
                ForEach(Array(cities)) { city in
                    HStack(spacing: 8) {
                        Text(city.short)
                            .font(.nex(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(width: 30, alignment: .leading)
                        Text(WorldClock.time(context.date, in: city.timeZone))
                            .font(.nex(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                        if let day = WorldClock.dayWord(WorldClock.dayShift(of: city.timeZone, at: context.date)) {
                            Text(day.prefix(3))
                                .font(.nex(size: 10))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// Settings › World Clock.
struct WorldClockSettings: View {
    @AppStorage(DefaultsKey.worldClockCities) private var citiesRaw = ""
    @AppStorage(DefaultsKey.worldClockMenuBar) private var menuBar = false
    @AppStorage(DefaultsKey.worldClockMenuBarCount) private var menuBarCount = 2
    @State private var query = ""

    var body: some View {
        NexSettingsPage(title: "World Clock", subtitle: "The cities you keep in mind, in the menu bar, the panel and the notch") {
            NexSettingsGroup("Cities") {
                let cities = WorldClock.load()
                ForEach(cities) { city in
                    NexSettingsRow(city.name, icon: "globe", subtitle: WorldClock.offset(of: city.timeZone, at: Date())) {
                        HStack(spacing: 6) {
                            Button { move(city, by: -1) } label: { Image(systemName: "chevron.up") }
                                .disabled(cities.first == city)
                                .accessibilityLabel("Move \(city.name) up")
                            Button { remove(city) } label: { Image(systemName: "minus.circle") }
                                .accessibilityLabel("Remove \(city.name)")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                NexSettingsRow("Add a city", icon: "plus.circle") {
                    TextField("Search", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 210)
                }
                ForEach(WorldClock.search(query).filter { found in !cities.contains { $0.zone == found.zone } }) { found in
                    NexSettingsRow(found.name, icon: "mappin", subtitle: found.zone) {
                        Button("Add") { add(found) }
                    }
                }
            }
            NexSettingsGroup("Menu bar") {
                NexToggleRow(title: "Show in the menu bar", icon: "menubar.rectangle",
                             subtitle: "The first cities and their times, a click away from the rest", isOn: $menuBar)
                NexSettingsRow("Cities shown", icon: "number") {
                    NexSegmented(options: [(1, "1"), (2, "2"), (3, "3")], selection: $menuBarCount)
                }
            }
        }
        .onChange(of: menuBar) { _, _ in WorldClockStatusItem.shared.sync() }
        .onChange(of: menuBarCount) { _, _ in WorldClockStatusItem.shared.sync() }
        .onChange(of: citiesRaw) { _, _ in WorldClockStatusItem.shared.sync() }
    }

    private func add(_ city: WorldCity) {
        WorldClock.save(WorldClock.load() + [city])
        query = ""
    }

    private func remove(_ city: WorldCity) {
        WorldClock.save(WorldClock.load().filter { $0 != city })
    }

    private func move(_ city: WorldCity, by step: Int) {
        var cities = WorldClock.load()
        guard let index = cities.firstIndex(of: city), cities.indices.contains(index + step) else { return }
        cities.swapAt(index, index + step)
        WorldClock.save(cities)
    }
}
