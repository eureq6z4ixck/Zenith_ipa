import AVFoundation
import Foundation
import ZenithCore

/// Thread-safe parameter snapshot shared between `@MainActor` UI and the realtime audio tap.
private final class EQTapState: @unchecked Sendable {
    private let lock = NSLock()
    private var _enabled = false
    private var _gains10: [Float] = Array(repeating: 0, count: 10)
    private var _qs10: [Float] = Array(repeating: 0.707, count: 10)
    private var _preamp: Float = 0
    private var _balance: Float = 0
    let bridge = ZenithRustDSPBridge()

    func update(enabled: Bool, gains10: [Float], qs10: [Float], preamp: Float, balance: Float) {
        lock.lock()
        _enabled = enabled
        _gains10 = gains10
        _qs10 = qs10
        _preamp = preamp
        _balance = balance
        lock.unlock()
    }

    func snapshot() -> (enabled: Bool, gains: [Float], qs: [Float], preamp: Float, balance: Float) {
        lock.lock()
        defer { lock.unlock() }
        return (_enabled, _gains10, _qs10, _preamp, _balance)
    }
}

/// Path B: Stereo / Hi-Res FLAC & ALAC / Opus playback engine backed by `AVAudioEngine`
/// with **dual-deck crossfade (0–12s)** and the **Rust `zenith_dsp` SVF Equalizer + Transition Filter**.
@MainActor
public final class DualDeckPCMPlayer {
    private let engine = AVAudioEngine()
    private let deckA = AVAudioPlayerNode()
    private let deckB = AVAudioPlayerNode()
    private let mixerA = AVAudioMixerNode()
    private let mixerB = AVAudioMixerNode()
    private let tapState = EQTapState()

    private var activeDeckIsA = true
    private var currentFile: AVAudioFile?
    private var currentDuration: TimeInterval = 0
    private var seekOffsetSeconds: TimeInterval = 0
    private var progressTimer: Timer?
    private var crossfadeTask: Task<Void, Never>?
    private var currentVolume: Float = 1.0
    private var currentStreamSampleRate: Double = 48_000
    private var cachedGains10: [Float] = Array(repeating: 0, count: 10)
    private var cachedQs10: [Float] = Array(repeating: 0.707, count: 10)
    private var cachedPreamp: Float = 0
    private var cachedBalance: Float = 0
    private var eqEnabled = false

    // Fallback AVPlayer for streaming remote HTTP/HTTPS URLs that AVAudioFile cannot open directly
    private var streamingFallbackPlayer: AVPlayer?
    private var fallbackTimeObserver: Any?
    private var fallbackEndObserver: NSObjectProtocol?
    private var usingStreamingFallback = false

    public var onProgress: ((TimeInterval, TimeInterval) -> Void)?
    public var onTrackEnded: (() -> Void)?

    public init() {
        engine.attach(deckA)
        engine.attach(deckB)
        engine.attach(mixerA)
        engine.attach(mixerB)

        engine.connect(deckA, to: mixerA, format: nil)
        engine.connect(deckB, to: mixerB, format: nil)
        engine.connect(mixerA, to: engine.mainMixerNode, format: nil)
        engine.connect(mixerB, to: engine.mainMixerNode, format: nil)
        installEQTap()
    }

    public func updateEqualizer(enabled: Bool, gains10: [Float], qs10: [Float], preampDb: Float, balance: Float) {
        self.eqEnabled = enabled
        self.cachedGains10 = gains10
        self.cachedQs10 = qs10
        self.cachedPreamp = preampDb
        self.cachedBalance = balance
        tapState.update(
            enabled: enabled,
            gains10: gains10,
            qs10: qs10,
            preamp: preampDb,
            balance: balance
        )
        tapState.bridge.configure(
            sampleRate: Int32(max(8000, currentStreamSampleRate)),
            channels: 2,
            gains10: enabled ? gains10 : Array(repeating: 0, count: 10),
            qs10: qs10,
            preampDb: enabled ? preampDb : 0,
            balance: enabled ? balance : 0
        )
    }

    public func loadAndPlay(
        stream: AudioStreamInfo,
        crossfadeSeconds: Double,
        preferNativeSampleRateDAC: Bool,
        startPosition: TimeInterval = 0
    ) {
        stopTimers()
        crossfadeTask?.cancel()

        let requestedRate = Double(stream.format.sampleRateHz ?? 48_000)
        configurePCMSession(preferredSampleRate: preferNativeSampleRateDAC ? requestedRate : 48_000)

        if stream.isLocalFile || stream.url.isFileURL,
           let file = try? AVAudioFile(forReading: stream.url) {
            usingStreamingFallback = false
            streamingFallbackPlayer?.pause()
            playLocalFile(file, crossfadeSeconds: crossfadeSeconds, startPosition: startPosition)
        } else {
            // Remote HTTP/HTTPS stream (YouTube Music AAC / Opus / external FLAC URL)
            usingStreamingFallback = true
            deckA.stop()
            deckB.stop()
            playRemoteStream(stream, crossfadeSeconds: crossfadeSeconds, startPosition: startPosition)
        }
    }

    private func playLocalFile(_ file: AVAudioFile, crossfadeSeconds: Double, startPosition: TimeInterval) {
        let format = file.processingFormat
        currentStreamSampleRate = format.sampleRate
        currentFile = file
        currentDuration = Double(file.length) / format.sampleRate
        seekOffsetSeconds = startPosition

        tapState.bridge.configure(
            sampleRate: Int32(format.sampleRate),
            channels: Int32(format.channelCount),
            gains10: eqEnabled ? cachedGains10 : Array(repeating: 0, count: 10),
            qs10: cachedQs10,
            preampDb: eqEnabled ? cachedPreamp : 0,
            balance: eqEnabled ? cachedBalance : 0
        )

        if !engine.isRunning {
            try? engine.start()
        }

        let incomingIsA = !activeDeckIsA
        let incomingNode = incomingIsA ? deckA : deckB
        let outgoingNode = activeDeckIsA ? deckA : deckB
        let incomingMixer = incomingIsA ? mixerA : mixerB
        let outgoingMixer = activeDeckIsA ? mixerA : mixerB

        incomingNode.stop()
        let startFrame = AVAudioFramePosition(max(0, startPosition * format.sampleRate))
        let remainingFrames = AVAudioFrameCount(max(0, file.length - startFrame))
        if remainingFrames > 0 {
            incomingNode.scheduleSegment(file, startingFrame: startFrame, frameCount: remainingFrames, at: nil) { [weak self] in
                Task { @MainActor in
                    guard let self, self.activeDeckIsA == incomingIsA else { return }
                    self.onTrackEnded?()
                }
            }
        }

        activeDeckIsA = incomingIsA
        if crossfadeSeconds > 0.1 && outgoingNode.isPlaying {
            incomingMixer.outputVolume = 0
            incomingNode.play()
            performEqualPowerCrossfade(from: outgoingMixer, stopNode: outgoingNode, to: incomingMixer, duration: crossfadeSeconds)
        } else {
            outgoingNode.stop()
            outgoingMixer.outputVolume = 0
            incomingMixer.outputVolume = currentVolume
            incomingNode.play()
        }
        startLocalProgressTimer()
    }

    private func playRemoteStream(_ stream: AudioStreamInfo, crossfadeSeconds: Double, startPosition: TimeInterval) {
        cleanupFallbackObservers()
        let options: [String: Any] = stream.headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let asset = AVURLAsset(url: stream.url, options: options)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.volume = crossfadeSeconds > 0.1 ? 0 : currentVolume
        self.streamingFallbackPlayer = player

        fallbackEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.onTrackEnded?()
            }
        }

        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        fallbackTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let cur = time.seconds.isFinite ? max(0, time.seconds) : 0
                let durRaw = self.streamingFallbackPlayer?.currentItem?.duration.seconds ?? 0
                let dur = durRaw.isFinite ? max(0, durRaw) : 0
                self.onProgress?(cur, dur)
            }
        }

        if startPosition > 0 {
            player.seek(to: CMTime(seconds: startPosition, preferredTimescale: 600))
        }
        player.play()
        if crossfadeSeconds > 0.1 {
            fadeRemoteVolume(player: player, target: currentVolume, duration: min(crossfadeSeconds, 2.5))
        }
    }

    public func play() {
        if usingStreamingFallback {
            streamingFallbackPlayer?.play()
        } else {
            if !engine.isRunning { try? engine.start() }
            (activeDeckIsA ? deckA : deckB).play()
            startLocalProgressTimer()
        }
    }

    public func pause() {
        if usingStreamingFallback {
            streamingFallbackPlayer?.pause()
        } else {
            deckA.pause()
            deckB.pause()
            stopTimers()
        }
    }

    public func stop() {
        crossfadeTask?.cancel()
        stopTimers()
        cleanupFallbackObservers()
        streamingFallbackPlayer?.pause()
        streamingFallbackPlayer = nil
        deckA.stop()
        deckB.stop()
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, seconds)
        if usingStreamingFallback {
            streamingFallbackPlayer?.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        } else if let file = currentFile {
            playLocalFile(file, crossfadeSeconds: 0, startPosition: clamped)
        }
    }

    public func setVolume(_ volume: Float) {
        currentVolume = min(max(volume, 0), 1)
        if usingStreamingFallback {
            streamingFallbackPlayer?.volume = currentVolume
        } else {
            (activeDeckIsA ? mixerA : mixerB).outputVolume = currentVolume
        }
    }

    private func performEqualPowerCrossfade(
        from outMixer: AVAudioMixerNode,
        stopNode: AVAudioPlayerNode,
        to inMixer: AVAudioMixerNode,
        duration: Double
    ) {
        let steps = 40
        let stepNs = UInt64((duration / Double(steps)) * 1_000_000_000)
        crossfadeTask = Task { @MainActor [weak self] in
            for i in 1...steps {
                if Task.isCancelled { return }
                let t = Double(i) / Double(steps)
                let gainIn = Float(sin(t * .pi * 0.5)) * (self?.currentVolume ?? 1.0)
                let gainOut = Float(cos(t * .pi * 0.5)) * (self?.currentVolume ?? 1.0)
                inMixer.outputVolume = gainIn
                outMixer.outputVolume = gainOut
                try? await Task.sleep(nanoseconds: stepNs)
            }
            stopNode.stop()
            outMixer.outputVolume = 0
        }
    }

    private func fadeRemoteVolume(player: AVPlayer, target: Float, duration: Double) {
        let steps = 20
        let stepNs = UInt64((duration / Double(steps)) * 1_000_000_000)
        crossfadeTask = Task { @MainActor in
            for i in 1...steps {
                if Task.isCancelled { return }
                player.volume = target * (Float(i) / Float(steps))
                try? await Task.sleep(nanoseconds: stepNs)
            }
        }
    }

    private func installEQTap() {
        let mainMixer = engine.mainMixerNode
        let format = mainMixer.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        let sharedTapState = self.tapState
        mainMixer.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            let snap = sharedTapState.snapshot()
            guard snap.enabled, let channelData = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength)
            let channels = Int(buffer.format.channelCount)
            guard frames > 0, channels >= 1 else { return }
            var interleaved = [Float](repeating: 0, count: frames * channels)
            for f in 0..<frames {
                for c in 0..<channels {
                    interleaved[f * channels + c] = channelData[c][f]
                }
            }
            let shaped = interleaved.withUnsafeMutableBufferPointer { ptr in
                sharedTapState.bridge.processEqualizer(
                    interleavedSamples: ptr.baseAddress!,
                    frames: Int32(frames),
                    gains10: snap.gains,
                    qs10: snap.qs,
                    preampDb: snap.preamp,
                    balance: snap.balance
                )
            }
            if shaped {
                for f in 0..<frames {
                    for c in 0..<channels {
                        channelData[c][f] = interleaved[f * channels + c]
                    }
                }
            }
        }
    }

    private func configurePCMSession(preferredSampleRate: Double) {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            try session.setSupportsMultichannelContent(false)
            try session.setPreferredSampleRate(preferredSampleRate)
            try session.setActive(true)
        } catch {
            // Ignore simulator rejection
        }
        #endif
    }

    private func startLocalProgressTimer() {
        stopTimers()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let node = self.activeDeckIsA ? self.deckA : self.deckB
                guard let nodeTime = node.lastRenderTime,
                      let playerTime = node.playerTime(forNodeTime: nodeTime) else {
                    return
                }
                let elapsed = self.seekOffsetSeconds + Double(playerTime.sampleTime) / playerTime.sampleRate
                self.onProgress?(max(0, elapsed), self.currentDuration)
            }
        }
    }

    private func stopTimers() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func cleanupFallbackObservers() {
        if let observer = fallbackTimeObserver, let player = streamingFallbackPlayer {
            player.removeTimeObserver(observer)
            fallbackTimeObserver = nil
        }
        if let endObs = fallbackEndObserver {
            NotificationCenter.default.removeObserver(endObs)
            fallbackEndObserver = nil
        }
    }
}
