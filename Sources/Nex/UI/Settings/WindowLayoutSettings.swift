
import SwiftUI

struct WindowLayoutSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.windowLayoutMenuBarItem) private var menuBarItem = true
    @AppStorage(DefaultsKey.windowSwipeEnabled) private var swipeEnabled = false
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = WindowLayoutService.shared
    @AppStorage(DefaultsKey.panelUtilityWindowLayout) private var showInPanel = true
    @AppStorage(DefaultsKey.windowLayoutShortcutsEnabled) private var shortcutsEnabled = true
    @AppStorage(DefaultsKey.windowDirectionalEnabled) private var directionalEnabled = false
    @AppStorage(DefaultsKey.windowDirectionalShortcut) private var directionalShortcutRaw = GlobalShortcut.windowDirectionalDefault.storageValue
    @AppStorage(DefaultsKey.windowEdgeSnapEnabled) private var edgeSnapEnabled = false
    @AppStorage(DefaultsKey.windowEdgeSnapDisabledZones) private var edgeSnapDisabledZones = ""
    @AppStorage(DefaultsKey.windowDropPicker) private var dropPicker = true
    @AppStorage(DefaultsKey.windowGestureEnabled) private var gestureEnabled = false
    @AppStorage(DefaultsKey.windowGestureModifiers) private var gestureModifiers = WindowGestureSupport.defaultModifierStorageValue
    @AppStorage(DefaultsKey.windowGestureRaiseWindow) private var gestureRaiseWindow = false
    @AppStorage(DefaultsKey.windowLayoutWindowGap) private var windowGap = 0
    @AppStorage(DefaultsKey.windowLayoutRepeatBehavior) private var repeatBehavior =
        WindowLayoutRepeatBehavior.fallback.rawValue
    @AppStorage(DefaultsKey.windowLayoutEdgeSnapDistance) private var edgeSnapDistance = 12.0
    @AppStorage(DefaultsKey.windowZoomAnimationDuration) private var zoomDuration =
        WindowMaximizer.zoomAnimationDuration
    @AppStorage(DefaultsKey.windowLayoutTodoEnabled) private var todoEnabled = false
    @AppStorage(DefaultsKey.windowLayoutTodoApp) private var todoApp = ""
    @AppStorage(DefaultsKey.windowLayoutTodoSide) private var todoSide =
        WindowLayoutTodoSide.right.rawValue
    @AppStorage(DefaultsKey.windowLayoutTodoWidth) private var todoWidth =
        WindowLayoutTodo.defaultFraction
    @AppStorage(DefaultsKey.windowLayoutScreenGap) private var screenGap = 0
    @State private var systemTilingEnabled = WindowEdgeSnapSupport.isSystemTilingEnabled
    // Same preference the Switcher page exposes next to Dock Preview; it is
    // mirrored here because it is a window-juggling behavior people look for
    // on this page too.
    @AppStorage(DefaultsKey.dockClickCycleWindows) private var dockClickCycleWindows = false

    private var text: WindowLayoutFeatureStrings {
        FeatureStrings.windowLayout(l10n.language)
    }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.windowLayout), subtitle: SettingsPageSubtitles.pageSubtitle(.windowLayout)) {
            NexSettingsGroup {
                NexToggleRow(title: text.showInPanel, icon: "rectangle.on.rectangle", subtitle: text.caption, isOn: $showInPanel)
                Label(text.permissionCaption, systemImage: "hand.raised")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !permissions.accessibility {
                NexSettingsGroup(l10n.s.permissionRequired) {
                    PermissionRow(kind: .accessibility)
                }
            }

            NexSettingsGroup(text.gestureSection) {
                NexToggleRow(title: "Layouts from the notch", icon: "rectangle.3.group",
                             subtitle: "Drag any window: five layouts drop out of the notch; let go on a tile.",
                             isOn: $dropPicker)
                    .onChange(of: dropPicker) { _, _ in
                        WindowLayoutService.shared.syncWithPreferences()
                    }
                NexToggleRow(title: text.edgeSnapEnable, icon: "rectangle.split.2x1", subtitle: text.edgeSnapCaption, isOn: $edgeSnapEnabled)
                    .onChange(of: edgeSnapEnabled) { _, _ in
                        WindowLayoutService.shared.syncWithPreferences()
                    }
                NexSettingsRow("How close to an edge counts", icon: "xmark.circle") {
                    Picker("", selection: $edgeSnapDistance) {
                        ForEach(WindowEdgeSnapSupport.distanceChoices, id: \.self) { distance in
                            Text("\(WindowEdgeSnapSupport.distanceTitle(distance)) · \(Int(distance)) pt")
                                .tag(Double(distance))
                        }
                    }
                        .labelsHidden()
                        .frame(width: 200)
                }
                WindowEdgeSnapZonePicker(disabledZonesStorage: $edgeSnapDisabledZones,
                                         text: text,
                                         resetTitle: l10n.s.shortcutReset)
                    .disabled(!edgeSnapEnabled)
                    .opacity(edgeSnapEnabled ? 1 : 0.45)
                    .onChange(of: edgeSnapDisabledZones) { _, _ in
                        WindowLayoutService.shared.syncWithPreferences()
                    }
                if systemTilingEnabled {
                    Label(text.edgeSnapSystemConflict, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    if edgeSnapEnabled {
                        NexSettingsNote(text.edgeSnapWaitingForSystem)
                    }
                    Button(text.edgeSnapOpenSystemSettings) {
                        NSWorkspace.shared.open(WindowEdgeSnapSupport.desktopAndDockSettingsURL)
                    }
                    .controlSize(.small)
                }
                Divider()
                NexToggleRow(title: text.gestureEnable, icon: "hand.draw", subtitle: text.gestureCaption, isOn: $gestureEnabled)
                    .onChange(of: gestureEnabled) { _, _ in
                        WindowLayoutService.shared.syncWithPreferences()
                    }
                if gestureEnabled {
                    WindowGestureModifierPicker(storageValue: $gestureModifiers,
                                                title: text.gestureModifiers)
                        .onChange(of: gestureModifiers) { _, _ in
                            WindowLayoutService.shared.syncWithPreferences()
                        }
                    WindowGestureHints(modifierStorage: gestureModifiers,
                                       moveText: text.gestureMove,
                                       resizeText: text.gestureResize)
                    NexSettingsNote(text.gestureResizeHint)
                    NexToggleRow(title: text.gestureRaiseWindow, icon: "macwindow", isOn: $gestureRaiseWindow)
                }
            }

            NexSettingsGroup("Title bar swipes") {
                NexToggleRow(title: "Swipe on title bars", icon: "hand.draw",
                             subtitle: "Two fingers across a window's title bar on the trackpad place it", isOn: $swipeEnabled)
                if swipeEnabled {
                    ForEach(WindowSwipeDirection.allCases, id: \.self) { direction in
                        WindowSwipeChoiceRow(direction: direction)
                    }
                }
            }
            .onChange(of: swipeEnabled) { _, _ in WindowSwipeService.shared.sync() }

            NexSettingsGroup("Window zoom") {
                NexSettingsRow("Zoom animation", icon: "wand.and.stars", subtitle: "How long a window takes to grow when its title bar is double-clicked.") {
                    Picker("", selection: $zoomDuration) {
                        ForEach(WindowMaximizer.zoomDurationChoices, id: \.self) { duration in
                            Text(WindowMaximizer.zoomDurationTitle(duration)).tag(duration)
                        }
                    }
                        .labelsHidden()
                        .frame(width: 200)
                }
            }

            NexSettingsGroup("Todo mode") {
                NexToggleRow(title: "Keep one app beside everything else", icon: "app", isOn: $todoEnabled)
                    .onChange(of: todoEnabled) { _, _ in service.applyTodoPlacement() }
                AppBundleList(title: "The todo app",
                              caption: "It keeps the strip; every other window is placed in what is left.",
                              addTitle: todoApp.isEmpty ? "Choose an app…" : "Choose another app…",
                              removeLabel: "Remove",
                              bundleIDs: todoApp.isEmpty ? [] : [todoApp],
                              onAdd: { todoApp = $0; service.applyTodoPlacement() },
                              onRemove: { _ in todoApp = "" })
                NexSettingsRow("The strip sits on the", icon: "slider.horizontal.3") {
                    Picker("", selection: $todoSide) {
                        ForEach(WindowLayoutTodoSide.allCases) { side in
                            Text(side.title).tag(side.rawValue)
                        }
                    }
                        .labelsHidden()
                        .frame(width: 200)
                    .onChange(of: todoSide) { _, _ in service.applyTodoPlacement() }
                }
                NexSettingsRow("And takes", icon: "slider.horizontal.3", subtitle: "Rectangle's todo mode: a list or a notes window down one side, all day, with every layout placed in the rest of the screen.") {
                    Picker("", selection: $todoWidth) {
                        ForEach([0.15, 0.2, 0.25, 0.3, 0.33, 0.4, 0.5], id: \.self) { fraction in
                            Text("\(Int((fraction * 100).rounded()))% of the screen").tag(fraction)
                        }
                    }
                        .labelsHidden()
                        .frame(width: 200)
                    .onChange(of: todoWidth) { _, _ in service.applyTodoPlacement() }
                }
            }

            NexSettingsGroup("Ignored apps") {
                WindowLayoutIgnoredAppsList()
            }

            NexSettingsGroup("Pressing a shortcut again") {
                NexSettingsRow("The same shortcut twice", icon: "keyboard") {
                    Picker("", selection: $repeatBehavior) {
                        ForEach(WindowLayoutRepeatBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior.rawValue)
                        }
                    }
                        .labelsHidden()
                        .frame(width: 200)
                }
                Text(WindowLayoutRepeatBehavior(rawValue: repeatBehavior)?.detail
                     ?? WindowLayoutRepeatBehavior.fallback.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            NexSettingsGroup(text.gapsSection) {
                gapPicker(text.windowGap, selection: $windowGap)
                gapPicker(text.screenGap, selection: $screenGap)
                NexSettingsNote(text.gapsCaption)
            }

            NexSettingsGroup(text.shortcuts) {
                NexToggleRow(title: text.shortcuts, icon: "keyboard", subtitle: text.shortcutsCaption, isOn: $shortcutsEnabled)
                    .onChange(of: shortcutsEnabled) { _, _ in
                        WindowLayoutService.shared.syncWithPreferences()
                    }
                if !service.failedShortcutActions.isEmpty {
                    NexSettingsNote(l10n.s.shortcutUnavailable, color: .orange)
                }
                Divider()
                Toggle(WindowDirectionalStrings.localized(l10n.language).title,
                       isOn: $directionalEnabled)
                    .onChange(of: directionalEnabled) { _, _ in service.syncWithPreferences() }
                NexSettingsNote(WindowDirectionalStrings.localized(l10n.language).caption)
                if directionalEnabled {
                    ShortcutRecorderButton(shortcut: directionalShortcut,
                                           // Editable without Accessibility,
                                           // like every other shortcut here.
                                           isEnabled: true,
                                           waitingTitle: l10n.s.shortcutPressKeys,
                                           invalidAction: {},
                                           captureAction: saveDirectionalShortcut)
                        .frame(width: 108)
                    if service.directionalShortcutRegistrationFailed {
                        NexSettingsNote(l10n.s.shortcutUnavailable, color: .orange)
                    }
                }
            }

            NexSettingsGroup {
                NexToggleRow(title: l10n.s.dockClickCycleWindows, icon: "cursorarrow.click", subtitle: l10n.s.dockClickCycleWindowsCaption, isOn: $dockClickCycleWindows)
                    .onChange(of: dockClickCycleWindows) { _, _ in
                        DockClickService.shared.syncWithPreferences()
                    }
            }

            NexSettingsGroup(text.halves) {
                actionRow(.leftHalf)
                actionRow(.rightHalf)
                actionRow(.topHalf)
                actionRow(.bottomHalf)
                actionRow(.centerHalf)
            }

            NexSettingsGroup(text.thirds) {
                actionRow(.leftThird)
                actionRow(.centerThird)
                actionRow(.rightThird)
                actionRow(.leftTwoThirds)
                actionRow(.centerTwoThirds)
                actionRow(.rightTwoThirds)
            }

            // ponytail: English only, like the rest of what this fork adds.
            NexSettingsGroup("Fourths") {
                actionRow(.firstFourth)
                actionRow(.secondFourth)
                actionRow(.thirdFourth)
                actionRow(.lastFourth)
                actionRow(.firstThreeFourths)
                actionRow(.lastThreeFourths)
            }

            NexSettingsGroup("Size and move") {
                actionRow(.maximizeHeight)
                actionRow(.larger)
                actionRow(.smaller)
                actionRow(.moveUp)
                actionRow(.moveDown)
                actionRow(.moveLeft)
                actionRow(.moveRight)
            }

            NexSettingsGroup(text.sixths) {
                actionRow(.topLeftSixth)
                actionRow(.topCenterSixth)
                actionRow(.topRightSixth)
                actionRow(.bottomLeftSixth)
                actionRow(.bottomCenterSixth)
                actionRow(.bottomRightSixth)
            }

            NexSettingsGroup(text.corners) {
                actionRow(.topLeft)
                actionRow(.topRight)
                actionRow(.bottomLeft)
                actionRow(.bottomRight)
            }

            NexSettingsGroup("Menu bar") {
                NexToggleRow(title: "Show a layout menu in the menu bar", icon: "menubar.rectangle", isOn: $menuBarItem)
                    .onChange(of: menuBarItem) { _, _ in service.syncWithPreferences() }
                Text("Every layout with its shortcut, your saved layouts, and a way to save the front window as one.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            WindowLayoutCustomSection()

            NexSettingsGroup(text.other) {
                actionRow(.maximize)
                actionRow(.marginMaximize)
                actionRow(.fullScreen)
                actionRow(.center)
                actionRow(.previousDisplay)
                actionRow(.nextDisplay)
                actionRow(.restore)
                if let message = resultMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(resultColor)
                }
            }
        }
        .onAppear { refreshSystemTilingState() }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSystemTilingState()
        }
    }

    private var directionalShortcut: GlobalShortcut {
        GlobalShortcut(storageValue: directionalShortcutRaw) ?? .windowDirectionalDefault
    }

    private func saveDirectionalShortcut(_ shortcut: GlobalShortcut) {
        guard service.directionalShortcutConflictTitle(shortcut) == nil else { return }
        directionalShortcutRaw = shortcut.storageValue
        service.syncWithPreferences()
    }

    /// The gaps take effect on the next placement — the engine reads them
    /// per apply — so the pickers need no service sync.
    private func gapPicker(_ title: String, selection: Binding<Int>) -> some View {
        NexSettingsRow(title, icon: "slider.horizontal.3") {
            Picker("", selection: selection) {
                ForEach(WindowLayoutGaps.presets, id: \.self) { value in
                    Text(gapPresetTitle(value)).tag(value)
                }
            }
                .labelsHidden()
                .frame(width: 200)
            .pickerStyle(.menu)
        }
    }

    private func gapPresetTitle(_ value: Int) -> String {
        let name: String
        switch value {
        case 0: return text.gapNone
        case 8: name = text.gapTiny
        case 16: name = text.gapSmall
        case 32: name = text.gapMedium
        case 64: name = text.gapLarge
        case 128: name = text.gapExtraLarge
        default: return "\(value) px"
        }
        return "\(name) (\(value) px)"
    }

    private func refreshSystemTilingState() {
        systemTilingEnabled = WindowEdgeSnapSupport.isSystemTilingEnabled
        WindowLayoutService.shared.syncWithPreferences()
    }

    /// One row per action: try-it button on the left, the action's global
    /// shortcut recorder inline on the right — every action is adjustable
    /// right where it lives, no separate shortcut list to hunt for.
    private func actionRow(_ action: WindowLayoutAction) -> some View {
        WindowLayoutActionRow(action: action,
                              title: title(for: action),
                              symbol: symbol(for: action),
                              applyEnabled: permissions.accessibility,
                              // Recording a shortcut is bookkeeping, not window
                              // moving: it needs no Accessibility. Gating it on
                              // the permission left a person who had not granted
                              // it yet unable to set anything up at all — the
                              // shortcut is registered the moment permission
                              // arrives. Only the button that moves a window now
                              // waits for it.
                              shortcutEnabled: shortcutsEnabled)
    }

    private func title(for action: WindowLayoutAction) -> String {
        action.title(text)
    }

    private func symbol(for action: WindowLayoutAction) -> String {
        switch action {
        case .leftHalf: return "rectangle.leftthird.inset.filled"
        case .rightHalf: return "rectangle.rightthird.inset.filled"
        case .topHalf: return "rectangle.topthird.inset.filled"
        case .bottomHalf: return "rectangle.bottomthird.inset.filled"
        case .centerHalf: return "rectangle.center.inset.filled"
        case .leftThird: return "rectangle.leftthird.inset.filled"
        case .centerThird: return "rectangle.center.inset.filled"
        case .rightThird: return "rectangle.rightthird.inset.filled"
        case .leftTwoThirds: return "rectangle.leadinghalf.filled"
        case .rightTwoThirds: return "rectangle.trailinghalf.filled"
        case .topLeftSixth: return "arrow.up.left"
        case .topCenterSixth: return "arrow.up"
        case .topRightSixth: return "arrow.up.right"
        case .bottomLeftSixth: return "arrow.down.left"
        case .bottomCenterSixth: return "arrow.down"
        case .bottomRightSixth: return "arrow.down.right"
        case .topLeft: return "arrow.up.left"
        case .topRight: return "arrow.up.right"
        case .bottomLeft: return "arrow.down.left"
        case .bottomRight: return "arrow.down.right"
        case .maximize: return "arrow.up.left.and.arrow.down.right"
        case .marginMaximize: return "rectangle.inset.filled"
        case .fullScreen: return "rectangle.fill"
        case .center: return "scope"
        case .previousDisplay: return "arrow.left.to.line"
        case .nextDisplay: return "arrow.right.to.line"
        case .restore: return "arrow.uturn.backward"
        case .centerTwoThirds, .firstFourth, .secondFourth, .thirdFourth, .lastFourth,
                .firstThreeFourths, .lastThreeFourths, .maximizeHeight, .larger, .smaller,
                .moveUp, .moveDown, .moveLeft, .moveRight:
            return action.symbolName
        }
    }

    private var resultMessage: String? {
        switch service.lastResult {
        case .success(let restored): return restored ? text.restored : text.done
        case .failure(.missingAccessibility): return text.missingPermission
        case .failure(.noWindow): return text.noWindow
        case .failure(.ignoredApp): return "That app is on the ignore list."
        case .failure(.noRestore): return text.noRestore
        case .failure(.failed): return text.failed
        case nil: return nil
        }
    }

    private var resultColor: Color {
        switch service.lastResult {
        case .success: return .green
        case .failure: return .orange
        case nil: return .secondary
        }
    }
}

private struct WindowLayoutActionRow: View {
    @ObservedObject private var l10n = L10n.shared
    let action: WindowLayoutAction
    let title: String
    let symbol: String
    let applyEnabled: Bool
    let shortcutEnabled: Bool
    @AppStorage private var rawValue: String
    @State private var errorText: String?
    @State private var isRecording = false

    init(action: WindowLayoutAction,
         title: String,
         symbol: String,
         applyEnabled: Bool,
         shortcutEnabled: Bool) {
        self.action = action
        self.title = title
        self.symbol = symbol
        self.applyEnabled = applyEnabled
        self.shortcutEnabled = shortcutEnabled
        _rawValue = AppStorage(
            wrappedValue: action.defaultShortcut?.storageValue
                ?? WindowLayoutAction.clearedShortcutStorageValue,
            action.shortcutKey
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    WindowLayoutService.shared.apply(action)
                } label: {
                    Label(title, systemImage: symbol)
                }
                .disabled(!applyEnabled)
                Spacer()
                ShortcutRecorderButton(shortcut: shortcut
                                           ?? action.defaultShortcut
                                           ?? .windowLayoutLeftDefault,
                                       isEnabled: shortcutEnabled,
                                       waitingTitle: l10n.s.shortcutPressKeys,
                                       emptyTitle: shortcut == nil ? l10n.s.shortcutNone : nil,
                                       clearAction: clear,
                                       notCapturedAction: { errorText = l10n.s.shortcutNotCaptured },
                                       recordingChanged: { recording in
                                           isRecording = recording
                                           if recording { errorText = nil }
                                       },
                                       invalidAction: { errorText = l10n.s.shortcutInvalid },
                                       captureAction: save)
                    .frame(width: 108)
                    .disabled(!shortcutEnabled)
                Button {
                    clear()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.nexPress)
                .disabled(!shortcutEnabled || shortcut == nil)
                .help(l10n.s.shortcutClear)
                .accessibilityLabel(l10n.s.shortcutClear)
                Button(l10n.s.shortcutReset) {
                    rawValue = action.defaultShortcut?.storageValue
                        ?? WindowLayoutAction.clearedShortcutStorageValue
                    errorText = nil
                    WindowLayoutService.shared.syncWithPreferences()
                }
                .disabled(!shortcutEnabled || shortcut == action.defaultShortcut)
            }
            if let errorText {
                NexSettingsNote(errorText, color: .orange)
            } else if isRecording {
                NexSettingsNote(ShortcutRecordingCaption.text(l10n.s, canClear: true))
            }
        }
        .onChange(of: l10n.language) { _, _ in errorText = nil }
    }

    private var shortcut: GlobalShortcut? {
        WindowLayoutAction.resolvedShortcut(storedValue: rawValue,
                                            defaultShortcut: action.defaultShortcut)
    }

    private func clear() {
        rawValue = WindowLayoutAction.clearedShortcutStorageValue
        errorText = nil
        WindowLayoutService.shared.syncWithPreferences()
    }

    private func save(_ shortcut: GlobalShortcut) {
        if let conflict = GlobalShortcutRole.conflict(for: shortcut, excluding: nil) {
            errorText = String(format: l10n.s.shortcutConflictFormat, conflict.title(l10n.s))
            return
        }
        if shortcut.conflictsWithSystemShortcut {
            errorText = String(format: l10n.s.shortcutConflictFormat, "macOS")
            return
        }
        if let conflict = WindowLayoutService.shared.shortcutConflictTitle(shortcut, excluding: action) {
            errorText = String(format: l10n.s.shortcutConflictFormat, conflict)
            return
        }
        rawValue = shortcut.storageValue
        errorText = nil
        WindowLayoutService.shared.syncWithPreferences()
    }
}

/// The person's own layouts: saved from the front window, each with a
/// shortcut of its own, gone with one click.
///
/// ponytail: English only, like the rest of what this fork adds.
struct WindowLayoutCustomSection: View {
    @ObservedObject private var service = WindowLayoutService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var newName = ""
    @State private var message: String?

    var body: some View {
        NexSettingsGroup("Your layouts") {
            ForEach(service.customLayouts) { layout in
                HStack(spacing: 8) {
                    Image(systemName: "star").foregroundStyle(.secondary).frame(width: 16)
                    Text(layout.name).lineLimit(1)
                    Spacer()
                    ShortcutRecorderButton(
                        shortcut: layout.savedShortcut ?? GlobalShortcut(keyCode: 0, modifiers: []),
                        isEnabled: true,
                        waitingTitle: l10n.s.shortcutPressKeys,
                        emptyTitle: "None",
                        clearAction: { service.setShortcut(nil, for: layout) },
                        notCapturedAction: { message = l10n.s.shortcutNotCaptured },
                        recordingChanged: { recording in if recording { message = nil; service.suspendShortcuts() } else { service.syncWithPreferences() } },
                        invalidAction: { message = l10n.s.shortcutInvalid },
                        captureAction: { candidate in
                            if let conflict = service.shortcutConflictTitle(candidate) {
                                message = String(format: l10n.s.shortcutConflictFormat, conflict); return
                            }
                            message = nil
                            service.setShortcut(candidate, for: layout)
                        }
                    )
                    .frame(width: 108)
                    Button { service.applyCustom(layout) } label: { Image(systemName: "play.fill") }
                        .buttonStyle(.borderless).help("Apply to the front window")
                    Button(role: .destructive) { service.removeCustom(layout) } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help("Delete")
                }
            }
            HStack(spacing: 8) {
                TextField("Name for the front window's layout", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                Button("Save current window", action: save)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("Place a window the way you like, name it, save. It comes back at the same spot on any screen.")
                .font(.caption).foregroundStyle(.secondary)
            if let message {
                Text(message).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func save() {
        if service.saveCurrentWindow(named: newName) {
            newName = ""
            message = nil
        } else {
            message = "Could not read the front window. Bring the window you want to the front, then save."
        }
    }
}

/// What one way of swiping across a title bar does.
private struct WindowSwipeChoiceRow: View {
    let direction: WindowSwipeDirection
    @AppStorage private var choice: String

    init(direction: WindowSwipeDirection) {
        self.direction = direction
        _choice = AppStorage(wrappedValue: direction.defaultAction, direction.key)
    }

    var body: some View {
        NexSettingsRow(direction.title, icon: "arrow.\(direction.rawValue)") {
            Picker("", selection: $choice) {
                ForEach(WindowSwipeSupport.choices, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden()
            .frame(width: 170)
        }
    }
}
