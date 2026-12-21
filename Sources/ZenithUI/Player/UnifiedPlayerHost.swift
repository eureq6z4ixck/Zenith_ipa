import AVFoundation
import AVKit
import SwiftUI
import ZenithAudioEngine
import ZenithCore
#if canImport(UIKit)
import UIKit
#endif

/// Looping muted Animated Album Canvas player using `AVPlayerLayer`.
public struct AnimatedCanvasVideoView: View {
    let url: URL
    public init(url: URL) { self.url = url }

    public var body: some View {
        #if canImport(UIKit)
        LoopingCanvasRepresentable(url: url)
            .ignoresSafeArea()
        #else
        Color.clear
        #endif
    }
}

#if canImport(UIKit)
private struct LoopingCanvasRepresentable: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer(playerItem: item)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        let looper = AVPlayerLooper(player: player, templateItem: item)
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        context.coordinator.looper = looper
        context.coordinator.player = player
        player.play()
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
    }
}

private final class PlayerContainerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Native iOS AirPlay / Audio Output Route Picker.
public struct SystemAudioRoutePicker: UIViewRepresentable {
    public init() {}
    public func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = .white
        picker.tintColor = UIColor.white.withAlphaComponent(0.72)
        picker.prioritizesVideoDevices = false
        return picker
    }
    public func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif

/// Unified Mini-Player floating capsule that expands into the Full-Screen Now Playing Player
/// with matched-geometry artwork animation and tappable Dolby Atmos / Hi-Res Lossless stats card.
public struct MiniPlayerCapsule: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    let artworkNamespace: Namespace.ID
    let onExpand: () -> Void

    public init(
        coordinator: PlaybackCoordinator,
        settings: AppSettings,
        artworkNamespace: Namespace.ID,
        onExpand: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.artworkNamespace = artworkNamespace
        self.onExpand = onExpand
    }

    public var body: some View {
        if let track = coordinator.currentTrack {
            HStack(spacing: 12) {
                ZenithArtworkView(url: track.artworkURL, cornerRadius: 9)
                    .frame(width: 40, height: 40)
                    .matchedGeometryEffect(id: "zenith_player_art", in: artworkNamespace)

                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text(track.artistName)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                        if coordinator.activeQualityTier == .dolbyAtmos {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(settings.accentColorChoice.color)
                        }
                    }
                }
                Spacer(minLength: 4)

                Button {
                    coordinator.togglePlayPause()
                } label: {
                    Image(systemName: coordinator.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)

                Button {
                    coordinator.nextTrack()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .frame(height: ZenithMetrics.miniPlayerHeight)
            .contentShape(Capsule())
            .onTapGesture(perform: onExpand)
            .zenithGlass(in: Capsule(), settings: settings)
        }
    }
}

/// Full-Screen Apple Music–inspired Now Playing view with Animated Canvas,
/// LiquidFlow Lyrics toggle, AirPlay/Route picker, Queue sheet, and Stats for Nerds.
public struct FullScreenPlayerView: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    let artworkNamespace: Namespace.ID
    let isLiked: Bool
    let onToggleLike: () -> Void
    let onDismiss: () -> Void

    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showQualityCard = false
    @State private var isDraggingScrubber = false
    @State private var dragScrubSeconds: Double = 0
    @State private var dragDismissOffset: CGFloat = 0

    public init(
        coordinator: PlaybackCoordinator,
        settings: AppSettings,
        artworkNamespace: Namespace.ID,
        isLiked: Bool,
        onToggleLike: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.artworkNamespace = artworkNamespace
        self.isLiked = isLiked
        self.onToggleLike = onToggleLike
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack {
            RocklyFlowBackdrop(artworkURL: coordinator.currentTrack?.artworkURL, settings: settings)

            if let canvasURL = coordinator.currentCanvasURL, settings.animatedCanvasEnabled, !showLyrics {
                AnimatedCanvasVideoView(url: canvasURL)
                    .mask(
                        LinearGradient(
                            colors: [.white, .white, .clear],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.78)
                        )
                    )
                    .opacity(0.88)
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                // Top Dismiss + PLAYING FROM header
                HStack {
                    Button(action: onDismiss) {
                        Image(systemName: "chevron.down")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 36, height: 36)
                    }
                    Spacer()
                    VStack(spacing: 1) {
                        Text("PLAYING FROM")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(.white.opacity(0.55))
                        Text(coordinator.currentContextLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Spacer()
                    Color.clear.frame(width: 36, height: 36)
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
                .padding(.top, 10)

                if showLyrics {
                    LiquidFlowLyricsView(coordinator: coordinator, settings: settings) {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                            showLyrics = false
                        }
                    }
                } else {
                    Spacer(minLength: 14)
                    // Hero Artwork Card
                    ZenithArtworkView(url: coordinator.currentTrack?.artworkURL, cornerRadius: 20)
                        .aspectRatio(1, contentMode: .fit)
                        .padding(.horizontal, 28)
                        .shadow(color: .black.opacity(0.45), radius: 26, x: 0, y: 16)
                        .scaleEffect(coordinator.isPlaying ? 1.0 : 0.90)
                        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: coordinator.isPlaying)
                        .matchedGeometryEffect(id: "zenith_player_art", in: artworkNamespace)
                    Spacer(minLength: 18)

                    // Track Info Row (Title, Artist, Star, More)
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(coordinator.currentTrack?.title ?? "Not Playing")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(coordinator.currentTrack?.artistName ?? "")
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        Spacer()
                        Button(action: onToggleLike) {
                            Image(systemName: isLiked ? "star.fill" : "star")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isLiked ? settings.accentColorChoice.color : .white)
                                .frame(width: 34, height: 34)
                                .zenithGlass(in: Circle(), settings: settings)
                        }
                        Menu {
                            Button("View Quality Stats") { showQualityCard = true }
                            Button("Show Queue") { showQueue = true }
                            Button(settings.dolbyAtmosMode == .off ? "Enable Dolby Atmos" : "Disable Dolby Atmos") {
                                settings.dolbyAtmosMode = (settings.dolbyAtmosMode == .off) ? .automatic : .off
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .zenithGlass(in: Circle(), settings: settings)
                        }
                    }
                    .padding(.horizontal, ZenithMetrics.pageGutter)
                    .padding(.bottom, 18)

                    // Scrubber + Elapsed/Remaining + Quality Badge Chip
                    VStack(spacing: 8) {
                        let maxDur = max(coordinator.durationSeconds, 1)
                        let shownPos = isDraggingScrubber ? dragScrubSeconds : coordinator.currentTimeSeconds
                        Slider(
                            value: Binding(
                                get: { shownPos },
                                set: { newVal in
                                    isDraggingScrubber = true
                                    dragScrubSeconds = newVal
                                }
                            ),
                            in: 0...maxDur,
                            onEditingChanged: { editing in
                                if !editing {
                                    coordinator.seek(to: dragScrubSeconds)
                                    isDraggingScrubber = false
                                }
                            }
                        )
                        .tint(.white)

                        HStack {
                            Text(formatTime(shownPos))
                                .font(.caption2.monospacedDigit().weight(.medium))
                                .foregroundStyle(.white.opacity(0.62))
                            Spacer()
                            QualityBadgeChip(tier: coordinator.activeQualityTier) {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                    showQualityCard = true
                                }
                            }
                            Spacer()
                            Text("-\(formatTime(max(0, maxDur - shownPos)))")
                                .font(.caption2.monospacedDigit().weight(.medium))
                                .foregroundStyle(.white.opacity(0.62))
                        }
                    }
                    .padding(.horizontal, ZenithMetrics.pageGutter)
                    .padding(.bottom, 26)

                    // Transport Controls
                    HStack(spacing: 46) {
                        Button { coordinator.previousTrack() } label: {
                            Image(systemName: "backward.fill")
                                .font(.title.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Button { coordinator.togglePlayPause() } label: {
                            if coordinator.isLoading {
                                ProgressView()
                                    .tint(.white)
                                    .frame(width: 48, height: 48)
                            } else {
                                Image(systemName: coordinator.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 46, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 56, height: 56)
                            }
                        }
                        Button { coordinator.nextTrack() } label: {
                            Image(systemName: "forward.fill")
                                .font(.title.weight(.bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.bottom, 28)

                    // Volume Slider
                    HStack(spacing: 12) {
                        Image(systemName: "speaker.fill")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                        Slider(
                            value: Binding(
                                get: { Double(coordinator.volume) },
                                set: { coordinator.setVolume(Float($0)) }
                            ),
                            in: 0...1
                        )
                        .tint(.white)
                        Image(systemName: "speaker.wave.3.fill")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(.horizontal, ZenithMetrics.pageGutter)
                    .padding(.bottom, 20)
                }

                // Bottom Utility Row: Lyrics | AirPlay/Output | Queue (with Shuffle badge)
                HStack {
                    Button {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                            showLyrics.toggle()
                        }
                    } label: {
                        Image(systemName: "quote.bubble")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(showLyrics ? .black : .white.opacity(0.85))
                            .frame(width: 44, height: 44)
                            .background(showLyrics ? Color.white : Color.clear, in: Circle())
                    }
                    Spacer()
                    #if canImport(UIKit)
                    SystemAudioRoutePicker()
                        .frame(width: 44, height: 44)
                    #else
                    Image(systemName: "airplayaudio")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.85))
                    #endif
                    Spacer()
                    Button { showQueue = true } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "list.bullet")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 44, height: 44)
                            if coordinator.shuffleEnabled {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(4)
                                    .background(Color.white, in: Circle())
                            }
                        }
                    }
                }
                .padding(.horizontal, 44)
                .padding(.bottom, 22)
            }
            .offset(y: max(0, dragDismissOffset))
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if !showLyrics && value.translation.height > 0 {
                            dragDismissOffset = value.translation.height
                        }
                    }
                    .onEnded { value in
                        if value.translation.height > 120 {
                            onDismiss()
                        }
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            dragDismissOffset = 0
                        }
                    }
            )
        }
        .sheet(isPresented: $showQualityCard) {
            AudioQualityStatsSheet(stats: coordinator.nerdStats, tier: coordinator.activeQualityTier)
                .presentationDetents([.medium])
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showQueue) {
            QueueSheetView(coordinator: coordinator, settings: settings)
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

public struct AudioQualityStatsSheet: View {
    let stats: NerdStats
    let tier: AudioQualityTier
    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        NavigationStack {
            List {
                Section("Active Stream") {
                    LabeledContent("Badge", value: tier.rawValue)
                    LabeledContent("Codec", value: stats.codec)
                    LabeledContent("Container", value: stats.container)
                    if let sr = stats.sampleRateHz {
                        LabeledContent("Sample Rate", value: String(format: "%.1f kHz", Double(sr) / 1000.0))
                    }
                    if let bd = stats.bitDepth {
                        LabeledContent("Bit Depth", value: "\(bd)-bit")
                    }
                    if let kbps = stats.bitrateKbps {
                        LabeledContent("Bitrate", value: "\(kbps) kbps")
                    }
                    LabeledContent("Layout", value: stats.channelLayout)
                    LabeledContent("Dolby Atmos Spatial", value: stats.isSpatialAtmos ? "Active (ec-3 JOC)" : "Inactive")
                }
                Section("Engine & Routing") {
                    LabeledContent("Path", value: stats.enginePath)
                    LabeledContent("Source", value: stats.sourceName)
                    LabeledContent("Output Device", value: stats.outputDeviceName)
                    LabeledContent("Output Rate", value: String(format: "%.1f kHz", stats.outputSampleRateHz / 1000.0))
                    if let automix = stats.automixSource {
                        LabeledContent("Transition Engine", value: automix)
                    }
                }
            }
            .navigationTitle("Audio Quality")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

public struct QueueSheetView: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Button {
                            coordinator.toggleShuffle()
                        } label: {
                            Label("Shuffle", systemImage: "shuffle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(coordinator.shuffleEnabled ? settings.accentColorChoice.color : Color.gray.opacity(0.3))

                        Button {
                            coordinator.cycleRepeatMode()
                        } label: {
                            let icon = coordinator.repeatMode == .one ? "repeat.1" : "repeat"
                            Label(coordinator.repeatMode.rawValue.capitalized, systemImage: icon)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(coordinator.repeatMode != .off ? settings.accentColorChoice.color : Color.gray.opacity(0.3))
                    }
                }
                .listRowBackground(Color.clear)

                Section("Playing Next") {
                    ForEach(Array(coordinator.queue.enumerated()), id: \.element.id) { idx, track in
                        HStack(spacing: 12) {
                            ZenithArtworkView(url: track.artworkURL, cornerRadius: 8)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.subheadline.weight(idx == coordinator.queueIndex ? .bold : .medium))
                                    .foregroundStyle(idx == coordinator.queueIndex ? settings.accentColorChoice.color : .primary)
                                    .lineLimit(1)
                                Text(track.artistName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(track.durationFormatted)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            coordinator.playTrack(track)
                        }
                    }
                    .onDelete { coordinator.removeFromQueue(at: $0) }
                    .onMove { coordinator.moveQueueItem(from: $0, to: $1) }
                }
            }
            .navigationTitle("Queue")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                #endif
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
