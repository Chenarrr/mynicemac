import Foundation
import Testing
@testable import NexwallCore

private let day = UUID(), night = UUID()

@Test func picksTheMatchingHalfOfThePair() {
    let pair = AppearancePair(light: day, dark: night)
    #expect(Appearance.entry(for: pair, isDark: false) == day)
    #expect(Appearance.entry(for: pair, isDark: true) == night)
    #expect(pair.isPaired)
}

@Test func halfAPairFallsBackToWhatExists() {
    #expect(Appearance.entry(for: AppearancePair(light: day, dark: nil), isDark: true) == day)
    #expect(Appearance.entry(for: AppearancePair(light: nil, dark: night), isDark: false) == night)
    #expect(Appearance.entry(for: AppearancePair(light: nil, dark: nil), isDark: true) == nil)
    #expect(AppearancePair(light: day, dark: nil).isPaired == false)
}
