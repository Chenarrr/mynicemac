import SwiftUI

/// The panel's door into Nexwall: play or pause from the menu bar, see what
/// each display is doing, and open the library. Everything else — importing,
/// assigning, rules — lives in the window, where there is room for it.
///
/// ponytail: English only, like the rest of what this fork adds.
struct NexwallSection: View {
    @ObservedObject private var service = NexwallService.shared
    var collapsible = true

    var body: some View {
        PanelSection(.nexwall, title: "Nexwall", collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if let reason = service.blockedReason {
                    Text(reason)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let model = service.model {
                    controls(model)
                } else {
                    // The model is built when the feature is switched on; the
                    // panel can arrive a beat before the runtime has done that.
                    Text("Starting…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .panelCard()
            .onAppear { service.syncWithPreferences() }
        }
    }

    @ViewBuilder
    private func controls(_ model: AppModel) -> some View {
        HStack(spacing: 8) {
            Image(systemName: model.isEnabled
                  ? "play.rectangle.on.rectangle.fill"
                  : "play.rectangle.on.rectangle")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(model.isEnabled ? BrandMark.accent : .secondary)
                .frame(width: 16)
            Text(model.isEnabled ? "Playing" : "Paused")
                .font(.system(size: 11.5, weight: .medium))
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(get: { model.isEnabled },
                                     set: { model.setEnabled($0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .accessibilityLabel("Play wallpapers")
        }

        if !model.targets.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.targets, id: \.id) { target in
                    HStack(spacing: 6) {
                        Image(systemName: "display")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(target.name)
                            .font(.system(size: 10.5))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(model.statuses[target.id] ?? "—")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }

        if let error = model.lastError {
            Text(error)
                .font(.system(size: 10.5))
                .foregroundStyle(.red)
                .lineLimit(2)
        }

        Divider()

        Button {
            service.show()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 10.5, weight: .semibold))
                Text("Open Nexwall")
                    .font(.system(size: 11, weight: .medium))
                Spacer()
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Import wallpapers and choose one per display")
    }
}
