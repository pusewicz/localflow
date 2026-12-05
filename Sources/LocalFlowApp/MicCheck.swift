import Foundation
import LocalFlowCore
import LocalFlowServices
import Synchronization

enum MicCheck {
  static let minimumSeconds = Double(DictationPipeline.minimumSamples) / Double(DictationPipeline.sampleRate)

  static func run(seconds: Double, rounds: Int) async -> Int32 {
    guard seconds > minimumSeconds, rounds >= 1 else {
      print("usage: LocalFlow --mic-check [SECONDS > \(minimumSeconds)] [ROUNDS >= 1]")
      return 2
    }
    let clock = ContinuousClock()
    let recorder = AudioRecorder()
    let detector = SpeechDetector()
    let recognizer = SpeechRecognizer()
    do {
      try await detector.load()
      try await recognizer.load()
      try await recognizer.warmUp()
    } catch {
      print("model load failed: \(error)")
      return 1
    }
    let previewPasses = Mutex(0)
    let previewStages = DictationStages(
      detectSpeech: { _ in nil },
      transcribe: { samples in
        previewPasses.withLock { $0 += 1 }
        return try await recognizer.transcribe(samples)
      },
      clean: nil
    )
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
        let withPreview = round.isMultiple(of: 2)
        previewPasses.withLock { $0 = 0 }
        let preview: Task<LivePreviewEnd, Never>? =
          withPreview
          ? Task {
            await LivePreview.run(
              audio: { await recorder.previewAudio(maximumSamples: $0) },
              stages: previewStages,
              publish: { _ in }
            )
          } : nil

        var levelUpdates = 0
        var firstAudioMilliseconds: Double?
        var lastAudioMilliseconds: Double?
        var lastGeneration = recorder.levels().generation
        let deadline = clock.now + .seconds(seconds)
        while clock.now < deadline {
          try await Task.sleep(for: .milliseconds(10))
          let generation = recorder.levels().generation
          if generation != lastGeneration {
            levelUpdates += 1
            lastAudioMilliseconds = DictationPipeline.milliseconds(clock.now - startBegan)
            if firstAudioMilliseconds == nil {
              firstAudioMilliseconds = DictationPipeline.milliseconds(clock.now - startBegan)
            }
            lastGeneration = generation
          }
        }

        let previewSamples = await recorder.previewAudio(maximumSamples: .max)?.totalSamples ?? 0
        preview?.cancel()
        let stopBegan = clock.now
        let recording = await recorder.stop()
        let samples = try await recording.samples()
        let stopMilliseconds = DictationPipeline.milliseconds(clock.now - stopBegan)
        _ = try await recognizer.transcribe(samples)
        let releaseToTranscript = DictationPipeline.milliseconds(clock.now - stopBegan)
        let previewEnd = await preview?.value
        let speech = try? await detector.speechSeconds(samples)
        let peak = samples.reduce(0) { max($0, abs($1)) }
        let fields = [
          "round \(round)",
          "start \(Int(startMilliseconds)) ms",
          "stop+resample \(Int(stopMilliseconds)) ms",
          "release->transcript \(Int(releaseToTranscript)) ms",
          "preview \(withPreview ? "on (\(previewPasses.withLock { $0 }) passes, \(previewEnd.map { "\($0)" } ?? "-"))" : "off")",
          "samples \(samples.count) (expected ~\(Int(seconds * Double(DictationPipeline.sampleRate))))",
          "level updates \(levelUpdates)",
          "first audio \(firstAudioMilliseconds.map { "\(Int($0)) ms" } ?? "none")",
          "last audio \(lastAudioMilliseconds.map { "\(Int($0)) ms" } ?? "none")",
          "preview samples \(previewSamples)",
          "peak \(peak.formatted(.number.precision(.fractionLength(4))))",
          "speech \(speech.map { "\($0)s" } ?? "n/a")",
          "dropped \(recording.droppedSamples)",
          "input gap \(Int(recording.inputGapMilliseconds)) ms",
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
