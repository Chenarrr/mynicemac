import SwiftUI

/// The picture of one keyboard: every key drawn in place, the rules readable
/// on the caps, a click to pick a key. Inputs in, closures out; the page owns
/// the state, the way `RadialMenuVisualCanvas` is used.
struct KeyRemapKeyboardCanvas: View {
    let form: KeyRemapLayoutForm
    let rules: [KeyRemapRule]
    /// Keys with layers or actions; drawn with their Shift and Alt Gr output
    /// in the cap's corners.
    let bindings: [KeyRemapBinding]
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
    private var bound: [UInt64: KeyRemapBinding] {
        Dictionary(bindings.map { ($0.source, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let size = KeyRemapLayout.size(for: form)
        let top = KeyRemapLayout.topY(for: form)
        // The picture keeps the board's own proportions whatever the window
        // width, so the height follows the width and nothing spills out.
        GeometryReader { proxy in
            let unit = min((proxy.size.width - padding * 2) / CGFloat(size.width),
                           (proxy.size.height - padding * 2) / CGFloat(size.height))
            ZStack(alignment: .topLeading) {
                ForEach(keys) { key in
                    cap(key, unit: unit)
                        .frame(width: CGFloat(key.width) * unit - gap,
                               height: CGFloat(key.height) * unit - gap)
                        .offset(x: padding + CGFloat(key.x) * unit + gap / 2,
                                y: padding + CGFloat(key.y - top) * unit + gap / 2)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .aspectRatio(CGFloat(size.width) / CGFloat(size.height), contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func cap(_ key: KeyRemapLayoutKey, unit: CGFloat) -> some View {
        let remappable = !KeyRemapLayout.unmappableUsages.contains(key.usage)
        let binding = bound[key.usage]
        let destination = destinations[key.usage]
        let badge: String? = binding.flatMap { $0.normal.map(KeyActionSupport.capLabel) }
            ?? destination.map { KeyActionSupport.capLabel(.key($0)) }
        let remapped = destination != nil || binding != nil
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
                                                 remapped: remapped))
                if let binding {
                    layerLegends(binding, unit: unit)
                }
                if let badge {
                    Text(badge)
                        .font(.system(size: max(7, unit * 0.26), weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.accent))
                        .padding(2)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous)
                    .fill(fill(remappable: remappable, selected: isSelected,
                               remapped: remapped, pressed: isPressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous)
                    .strokeBorder(border(remappable: remappable, selected: isSelected,
                                         remapped: remapped, pressed: isPressed),
                                  lineWidth: isSelected || isPressed ? 1.5 : 1)
            )
        }
        .buttonStyle(.nexPress)
        .disabled(!remappable)
        .help(remappable ? capHelp(key, destination: destination, binding: binding) : notRemappableLabel)
        .accessibilityLabel(capHelp(key, destination: destination, binding: binding))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            if remapped {
                Button(resetLabel) { onClear(key.usage) }
            }
        }
    }

    /// Shift's output top left, Alt Gr's bottom left, the way ISO caps print
    /// their extra symbols.
    private func layerLegends(_ binding: KeyRemapBinding, unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(binding.shift.map(KeyActionSupport.capLabel) ?? " ")
            Spacer(minLength: 0)
            Text(binding.altGr.map(KeyActionSupport.capLabel) ?? " ")
        }
        .font(.system(size: max(7, unit * 0.24), weight: .semibold, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 3)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func capHelp(_ key: KeyRemapLayoutKey, destination: UInt64?, binding: KeyRemapBinding?) -> String {
        let name = KeyRemapSupport.keyName(key.usage) ?? key.legend
        if let binding {
            let parts = [("", binding.normal), ("⇧ ", binding.shift), ("Alt Gr ", binding.altGr)]
                .compactMap { prefix, output in output.map { prefix + KeyActionSupport.capLabel($0) } }
            return "\(name) -> \(parts.joined(separator: ", "))"
        }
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
        if selected || remapped { return Theme.accent }
        return Color.primary.opacity(0.8)
    }

    private func fill(remappable: Bool, selected: Bool, remapped: Bool, pressed: Bool) -> Color {
        if !remappable { return Color.primary.opacity(0.02) }
        if selected { return Theme.accent.opacity(0.22) }
        if pressed { return Theme.accent.opacity(0.3) }
        if remapped { return Theme.accent.opacity(0.1) }
        return Color.primary.opacity(0.06)
    }

    private func border(remappable: Bool, selected: Bool, remapped: Bool, pressed: Bool) -> Color {
        if !remappable { return Color.primary.opacity(0.05) }
        if selected || pressed { return Theme.accent.opacity(0.7) }
        if remapped { return Theme.accent.opacity(0.4) }
        return Color.primary.opacity(0.12)
    }
}
