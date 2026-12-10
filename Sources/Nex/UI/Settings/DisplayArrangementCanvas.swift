import SwiftUI

/// The displays as boxes in their real arrangement, to scale: drag one to
/// where it sits on the desk and let go, and it joins the nearest edge. The
/// bar along a top edge marks the main display, which carries the menu bar.
///
/// ponytail: English only, like the rest of the newest features.
struct DisplayArrangementCanvas: View {
    @ObservedObject private var service = DisplayArrangementService.shared
    @ObservedObject private var appearance = AppAppearanceController.shared
    @State private var dragging: CGDirectDisplayID?
    @State private var offset: CGSize = .zero

    /// A display mirroring another shows the same picture in the same place.
    private var shown: [DisplayArrangement] { service.displays.filter { $0.mirrorsDisplay == nil } }

    var body: some View {
        GeometryReader { geometry in
            let union = shown.reduce(CGRect.null) { $0.union($1.bounds) }
            let scale = union.isNull ? 1 : min((geometry.size.width - 40) / union.width,
                                               (geometry.size.height - 40) / union.height)
            let left = (geometry.size.width - union.width * scale) / 2
            let top = (geometry.size.height - union.height * scale) / 2
            ZStack(alignment: .topLeading) {
                ForEach(shown) { display in
                    let moving = dragging == display.id
                    box(display, moving: moving)
                        .frame(width: display.bounds.width * scale, height: display.bounds.height * scale)
                        .offset(x: left + (display.bounds.minX - union.minX) * scale + (moving ? offset.width : 0),
                                y: top + (display.bounds.minY - union.minY) * scale + (moving ? offset.height : 0))
                        .zIndex(moving ? 1 : 0)
                        .gesture(DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                dragging = display.id
                                offset = value.translation
                            }
                            .onEnded { value in drop(display, by: value.translation, scale: scale) })
                        .contextMenu {
                            if !display.isMain, shown.count > 1 {
                                Button("Use as Main Display") { service.makeMain(display.id) }
                            }
                        }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .frame(height: 220)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
            .fill(Color.primary.opacity(0.04)))
    }

    private func box(_ display: DisplayArrangement, moving: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous)
        return shape
            .fill(Color.primary.opacity(moving ? 0.16 : 0.10))
            .overlay(shape.strokeBorder(moving ? Theme.accent : Color.primary.opacity(0.25), lineWidth: moving ? 1.5 : 1))
            .overlay(alignment: .top) {
                if display.isMain {
                    Capsule().fill(Color.primary.opacity(0.55))
                        .frame(height: 3)
                        .padding(.horizontal, 8)
                        .padding(.top, 5)
                }
            }
            .overlay {
                VStack(spacing: 2) {
                    Text(display.name)
                        .font(.nex(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("\(Int(display.bounds.width)) × \(Int(display.bounds.height))")
                        .font(.nex(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }
            .contentShape(shape)
            .help(display.isMain
                  ? "The main display, with the menu bar. Drag to move"
                  : "Drag to move. Right-click to make it the main display")
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(display.name)\(display.isMain ? ", main display" : "")")
    }

    /// Lands the display against the nearest edge of the others and applies
    /// the whole arrangement in one change.
    private func drop(_ display: DisplayArrangement, by translation: CGSize, scale: CGFloat) {
        let moved = display.bounds.offsetBy(dx: translation.width / scale, dy: translation.height / scale)
        let others = shown.filter { $0.id != display.id }.map(\.bounds)
        let origin = others.isEmpty ? display.bounds.origin : DisplayArrangementSupport.snap(moved, to: others)
        var origins = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0.bounds.origin) })
        origins[display.id] = origin
        withAnimation(appearance.motion.spring) {
            dragging = nil
            offset = .zero
            if origin != display.bounds.origin { service.arrange(origins) }
        }
    }
}
