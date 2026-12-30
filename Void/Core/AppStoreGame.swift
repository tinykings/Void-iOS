import Foundation

enum AppStoreQuery: Hashable, Sendable {
    case lookup(Int)
    case search(String)

    init?(_ game: Media) {
        guard game.mediaType == .game, game.appStoreID != nil || game.platforms.contains("iOS") else { return nil }
        if let id = game.appStoreID { self = .lookup(id) }
        else { self = .search(game.title) }
    }
}

struct AppStoreGame: Decodable, Sendable {
    let trackId: Int
    let trackName: String
    let artistName: String?
    let formattedPrice: String?
    let price: Double?
    let primaryGenreId: Int
    let kind: String

    var url: URL { URL(string: "https://apps.apple.com/us/app/id\(trackId)")! }

    static func match(_ results: [Self], for query: AppStoreQuery) -> Self? {
        let games = results.filter { $0.kind == "software" && $0.primaryGenreId == 6014 && $0.trackId > 0 }
        guard case .search(let title) = query else { return games.first { .lookup($0.trackId) == query } }
        // Don't merge editions (e.g. a paid game and its Arcade "+" version).
        let exact = games.filter { $0.trackName.caseInsensitiveCompare(title) == .orderedSame }
        return exact.count == 1 ? exact[0] : nil
    }
}
