#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class UnusedPageCanvasPreparationTests: XCTestCase {
    func testMissingProviderFailsClosedAndInstalledProviderReceivesLatestChartOnEveryCall() {
        let coordinator = UnusedPageCanvasCoordinator()
        var chart = Chart.blank(title: "Page barrier", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        XCTAssertEqual(coordinator.prepare(latestChart: chart), .blocked(.unavailable))
        var received: [Chart] = []
        coordinator.preparer = { received.append($0); return .ready($0) }
        XCTAssertEqual(coordinator.prepare(latestChart: chart), .ready(chart))
        chart.updatedAt = Date(timeIntervalSince1970: 500)
        XCTAssertEqual(coordinator.prepare(latestChart: chart), .ready(chart))
        XCTAssertEqual(received.last, chart)
        XCTAssertEqual(received.count, 2)
        coordinator.preparer = nil
        XCTAssertEqual(coordinator.prepare(latestChart: chart), .blocked(.unavailable))
    }

    func testDirtyPageHeaderAndChordScopesFlushWithoutOverwritingLatestMetadata() async throws {
        for mode in [EditorCanvasMode.freeHand, .headerEntry, .chordEntry] {
            let host = try await mount(mode: mode)
            defer { host.close() }
            let drawing = archiveDrawing(seed: 31)
            host.ink.drawing = drawing
            host.view.canvasViewDrawingDidChange(host.ink)
            var latest = host.view.chart
            latest.cloudBackupStatus = ChartCloudBackupStatus(intent: .excluded)
            var callbacks: [Chart] = []
            host.view.onChartChanged = { callbacks.append($0) }
            let result = host.view.prepareForUnusedPageRemoval(latestChart: latest)
            guard case .ready(let prepared) = result else { return XCTFail("Idle dirty scope did not prepare: \(mode)") }
            let data: Data?
            switch mode {
            case .freeHand: data = prepared.pageHandwrittenNotationData
            case .headerEntry: data = prepared.pageHandwrittenHeaderData
            default: data = prepared.pageHandwrittenChordData
            }
            let decoded = try PKDrawing(data: XCTUnwrap(data))
            XCTAssertEqual(decoded.strokes.count, 1)
            XCTAssertEqual(decoded.strokes.first?.randomSeed, drawing.strokes.first?.randomSeed)
            XCTAssertEqual(decoded.strokes.first?.path.count, drawing.strokes.first?.path.count)
            XCTAssertEqual(prepared.cloudBackupStatus, latest.cloudBackupStatus)
            XCTAssertEqual(prepared.measures.map(\.id), latest.measures.map(\.id))
            XCTAssertFalse(callbacks.isEmpty)
            XCTAssertTrue(callbacks.allSatisfy { $0.cloudBackupStatus == latest.cloudBackupStatus })
            XCTAssertEqual(callbacks.last, prepared)
        }
    }

    func testActivePencilBlocksWithoutFlushingOrChangingParent() async throws {
        let host = try await mount(mode: .freeHand)
        defer { host.close() }
        let latest = host.view.chart
        host.view.canvasViewDidBeginUsingTool(host.ink)
        host.ink.drawing = archiveDrawing(seed: 41)
        host.view.canvasViewDrawingDidChange(host.ink)
        var callbacks = 0
        host.view.onChartChanged = { _ in callbacks += 1 }
        XCTAssertEqual(host.view.prepareForUnusedPageRemoval(latestChart: latest), .blocked(.activeInput))
        XCTAssertEqual(callbacks, 0)
        XCTAssertEqual(host.view.chart, latest)
        XCTAssertEqual(host.ink.drawing.strokes.count, 1)
    }

    func testQueuedChordProcessingBlocksWithoutStartingOrCancellingRecognition() async throws {
        let host = try await mount(mode: .chordEntry)
        defer { host.close() }
        host.view.recognizesChordInk = true
        host.ink.drawing = archiveDrawing(seed: 51)
        host.view.canvasViewDrawingDidChange(host.ink)
        let latest = host.view.chart
        var callbacks = 0
        host.view.onChartChanged = { _ in callbacks += 1 }
        XCTAssertEqual(host.view.prepareForUnusedPageRemoval(latestChart: latest), .blocked(.pendingInk))
        XCTAssertEqual(callbacks, 0)
        XCTAssertEqual(host.view.chart, latest)
        XCTAssertEqual(host.ink.drawing.strokes.count, 1)
        host.view.recognizesChordInk = false
    }

    func testConcurrentParentInkAndStructuralChangesAreNeverOverwritten() async throws {
        let host = try await mount(mode: .freeHand)
        defer { host.close() }
        host.ink.drawing = archiveDrawing(seed: 61)
        host.view.canvasViewDrawingDidChange(host.ink)
        let oldNative = host.view.chart
        var newer = oldNative
        newer.pageHandwrittenNotationData = archiveDrawing(seed: 62).dataRepresentation()
        let newerBytes = newer.pageHandwrittenNotationData
        var callbacks = 0
        host.view.onChartChanged = { _ in callbacks += 1 }
        XCTAssertEqual(host.view.prepareForUnusedPageRemoval(latestChart: newer), .blocked(.pendingInk))
        XCTAssertEqual(newer.pageHandwrittenNotationData, newerBytes)
        XCTAssertEqual(host.view.chart, oldNative)
        XCTAssertEqual(host.ink.drawing.strokes.first?.randomSeed, 61)
        var structurallyNewer = oldNative
        structurallyNewer.title = "New parent title"
        XCTAssertEqual(host.view.prepareForUnusedPageRemoval(latestChart: structurallyNewer), .blocked(.pendingInk))
        XCTAssertEqual(callbacks, 0)
    }

    func testDirtyActivePageAndNewerParentHeaderRefreshTheResidentSavedCanvas() async throws {
        let oldHeader = archiveDrawing(seed: 72).dataRepresentation()
        let host = try await mount(mode: .freeHand, initialHeaderArchive: oldHeader)
        defer { host.close() }
        let savedHeader = try await visibleSavedCanvas(seed: 72, in: host)
        host.ink.drawing = archiveDrawing(seed: 71)
        host.view.canvasViewDrawingDidChange(host.ink)
        var latest = host.view.chart
        let newHeader = archiveDrawing(seed: 73).dataRepresentation()
        latest.pageHandwrittenHeaderData = newHeader
        guard case .ready(let prepared) = host.view.prepareForUnusedPageRemoval(latestChart: latest) else {
            return XCTFail("Idle resident ink and latest header should prepare together")
        }
        XCTAssertEqual(prepared.pageHandwrittenHeaderData, newHeader)
        XCTAssertEqual(host.ink.drawing.strokes.first?.randomSeed, 71,
            "Normal review refresh must not rehydrate over dirty active ink")
        let refreshedHeader = try await visibleSavedCanvas(seed: 73, in: host)
        XCTAssertTrue(refreshedHeader === savedHeader, "Refresh the resident saved-ink surface")
        XCTAssertFalse(refreshedHeader.isHidden)
        XCTAssertEqual(refreshedHeader.drawing.strokes.count, 1)
        XCTAssertEqual(refreshedHeader.drawing.strokes.first?.randomSeed, 73)
        XCTAssertEqual(host.ink.drawing.strokes.first?.randomSeed, 71)
    }

    private func visibleSavedCanvas(seed: UInt32, in host: Host) async throws -> PKCanvasView {
        for _ in 0..<80 {
            if let canvas = host.view.subviews.compactMap({ $0 as? PKCanvasView }).first(where: {
                $0 !== host.ink && !$0.isHidden && $0.drawing.strokes.first?.randomSeed == seed
            }) { return canvas }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTFail("Resident saved-ink canvas did not display expected stroke")
        return try XCTUnwrap(host.view.subviews.compactMap { $0 as? PKCanvasView }.first { $0 !== host.ink })
    }

    private struct Host {
        let view: LeadSheetCanvasUIKitView
        let ink: PKCanvasView
        let window: UIWindow
        let previous: UIWindow?
        func close() {
            view.recognizesChordInk = false
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }
    }

    private func mount(mode: EditorCanvasMode, initialHeaderArchive: Data? = nil) async throws -> Host {
        let size = CGSize(width: 932, height: 1400)
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: size),
            chordInkRecognizer: PageBarrierNoReadRecognizer(), automaticFallbackRecognizers: [], inputEnvironment: .simulator)
        view.recognizesChordInk = false
        view.chordInkOnlineRecognizer = nil
        var chart = Chart.blank(title: "Page barrier", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        chart.headerInputMode = .handwritten
        chart.pageHandwrittenHeaderData = initialHeaderArchive
        view.chart = chart
        view.interactionMode = mode
        let controller = UIViewController()
        controller.view = view
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        view.setNeedsLayout()
        view.layoutIfNeeded()
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        let ink = try XCTUnwrap(view.subviews.compactMap { $0 as? PKCanvasView }.last)
        XCTAssertFalse(ink.isHidden)
        XCTAssertGreaterThan(ink.bounds.width, 0)
        return Host(view: view, ink: ink, window: window, previous: previous)
    }

    private func archiveDrawing(seed: UInt32) -> PKDrawing {
        let points = [CGPoint(x: 30, y: 30), CGPoint(x: 60, y: 31)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 1.5, height: 1.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 100)),
            transform: .identity, mask: nil, randomSeed: seed)])
    }
}

private struct PageBarrierNoReadRecognizer: ChordInkRecognizing {
    func recognize(strokes: [InkStroke], options: ChordInkRecognitionOptions) -> ChordInkRecognitionResult {
        ChordInkRecognitionResult(rawCandidates: [], glyphCandidates: [], match: nil, confidence: 0, candidateScores: [])
    }
}
#endif
