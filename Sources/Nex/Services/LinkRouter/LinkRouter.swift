import AppKit
import SwiftUI

/// Every web link, sent to the right browser. With Nex set as the default
/// browser, a link arrives here, has its tracking taken off when the URL
/// cleaner is on, and opens where the first matching rule says, or in the
/// browser that was the default before. Hold ⌥ to choose by hand.
///
/// A link is never dropped: with the feature removed, or nothing to match,
/// it still opens in the fallback.
///
/// ponytail: English only, like the rest of the newest features.
@MainActor
final class LinkRouter {
    static let shared = LinkRouter()

    private var picker: NSPanel?

    func open(_ url: URL, from source: String?) {
        var url = url
        let defaults = UserDefaults.standard
        if AppFeature.urlCleaner.isAvailable, defaults.bool(forKey: DefaultsKey.linkRouterCleans),
           let cleaned = URLCleanerService.shared.clean(url.absoluteString), let tidy = URL(string: cleaned.url) {
            url = tidy
        }
        let routing = AppFeature.linkRouter.isAvailable
        let match = routing ? LinkRouterSupport.browser(for: url, source: source, rules: LinkRouterSupport.load()) : nil
        if routing, NSEvent.modifierFlags.contains(.option)
            || (match == nil && defaults.bool(forKey: DefaultsKey.linkRouterAskWhenUnmatched)) {
            choose(url)
            return
        }
        open(url, in: match ?? Self.fallback)
    }

    func open(_ url: URL, in browser: String) {
        let target = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser)
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari")
        guard let target else { return }
        NSWorkspace.shared.open([url], withApplicationAt: target, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The browser links went to before Nex: the one saved when Nex took
    /// over, else today's default while that is not Nex, else the system's own.
    static var fallback: String {
        let saved = UserDefaults.standard.string(forKey: DefaultsKey.linkRouterFallback) ?? ""
        if !saved.isEmpty, saved != Bundle.main.bundleIdentifier { return saved }
        if let probe = URL(string: "https://example.com"),
           let current = NSWorkspace.shared.urlForApplication(toOpen: probe),
           let id = Bundle(url: current)?.bundleIdentifier, id != Bundle.main.bundleIdentifier {
            return id
        }
        return "com.apple.Safari"
    }

    /// Every app that opens web pages, Nex aside.
    static var browsers: [(id: String, name: String, url: URL)] {
        guard let probe = URL(string: "https://example.com") else { return [] }
        return NSWorkspace.shared.urlsForApplications(toOpen: probe).compactMap { url in
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier else { return nil }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return (id, name, url)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static var isDefault: Bool {
        guard let probe = URL(string: "https://example.com"),
              let current = NSWorkspace.shared.urlForApplication(toOpen: probe) else { return false }
        return Bundle(url: current)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    /// Makes Nex the default browser, keeping the one it replaces as the
    /// fallback. The system asks the person to confirm.
    func becomeDefault() {
        if !Self.isDefault, let probe = URL(string: "https://example.com"),
           let current = NSWorkspace.shared.urlForApplication(toOpen: probe),
           let id = Bundle(url: current)?.bundleIdentifier {
            UserDefaults.standard.set(id, forKey: DefaultsKey.linkRouterFallback)
        }
        for scheme in ["http", "https"] {
            NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme) { _ in }
        }
    }

    /// Hands links back to the fallback browser.
    func resignDefault() {
        guard let target = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.fallback) else { return }
        for scheme in ["http", "https"] {
            NSWorkspace.shared.setDefaultApplication(at: target, toOpenURLsWithScheme: scheme) { _ in }
        }
    }

    // MARK: - Choosing by hand

    private func choose(_ url: URL) {
        let browsers = Self.browsers
        guard !browsers.isEmpty else { return open(url, in: Self.fallback) }
        let panel = picker ?? makePanel()
        picker = panel
        let host = NSHostingView(rootView: LinkPickerView(url: url, browsers: browsers.map { ($0.id, $0.name, $0.url) }) {
            [weak self] id in
            self?.picker?.orderOut(nil)
            if let id { self?.open(url, in: id) }
        }.nexDesign())
        panel.contentView = host
        let size = host.fittingSize
        panel.setContentSize(size)
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) }?.visibleFrame ?? .zero
        panel.setFrameOrigin(CGPoint(x: min(max(pointer.x - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8),
                                     y: min(max(pointer.y - size.height / 2, screen.minY + 8), screen.maxY - size.height - 8)))
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = KeyablePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        return panel
    }
}

/// A borderless panel that takes the keyboard, for the number keys.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The browsers, one per row, numbered for the keyboard.
private struct LinkPickerView: View {
    let url: URL
    let browsers: [(id: String, name: String, url: URL)]
    let done: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(url.host ?? url.absoluteString)
                .font(.nex(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            ForEach(Array(browsers.prefix(9).enumerated()), id: \.offset) { index, browser in
                Button { done(browser.id) } label: {
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: browser.url.path))
                            .resizable().frame(width: 22, height: 22)
                        Text(browser.name).font(.nex(size: 13))
                        Spacer(minLength: 16)
                        Text("\(index + 1)").font(.nex(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.nexPress)
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
            }
            Button("") { done(nil) }.keyboardShortcut(.cancelAction).hidden().frame(height: 0)
        }
        .padding(8)
        .frame(minWidth: 240)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous))
    }
}
