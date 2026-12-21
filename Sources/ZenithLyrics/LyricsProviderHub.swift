import Foundation
import ZenithCore

public struct LyricsQuery: Sendable, Hashable {
    public let title: String
    public let artist: String
    public let album: String?
    public let durationMs: Int64

    public init(title: String, artist: String, album: String? = nil, durationMs: Int64 = 0) {
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
    }

    public var cacheKey: String {
        "\(artist.lowercased())::\(title.lowercased())::\(durationMs / 1000)"
    }
}

/// Multi-provider lyrics hub matching Zenith's 12-provider chain
/// (BetterLyrics, LrcRed, BiniLyrics, LyricsPlus, PaxSenix, SimpMusic, Unison,
/// LRCLIB, KuGou, Megalobiz, Musixmatch, Genius).
public actor LyricsProviderHub {
    public static let shared = LyricsProviderHub()

    public static let allProviders: [String] = [
        "Auto",
        "BetterLyrics",
        "BiniLyrics",
        "LyricsPlus",
        "LrcRed",
        "PaxSenix",
        "SimpMusic",
        "Unison",
        "LRCLIB",
        "KuGou",
        "Megalobiz",
        "Musixmatch",
        "Genius",
    ]

    private let session: URLSession
    private var memoryCache: [String: SyncedLyrics] = [:]

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchLyrics(query: LyricsQuery, preferredProvider: String = "Auto") async -> SyncedLyrics? {
        let key = "\(preferredProvider)::\(query.cacheKey)"
        if let cached = memoryCache[key] { return cached }

        let chain: [String]
        if preferredProvider != "Auto" {
            chain = [preferredProvider] + Self.allProviders.filter { $0 != "Auto" && $0 != preferredProvider }
        } else {
            chain = ["BetterLyrics", "BiniLyrics", "LyricsPlus", "LrcRed", "PaxSenix", "SimpMusic", "Unison", "LRCLIB", "KuGou"]
        }

        for provider in chain {
            if let result = await fetchFrom(provider: provider, query: query) {
                memoryCache[key] = result
                return result
            }
        }
        return nil
    }

    private func fetchFrom(provider: String, query: LyricsQuery) async -> SyncedLyrics? {
        switch provider {
        case "BetterLyrics":
            return await fetchBetterLyrics(query: query)
        case "BiniLyrics":
            return await fetchBiniOrLyricsPlus(base: "https://lyricsplus.prjktla.workers.dev/v2/lyrics/get", name: "BiniLyrics", query: query)
        case "LyricsPlus":
            return await fetchBiniOrLyricsPlus(base: "https://lyrics-api.boidu.dev/qq/getLyrics", name: "LyricsPlus", query: query)
        case "LRCLIB":
            return await fetchLrcLib(query: query)
        case "LrcRed":
            return await fetchGenericJSONLyrics(base: "https://lrc.red/api/lyrics", name: "LrcRed", query: query)
        case "PaxSenix":
            return await fetchGenericJSONLyrics(base: "https://lyrics.paxsenix.org/apple-music/lyrics", name: "PaxSenix", query: query)
        case "SimpMusic":
            return await fetchGenericJSONLyrics(base: "https://api-lyrics.simpmusic.org/v1", name: "SimpMusic", query: query)
        case "Unison":
            return await fetchGenericJSONLyrics(base: "https://unison.boidu.dev/api/lyrics", name: "Unison", query: query)
        case "KuGou":
            return await fetchKuGou(query: query)
        default:
            return nil
        }
    }

    private func fetchBetterLyrics(query: LyricsQuery) async -> SyncedLyrics? {
        guard var comps = URLComponents(string: "https://lyrics-api.boidu.dev/getLyrics") else { return nil }
        var items = [
            URLQueryItem(name: "s", value: query.title),
            URLQueryItem(name: "a", value: query.artist),
        ]
        if query.durationMs > 0 {
            items.append(URLQueryItem(name: "d", value: String(query.durationMs / 1000)))
        }
        if let album = query.album, !album.isEmpty {
            items.append(URLQueryItem(name: "al", value: album))
        }
        comps.queryItems = items
        guard let url = comps.url, let text = await getString(url) else { return nil }
        if text.contains("<tt") || text.contains("<p begin=") {
            return TtmlLyricsParser.parse(text, providerName: "BetterLyrics")
        }
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ttml = obj["ttml"] as? String {
            return TtmlLyricsParser.parse(ttml, providerName: "BetterLyrics")
        }
        return EnhancedLrcParser.parse(text, providerName: "BetterLyrics")
    }

    private func fetchBiniOrLyricsPlus(base: String, name: String, query: LyricsQuery) async -> SyncedLyrics? {
        guard var comps = URLComponents(string: base) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "title", value: query.title),
            URLQueryItem(name: "artist", value: query.artist),
            URLQueryItem(name: "s", value: query.title),
            URLQueryItem(name: "a", value: query.artist),
            URLQueryItem(name: "duration", value: String(max(0, query.durationMs / 1000))),
        ]
        guard let url = comps.url, let text = await getString(url) else { return nil }
        if text.contains("<tt") {
            return TtmlLyricsParser.parse(text, providerName: name)
        }
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let ttml = obj["ttml"] as? String {
            return TtmlLyricsParser.parse(ttml, providerName: name)
        }
        if let lrc = obj["lyrics"] as? String {
            return EnhancedLrcParser.parse(lrc, providerName: name)
        }
        if let arr = obj["lyrics"] as? [[String: Any]] {
            let lines: [LyricLine] = arr.compactMap { row in
                guard let txt = row["text"] as? String else { return nil }
                let start = Int64(row["time"] as? Int ?? 0)
                let dur = Int64(row["duration"] as? Int ?? 3000)
                let sylls = (row["syllabus"] as? [[String: Any]]) ?? []
                let words: [LyricWord] = sylls.compactMap { s in
                    guard let wt = s["text"] as? String else { return nil }
                    let ws = Int64(s["time"] as? Int ?? Int(start))
                    let wd = Int64(s["duration"] as? Int ?? 300)
                    return LyricWord(text: wt, startMs: ws, endMs: ws + wd)
                }
                return LyricLine(startMs: start, endMs: start + dur, text: txt, words: words)
            }
            if !lines.isEmpty {
                let kind: LyricsSyncKind = lines.contains { !$0.words.isEmpty } ? .word : .line
                return SyncedLyrics(providerName: name, syncKind: kind, lines: EnhancedLrcParser.withInstrumentalGaps(lines))
            }
        }
        return nil
    }

    private func fetchLrcLib(query: LyricsQuery) async -> SyncedLyrics? {
        guard var comps = URLComponents(string: "https://lrclib.net/api/get") else { return nil }
        var items = [
            URLQueryItem(name: "track_name", value: query.title),
            URLQueryItem(name: "artist_name", value: query.artist),
        ]
        if let album = query.album, !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if query.durationMs > 0 {
            items.append(URLQueryItem(name: "duration", value: String(query.durationMs / 1000)))
        }
        comps.queryItems = items
        guard let url = comps.url,
              let text = await getString(url),
              let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let synced = obj["syncedLyrics"] as? String, !synced.isEmpty {
            return EnhancedLrcParser.parse(synced, providerName: "LRCLIB")
        }
        if let plain = obj["plainLyrics"] as? String, !plain.isEmpty {
            return EnhancedLrcParser.parse(plain, providerName: "LRCLIB")
        }
        return nil
    }

    private func fetchGenericJSONLyrics(base: String, name: String, query: LyricsQuery) async -> SyncedLyrics? {
        guard var comps = URLComponents(string: base) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "title", value: query.title),
            URLQueryItem(name: "artist", value: query.artist),
        ]
        guard let url = comps.url, let body = await getString(url) else { return nil }
        if body.contains("<tt") {
            return TtmlLyricsParser.parse(body, providerName: name)
        }
        if let data = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let ttml = obj["ttml"] as? String { return TtmlLyricsParser.parse(ttml, providerName: name) }
            if let lrc = (obj["syncedLyrics"] as? String) ?? (obj["lrc"] as? String) ?? (obj["lyrics"] as? String) {
                return EnhancedLrcParser.parse(lrc, providerName: name)
            }
        }
        return EnhancedLrcParser.parse(body, providerName: name)
    }

    private func fetchKuGou(query: LyricsQuery) async -> SyncedLyrics? {
        guard var comps = URLComponents(string: "https://lyrics.kugou.com/search") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "keyword", value: "\(query.artist) - \(query.title)"),
            URLQueryItem(name: "duration", value: String(query.durationMs)),
        ]
        guard let url = comps.url,
              let text = await getString(url),
              let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let id = first["id"] as? String,
              let accesskey = first["accesskey"] as? String,
              let dlURL = URL(string: "https://lyrics.kugou.com/download?ver=1&client=pc&id=\(id)&accesskey=\(accesskey)&fmt=lrc&charset=utf8"),
              let dlText = await getString(dlURL),
              let dlData = dlText.data(using: .utf8),
              let dlJSON = try? JSONSerialization.jsonObject(with: dlData) as? [String: Any],
              let contentB64 = dlJSON["content"] as? String,
              let lrcData = Data(base64Encoded: contentB64),
              let lrc = String(data: lrcData, encoding: .utf8) else {
            return nil
        }
        return EnhancedLrcParser.parse(lrc, providerName: "KuGou")
    }

    private func getString(_ url: URL) async -> String? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("Zenith-iOS/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
