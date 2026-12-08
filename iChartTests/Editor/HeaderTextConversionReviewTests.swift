#if canImport(UIKit) && canImport(PencilKit) && canImport(Vision)
import Foundation
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Injected recognition only. Continuations hold the result until cancellation
/// or invalidation has happened; these cases never invoke Apple recognition.
@MainActor
final class HeaderTextConversionReviewTests: XCTestCase {
    func testCancelledFrozenRequestCannotPublishOrApplyItsLateResult() async throws {
        var chart = fixture()
        let original = chart
        let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
        let gate = RecognitionGate()
        defer { Task { await gate.finish(lines: []) } }
        let model = HeaderTextConversionReviewModel(snapshot: snapshot, recognize: { data in
            let result = try await gate.recognize(data)
            await gate.didReturn()
            return result
        })
        model.start()
        try await waitUntil { await gate.hasStarted }
        let captured = await gate.capturedData
        XCTAssertEqual(captured, snapshot.sourceDrawingData)
        model.cancel()
        assertCancelled(model)
        await gate.finish(lines: ["Late result"])
        try await waitUntil { await gate.returned }
        await drainReadyWork()
        assertCancelled(model)
        model.assign(lineAt: 0, to: .title)
        XCTAssertNil(model.apply(to: &chart))
        XCTAssertEqual(chart, original)
    }

    func testChartChangeInvalidatesFrozenRequestBeforeLateRecognitionCompletes() async throws {
        var chart = fixture()
        let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
        let gate = RecognitionGate()
        defer { Task { await gate.finish(lines: []) } }
        let model = HeaderTextConversionReviewModel(snapshot: snapshot, recognize: { data in
            let result = try await gate.recognize(data)
            await gate.didReturn()
            return result
        })
        model.start()
        try await waitUntil { await gate.hasStarted }
        chart.pageHandwrittenHeaderData = archive(seed: 802)
        chart.title = "New work after capture"
        chart.updatedAt = chart.updatedAt.addingTimeInterval(1)
        let changed = chart
        model.invalidate(ifChanged: chart)
        assertStale(model)
        let captured = await gate.capturedData
        XCTAssertEqual(captured, snapshot.sourceDrawingData,
            "The recognizer must receive the frozen archive, not the later drawing")
        await gate.finish(lines: ["An obsolete title"])
        try await waitUntil { await gate.returned }
        await drainReadyWork()
        assertStale(model)
        model.assign(lineAt: 0, to: .title)
        XCTAssertNil(model.apply(to: &chart))
        XCTAssertEqual(chart, changed)
    }

    func testDeadlineDoesNotWaitForUncooperativeRecognitionAndNoReadNeverApplies() async throws {
        var chart = fixture()
        let original = chart
        let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
        let gate = RecognitionGate()
        defer { Task { await gate.finish(lines: []) } }
        let model = HeaderTextConversionReviewModel(snapshot: snapshot, recognize: { data in
            let result = try await gate.recognize(data)
            await gate.didReturn()
            return result
        }, timeoutNanoseconds: 20_000_000)
        model.start()
        try await waitUntil { await gate.hasStarted }
        try await waitUntil {
            if case .failed = model.phase { return true }
            return false
        }
        let returnedBeforeRelease = await gate.returned
        XCTAssertFalse(returnedBeforeRelease, "The UI deadline must finish while the provider is still suspended")
        if case .failed(let message) = model.phase { XCTAssertFalse(message.isEmpty) }
        else { XCTFail("Expected a bounded recognition failure") }
        XCTAssertNil(model.apply(to: &chart))
        XCTAssertEqual(chart, original)
        await gate.finish(lines: ["Result after timeout"])
        try await waitUntil { await gate.returned }
        await drainReadyWork()
        if case .failed = model.phase {} else { XCTFail("A late result must not overwrite the timeout") }

        let noRead = HeaderTextConversionReviewModel(snapshot: snapshot, recognize: { _ in
            HeaderTextRecognitionOutput(lines: [], engine: .vision)
        })
        noRead.start()
        try await waitUntil {
            if case .noRead = noRead.phase { return true }
            return false
        }
        noRead.updateText("An edit without a recognition result", for: .title)
        XCTAssertNil(noRead.apply(to: &chart))
        XCTAssertEqual(chart, original)
    }

    func testNativeDecodeRejectsMalformedAndEmptyArchivesWithoutChangingCapturedSource() throws {
        var chart = fixture()
        let original = chart
        let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
        let decoded = try HeaderHandwritingRecognizer.decodedDrawing(snapshot.sourceDrawingData)
        XCTAssertEqual(decoded.strokes.count, 1)
        XCTAssertEqual(snapshot.sourceDrawingData, original.pageHandwrittenHeaderData)
        XCTAssertEqual(snapshot.chart, original)
        XCTAssertThrowsError(try HeaderHandwritingRecognizer.decodedDrawing(Data())) {
            XCTAssertEqual($0 as? HeaderHandwritingRecognitionError, .invalidDrawing)
        }
        let malformed = Data("invalid synthetic PKDrawing".utf8)
        // PencilKit may reject non-archive bytes or decode them as zero strokes.
        // Pin the error to its direct native classification, while requiring
        // that these bytes never become usable handwriting in either case.
        let expectedMalformedError: HeaderHandwritingRecognitionError
        if let directlyDecoded = try? PKDrawing(data: malformed) {
            XCTAssertTrue(directlyDecoded.strokes.isEmpty,
                "The non-archive fixture must not produce any usable strokes")
            expectedMalformedError = .emptyDrawing
        } else {
            expectedMalformedError = .invalidDrawing
        }
        var malformedChart = original
        malformedChart.pageHandwrittenHeaderData = malformed
        let malformedCapture = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: malformedChart))
        XCTAssertThrowsError(try HeaderHandwritingRecognizer.decodedDrawing(malformedCapture.sourceDrawingData)) {
            XCTAssertEqual($0 as? HeaderHandwritingRecognitionError, expectedMalformedError)
        }
        XCTAssertEqual(malformedCapture.sourceDrawingData, malformed)
        XCTAssertEqual(malformedChart.pageHandwrittenHeaderData, malformed,
            "Rejecting a malformed archive must not clear its frozen source")
        let empty = PKDrawing().dataRepresentation()
        chart.pageHandwrittenHeaderData = empty
        let emptyCapture = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
        XCTAssertThrowsError(try HeaderHandwritingRecognizer.decodedDrawing(emptyCapture.sourceDrawingData)) {
            XCTAssertEqual($0 as? HeaderHandwritingRecognitionError, .emptyDrawing)
        }
        XCTAssertEqual(chart.pageHandwrittenHeaderData, empty)
        XCTAssertEqual(snapshot.chart, original)
    }

    func testApplyAndGuardedUndoSurviveRealStoreEditorBindingWithoutTimestampDrift() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let original = fixture(style)
            let repository = HeaderConversionRecordingRepository()
            let store = ChartLibraryStore(charts: [original], selectedChartID: original.id, repository: repository)
            let binding = try XCTUnwrap(store.editorBinding(for: original.id))
            let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: binding.wrappedValue))
            var draft = HeaderTextConversionDraft(snapshot: snapshot, recognizedLines: ["Accepted heading"])
            XCTAssertTrue(draft.assign(lineAt: 0, to: .title))

            var edited = binding.wrappedValue
            let undo = try XCTUnwrap(HeaderTextConversionPolicy.apply(draft, to: &edited))
            XCTAssertEqual(undo.expectedAfter, edited)
            binding.wrappedValue = edited
            XCTAssertEqual(binding.wrappedValue, undo.expectedAfter,
                "The real library binding must not add another timestamp and invalidate Undo")
            XCTAssertEqual(store.charts, [undo.expectedAfter])
            XCTAssertEqual(repository.saved.last?.charts, [undo.expectedAfter],
                "The real charts.didSet persistence path receives the same exact chart")

            var restored = binding.wrappedValue
            XCTAssertTrue(HeaderTextConversionPolicy.undo(in: &restored, undo: undo))
            binding.wrappedValue = restored
            var expected = original
            expected.updatedAt = restored.updatedAt
            XCTAssertEqual(binding.wrappedValue, expected)
            XCTAssertEqual(store.charts, [expected])
            XCTAssertEqual(repository.saved.last?.charts, [expected])
            XCTAssertEqual(binding.wrappedValue.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(binding.wrappedValue.pageHandwrittenHeaderCoordinateSpace,
                original.pageHandwrittenHeaderCoordinateSpace)
        }
    }

    private func fixture(_ style: ChartLayoutStyle = .simpleChordSheet) -> Chart {
        var chart = Chart.blank(title: "Frozen native header", layoutStyle: style)
        chart.headerInputMode = .handwritten
        chart.pageHandwrittenHeaderData = archive(seed: 801)
        chart.pageHandwrittenHeaderCoordinateSpace = PersistentInkCoordinateSpace(width: 600, height: 108)
        return chart
    }

    private func archive(seed: UInt32) -> Data {
        let path = PKStrokePath(controlPoints: [CGPoint(x: 20, y: 24), CGPoint(x: 58, y: 34)]
            .enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                    opacity: 1, force: 0.7, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date(timeIntervalSinceReferenceDate: 800))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: seed)]).dataRepresentation()
    }

    private func assertCancelled(_ model: HeaderTextConversionReviewModel,
        file: StaticString = #filePath, line: UInt = #line) {
        if case .cancelled = model.phase {} else { XCTFail("Expected cancelled phase", file: file, line: line) }
    }

    private func assertStale(_ model: HeaderTextConversionReviewModel,
        file: StaticString = #filePath, line: UInt = #line) {
        if case .stale = model.phase {} else { XCTFail("Expected stale phase", file: file, line: line) }
    }

    private func waitUntil(_ predicate: @MainActor () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if await predicate() { return }
            await Task.yield()
        }
        XCTFail("The controlled recognition transition did not settle")
        throw WaitFailure.timeout
    }

    private func drainReadyWork() async {
        // The service continuation has returned; allow its actor hop to run.
        for _ in 0..<30 { await Task.yield() }
    }

    private enum WaitFailure: Error { case timeout }
}

private actor RecognitionGate {
    private var continuation: CheckedContinuation<HeaderTextRecognitionOutput, Error>?
    private var finishedOutput: HeaderTextRecognitionOutput?
    private(set) var capturedData: Data?
    private(set) var hasStarted = false
    private(set) var returned = false

    func recognize(_ data: Data) async throws -> HeaderTextRecognitionOutput {
        capturedData = data
        hasStarted = true
        if let finishedOutput { return finishedOutput }
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }

    func finish(lines: [String]) {
        let pending = continuation
        continuation = nil
        let output = HeaderTextRecognitionOutput(lines: lines, engine: .vision)
        finishedOutput = output
        pending?.resume(returning: output)
    }

    func didReturn() { returned = true }
}

private final class HeaderConversionRecordingRepository: ChartRepository {
    private(set) var saved: [ChartLibrarySnapshot] = []
    func loadSnapshot() throws -> ChartLibrarySnapshot? { saved.last }
    func saveSnapshot(_ snapshot: ChartLibrarySnapshot) throws { saved.append(snapshot) }
}
#endif
