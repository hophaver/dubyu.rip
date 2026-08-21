import AppKit
import Foundation

public struct GitHubRelease: Decodable, Equatable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlUrl: String
    public let publishedAt: String?
    public let zipDownloadURL: URL?
    public let apiAssetURL: URL?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlUrl = "html_url"
        case publishedAt = "published_at"
        case assets
    }

    struct Asset: Codable {
        let name: String
        let url: String?
        let browserDownloadUrl: String

        enum CodingKeys: String, CodingKey {
            case name
            case url
            case browserDownloadUrl = "browser_download_url"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tagName = try container.decode(String.self, forKey: .tagName)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        self.body = try container.decodeIfPresent(String.self, forKey: .body)
        self.htmlUrl = try container.decode(String.self, forKey: .htmlUrl)
        self.publishedAt = try container.decodeIfPresent(String.self, forKey: .publishedAt)

        if let assets = try container.decodeIfPresent([Asset].self, forKey: .assets),
           let zipAsset = assets.first(where: { $0.name.hasSuffix(".zip") }) ?? assets.first {
            self.zipDownloadURL = URL(string: zipAsset.browserDownloadUrl)
            self.apiAssetURL = zipAsset.url.flatMap(URL.init(string:))
        } else {
            self.zipDownloadURL = nil
            self.apiAssetURL = nil
        }
    }

    public init(tagName: String, name: String?, body: String?, htmlUrl: String, publishedAt: String?, zipDownloadURL: URL?, apiAssetURL: URL? = nil) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlUrl = htmlUrl
        self.publishedAt = publishedAt
        self.zipDownloadURL = zipDownloadURL
        self.apiAssetURL = apiAssetURL
    }
}

public enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate(version: String)
    case updateAvailable(release: GitHubRelease)
    case downloading(progress: Double)
    case readyToRestart(appPath: URL)
    case error(message: String)
}

@MainActor
public final class AppUpdateManager: ObservableObject {
    public static let shared = AppUpdateManager()

    public static let repoOwner = "hophaver"
    public static let repoName = "mp3dubloader"

    @Published public var currentVersion: String = "1.2.1"
    @Published public var status: UpdateStatus = .idle
    @Published public var latestRelease: GitHubRelease? = nil
    @Published public var lastCheckedDate: Date? = nil
    @Published public var downloadProgress: Double = 0.0
    @Published public var errorMessage: String? = nil

    private var downloadTask: URLSessionDownloadTask?

    public init() {
        if let bundleVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !bundleVersion.isEmpty {
            self.currentVersion = bundleVersion
        }
    }

    public func checkForUpdates() {
        guard status != .checking else { return }
        status = .checking
        errorMessage = nil

        let urlString = "https://api.github.com/repos/\(Self.repoOwner)/\(Self.repoName)/releases/latest"
        guard let url = URL(string: urlString) else {
            self.status = .error(message: "Invalid releases API URL.")
            return
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("dubyu.rip-updater", forHTTPHeaderField: "User-Agent")
        if let token = AppSecretsLoader.githubToken(), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 15

        Task {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    self.status = .error(message: "No valid server response.")
                    return
                }

                if httpResponse.statusCode == 404 {
                    self.lastCheckedDate = Date()
                    self.status = .upToDate(version: self.currentVersion)
                    return
                }

                guard httpResponse.statusCode == 200 else {
                    self.status = .error(message: "GitHub API returned status \(httpResponse.statusCode).")
                    return
                }

                let decoder = JSONDecoder()
                let release = try decoder.decode(GitHubRelease.self, from: data)
                self.latestRelease = release
                self.lastCheckedDate = Date()

                if isRemoteVersionNewer(remote: release.tagName, local: self.currentVersion) {
                    self.status = .updateAvailable(release: release)
                } else {
                    self.status = .upToDate(version: self.currentVersion)
                }
            } catch {
                self.errorMessage = error.localizedDescription
                self.status = .error(message: "Failed to check for updates: \(error.localizedDescription)")
            }
        }
    }

    public func isRemoteVersionNewer(remote: String, local: String) -> Bool {
        let cleanRemote = remote.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let cleanLocal = local.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))

        let remoteParts = cleanRemote.split(separator: ".").compactMap { Int($0) }
        let localParts = cleanLocal.split(separator: ".").compactMap { Int($0) }

        let maxCount = max(remoteParts.count, localParts.count)
        for i in 0..<maxCount {
            let r = i < remoteParts.count ? remoteParts[i] : 0
            let l = i < localParts.count ? localParts[i] : 0
            if r > l { return true }
            if r < l { return false }
        }
        return false
    }

    public func downloadAndInstallUpdate(release: GitHubRelease) {
        guard release.zipDownloadURL != nil || release.apiAssetURL != nil else {
            if let webURL = URL(string: release.htmlUrl) {
                NSWorkspace.shared.open(webURL)
            }
            return
        }

        status = .downloading(progress: 0.0)
        downloadProgress = 0.0

        Task.detached {
            do {
                let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let zipDest = tempDir.appendingPathComponent("update.zip")

                let token = AppSecretsLoader.githubToken()
                let tempLocalURL: URL
                if let apiURL = release.apiAssetURL, let t = token, !t.isEmpty {
                    var req = URLRequest(url: apiURL)
                    req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
                    req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
                    req.setValue("dubyu.rip-updater", forHTTPHeaderField: "User-Agent")
                    let (downloadedURL, _) = try await URLSession.shared.download(for: req)
                    tempLocalURL = downloadedURL
                } else if let downloadURL = release.zipDownloadURL {
                    let (downloadedURL, _) = try await URLSession.shared.download(from: downloadURL)
                    tempLocalURL = downloadedURL
                } else {
                    throw NSError(domain: "AppUpdateManager", code: 404, userInfo: [NSLocalizedDescriptionKey: "No download URL available."])
                }

                try FileManager.default.moveItem(at: tempLocalURL, to: zipDest)

                // Unzip
                let extractDir = tempDir.appendingPathComponent("extracted")
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

                let unzipProc = Process()
                unzipProc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
                unzipProc.arguments = ["-q", zipDest.path, "-d", extractDir.path]
                try unzipProc.run()
                unzipProc.waitUntilExit()

                // Find .app bundle inside extracted dir
                let items = try FileManager.default.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: nil)
                guard let appBundle = items.first(where: { $0.pathExtension == "app" }) else {
                    await MainActor.run {
                        self.status = .error(message: "No .app bundle found inside downloaded update archive.")
                    }
                    return
                }

                // Determine the correct writable installation destination
                let currentAppURL = Bundle.main.bundleURL
                let isTranslocated = currentAppURL.path.contains("/AppTranslocation/")
                let parentDir = currentAppURL.deletingLastPathComponent().path
                let isParentWritable = FileManager.default.isWritableFile(atPath: parentDir)

                let destinationURL: URL
                if currentAppURL.pathExtension == "app" && !isTranslocated && isParentWritable {
                    destinationURL = currentAppURL
                } else if FileManager.default.isWritableFile(atPath: "/Applications") {
                    destinationURL = URL(fileURLWithPath: "/Applications/dubyu.rip.app")
                } else {
                    let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
                    try? FileManager.default.createDirectory(at: userApps, withIntermediateDirectories: true)
                    destinationURL = userApps.appendingPathComponent("dubyu.rip.app")
                }

                // Safely replace existing destination bundle
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    let backupURL = tempDir.appendingPathComponent("old_app_\(UUID().uuidString).app")
                    _ = try? FileManager.default.moveItem(at: destinationURL, to: backupURL)
                    _ = try? FileManager.default.removeItem(at: destinationURL)
                }

                try FileManager.default.copyItem(at: appBundle, to: destinationURL)

                // Remove quarantine attribute so Gatekeeper runs the app directly without AppTranslocation
                let xattrProc = Process()
                xattrProc.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattrProc.arguments = ["-d", "-r", "com.apple.quarantine", destinationURL.path]
                try? xattrProc.run()
                xattrProc.waitUntilExit()

                await MainActor.run {
                    self.status = .readyToRestart(appPath: destinationURL)
                }
            } catch {
                await MainActor.run {
                    self.status = .error(message: "Download/Install failed: \(error.localizedDescription)")
                }
            }
        }
    }

    public func relaunch(appPath: URL? = nil) {
        let targetURL = appPath ?? Bundle.main.bundleURL
        let openProc = Process()
        openProc.executableURL = URL(fileURLWithPath: "/bin/sh")
        openProc.arguments = [
            "-c",
            "sleep 0.5; /usr/bin/open \"$1\"",
            "sh",
            targetURL.path
        ]
        try? openProc.run()

        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }
}
