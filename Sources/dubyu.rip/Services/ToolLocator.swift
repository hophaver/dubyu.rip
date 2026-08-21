import Foundation

enum ToolLocator {
    static func bundledBinariesDirectory() -> URL? {
        let candidates: [URL?] = [
            Bundle.module.url(forResource: "Binaries", withExtension: nil, subdirectory: "Resources"),
            Bundle.module.url(forResource: "Binaries", withExtension: nil),
            Bundle.module.resourceURL?.appendingPathComponent("Resources/Binaries", isDirectory: true),
            Bundle.module.resourceURL?.appendingPathComponent("Binaries", isDirectory: true),
            Bundle.main.url(forResource: "Binaries", withExtension: nil, subdirectory: "Resources"),
            Bundle.main.url(forResource: "Binaries", withExtension: nil),
            Bundle.main.resourceURL?.appendingPathComponent("Resources/Binaries", isDirectory: true),
            Bundle.main.resourceURL?.appendingPathComponent("Binaries", isDirectory: true),
            Bundle.main.resourceURL?.appendingPathComponent("Contents/Resources/Binaries", isDirectory: true)
        ]

        for candidate in candidates.compactMap({ $0 }) {
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private static func searchPaths() -> [String] {
        var directories: [String] = []
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            directories.append(contentsOf: pathEnv.split(separator: ":").map(String.init))
        }
        let home = NSHomeDirectory()
        let defaults = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/opt/local/bin",
            "\(home)/.local/bin",
            "\(home)/bin",
            "/usr/bin",
            "/bin"
        ]
        for dir in defaults {
            if !directories.contains(dir) {
                directories.append(dir)
            }
        }
        return directories
    }

    static func findExecutable(names: [String]) -> URL? {
        if let dir = bundledBinariesDirectory() {
            for name in names {
                let u = dir.appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: u.path) { return u }
            }
        }

        for dir in searchPaths() {
            for name in names {
                let p = (dir as NSString).appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: p) {
                    return URL(fileURLWithPath: p)
                }
            }
        }
        return nil
    }

    static func ytDlpExecutableURL() -> URL? {
        findExecutable(names: ["yt-dlp_macos", "yt-dlp"])
    }

    static func ffmpegExecutableURL() -> URL? {
        findExecutable(names: ["ffmpeg"])
    }
}
