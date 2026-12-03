import CryptoKit
import Foundation

enum RecognitionStudyCollectionConfigurationError: Error, Equatable {
    case missingConfiguration
    case invalidConfiguration
    case consentDigestMismatch
}

/// Public collection configuration. Signing private keys and account credentials
/// are never configuration inputs and must not be bundled with this target.
struct RecognitionStudyCollectionConfiguration: Sendable {
    static let productionHost = "pausvvwoazbvmzyrebwl.supabase.co"

    let baseURL: URL
    let httpConfiguration: RecognitionStudyCaptureHTTPConfiguration
    let trustedPublicKeysByID: [String: Data]
    let consentText: String
    let presentationID: String
    let presentationSHA256: String

    init(
        baseURL: URL,
        publishableKey: String,
        trustedPublicKeysByID: [String: Data],
        consentText: String,
        presentationID: String,
        presentationSHA256: String,
        allowedHosts: Set<String> = [Self.productionHost]
    ) throws {
        let http = try RecognitionStudyCaptureHTTPConfiguration(
            baseURL: baseURL,
            publishableKey: publishableKey
        )
        guard let host = baseURL.host?.lowercased(),
              allowedHosts.contains(host),
              Self.isPublicClientKey(publishableKey),
              baseURL.port == nil || baseURL.port == 443,
              !trustedPublicKeysByID.isEmpty,
              trustedPublicKeysByID.count <= 8,
              trustedPublicKeysByID.allSatisfy({ key, data in
                  Self.isIdentifier(key) && data.count == 32
              }),
              !consentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              consentText.utf8.count <= 64 * 1024,
              Self.isIdentifier(presentationID) else {
            throw RecognitionStudyCollectionConfigurationError.invalidConfiguration
        }
        _ = try RecognitionStudySHA256(canonicalString: presentationSHA256)
        let digest = SHA256.hash(data: Data(consentText.utf8))
            .map { String(format: "%02x", $0) }.joined()
        guard digest == presentationSHA256 else {
            throw RecognitionStudyCollectionConfigurationError.consentDigestMismatch
        }
        self.baseURL = baseURL
        self.httpConfiguration = http
        self.trustedPublicKeysByID = trustedPublicKeysByID
        self.consentText = consentText
        self.presentationID = presentationID
        self.presentationSHA256 = presentationSHA256
    }

    static func load(bundle: Bundle = .main) throws -> Self {
        guard let url = bundle.url(
            forResource: "RecognitionStudyCollection", withExtension: "plist"
        ) else {
            throw RecognitionStudyCollectionConfigurationError.missingConfiguration
        }
        let metadata = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = metadata.fileSize, size > 0, size <= 128 * 1024 else {
            throw RecognitionStudyCollectionConfigurationError.invalidConfiguration
        }
        return try decodePropertyList(Data(contentsOf: url))
    }

    static func decodePropertyList(_ data: Data) throws -> Self {
        guard data.count <= 128 * 1024 else {
            throw RecognitionStudyCollectionConfigurationError.invalidConfiguration
        }
        let wire = try PropertyListDecoder().decode(Wire.self, from: data)
        guard let baseURL = URL(string: wire.baseURL) else {
            throw RecognitionStudyCollectionConfigurationError.invalidConfiguration
        }
        var keys: [String: Data] = [:]
        for (id, encoded) in wire.trustedPublicKeysByID {
            guard let raw = Data(base64Encoded: encoded),
                  raw.base64EncodedString() == encoded else {
                throw RecognitionStudyCollectionConfigurationError.invalidConfiguration
            }
            keys[id] = raw
        }
        return try Self(
            baseURL: baseURL,
            publishableKey: wire.publishableKey,
            trustedPublicKeysByID: keys,
            consentText: wire.consentText,
            presentationID: wire.presentationID,
            presentationSHA256: wire.presentationSHA256
        )
    }

    private static func isPublicClientKey(_ value: String) -> Bool {
        if value.hasPrefix("sb_publishable_") {
            return value.utf8.count > "sb_publishable_".utf8.count
        }
        // Legacy anon JWTs remain public client keys. Reject service_role and
        // secret keys rather than accidentally embedding administrative access.
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return false }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let bytes = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            return false
        }
        return object["role"] as? String == "anon"
    }

    private static func isIdentifier(_ value: String) -> Bool {
        guard (1...128).contains(value.utf8.count),
              let first = value.utf8.first,
              (48...57).contains(first) || (97...122).contains(first) else {
            return false
        }
        return value.utf8.allSatisfy {
            (48...57).contains($0) || (97...122).contains($0)
                || $0 == 45 || $0 == 46 || $0 == 95
        }
    }

    private struct Wire: Decodable {
        let baseURL: String
        let publishableKey: String
        let trustedPublicKeysByID: [String: String]
        let consentText: String
        let presentationID: String
        let presentationSHA256: String
    }
}
