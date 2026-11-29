#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Shipping Editor -> prepared targets -> async provider -> real render/save
/// transaction. Only the provider answer is fake; segmentation, ownership,
/// policy, toolbar actions, persistence and source consumption are production.
@MainActor
final class OnlineChordInkEditorWorkflowTests: XCTestCase {
    func testAutomaticSimpleChartUsesOnlineAnswerAndPreservesOriginalInk() async throws {
        try await drive(style: .simpleChordSheet, manual: false, online: true)
    }

    func testAutomaticRhythmChartUsesOnlineAnswerAndPreservesOriginalInk() async throws {
        try await drive(style: .rhythmSectionSheet, manual: false, online: true)
    }

    func testManualSimpleChartUsesOnlinePreviewAndNormalRenderAction() async throws {
        try await drive(style: .simpleChordSheet, manual: true, online: true)
    }

    func testManualRhythmChartUsesOnlinePreviewAndNormalRenderAction() async throws {
        try await drive(style: .rhythmSectionSheet, manual: true, online: true)
    }

    func testAutomaticSimpleChartUsesDelayedTerraAnswerAndPreservesOriginalInk() async throws {
        try await drive(style: .simpleChordSheet, manual: false, online: true,
            model: "gpt-6.1-terra", replyDelay: 2)
    }

    func testAutomaticRhythmChartUsesDelayedTerraAnswerAndPreservesOriginalInk() async throws {
        try await drive(style: .rhythmSectionSheet, manual: false, online: true,
            model: "gpt-6.1-terra", replyDelay: 2)
    }

    func testManualSimpleChartUsesDelayedTerraPreviewAndNormalRenderAction() async throws {
        try await drive(style: .simpleChordSheet, manual: true, online: true,
            model: "gpt-6.1-terra", replyDelay: 2)
    }

    func testManualRhythmChartUsesDelayedTerraPreviewAndNormalRenderAction() async throws {
        try await drive(style: .rhythmSectionSheet, manual: true, online: true,
            model: "gpt-6.1-terra", replyDelay: 2)
    }

    func testOfflineProviderFallsBackToActualLocalReaderInBothStyles() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            try await drive(style: style, manual: false, online: false)
        }
    }

    private func drive(style: ChartLayoutStyle, manual: Bool, online: Bool,
                       model: String = "gpt-6-luna", replyDelay: TimeInterval = 0.03) async throws {
        let provider = EditorWorkflowOnlineProvider(isOnline: online, model: model, replyDelay: replyDelay)
        let host = try await mount(style: style, manual: manual, provider: provider)
        defer { host.close() }
        var publishedOnlineReads: [ChordInkRecognitionResult] = []
        let normalPreviewCallback = host.view.onChordInkDraftPreviewChanged
        host.view.onChordInkDraftPreviewChanged = { payloads in
            publishedOnlineReads.append(contentsOf: payloads.map(\.result).filter { $0.onlineEvidence != nil })
            normalPreviewCallback?(payloads)
        }
        let geometry = try firstLane(host)
        let c = try captured("CCaptured01", fraction: 0.16, geometry: geometry, seed: 2_101)
        let g = try captured("GCaptured01", fraction: 0.65, geometry: geometry, seed: 2_201)
        let source = [divider(0.04, geometry: geometry, seed: 2_110)] + c
            + [divider(0.49, geometry: geometry, seed: 2_210)] + g
            + [divider(0.95, geometry: geometry, seed: 2_310)]
        host.view.canvasViewDidBeginUsingTool(host.ink)
        host.ink.drawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(PKDrawing(strokes: source))
        host.view.canvasViewDrawingDidChange(host.ink)
        host.view.canvasViewDidEndUsingTool(host.ink)

        let expected = online
            ? Array(repeating: try XCTUnwrap(ChordRecognitionCompendium.match("Bbmaj7")).displayText, count: 2)
            : ["C", "G"]
        if manual {
            assertTrue(await eventually(timeout: 6) {
                host.view.chordPreviewState.draftChords.count == 2
                    && ChordInkDraftSourceCoveragePolicy.hasCompleteCoverage(
                        chart: host.model.chart, state: host.view.chordPreviewState)
            }, "Both online previews must reach the normal full-source review state: \(style)")
            XCTAssertTrue(events(host.model.chart).isEmpty, "Manual mode must not auto-commit a cloud answer")
            assertSameInk(PKDrawing(strokes: source), host.ink.drawing)
            XCTAssertEqual(host.view.chordPreviewState.draftChords.compactMap(\.previewText), expected)
            try await activate(["Review & Render", "Render Chords"], host: host)
            assertTrue(await eventually(timeout: 5) {
                self.events(host.model.chart).count == 2
                    || host.window.rootViewController?.presentedViewController != nil
            }, "The real render action must progress without an added online confirmation")
            if host.window.rootViewController?.presentedViewController != nil {
                try await activate(["Render All"], host: host)
            }
        }

        assertTrue(await eventually(timeout: 7) {
            self.events(host.model.chart).map(\.symbol.displayText) == expected
                && host.ink.drawing.strokes.isEmpty
                && host.window.rootViewController?.presentedViewController == nil
        }, "The shipping \(manual ? "Manual" : "Automatic") path must finish in \(style), online=\(online)")
        let actual = events(host.model.chart)
        XCTAssertEqual(actual.count, 2)
        XCTAssertEqual(actual.map(\.symbol.displayText), expected)
        XCTAssertNil(host.model.chart.pageHandwrittenChordData)
        XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
        XCTAssertNil(host.window.rootViewController?.presentedViewController)
        for (event, original) in zip(actual, [c, g]) {
            assertSameInk(PKDrawing(strokes: original),
                try PKDrawing(data: XCTUnwrap(event.sourceInkData)))
            if online {
                XCTAssertTrue(event.sourceRecognitionPipelineVersion?.contains("online:openai@\(model)") == true,
                    "The committed event must retain the actual provider, not claim a native read")
            } else {
                XCTAssertFalse(event.sourceRecognitionPipelineVersion?.contains("+online:") == true)
            }
        }
        if online {
            XCTAssertFalse(publishedOnlineReads.isEmpty, "The real preview callback must receive the online result")
            for read in publishedOnlineReads {
                XCTAssertEqual(read.onlineEvidence?.model, model)
                XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: read).action, .trusted,
                    "An accepted supported model must use the online decision rather than native zero-score confirmation")
                XCTAssertEqual(read.confidence, 0)
                XCTAssertTrue(read.glyphCandidates.isEmpty)
                XCTAssertNil(read.trustEvidence)
            }
        }
        let requests = provider.requests
        XCTAssertFalse(requests.isEmpty, "The editor must actually consult the injected provider")
        // These C/G fixtures each have one sampled path; all three bars have
        // only two points. Thus the assertion proves structural paths were
        // excluded, rather than merely accepting a provider's invented label.
        let allowedPointCounts = Set((c + g).map { $0.path.count })
        for request in requests {
            XCTAssertEqual(request.count, 1, "One prepared chord crop must not include its neighboring barline")
            XCTAssertTrue(request.allSatisfy { allowedPointCounts.contains($0.points.count) && $0.points.count > 2 })
        }
        let committed = host.model.chart.measures.filter { !$0.chordEvents.isEmpty }
        XCTAssertEqual(committed.count, 2, "The two chords must belong to their separate authored measures")
        XCTAssertEqual(committed.compactMap { $0.paperLayout?.rowIndex }, [0, 0])
        let firstLayout = try XCTUnwrap(committed.first?.paperLayout)
        let secondLayout = try XCTUnwrap(committed.last?.paperLayout)
        XCTAssertEqual(firstLayout.endFraction, secondLayout.startFraction, accuracy: 0.001)
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(host.model.chart))
        XCTAssertEqual(reopened, host.model.chart,
            "Save/reopen must retain boundaries, source archives, chords and provider provenance")
    }

    private struct Geometry { let lane: CGRect; let frame: CGRect }
    private struct Host {
        let model: OnlineEditorWorkflowChartModel
        let view: LeadSheetCanvasUIKitView
        let ink: PKCanvasView
        let window: UIWindow
        let close: @MainActor () -> Void
    }

    private func mount(style: ChartLayoutStyle, manual: Bool,
                       provider: EditorWorkflowOnlineProvider) async throws -> Host {
        let defaults = IChartStorageNamespace.defaults
        let key = ChordInkWorkflowSettings.manualRenderWithPreviewKey
        let previous = defaults.object(forKey: key)
        defaults.set(manual, forKey: key)
        var chart = Chart.draft(title: "Disposable online reader workflow", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: .init(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 1)
        XCTAssertTrue(chart.initializePaperWritingRows(count: 3))
        let model = OnlineEditorWorkflowChartModel(chart)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = NavigationStack {
            EditorView(chart: Binding(get: { model.chart }, set: { model.chart = $0 }),
                chordInkUserCorrectionMemoryStore: .init(url: directory.appendingPathComponent("corrections.json")),
                initialCanvasMode: .chordEntry)
        }
        .environmentObject(ChartLibraryStore(charts: [chart], selectedChartID: chart.id))
        .environmentObject(IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("PDF Library")))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previousWindow = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        var closed = false
        let close: @MainActor () -> Void = {
            guard !closed else { return }; closed = true
            for view in self.descendants(window).compactMap({ $0 as? LeadSheetCanvasUIKitView }) {
                view.recognizesChordInk = false
                view.onChordInkDraftPreviewChanged = nil
                view.onChordInkDraftBarlinesChanged = nil
                view.onChordInkDraftEndingsChanged = nil
                view.onChordInkAutomaticActivityChanged = nil
            }
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKeyAndVisible()
            if let previous { defaults.set(previous, forKey: key) }
            else { defaults.removeObject(forKey: key) }
            try? FileManager.default.removeItem(at: directory)
        }
        addTeardownBlock { @MainActor in close() }
        for _ in 0..<100 {
            window.layoutIfNeeded()
            if let view = descendants(window).compactMap({ $0 as? LeadSheetCanvasUIKitView }).first,
               let ink = view.subviews.compactMap({ $0 as? PKCanvasView }).last,
               !ink.isHidden, ink.isUserInteractionEnabled, ink.isFirstResponder,
               view.recognizesChordInk, view.manualRenderWithPreview == manual,
               view.chordDraftRenderCoordinator != nil, view.bounds.width > 0 {
                view.chordInkOnlineRecognizer = provider
                return Host(model: model, view: view, ink: ink, window: window, close: close)
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        close()
        throw NSError(domain: "OnlineChordInkEditorWorkflowTests", code: 1)
    }

    private func firstLane(_ host: Host) throws -> Geometry {
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: host.model.chart,
            pageSize: host.view.bounds.size, includesChordInkContinuationLanes: true)
        let system = try XCTUnwrap(layout.systems.first)
        let lane = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemLaneFrame(
            for: system, paperFrame: layout.paperFrame(for: system)))
        return Geometry(lane: lane, frame: LeadSheetActiveInkScope.chordWritingFrame(for: layout))
    }

    private func captured(_ name: String, fraction: CGFloat, geometry: Geometry,
                          seed: UInt32) throws -> [PKStroke] {
        let fixture = try InkFixtureLoader.load(name, file: #filePath)
        let bounds = InkBounds.enclosing(fixture.strokes.map(\.bounds))
        let scale = Double(geometry.lane.height * 0.60) / bounds.height
        let origin = CGPoint(x: geometry.lane.minX + geometry.lane.width * fraction - geometry.frame.minX,
                             y: geometry.lane.midY - geometry.lane.height * 0.30 - geometry.frame.minY)
        return fixture.strokes.enumerated().map { index, source in
            stroke(source.points.map {
                CGPoint(x: origin.x + CGFloat(($0.x - bounds.minX) * scale),
                        y: origin.y + CGFloat(($0.y - bounds.minY) * scale))
            }, seed: seed + UInt32(index))
        }
    }

    private func divider(_ fraction: CGFloat, geometry: Geometry, seed: UInt32) -> PKStroke {
        let x = geometry.lane.minX + geometry.lane.width * fraction - geometry.frame.minX
        return stroke([
            CGPoint(x: x, y: geometry.lane.minY + geometry.lane.height * 0.04 - geometry.frame.minY),
            CGPoint(x: x, y: geometry.lane.maxY - geometry.lane.height * 0.04 - geometry.frame.minY)
        ], seed: seed)
    }

    private func stroke(_ locations: [CGPoint], seed: UInt32) -> PKStroke {
        let points = locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.002,
                size: .init(width: 2.5, height: 2.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points, creationDate: Date()),
            transform: .identity, mask: nil, randomSeed: seed)
    }

    private func activate(_ labels: [String], host: Host) async throws {
        var action: NativeAccessibilityLookup.Node?
        assertTrue(await eventually(timeout: 5) {
            host.window.layoutIfNeeded()
            let nodes = (try? NativeAccessibilityLookup.nodes(in: host.window)) ?? []
            action = labels.lazy.compactMap { label in
                nodes.first { $0.isButton && $0.isEnabled && $0.element.accessibilityLabel == label }
            }.first
            return action != nil
        }, "The normal render action must remain reachable: \(labels)")
        guard let action else { throw NSError(domain: "OnlineChordInkEditorWorkflowTests", code: 2) }
        if let button = action.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(action.element.accessibilityActivate()) }
    }

    private func events(_ chart: Chart) -> [ChordEvent] { chart.measures.flatMap(\.chordEvents) }
    private func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
    private func assertSameInk(_ expected: PKDrawing, _ current: PKDrawing,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: expected, current: current),
                      "Only the original chord source may be consumed", file: file, line: line)
    }
    private func assertTrue(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(value, message, file: file, line: line)
    }
    private func eventually(timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        } while Date() < deadline
        return condition()
    }
}

@MainActor
private final class OnlineEditorWorkflowChartModel: ObservableObject {
    @Published var chart: Chart
    init(_ chart: Chart) { self.chart = chart }
}

private final class EditorWorkflowOnlineProvider: OnlineChordInkRecognizing {
    private let lock = NSLock()
    private var captured: [[InkStroke]] = []
    private let isOnline: Bool
    private let model: String
    private let replyDelay: TimeInterval
    init(isOnline: Bool, model: String, replyDelay: TimeInterval) {
        self.isOnline = isOnline
        self.model = model
        self.replyDelay = replyDelay
    }
    var requests: [[InkStroke]] { lock.lock(); defer { lock.unlock() }; return captured }

    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        lock.lock(); captured.append(strokes); lock.unlock()
        let result: ChordInkRecognitionResult? = isOnline ? .init(
            rawCandidates: ["Bbmaj7"], glyphCandidates: [],
            match: ChordRecognitionCompendium.match("Bbmaj7"), confidence: 0,
            onlineEvidence: .init(provider: "openai", model: model)
        ) : nil
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + replyDelay) { completion(result) }
    }
}
#endif
