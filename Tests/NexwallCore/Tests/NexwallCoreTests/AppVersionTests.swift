import Foundation
import Testing
@testable import NexwallCore

@Test func comparesSemanticVersionsNumericallyNotAsText() {
    #expect(AppVersion.isNewer("1.10.0", than: "1.9.0"))     // text compare says no
    #expect(AppVersion.isNewer("0.0.0", than: "1.99.99"))
    #expect(AppVersion.isNewer("1.0.1", than: "1.0.0"))
    #expect(!AppVersion.isNewer("1.0.0", than: "1.0.0"))
    #expect(!AppVersion.isNewer("1.0.0", than: "1.0.1"))
}

@Test func toleratesTagPrefixesAndShortVersions() {
    #expect(AppVersion.isNewer("v1.2.0", than: "1.1.0"))
    #expect(AppVersion.isNewer("1.2", than: "1.1.9"))
    #expect(!AppVersion.isNewer("garbage", than: "1.0.0"))
    #expect(!AppVersion.isNewer("1.0.0", than: "nonsense"))
}
