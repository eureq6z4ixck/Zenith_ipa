import Foundation

// MARK: - Audio Quality & Stream Metadata

public enum AudioQualityTier: String, Codable, Sendable, CaseIterable, Comparable {
    case standard = "Standard"
    case highOpus256 = "Opus 256"
    case lossless = "Lossless"
    case hiResLossless = "Hi-Res Lossless"
    case dolbyAtmos = "Dolby Atmos"

    private var rank: Int {
        switch self {
        case .standard: return 0
        case .highOpus256: return 1
        case .lossless: return 2
        case .hiResLossless: return 3
        case .dolbyAtmos: return 4
        }
    }

    public static func < (lhs: AudioQualityTier, rhs: AudioQualityTier) -> Bool {
        lhs.rank < rhs.rank
    }

    public var isLosslessOrBetter: Bool {
        self == .lossless || self == .hiResLossless
    }

    public var isProtectedFromCacheEviction: Bool {
        self == .lossless || self == .hiResLossless || self == .dolbyAtmos
    }
}

public struct StreamFormat: Codable, Hashable, Sendable {
    public let codec: String?
    public let kbps: Int?
    public let sampleRateHz: Int?
    public let bitDepth: Int?
    public let channels: Int?
    public let kbpsInferred: Bool
    public let hasJOCMetadata: Bool

    public static let losslessCodecs: Set<String> = [
        "flac", "alac", "wav", "aiff", "ape", "wv", "dsf", "dff"
    ]
    public static let dolbyAtmosCodecs: Set<String> = [
        "eac3-joc", "ec3-joc", "ec-3", "eac3", "dolby-atmos"
    ]

    public init(
        codec: String? = nil,
        kbps: Int? = nil,
        sampleRateHz: Int? = nil,
        bitDepth: Int? = nil,
        channels: Int? = nil,
        kbpsInferred: Bool = false,
        hasJOCMetadata: Bool = false
    ) {
        self.codec = codec?.lowercased()
        self.kbps = kbps
        self.sampleRateHz = sampleRateHz
        self.bitDepth = bitDepth
        self.channels = channels
        self.kbpsInferred = kbpsInferred
        self.hasJOCMetadata = hasJOCMetadata
    }

    public var isLossless: Bool {
        guard let codec else { return false }
        return Self.losslessCodecs.contains(codec)
    }

    public var isDolbyAtmos: Bool {
        if hasJOCMetadata { return true }
        guard let codec else { return false }
        if codec == "eac3-joc" || codec == "ec3-joc" || codec == "dolby-atmos" {
            return true
        }
        return (codec == "ec-3" || codec == "eac3") && (channels ?? 0) >= 6
    }

    public var qualityTier: AudioQualityTier {
        if isDolbyAtmos { return .dolbyAtmos }
        if isLossless {
            if (sampleRateHz ?? 0) > 48_000 || (bitDepth ?? 0) > 16 {
                return .hiResLossless
            }
            return .lossless
        }
        if codec == "opus", (kbps ?? 0) >= 220 {
            return .highOpus256
        }
        return .standard
    }

    public var summary: String {
        if isDolbyAtmos { return "Dolby Atmos" }
        var parts: [String] = []
        if let codec { parts.append(codec.uppercased()) }
        if let bitDepth { parts.append("\(bitDepth)-bit") }
        if let sampleRateHz {
            let khz = Double(sampleRateHz) / 1000.0
            if khz.truncatingRemainder(dividingBy: 1.0) == 0 {
                parts.append("\(Int(khz)) kHz")
            } else {
                parts.append(String(format: "%.1f kHz", khz))
            }
        }
        if !isLossless, let kbps {
            parts.append("\(kbps) kbps")
        }
        return parts.isEmpty ? "Unknown format" : parts.joined(separator: " · ")
    }
}

public struct AudioStreamInfo: Codable, Hashable, Sendable {
    public let url: URL
    public let mimeType: String
    public let format: StreamFormat
    public let headers: [String: String]
    public let sourceName: String
    public let expiresAt: Date?
    public let isLocalFile: Bool

    public init(
        url: URL,
        mimeType: String,
        format: StreamFormat,
        headers: [String: String] = [:],
        sourceName: String = "YouTube Music",
        expiresAt: Date? = nil,
        isLocalFile: Bool = false
    ) {
        self.url = url
        self.mimeType = mimeType
        self.format = format
        self.headers = headers
        self.sourceName = sourceName
        self.expiresAt = expiresAt
        self.isLocalFile = isLocalFile
    }
}

public struct NerdStats: Codable, Hashable, Sendable {
    public var codec: String
    public var container: String
    public var bitrateKbps: Int?
    public var sampleRateHz: Int?
    public var bitDepth: Int?
    public var channelLayout: String
    public var isSpatialAtmos: Bool
    public var enginePath: String
    public var sourceName: String
    public var automixSource: String?
    public var bpm: Double?
    public var musicalKey: String?
    public var loudnessLUFS: Double?
    public var outputDeviceName: String
    public var outputSampleRateHz: Double

    public init(
        codec: String = "Unknown",
        container: String = "—",
        bitrateKbps: Int? = nil,
        sampleRateHz: Int? = nil,
        bitDepth: Int? = nil,
        channelLayout: String = "Stereo",
        isSpatialAtmos: Bool = false,
        enginePath: String = "AVAudioEngine + Rust DSP",
        sourceName: String = "YouTube Music",
        automixSource: String? = nil,
        bpm: Double? = nil,
        musicalKey: String? = nil,
        loudnessLUFS: Double? = nil,
        outputDeviceName: String = "Speaker",
        outputSampleRateHz: Double = 48_000
    ) {
        self.codec = codec
        self.container = container
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.bitDepth = bitDepth
        self.channelLayout = channelLayout
        self.isSpatialAtmos = isSpatialAtmos
        self.enginePath = enginePath
        self.sourceName = sourceName
        self.automixSource = automixSource
        self.bpm = bpm
        self.musicalKey = musicalKey
        self.loudnessLUFS = loudnessLUFS
        self.outputDeviceName = outputDeviceName
        self.outputSampleRateHz = outputSampleRateHz
    }
}

// MARK: - Core Music Catalogue Models

public struct Track: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let artistName: String
    public let artistId: String?
    public let albumTitle: String?
    public let albumId: String?
    public let durationMs: Int64
    public let artworkURL: URL?
    public let isExplicit: Bool
    public let isVideo: Bool
    public let isrc: String?
    public let year: Int?
    public let trackNumber: Int?
    public let qualityBadge: AudioQualityTier?
    public let canvasVideoURL: URL?

    public init(
        id: String,
        title: String,
        artistName: String,
        artistId: String? = nil,
        albumTitle: String? = nil,
        albumId: String? = nil,
        durationMs: Int64 = 0,
        artworkURL: URL? = nil,
        isExplicit: Bool = false,
        isVideo: Bool = false,
        isrc: String? = nil,
        year: Int? = nil,
        trackNumber: Int? = nil,
        qualityBadge: AudioQualityTier? = nil,
        canvasVideoURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.artistId = artistId
        self.albumTitle = albumTitle
        self.albumId = albumId
        self.durationMs = durationMs
        self.artworkURL = artworkURL
        self.isExplicit = isExplicit
        self.isVideo = isVideo
        self.isrc = isrc
        self.year = year
        self.trackNumber = trackNumber
        self.qualityBadge = qualityBadge
        self.canvasVideoURL = canvasVideoURL
    }

    public var durationFormatted: String {
        let totalSec = max(0, Int(durationMs / 1000))
        return String(format: "%d:%02d", totalSec / 60, totalSec % 60)
    }
}

public struct Album: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let artistName: String
    public let artistId: String?
    public let artworkURL: URL?
    public let year: Int?
    public let releaseDateText: String?
    public let genre: String?
    public let description: String?
    public let copyrightLine: String?
    public let qualityBadge: AudioQualityTier?
    public let tracks: [Track]

    public init(
        id: String,
        title: String,
        artistName: String,
        artistId: String? = nil,
        artworkURL: URL? = nil,
        year: Int? = nil,
        releaseDateText: String? = nil,
        genre: String? = nil,
        description: String? = nil,
        copyrightLine: String? = nil,
        qualityBadge: AudioQualityTier? = nil,
        tracks: [Track] = []
    ) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.artistId = artistId
        self.artworkURL = artworkURL
        self.year = year
        self.releaseDateText = releaseDateText
        self.genre = genre
        self.description = description
        self.copyrightLine = copyrightLine
        self.qualityBadge = qualityBadge
        self.tracks = tracks
    }

    public var totalDurationMinutes: Int {
        let ms = tracks.reduce(Int64(0)) { $0 + $1.durationMs }
        return max(0, Int(ms / 60_000))
    }
}

public struct Artist: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let artworkURL: URL?
    public let bannerURL: URL?
    public let signatureLogoURL: URL?
    public let subscribersText: String?
    public let description: String?
    public let topSongs: [Track]
    public let recentAlbum: Album?
    public let albums: [Album]

    public init(
        id: String,
        name: String,
        artworkURL: URL? = nil,
        bannerURL: URL? = nil,
        signatureLogoURL: URL? = nil,
        subscribersText: String? = nil,
        description: String? = nil,
        topSongs: [Track] = [],
        recentAlbum: Album? = nil,
        albums: [Album] = []
    ) {
        self.id = id
        self.name = name
        self.artworkURL = artworkURL
        self.bannerURL = bannerURL
        self.signatureLogoURL = signatureLogoURL
        self.subscribersText = subscribersText
        self.description = description
        self.topSongs = topSongs
        self.recentAlbum = recentAlbum
        self.albums = albums
    }
}

public struct Playlist: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let author: String?
    public let description: String?
    public let artworkURL: URL?
    public let trackCount: Int
    public let tracks: [Track]
    public let isEditable: Bool
    public let updatedLabel: String?

    public init(
        id: String,
        title: String,
        author: String? = nil,
        description: String? = nil,
        artworkURL: URL? = nil,
        trackCount: Int = 0,
        tracks: [Track] = [],
        isEditable: Bool = false,
        updatedLabel: String? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.description = description
        self.artworkURL = artworkURL
        self.trackCount = max(trackCount, tracks.count)
        self.tracks = tracks
        self.isEditable = isEditable
        self.updatedLabel = updatedLabel
    }
}

public struct BrowseItem: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case song
        case album
        case artist
        case playlist
        case mix
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String
    public let eyebrow: String?
    public let artworkURL: URL?
    public let browseId: String?
    public let videoId: String?
    public let badge: AudioQualityTier?

    public init(
        id: String,
        kind: Kind,
        title: String,
        subtitle: String,
        eyebrow: String? = nil,
        artworkURL: URL? = nil,
        browseId: String? = nil,
        videoId: String? = nil,
        badge: AudioQualityTier? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.eyebrow = eyebrow
        self.artworkURL = artworkURL
        self.browseId = browseId
        self.videoId = videoId
        self.badge = badge
    }
}

public struct HomeSection: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let style: Style
    public let items: [BrowseItem]

    public enum Style: String, Codable, Sendable {
        case topPicksTall
        case madeForYou
        case quickPicks
        case squareCarousel
        case artistCircles
    }

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        style: Style = .squareCarousel,
        items: [BrowseItem]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.style = style
        self.items = items
    }
}

public struct MoodCategory: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let params: String
    public let tintHex: String

    public init(id: String, title: String, params: String, tintHex: String) {
        self.id = id
        self.title = title
        self.params = params
        self.tintHex = tintHex
    }
}

public struct TrackAnalysisData: Codable, Hashable, Sendable {
    public let trackId: String
    public let duration: Double
    public let bpm: Double
    public let beatInterval: Double
    public let firstBeat: Double
    public let beatConfidence: Double
    public let musicalKey: String
    public let keyConfidence: Double
    public let mixInTime: Double
    public let mixOutTime: Double
    public let introEndTime: Double
    public let outroStartTime: Double
    public let loudnessLUFS: Double
    public let peakDBFS: Double
    public let dynamicRangeDB: Double
    public let vocalProbability: Double
    public let beats: [Double]
    public let downbeats: [Double]

    public init(
        trackId: String,
        duration: Double,
        bpm: Double,
        beatInterval: Double,
        firstBeat: Double,
        beatConfidence: Double,
        musicalKey: String,
        keyConfidence: Double,
        mixInTime: Double,
        mixOutTime: Double,
        introEndTime: Double,
        outroStartTime: Double,
        loudnessLUFS: Double,
        peakDBFS: Double,
        dynamicRangeDB: Double,
        vocalProbability: Double,
        beats: [Double] = [],
        downbeats: [Double] = []
    ) {
        self.trackId = trackId
        self.duration = duration
        self.bpm = bpm
        self.beatInterval = beatInterval
        self.firstBeat = firstBeat
        self.beatConfidence = beatConfidence
        self.musicalKey = musicalKey
        self.keyConfidence = keyConfidence
        self.mixInTime = mixInTime
        self.mixOutTime = mixOutTime
        self.introEndTime = introEndTime
        self.outroStartTime = outroStartTime
        self.loudnessLUFS = loudnessLUFS
        self.peakDBFS = peakDBFS
        self.dynamicRangeDB = dynamicRangeDB
        self.vocalProbability = vocalProbability
        self.beats = beats
        self.downbeats = downbeats
    }
}
