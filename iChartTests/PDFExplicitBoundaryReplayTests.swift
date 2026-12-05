import CryptoKit
import Foundation
import XCTest
#if canImport(PDFKit)
import PDFKit
@testable import iChart
#endif

/// Opt-in private oracle: complete printed row topology and explicitly selected
/// chord cells. Other chord cells are counted, not certified against the source.
/// Keep input PDFs, oracle, report and isolated repositories outside the checkout.
@MainActor
final class PDFExplicitBoundaryReplayTests: XCTestCase {
    func testExplicitPrivatePDFMatchesTopologyAndPartialChordCellsAndReopens() async throws {
        let environment = ProcessInfo.processInfo.environment
        func value(_ suffix: String) throws -> String? {
            let key = "ICHART_PDF_BOUNDARY_" + suffix
            let direct = environment[key]
            let runner = environment["TEST_RUNNER_" + key]
            if let direct, let runner, direct != runner { throw ReplayError.conflictingEnvironment }
            return direct ?? runner
        }
        guard let required = try value("REQUIRED") else {
            throw XCTSkip("Set the required private boundary-replay flag and pinned inputs to opt in.")
        }
        guard required == "1" else { throw ReplayError.invalidRequiredFlag }
        #if canImport(PDFKit)
        func requiredValue(_ suffix: String) throws -> String {
            guard let result = try value(suffix), !result.isEmpty else { throw ReplayError.missingRequiredInput }
            return result
        }
        let root = canonical(try requiredValue("INPUT_DIR"), directory: true)
        let oracleURL = canonical(try requiredValue("EXPECTED_PATH"))
        let output = canonical(try requiredValue("REPORT_PATH"))
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .standardizedFileURL.resolvingSymlinksInPath()
        guard !isWithin(root, checkout), !isWithin(oracleURL, checkout),
              !isWithin(output, checkout), !isWithin(output, root), output != oracleURL else {
            throw ReplayError.privatePathsMustBeOutsideCheckout
        }
        let sourceHead = try requiredValue("SOURCE_HEAD")
        let sourceSHA256 = try requiredValue("SOURCE_SHA256")
        let oracleSHA256 = try requiredValue("ORACLE_SHA256")
        let manifestSHA256 = try requiredValue("MANIFEST_SHA256")
        guard let expectedMatches = Int(try requiredValue("EXPECTED_MATCHES")), expectedMatches > 0 else {
            throw ReplayError.invalidExpectedMatches
        }
        guard [sourceSHA256, oracleSHA256, manifestSHA256].allSatisfy(isSHA256) else {
            throw ReplayError.invalidHash
        }
        let oracleBytes = try Data(contentsOf: oracleURL)
        guard digest(oracleBytes) == oracleSHA256 else { throw ReplayError.oracleHashMismatch }
        let expected = try JSONDecoder().decode(Expected.self, from: oracleBytes)
        try expected.validate()
        guard expected.sourceSHA256 == sourceSHA256 else { throw ReplayError.sourceHashMismatch }
        let manifestURL = root.appendingPathComponent("pdf-library.json")
        let manifestBytes = try Data(contentsOf: manifestURL)
        guard digest(manifestBytes) == manifestSHA256 else { throw ReplayError.manifestHashMismatch }
        let items = try ChartPersistenceCoders.decoder.decode([IChartPDFLibraryItem].self, from: manifestBytes)
        guard items.count == expectedMatches, Set(items.map(\.id)).count == items.count else {
            throw ReplayError.manifestCountMismatch
        }
        var report = Report(sourceHead: sourceHead, executionPlatform: executionPlatform,
            expectedSourceSHA256: sourceSHA256, independentMappingSHA256: oracleSHA256,
            manifestSHA256Before: manifestSHA256, expectedMatches: expectedMatches,
            expectedRowMeasureCounts: expected.rowMeasureCounts,
            assertedChordCellLocations: expected.partialChordCells.map {
                "\($0.rowIndex):\($0.measureIndex)"
            },
            assertedChordCellCount: expected.partialChordCells.count,
            unassertedChordCellCount: expected.measureCount - expected.partialChordCells.count,
            assertedChordChangeCount: expected.partialChordCells.reduce(0) { $0 + $1.chords.count },
            limitations: expected.limitations ?? [])
        try write(report, to: output)
        for item in items {
            try Task.checkCancellation()
            let source = item.url(relativeTo: root).standardizedFileURL.resolvingSymlinksInPath()
            guard isWithin(source, root), source != root,
                  source.pathExtension.lowercased() == "pdf",
                  try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw ReplayError.unsafeSource
            }
            let original = try Data(contentsOf: source)
            guard digest(original) == sourceSHA256 else { throw ReplayError.sourceHashMismatch }
            var record = Record(itemID: item.id)
            do {
                // First PDFKit operation in this replay. Do not inspect or render
                // the source before exercising the production reader.
                let draft = try await PDFEditableChartReader.read(from: source, title: item.displayTitle)
                record.checks["productionReaderSucceeded"] = true
                record.observedRowMeasureCounts = draft.rows.map(\.count)
                record.observedMeasureCount = draft.rows.reduce(0) { $0 + $1.count }
                record.checks["completePrintedRowTopology"] = record.observedRowMeasureCounts == expected.rowMeasureCounts
                record.checks["completePrintedMeasureCount"] = record.observedMeasureCount == expected.measureCount
                for cell in expected.partialChordCells {
                    let key = "\(cell.rowIndex):\(cell.measureIndex)"
                    if draft.rows.indices.contains(cell.rowIndex),
                       draft.rows[cell.rowIndex].indices.contains(cell.measureIndex) {
                        record.partialCellChecks[key] = parsesAsExpected(
                            draft.rows[cell.rowIndex][cell.measureIndex], cell.chords)
                    } else {
                        record.partialCellChecks[key] = false
                    }
                }
                record.checks["partialChordsInOriginalCells"] = record.partialCellChecks.values.allSatisfy { $0 }
                for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
                    try Task.checkCancellation()
                    var selectedDraft = draft
                    selectedDraft.layoutStyle = style
                    let chart = try selectedDraft.makeChart(sourcePDFLibraryItemID: item.id)
                    let key = style.rawValue
                    record.observedChordCountsByStyle[key] = chart.measures.flatMap(\.chordEvents).count
                    record.checks["selectedStyle_" + key] = chart.layoutStyle == style
                    record.checks["selectedStyleRows_" + key] = chart.systems.map { $0.measures.count } == expected.rowMeasureCounts
                    record.checks["selectedStyleMeasureCount_" + key] = chart.measures.count == expected.measureCount
                    record.checks["selectedStylePartialChords_" + key] = matchesPartialCells(chart, expected.partialChordCells)
                    let encoded = try JSONEncoder().encode(chart)
                    let decoded = try JSONDecoder().decode(Chart.self, from: encoded)
                    record.checks["codableReopen_" + key] = decoded == chart
                    let repositoryURL = output.deletingLastPathComponent()
                        .appendingPathComponent("repositories", isDirectory: true)
                        .appendingPathComponent(item.id.uuidString + "-" + key + ".json")
                        .standardizedFileURL.resolvingSymlinksInPath()
                    guard !isWithin(repositoryURL, checkout), !isWithin(repositoryURL, root),
                          repositoryURL != oracleURL, repositoryURL != output else {
                        throw ReplayError.privatePathsMustBeOutsideCheckout
                    }
                    let repository = FileChartRepository(url: repositoryURL)
                    try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id,
                        entitlements: .free))
                    let snapshot = try XCTUnwrap(repository.loadSnapshot())
                    let reopened = try XCTUnwrap(snapshot.charts.first)
                    record.checks["repositoryReopen_" + key] = reopened == chart
                        && reopened.sourcePDFLibraryItemID == item.id
                        && snapshot.charts.count == 1 && snapshot.selectedChartID == chart.id
                    record.checks["repositoryRowsAndCount_" + key] = reopened.systems.map { $0.measures.count }
                        == expected.rowMeasureCounts && reopened.measures.count == expected.measureCount
                    record.checks["repositoryPartialChords_" + key] = matchesPartialCells(reopened, expected.partialChordCells)
                }
                record.checks["originalPDFExact"] = try Data(contentsOf: source) == original
                record.checks["completed"] = true
            } catch {
                record.error = String(describing: error)
                record.checks["completed"] = false
                record.checks["originalPDFExact"] = (try? Data(contentsOf: source)) == original
                report.records.append(record)
                report.manifestSHA256After = try? digest(Data(contentsOf: manifestURL))
                try write(report, to: output)
                throw error
            }
            report.records.append(record)
            try write(report, to: output)
            for (name, passed) in record.checks { XCTAssertTrue(passed, "Private boundary replay failed: " + name) }
        }
        report.manifestSHA256After = try digest(Data(contentsOf: manifestURL))
        report.completed = true
        try write(report, to: output)
        XCTAssertEqual(report.records.count, expectedMatches)
        XCTAssertEqual(report.manifestSHA256After, manifestSHA256)
        #else
        throw ReplayError.requiredPDFKitSupportUnavailable
        #endif
    }

    #if canImport(PDFKit)
    private struct Expected: Decodable {
        let sourceSHA256: String
        let rowMeasureCounts: [Int]
        let expectedMeasureCount: Int?
        let partialChordCells: [Cell]
        let limitations: [String]?
        var measureCount: Int { rowMeasureCounts.reduce(0, +) }
        struct Cell: Decodable {
            let rowIndex: Int
            let measureIndex: Int
            let chords: [String]
        }
        func validate() throws {
            guard !rowMeasureCounts.isEmpty, rowMeasureCounts.allSatisfy({ $0 > 0 }),
                  !partialChordCells.isEmpty, partialChordCells.count <= measureCount else {
                throw ReplayError.invalidOracle
            }
            if let expectedMeasureCount, expectedMeasureCount != measureCount {
                throw ReplayError.invalidOracle
            }
            var locations: Set<String> = []
            for cell in partialChordCells {
                guard rowMeasureCounts.indices.contains(cell.rowIndex), cell.measureIndex >= 0,
                      cell.measureIndex < rowMeasureCounts[cell.rowIndex],
                      locations.insert("\(cell.rowIndex):\(cell.measureIndex)").inserted else {
                    throw ReplayError.invalidOracle
                }
                _ = try cell.chords.map(ChordSymbolParser.parse)
            }
        }
    }
    private struct Report: Encodable {
        let schemaVersion = 1
        let assertionScope = "Complete printed row topology; only explicitly enumerated chord cells. Observed total chords are not independently asserted."
        let sourceHead: String
        let executionPlatform: String
        let requiresPrivateInputs = true
        let productionReaderRunsFirst = true
        let expectedSourceSHA256: String
        let independentMappingSHA256: String
        let manifestSHA256Before: String
        let expectedMatches: Int
        let expectedRowMeasureCounts: [Int]
        let assertedChordCellLocations: [String]
        let assertedChordCellCount: Int
        let unassertedChordCellCount: Int
        let assertedChordChangeCount: Int
        let limitations: [String]
        var manifestSHA256After: String?
        var completed = false
        var records: [Record] = []
    }
    private struct Record: Encodable {
        let itemID: UUID
        var observedRowMeasureCounts: [Int] = []
        var observedMeasureCount: Int?
        var observedChordCountsByStyle: [String: Int] = [:]
        var partialCellChecks: [String: Bool] = [:]
        var checks: [String: Bool] = [:]
        var error: String?
    }
    private func matchesPartialCells(_ chart: Chart, _ cells: [Expected.Cell]) -> Bool {
        cells.allSatisfy { cell in
            guard chart.systems.indices.contains(cell.rowIndex),
                  chart.systems[cell.rowIndex].measures.indices.contains(cell.measureIndex),
                  let expected = try? cell.chords.map(ChordSymbolParser.parse) else { return false }
            return chart.systems[cell.rowIndex].measures[cell.measureIndex].chordEvents.map(\.symbol) == expected
        }
    }
    private func parsesAsExpected(_ text: String, _ tokens: [String]) -> Bool {
        guard let actual = try? text.split(whereSeparator: \.isWhitespace).map({ try ChordSymbolParser.parse(String($0)) }),
              let expected = try? tokens.map(ChordSymbolParser.parse) else { return false }
        return actual == expected
    }
    private func canonical(_ path: String, directory: Bool = false) -> URL {
        URL(fileURLWithPath: path, isDirectory: directory).standardizedFileURL.resolvingSymlinksInPath()
    }
    private func isWithin(_ url: URL, _ directory: URL) -> Bool {
        url.path == directory.path || url.path.hasPrefix(directory.path + "/")
    }
    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    private func isSHA256(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { "0123456789abcdef".contains($0) }
    }
    private func write(_ report: Report, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: url, options: .atomic)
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
    #endif
    private enum ReplayError: Error {
        case conflictingEnvironment, invalidRequiredFlag, missingRequiredInput
        case invalidExpectedMatches, invalidHash, invalidOracle
        case oracleHashMismatch, sourceHashMismatch, manifestHashMismatch, manifestCountMismatch
        case privatePathsMustBeOutsideCheckout, unsafeSource, requiredPDFKitSupportUnavailable
    }
}
