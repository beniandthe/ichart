#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Includes the scoped canvas's real touchesBegan hook before the PencilKit
/// delegate callbacks. Calling only the delegate skips a production boundary
/// which can otherwise cancel unchanged work before a new stroke is captured.
@MainActor
final class ChordInkLivePencilBoundaryTests: XCTestCase {
    func testRealPencilBeginPreservesHeldAutomaticPreparationInBothStyles() async throws {
        for style: ChartLayoutStyle in [.simpleChordSheet, .rhythmSectionSheet] {
            let host = try await makeHost(style: style)
            let gate = LivePencilPreparationGate()
            defer { gate.release(); host.close() }
            host.view.chordInkPreparationTestHook = gate.receive
            let first = fStroke()
            input([first], host: host)
            let entered = await eventually { gate.hasEntered }
            XCTAssertTrue(entered, "The actual source-preparation worker must be held: \(style)")
            XCTAssertEqual(host.view.chordInkPreparationDebugState["preparationInFlight"], "true")

            // This handler runs from LeadSheetScopedInkCanvasView.touchesBegan,
            // before any drawing callback can preserve the old immutable pass.
            host.ink.liveInkInputBeganHandler?()
            host.view.canvasViewDidBeginUsingTool(host.ink)
            XCTAssertEqual(host.view.chordInkPreparationDebugState["preparationInFlight"], "true",
                "A later Pencil contact must not cancel an unchanged earlier preparation: \(style)")
            let later = gStroke()
            setDrawing([first, later], host: host)
            gate.release()
            let completedEarlier = await eventually {
                host.view.chordPreviewState.draftChords.contains { $0.previewText == "F" }
            }
            XCTAssertTrue(completedEarlier,
                "The earlier immutable source must finish while the later Pencil session is still active: \(style)")
            XCTAssertTrue(host.view.chart.measures.flatMap(\.chordEvents).isEmpty,
                "Preparing a prefix must not commit beneath an active Pencil")
            assertSource(PKDrawing(strokes: [first, later]), host.ink.drawing)

            host.view.canvasViewDidEndUsingTool(host.ink)
            let drained = await eventually {
                guard let inputAt = host.coordinator.automaticRenderReferenceAt else { return false }
                if let outcome = host.view.renderChordDraftAutomatically(chart: host.view.chart,
                    state: host.view.chordPreviewState, now: Date(), lastInputAt: inputAt) {
                    host.view.chart = outcome.chart
                    host.view.chordPreviewState = outcome.remainingState
                }
                return host.view.chart.measures.flatMap(\.chordEvents).count == 2
                    && host.ink.drawing.strokes.isEmpty
            }
            XCTAssertTrue(drained, "Both chords must clear after pen-up without another Pencil contact: \(style)")
            XCTAssertNil(host.view.chart.pageHandwrittenChordData)
            let events = host.view.chart.measures.flatMap(\.chordEvents)
            XCTAssertEqual(events.map(\.rawInput), ["F", "G"])
            if events.count == 2 {
                for (event, source) in zip(events, [first, later]) {
                    assertSource(PKDrawing(strokes: [source]), try PKDrawing(data: XCTUnwrap(event.sourceInkData)))
                }
            }
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(host.view.chart))
            XCTAssertEqual(reopened, host.view.chart)
        }
    }

    func testContactProtectsReadySourceBeforePencilKitReportsItsNextStroke() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = try await makeHost(style: style)
            defer { host.close() }
            let first = fStroke()
            input([first], host: host)
            let ready = await eventually {
                host.view.hasCurrentAutomaticChordCensus
                    && host.view.chordPreviewState.draftChords.contains { $0.previewText == "F" }
            }
            XCTAssertTrue(ready)
            let readyAt = try XCTUnwrap(host.coordinator.automaticRenderReferenceAt)
            let deadline = readyAt.addingTimeInterval(10)
            let state = host.view.chordPreviewState
            // The old deadline can fire while the new Pencil contact exists
            // only on screen. PKDrawing still contains just the first chord.
            let observer = host.ink.chordContact
            XCTAssertFalse(observer.cancelsTouchesInView)
            XCTAssertFalse(observer.canPrevent(host.ink.drawingGestureRecognizer))
            XCTAssertFalse(observer.canBePrevented(by: host.ink.drawingGestureRecognizer))
            observer.beginContact()
            XCTAssertTrue(observer.isDown)
            let attempt = host.view.attemptChordDraftAutomatically(chart: host.view.chart,
                state: state, now: deadline, lastInputAt: readyAt)
            XCTAssertNil(attempt.outcome, "A render here would replace PencilKit's in-flight stroke")
            XCTAssertEqual(attempt.feedback.globalReason, .waiting)
            XCTAssertTrue(host.view.chart.measures.flatMap(\.chordEvents).isEmpty)
            assertSource(PKDrawing(strokes: [first]), host.ink.drawing)
            host.view.canvasViewDidBeginUsingTool(host.ink)
            // The tool delegate may also end *before* the contact ends.
            host.view.canvasViewDidEndUsingTool(host.ink)
            func stillWaiting() -> Bool {
                let retry = host.view.attemptChordDraftAutomatically(chart: host.view.chart,
                    state: state, now: deadline, lastInputAt: host.coordinator.automaticRenderReferenceAt)
                return retry.outcome == nil && retry.feedback.globalReason == .waiting
            }
            XCTAssertTrue(stillWaiting())
            observer.finishContact(cancelled: false)
            XCTAssertTrue(stillWaiting(), "A delayed append is still outstanding")
            let next = gStroke()
            setDrawing([first, next], host: host)
            let drained = await eventually {
                guard let reference = host.coordinator.automaticRenderReferenceAt else { return false }
                if let result = host.view.renderChordDraftAutomatically(chart: host.view.chart,
                    state: host.view.chordPreviewState, now: Date(), lastInputAt: reference) {
                    host.view.chart = result.chart
                    host.view.chordPreviewState = result.remainingState
                }
                return host.view.chart.measures.flatMap(\.chordEvents).count == 2 && host.ink.drawing.strokes.isEmpty
            }
            XCTAssertTrue(drained)
            let events = host.view.chart.measures.flatMap(\.chordEvents)
            XCTAssertEqual(events.map(\.rawInput), ["F", "G"])
            for (event, source) in zip(events, [first, next]) {
                assertSource(PKDrawing(strokes: [source]), try PKDrawing(data: XCTUnwrap(event.sourceInkData)))
            }
        }
    }

    func testModelEchoDoesNotReplaceUnreportedInkAndCancelledContactReleasesRender() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [true, false] {
                let host = try await makeHost(style: style, manual: manual)
                defer { host.close() }
                let observer = host.ink.chordContact
                let source = PKDrawing(strokes: [fStroke()])
                observer.beginContact()
                host.view.canvasViewDidBeginUsingTool(host.ink)
                host.ink.delegate = nil
                host.ink.drawing = source
                host.view.chart.updatedAt = Date()
                host.view.layoutIfNeeded()
                assertSource(source, host.ink.drawing)
                host.ink.delegate = host.view
                host.view.canvasViewDrawingDidChange(host.ink)
                observer.finishContact(cancelled: false)
                XCTAssertEqual(host.view.chordInkPreparationDebugState["usingPencil"], "true")
                host.view.canvasViewDidEndUsingTool(host.ink)
                let ready = await eventually { host.view.chordPreviewState.draftChords.first?.previewText == "F" }
                XCTAssertTrue(ready)
                observer.beginContact()
                XCTAssertNil(host.view.renderChordDraftAtomically(chart: host.view.chart,
                    state: host.view.chordPreviewState))
                observer.finishContact(cancelled: true)
                XCTAssertEqual(host.view.chordInkPreparationDebugState["usingPencil"], "false")
                assertSource(source, host.ink.drawing)
                let done = await eventually {
                    let state = host.view.chordPreviewState
                    if manual {
                        return host.view.renderChordDraftAtomically(chart: host.view.chart,
                            state: state)?.canConsumeSource == true
                    }
                    return host.view.renderChordDraftAutomatically(chart: host.view.chart, state: state,
                        now: Date().addingTimeInterval(10),
                        lastInputAt: host.coordinator.automaticRenderReferenceAt) != nil
                }
                XCTAssertTrue(done, "A cancelled touch must not stall the earlier mark")
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
            }
        }
    }

    func testRealPencilBeginRetainsCompletedAutomaticCensusInBothStyles() async throws {
        for style: ChartLayoutStyle in [.simpleChordSheet, .rhythmSectionSheet] {
            let host = try await makeHost(style: style)
            defer { host.close() }
            input([fStroke()], host: host)
            let ready = await eventually {
                host.view.hasCurrentAutomaticChordCensus
                    && host.view.chordPreviewState.draftChords.contains { $0.previewText == "F" }
            }
            XCTAssertTrue(ready)
            let priorState = host.view.chordPreviewState
            host.ink.liveInkInputBeganHandler?()
            host.view.canvasViewDidBeginUsingTool(host.ink)
            XCTAssertTrue(host.view.hasCurrentAutomaticChordCensus,
                "Contact alone has not changed source and must not discard its validated census: \(style)")
            XCTAssertEqual(host.view.chordPreviewState, priorState)
            assertSource(PKDrawing(strokes: [fStroke()]), host.ink.drawing)
            host.view.canvasViewDidEndUsingTool(host.ink)
        }
    }

    func testRealPencilBeginStillInvalidatesHeldManualPreviewWithoutErasingSource() async throws {
        for style: ChartLayoutStyle in [.simpleChordSheet, .rhythmSectionSheet] {
            let host = try await makeHost(style: style, manual: true)
            let gate = LivePencilPreparationGate()
            defer { gate.release(); host.close() }
            host.view.chordInkPreparationTestHook = gate.receive
            let first = fStroke()
            input([first], host: host)
            let entered = await eventually { gate.hasEntered }
            XCTAssertTrue(entered)
            host.ink.liveInkInputBeganHandler?()
            host.view.canvasViewDidBeginUsingTool(host.ink)
            let later = gStroke()
            setDrawing([first, later], host: host)
            gate.release()
            try await Task.sleep(nanoseconds: 100_000_000)
            XCTAssertTrue(host.view.chordPreviewState.draftChords.isEmpty,
                "A manual preview must not publish the obsolete one-chord source")
            XCTAssertTrue(host.view.chart.measures.flatMap(\.chordEvents).isEmpty)
            assertSource(PKDrawing(strokes: [first, later]), host.ink.drawing)
            host.view.canvasViewDidEndUsingTool(host.ink)
        }
    }

    func testRenderedChordRepeatClearsBeforeAnotherContactAndMeasureMoveInBothStylesAndModes() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                var chart = Chart.blank(title: "Disposable repeat-source clearing", measureCount: 2, layoutStyle: style)
                chart.hasCompletedInitialSetup = true
                let ids = chart.measures.map(\.id)
                for row in chart.systems.indices {
                    for index in chart.systems[row].measures.indices {
                        chart.systems[row].measures[index].authoringState = .committed
                        chart.systems[row].measures[index].barlineAfter = .single
                    }
                }
                XCTAssertTrue(chart.adoptPaperMeasureLayout([[ids[0]: 0...0.45, ids[1]: 0.45...0.90]]))
                XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("C"),
                    rawInput: "C", to: ids[0], atFraction: 0))
                let pageInk = PKDrawing(strokes: [stroke([.init(x: 14, y: 300), .init(x: 29, y: 306)], seed: 711)])
                chart.pageHandwrittenNotationData = pageInk.dataRepresentation()
                chart.systems[0].measures[0].handwrittenRhythmicNotationData =
                    PKDrawing(strokes: [stroke([.init(x: 11, y: 12), .init(x: 21, y: 17)], seed: 712)])
                        .dataRepresentation()
                let originalPageInk = chart.pageHandwrittenNotationData
                let originalRhythmicInk = Dictionary(uniqueKeysWithValues: chart.measures.map {
                    ($0.id, $0.handwrittenRhythmicNotationData)
                })
                let host = try await makeHost(style: style, manual: manual, suppliedChart: chart, realReader: true)
                defer { host.close() }
                let repeatSource = try chordRepeatSource(in: host, measureID: ids[1])
                input(repeatSource.strokes, host: host)
                let rendered = await eventually {
                    guard host.view.chordPreviewState.draftChords.contains(where: { $0.previewText == "•/•" }) else {
                        return false
                    }
                    if manual {
                        guard let outcome = host.view.renderChordDraftAtomically(chart: host.view.chart,
                            state: host.view.chordPreviewState), outcome.canConsumeSource else { return false }
                        XCTAssertTrue(host.ink.drawing.strokes.isEmpty,
                            "Manual consumption must clear live source before publishing its chart")
                        host.view.chart = outcome.chart
                        host.view.chordPreviewState = outcome.retainedDraft?.state ?? .init()
                    } else {
                        guard let inputAt = host.coordinator.automaticRenderReferenceAt,
                              let outcome = host.view.renderChordDraftAutomatically(chart: host.view.chart,
                                state: host.view.chordPreviewState, now: Date(), lastInputAt: inputAt) else { return false }
                        XCTAssertTrue(host.ink.drawing.strokes.isEmpty,
                            "Automatic consumption must clear live source before publishing its chart")
                        host.view.chart = outcome.chart
                        host.view.chordPreviewState = outcome.remainingState
                    }
                    return true
                }
                XCTAssertTrue(rendered, "The real offline repeat fixture must render: \(style), manual=\(manual)")
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
                XCTAssertNil(host.view.chart.pageHandwrittenChordData)
                let repeatEvent = try XCTUnwrap(host.view.chart.measure(id: ids[1])?.chordEvents.first)
                XCTAssertEqual(repeatEvent.symbol.kind, .chordRepeat)
                assertSource(repeatSource, try PKDrawing(data: XCTUnwrap(repeatEvent.sourceInkData)))

                // Let any queued pressure/delegate/model turn settle without
                // providing another contact that could accidentally clear ink.
                await nextMainTurn()
                host.view.canvasViewDrawingDidChange(host.ink)
                await nextMainTurn()
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
                XCTAssertNil(host.view.chart.pageHandwrittenChordData)
                XCTAssertEqual(host.view.chart.pageHandwrittenNotationData, originalPageInk)
                for id in ids {
                    XCTAssertEqual(host.view.chart.measure(id: id)?.handwrittenRhythmicNotationData,
                        originalRhythmicInk[id] ?? nil)
                }
                for measure in host.view.chart.measures where !ids.contains(measure.id) {
                    XCTAssertNil(measure.handwrittenRhythmicNotationData,
                        "A newly created writing tail must contain no copied rhythmic source")
                }

                host.view.interactionMode = .browse
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                await nextMainTurn()
                XCTAssertTrue(host.ink.isHidden, "Select must not leave the draft source canvas over notation")
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
                host.view.selectedMeasureID = ids[1]
                let layout = LeadSheetPageLayoutEngine.pageLayout(for: host.view.chart, pageSize: host.view.bounds.size)
                let measure = try XCTUnwrap(layout.systems.first?.measures.first { $0.sourceMeasureID == ids[1] })
                let grip = LeadSheetMeasureResizeGeometry.moveHandleFrame(for: measure)
                let start = CGPoint(x: grip.midX, y: grip.midY)
                XCTAssertTrue(host.view.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
                let pan = LivePencilMeasurePan(point: start, view: host.view)
                host.view.handleRenderedObjectMovePan(pan)
                pan.point.x -= 60
                pan.simulatedState = .changed
                host.view.handleRenderedObjectMovePan(pan)
                pan.simulatedState = .ended
                host.view.handleRenderedObjectMovePan(pan)
                host.view.selectedMeasureID = nil
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                await nextMainTurn()
                XCTAssertNotEqual(host.view.chart.measure(id: ids[1])?.paperLayout,
                    chart.measure(id: ids[1])?.paperLayout, "The repeat's measure must actually move")
                XCTAssertNil(host.view.chart.pageHandwrittenChordData)
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
                XCTAssertTrue(host.ink.isHidden)
                XCTAssertEqual(host.view.chart.pageHandwrittenNotationData, originalPageInk)
                for id in ids {
                    XCTAssertEqual(host.view.chart.measure(id: id)?.handwrittenRhythmicNotationData,
                        chart.measure(id: id)?.handwrittenRhythmicNotationData)
                }
                let fresh = try await makeHost(style: style, suppliedChart: host.view.chart, realReader: true)
                defer { fresh.close() }
                fresh.view.interactionMode = .browse
                fresh.view.layoutIfNeeded()
                await nextMainTurn()
                XCTAssertEqual(try XCTUnwrap(backingImage(host.view).pngData()),
                    try XCTUnwrap(backingImage(fresh.view).pngData()),
                    "The moved backing pixels must match a fresh canvas without a source ghost")
                let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                    from: ChartPersistenceCoders.encoder.encode(host.view.chart))
                XCTAssertEqual(reopened, host.view.chart)
            }
        }
    }

    private struct Host {
        let view: LeadSheetCanvasUIKitView
        let ink: LeadSheetScopedInkCanvasView
        let window: UIWindow
        let coordinator: ChordInkDraftRenderCoordinator
        func close() {
            view.chordInkPreparationTestHook = nil
            view.onChordInkDraftPreviewChanged = nil
            view.recognizesChordInk = false
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    private func makeHost(style: ChartLayoutStyle, manual: Bool = false,
        suppliedChart: Chart? = nil, realReader: Bool = false) async throws -> Host {
        let size = CGSize(width: 900, height: 1_400)
        var chart = suppliedChart ?? Chart.draft(title: "Disposable real Pencil boundary", layoutStyle: style)
        if suppliedChart == nil {
            chart.completeInitialSetup(title: chart.title, key: .cMajor,
                meter: .init(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 4)
        }
        let reader: any ChordInkRecognizing = realReader
            ? ChordInkMaximumTrustRecognizer() : LivePencilBoundaryRecognizer()
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: size),
            chordInkRecognizer: reader, inputEnvironment: .simulator)
        view.chart = chart
        view.interactionMode = .chordEntry
        view.manualRenderWithPreview = manual
        let coordinator = ChordInkDraftRenderCoordinator()
        view.chordDraftRenderCoordinator = coordinator
        view.onChordInkDraftPreviewChanged = { [weak view] payloads in
            guard let view else { return }
            let inputs = payloads.compactMap { payload -> ChordInkDraftInput? in
                guard let measure = view.chart.measure(id: payload.target.measureID) else { return nil }
                let decision = ChordInkRecognitionPolicy.decision(for: payload.result)
                return ChordInkDraftInput(measureID: payload.target.measureID, measureIndex: measure.index,
                    targetFraction: payload.target.fraction, visualOrder: payload.visualOrder,
                    laneLocation: payload.laneLocation, layoutPageSize: payload.layoutPageSize,
                    drawingData: payload.drawingData, candidateTexts: payload.result.rawCandidates,
                    bestCandidateText: decision.acceptedText ?? payload.result.match?.displayText,
                    confidence: payload.result.confidence, strokeCount: payload.timing.strokeCount,
                    recognitionResult: payload.result, primaryDecision: decision, recognitionDecision: decision,
                    targetLifecycle: payload.targetLifecycle, requiresManualReviewOnly: payload.requiresManualReviewOnly)
            }
            var state = view.chordPreviewState
            state.replaceDraftChords(with: inputs)
            view.chordPreviewState = state
        }
        let controller = UIViewController()
        controller.view = view
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let ink = try XCTUnwrap(view.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
        // Responder/visibility changes intentionally finish after the current
        // representable turn; tests must honor that production safety boundary.
        await nextMainTurn()
        XCTAssertFalse(ink.isHidden)
        return Host(view: view, ink: ink, window: window, coordinator: coordinator)
    }

    private func input(_ strokes: [PKStroke], host: Host) {
        host.ink.liveInkInputBeganHandler?()
        host.view.canvasViewDidBeginUsingTool(host.ink)
        setDrawing(strokes, host: host)
        host.view.canvasViewDidEndUsingTool(host.ink)
    }

    private func setDrawing(_ strokes: [PKStroke], host: Host) {
        host.ink.drawing = PKDrawing(strokes: strokes)
        host.view.canvasViewDrawingDidChange(host.ink)
    }

    private func fStroke() -> PKStroke {
        stroke([.init(x: 20, y: 44), .init(x: 20, y: 12), .init(x: 42, y: 12),
            .init(x: 20, y: 12), .init(x: 20, y: 27), .init(x: 37, y: 27)], seed: 171)
    }

    private func gStroke() -> PKStroke {
        stroke([.init(x: 242, y: 14), .init(x: 226, y: 12), .init(x: 220, y: 20),
            .init(x: 220, y: 37), .init(x: 226, y: 44), .init(x: 242, y: 41),
            .init(x: 242, y: 28), .init(x: 232, y: 28)], seed: 172)
    }

    private func stroke(_ locations: [CGPoint], seed: UInt32) -> PKStroke {
        let points = locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.01,
                size: .init(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: .init(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points,
                creationDate: Date(timeIntervalSinceReferenceDate: Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)
    }

    private func assertSource(_ expected: PKDrawing, _ actual: PKDrawing,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: expected, current: actual),
            "Exact source paths and ownership must remain unchanged", file: file, line: line)
    }

    private func chordRepeatSource(in host: Host, measureID: UUID) throws -> PKDrawing {
        let page = LeadSheetPageLayoutEngine.pageLayout(for: host.view.chart,
            pageSize: host.view.bounds.size, includesChordInkContinuationLanes: true)
        let system = try XCTUnwrap(page.systems.first)
        let measure = try XCTUnwrap(system.measures.first { $0.sourceMeasureID == measureID })
        let lane = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemLaneFrame(
            for: system, paperFrame: page.paperFrame(for: system)))
        let scope = LeadSheetActiveInkScope.chordWritingFrame(for: page)
        let fixture = try InkFixtureLoader.load("ChordRepeatCaptured01", file: #filePath)
        let bounds = InkBounds.enclosing(fixture.strokes.map(\.bounds))
        let scale = Double(lane.height * 0.60) / bounds.height
        let origin = CGPoint(x: measure.chordBandFrame.minX + 8 - scope.minX,
            y: lane.midY - lane.height * 0.30 - scope.minY)
        let strokes = fixture.strokes.enumerated().map { index, source in
            stroke(source.points.map {
                CGPoint(x: origin.x + CGFloat(($0.x - bounds.minX) * scale),
                    y: origin.y + CGFloat(($0.y - bounds.minY) * scale))
            }, seed: 900 + UInt32(index))
        }
        return PKDrawing(strokes: strokes)
    }

    private func nextMainTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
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

    private func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(5)
        repeat {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        } while Date() < deadline
        return condition()
    }
}

private final class LivePencilPreparationGate {
    private let condition = NSCondition()
    private var entered = false
    private var released = false
    var hasEntered: Bool { condition.lock(); defer { condition.unlock() }; return entered }
    func receive(_ result: ChordInkRecognitionPreparationResult) {
        condition.lock(); defer { condition.unlock() }
        guard !released else { return }
        entered = true
        condition.broadcast()
        let deadline = Date().addingTimeInterval(12)
        while !released && condition.wait(until: deadline) {}
    }
    func release() {
        condition.lock(); defer { condition.unlock() }
        released = true
        condition.broadcast()
    }
}

/// Recognition labels are controlled so these tests isolate cancellation and
/// source ownership at the real canvas boundary, rather than reader accuracy.
private struct LivePencilBoundaryRecognizer: ChordInkRecognizing {
    func recognize(strokes: [InkStroke], options: ChordInkRecognitionOptions) -> ChordInkRecognitionResult {
        let text = (strokes.map(\.bounds.minX).min() ?? 0) < 150 ? "F" : "G"
        return ChordInkRecognitionResult(rawCandidates: [text], glyphCandidates: [],
            match: ChordRecognitionCompendium.match(text), confidence: 4.5,
            candidateScores: [.init(text: text, displayText: text, confidence: 4.5)])
    }
}

@MainActor
private final class LivePencilMeasurePan: UIPanGestureRecognizer {
    var point: CGPoint
    var simulatedState: UIGestureRecognizer.State = .began
    private let coordinateView: UIView
    init(point: CGPoint, view: UIView) {
        self.point = point
        coordinateView = view
        super.init(target: nil, action: nil)
    }
    override var state: UIGestureRecognizer.State {
        get { simulatedState }
        set { simulatedState = newValue }
    }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
    override func translation(in view: UIView?) -> CGPoint { .zero }
}
#endif
