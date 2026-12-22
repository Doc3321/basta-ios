import Foundation

/// One request answered later by a delegate (a location reading), shared by everyone who asks
/// while it is on its way. Every caller always gets an answer: the value, or nil on failure or
/// after the timeout. A second call never leaves the first one waiting.
@MainActor
public final class SharedWait<Value: Sendable> {
    private var waiters: [CheckedContinuation<Value?, Never>] = []
    private var generation = 0

    public init() {}

    public var isWaiting: Bool { !waiters.isEmpty }

    /// Waits for `finish`; only the first caller runs `start`.
    public func value(timeout: Duration, start: @MainActor () -> Void) async -> Value? {
        await withCheckedContinuation { (cont: CheckedContinuation<Value?, Never>) in
            waiters.append(cont)
            guard waiters.count == 1 else { return }
            generation += 1
            let current = generation
            start()
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.expire(current)
            }
        }
    }

    /// The answer for everyone waiting now (nothing when nobody is).
    public func finish(_ value: Value?) {
        let all = waiters
        waiters = []
        for waiter in all { waiter.resume(returning: value) }
    }

    /// An old request's timeout never ends a newer one.
    private func expire(_ asked: Int) {
        if asked == generation { finish(nil) }
    }
}
