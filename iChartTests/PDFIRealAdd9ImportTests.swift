#if canImport(PDFKit)
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Synthetic branded speech labels exercise the production PDF adapter. No
/// private PDF, chart text, or golden measure-count assumption is embedded here.
final class PDFIRealAdd9ImportTests: XCTestCase {
    func testSpokenAdd9RemainsDistinctFromDominantAndMajorNinths() async throws {
        let draft = try await readFixture([
            ["'C' Add 9", "c 9"],
            ["c Major 9", "c Major Add 9"]
        ])

        XCTAssertEqual(draft.rows, [["Cadd9", "C9"], ["Cmaj9", "Cadd9"]])
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.systems.map { $0.measures.count }, [2, 2])
        XCTAssertEqual(chart.measures.map { $0.chordEvents.count }, [1, 1, 1, 1])
        let symbols = chart.measures.flatMap(\.chordEvents).map(\.symbol)
        XCTAssertEqual(symbols, try ["Cadd9", "C9", "Cmaj9", "Cadd9"].map(ChordSymbolParser.parse))
        XCTAssertNotEqual(symbols[0], symbols[1])
        XCTAssertNotEqual(symbols[0], symbols[2])
    }

    func testAdd9KeepsAccidentalsSlashBassAndTheFollowingChord() async throws {
        let draft = try await readFixture([
            ["'D' Flat Add 9 Over 'A' Flat", "b Flat Add 9 e Minor 7"]
        ])

        XCTAssertEqual(draft.rows, [["Dbadd9/Ab", "Bbadd9 Em7"]])
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.measures.map { $0.chordEvents.count }, [1, 2])
        XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol),
            try ["Dbadd9/Ab", "Bbadd9", "Em7"].map(ChordSymbolParser.parse))
    }

    func testUnsupportedQualitiesAndTrailingMetadataKeepTheWholeCellForReview() async throws {
        let descriptions = [
            ["c Minor Add 9", "c Add 11"],
            ["c Add 9 Mystery", "c Add 9 4x"],
            ["c Add 9 e e 4x", "c Add 9 Intro"]
        ]
        let draft = try await readFixture(descriptions)

        XCTAssertEqual(draft.rows, descriptions.map { $0.map { "[\($0)]" } },
            "Recognizing a prefix must not silently discard the unresolved suffix or annotation")
        XCTAssertEqual(draft.rows.map(\.count), [2, 2, 2])
        for (rowIndex, row) in draft.rows.enumerated() {
            for cell in row {
                XCTAssertNotNil(draft.reviewIssue(forMeasure: cell, rowIndex: rowIndex))
                XCTAssertEqual(draft.previewText(forMeasure: cell, rowIndex: rowIndex), cell)
            }
        }
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testAnUnresolvedCellDoesNotDropItsNeighborsOrAnEmptyMeasure() async throws {
        let draft = try await readFixture([
            ["g 7", "c Add 9 Mystery"],
            ["c Add 9", ""]
        ])

        XCTAssertEqual(draft.rows, [["G7", "[c Add 9 Mystery]"], ["Cadd9", ""]])
        XCTAssertEqual(draft.rows.flatMap { $0 }.count, 4)
        XCTAssertTrue(draft.usesDrawnBarlines(inRow: 0))
        XCTAssertTrue(draft.usesDrawnBarlines(inRow: 1))
        XCTAssertNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0))
        XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][1], rowIndex: 0))
        XCTAssertNil(draft.reviewIssue(forMeasure: draft.rows[1][1], rowIndex: 1))
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testAddedNinthAndOriginalPDFLinkSurviveChartReopening() async throws {
        let draft = try await readFixture([["c Add 9 Over g", "c 9"]])
        let sourceID = UUID()
        let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
        let encoded = try JSONEncoder().encode(chart)
        let reopened = try JSONDecoder().decode(Chart.self, from: encoded)

        XCTAssertEqual(reopened.sourcePDFLibraryItemID, sourceID)
        XCTAssertEqual(reopened.systems.map { $0.measures.count }, [2])
        XCTAssertEqual(reopened.measures.flatMap(\.chordEvents).map(\.rawInput), ["Cadd9/G", "C9"])
        XCTAssertEqual(reopened.measures.flatMap(\.chordEvents).map(\.symbol),
            try ["Cadd9/G", "C9"].map(ChordSymbolParser.parse))
    }

    private func readFixture(_ rows: [[String]]) async throws -> PDFEditableChartDraft {
        let bytes = syntheticPDF(rows: rows)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try bytes.write(to: url)

        // Construct outside XCTest's autoclosure; the assertion only checks an
        // already loaded PDF. The speech labels use plain standard PDF fonts.
        let document = PDFDocument(data: bytes)
        let loadedDocument = try XCTUnwrap(document)
        let page = try XCTUnwrap(loadedDocument.page(at: 0))
        let text = try XCTUnwrap(page.string)
        XCTAssertTrue(text.contains("Made with iReal Pro"), "Exercise the branded speech adapter")
        let labelPattern = try NSRegularExpression(pattern: #"Bar [0-9]+,"#)
        XCTAssertEqual(labelPattern.numberOfMatches(in: text,
            range: NSRange(location: 0, length: (text as NSString).length)), rows.flatMap { $0 }.count,
            "Every synthetic cell must supply one positioned speech label")

        let draft = try await PDFEditableChartReader.read(from: url, title: "Synthetic added ninths")
        XCTAssertEqual(draft.rows.map(\.count), rows.map(\.count))
        XCTAssertEqual(draft.rows.indices.map { draft.sourcePageNumber(forRow: $0) },
            Array(repeating: Optional(1), count: rows.count))
        XCTAssertEqual(try Data(contentsOf: url), bytes, "Reading must preserve the original PDF bytes")
        return draft
    }

    /// Plain PDF text operators make the invisible speech spans deterministic
    /// on both macOS and iOS, independent of UIKit/CoreText drawing choices.
    private func syntheticPDF(rows: [[String]]) -> Data {
        var lines: [String] = []
        var bar = 0
        for (rowIndex, cells) in rows.enumerated() {
            for (columnIndex, description) in cells.enumerated() {
                bar += 1
                let x = 36 + columnIndex * 286
                let y = 720 - rowIndex * 92
                let label = escaped("Bar \(bar), \(description) Bar Line")
                lines.append("BT /F1 10 Tf 3 Tr 1 0 0 1 \(x) \(y) Tm (\(label)) Tj ET")
            }
        }
        lines.append("BT /F1 10 Tf 0 Tr 1 0 0 1 36 28 Tm (Made with iReal Pro) Tj ET")
        let stream = lines.joined(separator: "\n")
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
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
