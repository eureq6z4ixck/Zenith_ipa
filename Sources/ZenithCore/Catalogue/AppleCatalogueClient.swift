import Foundation

/// iTunes / Apple Music catalogue lookup ported from upstream Zenith `AppleCatalogue.kt`.
/// Verifies artist identity by overlapping song/release titles before borrowing art or metadata.
public actor AppleCatalogueClient {
    public struct AlbumMetadataEnrichment: Sendable, Codable {
        public let releaseDateText: String?
        public let genre: String?
        public let copyrightLine: String?
        public let highResArtworkURL: URL?
        public let trackCount: Int?
    }

    private let session: URLSession
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15"

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func matchKey(_ name: String) -> String {
        let replaced = name.lowercased().replacingOccurrences(of: "$", with: "s")
        let decomposed = replaced.decomposedStringWithCanonicalMapping
        return String(decomposed.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    public static func titleKey(_ title: String) -> String? {
        let trimmed = title
            .components(separatedBy: " (").first ?? title
        let noBracket = trimmed.components(separatedBy: " [").first ?? trimmed
        let cleaned = noBracket
            .replacingOccurrences(of: " - Single", with: "")
            .replacingOccurrences(of: " - EP", with: "")
        let key = matchKey(cleaned)
        return key.count >= 4 ? key : nil
    }

    public func enrichAlbum(title: String, artist: String) async -> AlbumMetadataEnrichment? {
        guard var components = URLComponents(string: "https://itunes.apple.com/search") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        guard let url = components.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else {
            return nil
        }

        let targetTitle = Self.titleKey(title)
        let targetArtist = Self.matchKey(artist)
        let best = results.first { row in
            let rowArtist = Self.matchKey(row["artistName"] as? String ?? "")
            let rowTitle = Self.titleKey(row["collectionName"] as? String ?? "")
            return rowArtist == targetArtist && rowTitle == targetTitle
        } ?? results.first

        guard let item = best else { return nil }
        let rawDate = item["releaseDate"] as? String
        let formattedDate = rawDate.flatMap(Self.formatReleaseDate)
        let artwork100 = item["artworkUrl100"] as? String
        let highRes = artwork100?.replacingOccurrences(of: "100x100bb", with: "1200x1200bb")
        return AlbumMetadataEnrichment(
            releaseDateText: formattedDate,
            genre: item["primaryGenreName"] as? String,
            copyrightLine: item["copyright"] as? String,
            highResArtworkURL: highRes.flatMap(URL.init(string:)),
            trackCount: item["trackCount"] as? Int
        )
    }

    public func sharesTitles(artistId: Int64, expectedTitles: [String]) async -> Bool {
        let keys = Set(expectedTitles.compactMap(Self.titleKey))
        guard !keys.isEmpty,
              let url = URL(string: "https://itunes.apple.com/lookup?id=\(artistId)&entity=song&limit=200") else {
            return false
        }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["results"] as? [[String: Any]] else {
            return false
        }
        return rows.contains { row in
            if let trackName = row["trackName"] as? String,
               let k = Self.titleKey(trackName), keys.contains(k) {
                return true
            }
            if let albumName = row["collectionName"] as? String,
               let k = Self.titleKey(albumName), keys.contains(k) {
                return true
            }
            return false
        }
    }

    private static func formatReleaseDate(_ iso: String) -> String? {
        let parser = ISO8601DateFormatter()
        guard let date = parser.date(from: iso) else { return nil }
        let out = DateFormatter()
        out.dateStyle = .long
        out.timeStyle = .none
        return out.string(from: date)
    }
}
