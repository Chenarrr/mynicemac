import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Testing
@testable import NexwallCore

/// A source split left to right: red | green | blue.
private func stripes(width: Int, height: Int) -> CIImage {
    let third = CGFloat(width) / 3
    let size = CGSize(width: CGFloat(width), height: CGFloat(height))
    let red = CIImage(color: .red)
        .cropped(to: CGRect(x: 0, y: 0, width: third, height: size.height))
    let green = CIImage(color: .green)
        .cropped(to: CGRect(x: third, y: 0, width: third, height: size.height))
    let blue = CIImage(color: .blue)
        .cropped(to: CGRect(x: third * 2, y: 0, width: third, height: size.height))
    return green.composited(over: blue).composited(over: red)
        .cropped(to: CGRect(origin: .zero, size: size))
}

/// A source split bottom to top: red | green | blue.
private func bands(width: Int, height: Int) -> CIImage {
    let third = CGFloat(height) / 3
    let size = CGSize(width: CGFloat(width), height: CGFloat(height))
    let red = CIImage(color: .red)
        .cropped(to: CGRect(x: 0, y: 0, width: size.width, height: third))
    let green = CIImage(color: .green)
        .cropped(to: CGRect(x: 0, y: third, width: size.width, height: third))
    let blue = CIImage(color: .blue)
        .cropped(to: CGRect(x: 0, y: third * 2, width: size.width, height: third))
    return green.composited(over: blue).composited(over: red)
        .cropped(to: CGRect(origin: .zero, size: size))
}

private let context = CIContext(options: [.useSoftwareRenderer: true])

private func averageColor(_ image: CIImage) -> (r: UInt8, g: UInt8, b: UInt8) {
    let filter = CIFilter.areaAverage()
    filter.inputImage = image
    filter.extent = image.extent
    var pixel = [UInt8](repeating: 0, count: 4)
    context.render(filter.outputImage!, toBitmap: &pixel, rowBytes: 4,
                   bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    return (pixel[0], pixel[1], pixel[2])
}

private func target(_ width: Int, _ height: Int) -> DisplayTarget {
    DisplayTarget(id: 1, name: "T", pixelWidth: width, pixelHeight: height)
}

private func asset(_ width: Int, _ height: Int) -> MediaAsset {
    MediaAsset(url: URL(fileURLWithPath: "/tmp/a.mov"),
               pixelWidth: width, pixelHeight: height, duration: 5, codec: "hvc1")
}

/// The arithmetic is covered by RenderPlanTests. These assert the pixels actually land
/// where the arithmetic says — a sign flip in the crop translate passes every geometry
/// test and still puts the wrong third of the frame on screen.
@Test func centreCropKeepsTheMiddleStripe() {
    let plan = RenderPlan.plan(asset: asset(3000, 1000), for: target(1000, 1000))
    let pixel = averageColor(Transcoder.fit(stripes(width: 3000, height: 1000), to: plan))
    #expect(pixel.g > 200)
    #expect(pixel.r < 60 && pixel.b < 60)
}

@Test func leadingAnchorKeepsTheLeftStripe() {
    let plan = RenderPlan.plan(asset: asset(3000, 1000), for: target(1000, 1000),
                               fit: .fill, anchor: .leading)
    let pixel = averageColor(Transcoder.fit(stripes(width: 3000, height: 1000), to: plan))
    #expect(pixel.r > 200)
    #expect(pixel.g < 60 && pixel.b < 60)
}

@Test func trailingAnchorKeepsTheRightStripe() {
    let plan = RenderPlan.plan(asset: asset(3000, 1000), for: target(1000, 1000),
                               fit: .fill, anchor: .trailing)
    let pixel = averageColor(Transcoder.fit(stripes(width: 3000, height: 1000), to: plan))
    #expect(pixel.b > 200)
}

@Test func topAnchorKeepsTheTopBand() {
    let plan = RenderPlan.plan(asset: asset(1000, 3000), for: target(1000, 1000),
                               fit: .fill, anchor: .top)
    let pixel = averageColor(Transcoder.fit(bands(width: 1000, height: 3000), to: plan))
    // CoreImage's origin is bottom-left, so the visual top is the blue band.
    #expect(pixel.b > 200)
}

@Test func bottomAnchorKeepsTheBottomBand() {
    let plan = RenderPlan.plan(asset: asset(1000, 3000), for: target(1000, 1000),
                               fit: .fill, anchor: .bottom)
    let pixel = averageColor(Transcoder.fit(bands(width: 1000, height: 3000), to: plan))
    #expect(pixel.r > 200)
}

@Test func containLetterboxesWithBlackAndKeepsEverything() {
    let plan = RenderPlan.plan(asset: asset(3000, 1000), for: target(1000, 1000), fit: .contain)
    let fitted = Transcoder.fit(stripes(width: 3000, height: 1000), to: plan)
    #expect(fitted.extent.width == 1000)
    #expect(fitted.extent.height == 1000)

    // All three stripes survive, over black bars: every channel present, none saturated.
    let pixel = averageColor(fitted)
    #expect(pixel.r > 20 && pixel.g > 20 && pixel.b > 20)
    #expect(pixel.r < 120 && pixel.g < 120 && pixel.b < 120)
}

@Test func panoramaSlicesCutDifferentThirds() {
    let source = asset(3000, 1000)
    let slices = PanoramaLayout.slices(for: [
        PanoramaDisplay(id: 1, originX: 0, originY: 0, pixelWidth: 1000, pixelHeight: 1000),
        PanoramaDisplay(id: 2, originX: 1000, originY: 0, pixelWidth: 1000, pixelHeight: 1000),
        PanoramaDisplay(id: 3, originX: 2000, originY: 0, pixelWidth: 1000, pixelHeight: 1000),
    ])
    let image = stripes(width: 3000, height: 1000)

    let left = averageColor(Transcoder.fit(
        image, to: RenderPlan.plan(asset: source, for: target(1000, 1000), slice: slices[1]!)))
    let middle = averageColor(Transcoder.fit(
        image, to: RenderPlan.plan(asset: source, for: target(1000, 1000), slice: slices[2]!)))
    let right = averageColor(Transcoder.fit(
        image, to: RenderPlan.plan(asset: source, for: target(1000, 1000), slice: slices[3]!)))

    #expect(left.r > 200)
    #expect(middle.g > 200)
    #expect(right.b > 200)
}
