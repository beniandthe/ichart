#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Drives real PencilKit delegate scheduling, current-source preparation,
/// incremental result publication and selective canvas consumption together.
/// A blocked reader proves independence without asserting device latency.
@MainActor
final class ChordInkIncrementalHostOrchestrationTests: XCTestCase {
    private let pageSize = CGSize(width: 900, height: 1_400)

    func testEarlierCommitReusesLaterHTTPRequestInSimpleAutomaticFlow() async throws {
        try await exerciseOriginHandoff(style: .simpleChordSheet, manual: false)
    }

    func testEarlierCommitReusesLaterHTTPRequestInRhythmAutomaticFlow() async throws {
        try await exerciseOriginHandoff(style: .rhythmSectionSheet, manual: false)
    }

    func testEarlierEraseReusesLaterHTTPRequestInSimpleManualFlow() async throws {
        try await exerciseOriginHandoff(style: .simpleChordSheet, manual: true)
    }

    func testEarlierEraseReusesLaterHTTPRequestInRhythmManualFlow() async throws {
        try await exerciseOriginHandoff(style: .rhythmSectionSheet, manual: true)
    }

    func testScopeReplacementKeepsBothUnchangedTrailingHTTPRequestsBeforePruning() async throws {
        try await exerciseWholeCensusHandoff(finishesInsideHandoff: false)
        try await exerciseWholeCensusHandoff(finishesInsideHandoff: true)
    }

    private func exerciseWholeCensusHandoff(finishesInsideHandoff: Bool) async throws {
        let firstG = expectation(description: "G HTTP is held")
        let firstF = expectation(description: "F read completes before scope replacement")
        let survivors = expectation(description: "both replacement envelopes receive their shared reads")
        survivors.expectedFulfillmentCount = 2
        survivors.assertForOverFulfill = true
        let fixture = OriginHandoffTransport(onFirstG: { firstG.fulfill() })
        let session = ChordInkRecognitionSession(queue: .init(label: "scope-http-handoff"),
            recognizer: ChordInkRecognizer(), onlineRecognizer: fixture, allowsPersonalInk: false)
        defer { session.cancelPendingWork(); fixture.close() }
        let f = fStroke(), g = gStroke()
        let a = stroke([CGPoint(x: 440, y: 44), CGPoint(x: 452, y: 12), CGPoint(x: 465, y: 44),
            CGPoint(x: 458, y: 29), CGPoint(x: 446, y: 29)], seed: 19)
        let page = PKDrawing(strokes: [f, g, a])
        let prepared = PencilKitInkAdapter.inkStrokes(from: page)
        XCTAssertEqual(prepared.count, 3)
        let requests = prepared.enumerated().map { index, source in
            ChordInkRecognitionSessionRequest(requestID: UUID(), scheduledAt: Date(), requestedDelay: 0,
                strokes: [source], drawingData: PKDrawing(strokes: [[f, g, a][index]]).dataRepresentation(),
                target: (UUID(), 0.3), options: .live)
        }
        var originalPublications: [UUID] = []
        session.startIncremental(requests: requests) { payload in
            originalPublications.append(payload.requestID)
            if payload.result.match?.displayText == "F" { firstF.fulfill() }
        }
        await fulfillment(of: [firstG, firstF], timeout: 3)
        let bothStarted = await eventually { fixture.aPOSTCount == 1 }
        XCTAssertTrue(bothStarted)
        let remaining = PencilKitInkAdapter.inkStrokes(from: PKDrawing(strokes: [g, a]))
        var latest = Array(requests.dropFirst())
        for index in latest.indices {
            latest[index].requestID = UUID()
            latest[index].target.measureID = UUID()
            latest[index].strokes = [remaining[index]]
        }
        // The host already validated these successor sources before its
        // layout/scope reset; old work IDs are invalid in either ordering.
        session.cancelIncrementalWork(replacingOnlineSources: latest)
        if finishesInsideHandoff {
            fixture.releaseG()
            let completedInsideGap = await eventually { fixture.heldResponseCount == 2 }
            XCTAssertTrue(completedInsideGap,
                "Both HTTP answers must actually complete while no replacement publication work exists")
            XCTAssertEqual(originalPublications, [requests[0].requestID])
        }
        var currentPublications: [ChordInkRecognitionProposalPayload] = []
        session.startIncremental(requests: latest) { payload in
            currentPublications.append(payload); survivors.fulfill()
        }
        let replacementCallsStarted = await eventually { fixture.gLogicalCallCount >= 2 }
        XCTAssertTrue(replacementCallsStarted)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(fixture.gPOSTCount, 1)
        XCTAssertEqual(fixture.aPOSTCount, 1,
            "Attaching G must not prune unchanged A before A's replacement consumer reaches transport")
        fixture.releaseG()
        await fulfillment(of: [survivors], timeout: 3)
        XCTAssertEqual(originalPublications, [requests[0].requestID],
            "Obsolete G/A work IDs may keep resource leases but must never publish old placement")
        XCTAssertEqual(Set(currentPublications.map(\.requestID)), Set(latest.map(\.requestID)))
        for payload in currentPublications {
            let current = try XCTUnwrap(latest.first { $0.requestID == payload.requestID })
            XCTAssertEqual(payload.strokes, current.strokes)
            XCTAssertEqual(payload.drawingData, current.drawingData)
            XCTAssertEqual(payload.target.measureID, current.target.measureID)
        }
        XCTAssertEqual(fixture.gPOSTCount, 1)
        XCTAssertEqual(fixture.aPOSTCount, 1)
    }

    /// The real URLSession transport holds G while the normal canvas consumes
    /// (Automatic) or the user erases (Manual) the earlier F. A new current
    /// envelope may replace the old one; its unchanged crop must retain one
    /// HTTP request, then commit with the latest original source ownership.
    private func exerciseOriginHandoff(style: ChartLayoutStyle, manual: Bool) async throws {
        let gStarted = expectation(description: "later source reached the intercepted HTTP boundary")
        let fRendered = manual ? nil : expectation(description: "earlier chord rendered independently")
        let allRendered = expectation(description: "current later source rendered and cleared")
        let fixture = OriginHandoffTransport(onFirstG: { gStarted.fulfill() })
        let host = try await makeHost(ChordInkRecognizer(), style: style, manual: manual)
        host.view.chordInkOnlineRecognizer = fixture
        defer {
            host.view.onChordInkDraftPreviewChanged = nil
            host.view.recognizesChordInk = false
            host.window.isHidden = true
            fixture.close()
        }
        let f = fStroke()
        let g = gStroke()
        var didRenderF = false
        var didRenderG = false
        var gPublications = 0
        host.view.onChordInkDraftPreviewChanged = { payloads in
            let state = self.previewState(payloads, chart: host.view.chart)
            host.view.chordPreviewState = state
            if let payload = payloads.first(where: { $0.result.match?.displayText == "G" }) {
                gPublications += 1
                XCTAssertEqual(payload.strokes.map(\.creationTimeOffset), [0],
                    "Publication must carry the current source envelope, not the obsolete page clock")
                XCTAssertEqual(payload.targetLifecycle?.ownership.preparedStrokes, payload.strokes)
                XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                    expected: PKDrawing(strokes: [g]),
                    current: try! PKDrawing(data: payload.drawingData)))
            }
            if manual {
                guard !didRenderG, state.draftChords.contains(where: { $0.previewText == "G" }),
                    let outcome = host.view.renderChordDraftAtomically(chart: host.view.chart, state: state) else { return }
                didRenderG = true
                host.view.chart = outcome.chart
                XCTAssertEqual(outcome.result.renderedChordCount, 1)
                allRendered.fulfill()
            } else {
                guard let input = host.coordinator.lastInputAt else { return }
                if !didRenderF, state.draftChords.contains(where: { $0.previewText == "F" }),
                   let outcome = host.view.renderChordDraftAutomatically(chart: host.view.chart,
                        state: state, now: Date(), lastInputAt: input) {
                    didRenderF = true
                    XCTAssertEqual(outcome.result.renderedChordCount, 1)
                    fRendered?.fulfill()
                } else if !didRenderG, state.draftChords.contains(where: { $0.previewText == "G" }),
                          let outcome = host.view.renderChordDraftAutomatically(chart: host.view.chart,
                            state: state, now: Date(), lastInputAt: input) {
                    didRenderG = true
                    XCTAssertEqual(outcome.result.renderedChordCount, 1)
                    allRendered.fulfill()
                }
            }
        }
        host.view.canvasViewDidBeginUsingTool(host.canvas)
        host.canvas.drawing = PKDrawing(strokes: [f, g])
        host.view.canvasViewDrawingDidChange(host.canvas)
        host.view.canvasViewDidEndUsingTool(host.canvas)
        await fulfillment(of: [gStarted], timeout: 4)
        if manual {
            (host.canvas as? LeadSheetScopedInkCanvasView)?.liveInkInputBeganHandler?()
            host.view.canvasViewDidBeginUsingTool(host.canvas)
            host.canvas.drawing = PKDrawing(strokes: [g])
            host.view.canvasViewDrawingDidChange(host.canvas)
            host.view.canvasViewDidEndUsingTool(host.canvas)
            XCTAssertTrue(fixture.firstGSourceIsCurrent,
                "The exact surviving G source must keep its resource lease through Manual debounce, before new preparation")
            let preparedAgain = await eventually { fixture.gLogicalCallCount >= 2 }
            XCTAssertTrue(preparedAgain, "The manual source change must prepare its new current envelope")
        } else {
            await fulfillment(of: [try XCTUnwrap(fRendered)], timeout: 4)
            let currentCensus = await eventually { host.view.hasCurrentAutomaticChordCensus }
            XCTAssertTrue(currentCensus)
        }
        // Allow asynchronous transport admission/pruning to observe that
        // current census while G's network response remains deliberately held.
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(fixture.gPOSTCount, 1,
            "Unchanged later ink must not pay for a restarted HTTP request after the page clock rebases")
        XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).map(\.rawInput), manual ? [] : ["F"])
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
            expected: PKDrawing(strokes: [g]), current: host.canvas.drawing))
        fixture.releaseG()
        if !manual {
            // The real editor retries a trailing target at its existing
            // automatic deadline; this component fixture drives that timer
            // with real elapsed time, without forging Pencil input times.
            _ = await eventually(timeout: 3) {
                if didRenderG { return true }
                guard host.view.chordPreviewState.draftChords.contains(where: { $0.previewText == "G" }),
                    let input = host.coordinator.lastInputAt,
                    let outcome = host.view.renderChordDraftAutomatically(chart: host.view.chart,
                        state: host.view.chordPreviewState, now: Date(), lastInputAt: input) else { return false }
                didRenderG = true
                XCTAssertEqual(outcome.result.renderedChordCount, 1)
                allRendered.fulfill()
                return true
            }
        }
        await fulfillment(of: [allRendered], timeout: 4)
        XCTAssertEqual(fixture.gPOSTCount, 1)
        XCTAssertEqual(gPublications, 1, "Only the latest current envelope may publish the answer")
        let events = host.view.chart.measures.flatMap(\.chordEvents)
        XCTAssertEqual(events.map(\.rawInput), manual ? ["G"] : ["F", "G"])
        XCTAssertNil(host.view.chart.pageHandwrittenChordData)
        XCTAssertTrue(host.canvas.drawing.strokes.isEmpty)
        for (event, original) in zip(events, manual ? [g] : [f, g]) {
            let archived = try PKDrawing(data: XCTUnwrap(event.sourceInkData))
            XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                expected: PKDrawing(strokes: [original]), current: archived))
            XCTAssertEqual(archived.strokes.first?.path.creationDate, original.path.creationDate,
                "Recognition identity must not rewrite the original archive clock")
            XCTAssertTrue(event.sourceRecognitionPipelineVersion?.contains("online:openai@gpt-6.1-terra") == true)
        }
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(host.view.chart))
        XCTAssertEqual(reopened, host.view.chart)
        print("ORIGIN_HANDOFF_HTTP", "style", style, "manual", manual,
            "G_POST_count", fixture.gPOSTCount, "G_session_calls", fixture.gLogicalCallCount,
            "G_publications", gPublications, "draft_clear", host.canvas.drawing.strokes.isEmpty)
    }

    private func eventually(timeout: TimeInterval = 3, _ predicate: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if predicate() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return predicate()
    }

    func testRetainedPreviewPublishesOnceWhilePendingNeighborFinishesInBothStyles() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let blocked = expectation(description: "G started")
            let recognizer = HostOrchestrationBlockingRecognizer(blocks: .g, onBlocked: { blocked.fulfill() })
            let host = try await makeHost(recognizer, style: style)
            defer {
                host.view.onChordInkDraftPreviewChanged = nil
                recognizer.release.signal()
                host.view.recognizesChordInk = false
                host.window.isHidden = true
            }
            // Drive just the prepared census boundary, without a second
            // independently scheduled preparation from PencilKit.
            host.canvas.delegate = nil
            let strokes = [fStroke(), gStroke()]
            host.canvas.drawing = PKDrawing(strokes: strokes)
            let measureID = try XCTUnwrap(host.view.chart.measures.first?.id)
            let firstID = UUID()
            var requests = strokes.enumerated().map { index, stroke in
                let source = PKDrawing(strokes: [stroke])
                return ChordInkRecognitionSessionRequest(requestID: firstID, scheduledAt: Date(),
                    requestedDelay: 0, strokes: PencilKitInkAdapter.inkStrokes(from: source),
                    drawingData: source.dataRepresentation(), target: (measureID, index == 0 ? 0.1 : 0.7),
                    options: .live)
            }
            var publications: [[String]] = []
            var generations: [UUID] = []
            host.view.onChordInkDraftPreviewChanged = { payloads in
                guard let first = payloads.first else { return }
                generations.append(first.requestID)
                publications.append(payloads.map { $0.result.match?.displayText ?? "_" })
            }
            let revision = host.view.automaticChordInputRevision
            XCTAssertTrue(host.view.installAutomaticChordCensus(requests, forInkRevision: revision))
            await fulfillment(of: [blocked], timeout: 3)
            let fReady = await eventually { publications.last == ["F", "_"] }
            XCTAssertTrue(fReady)
            let nextID = UUID()
            for i in requests.indices { requests[i].requestID = nextID }
            publications.removeAll()
            generations.removeAll()
            XCTAssertTrue(host.view.installAutomaticChordCensus(requests, forInkRevision: revision))
            await nextMainTurn()
            XCTAssertEqual(publications, [["F", "_"]], "Cached F must not duplicate the entire preview")
            recognizer.release.signal()
            let gReady = await eventually { publications.last == ["F", "G"] }
            XCTAssertTrue(gReady)
            XCTAssertEqual(publications, [["F", "_"], ["F", "G"]])
            XCTAssertEqual(generations, [nextID, nextID])
            XCTAssertEqual(recognizer.startedTexts, ["F", "G"])
        }
    }

    func testActualInputRendersFWhileGReaderIsStillBlockedAndRetainsExactGSource() async throws {
        let gStarted = expectation(description: "G entered its reader")
        let fRendered = expectation(description: "F rendered independently of G")
        let recognizer = HostOrchestrationBlockingRecognizer(blocks: .g, onBlocked: {
            gStarted.fulfill()
        })
        let host = try await makeHost(recognizer)
        defer {
            host.view.onChordInkDraftPreviewChanged = nil
            recognizer.release.signal()
            host.view.recognizesChordInk = false
            host.window.isHidden = true
        }
        let f = fStroke()
        let g = gStroke()
        let expectedG = PKDrawing(strokes: [g])
        var didRenderF = false
        var sawCollectingCensus = false
        host.view.onChordInkDraftPreviewChanged = { payloads in
            let state = self.previewState(payloads, chart: host.view.chart)
            host.view.chordPreviewState = state
            if payloads.count == 2,
               payloads.allSatisfy({ $0.targetLifecycle?.stage == .collecting }) {
                sawCollectingCensus = true
            }
            guard !didRenderF,
                  state.draftChords.contains(where: {
                      $0.previewText == "F" && ChordInkAutomaticRenderPolicy.isTrusted($0)
                  }),
                  state.draftChords.contains(where: { $0.targetLifecycle?.stage == .collecting }),
                  let inputAt = host.coordinator.lastInputAt,
                  let outcome = host.view.renderChordDraftAutomatically(
                      chart: host.view.chart, state: state, now: Date(), lastInputAt: inputAt
                  ) else { return }
            didRenderF = true
            XCTAssertEqual(outcome.result.renderedChordCount, 1)
            XCTAssertEqual(outcome.chart.measures.flatMap(\.chordEvents).map(\.rawInput), ["F"])
            XCTAssertEqual(outcome.remainingState.draftChords.count, 1)
            XCTAssertEqual(outcome.remainingState.draftChords.first?.targetLifecycle?.stage, .collecting)
            fRendered.fulfill()
        }

        host.view.canvasViewDidBeginUsingTool(host.canvas)
        host.canvas.drawing = PKDrawing(strokes: [f, g])
        host.view.canvasViewDrawingDidChange(host.canvas)
        host.view.canvasViewDidEndUsingTool(host.canvas)

        await fulfillment(of: [gStarted, fRendered], timeout: 5)

        XCTAssertTrue(sawCollectingCensus, "Preparation must publish complete ownership before either read finishes")
        XCTAssertTrue(recognizer.isBlocked, "F must reach the real chart while G cannot finish")
        XCTAssertEqual(recognizer.completedTexts, ["F"])
        XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).map(\.rawInput), ["F"])
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
            expected: expectedG, current: host.canvas.drawing))
        let storedG = try PKDrawing(data: XCTUnwrap(host.view.chart.pageHandwrittenChordData))
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
            expected: expectedG, current: storedG))
    }

    func testActualGEditRefreshesCensusWithoutDiscardingBlockedUnchangedFRead() async throws {
        let fStarted = expectation(description: "F entered its reader")
        let changedCensus = expectation(description: "Changed G owns its latest source")
        let fRendered = expectation(description: "Unchanged F survived the G edit")
        let recognizer = HostOrchestrationBlockingRecognizer(blocks: .f, onBlocked: {
            fStarted.fulfill()
        })
        let host = try await makeHost(recognizer)
        defer {
            host.view.onChordInkDraftPreviewChanged = nil
            recognizer.release.signal()
            host.view.recognizesChordInk = false
            host.window.isHidden = true
        }
        let f = fStroke()
        let originalG = gStroke()
        let changedG = gStroke(xOffset: 8)
        let expectedChangedG = PKDrawing(strokes: [changedG])
        var editedG = false
        var didObserveChangedCensus = false
        var didRenderF = false
        host.view.onChordInkDraftPreviewChanged = { payloads in
            let state = self.previewState(payloads, chart: host.view.chart)
            host.view.chordPreviewState = state
            if editedG, !didObserveChangedCensus, payloads.count == 2,
               payloads.allSatisfy({ $0.targetLifecycle?.stage == .collecting }),
               let right = payloads.max(by: { ($0.visualOrder ?? 0) < ($1.visualOrder ?? 0) }),
               let currentG = try? PKDrawing(data: right.drawingData),
               ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: expectedChangedG, current: currentG) {
                didObserveChangedCensus = true
                changedCensus.fulfill()
            }
            guard didObserveChangedCensus, !didRenderF,
                  state.draftChords.contains(where: {
                      $0.previewText == "F" && ChordInkAutomaticRenderPolicy.isTrusted($0)
                  }),
                  let inputAt = host.coordinator.lastInputAt,
                  let outcome = host.view.renderChordDraftAutomatically(
                      chart: host.view.chart, state: state, now: Date(), lastInputAt: inputAt
                  ) else { return }
            didRenderF = true
            XCTAssertEqual(outcome.result.renderedChordCount, 1)
            fRendered.fulfill()
        }

        host.view.canvasViewDidBeginUsingTool(host.canvas)
        host.canvas.drawing = PKDrawing(strokes: [f, originalG])
        host.view.canvasViewDrawingDidChange(host.canvas)
        host.view.canvasViewDidEndUsingTool(host.canvas)
        await fulfillment(of: [fStarted], timeout: 5)

        editedG = true
        host.view.canvasViewDidBeginUsingTool(host.canvas)
        host.canvas.drawing = PKDrawing(strokes: [f, changedG])
        host.view.canvasViewDrawingDidChange(host.canvas)
        host.view.canvasViewDidEndUsingTool(host.canvas)
        await fulfillment(of: [changedCensus], timeout: 5)
        XCTAssertTrue(recognizer.isBlocked)
        XCTAssertTrue(host.view.chart.measures.allSatisfy(\.chordEvents.isEmpty))

        recognizer.release.signal()
        await fulfillment(of: [fRendered], timeout: 5)

        XCTAssertEqual(recognizer.startedTexts.filter { $0 == "F" }.count, 1,
            "Editing G must reuse the unchanged in-flight F request")
        XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).map(\.rawInput), ["F"])
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
            expected: expectedChangedG, current: host.canvas.drawing))
    }

    private struct Host {
        let view: LeadSheetCanvasUIKitView
        let canvas: PKCanvasView
        let window: UIWindow
        let coordinator: ChordInkDraftRenderCoordinator
    }

    private func nextMainTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    private func makeHost(_ recognizer: any ChordInkRecognizing,
        style: ChartLayoutStyle = .simpleChordSheet, manual: Bool = false) async throws -> Host {
        var chart = Chart.draft(title: "Incremental host orchestration", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 4)
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize),
            chordInkRecognizer: recognizer)
        view.chart = chart
        view.interactionMode = .chordEntry
        view.manualRenderWithPreview = manual
        let coordinator = ChordInkDraftRenderCoordinator()
        view.chordDraftRenderCoordinator = coordinator
        let controller = UIViewController()
        controller.view = view
        let window = UIWindow(frame: CGRect(origin: .zero, size: pageSize))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let canvas = try XCTUnwrap(view.subviews.compactMap { $0 as? PKCanvasView }.last)
        // Canvas visibility and responder admission finish after the representable turn.
        await nextMainTurn()
        XCTAssertFalse(canvas.isHidden)
        XCTAssertTrue(canvas.isUserInteractionEnabled)
        XCTAssertGreaterThan(canvas.bounds.width, 0)
        return Host(view: view, canvas: canvas, window: window, coordinator: coordinator)
    }

    private func previewState(_ payloads: [ChordInkRecognitionProposalPayload], chart: Chart) -> ChordPreviewState {
        let inputs = payloads.compactMap { payload -> ChordInkDraftInput? in
            guard let measure = chart.measure(id: payload.target.measureID) else { return nil }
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
        var state = ChordPreviewState()
        state.replaceDraftChords(with: inputs)
        return state
    }

    private func fStroke() -> PKStroke {
        stroke([CGPoint(x: 20, y: 44), CGPoint(x: 20, y: 12), CGPoint(x: 42, y: 12),
            CGPoint(x: 20, y: 12), CGPoint(x: 20, y: 27), CGPoint(x: 37, y: 27)], seed: 17)
    }

    private func gStroke(xOffset: CGFloat = 0) -> PKStroke {
        stroke([CGPoint(x: 242, y: 14), CGPoint(x: 226, y: 12), CGPoint(x: 220, y: 20),
            CGPoint(x: 220, y: 37), CGPoint(x: 226, y: 44), CGPoint(x: 242, y: 41),
            CGPoint(x: 242, y: 28), CGPoint(x: 232, y: 28)].map {
                CGPoint(x: $0.x + xOffset, y: $0.y)
            }, seed: 18)
    }

    private func stroke(_ locations: [CGPoint], seed: UInt32) -> PKStroke {
        let points = locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.01,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points,
                creationDate: Date(timeIntervalSinceReferenceDate: Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)
    }
}

/// All HTTP traffic is intercepted in memory. This counts actual POSTs from
/// the production client rather than mistaking session envelopes for uploads.
private final class OriginHandoffTransport: OnlineChordInkRecognizing {
    private let host: String
    private let lock = NSLock()
    private var labels: [String: String] = [:]
    private var heldG: [(OriginHandoffURLProtocol, String)] = []
    private var released = false
    private var gCalls = 0
    private var gSourceGuards: [() -> Bool] = []
    private var gPOSTs = 0
    private var aPOSTs = 0
    private var completedHeldResponses = 0
    private let onFirstG: () -> Void
    private let networkSession: URLSession
    private let reader: OnlineChordInkRecognizer

    init(onFirstG: @escaping () -> Void) {
        let host = "origin-handoff-\(UUID().uuidString.lowercased()).invalid"
        self.host = host
        self.onFirstG = onFirstG
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OriginHandoffURLProtocol.self]
        networkSession = URLSession(configuration: configuration)
        reader = OnlineChordInkRecognizer(backendURL: URL(string: "https://\(host)")!,
            publishableKey: "synthetic-test-project", tokenProvider: { "synthetic.user.token" },
            session: networkSession, isNetworkAvailable: { true }, timeout: 5)
        OriginHandoffURLProtocol.install(host: host) { [weak self] request in self?.receive(request) }
    }
    var gLogicalCallCount: Int { lock.withLock { gCalls } }
    var firstGSourceIsCurrent: Bool {
        let guardCheck = lock.withLock { gSourceGuards.first }
        return guardCheck?() == true
    }
    var gPOSTCount: Int { lock.withLock { gPOSTs } }
    var aPOSTCount: Int { lock.withLock { aPOSTs } }
    var heldResponseCount: Int { lock.withLock { completedHeldResponses } }
    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        recognize(strokes: strokes, isCurrent: { true }, completion: completion)
    }
    func recognize(strokes: [InkStroke], isCurrent: @escaping () -> Bool,
        completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        let x = strokes.first?.bounds.minX ?? 0
        let label = x < 100 ? "F" : (x < 400 ? "G" : "A")
        if let png = OnlineChordInkRasterizer.pngData(strokes: strokes) {
            lock.withLock {
                labels[png.base64EncodedString()] = label
                if label == "G" { gCalls += 1; gSourceGuards.append(isCurrent) }
            }
        }
        reader.recognize(strokes: strokes, isCurrent: isCurrent) { [weak self] result in
            if label != "F" { self?.lock.withLock { self?.completedHeldResponses += 1 } }
            completion(result)
        }
    }
    func releaseG() {
        let requests = lock.withLock { () -> [(OriginHandoffURLProtocol, String)] in
            released = true
            let result = heldG; heldG.removeAll(); return result
        }
        requests.forEach { $0.0.respond(chord: $0.1) }
    }
    func close() {
        releaseG()
        networkSession.invalidateAndCancel()
        OriginHandoffURLProtocol.remove(host: host)
    }
    private func receive(_ protocolRequest: OriginHandoffURLProtocol) {
        do {
            let body = try protocolRequest.body()
            let image = try XCTUnwrap(body["imagePNGBase64"] as? String)
            let label = try XCTUnwrap(lock.withLock { labels[image] })
            if label != "F" {
                let action = lock.withLock { () -> (Bool, Bool) in
                    if label == "G" { gPOSTs += 1 } else { aPOSTs += 1 }
                    if !released { heldG.append((protocolRequest, label)) }
                    return (label == "G" && gPOSTs == 1, released)
                }
                if action.0 { onFirstG() }
                if action.1 { protocolRequest.respond(chord: label) }
            } else {
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.06) {
                    protocolRequest.respond(chord: "F")
                }
            }
        } catch {
            XCTFail("Invalid intercepted production HTTP request: \(error)")
            protocolRequest.fail(error)
        }
    }
}

private final class OriginHandoffURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var handlers: [String: (OriginHandoffURLProtocol) -> Void] = [:]
    private let responseLock = NSLock()
    private var stopped = false
    private var parsedBody: [String: Any]?
    static func install(host: String, handler: @escaping (OriginHandoffURLProtocol) -> Void) {
        lock.withLock { handlers[host] = handler }
    }
    static func remove(host: String) { lock.withLock { handlers.removeValue(forKey: host) } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let handler = Self.lock.withLock { Self.handlers[request.url?.host ?? ""] }
        guard let handler else { fail(URLError(.unsupportedURL)); return }
        handler(self)
    }
    override func stopLoading() { responseLock.withLock { stopped = true } }
    func body() throws -> [String: Any] {
        if let parsedBody { return parsedBody }
        let data: Data
        if let direct = request.httpBody { data = direct }
        else {
            let stream = try XCTUnwrap(request.httpBodyStream)
            stream.open(); defer { stream.close() }
            var result = Data(); var buffer = [UInt8](repeating: 0, count: 4_096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                result.append(buffer, count: count)
            }
            data = result
        }
        let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        parsedBody = parsed
        return parsed
    }
    func respond(chord: String) {
        responseLock.lock(); defer { responseLock.unlock() }
        guard !stopped else { return }
        do {
            let body = try body()
            let data = try JSONSerialization.data(withJSONObject: [
                "requestID": try XCTUnwrap(body["requestID"]), "status": "recognized", "chord": chord,
                "alternatives": [], "provider": "openai", "model": "gpt-6.1-terra"
            ])
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    func fail(_ error: Error) { client?.urlProtocol(self, didFailWithError: error) }
}

private final class HostOrchestrationBlockingRecognizer: ChordInkRecognizing {
    enum BlockedChord { case f, g }
    let release = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private let blocks: BlockedChord
    private let onBlocked: () -> Void
    private var didBlock = false
    private var blocked = false
    private var started: [String] = []
    private var completed: [String] = []

    init(blocks: BlockedChord, onBlocked: @escaping () -> Void) {
        self.blocks = blocks
        self.onBlocked = onBlocked
    }

    var isBlocked: Bool { lock.withLock { blocked } }
    var startedTexts: [String] { lock.withLock { started } }
    var completedTexts: [String] { lock.withLock { completed } }

    func recognize(strokes: [InkStroke], options: ChordInkRecognitionOptions) -> ChordInkRecognitionResult {
        let minX = strokes.map(\.bounds.minX).min() ?? 0
        let text = minX < 150 ? "F" : "G"
        let shouldBlock = lock.withLock {
            started.append(text)
            guard !didBlock, (blocks == .f && text == "F") || (blocks == .g && text == "G") else { return false }
            didBlock = true
            blocked = true
            return true
        }
        if shouldBlock {
            onBlocked()
            _ = release.wait(timeout: .now() + 15)
            lock.withLock { blocked = false }
        }
        lock.withLock { completed.append(text) }
        return ChordInkRecognitionResult(rawCandidates: [text], glyphCandidates: [],
            match: ChordRecognitionCompendium.match(text), confidence: 4.5,
            candidateScores: [ChordInkCandidateScore(text: text, displayText: text, confidence: 4.5)])
    }
}
#endif
