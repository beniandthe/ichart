#if canImport(PDFKit)
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Separate source operators and synthetic spoken labels exercise boundary
/// ownership without embedding or exporting private score content.
final class PDFIRealBoundaryImportTests: XCTestCase {
    func testExplicitOpeningStyleWinsOverGenericPreviousTerminatorInBothStyles() async throws {
        let draft = try await readFixture([
            Span("Bar 1, c", 36, 720),
            Span("Bar Line", 180, 720),
            Span("Opening double bar line", 300, 720),
            Span("Bar 2, g", 322, 720),
            Span("Closing final bar line", 520, 720)
        ])
        try assertTwoMeasures(draft, first: .double, last: .final)
        XCTAssertTrue(draft.importedMeasureEvidence.contains {
            $0.location == location(0, 1) && $0.originalDescription.contains("Opening double bar line")
        })
    }

    func testEmbeddedOpeningClosingAndBareFinalTermsRetainTheirKindsInBothStyles() async throws {
        for spans in [
            [Span("Bar 1, c Closing Double Bar Line", 36, 720),
             Span("Bar 2, g Final Bar Line", 322, 720)],
            [Span("Bar 1, c Opening Double Bar Line", 36, 720),
             Span("Bar 2, g Closing Final Bar Line", 322, 720)]
        ] {
            let draft = try await readFixture(spans)
            try assertTwoMeasures(draft, first: .double, last: .final)
            XCTAssertTrue(draft.importedMeasureEvidence.contains {
                $0.originalDescription.lowercased().contains("double bar line")
            })
            XCTAssertTrue(draft.importedMeasureEvidence.contains {
                $0.originalDescription.lowercased().contains("final bar line")
            })
        }
    }

    func testGenericReportsCannotDowngradeDecoratedStyleInEitherOrder() async throws {
        for boundaryTexts in [
            ["Closing double bar line", "Bar Line"],
            ["Bar Line", "Closing double bar line"],
            ["Closing double bar line", "Opening double bar line"]
        ] {
            var spans = [Span("Bar 1, c", 36, 720)]
            spans += boundaryTexts.map { Span($0, 180, 720) }
            spans += [Span("Bar 2, g", 322, 720), Span("Final bar line", 520, 720)]
            let draft = try await readFixture(spans)
            try assertTwoMeasures(draft, first: .double, last: .final)
        }
    }

    func testContradictoryDecoratedReportsRejectInsteadOfChoosingSourceOrder() async throws {
        for boundaryTexts in [
            ["Closing double bar line", "Opening final bar line"],
            ["Closing final bar line", "Opening double bar line"],
            ["Closing double bar line", "Closing final bar line"]
        ] {
            var spans = [Span("Bar 1, c", 36, 720)]
            spans += boundaryTexts.map { Span($0, 180, 720) }
            spans += [Span("Bar 2, g", 322, 720), Span("Bar Line", 520, 720)]
            do {
                _ = try await readFixture(spans)
                XCTFail("Conflicting explicit styles at one physical edge need source review")
            } catch PDFEditableChartDraftError.unsupportedStructure {
                // A generic terminator is weaker evidence; two distinct
                // decorated styles are not safely resolvable without review.
            } catch {
                XCTFail("Unexpected rejection: \(error)")
            }
        }
    }

    func testEmbeddedBoundaryDoesNotConsumeUnknownHarmonyResidue() async throws {
        let draft = try await readFixture([
            Span("Bar 1, c Closing Double Bar Line Mystery", 36, 720),
            Span("Bar 2, g Final Bar Line", 322, 720)
        ])
        XCTAssertEqual(draft.rows, [["[c Mystery]", "G"]])
        XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0))
        XCTAssertTrue(draft.importedMeasureEvidence[0].originalDescription.contains("Mystery"))
        XCTAssertTrue(draft.importedMeasureEvidence[0].originalDescription.contains("Closing Double Bar Line"))
        XCTAssertEqual(draft.importedMeasureBarlines.map(\.trailing), [.double, .final])
        for style in ChartLayoutStyle.v1NewChartOptions {
            var selected = draft
            selected.layoutStyle = style
            XCTAssertThrowsError(try selected.makeChart(sourcePDFLibraryItemID: UUID()))
        }
    }

    func testNormalBoundaryKindsStayIndependentOfRepeatEndpointsAndPrintedRows() async throws {
        let draft = try await readFixture([
            Span("Opening double bar line", 30, 720),
            Span("Opening repeat bar line", 32, 720),
            Span("Bar 1, c", 36, 720),
            Span("Closing double bar line", 520, 720),
            Span("Bar 2, g", 36, 600),
            Span("Closing repeat bar line", 520, 600),
            Span("Final bar line", 520, 600)
        ])
        XCTAssertEqual(draft.rows, [["C"], ["G"]])
        XCTAssertEqual(draft.importedRepeatRanges, [
            PDFImportedRepeatRange(start: location(0, 0), end: location(1, 0))
        ])
        for style in ChartLayoutStyle.v1NewChartOptions {
            var selected = draft
            selected.layoutStyle = style
            let chart = try selected.makeChart(sourcePDFLibraryItemID: UUID())
            XCTAssertEqual(chart.measures.map(\.leadingBarlineOverride), [.double, .single])
            XCTAssertEqual(chart.measures.map(\.barlineAfter), [.double, .final])
            let repeatSpan = try XCTUnwrap(chart.roadmapObjects.first { $0.type == .repeatSpan })
            XCTAssertEqual(repeatSpan.startMeasureID, chart.measures[0].id)
            XCTAssertEqual(repeatSpan.endMeasureID, chart.measures[1].id)
            XCTAssertEqual(try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart)), chart)
        }
    }

    private func assertTwoMeasures(_ draft: PDFEditableChartDraft, first: BarlineType,
                                   last: BarlineType, file: StaticString = #filePath,
                                   line: UInt = #line) throws {
        XCTAssertEqual(draft.rows, [["C", "G"]], file: file, line: line)
        XCTAssertTrue(draft.importedCues.isEmpty, file: file, line: line)
        XCTAssertTrue(draft.importedRepeatRanges.isEmpty, file: file, line: line)
        XCTAssertEqual(draft.importedMeasureBarlines.map(\.trailing), [first, last], file: file, line: line)
        for style in ChartLayoutStyle.v1NewChartOptions {
            var selected = draft
            selected.layoutStyle = style
            let sourceID = UUID()
            let chart = try selected.makeChart(sourcePDFLibraryItemID: sourceID)
            XCTAssertEqual(chart.layoutStyle, style, file: file, line: line)
            XCTAssertEqual(chart.measures.map { $0.chordEvents.map(\.rawInput) }, [["C"], ["G"]], file: file, line: line)
            XCTAssertEqual(chart.measures.map(\.barlineAfter), [first, last], file: file, line: line)
            XCTAssertEqual(chart.measures.map(\.leadingBarlineOverride), [.single, nil], file: file, line: line)
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, chart, file: file, line: line)
            XCTAssertEqual(reopened.sourcePDFLibraryItemID, sourceID, file: file, line: line)
        }
    }

    private func location(_ row: Int, _ measure: Int) -> PDFImportedMeasureLocation {
        .init(rowIndex: row, measureIndex: measure)
    }

    private struct Span {
        let text: String
        let x: Int
        let y: Int
        init(_ text: String, _ x: Int, _ y: Int) { self.text = text; self.x = x; self.y = y }
    }

    private func readFixture(_ spans: [Span]) async throws -> PDFEditableChartDraft {
        let bytes = syntheticPDF(spans)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try bytes.write(to: url)
        let document = try XCTUnwrap(PDFDocument(data: bytes))
        let page = try XCTUnwrap(document.page(at: 0))
        let text = try XCTUnwrap(page.string)
        XCTAssertTrue(text.contains("Made with iReal Pro"))
        let draft = try await PDFEditableChartReader.read(from: url, title: "Synthetic boundary fixture")
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        return draft
    }

    private func syntheticPDF(_ spans: [Span]) -> Data {
        var commands = spans.map {
            "BT /F1 10 Tf 3 Tr 1 0 0 1 \($0.x) \($0.y) Tm (\(escaped($0.text))) Tj ET"
        }
        commands += [
            "BT /F1 10 Tf 0 Tr 1 0 0 1 36 768 Tm (Synthetic boundary fixture) Tj ET",
            "BT /F1 10 Tf 0 Tr 1 0 0 1 36 28 Tm (Made with iReal Pro) Tj ET"
        ]
        let stream = commands.joined(separator: "\n")
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [4 0 R] /Count 1 >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents 5 0 R >>",
            "<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream"
        ]
        var result = Data("%PDF-1.4\n".utf8)
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(result.count)
            result.append(Data("\(index + 1) 0 obj\n\(object)\nendobj\n".utf8))
        }
        let xref = result.count
        result.append(Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n".utf8))
        for offset in offsets {
            result.append(Data(String(format: "%010llu 00000 n \n", UInt64(offset)).utf8))
        }
        result.append(Data("trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8))
        return result
    }

    private func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
    }
}
#endif
