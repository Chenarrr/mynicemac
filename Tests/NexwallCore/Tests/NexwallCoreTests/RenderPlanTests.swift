import Foundation
import Testing
@testable import NexwallCore

private func asset(_ width: Int, _ height: Int) -> MediaAsset {
    MediaAsset(url: URL(fileURLWithPath: "/tmp/a.mov"),
               pixelWidth: width, pixelHeight: height, duration: 90, codec: "hvc1")
}

@Test func outputAlwaysMatchesDisplayExactly() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    let plan = RenderPlan.plan(asset: asset(3840, 2160), for: target)
    #expect(plan.outputWidth == 3440)
    #expect(plan.outputHeight == 1440)
}

@Test func scalesToCoverThenCropsVertically() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    let plan = RenderPlan.plan(asset: asset(3840, 2160), for: target)
    #expect(plan.scaledWidth == 3440)
    #expect(plan.scaledHeight == 1936)
    #expect(plan.cropX == 0)
    #expect(plan.cropY == (1936 - 1440) / 2)
}

@Test func scalesToCoverThenCropsHorizontally() {
    let target = DisplayTarget(id: 2, name: "Built-in", pixelWidth: 2560, pixelHeight: 1664)
    let plan = RenderPlan.plan(asset: asset(3840, 2160), for: target)
    #expect(plan.scaledHeight == 1664)
    #expect(plan.scaledWidth == 2958)
    #expect(plan.cropY == 0)
    #expect(plan.cropX == (2958 - 2560) / 2)
}

@Test func scaledDimensionsAreAlwaysEven() {
    let target = DisplayTarget(id: 3, name: "Odd", pixelWidth: 1367, pixelHeight: 769)
    let plan = RenderPlan.plan(asset: asset(1920, 1080), for: target)
    #expect(plan.scaledWidth % 2 == 0)
    #expect(plan.scaledHeight % 2 == 0)
}

@Test func flagsUpscaleWhenSourceIsSmaller() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    #expect(RenderPlan.plan(asset: asset(1920, 1080), for: target).isUpscale == true)
    #expect(RenderPlan.plan(asset: asset(3840, 2160), for: target).isUpscale == false)
}

@Test func bitrateScalesWithPixelsAndStaysInBounds() {
    let small = DisplayTarget(id: 1, name: "small", pixelWidth: 1280, pixelHeight: 720)
    let huge = DisplayTarget(id: 2, name: "huge", pixelWidth: 7680, pixelHeight: 4320)
    let uw = DisplayTarget(id: 3, name: "uw", pixelWidth: 3440, pixelHeight: 1440)

    #expect(RenderPlan.plan(asset: asset(3840, 2160), for: small).bitrate == 6_000_000)
    #expect(RenderPlan.plan(asset: asset(3840, 2160), for: huge).bitrate == 30_000_000)
    let mid = RenderPlan.plan(asset: asset(3840, 2160), for: uw).bitrate
    #expect(mid > 6_000_000 && mid < 30_000_000)
}

@Test func degenerateSourceSizeDoesNotDivideByZero() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    let plan = RenderPlan.plan(asset: asset(0, 0), for: target)
    #expect(plan.outputWidth == 3440)
    #expect(plan.scaledWidth >= 3440)
}

@Test func estimatesFileSize() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    let plan = RenderPlan.plan(asset: asset(3840, 2160), for: target)
    let bytes = plan.estimatedBytes(forSeconds: 90)
    #expect(bytes > 100_000_000 && bytes < 400_000_000)
}

@Test func identityPlanWhenSourceAlreadyMatchesTheDisplay() {
    let target = DisplayTarget(id: 1, name: "Studio", pixelWidth: 3440, pixelHeight: 1440)
    #expect(RenderPlan.plan(asset: asset(3440, 1440), for: target).isIdentity == true)
}

@Test func croppingPlanIsNotIdentity() {
    let target = DisplayTarget(id: 1, name: "Studio", pixelWidth: 3440, pixelHeight: 1440)
    #expect(RenderPlan.plan(asset: asset(3840, 2160), for: target).isIdentity == false)
}

@Test func upscalingPlanIsNotIdentity() {
    let target = DisplayTarget(id: 1, name: "Studio", pixelWidth: 3440, pixelHeight: 1440)
    #expect(RenderPlan.plan(asset: asset(1920, 804), for: target).isIdentity == false)
}

@Test func topAnchorCropsFromTheBottom() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    let plan = RenderPlan.plan(asset: asset(3840, 2160), for: target, fit: .fill, anchor: .top)
    #expect(plan.cropX == 0)
    #expect(plan.cropY == plan.scaledHeight - plan.outputHeight)
}

@Test func bottomAnchorKeepsTheBottomEdge() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    #expect(RenderPlan.plan(asset: asset(3840, 2160), for: target,
                            fit: .fill, anchor: .bottom).cropY == 0)
}

@Test func leadingAndTrailingAnchorsPickASideHorizontally() {
    let target = DisplayTarget(id: 1, name: "Square", pixelWidth: 1000, pixelHeight: 1000)
    let leading = RenderPlan.plan(asset: asset(3000, 1000), for: target,
                                  fit: .fill, anchor: .leading)
    let trailing = RenderPlan.plan(asset: asset(3000, 1000), for: target,
                                   fit: .fill, anchor: .trailing)
    #expect(leading.cropX == 0)
    #expect(trailing.cropX == trailing.scaledWidth - trailing.outputWidth)
}

@Test func containFitsInsideWithoutCropping() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    let plan = RenderPlan.plan(asset: asset(3840, 2160), for: target, fit: .contain)
    #expect(plan.scaledWidth <= plan.outputWidth)
    #expect(plan.scaledHeight <= plan.outputHeight)
    #expect(plan.cropX == 0 && plan.cropY == 0)
    #expect(plan.letterboxX == (3440 - plan.scaledWidth) / 2)
    #expect(plan.letterboxY == (1440 - plan.scaledHeight) / 2)
}

@Test func defaultsStayFillAndCentre() {
    let target = DisplayTarget(id: 1, name: "LG", pixelWidth: 3440, pixelHeight: 1440)
    let plan = RenderPlan.plan(asset: asset(3840, 2160), for: target)
    #expect(plan.cropY == (plan.scaledHeight - 1440) / 2)
    #expect(plan.letterboxX == 0 && plan.letterboxY == 0)
}
