import Foundation

public struct DictationStages: Sendable {
    public var detectSpeech: @Sendable ([Float]) async throws -> Double?
    public var transcribe: @Sendable ([Float]) async throws -> String
    public var clean: (@Sendable (String) async throws -> String)?

    public init(
        detectSpeech: @escaping @Sendable ([Float]) async throws -> Double?,
        transcribe: @escaping @Sendable ([Float]) async throws -> String,
        clean: (@Sendable (String) async throws -> String)?
    ) {
        self.detectSpeech = detectSpeech
        self.transcribe = transcribe
        self.clean = clean
    }
}

public enum CleanupStatus: Sendable, Equatable {
    case off
    case skipped
    case cleaned(milliseconds: Double)
    case failed(milliseconds: Double, reason: String)
}

public enum DictationOutcome: Sendable, Equatable {
    case tooShort
    case noSpeech
    case emptyTranscript
    case transcribed(text: String, raw: String, cleanup: CleanupStatus)
    case failed(reason: String)
}

public struct DictationReport: Sendable, Equatable {
    public var outcome: DictationOutcome
    public var audioSeconds: Double
    public var speechSeconds: Double?
    public var speechCheckFailure: String?
    public var vadMilliseconds: Double?
    public var asrMilliseconds: Double?

    public var textToInsert: String? {
        if case .transcribed(let text, _, _) = outcome { return text }
        return nil
    }
}

public enum DictationPipeline {
    public static let sampleRate = 16_000
    public static let minimumSamples = 4_800
    public static let minimumTranscribedSamples = 16_000

    public static func run(_ samples: [Float], stages: DictationStages) async -> DictationReport {
        let clock = ContinuousClock()
        var report = DictationReport(outcome: .tooShort, audioSeconds: Double(samples.count) / Double(sampleRate))
        guard samples.count > minimumSamples else { return report }  // < 0.3 s

        let vadStart = clock.now
        do {
            report.speechSeconds = try await stages.detectSpeech(samples)
        } catch {
            report.speechCheckFailure = String(describing: error)
        }
        report.vadMilliseconds = milliseconds(clock.now - vadStart)
        if report.speechSeconds == 0 {
            report.outcome = .noSpeech
            return report
        }

        let asrStart = clock.now
        let raw: String
        do {
            raw = try await stages.transcribe(padded(samples)).trimmingWhitespace()
        } catch {
            report.asrMilliseconds = milliseconds(clock.now - asrStart)
            report.outcome = .failed(reason: String(describing: error))
            return report
        }
        report.asrMilliseconds = milliseconds(clock.now - asrStart)
        guard !raw.isEmpty else {
            report.outcome = .emptyTranscript
            return report
        }

        guard let clean = stages.clean else {
            report.outcome = .transcribed(text: raw, raw: raw, cleanup: .off)
            return report
        }
        guard CleanupGate.needsCleanup(raw) else {
            report.outcome = .transcribed(text: raw, raw: raw, cleanup: .skipped)
            return report
        }
        let cleanStart = clock.now
        do {
            let text = try await clean(raw)
            report.outcome = .transcribed(text: text, raw: raw, cleanup: .cleaned(milliseconds: milliseconds(clock.now - cleanStart)))
        } catch {
            let status = CleanupStatus.failed(milliseconds: milliseconds(clock.now - cleanStart), reason: String(describing: error))
            report.outcome = .transcribed(text: raw, raw: raw, cleanup: status)
        }
        return report
    }

    static func padded(_ samples: [Float]) -> [Float] {
        var samples = samples
        // Guess: the model may reject very short input, so pad to 1 s with silence.
        if samples.count < minimumTranscribedSamples { samples += [Float](repeating: 0, count: minimumTranscribedSamples - samples.count) }
        return samples
    }

    public static func milliseconds(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) * 1000 + Double(attoseconds) / 1e15
    }
}

public struct DictationLogLine: Sendable, Equatable {
    public var message: String
    public var privateText: String?
}

public enum DictationSummary {
    public static func lines(id: Int, report: DictationReport, releaseToPasteMilliseconds: Double?) -> [DictationLogLine] {
        var lines: [DictationLogLine] = []
        if let failure = report.speechCheckFailure {
            lines.append(DictationLogLine(message: "#\(id) VAD failed, transcribing anyway: \(failure)"))
        }
        let audio = "#\(id) audio \(format(report.audioSeconds, decimals: 1))s"
        switch report.outcome {
        case .tooShort:
            lines.append(DictationLogLine(message: "#\(id) too short, ignored"))
        case .noSpeech:
            lines.append(DictationLogLine(message: "\(audio) | vad \(format(report.vadMilliseconds ?? 0, decimals: 0)) ms | no speech, ignored"))
        case .emptyTranscript:
            lines.append(DictationLogLine(message: "#\(id) empty transcript"))
        case .failed(let reason):
            lines.append(DictationLogLine(message: "#\(id) transcribe failed: \(reason)"))
        case .transcribed(let text, let raw, let cleanup):
            let speech = report.speechSeconds.map { "\(format($0, decimals: 1))s" } ?? "n/a"
            let parts = [
                audio,
                "speech \(speech)",
                "vad \(format(report.vadMilliseconds ?? 0, decimals: 0)) ms",
                "asr \(format(report.asrMilliseconds ?? 0, decimals: 0)) ms",
                "cleanup \(describe(cleanup))",
                "release->paste \(format(releaseToPasteMilliseconds ?? 0, decimals: 0)) ms",
            ]
            lines.append(DictationLogLine(message: parts.joined(separator: " | ") + " |", privateText: text))
            if text != raw {
                lines.append(DictationLogLine(message: "#\(id) raw:", privateText: raw))
            }
        }
        return lines
    }

    static func describe(_ status: CleanupStatus) -> String {
        switch status {
        case .off: "off"
        case .skipped: "skipped"
        case .cleaned(let milliseconds): "\(format(milliseconds, decimals: 0)) ms"
        case .failed(let milliseconds, let reason): "failed after \(format(milliseconds, decimals: 0)) ms (\(reason))"
        }
    }

    static func format(_ value: Double, decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.never).locale(.init(identifier: "en_US_POSIX")))
    }
}
