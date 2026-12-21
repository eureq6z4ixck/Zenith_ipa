import SwiftData
import SwiftUI
import ZenithAudioEngine
import ZenithCore
import ZenithInnerTube

// MARK: - Library Screen

public struct LibraryScreen: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    @Query(sort: \LikedTrackEntity.likedAt, order: .reverse) private var likedTracks: [LikedTrackEntity]
    @Query(sort: \DownloadedTrackEntity.downloadedAt, order: .reverse) private var downloads: [DownloadedTrackEntity]
    @Query(sort: \PlayHistoryEntity.playedAt, order: .reverse) private var history: [PlayHistoryEntity]

    @State private var showSpotifyImport = false
    @State private var spotifyURL = ""
    @State private var importStatus: String?

    public init(coordinator: PlaybackCoordinator, settings: AppSettings) {
        self.coordinator = coordinator
        self.settings = settings
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Library")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button { showSpotifyImport = true } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .zenithGlass(in: Circle(), settings: settings)
                    }
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
                .padding(.top, 12)

                // Apple Music-style Liked Music Hero Card
                HStack(spacing: 16) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [settings.accentColorChoice.color, Color(zenithHex: "#1A1A2E")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 78, height: 78)
                        .overlay {
                            Image(systemName: "star.fill")
                                .font(.title)
                                .foregroundStyle(.white)
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Liked Music")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                        Text("\(likedTracks.count) songs")
                            .font(.subheadline)
                            .foregroundStyle(Color.zenithSecondaryText)
                    }
                    Spacer()
                    Button {
                        let mapped = likedTracks.map { $0.toTrack() }
                        if let first = mapped.first {
                            coordinator.playTrack(first, in: mapped, contextLabel: "Liked Music")
                        }
                    } label: {
                        Image(systemName: "play.fill")
                            .foregroundStyle(.black)
                            .frame(width: 40, height: 40)
                            .background(Color.white, in: Circle())
                    }
                }
                .padding(16)
                .zenithGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), settings: settings)
                .padding(.horizontal, ZenithMetrics.pageGutter)

                // Offline Downloads Section
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Downloaded", systemImage: "arrow.down.circle.fill")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(downloads.count)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Color.zenithSecondaryText)
                    }
                    .padding(.horizontal, ZenithMetrics.pageGutter)

                    if downloads.isEmpty {
                        Text("Downloaded FLAC, Dolby Atmos & offline songs appear here.")
                            .font(.caption)
                            .foregroundStyle(Color.zenithSecondaryText)
                            .padding(.horizontal, ZenithMetrics.pageGutter)
                    } else {
                        ForEach(downloads, id: \.trackId) { item in
                            Button {
                                coordinator.playTrack(
                                    Track(id: item.trackId, title: item.title, artistName: item.artistName, albumTitle: item.albumTitle, durationMs: item.durationMs),
                                    contextLabel: "Downloads"
                                )
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                        Text(item.artistName)
                                            .font(.caption)
                                            .foregroundStyle(Color.zenithSecondaryText)
                                    }
                                    Spacer()
                                    QualityBadgeChip(tier: item.qualityTier)
                                }
                                .padding(.horizontal, ZenithMetrics.pageGutter)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Zenith Replay Summary Card
                VStack(alignment: .leading, spacing: 8) {
                    Label("Replay Summary", systemImage: "chart.bar.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    let minutes = Int(history.reduce(Int64(0)) { $0 + $1.playedMs } / 60_000)
                    Text("\(minutes) minutes listened • \(history.count) plays")
                        .font(.subheadline)
                        .foregroundStyle(Color.zenithSecondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .zenithGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), settings: settings)
                .padding(.horizontal, ZenithMetrics.pageGutter)

                Color.clear.frame(height: 150)
            }
        }
        .background(Color.zenithBackground.ignoresSafeArea())
        .sheet(isPresented: $showSpotifyImport) {
            NavigationStack {
                Form {
                    Section("Spotify Playlist URL") {
                        TextField("https://open.spotify.com/playlist/...", text: $spotifyURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if let importStatus {
                        Section { Text(importStatus).font(.caption) }
                    }
                    Button("Import & Match on YouTube Music") {
                        Task {
                            importStatus = "Fetching playlist..."
                            do {
                                let importer = SpotifyImporter()
                                let candidates = try await importer.fetchPlaylistCandidates(playlistURL: spotifyURL)
                                importStatus = "Found \(candidates.count) tracks. Matching..."
                                var matched = 0
                                for c in candidates.prefix(25) {
                                    if let t = await importer.matchOnYouTubeMusic(c) {
                                        coordinator.addToQueue(t)
                                        matched += 1
                                    }
                                }
                                importStatus = "Added \(matched) matched tracks to Queue."
                            } catch {
                                importStatus = "Import failed: \(error.localizedDescription)"
                            }
                        }
                    }
                }
                .navigationTitle("Import Spotify")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { showSpotifyImport = false } }
                }
            }
        }
    }
}

// MARK: - Listen Together Screen ("Together" tab)

public struct ListenTogetherScreen: View {
    @Bindable var settings: AppSettings
    @State private var client = ListenTogetherClient()
    @State private var roomCode = ""
    @State private var displayName = "iPhone"

    public init(settings: AppSettings) {
        self.settings = settings
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                Text("Together")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, ZenithMetrics.pageGutter)
                    .padding(.top, 12)

                VStack(alignment: .leading, spacing: 14) {
                    Text("Listen in sync with friends")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    TextField("Party server URL (wss://...)", text: $settings.listenTogetherServerURL)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Room code", text: $roomCode)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.characters)
                    TextField("Your name", text: $displayName)
                        .textFieldStyle(.roundedBorder)

                    HStack(spacing: 12) {
                        Button {
                            if client.isConnected {
                                client.disconnect()
                            } else {
                                let code = roomCode.isEmpty ? String(Int.random(in: 100000...999999)) : roomCode
                                roomCode = code
                                client.connect(serverURLString: settings.listenTogetherServerURL, roomCode: code, displayName: displayName)
                            }
                        } label: {
                            Text(client.isConnected ? "Leave Party" : "Join / Host Party")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Color.white, in: Capsule())
                        }
                    }

                    if let err = client.lastError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if client.isConnected {
                        Text("Connected to room \(client.roomCode ?? "") • \(client.members.count) listener(s)")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                .padding(18)
                .zenithGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), settings: settings)
                .padding(.horizontal, ZenithMetrics.pageGutter)

                Color.clear.frame(height: 150)
            }
        }
        .background(Color.zenithBackground.ignoresSafeArea())
    }
}
