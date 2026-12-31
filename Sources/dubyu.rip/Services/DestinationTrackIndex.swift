import AVFoundation
import Foundation

enum DestinationTrackIndexError: Error {
    case notDirectory
}

/// Scans an output folder and builds canonical artist|title keys from tags or filenames.
struct DestinationTrackIndex: Sendable {
    private(set) var keys: Set<String>
    /// canonical key → file on disk
    private(set) var files: [String: URL] = [:]
    /// normalized base filename → file (for the substring fallback)
    private(set) var names: [(norm: String, url: URL)] = []

    init(keys: Set<String> = []) {
        self.keys = keys
    }

    mutating func insert(artist: String, title: String, file: URL? = nil) {
        let key = TrackKey.canonicalKey(artist: artist, title: title)
        keys.insert(key)
        if let file {
            if files[key] == nil { files[key] = file }
            names.append((TrackKey.normalize(file.deletingPathExtension().lastPathComponent), file))
        }
    }

    func contains(track: Track) -> Bool {
        keys.contains(TrackKey.canonicalKey(artist: track.artistName, title: track.title))
    }

    /// O(1) exact match, then a normalized filename substring match. No disk access.
    func fileURL(for track: Track) -> URL? {
        if let f = files[TrackKey.canonicalKey(artist: track.artistName, title: track.title)] { return f }
        let a = TrackKey.normalize(track.artistName)
        let t = TrackKey.normalize(track.title)
        guard !t.isEmpty else { return nil }
        return names.first { n in
            n.norm.contains(t) && (a.isEmpty || n.norm.contains(a))
        }?.url
    }

    /// Finds the on-disk file URL for a given track in the folder
    static func findFileURL(for track: Track, in folder: URL) async -> URL? {
        let fileURLs = collectAudioFiles(in: folder)
        let targetKey = TrackKey.canonicalKey(artist: track.artistName, title: track.title)
        let normArtist = TrackKey.normalize(track.artistName)
        let normTitle = TrackKey.normalize(track.title)

        // Pass 1: exact tag or parsed filename canonical match
        for fileURL in fileURLs {
            if let tagged = await readTags(url: fileURL) {
                let key = TrackKey.canonicalKey(artist: tagged.artist, title: tagged.title)
                if key == targetKey {
                    return fileURL
                }
            }

            if let parsed = parseFilenameArtistTitle(fileURL.lastPathComponent) {
                let key = TrackKey.canonicalKey(artist: parsed.artist, title: parsed.title)
                if key == targetKey {
                    return fileURL
                }
            }
        }

        // Pass 2: normalized filename substring matching
        for fileURL in fileURLs {
            let baseNorm = TrackKey.normalize((fileURL.lastPathComponent as NSString).deletingPathExtension)
            if !normArtist.isEmpty, !normTitle.isEmpty {
                if baseNorm.contains(normArtist) && baseNorm.contains(normTitle) {
                    return fileURL
                }
            }
        }

        return nil
    }

    /// Deletes any audio files associated with this track in the destination directory
    @discardableResult
    static func deleteAudioFiles(for track: Track, in folder: URL) async -> [URL] {
        let fileURLs = collectAudioFiles(in: folder)
        let targetKey = TrackKey.canonicalKey(artist: track.artistName, title: track.title)
        let normArtist = TrackKey.normalize(track.artistName)
        let normTitle = TrackKey.normalize(track.title)
        var deleted: [URL] = []

        for fileURL in fileURLs {
            var shouldDelete = false
            if let tagged = await readTags(url: fileURL) {
                if TrackKey.canonicalKey(artist: tagged.artist, title: tagged.title) == targetKey {
                    shouldDelete = true
                }
            }

            if !shouldDelete, let parsed = parseFilenameArtistTitle(fileURL.lastPathComponent) {
                if TrackKey.canonicalKey(artist: parsed.artist, title: parsed.title) == targetKey {
                    shouldDelete = true
                }
            }

            if !shouldDelete {
                let baseNorm = TrackKey.normalize((fileURL.lastPathComponent as NSString).deletingPathExtension)
                if !normArtist.isEmpty, !normTitle.isEmpty, baseNorm.contains(normArtist), baseNorm.contains(normTitle) {
                    shouldDelete = true
                }
            }

            if shouldDelete {
                try? FileManager.default.removeItem(at: fileURL)
                deleted.append(fileURL)
            }
        }
        return deleted
    }

    static func build(folder: URL) async throws -> DestinationTrackIndex {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw DestinationTrackIndexError.notDirectory
        }

        let fileURLs = Self.collectAudioFiles(in: folder)
        // Read tags concurrently; AVAsset loading is I/O bound.
        let tagged: [(URL, (artist: String, title: String)?)] = await withTaskGroup(of: [(URL, (artist: String, title: String)?)].self) { group in
            let chunk = max(1, fileURLs.count / 8 + 1)
            for start in stride(from: 0, to: fileURLs.count, by: chunk) {
                let slice = Array(fileURLs[start..<min(fileURLs.count, start + chunk)])
                group.addTask {
                    var out: [(URL, (artist: String, title: String)?)] = []
                    for u in slice { out.append((u, await readTags(url: u))) }
                    return out
                }
            }
            var all: [(URL, (artist: String, title: String)?)] = []
            for await part in group { all += part }
            return all
        }

        var index = DestinationTrackIndex()
        for (fileURL, tags) in tagged.sorted(by: { $0.0.path < $1.0.path }) {
            // Index both the tag key and the filename key: yt-dlp embeds the video's own
            // metadata, which often differs from the playlist's artist/title.
            if let tags {
                let a = tags.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let t = tags.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !a.isEmpty, !t.isEmpty { index.insert(artist: a, title: t, file: fileURL) }
            }
            if let parsed = parseFilenameArtistTitle(fileURL.lastPathComponent) {
                index.insert(artist: parsed.artist, title: parsed.title, file: fileURL)
            } else {
                index.names.append((TrackKey.normalize(fileURL.deletingPathExtension().lastPathComponent), fileURL))
            }
        }
        return index
    }

    static func collectAudioFiles(in folder: URL) -> [URL] {
        let exts = Set(["mp3", "m4a", "aac", "opus", "ogg", "flac", "wav", "webm", "mp4"])
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var out: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            // Copies staged for Spotify are temporary, never a track's file.
            if item.lastPathComponent == SpotifyStagingService.folderName {
                enumerator.skipDescendants()
                continue
            }
            guard let rv = try? item.resourceValues(forKeys: [.isRegularFileKey]), rv.isRegularFile == true else {
                continue
            }
            if exts.contains(item.pathExtension.lowercased()) {
                out.append(item)
            }
        }
        return out
    }

    private static func readTags(url: URL) async -> (artist: String, title: String)? {
        let asset = AVURLAsset(url: url)
        let items: [AVMetadataItem]
        do {
            items = try await asset.load(.commonMetadata)
        } catch {
            return nil
        }

        var artist: String?
        var title: String?

        for item in items {
            guard let key = item.commonKey else { continue }
            if key == .commonKeyArtist {
                artist = try? await item.load(.stringValue)
            } else if key == .commonKeyTitle {
                title = try? await item.load(.stringValue)
            }
        }

        if let a = artist?.trimmingCharacters(in: .whitespacesAndNewlines),
           let t = title?.trimmingCharacters(in: .whitespacesAndNewlines),
           !a.isEmpty, !t.isEmpty {
            return (a, t)
        }
        return nil
    }

    /// Expects `Artist - Title.ext` (aligned with yt-dlp output template).
    private static func parseFilenameArtistTitle(_ filename: String) -> (artist: String, title: String)? {
        let base = (filename as NSString).deletingPathExtension
        guard let range = base.range(of: " - ") else { return nil }
        let artist = String(base[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let title = String(base[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if artist.isEmpty || title.isEmpty { return nil }
        return (artist, title)
    }
}
