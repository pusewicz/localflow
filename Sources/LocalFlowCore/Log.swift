import Foundation
import os

public struct Log: Sendable {
    public static let subsystem = "dev.localflow"

    private let logger: Logger
    private let mirrorsToStandardError: Bool

    public init(category: String, mirrorsToStandardError: Bool = true) {
        logger = Logger(subsystem: Self.subsystem, category: category)
        self.mirrorsToStandardError = mirrorsToStandardError
    }

    public func debug(_ message: String) {
        logger.debug("\(message, privacy: .public)")
    }

    public func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        mirror(message)
    }

    public func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        mirror(message)
    }

    public func info(_ message: String, privateText: String) {
        logger.info("\(message, privacy: .public) \(privateText, privacy: .private)")
        mirror("\(message) \(privateText)")
    }

    private func mirror(_ message: String) {
        guard mirrorsToStandardError else { return }
        FileHandle.standardError.write(Data("[localflow] \(message)\n".utf8))
    }
}
