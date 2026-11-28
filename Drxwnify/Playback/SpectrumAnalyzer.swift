import SwiftUI
import UIKit
import AVFoundation
import Accelerate

/// Проверка спектра и построение спектрограммы — нативный перенос `playback/SpectrumCheck.kt` на `Accelerate/vDSP`.
enum SpectrumAnalyzer {
    struct Result {
        let sampleRate: Double
        let durationSeconds: Double
        let cutoffKHz: Double
        let minCutoffKHz: Double
        let medianCutoffKHz: Double
        let maxCutoffKHz: Double
        let equivalentKbps: Int
        let reportedKbps: Int
        let isUpscaled: Bool
        let isFullBand: Bool
        let spectrogram: UIImage?
    }

    enum AnalysisError: LocalizedError {
        case noLocalFile
        case unreadableAudio

        var errorDescription: String? {
            switch self {
            case .noLocalFile: return L("spectrum_hint")
            case .unreadableAudio: return "Не удалось декодировать аудиофайл"
            }
        }
    }

    static func analyze(fileURL: URL, reportedKbps: Int = 0) async throws -> Result {
        if (try? AVAudioFile(forReading: fileURL)) != nil {
            return try await Task.detached(priority: .userInitiated) {
                try compute(fileURL: fileURL, reportedKbps: reportedKbps)
            }.value
        }

        let converted = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        guard let export = AVAssetExportSession(asset: AVURLAsset(url: fileURL), presetName: AVAssetExportPresetAppleM4A) else {
            throw AnalysisError.unreadableAudio
        }
        export.outputURL = converted
        export.outputFileType = .m4a
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { continuation.resume() }
        }
        guard export.status == .completed else {
            try? FileManager.default.removeItem(at: converted)
            throw AnalysisError.unreadableAudio
        }
        defer { try? FileManager.default.removeItem(at: converted) }
        return try await Task.detached(priority: .userInitiated) {
            try compute(fileURL: converted, reportedKbps: reportedKbps)
        }.value
    }

    private static func compute(fileURL: URL, reportedKbps: Int) throws -> Result {
        guard let file = try? AVAudioFile(forReading: fileURL) else {
            throw AnalysisError.unreadableAudio
        }
        let sr = file.processingFormat.sampleRate
        let totalFrames = Int(file.length)
        guard sr > 8000, totalFrames > 4096 else { throw AnalysisError.unreadableAudio }
        let duration = Double(totalFrames) / sr

        let fftSize = 2048
        let log2n = vDSP_Length(log2(Double(fftSize)))
        guard let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            throw AnalysisError.unreadableAudio
        }
        defer { vDSP_destroy_fftsetup(fftSetup) }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        let half = fftSize / 2
        let nyquistKHz = (sr / 2.0) / 1000.0
        let columns = 260
        let strideFrames = max(fftSize, (totalFrames - fftSize) / max(1, columns - 1))

        var columnsDb: [[Float]] = []
        columnsDb.reserveCapacity(columns)
        var cutoffs: [Double] = []

        guard let readBuffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(fftSize)) else {
            throw AnalysisError.unreadableAudio
        }

        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var mags = [Float](repeating: 0, count: half)
        var samples = [Float](repeating: 0, count: fftSize)

        let actualCols = min(columns, max(1, (totalFrames - fftSize) / strideFrames + 1))
        for col in 0..<actualCols {
            let pos = AVAudioFramePosition(min(totalFrames - fftSize, col * strideFrames))
            file.framePosition = pos
            readBuffer.frameLength = 0
            do {
                try file.read(into: readBuffer, frameCount: AVAudioFrameCount(fftSize))
            } catch {
                continue
            }
            let count = Int(readBuffer.frameLength)
            if count < fftSize { continue }

            let channels = Int(readBuffer.format.channelCount)
            guard let chData = readBuffer.floatChannelData else { continue }
            if channels >= 2 {
                let c0 = chData[0], c1 = chData[1]
                for i in 0..<fftSize { samples[i] = 0.5 * (c0[i] + c1[i]) * window[i] }
            } else {
                let c0 = chData[0]
                for i in 0..<fftSize { samples[i] = c0[i] * window[i] }
            }

            real.withUnsafeMutableBufferPointer { rBuf in
                imag.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    samples.withUnsafeBytes { raw in
                        let complexPtr = raw.bindMemory(to: DSPComplex.self)
                        vDSP_ctoz(complexPtr.baseAddress!, 2, &split, 1, vDSP_Length(half))
                    }
                    vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(half))
                }
            }

            var db = [Float](repeating: -100, count: half)
            let scale: Float = 1.0 / Float(fftSize * fftSize)
            for i in 0..<half {
                let power = max(mags[i] * scale, 1e-12)
                db[i] = max(-100, min(0, 10.0 * log10f(power)))
            }
            columnsDb.append(db)

            let midStart = Int(Double(half) * (1.0 / nyquistKHz))
            let midEnd = min(half - 1, Int(Double(half) * (8.0 / nyquistKHz)))
            if midEnd > midStart {
                var midSum: Float = 0
                for b in midStart..<midEnd { midSum += db[b] }
                let midAvg = midSum / Float(midEnd - midStart)
                if midAvg > -72 {
                    let threshold = midAvg - 36.0
                    var lastActiveBin = midStart
                    for b in stride(from: half - 1, through: midStart, by: -1) {
                        if db[b] >= threshold {
                            lastActiveBin = b
                            break
                        }
                    }
                    let freqKHz = (Double(lastActiveBin) / Double(half)) * nyquistKHz
                    cutoffs.append(freqKHz)
                }
            }
        }

        let sorted = cutoffs.sorted()
        let minC = sorted.first ?? 0
        let medC = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        let p85C = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.85))]
        let maxC = sorted.last ?? 0
        let effectiveCutoff = p85C

        let eqKbps: Int
        if effectiveCutoff >= 20.4 { eqKbps = 1000 }
        else if effectiveCutoff >= 19.3 { eqKbps = 320 }
        else if effectiveCutoff >= 18.0 { eqKbps = 256 }
        else if effectiveCutoff >= 16.5 { eqKbps = 192 }
        else if effectiveCutoff >= 15.2 { eqKbps = 128 }
        else if effectiveCutoff >= 13.0 { eqKbps = 96 }
        else { eqKbps = 64 }

        let isFullBand = effectiveCutoff >= min(20.4, nyquistKHz - 1.2)
        let isUpscaled = reportedKbps >= 256 && effectiveCutoff < 17.5

        let image = renderSpectrogram(columns: columnsDb)

        return Result(
            sampleRate: sr,
            durationSeconds: duration,
            cutoffKHz: effectiveCutoff,
            minCutoffKHz: minC,
            medianCutoffKHz: medC,
            maxCutoffKHz: maxC,
            equivalentKbps: eqKbps,
            reportedKbps: reportedKbps,
            isUpscaled: isUpscaled,
            isFullBand: isFullBand,
            spectrogram: image
        )
    }

    private static func renderSpectrogram(columns: [[Float]]) -> UIImage? {
        guard !columns.isEmpty, let bins = columns.first?.count, bins > 0 else { return nil }
        let width = columns.count
        let height = min(256, bins)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)

        for x in 0..<width {
            let col = columns[x]
            for y in 0..<height {
                let normFreq = 1.0 - (Double(y) / Double(max(1, height - 1)))
                let bin = min(bins - 1, max(0, Int(normFreq * Double(bins - 1))))
                let db = col[bin]
                let t = max(0, min(1, (db + 96.0) / 81.0))
                let (r, g, b) = magmaColor(t)
                let idx = (y * width + x) * 4
                pixels[idx + 0] = r
                pixels[idx + 1] = g
                pixels[idx + 2] = b
                pixels[idx + 3] = 255
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: cg)
    }

    private static func magmaColor(_ t: Float) -> (UInt8, UInt8, UInt8) {
        let stops: [(Float, Float, Float, Float)] = [
            (0.00, 0.02, 0.01, 0.06),
            (0.25, 0.25, 0.06, 0.42),
            (0.55, 0.72, 0.20, 0.46),
            (0.80, 0.96, 0.54, 0.26),
            (1.00, 0.99, 0.96, 0.76),
        ]
        for i in 0..<(stops.count - 1) {
            let a = stops[i], b = stops[i + 1]
            if t <= b.0 {
                let f = max(0, min(1, (t - a.0) / max(0.0001, b.0 - a.0)))
                let r = UInt8((a.1 + (b.1 - a.1) * f) * 255)
                let g = UInt8((a.2 + (b.2 - a.2) * f) * 255)
                let bl = UInt8((a.3 + (b.3 - a.3) * f) * 255)
                return (r, g, bl)
            }
        }
        return (252, 245, 194)
    }
}

struct SpectrumSheet: View {
    let track: Track
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var player: PlayerController
    @Environment(\.presentationMode) private var presentation

    @State private var result: SpectrumAnalyzer.Result?
    @State private var loading = true
    @State private var error: String?
    @State private var shareImage: UIImage?
    @State private var savedToast = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        ArtworkView(url: track.artworkUrl, size: 52, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.headline).lineLimit(1)
                            Text(track.artistNames).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }

                    if loading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(L("spectrum_full")).foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 160)
                    } else if let error = error {
                        VStack(spacing: 12) {
                            Image(systemName: "waveform.path.ecg").font(.largeTitle).foregroundColor(.secondary)
                            Text(error).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                            if downloads.fileURL(track.id) == nil {
                                Button(action: { downloads.download([track]) }) {
                                    Label(L("action_download"), systemImage: "arrow.down.to.line")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 18).padding(.vertical, 10)
                                        .foregroundColor(Color(.systemBackground))
                                        .adaptiveGlassCapsule(tint: Color.accentColor)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 160)
                    } else if let r = result {
                        if let img = r.spectrogram {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    VStack {
                                        HStack {
                                            Text(String(format: "%.1f kHz", r.sampleRate / 2000.0))
                                            Spacer()
                                        }
                                        Spacer()
                                        HStack {
                                            Text("0 kHz")
                                            Spacer()
                                            Text(formatDuration(ms: Int(r.durationSeconds * 1000)))
                                        }
                                    }
                                    .font(.caption2.monospacedDigit())
                                    .foregroundColor(.white.opacity(0.85))
                                    .padding(6)
                                )
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: r.isUpscaled ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                                    .foregroundColor(r.isUpscaled ? .orange : .green)
                                Text(r.isFullBand
                                     ? L("spectrum_full_band", r.cutoffKHz)
                                     : L("spectrum_equivalent", r.equivalentKbps, r.cutoffKHz))
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(L("spectrum_distribution", r.minCutoffKHz, r.medianCutoffKHz, r.maxCutoffKHz))
                                .font(.caption).foregroundColor(.secondary)
                            Text(L("spectrum_from_file") + " · \(Int(r.sampleRate)) Hz")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .adaptiveGlassRect(cornerRadius: 16, interactive: false)

                        if let img = r.spectrogram {
                            HStack(spacing: 10) {
                                Button(action: {
                                    UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                                    savedToast = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { savedToast = false }
                                }) {
                                    Label(savedToast ? "✓" : L("ios_cover_save"), systemImage: "square.and.arrow.down")
                                        .font(.subheadline.weight(.medium))
                                        .frame(maxWidth: .infinity, minHeight: 42)
                                        .adaptiveGlassCapsule(interactive: true)
                                }
                                .buttonStyle(PlainButtonStyle())

                                Button(action: { shareImage = img }) {
                                    Label(L("share"), systemImage: "square.and.arrow.up")
                                        .font(.subheadline.weight(.medium))
                                        .frame(maxWidth: .infinity, minHeight: 42)
                                        .adaptiveGlassCapsule(interactive: true)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(AppTheme.rowBackground.ignoresSafeArea())
            .navigationTitle(L("spectrum_full"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button(L("close")) { presentation.wrappedValue.dismiss() },
                trailing: Button(action: run) { Image(systemName: "arrow.clockwise") }
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .themedSheet()
        .sheet(isPresented: Binding(get: { shareImage != nil }, set: { if !$0 { shareImage = nil } })) {
            if let img = shareImage { ShareSheet(items: [img]) }
        }
        .onAppear(perform: run)
    }

    private func run() {
        loading = true
        error = nil
        result = nil
        guard let url = downloads.fileURL(track.id) else {
            loading = false
            error = SpectrumAnalyzer.AnalysisError.noLocalFile.localizedDescription
            return
        }
        let kbps = (player.current?.id == track.id ? (player.servingStream?.bitrate ?? 0) / 1000 : 0)
        Task {
            do {
                let r = try await SpectrumAnalyzer.analyze(fileURL: url, reportedKbps: kbps)
                await MainActor.run {
                    result = r
                    loading = false
                }
            } catch let e {
                await MainActor.run {
                    error = e.localizedDescription
                    loading = false
                }
            }
        }
    }
}
