import Darwin
import Foundation

public enum InstanceLockError: Error, Equatable, CustomStringConvertible {
    case alreadyRunning
    case cannotOpen(path: String, errno: Int32)

    public var description: String {
        switch self {
        case .alreadyRunning: "another LocalFlow instance is already running"
        case .cannotOpen(let path, let code): "cannot open lock file \(path): \(String(cString: strerror(code)))"
        }
    }
}

public struct InstanceLock: ~Copyable {
    private let descriptor: Int32

    public init(path: String) throws(InstanceLockError) {
        let directory = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw .cannotOpen(path: path, errno: errno) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            throw .alreadyRunning
        }
        self.descriptor = descriptor
    }

    deinit {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }

    public static var defaultPath: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "LocalFlow/instance.lock").path(percentEncoded: false)
    }
}
