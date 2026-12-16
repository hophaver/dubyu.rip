import Foundation

/// Instance settings. Opt-in: the hosted api.cobalt.tools requires a Turnstile JWT and
/// is not meant for third-party clients, so there is no default instance.
struct CobaltSettings: Equatable, Sendable {
    enum AuthScheme: String, CaseIterable, Identifiable, Sendable {
        case apiKey = "Api-Key"
        case bearer = "Bearer"
        var id: String { rawValue }
    }

    var instanceURL: String
    var apiKey: String
    var authScheme: AuthScheme

    static let empty = CobaltSettings(instanceURL: "", apiKey: "", authScheme: .apiKey)

    private enum Keys {
        static let url = "cobalt_instance_url"
        static let key = "cobalt_api_key"
        static let scheme = "cobalt_auth_scheme"
    }

    var baseURL: URL? {
        var s = instanceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        guard let u = URL(string: s), u.host != nil, ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        return u
    }

    var isConfigured: Bool { baseURL != nil }

    var authorizationHeader: String? {
        let k = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return k.isEmpty ? nil : "\(authScheme.rawValue) \(k)"
    }

    static func load(_ defaults: UserDefaults = .standard) -> CobaltSettings {
        CobaltSettings(
            instanceURL: defaults.string(forKey: Keys.url) ?? "",
            apiKey: defaults.string(forKey: Keys.key) ?? "",
            authScheme: AuthScheme(rawValue: defaults.string(forKey: Keys.scheme) ?? "") ?? .apiKey
        )
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(instanceURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.url)
        defaults.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.key)
        defaults.set(authScheme.rawValue, forKey: Keys.scheme)
    }
}

enum CobaltResponse: Equatable, Sendable {
    /// `tunnel` or `redirect`.
    case file(url: URL, filename: String?)
    /// `picker`: only the optional background audio is usable for audio mode.
    case picker(audio: URL?, filename: String?)
    case localProcessing
    case error(code: String, service: String?)
}

enum CobaltError: LocalizedError, Equatable {
    case notConfigured
    case api(code: String, service: String?)
    case unsupported(String)
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "No cobalt instance configured."
        case .api(let code, let service): return "cobalt: " + CobaltClient.message(for: code, service: service)
        case .unsupported(let what): return "cobalt: \(what)"
        case .http(let status): return "cobalt: HTTP \(status)"
        }
    }
}

struct CobaltClient: Sendable {
    let settings: CobaltSettings
    var session: URLSession = .shared

    struct Info: Equatable, Sendable {
        let version: String
        let services: [String]
    }

    static func audioFormat(for format: AudioFormat) -> String {
        switch format {
        case .mp3: return "mp3"
        case .opus: return "opus"
        case .best, .m4a, .flac: return "best"
        }
    }

    func makeRequest(url: String, format: AudioFormat) throws -> URLRequest {
        guard let base = settings.baseURL else { throw CobaltError.notConfigured }
        var req = URLRequest(url: base)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("dubyu.rip", forHTTPHeaderField: "User-Agent")
        if let auth = settings.authorizationHeader { req.setValue(auth, forHTTPHeaderField: "Authorization") }
        var body: [String: Any] = [
            "url": url,
            "downloadMode": "audio",
            "audioFormat": Self.audioFormat(for: format),
            "filenameStyle": "basic",
        ]
        if format == .mp3 { body["audioBitrate"] = "320" }
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return req
    }

    static func parse(_ data: Data) throws -> CobaltResponse {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = json["status"] as? String else {
            throw CobaltError.unsupported("unreadable response")
        }
        switch status {
        case "tunnel", "redirect", "stream":
            guard let s = json["url"] as? String, let u = URL(string: s) else { throw CobaltError.unsupported("missing url") }
            return .file(url: u, filename: json["filename"] as? String)
        case "picker":
            let audio = (json["audio"] as? String).flatMap(URL.init(string:))
            return .picker(audio: audio, filename: json["audioFilename"] as? String)
        case "local-processing":
            return .localProcessing
        case "error":
            let err = json["error"] as? [String: Any]
            let ctx = err?["context"] as? [String: Any]
            return .error(code: (err?["code"] as? String) ?? "unknown", service: ctx?["service"] as? String)
        default:
            throw CobaltError.unsupported("unknown status “\(status)”")
        }
    }

    static func message(for code: String, service: String?) -> String {
        let c = code.lowercased()
        if c.contains("auth") && c.contains("jwt") { return "instance requires a Turnstile session (not usable from apps). Use your own instance or an API key." }
        if c.contains("auth") && (c.contains("missing") || c.contains("invalid") || c.contains("not_found")) { return "instance rejected the API key." }
        if c.contains("rate_exceeded") { return "rate limited by the instance." }
        if c.contains("service.unsupported") || c.contains("link.unsupported") { return "\(service ?? "this service") is not supported." }
        if c.contains("service.disabled") { return "\(service ?? "this service") is disabled on this instance." }
        if c.contains("link.invalid") { return "invalid link." }
        if c.contains("content.too_long") { return "content is too long for this instance." }
        if c.contains("fetch") { return "instance could not fetch the media." }
        if c.contains("youtube.login") || c.contains("age") || c.contains("private") { return "content is private, age-restricted or needs login." }
        return code
    }

    /// Resolves a link to a downloadable audio URL.
    func resolve(url: String, format: AudioFormat) async throws -> (url: URL, filename: String?) {
        let req = try makeRequest(url: url, format: format)
        let (data, _) = try await session.data(for: req)
        let parsed = try Self.parse(data)
        switch parsed {
        case .file(let u, let name):
            return (u, name)
        case .picker(let audio?, let name):
            return (audio, name)
        case .picker(nil, _):
            throw CobaltError.unsupported("link has no audio")
        case .localProcessing:
            throw CobaltError.unsupported("instance requires local processing")
        case .error(let code, let service):
            throw CobaltError.api(code: code, service: service)
        }
    }

    /// `GET /`: version + supported services. Used by the Settings “Test” button.
    func info() async throws -> Info {
        guard let base = settings.baseURL else { throw CobaltError.notConfigured }
        var req = URLRequest(url: base)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { throw CobaltError.http(http.statusCode) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cobalt = json["cobalt"] as? [String: Any] else { throw CobaltError.unsupported("not a cobalt instance") }
        return Info(version: (cobalt["version"] as? String) ?? "?", services: (cobalt["services"] as? [String]) ?? [])
    }

    /// Downloads audio for `url` to `destinationDir/<baseName>.<ext>`, converting with ffmpeg
    /// when cobalt cannot produce the requested container (m4a / flac).
    func downloadAudio(
        url: String,
        baseName: String,
        format: AudioFormat,
        destinationDir: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let (fileURL, filename) = try await resolve(url: url, format: format)
        onProgress?(0.3)
        let (tmp, response) = try await session.download(from: fileURL)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: tmp)
            throw CobaltError.http(http.statusCode)
        }
        onProgress?(0.85)
        var ext = (filename as NSString?)?.pathExtension.lowercased() ?? ""
        if ext.isEmpty { ext = Self.audioFormat(for: format) == "best" ? "opus" : Self.audioFormat(for: format) }
        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let downloaded = destinationDir.appendingPathComponent("\(baseName).\(ext)")
        try? FileManager.default.removeItem(at: downloaded)
        try FileManager.default.moveItem(at: tmp, to: downloaded)

        let wanted: String? = {
            switch format {
            case .m4a: return "m4a"
            case .flac: return "flac"
            default: return nil
            }
        }()
        guard let wanted, wanted != ext, let ffmpeg = ToolLocator.ffmpegExecutableURL() else { return downloaded }
        let target = destinationDir.appendingPathComponent("\(baseName).\(wanted)")
        let codec = wanted == "flac" ? ["-c:a", "flac"] : ["-c:a", "aac", "-b:a", "256k"]
        let out = try await ProcessRunner.run(ffmpeg, ["-nostdin", "-v", "error", "-y", "-i", downloaded.path, "-vn"] + codec + [target.path])
        guard out.status == 0 else { return downloaded }
        try? FileManager.default.removeItem(at: downloaded)
        return target
    }
}
