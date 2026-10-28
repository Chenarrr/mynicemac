import SwiftUI

/// The Quick Switch picker: the typed letters on top, the apps below as a
/// list, a row of icons, or a fan around the pointer.
struct QuickSwitchView: View {
    @EnvironmentObject private var service: QuickSwitchService
    @ObservedObject private var appearance = AppAppearanceController.shared
    @Namespace private var highlight

    var body: some View {
        layoutView.onChange(of: service.selection) { _, _ in
            if service.isShown { NexHaptic.align() }
        }
    }

    @ViewBuilder
    private var layoutView: some View {
        if service.layout == .wheel {
            wheel
                .scaleEffect(service.isShown ? 1 : 0.85)
                .opacity(service.isShown ? 1 : 0)
                .animation(appearance.motion.spring, value: service.isShown)
                .animation(appearance.motion.spring, value: service.candidates.map(\.id))
                .animation(appearance.motion.spring, value: service.selection)
                .padding(20)
                .nexDesign()
        } else {
            boxed
        }
    }

    private var boxed: some View {
        content
            .padding(10)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: NexRadius.scaled(20), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NexRadius.scaled(20), style: .continuous)
                .strokeBorder(Color.white.opacity(0.12)))
            .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
            // Grows out of the pointer as it opens.
            .scaleEffect(service.isShown ? 1 : 0.92)
            .opacity(service.isShown ? 1 : 0)
            .animation(appearance.motion.spring, value: service.isShown)
            .padding(30)
            .animation(appearance.motion.spring, value: service.candidates.map(\.id))
            .animation(appearance.motion.spring, value: service.selection)
            .nexDesign()
    }

    @ViewBuilder
    private var background: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), NexGlass.wanted(reduceTransparency: false) != nil {
            Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: NexRadius.scaled(20), style: .continuous))
        } else {
            Rectangle().fill(.regularMaterial)
        }
#else
        Rectangle().fill(.regularMaterial)
#endif
    }

    @ViewBuilder
    private var content: some View {
        switch service.layout {
        case .list: list
        case .row: row
        case .fan: fan
        case .wheel: wheel
        }
    }

    private var queryPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            Text(service.query.isEmpty ? "Type a letter" : service.query.uppercased())
                .font(.nex(size: service.query.isEmpty ? 13 : 17, weight: .bold, design: .rounded))
                .foregroundStyle(service.query.isEmpty ? Color.secondary : Color.primary)
                .contentTransition(.numericText())
            Spacer()
        }
        .font(.nex(size: 13, weight: .medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var empty: some View {
        Text("No app matches")
            .font(.nex(size: 12))
            .foregroundStyle(.secondary)
            .padding(16)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            queryPill
            if service.candidates.isEmpty { empty }
            ForEach(Array(service.candidates.enumerated()), id: \.element.id) { index, candidate in
                Button { service.activate(at: index) } label: {
                    HStack(spacing: 10) {
                        Image(nsImage: candidate.icon).resizable().frame(width: 28, height: 28)
                        Text(candidate.name)
                            .font(.nex(size: 14, weight: index == service.selection ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(service.badge(for: candidate))
                            .font(.nex(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        if candidate.running == nil {
                            Text("Open")
                                .font(.nex(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(width: 280, alignment: .leading)
                    .background { selectionBackground(index) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.nexPress)
                .onHover { if $0 { service.hovered = index; service.selection = index } }
            }
        }
    }

    private var row: some View {
        VStack(spacing: 8) {
            queryPill.frame(width: 240)
            if service.candidates.isEmpty { empty }
            HStack(spacing: 6) {
                ForEach(Array(service.candidates.enumerated()), id: \.element.id) { index, candidate in
                    Button { service.activate(at: index) } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: candidate.icon).resizable().frame(width: 56, height: 56)
                                .overlay(alignment: .bottomTrailing) { letterBadge(service.badge(for: candidate)) }
                                .scaleEffect(index == service.selection ? 1.08 : 1)
                            Text(candidate.name)
                                .font(.nex(size: 10, weight: .medium))
                                .lineLimit(1)
                                .frame(width: 68)
                                .opacity(index == service.selection ? 1 : 0.6)
                        }
                        .padding(6)
                        .background { selectionBackground(index) }
                    }
                    .buttonStyle(.nexPress)
                    .onHover { if $0 { service.hovered = index; service.selection = index } }
                }
            }
        }
    }

    /// Icons on an arc above the pointer, nearest first.
    private var fan: some View {
        let items = Array(service.candidates.enumerated())
        let radius: CGFloat = 130
        return ZStack {
            ForEach(items, id: \.element.id) { index, candidate in
                let count = max(items.count, 1)
                let spread = min(Double(count - 1) * 22, 170)
                let angle = count == 1 ? -90 : -90 - spread / 2 + spread * Double(index) / Double(count - 1)
                let radians = angle * .pi / 180
                Button { service.activate(at: index) } label: {
                    Image(nsImage: candidate.icon).resizable().frame(width: 48, height: 48)
                        .overlay(alignment: .bottomTrailing) { letterBadge(service.badge(for: candidate)) }
                        .padding(4)
                        .background { selectionBackground(index) }
                        .scaleEffect(index == service.selection ? 1.15 : 1)
                }
                .buttonStyle(.nexPress)
                .help(candidate.name)
                .offset(x: cos(radians) * radius, y: sin(radians) * radius + radius / 2)
                .onHover { if $0 { service.hovered = index; service.selection = index } }
            }
            VStack(spacing: 2) {
                Text(service.candidates.indices.contains(service.selection)
                     ? service.candidates[service.selection].name : "Type a letter")
                    .font(.nex(size: 13, weight: .semibold))
                Text(service.query).font(.nex(size: 11)).foregroundStyle(.secondary)
            }
            .offset(y: radius / 2 + 20)
        }
        .frame(width: 340, height: 230)
    }

    @ViewBuilder
    private func selectionBackground(_ index: Int) -> some View {
        if index == service.selection {
            RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .fill(Color.primary.opacity(0.12))
                .matchedGeometryEffect(id: "selection", in: highlight)
        }
    }

    // MARK: - Wheel

    /// The wheel: the apps on a ring around the pointer, the chosen one
    /// lifted, its name and the typed letters in the middle.
    private var wheel: some View {
        let items = Array(service.candidates.prefix(10).enumerated())
        let count = max(items.count, 1)
        // The wheel is as big as its apps need: two sit close, ten spread out.
        let radius = min(112, max(70, 56 + 14 * CGFloat(count)))
        return ZStack {
            NexInk(shape: Circle())
                .frame(width: radius * 2 + 76, height: radius * 2 + 76)
                .environment(\.colorScheme, .dark)
            Circle()
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                .frame(width: radius * 2, height: radius * 2)
            ForEach(items, id: \.element.id) { index, candidate in
                let angle = Angle.degrees(-90 + 360 * Double(index) / Double(count))
                let selected = index == service.selection
                Button { service.activate(at: index) } label: {
                    Image(nsImage: candidate.icon)
                        .resizable()
                        .frame(width: 50, height: 50)
                        .padding(6)
                        .background {
                            if selected {
                                Circle()
                                    .fill(Color.white.opacity(0.12))
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 2))
                                    .matchedGeometryEffect(id: "wheelSelection", in: highlight)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) { letterBadge(service.badge(for: candidate)) }
                        .scaleEffect(selected ? 1.18 : 1)
                        .opacity(candidate.running == nil ? 0.6 : 1)
                }
                .buttonStyle(.nexPress)
                .help(candidate.name)
                .contextMenu { pinMenu(candidate) }
                .offset(x: cos(angle.radians) * radius, y: sin(angle.radians) * radius)
                .onHover { if $0 { service.hovered = index; service.selection = index } }
            }
            // One focus: the chosen app's name. What was typed sits small
            // above it, so a typed "S" never reads as the app picked.
            VStack(spacing: 3) {
                Text(service.query.isEmpty ? "Type a letter" : service.query.uppercased())
                    .font(.nex(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                Text(service.candidates.indices.contains(service.selection)
                     ? service.candidates[service.selection].name : " ")
                    .font(.nex(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: radius * 2 - 70)
                    .contentTransition(.opacity)
            }
            if service.candidates.isEmpty {
                Text("No app matches").font(.nex(size: 12)).foregroundStyle(.secondary).offset(y: 30)
            }
        }
        .frame(width: radius * 2 + 100, height: radius * 2 + 100)
    }

    /// Right-click an app to give it its own letter.
    @ViewBuilder
    private func pinMenu(_ candidate: QuickSwitchService.Candidate) -> some View {
        Menu("Pin to letter") {
            ForEach(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init), id: \.self) { letter in
                Button(letter) { service.pin(candidate, letter: letter) }
            }
        }
        if service.isPinned(candidate) {
            Button("Unpin") { service.pin(candidate, letter: nil) }
        }
    }

    /// The letter that picks this app, on a small dark disc.
    private func letterBadge(_ letter: String) -> some View {
        Text(letter)
            .font(.nex(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(Circle().fill(Color.black.opacity(0.78)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
    }
}
