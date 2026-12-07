#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class PaperMeasureDeletionWorkflowTests: XCTestCase {
    func testDeletingMiddleMeasureUpdatesCanvasAndCannotReappearAfterResizeOrReopen() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            try assertDeletionWorkflow(style: style, deletesRange: false)
        }
    }

    func testDeletingLeadingRangeUpdatesCanvasAndCannotReappearAfterResizeOrReopen() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            try assertDeletionWorkflow(style: style, deletesRange: true)
        }
    }

    private func assertDeletionWorkflow(style: ChartLayoutStyle, deletesRange: Bool) throws {
        let original = try fixture(style)
        let ids = original.measures.map(\.id)
        let host = mount(original)
        defer { host.close() }
        let beforePage = page(host.canvas)
        let originalMiddle = try XCTUnwrap(beforePage.systems.first?.measures.first { $0.sourceMeasureID == ids[1] })
        // The old midpoint becomes the new shared boundary after deletion.
        // Probe inside the deleted interval, clear of both survivors' tap halos.
        let oldMiddlePoint = CGPoint(x: originalMiddle.staffFrame.minX + originalMiddle.staffFrame.width * 0.25,
            y: originalMiddle.frame.maxY - 12)
        var deleted = original
        let removedIDs: Set<UUID>
        if deletesRange {
            XCTAssertTrue(deleted.deleteMeasures(from: ids[0], through: ids[1]))
            removedIDs = Set(ids.prefix(2))
        } else {
            XCTAssertTrue(deleted.deleteMeasure(id: ids[1]))
            removedIDs = [ids[1]]
        }
        let survivingIDs = ids.filter { !removedIDs.contains($0) }
        XCTAssertEqual(deleted.measures.map(\.id), survivingIDs)
        for id in removedIDs { XCTAssertNil(deleted.measure(id: id)) }

        host.canvas.chart = deleted
        host.canvas.layoutIfNeeded()
        let row = try XCTUnwrap(page(host.canvas).systems.first)
        XCTAssertEqual(row.measures.compactMap(\.sourceMeasureID), survivingIDs)
        XCTAssertFalse(row.measures.contains { $0.isPaperWritingPlaceholder })
        for pair in zip(row.measures, row.measures.dropFirst()) {
            XCTAssertEqual(pair.0.staffFrame.maxX, pair.1.staffFrame.minX, accuracy: 0.1,
                "Deleting a measure must not leave a visually enclosed ghost interval")
        }

        // This executes the canvas's cached target map. A fresh layout query
        // alone would not detect a stale on-screen measure after deletion.
        let axis = try XCTUnwrap(row.paperWritingFrame)
        let oldFraction = Double((oldMiddlePoint.x - axis.minX) / axis.width)
        if let expectedTarget = deleted.paperMeasureTarget(inRow: 0, at: oldFraction) {
            let expectedMeasure = try XCTUnwrap(row.measures.first { $0.sourceMeasureID == expectedTarget.measureID })
            XCTAssertGreaterThan(oldMiddlePoint.x - expectedMeasure.staffFrame.minX, 12)
            XCTAssertGreaterThan(expectedMeasure.staffFrame.maxX - oldMiddlePoint.x, 12)
            XCTAssertTrue(expectedMeasure.frame.contains(oldMiddlePoint),
                "The cached tap target must be checked inside the surviving measure, away from shared-edge ambiguity")
            var tappedID: UUID?
            host.canvas.onMeasureSelectedFromCanvas = { tappedID = $0 }
            host.canvas.handleRenderedEditTapGesture(DeletionMeasureTap(point: oldMiddlePoint, view: host.canvas))
            XCTAssertEqual(tappedID, expectedTarget.measureID)
            XCTAssertFalse(removedIDs.contains(try XCTUnwrap(tappedID)))
        } else {
            host.canvas.selectedMeasureID = nil
            host.canvas.handleRenderedEditTapGesture(DeletionMeasureTap(point: oldMiddlePoint, view: host.canvas))
            XCTAssertNil(host.canvas.selectedMeasureID,
                "An outside margin must not retain a deleted measure's tap target")
        }
        host.canvas.selectedMeasureID = nil
        try assertBackingMatchesFreshCanvas(host.canvas, chart: deleted)

        let firstReopened = try fileBackedReopen(deleted)
        XCTAssertEqual(firstReopened, deleted)
        XCTAssertEqual(firstReopened.measures.map(\.id), survivingIDs)
        host.canvas.chart = firstReopened
        let selectedID = try XCTUnwrap(survivingIDs.first)
        let initialWidth = try XCTUnwrap(firstReopened.measure(id: selectedID)?.paperLayout).widthFraction
        host.canvas.selectedMeasureID = selectedID
        let selected = try XCTUnwrap(page(host.canvas).systems.first?.measures.first {
            $0.sourceMeasureID == selectedID
        })
        let grip = LeadSheetMeasureResizeGeometry.handleFrames(for: selected).right
        let start = CGPoint(x: grip.midX, y: grip.midY)
        let resize = DeletionMeasurePan(point: start, view: host.canvas)
        XCTAssertTrue(host.canvas.beginMeasureResizeTouch(at: start, touchType: .pencil))
        let selector = NSSelectorFromString("handleMeasureResizePan:")
        host.canvas.perform(selector, with: resize)
        XCTAssertNotNil(host.canvas.layer.sublayers?.first { $0.name == "measureResize.preview" })
        var writes = 0
        host.canvas.onChartChanged = { _ in writes += 1 }
        resize.point.x -= 18
        resize.movement.x = -18
        resize.simulatedState = .changed
        host.canvas.perform(selector, with: resize)
        resize.simulatedState = .ended
        host.canvas.perform(selector, with: resize)
        XCTAssertEqual(writes, 1)
        XCTAssertFalse(host.canvas.layer.sublayers?.contains { $0.name == "measureResize.preview" } ?? false)

        let resized = host.canvas.chart
        XCTAssertLessThan(try XCTUnwrap(resized.measure(id: selectedID)?.paperLayout).widthFraction, initialWidth)
        XCTAssertEqual(resized.measures.map(\.id), survivingIDs,
            "Resizing a surviving neighbor must not create replacement gap measures")
        for id in survivingIDs {
            XCTAssertEqual(resized.measure(id: id)?.chordEvents, original.measure(id: id)?.chordEvents)
        }
        for id in removedIDs { XCTAssertNil(resized.measure(id: id)) }
        let reopened = try fileBackedReopen(resized)
        XCTAssertEqual(reopened, resized)
        XCTAssertEqual(reopened.measures.map(\.id), survivingIDs)
        host.canvas.chart = reopened
        host.canvas.selectedMeasureID = nil
        try assertBackingMatchesFreshCanvas(host.canvas, chart: reopened)
    }

    private func fixture(_ style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Measure deletion integrity", measureCount: 3, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        let ids = chart.measures.map(\.id)
        for row in chart.systems.indices {
            for index in chart.systems[row].measures.indices {
                chart.systems[row].measures[index].authoringState = .committed
                chart.systems[row].measures[index].barlineAfter = .single
            }
        }
        let positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map {
            ($0.element, Double($0.offset) / 3...Double($0.offset + 1) / 3)
        })
        XCTAssertTrue(chart.adoptPaperMeasureLayout([positions]))
        for (index, symbol) in ["C7", "D7", "E7"].enumerated() {
            let source = drawing(seed: UInt32(index + 1)).dataRepresentation()
            chart.systems[0].measures[index].chordEvents = [ChordEvent(id: UUID(),
                symbol: try ChordSymbolParser.parse(symbol), spellingIntent: .explicit,
                startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
                duration: .whole, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
                rawInput: symbol, sourceInkData: source)]
        }
        return chart
    }

    private func fileBackedReopen(_ chart: Chart) throws -> Chart {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileChartRepository(url: directory.appendingPathComponent("library-state.json"))
        let library = ChartLibraryStore(charts: [chart], selectedChartID: chart.id, repository: repository)
        try repository.saveSnapshot(library.snapshot)
        return try XCTUnwrap(repository.loadSnapshot()?.charts.first { $0.id == chart.id })
    }

    private func assertBackingMatchesFreshCanvas(_ canvas: LeadSheetCanvasUIKitView, chart: Chart) throws {
        let fresh = mount(chart)
        defer { fresh.close() }
        let actual = try XCTUnwrap(backingImage(canvas).pngData())
        let expected = try XCTUnwrap(backingImage(fresh.canvas).pngData())
        XCTAssertTrue(actual == expected,
            "The existing canvas's backing drawing must match a fresh canvas of the edited model")
    }

    private func page(_ canvas: LeadSheetCanvasUIKitView) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: canvas.chart, pageSize: canvas.bounds.size)
    }

    private func backingImage(_ canvas: LeadSheetCanvasUIKitView) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: canvas.bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(canvas.bounds)
            canvas.draw(canvas.bounds)
        }
    }

    private func drawing(seed: UInt32) -> PKDrawing {
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 18)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: Double(seed)))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: seed)])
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

    private func mount(_ chart: Chart) -> Host {
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 900, height: 1400),
            chordInkRecognizer: ChordInkMaximumTrustRecognizer(), inputEnvironment: .simulator)
        canvas.recognizesChordInk = false
        canvas.chart = chart
        canvas.interactionMode = .browse
        canvas.overrideUserInterfaceStyle = .light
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
private final class DeletionMeasureTap: UITapGestureRecognizer {
    let point: CGPoint
    let coordinateView: UIView
    init(point: CGPoint, view: UIView) {
        self.point = point
        coordinateView = view
        super.init(target: nil, action: nil)
    }
    override var state: UIGestureRecognizer.State { get { .ended } set {} }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}

@MainActor
private final class DeletionMeasurePan: UIPanGestureRecognizer {
    var point: CGPoint
    var movement = CGPoint.zero
    var simulatedState: UIGestureRecognizer.State = .began
    let coordinateView: UIView
    init(point: CGPoint, view: UIView) {
        self.point = point
        coordinateView = view
        super.init(target: nil, action: nil)
    }
    override var state: UIGestureRecognizer.State { get { simulatedState } set { simulatedState = newValue } }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
    override func translation(in view: UIView?) -> CGPoint { movement }
}
#endif
