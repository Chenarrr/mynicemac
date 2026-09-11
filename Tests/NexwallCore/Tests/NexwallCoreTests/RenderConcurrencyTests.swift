import Foundation
import Testing
@testable import NexwallCore

@Test func concurrencyScalesWithCoresButIsCapped() {
    #expect(RenderConcurrency.limit(processorCount: 10, thermal: .nominal, onBattery: false) == 2)
    #expect(RenderConcurrency.limit(processorCount: 12, thermal: .nominal, onBattery: false) == 3)
    #expect(RenderConcurrency.limit(processorCount: 2, thermal: .nominal, onBattery: false) == 1)
    #expect(RenderConcurrency.limit(processorCount: 64, thermal: .nominal, onBattery: false) == 3)
}

@Test func heatAndBatteryNarrowItToOne() {
    #expect(RenderConcurrency.limit(processorCount: 10, thermal: .serious, onBattery: false) == 1)
    #expect(RenderConcurrency.limit(processorCount: 10, thermal: .nominal, onBattery: true) == 1)
    #expect(RenderConcurrency.limit(processorCount: 10, thermal: .critical, onBattery: false) == 0)
}

@Test func queueRunsSeveralJobsWhenTheLimitAllowsIt() {
    var queue = RenderQueueState()
    for name in ["a", "b", "c"] {
        _ = queue.enqueue(RenderRequest(id: name, entryID: UUID(), geometryKey: "1x1",
                                        displayID: 1, isBlocking: false))
    }
    #expect(queue.startNext(limit: 2)?.id == "a")
    #expect(queue.startNext(limit: 2)?.id == "b")
    #expect(queue.startNext(limit: 2) == nil)
    #expect(queue.running.count == 2)
    queue.finish("a")
    #expect(queue.startNext(limit: 2)?.id == "c")
}
