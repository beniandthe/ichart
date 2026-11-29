import XCTest
@testable import iChart

final class OnlineChordInkPolicyTests: XCTestCase {
    private func result(_ text: String = "Bb∆7") -> ChordInkRecognitionResult {
        ChordInkRecognitionResult(
            rawCandidates: [text], glyphCandidates: [],
            match: ChordRecognitionCompendium.match(text), confidence: 0,
            onlineEvidence: .init(provider: "openai", model: "gpt-6-luna")
        )
    }

    func testParsedOnlineReadUsesExplicitProviderDecisionWithoutNativeScore() {
        let read = result()
        let decision = ChordInkRecognitionPolicy.decision(for: read)
        XCTAssertEqual(decision.action, .trusted)
        XCTAssertEqual(decision.acceptedText, read.match?.displayText)
        XCTAssertEqual(read.confidence, 0)
        XCTAssertTrue(read.glyphCandidates.isEmpty)
        XCTAssertNil(read.trustEvidence)
    }

    func testTerraReadUsesOnlineDecisionWithoutPretendingToHaveNativeConfidence() {
        var read = result("Cmaj7")
        read.onlineEvidence = .init(provider: "openai", model: "gpt-6.1-terra")
        let decision = ChordInkRecognitionPolicy.decision(for: read)
        XCTAssertEqual(decision.action, .trusted)
        XCTAssertEqual(decision.acceptedText, read.match?.displayText)
        XCTAssertEqual(decision.reason, "Online chord read.")
        XCTAssertEqual(read.confidence, 0)
        XCTAssertTrue(read.glyphCandidates.isEmpty)
        XCTAssertNil(read.trustEvidence)
    }

    func testPartialEraseReviewCannotBeBypassedByCloud() {
        for model in OnlineChordInkResponse.supportedModels {
            var read = result()
            read.onlineEvidence = .init(provider: "openai", model: model)
            read.requiresEditReview = true
            XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: read).action, .confirm, model)
        }
    }

    func testUnclearTriangleReviewCannotBeBypassedByCloud() {
        for model in OnlineChordInkResponse.supportedModels {
            var read = result()
            read.onlineEvidence = .init(provider: "openai", model: model)
            read.requiresTriangleQualityReview = true
            XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: read).action, .confirm, model)
        }
    }

    func testUnknownModelCannotUseOnlineTrustEvenWithTheCorrectProvider() {
        var read = result("Cmaj7")
        read.onlineEvidence = .init(provider: "openai", model: "unsupported-model")
        XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: read).action, .confirm)
    }

    func testUnsupportedProviderOrMissingMatchCannotAutoRender() {
        var read = result()
        read.onlineEvidence = .init(provider: "unknown", model: "unknown")
        XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: read).action, .confirm)
        read = result("not-a-chord")
        XCTAssertNil(read.match)
        XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: read).action, .confirm)
    }

    func testOnlineProvenanceAppliesOnlyToTheRecognizedChord() {
        let read = result("Cmaj7")
        XCTAssertTrue(read.fallbackPipelineVersion(for: "Cmaj7")?.contains("online:openai@gpt-6-luna") == true)
        XCTAssertNil(read.fallbackPipelineVersion(for: "D7"))
        var offered = read
        offered.rawCandidates.append("D7")
        XCTAssertTrue(offered.fallbackPipelineVersion(for: "D7")?.contains("online:openai@gpt-6-luna") == true)
        XCTAssertNil(offered.fallbackPipelineVersion(for: "E7"))
        var local = read
        local.onlineEvidence = nil
        XCTAssertNil(local.fallbackPipelineVersion(for: "Cmaj7"))
    }
}
