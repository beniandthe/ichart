#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class FreeInkArticulationCanvasTests: XCTestCase {
    func testAutomaticCandidateClaimsOnlyNewIsolatedInk() throws {
        let first = accent(at: CGPoint(x: 6, y: 30), seed: 1)
        let last = accent(at: CGPoint(x: 100, y: 30), seed: 3)
        let drawing = PKDrawing(strokes: [first, last])

        XCTAssertNil(FreeInkArticulationSourceInk.automaticCandidate(in: drawing, firstNewStrokeIndex: 2))
        let candidate = try XCTUnwrap(FreeInkArticulationSourceInk.automaticCandidate(
            in: drawing, firstNewStrokeIndex: 1))
        XCTAssertEqual(candidate.kind, .accent)
        assertStrokes(candidate.source, equalTo: [last])
        assertStrokes(candidate.remaining, equalTo: [first])

        let crossing = stroke([CGPoint(x: 94, y: 37), CGPoint(x: 132, y: 37)], seed: 4)
        XCTAssertNil(FreeInkArticulationSourceInk.automaticCandidate(
            in: PKDrawing(strokes: [first, crossing, last]), firstNewStrokeIndex: 2))
    }

    func testRestorationFollowsTheAuthoredMeasureAfterReflow() throws {
        let authoredMeasureID = UUID()
        let otherMeasureID = UUID()
        let sourceStaff = CGRect(x: 50, y: 140, width: 100, height: 40)
        let movedStaff = CGRect(x: 15, y: 310, width: 120, height: 50)
        let source = try XCTUnwrap(PersistentInkMeasureAnchor(
            measureID: authoredMeasureID, frame: sourceStaff, staffFrame: sourceStaff))
        let moved = try XCTUnwrap(PersistentInkMeasureAnchor(
            measureID: authoredMeasureID, frame: movedStaff, staffFrame: movedStaff))
        let other = try XCTUnwrap(PersistentInkMeasureAnchor(
            measureID: otherMeasureID, frame: sourceStaff, staffFrame: sourceStaff))
        let sourceSpace = PersistentInkCoordinateSpace(width: 350, height: 400, measureAnchors: [source])
        let targetSpace = PersistentInkCoordinateSpace(width: 250, height: 500, measureAnchors: [other, moved])
        let mark = accent(at: CGPoint(x: 75, y: 150), seed: 10)
        let drawing = PKDrawing(strokes: [mark])

        let restored = try XCTUnwrap(FreeInkArticulationSourceInk.restore(
            drawing, source: sourceSpace, destination: targetSpace))
        let restoredStroke = try XCTUnwrap(restored.strokes.first)

        XCTAssertEqual(restored.strokes.count, 1)
        XCTAssertEqual(restoredStroke.randomSeed, mark.randomSeed)
        for (before, after) in zip(mark.path, restoredStroke.path) {
            let expectedX = movedStaff.minX + (before.location.x - sourceStaff.minX) * 1.2
            let expectedY = movedStaff.minY + (before.location.y - sourceStaff.minY) * 1.25
            let point = after.location.applying(restoredStroke.transform)
            XCTAssertEqual(point.x, expectedX, accuracy: 0.01)
            XCTAssertEqual(point.y, expectedY, accuracy: 0.01)
        }
        let missingMeasure = PersistentInkCoordinateSpace(width: 250, height: 500, measureAnchors: [other])
        XCTAssertNil(FreeInkArticulationSourceInk.restore(
            drawing, source: sourceSpace, destination: missingMeasure))
    }

    func testCanvasRendersSelectsMovesDeletesAndRestoresArticulation() async throws {
        let pageSize = CGSize(width: 1_200, height: 1_200)
        var chart = Chart.draft(title: "Free Ink articulation", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 4)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let first = try XCTUnwrap(layout.systems.first?.measures.first)
        let staffCenter = CGPoint(x: first.staffFrame.midX - pageFrame.minX,
            y: first.staffFrame.midY - pageFrame.minY)
        let mark = accent(at: CGPoint(x: staffCenter.x - 12, y: staffCenter.y - 110), seed: 1)
        let nearby = stroke([
            CGPoint(x: staffCenter.x + 24, y: staffCenter.y - 9),
            CGPoint(x: staffCenter.x + 35, y: staffCenter.y + 8)
        ], seed: 2)
        let source = PKDrawing(strokes: [nearby])
        chart.pageHandwrittenNotationData = source.dataRepresentation()
        chart.pageHandwrittenNotationCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: layout, relativeTo: pageFrame)
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
        view.chart = chart
        view.interactionMode = .freeHand
        let controller = UIViewController()
        controller.view = view
        let window = UIWindow(frame: view.frame)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let authoring = try XCTUnwrap(view.subviews.compactMap { $0 as? PKCanvasView }.last)
        assertStrokes(authoring.drawing, equalTo: source.strokes)
        let convertedMark = expectation(description: "Automatic Free Ink conversion")
        var published: [Chart] = []
        var didNotifyBeforePublication = false
        view.onFreeInkArticulationWillSave = { didNotifyBeforePublication = true }
        view.onChartChanged = { chart in
            published.append(chart)
            if !chart.freeInkArticulations.isEmpty {
                XCTAssertTrue(didNotifyBeforePublication)
                convertedMark.fulfill()
            }
        }
        view.canvasViewDidBeginUsingTool(authoring)
        authoring.drawing = PKDrawing(strokes: [nearby, mark])
        view.canvasViewDrawingDidChange(authoring)
        XCTAssertTrue(view.chart.freeInkArticulations.isEmpty)
        view.canvasViewDidEndUsingTool(authoring)
        await fulfillment(of: [convertedMark], timeout: 4)

        XCTAssertEqual(published.filter { !$0.freeInkArticulations.isEmpty }.count, 1)
        let converted = try XCTUnwrap(published.last)
        let articulation = try XCTUnwrap(converted.freeInkArticulations.first)
        XCTAssertEqual(articulation.kind, .accent)
        XCTAssertNil(articulation.measureID)
        XCTAssertNil(articulation.attachment)
        XCTAssertNotNil(articulation.pagePoint)
        XCTAssertEqual(articulation.pagePoint, articulation.sourcePagePoint)
        assertStrokes(try PKDrawing(data: articulation.sourceInkData), equalTo: [mark])
        assertStrokes(try PKDrawing(data: XCTUnwrap(converted.pageHandwrittenNotationData)),
            equalTo: [nearby])
        assertStrokes(authoring.drawing, equalTo: [nearby])

        view.onChartChanged = { published.append($0) }
        view.interactionMode = .browse
        view.layoutIfNeeded()
        let floatingTarget = try XCTUnwrap(FreeInkArticulationPlacement.target(for: articulation,
            chart: view.chart, pageLayout: layout))
        XCTAssertTrue(view.handleFreeInkArticulationTap(at: floatingTarget.center))
        XCTAssertEqual(view.selectedFreeInkArticulationID, articulation.id)
        let deleteButton = try XCTUnwrap(view.subviews.compactMap { $0 as? UIButton }.first {
            $0.accessibilityIdentifier == "free-ink-articulation-delete"
        })
        XCTAssertFalse(deleteButton.isHidden)
        XCTAssertEqual(deleteButton.accessibilityLabel, "Delete accent")
        XCTAssertFalse(deleteButton.frame.contains(floatingTarget.center))
        XCTAssertTrue(view.hitTest(CGPoint(x: deleteButton.frame.midX, y: deleteButton.frame.midY),
            with: nil) === deleteButton)
        XCTAssertTrue(view.beginFreeInkArticulationDrag(at: floatingTarget.center))
        XCTAssertTrue(deleteButton.isHidden)
        let dragOverlay = try XCTUnwrap(view.layer.sublayers?.first { $0.name == "free-ink-articulation-drag" })
        let dragGlyph = try XCTUnwrap(dragOverlay.sublayers?.first { $0.name == "glyph" })
        let guideLine = try XCTUnwrap(dragOverlay.sublayers?.first { $0.name == "guide" } as? CAShapeLayer)
        XCTAssertNotNil(dragGlyph.contents)
        XCTAssertEqual(dragGlyph.position, floatingTarget.center)
        XCTAssertTrue(guideLine.isHidden)
        view.layer.displayIfNeeded()
        let writeCountBeforeDrag = published.count
        let staffPoint = CGPoint(x: first.staffFrame.midX, y: first.staffFrame.midY)
        for offset in 1...20 {
            let sample = CGPoint(x: staffPoint.x + CGFloat(offset) / 2, y: staffPoint.y)
            let match = try XCTUnwrap(view.updateFreeInkArticulationDrag(to: sample))
            XCTAssertEqual(dragGlyph.position.x, sample.x, accuracy: 0.01)
            XCTAssertEqual(dragGlyph.position.y, sample.y, accuracy: 0.01)
            let path = try XCTUnwrap(guideLine.path)
            XCTAssertEqual(path.currentPoint.x + guideLine.frame.minX, match.guidePoint.x, accuracy: 0.01)
            XCTAssertEqual(path.currentPoint.y + guideLine.frame.minY, match.guidePoint.y, accuracy: 0.01)
            XCTAssertFalse(guideLine.isHidden)
            XCTAssertFalse(view.layer.needsDisplay(), "A drag sample must not invalidate the chart backing")
        }
        XCTAssertEqual(published.count, writeCountBeforeDrag)
        let guide = try XCTUnwrap(view.updateFreeInkArticulationDrag(to: staffPoint))
        XCTAssertEqual(guide.measureID, first.sourceMeasureID)
        XCTAssertTrue(first.staffFrame.contains(guide.guidePoint))
        XCTAssertEqual(view.chart.freeInkArticulations, [articulation])
        XCTAssertNil(view.updateFreeInkArticulationDrag(to: floatingTarget.center))
        XCTAssertTrue(guideLine.isHidden)
        XCTAssertEqual(view.chart.freeInkArticulations, [articulation])
        XCTAssertEqual(view.updateFreeInkArticulationDrag(to: staffPoint), guide)
        XCTAssertTrue(view.endFreeInkArticulationDrag(at: staffPoint))
        XCTAssertNil(dragOverlay.superlayer)
        XCTAssertEqual(published.count, writeCountBeforeDrag + 1)
        let moved = try XCTUnwrap(view.chart.freeInkArticulations.first)
        XCTAssertEqual(moved.measureID, first.sourceMeasureID)
        XCTAssertEqual(moved.attachment, guide.attachment)
        XCTAssertNil(view.updateFreeInkArticulationDrag(to: staffPoint))
        guard case .staff = moved.attachment else { return XCTFail("Expected staff attachment") }
        XCTAssertEqual(moved.sourcePagePoint, articulation.sourcePagePoint)
        XCTAssertEqual(moved.sourceInkData, articulation.sourceInkData)
        XCTAssertEqual(view.chart.pageHandwrittenNotationData, converted.pageHandwrittenNotationData)
        XCTAssertEqual(view.selectedFreeInkArticulationID, moved.id)
        let movedTarget = try XCTUnwrap(FreeInkArticulationPlacement.target(for: moved,
            chart: view.chart, pageLayout: layout))
        XCTAssertTrue(view.beginFreeInkArticulationDrag(at: movedTarget.center))
        XCTAssertNotNil(view.updateFreeInkArticulationDrag(to: movedTarget.center))
        view.cancelFreeInkArticulationDrag()
        XCTAssertNil(dragOverlay.superlayer)
        XCTAssertNil(view.updateFreeInkArticulationDrag(to: movedTarget.center))
        XCTAssertEqual(view.chart.freeInkArticulations, [moved])
        XCTAssertFalse(deleteButton.frame.contains(movedTarget.center))
        XCTAssertFalse(view.handleFreeInkArticulationTap(at: .zero))
        XCTAssertTrue(deleteButton.isHidden)
        XCTAssertTrue(view.handleFreeInkArticulationTap(at: movedTarget.center))

        var undoAvailability: [Bool] = []
        view.onFreeInkArticulationDeletionAvailabilityChanged = { undoAvailability.append($0) }
        view.onChartChanged = { chart in
            XCTAssertTrue(didNotifyBeforePublication)
            didNotifyBeforePublication = false
            published.append(chart)
        }
        didNotifyBeforePublication = false
        deleteButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(view.chart.freeInkArticulations.isEmpty)
        XCTAssertEqual(view.chart.pageHandwrittenNotationData, converted.pageHandwrittenNotationData)
        XCTAssertNil(view.selectedFreeInkArticulationID)
        XCTAssertTrue(deleteButton.isHidden)
        XCTAssertEqual(undoAvailability, [true])
        XCTAssertTrue(view.undoFreeInkArticulationDeletion())
        XCTAssertEqual(view.chart.freeInkArticulations, [moved])
        XCTAssertEqual(view.selectedFreeInkArticulationID, moved.id)
        XCTAssertEqual(undoAvailability, [true, false])
        XCTAssertFalse(view.undoFreeInkArticulationDeletion())

        view.onChartChanged = { published.append($0) }
        XCTAssertTrue(view.beginFreeInkArticulationDrag(at: movedTarget.center))
        XCTAssertNotNil(view.updateFreeInkArticulationDrag(to: movedTarget.center))
        XCTAssertTrue(view.endFreeInkArticulationDrag(at: floatingTarget.center))
        let floated = try XCTUnwrap(view.chart.freeInkArticulations.first)
        XCTAssertNil(floated.measureID)
        XCTAssertNil(floated.attachment)
        XCTAssertEqual(floated.pagePoint, articulation.pagePoint)
        XCTAssertEqual(floated.sourceInkData, articulation.sourceInkData)
        view.interactionMode = .freeHand
        view.layoutIfNeeded()
        XCTAssertTrue(view.restoreFreeInkArticulation(articulationID: articulation.id))
        let restored = try XCTUnwrap(published.last)
        XCTAssertTrue(restored.freeInkArticulations.isEmpty)
        assertStrokes(try PKDrawing(data: XCTUnwrap(restored.pageHandwrittenNotationData)),
            equalTo: [nearby, mark])
        assertStrokes(authoring.drawing, equalTo: [nearby, mark])
    }

    func testSimpleCanvasConvertsAndRestoresLessExactAccents() async throws {
        try await assertLessExactAccentsOnCanvas(style: .simpleChordSheet)
    }

    func testRhythmCanvasConvertsAndRestoresLessExactAccents() async throws {
        try await assertLessExactAccentsOnCanvas(style: .rhythmSectionSheet)
    }

    private func assertLessExactAccentsOnCanvas(style: ChartLayoutStyle) async throws {
        let pageSize = CGSize(width: 1_200, height: 1_200)
        var chart = Chart.draft(title: "Free Ink accent variations", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 4)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(chart.appendRecognizedChord(
            ChordSymbol(root: .c, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil),
            rawInput: "C", to: measureID, atFraction: 0.4
        ))
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let page = try XCTUnwrap(layout.pages.first)
        let chord = try XCTUnwrap(layout.systems.first?.measures.first?.chordLayouts.first)
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let aboveChord = CGPoint(x: chord.frame.midX, y: chord.frame.minY - 4)
        let openSpace = CGPoint(x: page.frame.midX, y: page.frame.maxY - 90)

        func path(around anchor: CGPoint, offsets: [(CGFloat, CGFloat)], seed: UInt32,
            time: TimeInterval? = nil) -> PKStroke {
            stroke(offsets.map { x, y in
                CGPoint(x: anchor.x - pageFrame.minX + x, y: anchor.y - pageFrame.minY + y)
            }, seed: seed, creationTime: time)
        }
        let unrelated = path(around: openSpace, offsets: [(42, -4), (50, 7), (48, 13)], seed: 40)
        let rounded = path(around: openSpace,
            offsets: [(-12, -7), (0, -0.5), (12, 0), (0, 4), (-12, 7)], seed: 41)
        let split = [
            path(around: aboveChord, offsets: [(-12, -7), (0, -3.5), (12, 0)], seed: 42, time: 42),
            path(around: aboveChord, offsets: [(-10, 7), (0, 3.8), (7.8, 1.1)], seed: 43, time: 42.32)
        ]
        chart.pageHandwrittenNotationData = PKDrawing(strokes: [unrelated]).dataRepresentation()
        chart.pageHandwrittenNotationCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: layout, relativeTo: pageFrame)

        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
        view.chart = chart
        view.interactionMode = .freeHand
        let controller = UIViewController()
        controller.view = view
        let window = UIWindow(frame: view.frame)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        view.layoutIfNeeded()
        let authoring = try XCTUnwrap(view.subviews.compactMap { $0 as? PKCanvasView }.last)
        assertStrokes(authoring.drawing, equalTo: [unrelated])

        func write(_ strokes: [PKStroke], expecting count: Int) async {
            let conversion = expectation(description: "Free Ink renders accent \(count) in \(style)")
            view.onChartChanged = { chart in
                if chart.freeInkArticulations.count == count { conversion.fulfill() }
            }
            // Deliver a separate tool cycle for each leg, just as PencilKit
            // does after a pen lift in the middle of the mark.
            for stroke in strokes {
                view.canvasViewDidBeginUsingTool(authoring)
                authoring.drawing = PKDrawing(strokes: authoring.drawing.strokes + [stroke])
                view.canvasViewDrawingDidChange(authoring)
                view.canvasViewDidEndUsingTool(authoring)
            }
            XCTAssertEqual(view.chart.freeInkArticulations.count, count - 1)
            await fulfillment(of: [conversion], timeout: 4)
            view.onChartChanged = nil
        }

        await write([rounded], expecting: 1)
        let floating = try XCTUnwrap(view.chart.freeInkArticulations.first)
        XCTAssertEqual(floating.kind, .accent)
        XCTAssertNil(floating.measureID)
        XCTAssertNil(floating.attachment)
        XCTAssertNotNil(floating.pagePoint)
        assertStrokes(try PKDrawing(data: floating.sourceInkData), equalTo: [rounded])

        await write(split, expecting: 2)
        let attached = try XCTUnwrap(view.chart.freeInkArticulations.last)
        XCTAssertEqual(attached.kind, .accent)
        XCTAssertEqual(attached.measureID, measureID)
        XCTAssertEqual(attached.attachment, .chord(id: chord.id))
        assertStrokes(try PKDrawing(data: attached.sourceInkData), equalTo: split)
        assertStrokes(authoring.drawing, equalTo: [unrelated])
        assertStrokes(try PKDrawing(data: XCTUnwrap(view.chart.pageHandwrittenNotationData)),
            equalTo: [unrelated])

        let snapshot = ChartLibrarySnapshot(charts: [view.chart], selectedChartID: view.chart.id, entitlements: .free)
        let reopened = try ChartPersistenceCoders.decoder.decode(ChartLibrarySnapshot.self,
            from: ChartPersistenceCoders.encoder.encode(snapshot))
        view.chart = try XCTUnwrap(reopened.charts.first)
        view.layoutIfNeeded()
        XCTAssertEqual(view.chart.freeInkArticulations, [floating, attached])
        XCTAssertTrue(view.restoreFreeInkArticulation(articulationID: floating.id))
        XCTAssertTrue(view.restoreFreeInkArticulation(articulationID: attached.id))
        XCTAssertTrue(view.chart.freeInkArticulations.isEmpty)
        let restored = [unrelated, rounded] + split
        assertStrokes(authoring.drawing, equalTo: restored)
        assertStrokes(try PKDrawing(data: XCTUnwrap(view.chart.pageHandwrittenNotationData)), equalTo: restored)
    }

    func testTapChoosesTheNearestMarkWhenTouchTargetsOverlap() throws {
        let pageSize = CGSize(width: 1_200, height: 1_200)
        var chart = Chart.draft(title: "Overlapping touch targets", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 4)
        let first = FreeInkArticulation(kind: .accent, sourceInkData: Data(),
            pagePoint: FreeInkArticulationPagePoint(pageIndex: 0, x: 200, y: 200))
        let second = FreeInkArticulation(kind: .fermata, sourceInkData: Data(),
            pagePoint: FreeInkArticulationPagePoint(pageIndex: 0, x: 200, y: 208))
        chart.freeInkArticulations = [first, second]
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
        view.chart = chart
        view.layoutIfNeeded()
        let firstCenter = try XCTUnwrap(FreeInkArticulationPlacement.target(for: first,
            chart: chart, pageLayout: layout)).center
        XCTAssertTrue(view.handleFreeInkArticulationTap(at: firstCenter))
        XCTAssertEqual(view.selectedFreeInkArticulationID, first.id)
        let deleteButton = try XCTUnwrap(view.subviews.compactMap { $0 as? UIButton }.first {
            $0.accessibilityIdentifier == "free-ink-articulation-delete"
        })
        deleteButton.sendActions(for: .touchUpInside)
        XCTAssertEqual(view.chart.freeInkArticulations, [second])

        // A subsequent chart edit may remove or change the original anchor.
        var edited = view.chart
        edited.title = "Updated engraving"
        view.chart = edited
        XCTAssertFalse(view.undoFreeInkArticulationDeletion())
        XCTAssertEqual(view.chart.freeInkArticulations, [second])
    }

    func testMarcatoRequiresAnAnchorToConvertAndCanFloatAfterDragging() async throws {
        let pageSize = CGSize(width: 1_200, height: 1_200)
        var chart = Chart.draft(title: "Marcato anchor", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 4)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(chart.appendRecognizedChord(
            ChordSymbol(root: .c, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil),
            rawInput: "C", to: measureID, atFraction: 0.4
        ))
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let chord = try XCTUnwrap(measure.chordLayouts.first)
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let floatingPoint = CGPoint(x: chord.frame.midX, y: chord.frame.minY - 72)
        let chordPoint = CGPoint(x: chord.frame.midX, y: chord.frame.minY - 4)
        let inkMeasure = try XCTUnwrap(layout.systems.first?.measures.dropFirst().first)
        let staff = inkMeasure.staffFrame
        let staffLines = try XCTUnwrap(layout.systems.first?.staffLineYPositions)
        let firstStaffLine = try XCTUnwrap(staffLines.first)
        let nextStaffLine = try XCTUnwrap(staffLines.dropFirst().first)
        let staffSpace = nextStaffLine - firstStaffLine
        XCTAssertGreaterThan(staffSpace, 0)
        // Keep the fixture's staff ink and caret near one another at the
        // actual spacing. Fixed 20/29-point offsets cease to be nearby at
        // the compact staff's 6-point line spacing.
        let staffPoint = CGPoint(x: staff.midX, y: staff.minY + staffSpace * 0.4)
        let staffInk = stroke([
            CGPoint(x: staff.midX - pageFrame.minX, y: staff.minY + staffSpace * 2 - pageFrame.minY),
            CGPoint(x: staff.midX - pageFrame.minX, y: staff.minY + staffSpace * 3 - pageFrame.minY)
        ], seed: 20)

        func marcato(near center: CGPoint, seed: UInt32, scale: CGFloat = 1) -> PKStroke {
            let x = center.x - pageFrame.minX
            let y = center.y - pageFrame.minY
            return stroke([CGPoint(x: x - 12 * scale, y: y + 7 * scale), CGPoint(x: x - 6 * scale, y: y),
                CGPoint(x: x, y: y - 7 * scale), CGPoint(x: x + 6 * scale, y: y),
                CGPoint(x: x + 12 * scale, y: y + 7 * scale)], seed: seed)
        }
        let floating = marcato(near: floatingPoint, seed: 21)
        // Start at the tip, retrace the left leg, then draw the longer right leg.
        let retracedCaret: [(CGFloat, CGFloat)] = [
            (0.24, -4.85), (-2.63, -1.51), (-4.43, 0.87), (-1.10, -3.15),
            (-0.29, -4.79), (1.62, -0.87), (4.43, 4.85)
        ]
        let anchored = stroke(retracedCaret.map { x, y in
            CGPoint(x: chordPoint.x - pageFrame.minX + x, y: chordPoint.y - pageFrame.minY + y)
        }, seed: 22)
        // The staff-only gesture keeps its nominal 2.4-by-1.4 staff-space
        // shape. Floating and chord gestures retain their original raw paths.
        let aboveStaffInk = marcato(near: staffPoint, seed: 23, scale: staffSpace / 10)
        let staffCaretBounds = PKDrawing(strokes: [aboveStaffInk]).bounds
            .offsetBy(dx: pageFrame.minX, dy: pageFrame.minY)
        let fullStaffInput = PKDrawing(strokes: [staffInk, floating, aboveStaffInk])
        let staffCandidate = FreeInkArticulationSourceInk.automaticCandidate(
            in: fullStaffInput, firstNewStrokeIndex: 2)
        let centerline = InkBounds.enclosing(PencilKitInkAdapter.inkStroke(
            from: aboveStaffInk, timelineOrigin: nil).points)
        let isolationClearance = CGFloat(max(centerline.width, centerline.height) * 0.22)
        // The real SourceInk adapter passes old/noneligible renderBounds to
        // the isolation guard. Both witnesses therefore use the same bounds.
        let stemBounds = staffInk.renderBounds
        let isolationMargin = stemBounds.minY - CGFloat(centerline.maxY) - isolationClearance
        let localCaretBounds = PKDrawing(strokes: [aboveStaffInk]).bounds
        let attachmentReach = staffSpace + min(staffSpace, localCaretBounds.height / 2)
        let attachmentMargin = localCaretBounds.midY + attachmentReach - stemBounds.minY

        let margins: [String: Any] = [
            "staffSpace": Double(staffSpace),
            "isolationMargin": Double(isolationMargin),
            "attachmentMargin": Double(attachmentMargin),
            "candidateIsMarcato": staffCandidate?.kind == .marcato
        ]
        let admissionEvidence = XCTAttachment(data: try JSONSerialization.data(withJSONObject: margins,
            options: [.prettyPrinted, .sortedKeys]), uniformTypeIdentifier: "public.json")
        admissionEvidence.name = "compact-marcato-admission-margins"
        admissionEvidence.lifetime = .keepAlways
        add(admissionEvidence)
        XCTAssertGreaterThan(isolationMargin, 0.5, "Fixture must visibly clear the existing-ink isolation guard")
        XCTAssertGreaterThan(attachmentMargin, 0.5, "Fixture must remain visibly inside the concrete-ink attachment reach")
        let concreteStaffCandidate = try XCTUnwrap(staffCandidate,
            "The complete current drawing must offer one fresh isolated marcato before mounted conversion")
        XCTAssertEqual(concreteStaffCandidate.kind, .marcato)
        assertStrokes(concreteStaffCandidate.source, equalTo: [aboveStaffInk])
        assertStrokes(concreteStaffCandidate.remaining, equalTo: [staffInk, floating])
        let concreteStaffAnchor = try XCTUnwrap(FreeInkArticulationPlacement.attachment(
            near: CGPoint(x: staffCaretBounds.midX, y: staffCaretBounds.midY),
            chart: chart, pageLayout: layout,
            staffInkBounds: [staffInk.renderBounds.offsetBy(dx: pageFrame.minX, dy: pageFrame.minY)],
            allowsBareStaff: false, staffInkVerticalAllowance: staffCaretBounds.height / 2
        ), "The staff-anchor fixture must establish a real nearby ink anchor before testing conversion")
        XCTAssertEqual(concreteStaffAnchor.measureID, inkMeasure.sourceMeasureID)
        guard case .staff = concreteStaffAnchor.attachment else {
            return XCTFail("The staff-anchor fixture must not use a chord or note anchor")
        }
        XCTAssertEqual(FreeInkArticulationSourceInk.automaticCandidate(
            in: PKDrawing(strokes: [floating]), firstNewStrokeIndex: 0)?.kind, .marcato)

        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
        view.chart = chart
        view.interactionMode = .freeHand
        let controller = UIViewController()
        controller.view = view
        let window = UIWindow(frame: view.frame)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        view.layoutIfNeeded()
        let authoring = try XCTUnwrap(view.subviews.compactMap { $0 as? PKCanvasView }.last)

        func write(_ strokes: [PKStroke]) {
            view.canvasViewDidBeginUsingTool(authoring)
            authoring.drawing = PKDrawing(strokes: strokes)
            view.canvasViewDrawingDidChange(authoring)
            view.canvasViewDidEndUsingTool(authoring)
        }

        let unexpectedConversion = expectation(description: "Open-space marcato should remain ink")
        unexpectedConversion.isInverted = true
        view.onFreeInkArticulationWillSave = { unexpectedConversion.fulfill() }
        write([staffInk, floating])
        await fulfillment(of: [unexpectedConversion], timeout: 1.15)
        XCTAssertTrue(view.chart.freeInkArticulations.isEmpty)
        assertStrokes(authoring.drawing, equalTo: [staffInk, floating])

        let conversion = expectation(description: "Marcato attaches to the chord")
        view.onFreeInkArticulationWillSave = nil
        view.onChartChanged = { chart in
            if !chart.freeInkArticulations.isEmpty { conversion.fulfill() }
        }
        write([staffInk, floating, anchored])
        await fulfillment(of: [conversion], timeout: 4)
        let mark = try XCTUnwrap(view.chart.freeInkArticulations.first)
        XCTAssertEqual(mark.kind, .marcato)
        XCTAssertEqual(mark.attachment, .chord(id: chord.id))
        assertStrokes(try PKDrawing(data: mark.sourceInkData), equalTo: [anchored])
        assertStrokes(try PKDrawing(data: XCTUnwrap(view.chart.pageHandwrittenNotationData)),
            equalTo: [staffInk, floating])

        let inkConversion = expectation(description: "Marcato attaches to existing staff ink")
        view.onChartChanged = { chart in
            if chart.freeInkArticulations.count == 2 { inkConversion.fulfill() }
        }
        write([staffInk, floating, aboveStaffInk])
        await fulfillment(of: [inkConversion], timeout: 4)
        view.onChartChanged = nil
        let inkMark = try XCTUnwrap(view.chart.freeInkArticulations.last)
        XCTAssertEqual(inkMark.kind, .marcato)
        XCTAssertEqual(inkMark.measureID, inkMeasure.sourceMeasureID)
        guard case .staff = inkMark.attachment else { return XCTFail("Expected staff ink attachment") }
        assertStrokes(try PKDrawing(data: inkMark.sourceInkData), equalTo: [aboveStaffInk])
        assertStrokes(try PKDrawing(data: XCTUnwrap(view.chart.pageHandwrittenNotationData)),
            equalTo: [staffInk, floating])

        view.interactionMode = .browse
        view.layoutIfNeeded()
        let target = try XCTUnwrap(FreeInkArticulationPlacement.target(for: mark, chart: view.chart, pageLayout: layout))
        XCTAssertTrue(view.handleFreeInkArticulationTap(at: target.center))
        XCTAssertTrue(view.beginFreeInkArticulationDrag(at: target.center))
        XCTAssertNil(view.updateFreeInkArticulationDrag(to: floatingPoint))
        XCTAssertTrue(view.endFreeInkArticulationDrag(at: floatingPoint))
        let floated = try XCTUnwrap(view.chart.freeInkArticulations.first)
        XCTAssertNil(floated.attachment)
        XCTAssertEqual(floated.sourceInkData, mark.sourceInkData)

        XCTAssertTrue(view.beginFreeInkArticulationDrag(at: floatingPoint))
        XCTAssertEqual(view.updateFreeInkArticulationDrag(to: chordPoint)?.attachment, .chord(id: chord.id))
        XCTAssertTrue(view.endFreeInkArticulationDrag(at: chordPoint))
        XCTAssertEqual(view.chart.freeInkArticulations.first?.attachment, .chord(id: chord.id))

        let saved = ChartLibrarySnapshot(charts: [view.chart], selectedChartID: view.chart.id, entitlements: .free)
        let compatibilityFixture = XCTAttachment(data: try ChartPersistenceCoders.encoder.encode(saved),
            uniformTypeIdentifier: "public.json")
        compatibilityFixture.name = "marcato-legacy-open"
        compatibilityFixture.lifetime = .keepAlways
        add(compatibilityFixture)
    }

    private func accent(at origin: CGPoint, seed: UInt32) -> PKStroke {
        let offsets: [(CGFloat, CGFloat)] = [(0, 0), (12, 3.3), (24, 7), (13, 10.4), (0, 14)]
        return stroke(offsets.map { CGPoint(x: origin.x + $0.0, y: origin.y + $0.1) }, seed: seed)
    }

    private func stroke(_ points: [CGPoint], seed: UInt32, creationTime: TimeInterval? = nil) -> PKStroke {
        let path = points.enumerated().map { offset, point in
            PKStrokePoint(location: point, timeOffset: Double(offset) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 0.8, force: 0.7,
                azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: path,
                creationDate: Date(timeIntervalSinceReferenceDate: creationTime ?? Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)
    }

    private func assertStrokes(_ actual: PKDrawing, equalTo expected: [PKStroke],
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.strokes.count, expected.count, file: file, line: line)
        for (stroke, original) in zip(actual.strokes, expected) {
            XCTAssertEqual(stroke.randomSeed, original.randomSeed, file: file, line: line)
            XCTAssertEqual(stroke.transform, original.transform, file: file, line: line)
            XCTAssertEqual(stroke.path.creationDate, original.path.creationDate, file: file, line: line)
            XCTAssertEqual(stroke.path.map(\.location), original.path.map(\.location), file: file, line: line)
            XCTAssertEqual(stroke.path.map(\.timeOffset), original.path.map(\.timeOffset), file: file, line: line)
        }
    }
}
#endif
