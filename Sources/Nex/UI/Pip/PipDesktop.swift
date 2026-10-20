import AppKit
import SwiftUI

/// Pip let loose on the desktop: a small floating companion whose eyes
/// follow you. Drag it anywhere, click to poke, double-click to open the
/// notch, right-click to send it home. It stays where it was left.
@MainActor
final class PipDesktop {
    static let shared = PipDesktop()

    private var panel: NSPanel?
    private static let side: CGFloat = 132

    var isOn: Bool {
        AppFeature.notch.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.pipOnDesktop)
            && PipBrain.shared.isEnabled
    }

    func syncWithPreferences() {
        isOn ? show() : hide()
    }

    /// Out of the notch, dropped where the pointer let go.
    func release(at point: NSPoint) {
        UserDefaults.standard.set(true, forKey: DefaultsKey.pipOnDesktop)
        save(origin: NSPoint(x: point.x - Self.side / 2, y: point.y - Self.side / 2))
        show()
        PipBrain.shared.react(.happy, for: 1.5, sound: .happy)
    }

    func sendHome() {
        UserDefaults.standard.set(false, forKey: DefaultsKey.pipOnDesktop)
        hide()
    }

    private func show() {
        if panel == nil {
            let panel = NSPanel(contentRect: NSRect(origin: savedOrigin, size: NSSize(width: Self.side, height: Self.side)),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.contentView = NotchHostingView(rootView: AnyView(PipDesktopView()))
            self.panel = panel
        }
        panel?.orderFrontRegardless()
    }

    private func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: - Position

    private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    func drag(ended: Bool) {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        if dragStart == nil { dragStart = (mouse, panel.frame.origin) }
        guard let start = dragStart else { return }
        let origin = NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y)
        panel.setFrameOrigin(origin)
        if ended {
            dragStart = nil
            save(origin: origin)
        }
    }

    private var savedOrigin: NSPoint {
        let parts = (UserDefaults.standard.string(forKey: DefaultsKey.pipDesktopOrigin) ?? "")
            .split(separator: ",").compactMap { Double($0) }
        if parts.count == 2 {
            let point = NSPoint(x: parts[0], y: parts[1])
            // Still on a screen that is connected.
            if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -20, dy: -20).contains(point) }) { return point }
        }
        let visible = NSScreen.main?.visibleFrame ?? .zero
        return NSPoint(x: visible.maxX - Self.side - 40, y: visible.minY + 40)
    }

    private func save(origin: NSPoint) {
        UserDefaults.standard.set("\(Int(origin.x)),\(Int(origin.y))", forKey: DefaultsKey.pipDesktopOrigin)
    }
}

private struct PipDesktopView: View {
    @ObservedObject private var brain = PipBrain.shared
    @State private var dragging = false

    var body: some View {
        PipView(size: 76, mood: dragging ? .alert : brain.mood)
            .frame(width: 132, height: 132)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { _ in
                    dragging = true
                    PipDesktop.shared.drag(ended: false)
                }
                .onEnded { _ in
                    dragging = false
                    PipDesktop.shared.drag(ended: true)
                })
            .onTapGesture(count: 2) { NotchService.shared.expand() }
            .onTapGesture { brain.poke() }
            .contextMenu {
                Button("Back to the notch") { PipDesktop.shared.sendHome() }
                Button("Pip settings…") {
                    SettingsRouter.shared.page = .notch
                    (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
                }
            }
            .onAppear { brain.appeared() }
            .onDisappear { brain.disappeared() }
    }
}
