import AppKit
import EventKit
import SwiftUI
#if canImport(Translation)
import Translation
#endif

// MARK: - To-dos

struct NotchTodosModule: View {
    @ObservedObject private var reminders = NotchReminders.shared
    @State private var draft = ""

    var body: some View {
        NotchCard {
            if reminders.access != .fullAccess {
                NexEmptyState(symbol: "checklist", message: "Your Reminders, ticked off from the notch",
                              actionTitle: "Allow Reminders") { reminders.requestAccess() }
            } else {
                HStack(alignment: .top, spacing: 14) {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            if reminders.items.isEmpty {
                                Label("All done", systemImage: "checkmark.seal.fill")
                                    .font(.nex(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.accent)
                            }
                            ForEach(reminders.items, id: \.calendarItemIdentifier) { item in
                                HStack(spacing: 8) {
                                    Button { reminders.complete(item) } label: {
                                        Image(systemName: "circle").accessibilityLabel("Mark as done")
                                            .font(.nex(size: 14))
                                            .foregroundStyle(Color(nsColor: item.calendar.color))
                                    }
                                    .buttonStyle(.nexPress)
                                    Text(item.title ?? "")
                                        .font(.nex(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if let due = item.dueDateComponents?.date {
                                        Text(due, format: .relative(presentation: .named))
                                            .font(.nex(size: 10))
                                            .foregroundStyle(due < Date() ? .red : .white.opacity(0.45))
                                    }
                                }
                                .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(reminders.openCount)")
                            .font(.nex(size: 30, weight: .bold).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("open").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                        TextField("New to-do", text: $draft)
                            .textFieldStyle(.plain)
                            .font(.nex(size: 12))
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(8)).fill(.white.opacity(0.08)))
                            .onSubmit {
                                reminders.add(draft)
                                draft = ""
                            }
                    }
                    .frame(width: 150)
                }
            }
        }
        .onAppear { reminders.refresh() }
    }
}

// MARK: - Weather

struct NotchWeatherModule: View {
    @ObservedObject private var weather = NotchWeather.shared
    var compact = false

    var body: some View {
        NotchCard {
            if let reading = weather.reading {
                let look = NotchWeather.describe(reading.code, isDay: reading.isDay)
                // The details sit beside the reading when there is room for
                // them, and step aside when there is not.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        summary(symbol: look.symbol, temperature: "\(Int(reading.temperature.rounded()))°",
                                title: look.text, caption: reading.place)
                        details(reading)
                    }
                    summary(symbol: look.symbol, temperature: "\(Int(reading.temperature.rounded()))°",
                            title: look.text, caption: reading.place)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else if let status = weather.status {
                VStack(alignment: .leading, spacing: 6) {
                    summary(symbol: "cloud", temperature: "–°", title: "Unavailable", caption: status, dim: true)
                    Button(weather.needsPermission ? "Use my location" : "Try again") {
                        weather.refresh(asking: weather.needsPermission)
                    }
                        .buttonStyle(.nexPress)
                        .font(.nex(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                // Its own shape while the first reading is on the way.
                summary(symbol: "cloud.sun.fill", temperature: "00°", title: "Partly cloudy", caption: "Nearby")
                    .nexSkeleton(true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .onAppear { weather.refreshIfStale() }
    }

    private func summary(symbol: String, temperature: String, title: String, caption: String,
                         dim: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .symbolRenderingMode(dim ? .monochrome : .multicolor)
                    .font(.nex(size: compact ? 26 : 34))
                    .foregroundStyle(.white.opacity(dim ? 0.5 : 1))
                Text(temperature)
                    .font(.nex(size: compact ? 32 : 42, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(dim ? 0.5 : 1))
                    .contentTransition(.numericText())
            }
            Text(title).font(.nex(size: 13, weight: .semibold)).lineLimit(1)
            Text(caption).font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
        }
    }

    private func details(_ reading: NotchWeather.Reading) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            stat("thermometer.medium", "\(Int(reading.high.rounded()))° / \(Int(reading.low.rounded()))°")
            stat("wind", "\(Int(reading.wind.rounded())) km/h")
            stat("humidity", "\(Int(reading.humidity.rounded()))%")
        }
        .padding(.top, 4)
        .fixedSize()
    }

    private func stat(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.nex(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 14)
            Text(value)
                .font(.nex(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
        }
    }
}

// MARK: - Notes

/// The Scratchpad's open pad, not a second notepad: what you type here is
/// there too.
struct NotchNotesModule: View {
    @ObservedObject private var pad = ScratchpadService.shared
    @AppStorage(DefaultsKey.notchNote) private var oldNote = ""

    var body: some View {
        NotchCard {
            ZStack(alignment: .topLeading) {
                if pad.text.isEmpty {
                    Text("Jot something down…")
                        .font(.nex(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.top, 1)
                        .padding(.leading, 5)
                }
                TextEditor(text: $pad.text)
                    .font(.nex(size: 13))
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(.white)
            }
        }
        .onAppear {
            pad.loadIfNeeded()
            // Notes from before the notch shared the Scratchpad move over once.
            guard pad.hasLoaded, !oldNote.isEmpty else { return }
            pad.text = pad.text.isEmpty ? oldNote : pad.text + "\n\n" + oldNote
            oldNote = ""
        }
    }
}

// MARK: - Apps

struct NotchAppsModule: View {
    @EnvironmentObject private var notch: NotchService
    @State private var apps: [(name: String, icon: NSImage, url: URL)] = []

    var body: some View {
        NotchCard {
            if apps.isEmpty {
                NexEmptyState(symbol: "square.grid.2x2", message: "The apps you use most show up here")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 6) {
                    ForEach(apps, id: \.url) { app in
                        Button {
                            notch.collapse()
                            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
                        } label: {
                            VStack(spacing: 5) {
                                Image(nsImage: app.icon).resizable().frame(width: 52, height: 52)
                                Text(app.name).font(.nex(size: 10, weight: .medium)).lineLimit(1)
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.nexPress)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            // Icons and app lookups stay off the main thread.
            let found = await Task.detached(priority: .userInitiated) { NotchApps.favorites(limit: 8) }.value
            withAnimation(AppAppearanceController.shared.motion.spring) { apps = found }
        }
    }
}

// MARK: - Developer

struct NotchDeveloperModule: View {
    @ObservedObject private var dev = NotchDeveloper.shared
    @AppStorage(DefaultsKey.notchDevXcode) private var showXcode = true
    @AppStorage(DefaultsKey.notchDevCodex) private var showCodex = true
    @AppStorage(DefaultsKey.notchDevDocker) private var showDocker = true
    @AppStorage(DefaultsKey.notchDevGitHub) private var showGitHub = true

    var body: some View {
        HStack(spacing: 10) {
            if showXcode {
                NotchCard(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Xcode", systemImage: "hammer.fill").font(.nex(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        if let build = dev.xcode {
                            Image(systemName: build.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .font(.nex(size: 22))
                                .foregroundStyle(build.succeeded ? .green : .red)
                            Text(build.project).font(.nex(size: 12, weight: .semibold)).lineLimit(1)
                            Text("\(build.errors) errors · \(build.warnings) warnings")
                                .font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
                            Text(build.finishedAt, format: .relative(presentation: .named))
                                .font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
                        } else {
                            Text("No builds yet").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
            if showCodex {
                NotchCard(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Codex", systemImage: "terminal.fill").font(.nex(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        if let codex = dev.codex {
                            bar("5 h", codex.sessionPercent / 100)
                            bar("Week", codex.weeklyPercent / 100)
                            if let resets = codex.sessionResets {
                                Text("Resets \(resets, format: .relative(presentation: .named))")
                                    .font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
                            }
                        } else {
                            Text("Run Codex once to see limits").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
            if showDocker || showGitHub {
                NotchCard(alignment: .topLeading) {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            if showDocker {
                                Label("Docker", systemImage: "shippingbox.fill").font(.nex(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                                if let containers = dev.containers, containers.first?.status == "stopped" {
                                    Text("Docker is not running").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                                } else if let containers = dev.containers {
                                    if containers.isEmpty {
                                        Text("No containers running").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                                    }
                                    ForEach(containers.prefix(4)) { container in
                                        HStack {
                                            Circle().fill(.green).frame(width: 6, height: 6)
                                            Text(container.name).font(.nex(size: 11, weight: .medium)).lineLimit(1)
                                        }
                                    }
                                } else if !dev.loaded {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Docker not found").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                                }
                            }
                            if showGitHub {
                                Label("Pull requests", systemImage: "arrow.triangle.pull").font(.nex(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .padding(.top, showDocker ? 4 : 0)
                                if let pulls = dev.pullRequests {
                                    if pulls.isEmpty {
                                        Text("None open").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                                    }
                                    ForEach(pulls) { pull in
                                        Button {
                                            if let url = URL(string: pull.url) { NSWorkspace.shared.open(url) }
                                        } label: {
                                            VStack(alignment: .leading, spacing: 0) {
                                                Text(pull.title).font(.nex(size: 11, weight: .medium)).lineLimit(1)
                                                Text(pull.repository).font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
                                            }
                                        }
                                        .buttonStyle(.nexPress)
                                    }
                                } else if !dev.loaded {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Install the gh CLI to see them").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear { dev.refresh() }
    }

    private func bar(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text("\(Int((value * 100).rounded()))%").font(.nex(size: 10, weight: .semibold).monospacedDigit())
            }
            ProgressView(value: min(1, max(0, value))).tint(value > 0.85 ? .red : Theme.accent)
        }
    }
}

// MARK: - Translate

struct NotchTranslateModule: View {
    @AppStorage(DefaultsKey.notchTranslateTarget) private var target = "en"
    @State private var source = ""
    @State private var result = ""
    @State private var request = 0

    private static let languages: [(String, String)] = [
        ("en", "English"), ("ar", "Arabic"), ("de", "German"), ("es", "Spanish"), ("fr", "French"),
        ("it", "Italian"), ("ja", "Japanese"), ("ko", "Korean"), ("pt", "Portuguese"), ("ru", "Russian"),
        ("tr", "Turkish"), ("zh", "Chinese"),
    ]

    var body: some View {
        HStack(spacing: 10) {
            NotchCard {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Type or paste to translate", text: $source, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.nex(size: 13))
                        .lineLimit(4)
                        .onSubmit { request += 1 }
                    Spacer(minLength: 0)
                    HStack {
                        Button("Paste") {
                            source = NSPasteboard.general.string(forType: .string) ?? source
                            request += 1
                        }
                        .buttonStyle(.nexPress).font(.nex(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                        Spacer()
                        Picker("", selection: $target) {
                            ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        .onChange(of: target) { _, _ in request += 1 }
                    }
                }
            }
            NotchCard {
                VStack(alignment: .leading, spacing: 6) {
                    ScrollView { Text(result.isEmpty ? "Translation appears here" : result)
                        .font(.nex(size: 13))
                        .foregroundStyle(result.isEmpty ? .white.opacity(0.35) : .white)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !result.isEmpty {
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(result, forType: .string)
                        }
                        .buttonStyle(.nexPress).font(.nex(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                    }
                }
            }
            .modifier(NotchTranslationRunner(source: source, target: target, request: request, result: $result))
        }
    }
}

/// Runs Apple's on-device translation (macOS 15+); older systems say so.
private struct NotchTranslationRunner: ViewModifier {
    let source: String
    let target: String
    let request: Int
    @Binding var result: String

    func body(content: Content) -> some View {
#if canImport(Translation)
        if #available(macOS 15.0, *) {
            content.modifier(Runner(source: source, target: target, request: request, result: $result))
        } else {
            content.onChange(of: request) { _, _ in result = "Translation needs macOS 15" }
        }
#else
        content.onChange(of: request) { _, _ in result = "Translation needs macOS 15" }
#endif
    }

#if canImport(Translation)
    @available(macOS 15.0, *)
    private struct Runner: ViewModifier {
        let source: String
        let target: String
        let request: Int
        @Binding var result: String
        @State private var configuration: TranslationSession.Configuration?

        func body(content: Content) -> some View {
            content
                .onChange(of: request) { _, _ in
                    guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    let next = TranslationSession.Configuration(source: nil, target: Locale.Language(identifier: target))
                    if configuration == next { configuration?.invalidate() } else { configuration = next }
                }
                .translationTask(configuration) { session in
                    do {
                        let response = try await session.translate(source)
                        await MainActor.run {
                            withAnimation(AppAppearanceController.shared.motion.spring) { result = response.targetText }
                        }
                    } catch {
                        await MainActor.run { result = "Could not translate: \(error.localizedDescription)" }
                    }
                }
        }
    }
#endif
}

// MARK: - Drop actions

/// Tiles that appear while something is dragged over the notch: drop on
/// one to shelve, AirDrop, zip, convert or trash it.
struct NotchDropActionsBar: View {
    @EnvironmentObject private var notch: NotchService
    @State private var hovered: NotchDropAction?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(NotchDropAction.allCases) { action in
                VStack(spacing: 6) {
                    Image(systemName: action.symbol)
                        .font(.nex(size: 20, weight: .semibold))
                        .symbolEffect(.bounce, value: hovered == action)
                    Text(action.title).font(.nex(size: 11, weight: .semibold))
                }
                .foregroundStyle(hovered == action ? .white : .white.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: NexRadius.scaled(16), style: .continuous)
                        .fill(hovered == action ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.07)))
                )
                .scaleEffect(hovered == action ? 1.04 : 1)
                .animation(AppAppearanceController.shared.motion.spring, value: hovered)
                .onDrop(of: [.fileURL], isTargeted: Binding(
                    get: { hovered == action },
                    set: { hovered = $0 ? action : (hovered == action ? nil : hovered) })) { providers in
                    NotchDropAction.fileURLs(from: providers) { urls in
                        action.perform(on: urls)
                        notch.dropEnded()
                        notch.collapse()
                    }
                    return true
                }
            }
        }
    }
}

// MARK: - Day

/// A ring for how much of the day is gone, with the day's quote.
struct NotchDayCard: View {
    var body: some View {
        NotchCard {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let fraction = NotchDayProgress.fraction(at: context.date)
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.1), lineWidth: 6)
                        Circle().trim(from: 0, to: fraction)
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(fraction * 100))%").font(.nex(size: 11, weight: .bold).monospacedDigit())
                    }
                    .frame(width: 52, height: 52)
                    Text(NotchQuotes.today)
                        .font(.nex(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}


// MARK: - Track progress and lyrics

/// A thin bar with elapsed and remaining time, and the lyric being sung.
/// Lyrics are fetched only while this shows: a song merely playing in the
/// background never leaves the Mac as a lyrics request.
struct NotchTrackProgress: View {
    let snapshot: RadialNowPlayingSnapshot
    let playing: Bool
    @ObservedObject private var lyrics = NotchLyrics.shared
    /// Where the bar is being dragged to, 0...1, while it is.
    @State private var scrub: Double?
    @State private var hovering = false

    var body: some View {
        content
            .task(id: "\(snapshot.title ?? "")\u{1}\(snapshot.artist ?? "")") {
                lyrics.load(title: snapshot.title, artist: snapshot.artist, duration: snapshot.duration)
            }
    }

    private var content: some View {
        TimelineView(.periodic(from: .now, by: playing ? 0.5 : 60)) { context in
            let position = snapshot.position(at: context.date, playing: playing)
            VStack(alignment: .leading, spacing: 4) {
                if let position, let line = NotchLyrics.current(lyrics.lines, at: position), !line.text.isEmpty {
                    Text(line.text)
                        .font(.nex(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .id(line.time)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                removal: .opacity))
                }
                if let position, let duration = snapshot.duration, duration > 0 {
                    let shown = scrub.map { $0 * duration } ?? position
                    HStack(spacing: 6) {
                        Text(Self.clock(shown)).font(.nex(size: 10).monospacedDigit())
                        // Drag or click anywhere on the bar to jump there.
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.15))
                                Capsule().fill(.white)
                                    .frame(width: geometry.size.width * min(1, shown / duration))
                            }
                            .frame(height: hovering || scrub != nil ? 6 : 3)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    scrub = min(1, max(0, value.location.x / max(1, geometry.size.width)))
                                }
                                .onEnded { _ in
                                    if let scrub { NotchService.shared.seek(to: scrub * duration) }
                                    NexHaptic.align()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { scrub = nil }
                                })
                            .onHover { hovering = $0 }
                        }
                        .frame(height: 14)
                        .animation(.easeOut(duration: 0.12), value: hovering)
                        Text("-" + Self.clock(max(0, duration - shown))).font(.nex(size: 10).monospacedDigit())
                    }
                    .foregroundStyle(.white.opacity(0.6))
                }
            }
            .animation(AppAppearanceController.shared.motion.spring, value: position.map { Int($0) })
        }
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, (0...604_800).contains(seconds) else { return "--:--" }
        let total = Int(seconds.rounded(.down))
        return "\(total / 60):" + String(format: "%02d", locale: Locale(identifier: "en_US_POSIX"), total % 60)
    }
}


// MARK: - Screen Time

struct NotchScreenTimeModule: View {
    @ObservedObject private var screenTime = NotchScreenTime.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let totals = screenTime.totals(at: context.date)
            let sum = max(1, totals.reduce(0) { $0 + $1.seconds })
            let top = Array(totals.prefix(5))
            HStack(spacing: 10) {
                NotchCard {
                    HStack(spacing: 16) {
                        ZStack {
                            ForEach(Array(top.enumerated()), id: \.offset) { index, item in
                                let start = top.prefix(index).reduce(0) { $0 + $1.seconds } / sum
                                Circle().trim(from: start, to: start + item.seconds / sum)
                                    .stroke(Self.color(index), style: StrokeStyle(lineWidth: 12, lineCap: .butt))
                                    .rotationEffect(.degrees(-90))
                            }
                            VStack(spacing: 0) {
                                Text(Self.duration(sum)).font(.nex(size: 15, weight: .bold).monospacedDigit())
                                Text("today").font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .frame(width: 104, height: 104)
                        VStack(alignment: .leading, spacing: 7) {
                            if top.isEmpty {
                                Text("Counting starts now").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.6))
                            }
                            ForEach(Array(top.enumerated()), id: \.offset) { index, item in
                                HStack(spacing: 8) {
                                    Circle().fill(Self.color(index)).frame(width: 7, height: 7)
                                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.id) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 16, height: 16)
                                    }
                                    Text(InstalledApps.name(for: item.id).replacingOccurrences(of: ".app", with: ""))
                                        .font(.nex(size: 12, weight: .medium)).lineLimit(1)
                                    Spacer()
                                    Text(Self.duration(item.seconds)).font(.nex(size: 11).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private static func color(_ index: Int) -> Color {
        [Theme.accent, .cyan, .orange, .pink, .green][index % 5]
    }

    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1e9 else { return "0m" }
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

// MARK: - Bluetooth

struct NotchBluetoothModule: View {
    @ObservedObject private var bluetooth = NotchBluetooth.shared
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        NotchCard {
            if bluetooth.devices.isEmpty {
                Text("No paired devices").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(bluetooth.devices) { device in
                            Button { bluetooth.toggle(device) } label: { tile(device) }
                                .buttonStyle(.nexPress)
                                .help(device.connected ? "Disconnect" : "Connect")
                        }
                    }
                }
            }
        }
        .onAppear { bluetooth.refresh() }
    }

    private func tile(_ device: NotchBluetooth.Device) -> some View {
        let battery = monitor.snapshot.peripheralBatteries.first { $0.name == device.name }?.percent
        return VStack(spacing: 6) {
            ZStack {
                Circle().fill(device.connected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.1)))
                if bluetooth.busy.contains(device.id) {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: device.symbol).font(.nex(size: 18, weight: .semibold))
                }
            }
            .frame(width: 48, height: 48)
            Text(device.name).font(.nex(size: 10, weight: .medium)).lineLimit(1)
            Text(battery.map { "\($0)%" } ?? (device.connected ? "Connected" : "Off"))
                .font(.nex(size: 10)).foregroundStyle(.white.opacity(0.6))
        }
        .frame(width: 84)
        .animation(AppAppearanceController.shared.motion.spring, value: device.connected)
    }
}

/// Every screen's brightness, in the notch: what the Displays menu bar icon
/// opens, without the icon.
struct NotchDisplaysModule: View {
    @ObservedObject private var brightness = BrightnessService.shared

    var body: some View {
        let displays = brightness.displays.filter { $0.isActive && $0.method != nil }
        NotchCard {
            if displays.isEmpty {
                Text("No display with a brightness to set").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 14) {
                    ForEach(displays) { display in row(display) }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .onAppear { brightness.refresh() }
    }

    private func row(_ display: BrightnessDisplay) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(display.name).font(.nex(size: 12, weight: .semibold))
                Spacer()
                Text("\(Int((display.brightness * 100).rounded()))%")
                    .font(.nex(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
            }
            HStack(spacing: 10) {
                Image(systemName: "sun.min.fill").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.6))
                Slider(value: Binding(get: { display.brightness },
                                      set: { brightness.setBrightness($0, for: display.id) }), in: 0...1)
                    .tint(.white)
                    .accessibilityLabel("\(display.name) brightness")
                Image(systemName: "sun.max.fill").font(.nex(size: 13)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

/// Places the window in front, in the notch: the halves, thirds, quarters
/// and the rest of the Window layout menu, one click each.
struct NotchWindowsModule: View {
    private static let actions: [WindowLayoutAction] = [
        .leftHalf, .rightHalf, .topHalf, .bottomHalf, .maximize, .center,
        .leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds, .restore,
        .topLeft, .topRight, .bottomLeft, .bottomRight, .previousDisplay, .nextDisplay,
    ]

    var body: some View {
        let text = FeatureStrings.windowLayout(L10n.shared.language)
        NotchCard {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(Self.actions, id: \.self) { action in
                    Button {
                        // The notch closes first, so the window in front is
                        // the one that moves and the person sees it land.
                        NotchService.shared.collapse()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            _ = WindowLayoutService.shared.apply(action)
                        }
                    } label: {
                        Image(systemName: action.symbolName)
                            .font(.nex(size: 15, weight: .medium))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                                .fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.nexPress)
                    .help(action.title(text))
                    .accessibilityLabel(action.title(text))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

// MARK: - Ask Claude

/// A question field under a running conversation. The answer streams in
/// as it is written; the page follows its last line.
struct NotchAskModule: View {
    @ObservedObject private var ask = NotchAsk.shared
    @State private var draft = ""
    @State private var key = ""
    @FocusState private var focused: Bool

    var body: some View {
        NotchCard(alignment: .top) {
            if ask.hasKey { conversation } else { keyPrompt }
        }
        .onAppear { focused = true }
        .onChange(of: ask.focusRequest) { _, _ in focused = true }
    }

    private var conversation: some View {
        VStack(spacing: 8) {
            if ask.turns.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.nex(size: 22)).foregroundStyle(Theme.accent)
                    Text("Ask Claude anything").font(.nex(size: 13, weight: .semibold))
                    Text("Answers stream in here. Esc closes the notch.")
                        .font(.nex(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(ask.turns) { turn in row(turn) }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    // Following the stream without animating each step keeps
                    // the text still under the eye while it grows.
                    .onChange(of: ask.turns.last?.text) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                    .onAppear { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            field
        }
    }

    @ViewBuilder
    private func row(_ turn: NotchAsk.Turn) -> some View {
        switch turn.role {
        case .user:
            Text(turn.text)
                .font(.nex(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .assistant:
            VStack(alignment: .leading, spacing: 4) {
                if turn.text.isEmpty, turn.note == nil {
                    ProgressView().controlSize(.small)
                } else {
                    Text(Self.markdown(turn.text))
                        .font(.nex(size: 13))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = turn.note {
                    Text(note).font(.nex(size: 11)).foregroundStyle(.orange.opacity(0.85))
                }
                if !turn.text.isEmpty, !(ask.isStreaming && turn.id == ask.turns.last?.id) {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(turn.text, forType: .string)
                    }
                    .buttonStyle(.nexPress).font(.nex(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            TextField("Ask Claude…", text: $draft)
                .textFieldStyle(.plain)
                .font(.nex(size: 13))
                .focused($focused)
                .onSubmit(send)
            if ask.isStreaming {
                Button { ask.stop() } label: { Image(systemName: "stop.circle.fill") }
                    .buttonStyle(.nexPress).help("Stop")
            } else {
                if !ask.turns.isEmpty {
                    Button { ask.clear() } label: { Image(systemName: "trash") }
                        .buttonStyle(.nexPress).foregroundStyle(.white.opacity(0.5)).help("New conversation")
                }
                Button(action: send) { Image(systemName: "arrow.up.circle.fill") }
                    .buttonStyle(.nexPress)
                    .foregroundStyle(draft.trimmingCharacters(in: .whitespaces).isEmpty ? .white.opacity(0.3) : Theme.accent)
            }
        }
        .font(.nex(size: 18))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.white.opacity(0.08), in: Capsule())
    }

    private var keyPrompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Ask Claude", systemImage: "sparkles").font(.nex(size: 13, weight: .semibold))
            Text("Paste a Claude API key to ask from here. It stays in this Mac's keychain and is sent only to Anthropic.")
                .font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                SecureField("sk-ant-…", text: $key)
                    .textFieldStyle(.plain)
                    .font(.nex(size: 12))
                    .focused($focused)
                    .onSubmit(saveKey)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.white.opacity(0.08), in: Capsule())
                Button("Save", action: saveKey)
                    .buttonStyle(.nexPress).font(.nex(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Link("Get a key at console.anthropic.com", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                .font(.nex(size: 11)).foregroundStyle(Theme.accent)
        }
    }

    private func send() {
        let question = draft
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !ask.isStreaming else { return }
        draft = ""
        ask.ask(question)
    }

    private func saveKey() {
        ask.saveKey(key)
        key = ""
        focused = true
    }

    /// Inline Markdown (bold, code, links) with the line breaks kept; text
    /// that does not parse yet, mid-stream, shows as written.
    private static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

// MARK: - Glance cards

/// Glasses of water today against the goal, one tap to add a glass.
struct NotchWaterCard: View {
    @AppStorage(DefaultsKey.notchWaterLog) private var log = ""
    @AppStorage(DefaultsKey.notchWaterGoal) private var goal = 8

    var body: some View {
        NotchCard {
            TimelineView(.periodic(from: .now, by: 300)) { context in
                let count = NotchWaterLog.count(stored: log, today: NotchWaterLog.dayKey(context.date, calendar: .current))
                let target = max(1, goal)
                let fraction = min(1, Double(count) / Double(target))
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.1), lineWidth: 5)
                        Circle().trim(from: 0, to: fraction)
                            .stroke(Color.cyan, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(AppAppearanceController.shared.motion.spring, value: fraction)
                        Image(systemName: "drop.fill").font(.nex(size: 15)).foregroundStyle(.cyan)
                    }
                    .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(count)/\(target)")
                            .font(.nex(size: 18, weight: .bold).monospacedDigit())
                            .contentTransition(.numericText())
                        Button { NotchService.shared.drankWater() } label: {
                            Label("Glass", systemImage: "plus")
                        }
                        .buttonStyle(.nexPress).font(.nex(size: 11, weight: .semibold)).foregroundStyle(.cyan)
                    }
                }
            }
        }
    }
}

/// Tonight's moon, worked out on this Mac.
struct NotchMoonCard: View {
    var body: some View {
        NotchCard {
            TimelineView(.periodic(from: .now, by: 3600)) { context in
                let name = MoonPhase.name(at: context.date)
                let lit = Int((MoonPhase.illumination(at: context.date) * 100).rounded())
                let full = MoonPhase.daysUntilFull(at: context.date)
                HStack(spacing: 12) {
                    Image(systemName: name.symbol)
                        .font(.nex(size: 32))
                        .foregroundStyle(.white.opacity(0.9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name.rawValue).font(.nex(size: 12, weight: .semibold)).lineLimit(2)
                        Text("\(lit)% lit").font(.nex(size: 11).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                        Text(full == 0 ? "Full tonight" : "Full in \(full) day\(full == 1 ? "" : "s")")
                            .font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
        }
    }
}

/// Days left to the day set in Settings, or to New Year while none is.
struct NotchCountdownCard: View {
    @AppStorage(DefaultsKey.notchCountdownTitle) private var title = ""
    @AppStorage(DefaultsKey.notchCountdownDate) private var timestamp = 0.0

    var body: some View {
        NotchCard {
            TimelineView(.periodic(from: .now, by: 600)) { context in
                let calendar = Calendar.current
                let target = NotchCountdown.target(title: title, timestamp: timestamp, now: context.date, calendar: calendar)
                let days = NotchCountdown.days(from: context.date, to: target.date, calendar: calendar)
                VStack(alignment: .leading, spacing: 2) {
                    Text(days == 0 ? "Today" : "\(abs(days))")
                        .font(.nex(size: 26, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(days == 0 ? target.title
                         : days > 0 ? "day\(days == 1 ? "" : "s") to \(target.title)"
                         : "day\(days == -1 ? "" : "s") since \(target.title)")
                        .font(.nex(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(2)
                }
            }
        }
    }
}
