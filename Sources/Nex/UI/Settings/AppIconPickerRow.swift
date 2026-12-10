import SwiftUI

/// The Dock icon choice: four renditions of the mark and three of the pet.
struct AppIconPickerRow: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var appearance = AppAppearanceController.shared
    @AppStorage(DefaultsKey.appIconVariant) private var variantRaw = AppIconVariant.standard.rawValue

    private var strings: BrandIconStrings { FeatureStrings.brandIcons(l10n.language) }
    private var variant: AppIconVariant { AppIconVariant(rawValue: variantRaw) ?? .standard }

    var body: some View {
        NexSettingsRow(strings.appIconLabel, icon: "app.badge", subtitle: strings.appIconCaption) {
            FlowLayoutLite(spacing: 10) {
                ForEach(AppIconVariant.allCases) { option in
                    iconButton(option)
                }
            }
        }
        .onChange(of: variantRaw) { _, _ in AppIconVariant.apply(variant) }
    }

    private func iconButton(_ option: AppIconVariant) -> some View {
        let selected = option == variant
        return Button {
            variantRaw = option.rawValue
        } label: {
            VStack(spacing: 4) {
                AppIconTile(variant: option, size: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                        .strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 2)
                        .padding(-3)
                )
                Text(name(option))
                    .font(.caption2)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
        }
        .buttonStyle(.nexPress)
        .accessibilityLabel(name(option))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func name(_ option: AppIconVariant) -> String {
        switch option {
        case .standard: strings.appIconDefault
        case .light: strings.appIconLight
        case .mono: strings.appIconMono
        case .tinted: strings.appIconTinted
        // ponytail: English only, like the rest of the newest features.
        case .pet: "Pet"
        case .petLight: "Pet Light"
        case .petColor: "Pet Color"
        }
    }
}
