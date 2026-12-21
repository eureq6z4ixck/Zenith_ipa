import SwiftUI
import ZenithAudioEngine
import ZenithCore
import ZenithInnerTube

// MARK: - Album Detail Screen (Zenith 17.jpg + Apple Music Footer)

public struct AlbumDetailScreen: View {
    let browseId: String
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var album: Album?
    @State private var enrichment: AppleCatalogueClient.AlbumMetadataEnrichment?
    @State private var expandDescription = false

    public init(browseId: String, coordinator: PlaybackCoordinator, settings: AppSettings) {
        self.browseId = browseId
        self.coordinator = coordinator
        self.settings = settings
    }

    public var body: some View {
        ZStack {
            RocklyFlowBackdrop(artworkURL: enrichment?.highResArtworkURL ?? album?.artworkURL, settings: settings)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // Hero Art
                    ZenithArtworkView(url: enrichment?.highResArtworkURL ?? album?.artworkURL, cornerRadius: 20)
                        .frame(width: 240, height: 240)
                        .shadow(color: .black.opacity(0.45), radius: 22, x: 0, y: 12)
                        .padding(.top, 70)

                    if let album {
                        // Centered Metadata + Spec Line
                        VStack(spacing: 6) {
                            Text(album.title)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            Text(album.artistName)
                                .font(.title3.weight(.medium))
                                .foregroundStyle(settings.accentColorChoice.color)
                            HStack(spacing: 6) {
                                Text([enrichment?.genre ?? album.genre, album.year.map(String.init)]
                                    .compactMap { $0 }
                                    .joined(separator: " • "))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.68))
                                if let badge = album.qualityBadge {
                                    QualityBadgeChip(tier: badge)
                                } else {
                                    QualityBadgeChip(tier: .hiResLossless)
                                }
                            }
                        }
                        .padding(.horizontal, ZenithMetrics.pageGutter)

                        // Action Row: Shuffle | Wide White Play | +
                        HStack(spacing: 14) {
                            Button {
                                guard let first = album.tracks.randomElement() else { return }
                                if !coordinator.shuffleEnabled { coordinator.toggleShuffle() }
                                coordinator.playTrack(first, in: album.tracks, contextLabel: album.title)
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 48, height: 48)
                                    .zenithGlass(in: Circle(), settings: settings)
                            }

                            Button {
                                guard let first = album.tracks.first else { return }
                                coordinator.playTrack(first, in: album.tracks, contextLabel: album.title)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "play.fill")
                                    Text("Play")
                                }
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.white, in: Capsule())
                            }

                            Button {
                                for t in album.tracks { coordinator.addToQueue(t) }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 48, height: 48)
                                    .zenithGlass(in: Circle(), settings: settings)
                            }
                        }
                        .padding(.horizontal, ZenithMetrics.pageGutter)

                        // Description with Inline MORE
                        if let desc = album.description, !desc.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(desc)
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(expandDescription ? nil : 2)
                                Button(expandDescription ? "LESS" : "MORE") {
                                    withAnimation(.easeInOut(duration: 0.25)) { expandDescription.toggle() }
                                }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, ZenithMetrics.pageGutter)
                        }

                        // Numbered Tracklist
                        LazyVStack(spacing: 0) {
                            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { idx, track in
                                Button {
                                    coordinator.playTrack(track, in: album.tracks, contextLabel: album.title)
                                } label: {
                                    HStack(spacing: 14) {
                                        Text("\(track.trackNumber ?? (idx + 1))")
                                            .font(.subheadline.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.5))
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            if track.artistName != album.artistName {
                                                Text(track.artistName)
                                                    .font(.caption)
                                                    .foregroundStyle(.white.opacity(0.6))
                                            }
                                        }
                                        Spacer()
                                        Text(track.durationFormatted)
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.5))
                                    }
                                    .padding(.horizontal, ZenithMetrics.pageGutter)
                                    .padding(.vertical, 13)
                                }
                                .buttonStyle(.plain)
                                Divider()
                                    .background(Color.zenithHairline)
                                    .padding(.leading, ZenithMetrics.pageGutter + 38)
                            }
                        }

                        // Apple Music-Style Footer (Full Date, Song Count, Runtime, Copyright ℗)
                        VStack(alignment: .leading, spacing: 4) {
                            if let dateText = enrichment?.releaseDateText ?? album.releaseDateText {
                                Text(dateText)
                            }
                            let count = enrichment?.trackCount ?? album.tracks.count
                            Text("\(count) Songs, \(album.totalDurationMinutes) Minutes")
                            if let pLine = enrichment?.copyrightLine ?? album.copyrightLine {
                                Text(pLine)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.52))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, ZenithMetrics.pageGutter)
                        .padding(.top, 10)
                    } else {
                        ProgressView().tint(.white).padding(.top, 40)
                    }

                    Color.clear.frame(height: 140)
                }
            }

            // Floating Glass Top Bar
            VStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .zenithGlass(in: Circle(), settings: settings)
                    }
                    Spacer()
                    Menu {
                        Button("Queue Album") {
                            album?.tracks.forEach { coordinator.addToQueue($0) }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .zenithGlass(in: Circle(), settings: settings)
                    }
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
                .padding(.top, 10)
                Spacer()
            }
        }
        .zenithHideNavigationBar()
        .task {
            if let fetched = try? await InnerTubeClient.shared.fetchAlbum(browseId: browseId) {
                self.album = fetched
                self.enrichment = await AppleCatalogueClient().enrichAlbum(title: fetched.title, artist: fetched.artistName)
            }
        }
    }
}

// MARK: - Artist Detail Screen (Zenith 18.jpg)

public struct ArtistDetailScreen: View {
    let browseId: String
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    let onOpenAlbum: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var artist: Artist?

    public init(
        browseId: String,
        coordinator: PlaybackCoordinator,
        settings: AppSettings,
        onOpenAlbum: @escaping (String) -> Void
    ) {
        self.browseId = browseId
        self.coordinator = coordinator
        self.settings = settings
        self.onOpenAlbum = onOpenAlbum
    }

    public var body: some View {
        ZStack {
            RocklyFlowBackdrop(artworkURL: artist?.bannerURL ?? artist?.artworkURL, settings: settings)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // Hero Photo + Wordmark Signature
                    ZStack(alignment: .bottom) {
                        ZenithArtworkView(url: artist?.bannerURL ?? artist?.artworkURL, cornerRadius: 0)
                            .frame(height: 360)
                            .clipped()
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.45), .black.opacity(0.9)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        VStack(spacing: 6) {
                            Text((artist?.name ?? "ARTIST").uppercased())
                                .font(.system(size: 38, weight: .black))
                                .tracking(4)
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            if let name = artist?.name {
                                Text("Signed by \(name)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.62))
                            }
                            HStack(spacing: 18) {
                                Button {
                                    if !coordinator.shuffleEnabled { coordinator.toggleShuffle() }
                                    if let t = artist?.topSongs.randomElement() {
                                        coordinator.playTrack(t, in: artist?.topSongs, contextLabel: artist?.name)
                                    }
                                } label: {
                                    Image(systemName: "shuffle")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 48, height: 48)
                                        .zenithGlass(in: Circle(), settings: settings)
                                }
                                Button {
                                    if let t = artist?.topSongs.first {
                                        coordinator.playTrack(t, in: artist?.topSongs, contextLabel: artist?.name)
                                    }
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.title2.weight(.bold))
                                        .foregroundStyle(.black)
                                        .frame(width: 60, height: 60)
                                        .background(Color.white, in: Circle())
                                }
                                Button {} label: {
                                    Image(systemName: "star")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 48, height: 48)
                                        .zenithGlass(in: Circle(), settings: settings)
                                }
                            }
                            .padding(.top, 10)
                        }
                        .padding(.bottom, 18)
                    }

                    // Recent Album Spotlight Glass Card
                    if let recent = artist?.recentAlbum {
                        Button { onOpenAlbum(recent.id) } label: {
                            HStack(spacing: 14) {
                                ZenithArtworkView(url: recent.artworkURL, cornerRadius: 12)
                                    .frame(width: 68, height: 68)
                                VStack(alignment: .leading, spacing: 3) {
                                    if let yr = recent.year {
                                        Text("\(yr)")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white.opacity(0.65))
                                    }
                                    Text(recent.title)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text("Recent Album")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                Spacer()
                                Image(systemName: "plus")
                                    .font(.body.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .zenithGlass(in: Circle(), settings: settings)
                            }
                            .padding(14)
                            .zenithGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), settings: settings)
                            .padding(.horizontal, ZenithMetrics.pageGutter)
                        }
                        .buttonStyle(.plain)
                    }

                    // Top Songs List
                    if let songs = artist?.topSongs, !songs.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Top songs")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, ZenithMetrics.pageGutter)
                            ForEach(songs) { track in
                                Button {
                                    coordinator.playTrack(track, in: songs, contextLabel: artist?.name)
                                } label: {
                                    HStack(spacing: 12) {
                                        ZenithArtworkView(url: track.artworkURL, cornerRadius: 8)
                                            .frame(width: 48, height: 48)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(track.artistName)
                                                .font(.caption)
                                                .foregroundStyle(Color.zenithSecondaryText)
                                        }
                                        Spacer()
                                        Image(systemName: "ellipsis")
                                            .rotationEffect(.degrees(90))
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                    .padding(.horizontal, ZenithMetrics.pageGutter)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Color.clear.frame(height: 150)
                }
            }
            .ignoresSafeArea(edges: .top)

            // Floating Glass Header
            VStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .zenithGlass(in: Circle(), settings: settings)
                    }
                    Spacer()
                    HStack(spacing: 10) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "person.crop.circle")
                            .font(.title3)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .zenithGlass(in: Capsule(), settings: settings)
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
                .padding(.top, 10)
                Spacer()
            }
        }
        .zenithHideNavigationBar()
        .task {
            if let fetched = try? await InnerTubeClient.shared.fetchArtist(browseId: browseId) {
                self.artist = fetched
            }
        }
    }
}
