import SwiftUI
import ZenithAudioEngine
import ZenithCore
import ZenithInnerTube

// MARK: - Home Screen (Zenith screenshot-4.jpg)

public struct HomeScreen: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    let onOpenAlbum: (String) -> Void
    let onOpenArtist: (String) -> Void
    let onOpenSettings: () -> Void

    @State private var sections: [HomeSection] = []
    @State private var isLoading = false

    public init(
        coordinator: PlaybackCoordinator,
        settings: AppSettings,
        onOpenAlbum: @escaping (String) -> Void,
        onOpenArtist: @escaping (String) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.onOpenAlbum = onOpenAlbum
        self.onOpenArtist = onOpenArtist
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 26) {
                // Header
                HStack {
                    Text("Home")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button(action: onOpenSettings) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
                .padding(.top, 12)

                Rectangle()
                    .fill(Color.zenithHairline)
                    .frame(height: 0.7)
                    .padding(.horizontal, ZenithMetrics.pageGutter)

                if isLoading && sections.isEmpty {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                } else {
                    ForEach(sections) { section in
                        sectionView(section)
                    }
                }

                Color.clear.frame(height: 150)
            }
        }
        .background(Color.zenithBackground.ignoresSafeArea())
        .refreshable { await loadHome() }
        .task {
            if sections.isEmpty {
                await loadHome()
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ section: HomeSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(section.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, ZenithMetrics.pageGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(section.items) { item in
                        if section.style == .topPicksTall {
                            TopPickTallCard(item: item) { handleTap(item, context: section.title) }
                        } else {
                            SquareBrowseCard(item: item) { handleTap(item, context: section.title) }
                        }
                    }
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
            }
        }
    }

    private func handleTap(_ item: BrowseItem, context: String) {
        if let videoId = item.videoId {
            coordinator.playTrack(
                Track(id: videoId, title: item.title, artistName: item.subtitle, artworkURL: item.artworkURL),
                contextLabel: context
            )
        } else if item.kind == .album, let bid = item.browseId {
            onOpenAlbum(bid)
        } else if item.kind == .artist, let bid = item.browseId {
            onOpenArtist(bid)
        }
    }

    private func loadHome() async {
        isLoading = true
        defer { isLoading = false }
        if let cached = await DiskCacheManager.shared.loadBrowseJSON([HomeSection].self, key: "home") {
            self.sections = cached
        }
        if let fetched = try? await InnerTubeClient.shared.fetchHome(), !fetched.isEmpty {
            self.sections = fetched
            await DiskCacheManager.shared.storeBrowseJSON(fetched, key: "home")
        } else if sections.isEmpty {
            self.sections = Self.defaultShowcaseSections
        }
    }

    private static let defaultShowcaseSections: [HomeSection] = [
        HomeSection(
            id: "demo_top_picks",
            title: "Top Picks for You",
            style: .topPicksTall,
            items: [
                BrowseItem(id: "d1", kind: .album, title: "Spatial & Hi-Res Picks", subtitle: "Dolby Atmos • 2026", eyebrow: "Made for You", browseId: nil, badge: .dolbyAtmos),
                BrowseItem(id: "d2", kind: .playlist, title: "New Releases Mix", subtitle: "Fresh picks updated weekly", eyebrow: "Just Dropped", browseId: nil, badge: .hiResLossless),
                BrowseItem(id: "d3", kind: .mix, title: "Heavy Rotation", subtitle: "Your most played tracks", eyebrow: "Replay", browseId: nil, badge: .lossless),
            ]
        ),
        HomeSection(
            id: "demo_quick",
            title: "Quick picks",
            style: .quickPicks,
            items: [
                BrowseItem(id: "q1", kind: .mix, title: "Your Essentials", subtitle: "Apple Music-style mix"),
                BrowseItem(id: "q2", kind: .mix, title: "Late Night Chill", subtitle: "Ambient & Lo-Fi"),
                BrowseItem(id: "q3", kind: .mix, title: "Acoustic Mornings", subtitle: "Unplugged favourites"),
            ]
        ),
    ]
}

private struct TopPickTallCard: View {
    let item: BrowseItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .bottomLeading) {
                if let url = item.artworkURL {
                    ZenithArtworkView(url: url, cornerRadius: ZenithMetrics.cardRadiusLarge)
                        .frame(width: 230, height: 290)
                } else {
                    LinearGradient(
                        colors: [Color(zenithHex: "#2B4C7E"), Color(zenithHex: "#0B132B")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: 230, height: 290)
                    .clipShape(RoundedRectangle(cornerRadius: ZenithMetrics.cardRadiusLarge, style: .continuous))
                }
                LinearGradient(
                    colors: [.clear, .black.opacity(0.35), .black.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: ZenithMetrics.cardRadiusLarge, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    if let eyebrow = item.eyebrow {
                        Text(eyebrow.uppercased())
                            .font(.caption2.weight(.bold))
                            .tracking(0.8)
                            .foregroundStyle(.white.opacity(0.76))
                    }
                    Text(item.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                .padding(16)
            }
            .frame(width: 230, height: 290)
        }
        .buttonStyle(.plain)
    }
}

private struct SquareBrowseCard: View {
    let item: BrowseItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZenithArtworkView(url: item.artworkURL, cornerRadius: ZenithMetrics.cardRadiusMedium)
                    .frame(width: 158, height: 158)
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.zenithSecondaryText)
                    .lineLimit(1)
            }
            .frame(width: 158, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - New / Explore Screen

public struct NewExploreScreen: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    let onOpenAlbum: (String) -> Void

    @State private var sections: [HomeSection] = []

    public init(coordinator: PlaybackCoordinator, settings: AppSettings, onOpenAlbum: @escaping (String) -> Void) {
        self.coordinator = coordinator
        self.settings = settings
        self.onOpenAlbum = onOpenAlbum
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                Text("New")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, ZenithMetrics.pageGutter)
                    .padding(.top, 12)

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(section.title)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, ZenithMetrics.pageGutter)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(section.items) { item in
                                    SquareBrowseCard(item: item) {
                                        if let vid = item.videoId {
                                            coordinator.playTrack(Track(id: vid, title: item.title, artistName: item.subtitle, artworkURL: item.artworkURL), contextLabel: section.title)
                                        } else if item.kind == .album, let bid = item.browseId {
                                            onOpenAlbum(bid)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, ZenithMetrics.pageGutter)
                        }
                    }
                }
                if sections.isEmpty {
                    Text("Pull to load new releases and charts from YouTube Music.")
                        .font(.subheadline)
                        .foregroundStyle(Color.zenithSecondaryText)
                        .padding(.horizontal, ZenithMetrics.pageGutter)
                }
                Color.clear.frame(height: 150)
            }
        }
        .background(Color.zenithBackground.ignoresSafeArea())
        .refreshable {
            if let fetched = try? await InnerTubeClient.shared.fetchExplore() {
                sections = fetched
            }
        }
        .task {
            if sections.isEmpty, let fetched = try? await InnerTubeClient.shared.fetchExplore() {
                sections = fetched
            }
        }
    }
}

// MARK: - Search & 2-Column Moods/Genres Screen (Zenith screenshot-3.jpg)

public struct SearchMoodsScreen: View {
    @Bindable var coordinator: PlaybackCoordinator
    @Bindable var settings: AppSettings
    @Binding var searchText: String
    let onOpenSettings: () -> Void

    @State private var results: [Track] = []
    @State private var moods: [MoodCategory] = Self.defaultMoods
    @State private var isSearching = false

    public init(
        coordinator: PlaybackCoordinator,
        settings: AppSettings,
        searchText: Binding<String>,
        onOpenSettings: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self._searchText = searchText
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Search")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button(action: onOpenSettings) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, ZenithMetrics.pageGutter)
                .padding(.top, 12)

                if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(moods) { mood in
                            Button {
                                searchText = mood.title
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [Color(zenithHex: mood.tintHex).opacity(0.82), Color(white: 0.09)],
                                                startPoint: .topTrailing,
                                                endPoint: .bottomLeading
                                            )
                                        )
                                    Text(mood.title.uppercased())
                                        .font(.system(size: 30, weight: .black))
                                        .foregroundStyle(.white.opacity(0.08))
                                        .lineLimit(1)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                    Text(mood.title)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(14)
                                }
                                .frame(height: 104)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, ZenithMetrics.pageGutter)
                } else if isSearching {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(results) { track in
                            Button {
                                coordinator.playTrack(track, in: results, contextLabel: "Search")
                            } label: {
                                HStack(spacing: 12) {
                                    ZenithArtworkView(url: track.artworkURL, cornerRadius: 8)
                                        .frame(width: 52, height: 52)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(track.title)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text("\(track.artistName) • \(track.durationFormatted)")
                                            .font(.caption)
                                            .foregroundStyle(Color.zenithSecondaryText)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                .padding(.horizontal, ZenithMetrics.pageGutter)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Color.clear.frame(height: 150)
            }
        }
        .background(Color.zenithBackground.ignoresSafeArea())
        .task(id: searchText) {
            let trimmed = searchText.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else {
                results = []
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            isSearching = true
            defer { isSearching = false }
            if let found = try? await InnerTubeClient.shared.searchSongs(query: trimmed) {
                results = found
            }
        }
        .task {
            if let fetched = try? await InnerTubeClient.shared.fetchMoodsAndGenres(), !fetched.isEmpty {
                moods = fetched
            }
        }
    }

    private static let defaultMoods: [MoodCategory] = [
        MoodCategory(id: "m1", title: "Chill", params: "chill", tintHex: "#2E86AB"),
        MoodCategory(id: "m2", title: "Commute", params: "commute", tintHex: "#4E5D6C"),
        MoodCategory(id: "m3", title: "Energize", params: "energize", tintHex: "#D95D39"),
        MoodCategory(id: "m4", title: "Feel good", params: "feelgood", tintHex: "#F0A202"),
        MoodCategory(id: "m5", title: "Focus", params: "focus", tintHex: "#3D5A80"),
        MoodCategory(id: "m6", title: "Gaming", params: "gaming", tintHex: "#6D597A"),
        MoodCategory(id: "m7", title: "Party", params: "party", tintHex: "#E63946"),
        MoodCategory(id: "m8", title: "Romance", params: "romance", tintHex: "#C9184A"),
        MoodCategory(id: "m9", title: "Sad", params: "sad", tintHex: "#2B2D42"),
        MoodCategory(id: "m10", title: "Sleep", params: "sleep", tintHex: "#1B263B"),
    ]
}
