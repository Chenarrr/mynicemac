import Testing
@testable import NexwallCore

private let ac = PowerState(onBattery: false, lowPowerMode: false, batteryFraction: 1.0)

@Test func playsOnACWhenVisible() {
    #expect(PlaybackPolicy.decide(rules: PlaybackRules(), power: ac, isCovered: false) == .play)
}

@Test func pausesWhenCovered() {
    #expect(PlaybackPolicy.decide(rules: PlaybackRules(), power: ac, isCovered: true)
            == .pause(reason: "desktop covered"))
}

@Test func ignoresCoverWhenRuleDisabled() {
    var rules = PlaybackRules()
    rules.pauseWhenCovered = false
    #expect(PlaybackPolicy.decide(rules: rules, power: ac, isCovered: true) == .play)
}

@Test func pausesInLowPowerModeByDefault() {
    let power = PowerState(onBattery: true, lowPowerMode: true, batteryFraction: 0.9)
    #expect(PlaybackPolicy.decide(rules: PlaybackRules(), power: power, isCovered: false)
            == .pause(reason: "low power mode"))
}

@Test func pausesOnBatteryOnlyWhenAsked() {
    let power = PowerState(onBattery: true, lowPowerMode: false, batteryFraction: 0.9)
    #expect(PlaybackPolicy.decide(rules: PlaybackRules(), power: power, isCovered: false) == .play)

    var rules = PlaybackRules()
    rules.pauseOnBattery = true
    #expect(PlaybackPolicy.decide(rules: rules, power: power, isCovered: false)
            == .pause(reason: "on battery"))
}

@Test func pausesBelowBatteryThreshold() {
    let power = PowerState(onBattery: true, lowPowerMode: false, batteryFraction: 0.1)
    #expect(PlaybackPolicy.decide(rules: PlaybackRules(), power: power, isCovered: false)
            == .pause(reason: "battery below 20%"))
}

@Test func coverBeatsPowerReasons() {
    let power = PowerState(onBattery: true, lowPowerMode: true, batteryFraction: 0.05)
    #expect(PlaybackPolicy.decide(rules: PlaybackRules(), power: power, isCovered: true)
            == .pause(reason: "desktop covered"))
}

@Test func decisionExposesReasonForUI() {
    let decision = PlaybackPolicy.decide(rules: PlaybackRules(), power: ac, isCovered: true)
    #expect(decision.isPlaying == false)
    #expect(decision.reason == "desktop covered")
    #expect(PlaybackDecision.play.reason == nil)
}

@Test func seriousHeatPausesWhenAsked() {
    var rules = PlaybackRules()
    rules.pauseWhenHot = true
    let decision = PlaybackPolicy.decide(rules: rules,
                                         power: PowerState(onBattery: false,
                                                           lowPowerMode: false,
                                                           batteryFraction: 1),
                                         isCovered: false,
                                         thermal: .serious)
    #expect(decision.reason == "machine is hot")
}

@Test func heatIsIgnoredWhenTheRuleIsOff() {
    var rules = PlaybackRules()
    rules.pauseWhenHot = false
    #expect(PlaybackPolicy.decide(rules: rules,
                                  power: PowerState(onBattery: false, lowPowerMode: false,
                                                    batteryFraction: 1),
                                  isCovered: false,
                                  thermal: .serious).isPlaying)
}
