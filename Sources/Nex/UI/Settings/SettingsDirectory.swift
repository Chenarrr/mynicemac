
import Foundation

/// One Settings page as the sidebar and the command bar present it.
struct SettingsDirectoryItem: Identifiable {
    let page: SettingsPage
    let title: String
    let icon: String
    /// Labels of options living inside the page, so a search finds a page by
    /// what it contains, in the user's language.
    var keywords: [String] = []
    /// Feature ownership for keyword rows on shared pages. `nil` means the
    /// setting belongs to the page itself and remains searchable whenever the
    /// page is visible.
    var keywordFeatures: [AppFeature?] = []
    var id: SettingsPage { page }

    init(page: SettingsPage, title: String, icon: String,
         keywords: [String] = [],
         featureKeywords: [(feature: AppFeature, titles: [String])] = []) {
        self.page = page
        self.title = title
        self.icon = icon
        self.keywords = keywords + featureKeywords.flatMap(\.titles)
        keywordFeatures = Array(repeating: nil, count: keywords.count)
            + featureKeywords.flatMap { entry in
                Array(repeating: Optional(entry.feature), count: entry.titles.count)
            }
    }
}

/// The single map of the Settings window: sections, pages, icons and search
/// keywords. The sidebar renders it; the command bar searches it. One list,
/// so a page added here is findable everywhere at once.
enum SettingsDirectory {
    /// Destination-aware rows for focused Settings search. The regular
    /// directory remains page-based so blank-query sidebar identity and
    /// command-bar behavior do not change.
    static func searchItems(_ s: Strings,
                            language: AppLanguage) -> [SettingsSearchItem] {
        let pageItems = sections(s, language: language).flatMap(\.items).map { item in
            SettingsSearchItem(id: .page(item.page),
                               destination: FeatureSettingsDestination(item.page),
                               title: item.title,
                               icon: item.icon,
                               keywords: item.keywords,
                               keywordFeatures: item.keywordFeatures)
        }
        let hub = FeatureStrings.hub(language)
        let featureItems = SettingsSearchSupport.featureItems(language: language) { feature in
            feature.hubTitle(s, hub: hub)
        }
        return SettingsSearchSupport.combinedItems(pageItems: pageItems,
                                                   featureItems: featureItems)
    }

    static func sections(_ s: Strings,
                         language: AppLanguage,
                         superKeySource: SuperKeySource = SuperKeyService.shared.source)
        -> [(title: String, items: [SettingsDirectoryItem])] {
        let categories = FeatureStrings.settingsCategories(language)
        let quitProtection = FeatureStrings.quitProtection(language)
        return [
            (categories.essentials, [
                SettingsDirectoryItem(page: .general, title: s.tabGeneral, icon: "gearshape",
                                       keywords: [s.launchAtLogin, s.languageLabel, s.showMenuBarIcon,
                                                  FeatureStrings.appearance(language).label,
                                                  FeatureStrings.appearance(language).dark],
                                       featureKeywords: [
                                        (.musicBlock, [s.musicBlockTitle, s.musicBlockSection]),
                                       ]),
                // Searching any feature name lands here even when the feature
                // is hidden, so the hub is always the way back.
                SettingsDirectoryItem(page: .features, title: FeatureStrings.hub(language).pageTitle,
                                       icon: "square.grid.2x2",
                                       featureKeywords: AppFeature.allCases.map {
                                        ($0, [$0.hubTitle(s, hub: FeatureStrings.hub(language))])
                                       }),
                // ponytail: English only, like the rest of what this fork adds.
                SettingsDirectoryItem(page: .pet, title: "Pet", icon: "face.smiling",
                                      keywords: ["pet", "robot", "friend", "sprocket", "bleep", "dot matrix", "character", "mascot", "buddy", "companion", "desktop"]),
                SettingsDirectoryItem(page: .layout, title: "Layout", icon: "rectangle.3.group",
                                      keywords: ["layout", "arrange", "order", "rings", "tabs", "panel", "notch",
                                                 "edge rail", "wheel", "click", "action", "customize"]),
            ]),
            // The Mac itself: its screens, its power and its sensors.
            (categories.hardware, [
                SettingsDirectoryItem(page: .displays, title: "Displays", icon: "display",
                                       keywords: ["Displays", "Resolution", "HiDPI", "Color profile", "Colour profile",
                                                  "Color profile", "Mirror", "Rotation", "Virtual display",
                                                  "Picture in Picture", "Automatic brightness", "Sharp text",
                                                  "Refresh rate", "Hz", "Notch", "Dim", "Darker", "Invert",
                                                  "Contrast", "Volume", "Input", "DDC", "Main display",
                                                  "Brightness together"]),
                SettingsDirectoryItem(page: .energy, title: s.tabEnergy, icon: "bolt.fill",
                                       featureKeywords: [
                                        (.keepAwake, [s.keepAwakeTitle, s.clamshellTitle,
                                                      s.defaultDurationLabel, s.showCountdown,
                                                      s.keepAwakeActiveIconLabel,
                                                      s.keepAwakeActiveIconCoffee,
                                                      s.keepAwakeActiveIconEye,
                                                      FeatureStrings.keepAwakeAutomation(language)
                                                        .externalDisplayToggle,
                                                      FeatureStrings.keepAwakeAutomation(language)
                                                        .powerToggle,
                                                      FeatureStrings.keepAwakeAutomation(language)
                                                        .pauseWhenLockedToggle,
                                                      FeatureStrings.keepAwakeDisplaySleep(language)
                                                        .allowDisplaySleep]),
                                        (.brightness, [FeatureStrings.brightness(language).pageTitle,
                                                       FeatureStrings.brightness(language).osdToggle]),
                                        (.extraBrightness, [s.extraBrightnessName]),
                                        (.bluetoothSleep, [FeatureStrings.bluetoothSleep(language).pageTitle,
                                                           FeatureStrings.bluetoothSleep(language).enable]),
                                       ]),
                SettingsDirectoryItem(page: .monitor, title: s.tabMonitor, icon: "chart.line.uptrend.xyaxis",
                                       keywords: [s.menuBarSpacingLabel, s.menuBarHideIconToggle],
                                       featureKeywords: [
                                        (.monitorMemory, [s.monitorMemoryPressureDot]),
                                        (.fanControl, [FeatureStrings.fanControl(language).menuBarTitle]),
                                       ]),
            ]),
            (categories.windows, [
                SettingsDirectoryItem(page: .windowLayout,
                                      title: FeatureStrings.windowLayout(language).title,
                                      icon: "rectangle.3.group",
                                      keywords: [s.dockClickCycleWindows,
                                                 FeatureStrings.windowLayout(language).edgeSnapEnable,
                                                 FeatureStrings.windowLayout(language).gestureEnable,
                                                 FeatureStrings.windowLayout(language).gestureResize]),
                SettingsDirectoryItem(page: .switcher, title: s.tabSwitcher, icon: "rectangle.on.rectangle",
                                       featureKeywords: [
                                        (.switcher, [s.switcherEnable, s.switcherWindowlessApps,
                                                     s.switcherShowShortcutHints,
                                                     FeatureStrings.switcherAppRules(language).listTitle,
                                                     FeatureStrings.switcherAppRules(language)
                                                        .showWithoutWindows,
                                                     FeatureStrings.switcherAppRules(language).windowsOnly,
                                                     FeatureStrings.switcherAppRules(language).hidden]),
                                        (.dockClick, [s.dockClickMinimize, s.dockClickHide,
                                                      s.dockClickCycleWindows]),
                                        (.dockPreview,
                                         [FeatureStrings.windowPreviewExclusions(language).listTitle]),
                                       ]),
                SettingsDirectoryItem(page: .autoQuit, title: s.autoQuitName, icon: "xmark.rectangle",
                                      keywords: [s.autoQuitEnable]),
                SettingsDirectoryItem(page: .quitProtection,
                                      title: quitProtection.name,
                                      icon: "shield.lefthalf.filled",
                                      keywords: [quitProtection.description, "⌘Q", "⌘W",
                                                 quitProtection.hold, quitProtection.doublePress,
                                                 quitProtection.extraModifier]),
            ]),
            // Mouse and keyboard, and what is typed with them.
            (categories.input, [
                SettingsDirectoryItem(page: .mouse, title: s.tabMouse, icon: "computermouse",
                                       featureKeywords: [
                                        (.scrollInverter, [s.invertMouseScroll, s.invertVerticalScroll,
                                                           s.invertHorizontalScroll]),
                                        (.middleClick, [s.middleClickTapPicker]),
                                        (.focusFollowsMouse, [s.focusFollowsMouseName,
                                                              s.focusFollowsMouseDelay]),
                                        (.smoothScroll, [s.smoothScrollName]),
                                        (.mouseAcceleration, [s.mouseAccelerationName]),
                                        (.mouseNavigation, [s.mouseNavigationEnable]),
                                        (.mouseButtonShortcuts,
                                         [FeatureStrings.mouseButtons(language).pageTitle,
                                          FeatureStrings.mouseButtons(language).sideWheelLeftName,
                                          FeatureStrings.mouseButtons(language).sideWheelRightName,
                                          FeatureStrings.mouseExceptions(language).listTitle]),
                                        (.mouseClickDebounce,
                                         [FeatureStrings.mouseClickDebounce(language).title,
                                          FeatureStrings.mouseClickDebounce(language).windowLabel,
                                          "debounce"]),
                                       ]),
                SettingsDirectoryItem(page: .keyDebounce, title: s.keyDebounceName, icon: "keyboard"),
                SettingsDirectoryItem(page: .keyRemap,
                                      title: FeatureStrings.keyRemap(language).pageTitle,
                                      icon: "keyboard.badge.ellipsis",
                                      keywords: [FeatureStrings.keyRemap(language).enable,
                                                 "remap", "karabiner"]),
                SettingsDirectoryItem(page: .superKey,
                                      title: FeatureStrings.superKey(language).pageTitle,
                                      icon: superKeySource.systemImage,
                                      keywords: SuperKeySource.allCases.map {
                                          FeatureStrings.superKey(language).sourceLabel($0)
                                      }),
                SettingsDirectoryItem(page: .textSnippets,
                                      title: FeatureStrings.snippets(language).pageTitle,
                                      icon: "text.append",
                                      keywords: [FeatureStrings.snippets(language).triggerLabel,
                                                 FeatureStrings.snippets(language).addButton]),
            ]),
            // The ways a person reaches something without leaving the keyboard
            // or the pointer.
            (categories.launchers, [
                SettingsDirectoryItem(page: .commandBar,
                                      title: FeatureStrings.commandBar(language).pageTitle,
                                      icon: "command",
                                      keywords: [FeatureStrings.commandBar(language).openButton,
                                                 FeatureStrings.commandBar(language).searchPlaceholder,
                                                 FeatureStrings.commandBar(language).appCenterTitle,
                                                 FeatureStrings.commandBar(language).appAliasLabel]),
                SettingsDirectoryItem(page: .radialMenu,
                                      title: FeatureStrings.radialMenu(language).pageTitle,
                                      icon: "circle.grid.cross",
                                      keywords: [FeatureStrings.radialMenu(language).addButton,
                                                 FeatureStrings.radialMenu(language).kindApp,
                                                 FeatureStrings.radialMenu(language).kindMedia,
                                                 FeatureStrings.radialMenu(language).kindSubmenu,
                                                 FeatureStrings.radialMenu(language).mouseTriggerRequirement]),
                SettingsDirectoryItem(page: .quickTools, title: s.quickToolsTab, icon: "wand.and.rays",
                                       featureKeywords: [
                                        (.quickLauncher, [s.launcherName]),
                                        (.micMute, [s.micMuteName, s.micMuteMenuBarToggle]),
                                        (.quickToggles, [FeatureStrings.quickToggles(language).pageTitle,
                                                         FeatureStrings.quickToggles(language)
                                                            .darkModeToDark,
                                                         FeatureStrings.quickToggles(language)
                                                            .emptyTrashTitle,
                                                         FeatureStrings.brightness(language)
                                                            .keyboardLight]),
                                        (.cameraPreview,
                                         [FeatureStrings.cameraPreview(language).pageTitle]),
                                        (.scratchpad, [FeatureStrings.scratchpad(language).pageTitle]),
                                        (.cleaningMode, [s.cleaningMenuItem, s.cleaningKeepScreenVisibleToggle]),
                                       ]),
                // ponytail: English only, like the rest of what this fork adds.
                SettingsDirectoryItem(page: .wallpaper, title: "Wallpaper", icon: "photo.artframe",
                                      keywords: ["wallpaper", "live", "video", "desktop picture", "lock screen",
                                                 "aerial", "background", "rotation"]),
                SettingsDirectoryItem(page: .desktop, title: "Desktop", icon: "macwindow.on.rectangle",
                                      keywords: ["Nexpad", "Nexfold", "app grid", "launchpad", "shortcut", "lid", "fold"]),
            ]),
            // The notch, the battery and the keyboard's voice: what replaced
            // a handful of single-purpose apps.
            // ponytail: English only, like the rest of what this fork adds.
            ("Notch & Power", [
                SettingsDirectoryItem(page: .edgeRail, title: "Edge Rail", icon: "sidebar.right",
                                      keywords: ["side bar", "edge", "rings", "gauges", "claude", "codex", "cpu", "limits"]),
                SettingsDirectoryItem(page: .batteryCare, title: "Battery Care", icon: "battery.75percent",
                                      keywords: ["charge limit", "battery", "80%", "discharge", "top up", "sailing", "heat"]),
                SettingsDirectoryItem(page: .selectionBar, title: "Selection Bar", icon: "text.cursor",
                                      keywords: ["selection", "selected text", "popup", "copy", "search", "look up", "translate", "text actions"]),
                SettingsDirectoryItem(page: .linkRouter, title: "Link Router", icon: "arrow.triangle.branch",
                                      keywords: ["browser", "default browser", "links", "open with", "chrome", "firefox", "safari", "rules"]),
                SettingsDirectoryItem(page: .keyClick, title: "Keyboard Clicking", icon: "keyboard.badge.eye",
                                      keywords: ["click", "keyboard", "hints", "vim", "no mouse", "labels", "accessibility", "home row"]),
                SettingsDirectoryItem(page: .downloader, title: "Downloader", icon: "arrow.down.circle",
                                      keywords: ["download", "video", "youtube", "save video", "audio", "mp3", "mp4", "yt-dlp"]),
                SettingsDirectoryItem(page: .worldClock, title: "World Clock", icon: "globe",
                                      keywords: ["world clock", "time zone", "timezone", "city", "meeting", "utc", "gmt"]),
                SettingsDirectoryItem(page: .dictation, title: "Dictation", icon: "waveform.and.mic",
                                      keywords: ["dictation", "voice", "speech", "speak", "talk", "wispr", "flow", "transcribe"]),
                SettingsDirectoryItem(page: .keySounds, title: "Typing Sounds", icon: "keyboard.fill",
                                      keywords: ["keyboard sound", "mechanical", "click", "typing", "switch"]),
                SettingsDirectoryItem(page: .quickSwitch, title: "Quick Switch", icon: "bolt.horizontal.fill",
                                      keywords: ["app switcher", "middle click", "right command", "letter", "switch apps"]),
                SettingsDirectoryItem(page: .notch, title: "Notch", icon: "rectangle.topthird.inset.filled",
                                      keywords: ["notch", "island", "live activity", "music", "calendar", "focus", "pomodoro", "shelf"]),
            ]),
            // Taking something off the screen, and carrying it somewhere.
            (categories.capture, [
                SettingsDirectoryItem(page: .screenshot,
                                       title: FeatureStrings.screenshot(language).screenCaptureTitle,
                                       icon: "camera.viewfinder",
                                       featureKeywords: SettingsSearchSupport
                                        .screenCaptureFeatureKeywords(s, language: language)),
                SettingsDirectoryItem(page: .clipboard, title: FeatureStrings.clipboard(language).title,
                                       icon: "doc.on.clipboard",
                                       featureKeywords: [
                                        (.clipboardHistory, [FeatureStrings.clipboard(language).limit,
                                                             FeatureStrings.clipboard(language).skipSensitive,
                                                             FeatureStrings.clipboard(language).pasteImageAsFile,
                                                             FeatureStrings.clipboard(language).autoClearEnable,
                                                             FeatureStrings.clipboard(language).autoClearOnSleep,
                                                             FeatureStrings.clipboard(language)
                                                                .autoClearOnDisplaySleep,
                                                             FeatureStrings.clipboard(language)
                                                                .autoClearOnScreenLock,
                                                             FeatureStrings.clipboardIgnoredApps(language)
                                                                .listTitle]),
                                       ]),
                SettingsDirectoryItem(page: .cutPaste,
                                       title: FeatureStrings.finderRename(language).pageTitle,
                                       icon: "filemenu.and.selection",
                                       featureKeywords: [
                                        (.finderCutPaste, [s.cutPasteEnable]),
                                        (.finderRename,
                                         [FeatureStrings.finderRename(language).enableLabel]),
                                       ]),
                SettingsDirectoryItem(page: .shelf, title: s.shelfName, icon: "tray.full",
                                      keywords: [s.shelfEnable, s.shelfEdgeToggle,
                                                 s.shelfClearOnClose]),
                SettingsDirectoryItem(page: .media, title: s.mediaName, icon: "photo.on.rectangle.angled",
                                      keywords: ["PDF", "GIF", "PNG", "JPEG", "convert", "resize", "watermark",
                                                 "rename", "profile", "fit", "fill", "crop",
                                                 s.mediaStartConvertPDF, s.ocrName]),
                SettingsDirectoryItem(page: .urlCleaner, title: s.urlCleanerName, icon: "link"),
            ]),
            // Everything about the apps installed on the Mac lives together:
            // what is out of date, what is junk and what should go.
            (categories.appManagement, [
                SettingsDirectoryItem(page: .appUpdates,
                                      title: FeatureStrings.appUpdates(language).pageTitle,
                                      icon: "arrow.down.app",
                                      keywords: [FeatureStrings.appUpdates(language).checkNow,
                                                 FeatureStrings.appUpdates(language).frequencyLabel,
                                                 FeatureStrings.appUpdates(language).appStoreBadge,
                                                 s.homebrewName]),
                SettingsDirectoryItem(page: .homebrew, title: s.homebrewName, icon: "shippingbox"),
                SettingsDirectoryItem(page: .cleaner, title: s.cleanerName, icon: "sparkles",
                                      keywords: [s.cleanerScheduleTitle,
                                                 FeatureStrings.whatsAppDownloads(language).title,
                                                 FeatureStrings.whatsAppDownloads(language).automatic,
                                                 FeatureStrings.whatsAppDownloads(language).fileTypes]),
                SettingsDirectoryItem(page: .uninstaller, title: s.uninstallerName, icon: "trash"),
                SettingsDirectoryItem(page: .passwords,
                                      title: FeatureStrings.passwords(language).pageTitle,
                                      icon: "key.fill",
                                      keywords: ["bitwarden", "vaultwarden", "vault", "login", "totp",
                                                 FeatureStrings.passwords(language).masterPasswordLabel]),
                SettingsDirectoryItem(page: .killProcess,
                                      title: FeatureStrings.killProcess(language).pageTitle,
                                      icon: "xmark.octagon",
                                      keywords: ["force quit", "process", "cpu", "memory", "kill"]),
            ]),
            (categories.app, [
                SettingsDirectoryItem(page: .shortcuts, title: s.shortcutsPageTitle, icon: "command",
                                      keywords: [s.hotkeyToggle]),
                SettingsDirectoryItem(page: .advanced, title: s.tabAdvanced, icon: "wrench.and.screwdriver"),
                SettingsDirectoryItem(page: .about, title: s.tabAbout, icon: "info.circle",
                                      keywords: [s.reviewIntro, s.reviewHighlights]),
                SettingsDirectoryItem(page: .releaseNotes, title: s.tabReleaseNotes, icon: "sparkles"),
                SettingsDirectoryItem(page: .support, title: s.tabSupport, icon: "heart.fill",
                                      keywords: [s.donateButton, s.supportIntroStarButton,
                                                 s.discordIntroJoinButton,
                                                 s.communityIntroFollowButton]),
            ]),

        ]
    }
}
