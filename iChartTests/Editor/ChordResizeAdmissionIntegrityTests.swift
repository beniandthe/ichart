#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class ChordResizeAdmissionIntegrityTests: XCTestCase {
    func testPendingResizeCancelsWhenItsChordMovesToAnotherMeasure() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            try assertGeometryChangeCancels(style: style, afterBegan: false, movesOwner: true)
        }
    }

    func testActiveResizeCancelsWhenItsChordMovesToAnotherMeasure() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            try assertGeometryChangeCancels(style: style, afterBegan: true, movesOwner: true)
        }
    }

    func testPendingAndActiveResizeCancelWhenTheSurvivingOwnersMeasureWidthChanges() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for afterBegan in [false, true] {
                try assertGeometryChangeCancels(style: style, afterBegan: afterBegan, movesOwner: false)
            }
        }
    }

    func testInkAndTimestampEchoKeepTheCapturedResizeAndLatestArchive() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let original = try fixture(style: style)
            let host = mount(original)
            defer { host.close() }
            let selected = try XCTUnwrap(original.measures[0].chordEvents.first)
            let neighbor = try XCTUnwrap(original.measures[1].chordEvents.first)
            host.canvas.selectedChordID = selected.id
            let contact = try admit(selected.id, on: host.canvas)
            host.canvas.handleRenderedObjectMovePan(contact.event)
            let preview = try XCTUnwrap(previewLayer(on: host.canvas))

            var incoming = original
            incoming.updatedAt = original.updatedAt.addingTimeInterval(1)
            incoming.pageHandwrittenHeaderData = sourceDrawing(seed: 713).dataRepresentation()
            XCTAssertFalse(LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
                previousChart: original, nextChart: incoming))
            host.canvas.chart = incoming
            XCTAssertNotNil(preview.superlayer, "An ink-only echo must retain valid resize geometry")
            var writes = [Chart]()
            host.canvas.onChartChanged = { writes.append($0) }
            contact.event.point.x -= contact.inwardMovement
            contact.event.simulatedState = .changed
            host.canvas.handleRenderedObjectMovePan(contact.event)
            XCTAssertTrue(writes.isEmpty)
            contact.event.simulatedState = .ended
            host.canvas.handleRenderedObjectMovePan(contact.event)

            XCTAssertEqual(writes.count, 1)
            XCTAssertNil(preview.superlayer)
            let saved = host.canvas.chart
            let resized = try XCTUnwrap(saved.chordEvent(id: selected.id))
            XCTAssertLessThan(try XCTUnwrap(resized.manualHorizontalScale),
                try XCTUnwrap(selected.manualHorizontalScale))
            XCTAssertEqual(saved.measureContainingChordEvent(id: selected.id)?.id, original.measures[0].id)
            XCTAssertEqual(resized.startPosition, selected.startPosition)
            XCTAssertEqual(resized.sourceInkData, selected.sourceInkData)
            XCTAssertEqual(saved.chordEvent(id: neighbor.id), neighbor)
            XCTAssertEqual(saved.measures.map(\.id), original.measures.map(\.id))
            XCTAssertEqual(saved.pageHandwrittenHeaderData, incoming.pageHandwrittenHeaderData)
            XCTAssertEqual(saved.pageHandwrittenNotationData, incoming.pageHandwrittenNotationData)
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(saved))
            XCTAssertEqual(reopened, saved)
        }
    }

    private func assertGeometryChangeCancels(style: ChartLayoutStyle, afterBegan: Bool,
        movesOwner: Bool) throws {
        let original = try fixture(style: style)
        let host = mount(original)
        defer { host.close() }
        let chord = try XCTUnwrap(original.measures[0].chordEvents.first)
        let sourceID = original.measures[0].id
        let destinationID = original.measures[1].id
        host.canvas.selectedChordID = chord.id
        let contact = try admit(chord.id, on: host.canvas)
        var preview: CALayer?
        if afterBegan {
            host.canvas.handleRenderedObjectMovePan(contact.event)
            preview = try XCTUnwrap(previewLayer(on: host.canvas))
        }

        var incoming = original
        if movesOwner {
            XCTAssertTrue(incoming.moveChordEvent(chord.id, to: destinationID, atFraction: 0.25))
            XCTAssertEqual(incoming.measureContainingChordEvent(id: chord.id)?.id, destinationID)
        } else {
            XCTAssertNotNil(incoming.setMeasureManualLayoutWidth(180, for: sourceID))
            XCTAssertEqual(incoming.measureContainingChordEvent(id: chord.id)?.id, sourceID)
        }
        XCTAssertNotNil(incoming.chordEvent(id: chord.id), "The selected chord must survive the geometry edit")
        XCTAssertTrue(LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
            previousChart: original, nextChart: incoming))
        host.canvas.chart = incoming
        XCTAssertNil(preview?.superlayer,
            "A geometry change must discard an active chord resize's frozen source layout")
        XCTAssertNil(previewLayer(on: host.canvas))
        XCTAssertFalse(host.canvas.gestureRecognizerShouldBegin(contact.installedPan),
            "A geometry change must clear pending and active resize admission")
        var writes = [Chart]()
        host.canvas.onChartChanged = { writes.append($0) }

        if !afterBegan {
            host.canvas.handleRenderedObjectMovePan(contact.event)
            XCTAssertNil(previewLayer(on: host.canvas), "A cancelled pending contact cannot reactivate its stale target")
        }
        contact.event.point.x -= contact.inwardMovement
        contact.event.simulatedState = .changed
        host.canvas.handleRenderedObjectMovePan(contact.event)
        contact.event.simulatedState = .ended
        host.canvas.handleRenderedObjectMovePan(contact.event)
        XCTAssertTrue(writes.isEmpty, "Ending the stale resize must not publish another chart")
        XCTAssertEqual(host.canvas.chart, incoming, "The externally updated chart must remain exact")
        XCTAssertEqual(host.canvas.chart.measureContainingChordEvent(id: chord.id)?.id,
            movesOwner ? destinationID : sourceID,
            "An old resize must never move a surviving chord back to its former measure")
        XCTAssertNil(previewLayer(on: host.canvas))
        XCTAssertFalse(host.canvas.layer.sublayers?.contains { $0.name == "chordResize.activeGrip" } ?? false)
    }

    private struct Contact {
        let installedPan: UIPanGestureRecognizer
        let event: IntegrityResizePan
        let inwardMovement: CGFloat
    }

    private func admit(_ chordID: UUID, on canvas: LeadSheetCanvasUIKitView) throws -> Contact {
        let page = LeadSheetPageLayoutEngine.pageLayout(for: canvas.chart, pageSize: canvas.bounds.size)
        let glyph = try XCTUnwrap(page.systems.flatMap(\.measures).flatMap(\.chordLayouts)
            .first { $0.id == chordID })
        let context = RenderedEditContext(pageLayout: page, layoutStyle: canvas.chart.layoutStyle,
            selection: RenderedEditSelectionState(selectedObjectID: .chord(chordID)),
            allowsUnselectedChordMove: true, allowsSelectedMeasureMove: true)
        let target = try XCTUnwrap(ChordRenderedEditHitTargetProvider().hitTargets(in: context)
            .first { $0.objectID == .chord(chordID) && $0.action == .resizeTrailing })
        let start = CGPoint(x: target.frame.midX, y: target.frame.midY)
        XCTAssertTrue(canvas.bounds.contains(start))
        let pan = try XCTUnwrap(canvas.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }
            .first { $0.maximumNumberOfTouches == 1 })
        XCTAssertTrue(pan.delegate === canvas)
        XCTAssertTrue(pan.isEnabled)
        XCTAssertTrue(try XCTUnwrap(pan.delegate?.gestureRecognizer?(pan,
            shouldReceive: IntegrityResizePencilTouch(point: start, coordinateView: canvas))))
        XCTAssertTrue(canvas.gestureRecognizerShouldBegin(pan))
        return Contact(installedPan: pan,
            event: IntegrityResizePan(point: start, coordinateView: canvas),
            inwardMovement: min(12, glyph.frame.width * 0.15))
    }

    private func previewLayer(on canvas: LeadSheetCanvasUIKitView) -> CALayer? {
        canvas.layer.sublayers?.first { $0.name == "chordResize.preview" }
    }

    private func fixture(style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Chord resize ownership", measureCount: 2, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        for row in chart.systems.indices {
            for index in chart.systems[row].measures.indices {
                chart.systems[row].measures[index].authoringState = .committed
            }
        }
        let ids = chart.measures.map(\.id)
        for (index, id) in ids.enumerated() {
            let text = index == 0 ? "C7" : "F7"
            let location = try XCTUnwrap(chart.measureLocation(id: id))
            chart.systems[location.systemIndex].measures[location.measureIndex].chordEvents = [
                ChordEvent(id: UUID(), symbol: try ChordSymbolParser.parse(text), spellingIntent: .explicit,
                    startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
                    duration: .quarter, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
                    rawInput: text, sourceInkData: sourceDrawing(seed: UInt32(711 + index)).dataRepresentation(),
                    manualHorizontalScale: 0.85, manualLaneFraction: 0.15, manualVisualLaneFraction: 0.15)
            ]
        }
        return chart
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

    private struct Host {
        let canvas: LeadSheetCanvasUIKitView
        let window: UIWindow
        let previousWindow: UIWindow?
        func close() {
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKey()
        }
    }

    private func mount(_ chart: Chart) -> Host {
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 900, height: 1_400),
            chordInkRecognizer: ChordInkMaximumTrustRecognizer(), inputEnvironment: .device)
        canvas.recognizesChordInk = false
        canvas.chart = chart
        canvas.interactionMode = .browse
        let controller = UIViewController()
        controller.view = canvas
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(frame: canvas.frame)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        canvas.setNeedsLayout()
        canvas.layoutIfNeeded()
        return Host(canvas: canvas, window: window, previousWindow: previous)
    }
}

@MainActor
private final class IntegrityResizePencilTouch: UITouch {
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
private final class IntegrityResizePan: UIPanGestureRecognizer {
    var point: CGPoint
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
    override func translation(in view: UIView?) -> CGPoint { .zero }
}
#endif
