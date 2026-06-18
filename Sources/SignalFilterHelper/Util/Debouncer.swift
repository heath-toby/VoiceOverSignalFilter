import Foundation

/// Trailing-edge debouncer with a maximum wait. Rapid calls coalesce into
/// one fire, but a sustained burst is guaranteed to fire at least every
/// `maxWait`. Without the cap, Signal's cascading React renders would
/// keep rescheduling the timer forever and the scanner would never run.
final class Debouncer {
    private let delay: TimeInterval
    private let maxWait: TimeInterval
    private let queue: DispatchQueue
    private var workItem: DispatchWorkItem?
    private var firstScheduleAt: Date?
    private var lastBlock: (() -> Void)?

    init(delay: TimeInterval = 0.18,
         maxWait: TimeInterval = 0.5,
         queue: DispatchQueue = .main) {
        self.delay = delay
        self.maxWait = maxWait
        self.queue = queue
    }

    func schedule(_ block: @escaping () -> Void) {
        lastBlock = block

        let now = Date()
        if firstScheduleAt == nil { firstScheduleAt = now }
        let elapsed = now.timeIntervalSince(firstScheduleAt ?? now)
        let remaining = max(0, maxWait - elapsed)
        let nextDelay = min(delay, remaining)

        workItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.firstScheduleAt = nil
            self.workItem = nil
            self.lastBlock?()
            self.lastBlock = nil
        }
        workItem = item
        queue.asyncAfter(deadline: .now() + nextDelay, execute: item)
    }

    func cancel() {
        workItem?.cancel()
        workItem = nil
        lastBlock = nil
        firstScheduleAt = nil
    }
}
