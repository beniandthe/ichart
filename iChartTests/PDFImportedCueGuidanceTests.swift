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
        let repeats = "You can edit repeats with matching start and end signs."
        let captions = "Section names, repeat counts and instructions appear as text."
        for hasCues in [false, true] {
            for hasRepeatRanges in [false, true] {
                let paragraphs = PDFImportedCueReviewPresentation.importDetails(
                    hasCues: hasCues, hasRepeatRanges: hasRepeatRanges)
                XCTAssertEqual(paragraphs.contains(repeats), hasRepeatRanges)
                XCTAssertEqual(paragraphs.contains(captions), hasCues)
                XCTAssertTrue(paragraphs.contains { $0.contains("Compare every measure with Original PDF")
                    && $0.contains("slash chords") && $0.contains("single and double barlines")
                    && $0.contains("timing and repeats") })
                XCTAssertTrue(paragraphs.contains { $0.contains("Tap Save as New Chart") })
                XCTAssertTrue(paragraphs.contains { $0.contains("Cancel discards your review edits") })
            }
        }
    }

    func testImportFittingGuidanceKeepsSpacingWarningsDistinctFromUnreadChords() {
        for style in ChartLayoutStyle.v1NewChartOptions {
            let paragraphs = PDFImportedCueReviewPresentation.importDetails(layoutStyle: style,
                hasCues: false, hasRepeatRanges: false)
            XCTAssertTrue(paragraphs.first?.contains("uses 4/4. Chord changes are evenly spaced within each measure") == true)
            XCTAssertTrue(paragraphs.contains { $0.contains("drag a chord’s side handles to adjust its width") })
            XCTAssertTrue(paragraphs.contains { $0.contains("Tap Reset Width to fit it automatically") })
            XCTAssertTrue(paragraphs.contains { $0.contains("If a chord is missing, tap its measure to enter it") })
            let warning = PDFChartReviewPreview.importedFitNeedsMoreSpaceMessage
            XCTAssertTrue(paragraphs.contains(warning))
            XCTAssertTrue(warning.contains("Save the chart"))
            XCTAssertTrue(warning.contains("widen the measure or move it to a new row"))
            XCTAssertTrue(PDFImportedCueReviewPresentation.overview(hasCues: false)
                .contains("measures that need more room"))
        }
    }

    func testHowToDistinguishesEditableRepeatPairsFromLiteralImportedText() throws {
        let section = try XCTUnwrap(IChartHelpArticleSection.sections(for: .howTo)
            .first { $0.id == "pdf-import" })
        let instructions = section.bullets.joined(separator: "\n")
        XCTAssertTrue(instructions.contains("edit repeats with matching start and end signs"))
        XCTAssertTrue(instructions.contains("Section names, repeat counts and instructions appear as text"))
        XCTAssertTrue(instructions.contains("Compare every measure with Original PDF"))
        XCTAssertTrue(instructions.contains("slash chords, timing and repeats"))
        XCTAssertTrue(instructions.contains("Next Check takes you to another flagged measure"))
        XCTAssertTrue(instructions.contains("Enter up to four chords separated by spaces"))
        XCTAssertTrue(instructions.contains("Bbmaj7 Bm(maj7)"))
        XCTAssertTrue(instructions.contains("Leave a measure blank only if the chord stays the same"))
        XCTAssertTrue(instructions.contains("4/4 with evenly spaced chord changes"))
        XCTAssertTrue(instructions.contains("If you see a spacing warning, save the chart"))
        XCTAssertTrue(instructions.contains("widen the measure or move it to a new row"))
        XCTAssertTrue(instructions.contains("Tap Save as New Chart to open the editable copy"))
        XCTAssertTrue(instructions.contains("Cancel discards your review edits and keeps the saved PDF"))
        XCTAssertTrue(instructions.contains("keep the review open and save when access returns"))
        XCTAssertTrue(instructions.contains("View Original PDF"))
    }
}
#endif
