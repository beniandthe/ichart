import CoreGraphics
import Foundation
import XCTest
@testable import iChart

final class MeasureNumberOwnershipTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testAnObstructedNumberNeverEscapesHorizontallyFromItsLeadingBarline() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Number ownership", measureCount: 2, layoutStyle: style)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 1))
            let before = chart
            var page = layout(chart)
            let row = try XCTUnwrap(page.systems.indices.first)
            let target = try XCTUnwrap(page.systems[row].measures.last)
            let label = try XCTUnwrap(page.systems[row].measureNumberLabels?.first {
                $0.measureID == target.sourceMeasureID
            }, "The unobstructed, full-width fixture must actually prepare the target number")
            let anchorX = target.leadingBarlineX + 4
            XCTAssertEqual(label.frame.minX, anchorX, accuracy: 0.01)
            // A narrow authored mark closes the complete local vertical search
            // column at the barline. There is clear space to its right, but a
            // number must not use that space to suggest a different anchor.
            page.systems[row].roadmapText = "Annotation"
            page.systems[row].roadmapTextFrame = CGRect(
                x: anchorX - 3, y: label.frame.minY - 40,
                width: 7, height: label.frame.height + 80)
            let geometry = withoutNumbers(page)
            let prepared = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            let surviving = try XCTUnwrap(prepared.systems[row].measureNumberLabels?.first(where: {
                $0.measureID == target.sourceMeasureID
            }), "An obstructed eligible number must still paint")
            XCTAssertEqual(surviving, label,
                "An overlapping annotation cannot move or suppress its owning measure number")
            XCTAssertEqual(withoutNumbers(prepared), geometry)
            XCTAssertEqual(chart, before)
        }
    }

    func testANarrowPaperMeasureStillPaintsItsNumberAtItsOpeningBarline() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Narrow number ownership", measureCount: 3, layoutStyle: style)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 1))
            let ids = chart.measures.map(\.id)
            let broad = layout(chart)
            let broadTarget = try XCTUnwrap(broad.systems.flatMap(\.measures).first {
                $0.sourceMeasureID == ids[1]
            })
            let broadLabel = try XCTUnwrap(broad.systems.flatMap {
                $0.measureNumberLabels ?? []
            }.first { $0.measureID == ids[1] }, "Establish a real clear label before narrowing the measure")
            XCTAssertGreaterThan(broadTarget.staffFrame.width, broadLabel.frame.width + 4)
            XCTAssertEqual(broadLabel.frame.minX, broadTarget.leadingBarlineX + 4, accuracy: 0.01)
            // These are legitimate explicit paper bounds, not a forged label
            // rectangle: the middle measure is deliberately much narrower, including after native digit measurement.
            XCTAssertTrue(chart.adoptPaperMeasureLayout([[
                ids[0]: 0...0.35, ids[1]: 0.35...0.358, ids[2]: 0.358...1
            ]]))
            let before = chart
            let prepared = layout(chart)
            let target = try XCTUnwrap(prepared.systems.flatMap(\.measures).first {
                $0.sourceMeasureID == ids[1]
            })
            XCTAssertLessThan(target.staffFrame.width, broadLabel.frame.width + 4,
                "The actual paper cell must be narrow enough to exercise an overlapping label")
            let narrowLabel = try XCTUnwrap(prepared.systems.flatMap { $0.measureNumberLabels ?? [] }
                .first { $0.measureID == ids[1] })
            XCTAssertGreaterThan(narrowLabel.frame.maxX, target.trailingBarlineFrame.midX,
                "A label that overlaps the following measure must still paint at its own opening barline")
            for label in prepared.systems.flatMap({ $0.measureNumberLabels ?? [] }) {
                let owner = try XCTUnwrap(prepared.systems.flatMap(\.measures).first {
                    $0.sourceMeasureID == label.measureID
                })
                XCTAssertEqual(label.frame.minX, owner.leadingBarlineX + 4, accuracy: 0.01)
                XCTAssertEqual(label.frame.maxY, owner.staffFrame.minY - 3, accuracy: 0.01)
            }
            var hidden = chart
            hidden.setShowsMeasureNumbers(false)
            assertSameGeometry(prepared, layout(hidden))
            XCTAssertEqual(chart, before)
        }
    }

    func testCompactRowNumbersStayAtTheirStaffWhenAnAnnotationBlocksTheAnchor() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Compact row ownership", measureCount: 3, layoutStyle: style)
            chart.systems = chart.measures.enumerated().map { index, measure in
                ChartSystem(id: UUID(), index: index, spacingMode: .automatic,
                    lineBreakRule: index == 0 ? .automatic : .forced, measures: [measure])
            }
            chart.setCustomSystemSpacingScale(ChartCustomSystemSpacing.scaleRange.lowerBound)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 1))
            let before = chart
            var page = layout(chart)
            let paper = try XCTUnwrap(page.pages.first)
            let rows = page.systems.indices.filter { paper.systemIDs.contains(page.systems[$0].id) }
            let previousRow = try XCTUnwrap(rows.first)
            let targetRow = try XCTUnwrap(rows.dropFirst().first,
                "The fixture needs two real compact rows on the same paper")
            let previousBottom = try XCTUnwrap(page.systems[previousRow].measures.map(\.staffFrame.maxY).max())
            let target = try XCTUnwrap(page.systems[targetRow].measures.first)
            let staffTop = target.staffFrame.minY
            let midpoint = (previousBottom + staffTop) / 2
            let baseline = try XCTUnwrap(page.systems[targetRow].measureNumberLabels?.first {
                $0.measureID == target.sourceMeasureID
            }, "The untouched compact row must have a real prepared target label")
            XCTAssertEqual(baseline.frame.minX, target.leadingBarlineX + 4, accuracy: 0.01)
            XCTAssertEqual(baseline.frame.maxY, staffTop - 3, accuracy: 0.01,
                "The number belongs immediately above its actual staff/barline, including in Rhythm")
            XCTAssertGreaterThanOrEqual(baseline.frame.midY, midpoint - 0.01)
            let anchoredFrame = CGRect(x: target.leadingBarlineX + 4,
                y: staffTop - baseline.frame.height - 3,
                width: baseline.frame.width, height: baseline.frame.height)
            // An authored annotation now occupies the staff-anchored number
            // position. Clear space above the whole chord band is not a new
            // home for that number: overlap must not move or suppress it.
            page.systems[previousRow].roadmapText = "Previous row annotation"
            page.systems[previousRow].roadmapTextFrame = anchoredFrame.insetBy(dx: -1, dy: -1)
            let geometry = withoutNumbers(page)
            let prepared = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            let surviving = try XCTUnwrap(prepared.systems[targetRow].measureNumberLabels?.first(where: {
                $0.measureID == target.sourceMeasureID
            }), "A crowded compact-row label remains present at its staff anchor")
            XCTAssertEqual(surviving, baseline)
            XCTAssertEqual(surviving.frame.minX, target.leadingBarlineX + 4, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(surviving.frame.midY, midpoint - 0.01,
                "The label cannot move into the previous row's side of the shared lane")
            XCTAssertEqual(surviving.frame.maxY, staffTop - 3, accuracy: 0.01,
                "A number cannot escape above or below its fixed staff/barline anchor")
            XCTAssertEqual(withoutNumbers(prepared), geometry)
            XCTAssertEqual(chart, before)
        }
    }

    private func assertSameGeometry(_ first: LeadSheetPageLayout, _ second: LeadSheetPageLayout,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(first.header, second.header, file: file, line: line)
        XCTAssertEqual(first.pageBounds, second.pageBounds, file: file, line: line)
        XCTAssertEqual(first.pages.map(\.frame), second.pages.map(\.frame), file: file, line: line)
        XCTAssertEqual(first.systems.map(\.frame), second.systems.map(\.frame), file: file, line: line)
        let a = first.systems.flatMap(\.measures)
        let b = second.systems.flatMap(\.measures)
        XCTAssertEqual(a.map(\.sourceMeasureID), b.map(\.sourceMeasureID), file: file, line: line)
        XCTAssertEqual(a.map(\.frame), b.map(\.frame), file: file, line: line)
        XCTAssertEqual(a.map(\.staffFrame), b.map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.chordBandFrame), b.map(\.chordBandFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.writableFrame), b.map(\.writableFrame), file: file, line: line)
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
    }

    private func withoutNumbers(_ page: LeadSheetPageLayout) -> LeadSheetPageLayout {
        var result = page
        for index in result.systems.indices { result.systems[index].measureNumberLabels = nil }
        return result
    }
}
