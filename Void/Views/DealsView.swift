import SwiftUI

// Each enabled storefront gets its own offer, sorted together in USD.
struct DealsView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.openURL) private var openURL
    @State private var offers: [Offer] = []
    @State private var loading = false
    @State private var messages: [String] = []

    private struct Offer: Identifiable {
        let media: Media
        let seller: String
        let label: String
        let amount: Double
        let formatted: String
        let url: URL?
        var id: String { media.key.recordName + "." + seller }
    }

    private struct Request: Equatable {
        let keys: [MediaKey]
        let platforms: Set<GamePlatform>
    }

    private var playlistGames: [SyncedItem] { store.entries(.playlist, type: .game) }
    private var platforms: Set<GamePlatform> { store.enabledPlatforms.intersection([.steam, .iOS]) }
    private var unpriced: [SyncedItem] {
        let priced = Set(offers.map(\.media.key))
        return playlistGames.filter { !priced.contains($0.key) }
    }

    var body: some View {
        List {
            if platforms.isEmpty {
                Text("Enable Steam or iOS in Settings → Game Platforms to see prices.")
                    .listRowBackground(Color.voidSurface)
            } else if playlistGames.isEmpty {
                Text("Add games to your Playlist to see their prices.")
                    .foregroundStyle(Color.voidSilver).listRowBackground(Color.voidSurface)
            }
            ForEach(offers) { offer in
                MediaLink(media: offer.media) {
                    HStack(spacing: 12) {
                        PosterImage(path: offer.media.posterPath, size: "w185")
                            .frame(width: 36, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(offer.media.title).font(.subheadline.weight(.semibold))
                            Text(offer.label).font(.voidLabel).foregroundStyle(Color.voidSilver)
                        }
                        Spacer()
                        Text(offer.formatted).font(.headline).foregroundStyle(Color.voidCyan)
                    }
                }
                .listRowBackground(Color.voidSurface)
                .swipeActions {
                    if let url = offer.url, url.scheme == "https" {
                        Button { openURL(url) } label: { Label(offer.seller, systemImage: "arrow.up.right") }.tint(.voidCyan)
                    }
                }
            }
            if !platforms.isEmpty && !unpriced.isEmpty && !loading {
                Section("No price available") {
                    ForEach(unpriced, id: \.key) { item in
                        MediaLink(media: store.media(for: item)) { Text(item.title) }
                            .listRowBackground(Color.voidSurface)
                    }
                }
            }
            if loading { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            ForEach(messages, id: \.self) { message in
                Text(message).font(.footnote).foregroundStyle(Color.voidSilver).listRowBackground(Color.clear)
            }
            if !offers.isEmpty {
                Text("US prices from GG.deals and the App Store. Swipe a price to open the listing.")
                    .font(.caption2).foregroundStyle(Color.voidSilver).listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Deals")
        .refreshable { await load() }
        .task(id: Request(keys: playlistGames.map(\.key), platforms: platforms)) { await load() }
    }

    @MainActor private func load() async {
        let items = playlistGames
        let enabled = platforms
        offers = []
        messages = []
        guard !items.isEmpty, !enabled.isEmpty else { return }
        loading = true
        defer { loading = false }
        await store.fillMissingGameDetails(items)
        guard !Task.isCancelled else { return }
        let games = items.map { store.media(for: $0) }
        if enabled.contains(.steam) {
            let ids = games.compactMap(LibraryRules.steamAppID)
            if !ids.isEmpty {
                do {
                    let found = try await store.prices.steamPrices(ids)
                    guard !Task.isCancelled else { return }
                    let prices = Dictionary(found.map { ($0.steamAppId, $0) }, uniquingKeysWith: { a, _ in a })
                    for game in games {
                        guard let id = LibraryRules.steamAppID(game), let price = prices[id],
                              let lowest = price.lowestCurrent, let amount = Double(lowest.amount),
                              let formatted = LibraryRules.formatPrice(price) else { continue }
                        add(Offer(media: game, seller: "GG.deals",
                                  label: lowest.source == "keyshop" ? "STEAM · KEYSHOP" : "STEAM · RETAIL",
                                  amount: amount, formatted: formatted, url: URL(string: price.url)))
                    }
                } catch {
                    if !Task.isCancelled { messages.append(error.localizedDescription) }
                }
            }
        }
        guard enabled.contains(.iOS) else { return }
        for game in games {
            guard !Task.isCancelled else { return }
            guard let query = AppStoreQuery(game) else { continue }
            do {
                guard let listing = try await store.api.appStoreGame(for: query),
                      let amount = listing.price, amount >= 0, let formatted = listing.formattedPrice else { continue }
                guard !Task.isCancelled else { return }
                add(Offer(media: game, seller: "App Store", label: "APP STORE", amount: amount,
                          formatted: formatted, url: listing.url))
            } catch {
                if !Task.isCancelled { messages.append("App Store prices unavailable. Pull to refresh.") }
                break
            }
        }
    }

    private func add(_ offer: Offer) {
        offers.append(offer)
        offers.sort {
            if $0.amount != $1.amount { return $0.amount < $1.amount }
            return $0.media.title.localizedCompare($1.media.title) == .orderedAscending
        }
    }
}
