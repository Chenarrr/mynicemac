import AppKit
import ApplicationServices
import SwiftUI

/// Clicking with the keyboard: a shortcut puts a short label on everything
/// pressable in the window in front, typing a label presses it. Shift makes
/// it a right-click, Option only moves the pointer there, Esc lets go.
///
/// The window is read once per press of the shortcut, off the main thread,
/// with a depth cap and a time budget, so a huge window costs a fraction of
/// a second and a hung one costs nothing.
///
/// ponytail: English only, like the rest of the newest features.
@MainActor
final class KeyClickService {
    static let shared = KeyClickService()

    private let hotkey = QuickToolHotkey(id: 80)
    private var panel: KeyClickPanel?
    private var targets: [KeyClickTarget] = []
    private var typed = ""
    private var model = KeyClickModel()

    func sync() {
        let enabled = AppFeature.keyClick.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.keyClickEnabled)
        hotkey.onPress = { [weak self] in MainActor.assumeIsolated { self?.begin() } }
        hotkey.sync(enabled: enabled, shortcut: GlobalShortcut.saved(for: DefaultsKey.keyClickShortcut,
                                                                     fallback: .keyClickDefault))
        if !enabled { end() }
    }

    private func begin() {
        guard panel == nil, AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else { return }
        let pid = front.processIdentifier
        DispatchQueue.global(qos: .userInteractive).async {
            let found = KeyClickReader.read(pid: pid)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { KeyClickService.shared.show(found) }
            }
        }
    }

    private func show(_ found: [KeyClickTarget]) {
        guard !found.isEmpty else { NSSound.beep(); return }
        targets = found
        typed = ""
        let labels = KeyClickSupport.labels(count: found.count)
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        // The screen holding most of the targets carries the labels.
        let screen = NSScreen.screens.max { a, b in
            found.filter { a.frame.contains(Self.cocoaPoint($0.frame, mainHeight)) }.count
                < found.filter { b.frame.contains(Self.cocoaPoint($0.frame, mainHeight)) }.count
        } ?? NSScreen.main
        guard let screen else { return }
        let top = mainHeight - screen.frame.maxY
        model.items = found.enumerated().map { index, target in
            KeyClickModel.Item(label: labels[index],
                               point: CGPoint(x: target.frame.minX - screen.frame.minX, y: target.frame.minY - top))
        }
        model.typed = ""
        let panel = KeyClickPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: KeyClickOverlay(model: model).nexDesign())
        panel.onKey = { [weak self] event in self?.key(event) }
        // The labels never hold the keyboard: they leave the moment another
        // window takes it, and on their own if left alone.
        panel.onResign = { [weak self] in self?.end() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self, weak panel] in
            guard let panel, self?.panel === panel else { return }
            self?.end()
        }
        panel.setFrame(screen.frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    private func key(_ event: NSEvent) {
        if event.keyCode == 53 { return end() }                       // Esc
        if event.keyCode == 51 { typed = String(typed.dropLast()); model.typed = typed; return }   // Delete
        guard let letter = event.charactersIgnoringModifiers?.lowercased().first,
              KeyClickSupport.alphabet.contains(letter) else { return }
        typed.append(letter)
        let labels = model.items.map(\.label)
        let left = KeyClickSupport.remaining(labels, typed: typed)
        if left.isEmpty { typed = String(typed.dropLast()); NSSound.beep(); return }
        model.typed = typed
        guard left.count == 1, labels[left[0]] == typed else { return }
        let target = targets[left[0]]
        let flags = event.modifierFlags
        end()
        // A beat for the overlay to leave before the click lands under it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            KeyClickReader.act(on: target, right: flags.contains(.shift), moveOnly: flags.contains(.option))
        }
    }

    private func end() {
        let closing = panel
        panel = nil
        closing?.onResign = nil
        closing?.orderOut(nil)
        targets = []
        typed = ""
    }

    private static func cocoaPoint(_ frame: CGRect, _ mainHeight: CGFloat) -> CGPoint {
        CGPoint(x: frame.midX, y: mainHeight - frame.midY)
    }
}

/// One pressable thing, where it is (top-left screen coordinates).
struct KeyClickTarget {
    let element: AXUIElement
    let role: String
    let frame: CGRect
}

/// Reads the window in front and acts on a target. Safe off the main thread.
enum KeyClickReader {
    static func read(pid: pid_t) -> [KeyClickTarget] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let deadline = Date().addingTimeInterval(0.15)
        var found: [KeyClickTarget] = []
        var windowFrame = CGRect.infinite
        if let window = element(app, kAXFocusedWindowAttribute) {
            windowFrame = frame(of: window) ?? .infinite
            walk(window, depth: 0, deadline: deadline, into: &found)
        }
        if let menuBar = element(app, kAXMenuBarAttribute) {
            for item in children(menuBar) {
                if let frame = frame(of: item) { found.append(KeyClickTarget(element: item, role: "AXMenuBarItem", frame: frame)) }
            }
        }
        let kept = KeyClickSupport.keep(found.map(\.frame), within: windowFrame.union(menuBarFrame(found)))
        return kept.prefix(26 * 26).map { found[$0] }
    }

    private static func menuBarFrame(_ found: [KeyClickTarget]) -> CGRect {
        found.filter { $0.role == "AXMenuBarItem" }.map(\.frame).reduce(CGRect.null) { $0.union($1) }
    }

    private static func walk(_ node: AXUIElement, depth: Int, deadline: Date, into found: inout [KeyClickTarget]) {
        guard depth < 40, found.count < 800, Date() < deadline else { return }
        var values: CFArray?
        let attributes = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(node, attributes, AXCopyMultipleAttributeOptions(), &values) == .success,
              let list = values as? [AnyObject], list.count == 4 else { return }
        let role = list[0] as? String ?? ""
        if KeyClickSupport.pressableRoles.contains(role), let frame = rect(position: list[1], size: list[2]) {
            found.append(KeyClickTarget(element: node, role: role, frame: frame))
        }
        guard let kids = list[3] as? [AXUIElement] else { return }
        for child in kids { walk(child, depth: depth + 1, deadline: deadline, into: &found) }
    }

    static func act(on target: KeyClickTarget, right: Bool, moveOnly: Bool) {
        let centre = CGPoint(x: target.frame.midX, y: target.frame.midY)
        if moveOnly { CGWarpMouseCursorPosition(centre); return }
        if !right, !KeyClickSupport.needsClick(target.role),
           AXUIElementPerformAction(target.element, kAXPressAction as CFString) == .success { return }
        let down: CGEventType = right ? .rightMouseDown : .leftMouseDown
        let up: CGEventType = right ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = right ? .right : .left
        CGEvent(mouseEventSource: nil, mouseType: down, mouseCursorPosition: centre, mouseButton: button)?.post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: nil, mouseType: up, mouseCursorPosition: centre, mouseButton: button)?.post(tap: .cghidEventTap)
    }

    private static func element(_ node: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, attribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func children(_ node: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func frame(of node: AXUIElement) -> CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        AXUIElementCopyAttributeValue(node, kAXPositionAttribute as CFString, &position)
        AXUIElementCopyAttributeValue(node, kAXSizeAttribute as CFString, &size)
        return rect(position: position, size: size)
    }

    private static func rect(position: AnyObject?, size: AnyObject?) -> CGRect? {
        guard let position, let size, CFGetTypeID(position) == AXValueGetTypeID(),
              CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: point, size: extent)
    }
}

/// Takes the keyboard without bringing Nex forward.
final class KeyClickPanel: NSPanel {
    var onKey: ((NSEvent) -> Void)?
    var onResign: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) { onKey?(event) }
    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

final class KeyClickModel: ObservableObject {
    struct Item: Identifiable {
        let label: String
        let point: CGPoint
        var id: String { label }
    }
    @Published var items: [Item] = []
    @Published var typed = ""
}

/// The labels: small capsules at each target's corner; typed letters dim.
struct KeyClickOverlay: View {
    @ObservedObject var model: KeyClickModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(model.items.filter { $0.label.hasPrefix(model.typed) }) { item in
                HStack(spacing: 0) {
                    Text(model.typed).foregroundStyle(.white.opacity(0.45))
                    Text(String(item.label.dropFirst(model.typed.count))).foregroundStyle(.white)
                }
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .textCase(.uppercase)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.25)))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .offset(x: max(0, item.point.x - 4), y: max(0, item.point.y - 4))
            }
        }
        .ignoresSafeArea()
    }
}
