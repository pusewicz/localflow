import Foundation
import Testing

@testable import LocalFlowCore

struct AudioLevelTests {
    @Test func silenceIsZero() {
        #expect(AudioLevel.normalized(rms: 0) == 0)
    }

    @Test func loudSignalIsOne() {
        #expect(AudioLevel.normalized(rms: 1) == 1)
    }

    @Test func midpointMapsToHalf() {
        let midpointDecibels = (AudioLevel.floorDecibels + AudioLevel.ceilingDecibels) / 2
        let rms = powf(10, midpointDecibels / 20)
        #expect(abs(AudioLevel.normalized(rms: rms) - 0.5) < 0.001)
    }

    @Test func rmsOfConstantSignal() {
        let samples = [Float](repeating: -0.5, count: 64)
        #expect(AudioLevel.rms(samples.span) == 0.5)
        #expect(AudioLevel.rms([Float]().span) == 0)
    }
}

struct LevelMeterTests {
    @Test func pushesOneBarPerWindowNewestLast() {
        var meter = LevelMeter(windowSize: 4)
        meter.consume([Float](repeating: 1, count: 4).span)
        meter.consume([Float](repeating: 0, count: 4).span)
        #expect(meter.bars[meter.bars.count - 2] == 1)
        #expect(meter.bars[meter.bars.count - 1] == 0)
        #expect(meter.generation == 2)
    }

    @Test func carriesPartialWindowsAcrossCalls() {
        var meter = LevelMeter(windowSize: 4)
        meter.consume([Float](repeating: 1, count: 3).span)
        #expect(meter.generation == 0)
        meter.consume([Float](repeating: 1, count: 1).span)
        #expect(meter.generation == 1)
        #expect(meter.bars[meter.bars.count - 1] == 1)
    }

    @Test func resetClearsBarsAndBumpsGeneration() {
        var meter = LevelMeter(windowSize: 2)
        meter.consume([Float](repeating: 1, count: 2).span)
        meter.reset(windowSize: 8)
        #expect(meter.windowSize == 8)
        #expect(meter.generation == 2)
        for index in 0..<meter.bars.count { #expect(meter.bars[index] == 0) }
    }
}

struct SampleRingTests {
    func write(_ ring: SampleRing, _ values: [Float]) {
        values.withUnsafeBufferPointer { ring.write($0) }
    }

    @Test func drainsInOrderAcrossWraparound() {
        let ring = SampleRing(capacity: 4)
        var out: [Float] = []
        write(ring, [1, 2, 3])
        #expect(ring.drain(into: &out) == 3)
        write(ring, [4, 5, 6])
        #expect(ring.drain(into: &out) == 3)
        #expect(out == [1, 2, 3, 4, 5, 6])
        #expect(ring.dropped == 0)
    }

    @Test func dropsSamplesThatDoNotFit() {
        let ring = SampleRing(capacity: 4)
        var out: [Float] = []
        write(ring, [1, 2, 3, 4, 5, 6])
        #expect(ring.dropped == 2)
        ring.drain(into: &out)
        #expect(out == [1, 2, 3, 4])
    }

    @Test func discardAllEmptiesTheRing() {
        let ring = SampleRing(capacity: 8)
        var out: [Float] = []
        write(ring, [1, 2, 3])
        ring.discardAll()
        #expect(ring.available == 0)
        #expect(ring.drain(into: &out) == 0)
    }

    @Test func discardAllResetsDroppedCount() {
        let ring = SampleRing(capacity: 2)
        write(ring, [1, 2, 3])
        #expect(ring.dropped == 1)
        ring.discardAll()
        #expect(ring.dropped == 0)
    }

    @Test func concurrentProducerAndConsumerKeepOrder() async {
        let ring = SampleRing(capacity: 1_024)
        let total = 200_000
        let producer = Task.detached {
            var next: Float = 0
            var chunk = [Float](repeating: 0, count: 100)
            while next < Float(total) {
                for index in chunk.indices { chunk[index] = next + Float(index) }
                while ring.capacity - ring.available < chunk.count { await Task.yield() }
                chunk.withUnsafeBufferPointer { ring.write($0) }
                next += Float(chunk.count)
            }
        }
        var out: [Float] = []
        out.reserveCapacity(total)
        while out.count < total {
            if ring.drain(into: &out) == 0 { await Task.yield() }
        }
        await producer.value
        #expect(ring.dropped == 0)
        #expect(out.count == total)
        #expect(out.enumerated().allSatisfy { Float($0.offset) == $0.element })
    }
}
