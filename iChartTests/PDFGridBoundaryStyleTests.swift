#if canImport(PDFKit)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Generic selectable chord text and physically drawn rules only. These tests
/// exercise the raster detector, not preconstructed boundary metadata.
final class PDFGridBoundaryStyleTests: XCTestCase {
    private let expectedRows = [["Cmaj7", "Dm7", "G7", "C"]]

    func testObservedSingleDoubleAndFinalRulesKeepFourCellsAndSurviveBothStyles() async throws {
        let data = try makePDF(boundaries: [.single, .single, .equalPair, .single, .finalPair])
        let geometry = try detectedGrid(in: data)
        XCTAssertEqual(geometry.barlineTypes, [.single, .single, .double, .single, .final])

        let draft = try await readDraft(data)
        XCTAssertEqual(draft.rows, expectedRows)
        XCTAssertTrue(draft.usesDrawnBarlines)
        let expectedTrailing: [BarlineType] = [.single, .double, .single, .final]
        let symbols = try expectedRows[0].map(ChordSymbolParser.parse)
        let sourceID = UUID()
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var selectedDraft = draft
            selectedDraft.layoutStyle = style
            let chart = try selectedDraft.makeChart(sourcePDFLibraryItemID: sourceID)
            XCTAssertEqual(chart.systems.map { $0.measures.count }, [4])
            XCTAssertEqual(chart.measures.map(\.barlineAfter), expectedTrailing)
            XCTAssertEqual(chart.measures.first?.leadingBarlineOverride, .single)
            XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol), symbols)
            XCTAssertEqual(chart.sourcePDFLibraryItemID, sourceID)

            let page = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                pageSize: CGSize(width: 932, height: 1_100))
            let rendered = page.systems.flatMap(\.measures)
            for (index, measure) in chart.measures.enumerated() {
                let matches = rendered.filter { $0.sourceMeasureID == measure.id }
                XCTAssertEqual(matches.count, 1,
                    "Each printed cell must remain one rendered measure in \(style.rawValue)")
                let layout = try XCTUnwrap(matches.first)
                XCTAssertEqual(layout.barlineAfter, expectedTrailing[index])
                if index == 0 {
                    XCTAssertEqual(layout.leadingBarline ?? .single, .single,
                        "An ordinary printed opening must not acquire a double bar")
                }
            }
        }
    }

    func testOneHeavyRuleWiderThanTheStrokeCapRemainsSingleAndDoesNotAddACell() throws {
        // Five points exceeds verticalStrokes' three-point width cap, so the
        // detector sees contiguous pieces of the same physically solid rule.
        let data = try makePDF(boundaries: [.single, .single, .heavySingle, .single, .single])
        let geometry = try detectedGrid(in: data)
        XCTAssertEqual(geometry.barlineTypes, [.single, .single, .single, .single, .single],
            "Width-cap fragments of one connected rule are not a double bar")
    }

    func testEqualThinRulesAtDifferentSubpixelPositionsRemainDoubleRatherThanFinal() throws {
        let data = try makePDF(boundaries: [.single, .single, .shiftedEqualPair, .single, .single])
        let geometry = try detectedGrid(in: data)
        XCTAssertEqual(geometry.barlineTypes, [.single, .single, .double, .single, .single],
            "Equal painted widths remain a double despite different raster alignment")
    }

    private func detectedGrid(in data: Data, file: StaticString = #filePath,
                              line: UInt = #line) throws -> PDFChordGridSystemGeometry {
        // Initialize PDFKit before entering XCTest's unwrap autoclosure.
        let candidateDocument = PDFDocument(data: data)
        let document = try XCTUnwrap(candidateDocument, file: file, line: line)
        let candidatePage = document.page(at: 0)
        let page = try XCTUnwrap(candidatePage, file: file, line: line)
        let systems = try PDFChordGridDetector.detect(in: page)
        XCTAssertEqual(systems.count, 1, file: file, line: line)
        let geometry = try XCTUnwrap(systems.first, file: file, line: line)
        XCTAssertEqual(geometry.barlineXs.count, 5,
            "Five physical boundaries enclose exactly four printed cells", file: file, line: line)
        XCTAssertEqual(geometry.barlineTypes.count, geometry.barlineXs.count,
            "Every accepted X needs its corresponding observed kind", file: file, line: line)
        XCTAssertTrue(zip(geometry.barlineXs, geometry.barlineXs.dropFirst()).allSatisfy { $0 < $1 },
            file: file, line: line)
        XCTAssertTrue(geometry.uncertainCellIndices.isEmpty,
            "The fixture has only selectable chords and normal rules", file: file, line: line)
        XCTAssertEqual(try PDFStaffChordReader.read(from: page, grids: systems), expectedRows,
            "Paired rules and solid heavy rules must not change chord ownership", file: file, line: line)
        return geometry
    }

    private func readDraft(_ data: Data) async throws -> PDFEditableChartDraft {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Synthetic boundary grid.pdf")
        try data.write(to: url)
        defer {
            XCTAssertEqual(try? Data(contentsOf: url), data,
                "Boundary detection must preserve the original PDF bytes")
            try? FileManager.default.removeItem(at: directory)
        }
        return try await PDFEditableChartReader.read(from: url, title: "Synthetic boundary grid")
    }

    private enum BoundaryDrawing {
        case single
        case equalPair
        case finalPair
        case heavySingle
        case shiftedEqualPair
    }

    private func makePDF(boundaries: [BoundaryDrawing]) throws -> Data {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))

        func rule(at x: CGFloat, width: CGFloat) {
            context.setLineWidth(width)
            context.move(to: CGPoint(x: x, y: 560))
            context.addLine(to: CGPoint(x: x, y: 608))
            context.strokePath()
        }
        for (index, drawing) in boundaries.enumerated() {
            let x = 56 + CGFloat(index) * 125
            switch drawing {
            case .single:
                rule(at: x, width: 1.25)
            case .equalPair:
                rule(at: x - 1.5, width: 1.25)
                rule(at: x + 1.5, width: 1.25)
            case .finalPair:
                rule(at: x - 1.5, width: 1)
                rule(at: x + 1.5, width: 2.75)
            case .heavySingle:
                rule(at: x, width: 5)
            case .shiftedEqualPair:
                rule(at: x - 1.75, width: 0.75)
                rule(at: x + 1.5, width: 0.75)
            }
        }
        let font = CTFontCreateWithName("Helvetica" as CFString, 17, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ]
        for (index, chord) in expectedRows[0].enumerated() {
            let text = NSAttributedString(string: chord, attributes: attributes)
            let line = CTLineCreateWithAttributedString(text as CFAttributedString)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: 72 + CGFloat(index) * 125, y: 576)
            CTLineDraw(line, context)
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
#endif
