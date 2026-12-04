import Synchronization

/// A gate the test opens by hand, so completion order never depends on timing.
/// `open()` is synchronous so a test can release work without suspending.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var hasEntered = false
        var waiters: [CheckedContinuation<Void, Never>] = []
        var enteredWaiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// Called by the work under test; suspends until `open()`.
    func wait() async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> [CheckedContinuation<Void, Never>] in
                state.hasEntered = true
                let entered = state.enteredWaiters
                state.enteredWaiters = []
                if state.isOpen {
                    return entered + [continuation]
                }
                state.waiters.append(continuation)
                return entered
            }
            for continuation in ready {
                continuation.resume()
            }
        }
    }

    /// Suspends until some work has called `wait()`.
    func untilEntered() async {
        await withCheckedContinuation { continuation in
            let resumeNow = state.withLock { state -> Bool in
                if state.hasEntered {
                    return true
                }
                state.enteredWaiters.append(continuation)
                return false
            }
            if resumeNow {
                continuation.resume()
            }
        }
    }

    func open() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.isOpen = true
            let waiters = state.waiters
            state.waiters = []
            return waiters
        }
        for continuation in waiters {
            continuation.resume()
        }
    }
}

extension Gate {
    /// Races `task` against a `limit` timer and returns which came first: true if `task` finished
    /// first, false if the timer did. When the timer fires it also opens this gate. Either way the
    /// call returns only after both have finished (a task group waits for its children), so it hangs
    /// only if `task` is stuck on something other than this gate.
    func finishes(_ task: Task<Void, Never>, within limit: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await task.value
                return true
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                self.open()
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}
