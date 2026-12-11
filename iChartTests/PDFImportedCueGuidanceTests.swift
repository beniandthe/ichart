#if canImport(UIKit)
import Foundation
import XCTest
@testable import iChart

/// Presentation-data contracts; these do not certify mounted layout, physical
/// Keyboard/Scribble input or the separately failed hosted-control lookup.
final class PDFImportedCueGuidanceTests: XCTestCase {
    func testRetainedTextUsesBothRowAndMeasureWithoutContaminatingChordInput() {
        var draft = PDFEditableChartDraft(title: "Retained instructions",
            rows: [["Bbmaj7 Bm(maj7)", "C"], ["G7"]])
        draft.importedCues = [
            .init(location: .init(rowIndex: 0, measureIndex: 0), text: "4x", atFraction: 0.8),
            .init(location: .init(rowIndex: 0, measureIndex: 1), text: "Intro"),
            .init(location: .init(rowIndex: 1, measureIndex: 0), text: "D.S. al Coda"),
            .init(location: .init(rowIndex: 0, measureIndex: 0), text: "4x", atFraction: 0.9)
        ]
        let originalRows = draft.rows
        let displayed = PDFImportedCueReviewPresentation.textByLocation(draft.importedCues)
        XCTAssertEqual(displayed[.init(rowIndex: 0, measureIndex: 0)], "4x · 4x",
            "Repeated source instructions must not be silently deduplicated")
        XCTAssertEqual(displayed[.init(rowIndex: 0, measureIndex: 1)], "Intro")
        XCTAssertEqual(displayed[.init(rowIndex: 1, measureIndex: 0)], "D.S. al Coda")
        XCTAssertEqual(displayed.count, 3, "The same column on another row is a different measure")
        XCTAssertEqual(draft.rows, originalRows)
        XCTAssertEqual(draft.previewText(forMeasure: draft.rows[0][0], rowIndex: 0), "Bb△7   B-△7")
        XCTAssertNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0),
            "Retained captions are separate from chord validation")

        draft.rows[0][0] = "Bbmaj7 Bm(maj7"
        XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0))
        XCTAssertEqual(PDFImportedCueReviewPresentation.textByLocation(draft.importedCues), displayed,
            "An in-progress chord edit must not change the retained-text presentation")
    }

    func testImportDetailsDescribeOnlyTheRetainedKindsPresent() {
        let repeats = "Matched opening and closing repeats are retained as editable repeats."
        let captions = "Imported instructions stay with their measure when saved. Repeat counts and form captions are kept as text, separate from the chord field."
        for hasCues in [false, true] {
            for hasRepeatRanges in [false, true] {
                let paragraphs = PDFImportedCueReviewPresentation.importDetails(
                    hasCues: hasCues, hasRepeatRanges: hasRepeatRanges)
                XCTAssertEqual(paragraphs.contains(repeats), hasRepeatRanges)
                XCTAssertEqual(paragraphs.contains(captions), hasCues)
                XCTAssertTrue(paragraphs.contains { $0.contains("Compare navigation, chord timing")
                    && $0.contains("Original PDF") })
                XCTAssertTrue(paragraphs.contains { $0.contains("Cancel discards review edits")
                    && $0.contains("keeps the saved PDF unchanged") })
            }
        }
    }

    func testImportFittingGuidanceKeepsSpacingWarningsDistinctFromUnreadChords() {
        for style in ChartLayoutStyle.v1NewChartOptions {
            let paragraphs = PDFImportedCueReviewPresentation.importDetails(layoutStyle: style,
                hasCues: false, hasRepeatRanges: false)
            XCTAssertTrue(paragraphs.contains { $0.contains("use the available measure space")
                && $0.contains("narrow only if needed")
                && $0.contains("height stays unchanged")
                && $0.contains("Manual chord width choices take priority") })
            XCTAssertTrue(paragraphs.contains { $0.hasPrefix("New PDF conversion rows use the available width before chords are narrowed.")
                && $0.contains("Reset Width restores automatic fitting at the chosen position") })
            XCTAssertTrue(paragraphs.first?.contains("in 4/4 with chord changes evenly spaced in time within each measure") == true)
            XCTAssertTrue(paragraphs.contains { $0.contains("Unread or invalid cells")
                && $0.contains("stay empty in the preview until corrected")
                && $0.contains("A spacing warning keeps valid chords and does not block saving") })
            XCTAssertTrue(paragraphs.contains(PDFChartReviewPreview.importedFitNeedsMoreSpaceMessage))
            XCTAssertTrue(PDFImportedCueReviewPresentation.overview(hasCues: false)
                .contains("measures that need more room"))
        }
    }

    func testHowToDistinguishesEditableRepeatPairsFromLiteralImportedText() throws {
        let section = try XCTUnwrap(IChartHelpArticleSection.sections(for: .howTo)
            .first { $0.id == "pdf-import" })
        let instructions = section.bullets.joined(separator: "\n")
        XCTAssertTrue(instructions.contains("unambiguous opening and closing repeat pair"))
        XCTAssertTrue(instructions.contains("retains an editable repeat range"))
        XCTAssertTrue(instructions.contains("stay attached to their measures as text, separate from the chord field"))
        XCTAssertTrue(instructions.contains("check navigation, chord timing"))
        XCTAssertTrue(instructions.contains("Bbmaj7 Bm(maj7)"))
        XCTAssertTrue(instructions.contains("New PDF conversion rows use the available width before chords are narrowed."))
        XCTAssertTrue(instructions.contains("Manual chord width choices take priority."))
        XCTAssertTrue(instructions.contains("Conversion uses 4/4 with chord changes evenly spaced in time."))
        XCTAssertTrue(instructions.contains("the original file stays where it is"))
        XCTAssertTrue(instructions.contains("View Original PDF"))
        XCTAssertFalse(instructions.contains("Add any needed notes, repeat signs, or ending brackets"),
            "The guide must not imply all repeat boundaries are omitted")
    }
}
#endif
