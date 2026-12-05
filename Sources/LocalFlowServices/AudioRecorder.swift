import AVFoundation
import Dispatch
import LocalFlowCore
import Synchronization

public struct LevelSnapshot: Sendable {
  public var bars: LevelBars
  public var generation: Int
}

public struct Recording: Sendable {
  public var nativeSamples: [Float]
  public var sampleRate: Double
  public var droppedSamples: Int
  public var inputGapFrames: Int
  public var engineStoppedEarly: Bool

  public var inputGapMilliseconds: Double { sampleRate > 0 ? Double(inputGapFrames) / sampleRate * 1000 : 0 }

  public func samples() async throws(AudioError) -> [Float] {
    try await Resampler.resample(nativeSamples, from: sampleRate, to: AudioRecorder.outputSampleRate)
  }
}

public actor AudioRecorder {
  public static let outputSampleRate = Double(DictationPipeline.sampleRate)
  static let ringSeconds = 2.0
  static let drainInterval = Duration.milliseconds(20)
  static let levelWindowSeconds = 0.05
  static let idleEngineTimeout = Duration.seconds(2)

  private let queue = DispatchSerialQueue(label: "dev.localflow.audio", qos: .userInteractive)
  private let log = Log(category: "audio")
  private let meter = Mutex(LevelMeter(windowSize: 2_400))
  private let gaps = InputGapDetector()

  private var engine: AVAudioEngine?
  private var ring: SampleRing?
  private var inputRate: Double = 0
  private var captured: [Float] = []
  private var previewResampler: StreamingResampler?
  private var preview: [Float] = []
  private var previewFailed = false
  private var drainTask: Task<Void, Never>?
  private var idleStopTask: Task<Void, Never>?
  private var isRecording = false
  private var configurationChanged = false
  private var configurationObserver: (any NSObjectProtocol)?

  public init() {}

  public nonisolated var unownedExecutor: UnownedSerialExecutor {
    queue.asUnownedSerialExecutor()
  }

  public nonisolated func levels() -> LevelSnapshot {
    meter.withLock { LevelSnapshot(bars: $0.bars, generation: $0.generation) }
  }

  public func start() throws(AudioError) {
    guard !isRecording else { return }
    idleStopTask?.cancel()
    idleStopTask = nil
    try prepare()
    guard let engine, let ring else { throw .noInputDevice }

    ring.discardAll()
    gaps.reset()
    captured.removeAll(keepingCapacity: true)
    preview.removeAll(keepingCapacity: true)
    previewResampler?.reset()
    previewFailed = false
    let windowSize = max(Int(inputRate * Self.levelWindowSeconds), 1)
    meter.withLock { $0.reset(windowSize: windowSize) }

    if !engine.isRunning {
      engine.prepare()
      do {
        try engine.start()
      } catch {
        tearDownEngine()
        throw .engineStartFailed(error.localizedDescription)
      }
    }
    isRecording = true
    drainTask = Task { await self.drainLoop() }
  }

  public func prepare() throws(AudioError) {
    guard engine == nil || configurationChanged, !isRecording else { return }
    try rebuildEngine()
  }

  public func stop() -> Recording {
    guard isRecording, let engine, let ring else {
      return Recording(nativeSamples: [], sampleRate: Self.outputSampleRate, droppedSamples: 0, inputGapFrames: 0, engineStoppedEarly: false)
    }
    let stoppedEarly = !engine.isRunning
    isRecording = false
    scheduleIdleStop()
    drainTask?.cancel()
    drainTask = nil
    drain(ring)

    var native: [Float] = []
    swap(&native, &captured)
    preview.removeAll(keepingCapacity: true)
    return Recording(nativeSamples: native, sampleRate: inputRate, droppedSamples: ring.dropped, inputGapFrames: gaps.skipped, engineStoppedEarly: stoppedEarly)
  }

  private func scheduleIdleStop() {
    idleStopTask?.cancel()
    idleStopTask = Task {
      try? await Task.sleep(for: Self.idleEngineTimeout)
      guard !Task.isCancelled else { return }
      self.stopIdleEngine()
    }
  }

  private func stopIdleEngine() {
    guard !isRecording, let engine, engine.isRunning else { return }
    engine.stop()
    log.debug("audio engine stopped after \(Self.idleEngineTimeout) idle")
  }

  public func previewAudio(maximumSamples: Int) -> PreviewAudio? {
    guard isRecording, !previewFailed else { return nil }
    let start = max(preview.count - maximumSamples, 0)
    return PreviewAudio(samples: Array(preview[start...]), isCropped: start > 0, totalSamples: preview.count)
  }

  private func drainLoop() async {
    while !Task.isCancelled, isRecording, let ring {
      drain(ring)
      try? await Task.sleep(for: Self.drainInterval)
    }
  }

  private func drain(_ ring: SampleRing) {
    let start = captured.count
    guard ring.drain(into: &captured) > 0 else { return }
    var updated = meter.withLock { $0 }
    updated.consume(captured.span.extracting(start...))
    meter.withLock { $0 = updated }
    feedPreview(from: start)
  }

  private func feedPreview(from start: Int) {
    guard !previewFailed else { return }
    guard let previewResampler else {
      preview.append(contentsOf: captured[start...])
      return
    }
    do {
      try previewResampler.process(captured.span.extracting(start...), appendingTo: &preview)
    } catch {
      previewFailed = true
      log.error("live preview resampling failed: \(error)")
    }
  }

  private func rebuildEngine() throws(AudioError) {
    tearDownEngine()
    configurationChanged = false

    let engine = AVAudioEngine()
    let format = engine.inputNode.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw .noInputDevice }
    guard format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else {
      throw .unsupportedFormat(format.description)
    }

    let ring = SampleRing(capacity: Int(format.sampleRate * Self.ringSeconds))
    let resampler = format.sampleRate == Self.outputSampleRate ? nil : try StreamingResampler(from: format.sampleRate, to: Self.outputSampleRate)
    let sink = Self.makeSink(writingTo: ring, gaps: gaps)
    engine.attach(sink)
    do {
      try engine.connectNode(engine.inputNode, to: sink, format: format)
    } catch {
      throw .engineStartFailed(error.localizedDescription)
    }

    configurationObserver = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
    ) { [weak self] _ in
      Task { await self?.markConfigurationChanged() }
    }

    self.engine = engine
    self.ring = ring
    previewResampler = resampler
    inputRate = format.sampleRate
    log.info("audio input: \(Int(format.sampleRate)) Hz, \(format.channelCount) channel(s)")
  }

  private func tearDownEngine() {
    idleStopTask?.cancel()
    idleStopTask = nil
    if let configurationObserver {
      NotificationCenter.default.removeObserver(configurationObserver)
    }
    configurationObserver = nil
    engine?.stop()
    engine = nil
    ring = nil
  }

  private func markConfigurationChanged() {
    configurationChanged = true
    log.info("audio configuration changed; engine will be rebuilt\(isRecording ? " after this recording" : "")")
  }

  private nonisolated static func makeSink(writingTo ring: SampleRing, gaps: InputGapDetector) -> AVAudioSinkNode {
    AVAudioSinkNode { timestamp, frameCount, audioBufferList in
      gaps.observe(sampleTime: timestamp.pointee.mSampleTime, frameCount: Int(frameCount))
      let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBufferList))
      guard let first = buffers.first, let data = first.mData else { return noErr }
      let count = min(Int(frameCount), Int(first.mDataByteSize) / MemoryLayout<Float>.size)
      ring.write(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count))
      return noErr
    }
  }
}
