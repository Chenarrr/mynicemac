import Foundation
import Observation

/// Runs what `RenderQueueState` decides. One `Task` per job, kept so a cancel reaches
/// the encoder instead of only forgetting about it.
///
/// This is the whole reason the `isRendering` boolean is gone: that flag answered
/// "is something encoding?" with yes and then dropped the second request on the floor.
@MainActor
@Observable
final class RenderQueue {
    private(set) var state = RenderQueueState()
    private var tasks: [String: Task<Void, Never>] = [:]

    /// Injected by `AppModel`: how to actually render one request.
    var perform: (RenderRequest, @Sendable @escaping (Double) -> Void) async throws -> Void
        = { _, _ in }
    var onProgress: ((RenderRequest, Double) -> Void)?
    var onFinish: ((RenderRequest, Error?) -> Void)?

    var isBusy: Bool { state.isBusy }

    /// How many encodes may run at once, from `RenderConcurrency`. Re-read on every pump
    /// so heat or unplugging narrows the queue without restarting the app.
    private var concurrencyLimit: Int {
        RenderConcurrency.limit(processorCount: ProcessInfo.processInfo.activeProcessorCount,
                                thermal: ProcessInfo.processInfo.thermalState,
                                onBattery: onBattery())
    }

    /// Injected by `AppModel`, which owns the IOKit power read.
    var onBattery: () -> Bool = { false }

    func submit(_ request: RenderRequest) {
        guard state.enqueue(request) else { return }
        pump()
    }

    func cancel(_ id: String) {
        guard state.cancel(id) else { return }
        tasks[id]?.cancel()
        tasks[id] = nil
        pump()
    }

    func cancelAll() {
        state.cancelAll()
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }

    private func pump() {
        let limit = concurrencyLimit
        // Zero means the machine is too hot to encode at all: hold everything queued and
        // start again when the thermal notification arrives.
        while let next = state.startNext(limit: limit) { start(next) }
    }

    /// Called when the thermal state or power source changes.
    func reconsiderConcurrency() { pump() }

    private func start(_ request: RenderRequest) {
        tasks[request.id] = Task { @MainActor [weak self] in
            guard let self else { return }
            var failure: Error?
            do {
                try await self.perform(request) { value in
                    Task { @MainActor in self.onProgress?(request, value) }
                }
            } catch {
                // A cancelled encode is not a failure worth alerting about.
                failure = Task.isCancelled ? nil : error
            }
            self.tasks[request.id] = nil
            self.state.finish(request.id)
            self.onFinish?(request, failure)
            self.pump()
        }
    }
}
