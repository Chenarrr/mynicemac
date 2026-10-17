import SwiftUI

/// The main screen. Displays on top, media below. Click a tile to use it everywhere.
struct WallpapersPane: View {
    @Environment(AppModel.self) private var model
    @Binding var filter: LibraryFilter

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 16)]

    private var visible: [LibraryEntry] { model.library.entries(matching: filter) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NexwallStyle.space3) {
                displays

                if model.library.entries.isEmpty {
                    DropWell()
                } else if visible.isEmpty {
                    ContentUnavailableView("Nothing matches", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, NexwallStyle.space4)
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(visible) { entry in
                            MediaTile(entry: entry)
                        }
                        AddTile()
                    }
                }
            }
            .padding(NexwallStyle.space3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(NexwallStyle.bg)
        .onAppear { model.refreshTargets() }
    }

    private var displays: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: NexwallStyle.space3) {
                ForEach(model.targets) { target in
                    DisplayTile(target: target)
                }
            }
            .padding(.bottom, 2)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

// MARK: - Display tile

private struct DisplayTile: View {
    @Environment(AppModel.self) private var model
    let target: DisplayTarget

    private var entry: LibraryEntry? { model.assignedEntry(for: target) }
    private var status: String { model.statuses[target.id] ?? "" }
    private var isFitting: Bool {
        model.isRendering && model.renderLabel.contains(target.resolutionLabel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            DisplayFrame(entry: entry, aspect: target.aspect, width: 200)

            HStack(spacing: 5) {
                Image(systemName: statusSymbol)
                    .font(.system(size: 8))
                    .foregroundStyle(status == "Playing" ? NexwallStyle.success : NexwallStyle.muted)
                Text(target.name)
                    .font(.nexSans(12, weight: .medium))
                    .lineLimit(1)
                Text(target.resolutionLabel)
                    .font(.nexMono(9))
                    .foregroundStyle(NexwallStyle.dim)
            }
            .help(status.isEmpty ? target.resolutionLabel : status)

            if isFitting {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 210, alignment: .leading)
        // The status is otherwise a colour and an 8pt glyph — nothing VoiceOver can read.
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(target.name), \(target.resolutionLabel)")
        .accessibilityValue(status.isEmpty ? "Nothing set" : status)
    }

    private var statusSymbol: String {
        if status == "Playing" { return "play.fill" }
        if status == "Image" { return "photo.fill" }
        if status.hasPrefix("Paused") { return "pause.fill" }
        return "circle.dashed"
    }
}

// MARK: - Media tile

private struct MediaTile: View {
    @Environment(AppModel.self) private var model
    let entry: LibraryEntry

    @State private var hovering = false
    @State private var confirmingDelete = false
    @State private var renaming = false
    @State private var draftName = ""
    @State private var tagging = false
    @State private var draftTags = ""

    private var usedCount: Int {
        model.targets.filter { model.preferences.assignments[$0.id] == entry.id }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                HoverPreview(entry: entry, height: 118, isHovering: hovering)

                if usedCount > 0 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white, NexwallStyle.accent)
                        .padding(7)
                        .shadow(color: .black.opacity(0.3), radius: 3)
                }

                if entry.kind == .video && !hovering {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.9), .black.opacity(0.35))
                        .padding(7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }

            HStack(spacing: 6) {
                Text(entry.displayName)
                    .font(.nexSans(12, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(entry.sourceLabel)
                    .font(.nexMono(9))
                    .foregroundStyle(NexwallStyle.dim)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
        }
        .background(NexwallStyle.surface)
        .clipShape(.rect(cornerRadius: NexRadius.scaled(10)))
        .overlay {
            RoundedRectangle(cornerRadius: NexRadius.scaled(10))
                .strokeBorder(usedCount > 0 ? NexwallStyle.accent : NexwallStyle.line,
                              lineWidth: usedCount > 0 ? 2 : 1)
        }
        .shadow(color: .black.opacity(hovering ? 0.14 : 0.05),
                radius: hovering ? 14 : 4, y: hovering ? 6 : 2)
        .scaleEffect(hovering ? 1.015 : 1)
        .animation(NexwallStyle.ease, value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture { model.assignToAllDisplays(entryID: entry.id) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.displayName), \(entry.kind.label), \(entry.sourceLabel)")
        .accessibilityValue(usedCount > 0 ? "In use" : "Not in use")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Uses this wallpaper on every display")
        .contextMenu {
            Button("Use Everywhere") {
                model.assignToAllDisplays(entryID: entry.id)
            }
            if model.targets.count > 1 {
                Menu("Use On") {
                    ForEach(model.targets) { target in
                        Button(target.name) {
                            model.assign(entryID: entry.id, to: target)
                        }
                    }
                }
                Button("Span Across All Displays") {
                    model.spanAcrossDisplays(entryID: entry.id)
                }
            }
            Divider()
            ForEach(model.targets) { target in
                Menu(model.targets.count > 1 ? "Fit on \(target.name)" : "Fit") {
                    ForEach(RenderPlan.Fit.allCases, id: \.self) { fit in
                        Button(fit.label) { model.setFit(fit, for: target) }
                    }
                    Divider()
                    ForEach(RenderPlan.Anchor.allCases, id: \.self) { anchor in
                        Button("Crop from \(anchor.label)") {
                            model.setAnchor(anchor, for: target)
                        }
                    }
                }
            }
            Divider()
            Menu("Use For") {
                ForEach(model.targets) { target in
                    let suffix = model.targets.count > 1 ? " on \(target.name)" : ""
                    Button("Light appearance\(suffix)") {
                        model.setAppearanceHalf(entry.id, isDark: false, for: target)
                    }
                    Button("Dark appearance\(suffix)") {
                        model.setAppearanceHalf(entry.id, isDark: true, for: target)
                    }
                }
            }
            Divider()
            Button("Rename…") {
                draftName = entry.displayName
                renaming = true
            }
            Button("Tags…") {
                draftTags = entry.tags.joined(separator: ", ")
                tagging = true
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([entry.originalURL])
            }
            Divider()
            Button("Remove", role: .destructive) { confirmingDelete = true }
        }
        .confirmationDialog("Remove “\(entry.displayName)”?", isPresented: $confirmingDelete) {
            Button("Remove", role: .destructive) { model.remove(entry) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your original file stays where it is.")
        }
        .alert("Rename", isPresented: $renaming) {
            TextField("Name", text: $draftName)
            Button("Save") { model.rename(entry, to: draftName) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Tags", isPresented: $tagging) {
            TextField("Comma separated", text: $draftTags)
            Button("Save") {
                model.setTags(draftTags.split(separator: ",").map(String.init), on: entry)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Used to filter the library.")
        }
    }
}

// MARK: - Add tile

/// Sits at the end of the grid so adding is always one click from where you are looking.
private struct AddTile: View {
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        Button {
            FilePicker.pick { urls in
                Task { await model.importMedia(at: urls) }
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .light))
                Text("Add")
                    .font(.nexSans(12, weight: .medium))
            }
            .foregroundStyle(hovering ? NexwallStyle.accent : NexwallStyle.muted)
            .frame(maxWidth: .infinity)
            .frame(height: 152)
            .background(hovering ? NexwallStyle.accentSoft : NexwallStyle.surface)
            .clipShape(.rect(cornerRadius: NexRadius.scaled(10)))
            .overlay {
                RoundedRectangle(cornerRadius: NexRadius.scaled(10))
                    .strokeBorder(hovering ? NexwallStyle.accent : NexwallStyle.line,
                                  style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
        }
        .buttonStyle(.nexPress)
        .animation(NexwallStyle.ease, value: hovering)
        .onHover { hovering = $0 }
    }
}

// MARK: - Empty state

private struct DropWell: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 38, weight: .ultraLight))
                .foregroundStyle(NexwallStyle.accent)
            Text("Drop a video or photo")
                .font(.nexSans(15, weight: .medium))
            Button("Choose…") {
                FilePicker.pick { urls in
                    Task { await model.importMedia(at: urls) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 54)
        .background(NexwallStyle.surface, in: .rect(cornerRadius: NexRadius.scaled(12)))
        .overlay {
            RoundedRectangle(cornerRadius: NexRadius.scaled(12))
                .strokeBorder(NexwallStyle.line, style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
        }
    }
}

/// One open panel, configured once.
enum FilePicker {
    static func pick(_ handler: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ImportService.acceptedTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Add"
        if panel.runModal() == .OK { handler(panel.urls) }
    }
}
