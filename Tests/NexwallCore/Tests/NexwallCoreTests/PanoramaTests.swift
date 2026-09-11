import Foundation
import Testing
@testable import NexwallCore

private func display(_ id: UInt32, x: Int, width: Int, height: Int) -> PanoramaDisplay {
    PanoramaDisplay(id: id, originX: x, originY: 0, pixelWidth: width, pixelHeight: height)
}

@Test func twoIdenticalDisplaysSplitTheSourceInHalf() {
    let slices = PanoramaLayout.slices(for: [
        display(1, x: 0, width: 1920, height: 1080),
        display(2, x: 1920, width: 1920, height: 1080),
    ])
    #expect(slices[1]?.originX == 0.0)
    #expect(slices[1]?.width == 0.5)
    #expect(slices[2]?.originX == 0.5)
    #expect(slices[2]?.width == 0.5)
}

@Test func widerDisplayTakesAProportionallyWiderSlice() {
    let slices = PanoramaLayout.slices(for: [
        display(1, x: 0, width: 3440, height: 1440),
        display(2, x: 3440, width: 1720, height: 1440),
    ])
    #expect(abs((slices[1]?.width ?? 0) - 2.0 / 3.0) < 0.001)
    #expect(abs((slices[2]?.width ?? 0) - 1.0 / 3.0) < 0.001)
}

@Test func gapsInTheArrangementDoNotShiftSlices() {
    // A 200px gap between screens is desk space, not pixels: slices stay contiguous.
    let slices = PanoramaLayout.slices(for: [
        display(1, x: 0, width: 1000, height: 1000),
        display(2, x: 1200, width: 1000, height: 1000),
    ])
    #expect(slices[1]?.width == 0.5)
    #expect(slices[2]?.originX == 0.5)
}

@Test func displaysAreOrderedLeftToRightNotByArrival() {
    let slices = PanoramaLayout.slices(for: [
        display(2, x: 1920, width: 1920, height: 1080),
        display(1, x: 0, width: 1920, height: 1080),
    ])
    #expect(slices[1]?.originX == 0.0)
    #expect(slices[2]?.originX == 0.5)
}

@Test func oneDisplayGetsTheWholeFrame() {
    let slices = PanoramaLayout.slices(for: [display(1, x: 0, width: 2560, height: 1600)])
    #expect(slices[1]?.originX == 0.0)
    #expect(slices[1]?.width == 1.0)
}

@Test func noDisplaysMeansNoSlices() {
    #expect(PanoramaLayout.slices(for: []).isEmpty)
}

@Test func aSlicedPlanCropsItsOwnPartOfTheSource() {
    let source = MediaAsset(url: URL(fileURLWithPath: "/tmp/wide.mov"),
                            pixelWidth: 3840, pixelHeight: 1080, duration: 10, codec: "hvc1")
    let left = DisplayTarget(id: 1, name: "L", pixelWidth: 1920, pixelHeight: 1080)
    let right = DisplayTarget(id: 2, name: "R", pixelWidth: 1920, pixelHeight: 1080)
    let slices = PanoramaLayout.slices(for: [
        display(1, x: 0, width: 1920, height: 1080),
        display(2, x: 1920, width: 1920, height: 1080),
    ])

    let leftPlan = RenderPlan.plan(asset: source, for: left, slice: slices[1]!)
    let rightPlan = RenderPlan.plan(asset: source, for: right, slice: slices[2]!)

    #expect(leftPlan.outputWidth == 1920 && leftPlan.outputHeight == 1080)
    #expect(leftPlan.cropX == 0)
    #expect(rightPlan.cropX == 1920)
    #expect(leftPlan.cropY == 0 && rightPlan.cropY == 0)
}

@Test func defaultStyleKeepsTheBareGeometryKey() {
    #expect(VariantStyle().keySuffix == "")
    #expect(Library.key(3440, 1440, style: VariantStyle()) == "3440x1440")
}

@Test func nonDefaultStylesGetTheirOwnVariantFile() {
    let cropped = VariantStyle(fit: .fill, anchor: .top)
    let letterboxed = VariantStyle(fit: .contain, anchor: .center)
    let left = VariantStyle(span: PanoramaSlice(originX: 0, width: 0.5))
    let right = VariantStyle(span: PanoramaSlice(originX: 0.5, width: 0.5))

    let keys = [cropped, letterboxed, left, right].map { Library.key(1920, 1080, style: $0) }
    #expect(Set(keys).count == 4)
    #expect(keys.allSatisfy { $0.hasPrefix("1920x1080-") })
}

@Test func variantsAreStoredAndFoundByStyle() {
    let id = UUID()
    var library = Library(entries: [
        LibraryEntry(id: id, displayName: "a", originalURL: URL(fileURLWithPath: "/tmp/a.mov")),
    ])
    let top = VariantStyle(fit: .fill, anchor: .top)
    library.addVariant(URL(fileURLWithPath: "/tmp/plain.mov"), to: id, width: 1920, height: 1080)
    library.addVariant(URL(fileURLWithPath: "/tmp/top.mov"), to: id,
                       width: 1920, height: 1080, style: top)

    #expect(library.variant(of: id, forWidth: 1920, height: 1080)?.lastPathComponent
            == "plain.mov")
    #expect(library.variant(of: id, forWidth: 1920, height: 1080, style: top)?.lastPathComponent
            == "top.mov")
}
