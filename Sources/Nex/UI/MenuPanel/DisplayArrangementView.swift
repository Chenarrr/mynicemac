import SwiftUI

/// Mirroring, the main display, and rotation for the displays that offer it.
///
/// ponytail: English only, like the rest of what this fork adds. The whole
/// block hides itself on a Mac with one display and no rotation to offer,
/// which is most Macs most of the time.
struct DisplayArrangementView: View {
    @ObservedObject private var service = DisplayArrangementService.shared

    private var rotatable: [DisplayArrangement] {
        service.displays.filter { service.canRotate($0.id) }
    }

    private var isMirroring: Bool {
        service.displays.contains { $0.mirrorsDisplay != nil }
    }

    var body: some View {
        if service.displays.count > 1 || !rotatable.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if service.displays.count > 1 {
                    Toggle("Mirror displays", isOn: Binding(
                        get: { isMirroring },
                        set: { on in _ = on ? service.mirrorAll() : service.extendAll() }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 10.5))

                    Picker("Main display", selection: Binding(
                        get: { service.displays.first(where: \.isMain)?.id ?? 0 },
                        set: { service.makeMain($0) }
                    )) {
                        ForEach(service.displays) { display in
                            Text(display.name).tag(display.id)
                        }
                    }
                    .controlSize(.mini)
                    .font(.system(size: 10.5))
                    .help("The menu bar moves to this display.")
                }

                ForEach(rotatable) { display in
                    Picker(service.displays.count > 1 ? "\(display.name) rotation" : "Rotation",
                           selection: Binding(
                               get: { display.rotation },
                               set: { service.rotate(display.id, to: $0) }
                           )) {
                        ForEach(DisplayRotationSupport.angles, id: \.self) { angle in
                            Text(angle == 0 ? "Standard" : "\(angle)°").tag(angle)
                        }
                    }
                    .controlSize(.mini)
                    .font(.system(size: 10.5))
                }

                if let error = service.lastError {
                    Text(error).font(.system(size: 9)).foregroundStyle(.orange)
                }
            }
            .onAppear { service.refresh() }
        }
    }
}
