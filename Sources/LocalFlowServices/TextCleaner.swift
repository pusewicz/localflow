import FoundationModels
import LocalFlowCore

public enum TextCleaner {
    public static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    public static var availabilityDescription: String {
        String(describing: SystemLanguageModel.default.availability)
    }

    public static func prewarm() {
        LanguageModelSession(instructions: CleanupPrompt.instructions).prewarm()
    }

    public static func clean(_ transcript: String) async throws -> String {
        let prompt = CleanupPrompt.wrap(transcript)
        let output = try await withTimeout(seconds: CleanupPrompt.timeoutSeconds(for: transcript)) {
            let session = LanguageModelSession(instructions: CleanupPrompt.instructions)
            return try await session.respond(to: prompt, options: GenerationOptions(samplingMode: .greedy)).content
        }
        return try CleanupValidator.validate(cleaned: output, raw: transcript)
    }
}
