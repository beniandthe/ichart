#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Staged native interaction coverage using synthetic imported charts only.
@MainActor
final class PDFImportedChordGestureParityTests: XCTestCase {
    func testBodyMoveKeepsPreviewLeftAndHeightThenRefitsAtTheSavedPositionInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for laterPaper in [false, true] {
                let seed = try fixture(style, laterPaper: laterPaper)
                let host = mount(seed.chart, size: seed.size)
                defer { host.close() }
                let original = host.canvas.chart
                let initial = try glyph(seed.chordID, on: host.canvas)
                let start = CGPoint(x: initial.frame.midX, y: initial.frame.midY)
                host.canvas.selectedChordID = seed.chordID
                var writes = 0
                host.canvas.onChartChanged = { _ in writes += 1 }
                XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
                let pan = ImportedFitParityPan(point: start, view: host.canvas)
                host.canvas.handleRenderedObjectMovePan(pan)
                pan.point.x += 24
                pan.movement.x = 24
                pan.simulatedState = .changed
                host.canvas.handleRenderedObjectMovePan(pan)
                let preview = try XCTUnwrap(host.canvas.chordMovePreviewFrame)
                XCTAssertEqual(host.canvas.chart, original)
                XCTAssertEqual(writes, 0)
                XCTAssertEqual(preview.height, initial.frame.height, accuracy: 0.001)
                XCTAssertGreaterThan(preview.minX, initial.frame.minX + 2)
                pan.simulatedState = .ended
                host.canvas.handleRenderedObjectMovePan(pan)
                XCTAssertEqual(writes, 1)
                XCTAssertNil(host.canvas.chordMovePreviewFrame)
                let saved = host.canvas.chart
                let committed = try glyph(seed.chordID, on: host.canvas)
                XCTAssertEqual(committed.frame.minX, preview.minX, accuracy: 0.001)
                XCTAssertEqual(committed.frame.height, preview.height, accuracy: 0.001)
                XCTAssertEqual(committed.renderFontSize, initial.renderFontSize)
                // Body preview translates cached text. On release, automatic
                // fitting may change its width to the newly available budget.
                XCTAssertLessThan(committed.horizontalCompressionScale, initial.horizontalCompressionScale)
                XCTAssertGreaterThanOrEqual(committed.horizontalCompressionScale, 0.35)
                let next = try glyph(seed.nextChordID, on: host.canvas)
                XCTAssertLessThanOrEqual(committed.frame.maxX, next.frame.minX + 0.001,
                    "This deliberately feasible moved chord must fit before its unchanged neighbor")
                let event = try XCTUnwrap(saved.chordEvent(id: seed.chordID))
                XCTAssertNotNil(event.manualVisualLaneFraction)
                XCTAssertNil(event.manualHorizontalScale)
                XCTAssertNil(event.manualDisplayScale)
                XCTAssertNil(event.manualDisplayWidth)
                try assertProvenance(seed.chordID, in: saved)
                try assertMusicAndInk(from: original, to: saved, movedID: seed.chordID)
                XCTAssertEqual(saved.measureContainingChordEvent(id: seed.chordID)?.id, seed.measureID)
                XCTAssertEqual(try reopen(saved), saved)
            }
        }
    }

    func testWidthGripPreviewCommitsExactBoxAndResetResumesAutoAtItsLeftInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for laterPaper in [false, true] {
                for edge in [ActiveChordResizeDrag.Edge.leading, .trailing] {
                    let seed = try fixture(style, laterPaper: laterPaper)
                    let host = mount(seed.chart, size: seed.size)
                    defer { host.close() }
                    let original = host.canvas.chart
                    let initial = try glyph(seed.chordID, on: host.canvas)
                    host.canvas.selectedChordID = seed.chordID
                    let page = layout(host.canvas.chart, size: host.canvas.bounds.size)
                    let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: initial, in: page)
                    let control = edge == .leading ? controls.leadingResize : controls.trailingResize
                    let start = CGPoint(x: control.midX, y: control.midY)
                    let box = LeadSheetChordEditOverlayGeometry.editFrame(for: initial)
                    XCTAssertEqual(control.midX, edge == .leading ? box.minX : box.maxX, accuracy: 0.001)
                    XCTAssertEqual(control.midY, box.midY, accuracy: 0.001)
                    var writes = 0
                    host.canvas.onChartChanged = { _ in writes += 1 }
                    XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
                    let pan = ImportedFitParityPan(point: start, view: host.canvas)
                    host.canvas.handleRenderedObjectMovePan(pan)
                    let delta: CGFloat = edge == .leading ? 8 : -8
                    pan.point.x += delta
                    pan.movement.x = delta
                    pan.simulatedState = .changed
                    host.canvas.handleRenderedObjectMovePan(pan)
                    let layer = try XCTUnwrap(host.canvas.layer.sublayers?.first { $0.name == "chordResize.preview" })
                    let outline = try XCTUnwrap(layer.sublayers?.first { $0.name == "chordResize.preview.selection" } as? CAShapeLayer)
                    let preview = try XCTUnwrap(outline.path).boundingBoxOfPath.insetBy(dx: 2, dy: 2)
                    XCTAssertEqual(host.canvas.chart, original)
                    XCTAssertEqual(writes, 0)
                    XCTAssertLessThan(preview.width, initial.frame.width)
                    XCTAssertEqual(preview.height, initial.frame.height, accuracy: 0.001)
                    pan.simulatedState = .ended
                    host.canvas.handleRenderedObjectMovePan(pan)
                    XCTAssertEqual(writes, 1)
                    XCTAssertNil(layer.superlayer)
                    let saved = host.canvas.chart
                    let committed = try glyph(seed.chordID, on: host.canvas)
                    XCTAssertEqual(committed.frame.minX, preview.minX, accuracy: 0.001)
                    XCTAssertEqual(committed.frame.minY, preview.minY, accuracy: 0.001)
                    XCTAssertEqual(committed.frame.width, preview.width, accuracy: 0.001)
                    XCTAssertEqual(committed.frame.height, preview.height, accuracy: 0.001)
                    XCTAssertEqual(committed.renderFontSize, initial.renderFontSize)
                    let event = try XCTUnwrap(saved.chordEvent(id: seed.chordID))
                    XCTAssertEqual(try XCTUnwrap(event.manualHorizontalScale),
                        Double(committed.horizontalCompressionScale), accuracy: 0.000001)
                    XCTAssertEqual(event.startPosition, original.chordEvent(id: seed.chordID)?.startPosition)
                    try assertProvenance(seed.chordID, in: saved)
                    try assertMusicAndInk(from: original, to: saved, movedID: seed.chordID)
                    var reset = saved
                    XCTAssertTrue(EditorChordWidthAdjustmentPolicy.resetWidth(for: seed.chordID, in: &reset))
                    XCTAssertNil(reset.chordEvent(id: seed.chordID)?.manualHorizontalScale)
                    let resetGlyph = try glyph(seed.chordID, chart: reset, size: host.canvas.bounds.size)
                    XCTAssertEqual(resetGlyph.frame.minX, committed.frame.minX, accuracy: 0.001)
                    XCTAssertEqual(resetGlyph.frame.height, committed.frame.height, accuracy: 0.001)
                    XCTAssertEqual(resetGlyph.renderFontSize, committed.renderFontSize)
                    XCTAssertLessThan(resetGlyph.horizontalCompressionScale, 1)
                    try assertProvenance(seed.chordID, in: reset)
                    XCTAssertEqual(try reopen(reset), reset)
                }
            }
        }
    }

    private struct Fixture {
        let chart: Chart
        let size: CGSize
        let chordID: UUID
        let nextChordID: UUID
        let measureID: UUID
    }

    private enum FixtureError: Error { case noFeasibleMoveBudget }

    private func fixture(_ style: ChartLayoutStyle, laterPaper: Bool) throws -> Fixture {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let twoLong = "Bbmaj7(#11)/D Db7(#11)/F#"
        // Native natural packing correctly leaves two Rhythm labels full-size.
        // Four long labels retain real compression with a feasible 24pt move.
        let cell = style == .simpleChordSheet ? twoLong : "\(twoLong) \(twoLong)"
        let draft = PDFEditableChartDraft(title: "Synthetic import gesture parity",
            rows: [[cell, "F", "G7", "C"], [cell, "Dm7", "G7", "F"]],
            drawnBarlineRows: [0, 1], layoutStyle: style)
        var chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        chart.customSystemSpacingScale = 0.55
        chart.systems[1].startsNewPage = true
        let row = laterPaper ? 1 : 0
        let measureID = chart.systems[row].measures[0].id
        let selectedID = chart.systems[row].measures[0].chordEvents[0].id
        let nextID = chart.systems[row].measures[0].chordEvents[1].id
        let archive = sourceArchive()
        chart.systems[row].measures[0].chordEvents[0].sourceInkData = archive
        chart.pageHandwrittenNotationData = archive
        for width: CGFloat in [760, 900, 1_060, 1_200, 1_376] {
            let page = layout(chart, size: CGSize(width: width, height: 1_400))
            let initial = try glyph(selectedID, chart: chart, size: page.pageBounds.size)
            let neighbor = try glyph(nextID, chart: chart, size: page.pageBounds.size)
            guard initial.horizontalCompressionScale > 0.35, initial.horizontalCompressionScale < 0.99 else { continue }
            let start = CGPoint(x: initial.frame.midX, y: initial.frame.midY)
            let proposed = CGPoint(x: start.x + 24, y: start.y)
            let drag = ActiveChordMoveDrag(chordID: selectedID, sourcePageLayout: page,
                initialFrame: initial.frame, currentFrame: initial.frame, startLocation: start)
            guard let target = LeadSheetChordMoveDragPolicy.positionPreview(at: proposed, for: drag, chart: chart),
                  target.measureID == measureID, target.targetX > initial.frame.minX + 2,
                  neighbor.frame.minX - target.targetX > initial.naturalFrame.width * 0.35 + 4 else { continue }
            if laterPaper { XCTAssertGreaterThan(initial.frame.minY, page.pages[0].frame.maxY) }
            return Fixture(chart: chart, size: page.pageBounds.size, chordID: selectedID,
                nextChordID: nextID, measureID: measureID)
        }
        XCTFail("Need a genuinely compressed imported chord with a feasible post-move 35-percent budget: \(style), later=\(laterPaper)")
        throw FixtureError.noFeasibleMoveBudget
    }

    private func assertMusicAndInk(from source: Chart, to target: Chart, movedID: UUID) throws {
        XCTAssertEqual(target.measures.map(\.id), source.measures.map(\.id))
        XCTAssertEqual(Set(target.measures.flatMap(\.chordEvents).map(\.id)), Set(source.measures.flatMap(\.chordEvents).map(\.id)))
        for event in source.measures.flatMap(\.chordEvents) {
            let saved = try XCTUnwrap(target.chordEvent(id: event.id))
            XCTAssertEqual(saved.symbol, event.symbol)
            XCTAssertEqual(saved.rawInput, event.rawInput)
            XCTAssertEqual(saved.sourceInkData, event.sourceInkData)
            if event.id != movedID { XCTAssertEqual(saved, event) }
        }
        XCTAssertEqual(target.pageHandwrittenNotationData, source.pageHandwrittenNotationData)
        XCTAssertEqual(target.sourcePDFLibraryItemID, source.sourcePDFLibraryItemID)
    }

    private func assertProvenance(_ id: UUID, in chart: Chart) throws {
        let event = try XCTUnwrap(chart.chordEvent(id: id))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: ChartPersistenceCoders.encoder.encode(event)) as? [String: Any])
        XCTAssertEqual(object["automaticallyFitsImportedSlot"] as? Bool, true)
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }

    private func layout(_ chart: Chart, size: CGSize) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
    }

    private func glyph(_ id: UUID, on canvas: LeadSheetCanvasUIKitView) throws -> LeadSheetChordLayout {
        try glyph(id, chart: canvas.chart, size: canvas.bounds.size)
    }

    private func glyph(_ id: UUID, chart: Chart, size: CGSize) throws -> LeadSheetChordLayout {
        try XCTUnwrap(layout(chart, size: size).systems.flatMap(\.measures).flatMap(\.chordLayouts).first { $0.id == id })
    }

    private func sourceArchive() -> Data {
        let points = [CGPoint(x: 12, y: 20), CGPoint(x: 20, y: 12), CGPoint(x: 28, y: 20)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 72))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: 72)]).dataRepresentation()
    }

    private struct Host {
        let canvas: LeadSheetCanvasUIKitView
        let window: UIWindow
        let previous: UIWindow?
        func close() {
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }
    }

    private func mount(_ chart: Chart, size: CGSize) -> Host {
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: size))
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
        canvas.layoutIfNeeded()
        return Host(canvas: canvas, window: window, previous: previous)
    }
}

@MainActor
private final class ImportedFitParityPan: UIPanGestureRecognizer {
    var point: CGPoint
    var movement: CGPoint = .zero
    var simulatedState: UIGestureRecognizer.State = .began
    let coordinateView: UIView
    init(point: CGPoint, view: UIView) {
        self.point = point
        coordinateView = view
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
