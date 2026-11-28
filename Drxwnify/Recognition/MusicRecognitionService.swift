import Foundation
import AVFoundation
import Combine

struct RecognitionResult: Codable, Identifiable, Equatable {
    var id: String { trackId }
    var trackId: String
    var title: String
    var artist: String
    var album: String?
    var coverArtUrl: String?
    var coverArtHqUrl: String?
    var genre: String?
    var releaseDate: String?
    var label: String?
    var shazamUrl: String?
    var appleMusicUrl: String?
    var spotifyUrl: String?
    var isrc: String?
    var youtubeVideoId: String?
}

enum RecognitionStatus: Equatable {
    case ready
    case listening(amplitude: Float)
    case processing
    case success(RecognitionResult)
    case noMatch(String)
    case error(String)
}

final class MusicRecognitionService: ObservableObject {
    static let shared = MusicRecognitionService()

    @Published var status: RecognitionStatus = .ready

    private var audioEngine: AVAudioEngine?
    private var recordedSamples: [Int16] = []
    private var recordingTimer: Timer?
    private let targetRecordingSeconds: Double = 10.0
    private let sampleRate: Double = 16000.0

    func reset() {
        stopRecording()
        status = .ready
    }

    func startRecognition(database: AppDatabase?) {
        guard status == .ready || status == .noMatch("") else { return }

        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            beginRecording(database: database)
        case .denied:
            status = .error("Microphone permission denied")
        case .undetermined:
            session.requestRecordPermission { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.beginRecording(database: database)
                    } else {
                        self?.status = .error("Microphone permission denied")
                    }
                }
            }
        @unknown default:
            status = .error("Microphone unavailable")
        }
    }

    private func beginRecording(database: AppDatabase?) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)

            recordedSamples.removeAll()
            recordedSamples.reserveCapacity(Int(targetRecordingSeconds * sampleRate))

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let inputFormat = inputNode.inputFormat(forBus: 0)

            inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
                guard let self = self else { return }
                let resampled = AudioResampler.resample(buffer: buffer)
                DispatchQueue.main.async {
                    self.recordedSamples.append(contentsOf: resampled)

                    // Calculate amplitude for UI animation
                    var maxAmp: Float = 0
                    for s in resampled {
                        let a = abs(Float(s)) / 32768.0
                        if a > maxAmp { maxAmp = a }
                    }
                    self.status = .listening(amplitude: maxAmp)
                }
            }

            try engine.start()
            self.audioEngine = engine
            self.status = .listening(amplitude: 0)

            recordingTimer = Timer.scheduledTimer(withTimeInterval: targetRecordingSeconds, repeats: false) { [weak self] _ in
                self?.finishRecording(database: database)
            }
        } catch {
            status = .error("Recording failed: \(error.localizedDescription)")
            stopRecording()
        }
    }

    private func stopRecording() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
    }

    private func finishRecording(database: AppDatabase?) {
        stopRecording()
        status = .processing

        let pcm = recordedSamples
        Task.detached { [weak self] in
            guard let self = self else { return }
            let signature = ShazamSignatureGenerator.fromI16(pcm)
            let result = await self.queryShazam(signature: signature, durationMs: Int64(Double(pcm.count) / 16.0))

            await MainActor.run {
                switch result {
                case .success(let rec):
                    self.status = .success(rec)
                    if let db = database {
                        self.saveToHistory(rec, db: db)
                    }
                case .failure(let err):
                    if err.localizedDescription.contains("404") || err.localizedDescription.contains("No match") {
                        self.status = .noMatch("No matches found")
                    } else {
                        self.status = .error(err.localizedDescription)
                    }
                }
            }
        }
    }

    private func saveToHistory(_ rec: RecognitionResult, db: AppDatabase) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        Task {
            try? await db.pool.write { database in
                try database.execute(
                    sql: """
                    INSERT INTO recognition_history (
                        trackId, title, artist, album, coverArtUrl, coverArtHqUrl,
                        genre, releaseDate, label, shazamUrl, appleMusicUrl,
                        spotifyUrl, isrc, youtubeVideoId, recognizedAt, liked
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
                    """,
                    arguments: [
                        rec.trackId, rec.title, rec.artist, rec.album, rec.coverArtUrl, rec.coverArtHqUrl,
                        rec.genre, rec.releaseDate, rec.label, rec.shazamUrl, rec.appleMusicUrl,
                        rec.spotifyUrl, rec.isrc, rec.youtubeVideoId, now
                    ]
                )
            }
        }
    }

    private func queryShazam(signature: String, durationMs: Int64) async -> Result<RecognitionResult, Error> {
        let uuid1 = UUID().uuidString.uppercased()
        let uuid2 = UUID().uuidString

        guard var comps = URLComponents(string: "https://amp.shazam.com/discovery/v5/en/US/android/-/tag/\(uuid1)/\(uuid2)") else {
            return .failure(NSError(domain: "Shazam", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
        }

        comps.queryItems = [
            URLQueryItem(name: "sync", value: "true"),
            URLQueryItem(name: "webv3", value: "true"),
            URLQueryItem(name: "sampling", value: "true"),
            URLQueryItem(name: "connected", value: ""),
            URLQueryItem(name: "shazamapiversion", value: "v3"),
            URLQueryItem(name: "sharehub", value: "true"),
            URLQueryItem(name: "video", value: "v3")
        ]

        guard let url = comps.url else {
            return .failure(NSError(domain: "Shazam", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"]))
        }

        let now = Int64(Date().timeIntervalSince1970)
        let body: [String: Any] = [
            "geolocation": [
                "altitude": 200.0,
                "latitude": 0.0,
                "longitude": 0.0
            ],
            "signature": [
                "samplems": durationMs,
                "timestamp": now,
                "uri": signature
            ],
            "timestamp": now,
            "timezone": "Europe/London"
        ]

        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(NSError(domain: "Shazam", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to serialize request"]))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Dalvik/2.1.0 (Linux; U; Android 6.0.1; SM-G920F Build/MMB29K)", forHTTPHeaderField: "User-Agent")
        request.setValue("en_US", forHTTPHeaderField: "Content-Language")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = httpBody
        request.timeoutInterval = 20

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpRes = response as? HTTPURLResponse, httpRes.statusCode == 404 {
                return .failure(NSError(domain: "Shazam", code: 404, userInfo: [NSLocalizedDescriptionKey: "No match found"]))
            }

            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return .failure(NSError(domain: "Shazam", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad response JSON"]))
            }

            guard let track = json["track"] as? [String: Any] else {
                return .failure(NSError(domain: "Shazam", code: 404, userInfo: [NSLocalizedDescriptionKey: "No match found"]))
            }

            let title = (track["title"] as? String) ?? "Unknown"
            let artist = (track["subtitle"] as? String) ?? "Unknown"
            let trackId = (track["key"] as? String) ?? (json["tagid"] as? String) ?? UUID().uuidString

            var album: String? = nil
            var label: String? = nil
            var releaseDate: String? = nil

            if let sections = track["sections"] as? [[String: Any]] {
                for sec in sections {
                    if (sec["type"] as? String) == "SONG", let meta = sec["metadata"] as? [[String: Any]] {
                        for item in meta {
                            let t = item["title"] as? String
                            let val = item["text"] as? String
                            if t == "Album" { album = val }
                            if t == "Label" { label = val }
                            if t == "Released" { releaseDate = val }
                        }
                    }
                }
            }

            var coverArt: String? = nil
            var coverArtHq: String? = nil
            if let images = track["images"] as? [String: Any] {
                coverArt = images["coverart"] as? String
                coverArtHq = images["coverarthq"] as? String
            }

            let genres = (track["genres"] as? [String: Any])?["primary"] as? String
            let shazamUrl = (track["share"] as? [String: Any])?["href"] as? String
            let isrc = track["isrc"] as? String

            let recResult = RecognitionResult(
                trackId: trackId,
                title: title,
                artist: artist,
                album: album,
                coverArtUrl: coverArt,
                coverArtHqUrl: coverArtHq,
                genre: genres,
                releaseDate: releaseDate,
                label: label,
                shazamUrl: shazamUrl,
                appleMusicUrl: nil,
                spotifyUrl: nil,
                isrc: isrc,
                youtubeVideoId: nil
            )
            return .success(recResult)
        } catch {
            return .failure(error)
        }
    }
}
