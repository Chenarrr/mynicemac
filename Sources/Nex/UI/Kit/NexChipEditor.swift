import SwiftUI

/// Put things on a surface. What is shown sits as chips in order: drag one
/// onto another to move it, click one for its options. What else could be
/// shown sits below, one click to add. Every layout editor in Settings is
/// this one, so the notch, the rail and the panel are arranged alike.
struct NexChipEditor<Item, Options: View>: View where Item: RawRepresentable & Hashable, Item.RawValue == String {
    @Binding var shown: [Item]
    let all: [Item]
    var limit: Int?
    var minimum = 0
    let title: (Item) -> String
    let symbol: (Item) -> String
    @ViewBuilder var options: (Item) -> Options

    @State private var open: Item?

    var body: some View {
        let rest = all.filter { !shown.contains($0) }
        VStack(alignment: .leading, spacing: 10) {
            FlowLayoutLite(spacing: 6) {
                ForEach(shown, id: \.self) { item in shownChip(item) }
            }
            if !rest.isEmpty {
                Text(limit.map { shown.count >= $0 } == true ? "Full; remove one to add another" : "Add")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                FlowLayoutLite(spacing: 6) {
                    ForEach(rest, id: \.self) { item in addChip(item) }
                }
            }
        }
        .padding(.vertical, 6)
        .animation(AppAppearanceController.shared.motion.spring, value: shown)
    }

    private func shownChip(_ item: Item) -> some View {
        Button { open = item } label: {
            label(item)
                .foregroundStyle(.primary)
                .background(Capsule().fill(Color.primary.opacity(open == item ? 0.16 : 0.09)))
        }
        .buttonStyle(.nexPress)
        .draggable(item.rawValue)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first, let moved = Item(rawValue: id) else { return false }
            move(moved, onto: item)
            return true
        }
        .popover(isPresented: Binding(get: { open == item }, set: { if !$0 { open = nil } }), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Label(title(item), systemImage: symbol(item))
                    .font(.nex(size: 13, weight: .semibold))
                options(item)
                Button(role: .destructive) {
                    open = nil
                    shown.removeAll { $0 == item }
                } label: {
                    Label("Remove", systemImage: "minus.circle")
                }
                .disabled(shown.count <= minimum)
            }
            .padding(14)
            .frame(minWidth: 240, alignment: .leading)
        }
        .help("Drag to move, click for options")
    }

    private func addChip(_ item: Item) -> some View {
        Button {
            NexHaptic.tap()
            shown.append(item)
        } label: {
            label(item, adding: true)
                .foregroundStyle(.secondary)
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
        }
        .buttonStyle(.nexPress)
        .disabled(limit.map { shown.count >= $0 } == true)
    }

    private func label(_ item: Item, adding: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: adding ? "plus" : symbol(item))
                .font(.nex(size: 10, weight: .semibold))
            Text(title(item))
                .font(.nex(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .contentShape(Capsule())
    }

    /// Dropped on a chip, a chip takes its place: one dragged forward lands
    /// after it, one dragged back lands before it.
    private func move(_ item: Item, onto target: Item) {
        guard item != target, let from = shown.firstIndex(of: item), let to = shown.firstIndex(of: target) else { return }
        var list = shown
        list.remove(at: from)
        list.insert(item, at: to)
        NexHaptic.align()
        shown = list
    }
}
