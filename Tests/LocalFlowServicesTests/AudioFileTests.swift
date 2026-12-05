import AVFoundation
import Testing

@testable import LocalFlowServices

struct AudioFileTests {
  func writeStereo(left: Float, right: Float, frames: Int) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "localflow-\(UUID().uuidString).caf")
    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 2, interleaved: false))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
    buffer.frameLength = AVAudioFrameCount(frames)
    let channels = try #require(buffer.floatChannelData)
    for frame in 0..<frames {
      channels[0][frame] = left
      channels[1][frame] = right
    }
    let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    try file.write(from: buffer)
    return url
  }

  @Test func mixesAllChannelsDown() async throws {
    let url = try writeStereo(left: 0, right: 0.5, frames: 1_600)
    defer { try? FileManager.default.removeItem(at: url) }
    let samples = try await AudioFile.readMono(url: url, sampleRate: 16_000)
    #expect(samples.count == 1_600)
    #expect(samples.allSatisfy { abs($0 - 0.25) < 0.0001 })
  }
}
