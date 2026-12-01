import XCTest
@testable import iChart

final class ChordInkRenderResolutionPolicyTests: XCTestCase {
    func testOnlineReviewShowsActualAlternativeOffersWithoutNativeScores() throws {
        let primary = try XCTUnwrap(ChordRecognitionCompendium.match("Bbmaj7"))
        let result = ChordInkRecognitionResult(
            rawCandidates: ["Bbmaj7", "Bbm7", "Bb7"], glyphCandidates: [],
            match: primary, confidence: 0,
            onlineEvidence: .init(provider: "openai", model: "gpt-6-luna"))
        let resolution = ChordInkRenderResolutionPolicy.resolution(for: result,
            drawingData: Data([1, 2, 3]), correctionMemory: ChordInkUserCorrectionMemory())
        XCTAssertEqual(resolution.candidateTexts,
            [primary.displayText, "Bb-7", "Bb7"])
        XCTAssertEqual(resolution.bestCandidateText, primary.displayText)
        XCTAssertEqual(resolution.decision.action, .trusted)
        XCTAssertEqual(result.confidence, 0)
        XCTAssertTrue(result.candidateScores.isEmpty)
        XCTAssertTrue(result.glyphCandidates.isEmpty)
        XCTAssertNil(result.trustEvidence)
    }

    func testTerraReviewKeepsActualAlternativeOffersVisibleWithoutNativeScores() throws {
        let primary = try XCTUnwrap(ChordRecognitionCompendium.match("Cmaj7"))
        let result = ChordInkRecognitionResult(
            rawCandidates: ["Cmaj7", "C7", "C6/9"], glyphCandidates: [],
            match: primary, confidence: 0,
            onlineEvidence: .init(provider: "openai", model: "gpt-6.1-terra"))
        let resolution = ChordInkRenderResolutionPolicy.resolution(for: result,
            drawingData: Data([1, 2, 3]), correctionMemory: ChordInkUserCorrectionMemory())
        XCTAssertEqual(resolution.candidateTexts, [primary.displayText, "C7", "C6/9"])
        XCTAssertEqual(resolution.decision.action, .trusted)
        XCTAssertEqual(resolution.bestCandidateText, primary.displayText)
        XCTAssertTrue(result.candidateScores.isEmpty)
        XCTAssertEqual(result.confidence, 0)
    }

    func testOnlineReviewKeepsPrimaryFirstNormalizesDuplicateOffersAndBoundsValidAlternatives() throws {
        let primary = try XCTUnwrap(ChordRecognitionCompendium.match("Cmaj7"))
        let result = ChordInkRecognitionResult(
            rawCandidates: ["C∆7", "Cmaj7", "not a chord", "G7", "Db9", "F"],
            glyphCandidates: [], match: primary, confidence: 0,
            onlineEvidence: .init(provider: "openai", model: "gpt-6-luna"))
        XCTAssertEqual(ChordInkRenderResolutionPolicy.candidateTexts(for: result),
            [primary.displayText, "G7", "Db9"])
    }

    func testUnknownOnlineProviderCannotInjectUnscoredAlternativeOffersIntoNativeReview() {
        let result = ChordInkRecognitionResult(
            rawCandidates: ["C", "G7"], glyphCandidates: [],
            match: ChordRecognitionCompendium.match("C"), confidence: 0,
            onlineEvidence: .init(provider: "unknown", model: "unknown"))
        XCTAssertEqual(ChordInkRenderResolutionPolicy.candidateTexts(for: result), ["C"])
        XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: result).action, .confirm)
    }

    func testOnlineOffersDoNotBypassUnclearTriangleOrEditedSourceRequirements() {
        var result = ChordInkRecognitionResult(
            rawCandidates: ["Cmaj7", "C7"], glyphCandidates: [],
            match: ChordRecognitionCompendium.match("Cmaj7"), confidence: 0,
            onlineEvidence: .init(provider: "openai", model: "gpt-6-luna"))
        result.requiresTriangleQualityReview = true
        XCTAssertTrue(ChordInkRenderResolutionPolicy.candidateTexts(for: result).isEmpty)
        XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: result).action, .confirm)
        result.requiresTriangleQualityReview = false
        result.requiresEditReview = true
        XCTAssertEqual(ChordInkRenderResolutionPolicy.candidateTexts(for: result).count, 2)
        XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: result).action, .confirm)
    }

    func testExplicitRootRecoveryReservesVisibleSlotWithoutChangingRecognitionDecision() {
        var result = recognitionResult(
            matchText: "Gb△7",
            confidence: 4.8,
            scores: [
                candidateScore("Gb△7", confidence: 4.8),
                candidateScore("Gb△", confidence: 4.7),
                candidateScore("Gb13", confidence: 4.6)
            ]
        )
        let originalDecision = ChordInkRecognitionPolicy.decision(for: result)
        result.reviewCandidateScores = [candidateScore("Bb△7", confidence: 4.0)]
        result.reviewRootAlternatives = ["Bb△7"]
        XCTAssertEqual(
            Array(ChordInkRenderResolutionPolicy.candidateTexts(for: result).prefix(3)),
            ["Gb△7", "Bb△7", "Gb△"]
        )
        XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: result), originalDecision)
        XCTAssertEqual(result.match?.displayText, "Gb△7")
    }

    func testRootRecoveryPriorityRequiresAnActualReviewScore() {
        var result = recognitionResult(
            matchText: "G",
            confidence: 4.8,
            scores: [candidateScore("G", confidence: 4.8), candidateScore("C", confidence: 4.1)]
        )
        result.reviewRootAlternatives = ["B", "anything else"]
        XCTAssertEqual(ChordInkRenderResolutionPolicy.candidateTexts(for: result), ["G", "C"])
    }

    func testRecognitionActionDecodesLegacyAutoRenderValueAsTrusted() throws {
        let data = Data(#""autoRender""#.utf8)

        let action = try JSONDecoder().decode(ChordInkRecognitionAction.self, from: data)
        let encoded = try JSONEncoder().encode(action)

        XCTAssertEqual(action, .trusted)
        XCTAssertEqual(String(data: encoded, encoding: .utf8), #""trusted""#)
    }

    func testClearTrustedCandidateStaysTrustedWhenMemoryAllowsIt() {
        let drawingData = Data("clear C".utf8)
        let resolution = ChordInkRenderResolutionPolicy.resolution(
            for: recognitionResult(
                matchText: "C",
                confidence: 4.8,
                scores: [
                    candidateScore("C", confidence: 4.8),
                    candidateScore("G", confidence: 4.1)
                ]
            ),
            drawingData: drawingData,
            correctionMemory: ChordInkUserCorrectionMemory()
        )

        XCTAssertEqual(resolution.decision.action, .trusted)
        XCTAssertEqual(resolution.decision.acceptedText, "C")
        XCTAssertEqual(Array(resolution.candidateTexts.prefix(2)), ["C", "G"])
    }

    func testExplicitlyCorrectedTrustedCandidateMemoryDemotesTrustedReadToConfirmation() {
        let drawingData = Data("rejected C".utf8)
        let result = recognitionResult(
            matchText: "C",
            confidence: 4.8,
            scores: [
                candidateScore("C", confidence: 4.8),
                candidateScore("G", confidence: 4.1)
            ]
        )
        let candidateTexts = ChordInkRenderResolutionPolicy.candidateTexts(for: result)
        var memory = ChordInkUserCorrectionMemory()
        memory.recordRejectedTrustedCandidate(
            acceptedText: "C",
            drawingData: drawingData,
            candidateSignature: ChordInkUserCorrectionMemoryPolicy.candidateSignature(from: candidateTexts)
        )

        let resolution = ChordInkRenderResolutionPolicy.resolution(
            for: result,
            drawingData: drawingData,
            correctionMemory: memory
        )

        XCTAssertEqual(resolution.decision.action, .confirm)
        XCTAssertEqual(resolution.decision.acceptedText, "C")
        XCTAssertTrue(resolution.decision.reason.contains("previously corrected from C"))
        XCTAssertFalse(resolution.decision.isCloseRace)
        XCTAssertNil(resolution.decision.confidenceGap)
    }

    func testReviewChoicesReserveVisibleSlotForSimplerSameRootPrimaryCandidate() {
        let result = recognitionResult(
            matchText: "C7(#11)(b3)",
            confidence: 5.41,
            scores: [
                candidateScore("C7(#11)(b3)", confidence: 5.41),
                candidateScore("C7(#11)(b5)", confidence: 5.38),
                candidateScore("C7(#11)(b9)", confidence: 5.37),
                candidateScore("C7(#11)", confidence: 4.95)
            ]
        )

        XCTAssertEqual(
            Array(ChordInkRenderResolutionPolicy.candidateTexts(for: result).prefix(3)),
            ["C7(#11)(b3)", "C7(#11)(b5)", "C7(#11)"]
        )
    }

    func testReviewChoicesSurfaceStrongReviewOnlyCandidateWithoutChangingPrimary() {
        var result = recognitionResult(
            matchText: "F#7(b5)",
            confidence: 4.82,
            scores: [
                candidateScore("F#7(b5)", confidence: 4.82),
                candidateScore("F#7(b9)", confidence: 4.75),
                candidateScore("F#7(b3)", confidence: 4.47)
            ]
        )
        result.reviewCandidateScores = [
            candidateScore("F#7(b13)", confidence: 5.02)
        ]

        XCTAssertEqual(
            Array(ChordInkRenderResolutionPolicy.candidateTexts(for: result).prefix(3)),
            ["F#7(b5)", "F#7(b13)", "F#7(b9)"]
        )
        XCTAssertEqual(result.match?.displayText, "F#7(b5)")
    }

    func testReviewChoicesPreferSimplerSameRootRecoveryForThirdVisibleSlot() {
        var result = recognitionResult(
            matchText: "Bb7(#5)",
            confidence: 4.75,
            scores: [
                candidateScore("Bb7(#5)", confidence: 4.75),
                candidateScore("Bb7(b5)", confidence: 4.72)
            ]
        )
        result.reviewCandidateScores = [
            candidateScore("Bb7(b5)(b13)", confidence: 5.19),
            candidateScore("Bb7(#11)", confidence: 3.77)
        ]

        XCTAssertEqual(
            Array(ChordInkRenderResolutionPolicy.candidateTexts(for: result).prefix(3)),
            ["Bb7(#5)", "Bb7(b5)(b13)", "Bb7(#11)"]
        )
    }

    func testReviewChoicesPreferSameStructureOverUnrelatedSimplerQuality() {
        var result = recognitionResult(
            matchText: "Db7(b5)",
            confidence: 4.91,
            scores: [
                candidateScore("Db7(b5)", confidence: 4.91),
                candidateScore("Bb7(b5)", confidence: 4.82),
                candidateScore("Db7(b9)", confidence: 4.20)
            ]
        )
        result.reviewCandidateScores = [
            candidateScore("Dbsus", confidence: 4.55)
        ]

        XCTAssertEqual(
            Array(ChordInkRenderResolutionPolicy.candidateTexts(for: result).prefix(3)),
            ["Db7(b5)", "Bb7(b5)", "Db7(b9)"]
        )
    }

    private func recognitionResult(
        matchText: String,
        confidence: Double,
        scores: [ChordInkCandidateScore]
    ) -> ChordInkRecognitionResult {
        ChordInkRecognitionResult(
            rawCandidates: scores.map(\.text),
            glyphCandidates: [],
            match: ChordRecognitionCompendium.match(matchText),
            confidence: confidence,
            candidateScores: scores
        )
    }

    private func candidateScore(_ text: String, confidence: Double) -> ChordInkCandidateScore {
        let match = ChordRecognitionCompendium.match(text)
        return ChordInkCandidateScore(
            text: text,
            displayText: match?.displayText,
            confidence: confidence
        )
    }
}
