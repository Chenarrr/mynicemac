
import Foundation

/// One-click starting points for the Features hub. A preset is a shape, not a
/// prison: applying one installs and engages its features and uninstalls the
/// rest, but nothing is deleted — every feature keeps its settings and comes
/// back with one click, exactly like any hub install.
///
/// The first three are sizes (how much of Nex), the rest are made for a kind
/// of work. Both lists read in display order.
enum FeaturePreset: String, CaseIterable, Identifiable {
    case compact, essential, everything, windows, battery, developer, designer

    var id: String { rawValue }

    static let tiers: [FeaturePreset] = [.compact, .essential, .everything]
    static let purposes: [FeaturePreset] = [.windows, .battery, .developer, .designer]

    /// A clean install starts from the small Essential set before any feature
    /// binding runs. Updates keep every existing availability choice, and an
    /// interrupted setup keeps the selection already applied on its purpose
    /// step.
    static func prepareFirstRunAvailability(in defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: DefaultsKey.hasOnboarded),
              defaults.integer(forKey: DefaultsKey.onboardingStep) == 0
        else { return }
        let selected = FeaturePreset.essential.features
        for feature in AppFeature.allCases {
            defaults.set(selected.contains(feature), forKey: feature.availabilityKey)
        }
    }

    /// The features the preset keeps installed.
    var features: Set<AppFeature> {
        switch self {
        // The menu bar and its panel, nothing that moves on screen.
        case .compact:
            return [.keepAwake, .monitorCPU, .monitorMemory, .monitorPower]
        // What Nex is at heart, still without asking for a single permission.
        case .essential:
            return [.notch, .pip, .clipboardHistory, .shelf, .mixer, .keepAwake,
                    .monitorCPU, .monitorGPU, .monitorMemory,
                    .monitorNetwork, .monitorDisk, .monitorPower]
        // Installed is not switched on: each feature still waits on its own
        // toggle. Betas stay a choice of their own.
        case .everything:
            return Set(AppFeature.allCases.filter { !$0.isBeta })
        case .windows:
            return [.switcher, .windowLayout, .dockPreview, .dockClick, .windowMaximizer]
        case .battery:
            // The lean monitor: battery, memory pressure and the processor,
            // with nothing that listens to input events.
            return [.monitorCPU, .monitorMemory, .monitorPower]
        case .developer:
            return [.windowLayout, .clipboardHistory, .textSnippets, .commandBar, .scratchpad,
                    .homebrew, .killProcess, .urlCleaner, .keepAwake,
                    .monitorCPU, .monitorMemory, .monitorNetwork]
        case .designer:
            return [.windowLayout, .colorPicker, .screenOCR, .screenshot, .clipboardHistory,
                    .shelf, .nexwall, .brightness, .keepAwake]
        }
    }

    /// Enable keys switched on along with the install, so the preset's
    /// features actually work instead of arriving as more toggles to find.
    /// Presets whose features are on-demand need none.
    var enableKeys: [String] {
        switch self {
        case .compact, .essential, .everything, .battery, .developer, .designer:
            return []
        case .windows:
            return [DefaultsKey.switcherEnabled,
                    DefaultsKey.dockPreviewEnabled,
                    DefaultsKey.dockClickMinimize,
                    DefaultsKey.windowMaximizeEnabled]
        }
    }

    var symbolName: String {
        switch self {
        case .compact: return "circle.dotted"
        case .essential: return "star.fill"
        case .everything: return "square.grid.3x3.fill"
        case .windows: return "macwindow.on.rectangle"
        case .battery: return "battery.75percent"
        case .developer: return "terminal"
        case .designer: return "paintpalette"
        }
    }
}

/// The honest, curated cost label each feature earns in the hub: what the
/// feature keeps alive WHILE IT IS ON. Uninstalled features load nothing at
/// all, which is the hub's own promise. Static by design — pretending to
/// measure per-feature cost live would be theater.
enum FeatureEnergyProfile: String {
    /// Nothing at rest: on-demand tools, shortcut-driven actions and
    /// system-notification listeners.
    case idle
    /// A mouse event tap (scrolls, clicks or pointer moves).
    case mouse
    /// A pointer gesture that works with either a trackpad or mouse.
    case pointer
    /// A keyboard event tap.
    case keyboard
    /// Both input taps.
    case inputs
    /// Samples or polls on an interval while active or visible.
    case periodic
    /// Decodes video for as long as it is on — the heaviest thing here, and the
    /// one label that would be a lie if it were folded into `periodic`.
    case continuous
}

extension AppFeature {
    var energyProfile: FeatureEnergyProfile {
        switch self {
        case .scrollInverter, .focusFollowsMouse, .smoothScroll, .windowMaximizer, .middleClick,
             .mouseNavigation, .mouseButtonShortcuts, .mouseClickDebounce,
             .dockPreview, .dockClick, .shelf:
            return .mouse
        case .switcher, .keyboardDebounce, .keyRemap, .finderCutPaste, .finderRename, .superKey,
             .quitWindowProtection, .passwords:
            return .keyboard
        case .textSnippets, .autoQuit:
            return .inputs
        // A network poll on a slow timer, nothing kept alive between them.
        case .claudeUsage:
            return .periodic
        // One Carbon hotkey; the window and its scan only exist while open.
        case .nexpad:
            return .keyboard
        // A video decoder per display for as long as a wallpaper is moving.
        case .nexwall:
            return .continuous
        // The hinge sensor polled four times a second at rest; the screenshot
        // and the Metal pass only exist while the lid is actually moving.
        case .nexfold:
            return .periodic
        // Two tracking areas at rest; the Now Playing read runs every few
        // seconds only while a music activity can show.
        case .notch:
            return .periodic
        // A tap on the middle button and on modifier changes.
        case .quickSwitch:
            return .mouse
        // A listen-only key tap; the audio engine sleeps between bursts.
        case .keySounds:
            return .keyboard
        // The power source notification plus a one-minute temperature look.
        case .batteryCare:
            return .periodic
        // Two small windows; readings run only while the rings are out.
        // A key tap for right ⌃; the microphone runs only while it is held.
        case .dictation:
            return .keyboard
        case .edgeRail:
            return .periodic
        // Drawn while it is on screen, slower whenever it is calm.
        case .pip:
            return .periodic
        case .selectionBar:
            return .mouse
        case .linkRouter:
            return .idle
        case .keyClick, .downloader:
            return .idle
        // A minute tick only while its menu bar item shows.
        case .worldClock:
            return UserDefaults.standard.bool(forKey: DefaultsKey.worldClockMenuBar) ? .periodic : .idle
        case .windowLayout:
            let edgeSnapRuns = UserDefaults.standard.bool(forKey: DefaultsKey.windowEdgeSnapEnabled)
                && !WindowEdgeSnapZone.enabledZones(
                    from: UserDefaults.standard.string(
                        forKey: DefaultsKey.windowEdgeSnapDisabledZones)
                ).isEmpty
            return UserDefaults.standard.bool(forKey: DefaultsKey.windowGestureEnabled)
                || edgeSnapRuns
                || UserDefaults.standard.bool(forKey: DefaultsKey.windowDropPicker)
                || UserDefaults.standard.bool(forKey: DefaultsKey.windowSwipeEnabled)
                ? .pointer : .idle
        case .radialMenu:
            // With a side button configured the trigger is a mouse tap;
            // shortcut-only costs nothing at rest.
            return RadialMenuMouseTrigger.sanitized(
                UserDefaults.standard.string(forKey: DefaultsKey.radialMenuMouseButton)) == .off
                ? .idle : .mouse
        case .clipboardHistory, .urlCleaner, .extraBrightness,
             .monitorCPU, .monitorGPU, .monitorMemory,
             .monitorNetwork, .monitorDisk, .monitorPower:
            return .periodic
        case .mixer:
            return UserDefaults.standard.bool(forKey: DefaultsKey.preciseVolumeRollerEnabled)
                ? .keyboard : .idle
        case .mouseAcceleration, .pastePlain, .soundOutputSwitcher, .micMute,
             .musicBlock, .bluetoothSleep, .keepAwake, .brightness, .quickLauncher, .quickToggles, .colorPicker,
             .screenOCR, .cleaningMode, .mediaTools, .cleaner, .uninstaller, .homebrew, .screenshot,
             .cameraPreview, .scratchpad, .commandBar, .screenRecorder, .fanControl,
             .diskImageInstaller, .killProcess:
            return .idle
        case .appUpdates:
            // The list is on demand; only a background schedule keeps a timer.
            return AppUpdatesSupport.CheckFrequency.sanitized(
                UserDefaults.standard.string(forKey: DefaultsKey.appUpdatesCheckFrequency)) == .off
                ? .idle : .periodic
        }
    }
}
