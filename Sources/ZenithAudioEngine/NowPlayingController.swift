import Foundation
import MediaPlayer
import ZenithCore
#if canImport(UIKit)
import UIKit
#endif

/// Synchronizes Lock Screen, Control Center, Dynamic Island, AirPods, and CarPlay metadata/commands.
@MainActor
public final class NowPlayingController {
    public var onPlay: (() -> Void)?
    public var onPause: (() -> Void)?
    public var onNext: (() -> Void)?
    public var onPrevious: (() -> Void)?
    public var onSeek: ((TimeInterval) -> Void)?

    private var cachedArtworkURL: URL?
    #if canImport(UIKit)
    private var cachedArtwork: MPMediaItemArtwork?
    #endif
    private var configured = false

    public init() {}

    public func configureRemoteCommands() {
        guard !configured else { return }
        configured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPlay?() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPause?() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onNext?() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPrevious?() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let pos = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.onSeek?(pos.positionTime) }
            return .success
        }
    }

    public func updateNowPlaying(
        track: Track,
        elapsedSeconds: TimeInterval,
        durationSeconds: TimeInterval,
        isPlaying: Bool
    ) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistName,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsedSeconds,
            MPMediaItemPropertyPlaybackDuration: max(durationSeconds, Double(track.durationMs) / 1000.0),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let album = track.albumTitle {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        #if canImport(UIKit)
        if let cachedArtwork, cachedArtworkURL == track.artworkURL {
            info[MPMediaItemPropertyArtwork] = cachedArtwork
        } else if let artURL = track.artworkURL {
            fetchArtworkIfNeeded(url: artURL)
        }
        #endif
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func fetchArtworkIfNeeded(url: URL) {
        guard cachedArtworkURL != url else { return }
        cachedArtworkURL = url
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            #if canImport(UIKit)
            guard let image = UIImage(data: data) else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.cachedArtwork = artwork
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            #endif
        }
    }
}
