import CoreGraphics
import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit)
import UIKit
#endif
#if canImport(PencilKit)
import PencilKit
#endif

final class MeasureNumberDisplayTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testLegacyDecodeDefaultsOffAndChosenDisplayRoundTrips() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Number persistence", measureCount: 4, layoutStyle: style)
            XCTAssertFalse(chart.showsMeasureNumbers)
            var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(chart)) as? [String: Any])
            legacy.removeValue(forKey: "showsMeasureNumbers")
            let decodedLegacy = try JSONDecoder().decode(Chart.self, from: JSONSerialization.data(withJSONObject: legacy))
            XCTAssertFalse(decodedLegacy.showsMeasureNumbers)
            XCTAssertEqual(decodedLegacy.measures.map(\.id), chart.measures.map(\.id))

            legacy["showsMeasureNumbers"] = NSNull()
            XCTAssertFalse(try JSONDecoder().decode(Chart.self,
                from: JSONSerialization.data(withJSONObject: legacy)).showsMeasureNumbers)
            chart.setShowsMeasureNumbers(true)
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, chart)
            XCTAssertTrue(reopened.showsMeasureNumbers)
            chart.setShowsMeasureNumbers(false)
            XCTAssertFalse(try JSONDecoder().decode(Chart.self,
                from: JSONEncoder().encode(chart)).showsMeasureNumbers)
        }
    }

    func testDisplayMutationChangesOnlySettingAndTimestampAndNoOpIsExact() throws {
        var chart = Chart.blank(title: "Unchanged content", measureCount: 8, layoutStyle: .simpleChordSheet)
        chart.updatedAt = Date(timeIntervalSince1970: 1_000)
        let initial = chart
        chart.setShowsMeasureNumbers(false)
        let firstID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertEqual(chart.displayedMeasureNumber(for: firstID), 1)
        XCTAssertEqual(chart, initial, "An unchanged setting must not mark the document edited")
        chart.setShowsMeasureNumbers(true)
        var expected = initial
        expected.showsMeasureNumbers = true
        expected.updatedAt = chart.updatedAt
        XCTAssertEqual(chart, expected, "Display changes must preserve every musical and source field")
        XCTAssertGreaterThan(chart.updatedAt, initial.updatedAt)
        let enabled = chart
        chart.setShowsMeasureNumbers(true)
        XCTAssertEqual(chart, enabled)
    }

    func testDisplayOrdinalsFollowLogicalSourceOrderNotStaleIndexesVisualSlotsOrInkTargets() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Logical numbers", measureCount: 3, layoutStyle: style)
            chart.systems[0].measures[0].index = 41
            chart.systems[0].measures[1].index = -7
            chart.systems[0].measures[2].index = 63
            chart.setShowsMeasureNumbers(true)
            var system = try XCTUnwrap(layout(chart).systems.first)
            for index in system.measures.indices { system.measures[index].index = 900 + index }
            var filler = try XCTUnwrap(system.measures.first)
            filler.id = UUID()
            filler.sourceMeasureID = nil
            filler.chordInkTargetMeasureID = chart.measures[0].id
            filler.index = 1
            system.measures.append(filler)
            var unknown = filler
            unknown.id = UUID()
            unknown.sourceMeasureID = UUID()
            system.measures.append(unknown)
            // A repeated visual fragment must not number the same source twice.
            system.measures.append(try XCTUnwrap(system.measures.first))
            let labels = LeadSheetMeasureNumberLayoutPolicy.layouts(for: system, chart: chart)
            XCTAssertEqual(labels.map(\.number), [1, 2, 3])
            XCTAssertEqual(labels.map(\.measureID), chart.measures.map(\.id))
        }
    }

    func testEmptyPaperTargetsStayUnnumberedButPopulatedOpenMeasuresAreNumbered() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Paper targets", layoutStyle: style)
            chart.initializePaperWritingRows(count: 2)
            chart.setShowsMeasureNumbers(true)
            let before = layout(chart, continuation: true)
            XCTAssertTrue(before.systems.flatMap {
                LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
            }.isEmpty, "Writing capacity and continuation targets are not musical bars")
            let id = try XCTUnwrap(chart.measures.first?.id)
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7", to: id, atFraction: 0.2))
            XCTAssertEqual(chart.measure(id: id)?.authoringState, .open)
            let after = layout(chart, continuation: true)
            let labels = after.systems.flatMap {
                LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
            }
            XCTAssertEqual(labels.map(\.measureID), [id])
            XCTAssertEqual(labels.map(\.number), [1])
        }
    }

    func testBlankOpenTargetDoesNotCreateDisplayOrdinalGap() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Numbered bars", layoutStyle: style)
            XCTAssertTrue(chart.initializePaperWritingRows(count: 3))
            let firstID = chart.systems[0].measures[0].id
            let blankID = chart.systems[1].measures[0].id
            let lastID = chart.systems[2].measures[0].id
            for id in [firstID, lastID] {
                XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C"),
                    rawInput: "C", to: id, atFraction: 0.2))
            }
            chart.setShowsMeasureNumbers(true)
            let page = layout(chart, continuation: true)
            // Saved historical indexes are deliberately unrelated to order.
            chart.systems[0].measures[0].index = 60
            chart.systems[1].measures[0].index = -8
            chart.systems[2].measures[0].index = 2_000
            let numbers = ChartMeasureNumberDisplay.numbers(in: chart)
            XCTAssertEqual(numbers[firstID], 1)
            XCTAssertNil(numbers[blankID])
            XCTAssertEqual(numbers[lastID], 2)
            XCTAssertEqual(chart.displayedMeasureNumber(for: lastID), 2)
            XCTAssertNil(chart.displayedMeasureNumber(for: blankID))
            let labels = page.systems.flatMap {
                LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
            }
            XCTAssertEqual(labels.map(\.measureID), [firstID, lastID])
            XCTAssertEqual(labels.map(\.number), [1, 2])
            XCTAssertEqual(chart.measures.map(\.index), [60, -8, 2_000],
                "Display ordinals must never renumber saved musical indexes")
        }
    }

    func testToggleDoesNotMovePaperSystemsMeasuresOrWritingAnchors() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Stable rows", measureCount: 16, layoutStyle: style)
            let before = layout(chart)
            chart.setShowsMeasureNumbers(true)
            let after = layout(chart)
            XCTAssertEqual(before.pages.map(\.frame), after.pages.map(\.frame))
            XCTAssertEqual(before.systems.map(\.frame), after.systems.map(\.frame))
            let oldMeasures = before.systems.flatMap(\.measures)
            let newMeasures = after.systems.flatMap(\.measures)
            XCTAssertEqual(oldMeasures.map(\.sourceMeasureID), newMeasures.map(\.sourceMeasureID))
            XCTAssertEqual(oldMeasures.map(\.frame), newMeasures.map(\.frame))
            XCTAssertEqual(oldMeasures.map(\.staffFrame), newMeasures.map(\.staffFrame))
            XCTAssertEqual(oldMeasures.map(\.chordBandFrame), newMeasures.map(\.chordBandFrame))
            XCTAssertEqual(oldMeasures.map(\.writableFrame), newMeasures.map(\.writableFrame))
            XCTAssertEqual(oldMeasures.map(\.trailingBarlineFrame), newMeasures.map(\.trailingBarlineFrame))
            XCTAssertEqual(before.systems.map(\.paperWritingFrame), after.systems.map(\.paperWritingFrame))
        }
    }

    func testNumberAvoidsNearbyAnnotationAndStaysOnItsOwningPaper() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Number placement", measureCount: 1, layoutStyle: style)
            chart.setShowsMeasureNumbers(true)
            var system = try XCTUnwrap(layout(chart).systems.first)
            let initial = try XCTUnwrap(LeadSheetMeasureNumberLayoutPolicy.layouts(for: system, chart: chart).first)
            let obstacle = initial.frame.insetBy(dx: -1, dy: -1)
            let adjusted = try XCTUnwrap(LeadSheetMeasureNumberLayoutPolicy.layouts(for: system,
                chart: chart, extraOccupiedFrames: [obstacle]).first)
            XCTAssertFalse(adjusted.frame.intersects(obstacle))
            XCTAssertEqual(adjusted.measureID, initial.measureID)
            XCTAssertTrue(try XCTUnwrap(system.measureNumberPaperFrame).contains(adjusted.frame))
            XCTAssertLessThanOrEqual(abs(adjusted.frame.minX - initial.frame.minX), 18)
            XCTAssertLessThanOrEqual(abs(adjusted.frame.minY - initial.frame.minY), 36)
            let first = try XCTUnwrap(system.measures.first)
            // This second subcase tests a later paper's top boundary in an
            // isolated blank row. The old fixture left only six points above
            // the music for a taller number, so correct collision avoidance
            // omitted it. Establish an actually clear contained alternative.
            let paper = CGRect(x: initial.frame.minX - 10, y: initial.frame.minY - 1.5,
                width: max(150, initial.frame.width + 20), height: 300)
            let knownClearCandidate = initial.frame.offsetBy(dx: 0, dy: 0.5)
            XCTAssertTrue(paper.insetBy(dx: 2, dy: 2).contains(knownClearCandidate))
            XCTAssertFalse(knownClearCandidate.intersects(first.staffFrame.insetBy(dx: -2, dy: -2)),
                "The fixture must leave a real label-sized gap before requiring a label")
            system.measureNumberPaperFrame = paper
            let clamped = try XCTUnwrap(LeadSheetMeasureNumberLayoutPolicy.layouts(for: system, chart: chart).first)
            XCTAssertTrue(paper.contains(clamped.frame),
                "A number near a later paper's top must not enter the inter-page gap")
            XCTAssertGreaterThan(clamped.frame.minY, initial.frame.minY,
                "The paper edge must actually clamp this label rather than exercise an unchanged position")
            XCTAssertFalse(clamped.frame.intersects(first.staffFrame.insetBy(dx: -2, dy: -2)))
            XCTAssertEqual(clamped.measureID, initial.measureID)
        }
    }

    func testSamePaperNeighborAndHeaderObstaclesNeverForceNumbersOverContent() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Crowded labels", measureCount: 3, layoutStyle: style)
            // Simple can legitimately fit sixteen measures in one row. Make
            // this SAME-PAPER neighbor fixture explicit rather than relying on
            // one chart style's preferred automatic measure count.
            chart.systems = chart.measures.enumerated().map { index, measure in
                ChartSystem(id: UUID(), index: index, spacingMode: .automatic,
                    lineBreakRule: index == 0 ? .automatic : .forced, measures: [measure])
            }
            chart.setShowsMeasureNumbers(true)
            var page = layout(chart)
            let paper = try XCTUnwrap(page.pages.first)
            let paperRows = page.systems.indices.filter { paper.systemIDs.contains(page.systems[$0].id) }
            let previousRow = try XCTUnwrap(paperRows.first)
            let targetRow = try XCTUnwrap(paperRows.dropFirst().first,
                "The fixture needs two actual rows on the SAME physical paper")
            let target = try XCTUnwrap(LeadSheetMeasureNumberLayoutPolicy.layouts(
                for: page.systems[targetRow], chart: chart).first)
            // An artifact owned by the PREVIOUS row reaches this label lane.
            page.systems[previousRow].sectionText = "Previous row annotation"
            page.systems[previousRow].sectionTextFrame = target.frame
            let beforeFrames = page.systems.map(\.frame)
            let resolved = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            let labels = resolved.systems[targetRow].measureNumberLabels ?? []
            XCTAssertFalse(labels.contains { $0.frame.intersects(target.frame) },
                "Neighbor-row painted bounds must participate in number placement")
            XCTAssertNotNil(chart.displayedMeasureNumber(for: target.measureID),
                "A crowded omitted label keeps its logical ordinal for references")
            XCTAssertEqual(resolved.systems.map(\.frame), beforeFrames)

            // No local candidate is allowed to overpaint a fully occupied
            // paper. Omission wins over both collision and automatic reflow.
            page.header.frame = try XCTUnwrap(page.pages.first?.frame)
            let blocked = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            let firstPageIDs = Set(try XCTUnwrap(page.pages.first).systemIDs)
            XCTAssertTrue(blocked.systems.filter { firstPageIDs.contains($0.id) }.allSatisfy {
                $0.measureNumberLabels?.isEmpty == true
            })
            XCTAssertEqual(blocked.systems.map(\.frame), beforeFrames)
            XCTAssertEqual(blocked.pages, page.pages)
        }
    }

    func testOversizeSavedInkOmitsDecorativeLabelsWithoutChangingTheChart() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Bounded number work", measureCount: 4, layoutStyle: style)
            let page = layout(chart)
            chart.setShowsMeasureNumbers(true)
            chart.pageHandwrittenNotationData = Data(repeating: 0x7f, count: 2_000_001)
            let before = chart
            let prepared = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            XCTAssertTrue(prepared.systems.allSatisfy { $0.measureNumberLabels?.isEmpty == true })
            XCTAssertEqual(prepared.systems.map(\.frame), page.systems.map(\.frame))
            XCTAssertEqual(prepared.pages, page.pages)
            XCTAssertEqual(chart, before)
            XCTAssertEqual(chart.displayedMeasureNumber(for: try XCTUnwrap(chart.measures.first?.id)), 1)
        }
    }

    private func layout(_ chart: Chart, continuation: Bool = false) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize,
            includesChordInkContinuationLanes: continuation)
    }

    #if canImport(UIKit) && canImport(PencilKit)
    func testSourceInkAndCoordinateSpacesSurviveDisplayToggleAndReopen() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Saved ink", measureCount: 4, layoutStyle: style)
            let source = archive()
            XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(try PKDrawing(data: source)),
                "The canonical fixture must not trigger the existing legacy ink-color migration")
            XCTAssertEqual(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(source), source,
                "Already-persistent source bytes must be an exact no-op before this feature is exercised")
            let id = try XCTUnwrap(chart.measures.first?.id)
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Db9/E"),
                rawInput: "Db9/E", to: id, atFraction: 0.2, sourceInkData: source))
            XCTAssertEqual(chart.measure(id: id)?.chordEvents.first?.sourceInkData, source,
                "Establish an exact source baseline before toggling numbers or decoding the chart")
            chart.pageHandwrittenNotationData = source
            chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 884, height: 1_040)
            chart.pageHandwrittenHeaderData = source
            chart.pageHandwrittenHeaderCoordinateSpace = PersistentInkCoordinateSpace(width: 884, height: 100)
            chart.pageHandwrittenChordData = source
            chart.pageHandwrittenChordCoordinateSpace = PersistentInkCoordinateSpace(width: 884, height: 1_040)
            let before = chart
            chart.setShowsMeasureNumbers(true)
            var expected = before
            expected.showsMeasureNumbers = true
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected,
                "The display toggle itself must preserve the entire chart apart from its flag and timestamp")
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, expected)
            XCTAssertEqual(reopened.pageHandwrittenNotationData, source)
            XCTAssertEqual(reopened.pageHandwrittenHeaderData, source)
            XCTAssertEqual(reopened.pageHandwrittenChordData, source)
            XCTAssertEqual(reopened.measure(id: id)?.chordEvents.first?.sourceInkData, source)
        }
    }

    private func archive() -> Data {
        let points = [CGPoint(x: 20, y: 30), CGPoint(x: 40, y: 45), CGPoint(x: 65, y: 32)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: TimeInterval(index) * 0.02,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSince1970: 1_000))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen,
            color: LeadSheetPersistentInkColorPolicy.inkColor), path: path)]).dataRepresentation()
    }
    #endif

    #if canImport(UIKit)
    @MainActor
    func testSharedStaffPaintingAddsNumbersWithoutChangingTheNotationBand() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Shared number paint", measureCount: 4, layoutStyle: style)
            let system = try XCTUnwrap(layout(chart).systems.first)
            let off = render(chart: chart, system: system)
            chart.setShowsMeasureNumbers(true)
            let renderer = LeadSheetNotationRenderer(chart: chart)
            XCTAssertEqual(renderer.measureNumberLayouts(for: system).map(\.number), [1, 2, 3, 4])
            let on = render(chart: chart, system: system)
            XCTAssertNotEqual(try XCTUnwrap(off.pngData()), try XCTUnwrap(on.pngData()),
                "The shared staff-paint seam used by editor and PDF must actually paint the enabled numbers")
            let bandTop = try XCTUnwrap(system.measures.map {
                min($0.staffFrame.minY, $0.chordBandFrame.minY)
            }.min())
            let bandBottom = try XCTUnwrap(system.measures.map(\.staffFrame.maxY).max())
            let band = CGRect(x: system.frame.minX, y: bandTop,
                width: system.frame.width, height: bandBottom - bandTop).integral
            XCTAssertEqual(try XCTUnwrap(crop(off, to: band).pngData()),
                try XCTUnwrap(crop(on, to: band).pngData()),
                "Numbers must not alter pixels in the existing staff/notation band")
        }
    }

    @MainActor
    private func render(chart: Chart, system: LeadSheetSystemLayout) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: pageSize, format: format).image { _ in
            LeadSheetNotationRenderer(chart: chart).drawStaffLines(for: system)
        }
    }

    @MainActor
    private func crop(_ image: UIImage, to frame: CGRect) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: frame.size, format: format).image { _ in
            image.draw(at: CGPoint(x: -frame.minX, y: -frame.minY))
        }
    }
    #endif
}
