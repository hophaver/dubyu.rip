import Foundation

struct SpotifyCredentials: Sendable {
    let clientId: String
    let clientSecret: String
}

struct AppleMusicCredentials: Sendable {
    let teamId: String
    let keyId: String
    let privateKeyPEM: String
}

enum AppSecretsError: LocalizedError {
    case missing(String)

    var errorDescription: String? {
        switch self {
        case .missing(let key):
            return "Missing secret: \(key). Configure it in Settings (⌘,) or set environment variables."
        }
    }
}

enum AppSecretsLoader {
    private static let plistName = "Secrets"

    // UserDefaults keys
    enum Keys {
        static let spotifyClientId = "spotify_client_id"
        static let spotifyClientSecret = "spotify_client_secret"
        static let appleMusicTeamId = "apple_music_team_id"
        static let appleMusicKeyId = "apple_music_key_id"
        static let appleMusicPrivateKeyPEM = "apple_music_private_key_pem"
        static let appleMusicPrivateKeyPath = "apple_music_private_key_path"
        static let githubToken = "github_token"
        static let enabledSources = "enabled_playlist_sources"
    }

    static func githubToken() -> String? {
        if let u = userDefaultsStr(Keys.githubToken) { return u }
        if let e = envStr("GH_TOKEN") ?? envStr("GITHUB_TOKEN") { return e }
        if let d = plistDictionary(), let p = plistStr(d, "GITHUB_TOKEN") as String?, !p.isEmpty { return p }
        if let k = keychainGitToken(), !k.isEmpty { return k }
        return nil
    }

    private static func keychainGitToken() -> String? {
        let process = Process()
        let inPipe = Pipe()
        let outPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["credential", "fill"]
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let input = "protocol=https\nhost=github.com\n\n"
            inPipe.fileHandleForWriting.write(Data(input.utf8))
            inPipe.fileHandleForWriting.closeFile()
            process.waitUntilExit()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self)
            for line in text.components(separatedBy: .newlines) {
                if line.hasPrefix("password=") {
                    let pwd = String(line.dropFirst("password=".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !pwd.isEmpty { return pwd }
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    static func saveGithubToken(_ token: String) {
        UserDefaults.standard.set(token.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.githubToken)
    }

    private static func plistDictionary() -> [String: Any]? {
        let candidates: [URL] = [
            Bundle.main.url(forResource: plistName, withExtension: "plist"),
            Bundle.module.url(forResource: plistName, withExtension: "plist"),
            URL(fileURLWithPath: "Secrets.plist")
        ].compactMap { $0 }

        guard let url = candidates.first,
              let data = try? Data(contentsOf: url),
              let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = obj as? [String: Any]
        else { return nil }

        return dict
    }

    private static func userDefaultsStr(_ k: String) -> String? {
        let v = UserDefaults.standard.string(forKey: k)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return v.isEmpty ? nil : v
    }

    private static func envStr(_ k: String) -> String? {
        let v = ProcessInfo.processInfo.environment[k]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return v.isEmpty ? nil : v
    }

    private static func plistStr(_ dict: [String: Any], _ k: String) -> String {
        (dict[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func merged(udKey: String, envKey: String, plistKey: String, dict: [String: Any]?) -> String {
        if let u = userDefaultsStr(udKey) { return u }
        if let e = envStr(envKey) { return e }
        if let d = dict {
            let p = plistStr(d, plistKey)
            if !p.isEmpty { return p }
        }
        return ""
    }

    static func cleanPEM(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "\\n", with: "\n")
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
        return s
    }

    static func isSpotifyConfigured() -> Bool {
        (try? spotify()) != nil
    }

    static func isAppleMusicConfigured() -> Bool {
        (try? appleMusic()) != nil
    }

    static func isSoundCloudConfigured() -> Bool {
        true
    }

    static func saveSpotify(clientId: String, clientSecret: String) {
        UserDefaults.standard.set(clientId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.spotifyClientId)
        UserDefaults.standard.set(clientSecret.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.spotifyClientSecret)
    }

    static func clearSpotify() {
        UserDefaults.standard.removeObject(forKey: Keys.spotifyClientId)
        UserDefaults.standard.removeObject(forKey: Keys.spotifyClientSecret)
    }

    static func saveAppleMusic(teamId: String, keyId: String, privateKeyPEM: String) {
        UserDefaults.standard.set(teamId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.appleMusicTeamId)
        UserDefaults.standard.set(keyId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.appleMusicKeyId)
        UserDefaults.standard.set(cleanPEM(privateKeyPEM), forKey: Keys.appleMusicPrivateKeyPEM)
    }

    static func clearAppleMusic() {
        UserDefaults.standard.removeObject(forKey: Keys.appleMusicTeamId)
        UserDefaults.standard.removeObject(forKey: Keys.appleMusicKeyId)
        UserDefaults.standard.removeObject(forKey: Keys.appleMusicPrivateKeyPEM)
        UserDefaults.standard.removeObject(forKey: Keys.appleMusicPrivateKeyPath)
    }

    static func resetAllSecrets() {
        clearSpotify()
        clearAppleMusic()
        UserDefaults.standard.removeObject(forKey: Keys.githubToken)
        UserDefaults.standard.removeObject(forKey: Keys.enabledSources)
    }

    static func spotify() throws -> SpotifyCredentials {
        let dict = plistDictionary()
        let id = merged(udKey: Keys.spotifyClientId, envKey: "SPOTIFY_CLIENT_ID", plistKey: "SPOTIFY_CLIENT_ID", dict: dict)
        let secret = merged(udKey: Keys.spotifyClientSecret, envKey: "SPOTIFY_CLIENT_SECRET", plistKey: "SPOTIFY_CLIENT_SECRET", dict: dict)
        if id.isEmpty { throw AppSecretsError.missing("SPOTIFY_CLIENT_ID") }
        if secret.isEmpty { throw AppSecretsError.missing("SPOTIFY_CLIENT_SECRET") }
        return SpotifyCredentials(clientId: id, clientSecret: secret)
    }

    static func appleMusic() throws -> AppleMusicCredentials {
        let dict = plistDictionary()
        let team = merged(udKey: Keys.appleMusicTeamId, envKey: "APPLE_MUSIC_TEAM_ID", plistKey: "APPLE_MUSIC_TEAM_ID", dict: dict)
        let keyId = merged(udKey: Keys.appleMusicKeyId, envKey: "APPLE_MUSIC_KEY_ID", plistKey: "APPLE_MUSIC_KEY_ID", dict: dict)

        var pem = merged(udKey: Keys.appleMusicPrivateKeyPEM, envKey: "APPLE_MUSIC_PRIVATE_KEY_PEM", plistKey: "APPLE_MUSIC_PRIVATE_KEY_PEM", dict: dict)
        if pem.isEmpty, let path = userDefaultsStr(Keys.appleMusicPrivateKeyPath) ?? envStr("APPLE_MUSIC_PRIVATE_KEY_PATH") {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            pem = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
        if pem.isEmpty, let d = dict {
            let path = plistStr(d, "APPLE_MUSIC_PRIVATE_KEY_PATH")
            if !path.isEmpty {
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                pem = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            }
        }

        pem = cleanPEM(pem)

        if team.isEmpty { throw AppSecretsError.missing("APPLE_MUSIC_TEAM_ID") }
        if keyId.isEmpty { throw AppSecretsError.missing("APPLE_MUSIC_KEY_ID") }
        if pem.isEmpty { throw AppSecretsError.missing("APPLE_MUSIC_PRIVATE_KEY_PEM or APPLE_MUSIC_PRIVATE_KEY_PATH") }

        return AppleMusicCredentials(teamId: team, keyId: keyId, privateKeyPEM: pem)
    }
}
