import SwiftUI

// The Playlist or History as a poster grid, filtered from the footer.
struct LibraryView: View {
    let list: ListState
    var filter: MediaType?
    var favoritesOnly = false
    @EnvironmentObject private var store: LibraryStore

    @AppStorage(DisplaySettings.showStreamingProvidersKey) private var showStreamingProviders = false
    @AppStorage(DisplaySettings.showGamePricesKey) private var showGamePrices = false
    @State private var steamPrices: [Int: GamePrice] = [:]

    private var isPlaylist: Bool { list == .playlist && !favoritesOnly }
    private var showsPrices: Bool { showGamePrices && isPlaylist && !store.enabledPlatforms.isDisjoint(with: [.steam, .iOS]) }
    private var showsSteam: Bool { showsPrices && store.enabledPlatforms.contains(.steam) }

    private var pricedGames: [SyncedItem] {
        showsPrices ? items.filter { $0.key.type == .game } : []
    }

    private var title: String { favoritesOnly ? "Favorites" : list == .playlist ? "Playlist" : "History" }

    private var items: [SyncedItem] {
        let all = store.entries(list, type: filter)
        return favoritesOnly ? all.filter(\.isFavorite) : all
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if items.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10, alignment: .top)], spacing: 14) {
                        ForEach(items, id: \.key) { item in
                            let media = store.media(for: item)
                            PosterCard(item: item, media: media, showsUpcoming: list == .playlist,
                                       singleLineTitle: isPlaylist && (showStreamingProviders || showGamePrices),
                                       showProviders: isPlaylist && showStreamingProviders && item.key.type != .game,
                                       showPrice: showsPrices && item.key.type == .game,
                                       steamPrice: showsSteam ? LibraryRules.steamAppID(media).flatMap { steamPrices[$0] } : nil)
                        }
                    }
                }
                if store.sync.status.hasPrefix("Sync failed") {
                    Text(store.sync.status).font(.footnote).foregroundStyle(Color.voidSilver)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .task(id: PriceRequest(keys: pricedGames.map(\.key), steam: showsSteam)) { await loadPrices() }
        .refreshable {
            await store.refresh()
            await loadPrices()
        }
        .navigationTitle(title)
    }

    private struct PriceRequest: Equatable {
        let keys: [MediaKey]
        let steam: Bool
    }

    // Batch Steam IDs across the grid. Apple lookups run only for visible cards.
    private func loadPrices() async {
        let games = pricedGames
        guard !games.isEmpty else { return }
        await store.fillMissingGameDetails(games)
        guard showsSteam, !Task.isCancelled else { return }
        let ids = games.compactMap { LibraryRules.steamAppID(store.media(for: $0)) }
        let found = (try? await store.prices.steamPrices(ids)) ?? []
        guard !Task.isCancelled else { return }
        steamPrices = Dictionary(found.map { ($0.steamAppId, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: list == .playlist ? "sparkles.tv" : "clock")
                .font(.largeTitle).foregroundStyle(Color.voidSilver.opacity(0.6))
            Text(list == .playlist ? "Nothing on your Playlist" : favoritesOnly ? "No Favorites" : "Nothing in History")
                .font(.headline)
            Text(list == .playlist
                 ? "Search for movies, shows and games to add them."
                 : favoritesOnly ? "Favorites from History show up here." : "Things you mark played show up here.")
                .font(.subheadline).foregroundStyle(Color.voidSilver).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }
}

struct PosterCard: View {
    let item: SyncedItem
    let media: Media
    var showsUpcoming = false
    var singleLineTitle = false
    var showProviders = false
    var showPrice = false
    var steamPrice: GamePrice?
    @State private var providers: [WatchProvider] = []
    @State private var listing: AppStoreGame?

    private var query: AppStoreQuery? { showPrice && store.enabledPlatforms.contains(.iOS) ? AppStoreQuery(media) : nil }
    private var price: String? {
        showPrice ? LibraryRules.playlistPrice(steam: steamPrice, apple: query == nil ? nil : listing) : nil
    }

    @EnvironmentObject private var store: LibraryStore
    @AppStorage(DisplaySettings.showTitlesKey) private var showTitles = DisplaySettings.showTitlesDefault

    private var providerNames: String? {
        guard showProviders, !providers.isEmpty else { return nil }
        return providers.map(\.providerName).joined(separator: ", ")
    }

    // How long until a show's next episode ("In 5 days"), or until a movie or game
    // comes out; only within the 30 days that also move it to the top of the Playlist.
    private var badge: String? {
        guard showsUpcoming else { return nil }
        let window = LibraryRules.releasePriorityWindowDays
        if item.key.type == .tv, let days = DateText.days(until: media.nextEpisodeToAir?.airDate), (-3...window).contains(days) {
            return DateText.countdown(days)
        }
        if item.key.type != .tv, let days = DateText.days(until: media.releaseDate), (1...window).contains(days) {
            return DateText.countdown(days)
        }
        return nil
    }

    var body: some View {
        MediaLink(media: media) {
            VStack(alignment: .leading, spacing: 6) {
                PosterImage(path: media.posterPath ?? item.image, saved: true)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(item.isPinned ? Color.voidCyan : item.list == .history && item.isFavorite ? Color.pink : Color.voidBorder, lineWidth: item.isPinned ? 2.5 : 1))
                    .overlay(alignment: .bottomLeading) {
                        if let badge {
                            Text(badge.uppercased())
                                .font(.voidLabel)
                                .padding(.horizontal, 6).padding(.vertical, 4)
                                .foregroundStyle(Color.voidOnAccent)
                                .background(Color.voidCyan, in: RoundedRectangle(cornerRadius: 6))
                                .padding(6)
                        }
                    }
                if showTitles {
                    Text(media.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(singleLineTitle ? 1 : 2)
                        .foregroundStyle(.primary)
                }
                if showProviders && !providers.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(providers) { ProviderLogo(provider: $0, size: 22) }
                    }
                }
                if let price {
                    Text(price)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.voidCyan)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .buttonStyle(.plain)
        .task(id: showProviders ? item.key : nil) {
            providers = []
            guard showProviders else { return }
            let logos = await store.playlistProviders(for: item.key)
            if !Task.isCancelled { providers = logos }
        }
        .task(id: query) {
            listing = nil
            guard let query else { return }
            let result = await store.appStoreListing(query)
            if !Task.isCancelled { listing = result }
        }
        .contextMenu { LibraryActions(media: media) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([media.title, item.isPinned ? "pinned" : nil, item.isFavorite ? "favorite" : nil, badge, price, providerNames]
            .compactMap { $0 }.joined(separator: ", "))
    }

}

// The same actions in context menus and on the details screen.
struct LibraryActions: View {
    let media: Media
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        let item = store.item(media.key)
        Button { store.togglePlaylist(media) } label: {
            item?.list == .playlist
                ? Label("Remove from Playlist", systemImage: "minus.circle")
                : Label("Add to Playlist", systemImage: "plus.circle")
        }
        Button { store.toggleHistory(media) } label: {
            item?.list == .history
                ? Label("Remove from History", systemImage: "arrow.uturn.backward.circle")
                : Label("Mark Played", systemImage: "checkmark.circle")
        }
        if item?.list == .history || item?.isFavorite == true {
            Button { store.toggleFavorite(media.key) } label: {
                item?.isFavorite == true
                    ? Label("Remove Favorite", systemImage: "heart.slash")
                    : Label("Favorite", systemImage: "heart")
            }
        }
        if let item, item.list == .playlist {
            Button { store.togglePin(media.key) } label: {
                item.isPinned
                    ? Label("Unpin", systemImage: "pin.slash")
                    : Label("Pin to Top", systemImage: "pin")
            }
        }
    }
}
