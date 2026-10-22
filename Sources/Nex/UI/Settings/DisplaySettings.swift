import SwiftUI

/// Everything about the displays attached to this Mac, in one page: what each
/// one is running at, how it looks, how they are arranged, and the ones that
/// exist only in software.
///
/// The menu bar panel keeps the same controls for quick reach; this page is
/// where the whole picture fits at once.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DisplaySettings: View {
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var resolutions = DisplayResolutionService.shared
    @ObservedObject private var profiles = DisplayColorProfileService.shared
    @ObservedObject private var adjustments = DisplayAdjustmentsService.shared
    @ObservedObject private var arrangement = DisplayArrangementService.shared
    @ObservedObject private var virtualDisplays = VirtualDisplayService.shared
    @ObservedObject private var streams = DisplayStreamService.shared

    @State private var hiDPINotice: String?

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.displays), subtitle: SettingsPageSubtitles.pageSubtitle(.displays)) {
            if arrangement.displays.isEmpty {
                NexSettingsGroup {
                    Text("No displays found.").foregroundStyle(.secondary)
                }
            }

            ForEach(arrangement.displays) { display in
                NexSettingsGroup(display.name) {
                    resolutionPicker(display)
                    profilePicker(display)
                    adjustmentSliders(display)
                    if brightness.supportsAutoBrightness(display.id) {
                        Toggle("Adjust brightness automatically", isOn: Binding(
                            get: { brightness.autoBrightnessEnabled(display.id) },
                            set: { brightness.setAutoBrightness($0, for: display.id) }
                        ))
                        Text("The display follows its ambient light sensor.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if arrangement.canRotate(display.id) {
                        Picker("Rotation", selection: Binding(
                            get: { display.rotation },
                            set: { arrangement.rotate(display.id, to: $0) }
                        )) {
                            ForEach(DisplayRotationSupport.angles, id: \.self) { angle in
                                Text(angle == 0 ? "Standard" : "\(angle)°").tag(angle)
                            }
                        }
                    }
                    hiDPIRow(display)
                    Button(streams.isShowing(display.id)
                           ? "Close the live window"
                           : "Show this display in a window") {
                        streams.toggle(display.id, name: display.name)
                    }
                    Text("A floating window showing this display as it is now — handy for one you cannot see.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if !arrangement.displays.isEmpty {
                NexSettingsGroup("Arrangement") {
                    DisplayArrangementCanvas()
                    Text(arrangement.displays.count > 1
                         ? "Drag a display to where it sits on your desk. The bar marks the main display, with the menu bar."
                         : "Connect another display and drag them into place here.")
                        .font(.caption).foregroundStyle(.secondary)
                    if arrangement.displays.count > 1 {
                        Toggle("Mirror displays", isOn: Binding(
                            get: { arrangement.displays.contains { $0.mirrorsDisplay != nil } },
                            set: { on in _ = on ? arrangement.mirrorAll() : arrangement.extendAll() }
                        ))
                        Picker("Main display", selection: Binding(
                            get: { arrangement.displays.first(where: \.isMain)?.id ?? 0 },
                            set: { arrangement.makeMain($0) }
                        )) {
                            ForEach(arrangement.displays) { display in
                                Text(display.name).tag(display.id)
                            }
                        }
                        Text("The menu bar lives on the main display.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            NexSettingsGroup("Resolution list") {
                Toggle("Hide the sizes that are not HiDPI", isOn: Binding(
                    get: { resolutions.hiDPIOnly },
                    set: { resolutions.hiDPIOnly = $0 }
                ))
                .disabled(resolutions.showsEveryMode)
                Toggle("Show every mode the display reports", isOn: Binding(
                    get: { resolutions.showsEveryMode },
                    set: { resolutions.showsEveryMode = $0 }
                ))
                Text("Every mode includes the ones macOS marks unusable for the desktop. Some are sharp; some show nothing at all — switch back with the same list.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if VirtualDisplayService.isSupported {
                NexSettingsGroup("Virtual displays") {
                    VirtualDisplaysView()
                    Text("Displays that exist only in software: somewhere to park windows, a desktop for a Mac with no screen, or a surface to show in a window.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if let error = arrangement.lastError ?? profiles.lastError ?? streams.lastError {
                NexSettingsGroup {
                    Text(error).foregroundStyle(.orange)
                }
            }
        }
        .onAppear {
            brightness.refresh()
            resolutions.refresh()
            profiles.refresh()
            arrangement.refresh()
        }
    }

    @ViewBuilder
    private func resolutionPicker(_ display: DisplayArrangement) -> some View {
        let list = resolutions.resolutions[display.id] ?? []
        if list.count > 1 {
            Picker("Resolution", selection: Binding(
                get: { resolutions.current[display.id]?.id ?? "" },
                set: { id in
                    guard let choice = list.first(where: { $0.id == id }) else { return }
                    resolutions.apply(choice, to: display.id)
                }
            )) {
                ForEach(list) { resolution in
                    Text(resolution.isHiDPI ? resolution.label : "\(resolution.label) (not HiDPI)")
                        .tag(resolution.id)
                }
            }
        }
    }

    @ViewBuilder
    private func profilePicker(_ display: DisplayArrangement) -> some View {
        if !profiles.profiles.isEmpty {
            Picker("Colour profile", selection: Binding(
                get: { profiles.current[display.id]?.path ?? "" },
                set: { path in
                    guard let profile = profiles.profiles.first(where: { $0.id == path }) else { return }
                    profiles.apply(profile, to: display.id)
                }
            )) {
                if let current = profiles.current[display.id],
                   !profiles.profiles.contains(where: { $0.url == current }) {
                    Text(current.deletingPathExtension().lastPathComponent).tag(current.path)
                }
                ForEach(profiles.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }
        }
    }

    /// Contrast, gamma and warmth, through the display's gamma ramp.
    @ViewBuilder
    private func adjustmentSliders(_ display: DisplayArrangement) -> some View {
        let current = adjustments.adjustments(for: display.id)
        LabeledContent("Contrast") {
            Slider(value: binding(display.id, current, \.contrast), in: 0.5...1.5)
                .frame(width: 200)
        }
        LabeledContent("Gamma") {
            Slider(value: binding(display.id, current, \.gamma), in: 0.5...2)
                .frame(width: 200)
        }
        LabeledContent("Warmth") {
            Slider(value: binding(display.id, current, \.temperature), in: 2000...10000)
                .frame(width: 200)
        }
        if !current.isNeutral {
            Button("Back to neutral") { adjustments.reset(display.id) }
        }
    }

    @ViewBuilder
    private func hiDPIRow(_ display: DisplayArrangement) -> some View {
        if resolutions.canForceHiDPI(display.id) {
            if resolutions.hasHiDPIOverride(display.id) {
                Text("A HiDPI override is in place for this display. Restart for macOS to read it.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Force HiDPI on this display…") {
                    hiDPINotice = resolutions.forceHiDPI(on: display.id, name: display.name)
                        ? "Written. Restart the Mac for macOS to read it."
                        : "The override was not written."
                }
                Text("Writes a display override under /Library/Displays, which needs your password and a restart. For a monitor that hides its HiDPI sizes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let hiDPINotice {
                Text(hiDPINotice).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func binding(_ id: CGDirectDisplayID,
                         _ current: DisplayAdjustments,
                         _ keyPath: WritableKeyPath<DisplayAdjustments, Double>) -> Binding<Double> {
        Binding(
            get: { current[keyPath: keyPath] },
            set: { value in
                var updated = adjustments.adjustments(for: id)
                updated[keyPath: keyPath] = value
                adjustments.set(updated, for: id)
            }
        )
    }
}
