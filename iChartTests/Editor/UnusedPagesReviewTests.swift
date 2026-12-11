#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Page selection is a proposal. Only the separately confirmed, reattested
/// transaction may remove content; all ink in these fixtures is synthetic.
@MainActor
final class UnusedPagesReviewTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let blockedReason = "Finish the chord preview before deleting a page."

    func testOpeningHasNoSelectionOrProviderSideEffectsAndKeepsEveryStoredValue() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            var calls = 0
            let coordinator = readyCoordinator()
            coordinator.preparer = { latest in calls += 1; return .ready(latest) }
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: coordinator)
            XCTAssertEqual(calls, 0)
            XCTAssertEqual(model.canvasBlockReason, "Checking the latest canvas handwriting…")
            XCTAssertEqual(model.review.chartSnapshot, original)
            XCTAssertEqual(model.review.pages.count, 3)
            XCTAssertEqual(model.pageCountText, "3 pages")
            XCTAssertEqual(model.summary, "No pages selected.")
            XCTAssertTrue(model.selectedPageIndices.isEmpty)
            XCTAssertNil(model.pendingConfirmation)
            XCTAssertFalse(model.canDelete)
            XCTAssertFalse(model.canUndo)
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertEqual(calls, 1)
            XCTAssertNil(model.canvasBlockReason)
            XCTAssertFalse(model.canDelete, "Canvas readiness does not select or delete any page")
            XCTAssertFalse(model.requestDeletionConfirmation(from: &chart))
            XCTAssertFalse(model.confirmDeletion(in: &chart))
            XCTAssertFalse(model.undoDelete(in: &chart))
            XCTAssertEqual(chart, original)
        }
    }

    func testPopulatedSelectionAndConfirmationCancelKeepChartInkAndSelectionIntact() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let model = readyModel(for: &chart)
            model.togglePageSelection(0)
            model.togglePageSelection(1)
            XCTAssertEqual(model.selectedPageIndices, Set([0, 1]))
            XCTAssertEqual(model.summary, "2 pages selected.")
            XCTAssertTrue(model.canDelete)
            XCTAssertEqual(chart, original)
            XCTAssertNil(model.pendingConfirmation)
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            let plan = try XCTUnwrap(model.pendingConfirmation)
            XCTAssertEqual(plan.chartSnapshot, original)
            XCTAssertEqual(Set(plan.selectedPageIndices), Set([0, 1]))
            XCTAssertGreaterThanOrEqual(plan.resultingPageCount, 1)
            let expectedRemoved = sourceIDs(on: [0, 1], in: model.review.pageLayout)
            XCTAssertEqual(Set(plan.removedMeasureIDs), expectedRemoved)
            XCTAssertTrue(plan.confirmationText.contains("1"))
            XCTAssertTrue(plan.confirmationText.contains("2"))
            for word in ["measures", "items", "ink", "removed"] {
                XCTAssertTrue(plan.confirmationText.localizedCaseInsensitiveContains(word))
            }
            XCTAssertEqual(chart, original, "Requesting confirmation must not remove even a populated first page")
            model.cancelDeletionConfirmation()
            XCTAssertNil(model.pendingConfirmation)
            XCTAssertNil(model.confirmationID)
            XCTAssertEqual(model.selectedPageIndices, Set([0, 1]))
            XCTAssertTrue(model.canDelete)
            XCTAssertEqual(chart, original)
            model.cancelDeletionConfirmation()
            XCTAssertEqual(chart, original)
        }
    }

    func testConfirmedFirstInteriorAndNoncontiguousDeletionPreserveSurvivorsAndBatchUndo() throws {
        for style in styles {
            for selection in [[0], [1], [0, 2]] {
                var chart = try fixture(style: style)
                let original = chart
                let model = readyModel(for: &chart)
                let expectedRemoved = sourceIDs(on: Set(selection), in: model.review.pageLayout)
                for index in selection { model.togglePageSelection(index) }
                XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
                XCTAssertEqual(chart, original)
                let plan = try XCTUnwrap(model.pendingConfirmation)
                XCTAssertEqual(Set(plan.removedMeasureIDs), expectedRemoved)
                XCTAssertTrue(model.confirmDeletion(in: &chart))
                XCTAssertEqual(model.review.pages.count, plan.resultingPageCount)
                XCTAssertEqual(model.pageCountText, plan.resultingPageCount == 1
                    ? "1 page" : "\(plan.resultingPageCount) pages")
                XCTAssertTrue(model.selectedPageIndices.isEmpty)
                XCTAssertNil(model.pendingConfirmation)
                XCTAssertTrue(model.canUndo)
                XCTAssertEqual(chart.id, original.id)
                XCTAssertEqual(chart.sourcePDFLibraryItemID, original.sourcePDFLibraryItemID)
                XCTAssertEqual(chart.title, original.title)
                XCTAssertEqual(chart.styleNote, original.styleNote)
                XCTAssertTrue(expectedRemoved.isDisjoint(with: Set(chart.measures.map(\.id))))
                for before in original.measures where !expectedRemoved.contains(before.id) {
                    let retained = try XCTUnwrap(chart.measure(id: before.id))
                    XCTAssertEqual(retained.chordEvents, before.chordEvents)
                    XCTAssertEqual(retained.rhythmMap, before.rhythmMap)
                    XCTAssertEqual(retained.pitchedNoteEvents, before.pitchedNoteEvents)
                    XCTAssertEqual(retained.handwrittenRhythmicNotationData, before.handwrittenRhythmicNotationData)
                    XCTAssertEqual(retained.handwrittenRhythmicNotationCoordinateSpace,
                        before.handwrittenRhythmicNotationCoordinateSpace)
                }
                XCTAssertFalse(chart.cueTexts.contains { expectedRemoved.contains($0.anchorMeasureID) })
                XCTAssertEqual(try reopen(chart), chart)
                let afterDeletion = chart
                XCTAssertTrue(model.undoDelete(in: &chart))
                assertRestored(chart, equals: original, after: afterDeletion.updatedAt)
                XCTAssertEqual(try reopen(chart), chart)
                XCTAssertEqual(model.review.pages.count, 3)
                XCTAssertTrue(model.selectedPageIndices.isEmpty)
                XCTAssertFalse(model.canUndo)
            }
        }
    }

    func testAllPagesAndTheOnlyRemainingPageCannotReachConfirmation() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let model = readyModel(for: &chart)
            for index in 0..<3 { model.togglePageSelection(index) }
            XCTAssertEqual(model.selectedPageIndices, Set([0, 1, 2]))
            XCTAssertEqual(model.summary, "3 pages selected.")
            XCTAssertFalse(model.canDelete)
            XCTAssertFalse(model.requestDeletionConfirmation(from: &chart))
            XCTAssertNil(model.pendingConfirmation)
            XCTAssertEqual(chart, original)

            var onePage = try fixture(style: style, addedPages: 0)
            let before = onePage
            let only = readyModel(for: &onePage)
            XCTAssertEqual(only.pageCountText, "1 page")
            XCTAssertEqual(only.review.pages.count, 1)
            XCTAssertFalse(try XCTUnwrap(only.review.pages.first).canSelect)
            only.togglePageSelection(0)
            XCTAssertTrue(only.selectedPageIndices.isEmpty)
            XCTAssertFalse(only.canDelete)
            XCTAssertFalse(only.requestDeletionConfirmation(from: &onePage))
            XCTAssertEqual(onePage, before)
        }
    }

    func testSelectionChangesInvalidateThePendingPlanWithoutMutatingTheChart() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let model = readyModel(for: &chart)
            model.togglePageSelection(0)
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            XCTAssertNotNil(model.pendingConfirmation)
            model.togglePageSelection(2)
            XCTAssertEqual(model.selectedPageIndices, Set([0, 2]))
            XCTAssertNil(model.pendingConfirmation)
            XCTAssertNil(model.confirmationID)
            XCTAssertFalse(model.confirmDeletion(in: &chart))
            XCTAssertEqual(chart, original)
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            XCTAssertEqual(Set(try XCTUnwrap(model.pendingConfirmation).selectedPageIndices), Set([0, 2]))
            model.cancelDeletionConfirmation()
            XCTAssertEqual(model.selectedPageIndices, Set([0, 2]))
            XCTAssertEqual(chart, original)
        }
    }

    func testChangedParentRejectsBothRequestAndFinalConfirmationAndClearsStaleSelection() throws {
        for style in styles {
            for hadConfirmation in [false, true] {
                var chart = try fixture(style: style)
                let model = readyModel(for: &chart)
                model.togglePageSelection(1)
                if hadConfirmation { XCTAssertTrue(model.requestDeletionConfirmation(from: &chart)) }
                chart.title = "Newer parent title"
                chart.styleNote = "Keep this edit rather than the captured snapshot"
                let newer = chart
                if hadConfirmation { XCTAssertFalse(model.confirmDeletion(in: &chart)) }
                else { XCTAssertFalse(model.requestDeletionConfirmation(from: &chart)) }
                XCTAssertEqual(chart, newer)
                XCTAssertEqual(model.review.chartSnapshot, newer)
                XCTAssertTrue(model.selectedPageIndices.isEmpty)
                XCTAssertNil(model.pendingConfirmation)
                XCTAssertFalse(model.canDelete)
            }
        }
    }

    func testMissingWrongDocumentAndBusyCanvasProvidersFailClosedAndRetryWithoutMutation() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let missing = UnusedPageCanvasCoordinator()
            XCTAssertNotNil(UnusedPagesReviewModel.prepareForReview(chart: &chart, coordinator: missing))
            let unavailable = UnusedPagesReviewModel(chart: chart, canvasCoordinator: missing)
            XCTAssertFalse(unavailable.checkCanvas(in: &chart))
            XCTAssertEqual(unavailable.canvasBlockReason, UnusedPageCanvasCoordinator.BlockReason.unavailable.userMessage)
            XCTAssertFalse(unavailable.canDelete)
            XCTAssertEqual(chart, original)
            let wrong = readyCoordinator()
            wrong.preparer = { latest in var other = latest; other.id = UUID(); return .ready(other) }
            XCTAssertNotNil(UnusedPagesReviewModel.prepareForReview(chart: &chart, coordinator: wrong))
            XCTAssertEqual(chart, original)

            for reason in [UnusedPageCanvasCoordinator.BlockReason.activeInput, .pendingInk] {
                let coordinator = readyCoordinator()
                let model = readyModel(for: &chart, coordinator: coordinator)
                model.togglePageSelection(1)
                coordinator.preparer = { _ in .blocked(reason) }
                XCTAssertFalse(model.requestDeletionConfirmation(from: &chart))
                XCTAssertEqual(model.canvasBlockReason, reason.userMessage)
                XCTAssertEqual(model.selectedPageIndices, Set([1]))
                XCTAssertNil(model.pendingConfirmation)
                XCTAssertEqual(chart, original)
                coordinator.preparer = { .ready($0) }
                XCTAssertTrue(model.checkCanvas(in: &chart))
                XCTAssertTrue(model.canDelete)
                XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
                model.cancelDeletionConfirmation()
                XCTAssertEqual(chart, original)
            }
        }
    }

    func testExplicitCanvasCheckPreparesCurrentParentAndFreshInkBeforeReview() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let ink = sourceInk()
            var calls = 0
            var received: Chart?
            let coordinator = readyCoordinator()
            coordinator.preparer = { latest in
                calls += 1; received = latest
                return .ready(self.addingLastMeasureInk(ink, to: latest))
            }
            let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: coordinator)
            XCTAssertEqual(calls, 0)
            XCTAssertEqual(model.canvasBlockReason, "Checking the latest canvas handwriting…")
            XCTAssertEqual(chart, original)
            chart.title = "Current parent title before the native flush"
            chart.styleNote = "Keep the latest current-parent instruction"
            let parent = chart
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertEqual(calls, 1)
            XCTAssertEqual(received, parent)
            XCTAssertEqual(chart, addingLastMeasureInk(ink, to: parent))
            XCTAssertEqual(model.review.chartSnapshot, chart)
            XCTAssertTrue(model.selectedPageIndices.isEmpty)
            XCTAssertFalse(model.canDelete, "Flushing content cannot select a page on the user's behalf")

            var beforeOpening = parent
            XCTAssertNil(UnusedPagesReviewModel.prepareForReview(chart: &beforeOpening, coordinator: coordinator))
            XCTAssertEqual(beforeOpening, addingLastMeasureInk(ink, to: parent))
        }
    }

    func testBusyConfirmationConsumesTheAlertKeepsSelectionAndProtectsUndoUntilRechecked() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let coordinator = readyCoordinator()
            let model = readyModel(for: &chart, coordinator: coordinator)
            model.togglePageSelection(1)
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            coordinator.preparer = { _ in .blocked(.pendingInk) }
            XCTAssertFalse(model.confirmDeletion(in: &chart))
            XCTAssertNil(model.pendingConfirmation)
            XCTAssertEqual(model.selectedPageIndices, Set([1]))
            XCTAssertEqual(chart, original)
            coordinator.preparer = { .ready($0) }
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            XCTAssertTrue(model.confirmDeletion(in: &chart))
            let afterDeletion = chart
            coordinator.preparer = { _ in .blocked(.activeInput) }
            XCTAssertFalse(model.undoDelete(in: &chart))
            XCTAssertEqual(chart, afterDeletion)
            XCTAssertNotNil(model.undo)
            XCTAssertFalse(model.canUndo)
            coordinator.preparer = { .ready($0) }
            XCTAssertTrue(model.checkCanvas(in: &chart))
            XCTAssertTrue(model.canUndo)
            XCTAssertTrue(model.undoDelete(in: &chart))
            assertRestored(chart, equals: original, after: afterDeletion.updatedAt)
        }
    }

    func testNewInkRejectsCapturedConfirmationAndUndoRatherThanOverwritingCurrentContent() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let coordinator = readyCoordinator()
            let model = readyModel(for: &chart, coordinator: coordinator)
            model.togglePageSelection(2)
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            chart.title = "Parent edit while confirmation was open"
            let currentParent = chart
            let ink = sourceInk()
            var received: Chart?
            coordinator.preparer = { latest in
                received = latest
                return .ready(self.addingLastMeasureInk(ink, to: latest))
            }
            XCTAssertFalse(model.confirmDeletion(in: &chart))
            XCTAssertEqual(received, currentParent)
            XCTAssertEqual(chart, addingLastMeasureInk(ink, to: currentParent))
            XCTAssertEqual(model.review.pages.count, 3)
            XCTAssertTrue(model.selectedPageIndices.isEmpty)
            XCTAssertNil(model.pendingConfirmation)

            var undoChart = try fixture(style: style)
            let undoCoordinator = readyCoordinator()
            let undoModel = readyModel(for: &undoChart, coordinator: undoCoordinator)
            undoModel.togglePageSelection(2)
            XCTAssertTrue(undoModel.requestDeletionConfirmation(from: &undoChart))
            XCTAssertTrue(undoModel.confirmDeletion(in: &undoChart))
            let afterDeletion = undoChart
            undoCoordinator.preparer = { .ready(self.addingLastMeasureInk(ink, to: $0)) }
            XCTAssertFalse(undoModel.undoDelete(in: &undoChart))
            XCTAssertEqual(undoChart, addingLastMeasureInk(ink, to: afterDeletion))
            XCTAssertEqual(undoModel.review.chartSnapshot, undoChart)
            XCTAssertFalse(undoModel.canUndo)
        }
    }

    func testPendingManualPreviewBlocksRequestConfirmationAndUndoWithoutClearingChartData() throws {
        for style in styles {
            var chart = try fixture(style: style)
            let original = chart
            let model = readyModel(for: &chart)
            model.togglePageSelection(0)
            model.updateDeletionBlockReason(blockedReason)
            XCTAssertFalse(model.canDelete)
            XCTAssertFalse(model.requestDeletionConfirmation(from: &chart))
            XCTAssertEqual(chart, original)
            model.updateDeletionBlockReason(nil)
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            model.updateDeletionBlockReason(blockedReason)
            XCTAssertFalse(model.confirmDeletion(in: &chart))
            XCTAssertEqual(chart, original)
            model.updateDeletionBlockReason(nil)
            XCTAssertTrue(model.requestDeletionConfirmation(from: &chart))
            XCTAssertTrue(model.confirmDeletion(in: &chart))
            let afterDeletion = chart
            model.updateDeletionBlockReason(blockedReason)
            XCTAssertFalse(model.undoDelete(in: &chart))
            XCTAssertEqual(chart, afterDeletion)
            XCTAssertNotNil(model.undo)
            model.updateDeletionBlockReason(nil)
            XCTAssertTrue(model.undoDelete(in: &chart))
            assertRestored(chart, equals: original, after: afterDeletion.updatedAt)
        }
    }

    func testNativePageButtonsSelectPopulatedFirstPageAndCloseKeepsChartAtNarrowAndAccessibilitySizes() async throws {
        for style in styles {
            for (width, textSize) in [(CGFloat(420), DynamicTypeSize.large), (340, .accessibility3)] {
                let original = try fixture(style: style)
                let probe = UnusedPagesTestProbe(chart: original)
                let mounted = try await mount(probe, width: width, textSize: textSize)
                let helper = try await node("unused-pages-guidance", in: mounted.window)
                let summary = try await node("unused-pages-summary", in: mounted.window)
                let count = try await node("unused-pages-page-count", in: mounted.window)
                let close = try await find(in: mounted.window, description: "unused-pages-cancel button") {
                    $0.identifier == "unused-pages-cancel" && $0.isButton
                }
                let delete = try await node("unused-pages-delete", in: mounted.window)
                let page = try await node("unused-pages-page-1", in: mounted.window)
                for control in [helper, summary, count, close, delete, page] { assertVisible(control, in: mounted.window) }
                XCTAssertEqual(summary.element.accessibilityLabel, "No pages selected.")
                XCTAssertEqual(count.element.accessibilityLabel, "3 pages")
                XCTAssertFalse(delete.isEnabled)
                let button = try XCTUnwrap(page.element as? UIButton,
                    "The painted page itself must be the actual native selection control")
                XCTAssertTrue(button.isEnabled)
                XCTAssertEqual(button.accessibilityLabel, "Page 1")
                XCTAssertEqual(button.accessibilityValue, "Not selected")
                XCTAssertFalse(button.isSelected)
                XCTAssertFalse(button.accessibilityTraits.contains(.selected))
                XCTAssertLessThanOrEqual(helper.frame(in: mounted.window).maxY, page.frame(in: mounted.window).minY + 1)
                XCTAssertLessThanOrEqual(page.frame(in: mounted.window).maxY, delete.frame(in: mounted.window).minY + 1)
                button.sendActions(for: .touchUpInside)
                try await wait(mounted.window) {
                    button.accessibilityValue == "Selected" && button.accessibilityTraits.contains(.selected)
                }
                let selectedSummary = try await node("unused-pages-summary", in: mounted.window)
                let enabledDelete = try await node("unused-pages-delete", in: mounted.window)
                XCTAssertEqual(selectedSummary.element.accessibilityLabel, "1 page selected.")
                XCTAssertTrue(enabledDelete.isEnabled)
                XCTAssertTrue(button.isSelected)
                for control in [helper, selectedSummary, count, close, enabledDelete] {
                    XCTAssertLessThanOrEqual(control.frame(in: mounted.window).maxX, width + 1)
                }
                XCTAssertEqual(probe.chart, original)
                XCTAssertEqual(probe.changeCount, 0)
                button.sendActions(for: .touchUpInside)
                try await wait(mounted.window) { button.accessibilityValue == "Not selected" }
                XCTAssertFalse(button.isSelected)
                let deselectedSummary = try await node("unused-pages-summary", in: mounted.window)
                let disabledDelete = try await node("unused-pages-delete", in: mounted.window)
                XCTAssertEqual(deselectedSummary.element.accessibilityLabel, "No pages selected.")
                XCTAssertFalse(disabledDelete.isEnabled)
                button.sendActions(for: .touchUpInside)
                try await wait(mounted.window) { button.accessibilityValue == "Selected" }
                XCTAssertTrue(button.isSelected)
                XCTAssertEqual(probe.chart, original)
                attach(mounted.window, name: "Select populated first page \(style.rawValue) \(Int(width)) \(textSize)")
                try activate(close)
                try await wait(mounted.window) { !probe.showingReview && mounted.host.presentedViewController == nil }
                try assertReviewDismissed(in: mounted.window, host: mounted.host)
                XCTAssertEqual(probe.chart, original)
                XCTAssertEqual(probe.changeCount, 0)
                await mounted.close()
            }
        }
    }

    func testNativePendingPreviewAndCanvasRetryKeepSelectionAndInkUntilConfirmation() async throws {
        for style in styles {
            let original = try fixture(style: style)
            let probe = UnusedPagesTestProbe(chart: original, deletionBlockReason: blockedReason)
            let mounted = try await mount(probe, width: 340, textSize: .accessibility3)
            let page = try await node("unused-pages-page-1", in: mounted.window)
            let button = try XCTUnwrap(page.element as? UIButton)
            button.sendActions(for: .touchUpInside)
            try await wait(mounted.window) { button.accessibilityValue == "Selected" }
            let blockedDelete = try await node("unused-pages-delete", in: mounted.window)
            XCTAssertFalse(blockedDelete.isEnabled)
            let reason = try await node(label: blockedReason, in: mounted.window)
            assertVisible(reason, in: mounted.window)
            probe.deletionBlockReason = nil
            try await wait(mounted.window) {
                (try? NativeAccessibilityLookup.nodes(in: mounted.window).contains {
                    $0.identifier == "unused-pages-delete" && $0.isEnabled
                }) == true
            }
            probe.canvasCoordinator.preparer = { _ in .blocked(.pendingInk) }
            try activate(try await node("unused-pages-delete", in: mounted.window))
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
            XCTAssertEqual(button.accessibilityValue, "Selected")
            XCTAssertEqual(probe.chart, original)
            XCTAssertEqual(probe.changeCount, 0)
            let close = try await find(in: mounted.window, description: "unused-pages-cancel button") {
                $0.identifier == "unused-pages-cancel" && $0.isButton
            }
            try activate(close)
            try await wait(mounted.window) { !probe.showingReview && mounted.host.presentedViewController == nil }
            XCTAssertEqual(probe.chart, original)
            await mounted.close()
        }
    }

    func testHowToExplainsPageSelectionAllContentsConfirmationUndoAndClosing() throws {
        let paragraphs = IChartHelpArticleSection.sections(for: .howTo).flatMap { [$0.body] + $0.bullets }
        let guidance = try XCTUnwrap(paragraphs.first { $0.contains("Delete Pages") })
        XCTAssertTrue(guidance.localizedCaseInsensitiveContains("select"))
        XCTAssertTrue(guidance.localizedCaseInsensitiveContains("confirm"))
        for word in ["music", "text", "handwriting"] {
            XCTAssertTrue(guidance.localizedCaseInsensitiveContains(word))
        }
        XCTAssertTrue(guidance.contains("Undo Delete Pages"))
        XCTAssertTrue(guidance.contains("Close"))
        XCTAssertFalse(guidance.contains("Delete Unused Pages"))
    }

    private func sourceIDs(on indices: Set<Int>, in layout: LeadSheetPageLayout) -> Set<UUID> {
        Set(layout.pages.filter { indices.contains($0.index) }.flatMap { page in
            layout.systems.filter { page.systemIDs.contains($0.id) }.flatMap(\.measures).compactMap(\.sourceMeasureID)
        })
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }

    private func assertRestored(_ actual: Chart, equals before: Chart, after clock: Date,
        file: StaticString = #filePath, line: UInt = #line) {
        var expected = before
        expected.updatedAt = actual.updatedAt
        XCTAssertGreaterThanOrEqual(actual.updatedAt, clock, file: file, line: line)
        XCTAssertNotEqual(actual.updatedAt, before.updatedAt, file: file, line: line)
        XCTAssertEqual(actual, expected, file: file, line: line)
    }

    private func assertReviewDismissed(in window: UIWindow, host: UIViewController) throws {
        XCTAssertNil(host.presentedViewController)
        let remaining = try NativeAccessibilityLookup.nodes(in: window).filter {
            $0.identifier == "unused-pages-delete" || $0.identifier == "unused-pages-cancel"
        }
        XCTAssertTrue(remaining.isEmpty)
    }

    private func readyCoordinator() -> UnusedPageCanvasCoordinator {
        let coordinator = UnusedPageCanvasCoordinator()
        coordinator.preparer = { .ready($0) }
        return coordinator
    }

    private func readyModel(for chart: inout Chart, coordinator: UnusedPageCanvasCoordinator? = nil) -> UnusedPagesReviewModel {
        let model = UnusedPagesReviewModel(chart: chart, canvasCoordinator: coordinator ?? readyCoordinator())
        XCTAssertTrue(model.checkCanvas(in: &chart))
        return model
    }

    private func addingLastMeasureInk(_ ink: Data, to source: Chart) -> Chart {
        var chart = source
        let system = chart.systems.count - 1
        let measure = chart.systems[system].measures.count - 1
        chart.systems[system].measures[measure].handwrittenRhythmicNotationData = ink
        chart.systems[system].measures[measure].handwrittenRhythmicNotationCoordinateSpace =
            PersistentInkCoordinateSpace(width: 80, height: 80)
        return chart
    }

    private func fixture(style: ChartLayoutStyle, addedPages: Int = 2) throws -> Chart {
        var chart = Chart.blank(title: "Selected page deletion fixture", measureCount: 1, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        chart.documentKey = .cMajor
        chart.sourcePDFLibraryItemID = UUID()
        chart.styleNote = "Preserve document metadata and surviving sources"
        var starts = [try XCTUnwrap(chart.measures.first?.id)]
        for _ in 0..<addedPages { starts.append(try XCTUnwrap(chart.appendPage())) }
        let symbols = ["C7", "Dm7", "G7"]
        for (page, id) in starts.enumerated() {
            let location = try XCTUnwrap(chart.measureLocation(id: id))
            chart.systems[location.systemIndex].measures[location.measureIndex].authoringState = .committed
            chart.systems[location.systemIndex].measures[location.measureIndex].chordEvents = [ChordEvent(id: UUID(),
                symbol: try ChordSymbolParser.parse(symbols[page % symbols.count]), spellingIntent: .explicit,
                startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
                duration: .whole, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
                rawInput: symbols[page % symbols.count], sourceInkData: sourceInk())]
            _ = try XCTUnwrap(chart.addCueText("Page \(page + 1) synthetic cue", anchorMeasureID: id, position: .below))
        }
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
        try await wait(window) {
            guard host.hasAppeared, window.isKeyWindow,
                  let presented = host.presentedViewController,
                  presented.viewIfLoaded?.window === window else { return false }
            // AX/model frames can exist while the cover is still sliding in.
            // Await the actual cover and nested navigation transitions first.
            func isSettled(_ controller: UIViewController) -> Bool {
                guard !controller.isBeingPresented, !controller.isBeingDismissed,
                      controller.transitionCoordinator == nil else { return false }
                guard controller.children.allSatisfy({ isSettled($0) }) else { return false }
                return controller.presentedViewController.map { isSettled($0) } ?? true
            }
            return isSettled(host)
        }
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
