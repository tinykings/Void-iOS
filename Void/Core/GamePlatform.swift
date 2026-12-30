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
