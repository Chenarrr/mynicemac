import AppIntents

/// Shortcuts, Spotlight and Siri actions for the features people automate most.
/// An app can ship only one AppShortcutsProvider, so every feature's phrases
/// are listed here; the intents themselves live next to this file or, for
/// Nexwall, in its own directory.

struct IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

// MARK: Keep awake

struct StartKeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Keep Mac Awake"
    static let description = IntentDescription(
        "Stop the Mac from sleeping. Leave the duration at 0 to stay awake until you stop it.")

    @Parameter(title: "Minutes", default: 0)
    var minutes: Int

    @MainActor
    func perform() async throws -> some IntentResult {
        guard AppFeature.keepAwake.isAvailable else {
            throw IntentFailure(message: "Keep Awake is not installed in Nex.")
        }
        KeepAwakeManager.shared.activate(minutes: max(0, minutes))
        return .result()
    }
}

struct StopKeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Let Mac Sleep"
    static let description = IntentDescription("End the current keep-awake session.")

    @MainActor
    func perform() async throws -> some IntentResult {
        KeepAwakeManager.shared.deactivate(reason: .manual)
        return .result()
    }
}

struct KeepAwakeStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Is Mac Kept Awake"
    static let description = IntentDescription("Whether a keep-awake session is running.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: KeepAwakeManager.shared.isActive)
    }
}

// MARK: Focus filter

/// Appears in Settings › Focus › Add Filter. While the Focus is on, Nex keeps
/// the Mac awake; when it ends, Nex lets go, but only of a session the filter
/// itself started.
struct NexFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Nex"
    static let description = IntentDescription("Keep the Mac awake while this Focus is on.")

    @Parameter(title: "Keep Mac awake", default: false) var keepAwake: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Nex", subtitle: keepAwake ? "Keep Mac awake" : "No changes")
    }

    private static let startedKey = "focusFilterStartedKeepAwake"

    @MainActor
    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        let manager = KeepAwakeManager.shared
        if keepAwake {
            if !manager.isActive {
                manager.activate(minutes: 0)
                defaults.set(true, forKey: Self.startedKey)
            }
        } else if defaults.bool(forKey: Self.startedKey) {
            defaults.set(false, forKey: Self.startedKey)
            manager.deactivate(reason: .manual)
        }
        return .result()
    }
}

// MARK: Window layout

enum WindowLayoutChoice: String, AppEnum {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case leftThird, centerThird, rightThird
    case topLeft, topRight, bottomLeft, bottomRight
    case maximize, center, restore, previousDisplay, nextDisplay

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Window Layout"
    static let caseDisplayRepresentations: [WindowLayoutChoice: DisplayRepresentation] = [
        .leftHalf: "Left Half", .rightHalf: "Right Half",
        .topHalf: "Top Half", .bottomHalf: "Bottom Half",
        .leftThird: "Left Third", .centerThird: "Center Third", .rightThird: "Right Third",
        .topLeft: "Top Left", .topRight: "Top Right",
        .bottomLeft: "Bottom Left", .bottomRight: "Bottom Right",
        .maximize: "Maximize", .center: "Center", .restore: "Restore",
        .previousDisplay: "Previous Display", .nextDisplay: "Next Display",
    ]

    var action: WindowLayoutAction {
        WindowLayoutAction(rawValue: rawValue) ?? .maximize
    }
}

struct ArrangeWindowIntent: AppIntent {
    static let title: LocalizedStringResource = "Arrange Front Window"
    static let description = IntentDescription(
        "Move and resize the window in front. Needs Window Layout installed and Accessibility allowed.")

    @Parameter(title: "Layout") var layout: WindowLayoutChoice

    @MainActor
    func perform() async throws -> some IntentResult {
        guard AppFeature.windowLayout.isAvailable else {
            throw IntentFailure(message: "Window Layout is not installed in Nex.")
        }
        switch WindowLayoutService.shared.apply(layout.action) {
        case .success: return .result()
        case .failure(.missingAccessibility):
            throw IntentFailure(message: "Allow Nex in Privacy & Security › Accessibility.")
        case .failure(.noWindow): throw IntentFailure(message: "No window to arrange.")
        case .failure(.noRestore): throw IntentFailure(message: "Nothing to restore.")
        case .failure(.ignoredApp): throw IntentFailure(message: "That app is on Nex's ignore list.")
        case .failure(.failed): throw IntentFailure(message: "The window would not move.")
        }
    }
}

// MARK: Provider

struct NexShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartKeepAwakeIntent(),
                    phrases: ["Keep my Mac awake with \(.applicationName)",
                              "Start keep awake in \(.applicationName)"],
                    shortTitle: "Keep Awake",
                    systemImageName: "cup.and.saucer.fill")
        AppShortcut(intent: StopKeepAwakeIntent(),
                    phrases: ["Let my Mac sleep with \(.applicationName)"],
                    shortTitle: "Let Mac Sleep",
                    systemImageName: "moon.zzz.fill")
        AppShortcut(intent: ArrangeWindowIntent(),
                    phrases: ["Arrange a window with \(.applicationName)"],
                    shortTitle: "Arrange Window",
                    systemImageName: "rectangle.split.2x1")
        AppShortcut(intent: NextWallpaperIntent(),
                    phrases: ["Next wallpaper in \(.applicationName)"],
                    shortTitle: "Next Wallpaper",
                    systemImageName: "forward.end.fill")
    }
}

// MARK: Battery Care

struct SetChargeLimitIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Charge Limit"
    static let description = IntentDescription("Stop charging the battery at this percentage.")

    @Parameter(title: "Percent", default: 80, inclusiveRange: (20, 100))
    var percent: Int

    @MainActor
    func perform() async throws -> some IntentResult {
        guard AppFeature.batteryCare.isAvailable else {
            throw IntentFailure(message: "Battery Care is not installed in Nex.")
        }
        UserDefaults.standard.set(true, forKey: DefaultsKey.batteryCareEnabled)
        UserDefaults.standard.set(min(100, max(20, percent)), forKey: DefaultsKey.batteryCareLimit)
        BatteryCareService.shared.evaluate()
        return .result()
    }
}

struct TopUpBatteryIntent: AppIntent {
    static let title: LocalizedStringResource = "Top Up Battery"
    static let description = IntentDescription("Charge to 100% once, then go back to the limit.")

    @MainActor
    func perform() async throws -> some IntentResult {
        BatteryCareService.shared.topUpNow()
        return .result()
    }
}

struct BatteryChargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Battery Charge"
    static let description = IntentDescription("The battery's charge in percent.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> {
        .result(value: BatteryCareService.readBattery()?.percent ?? 0)
    }
}

// MARK: Displays

struct SetDisplayBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Display Brightness"
    static let description = IntentDescription("Set every display's brightness, external monitors included.")

    @Parameter(title: "Percent", default: 70, inclusiveRange: (0, 100))
    var percent: Int

    @MainActor
    func perform() async throws -> some IntentResult {
        guard AppFeature.brightness.isAvailable else {
            throw IntentFailure(message: "Displays is not installed in Nex.")
        }
        let service = BrightnessService.shared
        for display in service.displays where display.isActive && display.method != nil {
            service.setBrightness(Double(min(100, max(0, percent))) / 100, for: display.id, linked: false)
        }
        return .result()
    }
}
