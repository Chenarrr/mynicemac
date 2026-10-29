import SwiftUI

/// The rail itself: ink or glass, as Settings › Edge Rail › Background asks,
/// flush to the screen edge, with curved shoulders where it meets the edge
/// and a ring per gauge.
struct EdgeRailView: View {
    @EnvironmentObject private var rail: EdgeRailService
    @ObservedObject private var appearance = AppAppearanceController.shared
    @AppStorage(DefaultsKey.edgeRailBackground) private var lookRaw = NexInkLook.app.rawValue
    @ObservedObject private var care = OLEDCare.shared

    private var side: EdgeRailSide { EdgeRailService.side }
    private var scale: CGFloat { EdgeRailService.scale }

    var body: some View {
        let size = EdgeRailService.railSize(items: rail.gauges.count)
        ZStack(alignment: side == .right ? .trailing : .leading) {
            if rail.expanded {
                NexInk(shape: EdgeRailShape(shoulder: 11 * scale, corner: 20 * scale), elevation: .raised,
                       look: NexInkLook(rawValue: lookRaw) ?? .app)
                    .scaleEffect(x: side == .right ? 1 : -1)
                    .overlay(rings)
                    .transition(.move(edge: side == .right ? .trailing : .leading).combined(with: .opacity))
            } else {
                // The tab never moves, so on an OLED panel it drifts and dims.
                let cared = care.applies(to: rail.screenFrame)
                Capsule()
                    .fill(Color.white.opacity(cared && care.resting ? 0.14 : 0.32))
                    .frame(width: 4, height: size.height * 0.45)
                    .padding(.horizontal, 1)
                    .offset(cared ? CGSize(width: 0, height: care.offset.height * 2) : .zero)
                    .transition(.opacity)
            }
        }
        .frame(width: rail.expanded ? size.width : EdgeRailService.tabWidth, height: size.height,
               alignment: side == .right ? .trailing : .leading)
        .contentShape(Rectangle())
        .onHover { rail.pointer(inside: $0) }
        .environment(\.colorScheme, .dark)
    }

    /// Dock style: the ring under the pointer grows most, its neighbours a
    /// little, the rest not at all.
    private func magnification(_ gauge: RingGauge) -> CGFloat {
        guard let hovered = rail.hovered, let a = rail.gauges.firstIndex(of: hovered),
              let b = rail.gauges.firstIndex(of: gauge) else { return 1 }
        return 1 + 0.14 * max(0, 1 - CGFloat(abs(a - b)) / 2)
    }

    private var rings: some View {
        VStack(spacing: 0) {
            ForEach(rail.gauges) { gauge in
                RingView(gauge: gauge, diameter: 36 * scale, thickness: EdgeRailService.thickness * scale,
                         showsValue: EdgeRailService.showsValues, highlighted: rail.hovered == gauge)
                    .scaleEffect(magnification(gauge), anchor: side == .right ? .trailing : .leading)
                    .animation(.spring(response: 0.28, dampingFraction: 0.72), value: rail.hovered)
                    .frame(height: (EdgeRailService.showsValues ? 66 : 50) * scale)
                    .background(GeometryReader { proxy in
                        Color.clear.onAppear {
                            rail.itemCentres[gauge] = proxy.frame(in: .named("rail")).midY
                        }
                        .onChange(of: proxy.frame(in: .named("rail")).midY) { _, y in rail.itemCentres[gauge] = y }
                    })
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { rail.hover(gauge) } else if rail.hovered == gauge { rail.hover(nil) }
                    }
                    .accessibilityAddTraits(.isButton)
                    .onTapGesture { RingStore.shared.activate(gauge) }
                    .contextMenu { EdgeRailMenu(gauge: gauge) }
            }
        }
        .gesture(DragGesture(minimumDistance: 6)
            .onChanged { _ in rail.drag(ended: false) }
            .onEnded { _ in rail.drag(ended: true) })
        .padding(.vertical, 11 * scale)
        .padding(side == .right ? .leading : .trailing, 2 * scale)
        .coordinateSpace(name: "rail")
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
    @State private var shown = false
    @AppStorage(DefaultsKey.edgeRailBackground) private var lookRaw = NexInkLook.app.rawValue
    private var look: NexInkLook { NexInkLook(rawValue: lookRaw) ?? .app }

    var body: some View {
        let right = EdgeRailService.side == .right
        HStack(spacing: 0) {
            if !right { pointer.rotationEffect(.degrees(180)) }
            RingCard(gauge: rail.hovered ?? .claude)
                .padding(12)
                .frame(width: 236, alignment: .leading)
                .background(NexInk(shape: RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous),
                                   elevation: .flat, look: look))
            if right { pointer }
        }
        .fixedSize()
        // Springs out of the ring it points at.
        .scaleEffect(shown ? 1 : 0.88, anchor: right ? .trailing : .leading)
        .opacity(shown ? 1 : 0)
        .onAppear { pop() }
        .onChange(of: rail.hovered) { old, new in if old == nil, new != nil { pop() } }
        .environment(\.colorScheme, .dark)
    }

    private func pop() {
        shown = false
        withAnimation(AppAppearanceController.shared.motion.spring) { shown = true }
    }

    /// The little arrow that points at the ring, of the card's own material.
    private var pointer: some View {
        NexInk(shape: CalloutArrow(), elevation: .flat, look: look)
            .frame(width: 9, height: 18)
    }
}

private struct CalloutArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A right-click on a ring: the quick things it can do, and the way to the
/// rail's settings.
struct EdgeRailMenu: View {
    let gauge: RingGauge

    var body: some View {
        Button("Open \(gauge.title)") { RingStore.shared.activate(gauge) }
        switch gauge {
        case .keepAwake:
            Divider()
            Button("Keep awake for 1 hour") { KeepAwakeManager.shared.activate(minutes: 60) }
            Button("Keep awake for 3 hours") { KeepAwakeManager.shared.activate(minutes: 180) }
            Button("Keep awake until stopped") { KeepAwakeManager.shared.activate(minutes: 0) }
        case .focus:
            Divider()
            ForEach([15, 25, 50], id: \.self) { minutes in
                Button("Focus for \(minutes) minutes") { NotchService.shared.startFocus(minutes: minutes) }
            }
        case .media:
            Divider()
            Button("Previous track") { NotchService.shared.media(.previousTrack) }
            Button("Next track") { NotchService.shared.media(.nextTrack) }
        default:
            EmptyView()
        }
        Divider()
        Button("Remove \(gauge.title) from the rail") {
            RingGauge.remove(gauge, from: DefaultsKey.edgeRailItems, fallback: RingGauge.railDefault)
            EdgeRailService.shared.syncWithPreferences()
        }
        Button("Arrange rings…") {
            SettingsRouter.shared.page = .layout
            UserDefaults.standard.set(LayoutSettings.Surface.rail.rawValue, forKey: "layoutSettingsSurface")
            (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
        }
        Divider()
        Button("Hide the rail") {
            UserDefaults.standard.set(false, forKey: DefaultsKey.edgeRailEnabled)
            EdgeRailService.shared.syncWithPreferences()
        }
        Button("Remove the Edge Rail") { FeatureRuntime.shared.setAvailable(.edgeRail, false) }
    }
}
