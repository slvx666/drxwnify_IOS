import Foundation

/// Pure Swift implementation of the Shazam audio fingerprinting algorithm (DejaVu format).
/// Ported from `ShazamSignatureGenerator.kt` (based on SongRec/vibra).
final class ShazamSignatureGenerator {

    private static let sampleRate = 16000
    private static let fftSize = 2048
    private static let fftOutputSize = fftSize / 2 + 1 // 1025
    private static let maxPeaks = 255
    private static let maxTimeSeconds = 12.0
    private static let ringBufSize = 256

    private static let band250_520 = 0
    private static let band520_1450 = 1
    private static let band1450_3500 = 2
    private static let band3500_5500 = 3

    private static let hanning: [Double] = {
        (0..<fftSize).map { i in
            0.5 * (1.0 - cos(2.0 * Double.pi * Double(i + 1) / 2049.0))
        }
    }()

    /// Generates a Shazam-compatible audio fingerprint from raw 16-bit mono 16kHz PCM samples.
    static func fromI16(_ pcm: [Int16]) -> String {
        return State().process(pcm)
    }

    private struct FrequencyPeak {
        let fftPassNumber: Int
        let peakMagnitude: Int
        let correctedPeakFrequencyBin: Int
    }

    private final class State {
        private var samplesRing = [Int](repeating: 0, count: fftSize)
        private var samplesPos = 0

        private var fftOutputs = [[Double]](repeating: [Double](repeating: 0, count: fftOutputSize), count: ringBufSize)
        private var fftPos = 0
        private var fftNumWritten = 0

        private var spreadFfts = [[Double]](repeating: [Double](repeating: 0, count: fftOutputSize), count: ringBufSize)
        private var spreadPos = 0
        private var spreadNumWritten = 0

        private var numSamples = 0
        private var bandPeaks: [[FrequencyPeak]] = [[], [], [], []]
        private var totalPeaks = 0

        func process(_ pcm: [Int16]) -> String {
            var offset = 0
            while offset + 128 <= pcm.count {
                let elapsedSec = Double(numSamples) / Double(sampleRate)
                if elapsedSec >= maxTimeSeconds && totalPeaks >= maxPeaks { break }

                numSamples += 128
                feedSamples(pcm, start: offset, count: 128)
                doFFT()
                doPeakSpreadingAndRecognition()
                offset += 128
            }
            return encodeSignature()
        }

        private func feedSamples(_ pcm: [Int16], start: Int, count: Int) {
            for k in start..<(start + count) {
                samplesRing[samplesPos] = Int(pcm[k])
                samplesPos = (samplesPos + 1) % fftSize
            }
        }

        private func doFFT() {
            var windowed = [Double](repeating: 0, count: fftSize)
            for i in 0..<fftSize {
                let ringIdx = (samplesPos + i) % fftSize
                windowed[i] = Double(samplesRing[ringIdx]) * hanning[i]
            }
            let result = computeRfft(windowed)
            fftOutputs[fftPos] = result
            fftPos = (fftPos + 1) % ringBufSize
            fftNumWritten += 1
        }

        private func doPeakSpreadingAndRecognition() {
            doPeakSpreading()
            if spreadNumWritten >= 47 {
                doPeakRecognition()
            }
        }

        private func doPeakSpreading() {
            let lastFftIdx = (fftPos - 1 + ringBufSize) % ringBufSize
            var spread = fftOutputs[lastFftIdx]

            for pos in 0..<(fftOutputSize - 2) {
                spread[pos] = max(spread[pos], max(spread[pos + 1], spread[pos + 2]))
            }

            for pos in 0..<fftOutputSize {
                var maxVal = spread[pos]
                for offset in [-1, -3, -6] {
                    let idx = ((spreadPos + offset) % ringBufSize + ringBufSize) % ringBufSize
                    let oldVal = spreadFfts[idx][pos]
                    if oldVal > maxVal { maxVal = oldVal }
                    spreadFfts[idx][pos] = maxVal
                }
            }

            spreadFfts[spreadPos] = spread
            spreadPos = (spreadPos + 1) % ringBufSize
            spreadNumWritten += 1
        }

        private func doPeakRecognition() {
            let fftMinus46 = fftOutputs[(fftPos - 46 + ringBufSize * 2) % ringBufSize]
            let spreadMinus49 = spreadFfts[(spreadPos - 49 + ringBufSize * 2) % ringBufSize]

            let otherOffsets = [-53, -45, 165, 172, 179, 186, 193, 200, 214, 221, 228, 235, 242, 249]

            for binPos in 10..<(fftOutputSize - 8) {
                let fftVal = fftMinus46[binPos]
                if fftVal < 1.0 / 64.0 || fftVal < spreadMinus49[binPos] { continue }

                var maxNeighborSpread49 = 0.0
                for neighborOffset in [-10, -7, -4, -3, 1, 2, 5, 8] {
                    let v = spreadMinus49[binPos + neighborOffset]
                    if v > maxNeighborSpread49 { maxNeighborSpread49 = v }
                }
                if fftVal <= maxNeighborSpread49 { continue }

                var maxNeighborOther = maxNeighborSpread49
                for otherOffset in otherOffsets {
                    let spreadIdx = ((spreadPos + otherOffset) % ringBufSize + ringBufSize) % ringBufSize
                    let v = spreadFfts[spreadIdx][binPos - 1]
                    if v > maxNeighborOther { maxNeighborOther = v }
                }
                if fftVal <= maxNeighborOther { continue }

                let fftNumber = spreadNumWritten - 46

                let peakMag = log(max(1.0 / 64.0, fftVal)) * 1477.3 + 6144
                let peakMagBefore = log(max(1.0 / 64.0, fftMinus46[binPos - 1])) * 1477.3 + 6144
                let peakMagAfter = log(max(1.0 / 64.0, fftMinus46[binPos + 1])) * 1477.3 + 6144

                let peakVariation1 = peakMag * 2 - peakMagBefore - peakMagAfter
                let peakVariation2 = (peakMagAfter - peakMagBefore) * 32 / peakVariation1

                let correctedBin = Double(binPos) * 64.0 + peakVariation2
                let frequencyHz = correctedBin * (16000.0 / 2.0 / 1024.0 / 64.0)

                let band: Int
                if frequencyHz < 250.0 { continue }
                else if frequencyHz < 520.0 { band = band250_520 }
                else if frequencyHz < 1450.0 { band = band520_1450 }
                else if frequencyHz < 3500.0 { band = band1450_3500 }
                else if frequencyHz <= 5500.0 { band = band3500_5500 }
                else { continue }

                bandPeaks[band].append(FrequencyPeak(
                    fftPassNumber: fftNumber,
                    peakMagnitude: Int(peakMag),
                    correctedPeakFrequencyBin: Int(correctedBin)
                ))
                totalPeaks += 1
            }
        }

        private func encodeSignature() -> String {
            var contents = [UInt8]()

            for bandId in 0...3 {
                let peaks = bandPeaks[bandId]
                if peaks.isEmpty { continue }

                var peakBytes = [UInt8]()
                var prevFftPassNumber = 0

                for peak in peaks {
                    let diff = peak.fftPassNumber - prevFftPassNumber
                    if diff >= 255 {
                        peakBytes.append(0xFF)
                        writeLE32(&peakBytes, UInt32(peak.fftPassNumber))
                        prevFftPassNumber = peak.fftPassNumber
                    }
                    peakBytes.append(UInt8((peak.fftPassNumber - prevFftPassNumber) & 0xFF))
                    writeLE16(&peakBytes, UInt16(peak.peakMagnitude & 0xFFFF))
                    writeLE16(&peakBytes, UInt16(peak.correctedPeakFrequencyBin & 0xFFFF))
                    prevFftPassNumber = peak.fftPassNumber
                }

                writeLE32(&contents, UInt32(0x60030040 + bandId))
                writeLE32(&contents, UInt32(peakBytes.count))
                contents.append(contentsOf: peakBytes)

                let pad = (4 - peakBytes.count % 4) % 4
                for _ in 0..<pad { contents.append(0) }
            }

            let sizeMinusHeader = contents.count + 8
            let samplesAndOffset = UInt32(numSamples) + UInt32(Double(sampleRate) * 0.24)

            var header = [UInt8](repeating: 0, count: 48)
            writeLE32ToBuf(&header, 0, 0xcafe2580)
            writeLE32ToBuf(&header, 4, 0) // CRC32 placeholder
            writeLE32ToBuf(&header, 8, UInt32(sizeMinusHeader))
            writeLE32ToBuf(&header, 12, 0x94119c00)
            // void1[3] = 16..27 = 0
            writeLE32ToBuf(&header, 28, UInt32(3 << 27)) // shifted sample rate id
            // void2[2] = 32..39 = 0
            writeLE32ToBuf(&header, 40, samplesAndOffset)
            writeLE32ToBuf(&header, 44, UInt32((15 << 19) + 0x40000))

            var fullBuf = [UInt8]()
            fullBuf.append(contentsOf: header)
            writeLE32(&fullBuf, 0x40000000)
            writeLE32(&fullBuf, UInt32(contents.count + 8))
            fullBuf.append(contentsOf: contents)

            let crc = CRC32Checksum.checksum(fullBuf, from: 8, length: fullBuf.count - 8)
            fullBuf[4] = UInt8(crc & 0xFF)
            fullBuf[5] = UInt8((crc >> 8) & 0xFF)
            fullBuf[6] = UInt8((crc >> 16) & 0xFF)
            fullBuf[7] = UInt8((crc >> 24) & 0xFF)

            let base64 = Data(fullBuf).base64EncodedString()
            return "data:audio/vnd.shazam.sig;base64,\(base64)"
        }

        private func writeLE32(_ buf: inout [UInt8], _ val: UInt32) {
            buf.append(UInt8(val & 0xFF))
            buf.append(UInt8((val >> 8) & 0xFF))
            buf.append(UInt8((val >> 16) & 0xFF))
            buf.append(UInt8((val >> 24) & 0xFF))
        }

        private func writeLE16(_ buf: inout [UInt8], _ val: UInt16) {
            buf.append(UInt8(val & 0xFF))
            buf.append(UInt8((val >> 8) & 0xFF))
        }

        private func writeLE32ToBuf(_ buf: inout [UInt8], _ offset: Int, _ val: UInt32) {
            buf[offset] = UInt8(val & 0xFF)
            buf[offset + 1] = UInt8((val >> 8) & 0xFF)
            buf[offset + 2] = UInt8((val >> 16) & 0xFF)
            buf[offset + 3] = UInt8((val >> 24) & 0xFF)
        }

        private func computeRfft(_ windowed: [Double]) -> [Double] {
            let n = windowed.count
            var re = windowed
            var im = [Double](repeating: 0, count: n)

            var j = 0
            for i in 1..<n {
                var bit = n >> 1
                while j & bit != 0 {
                    j ^= bit
                    bit >>= 1
                }
                j ^= bit
                if i < j {
                    let tmpRe = re[i]; re[i] = re[j]; re[j] = tmpRe
                    let tmpIm = im[i]; im[i] = im[j]; im[j] = tmpIm
                }
            }

            var len = 2
            while len <= n {
                let halfLen = len >> 1
                let ang = -Double.pi / Double(halfLen)
                let wBaseRe = cos(ang)
                let wBaseIm = sin(ang)
                var i = 0
                while i < n {
                    var wRe = 1.0
                    var wIm = 0.0
                    for k in 0..<halfLen {
                        let u = i + k
                        let v = u + halfLen
                        let evenRe = re[u]
                        let evenIm = im[u]
                        let oddRe = re[v] * wRe - im[v] * wIm
                        let oddIm = re[v] * wIm + im[v] * wRe
                        re[u] = evenRe + oddRe
                        im[u] = evenIm + oddIm
                        re[v] = evenRe - oddRe
                        im[v] = evenIm - oddIm
                        let nextWRe = wRe * wBaseRe - wIm * wBaseIm
                        wIm = wRe * wBaseIm + wIm * wBaseRe
                        wRe = nextWRe
                    }
                    i += len
                }
                len <<= 1
            }

            var out = [Double](repeating: 0, count: fftOutputSize)
            for k in 0..<fftOutputSize {
                let magSq = (re[k] * re[k] + im[k] * im[k]) / 131072.0 // 2^17
                out[k] = max(magSq, 1e-10)
            }
            return out
        }
    }
}

/// Standard IEEE 802.3 CRC32 checksum calculator matching java.util.zip.CRC32.
enum CRC32Checksum {
    private static let table: [UInt32] = {
        (0...255).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1 != 0) ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    static func checksum(_ data: [UInt8], from: Int = 0, length: Int? = nil) -> UInt32 {
        let len = length ?? (data.count - from)
        var crc: UInt32 = 0xFFFFFFFF
        for i in from..<(from + len) {
            let idx = Int((crc ^ UInt32(data[i])) & 0xFF)
            crc = (crc >> 8) ^ table[idx]
        }
        return crc ^ 0xFFFFFFFF
    }
}
