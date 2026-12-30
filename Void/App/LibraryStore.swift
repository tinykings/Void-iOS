import Combine
import Foundation
import SwiftUI

// The app's state: the synced library (CloudSync), a per-device cache of details from
// TMDB and the Worker, the returning-shows check, and which media types are on.
@MainActor
final class LibraryStore: ObservableObject {
    struct Cached: Codable {
        var media: Media
        var fetchedAt: Date
        // When this device last checked a History show for a new episode.
        var returnCheckedAt: Date?
    }

    let sync = CloudSync()
    let api: VoidAPI

    @Published private(set) var cache: [String: Cached] = [:]
    @Published private(set) var refreshing = false
    @Published var enabledTypes: Set<MediaType> {
        didSet { UserDefaults.standard.set(enabledTypes.map(\.rawValue), forKey: Self.enabledTypesKey) }
    }
    @Published var enabledPlatforms: Set<GamePlatform> {
        didSet { UserDefaults.standard.set(enabledPlatforms.map(\.rawValue), forKey: Self.platformsKey) }
    }
    private var providerCache: [MediaKey: [WatchProvider]] = [:]
    // The user's own GG.deals key, if they added one in Settings.
    @Published private(set) var ggDealsKey: String? = GGDealsKeyStore.load()
    private let priceCache = PriceCache()

    private var appleListings: [AppStoreQuery: (game: AppStoreGame?, expires: Date)] = [:]

    func appStoreListing(_ query: AppStoreQuery) async -> AppStoreGame? {
        if let cached = appleListings[query], cached.expires > Date() { return cached.game }
        do {
            let game = try await api.appStoreGame(for: query)
            let lifetime = game == nil ? PriceCache.missLifetime : PriceCache.priceLifetime
            appleListings[query] = (game, Date().addingTimeInterval(lifetime))
            return game
        } catch {
            return nil
        }
    }

    // Prices with the user's own key when there is one, else through the Worker.
    var prices: GamePrices {
        GamePrices(worker: api, ownKey: ggDealsKey.map { GGDealsAPI(key: $0) }, cache: priceCache)
    }

    // Checks the key with one lookup (Portal 2) before saving it. The lookup counts
    // against that key's allowance only.
    func setGGDealsKey(_ value: String) async throws {
        guard let key = GGDealsAPI.cleanKey(value) else { throw GGDealsAPI.Failure.invalidKey("That doesn't look like a key.") }
        _ = try await GGDealsAPI(key: key).steamPrices([620])
        guard GGDealsKeyStore.save(key) else { throw KeyNotSaved() }
        ggDealsKey = key
        await priceCache.removeAll()
    }

    func removeGGDealsKey() async {
        GGDealsKeyStore.delete()
        ggDealsKey = nil
        await priceCache.removeAll()
    }

    private struct KeyNotSaved: LocalizedError {
        var errorDescription: String? { "The key couldn't be saved to the Keychain." }
    }

    private var forward: AnyCancellable?
    private static let platformsKey = "enabledGamePlatforms"
    private static let enabledTypesKey = "enabledMediaTypes"
    private static let cacheURL = URL.cachesDirectory.appending(path: "metadata.json")

    init() {
        let base = (Bundle.main.object(forInfoDictionaryKey: "VoidAPIBaseURL") as? String)
            .flatMap { $0.hasPrefix("https://") ? URL(string: $0) : nil }
        api = VoidAPI(baseURL: base)
        let platforms = UserDefaults.standard.stringArray(forKey: Self.platformsKey)
        enabledPlatforms = Set(platforms?.compactMap(GamePlatform.init(rawValue:)) ?? GamePlatform.allCases)
        let stored = UserDefaults.standard.stringArray(forKey: Self.enabledTypesKey)
        let types = Set((stored ?? MediaType.allCases.map(\.rawValue)).compactMap(MediaType.init(rawValue:)))
        enabledTypes = types.isEmpty ? Set(MediaType.allCases) : types
        if let data = try? Data(contentsOf: Self.cacheURL),
           let decoded = try? JSONDecoder().decode([String: Cached].self, from: data) {
            cache = decoded
        }
        let posters = Set(library.entries.values.compactMap { item in
            item.list == .none ? nil : ImageURL.make(media(for: item).posterPath)
        })
        Task { await PosterCache.shared.prune(keeping: posters) }
        forward = sync.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: Reading

    var library: SyncLibrary { sync.library }

    func item(_ key: MediaKey) -> SyncedItem? { library.item(key) }

    // What's known about an item: cached details, or what the synced record says.
    func media(for item: SyncedItem) -> Media {
        if var cached = cache[item.key.recordName]?.media {
            if cached.posterPath == nil { cached.posterPath = item.image }
            return cached
        }
        return Media(id: item.key.id, mediaType: item.key.type, source: item.key.source, title: item.title,
                     posterPath: item.image, releaseDate: item.releaseDate)
    }

    func cachedMedia(_ key: MediaKey) -> Media? { cache[key.recordName]?.media }

    func entries(_ list: ListState, type: MediaType?) -> [SyncedItem] {
        let items = library.list(list).filter { enabledTypes.contains($0.key.type) && (type == nil || $0.key.type == type) }
        switch list {
        case .playlist:
            return LibraryRules.pinnedFirst(LibraryRules.sortPlaylist(items) { item in
                let media = cache[item.key.recordName]?.media
                return .init(type: item.key.type, releaseDate: media?.releaseDate ?? item.releaseDate,
                             nextEpisodeAirDate: media?.nextEpisodeToAir?.airDate, addedAt: item.addedAt)
            })
        default:
            return items.sorted { $0.addedAt > $1.addedAt }
        }
    }

    // MARK: Changing

    func togglePlaylist(_ media: Media) {
        remember(media)
        sync.change { $0.togglePlaylist(media) }
        cachePoster(for: media.key)
    }

    func toggleHistory(_ media: Media) {
        remember(media)
        sync.change { $0.toggleHistory(media) }
        cachePoster(for: media.key)
    }

    private func cachePoster(for key: MediaKey) {
        guard let item = item(key), item.list != .none,
              let url = ImageURL.make(media(for: item).posterPath) else { return }
        Task { await PosterCache.shared.image(for: url, save: true) }
    }

    func toggleFavorite(_ key: MediaKey) { sync.change { $0.toggleFavorite(key) } }
    func togglePin(_ key: MediaKey) { sync.change { $0.togglePin(key) } }

    // MARK: Details cache

    private func remember(_ media: Media, returnCheckedAt: Date? = nil) {
        let name = media.key.recordName
        // A search result knows less than details do; don't let it replace them.
        if let existing = cache[name], existing.media.status != nil, media.status == nil {
            var kept = existing
            kept.returnCheckedAt = returnCheckedAt ?? existing.returnCheckedAt
            cache[name] = kept
        } else {
            cache[name] = Cached(media: media, fetchedAt: Date(), returnCheckedAt: returnCheckedAt ?? cache[name]?.returnCheckedAt)
        }
        saveCache()
    }

    // Details screens report what they loaded, so lists and sorting stay current.
    func didLoadDetails(_ media: Media) { remember(media) }

    private var saveTask: Task<Void, Never>?
    private func saveCache() {
        saveTask?.cancel()
        saveTask = Task { [cache] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(cache) else { return }
            try? data.write(to: Self.cacheURL, options: .atomic)
        }
    }

    // MARK: Refreshing

    // On launch, on returning to the foreground, and from pull to refresh: sync, bring
    // History shows with a new episode back to the Playlist, then fill in missing details.
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        await sync.syncNow()
        await checkReturningShows()
        await fillDetails()
        await ReleaseNotifier.reschedule(self)
    }

    // docs/sync-schema.md, "Returning shows". Checked once a day per show on this device.
    func checkReturningShows(now: Date = Date()) async {
        guard enabledTypes.contains(.tv) else { return }
        let shows = library.list(.history).filter { $0.key.type == .tv }
        for show in shows {
            let cached = cache[show.key.recordName]
            guard LibraryRules.needsReturnCheck(status: cached?.media.status, lastChecked: cached?.returnCheckedAt, now: now) else { continue }
            do {
                let details = try await api.details(.tv, id: show.key.id)
                remember(details, returnCheckedAt: now)
                if let airDate = LibraryRules.returnAirDate(nextEpisodeAirDate: details.nextEpisodeToAir?.airDate, now: now) {
                    sync.change { $0.returnToPlaylist(show.key, airDate: airDate, now: now) }
                }
            } catch VoidAPI.Failure.rateLimited {
                return
            } catch {
                continue
            }
        }
    }

    // Details for library items that have none cached, or old ones, a few at a time.
    func fillDetails(limit: Int = 30) async {
        let now = Date()
        let missing = library.entries.values
            .filter { $0.list != .none && $0.key.source != .steam && $0.key.source != .rawg }
            .filter { item in
                guard let cached = cache[item.key.recordName], cached.media.status != nil || item.key.type == .game else { return true }
                let maxAge = LibraryRules.detailsMaxAge(type: item.key.type, list: item.list, status: cached.media.status)
                return now.timeIntervalSince(cached.fetchedAt) > maxAge
            }
            .sorted { $0.list == .playlist && $1.list != .playlist }
            .prefix(limit)
        for item in missing {
            do {
                remember(try await api.details(for: item.key))
            } catch VoidAPI.Failure.rateLimited {
                return
            } catch {
                continue
            }
        }
    }

    // Details for the given games that have none cached on this device, such as ones
    // imported or added on the website (iCloud doesn't carry their Steam app ID), a few
    // at a time. Stops if the Worker rate-limits.
    func fillMissingGameDetails(_ items: [SyncedItem], batchSize: Int = 4) async {
        let missing = items.filter {
            $0.key.type == .game && $0.key.source == .igdb && cache[$0.key.recordName] == nil
        }
        let api = api
        var start = 0
        while start < missing.count {
            let batch = missing[start..<min(start + batchSize, missing.count)].map(\.key)
            start += batchSize
            var limited = false
            await withTaskGroup(of: Result<Media, Error>.self) { group in
                for key in batch {
                    group.addTask {
                        do { return .success(try await api.details(for: key)) } catch { return .failure(error) }
                    }
                }
                for await result in group {
                    switch result {
                    case .success(let media): remember(media)
                    case .failure(VoidAPI.Failure.rateLimited): limited = true
                    case .failure: continue
                    }
                }
            }
            if limited { return }
        }
    }

    // Fetch only for visible Playlist cards, including caching empty results.
    func playlistProviders(for key: MediaKey) async -> [WatchProvider] {
        guard key.type != .game else { return [] }
        if let cached = providerCache[key] { return cached }
        guard let results = try? await api.streamingProviders(key.type, id: key.id) else { return [] }
        let logos = LibraryRules.playlistProviders(results)
        providerCache[key] = logos
        return logos
    }
}
