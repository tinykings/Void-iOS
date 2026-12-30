import SwiftUI

// Movies and shows from TMDB and games from IGDB, ranked together. Before you type,
// this week's trending movies, shows and games, with popular ones coming in the next
// month mixed in (LibraryRules.mixTrending), as on the website's Trending tab.
struct SearchView: View {
    var fullScreen = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LibraryStore
    @State private var selection: Media?
    @State private var query = ""
    @State private var results: [Media] = []
    @State private var trending: [Media] = []
    @State private var loading = false
    @State private var message: String?

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var shown: [Media] {
        (trimmed.isEmpty ? trending : results).filter {
            store.enabledTypes.contains($0.mediaType) && $0.matchesPlatforms(store.enabledPlatforms)
        }
    }

    var body: some View {
        MediaBrowser(selection: $selection, pushWhenCompact: true) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if trimmed.isEmpty && !shown.isEmpty {
                        Text("TRENDING THIS WEEK").font(.voidLabel).tracking(1.3).foregroundStyle(Color.voidSilver)
                    }
                    if let message {
                        Text(message).font(.subheadline).foregroundStyle(Color.voidSilver)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10, alignment: .top)], spacing: 14) {
                        ForEach(shown, id: \.key) { media in
                            SearchResultCard(media: media, daysUntilRelease: daysUntilRelease(media))
                        }
                    }
                    if loading { ProgressView().frame(maxWidth: .infinity).padding() }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .navigationTitle("Search")
            .toolbar {
                if fullScreen {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close search", systemImage: "xmark") { dismiss() }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: store.enabledTypes.contains(.game) ? "Movies, shows and games" : "Movies and shows")
            .autocorrectionDisabled()
            .voidScreen()
            .task(id: trimmed) { await search(trimmed) }
            .task { await loadTrending() }
        }
        .presentationDragIndicator(fullScreen ? .hidden : .visible)
    }

    // Days until a trending title comes out, if it isn't out yet. Not for search results.
    private func daysUntilRelease(_ media: Media) -> Int? {
        guard trimmed.isEmpty, let days = DateText.days(until: media.releaseDate), days > 0 else { return nil }
        return days
    }

    // Each source on its own: whichever load, show.
    @MainActor private func loadTrending() async {
        let types = store.enabledTypes
        guard trending.isEmpty, !types.isEmpty else { return }
        let api = store.api
        let video = types.contains(.movie) || types.contains(.tv)
        async let titles = Self.load(video) { try await api.trending() }
        let wantsGames = types.contains(.game) && !store.enabledPlatforms.isEmpty
        async let games = Self.load(wantsGames) { try await api.trendingGames() }
        async let movies = Self.load(types.contains(.movie)) { try await api.upcoming(.movie) }
        async let shows = Self.load(types.contains(.tv)) { try await api.upcoming(.tv) }
        async let upcomingGames = Self.load(wantsGames) { try await api.upcomingGames() }
        trending = LibraryRules.mixTrending(titles: await titles, games: await games, upcomingMovies: await movies,
                                            upcomingShows: await shows, upcomingGames: await upcomingGames)
    }

    private static func load(_ wanted: Bool, _ body: @Sendable () async throws -> [Media]) async -> [Media] {
        guard wanted else { return [] }
        return (try? await body()) ?? []
    }

    @MainActor private func search(_ text: String) async {
        message = nil
        guard !text.isEmpty else {
            results = []
            loading = false
            return
        }
        // Wait for typing to pause; a new keystroke cancels this task.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        loading = true
        defer { loading = false }
        let api = store.api
        let wantsVideo = store.enabledTypes.contains(.movie) || store.enabledTypes.contains(.tv)
        let wantsGames = store.enabledTypes.contains(.game) && !store.enabledPlatforms.isEmpty && text.count >= 2
        async let video: Result<[Media], Error> = wantsVideo ? Self.capture { try await api.search(text) } : .success([])
        async let games: Result<[Media], Error> = wantsGames ? Self.capture { try await api.searchGames(text) } : .success([])
        let (videoResult, gameResult) = await (video, games)
        guard !Task.isCancelled else { return }
        let found = ((try? videoResult.get()) ?? []) + ((try? gameResult.get()) ?? [])
        results = LibraryRules.rankSearchResults(found, query: text)
        if shown.isEmpty {
            if case .failure(let error) = videoResult { message = error.localizedDescription }
            else if case .failure(let error) = gameResult { message = error.localizedDescription }
            else { message = "Nothing found for “\(text)”." }
        }
    }

    private static func capture(_ body: @Sendable () async throws -> [Media]) async -> Result<[Media], Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }
}

struct SearchResultCard: View {
    let media: Media
    // Set for trending titles not out yet: an amber border and a countdown.
    var daysUntilRelease: Int? = nil
    var recommendationSource: String? = nil
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        let item = store.item(media.key)
        let list = item?.list
        let hasStatus = item?.isFavorite == true || list == .playlist || list == .history
        MediaLink(media: media) {
            VStack(alignment: .leading, spacing: 6) {
                PosterImage(path: media.posterPath)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    // Favorite takes priority over list status and the upcoming-release border.
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(
                        item?.isFavorite == true ? Color.pink
                            : list == .playlist ? Color.voidCyan : list == .history ? Color.voidHistory
                            : daysUntilRelease != nil ? Color.voidAmber : Color.voidBorder,
                        lineWidth: !hasStatus && daysUntilRelease != nil ? 2 : 1))

                Text(media.title).font(.caption.weight(.semibold)).lineLimit(2)
                if let recommendationSource {
                    Text(recommendationSource)
                        .font(.voidLabel).foregroundStyle(Color.voidAmber.opacity(0.6))
                }
                Text([media.mediaType.singular, daysUntilRelease.map(DateText.countdown) ?? media.year]
                        .compactMap { $0 }.joined(separator: " · ").uppercased())
                    .font(.voidLabel).foregroundStyle(daysUntilRelease != nil ? Color.voidAmber : Color.voidSilver)
            }
        }
        .buttonStyle(.plain)
        .contextMenu { LibraryActions(media: media) }
        .accessibilityElement(children: .combine)
        .accessibilityValue(item?.isFavorite == true ? "Favorite" : list == .playlist ? "Playlist" : list == .history ? "History" : "")
    }
}
