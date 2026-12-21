import Foundation
import Observation

public enum DownloadStatus: Sendable, Equatable {
    case idle
    case queued
    case downloading(progress: Double)
    case completed(localURL: URL)
    case failed(message: String)
}

/// Manages offline audio + artwork downloads stored under Application Support/ZenithOffline.
@MainActor
@Observable
public final class OfflineDownloadManager {
    public static let shared = OfflineDownloadManager()

    public private(set) var statuses: [String: DownloadStatus] = [:]
    private let fm = FileManager.default
    private let baseDirectory: URL

    public init() {
        let fileManager = FileManager.default
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.baseDirectory = appSupport.appendingPathComponent("ZenithOffline", isDirectory: true)
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    public func localAudioURL(for trackId: String) -> URL? {
        let exts = ["m4a", "flac", "mp4", "webm", "opus", "mp3", "wav"]
        for ext in exts {
            let candidate = baseDirectory.appendingPathComponent("\(trackId).\(ext)")
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public func localArtworkURL(for trackId: String) -> URL? {
        let candidate = baseDirectory.appendingPathComponent("\(trackId).jpg")
        return fm.fileExists(atPath: candidate.path) ? candidate : nil
    }

    public func download(track: Track, stream: AudioStreamInfo) async throws -> (audioURL: URL, artworkURL: URL?, sizeBytes: Int64) {
        statuses[track.id] = .downloading(progress: 0.05)
        let ext = Self.fileExtension(for: stream)
        let destURL = baseDirectory.appendingPathComponent("\(track.id).\(ext)")

        var request = URLRequest(url: stream.url)
        for (k, v) in stream.headers {
            request.setValue(v, forHTTPHeaderField: k)
        }

        do {
            let (tempURL, response) = try await URLSession.shared.download(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                statuses[track.id] = .failed(message: "Server rejected download")
                throw URLError(.badServerResponse)
            }
            if fm.fileExists(atPath: destURL.path) {
                try fm.removeItem(at: destURL)
            }
            try fm.moveItem(at: tempURL, to: destURL)
            statuses[track.id] = .downloading(progress: 0.85)

            var artDest: URL?
            if let artURL = track.artworkURL,
               let (artData, artResp) = try? await URLSession.shared.data(from: artURL),
               (artResp as? HTTPURLResponse)?.statusCode == 200 {
                let candidate = baseDirectory.appendingPathComponent("\(track.id).jpg")
                try? artData.write(to: candidate, options: .atomic)
                artDest = candidate
            }

            let attrs = try fm.attributesOfItem(atPath: destURL.path)
            let bytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            statuses[track.id] = .completed(localURL: destURL)
            return (destURL, artDest, bytes)
        } catch {
            statuses[track.id] = .failed(message: error.localizedDescription)
            throw error
        }
    }

    public func deleteDownload(for trackId: String) {
        if let url = localAudioURL(for: trackId) {
            try? fm.removeItem(at: url)
        }
        if let art = localArtworkURL(for: trackId) {
            try? fm.removeItem(at: art)
        }
        statuses.removeValue(forKey: trackId)
    }

    private static func fileExtension(for stream: AudioStreamInfo) -> String {
        if stream.format.isDolbyAtmos { return "m4a" }
        switch stream.format.codec {
        case "flac": return "flac"
        case "alac", "aac", "mp4a": return "m4a"
        case "opus": return "webm"
        case "mp3": return "mp3"
        case "wav": return "wav"
        default:
            return stream.mimeType.contains("webm") ? "webm" : "m4a"
        }
    }
}
