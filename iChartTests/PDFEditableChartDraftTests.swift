import Foundation
import XCTest
@testable import iChart

final class PDFEditableChartDraftTests: XCTestCase {
    func testReadsExplicitBarlineRowsAndMatchingTitleWithoutChangingCells() throws {
        let draft = try PDFEditableChartDraft.read(title: "Blue Room", pages: ["""
            BLUE  ROOM
            4/4
            | Bb∆7 | Dm7   G7 | Cmaj7 |
            F7 | E?7 | G7 C7
            """])

        XCTAssertEqual(draft.title, "Blue Room")
        XCTAssertEqual(draft.rows, [["Bb∆7", "Dm7   G7", "Cmaj7"], ["F7", "E?7", "G7 C7"]])
        XCTAssertNil(PDFEditableChartDraft.issue(forMeasure: draft.rows[0][0]))
        XCTAssertNotNil(PDFEditableChartDraft.issue(forMeasure: draft.rows[1][1]))
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testEmptyAndQuestionableMeasuresRemainForCorrectionBeforeSaving() throws {
        var draft = try PDFEditableChartDraft.read(title: "Review me", pages: ["| C | | not-a-chord |"])
        XCTAssertEqual(draft.rows, [["C", "", "not-a-chord"]])
        XCTAssertNotNil(PDFEditableChartDraft.issue(forMeasure: draft.rows[0][1]))
        XCTAssertNotNil(PDFEditableChartDraft.issue(forMeasure: draft.rows[0][2]))
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))

        draft.rows[0][1] = "Fm7"
        draft.rows[0][2] = "Bb7"
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.rawInput), ["C", "Fm7", "Bb7"])
    }

    func testSpaceSeparatedMajorAndMinorMajorCorrectionKeepsTwoExactChordsAfterReopen() throws {
        for usesDrawnBarlines in [false, true] {
            for (minorInput, canonicalMinor) in [("Bm(maj7)", "B-△7"), ("Bm(Maj7)/F#", "B-△7/F#")] {
                var draft = PDFEditableChartDraft(title: "Compound-quality correction",
                    rows: [["Bbmaj7 Bm?"]], drawnBarlineRows: usesDrawnBarlines ? [0] : [])
                XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0))
                XCTAssertNil(draft.reviewIssue(forMeasure: "Bbmaj7 Bm", rowIndex: 0),
                    "The two chords are already separated before adding the major-seventh modifier")
                let corrected = "Bbmaj7 \(minorInput)"
                draft.rows[0][0] = corrected
                XCTAssertNil(draft.reviewIssue(forMeasure: corrected, rowIndex: 0))
                XCTAssertEqual(draft.previewText(forMeasure: corrected, rowIndex: 0), "Bb△7   \(canonicalMinor)")
                let expected = try ["Bb△7", canonicalMinor].map(ChordSymbolParser.parse)
                let sourceID = UUID()
                let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
                XCTAssertEqual(chart.measures.count, 1)
                let events = try XCTUnwrap(chart.measures.first).chordEvents
                XCTAssertEqual(events.count, 2)
                XCTAssertEqual(events.map(\.symbol), expected,
                    "The major and minor-major qualities must stay distinct")
                XCTAssertEqual(events.map(\.rawInput), ["Bbmaj7", minorInput])
                XCTAssertEqual(events.map { $0.startPosition.beat }, [1, 3])
                XCTAssertEqual(events.last?.symbol.quality, "-△")
                XCTAssertEqual(events.last?.symbol.extensions, ["7"])
                XCTAssertEqual(events.last?.symbol.alterations, [])
                for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
                    var styledChart = chart
                    styledChart.layoutStyle = style
                    let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                        from: ChartPersistenceCoders.encoder.encode(styledChart))
                    XCTAssertEqual(reopened.layoutStyle, style)
                    XCTAssertEqual(reopened.sourcePDFLibraryItemID, sourceID)
                    XCTAssertEqual(reopened.measures.first?.chordEvents.map(\.symbol), expected)
                    XCTAssertEqual(reopened.measures.first?.chordEvents.map(\.rawInput), ["Bbmaj7", minorInput])
                }
            }
        }
    }

    func testMalformedMinorMajorCorrectionKeepsTheWholeCellForReview() {
        for text in ["Bbmaj7 Bm(maj7", "Bbmaj7 Bm(maj8)", "Bbmaj7 Bm((maj7))",
            "Bbmaj7 Bm7(maj7)", "Bbmaj7 Bm(add9)"] {
            let draft = PDFEditableChartDraft(title: "Unresolved correction", rows: [[text]])
            XCTAssertNotNil(draft.reviewIssue(forMeasure: text))
            XCTAssertEqual(draft.previewText(forMeasure: text), text)
            XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()),
                "An unsupported suffix must not be dropped to save a different chord")
        }
    }

    func testReviewIssueIdentifiesTheUnrecognizedChordInsteadOfBlamingSpacing() throws {
        let issue = try XCTUnwrap(PDFEditableChartDraft.issue(forMeasure: "Bbmaj7 Bm(maj8)"))
        XCTAssertTrue(issue.contains("Chord 2"))
        XCTAssertFalse(issue.contains("separate chords"))
        XCTAssertNil(PDFEditableChartDraft.issue(forMeasure: "Bbmaj7 Bm(maj7)"))
    }

    func testCreatesSimpleFourFourChartWithOriginalRowsAndEvenlyTimedChords() throws {
        let draft = try PDFEditableChartDraft.read(title: "A grid", pages: ["""
            | C | Dm7 G7 |
            | C F G | Am D7 G7 C |
            """])
        let sourceID = UUID()
        let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)

        XCTAssertEqual(chart.title, "A grid")
        XCTAssertEqual(chart.layoutStyle, .simpleChordSheet)
        XCTAssertEqual(chart.defaultMeter, Meter(numerator: 4, denominator: 4))
        XCTAssertTrue(chart.hasCompletedInitialSetup)
        XCTAssertEqual(chart.sourcePDFLibraryItemID, sourceID)
        XCTAssertEqual(chart.systems.map { $0.measures.count }, [2, 2])
        XCTAssertEqual(chart.systems.map(\.lineBreakRule), [.automatic, .forced])
        XCTAssertEqual(chart.measures.map(\.index), [1, 2, 3, 4])
        XCTAssertEqual(chart.measures.map { $0.chordEvents.map(\.rawInput) },
            [["C"], ["Dm7", "G7"], ["C", "F", "G"], ["Am", "D7", "G7", "C"]])
        for measure in chart.measures {
            for (index, chord) in measure.chordEvents.enumerated() {
                XCTAssertEqual(try XCTUnwrap(chord.startPosition.startOffset(in: chart.defaultMeter)),
                    Double(index) / Double(measure.chordEvents.count), accuracy: 0.000001)
                XCTAssertNil(chord.sourceInkData)
            }
        }
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(chart))
        XCTAssertEqual(reopened, chart)
    }

    func testRejectsUnsupportedStructureInsteadOfDroppingTextOrInferringMeasures() {
        for pages in [
            ["| C |", "| F |"],
            ["A lyric line\n| C |"],
            ["Wrong title\n| C |"],
            ["3/4\n| C |"],
            ["|: C | F :|"],
            ["| C | % |"],
            ["C F G"],
            [""]
        ] {
            XCTAssertThrowsError(try PDFEditableChartDraft.read(title: "Title", pages: pages),
                "Unsupported extraction must keep the user in the source PDF flow")
        }
    }

    func testMeasureReviewUsesTheProductionParserAndRejectsRepeatAndOversizedCells() {
        for text in ["C", "Bb∆7", "F#m7b5", "C6/9", "Dm7 G7", "C/E F G7 C"] {
            XCTAssertNil(PDFEditableChartDraft.issue(forMeasure: text), text)
        }
        for text in ["", " ", "C | G", "C\nG", "%", "./.", "|: C", "C F G Am D7", "C?7"] {
            XCTAssertNotNil(PDFEditableChartDraft.issue(forMeasure: text), text)
        }
    }

    func testPDFGlyphsAreReadyForReviewAndSaveWithTheirMusicalMeaning() throws {
        let draft = try PDFEditableChartDraft.read(title: "Printed symbols", pages: [
            "| B♭∆⁷ | C⁷⁽♯⁹⁾ | FŒ„Š⁷∕A |\n| G¨‹⁷ | EØ⁷ | A−⁷ C©⁷ |"
        ])
        let expected = try ["Bb∆7", "C7(#9)", "Fmaj7/A", "Gbm7", "Eø7", "A-7", "C#7"]
            .map(ChordSymbolParser.parse)

        XCTAssertEqual(draft.rows[0], ["B♭∆⁷", "C⁷⁽♯⁹⁾", "FŒ„Š⁷∕A"])
        XCTAssertTrue(draft.rows.flatMap { $0 }.allSatisfy { draft.reviewIssue(forMeasure: $0) == nil })
        XCTAssertEqual(draft.previewText(forMeasure: draft.rows[0][0]), "Bb△7")
        XCTAssertEqual(draft.previewText(forMeasure: draft.rows[1][2]), "A-7   C#7")
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol), expected)
    }

    func testUnexpectedGlyphsStayAsSourceTextUntilCorrected() {
        let draft = PDFEditableChartDraft(title: "Source", rows: [])
        for source in ["DDmm77", "FFŒŒ„„ŠŠ77", "F�7", "C7??", "A/Bb/C", "•/•"] {
            XCTAssertNotNil(draft.reviewIssue(forMeasure: source), source)
            XCTAssertEqual(draft.previewText(forMeasure: source), source)
        }
    }

    func testMixedPDFRowsUseTheirOwnBlankAndSpellingRules() throws {
        var draft = PDFEditableChartDraft(title: "Mixed", rows: [["C#", ""], ["C#", ""], ["G"]],
            pdfPageNumbers: [1, 2, 2], drawnBarlineRows: [1, 2])

        XCTAssertEqual(draft.rowLabel(0), "PDF page 1 · Row 1")
        XCTAssertEqual(draft.rowLabel(2), "PDF page 2 · Row 2")
        XCTAssertEqual(draft.sourcePageNumber(forRow: 1), 2)
        XCTAssertNotNil(draft.reviewIssue(forMeasure: "", rowIndex: 0))
        XCTAssertNil(draft.reviewIssue(forMeasure: "", rowIndex: 1))
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))

        draft.rows[0][1] = "D"
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.measures.map { $0.chordEvents.count }, [1, 1, 1, 0, 1])
        XCTAssertEqual(chart.measures[0].chordEvents[0].spellingIntent, .automatic)
        XCTAssertEqual(chart.measures[2].chordEvents[0].spellingIntent, .explicit)
    }

    func testDraftEditedToAnInvalidGridCannotCreateAnEmptyOrUnsupportedChart() throws {
        for rows in [[], [[]], [["C", "G", ""]]] as [[[String]]] {
            let draft = PDFEditableChartDraft(title: "Draft", rows: rows)
            XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
        }
        let blankTitle = PDFEditableChartDraft(title: " \n ", rows: [["C"]])
        XCTAssertThrowsError(try blankTitle.makeChart(sourcePDFLibraryItemID: UUID()))
    }
}
