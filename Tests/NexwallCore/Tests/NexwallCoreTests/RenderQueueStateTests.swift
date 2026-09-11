import Foundation
import Testing
@testable import NexwallCore

private func request(_ name: String, blocking: Bool = false) -> RenderRequest {
    RenderRequest(id: name, entryID: UUID(), geometryKey: "3440x1440",
                  displayID: 1, isBlocking: blocking)
}

@Test func enqueueRejectsDuplicates() {
    var queue = RenderQueueState()
    #expect(queue.enqueue(request("a")) == true)
    #expect(queue.enqueue(request("a")) == false)
    #expect(queue.pending.count == 1)
}

@Test func blockingWorkJumpsTheQueue() {
    var queue = RenderQueueState()
    _ = queue.enqueue(request("background"))
    _ = queue.enqueue(request("visible", blocking: true))
    #expect(queue.startNext()?.id == "visible")
}

@Test func finishingLetsTheNextOneStart() {
    var queue = RenderQueueState()
    _ = queue.enqueue(request("a"))
    _ = queue.enqueue(request("b"))
    let first = queue.startNext()
    #expect(first?.id == "a")
    #expect(queue.startNext() == nil)     // one at a time until finished
    queue.finish("a")
    #expect(queue.startNext()?.id == "b")
}

@Test func cancelRemovesPendingAndReportsRunning() {
    var queue = RenderQueueState()
    _ = queue.enqueue(request("a"))
    _ = queue.enqueue(request("b"))
    _ = queue.startNext()
    #expect(queue.cancel("b") == true)
    #expect(queue.pending.isEmpty)
    #expect(queue.cancel("a") == true)    // running: caller must cancel the Task
    #expect(queue.running.isEmpty)
}

@Test func requestIdentityIsTheOutputItProduces() {
    let entry = UUID()
    #expect(RenderRequest.id(entry: entry, geometryKey: "1920x1080")
            == "\(entry.uuidString)-1920x1080")
}
