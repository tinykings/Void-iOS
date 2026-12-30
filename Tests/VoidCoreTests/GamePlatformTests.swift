import XCTest
@testable import VoidCore

final class GamePlatformTests: XCTestCase {
    func testDiscoveryUsesAnyEnabledPlatformAndRequiresSteamEvidence() {
        var game = Media(id: 1, mediaType: .game, title: "Game")
        game.platforms = ["PC (Microsoft Windows)", "Xbox Series X|S", "PlayStation 5", "Nintendo Switch"]
        XCTAssertEqual(game.gamePlatforms, [.nintendoSwitch, .ps5, .xbox])
        XCTAssertTrue(game.matchesPlatforms([.iOS, .xbox]))
        XCTAssertFalse(game.matchesPlatforms([.steam]))
        XCTAssertFalse(game.matchesPlatforms([]))
        XCTAssertNil(AppStoreQuery(game))
        game.steamAppId = 123
        XCTAssertTrue(game.matchesPlatforms([.steam]))
        XCTAssertTrue(Media(id: 1, mediaType: .movie, title: "Film").matchesPlatforms([]))
    }
}
