import CryptoKit
import UIKit

// Search and details share a small memory cache with the library. Only saved
// covers get a disk copy, independent of the image host's HTTP cache lifetime.
actor PosterCache {
    static let shared = PosterCache()

    private final class Cover {
        let data: Data
        let image: UIImage
        var saved: Bool

        init?(_ data: Data, saved: Bool = false) {
            guard let image = UIImage(data: data) else { return nil }
            self.data = data
            self.image = image
            self.saved = saved
        }
    }

    private let directory: URL
    private let session: URLSession
    private let memory = NSCache<NSURL, Cover>()
    private var pending: [URL: Task<Cover?, Never>] = [:]

    init(directory: URL = URL.cachesDirectory.appending(path: "Posters"), session: URLSession = .shared) {
        self.directory = directory
        self.session = session
        memory.totalCostLimit = 32 * 1024 * 1024
    }

    private func filename(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // On launch discard covers for removed items and superseded poster URLs.
    func prune(keeping urls: Set<URL>) {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        let keep = Set(urls.map(filename))
        for file in files where !keep.contains(file) {
            try? FileManager.default.removeItem(at: directory.appending(path: file))
        }
    }

    private func load(_ url: URL) async -> Cover? {
        let file = directory.appending(path: filename(url))
        if let data = try? Data(contentsOf: file), let local = Cover(data, saved: true) {
            return local
        }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        return Cover(data)
    }

    private func cover(for url: URL) async -> Cover? {
        if let cached = memory.object(forKey: url as NSURL) { return cached }
        if let existing = pending[url] { return await existing.value }
        let task = Task { await load(url) }
        pending[url] = task
        defer { pending[url] = nil }
        guard let cover = await task.value else { return nil }
        let pixels = cover.image.cgImage
        let cost = (pixels?.bytesPerRow ?? 0) * (pixels?.height ?? 0) + cover.data.count
        memory.setObject(cover, forKey: url as NSURL, cost: cost)
        return cover
    }

    @discardableResult
    func image(for url: URL, save: Bool) async -> UIImage? {
        guard let cover = await cover(for: url) else { return nil }
        if save && !cover.saved {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try cover.data.write(to: directory.appending(path: filename(url)), options: .atomic)
                cover.saved = true
            } catch {
                // Still display the image and retry the write on the next request.
            }
        }
        return cover.image
    }
}
