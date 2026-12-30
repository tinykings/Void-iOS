import XCTest
@testable import VoidCore

final class AppStoreGameTests: XCTestCase {
    func testPlaylistPrices() {
        let steam = GamePrice(steamAppId: 1, title: "", url: "", currency: "USD",
                              lowestCurrent: .init(amount: "4.20", source: "retail"))
        var game = Media(id: 1, mediaType: .game, title: "Game")
        game.platforms = ["Xbox"]
        XCTAssertNil(AppStoreQuery(game))
        func apple(_ price: Double, _ label: String) -> AppStoreGame {
            AppStoreGame(trackId: 1, trackName: "Game", artistName: nil, formattedPrice: label,
                         price: price, primaryGenreId: 6014, kind: "software")
        }
        XCTAssertEqual(LibraryRules.playlistPrice(steam: steam, apple: apple(0, "Free")), "Free · iOS")
        XCTAssertEqual(LibraryRules.playlistPrice(steam: steam, apple: apple(9.99, "$9.99")), "$4.20 · Steam")
        XCTAssertEqual(LibraryRules.playlistPrice(steam: nil, apple: apple(9.99, "$9.99")), "$9.99 · iOS")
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
