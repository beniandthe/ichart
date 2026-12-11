#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// The installed viewport gestures must ask the live canvas who owns a contact.
/// A static touch-count policy cannot detect a disconnected routing delegate.
@MainActor
final class LeadSheetDocumentNavigationGestureTests: XCTestCase {
    private let documentSize = CGSize(width: 932, height: 2_400)
    private let viewportSize = CGSize(width: 820, height: 620)

    func testInstalledNavigationRecognizersKeepSingleContactVerticalAndTwoFingerNativeNavigation() async throws {
        let host = try await makeHost()
        defer { host.window.isHidden = true }
        let vertical = try verticalPan(in: host.viewport)
        let nativePan = host.viewport.panGestureRecognizer
        let nativeDelegate = nativePan.delegate
        let pinch = try XCTUnwrap(host.viewport.pinchGestureRecognizer)

        XCTAssertNotNil(vertical.delegate)
        XCTAssertFalse(vertical.delegate === host.viewport)
        XCTAssertFalse(vertical.delegate === nativeDelegate,
            "Owned input routing must not replace UIKit's native navigation delegate")
        XCTAssertEqual(vertical.minimumNumberOfTouches, 1)
        XCTAssertEqual(vertical.maximumNumberOfTouches, 1)
        XCTAssertEqual(Set(vertical.allowedTouchTypes.map(\.intValue)),
            Set([UITouch.TouchType.direct.rawValue, UITouch.TouchType.pencil.rawValue]))
        XCTAssertTrue(vertical.requiresExclusiveTouchType)
        XCTAssertEqual(vertical.delegate?.gestureRecognizer?(vertical,
            shouldRecognizeSimultaneouslyWith: nativePan), true)
        XCTAssertEqual(vertical.delegate?.gestureRecognizer?(vertical,
            shouldRecognizeSimultaneouslyWith: pinch), true)
        XCTAssertEqual(vertical.delegate?.gestureRecognizer?(vertical,
            shouldRecognizeSimultaneouslyWith: host.inkCanvas.drawingGestureRecognizer), false,
            "Vertical navigation cannot simultaneously claim a PencilKit writing contact")

        for mode in [EditorCanvasMode.chordEntry, .freeHand, .headerEntry, .noteEdit, .browse] {
            await setMode(mode, on: host)
            XCTAssertTrue(try verticalPan(in: host.viewport) === vertical,
                "Tool changes must retain one installed vertical recognizer")
            XCTAssertTrue(nativePan.delegate === nativeDelegate,
                "UIKit must retain ownership of the native pan's delegate")
            XCTAssertEqual(nativePan.minimumNumberOfTouches, 2, mode.telemetryValue)
            XCTAssertEqual(nativePan.maximumNumberOfTouches, 2, mode.telemetryValue)
            XCTAssertEqual(nativePan.allowedTouchTypes,
                [NSNumber(value: UITouch.TouchType.direct.rawValue)], mode.telemetryValue)
            XCTAssertEqual(pinch.allowedTouchTypes,
                [NSNumber(value: UITouch.TouchType.direct.rawValue)], mode.telemetryValue)
            XCTAssertTrue(pinch.isEnabled)
            XCTAssertEqual(host.viewport.gestureRecognizers?.filter {
                $0.name == "LeadSheetDocumentVerticalScroll"
            }.count, 1)
        }
    }

    func testBlankRepeatFixtureRetainsCameraAfterToolbarResizeAndNavigatesBackToItsFirstRow() async throws {
        let pageSize = CGSize(width: 932, height: 1_100)
        let beforeToolbarSize = CGSize(width: 340, height: 600)
        let afterToolbarSize = CGSize(width: 340, height: 339)
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = Chart.blank(title: style == .simpleChordSheet
                ? "Simple Sheet UI Fixture" : "Rhythm Section UI Fixture",
                key: .eFlatMajor, measureCount: 8, layoutStyle: style)
            let cache = EditorCanvasGeometryCache()
            let actualSize = CGSize(width: pageSize.width,
                height: cache.canvasHeight(for: chart, pageSize: pageSize))
            XCTAssertEqual(actualSize.height, 1_200)
            let pageLayout = cache.pageLayout(for: chart, pageSize: actualSize)
            let firstSystem = try XCTUnwrap(pageLayout.systems.first)
            let initialID = try XCTUnwrap(chart.resolvedAuthoringMeasureID())
            XCTAssertEqual(initialID, chart.measures[7].id)

            let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first { $0.isKeyWindow }
            let window = UIWindow(frame: CGRect(origin: .zero, size: beforeToolbarSize))
            let controller = UIViewController()
            window.rootViewController = controller
            let canvas = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: actualSize),
                chordInkRecognizer: ChordInkMaximumTrustRecognizer(), inputEnvironment: .simulator)
            canvas.recognizesChordInk = false
            canvas.chart = chart
            canvas.interactionMode = .browse
            canvas.selectedMeasureID = initialID
            let viewport = LeadSheetDocumentViewport(documentView: canvas)
            func documentPoint(forVisibleOffset offset: CGPoint) -> CGPoint {
                // Match the UI driver's window-space coordinate, not the
                // scroll view's local coordinates whose origin includes offset.
                let visibleFrame = viewport.convert(viewport.bounds, to: window)
                let point = CGPoint(x: visibleFrame.minX + offset.x,
                    y: visibleFrame.minY + offset.y)
                return canvas.convert(point, from: window)
            }
            viewport.frame = CGRect(origin: .zero, size: beforeToolbarSize)
            controller.view.addSubview(viewport)
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
                previous?.makeKey()
            }
            viewport.update(documentID: chart.id, documentSize: actualSize, interactionMode: .browse)
            viewport.layoutIfNeeded()
            canvas.layoutIfNeeded()
            await nextMainTurn()

            // Opening a taller Repeats tool preserves the existing logical
            // focal point rather than resetting the document's camera.
            canvas.interactionMode = .repeatEdit
            viewport.update(documentID: chart.id, documentSize: actualSize, interactionMode: .repeatEdit)
            viewport.frame = CGRect(origin: .zero, size: afterToolbarSize)
            viewport.layoutIfNeeded()
            canvas.layoutIfNeeded()
            await nextMainTurn()
            XCTAssertEqual(canvas.interactionMode, .repeatEdit)
            XCTAssertEqual(canvas.selectedMeasureID, initialID)
            XCTAssertGreaterThan(viewport.contentOffset.y, -viewport.adjustedContentInset.top + 1)
            let scale = afterToolbarSize.width / pageSize.width
            XCTAssertEqual(viewport.zoomScale, scale, accuracy: 0.0001)
            let logicalPixel = 1 / window.screen.scale / scale
            let firstPointWithoutNavigation = CGPoint(x: afterToolbarSize.width * 0.47,
                y: 225 * scale)
            let retainedOffsetPoint = documentPoint(forVisibleOffset: firstPointWithoutNavigation)
            XCTAssertGreaterThan(retainedOffsetPoint.y, 225 + logicalPixel,
                "The old top-of-paper formula must reproduce the retained-offset mismatch")
            XCTAssertFalse(firstSystem.measures.contains { $0.writableFrame.contains(retainedOffsetPoint) })

            let ink = try XCTUnwrap(canvas.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.first)
            XCTAssertTrue(ink.isHidden)
            XCTAssertFalse(ink.isUserInteractionEnabled)
            ink.drawing = sourceDrawing()
            let inkBefore = ink.drawing.dataRepresentation()
            let chartBefore = canvas.chart
            let xBefore = viewport.contentOffset.x
            let vertical = try verticalPan(in: viewport)
            let marginStart = documentPoint(forVisibleOffset: CGPoint(x: afterToolbarSize.width * 0.02,
                y: afterToolbarSize.height * 0.1))
            XCTAssertTrue(try receives(vertical, touchType: .direct, at: marginStart, in: canvas),
                "The installed live delegate must admit the UI driver's ordinary blank-margin drag")
            let drag = NavigationPanFixture()
            drag.simulatedState = .began
            viewport.handleDocumentVerticalScroll(drag)
            drag.simulatedState = .changed
            drag.movement = CGPoint(x: 0, y: afterToolbarSize.height * 0.8)
            viewport.handleDocumentVerticalScroll(drag)
            drag.simulatedState = .ended
            viewport.handleDocumentVerticalScroll(drag)
            XCTAssertEqual(viewport.contentOffset.y, -viewport.adjustedContentInset.top, accuracy: 1)
            XCTAssertEqual(viewport.contentOffset.x, xBefore, accuracy: 0.001)
            XCTAssertEqual(viewport.zoomScale, scale, accuracy: 0.0001)
            XCTAssertEqual(canvas.selectedMeasureID, initialID,
                "Navigation alone must not select another measure")
            XCTAssertEqual(canvas.chart, chartBefore)
            XCTAssertEqual(ink.drawing.dataRepresentation(), inkBefore)

            let tapSelector = NSSelectorFromString("handleTap:")
            XCTAssertTrue(canvas.responds(to: tapSelector))
            var receivedIDs: [UUID?] = []
            var expectedIDs: [UUID] = []
            canvas.onMeasureSelectionChanged = { receivedIDs.append($0) }
            for fraction in [CGFloat(0.47), CGFloat(0.18)] {
                let logical = CGPoint(x: pageSize.width * fraction, y: 225)
                let measure = try XCTUnwrap(firstSystem.measures.first {
                    $0.sourceMeasureID != nil && $0.writableFrame.contains(logical)
                })
                let expectedID = try XCTUnwrap(measure.sourceMeasureID)
                let previousID = try XCTUnwrap(canvas.selectedMeasureID)
                XCTAssertNotEqual(expectedID, previousID)
                if fraction == 0.47 {
                    XCTAssertGreaterThan(try XCTUnwrap(chart.measure(id: expectedID)).index, 1)
                } else {
                    XCTAssertEqual(expectedID, chart.measures[0].id)
                }
                let viewportPoint = CGPoint(x: afterToolbarSize.width * fraction,
                    y: max(0, (afterToolbarSize.height - actualSize.height * scale) / 2) + logical.y * scale)
                let actual = documentPoint(forVisibleOffset: viewportPoint)
                XCTAssertEqual(actual.x, logical.x, accuracy: logicalPixel)
                XCTAssertEqual(actual.y, logical.y, accuracy: logicalPixel)
                let context = RenderedEditContext(pageLayout: pageLayout, layoutStyle: style,
                    selection: RenderedEditSelectionState(selectedObjectID: .measure(previousID)),
                    screenPointsPerDisplayedPoint: scale,
                    allowsUnselectedChordMove: false, allowsSelectedMeasureMove: false)
                let hit = try XCTUnwrap(RenderedEditRouter(providers: [MeasureRenderedEditHitTargetProvider()])
                    .tapTarget(at: actual, in: context))
                XCTAssertEqual(hit.objectID, .measure(expectedID))
                XCTAssertEqual(hit.action, .select)
                _ = canvas.perform(tapSelector, with: NavigationTapFixture(point: actual, coordinateView: canvas))
                expectedIDs.append(expectedID)
                XCTAssertEqual(canvas.selectedMeasureID, expectedID)
                XCTAssertEqual(receivedIDs, expectedIDs.map { Optional($0) })
                XCTAssertEqual(canvas.chart, chartBefore)
                XCTAssertEqual(ink.drawing.dataRepresentation(), inkBefore)
            }
        }
    }

    func testActiveVerticalDelegateAcceptsFingerOnPaperAndPencilMarginButRejectsPencilWriting() async throws {
        let host = try await makeHost()
        defer { host.window.isHidden = true }
        let vertical = try verticalPan(in: host.viewport)
        let writing = try firstWritingPoint(in: host)
        let margin = CGPoint(x: 2, y: writing.y)
        host.inkCanvas.drawing = sourceDrawing()
        let sourceBefore = host.inkCanvas.drawing.dataRepresentation()

        XCTAssertTrue(try receives(vertical, touchType: .direct, at: writing, in: host.canvas))
        XCTAssertTrue(try receives(vertical, touchType: .pencil, at: margin, in: host.canvas))
        XCTAssertEqual(vertical.delegate?.gestureRecognizerShouldBegin?(vertical), false,
            "The active start delegate must reject a stationary contact before a vertical drag exists")
        XCTAssertFalse(try receives(vertical, touchType: .pencil, at: writing, in: host.canvas),
            "Pencil inside the actual current input frame must stay with PencilKit")
        XCTAssertFalse(try receives(vertical, touchType: .indirect, at: margin, in: host.canvas))
        XCTAssertEqual(host.inkCanvas.drawing.dataRepresentation(), sourceBefore)

        host.inkCanvas.drawingPolicy = .anyInput
        XCTAssertFalse(try receives(vertical, touchType: .direct, at: writing, in: host.canvas),
            "An intentionally finger-enabled canvas must retain finger drawing")
        XCTAssertTrue(try receives(vertical, touchType: .direct, at: margin, in: host.canvas))
    }

    func testModeChangesRouteAgainstTheCurrentFreeInkHeaderAndNoteSelectionRegions() async throws {
        let host = try await makeHost()
        defer { host.window.isHidden = true }
        let vertical = try verticalPan(in: host.viewport)

        for mode in [EditorCanvasMode.freeHand, .headerEntry, .noteEdit, .chordEntry] {
            await setMode(mode, on: host)
            let writing = try firstWritingPoint(in: host)
            let margin = CGPoint(x: 2, y: writing.y)
            XCTAssertFalse(try receives(vertical, touchType: .pencil, at: writing, in: host.canvas), mode.telemetryValue)
            XCTAssertTrue(try receives(vertical, touchType: .direct, at: writing, in: host.canvas), mode.telemetryValue)
            XCTAssertTrue(try receives(vertical, touchType: .pencil, at: margin, in: host.canvas), mode.telemetryValue)
        }
    }

    func testVerticalActionChangesOnlyYOffsetAndPreservesExactInkAndChartWhileHonoringScrollLocks() async throws {
        let host = try await makeHost()
        defer { host.window.isHidden = true }
        host.inkCanvas.drawing = sourceDrawing()
        let inkBefore = host.inkCanvas.drawing.dataRepresentation()
        let snapshotBefore = LeadSheetInkDrawingSnapshot(drawing: host.inkCanvas.drawing)
        let chartBefore = host.canvas.chart
        host.viewport.setZoomScale(host.viewport.fitWidthScale * 1.8, animated: false)
        host.viewport.setContentOffset(CGPoint(x: 70, y: 230), animated: false)
        host.viewport.layoutIfNeeded()
        let start = host.viewport.contentOffset

        let gesture = NavigationPanFixture()
        gesture.simulatedState = .began
        host.viewport.handleDocumentVerticalScroll(gesture)
        gesture.simulatedState = .changed
        gesture.movement = CGPoint(x: 200, y: -140)
        host.viewport.handleDocumentVerticalScroll(gesture)
        XCTAssertEqual(host.viewport.contentOffset.x, start.x, accuracy: 0.001)
        XCTAssertEqual(host.viewport.contentOffset.y, start.y + 140, accuracy: 1)

        gesture.movement = CGPoint(x: -500, y: 20_000)
        host.viewport.handleDocumentVerticalScroll(gesture)
        XCTAssertEqual(host.viewport.contentOffset.x, start.x, accuracy: 0.001)
        XCTAssertEqual(host.viewport.contentOffset.y, -host.viewport.adjustedContentInset.top, accuracy: 1)
        gesture.simulatedState = .ended
        host.viewport.handleDocumentVerticalScroll(gesture)

        let lockedOffset = host.viewport.contentOffset
        host.viewport.panGestureRecognizer.isEnabled = false
        gesture.simulatedState = .began
        host.viewport.handleDocumentVerticalScroll(gesture)
        gesture.simulatedState = .changed
        gesture.movement = CGPoint(x: 0, y: -300)
        host.viewport.handleDocumentVerticalScroll(gesture)
        XCTAssertEqual(host.viewport.contentOffset, lockedOffset)
        let vertical = try verticalPan(in: host.viewport)
        XCTAssertFalse(try receives(vertical, touchType: .pencil,
            at: CGPoint(x: 2, y: 100), in: host.canvas))

        XCTAssertEqual(host.inkCanvas.drawing.dataRepresentation(), inkBefore)
        XCTAssertEqual(LeadSheetInkDrawingSnapshot(drawing: host.inkCanvas.drawing), snapshotBefore)
        XCTAssertEqual(host.canvas.chart, chartBefore,
            "Navigation must not consume or reclassify source ink")
    }

    func testDeviceVerticalDelegateAllowsFingerOverChordsAndResizeHandles() async throws {
        let host = try await makeHost(withRenderedChord: true, inputEnvironment: .device)
        defer { host.window.isHidden = true }
        let vertical = try verticalPan(in: host.viewport)
        let layout = self.layout(for: host)
        let chord = try XCTUnwrap(layout.systems.flatMap(\.measures).flatMap(\.chordLayouts).first)
        let body = CGPoint(x: chord.frame.midX, y: chord.frame.midY)
        XCTAssertFalse(try receives(vertical, touchType: .pencil, at: body, in: host.canvas))
        XCTAssertTrue(try receives(vertical, touchType: .direct, at: body, in: host.canvas),
            "Finger navigation must work over a rendered chord")

        for mode in [EditorCanvasMode.browse, .measureEdit] {
            await setMode(mode, on: host)
            host.canvas.selectedMeasureID = nil
            let modeLayout = self.layout(for: host)
            // An empty source measure can still contain a neighboring long
            // chord's visible overhang. Use genuinely unoccupied visible paper;
            // the rendered chord owner checks above must remain effective.
            let occupiedFrames = modeLayout.systems.flatMap(\.measures)
                .flatMap(\.chordLayouts).flatMap { chord -> [CGRect] in
                    let controls = LeadSheetChordEditOverlayGeometry.controlFrames(
                        for: chord, within: modeLayout.pageBounds)
                    let outset = LeadSheetChordEditOverlayGeometry.controlHitOutset
                    return [
                        LeadSheetChordEditOverlayGeometry.selectedMoveBodyFrame(for: chord),
                        controls.delete.insetBy(dx: -outset, dy: -outset),
                        LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.leadingResize, edge: .leading),
                        LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.trailingResize, edge: .trailing)
                    ]
                }
            let bodyPoint = try XCTUnwrap(modeLayout.systems.flatMap(\.measures)
                .filter { $0.sourceMeasureID != nil && $0.chordLayouts.isEmpty }
                .map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
                .first { point in
                    !occupiedFrames.contains { $0.contains(point) }
                        && host.viewport.bounds.contains(host.canvas.convert(point, to: host.viewport))
                }, "The fixture must offer visible blank paper outside every chord and control")
            XCTAssertFalse(occupiedFrames.contains { $0.contains(bodyPoint) })
            XCTAssertTrue(host.viewport.bounds.contains(host.canvas.convert(bodyPoint, to: host.viewport)))
            XCTAssertTrue(try receives(vertical, touchType: .direct, at: bodyPoint, in: host.canvas),
                "A broad measure selection target must not block scrolling across blank paper: \(mode.telemetryValue)")
            XCTAssertTrue(try receives(vertical, touchType: .pencil, at: bodyPoint, in: host.canvas), mode.telemetryValue)
        }
        let measureLayout = self.layout(for: host)
        let measure = try XCTUnwrap(measureLayout.systems.flatMap(\.measures)
            .first { $0.sourceMeasureID != nil && $0.chordLayouts.isEmpty })
        host.canvas.selectedMeasureID = measure.sourceMeasureID
        let handle = LeadSheetMeasureResizeGeometry.handleFrames(for: measure).left
        let handlePoint = CGPoint(x: handle.midX, y: handle.midY)
        XCTAssertFalse(try receives(vertical, touchType: .pencil, at: handlePoint, in: host.canvas))
        XCTAssertTrue(try receives(vertical, touchType: .direct, at: handlePoint, in: host.canvas))
    }

    func testDeviceRoutesChordEditingToPencilAndFingerToScrollInBothStyles() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = try await makeHost(withRenderedChord: true, renderedChordText: "C",
                style: style, inputEnvironment: .device)
            defer { host.window.isHidden = true }
            await setMode(.browse, on: host)
            let chartBefore = host.canvas.chart
            let layout = self.layout(for: host)
            let chord = try XCTUnwrap(layout.systems.flatMap(\.measures).flatMap(\.chordLayouts).first)
            host.canvas.selectedChordID = chord.id
            let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? RenderedEditHitOverlayView }.first)
            let taps = try XCTUnwrap(overlay.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer })
            let editTap = try XCTUnwrap(taps.first { $0.numberOfTapsRequired == 1 })
            let correctionTap = try XCTUnwrap(taps.first { $0.numberOfTapsRequired == 2 })
            let movePan = try XCTUnwrap(host.canvas.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }
                .first { $0.maximumNumberOfTouches == 1 })
            let vertical = try verticalPan(in: host.viewport)
            let body = CGPoint(x: chord.frame.midX, y: chord.frame.midY)
            let delete = LeadSheetChordEditOverlayGeometry.controlFrames(for: chord, within: layout.pageBounds).delete
            let deletePoint = CGPoint(x: delete.midX, y: delete.midY)

            XCTAssertFalse(try receives(movePan, touchType: .direct, at: body, in: host.canvas))
            XCTAssertFalse(try receives(editTap, touchType: .direct, at: body, in: host.canvas))
            XCTAssertFalse(try receives(correctionTap, touchType: .direct, at: body, in: host.canvas))
            XCTAssertFalse(try receives(editTap, touchType: .direct, at: deletePoint, in: host.canvas))
            XCTAssertTrue(try receives(vertical, touchType: .direct, at: body, in: host.canvas))
            XCTAssertTrue(try receives(vertical, touchType: .direct, at: deletePoint, in: host.canvas))
            XCTAssertEqual(host.canvas.chart, chartBefore)

            XCTAssertTrue(try receives(movePan, touchType: .pencil, at: body, in: host.canvas))
            XCTAssertTrue(try receives(correctionTap, touchType: .pencil, at: body, in: host.canvas))
            XCTAssertTrue(try receives(editTap, touchType: .pencil, at: deletePoint, in: host.canvas))
            XCTAssertFalse(try receives(vertical, touchType: .pencil, at: deletePoint, in: host.canvas))
            host.canvas.handleRenderedEditTapGesture(NavigationTapFixture(point: deletePoint, coordinateView: host.canvas))
            XCTAssertNil(host.canvas.chart.chordEvent(id: chord.id), "The Pencil must still be able to delete a selected chord")
        }
    }

    func testSimulatorRenderedChordDoubleTapRoutesExactEventWithoutDrawingOrConsumingSource() async throws {
        let host = try await makeHost(withRenderedChord: true, inputEnvironment: .simulator)
        defer { host.window.isHidden = true }
        let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? RenderedEditHitOverlayView }.first)
        let doubleTap = try XCTUnwrap(overlay.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }
            .first { $0.numberOfTapsRequired == 2 })
        XCTAssertTrue(doubleTap.isEnabled)
        XCTAssertTrue(doubleTap.delegate === host.canvas)
        let layout = self.layout(for: host)
        let chord = try XCTUnwrap(layout.systems.flatMap(\.measures).flatMap(\.chordLayouts).first)
        let chordPoint = CGPoint(x: chord.frame.midX, y: chord.frame.midY)
        XCTAssertEqual(LeadSheetChordEditOverlayGeometry.hitTarget(at: chordPoint, in: layout)?.action, .review,
            "The fixture must address the review body rather than a resize or delete control")
        let inputFrame = try XCTUnwrap(host.inkCanvas.localInputFrames.first)
        let emptyWriting = host.inkCanvas.convert(CGPoint(x: inputFrame.maxX - 30, y: inputFrame.midY), to: host.canvas)
        XCTAssertTrue(try receives(doubleTap, touchType: .direct, at: chordPoint, in: host.canvas))
        XCTAssertTrue(try receives(doubleTap, touchType: .pencil, at: chordPoint, in: host.canvas))
        XCTAssertFalse(try receives(doubleTap, touchType: .direct, at: emptyWriting, in: host.canvas))
        XCTAssertFalse(try receives(doubleTap, touchType: .pencil, at: emptyWriting, in: host.canvas))

        let sourceBefore = host.canvas.chart.measures.flatMap(\.chordEvents).map(\.sourceInkData)
        let pendingInkBefore = host.inkCanvas.drawing.dataRepresentation()
        var correctedEventIDs: [UUID] = []
        host.canvas.onChordCorrectionRequested = { correctedEventIDs.append($0) }
        let completedTap = NavigationTapFixture(point: chordPoint, coordinateView: host.canvas)
        let selector = NSSelectorFromString("handleChordCorrectionDoubleTap:")
        XCTAssertTrue(host.canvas.responds(to: selector))
        _ = host.canvas.perform(selector, with: completedTap)
        XCTAssertEqual(correctedEventIDs, [chord.id])
        XCTAssertEqual(host.canvas.selectedChordID, chord.id)
        XCTAssertEqual(host.canvas.chart.measures.flatMap(\.chordEvents).map(\.sourceInkData), sourceBefore)
        XCTAssertEqual(host.inkCanvas.drawing.dataRepresentation(), pendingInkBefore)
    }

    func testNarrowCDoubleTapUsesVisibleGlyphInsteadOfPaddedDeleteOrResizeControls() async throws {
        try await assertNarrowChordDoubleTap("C")
    }

    func testNarrowGDoubleTapUsesVisibleGlyphInsteadOfPaddedDeleteOrResizeControls() async throws {
        try await assertNarrowChordDoubleTap("G")
    }

    private func assertNarrowChordDoubleTap(_ text: String) async throws {
        let host = try await makeHost(withRenderedChord: true, renderedChordText: text, inputEnvironment: .simulator)
        defer { host.window.isHidden = true }
        host.inkCanvas.drawing = sourceDrawing()
        let sourceBefore = host.canvas.chart.measures.flatMap(\.chordEvents).map(\.sourceInkData)
        let eventSource = try XCTUnwrap(host.canvas.chart.measures.flatMap(\.chordEvents).first?.sourceInkData)
        XCTAssertFalse(eventSource.isEmpty,
            "The rendered event must carry actual source ink")
        let pendingInkBefore = host.inkCanvas.drawing.dataRepresentation()
        XCTAssertFalse(host.inkCanvas.drawing.strokes.isEmpty)
        let chartBefore = host.canvas.chart
        let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? RenderedEditHitOverlayView }.first)
        let doubleTap = try XCTUnwrap(overlay.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }
            .first { $0.numberOfTapsRequired == 2 })
        let singleTap = try XCTUnwrap(overlay.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }
            .first { $0.numberOfTapsRequired == 1 })
        XCTAssertTrue(doubleTap.isEnabled)
        XCTAssertTrue(doubleTap.delegate === host.canvas)
        let currentLayout = self.layout(for: host)
        let chord = try XCTUnwrap(currentLayout.systems.flatMap(\.measures).flatMap(\.chordLayouts).first)
        XCTAssertGreaterThan(chord.frame.width, 2)
        XCTAssertLessThan(chord.frame.width,
            LeadSheetChordEditOverlayGeometry.controlSize + 2 * LeadSheetChordEditOverlayGeometry.controlHitOutset,
            "This regression fixture must exercise a narrow visible \(text) glyph")
        let glyphPoints = [
            CGPoint(x: chord.frame.minX + 1, y: chord.frame.midY),
            CGPoint(x: chord.frame.midX, y: chord.frame.midY),
            CGPoint(x: chord.frame.maxX - 1, y: chord.frame.midY)
        ]
        let sourceMeasure = try XCTUnwrap(currentLayout.systems.flatMap(\.measures)
            .first { $0.chordLayouts.contains { $0.id == chord.id } }?.sourceMeasureID)
        let actualControls = LeadSheetChordEditOverlayGeometry.controlFrames(
            for: chord, within: currentLayout.pageBounds)
        let outset = LeadSheetChordEditOverlayGeometry.controlHitOutset
        let body = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: chord)
        let bodyCenter = CGPoint(x: body.midX, y: body.midY)
        XCTAssertFalse(actualControls.delete.insetBy(dx: -outset, dy: -outset).intersects(body),
            "Delete must remain outside the narrow chord body")
        for (grip, edgeX) in [(actualControls.leadingResize, body.minX),
                              (actualControls.trailingResize, body.maxX)] {
            XCTAssertEqual(grip.midX, edgeX, accuracy: 0.001)
            XCTAssertEqual(grip.midY, body.midY, accuracy: 0.001)
            XCTAssertEqual(grip.width, min(8, body.width / 3), accuracy: 0.001)
            XCTAssertEqual(grip.height, 18, accuracy: 0.001)
            XCTAssertFalse(grip.contains(bodyCenter), "Attached painted grips must leave the body center available")
        }
        for glyphPoint in glyphPoints {
            let target = try XCTUnwrap(LeadSheetChordEditOverlayGeometry.hitTarget(
                at: glyphPoint, in: currentLayout))
            let expectedAction: ChordEditHitTarget.Action
            if actualControls.leadingResize.contains(glyphPoint) {
                expectedAction = .resizeLeading
            } else if actualControls.trailingResize.contains(glyphPoint) {
                expectedAction = .resizeTrailing
            } else {
                expectedAction = .review
            }
            XCTAssertEqual(target.action, expectedAction,
                "Generic routing follows painted attached grips while the glyph interior remains available")
            XCTAssertEqual(target.chordID, chord.id)
            XCTAssertEqual(target.measureID, sourceMeasure)
        }

        var correctedEventIDs: [UUID] = []
        host.canvas.onChordCorrectionRequested = { correctedEventIDs.append($0) }
        let selector = NSSelectorFromString("handleChordCorrectionDoubleTap:")
        XCTAssertTrue(host.canvas.responds(to: selector))
        for wasSelected in [false, true] {
            for glyphPoint in glyphPoints {
                XCTAssertTrue(chord.frame.contains(glyphPoint))
                XCTAssertTrue(overlay.point(inside: overlay.convert(glyphPoint, from: host.canvas), with: nil),
                    "The actual overlay must receive the narrow visible glyph")
                for touchType in [UITouch.TouchType.direct, .pencil] {
                    host.canvas.selectedChordID = wasSelected ? chord.id : nil
                    XCTAssertTrue(try receives(doubleTap, touchType: touchType, at: glyphPoint, in: host.canvas),
                        "\(text), selected=\(wasSelected), touch=\(touchType), point=\(glyphPoint)")
                    let countBefore = correctedEventIDs.count
                    let completedTap = NavigationTapFixture(point: glyphPoint, coordinateView: host.canvas)
                    _ = host.canvas.perform(selector, with: completedTap)
                    XCTAssertEqual(Array(correctedEventIDs.dropFirst(countBefore)), [chord.id])
                    XCTAssertEqual(host.canvas.selectedChordID, chord.id)
                }
            }
        }

        let controls = actualControls
        let outsideControls: [(CGPoint, ChordEditHitTarget.Action)] = [
            (CGPoint(x: controls.delete.midX, y: controls.delete.midY), .delete),
            (CGPoint(x: controls.trailingResize.midX, y: controls.trailingResize.midY), .resizeTrailing)
        ]
        for (point, expectedAction) in outsideControls {
            XCTAssertFalse(chord.frame.contains(point))
            XCTAssertEqual(LeadSheetChordEditOverlayGeometry.hitTarget(at: point, in: currentLayout)?.action,
                expectedAction, "The generic single-tap control geometry must remain intact")
            XCTAssertTrue(try receives(singleTap, touchType: .pencil, at: point, in: host.canvas))
            for touchType in [UITouch.TouchType.direct, .pencil] {
                XCTAssertFalse(try receives(doubleTap, touchType: touchType, at: point, in: host.canvas),
                    "A control outside the visible glyph must not open chord correction")
            }
            let countBefore = correctedEventIDs.count
            _ = host.canvas.perform(selector,
                with: NavigationTapFixture(point: point, coordinateView: host.canvas))
            XCTAssertEqual(correctedEventIDs.count, countBefore)
        }
        XCTAssertEqual(host.canvas.chart.measures.flatMap(\.chordEvents).map(\.sourceInkData), sourceBefore)
        XCTAssertEqual(host.inkCanvas.drawing.dataRepresentation(), pendingInkBefore)
        XCTAssertEqual(host.canvas.chart, chartBefore,
            "Double-tap routing may select an event, but must not alter its label, timing, or source")
    }

    private struct Host {
        let window: UIWindow
        let viewport: LeadSheetDocumentViewport
        let canvas: LeadSheetCanvasUIKitView
        let inkCanvas: LeadSheetScopedInkCanvasView
    }

    private func nextMainTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    private func makeHost(
        withRenderedChord: Bool = false,
        renderedChordText: String = "Cmaj7/E",
        style: ChartLayoutStyle = .simpleChordSheet,
        inputEnvironment: LeadSheetLiveInkInputPolicy.RuntimeEnvironment = .device
    ) async throws -> Host {
        var chart = Chart.draft(title: "Document navigation", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 32)
        if withRenderedChord {
            let symbol = try XCTUnwrap(ChordRecognitionCompendium.match(renderedChordText)?.symbol)
            _ = try XCTUnwrap(chart.appendRecognizedChordEvent(symbol, rawInput: renderedChordText,
                to: chart.measures[0].id, atFraction: 0.15))
            chart.systems[0].measures[0].chordEvents[0].sourceInkData = sourceDrawing().dataRepresentation()
        }
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: documentSize),
            chordInkRecognizer: ChordInkMaximumTrustRecognizer(),
            inputEnvironment: inputEnvironment)
        canvas.recognizesChordInk = false
        canvas.chart = chart
        canvas.interactionMode = .chordEntry
        let viewport = LeadSheetDocumentViewport(documentView: canvas)
        viewport.frame = CGRect(origin: .zero, size: viewportSize)
        let controller = UIViewController()
        controller.view.addSubview(viewport)
        let window = UIWindow(frame: CGRect(origin: .zero, size: viewportSize))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        viewport.update(documentID: chart.id, documentSize: documentSize, interactionMode: .chordEntry)
        viewport.layoutIfNeeded()
        canvas.setNeedsLayout()
        canvas.layoutIfNeeded()
        let ink = try XCTUnwrap(canvas.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.first)
        // Canvas visibility and responder admission finish after the representable turn.
        await nextMainTurn()
        ink.drawingPolicy = .pencilOnly
        XCTAssertFalse(ink.isHidden)
        XCTAssertTrue(ink.isUserInteractionEnabled)
        return Host(window: window, viewport: viewport, canvas: canvas, inkCanvas: ink)
    }

    private func setMode(_ mode: EditorCanvasMode, on host: Host) async {
        host.canvas.interactionMode = mode
        host.viewport.update(documentID: host.canvas.chart.id, documentSize: documentSize, interactionMode: mode)
        host.viewport.layoutIfNeeded()
        host.canvas.setNeedsLayout()
        host.canvas.layoutIfNeeded()
        await nextMainTurn()
        // The simulator deliberately permits finger ink. This fixture checks
        // the physical iPad's Pencil-only routing without changing that policy.
        host.inkCanvas.drawingPolicy = .pencilOnly
    }

    private func layout(for host: Host) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: host.canvas.chart, pageSize: documentSize,
            includesChordInkContinuationLanes: host.canvas.interactionMode.allowsChordInkEditing)
    }

    private func firstWritingPoint(in host: Host) throws -> CGPoint {
        let visibleDocument = host.canvas.convert(host.viewport.bounds, from: host.viewport)
        let visibleInk = host.inkCanvas.convert(visibleDocument, from: host.canvas)
        let frame = try XCTUnwrap(host.inkCanvas.localInputFrames.map {
            $0.intersection(visibleInk)
        }.first { !$0.isNull && !$0.isEmpty })
        return host.inkCanvas.convert(CGPoint(x: frame.midX,
            y: frame.minY + min(20, frame.height / 2)), to: host.canvas)
    }

    private func verticalPan(in viewport: LeadSheetDocumentViewport) throws -> UIPanGestureRecognizer {
        try XCTUnwrap(viewport.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }
            .first { $0.name == "LeadSheetDocumentVerticalScroll" })
    }

    private func receives(_ gesture: UIGestureRecognizer, touchType: UITouch.TouchType,
        at point: CGPoint, in coordinateView: UIView) throws -> Bool {
        let touch = NavigationTouchFixture(type: touchType, point: point, coordinateView: coordinateView)
        return try XCTUnwrap(gesture.delegate?.gestureRecognizer?(gesture, shouldReceive: touch),
            "The installed recognizer must expose a live touch-routing delegate")
    }

    private func sourceDrawing() -> PKDrawing {
        let points = [CGPoint(x: 24, y: 24), CGPoint(x: 40, y: 12), CGPoint(x: 52, y: 40)]
            .enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index) * 0.01,
                    size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 10)),
            transform: .identity, mask: nil, randomSeed: 17)])
    }
}

@MainActor
private final class NavigationTouchFixture: UITouch {
    let simulatedType: UITouch.TouchType
    let point: CGPoint
    let coordinateView: UIView

    init(type: UITouch.TouchType, point: CGPoint, coordinateView: UIView) {
        simulatedType = type
        self.point = point
        self.coordinateView = coordinateView
        super.init()
    }

    override var type: UITouch.TouchType { simulatedType }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}

@MainActor
private final class NavigationPanFixture: UIPanGestureRecognizer {
    var simulatedState: UIGestureRecognizer.State = .possible
    var movement = CGPoint.zero

    override var state: UIGestureRecognizer.State {
        get { simulatedState }
        set { simulatedState = newValue }
    }
    override var numberOfTouches: Int { 1 }
    override func translation(in view: UIView?) -> CGPoint { movement }
}

@MainActor
private final class NavigationTapFixture: UITapGestureRecognizer {
    let point: CGPoint
    let coordinateView: UIView

    init(point: CGPoint, coordinateView: UIView) {
        self.point = point
        self.coordinateView = coordinateView
        super.init(target: nil, action: nil)
    }

    override var state: UIGestureRecognizer.State {
        get { .ended }
        set { }
    }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}
#endif
