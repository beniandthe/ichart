#if canImport(UIKit)
import Combine
import CoreGraphics
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class EditorCanvasGeometryCacheTests: XCTestCase {
    func testCachedHeightAndRowGeometryMatchTheOriginalEnginesInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = try populatedChart(style)
            let cache = EditorCanvasGeometryCache()
            for size in [CGSize(width: 932, height: 1_100), CGSize(width: 680, height: 1_650)] {
                XCTAssertEqual(cache.canvasHeight(for: chart, pageSize: size), originalHeight(chart, size))
                assertGeometry(cache.pageLayout(for: chart, pageSize: size),
                    matches: LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size))
            }
        }
        let draft = Chart.draft(title: "Incomplete setup")
        let cache = EditorCanvasGeometryCache()
        for size in [CGSize(width: 500, height: 600), CGSize(width: 932, height: 1_100)] {
            XCTAssertEqual(cache.canvasHeight(for: draft, pageSize: size), max(760, size.height))
        }
    }

    func testTransientQueriesReuseIndependentHeightAndPageEntriesWithoutPublishing() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = try populatedChart(style)
            let cache = EditorCanvasGeometryCache()
            let sizingSize = CGSize(width: 932, height: 1_100)
            let rowQuerySize = CGSize(width: 932, height: 1_800)
            var publications = 0
            let observation = cache.objectWillChange.sink { publications += 1 }
            let height = cache.canvasHeight(for: chart, pageSize: sizingSize)
            let layout = cache.pageLayout(for: chart, pageSize: rowQuerySize)

            // The caller may change tools, selected measure or helper context;
            // those values do not change either document query's inputs.
            for _ in 0..<40 {
                XCTAssertEqual(cache.canvasHeight(for: chart, pageSize: sizingSize), height)
                let repeated = cache.pageLayout(for: chart, pageSize: rowQuerySize)
                XCTAssertEqual(repeated.systems.map(\.id), layout.systems.map(\.id))
            }
            XCTAssertEqual(cache.canvasHeightBuildCount, 1)
            XCTAssertEqual(cache.pageLayoutBuildCount, 1)
            XCTAssertEqual(publications, 0, "Cache hits and counters must not schedule another editor update")
            withExtendedLifetime(observation) {}
        }
    }

    func testDirectMusicalAppearanceInkAndWidthEditsInvalidateWithUnchangedTimestamp() throws {
        let replacement = try ChordSymbolParser.parse("Db7(b9)")
        let ink = drawingData()
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let original = try populatedChart(style)
            let cache = EditorCanvasGeometryCache()
            let size = CGSize(width: 932, height: 1_100)
            _ = cache.canvasHeight(for: original, pageSize: size)
            _ = cache.pageLayout(for: original, pageSize: size)
            let edits: [(inout Chart) -> Void] = [
                { $0.systems[0].measures[0].chordEvents[0].symbol = replacement },
                { $0.systems[0].measures[0].meterOverride = Meter(numerator: 3, denominator: 4) },
                { $0.systems[0].measures[0].manualLayoutWidth = 360 },
                { $0.staffSystemDensity = .close },
                { $0.notationReadability = .standard },
                { $0.pageHandwrittenNotationData = ink },
                { $0.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(size: CGSize(width: 1_100, height: 2_200)) },
                { $0.id = UUID() }
            ]
            for (index, edit) in edits.enumerated() {
                var changed = original
                edit(&changed)
                XCTAssertEqual(changed.updatedAt, original.updatedAt,
                    "This regression must not rely on timestamps to invalidate geometry")
                XCTAssertEqual(cache.canvasHeight(for: changed, pageSize: size), originalHeight(changed, size))
                assertGeometry(cache.pageLayout(for: changed, pageSize: size),
                    matches: LeadSheetPageLayoutEngine.pageLayout(for: changed, pageSize: size))
                XCTAssertEqual(cache.canvasHeightBuildCount, index + 2)
                XCTAssertEqual(cache.pageLayoutBuildCount, index + 2)
            }
            let before = cache.canvasHeightBuildCount
            let narrower = CGSize(width: 650, height: 1_100)
            XCTAssertEqual(cache.canvasHeight(for: original, pageSize: narrower), originalHeight(original, narrower))
            _ = cache.pageLayout(for: original, pageSize: narrower)
            XCTAssertEqual(cache.canvasHeightBuildCount, before + 1)
            XCTAssertEqual(cache.pageLayoutBuildCount, before + 1)
        }
    }

    func testOccupiedInkIsPartOfTheKeyAndQueriesLeaveItsArchiveUnchanged() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try populatedChart(style)
            let source = drawingData()
            chart.pageHandwrittenNotationData = source
            chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(
                size: CGSize(width: 932, height: 3_300))
            chart.systems[0].measures[0].chordEvents[0].sourceInkData = source
            let before = chart
            let cache = EditorCanvasGeometryCache()
            let size = CGSize(width: 932, height: 1_100)
            XCTAssertEqual(cache.canvasHeight(for: chart, pageSize: size), originalHeight(chart, size))
            _ = cache.pageLayout(for: chart, pageSize: size)
            XCTAssertEqual(chart, before)
            XCTAssertEqual(chart.pageHandwrittenNotationData, source)
            XCTAssertEqual(chart.systems[0].measures[0].chordEvents[0].sourceInkData, source)

            chart.pageHandwrittenNotationData = nil
            XCTAssertEqual(chart.updatedAt, before.updatedAt)
            XCTAssertEqual(cache.canvasHeight(for: chart, pageSize: size), originalHeight(chart, size))
            _ = cache.pageLayout(for: chart, pageSize: size)
            XCTAssertEqual(cache.canvasHeightBuildCount, 2)
            XCTAssertEqual(cache.pageLayoutBuildCount, 2)
        }
    }

    func testNumberPreferenceChangesReuseGeometryAndMatchFreshLaterPageDecorationWithSavedInk() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try populatedChart(style, measureCount: 32)
            let measures = chart.measures
            chart.systems = stride(from: 0, to: measures.count, by: 2).enumerated().map { index, start in
                ChartSystem(id: UUID(), index: index, spacingMode: .automatic, lineBreakRule: .forced,
                    measures: Array(measures[start..<start + 2]))
            }
            _ = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: measures[4].id,
                endMeasureID: measures[23].id, displayText: "First pass", endStyle: .closed))
            chart.showsMeasureNumbers = true
            let size = CGSize(width: 932, height: 1_100)
            let clearLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
            let target = try XCTUnwrap(clearLayout.systems.flatMap { $0.measureNumberLabels ?? [] }.first)
            let writingFrame = LeadSheetActiveInkScope.pageWritingFrame(for: clearLayout)
            let sourceInk = drawingData(points: [
                CGPoint(x: target.frame.minX - writingFrame.minX, y: target.frame.midY - writingFrame.minY),
                CGPoint(x: target.frame.maxX - writingFrame.minX, y: target.frame.midY - writingFrame.minY)
            ])
            chart.pageHandwrittenNotationData = sourceInk
            chart.pageHandwrittenNotationCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy
                .pageCoordinateSpace(for: clearLayout, relativeTo: writingFrame)
            chart.systems[0].measures[0].chordEvents[0].sourceInkData = sourceInk
            let inkBounds = try PKDrawing(data: sourceInk).bounds.offsetBy(dx: writingFrame.minX, dy: writingFrame.minY)
            let original = chart
            let cache = EditorCanvasGeometryCache()
            var publications = 0
            let observation = cache.objectWillChange.sink { publications += 1 }
            let height = cache.canvasHeight(for: chart, pageSize: size)
            let baseline = cache.pageLayout(for: chart, pageSize: size)
            XCTAssertGreaterThan(baseline.pages.count, 1, "The cache fixture must include continuation paper")
            XCTAssertFalse(baseline.systems.flatMap(\.endingLayouts).isEmpty)
            XCTAssertTrue(inkBounds.intersects(target.frame), "The fixture must place source ink across a number")
            XCTAssertEqual(baseline.systems.flatMap { $0.measureNumberLabels ?? [] }
                .first { $0.measureID == target.measureID }?.frame, Optional(target.frame),
                "Saved ink must not hide or move the requested number")
            let preferences: [(shows: Bool, interval: Int?)] = [
                (false, nil), (true, 4), (true, 5), (true, nil), (false, 5), (true, 5)
            ]
            var fourNumbers: [Int] = []
            var fiveNumbers: [Int] = []
            for (index, preference) in preferences.enumerated() {
                var query = chart
                query.showsMeasureNumbers = preference.shows
                query.measureNumberInterval = preference.interval
                query.updatedAt = original.updatedAt.addingTimeInterval(Double(index + 1))
                let beforeQuery = query
                XCTAssertEqual(cache.canvasHeight(for: query, pageSize: size), height)
                XCTAssertEqual(height, originalHeight(query, size))
                let cached = cache.pageLayout(for: query, pageSize: size)
                assertGeometry(cached, matches: LeadSheetPageLayoutEngine.pageLayout(for: query, pageSize: size))
                XCTAssertEqual(withoutNumberLabels(cached), withoutNumberLabels(baseline),
                    "Number preferences cannot move or recreate any cached base geometry")
                let labels = cached.systems.flatMap { $0.measureNumberLabels ?? [] }
                if preference.shows {
                    XCTAssertFalse(labels.isEmpty)
                    let firstPaper = try XCTUnwrap(cached.pages.first)
                    XCTAssertTrue(cached.systems.contains {
                        $0.frame.minY > firstPaper.frame.maxY && $0.measureNumberLabels?.isEmpty == false
                    }, "Fresh decoration must also run on later paper")
                    if preference.interval == nil {
                        XCTAssertTrue(labels.contains { $0.measureID == target.measureID && $0.frame == target.frame },
                            "Every-measure numbering must retain the label even across saved ink")
                    }
                    if preference.interval == 4 { fourNumbers = labels.map(\.number) }
                    if preference.interval == 5 { fiveNumbers = labels.map(\.number) }
                } else {
                    XCTAssertTrue(cached.systems.allSatisfy { $0.measureNumberLabels == nil },
                        "Turning numbers off must remove all stale prepared labels")
                }
                XCTAssertEqual(query, beforeQuery)
                XCTAssertEqual(query.pageHandwrittenNotationData, sourceInk)
                XCTAssertEqual(query.systems[0].measures[0].chordEvents[0].sourceInkData, sourceInk)
                XCTAssertEqual(cache.canvasHeightBuildCount, 1)
                XCTAssertEqual(cache.pageLayoutBuildCount, 1)
            }
            let cadenceContext = "\(style.rawValue): rendered N4=\(fourNumbers), N5=\(fiveNumbers)"
            XCTAssertEqual(fourNumbers, [4, 8, 12, 16, 20, 24, 28, 32], cadenceContext)
            XCTAssertEqual(fiveNumbers, [5, 10, 15, 20, 25, 30], cadenceContext)
            XCTAssertNotEqual(Set(fourNumbers), Set(fiveNumbers),
                "Intervals must refresh genuinely different complete labels; " + cadenceContext)
            XCTAssertEqual(chart, original)
            XCTAssertEqual(publications, 0)
            withExtendedLifetime(observation) {}
        }
    }

    func testTimestampOnlyAndContentEditsStillInvalidateEvenAlongsideNumberChanges() throws {
        let replacement = try ChordSymbolParser.parse("Db7(b9)")
        let ink = drawingData()
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var previous = try populatedChart(style)
            let cache = EditorCanvasGeometryCache()
            let size = CGSize(width: 932, height: 1_100)
            _ = cache.canvasHeight(for: previous, pageSize: size)
            _ = cache.pageLayout(for: previous, pageSize: size)
            previous.updatedAt = previous.updatedAt.addingTimeInterval(1)
            XCTAssertEqual(cache.canvasHeight(for: previous, pageSize: size), originalHeight(previous, size))
            assertGeometry(cache.pageLayout(for: previous, pageSize: size),
                matches: LeadSheetPageLayoutEngine.pageLayout(for: previous, pageSize: size))
            XCTAssertEqual(cache.canvasHeightBuildCount, 2, "A timestamp-only edit must retain existing invalidation")
            XCTAssertEqual(cache.pageLayoutBuildCount, 2)
            let edits: [(inout Chart) -> Void] = [
                { $0.title += " revised" },
                { $0.systems[0].measures[0].chordEvents[0].symbol = replacement },
                { $0.systems[0].measures[0].manualLayoutWidth = 360 },
                { $0.pageHandwrittenNotationData = ink },
                { $0.id = UUID() }
            ]
            for (index, edit) in edits.enumerated() {
                var changed = previous
                changed.showsMeasureNumbers.toggle()
                changed.measureNumberInterval = previous.measureNumberInterval == 4 ? 5 : 4
                changed.updatedAt = previous.updatedAt.addingTimeInterval(1)
                edit(&changed)
                let beforeQuery = changed
                XCTAssertEqual(cache.canvasHeight(for: changed, pageSize: size), originalHeight(changed, size))
                assertGeometry(cache.pageLayout(for: changed, pageSize: size),
                    matches: LeadSheetPageLayoutEngine.pageLayout(for: changed, pageSize: size))
                XCTAssertEqual(cache.canvasHeightBuildCount, index + 3)
                XCTAssertEqual(cache.pageLayoutBuildCount, index + 3)
                XCTAssertEqual(changed, beforeQuery)
                previous = changed
            }
            let builds = cache.pageLayoutBuildCount
            previous.showsMeasureNumbers.toggle()
            let narrower = CGSize(width: 680, height: 1_100)
            _ = cache.canvasHeight(for: previous, pageSize: narrower)
            assertGeometry(cache.pageLayout(for: previous, pageSize: narrower),
                matches: LeadSheetPageLayoutEngine.pageLayout(for: previous, pageSize: narrower))
            XCTAssertEqual(cache.canvasHeightBuildCount, builds + 1)
            XCTAssertEqual(cache.pageLayoutBuildCount, builds + 1, "A number change cannot mask page-size invalidation")
        }
    }

    private func withoutNumberLabels(_ layout: LeadSheetPageLayout) -> LeadSheetPageLayout {
        var result = layout
        for index in result.systems.indices { result.systems[index].measureNumberLabels = nil }
        return result
    }

    private func originalHeight(_ chart: Chart, _ size: CGSize) -> CGFloat {
        let count = LeadSheetPageLayoutEngine.estimatedSystemCount(for: chart, pageWidth: size.width)
        let estimate = LeadSheetPageLayoutEngine.estimatedCanvasHeight(for: chart, pageSize: size)
        return max(size.height, 1_200, estimate, CGFloat(count) * 168 + 320)
    }

    private func assertGeometry(_ actual: LeadSheetPageLayout, matches expected: LeadSheetPageLayout,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.pageBounds, expected.pageBounds, file: file, line: line)
        XCTAssertEqual(actual.paperFrames, expected.paperFrames, file: file, line: line)
        XCTAssertEqual(actual.header, expected.header, file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.staffLineYPositions), expected.systems.map(\.staffLineYPositions), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.measureNumberPaperFrame), expected.systems.map(\.measureNumberPaperFrame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.measureNumberLabels), expected.systems.map(\.measureNumberLabels), file: file, line: line)
        XCTAssertEqual(actual.systems.flatMap(\.endingLayouts).map(\.occupiedFrame),
            expected.systems.flatMap(\.endingLayouts).map(\.occupiedFrame), file: file, line: line)
        let measures = actual.systems.flatMap(\.measures)
        let reference = expected.systems.flatMap(\.measures)
        XCTAssertEqual(measures.map(\.sourceMeasureID), reference.map(\.sourceMeasureID), file: file, line: line)
        XCTAssertEqual(measures.map(\.frame), reference.map(\.frame), file: file, line: line)
        XCTAssertEqual(measures.map(\.staffFrame), reference.map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(measures.map(\.chordBandFrame), reference.map(\.chordBandFrame), file: file, line: line)
        XCTAssertEqual(measures.map(\.writableFrame), reference.map(\.writableFrame), file: file, line: line)
        XCTAssertEqual(measures.map(\.trailingBarlineFrame), reference.map(\.trailingBarlineFrame), file: file, line: line)
        XCTAssertEqual(measures.flatMap(\.cueTextLayouts).map(\.frame),
            reference.flatMap(\.cueTextLayouts).map(\.frame), file: file, line: line)
        XCTAssertEqual(measures.flatMap(\.chordLayouts).map(\.frame),
            reference.flatMap(\.chordLayouts).map(\.frame), file: file, line: line)
    }

    private func populatedChart(_ style: ChartLayoutStyle, measureCount: Int = 8) throws -> Chart {
        var chart = Chart.blank(title: "Cache geometry", measureCount: measureCount, layoutStyle: style)
        chart.staffSystemDensity = .dense
        chart.notationReadability = .performance
        for measure in chart.measures {
            _ = chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("Cmaj7"),
                rawInput: nil, to: measure.id, atFraction: 0)
            _ = chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("D7"),
                rawInput: nil, to: measure.id, atFraction: 0.5)
        }
        _ = chart.addCueText("Play lightly", anchorMeasureID: chart.measures[0].id, position: .below)
        return chart
    }

    private func drawingData(points: [CGPoint] = [CGPoint(x: 30, y: 2_500), CGPoint(x: 70, y: 2_540)]) -> Data {
        let points = points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 0.5, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1)))]).dataRepresentation()
    }
}
#endif
