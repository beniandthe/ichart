#if canImport(PDFKit)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Synthetic selectable-text PDFs with drawn dividers, without horizontal staffs,
/// text barlines, branded accessibility descriptions, or production chart fonts.
final class PDFChordGridImportTests: XCTestCase {
    func testClosedStafflessGridImportsFourCellsWithoutTextBarlines() async throws {
        let draft = try await readGeneratedPDF { context in
            drawText("Drawn Chord Grid", at: CGPoint(x: 56, y: 740), size: 20, in: context)
            drawRow(["Cmaj7", "Dm7", "G7", "C"], bottom: 560, in: context)
        }

        XCTAssertEqual(draft.rows, [["Cmaj7", "Dm7", "G7", "C"]])
        XCTAssertTrue(draft.usesDrawnBarlines)
        XCTAssertEqual(draft.sourcePageNumber(forRow: 0), 1)
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.systems.map { $0.measures.count }, [4])
        XCTAssertEqual(chart.measures.map { $0.chordEvents.count }, [1, 1, 1, 1])
        XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol),
            try ["Cmaj7", "Dm7", "G7", "C"].map(ChordSymbolParser.parse))
    }

    func testStafflessGridPreservesVariableRowsAndEveryPrintedEmptyCell() async throws {
        let draft = try await readGeneratedPDF { context in
            drawRow(["Cmaj7", "", "Dm7", "G7"], bottom: 560, in: context)
            // An entirely empty, divided row still has three measures.
            drawRow(["", "", ""], bottom: 416, in: context)
            // The final rule proves that this empty tail belongs to the row.
            drawRow(["C", ""], bottom: 272, in: context)
        }

        XCTAssertEqual(draft.rows, [
            ["Cmaj7", "", "Dm7", "G7"],
            ["", "", ""],
            ["C", ""]
        ])
        XCTAssertEqual(draft.rows.map(\.count), [4, 3, 2])
        for (rowIndex, row) in draft.rows.enumerated() {
            XCTAssertTrue(draft.usesDrawnBarlines(inRow: rowIndex))
            XCTAssertEqual(draft.sourcePageNumber(forRow: rowIndex), 1)
            for cell in row {
                XCTAssertNil(draft.reviewIssue(forMeasure: cell, rowIndex: rowIndex),
                    "A visibly divided empty measure must not require an invented chord")
            }
        }
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.systems.map { $0.measures.count }, [4, 3, 2])
        XCTAssertEqual(chart.measures.map { $0.chordEvents.count }, [1, 0, 1, 1, 0, 0, 0, 1, 0])
    }

    func testParallelBarsAndNonMeasureMarksDoNotCreateExtraCellsOrRows() async throws {
        let draft = try await readGeneratedPDF { context in
            // A page border must not become a giant two-boundary measure row.
            context.setLineWidth(1.2)
            context.stroke(CGRect(x: 30, y: 30, width: 552, height: 732))
            drawText("Drawn Chord Grid", at: CGPoint(x: 56, y: 740), size: 20, in: context)
            drawRow(["Cmaj7", "Dm7", "G7", "C"], bottom: 560,
                parallelBoundaries: [2, 4], in: context)

            // These dots adjoin a paired repeat boundary, not additional cells.
            context.fillEllipse(in: CGRect(x: 296, y: 576, width: 3, height: 3))
            context.fillEllipse(in: CGRect(x: 296, y: 589, width: 3, height: 3))

            // A boxed form letter and a short ending bracket occupy higher lanes.
            context.setLineWidth(1)
            context.stroke(CGRect(x: 56, y: 676, width: 24, height: 24))
            drawText("A", at: CGPoint(x: 62, y: 682), size: 14, in: context)
            context.move(to: CGPoint(x: 296, y: 630))
            context.addLine(to: CGPoint(x: 296, y: 640))
            context.addLine(to: CGPoint(x: 556, y: 640))
            context.addLine(to: CGPoint(x: 556, y: 634))
            context.strokePath()
            drawText("1.", at: CGPoint(x: 304, y: 644), size: 12, in: context)

            // Tall text stems are selectable glyphs, not drawn measure dividers.
            drawText("I B F", at: CGPoint(x: 70, y: 450), size: 48, in: context)
        }

        XCTAssertEqual(draft.rows, [["Cmaj7", "Dm7", "G7", "C"]],
            "Paired rules describe one boundary; decorative marks and glyph stems are not grid cells")
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.measures.count, 4)
        XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol),
            try ["Cmaj7", "Dm7", "G7", "C"].map(ChordSymbolParser.parse))
    }

    func testMissingOutsideRuleDoesNotSilentlyReturnOnlyClosedCells() async throws {
        do {
            _ = try await readGeneratedPDF { context in
                drawRow(["Cmaj7", "Dm7", "G7", "C"], bottom: 560, in: context)
                // The second row visibly contains four chords, but its final
                // outside rule is absent. A closed prefix is not the whole row.
                drawRow(["Cmaj7", "Dm7", "G7", "C"], bottom: 416,
                    omittingBoundaries: [4], in: context)
            }
            XCTFail("An incomplete row must not produce a silently shortened, apparently valid draft")
        } catch let error as PDFEditableChartReadError {
            XCTAssertEqual(error, .unsupportedStaffPage(1))
        }
    }

    func testNonTextChordQualityNeedsReviewInsteadOfBecomingADominantSeventh() async throws {
        let draft = try await readGeneratedPDF { context in
            drawRow(["Cmaj7", "", "G7", "C"], bottom: 560, in: context)
            drawText("C", at: CGPoint(x: 197, y: 576), size: 17, in: context)
            drawText("7", at: CGPoint(x: 227, y: 586), size: 11, in: context)
            // A font fallback can paint the major triangle as paths while
            // selectable text contains only C and 7. Never silently call it C7.
            context.move(to: CGPoint(x: 212, y: 593))
            context.addLine(to: CGPoint(x: 217, y: 603))
            context.addLine(to: CGPoint(x: 222, y: 593))
            context.closePath()
            context.strokePath()
        }
        XCTAssertEqual(draft.rows.map(\.count), [4])
        XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][1], rowIndex: 0))
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()),
            "Missing vector quality must not be saved as a plausible dominant seventh")
    }

    func testFourPointParallelOutsideRulesRemainOneBoundary() async throws {
        let draft = try await readGeneratedPDF { context in
            drawRow(["Cmaj7", "Dm7", "G7", "C"], bottom: 560,
                parallelBoundaries: [0, 4], parallelBarGap: 4, in: context)
        }
        XCTAssertEqual(draft.rows, [["Cmaj7", "Dm7", "G7", "C"]])
        XCTAssertEqual(try draft.makeChart(sourcePDFLibraryItemID: UUID()).measures.count, 4)
    }

    func testChordWithFontBoundsAcrossRowEdgeIsNotSilentlyDropped() async throws {
        let draft = try await readGeneratedPDF { context in
            drawRow(["Cmaj7", "", "G7", "C"], bottom: 560, in: context)
            drawText("Dm7", at: CGPoint(x: 197, y: 597), size: 17, in: context)
        }
        XCTAssertTrue(draft.rows[0][1].contains("Dm7"),
            "Font selection bounds crossing a rule endpoint must not turn visible chord text into a blank cell")
    }

    func testUnparsedCellTextRemainsAvailableForReview() async throws {
        let draft = try await readGeneratedPDF { context in
            drawRow(["Cmaj7", "???", "G7", "C"], bottom: 560, in: context)
        }
        XCTAssertEqual(draft.rows[0][1], "???",
            "Unparsed characters must not silently become an empty measure")
        XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][1], rowIndex: 0))
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testRaisedSuffixAboveGridEdgeIsNeverSilentlyOmitted() async throws {
        let draft = try await readGeneratedPDF { context in
            drawRow(["Cmaj7", "", "G7", "C"], bottom: 560, in: context)
            drawText("C", at: CGPoint(x: 197, y: 597), size: 17, in: context)
            drawText("7", at: CGPoint(x: 211, y: 609), size: 10, in: context)
            drawText("A", at: CGPoint(x: 56, y: 650), size: 14, in: context)
        }
        let cell = draft.rows[0][1]
        XCTAssertTrue(cell.contains("7") || draft.reviewIssue(forMeasure: cell, rowIndex: 0) != nil,
            "A clipped superscript must remain in the chord or require source review, never silently become bare C")
    }

    private func readGeneratedPDF(
        draw: (CGContext) -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> PDFEditableChartDraft {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data), file: file, line: line)
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &mediaBox, nil),
            file: file, line: line)
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(mediaBox)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        draw(context)
        context.endPDFPage()
        context.closePDF()
        let original = data as Data
        let candidateDocument = PDFDocument(data: original)
        let document = try XCTUnwrap(candidateDocument, file: file, line: line)
        let candidateText = document.string
        let selectableText = try XCTUnwrap(candidateText, file: file, line: line)
        XCTAssertTrue(selectableText.contains("Cmaj7"), "Fixture must have selectable chord text",
            file: file, line: line)
        XCTAssertFalse(selectableText.contains("|"), file: file, line: line)
        XCTAssertFalse(selectableText.contains("Bar "), file: file, line: line)
        XCTAssertFalse(selectableText.contains("Made with iReal Pro"), file: file, line: line)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("Synthetic drawn grid.pdf")
        try original.write(to: source)
        defer {
            XCTAssertEqual(try? Data(contentsOf: source), original,
                "Reading or rejecting a conversion must preserve every original PDF byte", file: file, line: line)
            try? FileManager.default.removeItem(at: root)
        }
        return try await PDFEditableChartReader.read(from: source, title: "Drawn Chord Grid")
    }

    private func drawRow(
        _ cells: [String],
        bottom: CGFloat,
        parallelBoundaries: Set<Int> = [],
        parallelBarGap: CGFloat = 3,
        omittingBoundaries: Set<Int> = [],
        in context: CGContext
    ) {
        let left: CGFloat = 56
        let width: CGFloat = 500
        let height: CGFloat = 48
        let cellWidth = width / CGFloat(cells.count)
        context.setLineWidth(1.25)
        for boundary in 0...cells.count where !omittingBoundaries.contains(boundary) {
            let x = left + CGFloat(boundary) * cellWidth
            let offsets: [CGFloat] = parallelBoundaries.contains(boundary)
                ? [-parallelBarGap / 2, parallelBarGap / 2] : [0]
            for offset in offsets {
                context.move(to: CGPoint(x: x + offset, y: bottom))
                context.addLine(to: CGPoint(x: x + offset, y: bottom + height))
            }
        }
        context.strokePath()
        for (index, chord) in cells.enumerated() where !chord.isEmpty {
            drawText(chord, at: CGPoint(x: left + CGFloat(index) * cellWidth + 16, y: bottom + 16),
                size: 17, in: context)
        }
    }

    private func drawText(_ text: String, at origin: CGPoint, size: CGFloat, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = origin
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
#endif
