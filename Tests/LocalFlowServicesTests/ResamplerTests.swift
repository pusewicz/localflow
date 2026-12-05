import Foundation
import Testing

@testable import LocalFlowServices

struct ResamplerTests {
    func sine(frequency: Double, sampleRate: Double, seconds: Double) -> [Float] {
        (0..<Int(sampleRate * seconds)).map { Float(sin(2 * .pi * frequency * Double($0) / sampleRate)) * 0.5 }
    }

    func rms(_ samples: ArraySlice<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }

    func zeroCrossings(_ samples: ArraySlice<Float>) -> Int {
        zip(samples, samples.dropFirst()).count { ($0 < 0) != ($1 < 0) }
    }

    @Test func downsamples48kTo16kWithMatchingLength() async throws {
        let input = sine(frequency: 440, sampleRate: 48_000, seconds: 1)
        let output = try await Resampler.resample(input, from: 48_000, to: 16_000)
        #expect(abs(output.count - 16_000) <= 32)
    }

    @Test func preservesToneFrequencyAndLevel() async throws {
        let input = sine(frequency: 440, sampleRate: 48_000, seconds: 1)
        let output = try await Resampler.resample(input, from: 48_000, to: 16_000)
        let middle = output[1_600..<14_400]
        let measuredFrequency = Double(zeroCrossings(middle)) / 2 / (Double(middle.count) / 16_000)
        #expect(abs(measuredFrequency - 440) < 5)
        #expect(abs(rms(middle) - Float(0.5 / 2.0.squareRoot())) < 0.02)
    }

    @Test func passesThroughWhenRatesMatch() async throws {
        let input: [Float] = [0.1, 0.2, 0.3]
        #expect(try await Resampler.resample(input, from: 16_000, to: 16_000) == input)
    }

    @Test func emptyInputGivesEmptyOutput() async throws {
        #expect(try await Resampler.resample([], from: 48_000, to: 16_000).isEmpty)
    }

    @Test(arguments: [48_000.0, 44_100.0])
    func streamingResamplerMatchesLengthAndToneAcrossChunks(_ rate: Double) throws {
        let input = sine(frequency: 440, sampleRate: rate, seconds: 1)
        let resampler = try StreamingResampler(from: rate, to: 16_000)
        let chunk = Int(rate * 0.02)
        var output: [Float] = []
        var start = 0
        while start < input.count {
            let end = min(start + chunk, input.count)
            try resampler.process(input.span.extracting(start..<end), appendingTo: &output)
            start = end
        }
        #expect(abs(output.count - 16_000) <= 160)
        let middle = output[1_600..<14_400]
        let measuredFrequency = Double(zeroCrossings(middle)) / 2 / (Double(middle.count) / 16_000)
        #expect(abs(measuredFrequency - 440) < 5)
        #expect(abs(rms(middle) - Float(0.5 / 2.0.squareRoot())) < 0.02)
    }

    @Test(arguments: [44_100.0, 24_000.0, 96_000.0])
    func handlesCommonDeviceRates(_ rate: Double) async throws {
        let input = sine(frequency: 300, sampleRate: rate, seconds: 0.5)
        let output = try await Resampler.resample(input, from: rate, to: 16_000)
        #expect(abs(output.count - 8_000) <= 32)
    }
}
