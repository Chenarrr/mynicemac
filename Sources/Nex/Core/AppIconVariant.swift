import AppKit
import SwiftUI

/// The alternate app icons: four renditions of the mark that
/// Tools/MakeIcon.swift also bakes, and three of the pet, drawn live. Raw values
/// are stored, so cases can be added but never renamed.
enum AppIconVariant: String, CaseIterable, Identifiable {
    case standard, light, mono, tinted, pet, petLight, petColor

    var id: String { rawValue }

    /// The bundled file for the variant; the default icon is the bundle's
    /// own, which macOS already shows.
    var resourceName: String? {
        switch self {
        case .standard: nil
        case .light: "AppIcon-Light"
        case .mono: "AppIcon-Mono"
        case .tinted: "AppIcon-Tinted"
        case .pet, .petLight, .petColor: nil
        }
    }

    static var stored: AppIconVariant {
        AppIconVariant(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.appIconVariant) ?? "")
            ?? .standard
    }

    /// The icon the running app shows in the Dock and the app switcher. The
    /// Finder reads the bundle and cannot be told otherwise from here.
    @MainActor
    static func applyStored() {
        apply(stored)
    }

    /// The bundle's own icon only while it is exactly what the person chose:
    /// the default look in the default accent. Anything else is drawn live,
    /// so the Dock follows the accent the same as every badge in the app.
    @MainActor
    static func apply(_ variant: AppIconVariant) {
        let accent = AppAppearanceController.shared.accentHex
        if variant == .standard, accent == AppAppearanceController.defaultAccentHex {
            NSApp.applicationIconImage = nil
            return
        }
        let renderer = ImageRenderer(content: AppIconTile(variant: variant, size: 1024, docked: true))
        renderer.scale = 1
        NSApp.applicationIconImage = renderer.nsImage
    }

    /// Ground, slash and dot, the same palette Tools/MakeIcon.swift bakes,
    /// with the accent standing in for the default violet.
    func palette(accent nsAccent: NSColor) -> (ground: [Color], slash: Color, dot: Color) {
        let accent = Color(nsColor: nsAccent)
        func blend(_ fraction: CGFloat, _ other: NSColor) -> Color {
            Color(nsColor: nsAccent.blended(withFraction: fraction, of: other) ?? nsAccent)
        }
        return switch self {
        case .standard: ([Color(white: 0.10), Color(white: 0.04), Color.black], Color.white, accent)
        case .light: ([Color(white: 1), Color(red: 0.88, green: 0.89, blue: 0.92)], Color(white: 0.04), accent)
        case .mono: ([Color(white: 0.11), Color(white: 0.17)], Color(white: 0.9), Color(white: 0.56))
        case .tinted, .petColor: ([blend(0.12, .white), blend(0.18, .black)], Color.white, Color.white)
        case .pet: ([Color(white: 0.16), Color(white: 0.04)], Color.white, accent)
        case .petLight: ([Color(white: 0.99), Color(red: 0.82, green: 0.85, blue: 0.92)], Color(white: 0.04), accent)
        }
    }

    var isPet: Bool { self == .pet || self == .petLight || self == .petColor }

    /// The variant's icon at full size, nil for the bundle's own.
    func image() -> NSImage? {
        guard let resourceName,
              let url = Bundle.main.url(forResource: resourceName, withExtension: "icns")
        else { return nil }
        return NSImage(contentsOf: url)
    }
}

/// The app icon, drawn: the chosen variant in the current accent. The
/// Settings badge, About, the picker and the Dock all show this one view,
/// so changing either choice changes every one of them together.
struct AppIconTile: View {
    var variant: AppIconVariant
    var size: CGFloat
    /// The Dock icon leaves the system grid's margin around the squircle.
    var docked = false
    var animated = false
    /// Draws this pet instead of the chosen one (the README's logos).
    var pet: PetCharacter?
    @ObservedObject private var appearance = AppAppearanceController.shared
    @AppStorage(DefaultsKey.petCharacter) private var petCharacter = PetCharacter.fallback.rawValue
    @AppStorage(DefaultsKey.petColorway) private var petColorway = PetColorway.fallback.rawValue

    var body: some View {
        let palette = variant.palette(accent: appearance.accentNSColor)
        let tile = docked ? size * (1 - 2 * 0.0977) : size
        let shape = RoundedRectangle(cornerRadius: tile * (docked ? 0.2242 : 0.26), style: .continuous)
        ZStack {
            shape
                .fill(LinearGradient(colors: palette.ground, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: tile, height: tile)
                // A light tile gets a hairline edge and a lit top, so it has
                // depth on a white page and does not melt into it.
                .overlay {
                    if variant == .light || variant == .petLight {
                        shape.strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.12)], startPoint: .top, endPoint: .bottom),
                                           lineWidth: max(0.5, tile * 0.008))
                    }
                }
            if variant.isPet {
                // The chosen friend in its chosen colourway, on whichever tile.
                PetIconFace(tile: tile, style: PetStyle.make(character: pet?.rawValue ?? petCharacter, colorway: petColorway))
                    .shadow(color: .black.opacity(variant == .petLight ? 0.3 : 0.4), radius: tile * 0.05, y: tile * 0.02)
                    .clipShape(shape)
            } else {
                // The mark stands off the tile on a soft shadow.
                BrandMark(width: tile * 0.62, tint: palette.slash, dot: palette.dot, animated: animated)
                    .shadow(color: .black.opacity(variant == .light ? 0.3 : 0.22), radius: tile * 0.03, y: tile * 0.025)
            }
        }
        .frame(width: size, height: size)
    }
}
