import Foundation
import ZenithCore

/// Parses public Spotify playlist URLs/embeds and maps tracks onto YouTube Music.
public actor SpotifyImporter {
    public struct ImportedTrackCandidate: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let artist: String
        public let durationMs: Int64
    }

    private let session: URLSession
    private let innerTube: InnerTubeClient

    public init(session: URLSession = .shared, innerTube: InnerTubeClient = .shared) {
        self.session = session
        self.innerTube = innerTube
    }

    public static func extractPlaylistId(from urlString: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"playlist/([A-Za-z0-9]+)"#),
              let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
              let range = Range(match.range(at: 1), in: urlString) else {
            return nil
        }
        return String(urlString[range])
    }

    public func fetchPlaylistCandidates(playlistURL: String) async throws -> [ImportedTrackCandidate] {
        guard let playlistId = Self.extractPlaylistId(from: playlistURL),
              let embedURL = URL(string: "https://open.spotify.com/embed/playlist/\(playlistId)") else {
            throw URLError(.badURL)
        }
        let (data, _) = try await session.data(from: embedURL)
        guard let html = String(data: data, encoding: .utf8),
              let startRange = html.range(of: #"<script id="__NEXT_DATA__" type="application/json">"#),
              let endRange = html.range(of: "</script>", range: startRange.upperBound..<html.endIndex) else {
            throw URLError(.cannotParseResponse)
        }
        let jsonString = String(html[startRange.upperBound..<endRange.lowerBound])
        guard let jsonData = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let state = pageProps["state"] as? [String: Any],
              let dataObj = state["data"] as? [String: Any],
              let entity = dataObj["entity"] as? [String: Any],
              let trackList = entity["trackList"] as? [[String: Any]] else {
            return []
        }

        return trackList.enumerated().compactMap { idx, item in
            guard let title = item["title"] as? String else { return nil }
            let artist = item["subtitle"] as? String ?? "Unknown Artist"
            let dur = Int64(item["duration"] as? Int ?? 0)
            return ImportedTrackCandidate(id: "\(idx)_\(title)", title: title, artist: artist, durationMs: dur)
        }
    }

    public func matchOnYouTubeMusic(_ candidate: ImportedTrackCandidate) async -> Track? {
        let query = "\(candidate.artist) \(candidate.title)"
        guard let results = try? await innerTube.searchSongs(query: query), !results.isEmpty else {
            return nil
        }
        if candidate.durationMs > 0 {
            return results.min { lhs, rhs in
                abs(lhs.durationMs - candidate.durationMs) < abs(rhs.durationMs - candidate.durationMs)
            }
        }
        return results.first
    }
}
