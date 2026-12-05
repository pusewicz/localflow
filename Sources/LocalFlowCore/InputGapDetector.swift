import Synchronization

public final class InputGapDetector: Sendable {
  private let expectedSampleTime = Atomic<Int64>(-1)
  private let skippedFrames = Atomic<Int>(0)

  public init() {}

  public var skipped: Int { skippedFrames.load(ordering: .relaxed) }

  public func observe(sampleTime: Double, frameCount: Int) {
    let time = Int64(sampleTime)
    let expected = expectedSampleTime.load(ordering: .relaxed)
    if expected >= 0, time > expected {
      skippedFrames.add(Int(time - expected), ordering: .relaxed)
    }
    expectedSampleTime.store(time + Int64(frameCount), ordering: .relaxed)
  }

  public func reset() {
    expectedSampleTime.store(-1, ordering: .relaxed)
    skippedFrames.store(0, ordering: .relaxed)
  }
}
