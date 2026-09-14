import SwiftUI

/// Displays that exist only in software: somewhere to park windows, a desktop
/// for a headless Mac, or the surface a Picture in Picture window shows.
///
/// ponytail: English only, and sizes from a short list rather than two number
/// fields. A person who wants 2560 × 1440 wants exactly that; nobody wants
/// 2561.
struct VirtualDisplaysView: View {
    @ObservedObject private var service = VirtualDisplayService.shared
    @State private var isAdding = false
    @State private var newName = ""
    @State private var newSize = "1920×1080"
    @State private var newHiDPI = true

    private static let sizes: [(label: String, width: Int, height: Int)] = [
        ("1280×800", 1280, 800),
        ("1920×1080", 1920, 1080),
        ("2560×1440", 2560, 1440),
        ("3840×2160", 3840, 2160),
    ]

    var body: some View {
        if VirtualDisplayService.isSupported {
            VStack(alignment: .leading, spacing: 6) {
                Text("VIRTUAL DISPLAYS")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)

                ForEach(service.specs) { spec in
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.on.rectangle")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(spec.name).font(.system(size: 10.5))
                        Text("\(spec.width)×\(spec.height)\(spec.hiDPI ? " HiDPI" : "")")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let id = service.liveDisplayIDs[spec.id] {
                            DisplayStreamButton(displayID: id, name: spec.name)
                        }
                        if !service.isLive(spec) {
                            Text("off").font(.system(size: 9)).foregroundStyle(.orange)
                        }
                        Button {
                            service.remove(spec)
                        } label: {
                            Image(systemName: "trash").font(.system(size: 9))
                        }
                        .buttonStyle(.plain)
                        .help("Remove this display")
                    }
                }

                if isAdding {
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Name", text: $newName)
                            .textFieldStyle(.roundedBorder).controlSize(.small)
                        Picker("Size", selection: $newSize) {
                            ForEach(Self.sizes, id: \.label) { size in
                                Text(size.label).tag(size.label)
                            }
                        }
                        .controlSize(.mini)
                        .font(.system(size: 10))
                        Toggle("HiDPI", isOn: $newHiDPI)
                            .toggleStyle(.switch).controlSize(.mini)
                            .font(.system(size: 10))
                        HStack {
                            Button("Add") { add() }.controlSize(.small)
                            Button("Cancel") { isAdding = false }.controlSize(.small)
                        }
                    }
                } else {
                    Button("Add a virtual display…") {
                        newName = "Virtual \(service.specs.count + 1)"
                        isAdding = true
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }

                if let error = service.lastError {
                    Text(error).font(.system(size: 9)).foregroundStyle(.orange)
                }
            }
        }
    }

    private func add() {
        guard let size = Self.sizes.first(where: { $0.label == newSize }) else { return }
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        service.add(VirtualDisplaySpec(name: name.isEmpty ? "Virtual display" : name,
                                       width: size.width,
                                       height: size.height,
                                       hiDPI: newHiDPI))
        isAdding = false
    }
}
