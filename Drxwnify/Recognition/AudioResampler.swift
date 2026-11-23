import Foundation
import AVFoundation

/// Resamples audio buffers to 16kHz mono 16-bit PCM for Shazam fingerprinting.
enum AudioResampler {
    static let targetSampleRate: Double = 16000.0

    static let targetFormat: AVAudioFormat = {
        AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: targetSampleRate, channels: 1, interleaved: false)!
    }()

    /// Resamples an input `AVAudioPCMBuffer` into 16kHz mono 16-bit PCM samples.
    static func resample(buffer: AVAudioPCMBuffer) -> [Int16] {
        if buffer.format.sampleRate == targetSampleRate && buffer.format.channelCount == 1 && buffer.format.commonFormat == .pcmFormatInt16 {
            guard let int16Data = buffer.int16ChannelData?[0] else { return [] }
            return Array(UnsafeBufferPointer(start: int16Data, count: Int(buffer.frameLength)))
        }

        guard let converter = AVAudioConverter(from: buffer.format, to: targetFormat) else {
            return []
        }

        let ratio = targetSampleRate / buffer.format.sampleRate
        let targetFrameCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 1024)

        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: targetFrameCapacity) else {
            return []
        }

        var isDone = false
        var convError: NSError?

        let inputBlock: AVAudioConverterInputBlock = { inNumPackets, outStatus in
            if isDone {
                outStatus.pointee = .noDataNow
                return nil
            }
            isDone = true
            outStatus.pointee = .haveData
            return buffer
        }

        converter.convert(to: outputBuffer, error: &convError, withInputFrom: inputBlock)

        guard convError == nil, let int16Data = outputBuffer.int16ChannelData?[0] else {
            return []
        }

        return Array(UnsafeBufferPointer(start: int16Data, count: Int(outputBuffer.frameLength)))
    }
}
