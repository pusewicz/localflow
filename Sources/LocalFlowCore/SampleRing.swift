import Synchronization

public final class SampleRing: Sendable {
    public let capacity: Int

    private let storage: RingStorage
    private let written = Atomic<Int>(0)
    private let read = Atomic<Int>(0)
    private let droppedSamples = Atomic<Int>(0)

    public init(capacity: Int) {
        precondition(capacity > 0, "capacity must be positive")
        self.capacity = capacity
        storage = RingStorage(capacity: capacity)
    }

    public var dropped: Int { droppedSamples.load(ordering: .relaxed) }

    public var available: Int {
        written.load(ordering: .acquiring) - read.load(ordering: .acquiring)
    }

    public func write(_ samples: UnsafeBufferPointer<Float>) {
        guard let source = samples.baseAddress, !samples.isEmpty else { return }
        let writeIndex = written.load(ordering: .relaxed)
        let readIndex = read.load(ordering: .acquiring)
        let free = capacity - (writeIndex - readIndex)
        let count = min(samples.count, free)
        if count < samples.count {
            droppedSamples.wrappingAdd(samples.count - count, ordering: .relaxed)
        }
        guard count > 0 else { return }
        storage.copy(from: source, count: count, startingAt: writeIndex % capacity)
        written.store(writeIndex + count, ordering: .releasing)
    }

    @discardableResult
    public func drain(into destination: inout [Float]) -> Int {
        let readIndex = read.load(ordering: .relaxed)
        let writeIndex = written.load(ordering: .acquiring)
        let count = writeIndex - readIndex
        guard count > 0 else { return 0 }
        storage.append(count: count, startingAt: readIndex % capacity, to: &destination)
        read.store(readIndex + count, ordering: .releasing)
        return count
    }

    public func discardAll() {
        read.store(written.load(ordering: .acquiring), ordering: .releasing)
        droppedSamples.store(0, ordering: .relaxed)
    }
}

struct RingStorage: ~Copyable, @unchecked Sendable {
    private let base: UnsafeMutablePointer<Float>
    private let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        base = .allocate(capacity: capacity)
        base.initialize(repeating: 0, count: capacity)
    }

    deinit {
        base.deinitialize(count: capacity)
        base.deallocate()
    }

    func copy(from source: UnsafePointer<Float>, count: Int, startingAt start: Int) {
        let firstCount = min(count, capacity - start)
        (base + start).update(from: source, count: firstCount)
        if firstCount < count {
            base.update(from: source + firstCount, count: count - firstCount)
        }
    }

    func append(count: Int, startingAt start: Int, to destination: inout [Float]) {
        let firstCount = min(count, capacity - start)
        destination.append(contentsOf: UnsafeBufferPointer(start: base + start, count: firstCount))
        if firstCount < count {
            destination.append(contentsOf: UnsafeBufferPointer(start: base, count: count - firstCount))
        }
    }
}
