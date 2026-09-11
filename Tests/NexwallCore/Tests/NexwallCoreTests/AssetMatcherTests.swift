import Foundation
import Testing
@testable import NexwallCore

private func asset(_ width: Int, _ height: Int, _ name: String = "a") -> MediaAsset {
    MediaAsset(url: URL(fileURLWithPath: "/tmp/\(name).mov"),
               pixelWidth: width, pixelHeight: height, duration: 60, codec: "hvc1")
}

private let ultrawide = DisplayTarget(id: 1, name: "LG 34", pixelWidth: 3440, pixelHeight: 1440)
private let macbook = DisplayTarget(id: 2, name: "Built-in", pixelWidth: 2560, pixelHeight: 1664)

@Test func displayTargetComputesAspectAndPixelCount() {
    #expect(abs(ultrawide.aspect - 2.3888) < 0.001)
    #expect(ultrawide.pixelCount == 4_953_600)
    #expect(ultrawide.geometryKey == "3440x1440")
    #expect(ultrawide.resolutionLabel == "3440 × 1440")
}

@Test func picksMatchingAspectOverHigherResolution() {
    let uw = asset(3440, 1440, "uw")
    let uhd = asset(3840, 2160, "uhd")
    #expect(AssetMatcher.best(for: ultrawide, from: [uhd, uw]) == uw)
}

@Test func picksNativeVariantForBuiltInDisplay() {
    let uw = asset(3440, 1440, "uw")
    let mb = asset(2560, 1664, "mb")
    #expect(AssetMatcher.best(for: macbook, from: [uw, mb]) == mb)
}

@Test func prefersNotUpscalingWhenAspectsTie() {
    let small = asset(1280, 832, "small")
    let exact = asset(2560, 1664, "exact")
    #expect(AssetMatcher.best(for: macbook, from: [small, exact]) == exact)
}

@Test func returnsNilForEmptyLibrary() {
    #expect(AssetMatcher.best(for: macbook, from: []) == nil)
}

@Test func fallsBackToClosestAspectWhenNoExactMatch() {
    let sixteenNine = asset(3840, 2160, "169")
    let twentyOneNine = asset(3440, 1440, "219")
    #expect(AssetMatcher.best(for: macbook, from: [twentyOneNine, sixteenNine]) == sixteenNine)
}

@Test func zeroHeightAssetFallsBackToSixteenNine() {
    let broken = asset(1920, 0, "broken")
    #expect(abs(broken.aspect - 16.0 / 9.0) < 0.001)
}
