import Foundation

enum ToolLocator {
    static func bundledBinariesDirectory() -> URL? {
        if let u = Bundle.module.resourceURL?.appendingPathComponent("Binaries", isDirectory: true),
           FileManager.default.fileExists(atPath: u.path) {
            return u
        }
        if let u = Bundle.main.resourceURL?.appendingPathComponent("Binaries", isDirectory: true),
           FileManager.default.fileExists(atPath: u.path) {
            return u
        }
        return nil
    }

    static func ytDlpExecutableURL() -> URL? {
        if let dir = bundledBinariesDirectory() {
            for name in ["yt-dlp_macos", "yt-dlp"] {
                let u = dir.appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: u.path) { return u }
            }
        }
        let path = "/opt/homebrew/bin/yt-dlp"
        if FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        let intel = "/usr/local/bin/yt-dlp"
        if FileManager.default.isExecutableFile(atPath: intel) {
            return URL(fileURLWithPath: intel)
        }
        return nil
    }

    static func ffmpegExecutableURL() -> URL? {
        if let dir = bundledBinariesDirectory() {
            let u = dir.appendingPathComponent("ffmpeg")
            if FileManager.default.isExecutableFile(atPath: u.path) { return u }
        }
        let path = "/opt/homebrew/bin/ffmpeg"
        if FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        let intel = "/usr/local/bin/ffmpeg"
        if FileManager.default.isExecutableFile(atPath: intel) {
            return URL(fileURLWithPath: intel)
        }
        return nil
    }
}
