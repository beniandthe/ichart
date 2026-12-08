import CoreGraphics
import Foundation
import XCTest
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif
@testable import iChart

/// Portable transaction tests. On native platforms these snapshots contain
/// synthetic PencilKit archives; no private handwriting or OCR result is used.
final class HeaderTextConversionTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testCaptureRequiresHandwrittenNonemptySourceAndFreezesExactChartAndArchive() throws {
        for style in styles {
            var chart = try fixture(style)
            let original = chart
            let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
            XCTAssertEqual(snapshot.chart, original)
            XCTAssertEqual(snapshot.sourceDrawingData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(snapshot.sourceCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
            chart.pageHandwrittenHeaderData = archive(seed: 2)
            chart.pageHandwrittenHeaderCoordinateSpace?.width = 777
            chart.title = "A later title"
            XCTAssertEqual(snapshot.chart, original)
            XCTAssertEqual(snapshot.sourceDrawingData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(snapshot.sourceCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)

            chart = original
            chart.headerInputMode = .typed
            XCTAssertNil(HeaderTextConversionSnapshot.capture(chart: chart))
            chart = original
            chart.hasCompletedInitialSetup = false
            XCTAssertNil(HeaderTextConversionSnapshot.capture(chart: chart))
            chart = original
            chart.headerInputMode = .handwritten
            chart.pageHandwrittenHeaderData = nil
            XCTAssertNil(HeaderTextConversionSnapshot.capture(chart: chart))
            chart.pageHandwrittenHeaderData = Data()
            XCTAssertNil(HeaderTextConversionSnapshot.capture(chart: chart))

            chart = original
            chart.pageHandwrittenHeaderCoordinateSpace = nil
            let legacy = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
            XCTAssertNil(legacy.sourceCoordinateSpace,
                "Capture preserves missing geometry; recognition must decide whether it can decode it")
            XCTAssertEqual(legacy.sourceDrawingData, original.pageHandwrittenHeaderData)
        }
    }

    func testReviewAndCancelDoNotMutateChartAndAssignmentsAreExplicit() throws {
        for style in styles {
            var chart = try fixture(style)
            let original = chart
            let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
            var draft = HeaderTextConversionDraft(snapshot: snapshot,
                recognizedLines: ["Recognized title", "Composer name", "Swing"])
            XCTAssertTrue(draft.assignedFields.isEmpty)
            XCTAssertFalse(draft.canApply, "A recognition suggestion is not an accepted header edit")
            XCTAssertNil(HeaderTextConversionPolicy.apply(draft, to: &chart))
            XCTAssertEqual(chart, original)

            var whitespace = HeaderTextConversionDraft(snapshot: snapshot, recognizedLines: [" \n\t ", ""])
            whitespace.updateText("A correction", for: .composerCredit)
            XCTAssertTrue(whitespace.recognizedLines.isEmpty)
            XCTAssertFalse(whitespace.canApply)
            XCTAssertNil(HeaderTextConversionPolicy.apply(whitespace, to: &chart))
            XCTAssertEqual(chart, original)
            XCTAssertTrue(draft.assign(lineAt: 0, to: .title))
            XCTAssertEqual(draft.title, "Recognized title")
            XCTAssertEqual(draft.assignedFields, [.title])
            XCTAssertTrue(draft.assign(lineAt: 1, to: .composerCredit))
            XCTAssertTrue(draft.assign(lineAt: 2, to: .styleNote))
            XCTAssertEqual(draft.composerCredit, "Composer name")
            XCTAssertEqual(draft.styleNote, "Swing")
            XCTAssertTrue(draft.canApply)

            let beforeInvalid = (draft.title, draft.composerCredit, draft.styleNote, draft.assignedFields)
            XCTAssertFalse(draft.assign(lineAt: -1, to: .title))
            XCTAssertFalse(draft.assign(lineAt: 3, to: .styleNote))
            XCTAssertEqual(draft.title, beforeInvalid.0)
            XCTAssertEqual(draft.composerCredit, beforeInvalid.1)
            XCTAssertEqual(draft.styleNote, beforeInvalid.2)
            XCTAssertEqual(draft.assignedFields, beforeInvalid.3)
            XCTAssertEqual(draft.snapshot.chart, original)
            XCTAssertEqual(draft.recognizedLines, ["Recognized title", "Composer name", "Swing"])

            // Cancel is dismissal/discarding the value; it has no chart write.
            draft = HeaderTextConversionDraft(snapshot: snapshot, recognizedLines: ["Another guess"])
            XCTAssertEqual(chart, original)
            XCTAssertTrue(draft.assignedFields.isEmpty)
        }
    }

    func testNoReadAndBlankAssignedTitleCannotApplyEvenAfterManualReviewEdits() throws {
        for style in styles {
            var chart = try fixture(style)
            let original = chart
            let snapshot = try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart))
            var noRead = HeaderTextConversionDraft(snapshot: snapshot, recognizedLines: [])
            noRead.updateText("Manually entered title", for: .title)
            XCTAssertFalse(noRead.canApply)
            XCTAssertNil(HeaderTextConversionPolicy.apply(noRead, to: &chart))
            XCTAssertEqual(chart, original)

            var blankTitle = HeaderTextConversionDraft(snapshot: snapshot, recognizedLines: ["A guess"])
            blankTitle.updateText(" \n\t ", for: .title)
            XCTAssertEqual(blankTitle.assignedFields, [.title])
            XCTAssertFalse(blankTitle.canApply)
            XCTAssertNil(HeaderTextConversionPolicy.apply(blankTitle, to: &chart))
            XCTAssertEqual(chart, original, "No-read/blank review must not invent Untitled Chart or consume source ink")
        }
    }

    func testAssigningAnotherLineReplacesOnlyThatFieldAndExplicitManualTextWins() throws {
        let chart = try fixture(.simpleChordSheet)
        var draft = HeaderTextConversionDraft(snapshot: try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart)),
            recognizedLines: ["First title", "Replacement title"])
        XCTAssertTrue(draft.assign(lineAt: 0, to: .title))
        XCTAssertTrue(draft.assign(lineAt: 1, to: .title))
        XCTAssertEqual(draft.title, "Replacement title")
        XCTAssertEqual(draft.assignedFields, [.title])
        draft.updateText("My correction", for: .title)
        XCTAssertEqual(draft.title, "My correction")
        XCTAssertEqual(draft.assignedFields, [.title])
        XCTAssertEqual(draft.recognizedLines, ["First title", "Replacement title"],
            "Correcting a field must not overwrite the frozen recognizer suggestions")
    }

    func testApplyChangesOnlyAssignedFieldsAndKeepsOriginalInkAvailableInTypedMode() throws {
        for style in styles {
            var chart = try fixture(style)
            let original = chart
            var draft = HeaderTextConversionDraft(snapshot: try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart)),
                recognizedLines: ["Accepted title"])
            XCTAssertTrue(draft.assign(lineAt: 0, to: .title))
            let undo = try XCTUnwrap(HeaderTextConversionPolicy.apply(draft, to: &chart))
            var expected = original
            expected.title = "Accepted title"
            expected.headerInputMode = .typed
            expected.updatedAt = chart.updatedAt
            XCTAssertGreaterThanOrEqual(chart.updatedAt, original.updatedAt)
            XCTAssertEqual(chart, expected,
                "Credit, style, music, source archives, geometry and every unassigned field remain exact")
            XCTAssertEqual(undo.before, original)
            XCTAssertEqual(undo.expectedAfter, chart)
            let afterApply = chart
            XCTAssertNil(HeaderTextConversionPolicy.apply(draft, to: &chart), "The same frozen request cannot apply twice")
            XCTAssertEqual(chart, afterApply)
            chart.setHeaderInputMode(.handwritten)
            XCTAssertEqual(chart.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(chart.pageHandwrittenHeaderCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
        }
    }

    func testExplicitBlankOptionalFieldsBecomeNilAndGuardedUndoRestoresEverything() throws {
        for style in styles {
            var chart = try fixture(style)
            let original = chart
            var draft = HeaderTextConversionDraft(snapshot: try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart)),
                recognizedLines: ["A recognized line"])
            draft.updateText(" \n ", for: .composerCredit)
            draft.updateText("\t ", for: .styleNote)
            let undo = try XCTUnwrap(HeaderTextConversionPolicy.apply(draft, to: &chart))
            var expected = original
            expected.composerCredit = nil
            expected.styleNote = nil
            expected.headerInputMode = .typed
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected)
            XCTAssertTrue(HeaderTextConversionPolicy.undo(in: &chart, undo: undo))
            var restored = original
            restored.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, restored)
            let afterUndo = chart
            XCTAssertFalse(HeaderTextConversionPolicy.undo(in: &chart, undo: undo))
            XCTAssertEqual(chart, afterUndo)
        }
    }

    func testExplicitCorrectionsTrimOuterWhitespaceWithoutChangingGeneralTextOrInternalSpacing() throws {
        for style in styles {
            var chart = try fixture(style)
            let original = chart
            var draft = HeaderTextConversionDraft(snapshot: try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart)),
                recognizedLines: ["A suggestion"])
            draft.updateText("  My Δ Song \n", for: .title)
            draft.updateText("  Jane  Doe \t", for: .composerCredit)
            draft.updateText("\n Straight 8ths — laid back  ", for: .styleNote)
            XCTAssertNotNil(HeaderTextConversionPolicy.apply(draft, to: &chart))
            var expected = original
            expected.title = "My Δ Song"
            expected.composerCredit = "Jane  Doe"
            expected.styleNote = "Straight 8ths — laid back"
            expected.headerInputMode = .typed
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected)
        }
    }

    func testAnyChartInkGeometryModeFieldOrRevisionChangeRejectsStaleApplyWithoutMutation() throws {
        for style in styles {
            let original = try fixture(style)
            var draft = HeaderTextConversionDraft(snapshot: try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: original)),
                recognizedLines: ["Stale recognized title"])
            XCTAssertTrue(draft.assign(lineAt: 0, to: .title))
            for kind in 0..<8 {
                var changed = original
                switch kind {
                case 0: changed.id = UUID()
                case 1: changed.pageHandwrittenHeaderData = archive(seed: 91)
                case 2: changed.pageHandwrittenHeaderCoordinateSpace?.width += 1
                case 3: changed.headerInputMode = .typed
                case 4: changed.title = "A concurrent header edit"
                case 5: changed.updatedAt = original.updatedAt.addingTimeInterval(1)
                case 6: changed.styleNote = "Concurrent style"
                default: changed.systems[0].measures[0].barlineAfter = .final
                }
                let frozenChanged = changed
                XCTAssertNil(HeaderTextConversionPolicy.apply(draft, to: &changed), "Stale case \(kind), \(style)")
                XCTAssertEqual(changed, frozenChanged, "A stale result must never replace the current chart")
            }
        }
    }

    func testUndoRejectsAnInterveningEditOrAnotherChartWithoutReplacingIt() throws {
        for style in styles {
            for kind in 0..<4 {
                var chart = try fixture(style)
                var draft = HeaderTextConversionDraft(snapshot: try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart)),
                    recognizedLines: ["Converted title"])
                XCTAssertTrue(draft.assign(lineAt: 0, to: .title))
                let undo = try XCTUnwrap(HeaderTextConversionPolicy.apply(draft, to: &chart))
                switch kind {
                case 0: chart.id = UUID()
                case 1: chart.pageHandwrittenHeaderData = archive(seed: 92)
                case 2: chart.updatedAt = chart.updatedAt.addingTimeInterval(1)
                default: chart.systems[0].measures[0].barlineAfter = .final
                }
                let changed = chart
                XCTAssertFalse(HeaderTextConversionPolicy.undo(in: &chart, undo: undo))
                XCTAssertEqual(chart, changed)
            }
        }
    }

    func testAppliedHeaderAndOriginalSourceSurviveRepositoryAndLegacyHeaderDecode() throws {
        for style in styles {
            var chart = try fixture(style)
            let original = chart
            var draft = HeaderTextConversionDraft(snapshot: try XCTUnwrap(HeaderTextConversionSnapshot.capture(chart: chart)),
                recognizedLines: ["Saved title", "Saved credit", "Saved style"])
            XCTAssertTrue(draft.assign(lineAt: 0, to: .title))
            XCTAssertTrue(draft.assign(lineAt: 1, to: .composerCredit))
            XCTAssertTrue(draft.assign(lineAt: 2, to: .styleNote))
            XCTAssertNotNil(HeaderTextConversionPolicy.apply(draft, to: &chart))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("HeaderTextConversionTests-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let repository = FileChartRepository(url: folder.appendingPathComponent("state.json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id, entitlements: .free))
            let saved = try XCTUnwrap(repository.loadSnapshot())
            XCTAssertEqual(saved.charts, [chart])
            XCTAssertEqual(saved.selectedChartID, chart.id)
            XCTAssertEqual(saved.charts[0].pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(saved.charts[0].pageHandwrittenHeaderCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
            XCTAssertEqual(saved.charts[0].measures, original.measures)

            var encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
            encoded.removeValue(forKey: "headerInputMode")
            encoded.removeValue(forKey: "composerCredit")
            encoded.removeValue(forKey: "styleNote")
            let decoded = try ChartPersistenceCoders.decoder.decode(Chart.self, from: JSONSerialization.data(withJSONObject: encoded))
            XCTAssertEqual(decoded.headerInputMode, .typed)
            XCTAssertNil(decoded.composerCredit)
            XCTAssertNil(decoded.styleNote)
            XCTAssertEqual(decoded.title, "Saved title")
            XCTAssertEqual(decoded.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(decoded.pageHandwrittenHeaderCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
        }
    }

    private func fixture(_ style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Original title", measureCount: 2, layoutStyle: style)
        chart.composerCredit = "Original credit"
        chart.styleNote = "Original style"
        chart.headerInputMode = .handwritten
        chart.customSystemSpacingScale = 0.85
        chart.sourcePDFLibraryItemID = UUID()
        chart.pageHandwrittenHeaderData = archive(seed: 1)
        chart.pageHandwrittenHeaderCoordinateSpace = PersistentInkCoordinateSpace(width: 600, height: 108)
        XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Cmaj7"), rawInput: "Cmaj7",
            to: chart.measures[0].id, atFraction: 0, sourceInkData: Data("synthetic chord archive".utf8)))
        chart.createdAt = Date(timeIntervalSinceReferenceDate: 100)
        chart.updatedAt = Date(timeIntervalSinceReferenceDate: 200)
        return chart
    }

    private func archive(seed: UInt32) -> Data {
        #if canImport(UIKit) && canImport(PencilKit)
        let path = PKStrokePath(controlPoints: [CGPoint(x: CGFloat(20 + Int(seed)), y: 24), CGPoint(x: 48, y: 36)]
            .enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                    opacity: 1, force: 0.7, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date(timeIntervalSinceReferenceDate: 80))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: seed)]).dataRepresentation()
        #else
        return Data("synthetic frozen header archive \(seed)".utf8)
        #endif
    }
}
