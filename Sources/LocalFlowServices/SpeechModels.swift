import FluidAudio
import LocalFlowCore

public enum SpeechModelError: Error, Equatable, CustomStringConvertible {
    case notLoaded

    public var description: String {
        switch self {
        case .notLoaded: "model not loaded"
        }
    }
}

public actor SpeechRecognizer {
    private var manager: AsrManager?

    public init() {}

    public func load() async throws {
        let models = try await AsrModels.downloadAndLoad(version: .v2)  // English-only Parakeet TDT 0.6B v2; try .v3/.ultra (multilingual) to compare
        let m = AsrManager(config: .default)
        try await m.loadModels(models)
        manager = m
    }

    public func warmUp() async throws {
        _ = try await transcribe([Float](repeating: 0, count: DictationPipeline.sampleRate))
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        guard let manager else { throw SpeechModelError.notLoaded }
        // Fresh decoder state per utterance (batch mode, no carry-over between dictations).
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return try await manager.transcribe(samples, decoderState: &state).text
    }
}

public actor SpeechDetector {
    static let segmentation = VadSegmentationConfig(minSpeechDuration: 0.2, speechPadding: 0)

    private var vad: VadManager?

    public init() {}

    public func load() async throws {
        vad = try await VadManager(config: .default)
    }

    public func warmUp() async throws {
        _ = try await speechSeconds([Float](repeating: 0, count: DictationPipeline.sampleRate))
    }

    public func speechSeconds(_ samples: [Float]) async throws -> Double? {
        guard let vad else { return nil }
        let segments = try await vad.segmentSpeech(samples, config: Self.segmentation)
        return segments.reduce(0) { $0 + $1.duration }
    }
}
