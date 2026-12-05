#if canImport(PDFKit)
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Operator boundaries and positions are intentional fixture evidence. These
/// PDFs contain synthetic text only and do not use private chart material.
final class PDFIRealNotationImportTests: XCTestCase {
    func testDistinctFormCaptionsAndCountsDoNotContaminateChords() async throws {
        let captions = ["Intro", "Bridge", "Outro", "Chr", "Instrumental", "Vs 1 & 2"]
        var spans: [Span] = []
        var expectedCues: [PDFImportedCue] = []
        for (index, caption) in captions.enumerated() {
            let row = index / 3
            let column = index % 3
            let x = 36 + column * 192
            let y = 720 - row * 120
            let measureLocation = location(row, column)
            // Form captions precede their label, whereas a count after a
            // terminator still belongs to the preceding displayed measure.
            spans.append(Span(caption, x, y + 24))
            spans.append(Span("Bar \(index + 1), c Add 9", x, y))
            expectedCues.append(PDFImportedCue(location: measureLocation, text: caption))
            if index == 0 {
                spans.append(Span("4x", x + 75, y - 20))
                expectedCues.append(PDFImportedCue(location: measureLocation, text: "4x"))
            }
            spans.append(Span("Bar Line", x + 135, y))
            if index == 0 {
                spans.append(Span("2x", x + 115, y - 20))
                expectedCues.append(PDFImportedCue(location: measureLocation, text: "2x"))
            }
        }

        let draft = try await readFixture([spans], labelCounts: [6])

        XCTAssertEqual(draft.rows, Array(repeating: ["Cadd9", "Cadd9", "Cadd9"], count: 2))
        assertCues(draft.importedCues, equal: expectedCues)
        XCTAssertTrue(draft.importedRepeatRanges.isEmpty)
        XCTAssertEqual(draft.importedMeasureEvidence.map(\.sourceBarIdentifier),
                       ["1", "2", "3", "4", "5", "6"])
        XCTAssertNoThrow(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testSeparateSameBaselineLowercaseRootsRemainChordChanges() async throws {
        let draft = try await readFixture([[
            Span("Bar 1, c Add 9", 36, 720),
            Span("e Minor 7", 122, 720),
            Span("Bar Line", 250, 720),
            Span("Bar 2, a", 322, 720),
            Span("g", 380, 720),
            Span("Bar Line", 535, 720)
        ]], labelCounts: [2])

        XCTAssertEqual(draft.rows, [["Cadd9 Em7", "A G"]])
        XCTAssertTrue(draft.importedCues.isEmpty,
                      "Lowercase a-g roots must not be stripped as form metadata")
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.measures.map { $0.chordEvents.count }, [2, 2])
        XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol),
                       try ["Cadd9", "Em7", "A", "G"].map(ChordSymbolParser.parse))
    }

    func testUnknownHarmonyContinuationRequiresReviewAndSeparateCaptionIsRetained() async throws {
        let draft = try await readFixture([[
            Span("Bar 1, c Add 9", 36, 720),
            Span("Mystery", 120, 720),
            Span("Bar Line", 170, 720),
            Span("Bar 2, g 7", 228, 720),
            Span("Bar Line", 360, 720),
            Span("Mystery separate caption", 228, 700),
            Span("Bar 3, c 9", 420, 720),
            Span("Bar Line", 485, 720),
            Span("Mystery", 535, 720)
        ]], labelCounts: [3])

        XCTAssertEqual(draft.rows, [["[c Add 9 Mystery]", "G7", "[c 9 Mystery]"]])
        XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0))
        XCTAssertNil(draft.reviewIssue(forMeasure: draft.rows[0][1], rowIndex: 0))
        XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][2], rowIndex: 0),
                        "An unknown word beside harmony is not a safely separated caption")
        XCTAssertTrue(draft.importedCues.contains {
            $0.location == location(0, 1) && $0.text.contains("Mystery separate caption")
        }, "A positively separate unknown caption must remain available for source review")
        XCTAssertFalse(draft.importedCues.contains { $0.text == "Mystery" })
        XCTAssertTrue(draft.importedMeasureEvidence.contains {
            $0.location == location(0, 0) && $0.originalDescription.contains("Mystery")
        })
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testMixedSameSpanMetadataKeepsTheWholeCellForReview() async throws {
        let draft = try await readFixture([[
            Span("Bar 1, c Add 9 4x Bar Line", 36, 720),
            Span("Bar 2, c Add 9 Mystery Bar Line", 322, 720)
        ]], labelCounts: [2])

        XCTAssertEqual(draft.rows, [["[c Add 9 4x]", "[c Add 9 Mystery]"]])
        XCTAssertTrue(draft.importedCues.isEmpty,
                      "A recognized word inside mixed chord text is not independent cue evidence")
        for cell in draft.rows[0] {
            XCTAssertNotNil(draft.reviewIssue(forMeasure: cell, rowIndex: 0))
            XCTAssertEqual(draft.previewText(forMeasure: cell, rowIndex: 0), cell)
        }
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testUntrustedTypedLabelSetsKeepFallbackConservative() async throws {
        let cases: [[Span]] = [
            // A PDFKit-positioned visible label is absent from mode-3 spans.
            [Span("Bar 1, c Add 9 4x Bar Line", 36, 720),
             Span("Bar 2, g 7 Bar Line", 322, 720, mode: 0)],
            // Duplicate source IDs cannot satisfy one-to-one label trust.
            [Span("Bar 1, c Add 9 4x Bar Line", 36, 720),
             Span("Bar 1, g 7 Bar Line", 322, 720)]
        ]
        for spans in cases {
            let draft = try await readFixture([spans], labelCounts: [2])

            XCTAssertEqual(draft.rows.map(\.count), [2])
            XCTAssertTrue(draft.rows[0][0].contains("c Add 9 4x"))
            XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0),
                            "Trust failure must not turn a mixed count into a valid chord")
            XCTAssertEqual(draft.rows[0][1], "G7")
            XCTAssertTrue(draft.importedCues.isEmpty)
            XCTAssertTrue(draft.importedRepeatRanges.isEmpty)
            XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
        }
    }

    func testSparseBarIDsRepeatPairsAndSecondPageLocationsFollowDisplayedRows() async throws {
        let draft = try await readFixture([
            [Span("Bar 1, c 7", 36, 720),
             Span("Opening repeat bar line", 145, 720),
             Span("Bar 4, g 7", 322, 720),
             Span("Bar Line", 455, 720),
             Span("Bar 9, f 7", 36, 600),
             Span("Closing repeat bar line", 145, 600)],
            [Span("Bridge", 36, 744),
             Span("Bar 20, a Minor 7", 36, 720),
             Span("Closing repeat bar line", 150, 720),
             Span("D.S. al Fine", 322, 744),
             Span("Bar 21, c Add 9", 322, 720),
             Span("Symbol: Segno", 400, 700),
             Span("Bar Line", 500, 720),
             Span("3x", 470, 700)]
        ], labelCounts: [3, 2])

        XCTAssertEqual(draft.rows, [["C7", "G7"], ["F7"], ["Am7", "Cadd9"]])
        XCTAssertEqual(draft.rows.flatMap { $0 }.count, 5,
                       "Sparse source IDs describe provenance, not missing displayed cells")
        XCTAssertEqual(draft.rows.indices.map { draft.sourcePageNumber(forRow: $0) }, [1, 1, 2])
        XCTAssertEqual(draft.importedRepeatRanges, [
            PDFImportedRepeatRange(start: location(0, 1), end: location(1, 0))
        ], "A standalone close or ambiguous navigation must not invent another repeat link")
        assertCues(draft.importedCues, equal: [
            PDFImportedCue(location: location(2, 0), text: "Bridge"),
            PDFImportedCue(location: location(2, 0), text: "Closing repeat bar line"),
            PDFImportedCue(location: location(2, 1), text: "D.S. al Fine"),
            PDFImportedCue(location: location(2, 1), text: "Segno"),
            PDFImportedCue(location: location(2, 1), text: "3x")
        ])
        XCTAssertEqual(draft.importedMeasureEvidence.map(\.location),
                       [location(0, 0), location(0, 1), location(1, 0), location(2, 0), location(2, 1)])
        XCTAssertEqual(draft.importedMeasureEvidence.map(\.sourceBarIdentifier), ["1", "4", "9", "20", "21"])
    }

    func testTransformedSeparateHeadingsAndKnownControlsAnchorToFollowingMeasures() async throws {
        let spans = [
            Span("Title:Synthetic annotation transfer", 12, 775),
            Span("Style:Even groove", 12, 765),
            Span("Composer:Fixture Writer", 12, 755),
            Span("Symbol:Intro", 12, 744),
            Span("Bar 1, c Add 9", 12, 720),
            Span("e", 90, 720),
            Span("e", 120, 720),
            Span("Bar Line", 160, 720),
            Span("Symbol:Verse", 190, 744),
            Span("Bar 2, g 7", 190, 720),
            Span("Bar Line", 325, 720),
            Span("Pre-chorus", 368, 744),
            Span("Bar 3, f", 368, 720),
            Span("Bar Line", 500, 720),
            Span("Rehearsal Symbol:C", 12, 624),
            Span("Bar 4, d Minor 7", 12, 600),
            Span("Bar Line", 160, 600),
            Span("First Ending", 190, 624),
            Span("Bar 5, e Minor 7", 190, 600),
            Span("Bar Line", 325, 600),
            Span("Second Ending", 368, 624),
            Span("Bar 6, a 7", 368, 600),
            Span("Bar Line", 500, 600)
        ]
        let draft = try await readFixture([spans], labelCounts: [6], transformedSpans: true)

        XCTAssertEqual(draft.rows, [["Cadd9 E E", "G7", "F"], ["Dm7", "Em7", "A7"]],
            "Separate headings and controls cannot become harmony or consume repeated chord events")
        assertCues(draft.importedCues, equal: [
            PDFImportedCue(location: location(0, 0), text: "Intro"),
            PDFImportedCue(location: location(0, 1), text: "Verse"),
            PDFImportedCue(location: location(0, 2), text: "Pre-chorus"),
            PDFImportedCue(location: location(1, 0), text: "C"),
            PDFImportedCue(location: location(1, 1), text: "First Ending"),
            PDFImportedCue(location: location(1, 2), text: "Second Ending")
        ])
        XCTAssertTrue(draft.importedRepeatRanges.isEmpty,
            "An ending label alone does not establish an ending or repeat range")
        let firstEvidence = try XCTUnwrap(draft.importedMeasureEvidence.first)
        for heading in ["Title:Synthetic annotation transfer", "Style:Even groove", "Composer:Fixture Writer"] {
            XCTAssertTrue(firstEvidence.originalDescription.contains(heading),
                "Ignored heading controls must remain in source evidence")
        }
        for (label, target) in [("Rehearsal Symbol:C", location(1, 0)),
                                ("First Ending", location(1, 1)), ("Second Ending", location(1, 2))] {
            XCTAssertTrue(draft.importedMeasureEvidence.contains {
                $0.location == target && $0.originalDescription.contains(label)
            }, "Source evidence must follow the same next-measure ownership as its cue")
        }
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(chart.measures.map { $0.chordEvents.map(\.rawInput) },
            [["Cadd9", "E", "E"], ["G7"], ["F"], ["Dm7"], ["Em7"], ["A7"]])
        XCTAssertEqual(Set(chart.measures[0].chordEvents.map(\.id)).count, 3)
        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        for (measure, caption) in zip(chart.measures, ["Intro", "Verse", "Pre-chorus", "C", "First Ending", "Second Ending"]) {
            XCTAssertTrue(chart.cueTexts.contains {
                $0.anchorMeasureID == measure.id && $0.text == caption && $0.position == .above
            })
        }
    }

    func testTransformedUnknownSeparateCaptionAndSameSpanUnknownStillRequireReview() async throws {
        let cases = [
            [Span("Bar 1, c Add 9", 12, 720),
             Span("Bar Line", 160, 720),
             Span("Mystery form", 190, 744),
             Span("Bar 2, g 7", 190, 720),
             Span("Bar Line", 325, 720)],
            [Span("Bar 1, c Add 9 Mystery Bar Line", 12, 720),
             Span("Bar 2, g 7 Bar Line", 190, 720)],
            [Span("Bar 1, c Add 9", 12, 720),
             Span("Bar Line", 160, 720),
             Span("Title:Late heading", 190, 744),
             Span("Bar 2, g 7", 190, 720),
             Span("Bar Line", 325, 720)]
        ]
        for (index, spans) in cases.enumerated() {
            let draft = try await readFixture([spans], labelCounts: [2], transformedSpans: true)

            XCTAssertEqual(draft.rows.map(\.count), [2])
            XCTAssertEqual(draft.rows[0][1], "G7")
            XCTAssertNotNil(draft.reviewIssue(forMeasure: draft.rows[0][0], rowIndex: 0),
                "Unknown or misplaced controls cannot be accepted from origin-less transformed spans")
            XCTAssertEqual(draft.previewText(forMeasure: draft.rows[0][0], rowIndex: 0), draft.rows[0][0])
            let sourceText = index == 2 ? "Late heading" : "Mystery"
            XCTAssertTrue(draft.rows[0][0].contains(sourceText), "Keep unresolved source wording for correction")
            XCTAssertTrue(draft.importedMeasureEvidence.contains { $0.originalDescription.contains(sourceText) })
            XCTAssertTrue(draft.importedRepeatRanges.isEmpty)
            XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
        }
    }

    private func location(_ row: Int, _ measure: Int) -> PDFImportedMeasureLocation {
        PDFImportedMeasureLocation(rowIndex: row, measureIndex: measure)
    }

    private func assertCues(_ actual: [PDFImportedCue], equal expected: [PDFImportedCue],
                            file: StaticString = #filePath, line: UInt = #line) {
        func keys(_ cues: [PDFImportedCue]) -> [String] {
            cues.map { "\($0.location.rowIndex):\($0.location.measureIndex):\($0.text)" }.sorted()
        }
        XCTAssertEqual(keys(actual), keys(expected), file: file, line: line)
        XCTAssertTrue(actual.allSatisfy { $0.atFraction.isFinite && (0...1).contains($0.atFraction) },
                      file: file, line: line)
    }

    private struct Span {
        let text: String
        let x: Int
        let y: Int
        var mode: Int = 3

        init(_ text: String, _ x: Int, _ y: Int, mode: Int = 3) {
            self.text = text
            self.x = x
            self.y = y
            self.mode = mode
        }
    }

    private func readFixture(_ pages: [[Span]], labelCounts: [Int],
                             transformedSpans: Bool = false) async throws -> PDFEditableChartDraft {
        let bytes = syntheticPDF(pages: pages, transformedSpans: transformedSpans)
        if transformedSpans {
            let operators = try XCTUnwrap(String(data: bytes, encoding: .utf8))
            XCTAssertTrue(operators.contains("q 1.054018 0 0 1.054018 28 0 cm"))
            XCTAssertTrue(operators.contains("BT /F1 1 Tf 3 Tr 9 0 0 9"),
                "Exercise separate mode-3 spans with the observed scaled text-matrix form")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try bytes.write(to: url)

        let document = PDFDocument(data: bytes)
        let loadedDocument = try XCTUnwrap(document)
        XCTAssertEqual(loadedDocument.pageCount, pages.count)
        XCTAssertEqual(labelCounts.count, pages.count)
        let labelPattern = try NSRegularExpression(pattern: #"Bar [0-9]+,"#)
        for index in pages.indices {
            let page = try XCTUnwrap(loadedDocument.page(at: index))
            let text = try XCTUnwrap(page.string)
            XCTAssertTrue(text.contains("Synthetic notation fixture"))
            XCTAssertTrue(text.contains("Made with iReal Pro"))
            XCTAssertEqual(labelPattern.numberOfMatches(in: text,
                range: NSRange(location: 0, length: (text as NSString).length)), labelCounts[index],
                "Each authored source label must also be positioned by PDFKit")
        }
        let draft = try await PDFEditableChartReader.read(from: url, title: "Synthetic notation fixture")
        XCTAssertEqual(try Data(contentsOf: url), bytes, "Import must preserve original PDF bytes")
        return draft
    }

    /// Each semantic span is a separate Tj with its own text matrix. Standard
    /// fonts avoid platform-specific UIKit/CoreText output and font encodings.
    private func syntheticPDF(pages: [[Span]], transformedSpans: Bool = false) -> Data {
        let pageIDs = pages.indices.map { 4 + $0 * 2 }
        var objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [\(pageIDs.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(pages.count) >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
        ]
        for (index, spans) in pages.enumerated() {
            var commands = spans.map {
                transformedSpans
                    ? "q 1.054018 0 0 1.054018 28 0 cm BT /F1 1 Tf \($0.mode) Tr 9 0 0 9 \($0.x) \($0.y) Tm (\(escaped($0.text))) Tj ET Q"
                    : "BT /F1 10 Tf \($0.mode) Tr 1 0 0 1 \($0.x) \($0.y) Tm (\(escaped($0.text))) Tj ET"
            }
            commands.append("BT /F1 10 Tf 0 Tr 1 0 0 1 36 768 Tm (Synthetic notation fixture) Tj ET")
            commands.append("BT /F1 10 Tf 0 Tr 1 0 0 1 36 28 Tm (Made with iReal Pro) Tj ET")
            let stream = commands.joined(separator: "\n")
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents \(pageIDs[index] + 1) 0 R >>")
            objects.append("<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream")
        }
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
