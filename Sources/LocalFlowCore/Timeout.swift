import Synchronization

public struct TimeoutError: Error, Equatable, CustomStringConvertible {
    public let seconds: Double

    public var description: String { "timed out after \(seconds)s" }
}

public func withTimeout<T: Sendable>(
    seconds: Double,
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let race = TimeoutRace<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            race.begin(continuation: continuation, seconds: seconds, operation: operation)
        }
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

final class TimeoutRace<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, any Error>?
        var isFinished = false
        var work: Task<Void, Never>?
        var timer: Task<Void, any Error>?
    }

    private let state = Mutex(State())

    func begin(
        continuation: CheckedContinuation<T, any Error>,
        seconds: Double,
        operation: @escaping @Sendable () async throws -> T
    ) {
        let alreadyFinished = state.withLock { state in
            if state.isFinished { return true }
            state.continuation = continuation
            return false
        }
        if alreadyFinished {
            continuation.resume(throwing: CancellationError())
            return
        }

        let work = Task {
            let result: Result<T, any Error>
            do {
                result = .success(try await operation())
            } catch {
                result = .failure(error)
            }
            self.finish(result)
        }
        let timer = Task {
            try await Task.sleep(for: .seconds(seconds))
            self.finish(.failure(TimeoutError(seconds: seconds)))
        }

        let finishedMeanwhile = state.withLock { state in
            if state.isFinished { return true }
            state.work = work
            state.timer = timer
            return false
        }
        if finishedMeanwhile {
            work.cancel()
            timer.cancel()
        }
    }

    func finish(_ result: Result<T, any Error>) {
        let taken = state.withLock { state -> (CheckedContinuation<T, any Error>?, Task<Void, Never>?, Task<Void, any Error>?)? in
            if state.isFinished { return nil }
            state.isFinished = true
            let taken = (state.continuation, state.work, state.timer)
            state.continuation = nil
            state.work = nil
            state.timer = nil
            return taken
        }
        guard let (continuation, work, timer) = taken else { return }
        work?.cancel()
        timer?.cancel()
        continuation?.resume(with: result)
    }
}
