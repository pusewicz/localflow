import AVFoundation

public enum AudioFile {
    public static func readMono(url: URL, sampleRate: Double) async throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw AudioError.unsupportedFormat(format.description)
        }
        try file.read(into: buffer)
        guard let channels = buffer.floatChannelData else { throw AudioError.unsupportedFormat(format.description) }
        let samples = Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
        return try await Resampler.resample(samples, from: format.sampleRate, to: sampleRate)
    }
}
