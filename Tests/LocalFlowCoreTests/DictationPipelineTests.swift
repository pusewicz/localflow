import Synchronization
import Testing

@testable import LocalFlowCore

struct StageError: Error, CustomStringConvertible {
    var description: String { "stage broke" }
}

final class Calls: Sendable {
    let transcribedCounts = Mutex<[Int]>([])
    let cleaned = Mutex<[String]>([])
}

func stages(
    calls: Calls = Calls(),
    speech: Result<Double?, StageError> = .success(1),
    transcript: Result<String, StageError> = .success("hello world"),
    clean: Result<String, StageError>? = nil
) -> DictationStages {
    DictationStages(
        detectSpeech: { _ in try speech.get() },
        transcribe: { samples in
            calls.transcribedCounts.withLock { $0.append(samples.count) }
            return try transcript.get()
        },
        clean: clean.map { result in
            { @Sendable text in
                calls.cleaned.withLock { $0.append(text) }
                return try result.get()
            }
        }
    )
}

let twoSeconds = [Float](repeating: 0.1, count: 32_000)

struct DictationPipelineTests {
    @Test func ignoresRecordingsShorterThanMinimum() async {
        let calls = Calls()
        let report = await DictationPipeline.run([Float](repeating: 0, count: 4_800), stages: stages(calls: calls))
        #expect(report.outcome == .tooShort)
        #expect(calls.transcribedCounts.withLock { $0 }.isEmpty)
    }

    @Test func ignoresRecordingsWithoutSpeech() async {
        let calls = Calls()
        let report = await DictationPipeline.run(twoSeconds, stages: stages(calls: calls, speech: .success(0)))
        #expect(report.outcome == .noSpeech)
        #expect(calls.transcribedCounts.withLock { $0 }.isEmpty)
    }

    @Test func transcribesWhenSpeechCheckFails() async {
        let report = await DictationPipeline.run(twoSeconds, stages: stages(speech: .failure(StageError())))
        #expect(report.speechCheckFailure == "stage broke")
        #expect(report.textToInsert == "hello world")
    }

    @Test func transcribesWhenDetectorUnavailable() async {
        let report = await DictationPipeline.run(twoSeconds, stages: stages(speech: .success(nil)))
        #expect(report.speechSeconds == nil)
        #expect(report.outcome == .transcribed(text: "hello world", raw: "hello world", cleanup: .off))
    }

    @Test func padsShortAudioToOneSecond() async {
        let calls = Calls()
        _ = await DictationPipeline.run([Float](repeating: 0.1, count: 8_000), stages: stages(calls: calls))
        #expect(calls.transcribedCounts.withLock { $0 } == [16_000])
    }

    @Test func doesNotPadLongAudio() async {
        let calls = Calls()
        _ = await DictationPipeline.run(twoSeconds, stages: stages(calls: calls))
        #expect(calls.transcribedCounts.withLock { $0 } == [32_000])
    }

    @Test func reportsEmptyTranscript() async {
        let report = await DictationPipeline.run(twoSeconds, stages: stages(transcript: .success("  \n")))
        #expect(report.outcome == .emptyTranscript)
        #expect(report.textToInsert == nil)
    }

    @Test func reportsTranscriptionFailure() async {
        let report = await DictationPipeline.run(twoSeconds, stages: stages(transcript: .failure(StageError())))
        #expect(report.outcome == .failed(reason: "stage broke"))
    }

    @Test func skipsCleanupWhenNoCues() async {
        let calls = Calls()
        let report = await DictationPipeline.run(
            twoSeconds, stages: stages(calls: calls, transcript: .success("The meeting is at noon."), clean: .success("unused")))
        #expect(report.outcome == .transcribed(text: "The meeting is at noon.", raw: "The meeting is at noon.", cleanup: .skipped))
        #expect(calls.cleaned.withLock { $0 }.isEmpty)
    }

    @Test func usesCleanedText() async throws {
        let raw = "send it to John, no, actually to Mary"
        let report = await DictationPipeline.run(twoSeconds, stages: stages(transcript: .success(raw), clean: .success("Send it to Mary.")))
        guard case .transcribed(let text, let reportedRaw, .cleaned) = report.outcome else {
            Issue.record("unexpected outcome \(report.outcome)")
            return
        }
        #expect(text == "Send it to Mary.")
        #expect(reportedRaw == raw)
    }

    @Test func fallsBackToRawWhenCleanupFails() async {
        let raw = "um hello there"
        let report = await DictationPipeline.run(twoSeconds, stages: stages(transcript: .success(raw), clean: .failure(StageError())))
        guard case .transcribed(let text, _, .failed(_, let reason)) = report.outcome else {
            Issue.record("unexpected outcome \(report.outcome)")
            return
        }
        #expect(text == raw)
        #expect(reason == "stage broke")
    }
}

struct DictationSummaryTests {
    @Test func formatsSuccessfulDictation() {
        let report = DictationReport(
            outcome: .transcribed(text: "Send it to Mary.", raw: "send it to John, no, to Mary", cleanup: .cleaned(milliseconds: 452.4)),
            audioSeconds: 2.04, speechSeconds: 1.81, vadMilliseconds: 2.2, asrMilliseconds: 110.6
        )
        let lines = DictationSummary.lines(id: 7, report: report, releaseToPasteMilliseconds: 590.2)
        #expect(
            lines == [
                DictationLogLine(
                    message: "#7 audio 2.0s | speech 1.8s | vad 2 ms | asr 111 ms | cleanup 452 ms | release->paste 590 ms |", privateText: "Send it to Mary."),
                DictationLogLine(message: "#7 raw:", privateText: "send it to John, no, to Mary"),
            ])
    }

    @Test func formatsIgnoredRecordings() {
        let tooShort = DictationReport(outcome: .tooShort, audioSeconds: 0.2)
        #expect(DictationSummary.lines(id: 1, report: tooShort, releaseToPasteMilliseconds: nil).map(\.message) == ["#1 too short, ignored"])

        let noSpeech = DictationReport(outcome: .noSpeech, audioSeconds: 1.5, speechSeconds: 0, vadMilliseconds: 3)
        #expect(
            DictationSummary.lines(id: 2, report: noSpeech, releaseToPasteMilliseconds: nil).map(\.message) == ["#2 audio 1.5s | vad 3 ms | no speech, ignored"]
        )
    }

    @Test func mentionsSpeechCheckFailure() {
        let report = DictationReport(outcome: .emptyTranscript, audioSeconds: 1, speechCheckFailure: "boom")
        #expect(
            DictationSummary.lines(id: 3, report: report, releaseToPasteMilliseconds: nil).map(\.message) == [
                "#3 VAD failed, transcribing anyway: boom",
                "#3 empty transcript",
            ])
    }
}
