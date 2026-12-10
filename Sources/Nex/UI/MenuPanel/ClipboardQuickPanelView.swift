
import SwiftUI

struct ClipboardQuickPanelView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var history = ClipboardHistoryService.shared
    @FocusState private var searchFocused: Bool
    @State private var isAddingNote = false
    @State private var noteDraft = ""
    @State private var hoveredEntryID: UUID?
    @State private var previewEntryID: UUID?
    @State private var previewIsEditing = false
    @AppStorage(DefaultsKey.clipboardGridMode) private var gridMode = false

    private var text: ClipboardFeatureStrings {
        FeatureStrings.clipboard(l10n.language)
    }

    private var filtered: [ClipboardHistoryEntry] {
        history.filteredQuickEntries
    }

    private var previewEntry: ClipboardHistoryEntry? {
        ClipboardHistorySelection.previewEntry(preferredID: previewEntryID,
                                               visibleEntries: filtered,
                                               selectedEntry: history.selectedQuickEntry)
    }

    private var canReorderEntries: Bool {
        history.quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var panelSize: CGSize {
        history.quickPreviewPresented
            ? ClipboardHistoryService.quickPanelPreviewSize
            : ClipboardHistoryService.quickPanelCompactSize
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if isAddingNote { noteComposer }
            ClipboardTypeChips(query: $history.quickQuery)
                .padding(.bottom, 8)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    content
                    Divider()
                    footer
                }
                if history.quickPreviewPresented {
                    Divider()
                    ClipboardEntryPreviewSidebar(text: text,
                                                 entry: previewEntry,
                                                 isEditing: $previewIsEditing,
                                                 onClose: { history.setQuickPreviewPresented(false) })
                        .frame(width: 280)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: panelSize.width, height: panelSize.height, alignment: .topLeading)
        .background(.regularMaterial)
        .ignoresSafeArea(.container, edges: .top)
        .onAppear {
            hoveredEntryID = nil
            previewEntryID = history.selectedQuickEntryID
            DispatchQueue.main.async { searchFocused = true }
        }
        .onDisappear {
            hoveredEntryID = nil
            previewEntryID = nil
            previewIsEditing = false
        }
        .onChange(of: history.quickSelectionIndex) { _, _ in
            previewEntryID = history.selectedQuickEntryID
        }
        .onChange(of: history.quickQuery) { _, _ in
            previewEntryID = history.selectedQuickEntryID
        }
        .onChange(of: history.quickWindowPresentationID) { _, _ in
            hoveredEntryID = nil
            previewEntryID = history.selectedQuickEntryID
        }
    }

    /// One line, typed and kept. Return saves it as a pinned entry.
    /// ponytail: English only, like the rest of the newest features.
    private var noteComposer: some View {
        HStack(spacing: 8) {
            TextField("Type a note and press Return", text: $noteDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit { saveNote() }
            Button("Save") { saveNote() }
                .controlSize(.small)
                .disabled(noteDraft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func saveNote() {
        guard history.addNote(noteDraft) else { return }
        noteDraft = ""
        withAnimation(AppAppearanceController.shared.motion.spring) { isAddingNote = false }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            TextField(text.search, text: $history.quickQuery)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
            Button {
                history.toggleQuickPreview()
            } label: {
                Label(text.previewLabel,
                      systemImage: history.quickPreviewPresented ? "sidebar.right" : "eye")
                    .foregroundStyle(history.quickPreviewPresented ? Theme.accent : Color.secondary)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(previewEntry == nil && !history.quickPreviewPresented)
            .help(text.previewLabel)
            .accessibilityLabel(text.previewLabel)
            Button {
                withAnimation(AppAppearanceController.shared.motion.spring) { gridMode.toggle() }
            } label: {
                Image(systemName: gridMode ? "list.bullet" : "square.grid.2x2")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(gridMode ? Theme.accent : Color.secondary)
                    .frame(width: 22, height: 22)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.nexPress)
            .help(gridMode ? "Show as a list" : "Show as cards")
            Button {
                withAnimation(AppAppearanceController.shared.motion.spring) { isAddingNote.toggle() }
            } label: {
                Image(systemName: isAddingNote ? "minus" : "plus")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(isAddingNote ? Theme.accent : Color.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.nexPress)
            .help("Add a note")
            .accessibilityLabel("Add a note")
            Button {
                history.hideHistoryWindow()
            } label: {
                Image(systemName: "xmark")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.nexPress)
            .help(l10n.s.menuClose)
            .accessibilityLabel(l10n.s.menuClose)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var content: some View {
        if filtered.isEmpty {
            emptyState(history.entries.isEmpty ? text.empty : text.noResults)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    // A plain stack for an ordinary history: with every row
                    // already laid out, scrolling is the clip view moving and
                    // nothing else, which is what makes it smooth. Only a
                    // very large history goes lazy, where building every row
                    // (and decoding every thumbnail) on open would cost more
                    // than the placement work a lazy stack does per tick.
                    Group {
                        if filtered.count <= Self.eagerRowLimit {
                            VStack(alignment: .leading, spacing: 0) { sections }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 0) { sections }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(ScrollBounceDisabler())
                .onChange(of: history.quickSelectionIndex) { _, _ in
                    scrollSelectedEntry(with: proxy)
                }
                .onChange(of: history.quickSelectionIsVisible) { _, _ in
                    scrollSelectedEntry(with: proxy)
                }
                .onChange(of: history.quickQuery) { _, _ in
                    scrollSelectedEntry(with: proxy)
                }
            }
        }
    }

    /// Emits the header and rows straight into the enclosing lazy stack. If
    /// wrapped, the whole section becomes one lazy unit and builds every row.
    private static let eagerRowLimit = 300

    /// A visual library: the same clips as cards.
    private var grid: some View {
        let shown = history.quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? history.pinnedEntries + history.recentEntries : filtered
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 10)], spacing: 10) {
            ForEach(shown) { entry in
                ClipboardGridCard(entry: entry, isSelected: history.selectedQuickEntryID == entry.id)
                    .id(entry.id)
                    .accessibilityAddTraits(.isButton)
                    .onTapGesture { history.copyQuickEntry(entry) }
                    .contextMenu {
                        Button(entry.isPinned ? text.unpin : text.pin) { history.togglePin(entry) }
                        Button(text.copy) { history.copyOnlyQuickEntry(entry) }
                        Divider()
                        Button(text.delete, role: .destructive) { history.remove(entry) }
                    }
            }
        }
    }

    @ViewBuilder
    private var sections: some View {
        if gridMode {
            grid
        } else {
            listSections
        }
    }

    @ViewBuilder
    private var listSections: some View {
        if history.quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            section(title: text.pinned, entries: history.pinnedEntries)
            section(title: text.recent, entries: history.recentEntries,
                    followsSection: !history.pinnedEntries.isEmpty)
        } else {
            section(title: text.newestFirst, entries: filtered)
        }
    }

    @ViewBuilder
    private func section(title: String, entries: [ClipboardHistoryEntry],
                         followsSection: Bool = false) -> some View {
        if !entries.isEmpty {
            if followsSection {
                Divider()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
            }
            Text(title)
                .font(.nex(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                QuickEntryRow(entry: entry,
                              shortcutIndex: shortcutIndex(for: entry),
                              isSelected: history.quickSelectionIsVisible
                                 && history.selectedQuickEntryID == entry.id,
                              isBatchSelected: history.isQuickBatchSelected(entry),
                              isHovered: hoveredEntryID == entry.id,
                              canReorderEntries: canReorderEntries,
                              previewIsEditing: previewIsEditing,
                              language: l10n.language,
                              hoveredEntryID: $hoveredEntryID,
                              previewEntryID: $previewEntryID)
                    .equatable()
                    .id(entry.id)
                if index < entries.count - 1 {
                    Divider()
                        .padding(.leading, 43)
                        .padding(.trailing, 8)
                }
            }
        }
    }

    private func emptyState(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.on.clipboard")
                .font(.nex(size: 27, weight: .regular))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.nex(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }


    private var footer: some View {
        HStack(spacing: 8) {
            if history.quickBatchCount > 0 {
                Button(String(format: text.pasteSelectedFormat, history.quickBatchCount)) {
                    history.copySelectedQuickEntry()
                }
                .buttonStyle(.borderedProminent)
                Button(String(format: text.copySelectedFormat, history.quickBatchCount)) {
                    history.copySelectedQuickEntryOnly()
                }
                Button(String(format: text.deleteSelectedFormat, history.quickBatchCount), role: .destructive) {
                    history.removeSelectedQuickEntries()
                }
                Button(text.clearSelection) {
                    history.clearQuickBatchSelection()
                }
            } else {
                Button {
                    history.clearRecent()
                } label: {
                    Label(text.clearRecent, systemImage: "trash")
                }
                .disabled(history.recentEntries.isEmpty)
            }
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "doc.on.clipboard")
                Text("\(history.entries.count)")
            }
            .font(.nex(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func shortcutIndex(for entry: ClipboardHistoryEntry) -> Int? {
        guard let index = filtered.firstIndex(where: { $0.id == entry.id }), index < 9 else { return nil }
        return index
    }

    private func scrollSelectedEntry(with proxy: ScrollViewProxy) {
        guard history.quickSelectionIsVisible, let id = history.selectedQuickEntryID else { return }
        // No anchor and no animation: the list moves only when the selected
        // row is off screen, and then straight to it, so every arrow press
        // costs the same and the rows never redraw mid-slide.
        proxy.scrollTo(id)
    }
}

/// One row of the list, a view of its own with value inputs so SwiftUI can
/// skip the rows a change did not touch. Before this every hover, and every
/// row passing under a still pointer during a scroll, rebuilt the whole list,
/// which is what made a flick stall for a quarter second at a time.
/// Where a clip came from and what it is, in one quiet line.
struct ClipboardSourceLine: View {
    let entry: ClipboardHistoryEntry

    var body: some View {
        let type = entry.contentType
        HStack(spacing: 5) {
            Image(systemName: type.symbol)
            if type != .text { Text(type.title.lowercased()) }
            if let source = entry.sourceApp {
                Image(nsImage: InstalledApps.icon(for: source))
                    .resizable()
                    .frame(width: 11, height: 11)
                Text(InstalledApps.name(for: source))
                    .lineLimit(1)
            }
        }
        .font(.nex(size: 10))
        .foregroundStyle(.secondary)
    }
}

/// One chip per kind of clip; a chip puts its `@tag` into the search, so
/// typing and tapping filter the same way.
struct ClipboardTypeChips: View {
    @Binding var query: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ClipboardContentType.allCases) { type in
                    let active = ClipboardSearchTags.split(query).types.contains(type)
                    Button {
                        withAnimation(AppAppearanceController.shared.motion.spring) { toggle(type, active: active) }
                    } label: {
                        Label(type.title, systemImage: type.symbol)
                            .font(.nex(size: 11, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(active ? Theme.accent.opacity(0.22) : Color.primary.opacity(0.06)))
                            .foregroundStyle(active ? Theme.accent : Color.secondary)
                    }
                    .buttonStyle(.nexPress)
                }
                ForEach(ClipboardHistoryService.shared.categories, id: \.self) { name in
                    let tag = "#\(name.lowercased())"
                    let active = query.lowercased().split(separator: " ").contains { $0 == tag }
                    Button {
                        withAnimation(AppAppearanceController.shared.motion.spring) {
                            var words = query.split(separator: " ").map(String.init)
                            if active { words.removeAll { $0.lowercased() == tag } } else { words.append(tag) }
                            query = words.joined(separator: " ") + (words.isEmpty ? "" : " ")
                        }
                    } label: {
                        Label(name, systemImage: "folder")
                            .font(.nex(size: 11, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(active ? Theme.accent.opacity(0.22) : Color.primary.opacity(0.06)))
                            .foregroundStyle(active ? Theme.accent : Color.secondary)
                    }
                    .buttonStyle(.nexPress)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func toggle(_ type: ClipboardContentType, active: Bool) {
        var words = query.split(separator: " ").map(String.init)
        if active {
            words.removeAll { word in
                let tag = word.lowercased()
                return tag == "@\(type.rawValue)" || tag == "@\(type.rawValue)s"
            }
        } else {
            words.append("@\(type.rawValue)")
        }
        query = words.joined(separator: " ") + (words.isEmpty ? "" : " ")
    }
}

private struct QuickEntryRow: View, Equatable {
    let entry: ClipboardHistoryEntry
    let shortcutIndex: Int?
    let isSelected: Bool
    let isBatchSelected: Bool
    let isHovered: Bool
    let canReorderEntries: Bool
    let previewIsEditing: Bool
    let language: AppLanguage
    @Binding var hoveredEntryID: UUID?
    @Binding var previewEntryID: UUID?
    /// The pane follows a row only once the pointer has rested on it: while
    /// rows stream under a still pointer during a scroll, every one of them
    /// would otherwise redraw the pane, and a long entry costs a frame or two
    /// each time.
    @State private var previewFollowTask: Task<Void, Never>?
    private static let previewFollowDelay: Duration = .milliseconds(120)

    private var history: ClipboardHistoryService { .shared }
    private var l10n: L10n { .shared }
    private var text: ClipboardFeatureStrings { FeatureStrings.clipboard(language) }

    // The bindings are channels back to the list, not part of what the row
    // looks like, so they stay out of the comparison.
    static func == (lhs: QuickEntryRow, rhs: QuickEntryRow) -> Bool {
        lhs.entry == rhs.entry
            && lhs.shortcutIndex == rhs.shortcutIndex
            && lhs.isSelected == rhs.isSelected
            && lhs.isBatchSelected == rhs.isBatchSelected
            && lhs.isHovered == rhs.isHovered
            && lhs.canReorderEntries == rhs.canReorderEntries
            && lhs.previewIsEditing == rhs.previewIsEditing
            && lhs.language == rhs.language
    }

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            Button {
                history.toggleQuickBatchSelection(entry)
            } label: {
                leadingMarker(entry: entry,
                              isBatchSelected: isBatchSelected,
                              isHovered: isHovered)
            }
            .buttonStyle(.nexPress)
            .help(isBatchSelected ? text.unselectMultiple : text.selectMultiple)

            entryContent(entry)
            Spacer(minLength: 8)
            entryTrailing(entry, shortcutIndex: shortcutIndex, isHovered: isHovered)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .background(
            RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                .fill(rowBackground(isSelected: isSelected,
                                    isBatchSelected: isBatchSelected,
                                    isHovered: isHovered))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                .strokeBorder(isBatchSelected ? Theme.accent.opacity(0.38)
                              : isSelected ? Theme.accent.opacity(0.24) : Color.clear,
                              lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if hoveredEntryID == entry.id || entry.isPinned {
                Button {
                    history.togglePin(entry)
                } label: {
                    Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                        .font(.nex(size: 10, weight: .semibold))
                        .foregroundStyle(entry.isPinned ? Theme.accent : Color.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.nexPress)
                .padding(4)
                .help(entry.isPinned ? text.unpin : text.pin)
                .accessibilityLabel(entry.isPinned ? text.unpin : text.pin)
            }
        }
        .contentShape(Rectangle())
        .contextMenu { entryActions(entry) }
        .onHover { hovering in
            // A row arriving under a pointer that has not moved since the
            // arrow keys took over is not a hover.
            if hovering, NSEvent.mouseLocation == history.keyboardSelectionPointer { return }
            withAnimation(AppAppearanceController.shared.motion.spring) {
                hoveredEntryID = hovering ? entry.id : (hoveredEntryID == entry.id ? nil : hoveredEntryID)
            }
            previewFollowTask?.cancel()
            guard hovering, !previewIsEditing else { return }
            let id = entry.id
            previewFollowTask = Task { @MainActor in
                try? await Task.sleep(for: Self.previewFollowDelay)
                guard !Task.isCancelled else { return }
                previewEntryID = id
            }
        }
        .accessibilityAddTraits(.isButton)
        .onTapGesture { activate(entry) }
    }

    @ViewBuilder
    private func entryContent(_ entry: ClipboardHistoryEntry) -> some View {
        switch entry.kind {
        case .text:
            HStack(alignment: .center, spacing: 8) {
                if let color = ClipboardContentType.color(from: entry.text) {
                    RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous)
                        .fill(Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                        .frame(width: 26, height: 26)
                        .overlay(RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12)))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.preview)
                        .font(.nex(size: entry.contentType == .code ? 11 : 12,
                                      design: entry.contentType == .code ? .monospaced : .default))
                        .lineLimit(2)
                        .truncationMode(.tail)
                    ClipboardSourceLine(entry: entry)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .image:
            HStack(alignment: .center, spacing: 8) {
                if let name = entry.imageFile,
                   let thumbnail = ClipboardImageStore.thumbnail(named: name) {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 240, maxHeight: 120)
                        .clipShape(RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous))
                }
                Text("\(text.imageEntryLabel) · \(entry.imageDimensionsLabel)")
                    .font(.nex(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("\(text.imageEntryLabel) · \(entry.imageDimensionsLabel)")
        case .files:
            if entry.filePaths.count == 1,
               let path = entry.filePaths.first,
               ClipboardImageStore.isImageFile(atPath: path),
               let thumbnail = ClipboardImageStore.fileThumbnail(atPath: path) {
                HStack(alignment: .center, spacing: 8) {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 240, maxHeight: 120)
                        .clipShape(RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.fileNames.first ?? entry.preview)
                            .font(.nex(size: 12))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let dim = ClipboardImageStore.imageDimensionsLabel(atPath: path) {
                            Text("\(text.imageEntryLabel) · \(dim)")
                                .font(.nex(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(path)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fileTitle(entry))
                        .font(.nex(size: 12))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if entry.filePaths.count > 1 {
                        Text(entry.preview)
                            .font(.nex(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(entry.filePaths.joined(separator: "\n"))
            }
        }
    }

    @ViewBuilder
    private func entryTrailing(_ entry: ClipboardHistoryEntry,
                               shortcutIndex: Int?,
                               isHovered: Bool) -> some View {
        if isHovered {
            HStack(spacing: 4) {
                Button {
                    history.copyOnlyQuickEntry(entry)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.nex(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: NexRadius.scaled(6)))
                }
                .buttonStyle(.nexPress)
                .help(text.copy)
                Menu {
                    entryActions(entry)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.nex(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: NexRadius.scaled(6)))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        } else {
            VStack(alignment: .trailing, spacing: 3) {
                Text(entry.copiedAt, style: .time)
                    .font(.nex(size: 10))
                    .foregroundStyle(.secondary)
                if let shortcutIndex {
                    Text("⌘\(shortcutIndex + 1)")
                        .font(.nex(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func entryActions(_ entry: ClipboardHistoryEntry) -> some View {
        Button(l10n.s.menuPaste) {
            history.copyQuickEntry(entry)
        }
        Button(text.copy) {
            history.copyOnlyQuickEntry(entry)
        }
        Divider()
        Button(entry.isPinned ? text.unpin : text.pin) {
            history.togglePin(entry)
        }
        // ponytail: English only, like the rest of the newest features.
        if entry.kind == .text, ClipboardRewrite.isAvailable {
            Menu("Rewrite with Apple Intelligence") {
                ForEach(ClipboardRewrite.allCases) { rewrite in
                    Button(rewrite.title) { rewrite.run(on: entry.text) }
                }
            }
        }
        Menu("Category") {
            ForEach(history.categories, id: \.self) { name in
                Button {
                    history.setCategory(name, for: entry)
                } label: {
                    if entry.category == name { Label(name, systemImage: "checkmark") } else { Text(name) }
                }
            }
            if !history.categories.isEmpty { Divider() }
            Button("New Category…") { ClipboardCategoryPrompt.ask { history.setCategory($0, for: entry) } }
            if entry.category != nil {
                Button("Remove from Category") { history.setCategory(nil, for: entry) }
            }
        }
        Button(text.moveUp) {
            history.move(entry, .up)
        }
        .disabled(!canReorderEntries || !history.canMove(entry, .up))
        Button(text.moveDown) {
            history.move(entry, .down)
        }
        .disabled(!canReorderEntries || !history.canMove(entry, .down))
        Divider()
        Button(text.delete, role: .destructive) {
            history.remove(entry)
        }
    }

    private func activate(_ entry: ClipboardHistoryEntry) {
        // Finder muscle memory: ⌘-click and ⇧-click build a selection.
        // A plain click pastes; on a selected row it pastes the selection.
        let modifiers = NSEvent.modifierFlags.intersection([.command, .shift])
        if modifiers.contains(.command) {
            history.toggleQuickBatchSelection(entry)
        } else if modifiers.contains(.shift) {
            history.extendQuickBatchSelection(to: entry)
        } else if history.isQuickBatchSelected(entry) {
            history.copySelectedQuickEntry()
        } else {
            history.copyQuickEntry(entry)
        }
    }

    private func fileTitle(_ entry: ClipboardHistoryEntry) -> String {
        if entry.filePaths.count == 1 {
            return entry.fileNames.first ?? entry.preview
        }
        return String(format: text.fileCountFormat, entry.filePaths.count)
    }

    @ViewBuilder
    private func leadingMarker(entry: ClipboardHistoryEntry,
                               isBatchSelected: Bool,
                               isHovered: Bool) -> some View {
        if isBatchSelected {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.accent)
                .frame(width: 25, height: 25)
        } else if isHovered {
            Image(systemName: "circle")
                .foregroundStyle(Theme.accent.opacity(0.7))
                .frame(width: 25, height: 25)
        } else if entry.kind == .files,
                  entry.filePaths.count == 1,
                  let path = entry.filePaths.first,
                  ClipboardImageStore.isImageFile(atPath: path) {
            Image(systemName: entry.isPinned ? "pin.fill" : "photo")
                .font(.nex(size: 11, weight: .semibold))
                .foregroundStyle(entry.isPinned ? Theme.accent : Color.secondary)
                .frame(width: 25, height: 25)
        } else if let icon = fileIcon(for: entry) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 20, height: 20)
                .frame(width: 25, height: 25)
        } else {
            Image(systemName: entry.isPinned ? "pin.fill" : kindSymbol(entry.kind))
                .font(.nex(size: 11, weight: .semibold))
                .foregroundStyle(entry.isPinned ? Theme.accent : Color.secondary)
                .frame(width: 25, height: 25)
        }
    }

    private func fileIcon(for entry: ClipboardHistoryEntry) -> NSImage? {
        guard entry.kind == .files,
              let path = entry.filePaths.first(where: { FileManager.default.fileExists(atPath: $0) })
        else { return nil }
        return ClipboardImageStore.fileIcon(atPath: path)
    }

    private func kindSymbol(_ kind: ClipboardHistoryEntryKind) -> String {
        switch kind {
        case .text: return "doc.text"
        case .image: return "photo"
        case .files: return "folder"
        }
    }

    private func rowBackground(isSelected: Bool,
                               isBatchSelected: Bool,
                               isHovered: Bool) -> Color {
        if isBatchSelected { return Theme.accent.opacity(isHovered ? 0.17 : 0.13) }
        if isSelected { return Theme.accent.opacity(isHovered ? 0.13 : 0.09) }
        if isHovered { return Color.primary.opacity(0.055) }
        return .clear
    }
}

/// Turns off the rubber-band bounce of the enclosing scroll view. SwiftUI's
/// `scrollBounceBehavior` still bounces once the content is taller than the
/// view, and a list of rows has nothing to show past its ends.
private struct ScrollBounceDisabler: NSViewRepresentable {
    func makeNSView(context: Context) -> BounceDisablingView { BounceDisablingView() }
    func updateNSView(_ view: BounceDisablingView, context: Context) { view.apply() }

    final class BounceDisablingView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            // The scroll view is an ancestor only once SwiftUI has placed
            // this view, which is after the current layout pass.
            DispatchQueue.main.async { [weak self] in
                self?.enclosingScrollView?.verticalScrollElasticity = .none
            }
        }
    }
}


/// Asks for a new category name in a small alert.
enum ClipboardCategoryPrompt {
    static func ask(_ completion: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = "New Category"
        alert.informativeText = "Clips in it are found with #name."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = "Work, Snippets, Colors…"
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { completion(name) }
        }
    }
}


/// One clip as a card: its picture, colour or first lines, with where it
/// came from underneath.
private struct ClipboardGridCard: View {
    let entry: ClipboardHistoryEntry
    let isSelected: Bool
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            preview
                .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 84, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous))
            HStack(spacing: 4) {
                ClipboardSourceLine(entry: entry)
                Spacer(minLength: 0)
                if entry.isPinned {
                    Image(systemName: "pin.fill").font(.nex(size: 9)).foregroundStyle(Theme.accent)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous)
                .fill(Color.primary.opacity(hovered || isSelected ? 0.09 : 0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous)
                .strokeBorder(isSelected ? Theme.accent.opacity(0.5) : Color.primary.opacity(0.06))
        )
        .scaleEffect(hovered ? 1.02 : 1)
        .animation(AppAppearanceController.shared.motion.spring, value: hovered)
        .onHover { hovered = $0 }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var preview: some View {
        switch entry.kind {
        case .image:
            if let name = entry.imageFile, let image = ClipboardImageStore.thumbnail(named: name) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo").font(.nex(size: 24)).foregroundStyle(.secondary)
            }
        case .files:
            HStack(spacing: 8) {
                if let path = entry.filePaths.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 40, height: 40)
                }
                Text(entry.preview).font(.nex(size: 11)).lineLimit(3)
            }
        case .text:
            if let color = ClipboardContentType.color(from: entry.text) {
                RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                    .fill(Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                    .overlay(alignment: .bottomLeading) {
                        Text(entry.text).font(.nex(size: 11, weight: .semibold, design: .monospaced))
                            .padding(6).foregroundStyle(.white).shadow(radius: 2)
                    }
            } else {
                Text(entry.preview)
                    .font(.nex(size: 11, design: entry.contentType == .code ? .monospaced : .default))
                    .lineLimit(5)
            }
        }
    }
}
