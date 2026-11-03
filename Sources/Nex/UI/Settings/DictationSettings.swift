import Speech
import SwiftUI

/// Settings › Dictation.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DictationSettings: View {
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var dictation = DictationService.shared
    @AppStorage(DefaultsKey.dictationEnabled) private var enabled = false
    @AppStorage(DefaultsKey.dictationLanguage) private var language = ""
    @AppStorage(DefaultsKey.dictationWords) private var words = 0
    @AppStorage(DefaultsKey.dictationWordsToday) private var wordsToday = 0

    var body: some View {
        NexSettingsPage(title: "Dictation", subtitle: "Hold a key, speak, let go: your words are typed where the cursor is") {
            NexSettingsGroup {
                HStack(spacing: 16) {
                    if AppFeature.pet.isAvailable {
                        PetView(size: 44, mood: .listening, level: 0.5)
                    } else {
                        Image(systemName: "waveform.and.mic")
                            .font(.nex(size: 30, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 64, height: 64)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hold right ⌃ and talk").font(.nex(size: 15, weight: .semibold))
                        Text("Two quick taps listen hands-free until the next tap. Esc throws it away.")
                            .font(.nex(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
            }
            NexSettingsGroup("Dictation") {
                NexToggleRow(title: "Dictation", icon: "waveform.and.mic",
                             subtitle: dictation.problem ?? "Recognition runs on this Mac whenever the language allows it",
                             isOn: $enabled)
                NexSettingsRow("Language", icon: "globe") {
                    Picker("", selection: $language) {
                        Text("Same as the Mac").tag("")
                        Divider()
                        ForEach(Self.languages, id: \.identifier) { locale in
                            Text(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
                                .tag(locale.identifier)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }
                NexSettingsRow("Paste the last one again", icon: "arrow.uturn.backward",
                               subtitle: "If it landed in the wrong place") {
                    Button("Paste") { dictation.pasteLast() }
                }
            }
            NexSettingsGroup("So far") {
                HStack(spacing: 10) {
                    stat("\(wordsToday)", "words today")
                    stat("\(words)", "words in all")
                    stat("\(words / 40) min", "saved over typing")
                }
                .padding(12)
            }
            if !permissions.accessibility {
                NexSettingsGroup {
                    NexSettingsRow("Accessibility needed", icon: "exclamationmark.triangle.fill",
                                   subtitle: "Dictation hears right ⌃ and types for you through Accessibility.") {
                        Button("Open Settings") { Permissions.shared.openAccessibilitySettings() }
                    }
                }
            }
        }
        .onChange(of: enabled) { _, _ in dictation.syncWithPreferences() }
    }

    private static let languages: [Locale] = SFSpeechRecognizer.supportedLocales()
        .sorted { $0.identifier < $1.identifier }
        .map { $0 }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.nex(size: 18, weight: .bold).monospacedDigit())
            Text(label).font(.nex(size: 11)).foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}
