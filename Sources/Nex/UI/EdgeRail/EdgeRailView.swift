import SwiftUI

/// The rail itself: black like the notch, flush to the screen edge, with
/// curved shoulders where it meets the edge and a ring per gauge.
struct EdgeRailView: View {
    @EnvironmentObject private var rail: EdgeRailService
    @ObservedObject private var appearance = AppAppearanceController.shared

    private var side: EdgeRailSide { EdgeRailService.side }
    private var scale: CGFloat { EdgeRailService.scale }

    var body: some View {
        let size = EdgeRailService.railSize(items: rail.items.count)
        ZStack(alignment: side == .right ? .trailing : .leading) {
            if rail.expanded {
                EdgeRailShape(shoulder: 11 * scale, corner: 20 * scale)
                    .fill(Color.black)
                    .scaleEffect(x: side == .right ? 1 : -1)
                    .overlay(rings)
                    .transition(.move(edge: side == .right ? .trailing : .leading).combined(with: .opacity))
            } else {
                Capsule()
                    .fill(Color.white.opacity(0.32))
                    .frame(width: 4, height: size.height * 0.45)
                    .padding(.horizontal, 1)
                    .transition(.opacity)
            }
        }
        .frame(width: rail.expanded ? size.width : EdgeRailService.tabWidth, height: size.height,
               alignment: side == .right ? .trailing : .leading)
        .contentShape(Rectangle())
        .onHover { rail.pointer(inside: $0) }
        .environment(\.colorScheme, .dark)
    }

    private var rings: some View {
        VStack(spacing: 0) {
            ForEach(rail.items) { item in
                EdgeRailRing(item: item, reading: rail.readings[item], scale: scale,
                             highlighted: rail.hovered == item)
                    .frame(height: 66 * scale)
                    .background(GeometryReader { proxy in
                        Color.clear.onAppear {
                            rail.itemCentres[item] = proxy.frame(in: .named("rail")).midY
                        }
                        .onChange(of: proxy.frame(in: .named("rail")).midY) { _, y in rail.itemCentres[item] = y }
                    })
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { rail.hover(item) } else if rail.hovered == item { rail.hover(nil) }
                    }
                    .onTapGesture { rail.open(item) }
            }
        }
        .padding(.vertical, 11 * scale)
        .padding(side == .right ? .leading : .trailing, 2 * scale)
        .coordinateSpace(name: "rail")
    }
}

/// One gauge: a coloured ring around the item's symbol, the value under it.
private struct EdgeRailRing: View {
    let item: EdgeRailItem
    let reading: EdgeRailReading?
    let scale: CGFloat
    let highlighted: Bool

    var body: some View {
        let tint = Color(hex: item.hex)
        let fraction = reading?.fraction ?? 0
        VStack(spacing: 4 * scale) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 3.5 * scale)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3.5 * scale, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tint.opacity(highlighted ? 0.7 : 0.35), radius: highlighted ? 5 : 2)
                Image(systemName: item.symbol)
                    .font(.system(size: 13 * scale, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 36 * scale, height: 36 * scale)
            .scaleEffect(highlighted ? 1.08 : 1)
            Text(reading?.percentText ?? "–")
                .font(.system(size: 11 * scale, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.numericText())
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: highlighted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title) \(reading?.percentText ?? "")")
    }
}

/// The rail's outline for the right edge, mirrored for the left: a column
/// whose inner corners are round and whose ends flare into the edge the way
/// the notch's shoulders flare into the menu bar.
struct EdgeRailShape: Shape {
    var shoulder: CGFloat
    var corner: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, s = shoulder
        let r = min(corner, (h - 2 * s) / 2, (w - s) / 2)
        var path = Path()
        path.move(to: CGPoint(x: w, y: 0))
        path.addQuadCurve(to: CGPoint(x: w - s, y: s), control: CGPoint(x: w, y: s))
        path.addLine(to: CGPoint(x: r, y: s))
        path.addQuadCurve(to: CGPoint(x: 0, y: s + r), control: CGPoint(x: 0, y: s))
        path.addLine(to: CGPoint(x: 0, y: h - s - r))
        path.addQuadCurve(to: CGPoint(x: r, y: h - s), control: CGPoint(x: 0, y: h - s))
        path.addLine(to: CGPoint(x: w - s, y: h - s))
        path.addQuadCurve(to: CGPoint(x: w, y: h), control: CGPoint(x: w, y: h - s))
        path.closeSubpath()
        return path
    }
}

/// The card beside the hovered ring: what the ring stands for, in full.
struct EdgeRailCallout: View {
    @EnvironmentObject private var rail: EdgeRailService

    var body: some View {
        let item = rail.hovered ?? .claude
        let reading = rail.readings[item]
        let tint = Color(hex: item.hex)
        let right = EdgeRailService.side == .right
        HStack(spacing: 0) {
            if !right { pointer.rotationEffect(.degrees(180)) }
            VStack(alignment: .leading, spacing: 7) {
                Label(reading?.headline ?? item.title, systemImage: item.symbol)
                    .font(.system(size: 13, weight: .semibold))
                ForEach(Array((reading?.rows ?? []).enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(row.label)
                            Spacer(minLength: 12)
                            Text(row.value).foregroundStyle(.white.opacity(0.55))
                        }
                        .font(.system(size: 11))
                        if let fraction = row.fraction {
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.12))
                                    Capsule().fill(tint)
                                        .frame(width: proxy.size.width * EdgeRailReading.clamp(fraction))
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(12)
            .frame(width: 236, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black))
            if right { pointer }
        }
        .fixedSize()
        .environment(\.colorScheme, .dark)
    }

    /// The little arrow that points at the ring.
    private var pointer: some View {
        Path { path in
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: 9, y: 9))
            path.addLine(to: CGPoint(x: 0, y: 18))
            path.closeSubpath()
        }
        .fill(Color.black)
        .frame(width: 9, height: 18)
    }
}
