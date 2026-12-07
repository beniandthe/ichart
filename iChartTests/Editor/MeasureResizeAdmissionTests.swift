#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class MeasureResizeAdmissionTests: XCTestCase {
    func testTouchDownOnGripRetainsResizeAfterPencilLeavesGripBeforePanBegins() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let original = try fixture(style: style, paper: paper)
                let host = mount(original)
                defer { host.close() }
                let id = original.measures[0].id
                host.canvas.selectedMeasureID = id
                let measure = try selectedMeasure(id, in: host.canvas)
                let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
                let start = CGPoint(x: grip.midX, y: grip.midY)
                let installedPan = try measurePan(in: host.canvas)
                XCTAssertTrue(try receives(installedPan, at: start, in: host.canvas))
                XCTAssertTrue(host.canvas.gestureRecognizerShouldBegin(installedPan),
                    "The installed delegate must use the grip captured at touch-down")

                let movement: CGFloat = 40
                let current = CGPoint(x: start.x + movement, y: start.y)
                XCTAssertFalse(grip.insetBy(dx: -12, dy: -10).contains(current),
                    "The Pencil must leave the padded grip before recognition begins")
                var writes = [Chart]()
                host.canvas.onChartChanged = { writes.append($0) }
                let event = MeasureResizePanFixture(point: current, coordinateView: host.canvas)
                // UIKit may reset translation as the pan begins. The contact
                // origin still accounts for the movement before recognition.
                send(event, to: host.canvas)
                let overlay = try XCTUnwrap(host.canvas.layer.sublayers?.first {
                    $0.name == "measureResize.preview"
                })
                XCTAssertTrue(writes.isEmpty)
                event.simulatedState = .changed
                send(event, to: host.canvas)
                XCTAssertTrue(writes.isEmpty)
                event.simulatedState = .ended
                send(event, to: host.canvas)

                XCTAssertEqual(writes.count, 1, "One completed resize must publish one chart")
                XCTAssertNil(overlay.superlayer)
                XCTAssertGreaterThan(try selectedMeasure(id, in: host.canvas).frame.width, measure.frame.width)
                XCTAssertEqual(host.canvas.chart.measures.map(\.id), original.measures.map(\.id))
                for source in original.measures {
                    XCTAssertEqual(host.canvas.chart.measure(id: source.id)?.chordEvents, source.chordEvents)
                }
                let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                    from: ChartPersistenceCoders.encoder.encode(host.canvas.chart))
                XCTAssertEqual(reopened, host.canvas.chart)
            }
        }
    }

    func testTouchStartingOutsideGripCannotBecomeResizeByCrossingGrip() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let original = try fixture(style: style, paper: paper)
                let host = mount(original)
                defer { host.close() }
                let id = original.measures[0].id
                host.canvas.selectedMeasureID = id
                let measure = try selectedMeasure(id, in: host.canvas)
                let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
                let start = CGPoint(x: measure.frame.midX, y: measure.staffFrame.midY)
                XCTAssertFalse(grip.insetBy(dx: -12, dy: -10).contains(start))
                let installedPan = try measurePan(in: host.canvas)
                XCTAssertFalse(try receives(installedPan, at: start, in: host.canvas),
                    "A measure resize must own its grip from the initial contact")
                var writes = 0
                host.canvas.onChartChanged = { _ in writes += 1 }
                let event = MeasureResizePanFixture(point: CGPoint(x: grip.midX, y: grip.midY),
                    coordinateView: host.canvas)
                send(event, to: host.canvas)
                XCTAssertFalse(host.canvas.layer.sublayers?.contains {
                    $0.name == "measureResize.preview"
                } ?? false)
                event.point.x += 30
                event.movement.x = 30
                event.simulatedState = .ended
                send(event, to: host.canvas)
                XCTAssertEqual(writes, 0)
                XCTAssertEqual(host.canvas.chart, original)
            }
        }
    }

    func testPendingAdmissionIsCancelledByGestureModeAndGeometryChanges() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                for change in ["cancel", "mode", "meter", "neighbor", "bounds", "suspension"] {
                    let original = try fixture(style: style, paper: paper)
                    let host = mount(original)
                    defer { host.close() }
                    let id = original.measures[0].id
                    host.canvas.selectedMeasureID = id
                    let measure = try selectedMeasure(id, in: host.canvas)
                    let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
                    let start = CGPoint(x: grip.midX, y: grip.midY)
                    let installedPan = try measurePan(in: host.canvas)
                    XCTAssertTrue(try receives(installedPan, at: start, in: host.canvas))
                    switch change {
                    case "cancel":
                        let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
                        event.simulatedState = .cancelled
                        send(event, to: host.canvas)
                    case "mode":
                        host.canvas.interactionMode = .measureEdit
                    case "meter":
                        var updated = host.canvas.chart
                        updated.defaultMeter = Meter(numerator: 3, denominator: 4)
                        host.canvas.chart = updated
                    case "neighbor":
                        var updated = host.canvas.chart
                        XCTAssertTrue(updated.deleteMeasure(id: original.measures[1].id))
                        host.canvas.chart = updated
                    case "bounds":
                        host.canvas.bounds.size.width += 80
                        host.canvas.setNeedsLayout()
                        host.canvas.layoutIfNeeded()
                    default:
                        host.canvas.isInteractionSuspended = true
                        host.canvas.isInteractionSuspended = false
                    }
                    let expected = host.canvas.chart
                    let currentMeasure = try selectedMeasure(id, in: host.canvas)
                    let currentGrip = LeadSheetMeasureResizeGeometry.handleFrames(for: currentMeasure).right
                    let event = MeasureResizePanFixture(point: CGPoint(x: currentGrip.midX, y: currentGrip.midY),
                        coordinateView: host.canvas)
                    var writes = 0
                    host.canvas.onChartChanged = { _ in writes += 1 }
                    send(event, to: host.canvas)
                    XCTAssertFalse(host.canvas.layer.sublayers?.contains {
                        $0.name == "measureResize.preview"
                    } ?? false, "A cancelled pending admission cannot re-hit a grip: \(change)")
                    event.simulatedState = .ended
                    event.point.x += 12
                    event.movement.x = 12
                    send(event, to: host.canvas)
                    XCTAssertEqual(writes, 0, change)
                    XCTAssertEqual(host.canvas.chart, expected, change)
                }
            }
        }
    }

    func testCancelledActiveResizeDoesNotWriteOrLeaveReusableAdmission() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let original = try fixture(style: style, paper: paper)
                let host = mount(original)
                defer { host.close() }
                let id = original.measures[0].id
                host.canvas.selectedMeasureID = id
                let measure = try selectedMeasure(id, in: host.canvas)
                let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
                let start = CGPoint(x: grip.midX, y: grip.midY)
                let installedPan = try measurePan(in: host.canvas)
                XCTAssertTrue(try receives(installedPan, at: start, in: host.canvas))
                let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
                var writes = 0
                host.canvas.onChartChanged = { _ in writes += 1 }
                send(event, to: host.canvas)
                let overlay = try XCTUnwrap(host.canvas.layer.sublayers?.first {
                    $0.name == "measureResize.preview"
                })
                event.point.x += 12
                event.movement.x = 12
                event.simulatedState = .changed
                send(event, to: host.canvas)
                event.simulatedState = .cancelled
                send(event, to: host.canvas)
                XCTAssertNil(overlay.superlayer)
                event.simulatedState = .ended
                send(event, to: host.canvas)
                XCTAssertEqual(writes, 0)
                XCTAssertEqual(host.canvas.chart, original)
                XCTAssertFalse(host.canvas.gestureRecognizerShouldBegin(installedPan),
                    "Cancellation must consume the touch admission")
            }
        }
    }

    func testSecondPageResizeRetainsCanvasCoordinatesInZoomedDocumentViewport() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                for zoomFactor: CGFloat in [0.25, 1] {
                    let original = try fixture(style: style, paper: paper, secondPage: true)
                    let host = mount(original, inViewport: true)
                    defer { host.close() }
                    let viewport = try XCTUnwrap(host.viewport)
                    viewport.setZoomScale(viewport.fitWidthScale * zoomFactor, animated: false)
                    viewport.layoutIfNeeded()
                    let id = original.measures[3].id
                    host.canvas.selectedMeasureID = id
                    let page = LeadSheetPageLayoutEngine.pageLayout(for: original,
                        pageSize: host.canvas.bounds.size)
                    let row = try XCTUnwrap(page.systems.first {
                        $0.measures.contains { $0.sourceMeasureID == id }
                    })
                    XCTAssertGreaterThan(page.paperFrame(for: row).minY, page.paperFrame.minY,
                        "The admitted grip must belong to a later paper page")
                    let measure = try selectedMeasure(id, in: host.canvas)
                    let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
                    let start = CGPoint(x: grip.midX, y: grip.midY)
                    viewport.setContentOffset(CGPoint(x: 0,
                        y: max(0, start.y * viewport.zoomScale - viewport.bounds.height / 2)), animated: false)
                    let windowPoint = host.canvas.convert(start, to: host.window)
                    XCTAssertTrue(host.window.bounds.contains(windowPoint),
                        "The later-page control must be visible through the viewport")
                    let installedPan = try measurePan(in: host.canvas)
                    XCTAssertTrue(try receives(installedPan, at: start, in: host.canvas))
                    XCTAssertTrue(host.canvas.gestureRecognizerShouldBegin(installedPan))
                    let event = MeasureResizePanFixture(point: CGPoint(x: start.x + 32, y: start.y),
                        coordinateView: host.canvas)
                    var writes = 0
                    host.canvas.onChartChanged = { _ in writes += 1 }
                    send(event, to: host.canvas)
                    event.simulatedState = .changed
                    send(event, to: host.canvas)
                    event.simulatedState = .ended
                    send(event, to: host.canvas)
                    XCTAssertEqual(writes, 1)
                    XCTAssertGreaterThan(try selectedMeasure(id, in: host.canvas).frame.width, measure.frame.width)
                    XCTAssertEqual(host.canvas.chart.measures.map(\.id), original.measures.map(\.id))
                    let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                        from: ChartPersistenceCoders.encoder.encode(host.canvas.chart))
                    XCTAssertEqual(reopened, host.canvas.chart)
                }
            }
        }
    }

    func testStationaryGripContactDoesNotWriteInEitherLayout() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let original = try fixture(style: style, paper: paper)
                let host = mount(original)
                defer { host.close() }
                let id = original.measures[0].id
                host.canvas.selectedMeasureID = id
                let measure = try selectedMeasure(id, in: host.canvas)
                let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
                let start = CGPoint(x: grip.midX, y: grip.midY)
                XCTAssertTrue(try receives(measurePan(in: host.canvas), at: start, in: host.canvas))
                let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
                var writes = 0
                host.canvas.onChartChanged = { _ in writes += 1 }
                send(event, to: host.canvas)
                event.simulatedState = .ended
                send(event, to: host.canvas)
                XCTAssertEqual(writes, 0)
                XCTAssertEqual(host.canvas.chart, original)
                XCTAssertFalse(host.canvas.layer.sublayers?.contains {
                    $0.name == "measureResize.preview"
                } ?? false)
            }
        }
    }

    func testWideLegacyTerminalDoesNotJumpOrWriteWhenPencilMotionIsBlocked() throws {
        for edge in [ActiveMeasureResizeDrag.Edge.left, .right] {
            for distance: CGFloat in [0, 40] {
                var original = Chart.blank(title: "Wide automatic Rhythm row", measureCount: 1,
                    layoutStyle: .rhythmSectionSheet)
                original.hasCompletedInitialSetup = true
                original.systems[0].measures[0].authoringState = .committed
                let id = original.measures[0].id
                XCTAssertNil(original.measures[0].manualLayoutWidth)
                XCTAssertFalse(original.usesPaperMeasureLayout)
                let host = mount(original, documentWidth: 1_376)
                defer { host.close() }
                host.canvas.selectedMeasureID = id
                let measure = try selectedMeasure(id, in: host.canvas)
                XCTAssertGreaterThan(measure.frame.width, Measure.maximumManualLayoutWidth,
                    "The supported wide viewport must produce an automatic body above the stored width maximum")
                let handles = LeadSheetMeasureResizeGeometry.handleFrames(for: measure)
                let handle = edge == .left ? handles.left : handles.right
                let start = CGPoint(x: handle.midX, y: handle.midY)
                let installedPan = try measurePan(in: host.canvas)
                let admitted = try receives(installedPan, at: start, in: host.canvas)
                XCTAssertEqual(admitted, edge == .right,
                    "The leading edge of a legacy row has no preceding measure to resize")
                var writes = 0
                host.canvas.onChartChanged = { _ in writes += 1 }
                let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
                send(event, to: host.canvas)
                if edge == .left {
                    XCTAssertFalse(host.canvas.gestureRecognizerShouldBegin(installedPan))
                    XCTAssertFalse(host.canvas.layer.sublayers?.contains {
                        $0.name == "measureResize.preview"
                    } ?? false)
                    event.point.x -= distance
                    event.simulatedState = .ended
                    send(event, to: host.canvas)
                    XCTAssertEqual(writes, 0)
                    XCTAssertEqual(host.canvas.chart, original)
                    continue
                }
                let overlay = try XCTUnwrap(host.canvas.layer.sublayers?.first {
                    $0.name == "measureResize.preview"
                })
                let grips = Array(try XCTUnwrap(overlay.sublayers).suffix(2))
                XCTAssertEqual(grips.count, 2)
                let activeGrip = grips[edge == .left ? 0 : 1]
                XCTAssertEqual(activeGrip.frame.midX, handle.midX, accuracy: 0.000_001,
                    "Touching an oversized automatic body must preserve its displayed baseline")
                let delta = edge == .left ? -distance : distance
                event.point.x += delta
                event.movement.x = delta
                event.simulatedState = .changed
                send(event, to: host.canvas)
                XCTAssertEqual(activeGrip.frame.midX, handle.midX, accuracy: 0.000_001)
                event.simulatedState = .ended
                send(event, to: host.canvas)
                XCTAssertEqual(writes, 0, "A blocked edge must not save a hidden width normalization")
                XCTAssertEqual(host.canvas.chart, original)
                XCTAssertNil(overlay.superlayer)
                XCTAssertEqual(try selectedMeasure(id, in: host.canvas).frame, measure.frame)
            }
        }
    }

    func testOversizedLegacyTerminalInwardResizeCommitsItsDisplayedPreview() throws {
        var original = Chart.blank(title: "Wide automatic Rhythm row", measureCount: 1,
            layoutStyle: .rhythmSectionSheet)
        original.hasCompletedInitialSetup = true
        original.systems[0].measures[0].authoringState = .committed
        try assertInwardPreviewCommitParity(original, documentWidth: 1_376, edge: .right,
            requiresOversizedBody: true)
    }

    func testLegacyLeadingEdgeRefusesResizeWhileSharedLeftEdgeRemainsEditable() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let original = try fixture(style: style, paper: false)
            let host = mount(original)
            defer { host.close() }
            let installedPan = try measurePan(in: host.canvas)
            let leadingID = original.measures[0].id
            host.canvas.selectedMeasureID = leadingID
            let leading = try selectedMeasure(leadingID, in: host.canvas)
            let leadingGrip = LeadSheetMeasureResizeGeometry.handleFrames(for: leading).left
            let leadingStart = CGPoint(x: leadingGrip.midX, y: leadingGrip.midY)
            XCTAssertFalse(try receives(installedPan, at: leadingStart, in: host.canvas),
                "A legacy row's fixed leading edge must not offer an unpersistable position edit")
            XCTAssertFalse(host.canvas.gestureRecognizerShouldBegin(installedPan))
            var writes = 0
            host.canvas.onChartChanged = { _ in writes += 1 }
            let rejected = MeasureResizePanFixture(point: leadingStart, coordinateView: host.canvas)
            send(rejected, to: host.canvas)
            rejected.point.x += 40
            rejected.simulatedState = .ended
            send(rejected, to: host.canvas)
            XCTAssertEqual(writes, 0)
            XCTAssertEqual(host.canvas.chart, original)
            XCTAssertFalse(host.canvas.layer.sublayers?.contains { $0.name == "measureResize.preview" } ?? false)

            let sharedID = original.measures[1].id
            host.canvas.selectedMeasureID = sharedID
            let shared = try selectedMeasure(sharedID, in: host.canvas)
            let sharedGrip = LeadSheetMeasureResizeGeometry.handleFrames(for: shared).left
            let sharedStart = CGPoint(x: sharedGrip.midX, y: sharedGrip.midY)
            XCTAssertTrue(try receives(installedPan, at: sharedStart, in: host.canvas))
            XCTAssertTrue(host.canvas.gestureRecognizerShouldBegin(installedPan))
            let accepted = MeasureResizePanFixture(point: sharedStart, coordinateView: host.canvas)
            send(accepted, to: host.canvas)
            let overlay = try XCTUnwrap(host.canvas.layer.sublayers?.first { $0.name == "measureResize.preview" })
            let grips = Array(try XCTUnwrap(overlay.sublayers).suffix(2))
            XCTAssertEqual(grips.count, 2)
            accepted.point.x += 20
            accepted.simulatedState = .changed
            send(accepted, to: host.canvas)
            let previewLeft = grips[0].frame.midX
            let previewRight = grips[1].frame.midX
            XCTAssertEqual(previewLeft, shared.frame.minX + 20, accuracy: 0.1)
            accepted.simulatedState = .ended
            send(accepted, to: host.canvas)
            XCTAssertEqual(writes, 1)
            XCTAssertFalse(host.canvas.chart.usesPaperMeasureLayout,
                "A representable shared-boundary edit must retain ordinary legacy layout")
            let committed = try selectedMeasure(sharedID, in: host.canvas)
            XCTAssertLessThan(committed.frame.width, shared.frame.width)
            XCTAssertEqual(committed.frame.minX, previewLeft, accuracy: 0.1)
            XCTAssertEqual(committed.frame.maxX, previewRight, accuracy: 0.1)
            XCTAssertEqual(host.canvas.chart.measures.map(\.id), original.measures.map(\.id))
            XCTAssertNil(overlay.superlayer)
        }
    }

    func testOversizedCommittedResizePreservesFreshEchoOtherRowsAndOpenMeasure() throws {
        var original = Chart.blank(title: "Wide legacy conversion integrity", measureCount: 3,
            layoutStyle: .rhythmSectionSheet)
        original.hasCompletedInitialSetup = true
        let ids = original.measures.map(\.id)
        for index in 0..<2 {
            let text = ["C7", "F7"][index]
            XCTAssertNotNil(original.appendRecognizedChordEvent(try ChordSymbolParser.parse(text),
                rawInput: text, to: ids[index], atFraction: 0,
                sourceInkData: sourceDrawing(seed: UInt32(710 + index)).dataRepresentation()))
        }
        var sources = original.measures
        sources[0].authoringState = .committed
        sources[1].authoringState = .committed
        sources[2].authoringState = .open
        original.systems = sources.enumerated().map { index, measure in
            ChartSystem(id: index == 0 ? original.systems[0].id : UUID(), index: index,
                spacingMode: .automatic, lineBreakRule: index == 0 ? .automatic : .forced,
                measures: [measure])
        }
        let pageSize = CGSize(width: 1_376, height: 1_400)
        let sourcePage = LeadSheetPageLayoutEngine.pageLayout(for: original, pageSize: pageSize)
        XCTAssertTrue(original.setPageHandwrittenNotationDrawing(sourceDrawing(seed: 720).dataRepresentation(),
            coordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: sourcePage,
                relativeTo: LeadSheetActiveInkScope.pageWritingFrame(for: sourcePage))))
        let host = mount(original, documentWidth: pageSize.width)
        defer { host.close() }
        let id = ids[1]
        host.canvas.selectedMeasureID = id
        let before = try ids.map { try selectedMeasure($0, in: host.canvas).frame }
        XCTAssertTrue(before.allSatisfy { $0.width > Measure.maximumManualLayoutWidth },
            "Each forced singleton must retain its genuinely oversized automatic body")
        let measure = try selectedMeasure(id, in: host.canvas)
        let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
        let start = CGPoint(x: grip.midX, y: grip.midY)
        XCTAssertTrue(try receives(measurePan(in: host.canvas), at: start, in: host.canvas))
        var writes = 0
        host.canvas.onChartChanged = { _ in writes += 1 }
        let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
        send(event, to: host.canvas)
        let overlay = try XCTUnwrap(host.canvas.layer.sublayers?.first { $0.name == "measureResize.preview" })
        XCTAssertEqual(host.canvas.chart, original, "Capturing a conversion must not publish it")

        var freshEcho = original
        XCTAssertTrue(freshEcho.setPageHandwrittenHeaderDrawing(sourceDrawing(seed: 721).dataRepresentation(),
            coordinateSpace: PersistentInkCoordinateSpace(size: sourcePage.header.handwrittenFrame.size)))
        freshEcho.updatedAt = .now
        host.canvas.chart = freshEcho
        XCTAssertTrue(overlay.superlayer === host.canvas.layer,
            "A header-ink and timestamp echo must retain the active resize")
        event.point.x -= 40
        event.simulatedState = .changed
        send(event, to: host.canvas)
        let grips = Array(try XCTUnwrap(overlay.sublayers).suffix(2))
        XCTAssertEqual(grips.count, 2)
        let previewRight = grips[1].frame.midX
        XCTAssertEqual(previewRight, measure.frame.maxX - 40, accuracy: 0.1)
        XCTAssertEqual(writes, 0)
        XCTAssertEqual(host.canvas.chart, freshEcho, "Preview must leave the latest saved chart untouched")
        event.simulatedState = .ended
        send(event, to: host.canvas)

        let saved = host.canvas.chart
        XCTAssertEqual(writes, 1)
        XCTAssertTrue(saved.usesPaperMeasureLayout)
        XCTAssertEqual(saved.measures.map(\.id), ids)
        XCTAssertEqual(saved.measures.count, original.measures.count)
        XCTAssertEqual(saved.pageHandwrittenHeaderData, freshEcho.pageHandwrittenHeaderData,
            "The conversion must adopt the current chart rather than restore its touch-down copy")
        XCTAssertEqual(saved.pageHandwrittenHeaderCoordinateSpace, freshEcho.pageHandwrittenHeaderCoordinateSpace)
        XCTAssertGreaterThanOrEqual(saved.updatedAt, freshEcho.updatedAt)
        XCTAssertEqual(saved.pageHandwrittenNotationData, original.pageHandwrittenNotationData)
        XCTAssertEqual(saved.pageHandwrittenNotationCoordinateSpace, original.pageHandwrittenNotationCoordinateSpace)
        for source in original.measures {
            let current = try XCTUnwrap(saved.measure(id: source.id))
            XCTAssertEqual(current.chordEvents, source.chordEvents)
            XCTAssertEqual(current.authoringState, source.authoringState)
            XCTAssertEqual(current.handwrittenRhythmicNotationData, source.handwrittenRhythmicNotationData)
        }
        for index in [0, 2] {
            XCTAssertEqual(try selectedMeasure(ids[index], in: host.canvas).frame, before[index],
                "Converting the selected row must preserve unrelated row bodies")
        }
        let committed = try selectedMeasure(id, in: host.canvas)
        XCTAssertEqual(committed.frame.minX, measure.frame.minX, accuracy: 0.1)
        XCTAssertEqual(committed.frame.maxX, previewRight, accuracy: 0.1)
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(saved))
        XCTAssertEqual(reopened, saved)
        XCTAssertEqual(reopened.measures.map(\.id), ids)
        XCTAssertEqual(reopened.measure(id: ids[2])?.authoringState, .open)
        XCTAssertEqual(try selectedMeasure(id, in: reopened, pageSize: pageSize).frame.maxX,
            previewRight, accuracy: 0.1)
        XCTAssertNil(overlay.superlayer)
    }

    func testCancelledOversizedResizeLeavesLegacyChartUntouched() throws {
        var original = Chart.blank(title: "Cancelled wide legacy conversion", measureCount: 1,
            layoutStyle: .rhythmSectionSheet)
        original.hasCompletedInitialSetup = true
        original.systems[0].measures[0].authoringState = .committed
        let host = mount(original, documentWidth: 1_376)
        defer { host.close() }
        let id = original.measures[0].id
        host.canvas.selectedMeasureID = id
        let measure = try selectedMeasure(id, in: host.canvas)
        XCTAssertGreaterThan(measure.frame.width, Measure.maximumManualLayoutWidth)
        let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
        let start = CGPoint(x: grip.midX, y: grip.midY)
        XCTAssertTrue(try receives(measurePan(in: host.canvas), at: start, in: host.canvas))
        var writes = 0
        host.canvas.onChartChanged = { _ in writes += 1 }
        let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
        send(event, to: host.canvas)
        let overlay = try XCTUnwrap(host.canvas.layer.sublayers?.first { $0.name == "measureResize.preview" })
        event.point.x -= 40
        event.simulatedState = .changed
        send(event, to: host.canvas)
        XCTAssertEqual(host.canvas.chart, original)
        event.simulatedState = .cancelled
        send(event, to: host.canvas)
        XCTAssertEqual(writes, 0)
        XCTAssertEqual(host.canvas.chart, original)
        XCTAssertFalse(host.canvas.chart.usesPaperMeasureLayout)
        XCTAssertNil(overlay.superlayer)
    }

    func testOversizedLegacyOpenRightEdgeRefusesConversion() throws {
        var original = Chart.blank(title: "Wide open legacy measure", measureCount: 1,
            layoutStyle: .rhythmSectionSheet)
        original.hasCompletedInitialSetup = true
        original.systems[0].measures[0].authoringState = .open
        XCTAssertEqual(original.measures[0].authoringState, .open)
        let host = mount(original, documentWidth: 1_376)
        defer { host.close() }
        let id = original.measures[0].id
        host.canvas.selectedMeasureID = id
        let measure = try selectedMeasure(id, in: host.canvas)
        XCTAssertGreaterThan(measure.frame.width, Measure.maximumManualLayoutWidth)
        let page = LeadSheetPageLayoutEngine.pageLayout(for: original, pageSize: host.canvas.bounds.size)
        let system = try XCTUnwrap(page.systems.first {
            $0.measures.contains { $0.sourceMeasureID == id }
        })
        let sourceMeasure = try XCTUnwrap(system.measures.first { $0.sourceMeasureID == id })
        XCTAssertTrue(sourceMeasure.isOpen)
        XCTAssertFalse(LeadSheetMeasureResizeGeometry.showsTrailingResizeHandle(for: sourceMeasure, in: system),
            "An oversized open legacy body must hide the grip whose edit cannot be committed")
        let context = RenderedEditContext(pageLayout: page, layoutStyle: original.layoutStyle,
            selection: RenderedEditSelectionState(selectedObjectID: .measure(id)),
            allowsSelectedMeasureMove: true)
        XCTAssertFalse(MeasureRenderedEditHitTargetProvider().hitTargets(in: context).contains {
            $0.objectID == .measure(id) && $0.action == .resizeRight
        }, "The target provider must agree with the visible trailing-grip policy")
        let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).right
        let start = CGPoint(x: grip.midX, y: grip.midY)
        let installedPan = try measurePan(in: host.canvas)
        XCTAssertFalse(try receives(installedPan, at: start, in: host.canvas))
        XCTAssertFalse(host.canvas.gestureRecognizerShouldBegin(installedPan))
        var writes = 0
        host.canvas.onChartChanged = { _ in writes += 1 }
        let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
        send(event, to: host.canvas)
        event.point.x -= 40
        event.simulatedState = .ended
        send(event, to: host.canvas)
        XCTAssertEqual(writes, 0)
        XCTAssertEqual(host.canvas.chart, original)
        XCTAssertFalse(host.canvas.layer.sublayers?.contains { $0.name == "measureResize.preview" } ?? false)
    }

    private func sourceDrawing(seed: UInt32) -> PKDrawing {
        let points = [CGPoint(x: 12, y: 10), CGPoint(x: 18, y: 8), CGPoint(x: 24, y: 12)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: Double(seed)))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: seed)])
    }

    private func assertInwardPreviewCommitParity(_ original: Chart, documentWidth: CGFloat,
        edge: ActiveMeasureResizeDrag.Edge, requiresOversizedBody: Bool) throws {
        let host = mount(original, documentWidth: documentWidth)
        defer { host.close() }
        let id = original.measures[0].id
        host.canvas.selectedMeasureID = id
        let measure = try selectedMeasure(id, in: host.canvas)
        if requiresOversizedBody {
            XCTAssertGreaterThan(measure.frame.width, Measure.maximumManualLayoutWidth)
            XCTAssertNil(original.measures[0].manualLayoutWidth)
        }
        let handles = LeadSheetMeasureResizeGeometry.handleFrames(for: measure)
        let handle = edge == .left ? handles.left : handles.right
        let start = CGPoint(x: handle.midX, y: handle.midY)
        XCTAssertTrue(try receives(measurePan(in: host.canvas), at: start, in: host.canvas))
        var writes = 0
        host.canvas.onChartChanged = { _ in writes += 1 }
        let event = MeasureResizePanFixture(point: start, coordinateView: host.canvas)
        send(event, to: host.canvas)
        let overlay = try XCTUnwrap(host.canvas.layer.sublayers?.first {
            $0.name == "measureResize.preview"
        })
        let grips = Array(try XCTUnwrap(overlay.sublayers).suffix(2))
        XCTAssertEqual(grips.count, 2)
        let delta: CGFloat = edge == .left ? 40 : -40
        event.point.x += delta
        event.movement.x = delta
        event.simulatedState = .changed
        send(event, to: host.canvas)
        let previewLeft = grips[0].frame.midX
        let previewRight = grips[1].frame.midX
        XCTAssertEqual(edge == .left ? previewLeft : previewRight, start.x + delta,
            accuracy: 0.1, "The visible grip must describe the Pencil's actual 40-point inward edit")
        XCTAssertEqual(edge == .left ? previewRight : previewLeft,
            edge == .left ? measure.frame.maxX : measure.frame.minX,
            accuracy: 0.1, "The opposite edge must stay fixed in the preview")
        XCTAssertEqual(writes, 0)
        event.simulatedState = .ended
        send(event, to: host.canvas)
        XCTAssertEqual(writes, 1)
        XCTAssertNil(overlay.superlayer)
        let saved = host.canvas.chart
        let committed = try selectedMeasure(id, in: host.canvas)
        XCTAssertEqual(committed.frame.minX, previewLeft, accuracy: 0.1)
        XCTAssertEqual(committed.frame.maxX, previewRight, accuracy: 0.1,
            "Release must save exactly the width and placement shown by the preview")
        XCTAssertEqual(saved.measures.map(\.id), original.measures.map(\.id))
        for source in original.measures {
            XCTAssertEqual(saved.measure(id: source.id)?.chordEvents, source.chordEvents)
        }
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(saved))
        XCTAssertEqual(reopened, saved)
        let reopenedMeasure = try selectedMeasure(id, in: reopened, pageSize: host.canvas.bounds.size)
        XCTAssertEqual(reopenedMeasure.frame.minX, previewLeft, accuracy: 0.1)
        XCTAssertEqual(reopenedMeasure.frame.maxX, previewRight, accuracy: 0.1,
            "The reopened chart must retain the committed preview geometry")
    }

    private func fixture(style: ChartLayoutStyle, paper: Bool, secondPage: Bool = false) throws -> Chart {
        var chart = Chart.blank(title: "Measure resize admission", measureCount: secondPage ? 6 : 3, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        for row in chart.systems.indices {
            for index in chart.systems[row].measures.indices {
                chart.systems[row].measures[index].authoringState = .committed
                chart.systems[row].measures[index].barlineAfter = .single
            }
        }
        let ids = chart.measures.map(\.id)
        for (index, id) in ids.enumerated() {
            let text = ["C7", "F7", "G7"][index % 3]
            _ = chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text),
                rawInput: text, to: id, atFraction: 0)
        }
        if secondPage {
            let measures = chart.measures
            chart.systems = [
                ChartSystem(id: chart.systems[0].id, index: 0, spacingMode: .automatic,
                    lineBreakRule: .automatic, measures: Array(measures.prefix(3))),
                ChartSystem(id: UUID(), index: 1, spacingMode: .automatic,
                    lineBreakRule: .forced, startsNewPage: true, measures: Array(measures.suffix(3)))
            ]
        }
        if paper {
            var rows: [[UUID: ClosedRange<Double>]] = [[
                ids[0]: 0...0.3, ids[1]: 0.3...0.6, ids[2]: 0.6...0.9
            ]]
            if secondPage {
                rows.append([ids[3]: 0...0.3, ids[4]: 0.3...0.6, ids[5]: 0.6...0.9])
            }
            XCTAssertTrue(chart.adoptPaperMeasureLayout(rows))
        }
        return chart
    }

    private func selectedMeasure(_ id: UUID, in canvas: LeadSheetCanvasUIKitView) throws -> LeadSheetMeasureLayout {
        try selectedMeasure(id, in: canvas.chart, pageSize: canvas.bounds.size)
    }

    private func selectedMeasure(_ id: UUID, in chart: Chart, pageSize: CGSize) throws -> LeadSheetMeasureLayout {
        let page = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        for system in page.systems {
            if let measure = system.measures.first(where: { $0.sourceMeasureID == id }) {
                let displayed = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(measure, in: system,
                    paperFrame: page.paperFrame(for: system), layoutStyle: chart.layoutStyle)
                return LeadSheetMeasureResizeGeometry.editableMeasureLayout(displayed,
                    layoutStyle: chart.layoutStyle)
            }
        }
        throw XCTUnwrapError.missingMeasure
    }

    private enum XCTUnwrapError: Error { case missingMeasure }

    private func measurePan(in canvas: LeadSheetCanvasUIKitView) throws -> UIPanGestureRecognizer {
        let pans = canvas.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer } ?? []
        if let named = pans.first(where: { $0.name == "measure-resize" }) { return named }
        // These are the canvas's two installed object pans. The move pan is
        // explicitly one-touch; the resize pan keeps UIKit's default maximum.
        let candidates = pans.filter { $0.delegate === canvas && $0.maximumNumberOfTouches != 1 }
        XCTAssertEqual(candidates.count, 1, "Resolve the installed resize pan without gesture-array order")
        return try XCTUnwrap(candidates.first)
    }

    private func receives(_ pan: UIPanGestureRecognizer, at point: CGPoint,
        in canvas: LeadSheetCanvasUIKitView) throws -> Bool {
        try XCTUnwrap(pan.delegate?.gestureRecognizer?(pan,
            shouldReceive: MeasureResizePencilTouch(point: point, coordinateView: canvas)))
    }

    private func send(_ pan: MeasureResizePanFixture, to canvas: LeadSheetCanvasUIKitView) {
        canvas.perform(NSSelectorFromString("handleMeasureResizePan:"), with: pan)
    }

    private struct Host {
        let canvas: LeadSheetCanvasUIKitView
        let window: UIWindow
        let previousWindow: UIWindow?
        let viewport: LeadSheetDocumentViewport?
        func close() {
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKey()
        }
    }

    private func mount(_ chart: Chart, inViewport: Bool = false, documentWidth: CGFloat = 900) -> Host {
        let documentSize = CGSize(width: documentWidth, height: inViewport ? 2_800 : 1_400)
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: documentSize),
            chordInkRecognizer: ChordInkMaximumTrustRecognizer(), inputEnvironment: .device)
        canvas.recognizesChordInk = false
        canvas.chart = chart
        canvas.interactionMode = .browse
        let controller = UIViewController()
        let viewport: LeadSheetDocumentViewport?
        if inViewport {
            let documentViewport = LeadSheetDocumentViewport(documentView: canvas)
            documentViewport.frame = CGRect(x: 0, y: 0, width: 820, height: 620)
            controller.view.addSubview(documentViewport)
            viewport = documentViewport
        } else {
            controller.view = canvas
            viewport = nil
        }
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(frame: viewport?.frame ?? canvas.frame)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        viewport?.update(documentID: chart.id, documentSize: documentSize, interactionMode: .browse)
        viewport?.layoutIfNeeded()
        canvas.setNeedsLayout()
        canvas.layoutIfNeeded()
        return Host(canvas: canvas, window: window, previousWindow: previous, viewport: viewport)
    }
}

@MainActor
private final class MeasureResizePencilTouch: UITouch {
    let point: CGPoint
    let coordinateView: UIView
    init(point: CGPoint, coordinateView: UIView) {
        self.point = point
        self.coordinateView = coordinateView
        super.init()
    }
    override var type: UITouch.TouchType { .pencil }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}

@MainActor
private final class MeasureResizePanFixture: UIPanGestureRecognizer {
    var point: CGPoint
    var movement = CGPoint.zero
    var simulatedState: UIGestureRecognizer.State = .began
    let coordinateView: UIView
    init(point: CGPoint, coordinateView: UIView) {
        self.point = point
        self.coordinateView = coordinateView
        super.init(target: nil, action: nil)
    }
    override var state: UIGestureRecognizer.State {
        get { simulatedState }
        set { simulatedState = newValue }
    }
    override var numberOfTouches: Int { 1 }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
    override func translation(in view: UIView?) -> CGPoint { movement }
}
#endif
