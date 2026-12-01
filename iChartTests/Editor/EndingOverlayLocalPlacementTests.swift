#if canImport(UIKit)
import CoreGraphics
import UIKit
import XCTest
@testable import iChart

/// Reproduces a short second ending over measure 17 with notation around it
/// and unused paper below. Essential controls must belong to the ending,
/// rather than escaping to the first completely empty part of the page.
@MainActor
final class EndingOverlayLocalPlacementTests: XCTestCase {
    func testCrowdedMeasureSeventeenKeepsAllThreeControlsNearbyAtBothWidthsAndZooms() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width: CGFloat in [420, 900] {
                let fixture = try fixture(style: style, width: width, selectedIndex: 16)
                for scale: CGFloat in [0.5, 1, 2] {
                    let crowded = try locallyCrowded(fixture.layout, endingID: fixture.endingID, scale: scale)
                    try assertLocalControls(endingID: fixture.endingID, layout: crowded,
                        style: style, scale: scale)
                    XCTAssertEqual(fixture.chart, fixture.original)
                }
            }
        }
    }

    func testLastRowAndPageEdgesKeepNearbyIndependentTouchTargets() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width: CGFloat in [420, 900] {
                let fixture = try fixture(style: style, width: width, selectedIndex: 31)
                for scale: CGFloat in [0.5, 1, 2] {
                    try assertLocalControls(endingID: fixture.endingID, layout: fixture.layout,
                        style: style, scale: scale)
                }
            }
        }
    }

    func testMovingAndLengtheningPreviewRetainLocalDestinationControlsAndFrozenSource() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let fixture = try fixture(style: style, width: 900, selectedIndex: 16)
            let originalLayout = fixture.layout
            let ids = fixture.chart.measures.map(\.id)
            for action in [RenderedEditAction.move, .resizeTrailing] {
                var preview = fixture.chart
                let range = action == .move ? 24...24 : 16...25
                XCTAssertTrue(preview.updateEndingDetails(fixture.endingID,
                    startMeasureID: ids[range.lowerBound], endMeasureID: ids[range.upperBound],
                    displayText: "2.", endStyle: .closed))
                for scale: CGFloat in [0.5, 1, 2] {
                    let display = LeadSheetEndingEditOverlay.presentation(for: fixture.endingID,
                        chart: fixture.chart, pageLayout: fixture.layout, previewChart: preview,
                        screenPointsPerDisplayedPoint: scale,
                        dragFeedback: .init(action: action, range: range, sourceSystemIndex: 2))
                    XCTAssertTrue(display.isDragging)
                    XCTAssertFalse(display.controls.isEmpty)
                    XCTAssertEqual(display.controls.count, display.candidateSegments.count)
                    for control in display.controls {
                        assertNear(control.moveHandle, attachment: control.moveAttachment, scale: scale)
                        if let length = control.lengthenHandle, let attachment = control.lengthAttachment {
                            assertNear(length, attachment: attachment, scale: scale)
                            XCTAssertFalse(length.intersects(control.moveHandle))
                        }
                    }
                    XCTAssertEqual(fixture.layout, originalLayout,
                        "Preview controls must not rewrite source notation or its frozen hit geometry")
                    XCTAssertEqual(fixture.chart, fixture.original)
                }
            }
        }
    }

    private func assertLocalControls(endingID: UUID, layout: LeadSheetPageLayout,
        style: ChartLayoutStyle, scale: CGFloat, file: StaticString = #filePath, line: UInt = #line) throws {
        let controls = LeadSheetEndingEditOverlay.controlFrames(for: endingID, in: layout,
            screenPointsPerDisplayedPoint: scale)
        XCTAssertEqual(controls.count, 1, file: file, line: line)
        let control = try XCTUnwrap(controls.first)
        let length = try XCTUnwrap(control.lengthenHandle)
        var selection = RenderedEditSelectionState()
        selection.select(.endingSpan(endingID))
        let context = RenderedEditContext(pageLayout: layout, layoutStyle: style,
            selection: selection, screenPointsPerDisplayedPoint: scale)
        let height = try XCTUnwrap(LeadSheetAnnotationPositionEditOverlay.handles(for: context).first,
            "Missing third control: style=\(style.rawValue), pageWidth=\(layout.pageBounds.width), scale=\(scale), ending=\(control.segmentFrame), move=\(control.moveHandle), length=\(length), paper=\(control.paperFrame)")
        let frames = [control.moveHandle, length, height.frame]
        for frame in frames {
            XCTAssertTrue(control.paperFrame.contains(frame), file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.width * scale, 44 - 0.01, file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.height * scale, 44 - 0.01, file: file, line: line)
        }
        for (index, frame) in frames.enumerated() {
            for other in frames.dropFirst(index + 1) {
                XCTAssertFalse(frame.intersects(other), "Essential ending controls cannot cover one another",
                    file: file, line: line)
            }
        }
        assertNear(control.moveHandle, attachment: control.moveAttachment, scale: scale, file: file, line: line)
        assertNear(length, attachment: try XCTUnwrap(control.lengthAttachment), scale: scale, file: file, line: line)
        assertNear(height.frame, attachment: CGPoint(x: height.annotationFrame.maxX, y: height.annotationFrame.midY),
            scale: scale, file: file, line: line)
        let router = RenderedEditRouter()
        for (frame, action) in [(control.moveHandle, RenderedEditAction.move), (length, .resizeTrailing)] {
            let point = CGPoint(x: frame.midX, y: frame.midY)
            XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action, file: file, line: line)
            XCTAssertEqual(router.dragTarget(at: point, in: context)?.frame, frame, file: file, line: line)
            XCTAssertEqual(router.tapTarget(at: point, in: context)?.objectID, .endingSpan(endingID), file: file, line: line)
        }
        let handle = LeadSheetAnnotationPositionHandleView()
        handle.updateFrame(height.frame, scale: scale, modelOffset: 0)
        XCTAssertEqual(handle.accessibilityIdentifier, "annotation.move-up-or-down")
        // UIView stores center/bounds and reconstructs its frame, which can
        // change the least significant bits of a fractional CGRect origin.
        XCTAssertEqual(handle.frame.minX, height.frame.minX, accuracy: 0.000001)
        XCTAssertEqual(handle.frame.minY, height.frame.minY, accuracy: 0.000001)
        XCTAssertEqual(handle.frame.width, height.frame.width, accuracy: 0.000001)
        XCTAssertEqual(handle.frame.height, height.frame.height, accuracy: 0.000001)
        var adjustments: [CGFloat] = []
        handle.adjustment = { adjustments.append($0) }
        handle.accessibilityIncrement()
        handle.accessibilityDecrement()
        XCTAssertEqual(adjustments, [-8, 8], "The existing adjustment action must remain reachable")
    }

    private func assertNear(_ frame: CGRect, attachment: CGPoint, scale: CGFloat,
        file: StaticString = #filePath, line: UInt = #line) {
        let nearest = CGPoint(x: min(max(attachment.x, frame.minX), frame.maxX),
            y: min(max(attachment.y, frame.minY), frame.maxY))
        let leader = hypot(nearest.x - attachment.x, nearest.y - attachment.y) * scale
        XCTAssertLessThanOrEqual(leader, 80.001,
            "An ending control must stay with its annotation, not jump to distant blank paper", file: file, line: line)
    }

    private func locallyCrowded(_ source: LeadSheetPageLayout, endingID: UUID,
        scale: CGFloat) throws -> LeadSheetPageLayout {
        var layout = source
        let index = try XCTUnwrap(layout.systems.firstIndex { $0.endingLayouts.contains { $0.roadmapObjectID == endingID } })
        let ending = try XCTUnwrap(layout.systems[index].endingLayouts.first { $0.roadmapObjectID == endingID })
        let paper = layout.paperFrame(for: layout.systems[index])
        // Deterministic occupied local band: source music/fonts can change,
        // but completely blank remote paper must never outrank the owner.
        layout.systems[index].roadmapTextFrame = CGRect(x: paper.minX,
            y: ending.frame.midY - 220 / scale, width: paper.width, height: 440 / scale)
        return layout
    }

    private func fixture(style: ChartLayoutStyle, width: CGFloat, selectedIndex: Int) throws -> Fixture {
        var chart = Chart.blank(title: "Ending locality regression", measureCount: 32, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        let measures = chart.measures
        chart.systems = stride(from: 0, to: measures.count, by: 8).enumerated().map { row, start in
            ChartSystem(id: UUID(), index: row, spacingMode: .automatic, lineBreakRule: .forced,
                measures: Array(measures[start..<start + 8]))
        }
        XCTAssertTrue(chart.adoptPaperMeasureLayout(chart.systems.map { system in
            Dictionary(uniqueKeysWithValues: system.measures.enumerated().map { index, measure in
                (measure.id, Double(index) / 8...Double(index + 1) / 8)
            })
        }))
        let ids = chart.measures.map(\.id)
        for (index, id) in ids.enumerated() {
            let text = ["D", "G7", "D", "A", "G", "Bm7", "A7", "D"][index % 8]
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text), rawInput: text,
                to: id, atFraction: 0))
        }
        XCTAssertNotNil(chart.addEndingSpan(.ending1, startMeasureID: ids[15], endMeasureID: ids[15],
            displayText: "1.", endStyle: .closed))
        let endingID = try XCTUnwrap(chart.addEndingSpan(.ending2,
            startMeasureID: ids[selectedIndex], endMeasureID: ids[selectedIndex], displayText: "2.", endStyle: .closed))
        XCTAssertNotNil(chart.addCueText("No repeat on\n2nd/3rd verse", anchorMeasureID: ids[0], position: .above))
        XCTAssertNotNil(chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: ids[14]))
        XCTAssertNotNil(chart.addPointRoadmapMarker(.dc, anchorMeasureID: ids[23]))
        XCTAssertNotNil(chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: ids[24]))
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: width, height: 1_400))
        return Fixture(chart: chart, original: chart, layout: layout, endingID: endingID)
    }

    private struct Fixture {
        let chart: Chart
        let original: Chart
        let layout: LeadSheetPageLayout
        let endingID: UUID
    }
}
#endif
