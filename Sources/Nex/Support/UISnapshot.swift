import AppKit
import SwiftUI

/// `Nex --snapshot <folder>` draws the main surfaces into PNGs, light and
/// dark, without touching the screen: a way to review the design without a
/// screen recording grant. Nothing is started, nothing is saved.
enum UISnapshot {
    static let isRunning = CommandLine.arguments.contains("--snapshot")

    static func runIfRequestedAndExit() {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--snapshot") else { return }
        guard args.indices.contains(index + 1), !args[index + 1].hasPrefix("--") else {
            fputs("Usage: Nex --snapshot <folder>\n", stderr)
            exit(64)
        }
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
                render(AccentTinted { PetSettings() }, size: NSSize(width: 760, height: 1900), dark: dark,
                       to: folder.appendingPathComponent("settings-pet-\(name).png"))
                render(AccentTinted { KeySoundSettings() }, size: NSSize(width: 760, height: 700), dark: dark,
                       to: folder.appendingPathComponent("settings-keysounds-\(name).png"))
                // Every friend in every mood, then every friend in every colourway.
                render(VStack(alignment: .leading, spacing: 10) {
                    ForEach(PetCharacter.allCases) { character in
                        HStack(spacing: 18) {
                            ForEach(PetMood.allCases) { mood in
                                VStack(spacing: 6) {
                                    PetView(size: 56, mood: mood, frozenAt: 1.0, character: character)
                                    Text(mood.rawValue).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }.padding(24), size: nil, dark: dark, to: folder.appendingPathComponent("pet-\(name).png"))
                render(VStack(alignment: .leading, spacing: 8) {
                    ForEach(PetCharacter.allCases) { character in
                        HStack(spacing: 14) {
                            ForEach(PetColorway.allCases) { colorway in
                                PetView(size: 52, mood: .idle, frozenAt: 1.0, character: character, colorway: colorway)
                            }
                        }
                    }
                }.padding(24), size: nil, dark: dark, to: folder.appendingPathComponent("pet-colours-\(name).png"))
                render(HStack(spacing: 22) {
                    ForEach(AppIconVariant.allCases) { AppIconTile(variant: $0, size: 128) }
                }.padding(28), size: nil, dark: dark, to: folder.appendingPathComponent("icons-\(name).png"))
                render(AppIconTile(variant: .standard, size: 256, docked: true), size: nil, dark: dark,
                       to: folder.appendingPathComponent("icon-standard-\(name).png"))
                // The Nex logo with each pet in it, for the README.
                for pet in PetCharacter.allCases {
                    render(AppIconTile(variant: .pet, size: 256, docked: true, pet: pet), size: nil, dark: dark,
                           to: folder.appendingPathComponent("icon-pet-\(pet.rawValue)-\(name).png"))
                }
                // Frames of each pet moving, six moods side by side, for its README
                // GIF: NEX_SNAPSHOT_PET_FRAMES=1 writes pet-frames/<pet>/frame-000.png….
                if dark, ProcessInfo.processInfo.environment["NEX_SNAPSHOT_PET_FRAMES"] != nil {
                    let moods: [PetMood] = [.idle, .happy, .typing, .dancing, .alert, .sleepy]
                    for pet in PetCharacter.allCases {
                        let frames = folder.appendingPathComponent("pet-frames/\(pet.rawValue)", isDirectory: true)
                        try? FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
                        for index in 0..<60 {
                            render(HStack(spacing: 26) {
                                ForEach(moods) { mood in
                                    PetView(size: 64, mood: mood, frozenAt: 100 + Double(index) / 20, character: pet)
                                }
                            }.padding(28), size: nil, dark: true,
                                   to: frames.appendingPathComponent(String(format: "frame-%03d.png", locale: Locale(identifier: "en_US_POSIX"), index)))
                        }
                    }
                }
                render(AccentTinted { EdgeRailSettings() }, size: NSSize(width: 760, height: 1100), dark: dark,
                       to: folder.appendingPathComponent("settings-edgerail-\(name).png"))
                render(DisplaysMenuView().frame(width: 380).nexDesign().background(Color(nsColor: .windowBackgroundColor)), size: nil, dark: dark,
                       to: folder.appendingPathComponent("displays-menu-\(name).png"))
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
                    ("advanced", .advanced), ("about", .about), ("support", .support), ("desktop", .desktop), ("wallpaper", .wallpaper),
                    ("notch", .notch), ("quickSwitch", .quickSwitch), ("keySounds", .keySounds),
                    ("batteryCare", .batteryCare), ("edgeRail", .edgeRail), ("layout", .layout), ("dictation", .dictation), ("pet", .pet), ("worldClock", .worldClock), ("selectionBar", .selectionBar), ("linkRouter", .linkRouter), ("keyClick", .keyClick), ("downloader", .downloader),
                ]
                let only = ProcessInfo.processInfo.environment["NEX_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
                for (pageName, page) in pages where only?.contains(pageName) ?? (pageName == "general") {
                    SettingsRouter.shared.page = page
                    render(AccentTinted { SettingsView() }, size: NSSize(width: 980, height: 720), dark: dark,
                           to: folder.appendingPathComponent("page-\(pageName)-\(name).png"))
                }
                // The pet drawn live beside the pet played as a loop: they must match.
                if only?.contains("piploop") == true {
                    render(HStack(spacing: 24) {
                        PetView(size: 17, mood: .working, frozenAt: 100)
                        PetView(size: 17, mood: .working, still: true)
                        PetView(size: 76, mood: .idle, frozenAt: 100)
                        PetView(size: 76, mood: .idle, still: true)
                    }.padding(20).background(Color.black), size: nil, dark: dark,
                           to: folder.appendingPathComponent("piploop-\(name).png"))
                }
                // The layouts a window dragged to the top drops onto.
                if only?.contains("droppicker") == true {
                    render(WindowDropPicker.snapshotView(topInset: 44, hovered: WindowDropHover(layout: 2, tile: 1))
                        .padding(20).background(Color(white: 0.25)), size: nil, dark: dark,
                           to: folder.appendingPathComponent("droppicker-\(name).png"))
                }
                // The first-run choice, as a clean install meets it.
                if only?.contains("onboarding") == true {
                    UserDefaults.standard.setVolatileDomain([DefaultsKey.hasOnboarded: false,
                                                             DefaultsKey.onboardingStep: 1],
                                                            forName: UserDefaults.argumentDomain)
                    render(AccentTinted { OnboardingView(onFinish: {}).background(Color(nsColor: .windowBackgroundColor)) },
                           size: NSSize(width: 540, height: 600),
                           dark: dark, to: folder.appendingPathComponent("onboarding-purpose-\(name).png"))
                    UserDefaults.standard.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
                }
            }
        }
        exit(0)
    }

    /// Every notch page at the smallest, default and largest sizes, Home with
    /// every card, and the closed notch with every activity and moment: the
    /// places words can collide. NEX_SNAPSHOT_NOTCH=1. Settings are swapped in
    /// a volatile domain, so nothing is saved.
    @MainActor
    private static func notchAudit(_ folder: URL) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let notch = NotchService.shared
        func use(_ values: [String: Any]) {
            UserDefaults.standard.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
        }
        func shot(_ name: String) {
            render(NotchRootView().environmentObject(notch), size: NotchMetrics.panelSize, dark: true,
                   to: folder.appendingPathComponent("\(name).png"))
        }
        // First, before any preview session makes Claude Code look busy.
        use([DefaultsKey.notchIdleLeft: RingGauge.battery.rawValue, DefaultsKey.notchIdleRight: RingGauge.cpu.rawValue])
        notch.loadSnapshotClosed(nil)
        shot("audit-closed-idle")
        let homes: [[NotchHomeCard]] = [[.media, .focus, .weather], [.media, .week, .weather, .focus],
                                        [.day, .todos, .battery, .rings]]
        for (label, width, height) in [("min", 520.0, 160.0), ("default", 640.0, 196.0), ("max", 900.0, 300.0)] {
            let base: [String: Any] = [DefaultsKey.notchWidth: width, DefaultsKey.notchHeight: height,
                                       DefaultsKey.notchHiddenModules: ""]
            for (index, cards) in homes.enumerated() {
                use(base.merging([DefaultsKey.notchHomeCards: NotchHomeCard.encode(cards)]) { $1 })
                notch.loadSnapshotPreview(module: .home, expanded: true)
                shot("audit-\(label)-home\(index)")
            }
            use(base)
            for module in NotchModule.allCases where module != .home {
                if module == .agents { AgentBridge.shared.loadSnapshotPreview() }
                notch.loadSnapshotPreview(module: module, expanded: true)
                shot("audit-\(label)-\(module.rawValue)")
            }
        }
        use([:])
        AgentBridge.shared.loadSnapshotPreview()
        let moments: [(String, NotchHUD)] = [
            ("volume", NotchHUD(kind: .volume, level: 0.6, title: "MacBook Air Speakers")),
            ("brightness", NotchHUD(kind: .brightness, level: 0.3, title: "Built-in Retina Display")),
            ("device", NotchHUD(kind: .note(symbol: "airpods.pro", warn: false), text: "AirPods Pro", battery: 82)),
            ("device-gone", NotchHUD(kind: .note(symbol: "airpods.pro", warn: false), muted: true, text: "AirPods Pro",
                                     detail: "Disconnected")),
            ("event", NotchHUD(kind: .note(symbol: "calendar", warn: false), text: "Quarterly planning with the design team")),
            ("claude", NotchHUD(kind: .note(symbol: "sparkle", warn: true), text: "Claude 92%")),
            ("built", NotchHUD(kind: .build(succeeded: false), text: "12 errors")),
            ("eyebreak", NotchHUD(kind: .eyeBreak, text: "Look away", until: Date().addingTimeInterval(20))),
        ]
        for (name, hud) in moments {
            notch.loadSnapshotClosed(nil, hud: hud)
            shot("audit-closed-\(name)")
        }
        for kind in NotchActivityKind.orderable {
            notch.loadSnapshotClosed(kind)
            shot("audit-closed-\(kind.rawValue)")
        }
        use([DefaultsKey.notchMusicRight: NotchMusicRight.title.rawValue])
        notch.loadSnapshotClosed(.music)
        shot("audit-closed-music-title")
        // The island, as a Mac whose camera sits in a cutout wears it.
        use([DefaultsKey.notchStyle: NotchStyle.island.rawValue])
        notch.loadSnapshotClosed(nil)
        shot("audit-island-idle")
        notch.loadSnapshotClosed(nil, hud: moments[0].1)
        shot("audit-island-volume")
        notch.loadSnapshotClosed(.music)
        shot("audit-island-music")
        notch.loadSnapshotPreview(module: .home, expanded: true)
        shot("audit-island-open")
        use([:])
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

/// `NEX_PET_BENCH=1 Nex --pet-bench`: what the pet costs to draw, in CPU
/// milliseconds per second, in each way the app hosts it. A small window at
/// the bottom left for a few seconds per setup, one line each, then quits.
/// Nothing is started, nothing is saved.
enum PetBench {
    static func runIfRequestedAndExit() {
        guard CommandLine.arguments.contains("--pet-bench") else { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let only = ProcessInfo.processInfo.environment["NEX_PET_ONLY"].flatMap(Int.init)
        MainActor.assumeIsolated { next(only ?? 0, only: only != nil) }
        app.run()
    }

    @MainActor private static var window: NSWindow?

    @MainActor private static let setups: [(name: String, size: NSSize, view: () -> AnyView)] = {
        func wing<Pet: View>(_ pet: Pet) -> AnyView {
            AnyView(HStack {
                pet
                Spacer()
                Text("Claude").font(.nex(size: 11, weight: .semibold)).foregroundStyle(.white)
            }
            .padding(.horizontal, 9)
            .frame(width: 600, height: 40)
            .background(Color.black))
        }
        return [
            ("nothing", NSSize(width: 40, height: 40), { AnyView(Color.black) }),
            ("alone, working, pointer still", NSSize(width: 40, height: 40),
             { AnyView(PetView(size: 17, mood: .working, still: true)) }),
            ("alone, working, pointer moving", NSSize(width: 40, height: 40),
             { AnyView(PetView(size: 17, mood: .working, still: false)) }),
            ("alone, dancing, pointer moving", NSSize(width: 40, height: 40),
             { AnyView(PetView(size: 17, mood: .dancing)) }),
            ("alone, dancing, pointer still", NSSize(width: 40, height: 40),
             { AnyView(PetView(size: 17, mood: .dancing, still: true)) }),
            ("desktop size, idle, pointer still", NSSize(width: 140, height: 140),
             { AnyView(PetView(size: 76, mood: .idle, still: true)) }),
            ("in a wide surface", NSSize(width: 600, height: 40),
             { wing(PetView(size: 17, mood: .working, still: true)) }),
            ("waveform playing", NSSize(width: 40, height: 40),
             { AnyView(NotchWaveform(playing: true).frame(width: 18, height: 12)) }),
        ]
    }()

    @MainActor private static func next(_ index: Int, only: Bool) {
        window?.orderOut(nil)
        window = nil
        guard setups.indices.contains(index) else { exit(0) }
        let setup = setups[index]
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 8, y: 8), size: setup.size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .floating
        // Fixed size, the way every surface hosts its content.
        let host = NSHostingView(rootView: setup.view())
        host.sizingOptions = []
        window.contentView = host
        window.orderFrontRegardless()
        self.window = window
        // A moment to settle, then six seconds measured.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let start = cpuSeconds()
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                let perSecond = (cpuSeconds() - start) / 6 * 1000
                print(String(format: "%6.1f ms/s  %@", locale: Locale(identifier: "en_US_POSIX"), perSecond, setup.name))
                fflush(stdout)
                if only { exit(0) }
                MainActor.assumeIsolated { next(index + 1, only: false) }
            }
        }
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }
}
