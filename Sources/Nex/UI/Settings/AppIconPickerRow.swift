import SwiftUI

/// The Dock icon choice: four renditions of the same mark, shown as they are.
struct AppIconPickerRow: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.appIconVariant) private var variantRaw = AppIconVariant.standard.rawValue

    private var strings: BrandIconStrings { FeatureStrings.brandIcons(l10n.language) }
    private var variant: AppIconVariant { AppIconVariant(rawValue: variantRaw) ?? .standard }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(strings.appIconLabel)
                Spacer()
                HStack(spacing: 10) {
                    ForEach(AppIconVariant.allCases) { option in
                        iconButton(option)
                    }
                }
            }
            Text(strings.appIconCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onChange(of: variantRaw) { _, _ in
            AppIconVariant.apply(variant)
        }
    }

    private func iconButton(_ option: AppIconVariant) -> some View {
        let selected = option == variant
        return Button {
            variantRaw = option.rawValue
        } label: {
            VStack(spacing: 4) {
                Group {
                    if let image = option.image() ?? NSApp.applicationIconImage {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                    }
                }
                .frame(width: 40, height: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                        .strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 2)
                        .padding(-3)
                )
                Text(name(option))
                    .font(.caption2)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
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
        }
    }
}
