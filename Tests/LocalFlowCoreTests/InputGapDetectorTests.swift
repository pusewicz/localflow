import Testing

@testable import LocalFlowCore

struct InputGapDetectorTests {
  @Test func contiguousCallbacksHaveNoGap() {
    let detector = InputGapDetector()
    for index in 0..<10 {
      detector.observe(sampleTime: Double(1_000 + index * 512), frameCount: 512)
    }
    #expect(detector.skipped == 0)
  }

  @Test func countsSkippedFramesBetweenCallbacks() {
    let detector = InputGapDetector()
    detector.observe(sampleTime: 0, frameCount: 512)
    detector.observe(sampleTime: 512, frameCount: 512)
    detector.observe(sampleTime: 24_576, frameCount: 512)
    detector.observe(sampleTime: 25_088, frameCount: 512)
    #expect(detector.skipped == 23_552)
  }

  @Test func resetForgetsThePreviousRecording() {
    let detector = InputGapDetector()
    detector.observe(sampleTime: 0, frameCount: 512)
    detector.observe(sampleTime: 10_000, frameCount: 512)
    detector.reset()
    detector.observe(sampleTime: 90_000, frameCount: 512)
    #expect(detector.skipped == 0)
  }
}
