import AppKit
import SwiftUI

/// Where a drop on the picker puts the window, and the frame the preview
/// draws for it.
struct WindowDropPick: Equatable {
    let action: WindowLayoutAction
    let frame: CGRect
    let visibleFrame: CGRect
}

struct WindowDropHover: Equatable {
    let layout: Int
    let tile: Int
}

/// The layouts that drop out of the notch while a window is dragged to the
/// top of the screen. It never takes the mouse: the drag belongs to the
/// window's app, so the drag tap reports where the pointer is and the
/// picker works out the tile under it from the same geometry it draws.
final class WindowDropPicker: ObservableObject {
    @Published private(set) var shown = false
    @Published private(set) var hovered: WindowDropHover?
    private(set) var topInset: CGFloat = 34
    private(set) var pick: WindowDropPick?
    private var panel: NSPanel?
    private var openFrame: CGRect?
    private var openScreen: CGRect?
    private var visibleFrame: CGRect = .zero
    private var generation = 0

    /// Follows the pointer of a window being moved, in AppKit screen
    /// coordinates. Any window being dragged brings the picker out of the
    /// notch of the screen it is over, and it stays for the whole drag.
    /// True while the pointer is over the picker, so edge snapping keeps
    /// out of its way there and only there.
    func follow(_ point: CGPoint) -> Bool {
        guard let screen = NSScreen.screens.first(where: {
            point.x >= $0.frame.minX && point.x <= $0.frame.maxX
                && point.y >= $0.frame.minY && point.y <= $0.frame.maxY
        }) else { return false }
        if openScreen != screen.frame { open(on: screen) }
        guard let frame = openFrame else { return false }
        hover(point, in: frame)
        return WindowDropPickerSupport.isOver(point, panelFrame: frame)
    }

    func close() {
        guard openFrame != nil else { return }
        openFrame = nil
        openScreen = nil
        pick = nil
        generation += 1
        let generation = generation
        withAnimation(.easeOut(duration: 0.12)) {
            shown = false
            hovered = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, generation == self.generation else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func open(on screen: NSScreen) {
        generation += 1
        topInset = WindowDropPickerSupport.topInset(screenFrame: screen.frame,
                                                    visibleFrame: screen.visibleFrame)
        visibleFrame = screen.visibleFrame
        let frame = WindowDropPickerSupport.panelFrame(screenFrame: screen.frame,
                                                       visibleFrame: screen.visibleFrame)
        openFrame = frame
        openScreen = screen.frame
        hovered = nil
        pick = nil
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        // One turn later, so the first frame is the folded one and the
        // picker visibly drops out of the notch.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.openFrame != nil else { return }
            withAnimation(AppAppearanceController.shared.motion.spring ?? .easeOut(duration: 0.12)) {
                self.shown = true
            }
        }
    }

    private func hover(_ point: CGPoint, in frame: CGRect) {
        let local = CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
        let hit = WindowDropPickerSupport.tile(at: local, topInset: topInset)
            .map { WindowDropHover(layout: $0.layout, tile: $0.tile) }
        guard hit != hovered else { return }
        withAnimation(.easeOut(duration: 0.1)) { hovered = hit }
        pick = hit.map {
            let action = WindowDropPickerSupport.layouts[$0.layout].tiles[$0.tile].action
            let rect = WindowLayoutGeometry.rect(for: action,
                                                 current: visibleFrame,
                                                 visibleFrame: visibleFrame,
                                                 windowGap: WindowLayoutGaps.windowGap,
                                                 screenGap: WindowLayoutGaps.screenGap)
            return WindowDropPick(action: action, frame: rect.integral, visibleFrame: visibleFrame)
        }
    }

    /// Offscreen renders only: the open picker with one tile under the pointer.
    static func snapshotView(topInset: CGFloat, hovered: WindowDropHover) -> some View {
        let picker = WindowDropPicker()
        picker.topInset = topInset
        picker.shown = true
        picker.hovered = hovered
        return WindowDropPickerView(picker: picker)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Over the notch and its hover window, and over the drop preview.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 5)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        let host = NSHostingView(rootView: WindowDropPickerView(picker: self))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}

private struct WindowDropPickerView: View {
    @ObservedObject var picker: WindowDropPicker

    var body: some View {
        let inset = picker.topInset
        let size = WindowDropPickerSupport.panelSize(topInset: inset)
        ZStack(alignment: .topLeading) {
            NotchShape(bottomRadius: 26, shoulder: 10)
                .fill(.black)
            ForEach(WindowDropPickerSupport.layouts.indices, id: \.self) { layout in
                card(layout, inset: inset)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .scaleEffect(x: picker.shown ? 1 : 0.4, y: picker.shown ? 1 : 0.2, anchor: .top)
        .opacity(picker.shown ? 1 : 0)
    }

    @ViewBuilder
    private func card(_ layout: Int, inset: CGFloat) -> some View {
        let rect = WindowDropPickerSupport.cardRect(layout, topInset: inset)
        ForEach(WindowDropPickerSupport.layouts[layout].tiles.indices, id: \.self) { tile in
            let tileRect = WindowDropPickerSupport.tileRect(layout: layout, tile: tile, topInset: inset)
            let on = picker.hovered == WindowDropHover(layout: layout, tile: tile)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(on ? Theme.accent : Color.white.opacity(0.1))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(.white.opacity(on ? 0.55 : 0.04), lineWidth: 1)
                }
                .frame(width: tileRect.width, height: tileRect.height)
                .offset(x: tileRect.minX, y: tileRect.minY)
        }
        Text(WindowDropPickerSupport.layouts[layout].title)
            .font(.nex(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(picker.hovered?.layout == layout ? 0.95 : 0.5))
            .lineLimit(1)
            .frame(width: rect.width)
            .offset(x: rect.minX, y: rect.maxY + 7)
    }
}
