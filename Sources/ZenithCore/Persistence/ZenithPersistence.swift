import Foundation
import SwiftData

@Model
public final class LikedTrackEntity {
    @Attribute(.unique) public var trackId: String
    public var title: String
    public var artistName: String
    public var artistId: String?
    public var albumTitle: String?
    public var albumId: String?
    public var durationMs: Int64
    public var artworkURLString: String?
    public var likedAt: Date

    public init(from track: Track, likedAt: Date = Date()) {
        self.trackId = track.id
        self.title = track.title
        self.artistName = track.artistName
        self.artistId = track.artistId
        self.albumTitle = track.albumTitle
        self.albumId = track.albumId
        self.durationMs = track.durationMs
        self.artworkURLString = track.artworkURL?.absoluteString
        self.likedAt = likedAt
    }

    public func toTrack() -> Track {
        Track(
            id: trackId,
            title: title,
            artistName: artistName,
            artistId: artistId,
            albumTitle: albumTitle,
            albumId: albumId,
            durationMs: durationMs,
            artworkURL: artworkURLString.flatMap(URL.init(string:))
        )
    }
}

@Model
public final class LocalPlaylistEntity {
    @Attribute(.unique) public var playlistId: String
    public var title: String
    public var summary: String?
    public var artworkURLString: String?
    public var trackIdsJSON: Data
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        playlistId: String = UUID().uuidString,
        title: String,
        summary: String? = nil,
        artworkURLString: String? = nil,
        trackIds: [String] = []
    ) {
        self.playlistId = playlistId
        self.title = title
        self.summary = summary
        self.artworkURLString = artworkURLString
        self.trackIdsJSON = (try? JSONEncoder().encode(trackIds)) ?? Data()
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    public var trackIds: [String] {
        get { (try? JSONDecoder().decode([String].self, from: trackIdsJSON)) ?? [] }
        set {
            trackIdsJSON = (try? JSONEncoder().encode(newValue)) ?? Data()
            updatedAt = Date()
        }
    }
}

@Model
public final class DownloadedTrackEntity {
    @Attribute(.unique) public var trackId: String
    public var title: String
    public var artistName: String
    public var albumTitle: String?
    public var durationMs: Int64
    public var relativeAudioPath: String
    public var relativeArtworkPath: String?
    public var codec: String
    public var qualityTierRaw: String
    public var fileSizeBytes: Int64
    public var downloadedAt: Date

    public init(
        track: Track,
        relativeAudioPath: String,
        relativeArtworkPath: String?,
        codec: String,
        qualityTier: AudioQualityTier,
        fileSizeBytes: Int64
    ) {
        self.trackId = track.id
        self.title = track.title
        self.artistName = track.artistName
        self.albumTitle = track.albumTitle
        self.durationMs = track.durationMs
        self.relativeAudioPath = relativeAudioPath
        self.relativeArtworkPath = relativeArtworkPath
        self.codec = codec
        self.qualityTierRaw = qualityTier.rawValue
        self.fileSizeBytes = fileSizeBytes
        self.downloadedAt = Date()
    }

    public var qualityTier: AudioQualityTier {
        AudioQualityTier(rawValue: qualityTierRaw) ?? .standard
    }
}

@Model
public final class PlayHistoryEntity {
    public var trackId: String
    public var title: String
    public var artistName: String
    public var albumTitle: String?
    public var genre: String?
    public var artworkURLString: String?
    public var playedMs: Int64
    public var playedAt: Date

    public init(track: Track, playedMs: Int64, genre: String? = nil, playedAt: Date = Date()) {
        self.trackId = track.id
        self.title = track.title
        self.artistName = track.artistName
        self.albumTitle = track.albumTitle
        self.genre = genre
        self.artworkURLString = track.artworkURL?.absoluteString
        self.playedMs = playedMs
        self.playedAt = playedAt
    }
}

@Model
public final class TrackAnalysisEntity {
    @Attribute(.unique) public var trackId: String
    public var payloadJSON: Data
    public var analyzedAt: Date

    public init(analysis: TrackAnalysisData) {
        self.trackId = analysis.trackId
        self.payloadJSON = (try? JSONEncoder().encode(analysis)) ?? Data()
        self.analyzedAt = Date()
    }

    public func toAnalysis() -> TrackAnalysisData? {
        try? JSONDecoder().decode(TrackAnalysisData.self, from: payloadJSON)
    }
}

public enum ZenithSchema {
    public static let models: [any PersistentModel.Type] = [
        LikedTrackEntity.self,
        LocalPlaylistEntity.self,
        DownloadedTrackEntity.self,
        PlayHistoryEntity.self,
        TrackAnalysisEntity.self,
    ]
}
