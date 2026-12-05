import Foundation
import LocalFlowCore
import LocalFlowServices

enum FileTranscription {
    static func run(paths: [String]) async -> Int32 {
        let log = Log(category: "cli")
        let clock = ContinuousClock()
        let detector = SpeechDetector()
        let recognizer = SpeechRecognizer()
        do {
            let loadStart = clock.now
            try await detector.load()
            try await recognizer.load()
            let warmStart = clock.now
            try await detector.warmUp()
            try await recognizer.warmUp()
            log.info("models loaded in \(format(clock.now - loadStart)) ms (warm-up \(format(clock.now - warmStart)) ms)")
        } catch {
            log.error("model load failed: \(error)")
            return 1
        }
        let clean: (@Sendable (String) async throws -> String)? =
            TextCleaner.isAvailable ? { @Sendable transcript in try await TextCleaner.clean(transcript) } : nil
        if TextCleaner.isAvailable { TextCleaner.prewarm() }
        let stages = DictationStages(
            detectSpeech: { try await detector.speechSeconds($0) },
            transcribe: { try await recognizer.transcribe($0) },
            clean: clean
        )

        var exitCode: Int32 = 0
        for (index, path) in paths.enumerated() {
            do {
                let samples = try await AudioFile.readMono(url: URL(filePath: path), sampleRate: Double(DictationPipeline.sampleRate))
                let start = clock.now
                let report = await DictationPipeline.run(samples, stages: stages)
                let total = DictationPipeline.milliseconds(clock.now - start)
                for line in DictationSummary.lines(id: index + 1, report: report, releaseToPasteMilliseconds: total) {
                    print([line.message, line.privateText].compactMap(\.self).joined(separator: " "))
                }
            } catch {
                log.error("\(path): \(error)")
                exitCode = 1
            }
        }
        return exitCode
    }

    private static func format(_ duration: Duration) -> String {
        String(Int(DictationPipeline.milliseconds(duration).rounded()))
    }
}
