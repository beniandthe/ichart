#if canImport(PDFKit)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Only synthetic rules, noteheads and selectable chord text belong here.
/// Source boundary styles must survive independently of chart creation defaults.
final class PDFSourceBoundaryImportTests: XCTestCase {
    private let expectedRows = [["Cmaj7", "Dm7/F G7/B", "", "C"]]

    func testNoteStemsDoNotSplitAStaffMeasureOrSeparateItsSlashChords() async throws {
        let draft = try await readStaffFixture(noteStems: true)
        XCTAssertEqual(draft.rows, expectedRows,
            "Note stems and beams inside a real cell must not create extra measures")
        try assertBothStylesAndRepositoryReopen(draft, trailing: [.single, .single, .single, .single])
    }

    func testInternalSpacesInSlashChordsDoNotCreateExtraChangesInTheSameSourceCell() async throws {
        let draft = try await readStaffFixture(spacedSlashChords: true)
        XCTAssertEqual(draft.rows, expectedRows,
            "The spaces around a slash bass belong to that chord, not additional chord changes")
        try assertBothStylesAndRepositoryReopen(draft, trailing: [.single, .single, .single, .single])
    }

    func testTrueInteriorDoubleAndFinalBarlinesSurviveBothStylesAndRepositoryReopen() async throws {
        let draft = try await readStaffFixture(decoratedBoundaries: true)
        XCTAssertEqual(draft.rows, expectedRows,
            "The two strokes of a double or final bar describe one boundary, not an empty cell")
        try assertBothStylesAndRepositoryReopen(draft, trailing: [.single, .double, .single, .final])
    }

    func testLegacyBlankChartsKeepTheirNormalOpeningAndClosingDoubleDefaults() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = Chart.blank(title: "Unimported boundary control", measureCount: 4, layoutStyle: style)
            XCTAssertTrue(chart.measures.allSatisfy { $0.leadingBarlineOverride == nil })
            XCTAssertEqual(chart.measures.map(\.barlineAfter), [.single, .single, .single, .double])
            let first = try XCTUnwrap(chart.measures.first)
            let page = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                pageSize: CGSize(width: 932, height: 1_100))
            let rendered = try XCTUnwrap(page.systems.flatMap(\.measures).first {
                $0.sourceMeasureID == first.id
            })
            XCTAssertEqual(rendered.leadingBarline, .double,
                "Preserving an imported single opening must not change native chart defaults")
        }
    }

    func testInvalidOrConflictingImportedBoundaryMetadataCannotMakeAChart() {
        let location = PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 0)
        let cases: [[PDFImportedMeasureBarlines]] = [
            [.init(location: .init(rowIndex: -1, measureIndex: 0), trailing: .single)],
            [.init(location: .init(rowIndex: 0, measureIndex: -1), leading: .single)],
            [.init(location: .init(rowIndex: 1, measureIndex: 0), trailing: .double)],
            [.init(location: .init(rowIndex: 0, measureIndex: 2), trailing: .final)],
            [.init(location: location)],
            [.init(location: location, leading: .single), .init(location: location, leading: .double)],
            [.init(location: location, leading: .double), .init(location: location, leading: .single)],
            [.init(location: location, trailing: .double), .init(location: location, trailing: .final)],
            [.init(location: location, trailing: .final), .init(location: location, trailing: .double)],
            [.init(location: location, trailing: .single),
             .init(location: .init(rowIndex: 0, measureIndex: 1), leading: .double)],
            [.init(location: .init(rowIndex: 0, measureIndex: 1), leading: .double),
             .init(location: location, trailing: .single)]
        ]
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for (index, metadata) in cases.enumerated() {
                var draft = PDFEditableChartDraft(title: "Invalid source boundaries", rows: [["C", "D7"]])
                draft.layoutStyle = style
                draft.importedMeasureBarlines = metadata
                XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()),
                    "Invalid boundary metadata case \(index) must be rejected in \(style.rawValue)")
            }
        }
    }

    func testCompatibleImportedBoundaryEdgesMergeWithoutChangingTheMusic() throws {
        let first = PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 0)
        let last = PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 1)
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = PDFEditableChartDraft(title: "Compatible source boundaries", rows: [["C", "D7"]])
            draft.layoutStyle = style
            draft.importedMeasureBarlines = [
                .init(location: first, leading: .single),
                .init(location: first, trailing: .double),
                .init(location: first, trailing: .double),
                .init(location: last, trailing: .single)
            ]
            let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
            XCTAssertEqual(chart.measures.count, 2)
            XCTAssertEqual(chart.measures[0].leadingBarlineOverride, .single)
            XCTAssertEqual(chart.measures.map(\.barlineAfter), [.double, .single])
            XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol),
                try ["C", "D7"].map(ChordSymbolParser.parse))
        }
    }

    func testInteriorLeadingMetadataUsesThePrecedingSharedBoundaryInEitherOrder() throws {
        let first = PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 0)
        let middle = PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 1)
        let last = PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 2)
        let sharedDescriptions: [[PDFImportedMeasureBarlines]] = [
            [.init(location: middle, leading: .double)],
            [.init(location: first, trailing: .double), .init(location: middle, leading: .double)],
            [.init(location: middle, leading: .double), .init(location: first, trailing: .double)]
        ]
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for descriptions in sharedDescriptions {
                var draft = PDFEditableChartDraft(title: "Shared source boundary", rows: [["C", "D7", "G7"]])
                draft.layoutStyle = style
                draft.importedMeasureBarlines = [.init(location: first, leading: .single)]
                    + descriptions + [.init(location: last, trailing: .single)]
                let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
                XCTAssertEqual(chart.measures.map(\.barlineAfter), [.double, .single, .single])
                XCTAssertEqual(chart.measures[0].leadingBarlineOverride, .single)
                XCTAssertNil(chart.measures[1].leadingBarlineOverride,
                    "An interior leading edge belongs to the preceding measure's trailing boundary")
                XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol),
                    try ["C", "D7", "G7"].map(ChordSymbolParser.parse))
                let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
                XCTAssertEqual(reopened, chart)
                XCTAssertEqual(reopened.measures.map(\.barlineAfter), [.double, .single, .single])
            }
        }
    }

    func testLegacyMeasureWithoutOptionalLeadingBarlineOverrideDecodesWithItsOldDefaults() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = Chart.blank(title: "Legacy measure decoding", measureCount: 2, layoutStyle: style)
            let original = try XCTUnwrap(chart.measures.first)
            var explicit = original
            explicit.leadingBarlineOverride = .single
            let bytes = try JSONEncoder().encode(explicit)
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            XCTAssertEqual(object["leadingBarlineOverride"] as? String, BarlineType.single.rawValue)
            object.removeValue(forKey: "leadingBarlineOverride")
            let legacyBytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            let legacy = try JSONDecoder().decode(Measure.self, from: legacyBytes)
            XCTAssertNil(legacy.leadingBarlineOverride)
            XCTAssertEqual(legacy, original,
                "A saved measure predating this optional field must preserve its existing data")
        }
    }

    private func assertBothStylesAndRepositoryReopen(_ sourceDraft: PDFEditableChartDraft,
        trailing: [BarlineType], file: StaticString = #filePath, line: UInt = #line) throws {
        let sourceID = UUID()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let symbols = try expectedRows[0].map { cell in
            try cell.split(whereSeparator: \.isWhitespace).map { try ChordSymbolParser.parse(String($0)) }
        }
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = sourceDraft
            draft.layoutStyle = style
            let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id,
                entitlements: .free))
            let snapshot = try XCTUnwrap(repository.loadSnapshot(), file: file, line: line)
            XCTAssertEqual(snapshot.selectedChartID, chart.id, file: file, line: line)
            XCTAssertEqual(snapshot.charts.count, 1, file: file, line: line)
            let reopened = try XCTUnwrap(snapshot.charts.first, file: file, line: line)
            XCTAssertEqual(reopened, chart, file: file, line: line)
            for candidate in [chart, reopened] {
                XCTAssertEqual(candidate.layoutStyle, style, file: file, line: line)
                XCTAssertEqual(candidate.sourcePDFLibraryItemID, sourceID, file: file, line: line)
                XCTAssertEqual(candidate.systems.map { $0.measures.count }, [4], file: file, line: line)
                XCTAssertEqual(candidate.measures.map { $0.chordEvents.map(\.symbol) }, symbols,
                    file: file, line: line)
                XCTAssertEqual(candidate.measures.map { $0.chordEvents.map(\.rawInput) },
                    [["Cmaj7"], ["Dm7/F", "G7/B"], [], ["C"]], file: file, line: line)
                XCTAssertEqual(candidate.measures.first?.leadingBarlineOverride, .single,
                    "The source opens with a single bar", file: file, line: line)
                XCTAssertEqual(candidate.measures.map(\.barlineAfter), trailing, file: file, line: line)
                let page = LeadSheetPageLayoutEngine.pageLayout(for: candidate,
                    pageSize: CGSize(width: 932, height: 1_100))
                let rendered = page.systems.flatMap(\.measures)
                for (index, measure) in candidate.measures.enumerated() {
                    let matches = rendered.filter { $0.sourceMeasureID == measure.id }
                    XCTAssertEqual(matches.count, 1,
                        "Each source measure must appear exactly once, even if Rhythm wraps a row",
                        file: file, line: line)
                    let layout = try XCTUnwrap(matches.first, file: file, line: line)
                    XCTAssertEqual(layout.barlineAfter, trailing[index], file: file, line: line)
                    if index == 0 {
                        XCTAssertEqual(layout.leadingBarline ?? .single, .single,
                            "The renderer must not invent an opening double bar", file: file, line: line)
                    }
                }
            }
        }
    }

    private func readStaffFixture(noteStems: Bool = false, spacedSlashChords: Bool = false,
                                  decoratedBoundaries: Bool = false) async throws -> PDFEditableChartDraft {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(0.8)
        for y in stride(from: CGFloat(500), through: 524, by: 6) {
            context.move(to: CGPoint(x: 60, y: y))
            context.addLine(to: CGPoint(x: 544, y: y))
        }
        context.strokePath()
        for x in [CGFloat(60), 180, 300, 420, 544] {
            drawRule(x: x, width: decoratedBoundaries && x == 544 ? 2.4 : 0.8, in: context)
        }
        if decoratedBoundaries {
            drawRule(x: 304, width: 0.8, in: context)
            drawRule(x: 540, width: 0.8, in: context)
        }
        if noteStems {
            // These stems deliberately stop at the outer staff lines. They
            // satisfy the old 90% coverage and outside-endpoint predicates,
            // while their compact noteheads occupy far less than 45% of the
            // staff's rows. Local attached-body evidence must reject them.
            for x in [CGFloat(140), 260] {
                context.fillEllipse(in: CGRect(x: x - 6, y: 501, width: 6, height: 3))
                context.setLineWidth(0.8)
                context.move(to: CGPoint(x: x, y: 500))
                context.addLine(to: CGPoint(x: x, y: 524))
                context.strokePath()
            }
            // These sounded notes cross the complete staff. Their noteheads,
            // stem extensions and beam identify them as music, not dividers.
            for x in [CGFloat(120), 240] {
                context.fillEllipse(in: CGRect(x: x - 6, y: 498, width: 6, height: 4))
                context.setLineWidth(0.8)
                context.move(to: CGPoint(x: x, y: 500))
                context.addLine(to: CGPoint(x: x, y: 535))
                context.strokePath()
            }
            for x in [CGFloat(350), 372] {
                context.fillEllipse(in: CGRect(x: x - 6, y: 504, width: 6, height: 4))
                context.setLineWidth(0.8)
                context.move(to: CGPoint(x: x, y: 506))
                context.addLine(to: CGPoint(x: x, y: 536))
                context.strokePath()
            }
            context.setLineWidth(2.4)
            context.move(to: CGPoint(x: 350, y: 536))
            context.addLine(to: CGPoint(x: 372, y: 536))
            context.strokePath()
        }
        drawText("Synthetic staff boundaries", at: CGPoint(x: 60, y: 740), size: 18, in: context)
        drawText("Cmaj7", at: CGPoint(x: 76, y: 540), in: context)
        drawText(spacedSlashChords ? "Dm7 / F" : "Dm7/F", at: CGPoint(x: 188, y: 540), in: context)
        drawText(spacedSlashChords ? "G7 / B" : "G7/B", at: CGPoint(x: 248, y: 540), in: context)
        drawText("C", at: CGPoint(x: 440, y: 540), in: context)
        context.endPDFPage()
        context.closePDF()
        let original = data as Data
        let candidateDocument = PDFDocument(data: original)
        let document = try XCTUnwrap(candidateDocument)
        let page = try XCTUnwrap(document.page(at: 0))
        let text = try XCTUnwrap(page.string)
        XCTAssertTrue(text.contains("Cmaj7"))
        XCTAssertFalse(text.contains("Bar "))
        XCTAssertFalse(text.contains("|"))
        XCTAssertFalse(text.contains("Made with iReal Pro"),
            "This fixture must exercise visible staff geometry, not speech-label shortcuts")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("Synthetic source boundaries.pdf")
        defer {
            XCTAssertEqual(try? Data(contentsOf: url), original, "The original PDF bytes must remain unchanged")
            try? FileManager.default.removeItem(at: root)
        }
        try original.write(to: url)
        let draft = try await PDFEditableChartReader.read(from: url, title: "Synthetic staff boundaries")
        XCTAssertTrue(draft.usesDrawnBarlines)
        XCTAssertEqual(draft.sourcePageNumber(forRow: 0), 1)
        return draft
    }

    private func drawRule(x: CGFloat, width: CGFloat, in context: CGContext) {
        context.setLineWidth(width)
        context.move(to: CGPoint(x: x, y: 500))
        context.addLine(to: CGPoint(x: x, y: 524))
        context.strokePath()
    }

    private func drawText(_ text: String, at origin: CGPoint, size: CGFloat = 12, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text,
            attributes: attributes) as CFAttributedString)
        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = origin
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
#endif
