import AVFoundation
import Foundation
import ZenithCore

/// Path A: Genuine **Dolby Atmos (`ec-3` JOC) & Spatial Audio Passthrough** player.
///
/// Uses `AVQueuePlayer` directly so iOS keeps 3D JOC object metadata intact and
/// enables AirPods Dynamic Head Tracking + Control Center Spatial Audio badges.
@MainActor
public final class AtmosAudioPlayer {
    private let player = AVQueuePlayer()
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    public var onProgress: ((TimeInterval, TimeInterval) -> Void)?
    public var onTrackEnded: (() -> Void)?
    public var onError: ((Error) -> Void)?

    public init() {
        player.automaticallyWaitsToMinimizeStalling = true
        installTimeObserver()
    }

    public func loadAndPlay(stream: AudioStreamInfo, startPosition: TimeInterval = 0) {
        configureMultichannelSession()
        cleanupItemObservers()

        let options: [String: Any] = stream.headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let asset = AVURLAsset(url: stream.url, options: options)
        let item = AVPlayerItem(asset: asset)

        #if os(iOS) || os(tvOS) || os(visionOS)
        item.allowedAudioSpatializationFormats = .monoStereoAndMultichannel
        item.preferredForwardBufferDuration = 12
        #endif

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.onTrackEnded?()
            }
        }

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            if observed.status == .failed, let err = observed.error {
                Task { @MainActor in
                    self?.onError?(err)
                }
            }
        }

        player.removeAllItems()
        player.insert(item, after: nil)
        if startPosition > 0 {
            player.seek(to: CMTime(seconds: startPosition, preferredTimescale: 600))
        }
        player.play()
    }

    public func play() {
        configureMultichannelSession()
        player.play()
    }

    public func pause() {
        player.pause()
    }

    public func stop() {
        player.pause()
        player.removeAllItems()
        cleanupItemObservers()
    }

    public func seek(to seconds: TimeInterval) {
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    public func setVolume(_ volume: Float) {
        player.volume = min(max(volume, 0), 1)
    }

    public var currentTime: TimeInterval {
        let s = player.currentTime().seconds
        return s.isFinite ? max(0, s) : 0
    }

    public var duration: TimeInterval {
        let s = player.currentItem?.duration.seconds ?? 0
        return s.isFinite ? max(0, s) : 0
    }

    private func configureMultichannelSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            try session.setSupportsMultichannelContent(true)
            try session.setActive(true)
        } catch {
            // Keep playback alive even if session rejects multichannel toggle on simulator
        }
        #endif
    }

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let cur = time.seconds.isFinite ? max(0, time.seconds) : 0
                let dur = self.duration
                self.onProgress?(cur, dur)
            }
        }
    }

    private func cleanupItemObservers() {
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }
}
