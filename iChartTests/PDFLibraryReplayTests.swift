#if os(macOS) && canImport(PDFKit)
import CryptoKit
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Opt-in compatibility inventory, not an assertion that extracted music is correct.
/// The report includes private PDF titles, rows and review issues; keep it outside Git.
final class PDFLibraryReplayTests: XCTestCase {
    func testProductionReaderAgainstExplicitSavedPDFLibrary() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let input = environment["ICHART_PDF_REPLAY_INPUT_DIR"], !input.isEmpty,
              let output = environment["ICHART_PDF_REPLAY_REPORT_PATH"], !output.isEmpty else {
            throw XCTSkip("Set the explicit PDF library input and private report output to opt into replay.")
        }
        let root = URL(fileURLWithPath: input, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        let reportURL = URL(fileURLWithPath: output).standardizedFileURL.resolvingSymlinksInPath()
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .standardizedFileURL.resolvingSymlinksInPath()
        guard !isWithin(reportURL, directory: root), !isWithin(reportURL, directory: checkout) else {
            throw ReplayError.reportMustBeOutsideLibraryAndCheckout
        }
        let manifestURL = root.appendingPathComponent("pdf-library.json")
        let manifestBytes = try Data(contentsOf: manifestURL)
        let items = try ChartPersistenceCoders.decoder.decode([IChartPDFLibraryItem].self, from: manifestBytes)
            .sorted { $0.relativePath == $1.relativePath
                ? $0.id.uuidString < $1.id.uuidString : $0.relativePath < $1.relativePath }
        var report = ReplayReport(sourceHead: environment["ICHART_PDF_REPLAY_SOURCE_HEAD"],
            manifestSHA256Before: digest(manifestBytes), expectedEntryCount: items.count)
        try write(report, to: reportURL)

        for (index, item) in items.enumerated() {
            try Task.checkCancellation()
            var record = ReplayRecord(ordinal: index + 1, itemID: item.id, source: item.source.rawValue,
                conversionFlowEligible: item.source == .personalImport, fileName: item.fileName,
                displayTitle: item.displayTitle, relativePath: item.relativePath)
            let url = item.url(relativeTo: root).standardizedFileURL.resolvingSymlinksInPath()
            let started = Date()
            var wasCancelled = false
            do {
                guard isWithin(url, directory: root), url.pathExtension.lowercased() == "pdf",
                      try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw ReplayError.manifestEntryIsNotAnOwnedRegularPDF
                }
                record.sha256Before = try digestFile(url)
                record.fileSizeBytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                record.pdf = autoreleasepool { inspect(url) }
                let readStarted = Date()
                do {
                    let draft = try await PDFEditableChartReader.read(from: url, title: item.displayTitle)
                    record.readDurationMilliseconds = Date().timeIntervalSince(readStarted) * 1_000
                    record.readSucceeded = true
                    record.rows = draft.rows
                    record.importedCues = draft.importedCues.map { .init(row: $0.location.rowIndex + 1,
                        measure: $0.location.measureIndex + 1, text: $0.text, atFraction: $0.atFraction) }
                    record.importedRepeatRanges = draft.importedRepeatRanges.map { .init(
                        startRow: $0.start.rowIndex + 1, startMeasure: $0.start.measureIndex + 1,
                        endRow: $0.end.rowIndex + 1, endMeasure: $0.end.measureIndex + 1) }
                    record.rowPageNumbers = draft.rows.indices.map { draft.sourcePageNumber(forRow: $0) }
                    record.drawnBarlineRows = draft.rows.indices.filter { draft.usesDrawnBarlines(inRow: $0) }
                    for (row, measures) in draft.rows.enumerated() {
                        for (measure, text) in measures.enumerated() {
                            if let issue = draft.reviewIssue(forMeasure: text, rowIndex: row) {
                                record.reviewIssues.append(.init(row: row + 1, measure: measure + 1,
                                    text: text, issue: issue))
                            }
                        }
                    }
                    record.makeChartAttempted = true
                    do {
                        let chart = try draft.makeChart(sourcePDFLibraryItemID: item.id)
                        record.makeChartSucceeded = true
                        record.measureCount = chart.measures.count
                        record.chordEventCount = chart.measures.flatMap(\.chordEvents).count
                    } catch {
                        record.makeChartErrorType = String(reflecting: type(of: error))
                        record.makeChartError = error.localizedDescription
                    }
                } catch {
                    record.readDurationMilliseconds = Date().timeIntervalSince(readStarted) * 1_000
                    record.readErrorType = String(reflecting: type(of: error))
                    record.readError = error.localizedDescription
                    wasCancelled = error is CancellationError
                }
            } catch {
                record.fileErrorType = String(reflecting: type(of: error))
                record.fileError = error.localizedDescription
                wasCancelled = error is CancellationError
            }
            if record.sha256Before != nil {
                do {
                    record.sha256After = try digestFile(url)
                    record.originalBytesUnchanged = record.sha256Before == record.sha256After
                } catch {
                    record.preservationError = error.localizedDescription
                }
            }
            record.durationMilliseconds = Date().timeIntervalSince(started) * 1_000
            report.records.append(record)
            // Keep a durable partial report if a later document crashes or hangs PDFKit.
            try write(report, to: reportURL)
            if wasCancelled { throw CancellationError() }
        }
        report.manifestSHA256After = try digestFile(manifestURL)
        report.completedAt = Date()
        try write(report, to: reportURL)
        XCTAssertEqual(report.records.count, items.count, "Every manifest entry must receive a report.")
        XCTAssertEqual(report.manifestSHA256Before, report.manifestSHA256After,
            "Read-only replay must not change the library manifest.")
        for record in report.records where record.sha256Before != nil {
            XCTAssertEqual(record.originalBytesUnchanged, true,
                "Read-only replay changed or lost original PDF at ordinal \(record.ordinal).")
        }
        print("PDF replay completed: \(report.records.count) entries; \(report.readSuccessCount) read; "
            + "\(report.validDraftCount) issue-free drafts; \(report.makeChartSuccessCount) accepted by makeChart. "
            + "Extraction correctness was not asserted.")
    }

    private struct ReplayReport: Encodable {
        let schemaVersion = 1
        let sourceHead: String?
        let startedAt = Date()
        var completedAt: Date?
        let manifestSHA256Before: String
        var manifestSHA256After: String?
        let expectedEntryCount: Int
        var records: [ReplayRecord] = []
        var readSuccessCount: Int { records.filter(\.readSucceeded).count }
        var validDraftCount: Int { records.filter { $0.readSucceeded && $0.reviewIssues.isEmpty }.count }
        var makeChartCount: Int { records.filter(\.makeChartAttempted).count }
        var makeChartSuccessCount: Int { records.filter(\.makeChartSucceeded).count }

        // Explicitly persist computed totals as well as the per-document evidence.
        enum CodingKeys: String, CodingKey {
            case schemaVersion, sourceHead, startedAt, completedAt, manifestSHA256Before, manifestSHA256After
            case expectedEntryCount, records, readSuccessCount, validDraftCount, makeChartCount, makeChartSuccessCount
        }
        func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(schemaVersion, forKey: .schemaVersion)
            try values.encodeIfPresent(sourceHead, forKey: .sourceHead)
            try values.encode(startedAt, forKey: .startedAt)
            try values.encodeIfPresent(completedAt, forKey: .completedAt)
            try values.encode(manifestSHA256Before, forKey: .manifestSHA256Before)
            try values.encodeIfPresent(manifestSHA256After, forKey: .manifestSHA256After)
            try values.encode(expectedEntryCount, forKey: .expectedEntryCount)
            try values.encode(records, forKey: .records)
            try values.encode(readSuccessCount, forKey: .readSuccessCount)
            try values.encode(validDraftCount, forKey: .validDraftCount)
            try values.encode(makeChartCount, forKey: .makeChartCount)
            try values.encode(makeChartSuccessCount, forKey: .makeChartSuccessCount)
        }
    }

    private struct ReplayRecord: Encodable {
        let ordinal: Int
        let itemID: UUID
        let source: String
        let conversionFlowEligible: Bool
        let fileName: String
        let displayTitle: String
        let relativePath: String
        var fileSizeBytes: Int?
        var sha256Before: String?
        var sha256After: String?
        var originalBytesUnchanged: Bool?
        var preservationError: String?
        var pdf: PDFInspection?
        var readSucceeded = false
        var readDurationMilliseconds: Double?
        var readErrorType: String?
        var readError: String?
        var fileErrorType: String?
        var fileError: String?
        var rows: [[String]]?
        var importedCues: [ImportedCueRecord] = []
        var importedRepeatRanges: [ImportedRepeatRecord] = []
        var rowPageNumbers: [Int?]?
        var drawnBarlineRows: [Int]?
        var reviewIssues: [ReviewIssue] = []
        var makeChartAttempted = false
        var makeChartSucceeded = false
        var makeChartErrorType: String?
        var makeChartError: String?
        var measureCount: Int?
        var chordEventCount: Int?
        var durationMilliseconds: Double = 0
    }

    private struct ImportedCueRecord: Encodable {
        let row: Int
        let measure: Int
        let text: String
        let atFraction: Double
    }

    private struct ImportedRepeatRecord: Encodable {
        let startRow: Int
        let startMeasure: Int
        let endRow: Int
        let endMeasure: Int
    }

    private struct ReviewIssue: Encodable {
        let row: Int
        let measure: Int
        let text: String
        let issue: String
    }

    private struct PDFInspection: Encodable {
        let pageCount: Int
        let locked: Bool
        let encrypted: Bool
        let pages: [PageInspection]
    }

    private struct PageInspection: Encodable {
        let page: Int
        let textCharacterCount: Int
        let hasIRealBrand: Bool
        let barLabelCount: Int
        let literalBarCount: Int
        let rotation: Int
        let cropWidth: Double
        let cropHeight: Double
    }

    private func inspect(_ url: URL) -> PDFInspection? {
        guard let document = PDFDocument(url: url) else { return nil }
        let labels = try! NSRegularExpression(pattern: #"Bar ([0-9]+),[ \t]*"#)
        let pages = (0..<document.pageCount).compactMap { index -> PageInspection? in
            guard let page = document.page(at: index) else { return nil }
            let text = page.string ?? ""
            let bounds = page.bounds(for: .cropBox)
            return PageInspection(page: index + 1, textCharacterCount: (text as NSString).length,
                hasIRealBrand: text.contains("Made with iReal Pro"),
                barLabelCount: labels.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
                literalBarCount: text.filter { $0 == "|" }.count, rotation: page.rotation,
                cropWidth: Double(bounds.width), cropHeight: Double(bounds.height))
        }
        return PDFInspection(pageCount: document.pageCount, locked: document.isLocked,
            encrypted: document.isEncrypted, pages: pages)
    }

    private func isWithin(_ url: URL, directory: URL) -> Bool {
        url.path == directory.path || url.path.hasPrefix(directory.path + "/")
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func digestFile(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let bytes = try file.read(upToCount: 1_048_576), !bytes.isEmpty { hash.update(data: bytes) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func write(_ report: ReplayReport, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(report).write(to: url, options: .atomic)
    }

    private enum ReplayError: Error {
        case reportMustBeOutsideLibraryAndCheckout
        case manifestEntryIsNotAnOwnedRegularPDF
    }
}
#endif
