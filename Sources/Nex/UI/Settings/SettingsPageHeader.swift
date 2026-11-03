import SwiftUI

/// The large title and one-line subtitle every Settings page opens with.
/// Pages built on `NexSettingsPage` draw their own and are left alone.
///
/// ponytail: English subtitles, like the rest of what this fork adds; the
/// titles come from the localized directory.
/// A page's title block: its name and one line under it.
struct SettingsHero: View {
    let title: String
    let subtitle: String?
    @Environment(\.settingsPage) private var page

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.nex(size: 30, weight: .bold))
                    .contentTransition(.opacity)
                if let subtitle {
                    Text(subtitle)
                        .font(.nex(size: 14))
                        .foregroundStyle(.secondary)
                }
            }
            // A page that is one feature can take that feature out of Nex
            // right where it is set up. Its settings stay for its return.
            if let feature = page.flatMap(FeatureVisibilitySupport.soleFeature(for:)) {
                let hub = FeatureStrings.hub(L10n.shared.language)
                Spacer(minLength: 0)
                Button(hub.uninstallButton) {
                    FeatureRuntime.shared.setAvailable(feature, false)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 8)
                .help("Takes \(feature.hubTitle(L10n.shared.s, hub: hub)) out of Nex: it stops running and leaves "
                      + "every menu. Its settings stay for when you install it again.")
            }
        }
    }
}

private struct SettingsPageKey: EnvironmentKey {
    static let defaultValue: SettingsPage? = nil
}

extension EnvironmentValues {
    /// The Settings page on screen; nil anywhere else a page is drawn.
    var settingsPage: SettingsPage? {
        get { self[SettingsPageKey.self] }
        set { self[SettingsPageKey.self] = newValue }
    }
}

struct SettingsPageHeader: View {
    let title: String
    let subtitle: String?

    var body: some View {
        SettingsHero(title: title, subtitle: subtitle)
        .frame(maxWidth: 744, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
        // Lines up with the section titles of the grouped forms below.
        .padding(.horizontal, 38)
        .padding(.top, 18)
        .padding(.bottom, 2)
    }
}

enum SettingsPageSubtitles {
    /// The page's name exactly as the sidebar shows it, in the user's language.
    static func title(_ page: SettingsPage) -> String {
        let l10n = L10n.shared
        let source = SuperKeySource.sanitized(UserDefaults.standard.string(forKey: DefaultsKey.superKeySource))
        return SettingsDirectory.sections(l10n.s, language: l10n.language, superKeySource: source)
            .lazy.flatMap(\.items).first { $0.page == page }?.title ?? ""
    }

    /// Pages built on `NexSettingsPage`; every other page gets the shared
    /// header from the shell.
    static func drawsOwnHeader(_ page: SettingsPage) -> Bool {
        switch page {
        case .cleaner, .uninstaller, .homebrew, .media, .killProcess, .support: false
        default: true
        }
    }

    static func subtitle(for page: SettingsPage) -> String? {
        switch page {
        case .general: "Launch, language, appearance and the menu bar"
        case .features: "Install only what you use. Everything else stays out of the way"
        case .energy: "Keep the Mac awake, brightness and Bluetooth sleep"
        case .monitor: "What the system monitor shows and when it warns you"
        case .displays: "Resolution, brightness and color for every display"
        case .mouse: "Scrolling, buttons, acceleration and focus"
        case .switcher: "Switch apps and windows with previews"
        case .keyDebounce: "Ignore the double presses of a worn key"
        case .keyRemap: "Give any key a new job, per keyboard"
        case .superKey: "Turn one key into a set of modifiers"
        case .passwords: "Fill logins from the password manager you already use"
        case .cutPaste: "Cut and paste files in the Finder, and rename faster"
        case .autoQuit: "Quit apps when their last window closes"
        case .quitProtection: "Hold ⌘Q to quit, so a slip never closes your work"
        case .cleaner: "Free up space and keep Downloads tidy"
        case .uninstaller: "Remove apps and everything they leave behind"
        case .urlCleaner: "Strip tracking from links as you copy them"
        case .homebrew: "Install, update and clean Homebrew packages"
        case .appUpdates: "Find and install updates for your apps"
        case .media: "Convert, compress and resize images and videos"
        case .clipboard: "Everything you copy, searchable and ready to paste"
        case .windowLayout: "Snap windows into place with keys, gestures and edges"
        case .shelf: "A place to hold files while you move between apps"
        case .quickTools: "Small tools one click or one key away"
        case .textSnippets: "Type a short trigger, get the whole text"
        case .screenshot: "Capture, record, read text and pick colors"
        case .radialMenu: "A ring of actions around the pointer"
        case .commandBar: "Search apps, menus, files and actions from one bar"
        case .killProcess: "Find and stop what is slowing the Mac down"
        case .shortcuts: "Every keyboard shortcut Nex uses, in one place"
        case .advanced: "Backups, diagnostics and the rest"
        case .support: "Get help and report problems"
        case .desktop: "The app grid and the lid fold"
        case .wallpaper: "Living wallpapers on every display, and on the lock screen"
        case .notch, .quickSwitch, .keySounds, .batteryCare, .edgeRail, .layout, .dictation, .pet, .worldClock, .selectionBar, .linkRouter, .keyClick, .downloader, .about,
             .releaseNotes: nil
        }
    }
}
