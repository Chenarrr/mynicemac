import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The grid sizing (icon size derived from cell height) and the horizontal
// page scrolling here follow Old Launchpad by Artur, used under the BSD
// 3-Clause License. See NOTICES.md.

/// The full screen app grid, in the shape the old Launchpad had: pages of
/// large icons over a blurred desktop, folders made by dropping one icon on
/// another, and type-to-find.
///
/// ponytail: English only, like the rest of what this fork adds.
struct NexpadView: View {
    @ObservedObject private var service = NexpadService.shared
    @State private var entered = false
    @FocusState private var searchFocused: Bool

    private var filtered: [NexpadElement] {
        NexpadArrangement.filtered(service.elements, query: service.query)
    }

    private var pages: [[NexpadElement]] {
        NexpadArrangement.pages(filtered, columns: service.columns, rows: service.rows)
    }

    private var currentPage: Int { min(service.page, max(0, pages.count - 1)) }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 14) {
                searchField
                pagedGrid
                pageDots
            }
            .padding(.top, 40)
            .padding(.bottom, 24)
            .scaleEffect(entered ? 1 : 0.92)
            .opacity(entered ? 1 : 0)

            if let id = service.openFolderID, let folder = service.folder(id) {
                folderOverlay(folder)
            }
        }
        .onChange(of: service.presentationID) { _, _ in replayEntrance() }
        .onChange(of: service.query) { _, _ in
            service.page = 0
            service.selection = 0
        }
        .onChange(of: pages.count) { _, count in service.pageCount = count }
        .onAppear {
            service.pageCount = pages.count
            replayEntrance()
        }
    }

    private func replayEntrance() {
        entered = false
        searchFocused = true
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { entered = true }
    }

    // MARK: Chrome

    private var background: some View {
        VisualEffectBackground()
            .overlay(Color.black.opacity(0.12))
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                if service.openFolderID != nil { service.openFolderID = nil } else { service.hide() }
            }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            BrandMark(width: 15, tint: .primary)
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $service.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .onSubmit { service.launchSelection() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 320)
        .background(.regularMaterial, in: Capsule())
    }

    // MARK: Grid

    /// Pages scroll horizontally and snap; the cell height sets the icon
    /// size, so five rows always fit whatever the display is.
    private var pagedGrid: some View {
        GeometryReader { geometry in
            let cellHeight = geometry.size.height / CGFloat(service.rows)
            let iconSide = min(cellHeight * 0.62, 96)
            // One source of truth for which page is showing. `scrollPosition`
            // both drives the scroll (dots, arrow keys) and reports a scroll
            // the person made themselves, so the two can never disagree —
            // which is what left the grid parked between two pages.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { index, items in
                        page(items, pageIndex: index, cellHeight: cellHeight, iconSide: iconSide)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollDisabled(pages.count <= 1)
            .scrollPosition(id: Binding(
                get: { min(service.page, max(0, pages.count - 1)) },
                set: { shown in
                    guard let shown, shown != service.page else { return }
                    service.page = shown
                    service.selection = 0
                }
            ))
        }
    }

    private func page(_ items: [NexpadElement], pageIndex: Int,
                      cellHeight: CGFloat, iconSide: CGFloat) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0),
                                 count: service.columns),
                  spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { slot, element in
                cell(element, iconSide: iconSide)
                    .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
                    .background(selectionBackdrop(isOn: isKeyboardSelection(page: pageIndex,
                                                                           slot: slot,
                                                                           element: element)))
            }
        }
        .padding(.horizontal, 60)
    }

    /// The arrow keys move a selection the grid never drew, so the person
    /// pressing them had no idea what Return would open. This is that cursor.
    private func isKeyboardSelection(page: Int, slot: Int, element: NexpadElement) -> Bool {
        if case .empty = element { return false }
        return page == currentPage && slot == service.selection
    }

    @ViewBuilder
    private func selectionBackdrop(isOn: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.primary.opacity(isOn ? 0.14 : 0))
            .padding(6)
            .animation(.easeOut(duration: 0.12), value: isOn)
    }

    @ViewBuilder
    private func cell(_ element: NexpadElement, iconSide: CGFloat) -> some View {
        switch element {
        case .app(let app):
            NexpadTile(label: app.name, iconSide: iconSide) {
                Image(nsImage: AppIconCache.icon(forPath: app.path))
                    .resizable().interpolation(.high)
                    .frame(width: iconSide, height: iconSide)
            } action: {
                service.launch(app)
            }
            .contextMenu {
                Button("Open") { service.launch(app) }
                Button("Show in Finder") { service.reveal(app) }
                Divider()
                Button("Reset arrangement") { service.resetArrangement() }
            }
            .onDrag {
                service.draggingID = app.id
                return NSItemProvider(object: app.id as NSString)
            }
            .onDrop(of: [.text], delegate: NexpadDropDelegate(target: app.id, service: service))

        case .folder(let folder):
            NexpadTile(label: folder.name, iconSide: iconSide) {
                folderIcon(folder, side: iconSide)
            } action: {
                service.openFolderID = folder.id
            }
            .onDrop(of: [.text], delegate: NexpadDropDelegate(target: folder.id, service: service))

        case .empty:
            Color.clear.frame(width: iconSide, height: iconSide)
        }
    }

    /// The folder tile: the first four icons tiled inside a rounded well, the
    /// way the original drew them.
    private func folderIcon(_ folder: NexpadFolder, side: CGFloat) -> some View {
        let inner = side * 0.36
        return RoundedRectangle(cornerRadius: side * 0.22)
            .fill(.ultraThinMaterial)
            .frame(width: side, height: side)
            .overlay {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(inner), spacing: side * 0.05),
                                         count: 2),
                          spacing: side * 0.05) {
                    ForEach(folder.items.prefix(4)) { item in
                        Image(nsImage: AppIconCache.icon(forPath: item.path))
                            .resizable()
                            .frame(width: inner, height: inner)
                    }
                }
            }
    }

    // MARK: Folder overlay

    private func folderOverlay(_ folder: NexpadFolder) -> some View {
        VStack(spacing: 14) {
            TextField("Folder", text: Binding(
                get: { folder.name },
                set: { service.renameFolder(folder.id, to: $0) }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 17, weight: .medium))
            .multilineTextAlignment(.center)
            .frame(width: 220)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(96), spacing: 12), count: 5),
                      spacing: 12) {
                ForEach(folder.items) { item in
                    NexpadTile(label: item.name, iconSide: 60) {
                        Image(nsImage: AppIconCache.icon(forPath: item.path))
                            .resizable().interpolation(.high)
                            .frame(width: 60, height: 60)
                    } action: {
                        service.launch(item)
                    }
                    .contextMenu {
                        Button("Take out of folder") {
                            service.removeFromFolder(item.id, folderID: folder.id)
                        }
                    }
                }
            }
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .shadow(radius: 30)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }

    @ViewBuilder
    private var pageDots: some View {
        if pages.count > 1 {
            HStack(spacing: 0) {
                ForEach(0..<pages.count, id: \.self) { index in
                    // The dot is 7pt because that is the size it should look;
                    // the thing you click is 28, the smallest target the HIG
                    // allows. Aiming at the dot itself was a dexterity test.
                    Button {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            service.page = index
                            service.selection = 0
                        }
                    } label: {
                        Circle()
                            .fill(index == currentPage ? Color.primary : Color.primary.opacity(0.28))
                            .frame(width: 7, height: 7)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Page \(index + 1) of \(pages.count)")
                    .accessibilityLabel("Page \(index + 1) of \(pages.count)")
                }
            }
            .animation(.easeOut(duration: 0.15), value: currentPage)
        }
    }
}

/// One tile: icon, label, and a press that answers before the app opens.
private struct NexpadTile<Icon: View>: View {
    let label: String
    let iconSide: CGFloat
    @ViewBuilder var icon: () -> Icon
    let action: () -> Void

    @State private var pressed = false
    @State private var hovered = false

    var body: some View {
        VStack(spacing: 6) {
            icon()
                .scaleEffect(pressed ? 0.86 : (hovered ? 1.06 : 1))
                .animation(.spring(response: 0.22, dampingFraction: 0.6), value: pressed)
                .animation(.easeOut(duration: 0.12), value: hovered)
            Text(label)
                .font(.system(size: 11.5))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: iconSide * 1.5)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { action() }
        // The press state is its own long-press so a tap still lands the
        // click; a plain drag gesture would swallow it.
        .onLongPressGesture(minimumDuration: 0.01, pressing: { pressed = $0 }, perform: {})
    }
}

/// Drops one tile onto another: folder, join, or move.
private struct NexpadDropDelegate: DropDelegate {
    let target: String
    let service: NexpadService

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let dragged = value as? String else { return }
            Task { @MainActor in service.drop(dragged, onto: target) }
        }
        return true
    }
}

/// The desktop blur behind the grid.
private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
