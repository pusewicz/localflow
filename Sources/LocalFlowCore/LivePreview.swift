public struct PreviewAudio: Sendable, Equatable {
    public var samples: [Float]
    public var isCropped: Bool
    public var totalSamples: Int

    public init(samples: [Float], isCropped: Bool, totalSamples: Int) {
        self.samples = samples
        self.isCropped = isCropped
        self.totalSamples = totalSamples
    }
}

public enum LivePreviewEnd: Sendable, Equatable {
    case recordingEnded
    case cancelled
    case failed(String)
}

public enum LivePreview {
    public static let interval = Duration.milliseconds(300)
    public static let windowSamples = 14 * DictationPipeline.sampleRate
    public static let minimumSamples = DictationPipeline.sampleRate / 2
    public static let minimumNewSamples = DictationPipeline.sampleRate / 5

    public static func run(
        interval: Duration = interval,
        audio: @Sendable (_ maximumSamples: Int) async -> PreviewAudio?,
        stages: DictationStages,
        publish: @Sendable (LiveTranscript) async -> Void
    ) async -> LivePreviewEnd {
        var transcript = LiveTranscript()
        var lastTotal = 0
        while true {
            do {
                try await Task.sleep(for: interval)
            } catch {
                return .cancelled
            }
            guard let window = await audio(windowSamples) else { return .recordingEnded }
            guard window.totalSamples >= minimumSamples, window.totalSamples - lastTotal >= minimumNewSamples else { continue }
            lastTotal = window.totalSamples
            do {
                if let speech = try await stages.detectSpeech(window.samples), speech == 0 {
                    continue
                }
                let text = try await stages.transcribe(window.samples)
                if Task.isCancelled { return .cancelled }
                transcript.update(text, isCropped: window.isCropped)
                await publish(transcript)
            } catch {
                return Task.isCancelled ? .cancelled : .failed(String(describing: error))
            }
        }
    }
}
