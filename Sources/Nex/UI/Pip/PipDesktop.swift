import AppKit
import SwiftUI

/// Pip let loose on the desktop: a small floating companion whose eyes
/// follow you. Drag it anywhere, click to poke, double-click to open the
/// notch, right-click to send it home. It stays where it was left.
@MainActor
final class PipDesktop {
    static let shared = PipDesktop()

    private var panel: NSPanel?
    static var scale: CGFloat {
        CGFloat(min(1.5, max(0.6, UserDefaults.standard.object(forKey: DefaultsKey.pipDesktopSize) as? Double ?? 1)))
    }

    private static var side: CGFloat { 132 * scale }

    var isOn: Bool {
        AppFeature.pip.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.pipOnDesktop)
    }

    func syncWithPreferences() {
        // A new size rebuilds the window around it.
        if let panel, abs(panel.frame.width - Self.side) > 1 { hide() }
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
            let host = NotchHostingView(rootView: AnyView(PipDesktopView()))
            // The panel's size is fixed; without this every frame of Pip
            // would also run an Auto Layout pass over the window.
            host.sizingOptions = []
            panel.contentView = host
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
        PipView(size: 76 * PipDesktop.scale, mood: dragging ? .alert : brain.mood, still: brain.pointerStill && !dragging)
            .frame(width: 132 * PipDesktop.scale, height: 132 * PipDesktop.scale)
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
            .onTapGesture(count: 2) {
                if AppFeature.notch.isAvailable { NotchService.shared.expand(pinned: true) }
            }
            .accessibilityAddTraits(.isButton)
            .onTapGesture { brain.poke() }
            .contextMenu {
                Button(AppFeature.notch.isAvailable ? "Back to the notch" : "Put Pip away") {
                    PipDesktop.shared.sendHome()
                }
                Button("Pip settings…") {
                    SettingsRouter.shared.page = .pip
                    (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
                }
                Divider()
                Button("Remove Pip") { FeatureRuntime.shared.setAvailable(.pip, false) }
            }
            .onAppear { brain.appeared() }
            .onDisappear { brain.disappeared() }
    }
}
