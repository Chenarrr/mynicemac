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
        Form {
            Section {
                Label("Not supported by Apple. Nexwall swaps one downloaded Aerial and "
                      + "keeps a backup.", systemImage: "exclamationmark.triangle.fill")
                    .font(.nexSans(12))
                    .foregroundStyle(NexwallStyle.muted)
            }

            if !service.isAvailable {
                Section("No Aerials found") {
                    Text("In System Settings → Wallpaper, pick any Aerial once so macOS "
                       + "downloads it.")
                        .font(.nexSans(12))
                        .foregroundStyle(NexwallStyle.muted)
                    Button("Open Wallpaper Settings") {
                        NSWorkspace.shared.open(
                            URL(string: "x-apple.systempreferences:"
                                + "com.apple.Wallpaper-Settings.extension")!)
                    }
                }
            } else {
                Section("Aerial to replace") {
                    Picker("Slot", selection: $slotID) {
                        Text("Choose…").tag(String?.none)
                        ForEach(service.entries) { entry in
                            Text(entry.name).tag(Optional(entry.id))
                        }
                    }
                    if let slot {
                        LabeledContent("Minimum length") {
                            Text("\(Int(slot.requiredDuration))s")
                                .font(.nexMono(11))
                        }
                        if service.isReplaced(slot) {
                            LabeledContent("Status") {
                                Tag(text: "replaced", tint: NexwallStyle.success)
                            }
                        }
                    }
                }

                Section("Video") {
                    Picker("Use", selection: $videoID) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(videos) { entry in
                            Text(entry.displayName).tag(Optional(entry.id))
                        }
                    }
                    .disabled(videos.isEmpty)

                    if videos.isEmpty {
                        Text("Add a video first.")
                            .font(.nexSans(12))
                            .foregroundStyle(NexwallStyle.muted)
                    }

                    if isWorking {
                        ProgressView(value: progress) {
                            Text("Rendering 4K · \(Int(progress * 100))%")
                                .font(.nexMono(10))
                        }
                    }

                    HStack {
                        Button("Apply") { confirming = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(slot == nil || videoID == nil || isWorking)
                        if let slot, service.isReplaced(slot) {
                            Button("Restore Original") { restore(slot) }
                                .disabled(isWorking)
                        }
                    }
                }

                if let error {
                    Section {
                        Text(error).font(.nexSans(12)).foregroundStyle(NexwallStyle.error)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .background(NexwallStyle.bg)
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
