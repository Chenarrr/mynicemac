import Testing
@testable import NexwallCore

private let builtIn = DisplayTarget(id: 1, name: "Built-in", pixelWidth: 3420, pixelHeight: 2224)
private let ultrawide = DisplayTarget(id: 2, name: "LG 34", pixelWidth: 3440, pixelHeight: 1440)

@Test func noChangeKeepsEverything() {
    let diff = ScreenDiff.between(existing: [builtIn], current: [builtIn])
    #expect(diff.isEmpty)
    #expect(diff.kept == [builtIn])
}

@Test func attachingASecondDisplayLeavesTheFirstAlone() {
    let diff = ScreenDiff.between(existing: [builtIn], current: [builtIn, ultrawide])
    #expect(diff.kept == [builtIn])
    #expect(diff.added == [ultrawide])
    #expect(diff.removed.isEmpty)
}

@Test func detachingRemovesOnlyThatDisplay() {
    let diff = ScreenDiff.between(existing: [builtIn, ultrawide], current: [builtIn])
    #expect(diff.kept == [builtIn])
    #expect(diff.removed == [ultrawide.id])
    #expect(diff.added.isEmpty)
}

@Test func resolutionChangeRebuildsOnlyThatDisplay() {
    // Same display id, scaled mode changed: the old variant no longer fits.
    let rescaled = DisplayTarget(id: 1, name: "Built-in", pixelWidth: 2560, pixelHeight: 1664)
    let diff = ScreenDiff.between(existing: [builtIn, ultrawide],
                                  current: [rescaled, ultrawide])
    #expect(diff.kept == [ultrawide])
    #expect(diff.added == [rescaled])
    #expect(diff.removed == [builtIn.id])
}

@Test func renamingADisplayCountsAsAChange() {
    // Name is part of identity for the UI, so a rename refreshes that window.
    let renamed = DisplayTarget(id: 1, name: "Studio Display", pixelWidth: 3420, pixelHeight: 2224)
    let diff = ScreenDiff.between(existing: [builtIn], current: [renamed])
    #expect(diff.added == [renamed])
    #expect(diff.removed == [builtIn.id])
}

@Test func everythingGoneRemovesAll() {
    let diff = ScreenDiff.between(existing: [builtIn, ultrawide], current: [])
    #expect(diff.removed.sorted() == [builtIn.id, ultrawide.id].sorted())
    #expect(diff.added.isEmpty)
    #expect(diff.kept.isEmpty)
}

@Test func firstRunAddsEverything() {
    let diff = ScreenDiff.between(existing: [], current: [builtIn, ultrawide])
    #expect(diff.added == [builtIn, ultrawide])
    #expect(diff.removed.isEmpty)
    #expect(!diff.isEmpty)
}
