// Audio helpers with no UI, so they can be tested on a Mac.

import Accelerate
import AVFAudio

/// Converts microphone audio to the 16 kHz the speech model expects, piece by
/// piece as it arrives. The keyboard has a small memory limit, and this keeps
/// a minute of speech under 4 MB.
final class Resampler {
    static let outputRate = 16_000.0
    private let converter: AVAudioConverter
    private let input: AVAudioFormat
    private let output: AVAudioFormat

    init?(inputRate: Double) {
        guard inputRate > 0,
              let input = AVAudioFormat(standardFormatWithSampleRate: inputRate, channels: 1),
              let output = AVAudioFormat(standardFormatWithSampleRate: Self.outputRate, channels: 1),
              let converter = AVAudioConverter(from: input, to: output) else { return nil }
        self.input = input
        self.output = output
        self.converter = converter
    }

    func process(_ chunk: [Float]) -> [Float] {
        guard !chunk.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(chunk.count)) else { return [] }
        buffer.frameLength = AVAudioFrameCount(chunk.count)
        chunk.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: chunk.count) }
        return run(buffer, frames: chunk.count, whenEmpty: .noDataNow)
    }

    /// Returns the last few milliseconds still held by the converter.
    func finish() -> [Float] { run(nil, frames: 4096, whenEmpty: .endOfStream) }

    private func run(_ buffer: AVAudioPCMBuffer?, frames: Int, whenEmpty: AVAudioConverterInputStatus) -> [Float] {
        let capacity = AVAudioFrameCount(Double(frames) * Self.outputRate / input.sampleRate) + 256
        guard let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return [] }
        var pending = buffer
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if let next = pending {
                pending = nil
                status.pointee = .haveData
                return next
            }
            status.pointee = whenEmpty
            return nil
        }
        guard error == nil else { return [] }
        return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
    }
}

enum Loudness {
    /// Below this the clip is silence, and the model would invent words like
    /// "Okay." for it. Value measured by tgrozier25/parakeet-keyboard.
    static let silence: Float = 0.0013

    static func rms(_ samples: some Collection<Float>) -> Float {
        let samples = Array(samples)
        guard !samples.isEmpty else { return 0 }
        return vDSP.rootMeanSquare(samples)
    }

    /// The loudest 100 ms, so one short word counts but one click doesn't.
    static func peak(_ samples: [Float], rate: Double = Resampler.outputRate) -> Float {
        let window = max(1, Int(rate / 10))
        guard samples.count > window else { return rms(samples) }
        return stride(from: 0, through: samples.count - window, by: max(1, window / 2))
            .map { rms(samples[$0..<$0 + window]) }.max() ?? 0
    }
}
