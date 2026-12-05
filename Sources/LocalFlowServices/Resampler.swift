import AVFoundation

public enum AudioError: Error, Equatable, CustomStringConvertible {
    case noInputDevice
    case unsupportedFormat(String)
    case converterUnavailable
    case conversionFailed(String)
    case engineStartFailed(String)

    public var description: String {
        switch self {
        case .noInputDevice: "no audio input device"
        case .unsupportedFormat(let format): "unsupported input format: \(format)"
        case .converterUnavailable: "cannot create sample rate converter"
        case .conversionFailed(let reason): "sample rate conversion failed: \(reason)"
        case .engineStartFailed(let reason): "audio engine failed to start: \(reason)"
        }
    }
}

public final class StreamingResampler {
    private let sourceFormat: AVAudioFormat
    private let targetFormat: AVAudioFormat
    private let converter: AVAudioConverter
    private let ratio: Double

    public init(from sourceRate: Double, to targetRate: Double) throws(AudioError) {
        guard
            let sourceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sourceRate, channels: 1, interleaved: false),
            let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: targetRate, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: sourceFormat, to: targetFormat)
        else { throw .converterUnavailable }
        converter.sampleRateConverterQuality = AVAudioQuality.medium.rawValue
        self.sourceFormat = sourceFormat
        self.targetFormat = targetFormat
        self.converter = converter
        ratio = targetRate / sourceRate
    }

    public func reset() {
        converter.reset()
    }

    public func process(_ samples: borrowing Span<Float>, appendingTo output: inout [Float]) throws(AudioError) {
        guard !samples.isEmpty else { return }
        guard let input = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(samples.count)) else {
            throw .converterUnavailable
        }
        input.frameLength = AVAudioFrameCount(samples.count)
        let destination = input.floatChannelData![0]
        for index in samples.indices {
            destination[index] = samples[index]
        }

        let capacity = Int((Double(samples.count) * ratio).rounded(.up)) + 1_024
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: AVAudioFrameCount(capacity)) else {
            throw .converterUnavailable
        }
        var fed = false
        while true {
            converted.frameLength = 0
            var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                if fed {
                    inputStatus.pointee = .noDataNow
                    return nil
                }
                fed = true
                inputStatus.pointee = .haveData
                return input
            }
            if let conversionError { throw .conversionFailed(conversionError.localizedDescription) }
            if converted.frameLength > 0 {
                output.append(contentsOf: UnsafeBufferPointer(start: converted.floatChannelData![0], count: Int(converted.frameLength)))
            }
            switch status {
            case .haveData: continue
            case .inputRanDry, .endOfStream: return
            case .error: throw .conversionFailed("converter returned an error status")
            @unknown default: return
            }
        }
    }
}

public enum Resampler {
    @concurrent
    public static func resample(_ samples: [Float], from sourceRate: Double, to targetRate: Double) async throws(AudioError) -> [Float] {
        try resampleSynchronously(samples, from: sourceRate, to: targetRate)
    }

    public static func resampleSynchronously(_ samples: [Float], from sourceRate: Double, to targetRate: Double) throws(AudioError) -> [Float] {
        if samples.isEmpty { return [] }
        if sourceRate == targetRate { return samples }
        guard
            let sourceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sourceRate, channels: 1, interleaved: false),
            let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: targetRate, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: sourceFormat, to: targetFormat),
            let input = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(samples.count))
        else { throw .converterUnavailable }
        converter.sampleRateConverterQuality = AVAudioQuality.high.rawValue

        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            input.floatChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }

        let expected = Int((Double(samples.count) * targetRate / sourceRate).rounded(.up))
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: AVAudioFrameCount(expected + 1024)) else {
            throw .converterUnavailable
        }

        var result: [Float] = []
        result.reserveCapacity(expected)
        var fed = false
        while true {
            output.frameLength = 0
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
                if fed {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                fed = true
                inputStatus.pointee = .haveData
                return input
            }
            if let conversionError { throw .conversionFailed(conversionError.localizedDescription) }
            if output.frameLength > 0 {
                result.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
            }
            switch status {
            case .haveData: continue
            case .endOfStream, .inputRanDry: return result
            case .error: throw .conversionFailed("converter returned an error status")
            @unknown default: return result
            }
        }
    }
}
