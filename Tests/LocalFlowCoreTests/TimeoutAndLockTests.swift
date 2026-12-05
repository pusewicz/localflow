import Foundation
import Testing

@testable import LocalFlowCore

struct TimeoutTests {
    @Test func returnsResultBeforeDeadline() async throws {
        let value = try await withTimeout(seconds: 10) { 42 }
        #expect(value == 42)
    }

    @Test func throwsTimeoutWhenOperationIsSlow() async {
        await #expect(throws: TimeoutError(seconds: 0.05)) {
            try await withTimeout(seconds: 0.05) {
                try await Task.sleep(for: .seconds(60))
                return 1
            }
        }
    }

    @Test func propagatesOperationError() async {
        await #expect(throws: StageError.self) {
            try await withTimeout(seconds: 10) { () throws -> Int in throw StageError() }
        }
    }

    @Test func cancellationOfCallerCancelsWait() async {
        let task = Task {
            try await withTimeout(seconds: 60) {
                try await Task.sleep(for: .seconds(60))
                return 1
            }
        }
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}

struct InstanceLockTests {
    func temporaryPath() -> String {
        FileManager.default.temporaryDirectory.appending(path: "localflow-tests/\(UUID().uuidString).lock").path(percentEncoded: false)
    }

    @Test func secondLockOnSamePathFails() throws {
        let path = temporaryPath()
        let first = try InstanceLock(path: path)
        #expect(throws: InstanceLockError.alreadyRunning) {
            _ = try InstanceLock(path: path)
        }
        _ = consume first
    }

    @Test func lockIsReleasedWhenDropped() throws {
        let path = temporaryPath()
        do {
            _ = try InstanceLock(path: path)
        }
        let again = try InstanceLock(path: path)
        _ = consume again
    }
}
