import Foundation
import LocalFlowCore
import LocalFlowServices

enum MicCheck {
    static func run(seconds: Double, rounds: Int) async -> Int32 {
        let clock = ContinuousClock()
        let recorder = AudioRecorder()
        let detector = SpeechDetector()
        do {
            try await detector.load()
        } catch {
            print("VAD load failed: \(error)")
        }
        do {
            let prepareBegan = clock.now
            try await recorder.prepare()
            print("prepare \(Int(DictationPipeline.milliseconds(clock.now - prepareBegan))) ms")
        } catch {
            print("prepare failed: \(error)")
            return 1
        }
        for round in 1...rounds {
            do {
                let startBegan = clock.now
                try await recorder.start()
                let startMilliseconds = DictationPipeline.milliseconds(clock.now - startBegan)

                var levelUpdates = 0
                var lastGeneration = recorder.levels().generation
                let deadline = clock.now + .seconds(seconds)
                while clock.now < deadline {
                    try await Task.sleep(for: .milliseconds(10))
                    let generation = recorder.levels().generation
                    if generation != lastGeneration {
                        levelUpdates += 1
                        lastGeneration = generation
                    }
                }

                let previewSamples = await recorder.previewAudio(maximumSamples: .max)?.totalSamples ?? 0
                let stopBegan = clock.now
                let recording = try await recorder.stop()
                let stopMilliseconds = DictationPipeline.milliseconds(clock.now - stopBegan)
                let speech = try? await detector.speechSeconds(recording.samples)
                let peak = recording.samples.reduce(0) { max($0, abs($1)) }
                let fields = [
                    "round \(round)",
                    "start \(Int(startMilliseconds)) ms",
                    "stop+resample \(Int(stopMilliseconds)) ms",
                    "samples \(recording.samples.count) (expected ~\(Int(seconds * Double(DictationPipeline.sampleRate))))",
                    "level updates \(levelUpdates)",
                    "preview samples \(previewSamples)",
                    "peak \(peak.formatted(.number.precision(.fractionLength(4))))",
                    "speech \(speech.map { "\($0)s" } ?? "n/a")",
                    "dropped \(recording.droppedSamples)",
                    "stopped early \(recording.engineStoppedEarly)",
                ]
                print(fields.joined(separator: " | "))
            } catch {
                print("round \(round) failed: \(error)")
                return 1
            }
        }
        return 0
    }
}
