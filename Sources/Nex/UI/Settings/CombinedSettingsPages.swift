import SwiftUI

// Pages made of several smaller ones, each drawn as a part with its own
// heading. A part whose feature is not installed is left out.
// ponytail: English only, like the rest of what this fork adds.

/// Settings › Files: the Shelf, cut and paste in the Finder, and renaming.
struct FilesSettings: View {
    var body: some View {
        NexSettingsPage(title: "Files", subtitle: "Shelf, cut & paste, rename") {
            if AppFeature.shelf.isAvailable { ShelfSettings().nexEmbedded().settingsSectionAnchor(.shelf) }
            if AppFeature.finderCutPaste.isAvailable || AppFeature.finderRename.isAvailable {
                CutPasteSettings().nexEmbedded()
            }
        }
    }
}

/// Settings › Quitting: quit with the last window, and hold ⌘Q.
struct QuittingSettings: View {
    var body: some View {
        NexSettingsPage(title: "Quitting", subtitle: "Auto quit and ⌘Q protection") {
            if AppFeature.autoQuit.isAvailable { AutoQuitSettings().nexEmbedded().settingsSectionAnchor(.autoQuit) }
            if AppFeature.quitWindowProtection.isAvailable {
                QuitProtectionSettings().nexEmbedded().settingsSectionAnchor(.quitProtection)
            }
        }
    }
}

/// Settings › Keyboard: remapping, the super key, debounce and typing sounds.
struct KeyboardSettings: View {
    var body: some View {
        NexSettingsPage(title: "Keyboard", subtitle: "Remap, super key, debounce, sounds") {
            if AppFeature.keyRemap.isAvailable { KeyRemapSettings().nexEmbedded().settingsSectionAnchor(.keyRemap) }
            if AppFeature.superKey.isAvailable { SuperKeySettings().nexEmbedded().settingsSectionAnchor(.superKey) }
            if AppFeature.keyboardDebounce.isAvailable {
                KeyboardDebounceSettings().nexEmbedded().settingsSectionAnchor(.keyDebounce)
            }
            if AppFeature.keySounds.isAvailable { KeySoundSettings().nexEmbedded().settingsSectionAnchor(.keySounds) }
        }
    }
}

/// Settings › Power: keeping the Mac awake, Bluetooth sleep and the charge limit.
struct PowerSettings: View {
    var body: some View {
        NexSettingsPage(title: "Power", subtitle: "Keep awake, battery, Bluetooth") {
            if AppFeature.keepAwake.isAvailable || AppFeature.bluetoothSleep.isAvailable {
                EnergySettings().nexEmbedded()
            }
            if AppFeature.batteryCare.isAvailable {
                BatteryCareSettings().nexEmbedded().settingsSectionAnchor(.batteryCare)
            }
        }
    }
}
