import CryptoKit
import Foundation
import XCTest
@testable import RecognitionStudy

final class RecognitionStudyCollectionConfigurationTests: XCTestCase {
    func testConfigurationRequiresExactConsentBytesAndPublicKey() throws {
        let config = try makeConfiguration()
        XCTAssertEqual(config.consentText, Self.consent)
        XCTAssertEqual(config.trustedPublicKeysByID["study-key-v1"]?.count, 32)
        XCTAssertThrowsError(try makeConfiguration(text: Self.consent + "\n")) {
            XCTAssertEqual(
                $0 as? RecognitionStudyCollectionConfigurationError,
                .consentDigestMismatch
            )
        }
        XCTAssertThrowsError(try makeConfiguration(key: Data(repeating: 1, count: 31)))
    }

    func testConfigurationRejectsForeignOriginAndAdministrativeClientKey() throws {
        XCTAssertThrowsError(try makeConfiguration(baseURL: "https://other.invalid"))
        XCTAssertThrowsError(try makeConfiguration(baseURL: "https://pausvvwoazbvmzyrebwl.supabase.co:8443"))
        XCTAssertThrowsError(try makeConfiguration(baseURL: "https://pausvvwoazbvmzyrebwl.supabase.co/path"))
        XCTAssertThrowsError(try makeConfiguration(publishableKey: "sb_secret_not-for-a-client"))
        let payload = Data(#"{"role":"service_role"}"#.utf8).base64EncodedString()
        XCTAssertThrowsError(try makeConfiguration(publishableKey: "header.\(payload).signature"))
    }

    func testPropertyListDecodesOnlyPinnedConfiguration() throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: [
                "baseURL": "https://pausvvwoazbvmzyrebwl.supabase.co",
                "publishableKey": "sb_publishable_test",
                "trustedPublicKeysByID": [
                    "study-key-v1": Data(repeating: 1, count: 32).base64EncodedString()
                ],
                "consentText": Self.consent,
                "presentationID": "personal-study-v1",
                "presentationSHA256": Self.digest
            ], format: .xml, options: 0
        )
        let config = try RecognitionStudyCollectionConfiguration.decodePropertyList(data)
        XCTAssertEqual(config.presentationID, "personal-study-v1")
        XCTAssertEqual(config.presentationSHA256, Self.digest)
        XCTAssertThrowsError(
            try RecognitionStudyCollectionConfiguration.decodePropertyList(
                Data(repeating: 0, count: 128 * 1024 + 1)
            )
        )
    }

    private static let consent = "Optional prompted handwriting contribution."
    private static var digest: String {
        SHA256.hash(data: Data(consent.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
    private func makeConfiguration(
        baseURL: String = "https://pausvvwoazbvmzyrebwl.supabase.co",
        publishableKey: String = "sb_publishable_test",
        text: String = RecognitionStudyCollectionConfigurationTests.consent,
        key: Data = Data(repeating: 1, count: 32)
    ) throws -> RecognitionStudyCollectionConfiguration {
        try RecognitionStudyCollectionConfiguration(
            baseURL: XCTUnwrap(URL(string: baseURL)),
            publishableKey: publishableKey,
            trustedPublicKeysByID: ["study-key-v1": key],
            consentText: text,
            presentationID: "personal-study-v1",
            presentationSHA256: Self.digest
        )
    }
}
