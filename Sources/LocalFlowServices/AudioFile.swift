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
    let channelCount = Int(format.channelCount)
    let frameCount = Int(buffer.frameLength)
    var samples = [Float](repeating: 0, count: frameCount)
    for channel in 0..<channelCount {
      let source = channels[channel]
      for frame in 0..<frameCount {
        samples[frame] += source[frame]
      }
    }
    if channelCount > 1 {
      let scale = 1 / Float(channelCount)
      for frame in 0..<frameCount {
        samples[frame] *= scale
      }
    }
    return try await Resampler.resample(samples, from: format.sampleRate, to: sampleRate)
  }
}
