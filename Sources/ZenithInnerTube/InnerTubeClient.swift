import Foundation
import ZenithCore

/// Direct Swift `URLSession` client for YouTube Music InnerTube API (`/youtubei/v1/`).
public actor InnerTubeClient {
    public static let shared = InnerTubeClient()

    private let session: URLSession
    private let auth: GoogleAuthManager
    private let cipher: CipherResolver
    private let baseURL = "https://music.youtube.com/youtubei/v1"

    public init(
        session: URLSession = .shared,
        auth: GoogleAuthManager = .shared,
        cipher: CipherResolver = .shared
    ) {
        self.session = session
        self.auth = auth
        self.cipher = cipher
    }

    public func fetchHome() async throws -> [HomeSection] {
        let json = try await post(endpoint: "browse", body: ["browseId": "FEmusic_home"], client: .webRemix)
        return InnerTubeParser.parseHomeSections(from: json)
    }

    public func fetchExplore() async throws -> [HomeSection] {
        let json = try await post(endpoint: "browse", body: ["browseId": "FEmusic_explore"], client: .webRemix)
        return InnerTubeParser.parseHomeSections(from: json)
    }

    public func fetchMoodsAndGenres() async throws -> [MoodCategory] {
        let json = try await post(endpoint: "browse", body: ["browseId": "FEmusic_moods_and_genres"], client: .webRemix)
        return InnerTubeParser.parseMoodCategories(from: json)
    }

    public func fetchMoodBrowse(params: String) async throws -> [HomeSection] {
        let json = try await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_moods_and_genres_category", "params": params],
            client: .webRemix
        )
        return InnerTubeParser.parseHomeSections(from: json)
    }

    public func searchSongs(query: String) async throws -> [Track] {
        let json = try await post(
            endpoint: "search",
            body: ["query": query, "params": "EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D"],
            client: .webRemix
        )
        return InnerTubeParser.parseSearchTracks(from: json)
    }

    public func fetchAlbum(browseId: String) async throws -> Album? {
        let json = try await post(endpoint: "browse", body: ["browseId": browseId], client: .webRemix)
        return InnerTubeParser.parseAlbum(id: browseId, from: json)
    }

    public func fetchArtist(browseId: String) async throws -> Artist? {
        let json = try await post(endpoint: "browse", body: ["browseId": browseId], client: .webRemix)
        return InnerTubeParser.parseArtist(id: browseId, from: json)
    }

    public func setLikeStatus(videoId: String, liked: Bool) async throws {
        let endpoint = liked ? "like/like" : "like/removelike"
        _ = try await post(endpoint: endpoint, body: ["target": ["videoId": videoId]], client: .webRemix)
    }

    /// Resolves a playable YouTube Music audio stream trying `IOS` -> `ANDROID_VR` -> `WEB_REMIX`.
    public func resolveYouTubeAudioStream(
        videoId: String,
        preferOpus256: Bool = false,
        cipherFallbackEndpoint: String? = nil
    ) async -> AudioStreamInfo? {
        let clients: [PlayerClient] = [.ios, .androidVR, .webRemix]
        for client in clients {
            guard let json = try? await post(
                endpoint: "player",
                body: ["videoId": videoId, "contentCheckOk": true, "racyCheckOk": true],
                client: client
            ) else {
                continue
            }
            let candidates = InnerTubeParser.parseAudioCandidates(from: json)
            let ordered: [InnerTubeParser.AdaptiveAudioCandidate]
            if preferOpus256 {
                ordered = candidates.sorted { lhs, rhs in
                    let lScore = (lhs.itag == 774 ? 1000 : lhs.kbps)
                    let rScore = (rhs.itag == 774 ? 1000 : rhs.kbps)
                    return lScore > rScore
                }
            } else {
                // On iOS prefer native AAC (m4a/140/141) when direct URL exists for zero-overhead CoreAudio decoding
                ordered = candidates.sorted { lhs, rhs in
                    let lPref = lhs.codecName == "aac" ? 1 : 0
                    let rPref = rhs.codecName == "aac" ? 1 : 0
                    if lPref != rPref { return lPref > rPref }
                    return lhs.bitrateBps > rhs.bitrateBps
                }
            }
            for candidate in ordered {
                if let url = await cipher.resolveStreamURL(
                    directURLString: candidate.directURL,
                    signatureCipher: candidate.signatureCipher,
                    fallbackEndpoint: cipherFallbackEndpoint
                ) {
                    let format = StreamFormat(
                        codec: candidate.codecName,
                        kbps: candidate.kbps,
                        sampleRateHz: candidate.sampleRateHz,
                        channels: candidate.channels ?? 2
                    )
                    let streamClient = PlayerClient.forStreamURL(url)
                    return AudioStreamInfo(
                        url: url,
                        mimeType: candidate.mimeType,
                        format: format,
                        headers: streamClient.mediaHeaders(),
                        sourceName: "YouTube Music (\(streamClient.clientName))",
                        expiresAt: Date().addingTimeInterval(5 * 3600)
                    )
                }
            }
        }
        return nil
    }

    private func post(endpoint: String, body: [String: Any], client: PlayerClient) async throws -> [String: Any] {
        guard let url = URL(string: "\(baseURL)/\(endpoint)?prettyPrint=false") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        if let origin = client.origin {
            request.setValue(origin, forHTTPHeaderField: "Origin")
            request.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        }
        for (k, v) in await auth.authHeaders(origin: client.origin ?? PlayerClient.musicOrigin) {
            request.setValue(v, forHTTPHeaderField: k)
        }

        let visitorData = await auth.visitorData()
        var payload = body
        payload["context"] = client.innerTubeContextJSON(visitorData: visitorData)
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        return json
    }
}
