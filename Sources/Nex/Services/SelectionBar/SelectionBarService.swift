import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A small bar over text the moment it is selected in any app, with what can
/// be done with it: copy, search, look up, open or clean a link, change its
/// case, keep it on the shelf. The same actions as the Command Bar's
/// selection rows, offered where the text is instead of after a shortcut.
///
/// Only a mouse selection brings it: a drag across text, or a double or
/// triple click. It reads the selection once, through Accessibility, never
/// while a password field holds the keyboard, and goes at the next click,
/// key or scroll.
///
/// ponytail: English only, like the rest of the newest features.
@MainActor
final class SelectionBarService {
    static let shared = SelectionBarService()

    private var monitors: [Any] = []
    private var pressedAt: NSPoint?
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?
    private var readWork: DispatchWorkItem?

    private var wanted: Bool {
        AppFeature.selectionBar.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.selectionBarEnabled)
            && AXIsProcessTrusted()
    }

    func sync() {
        if wanted, monitors.isEmpty {
            let mouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
                MainActor.assumeIsolated { SelectionBarService.shared.mouse(event) }
            }
            let away = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .scrollWheel, .rightMouseDown]) { _ in
                MainActor.assumeIsolated { SelectionBarService.shared.hide() }
            }
            monitors = [mouse, away].compactMap { $0 }
        } else if !wanted, !monitors.isEmpty {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
            hide()
        }
    }

    private func mouse(_ event: NSEvent) {
        let point = NSEvent.mouseLocation
        if event.type == .leftMouseDown {
            pressedAt = point
            hide()
            return
        }
        let dragged = pressedAt.map { hypot(point.x - $0.x, point.y - $0.y) > 4 } ?? false
        let clicks = event.clickCount
        guard dragged || clicks >= 2 else { return }
        if clicks >= 2, !UserDefaults.standard.bool(forKey: DefaultsKey.selectionBarOnDoubleClick) { return }
        // A moment for the app to finish selecting, then one read off the
        // main thread: a hung app must not hold the pointer.
        readWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.read(near: point) }
        readWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func read(near point: NSPoint) {
        guard !IsSecureEventInputEnabled(),
              let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              !SelectionBarSupport.excluded(UserDefaults.standard).contains(front) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let selection = CommandBarSelectionReader.readSelectionWithBounds()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard !selection.text.isEmpty else { return }
                    SelectionBarService.shared.show(selection.text, over: selection.bounds, pointer: point)
                }
            }
        }
    }

    private func show(_ text: String, over bounds: CGRect?, pointer: NSPoint) {
        let actions = SelectionBarSupport.actions(for: text)
        guard !actions.isEmpty else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: SelectionBarView(actions: actions) { [weak self] action in
            self?.hide()
            action.run()
        }.nexDesign())
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        let size = host.fittingSize
        panel.setContentSize(size)
        panel.setFrameOrigin(SelectionBarSupport.origin(for: size, selection: bounds, pointer: pointer,
                                                        screens: NSScreen.screens.map(\.visibleFrame),
                                                        mainHeight: NSScreen.screens.first?.frame.height ?? 0))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.14
            panel.animator().alphaValue = 1
        }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, !panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.hide()
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        readWork?.cancel()
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

/// One thing the bar can do with the selection.
struct SelectionBarAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let run: () -> Void
}

/// The bar's choices, made from the Command Bar's selection rows plus the
/// few that only make sense over text: open a link, look a word up.
extension SelectionBarSupport {
    @MainActor
    static func actions(for text: String) -> [SelectionBarAction] {
        let bar = FeatureStrings.commandBar(L10n.shared.language)
        var actions = CommandBarCatalog.selectionEntries(text, bar: bar) { selected in
            search(selected)
        }.compactMap { entry -> SelectionBarAction? in
            guard case let .symbol(name) = entry.icon else { return nil }
            return SelectionBarAction(id: entry.id, title: entry.title, symbol: name) { entry.run(nil) }
        }
        if let url = link(in: text) {
            actions.insert(SelectionBarAction(id: "selection.open", title: "Open link", symbol: "safari") {
                NSWorkspace.shared.open(url)
            }, at: min(1, actions.count))
        }
        if text.split(whereSeparator: \.isWhitespace).count <= 3 {
            actions.append(SelectionBarAction(id: "selection.lookUp", title: "Look Up", symbol: "character.book.closed") {
                perform(service: "Look Up in Dictionary", with: text)
            })
        }
        return actions
    }

    /// Search goes to the Command Bar when it is installed, else to the web
    /// search the system itself is set to.
    @MainActor
    private static func search(_ text: String) {
        if AppFeature.commandBar.isAvailable {
            CommandBarService.shared.toggle()
            CommandBarService.shared.query = text
        } else {
            perform(service: "Search With %WebSearchProvider@", with: text)
        }
    }

    private static func perform(service: String, with text: String) {
        let board = NSPasteboard(name: NSPasteboard.Name("nex.selection-bar"))
        board.clearContents()
        board.setString(text, forType: .string)
        NSPerformService(service, board)
    }
}

/// The bar itself: a capsule of icon buttons, each named on hover.
struct SelectionBarView: View {
    let actions: [SelectionBarAction]
    let run: (SelectionBarAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(actions.prefix(UserDefaults.standard.integer(forKey: DefaultsKey.selectionBarMaxActions).clamped(4, 9))) { action in
                Button { run(action) } label: {
                    Image(systemName: action.symbol)
                        .font(.nex(size: 13, weight: .medium))
                        .frame(width: 30, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.nexPress)
                .help(action.title)
                .accessibilityLabel(action.title)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
        .padding(2)
    }
}

private extension Int {
    func clamped(_ low: Int, _ high: Int) -> Int { Swift.min(Swift.max(self, low), high) }
}
