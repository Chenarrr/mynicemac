import SwiftUI

/// A symbol on a small glossy squircle in the accent, the way a feature's
/// icon reads in System Settings. Grey and flat while `active` is false.
struct NexIconTile: View {
    let symbol: String
    var size: CGFloat = 30
    var tint: Color?
    var active = true
    @ObservedObject private var appearance = AppAppearanceController.shared

    var body: some View {
        let color = tint ?? appearance.accent
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        shape
            .fill(active
                  ? AnyShapeStyle(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.7)],
                                                 startPoint: .top, endPoint: .bottom))
                  : AnyShapeStyle(Color.secondary.opacity(0.2)))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(active ? 0.22 : 0.06), .clear],
                                               startPoint: .top, endPoint: .center)))
            .overlay(shape.strokeBorder(.white.opacity(active ? 0.18 : 0.06), lineWidth: 0.5))
            .shadow(color: active ? color.opacity(0.35) : .clear, radius: 3, y: 1)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            )
            .accessibilityHidden(true)
    }
}
