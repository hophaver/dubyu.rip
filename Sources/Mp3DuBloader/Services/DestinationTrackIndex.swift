import AVFoundation
import Foundation

enum DestinationTrackIndexError: Error {
    case notDirectory
}

/// Scans an output folder and builds canonical artist|title keys from tags or filenames.
struct DestinationTrackIndex: Sendable {
    private(set) var keys: Set<String>

    init(keys: Set<String>) {
        self.keys = keys
    }

    mutating func insert(artist: String, title: String) {
        keys.insert(TrackKey.canonicalKey(artist: artist, title: title))
    }

    func contains(track: Track) -> Bool {
        keys.contains(TrackKey.canonicalKey(artist: track.artistName, title: track.title))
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
                artist = item.stringValue
            } else if key == .commonKeyTitle {
                title = item.stringValue
            }
        }

        if let a = artist, let t = title, !a.isEmpty, !t.isEmpty {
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
