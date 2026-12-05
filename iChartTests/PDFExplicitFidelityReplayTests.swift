#if canImport(PDFKit)
import CryptoKit
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Opt-in, independently authored private expectations. No customer document or
/// expected music is embedded in source or uploaded by this fixture.
@MainActor
final class PDFExplicitFidelityReplayTests: XCTestCase {
    func testExplicitPrivatePDFMatchesIndependentPrintedMappingAndReopens() async throws {
        let env = ProcessInfo.processInfo.environment
        let requiresPrivateInputs = env["ICHART_PDF_FIDELITY_REQUIRED"] == "1"
        let requiredMatches = env["ICHART_PDF_FIDELITY_EXPECTED_MATCHES"].flatMap { Int($0) }
        guard let input = env["ICHART_PDF_REPLAY_INPUT_DIR"],
              let expectedPath = env["ICHART_PDF_FIDELITY_EXPECTED_PATH"],
              let outputPath = env["ICHART_PDF_FIDELITY_REPORT_PATH"] else {
            if requiresPrivateInputs { throw FidelityError.requiredInputUnavailable }
            throw XCTSkip("Explicit private input, independent mapping and private report are required.")
        }
        let root = URL(fileURLWithPath: input, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        let output = URL(fileURLWithPath: outputPath).standardizedFileURL.resolvingSymlinksInPath()
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .standardizedFileURL.resolvingSymlinksInPath()
        guard !output.path.hasPrefix(root.path + "/"), !output.path.hasPrefix(checkout.path + "/") else {
            throw FidelityError.unsafeOutput
        }
        let expectedBytes = try Data(contentsOf: URL(fileURLWithPath: expectedPath))
        let expected = try JSONDecoder().decode(Expected.self, from: expectedBytes)
        if requiresPrivateInputs {
            XCTAssertEqual(digest(expectedBytes), env["ICHART_PDF_FIDELITY_ORACLE_SHA256"])
            XCTAssertEqual(expected.sourceSHA256, env["ICHART_PDF_FIDELITY_SOURCE_SHA256"])
            XCTAssertGreaterThan(try XCTUnwrap(requiredMatches), 0)
        }
        if env["ICHART_PDF_REQUIRE_BOUNDARY_MAP"] == "1" {
            XCTAssertEqual(expected.barlines?.count, expected.rows.flatMap { $0 }.count,
                "This lane requires independently authored types for every source cell")
        }
        let manifestURL = root.appendingPathComponent("pdf-library.json")
        let manifest = try Data(contentsOf: manifestURL)
        let items = try ChartPersistenceCoders.decoder.decode([IChartPDFLibraryItem].self, from: manifest)
        var records: [[String: Any]] = []
        for item in items {
            let source = item.url(relativeTo: root).standardizedFileURL.resolvingSymlinksInPath()
            guard source.path.hasPrefix(root.path + "/") else { throw FidelityError.unsafeSource }
            let original = try Data(contentsOf: source)
            guard digest(original) == expected.sourceSHA256 else { continue }
            let diagnosticURL = output.deletingLastPathComponent()
                .appendingPathComponent("native-read-\(item.id.uuidString).private.json")
            var nativeDiagnostics: [String: Any] = [:]
            if requiresPrivateInputs {
                nativeDiagnostics = ["sourceSHA256": digest(original),
                    "independentMappingSHA256": digest(expectedBytes), "platform": executionPlatform,
                    "sourceItemID": item.id.uuidString,
                    "readerRunsBeforeDiagnosticGeometry": true]
            }
            let draft: PDFEditableChartDraft
            do {
                draft = try await PDFEditableChartReader.read(from: source, title: item.displayTitle)
            } catch {
                if requiresPrivateInputs {
                    nativeDiagnostics["readerError"] = String(describing: error)
                    nativeDiagnostics["independentNativeGeometryRead"] = nativeGeometryDiagnostics(at: source)
                    try writePrivateDiagnostics(nativeDiagnostics, to: diagnosticURL)
                }
                throw error
            }
            if requiresPrivateInputs {
                nativeDiagnostics["independentNativeGeometryRead"] = nativeGeometryDiagnostics(at: source)
                // The production reader runs first; diagnostic rendering must
                // not warm PDF/font state before the path under test.
                // Keep actual native topology and X positions before parsing,
                // conversion or assertions can stop this private diagnostic lane.
                nativeDiagnostics["rowCounts"] = draft.rows.map(\.count)
                nativeDiagnostics["rows"] = draft.rows
                nativeDiagnostics["measureCount"] = draft.rows.flatMap { $0 }.count
                nativeDiagnostics["chordTokenCount"] = draft.rows.flatMap { $0 }
                    .reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
                nativeDiagnostics["importedBarlines"] = draft.importedMeasureBarlines.map { value in
                    ["row": value.location.rowIndex, "measure": value.location.measureIndex,
                     "leading": value.leading?.rawValue ?? "nil",
                     "trailing": value.trailing?.rawValue ?? "nil"] as [String: Any]
                }
                try writePrivateDiagnostics(nativeDiagnostics, to: diagnosticURL)
            }
            var checks: [String: Bool] = [:]
            checks["printedRowTopology"] = draft.rows.map(\.count) == expected.rows.map(\.count)
            checks["allChordsInOriginalCells"] = try draft.rows.map { row in
                try row.map { cell in try cell.split(whereSeparator: \.isWhitespace)
                    .map { try ChordSymbolParser.parse(String($0)) } }
            } == expected.rows.map { row in try row.map { try $0.map(ChordSymbolParser.parse) } }
            checks["noUnresolvedCells"] = draft.rows.enumerated().allSatisfy { row, cells in
                cells.allSatisfy { draft.reviewIssue(forMeasure: $0, rowIndex: row) == nil }
            }
            checks["literalCuesAndAnchors"] = draft.importedCues.map { cueKey($0.location, $0.text) }.sorted()
                == expected.cues.map { cueKey(.init(rowIndex: $0.rowIndex, measureIndex: $0.measureIndex), $0.text) }.sorted()
            checks["explicitRepeatPairs"] = draft.importedRepeatRanges.map { repeatKey($0.start, $0.end) }.sorted()
                == expected.repeatRanges.map { repeatKey(.init(rowIndex: $0.startRow, measureIndex: $0.startMeasure),
                    .init(rowIndex: $0.endRow, measureIndex: $0.endMeasure)) }.sorted()
            let chart = try draft.makeChart(sourcePDFLibraryItemID: item.id)
            let references = Dictionary(uniqueKeysWithValues: chart.systems.enumerated().flatMap { row, system in
                system.measures.enumerated().map { measure, value in
                    (value.id, PDFImportedMeasureLocation(rowIndex: row, measureIndex: measure))
                }
            })
            checks["savedCueAnchors"] = chart.cueTexts.compactMap { cue in
                references[cue.anchorMeasureID].map { cueKey($0, cue.text) }
            }.sorted() == expected.cues.map { cueKey(.init(rowIndex: $0.rowIndex, measureIndex: $0.measureIndex), $0.text) }.sorted()
            checks["savedRepeatEndpoints"] = chart.roadmapObjects.filter { $0.type == .repeatSpan }.compactMap { span in
                guard let start = references[span.startMeasureID], let endID = span.endMeasureID,
                      let end = references[endID] else { return nil as String? }
                return repeatKey(start, end)
            }.sorted() == expected.repeatRanges.map { repeatKey(.init(rowIndex: $0.startRow, measureIndex: $0.startMeasure),
                .init(rowIndex: $0.endRow, measureIndex: $0.endMeasure)) }.sorted()
            for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
                var selectedDraft = draft
                selectedDraft.layoutStyle = style
                let styled = try selectedDraft.makeChart(sourcePDFLibraryItemID: item.id)
                let styledLocations = Dictionary(uniqueKeysWithValues: styled.systems.enumerated().flatMap { row, system in
                    system.measures.enumerated().map { measure, value in
                        (value.id, PDFImportedMeasureLocation(rowIndex: row, measureIndex: measure))
                    }
                })
                checks["selectedStyle_\(style.rawValue)"] = styled.layoutStyle == style
                checks["selectedStyleRows_\(style.rawValue)"] = styled.systems.map { $0.measures.count } == expected.rows.map(\.count)
                checks["selectedStyleChords_\(style.rawValue)"] = try styled.systems.map { system in
                    system.measures.map { $0.chordEvents.map(\.symbol) }
                } == expected.rows.map { row in try row.map { try $0.map(ChordSymbolParser.parse) } }
                checks["selectedStyleCueAnchors_\(style.rawValue)"] = styled.cueTexts.compactMap { cue in
                    styledLocations[cue.anchorMeasureID].map { cueKey($0, cue.text) }
                }.sorted() == expected.cues.map { cueKey(.init(rowIndex: $0.rowIndex, measureIndex: $0.measureIndex), $0.text) }.sorted()
                checks["selectedStyleRepeatEndpoints_\(style.rawValue)"] = styled.roadmapObjects.filter { $0.type == .repeatSpan }.compactMap { span in
                    guard let start = styledLocations[span.startMeasureID], let endID = span.endMeasureID,
                          let end = styledLocations[endID] else { return nil as String? }
                    return repeatKey(start, end)
                }.sorted() == expected.repeatRanges.map { repeatKey(.init(rowIndex: $0.startRow, measureIndex: $0.startMeasure),
                    .init(rowIndex: $0.endRow, measureIndex: $0.endMeasure)) }.sorted()
                let encoded = try JSONEncoder().encode(styled)
                let decoded = try JSONDecoder().decode(Chart.self, from: encoded)
                checks["codableReopen_\(style.rawValue)"] = decoded == styled
                let repository = FileChartRepository(url: output.deletingLastPathComponent()
                    .appendingPathComponent("repositories", isDirectory: true)
                    .appendingPathComponent("\(item.id.uuidString)-\(style.rawValue).json"))
                try repository.saveSnapshot(ChartLibrarySnapshot(charts: [styled], selectedChartID: styled.id,
                    entitlements: .free))
                let reopenedSnapshot = try XCTUnwrap(repository.loadSnapshot())
                let reopened = try XCTUnwrap(reopenedSnapshot.charts.first)
                checks["reopen_\(style.rawValue)"] = reopened == styled
                    && reopened.sourcePDFLibraryItemID == item.id
                    && reopenedSnapshot.charts.count == 1 && reopenedSnapshot.selectedChartID == styled.id
                if let expectedBarlines = expected.barlines {
                    let expectedKinds = expectedBarlines.map {
                        barlineKey($0.rowIndex, $0.measureIndex, $0.leading, $0.trailing)
                    }.sorted()
                    checks["sourceBoundaryKinds_\(style.rawValue)"] = draft.importedMeasureBarlines.map {
                        barlineKey($0.location.rowIndex, $0.location.measureIndex, $0.leading, $0.trailing)
                    }.sorted() == expectedKinds
                    let modelKinds = reopened.systems.enumerated().flatMap { row, system in
                        system.measures.enumerated().map { column, measure in
                            barlineKey(row, column, measure.leadingBarlineOverride, measure.barlineAfter)
                        }
                    }.sorted()
                    checks["savedBoundaryKinds_\(style.rawValue)"] = modelKinds == expectedKinds
                    let layout = LeadSheetPageLayoutEngine.pageLayout(for: reopened,
                        pageSize: CGSize(width: 612, height: 792))
                    let rendered = Dictionary(grouping:
                        layout.systems.flatMap(\.measures).filter { $0.sourceMeasureID != nil },
                        by: { $0.sourceMeasureID! })
                    checks["layoutBoundaryKinds_\(style.rawValue)"] = expectedBarlines.allSatisfy { expected in
                        guard reopened.systems.indices.contains(expected.rowIndex),
                              reopened.systems[expected.rowIndex].measures.indices.contains(expected.measureIndex),
                              let matches = rendered[reopened.systems[expected.rowIndex].measures[expected.measureIndex].id],
                              matches.count == 1, let printed = matches.first
                        else { return false }
                        return printed.barlineAfter == expected.trailing
                            && (expected.leading == nil || (printed.leadingBarline ?? .single) == expected.leading)
                    }
                }
            }
            checks["originalPDFExact"] = try Data(contentsOf: source) == original
            records.append(["itemID": item.id.uuidString, "checks": checks,
                "measureCount": chart.measures.count, "chordCount": chart.measures.flatMap(\.chordEvents).count,
                "cueCount": chart.cueTexts.count, "repeatCount": chart.roadmapObjects.filter { $0.type == .repeatSpan }.count])
            for (check, passed) in checks { XCTAssertTrue(passed, "Independent private mapping failed: \(check)") }
        }
        XCTAssertFalse(records.isEmpty, "The explicit expected source hash must match a current library PDF.")
        if requiresPrivateInputs { XCTAssertEqual(records.count, try XCTUnwrap(requiredMatches)) }
        let manifestExact = try Data(contentsOf: manifestURL) == manifest
        XCTAssertTrue(manifestExact)
        let report: [String: Any] = ["sourceHead": env["ICHART_PDF_REPLAY_SOURCE_HEAD"] ?? "unknown",
            "executionPlatform": executionPlatform, "requiresPrivateInputs": requiresPrivateInputs,
            "expectedSHA256": expected.sourceSHA256, "independentMappingSHA256": digest(expectedBytes),
            "requiredBoundaryMap": env["ICHART_PDF_REQUIRE_BOUNDARY_MAP"] == "1", "matchedCopies": records.count,
            "manifestExact": manifestExact, "records": records]
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: output, options: .atomic)
    }

    private var executionPlatform: String {
        #if targetEnvironment(simulator)
        return "iOS Simulator"
        #elseif os(macOS)
        return "macOS"
        #else
        return "iOS device"
        #endif
    }

    private func nativeGeometryDiagnostics(at url: URL) -> [[String: Any]] {
        guard let document = PDFDocument(url: url) else { return [["error": "PDF could not be reopened"]] }
        return (0..<document.pageCount).map { index in
            guard let page = document.page(at: index) else { return ["page": index + 1, "error": "Missing page"] }
            do {
                let systems = try PDFStaffBarlineDetector.detect(in: page)
                return ["page": index + 1, "systems": systems.map { system in
                    ["staffFrame": [Double(system.staffFrame.minX), Double(system.staffFrame.minY),
                        Double(system.staffFrame.width), Double(system.staffFrame.height)],
                     "barlineXs": system.barlineXs.map { Double($0) },
                     "barlineTypes": system.barlineTypes.map(\.rawValue)] as [String: Any]
                }]
            } catch {
                return ["page": index + 1, "error": String(describing: error)]
            }
        }
    }

    private func writePrivateDiagnostics(_ diagnostics: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: diagnostics, options: [.prettyPrinted, .sortedKeys])
            .write(to: url, options: .atomic)
    }

    private struct Expected: Decodable {
        let sourceSHA256: String
        let rows: [[[String]]]
        let cues: [Cue]
        let repeatRanges: [Repeat]
        let barlines: [Barlines]?
        struct Barlines: Decodable {
            let rowIndex: Int; let measureIndex: Int
            let leading: BarlineType?; let trailing: BarlineType
        }
        struct Cue: Decodable { let rowIndex: Int; let measureIndex: Int; let text: String }
        struct Repeat: Decodable { let startRow: Int; let startMeasure: Int; let endRow: Int; let endMeasure: Int }
    }
    private func cueKey(_ location: PDFImportedMeasureLocation, _ text: String) -> String {
        "\(location.rowIndex):\(location.measureIndex):\(text)"
    }
    private func repeatKey(_ start: PDFImportedMeasureLocation, _ end: PDFImportedMeasureLocation) -> String {
        "\(start.rowIndex):\(start.measureIndex)-\(end.rowIndex):\(end.measureIndex)"
    }
    private func barlineKey(_ row: Int, _ column: Int, _ leading: BarlineType?, _ trailing: BarlineType?) -> String {
        "\(row):\(column):\(leading?.rawValue ?? "nil"):\(trailing?.rawValue ?? "nil")"
    }
    private func digest(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
    private enum FidelityError: Error { case unsafeOutput, unsafeSource, requiredInputUnavailable }
}
#endif
