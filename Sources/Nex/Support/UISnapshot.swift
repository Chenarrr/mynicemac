import AppKit
import SwiftUI

/// `Nex --snapshot <folder>` draws the main surfaces into PNGs, light and
/// dark, without touching the screen: a way to review the design without a
/// screen recording grant. Nothing is started, nothing is saved.
enum UISnapshot {
    static let isRunning = CommandLine.arguments.contains("--snapshot")

    static func runIfRequestedAndExit() {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--snapshot"), args.indices.contains(index + 1) else { return }
        let folder = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        MainActor.assumeIsolated {
            ClaudeUsageStore.shared.loadSnapshotPreview()
            if ProcessInfo.processInfo.environment["NEX_SNAPSHOT_NOTCH"] != nil {
                notchAudit(folder)
                exit(0)
            }
            for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                let dark = name == "dark"
                for section in PanelSectionID.allCases {
                    MenuPanelFocus.shared.focus(section)
                    render(AccentTinted { MenuPanelView() }, size: nil, dark: dark,
                           to: folder.appendingPathComponent("panel-\(section.rawValue)-\(name).png"))
                }
                // The panel with every feature removed, as "Uninstall all" leaves it.
                UserDefaults.standard.setVolatileDomain(
                    Dictionary(uniqueKeysWithValues: AppFeature.availabilityKeys.map { ($0, false) }),
                    forName: UserDefaults.argumentDomain)
                render(AccentTinted { MenuPanelView() }, size: nil, dark: dark,
                       to: folder.appendingPathComponent("panel-empty-\(name).png"))
                UserDefaults.standard.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
                render(ClaudePopoverView(), size: nil, dark: dark, to: folder.appendingPathComponent("claude-\(name).png"))
                for module in NotchModule.allCases {
                    if module == .agents { AgentBridge.shared.loadSnapshotPreview() }
                    NotchService.shared.loadSnapshotPreview(module: module, expanded: true)
                    render(NotchRootView().environmentObject(NotchService.shared), size: NotchMetrics.panelSize,
                           dark: true, to: folder.appendingPathComponent("notch-\(module.rawValue)-\(name).png"))
                }
                EdgeRailService.shared.loadSnapshotPreview()
                render(HStack(alignment: .top, spacing: 0) {
                    EdgeRailCallout().padding(.top, 10)
                    EdgeRailView()
                }.environmentObject(EdgeRailService.shared).environment(\.colorScheme, .dark), size: nil, dark: true,
                       to: folder.appendingPathComponent("edgerail-\(name).png"))
                QuickSwitchService.shared.loadSnapshotPreview()
                render(QuickSwitchView().environmentObject(QuickSwitchService.shared), size: NSSize(width: 380, height: 380),
                       dark: dark, to: folder.appendingPathComponent("quickswitch-\(name).png"))
                NotchService.shared.loadSnapshotPreview(module: .home, expanded: false)
                render(NotchRootView().environmentObject(NotchService.shared), size: NotchMetrics.panelSize,
                       dark: true, to: folder.appendingPathComponent("notch-closed-\(name).png"))
                render(AccentTinted { NotchSettings() }, size: NSSize(width: 820, height: 4200), dark: dark,
                       to: folder.appendingPathComponent("settings-notch-\(name).png"))
                render(AccentTinted { BatteryCareSettings() }, size: NSSize(width: 760, height: 820), dark: dark,
                       to: folder.appendingPathComponent("settings-battery-\(name).png"))
                render(AccentTinted { QuickSwitchSettings() }, size: NSSize(width: 760, height: 900), dark: dark,
                       to: folder.appendingPathComponent("settings-quickswitch-\(name).png"))
                render(AccentTinted { PipSettings() }, size: NSSize(width: 760, height: 1900), dark: dark,
                       to: folder.appendingPathComponent("settings-pip-\(name).png"))
                render(AccentTinted { KeySoundSettings() }, size: NSSize(width: 760, height: 700), dark: dark,
                       to: folder.appendingPathComponent("settings-keysounds-\(name).png"))
                render(HStack(spacing: 18) {
                    ForEach(PipMood.allCases) { mood in
                        VStack(spacing: 6) {
                            PipView(size: 56, mood: mood, frozenAt: 1.0)
                            Text(mood.rawValue).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.padding(24), size: nil, dark: dark, to: folder.appendingPathComponent("pip-\(name).png"))
                render(HStack(spacing: 22) {
                    ForEach(AppIconVariant.allCases) { AppIconTile(variant: $0, size: 128) }
                }.padding(28), size: nil, dark: dark, to: folder.appendingPathComponent("icons-\(name).png"))
                for variant in [AppIconVariant.standard, .pip] {
                    render(AppIconTile(variant: variant, size: 256, docked: true), size: nil, dark: dark,
                           to: folder.appendingPathComponent("icon-\(variant.rawValue)-\(name).png"))
                }
                // Frames of Pip moving, for the README's GIF: NEX_SNAPSHOT_PIP_FRAMES=1.
                if dark, ProcessInfo.processInfo.environment["NEX_SNAPSHOT_PIP_FRAMES"] != nil {
                    let frames = folder.appendingPathComponent("pip-frames", isDirectory: true)
                    try? FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
                    for index in 0..<60 {
                        render(HStack(spacing: 26) {
                            ForEach([PipMood.idle, .happy, .typing, .carrying, .charging, .snap, .sleepy]) { mood in
                                PipView(size: 64, mood: mood, frozenAt: 100 + Double(index) / 20)
                            }
                        }.padding(28), size: nil, dark: true,
                               to: frames.appendingPathComponent(String(format: "frame-%03d.png", locale: Locale(identifier: "en_US_POSIX"), index)))
                    }
                }
                render(AccentTinted { EdgeRailSettings() }, size: NSSize(width: 760, height: 1100), dark: dark,
                       to: folder.appendingPathComponent("settings-edgerail-\(name).png"))
                let pages: [(String, SettingsPage)] = [
                    ("general", .general), ("features", .features), ("energy", .energy), ("monitor", .monitor),
                    ("displays", .displays), ("mouse", .mouse), ("switcher", .switcher), ("keyDebounce", .keyDebounce),
                    ("keyRemap", .keyRemap), ("superKey", .superKey), ("passwords", .passwords), ("cutPaste", .cutPaste),
                    ("autoQuit", .autoQuit), ("quitProtection", .quitProtection), ("cleaner", .cleaner),
                    ("uninstaller", .uninstaller), ("urlCleaner", .urlCleaner), ("homebrew", .homebrew),
                    ("appUpdates", .appUpdates), ("media", .media), ("clipboard", .clipboard),
                    ("windowLayout", .windowLayout), ("shelf", .shelf), ("quickTools", .quickTools),
                    ("textSnippets", .textSnippets), ("screenshot", .screenshot), ("radialMenu", .radialMenu),
                    ("commandBar", .commandBar), ("killProcess", .killProcess), ("shortcuts", .shortcuts),
                    ("advanced", .advanced), ("about", .about), ("support", .support), ("desktop", .desktop),
                    ("notch", .notch), ("quickSwitch", .quickSwitch), ("keySounds", .keySounds),
                    ("batteryCare", .batteryCare), ("edgeRail", .edgeRail), ("layout", .layout), ("dictation", .dictation), ("pip", .pip),
                ]
                let only = ProcessInfo.processInfo.environment["NEX_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
                for (pageName, page) in pages where only?.contains(pageName) ?? (pageName == "general") {
                    SettingsRouter.shared.page = page
                    render(AccentTinted { SettingsView() }, size: NSSize(width: 980, height: 720), dark: dark,
                           to: folder.appendingPathComponent("page-\(pageName)-\(name).png"))
                }
            }
        }
        exit(0)
    }

    /// Lays the view out in an off-screen window, lets one run loop turn pass
    /// so lists and forms settle, then copies the window's backing store.
    @MainActor
    private static func render<V: View>(_ view: V, size: NSSize?, dark: Bool, to url: URL) {
        // Still frames: a live reading arriving mid-render must not be caught
        // half way through its transition.
        let host = NSHostingView(rootView: view.transaction { $0.disablesAnimations = true; $0.animation = nil })
        let fitting = size ?? host.fittingSize
        host.frame = NSRect(origin: .zero, size: NSSize(width: max(fitting.width, 1), height: max(fitting.height, 1)))
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = true
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = dark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.94, alpha: 1)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        for _ in 0..<6 { RunLoop.current.run(until: Date().addingTimeInterval(0.15)) }
        host.layoutSubtreeIfNeeded()
        // Always at 2x, whatever screen the offscreen window landed on.
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(host.bounds.width * 2), pixelsHigh: Int(host.bounds.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}
