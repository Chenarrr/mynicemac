import Foundation
import Testing
@testable import NexwallCore

private let a = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
private let b = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
private let c = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!

@Test func sequentialRotationWrapsAround() {
    let settings = RotationSettings(interval: 600, isShuffled: false, seed: 0)
    #expect(Rotation.next(after: a, in: [a, b, c], settings: settings) == b)
    #expect(Rotation.next(after: c, in: [a, b, c], settings: settings) == a)
}

@Test func unknownCurrentStartsAtTheBeginning() {
    let settings = RotationSettings(interval: 600, isShuffled: false, seed: 0)
    #expect(Rotation.next(after: nil, in: [a, b, c], settings: settings) == a)
    #expect(Rotation.next(after: a, in: [], settings: settings) == nil)
}

@Test func shuffleIsStableForOneSeedAndDiffersAcrossSeeds() {
    let one = Rotation.order(of: [a, b, c],
                             settings: RotationSettings(interval: 60, isShuffled: true, seed: 7))
    let again = Rotation.order(of: [a, b, c],
                               settings: RotationSettings(interval: 60, isShuffled: true, seed: 7))
    let other = Rotation.order(of: [a, b, c],
                               settings: RotationSettings(interval: 60, isShuffled: true, seed: 8))
    #expect(one == again)
    #expect(Set(one) == Set([a, b, c]))
    #expect(one != other)
}

@Test func singleItemRotationNeverChanges() {
    let settings = RotationSettings(interval: 60, isShuffled: true, seed: 3)
    #expect(Rotation.next(after: a, in: [a], settings: settings) == a)
}

@Test func rotationIsOffUntilAnIntervalIsSet() {
    #expect(RotationSettings().isActive == false)
    #expect(RotationSettings(interval: 300).isActive == true)
}
