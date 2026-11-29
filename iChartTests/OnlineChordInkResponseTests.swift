import Foundation
import XCTest
@testable import iChart

final class OnlineChordInkResponseTests: XCTestCase {
    func testRecognizedLiteralChordHasExplicitProviderEvidenceWithoutNativeConfidence() throws {
        let id = UUID()
        let result = try XCTUnwrap(OnlineChordInkResponse.result(from: response(id: id, chord: "Bb∆7"), requestID: id))
        XCTAssertEqual(result.match?.symbol, ChordRecognitionCompendium.match("Bb∆7")?.symbol)
        XCTAssertEqual(result.onlineEvidence, OnlineChordInkEvidence(provider: "openai", model: "gpt-6-luna"))
        XCTAssertEqual(result.confidence, 0)
        XCTAssertTrue(result.glyphCandidates.isEmpty)
        XCTAssertNil(result.trustEvidence)
    }

    func testSlashBassIsPreservedWhenActuallyReturned() throws {
        let id = UUID()
        let result = try XCTUnwrap(OnlineChordInkResponse.result(from: response(id: id, chord: "Db9/E"), requestID: id))
        XCTAssertEqual(result.match?.symbol, ChordRecognitionCompendium.match("Db9/E")?.symbol)
        XCTAssertEqual(result.rawCandidates.count, 1)
    }

    func testUncertainNoMatchNullAndUnsupportedStringsFallBack() {
        let id = UUID()
        for status in ["uncertain", "no_match", "refusal", "incomplete"] {
            XCTAssertNil(OnlineChordInkResponse.result(from: response(id: id, status: status), requestID: id))
        }
        for invalid in ["", " C", "C\nG", "C | G", "probably C", "B♭ $", String(repeating: "C", count: 81)] {
            XCTAssertNil(OnlineChordInkResponse.result(from: response(id: id, chord: invalid), requestID: id), invalid)
        }
        XCTAssertNil(OnlineChordInkResponse.result(from: response(id: id, chord: nil), requestID: id))
    }

    func testSourceRequestIdentityAndProviderAreValidated() {
        let id = UUID()
        XCTAssertNil(OnlineChordInkResponse.result(from: response(id: UUID()), requestID: id))
        XCTAssertNil(OnlineChordInkResponse.result(from: response(id: id, provider: "other"), requestID: id))
        XCTAssertNil(OnlineChordInkResponse.result(from: response(id: id, model: "client-supplied"), requestID: id))
    }

    func testAlternativesAreSupportedBoundedAndDeduplicatedByParsedSpelling() throws {
        let id = UUID()
        let result = try XCTUnwrap(OnlineChordInkResponse.result(
            from: response(id: id, alternatives: ["C", "C", "G7"]), requestID: id))
        XCTAssertEqual(result.rawCandidates, ["C", "G7"])
        XCTAssertNil(OnlineChordInkResponse.result(from: response(id: id, alternatives: ["G", "D", "E", "F"]), requestID: id))
        XCTAssertNil(OnlineChordInkResponse.result(from: response(id: id, alternatives: ["G", "not a chord"]), requestID: id))
    }

    func testUnexpectedFieldsAndOversizedBodiesAreRejected() throws {
        let id = UUID()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: response(id: id)) as? [String: Any])
        object["chartTitle"] = "must not be part of the wire contract"
        XCTAssertNil(OnlineChordInkResponse.result(from: try JSONSerialization.data(withJSONObject: object), requestID: id))
        XCTAssertNil(OnlineChordInkResponse.result(from: Data(repeating: 32, count: 16 * 1_024 + 1), requestID: id))
        XCTAssertNil(OnlineChordInkResponse.result(from: Data("not JSON".utf8), requestID: id))
    }

    func testChordRepeatRemainsAValidSingleTargetRead() {
        let id = UUID()
        XCTAssertEqual(OnlineChordInkResponse.result(from: response(id: id, chord: "%"), requestID: id)?.match?.symbol,
                       ChordRecognitionCompendium.match("%")?.symbol)
    }

    private func response(id: UUID, status: String = "recognized", chord: String? = "C",
                          alternatives: [String] = [], provider: String = "openai", model: String = "gpt-6-luna") -> Data {
        try! JSONSerialization.data(withJSONObject: [
            "requestID": id.uuidString, "status": status, "chord": chord as Any? ?? NSNull(),
            "alternatives": alternatives, "provider": provider, "model": model
        ])
    }
}
