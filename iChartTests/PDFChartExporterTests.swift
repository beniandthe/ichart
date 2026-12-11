#if canImport(UIKit)
import Foundation
import PDFKit
import PencilKit
import UIKit
import XCTest
@testable import iChart

final class PDFChartExporterTests: XCTestCase {
    func testConcurrentSameTitleExportsKeepDistinctFilesAndRetainedPDFBytes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = PDFChartExporter(exportDirectory: directory)
        var firstChart = Chart.blank(title: "Shared title", layoutStyle: .simpleChordSheet)
        firstChart.composerCredit = "First arrangement marker"
        var secondChart = Chart.blank(title: "Shared title", layoutStyle: .simpleChordSheet)
        secondChart.composerCredit = "Second arrangement marker"

        let firstInput = firstChart
        let secondInput = secondChart
        async let firstTask = exporter.exportPDF(for: firstInput)
        async let secondTask = exporter.exportPDF(for: secondInput)
        let (first, second) = try await (firstTask, secondTask)
        let firstBytes = try Data(contentsOf: first.url)
        let secondBytes = try Data(contentsOf: second.url)
        XCTAssertNotEqual(first.url, second.url)
        XCTAssertNotEqual(first.url.deletingLastPathComponent(), second.url.deletingLastPathComponent())
        XCTAssertEqual(first.fileName, exporter.exportFileName(for: firstChart))
        XCTAssertEqual(first.fileName, second.fileName)
        XCTAssertTrue(PDFDocument(data: firstBytes)?.string?.contains("First arrangement marker") == true)
        XCTAssertTrue(PDFDocument(data: secondBytes)?.string?.contains("Second arrangement marker") == true)
        XCTAssertFalse(PDFDocument(data: firstBytes)?.string?.contains("Second arrangement marker") == true)
        XCTAssertFalse(PDFDocument(data: secondBytes)?.string?.contains("First arrangement marker") == true)

        var thirdChart = firstChart
        thirdChart.composerCredit = "Later arrangement marker"
        let third = try await exporter.exportPDF(for: thirdChart)
        XCTAssertNotEqual(third.url, first.url)
        XCTAssertEqual(try Data(contentsOf: first.url), firstBytes)
        XCTAssertEqual(try Data(contentsOf: second.url), secondBytes)
        XCTAssertTrue(PDFDocument(url: third.url)?.string?.contains("Later arrangement marker") == true)
    }

    func testFailedExportRemovesOnlyItsOwnOperationDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let normalExporter = PDFChartExporter(exportDirectory: directory)
        let chart = Chart.blank(title: "Retained prior export", layoutStyle: .simpleChordSheet)
        let retained = try await normalExporter.exportPDF(for: chart)
        let retainedBytes = try Data(contentsOf: retained.url)
        let beforeDirectories = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let failingManager = PDFWriteObstructingFileManager(
            exportRoot: directory, fileName: normalExporter.exportFileName(for: chart))
        let failingExporter = PDFChartExporter(exportDirectory: directory, fileManager: failingManager)

        do {
            _ = try await failingExporter.exportPDF(for: chart)
            XCTFail("The operation's obstructed output must fail.")
        } catch {
            XCTAssertEqual(try Data(contentsOf: retained.url), retainedBytes)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
                beforeDirectories.sorted(), "Only the failing operation's newly created directory may be removed.")
        }
    }

    func testExportPDFWritesAValidLookingPDFFile() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedPDF = try await exporter.exportPDF(for: ChartSamples.syncopatedFunkGroove)
        let exportedURL = exportedPDF.url
        let data = try Data(contentsOf: exportedURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedURL.path))
        XCTAssertEqual(String(data: data.prefix(4), encoding: .utf8), "%PDF")
        XCTAssertGreaterThan(data.count, 2_000)
        XCTAssertEqual(exportedPDF.chartTitle, ChartSamples.syncopatedFunkGroove.title)
        XCTAssertEqual(exportedPDF.layoutStyle, ChartSamples.syncopatedFunkGroove.layoutStyle)
        XCTAssertEqual(exportedPDF.transpositionView, ChartSamples.syncopatedFunkGroove.defaultTranspositionView)
        XCTAssertEqual(exportedPDF.pageCount, 1)
        XCTAssertEqual(exportedPDF.fileSizeBytes, data.count)
        XCTAssertFalse(exportedPDF.fileName.isEmpty)
    }

    func testExportPDFDoesNotIncludeEditorInstructionPlaceholderText() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let chart = Chart.blank(
            title: "Chord Writing Test Chart",
            key: .cMajor,
            measureCount: 8
        )
        let exportedURL = try await exporter.exportPDF(for: chart).url
        let documentText = PDFDocument(url: exportedURL)?.string ?? ""

        XCTAssertFalse(documentText.contains("Tap the measure in the editor"))
    }

    func testExportPDFUsesLeadSheetPageLayoutInsteadOfMeasureCards() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedURL = try await exporter.exportPDF(for: ChartSamples.straightAheadSwing).url
        let document = try XCTUnwrap(PDFDocument(url: exportedURL))
        let documentText = document.string ?? ""
        let pageBounds = try XCTUnwrap(document.page(at: 0)?.bounds(for: .mediaBox))

        XCTAssertTrue(documentText.contains(ChartSamples.straightAheadSwing.title.uppercased()))
        XCTAssertFalse(documentText.contains("Page 1"))
        XCTAssertFalse(documentText.contains("M1"))
        XCTAssertFalse(documentText.contains("M2"))
        XCTAssertGreaterThan(pageBounds.height, pageBounds.width)
    }

    func testSimpleChordSheetExportProofRendersStructuredObjects() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        let chart = try makeSimpleChordSheetExportProofChart()

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedURL = try await exporter.exportPDF(for: chart).url
        let document = try XCTUnwrap(PDFDocument(url: exportedURL))
        let documentText = document.string ?? ""
        let pageBounds = try XCTUnwrap(document.page(at: 0)?.bounds(for: .mediaBox))

        XCTAssertTrue(documentText.contains("Simple Export Proof"))
        XCTAssertTrue(documentText.contains("INTRO"))
        XCTAssertTrue(documentText.contains("C"))
        XCTAssertTrue(documentText.contains("F"))
        XCTAssertTrue(documentText.contains("G/B"))
        XCTAssertTrue(documentText.contains("freely"))
        XCTAssertTrue(documentText.contains("1."))
        XCTAssertPDFExtractedTextContains(
            documentText,
            visibleNotationText: "To \u{E048}"
        )
        XCTAssertTrue(documentText.contains("FINE"))
        XCTAssertFalse(documentText.contains("C MAJOR"))
        XCTAssertFalse(documentText.contains("Tap the measure in the editor"))
        XCTAssertGreaterThan(pageBounds.height, pageBounds.width)
    }

    func testAppendPageExportCreatesSeparatePDFPages() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        var chart = Chart.blank(
            title: "Two Page Export",
            measureCount: 8,
            layoutStyle: .simpleChordSheet
        )
        _ = try XCTUnwrap(chart.appendPage())

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedPDF = try await exporter.exportPDF(for: chart)
        let document = try XCTUnwrap(PDFDocument(url: exportedPDF.url))
        let firstPageText = document.page(at: 0)?.string ?? ""
        let secondPageText = document.page(at: 1)?.string ?? ""

        XCTAssertEqual(exportedPDF.pageCount, 2)
        XCTAssertEqual(exportedPDF.pageCountText, "2 pages")
        XCTAssertEqual(document.pageCount, 2)
        XCTAssertTrue(firstPageText.contains("Two Page Export"))
        XCTAssertFalse(secondPageText.contains("Two Page Export"))
    }

    func testAppendPageExportIncludesEveryChartPage() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        var chart = Chart.blank(
            title: "Three Page Export",
            measureCount: 8,
            layoutStyle: .simpleChordSheet
        )
        let secondPageMeasureID = try XCTUnwrap(chart.appendPage())
        let thirdPageMeasureID = try XCTUnwrap(chart.appendPage())
        _ = try XCTUnwrap(
            chart.addCueText(
                "second page export marker",
                anchorMeasureID: secondPageMeasureID,
                position: .above
            )
        )
        _ = try XCTUnwrap(
            chart.addCueText(
                "third page export marker",
                anchorMeasureID: thirdPageMeasureID,
                position: .above
            )
        )

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedPDF = try await exporter.exportPDF(for: chart)
        let document = try XCTUnwrap(PDFDocument(url: exportedPDF.url))
        let firstPageText = document.page(at: 0)?.string ?? ""
        let secondPageText = document.page(at: 1)?.string ?? ""
        let thirdPageText = document.page(at: 2)?.string ?? ""

        XCTAssertEqual(exportedPDF.pageCount, 3)
        XCTAssertEqual(exportedPDF.pageCountText, "3 pages")
        XCTAssertEqual(document.pageCount, 3)
        XCTAssertTrue(firstPageText.contains("Three Page Export"))
        XCTAssertFalse(secondPageText.contains("Three Page Export"))
        XCTAssertFalse(thirdPageText.contains("Three Page Export"))
        XCTAssertTrue(secondPageText.contains("second page export marker"))
        XCTAssertFalse(firstPageText.contains("second page export marker"))
        XCTAssertFalse(thirdPageText.contains("second page export marker"))
        XCTAssertTrue(thirdPageText.contains("third page export marker"))
        XCTAssertFalse(firstPageText.contains("third page export marker"))
        XCTAssertFalse(secondPageText.contains("third page export marker"))
    }

    func testThirtyTwoMeasureRhythmExportUsesMultipleFixedPagesAtExplicitRoomySpacing() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        var chart = Chart.blank(
            title: "Thirty Two Measure Rhythm Export",
            measureCount: 32,
            layoutStyle: .rhythmSectionSheet
        )

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        // The shipped nil-spacing default is compact (0.55), and these eight
        // automatically packed Rhythm rows correctly fit one fixed paper.
        XCTAssertNil(chart.customSystemSpacingScale)
        XCTAssertEqual(chart.resolvedSystemSpacingScale, 0.55)
        let defaultEditor = LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: 932, height: 1_100))
        let compactDefaultPDF = try await exporter.exportPDF(for: chart)
        let compactDocument = try XCTUnwrap(PDFDocument(url: compactDefaultPDF.url))
        XCTAssertEqual(defaultEditor.pages.count, 1)
        XCTAssertEqual(compactDefaultPDF.pageCount, 1)
        XCTAssertEqual(compactDocument.pageCount, defaultEditor.pages.count)

        // Pin an explicit current System Spacing setting so this fixture
        // necessarily exercises several fixed PDF pages without changing defaults.
        chart.setCustomSystemSpacingScale(1.5)
        XCTAssertEqual(chart.resolvedSystemSpacingScale, 1.5)
        let editor = LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: 932, height: 1_100))
        let exportedPDF = try await exporter.exportPDF(for: chart)
        let document = try XCTUnwrap(PDFDocument(url: exportedPDF.url))
        let pageBounds = try (0..<document.pageCount).map { pageIndex in
            try XCTUnwrap(document.page(at: pageIndex)?.bounds(for: .mediaBox))
        }

        XCTAssertGreaterThan(document.pageCount, 1)
        XCTAssertEqual(document.pageCount, editor.pages.count)
        XCTAssertEqual(exportedPDF.pageCount, document.pageCount)
        XCTAssertTrue(pageBounds.allSatisfy { $0.height > $0.width })
        for bounds in pageBounds.dropFirst() {
            XCTAssertEqual(bounds.width, pageBounds[0].width, accuracy: 0.01)
            XCTAssertEqual(bounds.height, pageBounds[0].height, accuracy: 0.01)
        }
        XCTAssertTrue(document.page(at: 0)?.string?.contains("THIRTY TWO MEASURE RHYTHM EXPORT") == true)
        XCTAssertFalse(document.page(at: 1)?.string?.contains("THIRTY TWO MEASURE RHYTHM EXPORT") == true)
    }

    func testCustomSystemSpacingPDFUsesSamePaginationAndRowsAsEditorLayout() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        for layoutStyle in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Custom Spacing Export", measureCount: 12, layoutStyle: layoutStyle)
            chart.engravingPreset = .compact
            chart.setCustomSystemSpacingScale(1.5)
            chart.systems = chart.measures.enumerated().map { index, measure in
                ChartSystem(id: UUID(), index: index, spacingMode: .automatic, lineBreakRule: .forced, measures: [measure])
            }
            for (index, measure) in chart.measures.enumerated() {
                _ = try XCTUnwrap(chart.addCueText("spacing row \(index + 1)", anchorMeasureID: measure.id, position: .above))
            }
            // Compact engraving at explicit roomy spacing has 186pt rows
            // and 27pt gaps: four fit on the first fixed page, so 12 need three.
            let roomyPDF = try await exporter.exportPDF(for: chart)
            XCTAssertEqual(chart.resolvedSystemSpacingScale, 1.5)
            XCTAssertEqual(roomyPDF.pageCount, 3)

            // Current custom spacing 0.85 has 105.4pt rows and 14pt gaps:
            // seven fit the 830pt first-page body, retaining the original oracle.
            chart.setCustomSystemSpacingScale(0.85)
            XCTAssertEqual(chart.resolvedSystemSpacingScale, 0.85)
            let editorLayout = LeadSheetPageLayoutEngine.pageLayout(
                for: chart,
                pageSize: CGSize(width: 932, height: 1_100)
            )
            let compactPDF = try await exporter.exportPDF(for: chart)
            let document = try XCTUnwrap(PDFDocument(url: compactPDF.url))
            XCTAssertEqual(compactPDF.pageCount, 2)
            XCTAssertGreaterThan(roomyPDF.pageCount, compactPDF.pageCount)
            XCTAssertEqual(document.pageCount, editorLayout.pages.count)
            XCTAssertEqual(editorLayout.pages.first?.systemIDs.count, 7)
            for (index, page) in editorLayout.pages.enumerated() {
                let exportedPage = try XCTUnwrap(document.page(at: index))
                XCTAssertEqual(exportedPage.bounds(for: .mediaBox).size, page.frame.size)
                let text = exportedPage.string ?? ""
                let expectedMeasures = editorLayout.systems
                    .filter { page.systemIDs.contains($0.id) }
                    .flatMap(\.measures)
                    .compactMap(\.sourceMeasureID)
                for measureID in expectedMeasures {
                    let cue = try XCTUnwrap(chart.cueTexts.first { $0.anchorMeasureID == measureID })
                    XCTAssertTrue(text.contains(cue.text), "Expected \(cue.text) on PDF page \(index + 1)")
                }
            }
        }
    }

    @MainActor
    func testDenseChartPreviewWithChordsCueAndRepeat() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        for layoutStyle in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Closer to the Music", measureCount: 6, layoutStyle: layoutStyle)
            chart.composerCredit = "Density preview"
            chart.styleNote = "Medium swing"
            chart.engravingPreset = .compact
            chart.setStaffSystemDensity(.dense)
            chart.systems = chart.measures.enumerated().map { index, measure in
                ChartSystem(id: UUID(), index: index, spacingMode: .automatic, lineBreakRule: .forced, measures: [measure])
            }
            let chords = ["C", "F7", "C7", "G7", "Am7", "D7"]
            for (index, measure) in chart.measures.enumerated() {
                if layoutStyle == .rhythmSectionSheet {
                    XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: measure.id))
                }
                XCTAssertTrue(chart.appendRecognizedChord(
                    try ChordSymbolParser.parse(chords[index]), rawInput: chords[index], to: measure.id, atFraction: 0.05
                ))
            }
            _ = try XCTUnwrap(chart.addCueText("Play lightly", anchorMeasureID: chart.measures[2].id, position: .below))
            _ = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: chart.measures[3].id, endMeasureID: chart.measures[5].id))
            let exportedPDF = try await exporter.exportPDF(for: chart)
            let document = try XCTUnwrap(PDFDocument(url: exportedPDF.url))
            XCTAssertEqual(document.pageCount, 1)
            XCTAssertTrue(document.string?.contains("Play lightly") == true)

            if let directory = ProcessInfo.processInfo.environment["ICHART_HEADER_QA_OUTPUT"], !directory.isEmpty {
                let output = URL(fileURLWithPath: directory, isDirectory: true)
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                let page = try XCTUnwrap(document.page(at: 0))
                let bounds = page.bounds(for: .mediaBox)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                let preview = UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
                    UIColor.white.setFill()
                    context.fill(CGRect(origin: .zero, size: bounds.size))
                    context.cgContext.translateBy(x: 0, y: bounds.height)
                    context.cgContext.scaleBy(x: 1, y: -1)
                    page.draw(with: .mediaBox, to: context.cgContext)
                }
                try XCTUnwrap(preview.pngData()).write(to: output.appendingPathComponent("density-\(layoutStyle.rawValue)-compact-dense.png"))
            }
        }
    }

    func testRhythmSectionExportProofRendersStructuredObjects() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        let chart = try makeRhythmSectionExportProofChart()

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedURL = try await exporter.exportPDF(for: chart).url
        let document = try XCTUnwrap(PDFDocument(url: exportedURL))
        let documentText = document.string ?? ""
        let pageBounds = try XCTUnwrap(document.page(at: 0)?.bounds(for: .mediaBox))

        XCTAssertTrue(documentText.contains("RHYTHM EXPORT PROOF"))
        XCTAssertTrue(documentText.contains("A"))
        XCTAssertPDFExtractedTextContains(documentText, visibleChordText: "C7")
        XCTAssertPDFExtractedTextContains(documentText, visibleChordText: "F7")
        XCTAssertPDFExtractedTextContains(documentText, visibleChordText: "G7sus")
        XCTAssertTrue(documentText.contains("stop time"))
        XCTAssertTrue(documentText.contains("1."))
        XCTAssertPDFExtractedTextContains(
            documentText,
            visibleNotationText: "D.S. al \u{E048}"
        )
        XCTAssertFalse(documentText.contains("C MAJOR"))
        XCTAssertFalse(documentText.contains("Tap the measure in the editor"))
        XCTAssertGreaterThan(pageBounds.height, pageBounds.width)
    }

    func testSimpleChordSheetPDFOmitsRowKeyTextForModulation() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        var chart = Chart.blank(
            title: "PDF Key Modulation",
            key: .bFlatMajor,
            measureCount: 6,
            layoutStyle: .simpleChordSheet
        )
        let measureIDs = chart.measures.map(\.id)
        XCTAssertTrue(chart.setKeyChange(.dMajor, atStartOf: measureIDs[3]))

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedURL = try await exporter.exportPDF(for: chart).url
        let documentText = PDFDocument(url: exportedURL)?.string ?? ""

        XCTAssertFalse(documentText.contains("BB MAJOR"))
        XCTAssertFalse(documentText.contains("Bb maj"))
        XCTAssertFalse(documentText.contains("D maj"))
    }

    func testPDFOmitsPrintedKeyMetadataAfterInstrumentTransposition() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        var chart = Chart.blank(
            title: "PDF Written Key",
            key: .cMajor,
            measureCount: 4,
            layoutStyle: .simpleChordSheet
        )
        chart.setInstrumentTranspositionView(.bb)

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedURL = try await exporter.exportPDF(for: chart).url
        let documentText = PDFDocument(url: exportedURL)?.string ?? ""

        XCTAssertFalse(documentText.contains("D MAJOR"))
        XCTAssertFalse(documentText.contains("D maj"))
    }

    func testPDFChordSpellingUsesActiveKeyAndExplicitOverride() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        var chart = Chart.blank(
            title: "PDF Chord Spelling",
            key: .dMajor,
            measureCount: 2,
            layoutStyle: .simpleChordSheet
        )
        let measureIDs = chart.measures.map(\.id)
        let sourceSymbol = try ChordSymbolParser.parse("Db7/F")
        _ = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                sourceSymbol,
                rawInput: "Db7/F",
                to: measureIDs[0],
                atFraction: 0.1,
                spellingIntent: .automatic
            )
        )
        _ = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                sourceSymbol,
                rawInput: "Db7/F",
                to: measureIDs[1],
                atFraction: 0.1,
                spellingIntent: .explicit
            )
        )

        let automaticEvent = try XCTUnwrap(chart.measure(id: measureIDs[0])?.chordEvents.first)
        let explicitEvent = try XCTUnwrap(chart.measure(id: measureIDs[1])?.chordEvents.first)
        XCTAssertEqual(automaticEvent.symbol, sourceSymbol)
        XCTAssertEqual(explicitEvent.symbol, sourceSymbol)
        // Respelling Db as C# keeps its slash-bass third as E#, the same pitch as F.
        XCTAssertEqual(chart.displayedChordSymbol(for: automaticEvent, in: measureIDs[0]).displayText,
            "C#7/E#")
        XCTAssertEqual(chart.displayedChordSymbol(for: explicitEvent, in: measureIDs[1]).displayText,
            "Db7/F")
        let originalChordEvents = chart.measures.map(\.chordEvents)

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedURL = try await exporter.exportPDF(for: chart).url
        let documentText = PDFDocument(url: exportedURL)?.string ?? ""

        XCTAssertPDFExtractedTextContains(documentText, visibleChordText: "C#7/E#")
        XCTAssertPDFExtractedTextContains(documentText, visibleChordText: "Db7/F")
        XCTAssertEqual(chart.measures.map(\.chordEvents), originalChordEvents)
    }

    func testExportPDFUsesProductReadyReadableFileNames() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        let chart = Chart.blank(
            title: #"Almost Like / Being: In Love?"#,
            measureCount: 4,
            layoutStyle: .simpleChordSheet
        )

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedPDF = try await exporter.exportPDF(for: chart)

        XCTAssertEqual(
            exportedPDF.fileName,
            "Almost Like Being In Love - Simple Chord Sheet - Concert.pdf"
        )
        XCTAssertEqual(exportedPDF.url.lastPathComponent, exportedPDF.fileName)
        XCTAssertEqual(exportedPDF.transpositionText, "Concert")
        XCTAssertEqual(exportedPDF.pageCountText, "1 page")
        XCTAssertFalse(exportedPDF.fileSizeText.isEmpty)
    }

    func testExportPDFFileNameFallsBackForBlankTitles() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        let chart = Chart.blank(
            title: "   ",
            measureCount: 4,
            layoutStyle: .rhythmSectionSheet
        )

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedPDF = try await exporter.exportPDF(for: chart)

        XCTAssertEqual(exportedPDF.fileName, "iChart - Rhythm Section Sheet - Concert.pdf")
        XCTAssertEqual(exportedPDF.navigationTitle, "iChart - Rhythm Section Sheet - Concert")
    }

    func testForumPDFExportIncludesFixedCreatorCreditFooter() async throws {
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let exporter = PDFChartExporter(exportDirectory: exportDirectory)
        let postID = UUID(uuidString: "40000000-0000-0000-0000-000000000001")!
        let chart = Chart.blank(title: "Forum Export Proof", measureCount: 4)

        defer {
            try? FileManager.default.removeItem(at: exportDirectory)
        }

        let exportedURL = try await exporter.exportPDF(
            for: chart,
            context: ChartPDFExportContext(
                forumCredit: ForumPDFCredit(
                    creatorDisplayName: "Beni Rossman",
                    forumPostID: postID,
                    exportedAt: Date(timeIntervalSince1970: 1_781_308_800)
                )
            )
        ).url
        let documentText = PDFDocument(url: exportedURL)?.string ?? ""

        XCTAssertTrue(documentText.contains("Shared from iChart Forums"))
        XCTAssertTrue(documentText.contains("Creator: Beni Rossman"))
        XCTAssertTrue(documentText.contains(postID.uuidString))
        XCTAssertTrue(documentText.contains("Exported: 2026-06-13"))
    }

    func testPersonalPDFCreditUsesPaidBasicWithoutWatermarkingEitherBetaOrLocalPro() {
        for policy in [IChartProductAccessPolicy.paidSubscription, .freeAllFeatures, .betaBasic] {
            for status in IChartSubscriptionStatus.allCases {
                let entitlements = AppEntitlements(subscription: .init(status: status), accessPolicy: policy)
                let expected = policy == .paidSubscription && [.basic, .proExpired, .unavailable].contains(status)
                let context = ChartPDFExportContext.personalChart(entitlements: entitlements)
                XCTAssertEqual(context.showsIChartCredit, expected, "\(policy), \(status)")
                XCTAssertNil(context.forumCredit)
            }
        }
        XCTAssertFalse(ChartPDFExportContext.standard.showsIChartCredit)
    }

    @MainActor
    func testPaidBasicCreditFitsDenseFirstPageAndBottomInkWithoutChangingLaterPagesInBothStyles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = PDFChartExporter(exportDirectory: directory)
        let basic = ChartPDFExportContext.personalChart(entitlements:
            AppEntitlements(subscription: .basic, accessPolicy: .paidSubscription))
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for hasSavedCoordinates in [false, true] {
                let fixture = try creditProofChart(style: style, hasSavedCoordinates: hasSavedCoordinates)
                let plain = try await exporter.exportPDF(for: fixture.chart)
                let credited = try await exporter.exportPDF(for: fixture.chart, context: basic)
                let original = try XCTUnwrap(PDFDocument(url: plain.url))
                let result = try XCTUnwrap(PDFDocument(url: credited.url))
                XCTAssertGreaterThanOrEqual(original.pageCount, 2)
                XCTAssertEqual(result.pageCount, original.pageCount)
                let first = try XCTUnwrap(result.page(at: 0))
                let originalFirst = try XCTUnwrap(original.page(at: 0))
                let paper = first.bounds(for: .mediaBox)
                let scale = (paper.height - 28) / paper.height
                let inset = paper.width * (1 - scale) / 2
                let credit = try selection("Made with iChart", in: result, page: first)
                XCTAssertGreaterThanOrEqual(credit.minY, 0)
                XCTAssertLessThan(credit.maxY, 28, "The credit belongs below all fitted musical content")
                let before = try selection("Preserve this header", in: original, page: originalFirst)
                let after = try selection("Preserve this header", in: result, page: first)
                XCTAssertEqual(after.minX, inset + before.minX * scale, accuracy: 0.6)
                XCTAssertEqual(after.minY, paper.height - (paper.height - before.minY) * scale, accuracy: 0.6)
                XCTAssertEqual(after.width, before.width * scale, accuracy: 0.6)
                let image = renderCreditPage(first)
                let fittedInk = CGRect(x: inset + fixture.inkROI.minX * scale,
                    y: fixture.inkROI.minY * scale, width: fixture.inkROI.width * scale,
                    height: fixture.inkROI.height * scale)
                XCTAssertGreaterThan(try darkPixelCount(renderCreditPage(originalFirst), in: fixture.inkROI), 25,
                    "The source fixture must actually place ink near the bottom")
                XCTAssertGreaterThan(try darkPixelCount(image, in: fittedInk), 25,
                    "Both raw and coordinate-backed ink must move with the chart instead of being clipped")
                XCTAssertLessThan(try darkPixelCount(image, in: fixture.inkROI), 5,
                    "Ink must leave the reserved footer strip")
                for index in 0..<result.pageCount {
                    let page = try XCTUnwrap(result.page(at: index))
                    let baseline = try XCTUnwrap(original.page(at: index))
                    XCTAssertEqual(page.bounds(for: .mediaBox), baseline.bounds(for: .mediaBox))
                    if index > 0 {
                        XCTAssertFalse(page.string?.contains("Made with iChart") == true)
                        XCTAssertEqual(try XCTUnwrap(renderCreditPage(page).pngData()),
                            try XCTUnwrap(renderCreditPage(baseline).pngData()), "Later pages must render unchanged")
                    }
                }
                if hasSavedCoordinates {
                    let attachment = XCTAttachment(contentsOfFile: credited.url)
                    attachment.name = "Basic-credit-\(style.rawValue)-dense-bottom-ink.pdf"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
        }
    }

    @MainActor
    func testLaterPlanChangesLeaveExistingExportAndImportedPDFBytesUntouched() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = PDFChartExporter(exportDirectory: directory.appendingPathComponent("Exports"))
        let chart = Chart.blank(title: "Retained older export", layoutStyle: .simpleChordSheet)
        let old = try await exporter.exportPDF(for: chart)
        let oldBytes = try Data(contentsOf: old.url)
        let store = IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("Library"))
        let saved = try store.save(old, source: .chartExport)
        let imported = try await store.importPDF(from: old.url, title: "Unmodified customer PDF")
        let importedURL = try XCTUnwrap(store.exportedPDF(for: imported)).url
        var plan = AppEntitlements(subscription: .basic, accessPolicy: .paidSubscription)
        let basic = try await exporter.exportPDF(for: chart, context: .personalChart(entitlements: plan))
        let basicBytes = try Data(contentsOf: basic.url)
        XCTAssertTrue(PDFDocument(data: basicBytes)?.string?.contains("Made with iChart") == true)
        plan.applySubscription(.activePro())
        let pro = try await exporter.exportPDF(for: chart, context: .personalChart(entitlements: plan))
        XCTAssertFalse(PDFDocument(url: pro.url)?.string?.contains("Made with iChart") == true)
        store.reload()
        XCTAssertEqual(store.items.count, 2)
        for url in [old.url, saved.url, importedURL] { XCTAssertEqual(try Data(contentsOf: url), oldBytes) }
        XCTAssertEqual(try Data(contentsOf: basic.url), basicBytes)
    }

    @MainActor
    func testForumFooterRemainsIndependentOfPersonalCreditAndFirstPageFitting() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = PDFChartExporter(exportDirectory: directory)
        let forum = ForumPDFCredit(creatorDisplayName: "Synthetic Publisher", forumPostID: UUID(),
            exportedAt: Date(timeIntervalSince1970: 1_781_308_800))
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Independent Forum credit", measureCount: 4, layoutStyle: style)
            chart.composerCredit = "Preserve this header"
            let original = try await exporter.exportPDF(for: chart, context: .init(forumCredit: forum))
            var mixed = ChartPDFExportContext.personalChart(entitlements:
                AppEntitlements(subscription: .basic, accessPolicy: .paidSubscription))
            mixed.forumCredit = forum
            let result = try await exporter.exportPDF(for: chart, context: mixed)
            let before = try XCTUnwrap(PDFDocument(url: original.url))
            let after = try XCTUnwrap(PDFDocument(url: result.url))
            XCTAssertTrue(after.string?.contains(forum.footerText) == true)
            XCTAssertFalse(after.string?.contains("Made with iChart") == true)
            let first = try XCTUnwrap(after.page(at: 0))
            let originalFirst = try XCTUnwrap(before.page(at: 0))
            XCTAssertEqual(try selection("Preserve this header", in: after, page: first),
                try selection("Preserve this header", in: before, page: originalFirst))
            XCTAssertEqual(try XCTUnwrap(renderCreditPage(first).pngData()),
                try XCTUnwrap(renderCreditPage(originalFirst).pngData()))
        }
    }

    @MainActor
    private func creditProofChart(style: ChartLayoutStyle, hasSavedCoordinates: Bool) throws -> (chart: Chart, inkROI: CGRect) {
        var chart = Chart.blank(title: "Basic PDF credit proof", measureCount: 12, layoutStyle: style)
        chart.composerCredit = "Preserve this header"
        chart.stylePreset = .plainWhite
        chart.setStaffSystemDensity(.dense)
        let measures = chart.measures
        chart.systems = stride(from: 0, to: measures.count, by: 2).enumerated().map { index, start in
            ChartSystem(id: UUID(), index: index, spacingMode: .automatic, lineBreakRule: .forced,
                measures: Array(measures[start..<min(start + 2, measures.count)]))
        }
        for (index, measure) in chart.measures.enumerated() {
            try appendChord(["Bbmaj7", "Dm7", "G7", "Cmaj7"][index % 4], to: measure.id,
                in: &chart, atFraction: 0.05)
        }
        let second = try XCTUnwrap(chart.appendPage())
        _ = try XCTUnwrap(chart.addCueText("Later page stays unchanged", anchorMeasureID: second, position: .above))
        let page = LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth, height: 1100))
        let paper = page.paperFrame
        let writing = LeadSheetActiveInkScope.pageWritingFrame(for: page)
        let origin = CGPoint(x: paper.minX + 90 - writing.minX, y: paper.maxY - 14 - writing.minY)
        let points = [origin, CGPoint(x: origin.x + 20, y: origin.y),
            CGPoint(x: origin.x + 20, y: origin.y + 5)].enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                    size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
        let stroke = PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 40)),
            transform: .identity, mask: nil, randomSeed: 40)
        chart.pageHandwrittenNotationData = PKDrawing(strokes: [stroke]).dataRepresentation()
        if hasSavedCoordinates {
            chart.pageHandwrittenNotationCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: page, relativeTo: writing)
        }
        return (chart, CGRect(x: 80, y: paper.height - 24, width: 50, height: 21))
    }

    private func selection(_ text: String, in document: PDFDocument, page: PDFPage) throws -> CGRect {
        let selection = try XCTUnwrap(document.findString(text, withOptions: []).first)
        return selection.bounds(for: page)
    }

    @MainActor
    private func renderCreditPage(_ page: PDFPage) -> UIImage {
        let bounds = page.bounds(for: .mediaBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(origin: .zero, size: bounds.size))
            renderer.cgContext.translateBy(x: 0, y: bounds.height)
            renderer.cgContext.scaleBy(x: 1, y: -1)
            page.draw(with: .mediaBox, to: renderer.cgContext)
        }
    }

    private func darkPixelCount(_ image: UIImage, in rect: CGRect) throws -> Int {
        let crop = try XCTUnwrap(image.cgImage?.cropping(to: rect.integral))
        let width = crop.width, height = crop.height
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.setFillColor(UIColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        XCTAssertTrue(drawn)
        return stride(from: 0, to: pixels.count, by: 4).filter {
            pixels[$0] < 80 && pixels[$0 + 1] < 80 && pixels[$0 + 2] < 80 && pixels[$0 + 3] > 200
        }.count
    }

    private func makeSimpleChordSheetExportProofChart() throws -> Chart {
        var chart = Chart.blank(
            title: "Simple Export Proof",
            measureCount: 4,
            layoutStyle: .simpleChordSheet
        )
        let measureIDs = chart.measures.map(\.id)
        chart.addSectionLabel(text: "Intro")
        _ = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureIDs[0], endMeasureID: measureIDs[3])
        )
        _ = try XCTUnwrap(
            chart.addEndingSpan(.ending1, startMeasureID: measureIDs[0], endMeasureID: measureIDs[1])
        )
        _ = try XCTUnwrap(
            chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: measureIDs[2])
        )
        _ = try XCTUnwrap(
            chart.addPointRoadmapMarker(.fine, anchorMeasureID: measureIDs[3])
        )
        _ = try XCTUnwrap(
            chart.addCueText("freely", anchorMeasureID: measureIDs[1], position: .above, emphasis: .subtle)
        )
        try appendChord("C", to: measureIDs[0], in: &chart, atFraction: 0.05)
        try appendChord("F", to: measureIDs[1], in: &chart, atFraction: 0.05)
        try appendChord("G/B", to: measureIDs[2], in: &chart, atFraction: 0.05)
        return chart
    }

    private func makeRhythmSectionExportProofChart() throws -> Chart {
        var chart = Chart.blank(
            title: "Rhythm Export Proof",
            measureCount: 4,
            layoutStyle: .rhythmSectionSheet
        )
        let measureIDs = chart.measures.map(\.id)
        chart.addSectionLabel(text: "A")
        _ = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureIDs[0], endMeasureID: measureIDs[3])
        )
        _ = try XCTUnwrap(
            chart.addEndingSpan(.ending1, startMeasureID: measureIDs[0], endMeasureID: measureIDs[1])
        )
        _ = try XCTUnwrap(
            chart.addPointRoadmapMarker(.dsAlCoda, anchorMeasureID: measureIDs[2])
        )
        _ = try XCTUnwrap(
            chart.addCueText("stop time", anchorMeasureID: measureIDs[1], position: .below, emphasis: .normal)
        )
        XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: measureIDs[0]))
        XCTAssertTrue(chart.setMeasureRhythmMap([.dottedHalf, .eighth, .eighth], for: measureIDs[1]))
        try appendChord("C7", to: measureIDs[0], in: &chart, atFraction: 0.05)
        try appendChord("F7", to: measureIDs[1], in: &chart, atFraction: 0.05)
        try appendChord("G7sus", to: measureIDs[2], in: &chart, atFraction: 0.05)
        return chart
    }

    private func appendChord(
        _ text: String,
        to measureID: UUID,
        in chart: inout Chart,
        atFraction fraction: Double
    ) throws {
        XCTAssertTrue(
            chart.appendRecognizedChord(
                try ChordSymbolParser.parse(text),
                rawInput: text,
                to: measureID,
                atFraction: fraction
            )
        )
    }
}

private final class PDFWriteObstructingFileManager: FileManager, @unchecked Sendable {
    let exportRoot: URL
    let fileName: String

    init(exportRoot: URL, fileName: String) {
        self.exportRoot = exportRoot
        self.fileName = fileName
        super.init()
    }

    override func createDirectory(at url: URL, withIntermediateDirectories createIntermediates: Bool,
        attributes: [FileAttributeKey: Any]? = nil) throws {
        try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
        guard url.deletingLastPathComponent().standardizedFileURL.path == exportRoot.standardizedFileURL.path else { return }
        // A directory at the file destination makes Data.write fail without
        // changing permissions or touching any previously exported PDF.
        try super.createDirectory(at: url.appendingPathComponent(fileName, isDirectory: true),
            withIntermediateDirectories: false, attributes: nil)
    }
}
#endif
