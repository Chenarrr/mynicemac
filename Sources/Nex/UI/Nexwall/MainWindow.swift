import SwiftUI

/// Native split view: source list on the left, one pane on the right, toolbar on top.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @State private var pane: Pane = .wallpapers
    @State private var isDropTargeted = false
    @State private var filter = LibraryFilter()
    @State private var showingOnboarding = false

    enum Pane: String, CaseIterable, Identifiable, Hashable {
        case wallpapers, lockScreen, settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .wallpapers: "Wallpapers"
            case .lockScreen: "Lock Screen"
            case .settings: "Settings"
            }
        }

        var symbol: String {
            switch self {
            case .wallpapers: "photo.on.rectangle.angled"
            case .lockScreen: "lock.display"
            case .settings: "gearshape"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { item in
                NavigationLink(value: item) {
                    Label(item.title, systemImage: item.symbol)
                }
            }
            .navigationSplitViewColumnWidth(NexwallStyle.sidebarWidth)
        } detail: {
            detail
                .navigationTitle(pane.title)
                .toolbar { toolbar }
        }
        .tint(NexwallStyle.accent)
        .frame(minWidth: NexwallStyle.windowWidth, minHeight: NexwallStyle.windowHeight)
        // Drop anywhere in the window, on any pane — not just onto a target zone.
        .dropDestination(for: URL.self) { urls, _ in
            let media = urls.filter { MediaKind.of($0) != nil }
            guard !media.isEmpty else { return false }
            pane = .wallpapers
            Task { await model.importMedia(at: media) }
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay { dropOverlay }
        .overlay(alignment: .bottom) { renderBar }
        .sheet(isPresented: $showingOnboarding) {
            OnboardingSheet(isPresented: $showingOnboarding)
        }
        .task {
            showingOnboarding = model.needsOnboarding
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { model.lastError != nil },
                                    set: { if !$0 { model.lastError = nil } })) {
            Button("OK") { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch pane {
        case .wallpapers: WallpapersPane(filter: $filter)
            .searchable(text: $filter.query, prompt: "Search wallpapers")
        case .lockScreen: LockScreenPane()
        case .settings: GeneralPane()
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            BrandMark(width: 15, tint: .primary)
                .padding(.horizontal, 4)
                .help("Nexwall")
        }
        if pane == .wallpapers, !model.library.allTags.isEmpty {
            ToolbarItem {
                Menu {
                    Button("All Tags") { filter.tag = nil }
                    Divider()
                    ForEach(model.library.allTags, id: \.self) { tag in
                        Button(tag) { filter.tag = tag }
                    }
                } label: {
                    Label(filter.tag ?? "Tags", systemImage: "tag")
                }
                .help("Filter by tag")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Toggle(isOn: Binding(get: { model.isEnabled },
                                 set: { model.setEnabled($0) })) {
                Label("Play", systemImage: model.isEnabled ? "pause.fill" : "play.fill")
            }
            .toggleStyle(.button)
            .help(model.isEnabled ? "Pause wallpapers" : "Play wallpapers")
            .accessibilityLabel(model.isEnabled ? "Pause wallpapers" : "Play wallpapers")
        }
    }

    /// Confirms a drop will land, without covering what is underneath.
    @ViewBuilder
    private var dropOverlay: some View {
        if isDropTargeted {
            ZStack {
                NexwallStyle.accent.opacity(0.06)
                RoundedRectangle(cornerRadius: NexRadius.scaled(12))
                    .strokeBorder(NexwallStyle.accent, lineWidth: 3)
                    .padding(6)
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(NexwallStyle.accent)
                    Text("Drop to add")
                        .font(.nexSans(15, weight: .medium))
                }
                .padding(NexwallStyle.space3)
                .background(.regularMaterial, in: .rect(cornerRadius: NexRadius.scaled(14)))
            }
            .allowsHitTesting(false)
            .accessibilityLabel("Drop to add wallpapers")
            .transition(.opacity)
        }
    }

    /// Progress lives in one place, out of the way, and only while something is encoding.
    @ViewBuilder
    private var renderBar: some View {
        if model.isRendering {
            HStack(spacing: NexwallStyle.space2) {
                ProgressView(value: model.renderProgress)
                    .frame(width: 160)
                Text(model.renderLabel.isEmpty ? "Working…" : model.renderLabel)
                    .font(.nexSans(12))
                Text("\(Int(model.renderProgress * 100))%")
                    .font(.nexMono(11))
                    .foregroundStyle(NexwallStyle.muted)
                Button {
                    model.renders.cancelAll()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NexwallStyle.muted)
                }
                .buttonStyle(.nexPress)
                .help("Stop fitting")
                .accessibilityLabel("Stop fitting")
            }
            .padding(.horizontal, NexwallStyle.space2)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: .capsule)
            .overlay { Capsule().strokeBorder(NexwallStyle.line.opacity(0.7), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            .padding(.bottom, NexwallStyle.space3)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
