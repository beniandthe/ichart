#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Synthetic component coverage. Root owns compilation and execution after
/// reviewing this staged file with the production policy and sheet together.
@MainActor
final class UnusedPagesReviewTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let blockedReason = "Finish the chord preview before deleting a page."

    func testOpeningAndNoOpDeletionPreserveTheExactChartInBothStyles() throws {
        for style in styles {
            var chart = try fixture(style: style, addedPages: 0)
            let original = chart
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: readyCoordinator())
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertEqual(model.review.chartSnapshot, original)
            XCTAssertNil(model.review.removablePageIndex)
            XCTAssertFalse(model.canDelete)
            XCTAssertFalse(model.canUndo)
            XCTAssertFalse(model.deletePage(from: &chart))
            XCTAssertFalse(model.undoDelete(in: &chart))
            XCTAssertEqual(chart, original)
            XCTAssertEqual(model.review.chartSnapshot, original)
        }
    }

    func testModelDeletesPageThreeThenPageTwoAndUndoesOnlyTheLatestDeletion() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let protectedMeasureID = try XCTUnwrap(chart.measures.first?.id)
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: readyCoordinator())
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertEqual(model.review.pages.count, 3)
            XCTAssertEqual(model.review.removablePageIndex, 2)
            XCTAssertTrue(model.canDelete)

            XCTAssertTrue(model.deletePage(from: &chart))
            let afterFirstDeletion = chart
            XCTAssertEqual(model.review.pages.count, 2)
            XCTAssertEqual(model.review.removablePageIndex, 1)
            XCTAssertEqual(model.review.chartSnapshot, chart)
            XCTAssertTrue(model.canUndo)
            XCTAssertEqual(chart.measure(id: protectedMeasureID), original.measure(id: protectedMeasureID))
            XCTAssertEqual(chart.sourcePDFLibraryItemID, original.sourcePDFLibraryItemID)

            XCTAssertTrue(model.deletePage(from: &chart))
            XCTAssertEqual(model.review.pages.count, 1)
            XCTAssertNil(model.review.removablePageIndex)
            XCTAssertFalse(model.canDelete)
            XCTAssertEqual(chart.measure(id: protectedMeasureID), original.measure(id: protectedMeasureID))
            XCTAssertEqual(chart.sourcePDFLibraryItemID, original.sourcePDFLibraryItemID)

            XCTAssertTrue(model.undoDelete(in: &chart))
            var restoredBefore = afterFirstDeletion
            XCTAssertGreaterThanOrEqual(chart.updatedAt, restoredBefore.updatedAt)
            restoredBefore.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, restoredBefore, "Undo restores all prior content with a fresh edit timestamp")
            XCTAssertEqual(model.review.pages.count, 2)
            XCTAssertEqual(model.review.removablePageIndex, 1)
            XCTAssertFalse(model.canUndo, "One Undo cannot silently undo two different deletions")
        }
    }

    func testStaleDeleteRefreshesWithoutReplacingNewerEditsAndUndoRejectsInterveningEdit() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: readyCoordinator())
            XCTAssertTrue(model.checkCanvas(in: &chart))
            chart.title = "Newer title while the review is open"
            chart.styleNote = "Keep this newer instruction"
            let newer = chart

            XCTAssertFalse(model.deletePage(from: &chart))
            XCTAssertEqual(chart, newer, "The stale review cannot replace or partially modify the live chart")
            XCTAssertEqual(model.review.chartSnapshot, newer, "A stale action must refresh its evidence")
            XCTAssertEqual(model.review.removablePageIndex, 2)

            XCTAssertTrue(model.deletePage(from: &chart), "The refreshed review can admit the next explicit action")
            XCTAssertTrue(model.canUndo)
            chart.styleNote = "An edit after deletion must survive stale Undo"
            let editedAfterDeletion = chart
            XCTAssertFalse(model.undoDelete(in: &chart))
            XCTAssertEqual(chart, editedAfterDeletion)
        }
    }

    func testPendingChordPreviewBlocksDeletionUntilClearedWithoutChangingTheChart() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: readyCoordinator(), deletionBlockReason: blockedReason)
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertEqual(model.deletionBlockReason, blockedReason)
            XCTAssertFalse(model.canDelete)
            XCTAssertFalse(model.deletePage(from: &chart))
            XCTAssertEqual(chart, original)

            model.updateDeletionBlockReason(nil)
            XCTAssertNil(model.deletionBlockReason)
            XCTAssertTrue(model.canDelete)
            XCTAssertEqual(chart, original, "Clearing the blocker itself is not a deletion")
            XCTAssertTrue(model.deletePage(from: &chart))
            XCTAssertEqual(model.review.pages.count, 2)
        }
    }

    func testPrepareForReviewFailsClosedWithoutProviderOrWithAnotherChartAndMergesFreshInkBeforeReview() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let missing = UnusedPageCanvasCoordinator()
            XCTAssertNotNil(UnusedPagesReviewModel.prepareForReview(chart: &chart, coordinator: missing))
            XCTAssertEqual(chart, original)
            let unavailable = UnusedPagesReviewModel(chart: chart, canvasCoordinator: missing)
            XCTAssertFalse(unavailable.checkCanvas(in: &chart))
            XCTAssertNotNil(unavailable.canvasBlockReason)
            XCTAssertFalse(unavailable.canDelete)
            XCTAssertFalse(unavailable.deletePage(from: &chart))
            XCTAssertEqual(chart, original)

            let wrongDocument = readyCoordinator()
            wrongDocument.preparer = { latest in
                var other = latest
                other.id = UUID()
                return .ready(other)
            }
            XCTAssertNotNil(UnusedPagesReviewModel.prepareForReview(chart: &chart, coordinator: wrongDocument))
            XCTAssertEqual(chart, original, "A canvas attached to another document cannot replace the binding")

            chart.title = "Latest parent title before opening"
            chart.styleNote = "Retain the newest parent instruction"
            let latestParent = chart
            let ink = sourceInk()
            var providerInputs: [Chart] = []
            let flushing = readyCoordinator()
            flushing.preparer = { latest in
                providerInputs.append(latest)
                return .ready(self.addingLastMeasureInk(ink, to: latest))
            }
            XCTAssertNil(UnusedPagesReviewModel.prepareForReview(chart: &chart, coordinator: flushing))
            XCTAssertEqual(providerInputs.first, latestParent)
            XCTAssertEqual(chart, addingLastMeasureInk(ink, to: latestParent))
            let reviewed = UnusedPagesReviewModel(chart: chart, canvasCoordinator: flushing)
            XCTAssertTrue(reviewed.checkCanvas(in: &chart))
            XCTAssertNil(reviewed.canvasBlockReason)
            XCTAssertEqual(reviewed.review.chartSnapshot, chart)
            XCTAssertNil(reviewed.review.removablePageIndex, "Fresh last-page ink must be in the very first ready review")
            XCTAssertFalse(reviewed.canDelete)
            XCTAssertEqual(chart.measures.map(\.id), latestParent.measures.map(\.id))
        }
    }

    func testInitializationNeverCallsProviderAndExplicitCheckMergesCurrentParentBeforeReadiness() throws {
        for style in styles {
            for reason in [UnusedPageCanvasCoordinator.BlockReason.activeInput, .pendingInk] {
                var chart = try fixture(style: style)
                let original = chart
                var callCount = 0
                let coordinator = readyCoordinator()
                coordinator.preparer = { _ in
                    callCount += 1
                    return .blocked(reason)
                }
                let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: coordinator)
                XCTAssertEqual(callCount, 0, "StateObject initialization must never invoke a publishing native provider")
                XCTAssertEqual(model.canvasBlockReason, "Checking the latest canvas handwriting…")
                XCTAssertFalse(model.canDelete)
                XCTAssertEqual(chart, original)
                XCTAssertFalse(model.checkCanvas(in: &chart))
                XCTAssertEqual(callCount, 1)
                XCTAssertEqual(model.canvasBlockReason, reason.userMessage)
                XCTAssertFalse(model.canDelete)
                XCTAssertFalse(model.deletePage(from: &chart))
                XCTAssertEqual(callCount, 2)
                XCTAssertEqual(chart, original)
                coordinator.preparer = { latest in
                    callCount += 1
                    return .ready(latest)
                }
                XCTAssertTrue(model.checkCanvas(in: &chart))
                XCTAssertEqual(callCount, 3)
                XCTAssertNil(model.canvasBlockReason)
                XCTAssertTrue(model.canDelete)
                XCTAssertEqual(chart, original, "Attestation alone does not remove a page")
            }

            var chart = try fixture(style: style)
            let original = chart
            let ink = sourceInk()
            var callCount = 0
            var received: Chart?
            let changed = readyCoordinator()
            changed.preparer = { latest in
                callCount += 1
                received = latest
                return .ready(self.addingLastMeasureInk(ink, to: latest))
            }
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: changed)
            XCTAssertEqual(callCount, 0)
            XCTAssertEqual(model.canvasBlockReason, "Checking the latest canvas handwriting…")
            XCTAssertFalse(model.canDelete)
            XCTAssertEqual(chart, original)
            chart.title = "Parent title changed after model initialization"
            chart.styleNote = "Latest instruction must survive the first canvas check"
            let currentParent = chart
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertEqual(callCount, 1)
            XCTAssertEqual(received, currentParent)
            XCTAssertEqual(chart, addingLastMeasureInk(ink, to: currentParent))
            XCTAssertEqual(model.review.chartSnapshot, chart)
            XCTAssertNil(model.canvasBlockReason)
            XCTAssertFalse(model.canDelete, "The newly merged last-page ink protects that page")
        }
    }

    func testDeleteAndUndoReattestLatestParentAndRetainBusyUndoWithoutReplacingNewInk() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let coordinator = readyCoordinator()
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: coordinator)
            XCTAssertTrue(model.checkCanvas(in: &chart))
            chart.title = "Parent correction after opening"
            chart.styleNote = "Keep current metadata while canvas ink is flushed"
            let latestParent = chart
            let ink = sourceInk()
            var received: Chart?
            coordinator.preparer = { latest in
                received = latest
                return .ready(self.addingLastMeasureInk(ink, to: latest))
            }
            XCTAssertFalse(model.deletePage(from: &chart), "Changed preparation refreshes this tap; it must not delete")
            XCTAssertEqual(received, latestParent)
            XCTAssertEqual(chart, addingLastMeasureInk(ink, to: latestParent))
            XCTAssertEqual(chart.measures.map(\.id), original.measures.map(\.id))
            XCTAssertEqual(model.review.chartSnapshot, chart)
            XCTAssertFalse(model.canDelete)

            chart = original
            let undoCoordinator = readyCoordinator()
            let undoModel = UnusedPagesReviewModel(chart: chart, canvasCoordinator: undoCoordinator)
            XCTAssertTrue(undoModel.checkCanvas(in: &chart))
            XCTAssertTrue(undoModel.deletePage(from: &chart))
            let afterDeletion = chart
            undoCoordinator.preparer = { _ in .blocked(.activeInput) }
            XCTAssertFalse(undoModel.undoDelete(in: &chart))
            XCTAssertEqual(chart, afterDeletion)
            XCTAssertNotNil(undoModel.undo, "A busy unchanged canvas postpones Undo without discarding its token")
            XCTAssertFalse(undoModel.canUndo)
            undoCoordinator.preparer = { .ready($0) }
            XCTAssertTrue(undoModel.checkCanvas(in: &chart))
            XCTAssertTrue(undoModel.canUndo)
            XCTAssertTrue(undoModel.undoDelete(in: &chart))
            var expectedRestored = original
            expectedRestored.updatedAt = chart.updatedAt
            XCTAssertGreaterThanOrEqual(chart.updatedAt, afterDeletion.updatedAt)
            XCTAssertEqual(chart, expectedRestored)

            XCTAssertTrue(undoModel.deletePage(from: &chart))
            let beforeNewInk = chart
            undoCoordinator.preparer = { .ready(self.addingLastMeasureInk(ink, to: $0)) }
            XCTAssertFalse(undoModel.undoDelete(in: &chart), "New native ink invalidates the old Undo snapshot")
            XCTAssertEqual(chart, addingLastMeasureInk(ink, to: beforeNewInk))
            XCTAssertFalse(undoModel.canUndo)
            XCTAssertEqual(undoModel.review.chartSnapshot, chart)
        }
    }

    func testNativeOpeningAndCloseKeepSnapshotAndGuidanceReachableInBothStyles() async throws {
        let configurations: [(CGFloat, DynamicTypeSize)] = [(420, .large), (340, .accessibility3)]
        for style in styles {
            for (width, textSize) in configurations {
                let original = try fixture(style: style)
                let probe = UnusedPagesTestProbe(chart: original)
                let mounted = try await mount(probe, width: width, textSize: textSize)
                let helper = try await node("unused-pages-guidance", in: mounted.window)
                let summary = try await node("unused-pages-summary", in: mounted.window)
                let close = try await node("unused-pages-cancel", in: mounted.window)
                let delete = try await node("unused-pages-delete", in: mounted.window)
                for control in [helper, summary, close, delete] { assertVisible(control, in: mounted.window) }
                XCTAssertEqual(helper.element.accessibilityLabel,
                    "Review the last page, then Delete Page if it is unused. Repeat to remove another. Music and handwriting stay protected.")
                XCTAssertEqual(summary.element.accessibilityLabel, "Page 3 is unused.")
                XCTAssertEqual(close.element.accessibilityLabel, "Close")
                XCTAssertTrue(delete.isEnabled)
                let preview = try await node("unused-pages-preview-3", in: mounted.window)
                XCTAssertTrue(preview.element.accessibilityTraits.contains(.image))
                assertVisible(preview, in: mounted.window)
                XCTAssertGreaterThanOrEqual(preview.frame(in: mounted.window).minY,
                    summary.frame(in: mounted.window).maxY - 1)
                XCTAssertLessThanOrEqual(preview.frame(in: mounted.window).maxY,
                    delete.frame(in: mounted.window).minY + 1)
                // Per-page status text is checked through XCUI in the app
                // process; this host verifies real controls and painted bounds.
                for control in [helper, summary, close, delete] {
                    XCTAssertLessThanOrEqual(control.frame(in: mounted.window).maxX, width + 1,
                        "The mounted sheet, including its real navigation controls, must use the narrow width")
                }
                XCTAssertEqual(probe.chart, original)
                attach(mounted.window, name: "Unused pages review \(style.rawValue) \(Int(width)) \(textSize)")

                try activate(close)
                try await wait(mounted.window) { !probe.showingReview && mounted.host.presentedViewController == nil }
                try assertReviewDismissed(in: mounted.window, host: mounted.host)
                XCTAssertEqual(probe.chart, original)
                XCTAssertEqual(probe.changeCount, 0)
                await mounted.close()
            }
        }
    }

    func testActualDeleteRepeatsThenUndoAndCloseKeepsTheCompletedDeletion() async throws {
        for style in styles {
            let original = try fixture(style: style)
            let probe = UnusedPagesTestProbe(chart: original)
            let mounted = try await mount(probe, width: 420)
            try activate(try await node("unused-pages-delete", in: mounted.window))
            try await wait(mounted.window) { probe.changeCount == 1 }
            let afterFirstDeletion = probe.chart
            XCTAssertEqual(UnusedPagesReviewModel(chart: probe.chart, canvasCoordinator: readyCoordinator()).review.pages.count, 2)
            _ = try await node("unused-pages-preview-2", in: mounted.window)

            try activate(try await node("unused-pages-delete", in: mounted.window))
            try await wait(mounted.window) { probe.changeCount == 2 }
            XCTAssertEqual(UnusedPagesReviewModel(chart: probe.chart, canvasCoordinator: readyCoordinator()).review.pages.count, 1)
            let delete = try await node("unused-pages-delete", in: mounted.window)
            XCTAssertFalse(delete.isEnabled)
            let summary = try await node("unused-pages-summary", in: mounted.window)
            XCTAssertEqual(summary.element.accessibilityLabel, "No unused final page.")

            let undo = try await node("unused-pages-undo", in: mounted.window)
            XCTAssertTrue(undo.isEnabled)
            XCTAssertEqual(undo.element.accessibilityLabel, "Undo Delete Page")
            let beforeUndoUpdatedAt = probe.chart.updatedAt
            try activate(undo)
            try await wait(mounted.window) { probe.changeCount == 3 }
            var expectedRestored = afterFirstDeletion
            expectedRestored.updatedAt = probe.chart.updatedAt
            XCTAssertGreaterThanOrEqual(probe.chart.updatedAt, beforeUndoUpdatedAt)
            XCTAssertEqual(probe.chart, expectedRestored)
            let afterUndo = probe.chart

            try activate(try await node("unused-pages-cancel", in: mounted.window))
            try await wait(mounted.window) { !probe.showingReview && mounted.host.presentedViewController == nil }
            try assertReviewDismissed(in: mounted.window, host: mounted.host)
            XCTAssertEqual(probe.chart, afterUndo, "Close dismisses review without changing any saved field")
            XCTAssertEqual(probe.changeCount, 3)
            await mounted.close()
        }
    }

    func testNativePendingPreviewReasonIsVisibleAndClearingItEnablesTheSameReview() async throws {
        for style in styles {
            let original = try fixture(style: style)
            let probe = UnusedPagesTestProbe(chart: original, deletionBlockReason: blockedReason)
            let mounted = try await mount(probe, width: 340, textSize: .accessibility3)
            let delete = try await node("unused-pages-delete", in: mounted.window)
            XCTAssertFalse(delete.isEnabled)
            let reason = try await node(label: blockedReason, in: mounted.window)
            assertVisible(reason, in: mounted.window)
            XCTAssertEqual(probe.chart, original)
            XCTAssertEqual(probe.changeCount, 0)
            probe.deletionBlockReason = nil
            try await wait(mounted.window) {
                (try? NativeAccessibilityLookup.nodes(in: mounted.window).contains {
                    $0.identifier == "unused-pages-delete" && $0.isEnabled
                }) == true
            }
            XCTAssertEqual(probe.chart, original)
            try activate(try await node("unused-pages-delete", in: mounted.window))
            try await wait(mounted.window) { probe.changeCount == 1 }
            XCTAssertEqual(UnusedPagesReviewModel(chart: probe.chart, canvasCoordinator: readyCoordinator()).review.pages.count, 2)
            await mounted.close()
        }
    }

    func testNativeCheckAgainRetriesPendingCanvasAndBusyUndoWithoutDeletingOrClearingInk() async throws {
        for style in styles {
            let original = try fixture(style: style)
            let probe = UnusedPagesTestProbe(chart: original)
            probe.canvasCoordinator.preparer = { _ in .blocked(.pendingInk) }
            let mounted = try await mount(probe, width: 340, textSize: .accessibility3)
            let delete = try await node("unused-pages-delete", in: mounted.window)
            XCTAssertFalse(delete.isEnabled)
            let retry = try await node("unused-pages-check-again", in: mounted.window)
            assertVisible(retry, in: mounted.window)
            XCTAssertEqual(probe.chart, original)
            XCTAssertEqual(probe.changeCount, 0)
            probe.canvasCoordinator.preparer = { .ready($0) }
            try activate(retry)
            try await wait(mounted.window) {
                (try? NativeAccessibilityLookup.nodes(in: mounted.window).contains {
                    $0.identifier == "unused-pages-delete" && $0.isEnabled
                }) == true
            }
            XCTAssertEqual(probe.chart, original)
            XCTAssertEqual(probe.changeCount, 0)
            try activate(try await node("unused-pages-delete", in: mounted.window))
            try await wait(mounted.window) { probe.changeCount == 1 }
            let afterDeletion = probe.chart
            probe.canvasCoordinator.preparer = { _ in .blocked(.activeInput) }
            try activate(try await node("unused-pages-undo", in: mounted.window))
            _ = try await node("unused-pages-check-again", in: mounted.window)
            XCTAssertEqual(probe.chart, afterDeletion)
            XCTAssertEqual(probe.changeCount, 1)
            probe.canvasCoordinator.preparer = { .ready($0) }
            try activate(try await node("unused-pages-check-again", in: mounted.window))
            let undo = try await node("unused-pages-undo", in: mounted.window)
            try activate(undo)
            try await wait(mounted.window) { probe.changeCount == 2 }
            var expectedRestored = original
            expectedRestored.updatedAt = probe.chart.updatedAt
            XCTAssertGreaterThanOrEqual(probe.chart.updatedAt, afterDeletion.updatedAt)
            XCTAssertEqual(probe.chart, expectedRestored)
            await mounted.close()
        }
    }

    func testHowToExplainsLastPageProtectionUndoAndClosingTheReview() throws {
        let paragraphs = IChartHelpArticleSection.sections(for: .howTo).flatMap { [$0.body] + $0.bullets }
        let guidance = try XCTUnwrap(paragraphs.first { $0.contains("Delete Unused Pages") })
        XCTAssertTrue(guidance.localizedCaseInsensitiveContains("last page"))
        XCTAssertTrue(guidance.contains("Undo Delete Page"))
        XCTAssertTrue(guidance.localizedCaseInsensitiveContains("Close"))
        XCTAssertTrue(guidance.localizedCaseInsensitiveContains("handwriting"))
        XCTAssertTrue(guidance.contains("Check Again"))
        XCTAssertTrue(guidance.localizedCaseInsensitiveContains("canvas is still finishing handwriting"))
    }

    private func assertReviewDismissed(in window: UIWindow, host: UIViewController) throws {
        XCTAssertNil(host.presentedViewController)
        let remaining = try NativeAccessibilityLookup.nodes(in: window).filter {
            $0.identifier == "unused-pages-delete" || $0.identifier == "unused-pages-cancel"
        }
        XCTAssertTrue(remaining.isEmpty, "Closing must remove both real review actions from native accessibility")
    }

    private func readyCoordinator() -> UnusedPageCanvasCoordinator {
        let coordinator = UnusedPageCanvasCoordinator()
        coordinator.preparer = { .ready($0) }
        return coordinator
    }

    private func addingLastMeasureInk(_ ink: Data, to source: Chart) -> Chart {
        var chart = source
        let lastSystem = chart.systems.count - 1
        let lastMeasure = chart.systems[lastSystem].measures.count - 1
        chart.systems[lastSystem].measures[lastMeasure].handwrittenRhythmicNotationData = ink
        chart.systems[lastSystem].measures[lastMeasure].handwrittenRhythmicNotationCoordinateSpace =
            PersistentInkCoordinateSpace(width: 80, height: 80)
        return chart
    }

    private func fixture(style: ChartLayoutStyle, addedPages: Int = 2) throws -> Chart {
        var chart = Chart.blank(title: "Unused page review fixture", measureCount: 1, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        chart.documentKey = .cMajor
        chart.sourcePDFLibraryItemID = UUID()
        chart.systems[0].measures[0].authoringState = .committed
        chart.systems[0].measures[0].chordEvents = [ChordEvent(id: UUID(),
            symbol: try ChordSymbolParser.parse("C7"), spellingIntent: .explicit,
            startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
            duration: .whole, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
            rawInput: "C7", sourceInkData: sourceInk())]
        for _ in 0..<addedPages { _ = try XCTUnwrap(chart.appendPage()) }
        return chart
    }

    private func sourceInk() -> Data {
        let points = [CGPoint(x: 12, y: 14), CGPoint(x: 22, y: 26)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 1))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path,
            transform: .identity, mask: nil, randomSeed: 7)]).dataRepresentation()
    }

    private func mount(_ probe: UnusedPagesTestProbe, width: CGFloat,
                       textSize: DynamicTypeSize = .large) async throws -> UnusedPagesMounted {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let scene = try XCTUnwrap(scenes.first(where: { $0.windows.contains(where: \.isKeyWindow) }) ?? scenes.first)
        let previousKey = scene.windows.first(where: \.isKeyWindow)
        let root = UnusedPagesPresentationHarness(probe: probe, width: width, textSize: textSize)
            .environment(\.dynamicTypeSize, textSize).environment(\.accessibilityEnabled, true)
            .frame(width: width).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        let host = UnusedPagesHostingController(rootView: root)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = UnusedPagesMounted(window: window, host: host, previousKey: previousKey)
        addTeardownBlock { @MainActor in await mounted.close() }
        try await wait(window) { host.hasAppeared && window.isKeyWindow }
        // NavigationStack's identifier need not be a native AX node. Await
        // the actual actions whose identities and behavior this sheet exposes.
        _ = try await node("unused-pages-delete", in: window)
        _ = try await node("unused-pages-cancel", in: window)
        return mounted
    }

    private func node(_ identifier: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        try await find(in: window, description: identifier) { $0.identifier == identifier }
    }

    private func node(label: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        try await find(in: window, description: label) { $0.element.accessibilityLabel == label }
    }

    private func find(in window: UIWindow, description: String,
        matching: (NativeAccessibilityLookup.Node) -> Bool) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<80 {
            if !window.isKeyWindow { window.makeKeyAndVisible() }
            window.layoutIfNeeded()
            if let found = try NativeAccessibilityLookup.nodes(in: window).first(where: {
                matching($0) && !$0.frame(in: window).intersection(window.bounds).isEmpty
            }) { return found }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Missing native unused-page control \(description); see the retained view/accessibility tree")
        attach(window, name: "Missing unused-page review control \(description)")
        throw UnusedPagesTestFailure.missingControl(description)
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
    }

    private func wait(_ window: UIWindow, until condition: () -> Bool) async throws {
        for _ in 0..<100 {
            window.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Unused-page review did not settle")
        throw UnusedPagesTestFailure.didNotSettle
    }

    private func assertVisible(_ node: NativeAccessibilityLookup.Node, in window: UIWindow,
                               file: StaticString = #filePath, line: UInt = #line) {
        let frame = node.frame(in: window)
        XCTAssertFalse(frame.isEmpty, file: file, line: line)
        XCTAssertTrue(window.bounds.insetBy(dx: -1, dy: -1).contains(frame), file: file, line: line)
    }

    private func attach(_ window: UIWindow, name: String) {
        var viewLines = [String]()
        func describeView(_ view: UIView, depth: Int = 0) {
            guard viewLines.count < 1_000, depth < 32 else { return }
            let scroll = (view as? UIScrollView).map {
                " offset=\($0.contentOffset) content=\($0.contentSize) viewport=\($0.bounds)"
            } ?? ""
            let dynamicCount = view.accessibilityElementCount()
            let staticCount = view.accessibilityElements?.count
            let automationCount = dynamicCount >= 0 && dynamicCount <= 4_096
                ? view.automationElements?.count : nil
            viewLines.append("\(depth):\(type(of: view)) id=\(view.accessibilityIdentifier ?? "-") label=\(view.accessibilityLabel ?? "-") frame=\(view.convert(view.bounds, to: window)) hidden=\(view.isHidden) alpha=\(view.alpha) axElement=\(view.isAccessibilityElement) axHidden=\(view.accessibilityElementsHidden) dynamicCount=\(dynamicCount) staticCount=\(String(describing: staticCount)) automationCount=\(String(describing: automationCount))\(scroll)")
            for child in view.subviews { describeView(child, depth: depth + 1) }
        }
        describeView(window)
        var axLines = [String]()
        do {
            axLines = try NativeAccessibilityLookup.nodes(in: window).prefix(1_000).map { node in
                "\(type(of: node.element)) id=\(node.identifier ?? "-") label=\(node.element.accessibilityLabel ?? "-") frame=\(node.frame(in: window)) button=\(node.isButton) enabled=\(node.isEnabled) owner=\(type(of: node.owner))"
            }
        } catch {
            axLines = ["Accessibility traversal failed: \(error)"]
        }
        var controllerLines = [String]()
        func describeController(_ controller: UIViewController?, depth: Int = 0) {
            guard let controller, depth < 12 else { return }
            controllerLines.append("\(depth):\(type(of: controller)) presenting=\(controller.isBeingPresented) dismissing=\(controller.isBeingDismissed) transition=\(controller.transitionCoordinator != nil)")
            for child in controller.children { describeController(child, depth: depth + 1) }
            describeController(controller.presentedViewController, depth: depth + 1)
        }
        describeController(window.rootViewController)
        let windows = window.windowScene?.windows.map {
            "\(type(of: $0)) key=\($0.isKeyWindow) hidden=\($0.isHidden) frame=\($0.frame) root=\(String(describing: $0.rootViewController.map { type(of: $0) }))"
        } ?? []
        let diagnostic = (["key=\(window.isKeyWindow) hidden=\(window.isHidden) bounds=\(window.bounds)", "WINDOWS"]
            + windows + ["CONTROLLERS"] + controllerLines + ["VIEWS"] + viewLines
            + ["ACCESSIBILITY"] + axLines).joined(separator: "\n")
        let tree = XCTAttachment(string: diagnostic)
        tree.name = name + " view and accessibility tree"
        tree.lifetime = .keepAlways
        add(tree)

        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
private final class UnusedPagesTestProbe: ObservableObject {
    @Published var chart: Chart
    @Published var showingReview = true
    @Published var deletionBlockReason: String?
    var changeCount = 0
    let canvasCoordinator: UnusedPageCanvasCoordinator
    init(chart: Chart, deletionBlockReason: String? = nil) {
        self.chart = chart
        self.deletionBlockReason = deletionBlockReason
        canvasCoordinator = UnusedPageCanvasCoordinator()
        canvasCoordinator.preparer = { .ready($0) }
    }
    var binding: Binding<Chart> { Binding(get: { self.chart }, set: { self.chart = $0 }) }
}

@MainActor
private struct UnusedPagesPresentationHarness: View {
    @ObservedObject var probe: UnusedPagesTestProbe
    let width: CGFloat
    let textSize: DynamicTypeSize
    var body: some View {
        Color.clear.fullScreenCover(isPresented: $probe.showingReview) {
            UnusedPagesReviewSheet(chart: probe.binding, canvasCoordinator: probe.canvasCoordinator, deletionBlockReason: probe.deletionBlockReason,
                onChartChanged: { probe.changeCount += 1 })
                .environment(\.dynamicTypeSize, textSize)
                .environment(\.accessibilityEnabled, true)
                .frame(width: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

@MainActor
private final class UnusedPagesHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); hasAppeared = true }
}

@MainActor
private final class UnusedPagesMounted {
    let window: UIWindow
    let host: UIViewController
    let previousKey: UIWindow?
    private var closed = false
    init(window: UIWindow, host: UIViewController, previousKey: UIWindow?) {
        self.window = window; self.host = host; self.previousKey = previousKey
    }
    func close() async {
        guard !closed else { return }; closed = true
        if host.presentedViewController != nil {
            await withCheckedContinuation { continuation in host.dismiss(animated: false) { continuation.resume() } }
        }
        window.endEditing(true)
        for _ in 0..<20 {
            if host.transitionCoordinator == nil && !host.isBeingPresented && !host.isBeingDismissed { break }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        await Task.yield()
        window.isHidden = true
        window.rootViewController = nil
        await Task.yield()
        if let previousKey, !previousKey.isHidden, previousKey.rootViewController != nil { previousKey.makeKeyAndVisible() }
    }
}

private enum UnusedPagesTestFailure: Error { case missingControl(String), didNotSettle }
#endif
