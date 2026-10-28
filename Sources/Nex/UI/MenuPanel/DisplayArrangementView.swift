import SwiftUI

/// Mirroring, the main display, and rotation for the displays that offer it.
///
/// ponytail: English only, like the rest of what this fork adds. The whole
/// block hides itself on a Mac with one display and no rotation to offer,
/// which is most Macs most of the time.
struct DisplayArrangementView: View {
    @ObservedObject private var service = DisplayArrangementService.shared

    /// Each monitor once: a sharpened monitor's HiDPI stand-in is the
    /// monitor itself here.
    private var displays: [DisplayArrangement] {
        service.displays.filter { !DisplaySharpModeSupport.isTwin($0.id) }
    }

    private var rotatable: [DisplayArrangement] {
        displays.filter { service.canRotate($0.id) }
    }

    private var isMirroring: Bool {
        displays.contains { $0.mirrorsDisplay.map { !DisplaySharpModeSupport.isTwin($0) } ?? false }
    }

    /// The display that carries a monitor's picture: its stand-in while
    /// sharpened, else the monitor.
    private func shown(_ display: DisplayArrangement) -> CGDirectDisplayID {
        display.mirrorsDisplay.flatMap { DisplaySharpModeSupport.isTwin($0) ? $0 : nil } ?? display.id
    }

    var body: some View {
        if displays.count > 1 || !rotatable.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if displays.count > 1 {
                    Toggle("Mirror displays", isOn: Binding(
                        get: { isMirroring },
                        set: { on in _ = on ? service.mirrorAll() : service.extendAll() }
                    ))
                    .toggleStyle(.nexSwitch)
                    .controlSize(.mini)
                    .font(.nex(size: 11))

                    Picker("Main display", selection: Binding(
                        get: { displays.first { shown($0) == CGMainDisplayID() }?.id ?? 0 },
                        set: { id in
                            guard let display = displays.first(where: { $0.id == id }) else { return }
                            service.makeMain(shown(display))
                        }
                    )) {
                        ForEach(displays) { display in
                            Text(display.name).tag(display.id)
                        }
                    }
                    .controlSize(.mini)
                    .font(.nex(size: 11))
                    .help("The menu bar moves to this display.")
                }

                ForEach(rotatable) { display in
                    Picker(displays.count > 1 ? "\(display.name) rotation" : "Rotation",
                           selection: Binding(
                               get: { display.rotation },
                               set: { service.rotate(display.id, to: $0) }
                           )) {
                        ForEach(DisplayRotationSupport.angles, id: \.self) { angle in
                            Text(angle == 0 ? "Standard" : "\(angle)°").tag(angle)
                        }
                    }
                    .controlSize(.mini)
                    .font(.nex(size: 11))
                }

                if let error = service.lastError {
                    Text(error).font(.nex(size: 10)).foregroundStyle(.orange)
                }
            }
            .onAppear { service.refresh() }
        }
    }
}
