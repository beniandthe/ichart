#if canImport(UIKit)
import UIKit
import XCTest
@testable import iChart

final class MeasureLayoutActionGuidanceTests: XCTestCase {
    @MainActor
    func testUIFixtureFirstRowTapFallsInsideAnInteriorMeasureInBothStyles() throws {
        let pageSize = CGSize(width: 932, height: 1_100)
        XCTAssertEqual(LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth, pageSize.width)
        XCTAssertEqual(LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight, pageSize.height)
        var details: [String] = []
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = Chart.blank(title: style == .simpleChordSheet
                ? "Simple Sheet UI Fixture" : "Rhythm Section UI Fixture",
                key: .eFlatMajor, measureCount: 8, layoutStyle: style)
            let cache = EditorCanvasGeometryCache()
            let actualHeight = cache.canvasHeight(for: chart, pageSize: pageSize)
            let documentSize = CGSize(width: pageSize.width, height: actualHeight)
            let layout = cache.pageLayout(for: chart, pageSize: documentSize)
            XCTAssertEqual(layout.pages.count, 1)
            XCTAssertEqual(layout.systems.count, style == .simpleChordSheet ? 1 : 2)
            // The external UI driver cannot import this app-internal cache.
            // Bind its fixed blank-fixture formula to the actual source result.
            let fixtureHeight = max(pageSize.height, 1_200,
                CGFloat(layout.systems.count) * 168 + 320)
            XCTAssertEqual(actualHeight, fixtureHeight)
            let firstSystem = try XCTUnwrap(layout.systems.first)
            for size in [CGSize(width: 340, height: 600), CGSize(width: 900, height: 1_000)] {
                let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    .flatMap(\.windows).first { $0.isKeyWindow }
                let window = UIWindow(frame: CGRect(origin: .zero, size: size))
                let controller = UIViewController()
                window.rootViewController = controller
                let document = UIView()
                let viewport = LeadSheetDocumentViewport(documentView: document)
                controller.view.addSubview(viewport)
                window.makeKeyAndVisible()
                defer {
                    window.isHidden = true
                    window.rootViewController = nil
                    previous?.makeKey()
                }
                viewport.frame = CGRect(origin: .zero, size: size)
                viewport.update(documentID: chart.id, documentSize: documentSize, interactionMode: .browse)
                viewport.layoutIfNeeded()
                let scale = size.width / pageSize.width
                XCTAssertEqual(viewport.zoomScale, scale, accuracy: 0.0001)
                let logicalPixel = 1 / window.screen.scale / scale
                var selection = RenderedEditSelectionState()
                for fraction in [CGFloat(0.47), CGFloat(0.18)] {
                    let logical = CGPoint(x: pageSize.width * fraction, y: 225)
                    let measure = try XCTUnwrap(firstSystem.measures.first {
                        $0.sourceMeasureID != nil && $0.writableFrame.contains(logical)
                    }, "The source-layout point must be inside first-row writable content in \(style)")
                    let expectedID = try XCTUnwrap(measure.sourceMeasureID)
                    let expectedMeasure = try XCTUnwrap(chart.measure(id: expectedID))
                    if fraction == 0.18 {
                        XCTAssertEqual(expectedID, chart.measures[0].id,
                            "The earlier repeat target remains the first actual measure")
                    }
                    let point = CGPoint(x: size.width * fraction,
                        y: max(0, (size.height - fixtureHeight * scale) / 2) + logical.y * scale)
                    let converted = document.convert(point, from: window)
                    XCTAssertEqual(converted.x, logical.x, accuracy: logicalPixel)
                    XCTAssertEqual(converted.y, logical.y, accuracy: logicalPixel)
                    let context = RenderedEditContext(pageLayout: layout, layoutStyle: style,
                        selection: selection, screenPointsPerDisplayedPoint: scale,
                        allowsUnselectedChordMove: true, allowsSelectedMeasureMove: true)
                    let hit = try XCTUnwrap(RenderedEditRouter().tapTarget(at: converted, in: context))
                    XCTAssertEqual(hit.objectID, .measure(expectedID))
                    XCTAssertEqual(hit.action, .select)
                    if fraction == 0.47 {
                        XCTAssertTrue(measure.writableFrame.contains(converted))
                        XCTAssertGreaterThan(expectedMeasure.index, 1)
                    }
                    let oldPoint = CGPoint(x: point.x,
                        y: max(0, (size.height - pageSize.height * scale) / 2) + logical.y * scale)
                    let oldLogical = document.convert(oldPoint, from: window)
                    if size.width == 340 { XCTAssertEqual(oldLogical.y, 275, accuracy: logicalPixel) }
                    details.append("style=\(style) viewport=\(size) document=\(documentSize) "
                        + "frame=\(measure.frame) writable=\(measure.writableFrame) zoom=\(viewport.zoomScale) "
                        + "offset=\(viewport.contentOffset) inset=\(viewport.contentInset) logical=\(converted) "
                        + "correctedPoint=\(point) oldPoint=\(oldPoint) oldLogical=\(oldLogical) hit=\(hit.objectID)")
                    selection.select(hit.objectID)
                }
            }
        }
        let attachment = XCTAttachment(string: details.joined(separator: "\n"))
        attachment.name = "Public UI fixture first-row geometry and actual viewport-router mapping"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLayoutActionsNeedAnExplicitLiveMeasureRatherThanAnAuthoringFallback() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = Chart.blank(title: "Selection policy", measureCount: 2, layoutStyle: style)
            let id = try XCTUnwrap(chart.measures.first?.id)
            for mode in [EditorCanvasMode.browse, .measureEdit] {
                XCTAssertNil(MeasureLayoutSelectionPolicy.targetID(in: chart, mode: mode,
                    selectedMeasureID: nil, hasSelectedRenderedObject: false))
                XCTAssertNil(MeasureLayoutSelectionPolicy.targetID(in: chart, mode: mode,
                    selectedMeasureID: UUID(), hasSelectedRenderedObject: false))
                XCTAssertNil(MeasureLayoutSelectionPolicy.targetID(in: chart, mode: mode,
                    selectedMeasureID: id, hasSelectedRenderedObject: true))
                XCTAssertEqual(MeasureLayoutSelectionPolicy.targetID(in: chart, mode: mode,
                    selectedMeasureID: id, hasSelectedRenderedObject: false), id)
            }
            for mode in [EditorCanvasMode.chordEntry, .freeHand, .textEdit, .headerEntry,
                         .repeatEdit, .timeSignatureEdit, .rhythmicNotationEdit, .noteEdit] {
                XCTAssertNil(MeasureLayoutSelectionPolicy.targetID(in: chart, mode: mode,
                    selectedMeasureID: id, hasSelectedRenderedObject: false))
            }
            var removed = chart
            removed.systems.removeAll()
            XCTAssertNil(MeasureLayoutSelectionPolicy.targetID(in: removed, mode: .measureEdit,
                selectedMeasureID: id, hasSelectedRenderedObject: false))
        }
    }

    func testFixedActionsRejectMissingTargetsAndProtectFirstRowAndMergeBoundaries() throws {
        let pageSize = CGSize(width: 932, height: 1_100)
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Fixed action eligibility", key: .eFlatMajor,
                measureCount: 8, layoutStyle: style)
            let ids = chart.measures.map(\.id)
            XCTAssertTrue(chart.insertSystemBreak(before: ids[4]))
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
            let row = try XCTUnwrap(layout.systems.first)
            let rowIDs = row.measures.compactMap(\.sourceMeasureID)
            let first = try XCTUnwrap(rowIDs.first)
            let last = try XCTUnwrap(rowIDs.last)
            XCTAssertGreaterThan(rowIDs.count, 1)
            let original = chart

            for missing in [nil, UUID()] as [UUID?] {
                for action in MeasureLayoutAction.allCases {
                    let availability = MeasureLayoutActionGuidance.availability(for: action,
                        chart: chart, measureID: missing, pageLayout: layout)
                    XCTAssertFalse(availability.isEnabled,
                        "A permanent control must remain disabled without a live target")
                    XCTAssertEqual(availability.reason, "Select a measure first.")
                }
            }
            XCTAssertFalse(MeasureLayoutActionGuidance.availability(for: .startNewRow,
                chart: chart, measureID: first, pageLayout: layout).isEnabled)
            XCTAssertFalse(MeasureLayoutActionGuidance.availability(for: .joinRowAbove,
                chart: chart, measureID: first, pageLayout: layout).isEnabled)
            XCTAssertFalse(MeasureLayoutActionGuidance.availability(for: .mergeWithNext,
                chart: chart, measureID: last, pageLayout: layout).isEnabled,
                "The visible merge control cannot remove a row boundary")
            XCTAssertTrue(chart.canJoinMeasure(after: first))
            XCTAssertTrue(MeasureLayoutActionGuidance.availability(for: .mergeWithNext,
                chart: chart, measureID: first, pageLayout: layout).isEnabled,
                "An ordinary compatible divider is still eligible")
            XCTAssertEqual(chart, original)

            var protected = chart
            protected.systems[0].measures[0].barlineAfter = .double
            let protectedLayout = LeadSheetPageLayoutEngine.pageLayout(for: protected, pageSize: pageSize)
            let protectedBefore = protected
            let merge = MeasureLayoutActionGuidance.availability(for: .mergeWithNext,
                chart: protected, measureID: first, pageLayout: protectedLayout)
            XCTAssertFalse(merge.isEnabled)
            XCTAssertEqual(merge.reason, "Only an ordinary single barline can be removed by merging.")
            XCTAssertEqual(protected, protectedBefore)
        }
    }

    func testAvailabilityUsesOwningPredicatesInBothLayouts() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Layout actions", measureCount: 8, layoutStyle: style)
            let ids = chart.measures.map(\.id)
            XCTAssertTrue(chart.insertSystemBreak(before: ids[4]))
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1400))
            for id in ids {
                let newRow = MeasureLayoutActionGuidance.availability(for: .startNewRow, chart: chart, measureID: id, pageLayout: layout)
                XCTAssertEqual(newRow.isEnabled, chart.canInsertSystemBreak(before: id))
                let move = MeasureLayoutActionGuidance.availability(for: .moveToRowBelow, chart: chart, measureID: id, pageLayout: layout)
                let below = try? LeadSheetAdjacentRowMovePolicy.plan(for: id, direction: .below, in: layout, chart: chart).get()
                XCTAssertEqual(move.isEnabled, below != nil)
                let join = MeasureLayoutActionGuidance.availability(for: .joinRowAbove, chart: chart, measureID: id, pageLayout: layout)
                let above = try? LeadSheetAdjacentRowMovePolicy.plan(for: id, direction: .above, in: layout, chart: chart).get()
                XCTAssertEqual(join.isEnabled, above != nil)
                for action in MeasureLayoutAction.allCases {
                    let result = MeasureLayoutActionGuidance.availability(for: action, chart: chart, measureID: id, pageLayout: layout)
                    XCTAssertEqual(result.reason == nil, result.isEnabled)
                }
            }
            XCTAssertTrue(MeasureLayoutActionGuidance.availability(for: .moveToRowBelow, chart: chart, measureID: ids[1], pageLayout: layout).isEnabled)
            XCTAssertTrue(MeasureLayoutActionGuidance.availability(for: .joinRowAbove, chart: chart, measureID: ids[5], pageLayout: layout).isEnabled)
        }
    }

    func testMissingSelectionAndKeyBoundaryExplainNextStepWithoutMutation() throws {
        var chart = Chart.blank(title: "Layout reasons", measureCount: 8, layoutStyle: .rhythmSectionSheet)
        let id = chart.measures[4].id
        XCTAssertTrue(chart.setKeyChange(.fMajor, atStartOf: id))
        let original = chart
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1400))
        let empty = MeasureLayoutActionGuidance.availability(for: .joinRowAbove, chart: chart, measureID: nil, pageLayout: layout)
        XCTAssertEqual(empty.reason, "Select a measure first.")
        let key = MeasureLayoutActionGuidance.availability(for: .joinRowAbove, chart: chart, measureID: id, pageLayout: layout)
        XCTAssertFalse(key.isEnabled)
        XCTAssertEqual(key.reason, "Keep the row boundary at this key change.")
        XCTAssertEqual(chart, original)
    }

    func testNewRowKeepsOwningPredicateForEveryLayoutAndRejectsMissingTargets() {
        for style in ChartLayoutStyle.allCases {
            let chart = Chart.blank(title: "New row availability", measureCount: 8, layoutStyle: style)
            let original = chart
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1400))
            for measure in chart.measures {
                let result = MeasureLayoutActionGuidance.availability(for: .startNewRow,
                    chart: chart, measureID: measure.id, pageLayout: layout)
                XCTAssertEqual(result.isEnabled, chart.canInsertSystemBreak(before: measure.id))
                XCTAssertEqual(result.reason == nil, result.isEnabled)
            }
            for missingID in [nil, UUID()] as [UUID?] {
                let result = MeasureLayoutActionGuidance.availability(for: .startNewRow,
                    chart: chart, measureID: missingID, pageLayout: layout)
                XCTAssertFalse(result.isEnabled)
                XCTAssertEqual(result.reason, "Select a measure first.")
            }
            XCTAssertEqual(chart, original)
        }
    }
}
#endif
