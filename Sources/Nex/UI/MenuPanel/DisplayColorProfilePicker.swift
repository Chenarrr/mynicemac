import SwiftUI

/// The display's colour profile, as the list of profiles installed on this
/// Mac. The same choice System Settings offers in Displays › Color.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DisplayColorProfilePicker: View {
    let displayID: CGDirectDisplayID
    @ObservedObject private var service = DisplayColorProfileService.shared

    var body: some View {
        if !service.profiles.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "swatchpalette")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Picker("Colour profile", selection: Binding(
                    get: { service.current[displayID]?.path ?? "" },
                    set: { path in
                        guard let profile = service.profiles.first(where: { $0.id == path }) else { return }
                        service.apply(profile, to: displayID)
                    }
                )) {
                    // The display's own factory profile is not in the
                    // installed list, so it needs a row of its own or the
                    // picker would show blank on a Mac nobody has changed.
                    if let current = service.current[displayID],
                       !service.profiles.contains(where: { $0.url == current }) {
                        Text(current.deletingPathExtension().lastPathComponent)
                            .tag(current.path)
                    }
                    ForEach(service.profiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                .labelsHidden()
                .controlSize(.mini)
                .font(.system(size: 10.5))
            }
            .onAppear { service.refresh() }
        }
    }
}
