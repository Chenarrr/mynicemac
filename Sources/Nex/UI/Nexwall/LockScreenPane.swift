import SwiftUI

struct LockScreenPane: View {
    @Environment(AppModel.self) private var model

    @State private var service = LockScreenService()
    @State private var slotID: String?
    @State private var videoID: UUID?
    @State private var progress: Double = 0
    @State private var isWorking = false
    @State private var error: String?
    @State private var confirming = false

    private var slot: AerialEntry? { service.entries.first { $0.id == slotID } }

    /// Only videos make sense here — the lock screen plays an aerial, not a still.
    private var videos: [LibraryEntry] {
        model.library.entries.filter { $0.kind == .video }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            NexSettingsGroup {
                NexSettingsRow("A video on the lock screen", icon: "lock.display",
                               subtitle: "Not supported by Apple: Wallpaper swaps one downloaded Aerial for your "
                                   + "video and keeps Apple's original to put back.") {
                    EmptyView()
                }
            }

            if !service.isAvailable {
                NexSettingsGroup("No Aerials found") {
                    NexSettingsRow("Download one first", icon: "icloud.and.arrow.down",
                                   subtitle: "In System Settings › Wallpaper, pick any Aerial once so macOS "
                                       + "downloads it.") {
                        Button("Open") {
                            NSWorkspace.shared.open(
                                URL(string: "x-apple.systempreferences:"
                                    + "com.apple.Wallpaper-Settings.extension")!)
                        }
                    }
                }
            } else {
                NexSettingsGroup("Aerial to replace") {
                    NexSettingsRow("Aerial", icon: "sparkles.tv",
                                   subtitle: slot.map { "At least \(Int($0.requiredDuration)) s long"
                                       + (service.isReplaced($0) ? " · replaced" : "") }) {
                        Picker("", selection: $slotID) {
                            Text("Choose…").tag(String?.none)
                            ForEach(service.entries) { entry in
                                Text(entry.name).tag(Optional(entry.id))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                    }
                }

                NexSettingsGroup("Video") {
                    NexSettingsRow("Use", icon: "film",
                                   subtitle: videos.isEmpty ? "Add a video to the library first." : nil) {
                        Picker("", selection: $videoID) {
                            Text("Choose…").tag(UUID?.none)
                            ForEach(videos) { entry in
                                Text(entry.displayName).tag(Optional(entry.id))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                        .disabled(videos.isEmpty)
                    }
                    if isWorking {
                        NexSettingsRow("Rendering 4K", icon: "wand.and.stars",
                                       subtitle: "\(Int(progress * 100))%") {
                            ProgressView(value: progress).frame(width: 160)
                        }
                    }
                    NexSettingsRow("Apply", icon: "checkmark.circle") {
                        HStack {
                            if let slot, service.isReplaced(slot) {
                                Button("Restore Original") { restore(slot) }
                                    .disabled(isWorking)
                            }
                            Button("Apply") { confirming = true }
                                .buttonStyle(.borderedProminent)
                                .disabled(slot == nil || videoID == nil || isWorking)
                        }
                    }
                }

                if let error {
                    Text(error).font(.nex(size: 12)).foregroundStyle(.red)
                }
            }
        }
        .confirmationDialog("Replace this Aerial's video?", isPresented: $confirming) {
            Button("Replace") { apply() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Apple's original is backed up first.")
        }
        .onAppear {
            service.refresh()
            slotID = model.preferences.lockScreenEntryID ?? service.entries.first?.id
        }
    }

    private func apply() {
        guard let slot, let videoID, let entry = model.library.entry(videoID) else { return }
        isWorking = true
        progress = 0
        error = nil

        Task {
            do {
                try await service.install(source: entry.originalURL, into: slot) { value in
                    Task { @MainActor in progress = value }
                }
                model.setLockScreenSlot(slot.id)
            } catch {
                self.error = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func restore(_ slot: AerialEntry) {
        do {
            try service.restore(slot)
            if model.preferences.lockScreenEntryID == slot.id { model.setLockScreenSlot(nil) }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
