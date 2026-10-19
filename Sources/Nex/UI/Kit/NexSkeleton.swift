import SwiftUI

/// A soft light sweeping across a placeholder while its value is on the
/// way, in place of a bare dash. Still when Reduce Motion is on.
struct NexShimmer: ViewModifier {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        if active {
            content
                .redacted(reason: .placeholder)
                .overlay {
                    if !reduceMotion {
                        GeometryReader { proxy in
                            LinearGradient(colors: [.clear, .white.opacity(0.35), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: proxy.size.width * 0.6)
                                .offset(x: proxy.size.width * phase)
                        }
                        .mask(content.redacted(reason: .placeholder))
                        .allowsHitTesting(false)
                    }
                }
                .onAppear {
                    guard !reduceMotion else { return }
                    phase = -1
                    withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { phase = 1.4 }
                }
        } else {
            content
        }
    }
}

extension View {
    /// Shows the view as a shimmering placeholder while `active`.
    func nexSkeleton(_ active: Bool) -> some View { modifier(NexShimmer(active: active)) }
}
