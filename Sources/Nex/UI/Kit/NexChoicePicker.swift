import SwiftUI

/// One option of a choice: its name, a few words on what it does, and the
/// icon and color it wears.
struct NexChoice<Value: Hashable> {
    let value: Value
    let title: String
    var detail: String?
    let symbol: String
    let color: Color
}

/// A choice between a few modes, each with its own color and icon; the
/// picked one fills in its color. Rows in a narrow panel, tiles side by side
/// in Settings.
struct NexChoicePicker<Value: Hashable>: View {
    let choices: [NexChoice<Value>]
    @Binding var selection: Value
    var tiles = false

    var body: some View {
        Group {
            if tiles {
                HStack(spacing: 8) { ForEach(choices.indices, id: \.self) { tile(choices[$0]) } }
            } else {
                VStack(spacing: 6) { ForEach(choices.indices, id: \.self) { row(choices[$0]) } }
            }
        }
        .animation(.smooth(duration: 0.2), value: selection)
    }

    private func row(_ choice: NexChoice<Value>) -> some View {
        let on = selection == choice.value
        return Button { pick(choice) } label: {
            HStack(spacing: 10) {
                badge(choice, on: on, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title).font(.nex(size: 12, weight: .semibold))
                    if let detail = choice.detail {
                        Text(detail)
                            .font(.nex(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.nex(size: 14))
                    .foregroundStyle(on ? choice.color : Color.secondary.opacity(0.4))
            }
            .padding(8)
            .background(card(choice, on: on))
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tile(_ choice: NexChoice<Value>) -> some View {
        let on = selection == choice.value
        return Button { pick(choice) } label: {
            VStack(spacing: 5) {
                badge(choice, on: on, size: 30)
                Text(choice.title)
                    .font(.nex(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let detail = choice.detail {
                    Text(detail)
                        .font(.nex(size: 10))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .background(card(choice, on: on))
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func badge(_ choice: NexChoice<Value>, on: Bool, size: CGFloat) -> some View {
        Image(systemName: choice.symbol)
            .font(.nex(size: size * 0.43, weight: .semibold))
            .foregroundStyle(on ? Color.white : choice.color)
            .frame(width: size, height: size)
            .background(Circle().fill(on ? choice.color : choice.color.opacity(0.16)))
    }

    private func card(_ choice: NexChoice<Value>, on: Bool) -> some View {
        RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
            .fill(on ? choice.color.opacity(0.12) : Color.primary.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .strokeBorder(on ? choice.color.opacity(0.55) : .clear, lineWidth: 1))
    }

    private func pick(_ choice: NexChoice<Value>) {
        guard selection != choice.value else { return }
        selection = choice.value
        NexHaptic.align()
    }
}

/// A Settings row whose choice is a row of colored tiles under its title.
struct NexSettingsChoiceRow<Value: Hashable>: View {
    @ObservedObject private var appearance = AppAppearanceController.shared
    let title: String
    let choices: [NexChoice<Value>]
    @Binding var selection: Value

    init(_ title: String, choices: [NexChoice<Value>], selection: Binding<Value>) {
        self.title = title
        self.choices = choices
        _selection = selection
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.nex(size: 14, weight: .medium))
            NexChoicePicker(choices: choices, selection: $selection, tiles: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18 * appearance.layoutDensity.scale)
        .padding(.vertical, 13 * appearance.layoutDensity.scale)
        .nexRowMarked()
    }
}
