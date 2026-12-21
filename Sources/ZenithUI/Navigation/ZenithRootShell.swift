import SwiftData
import SwiftUI
import ZenithAudioEngine
import ZenithCore

public enum ZenithTab: String, CaseIterable, Identifiable {
    case home
    case new
    case together
    case library
    case search

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .new: return "New"
        case .together: return "Together"
        case .library: return "Library"
        case .search: return "Search"
        }
    }

    public var iconName: String {
        switch self {
        case .home: return "house.fill"
        case .new: return "square.grid.2x2.fill"
        case .together: return "person.3.fill"
        case .library: return "music.note.list"
        case .search: return "magnifyingglass"
        }
    }
}

/// Root navigation shell mirroring Zenith v16.3.5 screenshots:
/// - Floating horizontal Liquid Glass 4-tab pill (Home, New, Together, Library)
/// - Detached circular Search glass button that morphs into a wide translucent search bar
/// - Docked floating Mini-Player capsule expanding smoothly into Full-Screen Now Playing
public struct ZenithRootShell: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    @Environment(\.modelContext) private var modelContext
    @Query private var likedEntities: [LikedTrackEntity]

    @State private var activeTab: ZenithTab = .home
    @State private var searchText = ""
    @State private var isPlayerExpanded = false
    @State private var showSettings = false
    @State private var path = NavigationPath()
    @Namespace private var artworkNamespace

    public init(coordinator: PlaybackCoordinator, settings: AppSettings) {
        self.coordinator = coordinator
        self.settings = settings
    }

    private enum Route: Hashable {
        case album(String)
        case artist(String)
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            NavigationStack(path: $path) {
                Group {
                    switch activeTab {
                    case .home:
                        HomeScreen(
                            coordinator: coordinator,
                            settings: settings,
                            onOpenAlbum: { path.append(Route.album($0)) },
                            onOpenArtist: { path.append(Route.artist($0)) },
                            onOpenSettings: { showSettings = true }
                        )
                    case .new:
                        NewExploreScreen(
                            coordinator: coordinator,
                            settings: settings,
                            onOpenAlbum: { path.append(Route.album($0)) }
                        )
                    case .together:
                        ListenTogetherScreen(settings: settings)
                    case .library:
                        LibraryScreen(coordinator: coordinator, settings: settings)
                    case .search:
                        SearchMoodsScreen(
                            coordinator: coordinator,
                            settings: settings,
                            searchText: $searchText,
                            onOpenSettings: { showSettings = true }
                        )
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .album(let id):
                        AlbumDetailScreen(browseId: id, coordinator: coordinator, settings: settings)
                    case .artist(let id):
                        ArtistDetailScreen(browseId: id, coordinator: coordinator, settings: settings) { albumId in
                            path.append(Route.album(albumId))
                        }
                    }
                }
            }

            // Floating Mini-Player + Morphing Liquid Glass Navigation Bar
            if !isPlayerExpanded {
                VStack(spacing: 10) {
                    if coordinator.currentTrack != nil {
                        MiniPlayerCapsule(
                            coordinator: coordinator,
                            settings: settings,
                            artworkNamespace: artworkNamespace
                        ) {
                            withAnimation(.spring(response: 0.48, dampingFraction: 0.84)) {
                                isPlayerExpanded = true
                            }
                        }
                    }

                    bottomFloatingNavigation
                }
                .padding(.horizontal, ZenithMetrics.barGutter)
                .padding(.bottom, 6)
            }

            // Full-Screen Now Playing Overlay
            if isPlayerExpanded {
                FullScreenPlayerView(
                    coordinator: coordinator,
                    settings: settings,
                    artworkNamespace: artworkNamespace,
                    isLiked: isCurrentTrackLiked,
                    onToggleLike: toggleLikeCurrentTrack
                ) {
                    withAnimation(.spring(response: 0.44, dampingFraction: 0.86)) {
                        isPlayerExpanded = false
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(10)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsSheet(coordinator: coordinator, settings: settings)
        }
    }

    @ViewBuilder
    private var bottomFloatingNavigation: some View {
        ZenithGlassContainer(spacing: 10) {
            if activeTab == .search {
                // Morph State: Collapsed circular Home button + wide Search pill
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                            activeTab = .home
                            searchText = ""
                        }
                    } label: {
                        Image(systemName: "house.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: ZenithMetrics.tabBarHeight, height: ZenithMetrics.tabBarHeight)
                            .zenithGlass(in: Circle(), settings: settings)
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.white.opacity(0.68))
                        TextField("Artists, Songs, Lyrics...", text: $searchText)
                            .foregroundStyle(.white)
                            .tint(settings.accentColorChoice.color)
                            .submitLabel(.search)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        } else {
                            Image(systemName: "globe")
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: ZenithMetrics.tabBarHeight)
                    .zenithGlass(in: Capsule(), settings: settings)
                }
            } else {
                // Default Home State: 4-tab pill + detached circular Search button
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        ForEach([ZenithTab.home, .new, .together, .library]) { tab in
                            let selected = (activeTab == tab)
                            Button {
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                                    activeTab = tab
                                }
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: tab.iconName)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(selected ? settings.accentColorChoice.color : .white.opacity(0.85))
                                    Text(tab.title)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(selected ? settings.accentColorChoice.color : .white.opacity(0.75))
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: ZenithMetrics.tabBarHeight - 10)
                                .background {
                                    if selected {
                                        Capsule()
                                            .fill(settings.accentColorChoice.color.opacity(0.20))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                    .frame(height: ZenithMetrics.tabBarHeight)
                    .zenithGlass(in: Capsule(), settings: settings)

                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                            activeTab = .search
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: ZenithMetrics.tabBarHeight, height: ZenithMetrics.tabBarHeight)
                            .zenithGlass(in: Circle(), settings: settings)
                    }
                }
            }
        }
    }

    private var isCurrentTrackLiked: Bool {
        guard let id = coordinator.currentTrack?.id else { return false }
        return likedEntities.contains { $0.trackId == id }
    }

    private func toggleLikeCurrentTrack() {
        guard let track = coordinator.currentTrack else { return }
        if let existing = likedEntities.first(where: { $0.trackId == track.id }) {
            modelContext.delete(existing)
        } else {
            modelContext.insert(LikedTrackEntity(from: track))
        }
        try? modelContext.save()
    }
}
