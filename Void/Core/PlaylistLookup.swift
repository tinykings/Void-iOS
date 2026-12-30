import Foundation

// Cards and Details share one lookup per key. Only started requests outlive a
// disappearing card. Cards waiting for capacity recheck cancellation before fetching.
actor PlaylistLookup<Key: Hashable & Sendable, Value: Sendable> {
    private let fetch: @Sendable (Key) async throws -> Value?
    private let now: @Sendable () -> Date
    private let limit: Int
    private var entries: [Key: (value: Value?, expires: Date)] = [:]
    private var pending: [Key: Task<Value?, Error>] = [:]
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var resumeAt = Date.distantPast

    init(limit: Int = 4, now: @escaping @Sendable () -> Date = { Date() },
         fetch: @escaping @Sendable (Key) async throws -> Value?) {
        self.limit = max(1, limit)
        self.now = now
        self.fetch = fetch
    }

    func value(for key: Key, retry: Bool = false) async -> Value? {
        var retried = false
        while !Task.isCancelled {
            if let entry = entries[key], entry.expires > now() { return entry.value }
            do {
                if let task = pending[key] { return try await task.value }
                if now() < resumeAt { throw VoidAPI.Failure.rateLimited }
                if pending.count >= limit {
                    await withCheckedContinuation { waiting.append($0) }
                    continue
                }
                let task = Task { try await load(key) }
                pending[key] = task
                return try await task.value
            } catch {
                // Wait in the caller so scrolling away cancels the retry.
                guard retry, !retried else { return nil }
                retried = true
                let delay: TimeInterval
                switch error {
                case VoidAPI.Failure.rateLimited: delay = max(0, resumeAt.timeIntervalSince(now()))
                case VoidAPI.Failure.status(500...599), URLError.timedOut, URLError.networkConnectionLost:
                    delay = 1
                default: return nil
                }
                try? await Task.sleep(for: .seconds(delay))
            }
        }
        return nil
    }

    private func load(_ key: Key) async throws -> Value? {
        defer {
            pending[key] = nil
            for waiter in waiting { waiter.resume() }
            waiting.removeAll()
        }
        do {
            let value = try await fetch(key)
            let lifetime = value == nil ? PriceCache.missLifetime : PriceCache.priceLifetime
            entries[key] = (value, now().addingTimeInterval(lifetime))
            return value
        } catch VoidAPI.Failure.rateLimited {
            resumeAt = now().addingTimeInterval(60)
            throw VoidAPI.Failure.rateLimited
        }
    }
}
