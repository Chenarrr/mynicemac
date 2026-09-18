import SwiftUI

/// The picture of one keyboard: every key drawn in place, the rules readable
/// on the caps, a click to pick a key. Inputs in, closures out; the page owns
/// the state, the way `RadialMenuVisualCanvas` is used.
struct KeyRemapKeyboardCanvas: View {
    let form: KeyRemapLayoutForm
    let rules: [KeyRemapRule]
    let selected: UInt64?
    /// Lit briefly when the real key is pressed, so the picture answers.
    let pressed: UInt64?
    let disabledOption: String
    let resetLabel: String
    let notRemappableLabel: String
    let onSelect: (UInt64) -> Void
    let onClear: (UInt64) -> Void

    /// Space between caps, in points, at every size.
    private let gap: CGFloat = 3
    private let padding: CGFloat = 10

    private var keys: [KeyRemapLayoutKey] { KeyRemapLayout.keys(for: form) }
    private var destinations: [UInt64: UInt64] {
        Dictionary(uniqueKeysWithValues: rules.map { ($0.source, $0.destination) })
    }

    var body: some View {
        let size = KeyRemapLayout.size(for: form)
        let top = KeyRemapLayout.topY(for: form)
        GeometryReader { proxy in
            let unit = max(18, (proxy.size.width - padding * 2) / CGFloat(size.width))
            ZStack(alignment: .topLeading) {
                ForEach(keys) { key in
                    cap(key, unit: unit)
                        .frame(width: CGFloat(key.width) * unit - gap,
                               height: CGFloat(key.height) * unit - gap)
                        .offset(x: padding + CGFloat(key.x) * unit + gap / 2,
                                y: padding + CGFloat(key.y - top) * unit + gap / 2)
                }
            }
            .frame(width: proxy.size.width,
                   height: CGFloat(size.height) * unit + padding * 2,
                   alignment: .topLeading)
        }
        .frame(height: canvasHeight)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .padding(.horizontal, 4)
    }

    /// The Form gives the canvas its width, so the height has to be settled
    /// up front: the widest row at the settings window's usual width.
    private var canvasHeight: CGFloat {
        let size = KeyRemapLayout.size(for: form)
        let unit = max(18, (560 - padding * 2) / CGFloat(size.width))
        return CGFloat(size.height) * unit + padding * 2
    }

    @ViewBuilder
    private func cap(_ key: KeyRemapLayoutKey, unit: CGFloat) -> some View {
        let remappable = !KeyRemapLayout.unmappableUsages.contains(key.usage)
        let destination = destinations[key.usage]
        let isSelected = selected == key.usage
        let isPressed = pressed == key.usage
        Button {
            onSelect(key.usage)
        } label: {
            ZStack(alignment: .topTrailing) {
                Text(key.legend)
                    .font(.system(size: legendSize(key, unit: unit),
                                  weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(legendColor(remappable: remappable,
                                                 selected: isSelected,
                                                 remapped: destination != nil))
                if let destination {
                    Text(destination == KeyRemapSupport.disabledUsage
                        ? "×" : KeyRemapLayout.legend(for: destination))
                        .font(.system(size: max(7, unit * 0.26), weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor))
                        .padding(2)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(fill(remappable: remappable, selected: isSelected,
                               remapped: destination != nil, pressed: isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(border(remappable: remappable, selected: isSelected,
                                         remapped: destination != nil, pressed: isPressed),
                                  lineWidth: isSelected || isPressed ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!remappable)
        .help(remappable ? capHelp(key, destination: destination) : notRemappableLabel)
        .accessibilityLabel(capHelp(key, destination: destination))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            if destination != nil {
                Button(resetLabel) { onClear(key.usage) }
            }
        }
    }

    private func capHelp(_ key: KeyRemapLayoutKey, destination: UInt64?) -> String {
        let name = KeyRemapSupport.keyName(key.usage) ?? key.legend
        guard let destination else { return name }
        let target = destination == KeyRemapSupport.disabledUsage
            ? disabledOption
            : KeyRemapSupport.keyName(destination) ?? "?"
        return "\(name) -> \(target)"
    }

    private func legendSize(_ key: KeyRemapLayoutKey, unit: CGFloat) -> CGFloat {
        // Word legends (esc, home) need to shrink; single symbols can stand tall.
        key.legend.count > 2 ? max(7, unit * 0.28) : max(9, unit * 0.4)
    }

    private func legendColor(remappable: Bool, selected: Bool, remapped: Bool) -> Color {
        if !remappable { return Color.secondary.opacity(0.4) }
        if selected || remapped { return Color.accentColor }
        return Color.primary.opacity(0.8)
    }

    private func fill(remappable: Bool, selected: Bool, remapped: Bool, pressed: Bool) -> Color {
        if !remappable { return Color.primary.opacity(0.02) }
        if selected { return Color.accentColor.opacity(0.22) }
        if pressed { return Color.accentColor.opacity(0.3) }
        if remapped { return Color.accentColor.opacity(0.1) }
        return Color.primary.opacity(0.06)
    }

    private func border(remappable: Bool, selected: Bool, remapped: Bool, pressed: Bool) -> Color {
        if !remappable { return Color.primary.opacity(0.05) }
        if selected || pressed { return Color.accentColor.opacity(0.7) }
        if remapped { return Color.accentColor.opacity(0.4) }
        return Color.primary.opacity(0.12)
    }
}
