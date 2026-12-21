import Foundation
import ZenithCore

/// Parses YouTube Music InnerTube JSON payloads into `ZenithCore` models.
public enum InnerTubeParser {

    // MARK: - Home & Explore Shelves

    public static func parseHomeSections(from json: [String: Any]) -> [HomeSection] {
        guard let sections = digArray(json, path: [
            "contents", "singleColumnBrowseResultsRenderer", "tabs", "0",
            "tabRenderer", "content", "sectionListRenderer", "contents"
        ]) else {
            return []
        }

        var result: [HomeSection] = []
        for (idx, sectionObj) in sections.enumerated() {
            if let carousel = sectionObj["musicCarouselShelfRenderer"] as? [String: Any] {
                let title = runsText(digDict(carousel, path: ["header", "musicCarouselShelfBasicHeaderRenderer", "title"]))
                    ?? "Recommended"
                let eyebrow = runsText(digDict(carousel, path: ["header", "musicCarouselShelfBasicHeaderRenderer", "strapline"]))
                let contents = carousel["contents"] as? [[String: Any]] ?? []
                let items = contents.compactMap { parseBrowseItem($0) }
                guard !items.isEmpty else { continue }
                let style: HomeSection.Style
                if title.localizedCaseInsensitiveContains("top pick") {
                    style = .topPicksTall
                } else if title.localizedCaseInsensitiveContains("made for you") || title.localizedCaseInsensitiveContains("mix") {
                    style = .madeForYou
                } else if title.localizedCaseInsensitiveContains("quick pick") {
                    style = .quickPicks
                } else {
                    style = .squareCarousel
                }
                result.append(HomeSection(id: "sec_\(idx)_\(title)", title: title, subtitle: eyebrow, style: style, items: items))
            } else if let shelf = sectionObj["musicShelfRenderer"] as? [String: Any] {
                let title = runsText(shelf["title"] as? [String: Any]) ?? "Tracks"
                let contents = shelf["contents"] as? [[String: Any]] ?? []
                let items = contents.compactMap { parseBrowseItem($0) }
                if !items.isEmpty {
                    result.append(HomeSection(id: "shelf_\(idx)_\(title)", title: title, style: .quickPicks, items: items))
                }
            }
        }
        return result
    }

    public static func parseMoodCategories(from json: [String: Any]) -> [MoodCategory] {
        guard let sections = digArray(json, path: [
            "contents", "singleColumnBrowseResultsRenderer", "tabs", "0",
            "tabRenderer", "content", "sectionListRenderer", "contents"
        ]) else {
            return []
        }

        var categories: [MoodCategory] = []
        for section in sections {
            guard let gridItems = digArray(section, path: ["gridRenderer", "items"]) else { continue }
            for item in gridItems {
                guard let btn = item["musicNavigationButtonRenderer"] as? [String: Any],
                      let title = runsText(btn["buttonText"] as? [String: Any]),
                      let endpoint = digDict(btn, path: ["clickCommand", "browseEndpoint"]),
                      let params = endpoint["params"] as? String else {
                    continue
                }
                let colorInt = (digDict(btn, path: ["solid"])?["leftStripeColor"] as? Int) ?? 0xFF2B8CFF
                let hex = String(format: "#%06X", colorInt & 0xFFFFFF)
                categories.append(MoodCategory(id: "\(title)_\(params.prefix(8))", title: title, params: params, tintHex: hex))
            }
        }
        return categories
    }

    // MARK: - Search Tracks

    public static func parseSearchTracks(from json: [String: Any]) -> [Track] {
        let tabs = digArray(json, path: ["contents", "tabbedSearchResultsRenderer", "tabs"]) ?? []
        var tracks: [Track] = []
        for tab in tabs {
            guard let sections = digArray(tab, path: ["tabRenderer", "content", "sectionListRenderer", "contents"]) else {
                continue
            }
            for section in sections {
                let items = digArray(section, path: ["musicShelfRenderer", "contents"])
                    ?? digArray(section, path: ["musicCardShelfRenderer", "contents"])
                    ?? []
                for item in items {
                    if let t = parseListItemTrack(item) {
                        tracks.append(t)
                    }
                }
            }
        }
        return tracks
    }

    // MARK: - Album Detail

    public static func parseAlbum(id: String, from json: [String: Any]) -> Album? {
        let header = digDict(json, path: ["contents", "twoColumnBrowseResultsRenderer", "tabs", "0", "tabRenderer", "content", "sectionListRenderer", "contents", "0", "musicResponsiveHeaderRenderer"])
            ?? digDict(json, path: ["header", "musicDetailHeaderRenderer"])
            ?? [:]
        let title = runsText(header["title"] as? [String: Any]) ?? "Album"
        let strapline = runsText(header["straplineTextOne"] as? [String: Any])
            ?? runsText(header["subtitle"] as? [String: Any])
            ?? "Artist"
        let subtitle = runsText(header["subtitle"] as? [String: Any]) ?? ""
        let year = extractYear(from: subtitle)
        let artworkURL = largestThumbnailURL(in: header["thumbnail"] as? [String: Any])
        let description = runsText(digDict(header, path: ["description", "musicDescriptionShelfRenderer", "description"]))
            ?? runsText(header["description"] as? [String: Any])

        let trackContainers = digArray(json, path: [
            "contents", "twoColumnBrowseResultsRenderer", "secondaryContents",
            "sectionListRenderer", "contents", "0", "musicShelfRenderer", "contents"
        ]) ?? digArray(json, path: [
            "contents", "singleColumnBrowseResultsRenderer", "tabs", "0",
            "tabRenderer", "content", "sectionListRenderer", "contents", "0",
            "musicShelfRenderer", "contents"
        ]) ?? []

        let tracks = trackContainers.enumerated().compactMap { index, row -> Track? in
            guard let t = parseListItemTrack(row, fallbackArtist: strapline, fallbackArtwork: artworkURL) else {
                return nil
            }
            return Track(
                id: t.id,
                title: t.title,
                artistName: t.artistName,
                artistId: t.artistId,
                albumTitle: title,
                albumId: id,
                durationMs: t.durationMs,
                artworkURL: t.artworkURL ?? artworkURL,
                isExplicit: t.isExplicit,
                isVideo: t.isVideo,
                year: year,
                trackNumber: index + 1
            )
        }

        return Album(
            id: id,
            title: title,
            artistName: strapline,
            artworkURL: artworkURL,
            year: year,
            description: description,
            tracks: tracks
        )
    }

    // MARK: - Artist Detail

    public static func parseArtist(id: String, from json: [String: Any]) -> Artist? {
        let header = digDict(json, path: ["header", "musicImmersiveHeaderRenderer"])
            ?? digDict(json, path: ["header", "musicVisualHeaderRenderer"])
            ?? [:]
        let name = runsText(header["title"] as? [String: Any]) ?? "Artist"
        let desc = runsText(header["description"] as? [String: Any])
        let subs = runsText(digDict(header, path: ["subscriptionButton", "subscribeButtonRenderer", "subscriberCountText"]))
        let banner = largestThumbnailURL(in: header["thumbnail"] as? [String: Any])
        let sections = digArray(json, path: [
            "contents", "singleColumnBrowseResultsRenderer", "tabs", "0",
            "tabRenderer", "content", "sectionListRenderer", "contents"
        ]) ?? []

        var topSongs: [Track] = []
        var albums: [Album] = []
        for section in sections {
            if let shelf = section["musicShelfRenderer"] as? [String: Any] {
                let items = shelf["contents"] as? [[String: Any]] ?? []
                topSongs.append(contentsOf: items.compactMap { parseListItemTrack($0, fallbackArtist: name) })
            } else if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any] {
                let items = carousel["contents"] as? [[String: Any]] ?? []
                for item in items {
                    if let parsed = parseBrowseItem(item), parsed.kind == .album, let bid = parsed.browseId {
                        albums.append(Album(
                            id: bid,
                            title: parsed.title,
                            artistName: name,
                            artistId: id,
                            artworkURL: parsed.artworkURL,
                            year: extractYear(from: parsed.subtitle)
                        ))
                    }
                }
            }
        }
        return Artist(
            id: id,
            name: name,
            artworkURL: banner,
            bannerURL: banner,
            subscribersText: subs,
            description: desc,
            topSongs: topSongs,
            recentAlbum: albums.first,
            albums: albums
        )
    }

    // MARK: - Player Adaptive Audio Formats

    public struct AdaptiveAudioCandidate: Sendable {
        public let itag: Int
        public let mimeType: String
        public let bitrateBps: Int
        public let sampleRateHz: Int?
        public let channels: Int?
        public let directURL: String?
        public let signatureCipher: String?

        public var codecName: String {
            if mimeType.contains("opus") { return "opus" }
            if mimeType.contains("mp4a") { return "aac" }
            if mimeType.contains("ec-3") || mimeType.contains("eac3") { return "ec-3" }
            return "aac"
        }

        public var kbps: Int {
            max(1, bitrateBps / 1000)
        }
    }

    public static func parseAudioCandidates(from playerJSON: [String: Any]) -> [AdaptiveAudioCandidate] {
        guard let formats = digArray(playerJSON, path: ["streamingData", "adaptiveFormats"]) else {
            return []
        }
        return formats.compactMap { obj in
            guard let mime = obj["mimeType"] as? String, mime.hasPrefix("audio/") else {
                return nil
            }
            let itag = obj["itag"] as? Int ?? 0
            let bitrate = obj["averageBitrate"] as? Int ?? obj["bitrate"] as? Int ?? 128_000
            let sampleRate = (obj["audioSampleRate"] as? String).flatMap(Int.init)
            let channels = obj["audioChannels"] as? Int
            let url = obj["url"] as? String
            let cipher = (obj["signatureCipher"] as? String) ?? (obj["cipher"] as? String)
            guard url != nil || cipher != nil else { return nil }
            return AdaptiveAudioCandidate(
                itag: itag,
                mimeType: mime,
                bitrateBps: bitrate,
                sampleRateHz: sampleRate,
                channels: channels,
                directURL: url,
                signatureCipher: cipher
            )
        }
        .sorted { $0.bitrateBps > $1.bitrateBps }
    }

    // MARK: - Helpers

    private static func parseBrowseItem(_ wrapper: [String: Any]) -> BrowseItem? {
        if let twoRow = wrapper["musicTwoRowItemRenderer"] as? [String: Any] {
            let title = runsText(twoRow["title"] as? [String: Any]) ?? ""
            let subtitle = runsText(twoRow["subtitle"] as? [String: Any]) ?? ""
            let art = largestThumbnailURL(in: twoRow["thumbnailRenderer"] as? [String: Any])
            let nav = twoRow["navigationEndpoint"] as? [String: Any]
            let browseId = digDict(nav, path: ["browseEndpoint"])?["browseId"] as? String
            let videoId = digDict(nav, path: ["watchEndpoint"])?["videoId"] as? String
            let kind: BrowseItem.Kind
            if videoId != nil {
                kind = .song
            } else if let bid = browseId {
                if bid.hasPrefix("MPRE") { kind = .album }
                else if bid.hasPrefix("UC") { kind = .artist }
                else if bid.hasPrefix("VL") { kind = .playlist }
                else { kind = .mix }
            } else {
                kind = .playlist
            }
            guard !title.isEmpty else { return nil }
            return BrowseItem(
                id: videoId ?? browseId ?? UUID().uuidString,
                kind: kind,
                title: title,
                subtitle: subtitle,
                artworkURL: art,
                browseId: browseId,
                videoId: videoId
            )
        }
        if let track = parseListItemTrack(wrapper) {
            return BrowseItem(
                id: track.id,
                kind: .song,
                title: track.title,
                subtitle: track.artistName,
                artworkURL: track.artworkURL,
                videoId: track.id
            )
        }
        return nil
    }

    private static func parseListItemTrack(
        _ wrapper: [String: Any],
        fallbackArtist: String? = nil,
        fallbackArtwork: URL? = nil
    ) -> Track? {
        guard let renderer = wrapper["musicResponsiveListItemRenderer"] as? [String: Any],
              let flex = renderer["flexColumns"] as? [[String: Any]] else {
            return nil
        }
        let videoId = digDict(renderer, path: ["playlistItemData"])?["videoId"] as? String
            ?? digDict(renderer, path: ["overlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer", "playNavigationEndpoint", "watchEndpoint"])?["videoId"] as? String
            ?? digDict(flex.first, path: ["musicResponsiveListItemFlexColumnRenderer", "text", "runs", "0", "navigationEndpoint", "watchEndpoint"])?["videoId"] as? String
        guard let id = videoId, !id.isEmpty else { return nil }

        let title = runsText(digDict(flex.first, path: ["musicResponsiveListItemFlexColumnRenderer", "text"])) ?? "Track"
        let subText = flex.count > 1
            ? runsText(digDict(flex[1], path: ["musicResponsiveListItemFlexColumnRenderer", "text"]))
            : nil
        let artistName = subText?.components(separatedBy: " • ").first ?? fallbackArtist ?? "Unknown Artist"
        let durationMs = extractDurationMs(from: subText) ?? extractDurationMs(from: fixedColumnText(renderer))
        let art = largestThumbnailURL(in: renderer["thumbnail"] as? [String: Any]) ?? fallbackArtwork

        return Track(
            id: id,
            title: title,
            artistName: artistName,
            durationMs: durationMs ?? 0,
            artworkURL: art
        )
    }

    private static func fixedColumnText(_ renderer: [String: Any]) -> String? {
        guard let cols = renderer["fixedColumns"] as? [[String: Any]], let first = cols.first else { return nil }
        return runsText(digDict(first, path: ["musicResponsiveListItemFixedColumnRenderer", "text"]))
    }

    private static func extractDurationMs(from text: String?) -> Int64? {
        guard let text else { return nil }
        let pattern = #"(\d{1,2}):(\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let mr = Range(match.range(at: 1), in: text),
              let sr = Range(match.range(at: 2), in: text),
              let mins = Int64(text[mr]), let secs = Int64(text[sr]) else {
            return nil
        }
        return (mins * 60 + secs) * 1000
    }

    private static func extractYear(from text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"\b(19|20)\d{2}\b"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range, in: text) else {
            return nil
        }
        return Int(text[r])
    }

    private static func largestThumbnailURL(in dict: [String: Any]?) -> URL? {
        guard let dict else { return nil }
        let thumbs = digArray(dict, path: ["musicThumbnailRenderer", "thumbnail", "thumbnails"])
            ?? digArray(dict, path: ["croppedSquareThumbnailRenderer", "thumbnail", "thumbnails"])
            ?? digArray(dict, path: ["thumbnail", "thumbnails"])
            ?? (dict["thumbnails"] as? [[String: Any]])
            ?? []
        guard let last = thumbs.last, var urlStr = last["url"] as? String else { return nil }
        if urlStr.hasPrefix("//") { urlStr = "https:" + urlStr }
        // Upscale Google CDN thumbnails cleanly
        if urlStr.contains("lh3.googleusercontent.com") || urlStr.contains("ggpht.com") {
            urlStr = urlStr.replacingOccurrences(of: #"=w\d+-h\d+"#, with: "=w1200-h1200", options: .regularExpression)
        }
        return URL(string: urlStr)
    }

    private static func runsText(_ dict: [String: Any]?) -> String? {
        guard let runs = dict?["runs"] as? [[String: Any]] else {
            return dict?["simpleText"] as? String
        }
        let joined = runs.compactMap { $0["text"] as? String }.joined()
        return joined.isEmpty ? nil : joined
    }

    private static func digDict(_ root: Any?, path: [String]) -> [String: Any]? {
        var current: Any? = root
        for key in path {
            if let arr = current as? [[String: Any]], let idx = Int(key), arr.indices.contains(idx) {
                current = arr[idx]
            } else if let dict = current as? [String: Any] {
                current = dict[key]
            } else {
                return nil
            }
        }
        return current as? [String: Any]
    }

    private static func digArray(_ root: Any?, path: [String]) -> [[String: Any]]? {
        var current: Any? = root
        for key in path {
            if let arr = current as? [[String: Any]], let idx = Int(key), arr.indices.contains(idx) {
                current = arr[idx]
            } else if let dict = current as? [String: Any] {
                current = dict[key]
            } else {
                return nil
            }
        }
        return current as? [[String: Any]]
    }
}
