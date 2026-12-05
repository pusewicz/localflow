import Synchronization
import Testing

@testable import LocalFlowCore

final class ScriptedAudio: Sendable {
    let windows: Mutex<[PreviewAudio?]>
    let requestedMaximums = Mutex<[Int]>([])

    init(_ windows: [PreviewAudio?]) {
        self.windows = Mutex(windows)
    }

    func next(_ maximumSamples: Int) -> PreviewAudio? {
        requestedMaximums.withLock { $0.append(maximumSamples) }
        return windows.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }
}

final class Published: Sendable {
    let transcripts = Mutex<[LiveTranscript]>([])
}

func window(seconds: Double, isCropped: Bool = false) -> PreviewAudio {
    let count = Int(seconds * Double(DictationPipeline.sampleRate))
    return PreviewAudio(samples: [Float](repeating: 0.1, count: count), isCropped: isCropped, totalSamples: count)
}

struct LivePreviewTests {
    func run(
        _ audio: ScriptedAudio,
        stages: DictationStages,
        published: Published = Published()
    ) async -> LivePreviewEnd {
        await LivePreview.run(
            interval: .milliseconds(1),
            audio: { audio.next($0) },
            stages: stages,
            publish: { transcript in published.transcripts.withLock { $0.append(transcript) } }
        )
    }

    @Test func publishesEachNewHypothesisUntilRecordingEnds() async {
        let audio = ScriptedAudio([window(seconds: 1), window(seconds: 2)])
        let published = Published()
        let end = await run(audio, stages: stages(transcript: .success("hello world")), published: published)
        #expect(end == .recordingEnded)
        let transcripts = published.transcripts.withLock { $0 }
        #expect(transcripts.count == 2)
        #expect(transcripts.last?.stable == ["hello", "world"])
        #expect(audio.requestedMaximums.withLock { $0 }.allSatisfy { $0 == LivePreview.windowSamples })
    }

    @Test func skipsAudioTooShortOrWithoutEnoughNewSamples() async {
        let calls = Calls()
        let audio = ScriptedAudio([window(seconds: 0.2), window(seconds: 1), window(seconds: 1.1), window(seconds: 1.3)])
        _ = await run(audio, stages: stages(calls: calls))
        #expect(calls.transcribedCounts.withLock { $0 } == [16_000, 20_800])
    }

    @Test func doesNotTranscribeWithoutSpeech() async {
        let calls = Calls()
        let published = Published()
        _ = await run(ScriptedAudio([window(seconds: 1)]), stages: stages(calls: calls, speech: .success(0)), published: published)
        #expect(calls.transcribedCounts.withLock { $0 }.isEmpty)
        #expect(published.transcripts.withLock { $0 }.isEmpty)
    }

    @Test func transcribesWhenSpeechCheckIsUnavailable() async {
        let calls = Calls()
        _ = await run(ScriptedAudio([window(seconds: 1)]), stages: stages(calls: calls, speech: .success(nil)))
        #expect(calls.transcribedCounts.withLock { $0 } == [16_000])
    }

    @Test func passesCroppingToTheTranscript() async {
        let published = Published()
        _ = await run(
            ScriptedAudio([window(seconds: 14, isCropped: true)]),
            stages: stages(transcript: .success("lo there friend")),
            published: published
        )
        let last = published.transcripts.withLock { $0.last }
        #expect(last?.isCropped == true)
        #expect(last?.words == ["there", "friend"])
    }

    @Test func stopsWithFailureWhenTranscriptionFails() async {
        let end = await run(ScriptedAudio([window(seconds: 1)]), stages: stages(transcript: .failure(StageError())))
        #expect(end == .failed("stage broke"))
    }

    @Test func endsWhenCancelled() async {
        let audio = ScriptedAudio(Array(repeating: window(seconds: 1), count: 1_000))
        let task = Task { await run(audio, stages: stages()) }
        task.cancel()
        #expect(await task.value == .cancelled)
    }
}
