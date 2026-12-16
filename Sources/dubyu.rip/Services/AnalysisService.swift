import Foundation

/// Bounded-concurrency async gate. Waiters that get cancelled still pass through and must release.
actor AsyncLimiter {
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = max(1, limit) }

    func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty {
            running = max(0, running - 1)
        } else {
            waiters.removeFirst().resume()
        }
    }

    func run<T: Sendable>(_ body: @Sendable () async -> T) async -> T {
        await acquire()
        let result = await body()
        release()
        return result
    }
}

/// Analysis results keyed by path, validated by modification date + size.
/// Persisted as JSON in Application Support so re-listing a folder is instant.
actor AnalysisCache {
    struct Entry: Codable {
        let mtime: Double
        let size: Int64
        let result: TrackAnalysis?
    }

    static let shared = AnalysisCache(fileURL: AnalysisCache.defaultFileURL())

    private let fileURL: URL
    private var entries: [String: Entry]?
    private var saveScheduled = false

    init(fileURL: URL) { self.fileURL = fileURL }

    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("dubyu.rip", isDirectory: true).appendingPathComponent("analysis-cache.json")
    }

    static func fingerprint(_ url: URL) -> (mtime: Double, size: Int64)? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date,
              let size = (attrs[.size] as? NSNumber)?.int64Value else { return nil }
        return (date.timeIntervalSince1970, size)
    }

    private func load() -> [String: Entry] {
        if let entries { return entries }
        let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        entries = loaded
        return loaded
    }

    /// `.some(nil)` means "known unanalyzable"; `nil` means not cached.
    func lookup(_ url: URL) -> TrackAnalysis?? {
        guard let fp = Self.fingerprint(url), let e = load()[url.path],
              e.mtime == fp.mtime, e.size == fp.size else { return nil }
        return .some(e.result)
    }

    func store(_ result: TrackAnalysis?, for url: URL) {
        guard let fp = Self.fingerprint(url) else { return }
        var all = load()
        all[url.path] = Entry(mtime: fp.mtime, size: fp.size, result: result)
        entries = all
        scheduleSave()
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            self.flush()
        }
    }

    func flush() {
        saveScheduled = false
        guard let entries else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

/// Runs key/BPM analysis off the main actor, two files at a time, with caching.
final class AnalysisService: Sendable {
    static let shared = AnalysisService()

    private let limiter = AsyncLimiter(limit: 2)
    private let cache: AnalysisCache

    init(cache: AnalysisCache = .shared) { self.cache = cache }

    func cached(_ url: URL) async -> TrackAnalysis?? {
        await cache.lookup(url)
    }

    func analyze(_ url: URL) async -> TrackAnalysis? {
        if let hit = await cache.lookup(url) { return hit }
        guard let ffmpeg = ToolLocator.ffmpegExecutableURL() else { return nil }
        let result: TrackAnalysis?? = await limiter.run {
            if Task.isCancelled { return nil }
            do {
                return .some(try await AudioAnalyzer.analyze(file: url, ffmpeg: ffmpeg))
            } catch is CancellationError {
                return nil
            } catch {
                return .some(nil)
            }
        }
        guard let final = result else { return nil } // cancelled: don't cache
        await cache.store(final, for: url)
        return final
    }
}
