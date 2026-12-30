import Foundation
import XCTest
@testable import VoidCore

final class PlaylistLookupTests: XCTestCase {
    private actor Requests {
        var count = 0
        var active = 0
        var peak = 0

        func start() -> Int {
            count += 1
            active += 1
            peak = max(peak, active)
            return count
        }

        func finish() { active -= 1 }
    }

    private final class Clock: @unchecked Sendable {
        var time = Date(timeIntervalSince1970: 0)
    }

    func testSharesRequestsAndLimitsConcurrency() async {
        let requests = Requests()
        let lookup = PlaylistLookup<Int, Int>(limit: 2) { key in
            _ = await requests.start()
            try await Task.sleep(for: .milliseconds(10))
            await requests.finish()
            return key
        }
        await withTaskGroup(of: Bool.self) { group in
            for i in 0..<24 {
                group.addTask { await lookup.value(for: i % 6) == i % 6 }
            }
            for await matched in group { XCTAssertTrue(matched) }
        }
        let count = await requests.count
        let peak = await requests.peak
        XCTAssertEqual(count, 6)
        XCTAssertLessThanOrEqual(peak, 2)
    }

    func testMissExpiresBeforeHit() async {
        let clock = Clock()
        let requests = Requests()
        let lookup = PlaylistLookup<Int, Int>(now: { clock.time }) { key in
            let attempt = await requests.start()
            return key == 1 && attempt == 1 ? nil : attempt
        }
        let miss = await lookup.value(for: 1)
        let hit = await lookup.value(for: 2)
        let cachedMiss = await lookup.value(for: 1)
        XCTAssertNil(miss)
        XCTAssertNil(cachedMiss)
        clock.time.addTimeInterval(PriceCache.missLifetime)
        let updated = await lookup.value(for: 1)
        let cached = await lookup.value(for: 2)
        XCTAssertEqual(updated, 3)
        XCTAssertEqual(cached, hit)
        clock.time.addTimeInterval(PriceCache.priceLifetime)
        let fresh = await lookup.value(for: 2)
        XCTAssertEqual(fresh, 4)
    }

    func testRateLimitPausesOtherKeysWithoutCachingFailure() async {
        let clock = Clock()
        let requests = Requests()
        let lookup = PlaylistLookup<Int, Int>(now: { clock.time }) { key in
            if await requests.start() == 1 { throw VoidAPI.Failure.rateLimited }
            return key
        }
        let first = await lookup.value(for: 1)
        let blocked = await lookup.value(for: 2)
        XCTAssertNil(first)
        XCTAssertNil(blocked)
        clock.time.addTimeInterval(60)
        let recovered = await lookup.value(for: 1)
        XCTAssertEqual(recovered, 1)
    }

    func testVisibleCardRetriesTransientFailureOnce() async {
        let requests = Requests()
        let lookup = PlaylistLookup<Int, Int> { key in
            if await requests.start() == 1 { throw VoidAPI.Failure.status(503) }
            return key
        }
        let result = await lookup.value(for: 42, retry: true)
        XCTAssertEqual(result, 42)
    }
}
