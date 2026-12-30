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

    func testAppStoreIDSurvivesCacheAndOverridesTitle() throws {
        var game = Media(id: 1, mediaType: .game, title: "Game")
        game.platforms = ["iOS"]
        XCTAssertEqual(AppStoreQuery(game), .search("Game"))
        game.appStoreID = 123
        let decoded = try JSONDecoder().decode(Media.self, from: JSONEncoder().encode(game))
        XCTAssertEqual(AppStoreQuery(decoded), .lookup(123))
    }

    func testAppleMatchesExcludeCompanionsAndAmbiguousEditions() throws {
        let data = Data(#"""
        [
          {"kind":"software","primaryGenreId":6014,"trackId":1,"trackName":"Game","price":4.99,"formattedPrice":"$4.99","artistName":"Studio"},
          {"kind":"software","primaryGenreId":6014,"trackId":2,"trackName":"Game+"},
          {"kind":"software","primaryGenreId":6006,"trackId":3,"trackName":"Game"}
        ]
        """#.utf8)
        let results = try JSONDecoder().decode([AppStoreGame].self, from: data)
        XCTAssertEqual(AppStoreGame.match(results, for: .search("game"))?.formattedPrice, "$4.99")
        XCTAssertEqual(AppStoreGame.match(results, for: .lookup(1))?.price, 4.99)
        XCTAssertEqual(AppStoreGame.match(results, for: .lookup(2))?.trackName, "Game+")
        XCTAssertNil(AppStoreGame.match(results, for: .lookup(2))?.formattedPrice)
        XCTAssertNil(AppStoreGame.match(results, for: .lookup(3)))
        XCTAssertNil(AppStoreGame.match(results, for: .search("Gam")))
        XCTAssertNil(AppStoreGame.match(results + results, for: .search("Game")))
    }
}
