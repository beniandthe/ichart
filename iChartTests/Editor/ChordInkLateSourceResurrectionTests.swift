#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Models a late PencilKit drawing update, rather than merely invoking a
/// delegate on an already empty canvas. No new touch begins between render
/// consumption and the SDK's reappearance of the exact consumed source.
@MainActor
final class ChordInkLateSourceResurrectionTests: XCTestCase {
    func testExactConsumedSourceCannotReappearAfterRenderInBothStylesAndModes() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let host = try await mount(style: style, manual: manual)
                defer { host.close() }
                let original = PKDrawing(strokes: [letterF()])
                try await writeAndConsume(original, host: host)
                let event = try XCTUnwrap(host.view.chart.measures.flatMap(\.chordEvents).first)
                let archive = try XCTUnwrap(event.sourceInkData)
                let freeInk = host.view.chart.pageHandwrittenNotationData
                let staffInk = host.view.chart.measures.map(\.handwrittenRhythmicNotationData)
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
                XCTAssertNil(host.view.chart.pageHandwrittenChordData)

                // A final SDK update may replace its drawing after the app
                // already consumed it. This is not another Pencil contact.
                deliverLateDrawing(original, host: host)
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty,
                    "An exact source receipt must prevent old consumed paths from returning: \(style), manual=\(manual)")
                await nextMainTurn()
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
                XCTAssertNil(host.view.chart.pageHandwrittenChordData)
                XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).map(\.id), [event.id])
                XCTAssertEqual(host.view.chart.chordEvent(id: event.id)?.sourceInkData, archive)
                XCTAssertEqual(host.view.chart.pageHandwrittenNotationData, freeInk)
                XCTAssertEqual(host.view.chart.measures.map(\.handwrittenRhythmicNotationData), staffInk)
                assertExact(original, try PKDrawing(data: archive))
            }
        }
    }

    func testLateConsumedSourceRemovalRetainsUnconsumedTailInBothStylesAndModes() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let host = try await mount(style: style, manual: manual)
                defer { host.close() }
                let first = letterF(), later = letterG()
                let original = PKDrawing(strokes: [first, later])
                try await writeAndConsume(original, host: host, retainingG: true)
                let archive = try XCTUnwrap(host.view.chart.measures.flatMap(\.chordEvents).first?.sourceInkData)
                let expectedTail = PKDrawing(strokes: [later])
                assertExact(expectedTail, host.ink.drawing)
                let freeInk = host.view.chart.pageHandwrittenNotationData

                deliverLateDrawing(original, host: host)
                assertExact(expectedTail, host.ink.drawing)
                await nextMainTurn()
                assertExact(expectedTail, host.ink.drawing)
                let stored = try PKDrawing(data: XCTUnwrap(host.view.chart.pageHandwrittenChordData))
                assertExact(expectedTail, stored)
                XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).count, 1)
                XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).first?.sourceInkData, archive)
                XCTAssertEqual(host.view.chart.pageHandwrittenNotationData, freeInk)
                assertExact(PKDrawing(strokes: [first]), try PKDrawing(data: archive))
            }
        }
    }

    func testChangedPressureAndPartiallyErasedSourceAreRetainedInsteadOfFuzzyDeleted() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                for mutation in [Mutation.pressure, .mask] {
                    let host = try await mount(style: style, manual: manual)
                    defer { host.close() }
                    let first = letterF()
                    try await writeAndConsume(PKDrawing(strokes: [first]), host: host)
                    let event = try XCTUnwrap(host.view.chart.measures.flatMap(\.chordEvents).first)
                    let archive = try XCTUnwrap(event.sourceInkData)
                    let changed = PKDrawing(strokes: [mutate(first, using: mutation)])
                    XCTAssertFalse(ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
                        snapshot: PKDrawing(strokes: [first]), current: changed))

                    deliverLateDrawing(changed, host: host)
                    assertExact(changed, host.ink.drawing)
                    await nextMainTurn()
                    assertExact(changed, host.ink.drawing)
                    XCTAssertEqual(host.view.chart.chordEvent(id: event.id)?.sourceInkData, archive,
                        "A conservative receipt must neither erase changed ink nor rewrite the original archive")
                    assertExact(PKDrawing(strokes: [first]), try PKDrawing(data: archive))
                }
            }
        }
    }

    func testRenderingAcknowledgementReconcilesBeforeLateDrawingDelegate() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let host = try await mount(style: style, manual: manual)
                defer { host.close() }
                let source = PKDrawing(strokes: [letterF()])
                try await writeAndConsume(source, host: host)
                host.ink.drawing = source
                host.view.canvasViewDidFinishRendering(host.ink)
                await nextMainTurn()
                XCTAssertTrue(host.ink.drawing.strokes.isEmpty,
                    "A revision-bound render acknowledgement must reconcile exact consumed source")
                XCTAssertNil(host.view.chart.pageHandwrittenChordData)
            }
        }
    }

    func testNonemptyResidentInkIsPreservedOnScopeExitBeforeDrawingDelegateArrives() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let host = try await mount(style: style, manual: manual)
                defer { host.close() }
                let first = letterF()
                try await writeAndConsume(PKDrawing(strokes: [first]), host: host)
                let archived = host.view.chart.measures.flatMap(\.chordEvents).first?.sourceInkData
                let changed = PKDrawing(strokes: [mutate(first, using: .pressure)])
                host.ink.drawing = changed
                // No delegate has updated the host's cached zero stroke count.
                // Switching scopes still has to persist the actual resident ink.
                host.view.interactionMode = .browse
                await nextMainTurn()
                assertExact(changed, try PKDrawing(data: XCTUnwrap(host.view.chart.pageHandwrittenChordData)))
                XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).first?.sourceInkData, archived)
            }
        }
    }

    func testConsumedInkPresentAtContactIsRemovedAtLiftWithoutReplacingAnActiveStroke() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let host = try await mount(style: style, manual: manual)
                defer { host.close() }
                let prior = PKDrawing(strokes: [letterF()])
                try await writeAndConsume(prior, host: host)
                let archive = try XCTUnwrap(host.view.chart.measures.flatMap(\.chordEvents).first?.sourceInkData)
                // Hold the delegate explicitly. The Simulator may otherwise
                // deliver drawingDidChange synchronously from the setter.
                host.ink.delegate = nil
                host.ink.drawing = prior
                host.ink.chordContact.beginContact()
                XCTAssertTrue(host.ink.chordContact.isDown)
                host.ink.delegate = host.view
                assertExact(prior, host.ink.drawing)
                host.view.canvasViewDidBeginUsingTool(host.ink)
                let current = PKDrawing(strokes: [letterG()])
                host.ink.drawing = host.ink.drawing.appending(current)
                host.view.canvasViewDrawingDidChange(host.ink)
                host.view.canvasViewDidEndUsingTool(host.ink)
                assertExact(prior.appending(current), host.ink.drawing)
                host.ink.chordContact.finishContact(cancelled: false)
                assertExact(current, host.ink.drawing)
                assertExact(prior, try PKDrawing(data: archive))
                XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).first?.sourceInkData, archive)
            }
        }
    }

    func testNewContactInvalidatesReceiptWithoutErasingLegitimateRedrawnSource() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = try await mount(style: style, manual: false)
            defer { host.close() }
            let source = PKDrawing(strokes: [letterF()])
            try await writeAndConsume(source, host: host)
            host.ink.liveInkInputBeganHandler?()
            host.view.canvasViewDidBeginUsingTool(host.ink)
            deliverLateDrawing(source, host: host)
            assertExact(source, host.ink.drawing)
            host.view.canvasViewDidEndUsingTool(host.ink)
        }
    }

    private struct Host {
        let view: LeadSheetCanvasUIKitView
        let ink: LeadSheetScopedInkCanvasView
        let window: UIWindow
        let coordinator: ChordInkDraftRenderCoordinator
        let manual: Bool
        func close() {
            view.onChordInkDraftPreviewChanged = nil
            view.recognizesChordInk = false
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    private func mount(style: ChartLayoutStyle, manual: Bool) async throws -> Host {
        let size = CGSize(width: 900, height: 1_400)
        var chart = Chart.draft(title: "Disposable late SDK source", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: .init(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 4)
        chart.pageHandwrittenNotationData = PKDrawing(strokes: [letterG()]).dataRepresentation()
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: size),
            chordInkRecognizer: LateSourceFixtureReader(), inputEnvironment: .simulator)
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
        view.layoutIfNeeded()
        let ink = try XCTUnwrap(view.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
        await nextMainTurn()
        XCTAssertFalse(ink.isHidden)
        return Host(view: view, ink: ink, window: window, coordinator: coordinator, manual: manual)
    }

    private func writeAndConsume(_ source: PKDrawing, host: Host, retainingG: Bool = false) async throws {
        host.ink.liveInkInputBeganHandler?()
        host.view.canvasViewDidBeginUsingTool(host.ink)
        host.ink.drawing = source
        host.view.canvasViewDrawingDidChange(host.ink)
        host.view.canvasViewDidEndUsingTool(host.ink)
        let rendered = await eventually {
            let state = host.view.chordPreviewState
            guard state.draftChords.contains(where: { $0.previewText == "F" }) else { return false }
            if retainingG {
                guard let later = state.draftChords.first(where: { $0.previewText == "G" }),
                      let outcome = host.view.renderChordDraftAtomically(chart: host.view.chart, state: state,
                        independentOnly: true, excludingChordIDs: [later.id]), outcome.canConsumeSource else { return false }
                host.view.chart = outcome.chart
                host.view.chordPreviewState = outcome.retainedDraft?.state ?? .init()
            } else if host.manual {
                guard let outcome = host.view.renderChordDraftAtomically(chart: host.view.chart, state: state),
                      outcome.canConsumeSource else { return false }
                host.view.chart = outcome.chart
                host.view.chordPreviewState = outcome.retainedDraft?.state ?? .init()
            } else {
                guard let time = host.coordinator.automaticRenderReferenceAt,
                      let outcome = host.view.renderChordDraftAutomatically(chart: host.view.chart, state: state,
                        now: Date(), lastInputAt: time) else { return false }
                host.view.chart = outcome.chart
                host.view.chordPreviewState = outcome.remainingState
            }
            return true
        }
        XCTAssertTrue(rendered, "The controlled offline reader must reach real source consumption")
        XCTAssertEqual(host.view.chart.measures.flatMap(\.chordEvents).map(\.rawInput), ["F"])
    }

    private func deliverLateDrawing(_ source: PKDrawing, host: Host) {
        host.ink.drawing = source
        host.view.canvasViewDrawingDidChange(host.ink)
    }

    private enum Mutation { case pressure, mask }
    private func mutate(_ stroke: PKStroke, using mutation: Mutation) -> PKStroke {
        switch mutation {
        case .pressure:
            let points = stroke.path.map { point in
                PKStrokePoint(location: point.location, timeOffset: point.timeOffset,
                    size: point.size, opacity: point.opacity, force: point.force * 0.8,
                    azimuth: point.azimuth, altitude: point.altitude)
            }
            return PKStroke(ink: stroke.ink,
                path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate),
                transform: stroke.transform, mask: stroke.mask, randomSeed: stroke.randomSeed)
        case .mask:
            return PKStroke(ink: stroke.ink, path: stroke.path, transform: stroke.transform,
                mask: UIBezierPath(rect: CGRect(x: 15, y: 8, width: 14, height: 42)), randomSeed: stroke.randomSeed)
        }
    }

    private func letterF() -> PKStroke {
        stroke([.init(x: 20, y: 44), .init(x: 20, y: 12), .init(x: 42, y: 12),
            .init(x: 20, y: 12), .init(x: 20, y: 27), .init(x: 37, y: 27)], seed: 801)
    }
    private func letterG() -> PKStroke {
        stroke([.init(x: 242, y: 14), .init(x: 226, y: 12), .init(x: 220, y: 20),
            .init(x: 220, y: 37), .init(x: 226, y: 44), .init(x: 242, y: 41),
            .init(x: 242, y: 28), .init(x: 232, y: 28)], seed: 802)
    }
    private func stroke(_ locations: [CGPoint], seed: UInt32) -> PKStroke {
        let points = locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.01,
                size: .init(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: .init(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)
    }
    private func assertExact(_ expected: PKDrawing, _ actual: PKDrawing,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(snapshot: expected, current: actual),
            "Creation date, seed, every point, mask, transform and source order must match", file: file, line: line)
    }
    private func nextMainTurn() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }
    private func eventually(_ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(5)
        repeat {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        } while Date() < end
        return condition()
    }
}

private struct LateSourceFixtureReader: ChordInkRecognizing {
    func recognize(strokes: [InkStroke], options: ChordInkRecognitionOptions) -> ChordInkRecognitionResult {
        let text = (strokes.map(\.bounds.minX).min() ?? 0) < 150 ? "F" : "G"
        return ChordInkRecognitionResult(rawCandidates: [text], glyphCandidates: [],
            match: ChordRecognitionCompendium.match(text), confidence: 4.5,
            candidateScores: [.init(text: text, displayText: text, confidence: 4.5)])
    }
}
#endif
