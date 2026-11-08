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
        case .general: "Launch, language, look"
        case .features: "Install what you use"
        case .layout: "What shows where"
        case .clipboard: "History and plain paste"
        case .files: "Shelf, cut & paste, rename"
        case .screenshot: "Capture, record, text, colors"
        case .quickTools: "One click away"
        case .textSnippets: "Short trigger, full text"
        case .media: "Convert, compress, resize"
        case .urlCleaner: "Clean links as you copy"
        case .windowLayout: "Snap windows into place"
        case .switcher: "Apps, windows, Dock"
        case .quitting: "Auto quit and ⌘Q protection"
        case .commandBar: "Search everything"
        case .mouse: "Scroll, buttons, focus"
        case .keyboard: "Remap, super key, sounds"
        case .displays: "Resolution, brightness, color"
        case .power: "Keep awake, battery, Bluetooth"
        case .monitor: "Stats and warnings"
        case .wallpaper: "Live wallpapers"
        case .desktop: "App grid and lid fold"
        case .cleaner: "Free up space"
        case .uninstaller: "Remove apps completely"
        case .homebrew: "Homebrew packages"
        case .appUpdates: "Update your apps"
        case .passwords: "Fill logins"
        case .killProcess: "Stop what slows the Mac"
        case .shortcuts: "Every shortcut"
        case .advanced: "Backups and diagnostics"
        case .support: "Help and reports"
        case .downloader, .quickSwitch, .linkRouter, .keyClick, .selectionBar, .dictation, .notch, .edgeRail,
             .worldClock, .pet, .about, .releaseNotes: nil
        }
    }
}
