import Foundation

/// How one display wants its copy cut: the fit, the crop anchor, and — when a source is
/// spanning the whole arrangement — which slice of it belongs on this screen.
///
/// This is what separates two variants of the same geometry. Without it, a second monitor
/// of identical size but a different crop would overwrite the first one's file.
public struct VariantStyle: Hashable, Sendable {
    public var fit: RenderPlan.Fit
    public var anchor: RenderPlan.Anchor
    /// Non-nil when this display shows part of a source stretched across every screen.
    public var span: PanoramaSlice?

    public init(fit: RenderPlan.Fit = .fill,
                anchor: RenderPlan.Anchor = .center,
                span: PanoramaSlice? = nil) {
        self.fit = fit
        self.anchor = anchor
        self.span = span
    }

    public var isDefault: Bool { fit == .fill && anchor == .center && span == nil }

    /// Appended to the geometry when the style is not the default, so "the 3440×1440
    /// copy" and "the 3440×1440 copy cropped from the top" are different files.
    public var keySuffix: String {
        if let span {
            return "-span\(Int((span.originX * 1000).rounded()))"
                + "x\(Int((span.width * 1000).rounded()))"
        }
        guard !isDefault else { return "" }
        return "-\(fit.rawValue)-\(anchor.rawValue)"
    }
}
