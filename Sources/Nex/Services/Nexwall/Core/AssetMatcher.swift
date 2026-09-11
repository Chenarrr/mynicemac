import Foundation

/// Chooses the library video that will look best on a given display.
///
/// Aspect ratio dominates: a 21:9 file on a 16:10 panel loses a third of the frame
/// to cropping no matter how many pixels it has. Only when two candidates are the
/// same shape does resolution decide, and then not upscaling wins over being bigger.
public enum AssetMatcher {
    public static func best(for target: DisplayTarget, from assets: [MediaAsset]) -> MediaAsset? {
        assets.min { lhs, rhs in
            let dl = abs(lhs.aspect - target.aspect)
            let dr = abs(rhs.aspect - target.aspect)
            if abs(dl - dr) > 0.001 { return dl < dr }

            let lUpscales = lhs.pixelCount < target.pixelCount
            let rUpscales = rhs.pixelCount < target.pixelCount
            if lUpscales != rUpscales { return rUpscales }
            return lhs.pixelCount > rhs.pixelCount
        }
    }
}
