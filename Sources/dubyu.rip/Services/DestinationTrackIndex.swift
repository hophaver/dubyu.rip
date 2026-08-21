import AVFoundation
import Foundation

enum DestinationTrackIndexError: Error {
    case notDirectory
}

/// Scans an output folder and builds canonical artist|title keys from tags or filenames.
struct DestinationTrackIndex: Sendable {
    private(set) var keys: Set<String>

    init(keys: Set<String> = []) {
        self.keys = keys
    }

    mutating func insert(artist: String, title: String) {
        keys.insert(TrackKey.canonicalKey(artist: artist, title: title))
    }

    func contains(track: Track) -> Bool {
        keys.contains(TrackKey.canonicalKey(artist: track.artistName, title: track.title))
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
        var keys: Set<String> = []

        for fileURL in fileURLs {
            if let tagged = await readTags(url: fileURL) {
                let a = tagged.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let t = tagged.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !a.isEmpty, !t.isEmpty {
                    keys.insert(TrackKey.canonicalKey(artist: a, title: t))
                    continue
                }
            }

            if let parsed = parseFilenameArtistTitle(fileURL.lastPathComponent) {
                keys.insert(TrackKey.canonicalKey(artist: parsed.artist, title: parsed.title))
            }
        }

        return DestinationTrackIndex(keys: keys)
    }

    private static func collectAudioFiles(in folder: URL) -> [URL] {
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
