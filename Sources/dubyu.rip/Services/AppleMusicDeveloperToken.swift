import CryptoKit
import Foundation

enum AppleMusicDeveloperTokenError: Error {
    case encoding
    case signing
}

enum AppleMusicDeveloperToken {
    static func makeJWT(credentials: AppleMusicCredentials, validFor: TimeInterval = 5 * 24 * 60 * 60) throws -> String {
        let key: P256.Signing.PrivateKey
        do {
            key = try P256.Signing.PrivateKey(pemRepresentation: credentials.privateKeyPEM)
        } catch {
            throw AppleMusicDeveloperTokenError.signing
        }

        let headerDict: [String: String] = ["alg": "ES256", "kid": credentials.keyId, "typ": "JWT"]
        let now = Date()
        let iat = Int(now.timeIntervalSince1970)
        let exp = Int(now.addingTimeInterval(validFor).timeIntervalSince1970)
        let payloadDict: [String: Any] = ["iss": credentials.teamId, "iat": iat, "exp": exp]

        guard let headerData = try? JSONSerialization.data(withJSONObject: headerDict),
              let payloadData = try? JSONSerialization.data(withJSONObject: payloadDict)
        else {
            throw AppleMusicDeveloperTokenError.encoding
        }

        let signingInput = base64URLEncode(headerData) + "." + base64URLEncode(payloadData)
        guard let signingData = signingInput.data(using: .utf8) else {
            throw AppleMusicDeveloperTokenError.encoding
        }

        let signature = try key.signature(for: signingData)
        let token = signingInput + "." + base64URLEncode(Data(signature.rawRepresentation))
        return token
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
