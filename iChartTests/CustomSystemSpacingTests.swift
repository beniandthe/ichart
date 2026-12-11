import CoreGraphics
import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif
#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
#endif

final class CustomSystemSpacingTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testLegacyMissingOrNullCustomValueKeepsStoredPresetButUsesCompactDefault() throws {
        for style in styles {
            for density in StaffSystemDensity.allCases {
                var chart = makeRows(style: style)
                chart.setStaffSystemDensity(density)
                XCTAssertNil(chart.customSystemSpacingScale)
                var explicitDefault = chart
                explicitDefault.setCustomSystemSpacingScale(ChartCustomSystemSpacing.defaultScale)
                let before = layout(explicitDefault)
                let bytes = try ChartPersistenceCoders.encoder.encode(chart)
                let original = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
                for explicitNull in [false, true] {
                    var object = original
                    if explicitNull { object["customSystemSpacingScale"] = NSNull() }
                    else { object.removeValue(forKey: "customSystemSpacingScale") }
                    let legacy = try ChartPersistenceCoders.decoder.decode(Chart.self,
                        from: JSONSerialization.data(withJSONObject: object))
                    XCTAssertNil(legacy.customSystemSpacingScale)
                    XCTAssertEqual(legacy.resolvedSystemSpacingScale, ChartCustomSystemSpacing.defaultScale)
                    XCTAssertEqual(legacy.staffSystemDensity, density)
                    XCTAssertEqual(legacy.systems, chart.systems)
                    assertSameStaffPlan(layout(legacy), before)
                }
            }
        }
    }

    func testCustomValueAndCompleteMusicAndInkLedgerSurviveRepositoryReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            var chart = try musicAndInkFixture(style: style)
            chart.systems[5].startsNewPage = true
            let original = chart
            chart.setCustomSystemSpacingScale(0.7)
            XCTAssertEqual(chart.customSystemSpacingScale, 0.7)
            assertSavedMusicAndInk(chart, original)
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id,
                entitlements: .free))
            let snapshot = try XCTUnwrap(repository.loadSnapshot())
            let reopened = try XCTUnwrap(snapshot.charts.first)
            XCTAssertEqual(snapshot.charts.count, 1)
            XCTAssertEqual(snapshot.selectedChartID, chart.id)
            XCTAssertEqual(reopened, chart)
            XCTAssertEqual(reopened.customSystemSpacingScale, 0.7)
            assertSavedMusicAndInk(reopened, original)
            let result = layout(reopened)
            XCTAssertEqual(result.pages.first?.systemIDs.count, 5,
                "Custom compaction must still honor the explicit page break")
            let secondPage = try XCTUnwrap(result.pages.dropFirst().first)
            let firstOnSecondPage = try XCTUnwrap(result.systems.first {
                secondPage.systemIDs.contains($0.id)
            })
            XCTAssertEqual(firstOnSecondPage.measures.first?.sourceMeasureID, original.measures[5].id)
        }
    }

    func testClearingCustomKeepsStoredLegacyPresetButReturnsToCompactDefault() {
        for style in styles {
            for density in StaffSystemDensity.allCases {
                var chart = makeRows(style: style)
                chart.setStaffSystemDensity(density)
                let legacy = chart
                let defaultLayout = layout(legacy)
                chart.setCustomSystemSpacingScale(0.9)
                XCTAssertNotNil(chart.customSystemSpacingScale)
                XCTAssertEqual(chart.staffSystemDensity, density)
                chart.setStaffSystemDensity(density)
                XCTAssertNil(chart.customSystemSpacingScale,
                    "The retained model setter must clear an override without reviving old UI geometry")
                XCTAssertEqual(chart.resolvedSystemSpacingScale, ChartCustomSystemSpacing.defaultScale)
                XCTAssertEqual(chart.systems, legacy.systems)
                assertSameStaffPlan(layout(chart), defaultLayout)
                let next = density == .dense ? StaffSystemDensity.standard : .dense
                chart.setCustomSystemSpacingScale(0.7)
                chart.setStaffSystemDensity(next)
                XCTAssertEqual(chart.resolvedSystemSpacingScale, ChartCustomSystemSpacing.defaultScale)
                var reference = legacy
                reference.setStaffSystemDensity(next)
                XCTAssertNil(chart.customSystemSpacingScale)
                assertSameStaffPlan(layout(chart), layout(reference))
            }
        }
    }

    func testFiniteBoundsAndNonfiniteInputCannotCorruptSavedCustomSpacing() throws {
        let limits = ChartCustomSystemSpacing.scaleRange
        for style in styles {
            var chart = makeRows(style: style)
            chart.setCustomSystemSpacingScale(0.7)
            for invalid in [Double.nan, .infinity, -.infinity] {
                let original = chart
                chart.setCustomSystemSpacingScale(invalid)
                XCTAssertEqual(chart, original, "Rejected input must not change the saved value or timestamp")
                XCTAssertEqual(ChartCustomSystemSpacing.clamp(invalid), 1)
            }
            chart.setCustomSystemSpacingScale(limits.lowerBound - 100)
            XCTAssertEqual(chart.customSystemSpacingScale, limits.lowerBound)
            chart.setCustomSystemSpacingScale(limits.upperBound + 100)
            XCTAssertEqual(chart.customSystemSpacingScale, limits.upperBound)
            let unchanged = chart
            chart.setCustomSystemSpacingScale(limits.upperBound + 200)
            XCTAssertEqual(chart, unchanged, "Repeated values that clamp identically must be a no-op")
            var object = try XCTUnwrap(JSONSerialization.jsonObject(
                with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
            for (raw, expected) in [(limits.lowerBound - 100, limits.lowerBound),
                                    (limits.upperBound + 100, limits.upperBound)] {
                object["customSystemSpacingScale"] = raw
                let decoded = try ChartPersistenceCoders.decoder.decode(Chart.self,
                    from: JSONSerialization.data(withJSONObject: object))
                XCTAssertEqual(decoded.customSystemSpacingScale, expected)
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = ChartPersistenceCoders.decoder.dateDecodingStrategy
            decoder.nonConformingFloatDecodingStrategy = .convertFromString(
                positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
            for invalid in ["NaN", "Infinity", "-Infinity"] {
                object["customSystemSpacingScale"] = invalid
                let decoded = try decoder.decode(Chart.self, from: JSONSerialization.data(withJSONObject: object))
                XCTAssertNil(decoded.customSystemSpacingScale)
                XCTAssertNoThrow(try ChartPersistenceCoders.encoder.encode(decoded))
            }
        }
    }

    func testCustomMinimumFitsMoreThanSevenSystemsAndCapacityChangesMonotonicallyOnFixedPaper() throws {
        let minimum = ChartCustomSystemSpacing.scaleRange.lowerBound
        let maximum = ChartCustomSystemSpacing.scaleRange.upperBound
        for style in styles {
            var chart = makeRows(style: style, count: 24)
            chart.setCustomSystemSpacingScale(1)
            let fullSize = layout(chart)
            let fullSizeSystem = try XCTUnwrap(fullSize.systems.first)
            let fullSizeMeasure = try XCTUnwrap(fullSizeSystem.measures.first)
            let originalPaper = try XCTUnwrap(fullSize.pages.first?.frame.size)
            var previousCapacity = Int.max
            var previousPageCount = 0
            var previousHeight: CGFloat = 0
            for scale in [minimum, 0.7, 1.0, maximum] {
                chart.setCustomSystemSpacingScale(scale)
                let current = layout(chart)
                let first = try XCTUnwrap(current.systems.first)
                let firstMeasure = try XCTUnwrap(first.measures.first)
                let capacity = try XCTUnwrap(current.pages.first?.systemIDs.count)
                XCTAssertLessThanOrEqual(capacity, previousCapacity)
                XCTAssertGreaterThanOrEqual(current.pages.count, previousPageCount)
                XCTAssertGreaterThanOrEqual(first.frame.height, previousHeight)
                XCTAssertEqual(current.systems.flatMap(\.measures).compactMap(\.sourceMeasureID),
                    chart.measures.map(\.id), "Tighter pages must not omit or merge systems")
                XCTAssertTrue(current.pages.allSatisfy { $0.frame.size == originalPaper })
                if scale == minimum {
                    XCTAssertGreaterThan(capacity, 7, "Compact spacing must fit more than seven plain systems")
                    XCTAssertLessThan(first.frame.height, fullSizeSystem.frame.height)
                    XCTAssertLessThan(firstMeasure.frame.height, fullSizeMeasure.frame.height,
                        "Compact Custom must reduce the row height as well as the gap")
                    let tall = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                        pageSize: CGSize(width: pageSize.width, height: 3_200))
                    assertSameStaffPlan(current, tall, comparesCanvasExtent: false)
                    XCTAssertEqual(LeadSheetPageLayoutEngine.estimatedCanvasHeight(for: chart,
                        pageSize: pageSize), current.pageBounds.height, accuracy: 0.001)
                }
                previousCapacity = capacity
                previousPageCount = current.pages.count
                previousHeight = first.frame.height
            }
        }
    }

    func testMakingExplicitCustomSpacingMoreCompactCannotLoseCapacityOrIncreaseRowStride() throws {
        for style in styles {
            for engraving in EngravingPreset.allCases {
                for initial in [0.65, 0.85] {
                    var chart = makeRows(style: style, count: 24)
                    chart.setEngravingPreset(engraving)
                    chart.setCustomSystemSpacingScale(initial)
                    let before = layout(chart)
                    let beforeFirst = try XCTUnwrap(before.systems.first)
                    let beforeSecond = try XCTUnwrap(before.systems.dropFirst().first)
                    let beforeCapacity = try XCTUnwrap(before.pages.first?.systemIDs.count)
                    chart.setCustomSystemSpacingScale(initial - 0.001)
                    let after = layout(chart)
                    let afterFirst = try XCTUnwrap(after.systems.first)
                    let afterSecond = try XCTUnwrap(after.systems.dropFirst().first)
                    let afterCapacity = try XCTUnwrap(after.pages.first?.systemIDs.count)
                    XCTAssertEqual(chart.customSystemSpacingScale, initial - 0.001)
                    XCTAssertGreaterThanOrEqual(afterCapacity, beforeCapacity,
                        "An explicit Compact slider step must not fit fewer rows in \(style.rawValue)/\(engraving.rawValue)")
                    XCTAssertLessThanOrEqual(afterSecond.frame.minY - afterFirst.frame.minY,
                        beforeSecond.frame.minY - beforeFirst.frame.minY + 0.001,
                        "Moving toward Compact must not enlarge the distance between rows")
                    XCTAssertEqual(after.pages.first?.frame.size, before.pages.first?.frame.size)
                    XCTAssertEqual(after.systems.flatMap(\.measures).compactMap(\.sourceMeasureID),
                        chart.measures.map(\.id))
                }
            }
        }
    }

    func testMovingAnArtifactUnderCustomSpacingCannotMoveSystemsOrChangePageOwnership() throws {
        for style in styles {
            for scale in [ChartCustomSystemSpacing.scaleRange.lowerBound, 0.8] {
                var chart = try musicAndInkFixture(style: style)
                chart.setCustomSystemSpacingScale(scale)
                let firstOwner = chart.measures[0].id
                let destination = chart.measures[8].id
                let cueID = try XCTUnwrap(chart.addCueText("Play softly", anchorMeasureID: firstOwner,
                    position: .below, atFraction: 0.25))
                let before = chart
                let fixedPlan = layout(chart)
                XCTAssertTrue(chart.moveCueText(cueID, to: destination, atFraction: 0.4,
                    manualVerticalOffset: 180))
                let moved = try XCTUnwrap(chart.cueText(id: cueID))
                XCTAssertEqual(moved.anchorMeasureID, destination)
                XCTAssertEqual(moved.manualVerticalOffset, 180)
                XCTAssertNotEqual(moved.anchorMeasureID, firstOwner)
                assertSameStaffPlan(layout(chart), fixedPlan)
                assertSavedMusicAndInk(chart, before, allowsCueMembershipChange: true)
                let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                    from: ChartPersistenceCoders.encoder.encode(chart))
                XCTAssertEqual(reopened.cueText(id: cueID), moved)
                XCTAssertEqual(reopened.customSystemSpacingScale, scale)
                assertSameStaffPlan(layout(reopened), fixedPlan)
                assertSavedMusicAndInk(reopened, before, allowsCueMembershipChange: true)
            }
        }
    }

    func testComplexSlashChordBoxesRemainInTheirCompactedMeasureAndClearTheRhythmStaff() throws {
        for style in styles {
            var chart = makeRows(style: style, count: 8, measuresPerRow: 2)
            for (index, id) in chart.measures.map(\.id).enumerated() {
                let text = index.isMultiple(of: 2) ? "Dbmaj7(#11)/F#" : "Bb7(b9)/D"
                XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text),
                    rawInput: text, to: id, atFraction: 0.05))
            }
            let originalEvents = chart.measures.map(\.chordEvents)
            chart.setCustomSystemSpacingScale(ChartCustomSystemSpacing.scaleRange.lowerBound)
            let compact = layout(chart)
            XCTAssertEqual(compact.systems.flatMap(\.measures).flatMap(\.chordLayouts).count, 8)
            for measure in compact.systems.flatMap(\.measures) {
                for chord in measure.chordLayouts {
                    XCTAssertGreaterThanOrEqual(chord.frame.minX, measure.frame.minX - 0.5)
                    XCTAssertLessThanOrEqual(chord.frame.maxX, measure.frame.maxX + 0.5)
                    XCTAssertGreaterThanOrEqual(chord.frame.minY, measure.frame.minY - 0.5)
                    XCTAssertLessThanOrEqual(chord.frame.maxY, measure.frame.maxY + 0.5)
                    if style == .rhythmSectionSheet {
                        XCTAssertLessThanOrEqual(chord.frame.maxY, measure.staffFrame.minY + 0.5)
                    } else {
                        XCTAssertGreaterThanOrEqual(chord.frame.minY, measure.staffFrame.minY - 0.5)
                        XCTAssertLessThanOrEqual(chord.frame.maxY, measure.staffFrame.maxY + 0.5)
                    }
                }
            }
            XCTAssertEqual(chart.measures.map(\.chordEvents), originalEvents)
        }
    }

    #if canImport(UIKit) && canImport(PDFKit)
    @MainActor
    func testCustomExportUsesTheSameFixedPaperGeometryAndPaginationAsTheSharedLayout() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            for scale in [ChartCustomSystemSpacing.scaleRange.lowerBound, ChartCustomSystemSpacing.scaleRange.upperBound] {
                var chart = makeRows(style: style, count: 24)
                for id in chart.measures.map(\.id) {
                    XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("C7"),
                        rawInput: "C7", to: id, atFraction: 0.05))
                }
                chart.setCustomSystemSpacingScale(scale)
                let original = chart
                let shared = layout(chart)
                let renderer = ChartPDFRenderer(chart: chart, exportContext: .standard)
                assertSameStaffPlan(renderer.layout(), shared)
                let exporter = PDFChartExporter(exportDirectory: directory)
                let exported = try await exporter.exportPDF(for: chart, context: .standard)
                let document = try XCTUnwrap(PDFDocument(url: exported.url))
                XCTAssertEqual(document.pageCount, shared.pages.count)
                for (index, paper) in shared.pages.enumerated() {
                    let page = try XCTUnwrap(document.page(at: index))
                    XCTAssertEqual(page.bounds(for: .mediaBox).width, paper.frame.width, accuracy: 0.01)
                    XCTAssertEqual(page.bounds(for: .mediaBox).height, paper.frame.height, accuracy: 0.01)
                }
                XCTAssertEqual(chart, original)
            }
        }
    }
    #endif

    private func makeRows(style: ChartLayoutStyle, count: Int = 12, measuresPerRow: Int = 1) -> Chart {
        var chart = Chart.blank(title: "Custom spacing fixture", measureCount: count, layoutStyle: style)
        chart.engravingPreset = .compact
        var measures = chart.measures
        for index in measures.indices { measures[index].authoringState = .committed }
        chart.systems = stride(from: 0, to: measures.count, by: measuresPerRow).enumerated().map { row, start in
            ChartSystem(id: UUID(), index: row, spacingMode: .automatic, lineBreakRule: .forced,
                measures: Array(measures[start..<min(start + measuresPerRow, measures.count)]))
        }
        return chart
    }

    private func musicAndInkFixture(style: ChartLayoutStyle) throws -> Chart {
        var chart = makeRows(style: style)
        chart.sourcePDFLibraryItemID = UUID()
        let source = persistentInk()
        for (index, id) in chart.measures.map(\.id).enumerated() {
            if style == .rhythmSectionSheet {
                XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: id))
            }
            let text = index.isMultiple(of: 2) ? "Dbmaj7(#11)/F#" : "Em7"
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text), rawInput: text,
                to: id, atFraction: 0.25, sourceInkData: source, sourceCandidateSignature: [text]))
        }
        let coordinateSpace = PersistentInkCoordinateSpace(width: 932, height: 2_400)
        chart.pageHandwrittenNotationData = source
        chart.pageHandwrittenNotationCoordinateSpace = coordinateSpace
        chart.pageHandwrittenChordData = source
        chart.pageHandwrittenChordCoordinateSpace = coordinateSpace
        chart.pageHandwrittenHeaderData = source
        chart.pageHandwrittenHeaderCoordinateSpace = coordinateSpace
        chart.systems[0].measures[0].handwrittenRhythmicNotationData = source
        chart.systems[0].measures[0].handwrittenRhythmicNotationCoordinateSpace = coordinateSpace
        // Normalize a native PencilKit archive once before freezing byte equality.
        return try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(chart))
    }

    private func persistentInk() -> Data {
        #if canImport(UIKit) && canImport(PencilKit)
        let points = [CGPoint(x: 180, y: 280), CGPoint(x: 190, y: 285), CGPoint(x: 200, y: 280)]
        let controls = points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 0.7, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: controls, creationDate: Date(timeIntervalSince1970: 0)))]).dataRepresentation()
        #else
        return Data("synthetic-spacing-source-ink".utf8)
        #endif
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
    }

    private func assertSavedMusicAndInk(_ actual: Chart, _ expected: Chart,
        allowsCueMembershipChange: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.sourcePDFLibraryItemID, expected.sourcePDFLibraryItemID, file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.id), expected.systems.map(\.id), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.lineBreakRule), expected.systems.map(\.lineBreakRule), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.startsNewPage), expected.systems.map(\.startsNewPage), file: file, line: line)
        XCTAssertEqual(actual.measures.map(\.id), expected.measures.map(\.id), file: file, line: line)
        XCTAssertEqual(actual.measures.map(\.chordEvents), expected.measures.map(\.chordEvents), file: file, line: line)
        XCTAssertEqual(actual.measures.map(\.rhythmMap), expected.measures.map(\.rhythmMap), file: file, line: line)
        XCTAssertEqual(actual.measures.map(\.pitchedNoteEvents), expected.measures.map(\.pitchedNoteEvents), file: file, line: line)
        XCTAssertEqual(actual.measures.map(\.handwrittenRhythmicNotationData), expected.measures.map(\.handwrittenRhythmicNotationData), file: file, line: line)
        XCTAssertEqual(actual.measures.map(\.handwrittenRhythmicNotationCoordinateSpace), expected.measures.map(\.handwrittenRhythmicNotationCoordinateSpace), file: file, line: line)
        if !allowsCueMembershipChange { XCTAssertEqual(actual.systems, expected.systems, file: file, line: line) }
        XCTAssertEqual(actual.pageHandwrittenNotationData, expected.pageHandwrittenNotationData, file: file, line: line)
        XCTAssertEqual(actual.pageHandwrittenNotationCoordinateSpace, expected.pageHandwrittenNotationCoordinateSpace, file: file, line: line)
        XCTAssertEqual(actual.pageHandwrittenChordData, expected.pageHandwrittenChordData, file: file, line: line)
        XCTAssertEqual(actual.pageHandwrittenChordCoordinateSpace, expected.pageHandwrittenChordCoordinateSpace, file: file, line: line)
        XCTAssertEqual(actual.pageHandwrittenHeaderData, expected.pageHandwrittenHeaderData, file: file, line: line)
        XCTAssertEqual(actual.pageHandwrittenHeaderCoordinateSpace, expected.pageHandwrittenHeaderCoordinateSpace, file: file, line: line)
    }

    private func assertSameStaffPlan(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout,
        comparesCanvasExtent: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        func ownership(_ layout: LeadSheetPageLayout) -> [[UUID]] {
            layout.pages.map { page in
                layout.systems.filter { page.systemIDs.contains($0.id) }
                    .flatMap(\.measures).compactMap(\.sourceMeasureID)
            }
        }
        XCTAssertEqual(actual.header, expected.header, file: file, line: line)
        if comparesCanvasExtent {
            XCTAssertEqual(actual.pageBounds, expected.pageBounds, file: file, line: line)
        }
        XCTAssertEqual(actual.pages.map(\.frame), expected.pages.map(\.frame), file: file, line: line)
        XCTAssertEqual(ownership(actual), ownership(expected), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.staffLineYPositions), expected.systems.map(\.staffLineYPositions), file: file, line: line)
        let a = actual.systems.flatMap(\.measures), e = expected.systems.flatMap(\.measures)
        XCTAssertEqual(a.compactMap(\.sourceMeasureID), e.compactMap(\.sourceMeasureID), file: file, line: line)
        XCTAssertEqual(a.map(\.frame), e.map(\.frame), file: file, line: line)
        XCTAssertEqual(a.map(\.staffFrame), e.map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.chordBandFrame), e.map(\.chordBandFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.writableFrame), e.map(\.writableFrame), file: file, line: line)
    }
}
