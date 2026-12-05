import Foundation

public enum AudioLevel {
    public static let floorDecibels: Float = -55
    public static let ceilingDecibels: Float = -10

    public static func rms(_ samples: borrowing Span<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for index in samples.indices {
            let sample = samples[index]
            sum += sample * sample
        }
        return (sum / Float(samples.count)).squareRoot()
    }

    public static func normalized(rms: Float) -> Float {
        let decibels = 20 * log10(max(rms, 1e-7))
        let position = (decibels - floorDecibels) / (ceilingDecibels - floorDecibels)
        return min(max(position, 0), 1)
    }
}

public typealias LevelBars = InlineArray<6, Float>

public struct LevelMeter: Sendable {
    public private(set) var bars: LevelBars = LevelBars(repeating: 0)
    public private(set) var generation = 0

    public private(set) var windowSize: Int
    private var sumOfSquares: Float = 0
    private var windowCount = 0

    public init(windowSize: Int) {
        precondition(windowSize > 0, "windowSize must be positive")
        self.windowSize = windowSize
    }

    public mutating func reset(windowSize: Int? = nil) {
        if let windowSize {
            precondition(windowSize > 0, "windowSize must be positive")
            self.windowSize = windowSize
        }
        bars = LevelBars(repeating: 0)
        sumOfSquares = 0
        windowCount = 0
        generation += 1
    }

    public mutating func consume(_ samples: borrowing Span<Float>) {
        for index in samples.indices {
            let sample = samples[index]
            sumOfSquares += sample * sample
            windowCount += 1
            if windowCount == windowSize {
                push(AudioLevel.normalized(rms: (sumOfSquares / Float(windowSize)).squareRoot()))
                sumOfSquares = 0
                windowCount = 0
            }
        }
    }

    private mutating func push(_ level: Float) {
        for index in 0..<(bars.count - 1) {
            bars[index] = bars[index + 1]
        }
        bars[bars.count - 1] = level
        generation += 1
    }
}
