import Foundation

enum GamePlatform: String, CaseIterable, Sendable {
    case steam = "Steam"
    case nintendoSwitch = "Nintendo Switch"
    case ps5 = "PlayStation 5"
    case xbox = "Xbox"
    case iOS = "iOS"
}

extension Media {
    var gamePlatforms: [GamePlatform] {
        guard mediaType == .game else { return [] }
        return GamePlatform.allCases.filter { platform in
            switch platform {
            case .steam: LibraryRules.steamAppID(self) != nil
            case .xbox: platforms.contains { $0 == "Xbox" || $0.hasPrefix("Xbox ") }
            case .iOS: appStoreID != nil || platforms.contains("iOS")
            default: platforms.contains(platform.rawValue)
            }
        }
    }

    func matchesPlatforms(_ enabled: Set<GamePlatform>) -> Bool {
        mediaType != .game || !enabled.isDisjoint(with: gamePlatforms)
    }
}

enum AppStoreQuery: Equatable, Sendable {
    case lookup(Int)
    case search(String)

    init?(_ game: Media) {
        guard game.gamePlatforms.contains(.iOS) else { return nil }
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
