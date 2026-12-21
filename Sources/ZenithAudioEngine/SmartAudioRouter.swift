import AVFoundation
import Foundation
import Observation
import ZenithCore
import ZenithInnerTube
import ZenithLyrics

/// Unified Dual-Path Playback Coordinator & Smart Audio Router.
/// Automatically switches between **Path A (`AtmosAudioPlayer`)** for genuine
/// Dolby Atmos (`ec-3` JOC) spatial playback and **Path B (`DualDeckPCMPlayer`)**
/// for Stereo / Opus / Hi-Res FLAC & ALAC with Rust DSP EQ and Automix.
@MainActor
@Observable
public final class PlaybackCoordinator {
    public private(set) var currentTrack: Track?
    public private(set) var currentContextLabel: String = "My speed dial"
    public private(set) var queue: [Track] = []
    public private(set) var queueIndex: Int = 0
    public private(set) var isPlaying: Bool = false
    public private(set) var isLoading: Bool = false
    public private(set) var currentTimeSeconds: TimeInterval = 0
    public private(set) var durationSeconds: TimeInterval = 0
    public private(set) var volume: Float = 0.85
    public private(set) var shuffleEnabled: Bool = false
    public private(set) var repeatMode: RepeatMode = .off

    public private(set) var activeStream: AudioStreamInfo?
    public private(set) var activeRoute: EngineRouteDecision = .pcmDualDeckDSP
    public private(set) var activeQualityTier: AudioQualityTier = .standard
    public private(set) var nerdStats: NerdStats = NerdStats()
    public private(set) var currentLyrics: SyncedLyrics?
    public private(set) var currentCanvasURL: URL?
    public private(set) var errorMessage: String?

    public enum RepeatMode: String, CaseIterable, Sendable {
        case off
        case all
        case one
    }

    public let settings: AppSettings
    private let atmosPlayer = AtmosAudioPlayer()
    private let pcmPlayer = DualDeckPCMPlayer()
    private let nowPlaying = NowPlayingController()
    private let innerTube = InnerTubeClient.shared
    private let moduleClient = PluggableModuleClient.shared
    private let lyricsHub = LyricsProviderHub.shared
    private let canvasClient = CanvasClient.shared

    public init(settings: AppSettings) {
        self.settings = settings
        bindCallbacks()
        syncEqualizerSettings()
    }

    public var currentPositionMs: Int64 {
        Int64(currentTimeSeconds * 1000.0) + Int64(settings.globalLyricsOffsetMs)
    }

    public var remainingSeconds: TimeInterval {
        max(0, durationSeconds - currentTimeSeconds)
    }

    public func playTrack(_ track: Track, in queueTracks: [Track]? = nil, contextLabel: String? = nil) {
        if let queueTracks, !queueTracks.isEmpty {
            self.queue = queueTracks
            self.queueIndex = queueTracks.firstIndex(where: { $0.id == track.id }) ?? 0
        } else if !queue.contains(where: { $0.id == track.id }) {
            self.queue.append(track)
            self.queueIndex = max(0, queue.count - 1)
        } else if let idx = queue.firstIndex(where: { $0.id == track.id }) {
            self.queueIndex = idx
        }
        if let contextLabel { self.currentContextLabel = contextLabel }

        self.currentTrack = track
        self.currentTimeSeconds = 0
        self.durationSeconds = Double(track.durationMs) / 1000.0
        self.isLoading = true
        self.errorMessage = nil
        self.currentLyrics = nil
        self.currentCanvasURL = track.canvasVideoURL

        Task {
            async let lyricsTask: SyncedLyrics? = self.loadLyrics(for: track)
            async let canvasTask: URL? = self.loadCanvas(for: track)
            await self.resolveAndStartPlayback(track: track)
            self.currentLyrics = await lyricsTask
            if let canvas = await canvasTask {
                self.currentCanvasURL = canvas
            }
        }
    }

    public func togglePlayPause() {
        guard currentTrack != nil else { return }
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    public func pause() {
        isPlaying = false
        switch activeRoute {
        case .dolbyAtmosPassthrough: atmosPlayer.pause()
        case .pcmDualDeckDSP: pcmPlayer.pause()
        }
        updateNowPlayingInfo()
    }

    public func resume() {
        isPlaying = true
        switch activeRoute {
        case .dolbyAtmosPassthrough: atmosPlayer.play()
        case .pcmDualDeckDSP: pcmPlayer.play()
        }
        updateNowPlayingInfo()
    }

    public func seek(to seconds: TimeInterval) {
        currentTimeSeconds = max(0, min(seconds, max(durationSeconds, seconds)))
        switch activeRoute {
        case .dolbyAtmosPassthrough: atmosPlayer.seek(to: currentTimeSeconds)
        case .pcmDualDeckDSP: pcmPlayer.seek(to: currentTimeSeconds)
        }
        updateNowPlayingInfo()
    }

    public func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
        atmosPlayer.setVolume(volume)
        pcmPlayer.setVolume(volume)
    }

    public func nextTrack() {
        guard !queue.isEmpty else { return }
        if repeatMode == .one, let current = currentTrack {
            seek(to: 0)
            resume()
            _ = current
            return
        }
        if shuffleEnabled, queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            if nextIdx == queueIndex { nextIdx = (nextIdx + 1) % queue.count }
            playTrack(queue[nextIdx])
            return
        }
        let nextIdx = queueIndex + 1
        if nextIdx < queue.count {
            playTrack(queue[nextIdx])
        } else if repeatMode == .all {
            playTrack(queue[0])
        } else {
            pause()
        }
    }

    public func previousTrack() {
        if currentTimeSeconds > 3.0 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        let prevIdx = max(0, queueIndex - 1)
        playTrack(queue[prevIdx])
    }

    public func toggleShuffle() {
        shuffleEnabled.toggle()
    }

    public func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    public func addToQueue(_ track: Track) {
        queue.append(track)
    }

    public func removeFromQueue(at offsets: IndexSet) {
        queue.remove(atOffsets: offsets)
        if queueIndex >= queue.count {
            queueIndex = max(0, queue.count - 1)
        }
    }

    public func moveQueueItem(from source: IndexSet, to destination: Int) {
        var mutable = queue
        mutable.move(fromOffsets: source, toOffset: destination)
        self.queue = mutable
        if let cur = currentTrack, let idx = queue.firstIndex(where: { $0.id == cur.id }) {
            queueIndex = idx
        }
    }

    public func syncEqualizerSettings() {
        let eq = settings.equalizerSlots10()
        pcmPlayer.updateEqualizer(
            enabled: settings.equalizerEnabled,
            gains10: eq.gains,
            qs10: eq.qs,
            preampDb: eq.preampDb,
            balance: settings.equalizerBalance
        )
    }

    public func refreshLyrics(provider: String? = nil) {
        guard let track = currentTrack else { return }
        let target = provider ?? settings.preferredLyricsProvider
        Task {
            self.currentLyrics = await loadLyrics(for: track, provider: target)
        }
    }

    // MARK: - Internal Resolution & Dual-Path Routing

    private func resolveAndStartPlayback(track: Track) async {
        // 1. Offline local file takes top priority
        let resolved: AudioStreamInfo?
        if let localURL = OfflineDownloadManager.shared.localAudioURL(for: track.id) {
            let detected = await CodecDetector.inspectAsset(url: localURL) ?? StreamFormat(codec: localURL.pathExtension)
            resolved = AudioStreamInfo(
                url: localURL,
                mimeType: "audio/\(localURL.pathExtension)",
                format: detected,
                sourceName: "Offline Library",
                isLocalFile: true
            )
        } else {
            // 2. Pluggable external module (Dolby Atmos ec-3 JOC / Hi-Res FLAC)
            let allowAtmos = settings.dolbyAtmosMode != .off
            let moduleStream = await moduleClient.resolveBestStream(
                for: track,
                modules: settings.externalAudioModules,
                allowDolbyAtmos: allowAtmos,
                preferLossless: settings.preferLosslessModule
            )
            if let moduleStream {
                resolved = moduleStream
            } else {
                // 3. YouTube Music InnerTube + JavaScriptCore Cipher fallback
                resolved = await innerTube.resolveYouTubeAudioStream(
                    videoId: track.id,
                    preferOpus256: settings.youtubePremium256Opus,
                    cipherFallbackEndpoint: settings.cipherFallbackEndpoint.isEmpty ? nil : settings.cipherFallbackEndpoint
                )
            }
        }

        guard let stream = resolved else {
            isLoading = false
            isPlaying = false
            errorMessage = "Could not resolve audio stream for \"\(track.title)\"."
            return
        }

        let isSpatialAvailable = CodecDetector.isSpatialCapableOutputConnected()
        let route = CodecDetector.decideRoute(
            stream: stream,
            atmosMode: settings.dolbyAtmosMode,
            isSpatialRouteAvailable: isSpatialAvailable
        )

        self.activeStream = stream
        self.activeRoute = route
        self.activeQualityTier = stream.format.qualityTier
        self.isLoading = false
        self.isPlaying = true

        // Update Stats for Nerds
        let output = CodecDetector.currentOutputSummary()
        self.nerdStats = NerdStats(
            codec: stream.format.codec?.uppercased() ?? "UNKNOWN",
            container: stream.mimeType,
            bitrateKbps: stream.format.kbps,
            sampleRateHz: stream.format.sampleRateHz,
            bitDepth: stream.format.bitDepth,
            channelLayout: stream.format.isDolbyAtmos ? "Dolby Atmos (7.1.4 Object)" : "\((stream.format.channels ?? 2) >= 2 ? "Stereo" : "Mono")",
            isSpatialAtmos: stream.format.isDolbyAtmos,
            enginePath: route.rawValue,
            sourceName: stream.sourceName,
            automixSource: route == .dolbyAtmosPassthrough ? "Bypassed (Atmos)" : (settings.automixEnabled ? "Zenith C++ Analyzer" : "Crossfade"),
            outputDeviceName: output.name,
            outputSampleRateHz: output.sampleRate
        )

        // Start selected engine and cleanly stop the other
        switch route {
        case .dolbyAtmosPassthrough:
            pcmPlayer.stop()
            atmosPlayer.setVolume(volume)
            atmosPlayer.loadAndPlay(stream: stream)
        case .pcmDualDeckDSP:
            atmosPlayer.stop()
            pcmPlayer.setVolume(volume)
            syncEqualizerSettings()
            pcmPlayer.loadAndPlay(
                stream: stream,
                crossfadeSeconds: settings.crossfadeSeconds,
                preferNativeSampleRateDAC: settings.preferNativeSampleRateDAC
            )
        }
        updateNowPlayingInfo()
    }

    private func loadLyrics(for track: Track, provider: String? = nil) async -> SyncedLyrics? {
        let query = LyricsQuery(title: track.title, artist: track.artistName, album: track.albumTitle, durationMs: track.durationMs)
        guard var fetched = await lyricsHub.fetchLyrics(query: query, preferredProvider: provider ?? settings.preferredLyricsProvider) else {
            return nil
        }
        if settings.romanizeLyrics {
            fetched = LyricsTransformer.applyRomanization(to: fetched)
        }
        if settings.aiTranslationProvider != .off,
           let apiKey = await KeychainStore.shared.getString(forKey: "zenith.ai.\(settings.aiTranslationProvider.rawValue)"),
           let translated = await LyricsTransformer.translate(
               lyrics: fetched,
               targetLanguage: settings.translationTargetLanguage,
               provider: settings.aiTranslationProvider,
               apiKey: apiKey
           ) {
            fetched = translated
        }
        return fetched
    }

    private func loadCanvas(for track: Track) async -> URL? {
        guard settings.animatedCanvasEnabled else { return nil }
        return await canvasClient.fetchCanvasURL(title: track.title, artist: track.artistName)
    }

    private func bindCallbacks() {
        atmosPlayer.onProgress = { [weak self] cur, dur in
            self?.currentTimeSeconds = cur
            if dur > 0 { self?.durationSeconds = dur }
        }
        atmosPlayer.onTrackEnded = { [weak self] in self?.nextTrack() }
        atmosPlayer.onError = { [weak self] err in
            self?.errorMessage = err.localizedDescription
        }

        pcmPlayer.onProgress = { [weak self] cur, dur in
            self?.currentTimeSeconds = cur
            if dur > 0 { self?.durationSeconds = dur }
        }
        pcmPlayer.onTrackEnded = { [weak self] in self?.nextTrack() }

        nowPlaying.onPlay = { [weak self] in self?.resume() }
        nowPlaying.onPause = { [weak self] in self?.pause() }
        nowPlaying.onNext = { [weak self] in self?.nextTrack() }
        nowPlaying.onPrevious = { [weak self] in self?.previousTrack() }
        nowPlaying.onSeek = { [weak self] sec in self?.seek(to: sec) }
        nowPlaying.configureRemoteCommands()
    }

    private func updateNowPlayingInfo() {
        guard let currentTrack else { return }
        nowPlaying.updateNowPlaying(
            track: currentTrack,
            elapsedSeconds: currentTimeSeconds,
            durationSeconds: durationSeconds,
            isPlaying: isPlaying
        )
    }
}
