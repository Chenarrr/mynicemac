import AppKit

/// The alternate app icons Tools/MakeIcon.swift renders from the same mark.
/// Raw values are stored, so cases can be added but never renamed.
enum AppIconVariant: String, CaseIterable, Identifiable {
    case standard, light, mono, tinted

    var id: String { rawValue }

    /// The bundled file for the variant; the default icon is the bundle's
    /// own, which macOS already shows.
    var resourceName: String? {
        switch self {
        case .standard: nil
        case .light: "AppIcon-Light"
        case .mono: "AppIcon-Mono"
        case .tinted: "AppIcon-Tinted"
        }
    }

    static var stored: AppIconVariant {
        AppIconVariant(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.appIconVariant) ?? "")
            ?? .standard
    }

    /// The icon the running app shows in the Dock and the app switcher. The
    /// Finder reads the bundle and cannot be told otherwise from here.
    static func applyStored() {
        apply(stored)
    }

    static func apply(_ variant: AppIconVariant) {
        NSApp.applicationIconImage = variant.image()
    }

    /// The variant's icon at full size, nil for the bundle's own.
    func image() -> NSImage? {
        guard let resourceName,
              let url = Bundle.main.url(forResource: resourceName, withExtension: "icns")
        else { return nil }
        return NSImage(contentsOf: url)
    }
}
