import CoreGraphics
import Foundation
import XCTest
@testable import iChart

final class ChartPageDeletionTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testFirstInteriorAndNoncontiguousPopulatedPagesAreSelectableAndDeleteExactlyTheirSourceMeasures() throws {
        for style in styles {
            for paper in [false, true] {
                for selected in [Set([0]), Set([1]), Set([0, 2]), Set([1, 2])] {
                    var chart = try fixture(style, pages: 4, paper: paper)
                    for id in chart.measures.map(\.id) {
                        XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Bbmaj7(#11)/D"),
                            rawInput: "Bbmaj7(#11)/D", to: id, atFraction: 0.5,
                            sourceInkData: Data("synthetic event source".utf8)))
                    }
                    chart.sourcePDFLibraryItemID = UUID()
                    let original = chart
                    let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
                    XCTAssertNil(review.reasonText)
                    XCTAssertEqual(review.pages.count, 4, "\(style) paper=\(paper)")
                    XCTAssertTrue(review.pages.allSatisfy(\.canSelect))
                    let removed = sourceIDs(in: selected, layout: review.pageLayout)
                    let expected = original.measures.filter { !removed.contains($0.id) }
                    let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: selected)
                    let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "missing plan")
                    XCTAssertEqual(chart, original, "Review and confirmation preparation are read-only")
                    XCTAssertEqual(plan.removedMeasureIDs, removed)
                    XCTAssertEqual(plan.selectedPageIndices, selected)
                    XCTAssertTrue(plan.confirmationText.contains("measures and items attached to those measures"))
                    XCTAssertTrue(plan.confirmationText.contains("Page ink on the selected"))
                    XCTAssertTrue(plan.confirmationText.contains("handwritten header are kept"))
                    let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
                    XCTAssertEqual(chart.measures.map(\.id), expected.map(\.id))
                    XCTAssertEqual(Set(chart.measures.map(\.id)).count, expected.count)
                    XCTAssertEqual(chart.measures.map(\.chordEvents), expected.map(\.chordEvents))
                    XCTAssertEqual(chart.measures.map(\.pitchedNoteEvents), expected.map(\.pitchedNoteEvents))
                    XCTAssertEqual(chart.measures.map(\.rhythmMap), expected.map(\.rhythmMap))
                    XCTAssertEqual(chart.title, original.title)
                    XCTAssertEqual(chart.createdAt, original.createdAt)
                    XCTAssertEqual(chart.sourcePDFLibraryItemID, original.sourcePDFLibraryItemID)
                    let after = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
                    XCTAssertNil(after.reasonText)
                    XCTAssertEqual(after.pages.count, plan.resultingPageCount)
                    XCTAssertGreaterThanOrEqual(after.pages.count, 1)
                    XCTAssertEqual(try reopened(chart), chart)
                    XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &chart, undo: undo))
                    chart.updatedAt = original.updatedAt
                    XCTAssertEqual(chart, original, "Undo restores the entire batch, including original row/page intent")
                }
            }
        }
    }

    func testRetainedPageGroupsStaySeparatedAndSurvivingRowsKeepOrder() throws {
        for style in styles {
            var chart = try fixture(style, pages: 4)
            let before = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let keptPages = [0, 2, 3]
            let expectedGroups = keptPages.map { sourceIDs(in: [$0], layout: before.pageLayout) }
            let plan = try XCTUnwrap(ChartPageDeletionPolicy.plan(for: chart, review: before,
                selectedPageIndices: [1]).plan)
            XCTAssertNotNil(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            let after = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            XCTAssertEqual(after.pages.count, 3)
            for (page, expected) in zip(after.pages, expectedGroups) {
                XCTAssertEqual(sourceIDs(in: [page.index], layout: after.pageLayout), expected)
            }
            XCTAssertEqual(chart.systems.filter(\.startsNewPage).count, 2)
        }
    }

    func testFirstPageDeletionCarriesThePreviousEffectiveKeyAndMeterIntoTheNewHeader() throws {
        for style in styles {
            var chart = try fixture(style, pages: 3)
            let initial = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let second = try XCTUnwrap(orderedIDs(in: [1], layout: initial.pageLayout).first)
            let third = try XCTUnwrap(orderedIDs(in: [2], layout: initial.pageLayout).first)
            chart.keyChanges = [KeyChange(measureID: second, key: .eFlatMajor),
                KeyChange(measureID: third, key: .gMajor)]
            setMeter(.init(numerator: 3, denominator: 4), startingAt: second, chart: &chart)
            setMeter(.init(numerator: 5, denominator: 8), startingAt: third, chart: &chart)
            let original = chart
            let expectedKeys = Chart.effectiveKeysByMeasureID(in: chart.systems,
                documentKey: chart.documentKey, keyChanges: chart.keyChanges)
            let expectedMeters = Dictionary(uniqueKeysWithValues: chart.measures.map {
                ($0.id, $0.resolvedMeter(defaultMeter: chart.defaultMeter))
            })
            let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [0])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "missing plan")
            XCTAssertNotNil(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            XCTAssertEqual(chart.measures.first?.id, second)
            XCTAssertEqual(chart.documentKey, .eFlatMajor)
            XCTAssertEqual(chart.defaultMeter, Meter(numerator: 3, denominator: 4))
            assertContexts(chart, keys: expectedKeys, meters: expectedMeters)
            XCTAssertEqual(chart.title, original.title)
            XCTAssertEqual(chart.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(chart.pageHandwrittenHeaderCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testDeletingTheModulationPagePreservesItsContinuingKeyAndMeterForLaterMusic() throws {
        for style in styles {
            var chart = try fixture(style, pages: 4)
            let initial = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let second = try XCTUnwrap(orderedIDs(in: [1], layout: initial.pageLayout).first)
            let third = try XCTUnwrap(orderedIDs(in: [2], layout: initial.pageLayout).first)
            chart.keyChanges = [KeyChange(measureID: second, key: .aMajor)]
            setMeter(.init(numerator: 7, denominator: 8), startingAt: second, chart: &chart)
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Db7/F"), rawInput: "Db7/F",
                to: third, atFraction: 0.5))
            let retainedEvent = try XCTUnwrap(chart.measure(id: third)?.chordEvents.first)
            let oldKeys = Chart.effectiveKeysByMeasureID(in: chart.systems,
                documentKey: chart.documentKey, keyChanges: chart.keyChanges)
            let oldMeters = Dictionary(uniqueKeysWithValues: chart.measures.map {
                ($0.id, $0.resolvedMeter(defaultMeter: chart.defaultMeter))
            })
            let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "missing plan")
            XCTAssertNotNil(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            assertContexts(chart, keys: oldKeys, meters: oldMeters)
            XCTAssertEqual(chart.documentKey, .cMajor)
            XCTAssertEqual(chart.defaultMeter, Meter(numerator: 4, denominator: 4))
            XCTAssertEqual(chart.keyChanges.first?.measureID, third)
            XCTAssertEqual(chart.keyChanges.first?.key, .aMajor)
            XCTAssertEqual(chart.measure(id: third)?.chordEvents.first, retainedEvent,
                "Moving context cannot transpose, respell or retime a retained chord")
            let previous = try XCTUnwrap(chart.measures.last { $0.index < (chart.measure(id: third)?.index ?? 0) })
            XCTAssertTrue(chart.timeSignatureChanges.contains { $0.afterMeasureID == previous.id
                && $0.meter == Meter(numerator: 7, denominator: 8) })
        }
    }

    func testAnnotationRangesLinksAndMeasureReferencesAreReanchoredWithoutDanglingIDs() throws {
        for style in styles {
            var chart = try fixture(style, pages: 3)
            let layout = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize).pageLayout
            let firstPage = orderedIDs(in: [0], layout: layout)
            let middlePage = orderedIDs(in: [1], layout: layout)
            let lastPage = orderedIDs(in: [2], layout: layout)
            let start = try XCTUnwrap(firstPage.first), end = try XCTUnwrap(lastPage.last)
            let removed = try XCTUnwrap(middlePage.first), retained = try XCTUnwrap(lastPage.first)
            let deletedCue = try XCTUnwrap(chart.addCueText("Deleted page text", anchorMeasureID: removed))
            let retainedCue = try XCTUnwrap(chart.addCueText("Retained page text", anchorMeasureID: retained))
            let spanning = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: start, endMeasureID: end))
            let removedMarker = UUID(), linkedMarker = UUID(), ending = UUID()
            chart.roadmapObjects.append(RoadmapObject(id: removedMarker, type: .codaMarker,
                startMeasureID: removed, endMeasureID: nil, anchorSystemID: nil,
                placement: .snappedTop, displayText: nil, count: nil, linkedTargetID: nil, rawInput: nil))
            chart.roadmapObjects.append(RoadmapObject(id: linkedMarker, type: .toCoda,
                startMeasureID: retained, endMeasureID: nil, anchorSystemID: nil,
                placement: .snappedTop, displayText: nil, count: nil, linkedTargetID: removedMarker, rawInput: nil))
            chart.roadmapObjects.append(RoadmapObject(id: ending, type: .ending1,
                startMeasureID: removed, endMeasureID: end, anchorSystemID: nil,
                placement: .snappedTop, displayText: "On cue", count: nil, linkedTargetID: nil, rawInput: nil))
            let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "missing plan")
            XCTAssertNotNil(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            XCTAssertFalse(chart.cueTexts.contains { $0.id == deletedCue })
            XCTAssertTrue(chart.cueTexts.contains { $0.id == retainedCue })
            XCTAssertFalse(chart.roadmapObjects.contains { $0.id == removedMarker })
            XCTAssertNil(chart.roadmapObjects.first { $0.id == linkedMarker }?.linkedTargetID)
            let repeatObject = try XCTUnwrap(chart.roadmapObjects.first { $0.id == spanning })
            XCTAssertEqual(repeatObject.startMeasureID, start)
            XCTAssertEqual(repeatObject.endMeasureID, end)
            XCTAssertEqual(chart.roadmapObjects.first { $0.id == ending }?.startMeasureID, retained)
            let cueIDs = Set(chart.cueTexts.map(\.id)), roadIDs = Set(chart.roadmapObjects.map(\.id))
            let owners = Dictionary(uniqueKeysWithValues: chart.systems.flatMap { row in row.measures.map { ($0.id, row.id) } })
            for measure in chart.measures {
                XCTAssertTrue(Set(measure.cueTextIDs).isSubset(of: cueIDs))
                XCTAssertTrue(Set(measure.roadmapObjectIDs).isSubset(of: roadIDs))
            }
            for object in chart.roadmapObjects {
                XCTAssertEqual(object.anchorSystemID, owners[object.startMeasureID])
            }
            XCTAssertNil(ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize).reasonText)
        }
    }

    func testOrdinaryClampedAndOversizedCrossPageCuesFollowTheirMeasureOwnership() throws {
        for style in styles {
            var chart = try fixture(style, pages: 3)
            let id = try XCTUnwrap(chart.measures.first?.id)
            let cueID = try XCTUnwrap(chart.addCueText("Ordinary retained cue", anchorMeasureID: id))
            var review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let ordinary = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1])
            XCTAssertNotNil(ordinary.plan, ordinary.reasonText ?? "ordinary cue must work")
            let cueIndex = try XCTUnwrap(chart.cueTexts.firstIndex { $0.id == cueID })
            chart.cueTexts[cueIndex].manualVerticalOffset = 1_100
            chart.cueTexts[cueIndex].verticalOffset = CueText.clampedVerticalOffset(1_100)
            review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let ownerRow = try XCTUnwrap(review.pageLayout.systems.first { $0.measures.contains { $0.sourceMeasureID == id } })
            let ownerPage = try XCTUnwrap(review.pageLayout.pages.first { $0.systemIDs.contains(ownerRow.id) })
            let clampedCue = try XCTUnwrap(ownerRow.measures.flatMap(\.cueTextLayouts).first { $0.id == cueID })
            XCTAssertTrue(ownerPage.frame.contains(clampedCue.frame),
                "The existing cue layout clamps a large authored offset onto its actual owning paper")
            let clamped = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1])
            XCTAssertNotNil(clamped.plan, clamped.reasonText ?? "paper-clamped cue must remain usable")
            // The saved cue remains attached to its retained source measure,
            // even when its painted box is taller than a physical page.
            chart.cueTexts[cueIndex].text = Array(repeating: "Cross-page saved annotation", count: 120).joined(separator: "\n")
            let original = chart
            review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let oversized = try XCTUnwrap(review.pageLayout.systems.flatMap(\.measures)
                .flatMap(\.cueTextLayouts).first { $0.id == cueID })
            XCTAssertGreaterThan(oversized.frame.height, ownerPage.frame.height)
            let displaced = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1])
            let plan = try XCTUnwrap(displaced.plan, displaced.reasonText ?? "Oversized retained cue must not block deletion")
            XCTAssertEqual(chart, original, "Planning does not mutate the retained annotation")
            let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            XCTAssertEqual(chart.cueTexts, original.cueTexts, "Unselected-measure cue bytes and offsets remain exact")
            XCTAssertEqual(try reopened(chart), chart)
            XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &chart, undo: undo))
            chart.updatedAt = original.updatedAt
            XCTAssertEqual(chart, original)
        }
    }

    func testRetiredLegacySymbolsDoNotBlockDeletionAndUndoKeepsTheirOpaqueArchives() throws {
        for style in styles {
            var chart = try fixture(style, pages: 3)
            let initial = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let retainedID = try XCTUnwrap(orderedIDs(in: [0], layout: initial.pageLayout).first)
            let removedID = try XCTUnwrap(orderedIDs(in: [1], layout: initial.pageLayout).first)
            chart.systems[0].paperTrailingInset = 25
            let retained = FreehandSymbol(id: UUID(), anchorMeasureID: retainedID, lane: .aboveMeasure,
                normalizedFrame: .init(x: 0.1, y: 0.2, width: 0.3, height: 0.1),
                drawingData: Data([3, 5, 7]), zIndex: 2)
            var removed = retained
            removed.id = UUID(); removed.anchorMeasureID = removedID
            chart.freehandSymbols = [retained, removed]
            let original = chart
            let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "Legacy marks must not veto selected pages")
            let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            XCTAssertEqual(chart.freehandSymbols, [retained])
            XCTAssertEqual(chart.systems.first?.paperTrailingInset, 25)
            // The existing decoder intentionally retires this obsolete
            // feature. This transaction preserves its opaque archives until
            // that pre-existing decode boundary; do not resurrect the format.
            var decodedExpected = chart
            decodedExpected.freehandSymbols = []
            XCTAssertEqual(try reopened(chart), decodedExpected)
            XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &chart, undo: undo))
            chart.updatedAt = original.updatedAt
            XCTAssertEqual(chart, original)
        }
    }

    func testNoSelectionAllPagesStalePlanAndStaleUndoNeverMutate() throws {
        for style in styles {
            var chart = try fixture(style, pages: 3)
            let before = chart
            let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            for selected in [Set<Int>(), Set([0, 1, 2]), Set([-1]), Set([99])] {
                let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: selected)
                XCTAssertNil(assessment.plan)
                XCTAssertFalse(try XCTUnwrap(assessment.reasonText).isEmpty)
                XCTAssertEqual(chart, before)
            }
            let plan = try XCTUnwrap(ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1]).plan)
            chart.title += " changed"
            let changed = chart
            XCTAssertNil(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            XCTAssertNil(ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [1]).plan)
            XCTAssertEqual(chart, changed)
            chart = before
            let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            chart.title += " subsequent edit"
            let subsequent = chart
            XCTAssertFalse(ChartPageDeletionPolicy.undo(in: &chart, undo: undo))
            XCTAssertEqual(chart, subsequent)
        }
    }

    func testMalformedSourceOwnershipAndOrphanReferencesFailBeforeLayout() throws {
        for style in styles {
            let valid = try fixture(style, pages: 2)
            var duplicate = valid
            duplicate.systems[0].measures.append(duplicate.systems[0].measures[0])
            var duplicateSystem = valid
            duplicateSystem.systems.append(duplicateSystem.systems[0])
            var orphan = valid
            orphan.systems[0].measures[0].cueTextIDs = [UUID()]
            var reverseRange = valid
            reverseRange.roadmapObjects.append(RoadmapObject(id: UUID(), type: .repeatSpan,
                startMeasureID: try XCTUnwrap(valid.measures.last?.id),
                endMeasureID: try XCTUnwrap(valid.measures.first?.id), anchorSystemID: nil,
                placement: .snappedTop, displayText: nil, count: nil, linkedTargetID: nil, rawInput: nil))
            for chart in [duplicate, duplicateSystem, orphan, reverseRange] {
                let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
                XCTAssertNotNil(review.reasonText)
                XCTAssertTrue(review.pages.isEmpty)
                XCTAssertNil(ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [0]).plan)
            }
        }
    }

    func testPaperRowsKeepMechanicalRowOwnershipAfterDeletionAndAnotherBarline() throws {
        for style in styles {
            for selected in [Set([0]), Set([1])] {
                var chart = try fixture(style, pages: 3, paper: true)
                let before = chart
                let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
                let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: selected)
                let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "missing plan")
                XCTAssertNotNil(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
                let retained = chart.measures.map(\.id)
                for (rowIndex, row) in chart.systems.enumerated() {
                    for measure in row.measures {
                        XCTAssertEqual(measure.paperLayout?.rowIndex, rowIndex)
                        let old = try XCTUnwrap(before.measure(id: measure.id)?.paperLayout)
                        XCTAssertEqual(measure.paperLayout?.startFraction, old.startFraction)
                        XCTAssertEqual(measure.paperLayout?.endFraction, old.endFraction)
                        XCTAssertEqual(measure.paperLayout?.preservesLeadingGap, old.preservesLeadingGap)
                    }
                }
                XCTAssertEqual(chart.measures.map(\.index), Array(1...chart.measures.count))
                // Use the real paper-editing route, which resolves membership
                // through paperLayout.rowIndex rather than only drawing frames.
                XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.5, kind: .single))
                for (rowIndex, row) in chart.systems.enumerated() {
                    XCTAssertTrue(row.measures.allSatisfy { $0.paperLayout?.rowIndex == rowIndex })
                }
                XCTAssertTrue(Set(retained).isSubset(of: Set(chart.measures.map(\.id))))
                let after = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
                XCTAssertNil(after.reasonText)
                XCTAssertLessThanOrEqual(after.pages.count, plan.resultingPageCount)
                XCTAssertEqual(try reopened(chart), chart)
            }
        }
    }

    func testBatchDeletionAndUndoSurviveActualRepositorySaveAndReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            var chart = try fixture(style, pages: 4)
            let original = chart
            let review = ChartPageDeletionPolicy.review(for: chart, pageSize: pageSize)
            let assessment = ChartPageDeletionPolicy.plan(for: chart, review: review, selectedPageIndices: [0, 2])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "missing plan")
            let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &chart, plan: plan))
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id, entitlements: .free))
            chart = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
            XCTAssertEqual(chart, undo.expectedAfter)
            XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &chart, undo: undo))
            var expected = original
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected)
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id, entitlements: .free))
            XCTAssertEqual(try repository.loadSnapshot()?.charts.first, chart)
        }
    }

    private func fixture(_ style: ChartLayoutStyle, pages: Int, paper: Bool = false) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic selected pages", measureCount: 4, layoutStyle: style)
        if paper { XCTAssertTrue(chart.initializePaperWritingRows(count: 2)) }
        for _ in 1..<pages { XCTAssertNotNil(chart.appendPage()) }
        chart.createdAt = Date(timeIntervalSinceReferenceDate: 73)
        chart.updatedAt = chart.createdAt
        return chart
    }

    private func setMeter(_ meter: Meter, startingAt id: UUID, chart: inout Chart) {
        var active = false
        var previous: UUID?
        for row in chart.systems.indices {
            for cell in chart.systems[row].measures.indices {
                let measureID = chart.systems[row].measures[cell].id
                if measureID == id {
                    active = true
                    if let previous { chart.timeSignatureChanges.append(TimeSignatureChange(
                        id: UUID(), afterMeasureID: previous, meter: meter)) }
                }
                if active { chart.systems[row].measures[cell].meterOverride = meter }
                previous = measureID
            }
        }
    }

    private func sourceIDs(in pages: Set<Int>, layout: LeadSheetPageLayout) -> Set<UUID> {
        Set(orderedIDs(in: pages, layout: layout))
    }

    private func orderedIDs(in pages: Set<Int>, layout: LeadSheetPageLayout) -> [UUID] {
        let rows = Dictionary(uniqueKeysWithValues: layout.systems.map { ($0.id, $0) })
        return layout.pages.filter { pages.contains($0.index) }.flatMap { page in
            page.systemIDs.flatMap { rows[$0]?.measures.compactMap(\.sourceMeasureID) ?? [] }
        }
    }

    private func assertContexts(_ chart: Chart, keys: [UUID: DocumentKey], meters: [UUID: Meter],
        file: StaticString = #filePath, line: UInt = #line) {
        let actual = Chart.effectiveKeysByMeasureID(in: chart.systems,
            documentKey: chart.documentKey, keyChanges: chart.keyChanges)
        for measure in chart.measures {
            XCTAssertEqual(actual[measure.id], keys[measure.id], file: file, line: line)
            XCTAssertEqual(measure.resolvedMeter(defaultMeter: chart.defaultMeter), meters[measure.id], file: file, line: line)
        }
    }

    private func reopened(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }
}

import CoreGraphics
import Foundation
import XCTest
@testable import iChart

/// Independent finite-edge arrangement oracle. Each elementary rectangle is
/// proved covered by exactly one complete emitted interval, with ownership from
/// the first original claim that encloses it. No geometry Boolean operations,
/// point sampling, summed area, rounding or numeric tolerance are used.
extension ChartPageDeletionTests {
    private typealias SourceCellTestRect = ChartPageInkDeletion.SourceRect
    private typealias SourceCellTestCell = ChartPageInkDeletion.SourceCell

    func testSourceCellsFractionalSharedEdgesPreserveANextUpWideOwnershipAndRemainderStrip() throws {
        let domain = try sourceCellRect(171.25, 181.625, 1_142.125, 1_148.875)
        let edge: CGFloat = 175.3
        let next = edge.nextUp
        let splitY: CGFloat = 1_145.1
        XCTAssertLessThan(edge, next)
        let claims = [
            try sourceCellRect(domain.x0, edge, domain.y0, domain.y1),
            try sourceCellRect(next, domain.x1, domain.y0, domain.y1),
            try sourceCellRect(edge, next, domain.y0, splitY)
        ]
        let cells = ChartPageInkDeletion.sourceCells(in: domain, claims: claims)
        try sourceCellAssertExactEdgeGrid(domain: domain, claims: claims, cells: cells)
        XCTAssertTrue(cells.contains {
            $0.claimIndex == 2 && $0.bounds.x0 == edge && $0.bounds.x1 == next
                && $0.bounds.y0 == domain.y0 && $0.bounds.y1 == splitY
        }, "A positive interval only one representable value wide remains owned")
        XCTAssertTrue(cells.contains {
            $0.claimIndex == nil && $0.bounds.x0 == edge && $0.bounds.x1 == next
                && $0.bounds.y0 == splitY && $0.bounds.y1 == domain.y1
        }, "The adjoining one-nextUp-wide paper remainder cannot be rounded away")
    }

    func testSourceCellsClippedOutsideTouchingAndOverlappingClaimsRespectFirstOwnerInBothOrders() throws {
        let domain = try sourceCellRect(-3.25, 9.75, -4.5, 7.125)
        let claims = [
            try sourceCellRect(-100, -4, -100, 100),                    // Entirely outside.
            try sourceCellRect(-10, 4, -10, 1.5),                     // Clips against two domain sides.
            try sourceCellRect(0, 15, -2, 15),                        // Overlaps the earlier owner.
            try sourceCellRect(4, 8, 1.5, domain.y1),                 // Already claimed by owner 2.
            try sourceCellRect(domain.x1, 10, domain.y0, domain.y1),  // Edge contact only.
            try sourceCellRect(domain.x0, domain.x1, domain.y1, 8)    // Edge contact only.
        ]
        let cells = ChartPageInkDeletion.sourceCells(in: domain, claims: claims)
        try sourceCellAssertExactEdgeGrid(domain: domain, claims: claims, cells: cells)
        XCTAssertTrue(cells.contains { $0.claimIndex == 1 })
        XCTAssertTrue(cells.contains { $0.claimIndex == 2 })
        XCTAssertTrue(cells.contains { $0.claimIndex == nil })
        for skipped in [0, 3, 4, 5] {
            XCTAssertFalse(cells.contains { $0.claimIndex == skipped },
                "An outside, touching or fully shadowed claim emits no owned cell")
        }
        let reversed = Array(claims.reversed())
        let reverseCells = ChartPageInkDeletion.sourceCells(in: domain, claims: reversed)
        try sourceCellAssertExactEdgeGrid(domain: domain, claims: reversed, cells: reverseCells)
        XCTAssertTrue(reverseCells.contains { $0.claimIndex == 2 },
            "Reversing priority gives the formerly shadowed interior claim ownership")
    }

    func testSourceCellsInvalidEndpointsAndEmptyOrDuplicateFullClaimsHaveExactCoverage() throws {
        let invalid: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0, 0, 0, 1), (1, 0, 0, 1), (0, 1, 0, 0), (0, 1, 1, 0),
            (.nan, 1, 0, 1), (0, .nan, 0, 1), (0, 1, .nan, 1), (0, 1, 0, .nan),
            (-.infinity, 1, 0, 1), (0, .infinity, 0, 1),
            (0, 1, -.infinity, 1), (0, 1, 0, .infinity)
        ]
        for values in invalid {
            XCTAssertNil(SourceCellTestRect(x0: values.0, x1: values.1, y0: values.2, y1: values.3))
        }
        let domain = try sourceCellRect(-7.125, 2.375, -19.5, -0.125)
        let unclaimed = ChartPageInkDeletion.sourceCells(in: domain, claims: [])
        try sourceCellAssertExactEdgeGrid(domain: domain, claims: [], cells: unclaimed)
        XCTAssertEqual(unclaimed.count, 1)
        XCTAssertEqual(unclaimed.first?.bounds, domain)
        XCTAssertNil(try XCTUnwrap(unclaimed.first).claimIndex)
        let duplicateClaims = [domain, domain]
        let claimed = ChartPageInkDeletion.sourceCells(in: domain, claims: duplicateClaims)
        try sourceCellAssertExactEdgeGrid(domain: domain, claims: duplicateClaims, cells: claimed)
        XCTAssertEqual(claimed.count, 1)
        XCTAssertEqual(claimed.first?.bounds, domain)
        XCTAssertEqual(claimed.first?.claimIndex, 0)
    }

    private func sourceCellRect(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat,
        file: StaticString = #filePath, line: UInt = #line) throws -> SourceCellTestRect {
        try XCTUnwrap(SourceCellTestRect(x0: x0, x1: x1, y0: y0, y1: y1), file: file, line: line)
    }

    private func sourceCellAssertExactEdgeGrid(domain: SourceCellTestRect, claims: [SourceCellTestRect], cells: [SourceCellTestCell],
        file: StaticString = #filePath, line: UInt = #line) throws {
        var xEdges = [domain.x0, domain.x1]
        var yEdges = [domain.y0, domain.y1]
        // Clamp original claim edges individually to the domain. This never
        // calls the implementation's intersection or subtraction routines.
        for claim in claims {
            xEdges += [max(domain.x0, min(domain.x1, claim.x0)),
                max(domain.x0, min(domain.x1, claim.x1))]
            yEdges += [max(domain.y0, min(domain.y1, claim.y0)),
                max(domain.y0, min(domain.y1, claim.y1))]
        }
        for cell in cells {
            let bounds = cell.bounds
            XCTAssertTrue([bounds.x0, bounds.x1, bounds.y0, bounds.y1].allSatisfy(\.isFinite),
                file: file, line: line)
            XCTAssertLessThan(bounds.x0, bounds.x1, file: file, line: line)
            XCTAssertLessThan(bounds.y0, bounds.y1, file: file, line: line)
            XCTAssertGreaterThanOrEqual(bounds.x0, domain.x0, file: file, line: line)
            XCTAssertLessThanOrEqual(bounds.x1, domain.x1, file: file, line: line)
            XCTAssertGreaterThanOrEqual(bounds.y0, domain.y0, file: file, line: line)
            XCTAssertLessThanOrEqual(bounds.y1, domain.y1, file: file, line: line)
            if let index = cell.claimIndex {
                XCTAssertTrue(claims.indices.contains(index), file: file, line: line)
            }
            // Output edges make the oracle detect an extra sliver or overlap
            // even when it introduces a boundary absent from the input claims.
            xEdges += [bounds.x0, bounds.x1].filter { domain.x0 <= $0 && $0 <= domain.x1 }
            yEdges += [bounds.y0, bounds.y1].filter { domain.y0 <= $0 && $0 <= domain.y1 }
        }
        let xs = Array(Set(xEdges)).sorted()
        let ys = Array(Set(yEdges)).sorted()
        XCTAssertGreaterThanOrEqual(xs.count, 2, file: file, line: line)
        XCTAssertGreaterThanOrEqual(ys.count, 2, file: file, line: line)
        for xi in 0..<(xs.count - 1) {
            for yi in 0..<(ys.count - 1) {
                let x0 = xs[xi], x1 = xs[xi + 1]
                let y0 = ys[yi], y1 = ys[yi + 1]
                XCTAssertLessThan(x0, x1, file: file, line: line)
                XCTAssertLessThan(y0, y1, file: file, line: line)
                let covering = cells.filter {
                    sourceCellEncloses($0.bounds, x0: x0, x1: x1, y0: y0, y1: y1)
                }
                XCTAssertEqual(covering.count, 1,
                    "Every full elementary interval must have exactly one emitted owner; "
                        + "x=[\(x0),\(x1)] y=[\(y0),\(y1)]", file: file, line: line)
                let actual = try XCTUnwrap(covering.first, file: file, line: line)
                let expectedIndex = claims.firstIndex {
                    sourceCellEncloses($0, x0: x0, x1: x1, y0: y0, y1: y1)
                }
                XCTAssertEqual(actual.claimIndex, expectedIndex,
                    "The first original claim enclosing the complete interval wins; nil is paper remainder",
                    file: file, line: line)
            }
        }
    }

    private func sourceCellEncloses(_ rectangle: SourceCellTestRect, x0: CGFloat, x1: CGFloat,
        y0: CGFloat, y1: CGFloat) -> Bool {
        rectangle.x0 <= x0 && x1 <= rectangle.x1
            && rectangle.y0 <= y0 && y1 <= rectangle.y1
    }
}
