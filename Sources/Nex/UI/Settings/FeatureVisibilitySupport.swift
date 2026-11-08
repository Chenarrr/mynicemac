
import Combine
import Foundation

/// The Settings pages. Lives here (without SwiftUI) so the visibility rules
/// below and the unit tests can reason about pages without pulling UI in.
enum SettingsPage: Hashable {
    case general, features, layout
    // Tools
    case clipboard, files, screenshot, quickTools, textSnippets, downloader, media, urlCleaner
    // Windows
    case windowLayout, switcher, quickSwitch, quitting, commandBar, linkRouter
    // Input
    case mouse, keyboard, keyClick, selectionBar, dictation
    // Mac
    case displays, power, monitor, notch, edgeRail, wallpaper, desktop, worldClock, pet
    // Maintenance
    case cleaner, uninstaller, appUpdates, homebrew, passwords, killProcess
    // App; release notes and support open from About.
    case shortcuts, advanced, about, releaseNotes, support
}

/// Stable, non-localized identities for destinations inside shared Settings
/// pages. Raw values may be persisted or used by UI identifiers, so cases can
/// be added but should not be renamed.
enum SettingsSectionAnchor: String, CaseIterable, Hashable {
    case panelConfiguration
    case musicBlocking
    case keepAwake
    case brightness
    case extraBrightness
    case bluetoothSleep
    case scrollDirection
    case focusFollowsMouse
    case smoothScroll
    case mouseAcceleration
    case mouseNavigation
    case mouseButtonShortcuts
    case middleClick
    case mouseClickDebounce
    case switcher
    case dock
    case dockClick
    case finderCutPaste
    case finderRename
    case clipboardHistory
    case pastePlain
    case quickLauncher
    case quickToggles
    case screenshot
    case screenRecorder
    case colorPicker
    case screenOCR
    case micMute
    case cameraPreview
    case scratchpad
    case cleaningMode
    case soundOutputSwitcher
    case fanControl
    case shelf
    case autoQuit
    case quitProtection
    case keyRemap
    case superKey
    case keyDebounce
    case keySounds
    case batteryCare
    case wheel

    var page: SettingsPage {
        switch self {
        case .panelConfiguration, .musicBlocking: return .general
        case .keepAwake, .bluetoothSleep, .batteryCare: return .power
        case .brightness, .extraBrightness: return .displays
        case .scrollDirection, .focusFollowsMouse, .smoothScroll, .mouseAcceleration, .mouseNavigation, .mouseButtonShortcuts,
             .middleClick, .mouseClickDebounce:
            return .mouse
        case .switcher, .dock, .dockClick: return .switcher
        case .finderCutPaste, .finderRename, .shelf: return .files
        case .autoQuit, .quitProtection: return .quitting
        case .keyRemap, .superKey, .keyDebounce, .keySounds: return .keyboard
        case .wheel: return .layout
        case .clipboardHistory, .pastePlain: return .clipboard
        case .quickLauncher, .quickToggles, .micMute, .cameraPreview, .scratchpad, .cleaningMode:
            return .quickTools
        case .screenshot, .screenRecorder, .colorPicker, .screenOCR:
            return .screenshot
        case .soundOutputSwitcher: return .shortcuts
        case .fanControl: return .monitor
        }
    }
}

/// A feature's nearest configuration surface. The optional anchor distinguishes
/// a feature section on a shared page; nil means the page itself is the target.
struct FeatureSettingsDestination: Hashable {
    let page: SettingsPage
    let sectionAnchor: SettingsSectionAnchor?

    init(_ page: SettingsPage, sectionAnchor: SettingsSectionAnchor? = nil) {
        self.page = page
        self.sectionAnchor = sectionAnchor
    }

    var hasValidSectionAnchor: Bool {
        sectionAnchor == nil || sectionAnchor?.page == page
    }
}

struct SettingsDestinationRequest: Equatable {
    let id: UUID
    let destination: FeatureSettingsDestination
}

/// A one-shot request to reveal a specific feature's row inside the Features
/// hub, correlated with the destination request that carries it by sharing
/// the same request id.
struct SettingsFeatureTargetRequest: Equatable {
    let id: UUID
    let feature: AppFeature
}

/// Selects a Settings destination and publishes a fresh request identity even
/// when callers ask for the same page and anchor repeatedly.
final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()

    @Published var page: SettingsPage = .general
    @Published private(set) var destination = FeatureSettingsDestination(.general)
    @Published private(set) var requestID = UUID()
    @Published private(set) var pendingDestinationRequest: SettingsDestinationRequest?
    /// One-shot hint for the Features hub: which feature row to reveal once
    /// the requested page lands. Always set (to nil when no target is given)
    /// on every `request`, so a stale target from an earlier search can never
    /// leak into a later, unrelated navigation.
    @Published private(set) var pendingFeatureTarget: SettingsFeatureTargetRequest?
    /// One-shot hint for the Cleaner page's tool switcher, so a panel surface
    /// can land directly on a specific tool. Consumed and cleared on arrival.
    @Published var cleanerTool: String?

    private init() {}

    func request(_ destination: FeatureSettingsDestination, targetFeature: AppFeature? = nil) {
        let requestID = UUID()
        // The wheel is set up in Layout, on its own tab.
        if destination.sectionAnchor == .wheel { UserDefaults.standard.set("wheel", forKey: "layoutSettingsSurface") }
        self.destination = destination
        page = destination.page
        pendingDestinationRequest = SettingsDestinationRequest(id: requestID,
                                                               destination: destination)
        pendingFeatureTarget = targetFeature.map {
            SettingsFeatureTargetRequest(id: requestID, feature: $0)
        }
        self.requestID = requestID
    }

    /// Clears only the request a view actually handled. A newer request that
    /// arrived while the destination page was being installed must survive.
    func consumeDestinationRequest(id: UUID) {
        guard pendingDestinationRequest?.id == id else { return }
        pendingDestinationRequest = nil
    }

    /// Clears only the feature target a view actually revealed. Mirrors
    /// `consumeDestinationRequest`: a newer request that arrived while the
    /// Features hub was still laying out must survive.
    func consumeFeatureTarget(id: UUID) {
        guard pendingFeatureTarget?.id == id else { return }
        pendingFeatureTarget = nil
    }
}

extension AppFeature {
    /// The hub itself is the honest fallback for features without a separate
    /// configuration surface, but linking a row back to its current page would
    /// present a chevron that appears to do nothing.
    var hasNavigableSettingsDestination: Bool {
        settingsDestination.page != .features
    }

    /// Exhaustive by design: adding an AppFeature requires choosing its
    /// Settings destination before the project compiles.
    var settingsDestination: FeatureSettingsDestination {
        switch self {
        case .switcher: return FeatureSettingsDestination(.switcher, sectionAnchor: .switcher)
        case .dockPreview: return FeatureSettingsDestination(.switcher, sectionAnchor: .dock)
        case .dockClick: return FeatureSettingsDestination(.switcher, sectionAnchor: .dockClick)
        case .windowMaximizer:
            return FeatureSettingsDestination(.general, sectionAnchor: .panelConfiguration)
        case .windowLayout: return FeatureSettingsDestination(.windowLayout)
        case .autoQuit: return FeatureSettingsDestination(.quitting, sectionAnchor: .autoQuit)
        case .quitWindowProtection: return FeatureSettingsDestination(.quitting, sectionAnchor: .quitProtection)

        case .scrollInverter:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .scrollDirection)
        case .focusFollowsMouse:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .focusFollowsMouse)
        case .smoothScroll:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .smoothScroll)
        case .mouseAcceleration:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .mouseAcceleration)
        case .mouseNavigation:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .mouseNavigation)
        case .mouseButtonShortcuts:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .mouseButtonShortcuts)
        case .middleClick:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .middleClick)
        case .mouseClickDebounce:
            return FeatureSettingsDestination(.mouse, sectionAnchor: .mouseClickDebounce)
        case .keyboardDebounce: return FeatureSettingsDestination(.keyboard, sectionAnchor: .keyDebounce)
        case .keyRemap: return FeatureSettingsDestination(.keyboard, sectionAnchor: .keyRemap)
        case .textSnippets: return FeatureSettingsDestination(.textSnippets)
        case .superKey: return FeatureSettingsDestination(.keyboard, sectionAnchor: .superKey)

        case .clipboardHistory:
            return FeatureSettingsDestination(.clipboard, sectionAnchor: .clipboardHistory)
        case .pastePlain:
            return FeatureSettingsDestination(.clipboard, sectionAnchor: .pastePlain)
        case .finderCutPaste:
            return FeatureSettingsDestination(.files, sectionAnchor: .finderCutPaste)
        case .finderRename:
            return FeatureSettingsDestination(.files, sectionAnchor: .finderRename)
        case .shelf: return FeatureSettingsDestination(.files, sectionAnchor: .shelf)
        case .urlCleaner: return FeatureSettingsDestination(.urlCleaner)
        case .diskImageInstaller: return FeatureSettingsDestination(.features)
        // Accounts and options live in the panel section itself, so the hub
        // row has nowhere else to send you.
        case .claudeUsage: return FeatureSettingsDestination(.features)
        case .nexpad, .nexfold: return FeatureSettingsDestination(.desktop)
        case .nexwall: return FeatureSettingsDestination(.wallpaper)
        case .notch: return FeatureSettingsDestination(.notch)
        case .quickSwitch: return FeatureSettingsDestination(.quickSwitch)
        case .keySounds: return FeatureSettingsDestination(.keyboard, sectionAnchor: .keySounds)
        case .batteryCare: return FeatureSettingsDestination(.power, sectionAnchor: .batteryCare)
        case .edgeRail: return FeatureSettingsDestination(.edgeRail)
        case .dictation: return FeatureSettingsDestination(.dictation)
        case .pet: return FeatureSettingsDestination(.pet)
        case .worldClock: return FeatureSettingsDestination(.worldClock)
        case .keyClick: return FeatureSettingsDestination(.keyClick)
        case .downloader: return FeatureSettingsDestination(.downloader)
        case .linkRouter: return FeatureSettingsDestination(.linkRouter)
        case .selectionBar: return FeatureSettingsDestination(.selectionBar)

        case .mixer:
            return FeatureSettingsDestination(.general, sectionAnchor: .panelConfiguration)
        case .soundOutputSwitcher:
            return FeatureSettingsDestination(.shortcuts, sectionAnchor: .soundOutputSwitcher)
        case .micMute:
            return FeatureSettingsDestination(.quickTools, sectionAnchor: .micMute)
        case .musicBlock:
            return FeatureSettingsDestination(.general, sectionAnchor: .musicBlocking)

        case .keepAwake:
            return FeatureSettingsDestination(.power, sectionAnchor: .keepAwake)
        case .brightness:
            return FeatureSettingsDestination(.displays, sectionAnchor: .brightness)
        case .extraBrightness:
            return FeatureSettingsDestination(.displays, sectionAnchor: .extraBrightness)
        case .bluetoothSleep:
            return FeatureSettingsDestination(.power, sectionAnchor: .bluetoothSleep)

        case .quickLauncher:
            return FeatureSettingsDestination(.quickTools, sectionAnchor: .quickLauncher)
        case .quickToggles:
            return FeatureSettingsDestination(.quickTools, sectionAnchor: .quickToggles)
        case .colorPicker:
            return FeatureSettingsDestination(.screenshot, sectionAnchor: .colorPicker)
        case .screenOCR:
            return FeatureSettingsDestination(.screenshot, sectionAnchor: .screenOCR)
        case .cleaningMode:
            return FeatureSettingsDestination(.quickTools, sectionAnchor: .cleaningMode)
        case .mediaTools: return FeatureSettingsDestination(.media)
        case .cleaner: return FeatureSettingsDestination(.cleaner)
        case .uninstaller: return FeatureSettingsDestination(.uninstaller)
        case .killProcess: return FeatureSettingsDestination(.killProcess)
        case .passwords: return FeatureSettingsDestination(.passwords)
        case .homebrew: return FeatureSettingsDestination(.homebrew)
        case .appUpdates: return FeatureSettingsDestination(.appUpdates)
        case .screenshot:
            return FeatureSettingsDestination(.screenshot, sectionAnchor: .screenshot)
        case .cameraPreview:
            return FeatureSettingsDestination(.quickTools, sectionAnchor: .cameraPreview)
        case .radialMenu: return FeatureSettingsDestination(.layout, sectionAnchor: .wheel)
        case .scratchpad:
            return FeatureSettingsDestination(.quickTools, sectionAnchor: .scratchpad)
        case .commandBar: return FeatureSettingsDestination(.commandBar)
        case .screenRecorder:
            return FeatureSettingsDestination(.screenshot, sectionAnchor: .screenRecorder)

        case .monitorCPU, .monitorGPU, .monitorMemory, .monitorNetwork, .monitorDisk, .monitorPower:
            return FeatureSettingsDestination(.monitor)
        case .fanControl:
            return FeatureSettingsDestination(.monitor, sectionAnchor: .fanControl)
        }
    }
}

/// Which hub features keep each Settings page alive. A page with several
/// features only disappears when ALL of them are switched off in the hub.
enum FeatureVisibilitySupport {
    static let monitorFeatures: [AppFeature] = [
        .monitorCPU, .monitorGPU, .monitorMemory, .monitorNetwork, .monitorDisk, .monitorPower,
        .fanControl,
    ]

    /// Features gating a page; empty means the page is part of the app and
    /// always shows (General, Shortcuts, About and friends).
    static func features(for page: SettingsPage) -> [AppFeature] {
        switch page {
        case .power: return [.keepAwake, .bluetoothSleep, .batteryCare]
        case .monitor: return monitorFeatures
        case .displays: return []
        case .mouse: return [.scrollInverter, .focusFollowsMouse, .smoothScroll, .mouseAcceleration, .mouseNavigation, .mouseButtonShortcuts,
                             .middleClick, .mouseClickDebounce]
        case .switcher: return [.switcher, .dockPreview, .dockClick]
        case .windowLayout: return [.windowLayout]
        case .quitting: return [.autoQuit, .quitWindowProtection]
        // Image paste, an option of Finder cut and paste, sits on the Clipboard page too.
        case .clipboard: return [.clipboardHistory, .pastePlain, .finderCutPaste]
        case .files: return [.shelf, .finderCutPaste, .finderRename]
        case .media: return [.mediaTools]
        case .quickTools: return [.quickLauncher, .quickToggles, .micMute,
                                  .cameraPreview, .scratchpad, .cleaningMode]
        case .urlCleaner: return [.urlCleaner]
        case .cleaner: return [.cleaner]
        case .homebrew: return [.homebrew]
        case .appUpdates: return [.appUpdates]
        case .uninstaller: return [.uninstaller]
        case .killProcess: return [.killProcess]
        case .passwords: return [.passwords]
        case .keyboard: return [.keyRemap, .superKey, .keyboardDebounce, .keySounds]
        case .textSnippets: return [.textSnippets]
        case .screenshot: return [.screenshot, .screenRecorder, .screenOCR, .colorPicker]
        case .desktop: return [.nexpad, .nexfold]
        case .wallpaper: return [.nexwall]
        case .notch: return [.notch]
        case .pet: return [.pet]
        case .quickSwitch: return [.quickSwitch]
        case .edgeRail: return [.edgeRail]
        case .dictation: return [.dictation]
        case .worldClock: return [.worldClock]
        case .keyClick: return [.keyClick]
        case .downloader: return [.downloader]
        case .linkRouter: return [.linkRouter]
        case .selectionBar: return [.selectionBar]
        case .commandBar: return [.commandBar]
        case .general, .features, .shortcuts, .advanced, .about, .releaseNotes, .support, .layout:
            return []
        }
    }

    /// The one feature a page belongs to, when it belongs to exactly one.
    static func soleFeature(for page: SettingsPage) -> AppFeature? {
        let gate = features(for: page)
        return gate.count == 1 ? gate[0] : nil
    }

    static func isPageVisible(_ page: SettingsPage,
                              isAvailable: (AppFeature) -> Bool) -> Bool {
        let gate = features(for: page)
        return gate.isEmpty || gate.contains(where: isAvailable)
    }
}
