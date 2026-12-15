import Foundation
import QuartzCore

/// Leading+trailing coalescing scheduler backed by `DispatchWorkItem` and `CACurrentMediaTime()`.
@MainActor
final class CoalescingScheduler<Value> {
    private(set) var pending: Value?
    private var pendingDeliver: (@MainActor (Value) -> CFTimeInterval)?
    private nonisolated(unsafe) var workItem: DispatchWorkItem?
    private var nextAllowedTime: CFTimeInterval = 0
    private var generation: UInt64 = 0

    deinit { workItem?.cancel() }

    func schedule(_ value: Value, deliver: @escaping @MainActor (Value) -> CFTimeInterval) {
        let now = CACurrentMediaTime()
        if workItem == nil, now >= nextAllowedTime {
            run(value, deliver: deliver)
            return
        }
        pending = value
        pendingDeliver = deliver
        guard workItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.workItem = nil
                guard let value = self.pending, let deliver = self.pendingDeliver else { return }
                self.pending = nil
                self.pendingDeliver = nil
                self.run(value, deliver: deliver)
            }
        }
        workItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, nextAllowedTime - now), execute: work)
    }

    func flush(_ deliver: @escaping @MainActor (Value) -> CFTimeInterval) {
        guard let value = cancel(resetCooldown: false) else { return }
        run(value, deliver: deliver)
    }

    @discardableResult
    func cancel(resetCooldown: Bool = true) -> Value? {
        generation &+= 1
        workItem?.cancel()
        workItem = nil
        if resetCooldown {
            nextAllowedTime = 0
        }
        let value = pending
        pending = nil
        pendingDeliver = nil
        return value
    }

    private func run(_ value: Value, deliver: @MainActor (Value) -> CFTimeInterval) {
        let token = generation
        let next = deliver(value)
        if generation == token {
            nextAllowedTime = next
        }
    }
}
