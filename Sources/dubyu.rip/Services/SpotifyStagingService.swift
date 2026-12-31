import Foundation

struct AudioTags: Equatable, Sendable {
    var title: String?
    var artist: String?

    /// This file's own tags, with gaps filled from `other`.
    func filled(from other: AudioTags) -> AudioTags {
        AudioTags(title: title ?? other.title, artist: artist ?? other.artist)
    }

    var ffmpegArgs: [String] {
        var args: [String] = []
        if let title { args += ["-metadata", "title=\(title)"] }
        if let artist { args += ["-metadata", "artist=\(artist)"] }
        return args
    }
}

/// Duration and tags read from the text `ffmpeg -i <file>` prints.
struct AudioProbe: Equatable, Sendable {
    var duration: Double?
    var tags = AudioTags()

    static func parse(_ output: String) -> AudioProbe? {
        var probe = AudioProbe()
        var sawInput = false
        // Tags count for the container and audio streams (Ogg/Opus), not for chapters or cover art.
        var tagsCount = false
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Input #") {
                sawInput = true
                tagsCount = true
            } else if line.hasPrefix("Chapter #") {
                tagsCount = false
            } else if line.hasPrefix("Stream #") {
                tagsCount = line.contains(": Audio:")
            } else if line.hasPrefix("Duration:") {
                let value = line.dropFirst("Duration:".count).prefix(while: { $0 != "," })
                let parts = value.trimmingCharacters(in: .whitespaces).components(separatedBy: ":").compactMap(Double.init)
                if parts.count == 3 { probe.duration = parts[0] * 3600 + parts[1] * 60 + parts[2] }
            } else if tagsCount, let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                guard !value.isEmpty else { continue }
                if key == "title", probe.tags.title == nil { probe.tags.title = value }
                if key == "artist", probe.tags.artist == nil { probe.tags.artist = value }
            }
        }
        return sawInput ? probe : nil
    }
}

// MARK: - Plan

struct SpotifyStagingEntry: Equatable, Sendable {
    enum Action: Equatable, Sendable { case copy, convert }

    let item: SpotifyImportItem
    let source: URL
    let action: Action
    /// Unique in the batch regardless of extension and letter case.
    let baseName: String
}

enum SpotifyStagingPlan {
    /// Spotify does not document accepted import formats; these are the safe ones.
    static let copiedExtensions: Set<String> = ["mp3", "m4a", "aac"]

    static func action(forExtension ext: String) -> SpotifyStagingEntry.Action {
        copiedExtensions.contains(ext.lowercased()) ? .copy : .convert
    }

    /// One entry per distinct source file (two rows can point at the same file).
    static func make(_ items: [SpotifyImportItem]) -> [SpotifyStagingEntry] {
        var sources = Set<String>()
        var names = Set<String>()
        var entries: [SpotifyStagingEntry] = []
        for item in items {
            let source = item.fileURL.resolvingSymlinksInPath()
            guard sources.insert(source.path).inserted else { continue }
            var base = item.fileURL.deletingPathExtension().lastPathComponent
            // File names are limited to 255 bytes; leave room for the suffix and extension.
            while base.utf8.count > 235 { base.removeLast() }
            var name = base
            var number = 2
            while !names.insert(name.folding(options: .caseInsensitive, locale: nil)).inserted {
                name = "\(base) (\(number))"
                number += 1
            }
            entries.append(SpotifyStagingEntry(item: item, source: source, action: action(forExtension: source.pathExtension), baseName: name))
        }
        return entries
    }
}

// MARK: - Batch

struct SpotifyStagedFile: Equatable, Sendable {
    let url: URL
    let duration: Double?
}

struct SpotifyStagingFailure: Equatable, Sendable {
    let name: String
    let reason: String
}

struct SpotifyBatch: Equatable, Sendable {
    let folder: URL
    var files: [SpotifyStagedFile] = []
    var failures: [SpotifyStagingFailure] = []
    /// Prepared, but missing tags could not be written.
    var untagged: [String] = []
}

/// Texts for the final panel.
enum SpotifyImportGuide {
    static let steps = [
        "In Spotify, choose Create > Import to Library > Import.",
        "In the file dialog, press ⌘⇧G, paste the folder path (already copied) and press Return.",
        "Select all files (⌘A) and click Open.",
    ]
    static let rolloutNote =
        "Spotify is rolling this option out gradually. If it is missing, update Spotify or try the phone app."

    static func totalLength(_ files: [SpotifyStagedFile]) -> String {
        let known = files.compactMap(\.duration)
        guard !known.isEmpty else { return "unknown" }
        let text = format(known.reduce(0, +))
        let missing = files.count - known.count
        return missing == 0 ? text : "at least \(text) (\(missing) of unknown length)"
    }

    static func capNote(_ files: [SpotifyStagedFile]) -> String {
        let hours = files.compactMap(\.duration).reduce(0, +) / 3600
        let caps = "Spotify caps imports at 100 hours on Premium and 10 on Free (may change)."
        if hours > 100 { return caps + " This batch is over both." }
        if hours > 10 { return caps + " This batch is over the Free cap." }
        return caps
    }

    static func format(_ seconds: Double) -> String {
        guard seconds >= 60 else { return "under 1 min" }
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}

// MARK: - Service

enum SpotifyStagingError: LocalizedError {
    case missingFile
    case ffmpegMissing
    case ffmpeg(String)

    var errorDescription: String? {
        switch self {
        case .missingFile: return "File not found on disk."
        case .ffmpegMissing: return "ffmpeg not found."
        case .ffmpeg(let message): return message
        }
    }
}

/// Puts copies of the chosen files in `<root>/Batch-…`, a folder the app creates itself.
///
/// Cleanup never deletes recursively. Each batch has a hidden manifest of the files written there;
/// only those are removed, one at a time and only while unchanged, then the folder if it is empty.
struct SpotifyStagingService: Sendable {
    typealias Probe = @Sendable (_ file: URL) async -> AudioProbe?
    /// Writes a new file at `target` from `source`.
    typealias Write = @Sendable (_ source: URL, _ target: URL, _ tags: AudioTags) async throws -> Void

    static let folderName = "dubyu.rip Spotify Import"
    static let batchPrefix = "Batch-"
    static let manifestName = ".dubyu-batch.json"

    let root: URL
    let probe: Probe
    let convert: Write
    let retag: Write

    private struct Manifest: Codable {
        struct Entry: Codable {
            let name: String
            let mtime: Double
            let size: Int64
        }
        var files: [Entry] = []
    }

    // MARK: Prepare

    /// Prepares a new batch, then clears earlier ones. One bad file does not stop the others.
    /// - Parameter protecting: source files and the output folder; if any lies in `root`, nothing is cleared.
    func prepare(
        _ items: [SpotifyImportItem],
        protecting: [URL],
        onProgress: @Sendable (_ done: Int, _ total: Int, _ name: String) -> Void
    ) async throws -> SpotifyBatch {
        let plan = SpotifyStagingPlan.make(items)
        let folder = try createBatchFolder()
        var batch = SpotifyBatch(folder: folder)
        var manifest = Manifest()
        do {
            for (index, entry) in plan.enumerated() {
                try Task.checkCancellation()
                onProgress(index, plan.count, entry.item.displayName)
                do {
                    let staged = try await stage(entry, in: folder)
                    do {
                        try record(staged.file.url, in: &manifest, folder: folder)
                    } catch {
                        unlink(staged.file.url.path)
                        throw error
                    }
                    batch.files.append(staged.file)
                    if staged.untagged { batch.untagged.append(entry.item.displayName) }
                } catch {
                    try Task.checkCancellation()
                    // ffmpeg errors span many lines; the last one says what went wrong.
                    let reason = YtDlpDownloader.conciseError(from: error.localizedDescription) ?? "Unknown error."
                    batch.failures.append(SpotifyStagingFailure(name: entry.item.displayName, reason: reason))
                }
            }
            try Task.checkCancellation()
        } catch {
            remove(manifest, from: folder)
            throw error
        }
        if batch.files.isEmpty {
            remove(manifest, from: folder)
        } else {
            clearBatches(except: folder, protecting: protecting + items.map(\.fileURL))
        }
        return batch
    }

    private func createBatchFolder() throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "\(Self.batchPrefix)\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(4))"
        let folder = root.appendingPathComponent(name, isDirectory: true)
        // Fails if it exists, so everything in it is ours.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    private func stage(_ entry: SpotifyStagingEntry, in folder: URL) async throws -> (file: SpotifyStagedFile, untagged: Bool) {
        let source = entry.source
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw SpotifyStagingError.missingFile
        }
        let info = await probe(source)
        try Task.checkCancellation()
        let fromTrack = AudioTags(
            title: entry.item.title.isEmpty ? nil : entry.item.title,
            artist: entry.item.artist.isEmpty ? nil : entry.item.artist
        )
        let ownTags = info?.tags ?? AudioTags()
        let tags = ownTags.filled(from: fromTrack)

        func target(_ ext: String) -> URL { folder.appendingPathComponent("\(entry.baseName).\(ext)") }

        if entry.action == .convert {
            let output = target("mp3")
            do {
                try await convert(source, output, tags)
            } catch {
                unlink(output.path)
                throw error
            }
            return (SpotifyStagedFile(url: output, duration: info?.duration), false)
        }

        // Only a file with missing tags is rewritten (audio data untouched); the rest are plain copies.
        var untagged = false
        if info != nil, tags != ownTags {
            // Raw .aac cannot hold tags, so it moves into an .m4a container.
            let ext = source.pathExtension.lowercased()
            let output = target(ext == "aac" ? "m4a" : ext)
            do {
                try await retag(source, output, tags)
                return (SpotifyStagedFile(url: output, duration: info?.duration), false)
            } catch {
                unlink(output.path)
                try Task.checkCancellation()
                untagged = true
            }
        }
        let output = target(source.pathExtension)
        do {
            try FileManager.default.copyItem(at: source, to: output)
        } catch {
            unlink(output.path)
            throw error
        }
        return (SpotifyStagedFile(url: output, duration: info?.duration), untagged)
    }

    private func record(_ file: URL, in manifest: inout Manifest, folder: URL) throws {
        guard let fingerprint = AnalysisCache.fingerprint(file) else { throw SpotifyStagingError.missingFile }
        var updated = manifest
        updated.files.append(.init(name: file.lastPathComponent, mtime: fingerprint.mtime, size: fingerprint.size))
        try JSONEncoder().encode(updated).write(to: folder.appendingPathComponent(Self.manifestName), options: .atomic)
        manifest = updated
    }

    // MARK: Cleanup

    func clearBatches(except current: URL?, protecting: [URL]) {
        // The user may have picked the staging folder as output folder: then its files are originals.
        guard !protecting.contains(where: { Self.isInside($0, folder: root) }) else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for name in names where name.hasPrefix(Self.batchPrefix) && name != current?.lastPathComponent {
            let folder = root.appendingPathComponent(name, isDirectory: true)
            guard Self.fileType(of: folder) == .typeDirectory,
                  let data = try? Data(contentsOf: folder.appendingPathComponent(Self.manifestName)),
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { continue }
            remove(manifest, from: folder)
        }
    }

    /// `unlink` and `rmdir` cannot remove a folder with contents, unlike `FileManager.removeItem`.
    private func remove(_ manifest: Manifest, from folder: URL) {
        for entry in manifest.files where !entry.name.contains("/") {
            let file = folder.appendingPathComponent(entry.name)
            guard Self.fileType(of: file) == .typeRegular,
                  let now = AnalysisCache.fingerprint(file),
                  now.size == entry.size, abs(now.mtime - entry.mtime) < 0.001 else { continue }
            unlink(file.path)
        }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        guard left.allSatisfy({ $0 == Self.manifestName }) else { return }
        unlink(folder.appendingPathComponent(Self.manifestName).path)
        rmdir(folder.path)
    }

    private static func fileType(of url: URL) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
    }

    static func isInside(_ url: URL, folder: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path.lowercased()
        let base = folder.resolvingSymlinksInPath().path.lowercased()
        return path == base || path.hasPrefix(base + "/")
    }
}

// MARK: - Live implementation

extension SpotifyStagingService {
    static func live() -> SpotifyStagingService {
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return SpotifyStagingService(
            root: music.appendingPathComponent(folderName, isDirectory: true),
            probe: { await probeWithFFmpeg($0) },
            convert: { source, target, tags in
                // Only FLAC is likely to carry cover art worth keeping; elsewhere skip any video stream.
                let video = source.pathExtension.lowercased() == "flac" ? [] : ["-vn"]
                _ = try await AudioConverterService.shared.convert(
                    file: ConverterFileItem(url: source),
                    to: .mp3,
                    outputDirectory: target.deletingLastPathComponent(),
                    outputBaseName: target.deletingPathExtension().lastPathComponent,
                    extraArgs: video + tags.ffmpegArgs
                )
            },
            retag: { try await retagWithFFmpeg($0, $1, $2) }
        )
    }

    private static func probeWithFFmpeg(_ file: URL) async -> AudioProbe? {
        guard let ffmpeg = ToolLocator.ffmpegExecutableURL(),
              // Exits non-zero because there is no output file; the details are still printed.
              let out = try? await ProcessRunner.run(ffmpeg, ["-nostdin", "-hide_banner", "-i", file.path], timeout: 60)
        else { return nil }
        return AudioProbe.parse(out.stderrString)
    }

    private static func retagWithFFmpeg(_ source: URL, _ target: URL, _ tags: AudioTags) async throws {
        guard let ffmpeg = ToolLocator.ffmpegExecutableURL() else { throw SpotifyStagingError.ffmpegMissing }
        let args = ["-nostdin", "-hide_banner", "-n", "-i", source.path, "-map", "0:a", "-map", "0:v?", "-c", "copy", "-map_metadata", "0"]
        let out = try await ProcessRunner.run(ffmpeg, args + tags.ffmpegArgs + [target.path])
        guard out.status == 0 else {
            throw SpotifyStagingError.ffmpeg(YtDlpDownloader.conciseError(from: out.stderrString) ?? "ffmpeg exited with code \(out.status)")
        }
    }
}
