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

    func testOutOfOrderOnlineRepliesPreserveMusicalOrderInBothStylesAndModes() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let provider = MatrixWorkflowOnlineProvider { pointCount in
                    .init(chord: pointCount == 21 ? "Cmaj7" : "G7",
                          delay: pointCount == 21 ? 0.9 : 0.03)
                }
                let host = try await mount(style: style, manual: manual, provider: provider)
                defer { host.close() }
                let geometry = try firstLane(host)
                let c = try captured("CCaptured01", fraction: 0.16, geometry: geometry, seed: 5_101)
                let g = try captured("GCaptured01", fraction: 0.65, geometry: geometry, seed: 5_201)
                enter([divider(0.04, geometry: geometry, seed: 5_010)] + c
                    + [divider(0.49, geometry: geometry, seed: 5_110)] + g
                    + [divider(0.95, geometry: geometry, seed: 5_210)], host: host)
                try await finishMatrix(host, manual: manual, expected: ["Cmaj7", "G7"],
                    sources: [c, g], online: [true, true])
                let completed = provider.completedPointCounts
                XCTAssertEqual(completed.first, 22,
                    "The later G target must actually finish before the held earlier C target")
                XCTAssertTrue(completed.contains(21))
                XCTAssertGreaterThanOrEqual(provider.maximumPending, 2,
                    "One slow target must not serialize independent online recognition")
                print("ONLINE_FLOW_MATRIX", style.rawValue, "manual", manual,
                      "scenario", "out-of-order", "maximumPending", provider.maximumPending,
                      "completionMilliseconds", provider.completionMilliseconds)
            }
        }
    }

    func testUncertainResponseUsesNativeReadWithoutStoppingBothStylesAndModes() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let provider = MatrixWorkflowOnlineProvider { pointCount in
                    pointCount == 21 ? .init(chord: "Cmaj7", delay: 0.03)
                        : .init(chord: nil, delay: 0.03)
                }
                let host = try await mount(style: style, manual: manual, provider: provider)
                defer { host.close() }
                let geometry = try firstLane(host)
                let c = try captured("CCaptured01", fraction: 0.16, geometry: geometry, seed: 6_101)
                let g = try captured("GCaptured01", fraction: 0.65, geometry: geometry, seed: 6_201)
                enter([divider(0.04, geometry: geometry, seed: 6_010)] + c
                    + [divider(0.49, geometry: geometry, seed: 6_110)] + g
                    + [divider(0.95, geometry: geometry, seed: 6_210)], host: host)
                try await finishMatrix(host, manual: manual, expected: ["Cmaj7", "G"],
                    sources: [c, g], online: [true, false])
                XCTAssertTrue(provider.completedPointCounts.contains(22),
                    "The real uncertain wire answer must be exercised before native fallback")
            }
        }
    }

    func testContinuedEightChordBarlineWritingClearsAndReopensInBothStylesAndModes() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let provider = MatrixWorkflowOnlineProvider { pointCount in
                    .init(chord: pointCount == 21 ? "Cmaj7" : "G7", delay: 0.8)
                }
                let host = try await mount(style: style, manual: manual, provider: provider)
                defer { host.close() }
                let geometry = try firstLane(host)
                // Eight chords keep actual later writing underway well beyond
                // the first closing bar's existing two-second structural grace.
                // Fit their glyphs within the narrower cells, preserving the
                // fixed 220ms stroke cadence rather than pausing for a render.
                let cellFraction: CGFloat = 0.11
                let glyphHeight = min(geometry.lane.height * 0.60,
                    geometry.lane.width * cellFraction * 0.55 / 0.76)
                var originals = [[PKStroke]]()
                var expected = [String]()
                var inputMilliseconds = [Double]()
                var callbackServiceMilliseconds = [Double]()
                var inputPhaseMilliseconds = [[String: Double]]()
                defer {
                    print("ONLINE_CALLBACK_PHASES", "style", style.rawValue, "manual", manual,
                        "samples", inputPhaseMilliseconds)
                }
                var acceptedInputWhileOnlinePending = false
                var renderedBeforeWritingFinished = false
                let writingBegan = Date()
                var inputOrdinal = 0
                for index in 0..<8 {
                    let boundary = 0.04 + CGFloat(index) * cellFraction
                    let name = index.isMultiple(of: 2) ? "CCaptured01" : "GCaptured01"
                    let original = try captured(name, fraction: boundary + 0.025,
                        geometry: geometry, seed: 7_100 + UInt32(index * 100), height: glyphHeight)
                    originals.append(original)
                    expected.append(index.isMultiple(of: 2) ? "Cmaj7" : "G7")
                    for addition in [[divider(boundary, geometry: geometry, seed: 7_010 + UInt32(index))], original] {
                        acceptedInputWhileOnlinePending = acceptedInputWhileOnlinePending || provider.pendingCount > 0
                        let began = Date()
                        let beganUptime = DispatchTime.now().uptimeNanoseconds
                        let strokes = host.ink.drawing.strokes + addition
                        let residentReadAndConcatEnded = DispatchTime.now().uptimeNanoseconds
                        let phases = enter(strokes, host: host)
                        let wholeMilliseconds = Date().timeIntervalSince(began) * 1_000
                        let endedUptime = DispatchTime.now().uptimeNanoseconds
                        inputMilliseconds.append(wholeMilliseconds)
                        let callbackNanoseconds = (
                            (phases.afterBegin - phases.started) +
                            (phases.afterSetter - phases.afterNormalization) +
                            (phases.afterChange - phases.afterSetter) +
                            (phases.afterEnd - phases.afterChange)
                        )
                        callbackServiceMilliseconds.append(Double(callbackNanoseconds) / 1_000_000)
                        // Buffer only technical durations/counts, after the original
                        // whole-call measurement; no logging enters the input loop.
                        inputPhaseMilliseconds.append([
                            "ordinal": Double(inputOrdinal + 1),
                            "strokeCount": Double(strokes.count),
                            "addedStrokeCount": Double(addition.count),
                            "wholeWall": wholeMilliseconds,
                            "wholeMonotonic": Double(endedUptime - beganUptime) / 1_000_000,
                            "residentReadAndConcat": Double(residentReadAndConcatEnded - beganUptime) / 1_000_000,
                            "begin": Double(phases.afterBegin - phases.started) / 1_000_000,
                            "constructionAndNormalization": Double(phases.afterNormalization - phases.afterBegin) / 1_000_000,
                            "drawingSetter": Double(phases.afterSetter - phases.afterNormalization) / 1_000_000,
                            "drawingChange": Double(phases.afterChange - phases.afterSetter) / 1_000_000,
                            "end": Double(phases.afterEnd - phases.afterChange) / 1_000_000
                        ])
                        try await Task.sleep(nanoseconds: 220_000_000)
                        renderedBeforeWritingFinished = renderedBeforeWritingFinished || !events(host.model.chart).isEmpty
                        inputOrdinal += 1
                        matrixTimeline(host, manual: manual, ordinal: inputOrdinal, began: writingBegan,
                            pending: provider.pendingCount)
                    }
                }
                enter(host.ink.drawing.strokes + [divider(0.92, geometry: geometry, seed: 7_990)], host: host)
                if !manual {
                    XCTAssertTrue(acceptedInputWhileOnlinePending,
                        "Later Pencil notifications must be delivered while earlier online work remains in flight")
                }
                if manual { XCTAssertTrue(events(host.model.chart).isEmpty) }
                else {
                    XCTAssertTrue(renderedBeforeWritingFinished,
                        "Eligible earlier chords must render before continuous later writing stops")
                }
                try await finishMatrix(host, manual: manual, expected: expected,
                    sources: originals, online: Array(repeating: true, count: 8))
                XCTAssertEqual(events(host.model.chart).count, 8)
                XCTAssertTrue(provider.receivedPointCounts.allSatisfy { $0 == 21 || $0 == 22 },
                    "The nine two-point barline paths must stay local")
                // A generous freeze guard accompanies measured timings. This is
                // controlled Simulator responsiveness, not an iPad FPS claim.
                // The fixture rebuilds/normalizes a full drawing before injection;
                // keep that whole latency logged, and guard begin/delivery/change/end.
                // Any production work called by those services stays inside the guard.
                XCTAssertLessThan(callbackServiceMilliseconds.max() ?? 0, 500,
                    "App-facing input services must not synchronously wait for the 800ms provider")
                print("ONLINE_FLOW_MATRIX", style.rawValue, "manual", manual,
                      "scenario", "eight-chords-nine-barlines", "inputMilliseconds", inputMilliseconds,
                      "callbackServiceMilliseconds", callbackServiceMilliseconds,
                      "renderedBeforeWritingFinished", renderedBeforeWritingFinished,
                      "maximumPending", provider.maximumPending)
            }
        }
    }

    func testOfflineThenOnlineWritingKeepsRenderedChordAndResumesCloudInBothStylesAndModes() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let provider = MatrixWorkflowOnlineProvider(isOnline: false) { pointCount in
                    .init(chord: pointCount == 21 ? "Cmaj7" : "G7", delay: 0.03)
                }
                let host = try await mount(style: style, manual: manual, provider: provider)
                defer { host.close() }
                let geometry = try firstLane(host)
                let c = try captured("CCaptured01", fraction: 0.16, geometry: geometry, seed: 8_101)
                enter([divider(0.04, geometry: geometry, seed: 8_010)] + c
                    + [divider(0.49, geometry: geometry, seed: 8_110)], host: host)
                try await finishMatrix(host, manual: manual, expected: ["C"], sources: [c], online: [false])
                let alreadyRendered = try XCTUnwrap(events(host.model.chart).first)
                provider.setOnline(true)
                let g = try captured("GCaptured01", fraction: 0.65, geometry: geometry, seed: 8_201)
                enter(g + [divider(0.95, geometry: geometry, seed: 8_210)], host: host)
                try await finishMatrix(host, manual: manual, expected: ["C", "G7"],
                    sources: [c, g], online: [false, true], pendingCount: 1)
                XCTAssertEqual(events(host.model.chart).first, alreadyRendered,
                    "Restoring cloud access must not rewrite a native chord that was already rendered")
                XCTAssertTrue(provider.completedPointCounts.contains(22))
            }
        }
    }

    func testCloseSuffixBeforeBoundaryCannotBeConsumedByAnOlderOnlineRootAnswer() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let provider = MatrixWorkflowOnlineProvider { count in
                if count == 21 { return .init(chord: "Cmaj7", delay: 1.1) }
                if count == 22 { return .init(chord: "G7", delay: 0.03) }
                return .init(chord: nil, delay: 0.03)
            }
            let host = try await mount(style: style, manual: false, provider: provider)
            defer { host.close() }
            let geometry = try firstLane(host)
            let c = try captured("CCaptured01", fraction: 0.16, geometry: geometry, seed: 9_101)
            let g = try captured("GCaptured01", fraction: 0.65, geometry: geometry, seed: 9_201)
            enter([divider(0.04, geometry: geometry, seed: 9_010)] + c
                + [divider(0.49, geometry: geometry, seed: 9_110)] + g
                + [divider(0.95, geometry: geometry, seed: 9_210)], host: host)
            assertTrue(await eventually(timeout: 1) { provider.receivedPointCounts.contains(21) },
                "The old root answer must really be in flight before its source changes")
            let bounds = PKDrawing(strokes: c).bounds
            let slash = stroke([
                CGPoint(x: bounds.maxX + 4, y: bounds.maxY + 4),
                CGPoint(x: bounds.maxX + 14, y: bounds.midY)
            ], seed: 9_150)
            enter(host.ink.drawing.strokes + [slash], host: host)
            assertTrue(await eventually(timeout: 2) { provider.completedPointCounts.contains(21) },
                "The held obsolete answer must finish after the close suffix was appended")
            let expected = PKDrawing(strokes: c + [slash])
            let originalSeeds = Set((c + [slash]).map(\.randomSeed))
            let deadline = Date().addingTimeInterval(2.2)
            repeat {
                for event in events(host.model.chart) {
                    guard let bytes = event.sourceInkData, let saved = try? PKDrawing(data: bytes),
                          saved.strokes.contains(where: { originalSeeds.contains($0.randomSeed) }) else { continue }
                    assertSameInk(expected, saved)
                }
                try await Task.sleep(nanoseconds: 50_000_000)
            } while Date() < deadline
            let archived = events(host.model.chart).compactMap(\.sourceInkData).compactMap { try? PKDrawing(data: $0) }
            let intactArchive = archived.contains {
                ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: expected, current: $0)
            }
            let resident = PKDrawing(strokes: host.ink.drawing.strokes.filter { originalSeeds.contains($0.randomSeed) })
            let intactResident = ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: expected, current: resident)
            XCTAssertNotEqual(intactArchive, intactResident,
                "The root and its appended close suffix must survive together exactly once, in ink or one complete archive")
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(host.model.chart))
            XCTAssertEqual(reopened, host.model.chart)
        }
    }

    @discardableResult
    private func enter(_ strokes: [PKStroke], host: Host) -> (
        started: UInt64, afterBegin: UInt64, afterNormalization: UInt64,
        afterSetter: UInt64, afterChange: UInt64, afterEnd: UInt64
    ) {
        let started = DispatchTime.now().uptimeNanoseconds
        host.view.canvasViewDidBeginUsingTool(host.ink)
        let afterBegin = DispatchTime.now().uptimeNanoseconds
        let drawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(PKDrawing(strokes: strokes))
        let afterNormalization = DispatchTime.now().uptimeNanoseconds
        host.ink.drawing = drawing
        let afterSetter = DispatchTime.now().uptimeNanoseconds
        host.view.canvasViewDrawingDidChange(host.ink)
        let afterChange = DispatchTime.now().uptimeNanoseconds
        host.view.canvasViewDidEndUsingTool(host.ink)
        let afterEnd = DispatchTime.now().uptimeNanoseconds
        return (started, afterBegin, afterNormalization, afterSetter, afterChange, afterEnd)
    }

    private func matrixTimeline(_ host: Host, manual: Bool, ordinal: Int, began: Date, pending: Int) {
        XCTAssertEqual(host.view.manualRenderWithPreview, manual, "Render mode changed at input \(ordinal)")
        let state = host.view.chordPreviewState
        let coordinator = host.view.chordDraftRenderCoordinator
        print("ONLINE_FLOW_WRITING_SAMPLE", "style", host.model.chart.layoutStyle.rawValue,
            "manual", host.view.manualRenderWithPreview, "input", ordinal, "elapsed", Date().timeIntervalSince(began),
            "pendingOnline", pending, "events", events(host.model.chart).count,
            "currentCensus", host.view.hasCurrentAutomaticChordCensus,
            "chords", state.draftChords.map { "\($0.previewText ?? "nil"):\($0.isStale):\(String(describing: $0.recognitionDecision?.action))" },
            "bars", state.draftBarlines.map { "\($0.fraction):\($0.isRenderable):\(String(describing: $0.ambiguity))" },
            "nextStructureDeadline", coordinator?.structuralMaturity.nextDeadline?.timeIntervalSinceNow ?? -1,
            "feedback", String(describing: coordinator?.lastAutomaticAttempt?.feedback))
    }

    private func finishMatrix(_ host: Host, manual: Bool, expected: [String],
                              sources: [[PKStroke]], online: [Bool], pendingCount: Int? = nil) async throws {
        let display = expected.map { ChordRecognitionCompendium.match($0)?.displayText ?? $0 }
        let pending = pendingCount ?? expected.count
        let pendingDisplay = Array(display.suffix(pending))
        if manual {
            assertTrue(await eventually(timeout: 7) {
                host.view.chordPreviewState.draftChords.count == pending
                    && host.view.chordPreviewState.draftChords.compactMap(\.previewText) == pendingDisplay
                    && ChordInkDraftSourceCoveragePolicy.hasCompleteCoverage(
                        chart: host.model.chart, state: host.view.chordPreviewState)
            }, "Every current source must have its preview without a network recovery action")
            XCTAssertEqual(events(host.model.chart).count, expected.count - pending)
            try await activate(["Review & Render", "Render Chords"], host: host)
            assertTrue(await eventually(timeout: 5) {
                self.events(host.model.chart).count == expected.count
                    || host.window.rootViewController?.presentedViewController != nil
            })
            if host.window.rootViewController?.presentedViewController != nil {
                try await activate(["Render All"], host: host)
            }
        }
        assertTrue(await eventually(timeout: 8) {
            self.events(host.model.chart).map(\.symbol.displayText) == display
                && host.ink.drawing.strokes.isEmpty
                && host.window.rootViewController?.presentedViewController == nil
        }, "The existing render transaction must drain every completed target")
        let actual = events(host.model.chart)
        XCTAssertEqual(actual.map(\.symbol.displayText), display)
        XCTAssertEqual(actual.count, sources.count)
        XCTAssertNil(host.model.chart.pageHandwrittenChordData)
        XCTAssertTrue(host.ink.drawing.strokes.isEmpty)
        XCTAssertNil(host.window.rootViewController?.presentedViewController)
        for index in actual.indices {
            guard sources.indices.contains(index), online.indices.contains(index) else { continue }
            assertSameInk(PKDrawing(strokes: sources[index]),
                try PKDrawing(data: XCTUnwrap(actual[index].sourceInkData)))
            XCTAssertEqual(actual[index].sourceRecognitionPipelineVersion?.contains("+online:") == true, online[index])
            if online[index] {
                XCTAssertTrue(actual[index].sourceRecognitionPipelineVersion?.contains("openai@gpt-6.1-terra") == true)
            }
        }
        XCTAssertEqual(host.model.chart.measures.filter { !$0.chordEvents.isEmpty }.count, expected.count)
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(host.model.chart))
        XCTAssertEqual(reopened, host.model.chart,
            "Chords, measure ownership, exact source and online/native provenance must survive save/reopen")
    }

    private func drive(style: ChartLayoutStyle, manual: Bool, online: Bool,
                       model: String = "gpt-6-luna", replyDelay: TimeInterval = 0.03) async throws {
        let beganUptime = DispatchTime.now().uptimeNanoseconds
        let failuresBefore = testRun?.failureCount ?? 0
        let provider = EditorWorkflowOnlineProvider(isOnline: online, model: model, replyDelay: replyDelay)
        let host = try await mount(style: style, manual: manual, provider: provider)
        defer { host.close() }
        var completedDrive = false
        var diagnosticTransitions = [[String: String]]()
        var previousDiagnosticIdentity: [Int]?
        func sampleDiagnostic(_ phase: String, force: Bool = false) {
            let eventCount = events(host.model.chart).count
            let sourceCount = host.ink.drawing.strokes.count
            let providerEventCount = provider.diagnosticEventCount
            let identity = [eventCount, sourceCount, providerEventCount]
            guard force || identity != previousDiagnosticIdentity else { return }
            previousDiagnosticIdentity = identity
            if diagnosticTransitions.count >= 128 {
                guard force else { return }
                diagnosticTransitions.removeFirst()
            }
            // Inspect detailed state only when one of the cheap counters
            // changes, or once more for the final failure snapshot.
            let preview = host.view.chordPreviewState
            var snapshot: [String: String] = [
                "phase": phase,
                "uptimeNanoseconds": String(DispatchTime.now().uptimeNanoseconds),
                "events": String(eventCount), "sourceStrokes": String(sourceCount),
                "sourcePoints": String(describing: host.ink.drawing.strokes.map { $0.path.count }),
                "providerEvents": String(providerEventCount),
                "draftStages": String(describing: preview.draftChords.map { $0.targetLifecycle?.stage }),
                "draftActions": String(describing: preview.draftChords.map { $0.recognitionDecision?.action }),
                "draftStale": String(describing: preview.draftChords.map(\.isStale)),
                "bars": String(preview.draftBarlines.count),
                "currentCensus": String(host.view.hasCurrentAutomaticChordCensus),
                "inkFirstResponder": String(host.ink.isFirstResponder),
                "hostKeyWindow": String(host.window.isKeyWindow),
                "inkInHostWindow": String(host.ink.window === host.window),
                "bounds": String(describing: host.view.bounds)
            ]
            #if DEBUG
            for (key, value) in host.view.chordInkPreparationDebugState where key != "drafts" {
                snapshot["preparation." + key] = value
            }
            #endif
            diagnosticTransitions.append(snapshot)
        }
        defer {
            if !completedDrive || (testRun?.failureCount ?? 0) > failuresBefore {
                sampleDiagnostic("final", force: true)
                let report: [String: Any] = [
                    "beganUptimeNanoseconds": String(beganUptime),
                    "style": style.rawValue, "manual": manual, "online": online,
                    "provider": provider.diagnosticTimeline,
                    "transitions": diagnosticTransitions
                ]
                if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
                    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
                    attachment.name = "Online workflow failure timeline"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                    print("ONLINE_WORKFLOW_FAILURE", String(decoding: data, as: UTF8.self))
                }
            }
        }
        sampleDiagnostic("mounted")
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
        sampleDiagnostic("entered")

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
            if online {
                // Inspect the production preview state, rather than replacing
                // a callback which SwiftUI correctly rewires on every update.
                for draft in host.view.chordPreviewState.draftChords {
                    let read = try XCTUnwrap(draft.recognitionResult)
                    XCTAssertEqual(read.onlineEvidence?.model, model)
                    XCTAssertEqual(draft.primaryDecision?.action, .trusted)
                    XCTAssertEqual(draft.recognitionDecision?.action, .trusted,
                        "A supported online model must not become a native zero-score confirmation")
                    XCTAssertEqual(read.confidence, 0)
                    XCTAssertTrue(read.glyphCandidates.isEmpty)
                    XCTAssertNil(read.trustEvidence)
                }
            }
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
            sampleDiagnostic("finish")
            return self.events(host.model.chart).map(\.symbol.displayText) == expected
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
        completedDrive = true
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
                       provider: any OnlineChordInkRecognizing) async throws -> Host {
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
        .environment(\.accessibilityEnabled, true)
        .environmentObject(ChartLibraryStore(charts: [chart], selectedChartID: chart.id))
        .environmentObject(IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("PDF Library")))
        var activeScene: UIWindowScene?
        for _ in 0..<40 {
            activeScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            if activeScene != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let scene = try XCTUnwrap(activeScene)
        // PencilKit's replica data can exceed the persistent defaults limit during
        // a full suite. Set this fixture's mode in the process-only argument domain
        // so a preferences reload cannot switch the editor midway through writing.
        let defaults = IChartStorageNamespace.defaults
        let domain = UserDefaults.argumentDomain
        let previous = defaults.volatileDomain(forName: domain)
        var arguments = previous
        arguments[ChordInkWorkflowSettings.manualRenderWithPreviewKey] = manual
        defaults.setVolatileDomain(arguments, forName: domain)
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
            defaults.setVolatileDomain(previous, forName: domain)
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
                          seed: UInt32, height: CGFloat? = nil) throws -> [PKStroke] {
        let fixture = try InkFixtureLoader.load(name, file: #filePath)
        let bounds = InkBounds.enclosing(fixture.strokes.map(\.bounds))
        let writtenHeight = height ?? geometry.lane.height * 0.60
        let scale = Double(writtenHeight) / bounds.height
        let origin = CGPoint(x: geometry.lane.minX + geometry.lane.width * fraction - geometry.frame.minX,
                             y: geometry.lane.midY - writtenHeight / 2 - geometry.frame.minY)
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
        var lastNodes = [NativeAccessibilityLookup.Node]()
        var lastLookupError = "none"
        let reached = await eventually(timeout: 5) {
            host.window.layoutIfNeeded()
            do {
                lastNodes = try NativeAccessibilityLookup.nodes(in: host.window)
                lastLookupError = "none"
            } catch {
                lastNodes = []
                lastLookupError = String(describing: error)
            }
            action = labels.lazy.compactMap { label in
                lastNodes.first { $0.isButton && $0.isEnabled && $0.element.accessibilityLabel == label }
            }.first
            return action != nil
        }
        if !reached {
            let publicLabels = Set(labels + ["Render", "Review Chords", "Write & Render", "Quick Actions", "Tools"])
            let controls = lastNodes.filter(\.isButton).map { node in
                let label = node.element.accessibilityLabel ?? ""
                return "label=\(publicLabels.contains(label) ? label : "<other control>"), enabled=\(node.isEnabled), frame=\(node.frame(in: host.window))"
            }
            let detail = XCTAttachment(string: "labels=\(labels), lookupError=\(lastLookupError), nodes=\(lastNodes.count), buttons=\(controls.count), window=\(host.window.bounds), key=\(host.window.isKeyWindow), hidden=\(host.window.isHidden)\n" + controls.joined(separator: "\n"))
            detail.name = "Missing normal render action — accessibility controls"
            detail.lifetime = .keepAlways
            add(detail)
            let image = UIGraphicsImageRenderer(bounds: host.window.bounds).image { _ in
                _ = host.window.drawHierarchy(in: host.window.bounds, afterScreenUpdates: false)
            }
            let screenshot = XCTAttachment(image: image)
            screenshot.name = "Missing normal render action — fixture window"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        assertTrue(reached, "The normal render action must remain reachable: \(labels)")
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
    private var timeline = [[String: String]]()
    private let isOnline: Bool
    private let model: String
    private let replyDelay: TimeInterval
    init(isOnline: Bool, model: String, replyDelay: TimeInterval) {
        self.isOnline = isOnline
        self.model = model
        self.replyDelay = replyDelay
    }
    var requests: [[InkStroke]] { lock.lock(); defer { lock.unlock() }; return captured }
    var diagnosticEventCount: Int { lock.lock(); defer { lock.unlock() }; return timeline.count }
    var diagnosticTimeline: [[String: String]] { lock.lock(); defer { lock.unlock() }; return timeline }

    private func recordCompletion(ordinal: Int, pointCount: Int) {
        lock.lock(); defer { lock.unlock() }
        guard timeline.count < 128 else { return }
        timeline.append(["phase": "completion", "request": String(ordinal), "points": String(pointCount),
            "uptimeNanoseconds": String(DispatchTime.now().uptimeNanoseconds)])
    }

    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        let pointCount = strokes.reduce(0) { $0 + $1.points.count }
        lock.lock()
        captured.append(strokes)
        let ordinal = captured.count
        if timeline.count < 128 {
            timeline.append(["phase": "request", "request": String(ordinal), "points": String(pointCount),
                "uptimeNanoseconds": String(DispatchTime.now().uptimeNanoseconds)])
        }
        lock.unlock()
        let result: ChordInkRecognitionResult? = isOnline ? .init(
            rawCandidates: ["Bbmaj7"], glyphCandidates: [],
            match: ChordRecognitionCompendium.match("Bbmaj7"), confidence: 0,
            onlineEvidence: .init(provider: "openai", model: model)
        ) : nil
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + replyDelay) { [weak self] in
            self?.recordCompletion(ordinal: ordinal, pointCount: pointCount)
            completion(result)
        }
    }
}

private final class MatrixWorkflowOnlineProvider: OnlineChordInkRecognizing {
    struct Reply { let chord: String?; let delay: TimeInterval }
    private let lock = NSLock()
    private let plan: (Int) -> Reply
    private var received = [Int]()
    private var completed = [Int]()
    private var milliseconds = [Double]()
    private var pending = 0
    private var maximum = 0
    private var isOnline: Bool
    init(isOnline: Bool = true, plan: @escaping (Int) -> Reply) { self.isOnline = isOnline; self.plan = plan }
    var receivedPointCounts: [Int] { lock.lock(); defer { lock.unlock() }; return received }
    var completedPointCounts: [Int] { lock.lock(); defer { lock.unlock() }; return completed }
    var completionMilliseconds: [Double] { lock.lock(); defer { lock.unlock() }; return milliseconds }
    var pendingCount: Int { lock.lock(); defer { lock.unlock() }; return pending }
    var maximumPending: Int { lock.lock(); defer { lock.unlock() }; return maximum }
    func setOnline(_ online: Bool) { lock.lock(); isOnline = online; lock.unlock() }

    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        let count = strokes.reduce(0) { $0 + $1.points.count }
        let reply = plan(count)
        let began = Date()
        lock.lock(); let available = isOnline
        received.append(count); pending += 1; maximum = max(maximum, pending); lock.unlock()
        let requestID = UUID()
        let body: [String: Any] = ["requestID": requestID.uuidString,
            "status": reply.chord == nil ? "uncertain" : "recognized",
            "chord": reply.chord.map { $0 as Any } ?? NSNull(), "alternatives": [],
            "provider": "openai", "model": "gpt-6.1-terra"]
        let result = available ? (try? JSONSerialization.data(withJSONObject: body))
            .flatMap { OnlineChordInkResponse.result(from: $0, requestID: requestID) } : nil
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + reply.delay) { [self] in
            lock.lock(); pending -= 1; completed.append(count)
            milliseconds.append(Date().timeIntervalSince(began) * 1_000); lock.unlock()
            completion(result)
        }
    }
}
#endif
