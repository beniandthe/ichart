import CoreGraphics
import Foundation
import XCTest
@testable import iChart

/// Portable model coverage. Opaque bytes are synthetic source payloads;
/// real PencilKit occupancy/projection belongs to the native companion tests.
final class UnusedChartPageRemovalPolicyTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testReviewOnlyOffersTheUnusedLastPageAndRepeatedRemovalRetainsOnePage() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, pages: 3)
                for expectedPages in [3, 2] {
                    let before = chart
                    let review = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                    XCTAssertEqual(review.chartSnapshot, before)
                    XCTAssertEqual(review.pageSize, pageSize)
                    XCTAssertEqual(review.pages.map(\.index), Array(0..<expectedPages))
                    XCTAssertEqual(review.pageLayout.pages.count, expectedPages)
                    XCTAssertEqual(review.removablePageIndex, expectedPages - 1)
                    XCTAssertEqual(review.pages.map(\.canDelete),
                        Array(repeating: false, count: expectedPages - 1) + [true])
                    for interior in review.pages.dropLast() {
                        XCTAssertFalse(try XCTUnwrap(interior.reasonText).isEmpty,
                            "An interior page stays protected even when it has no music")
                    }
                    let removed = trailingSourceIDs(review)
                    XCTAssertFalse(removed.isEmpty)
                    XCTAssertEqual(Array(chart.measures.suffix(removed.count).map(\.id)), removed,
                        "Only a complete trailing source suffix is removable")
                    XCTAssertNotNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review))
                    XCTAssertEqual(chart.measures.map(\.id), Array(before.measures.dropLast(removed.count).map(\.id)))
                    assertSurvivingPayloads(from: before, in: chart)
                    XCTAssertEqual(UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                        .pageLayout.pages.count, expectedPages - 1)
                    XCTAssertEqual(try reopen(chart), chart)
                }
                let lastPage = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                let minimum = chart
                XCTAssertEqual(lastPage.pages.count, 1)
                XCTAssertNil(lastPage.removablePageIndex)
                XCTAssertFalse(try XCTUnwrap(lastPage.pages.first).canDelete)
                XCTAssertNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: lastPage))
                XCTAssertEqual(chart, minimum)
                XCTAssertGreaterThanOrEqual(chart.measures.count, 1)
            }
        }
    }

    func testEachMusicalSourceOrAttachmentBlocksAnOtherwiseUnusedTailWithoutMutation() throws {
        for style in styles {
            for paper in [false, true] {
                for blocker in Blocker.allCases {
                    var chart = try fixture(style, paper: paper, pages: 2)
                    let empty = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                    let targetID = try XCTUnwrap(trailingSourceIDs(empty).first)
                    try add(blocker, to: targetID, in: &chart)
                    let before = chart
                    let review = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                    XCTAssertNil(review.removablePageIndex, "\(style) paper=\(paper) \(blocker)")
                    let tail = try XCTUnwrap(review.pages.last)
                    XCTAssertFalse(tail.canDelete, "\(blocker)")
                    XCTAssertFalse(try XCTUnwrap(tail.reasonText).isEmpty, "\(blocker)")
                    XCTAssertNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review),
                        "A blocked review must not trim any source rows: \(blocker)")
                    XCTAssertEqual(chart, before, "Review/rejected removal must preserve every field: \(blocker)")
                }
            }
        }
    }

    func testUnknownUnscopedInkFailsClosedButEmptyCoordinateCapacityIsNotContent() throws {
        for style in styles {
            for paper in [false, true] {
                let seed = try fixture(style, paper: paper, pages: 2)
                for chordDraft in [false, true] {
                    var chart = seed
                    let space = PersistentInkCoordinateSpace(width: 700, height: 2_100)
                    if chordDraft {
                        chart.pageHandwrittenChordData = Data([0x73, 0x44, 0x01])
                        chart.pageHandwrittenChordCoordinateSpace = space
                    } else {
                        chart.pageHandwrittenNotationData = Data([0x73, 0x4E, 0x01])
                        chart.pageHandwrittenNotationCoordinateSpace = space
                    }
                    let before = chart
                    let review = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                    XCTAssertNil(review.removablePageIndex,
                        "An opaque archive must not be declared outside the candidate page")
                    XCTAssertNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review))
                    XCTAssertEqual(chart, before)
                }
                var capacityOnly = seed
                capacityOnly.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 700, height: 2_100)
                let before = capacityOnly
                let review = UnusedChartPageRemovalPolicy.review(for: capacityOnly, pageSize: pageSize)
                XCTAssertEqual(review.removablePageIndex, 1)
                XCTAssertNotNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &capacityOnly, review: review))
                XCTAssertNil(capacityOnly.pageHandwrittenNotationData)
                XCTAssertEqual(capacityOnly.pageHandwrittenNotationCoordinateSpace,
                    before.pageHandwrittenNotationCoordinateSpace,
                    "An unused tail removal must not discard saved surviving paper geometry")
                assertSurvivingPayloads(from: before, in: capacityOnly)
            }
        }
    }

    func testFrozenReviewRejectsTimestampContentAndPageChangesExactly() throws {
        for style in styles {
            for paper in [false, true] {
                let seed = try fixture(style, paper: paper, pages: 2)
                let review = UnusedChartPageRemovalPolicy.review(for: seed, pageSize: pageSize)
                XCTAssertEqual(review.removablePageIndex, 1)
                for mutation in 0..<3 {
                    var chart = seed
                    switch mutation {
                    case 0: chart.updatedAt.addTimeInterval(1)
                    case 1: chart.title = "Edited after the page review"
                    default: XCTAssertNotNil(chart.appendPage())
                    }
                    let changed = chart
                    XCTAssertNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review))
                    XCTAssertEqual(chart, changed, "A stale review cannot authorize deletion of current source")
                }
            }
        }
    }

    func testUndoRestoresTheExactPriorChartWithANewTimestampAndRejectsDivergence() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, pages: 2)
                let before = chart
                let review = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                let undo = try XCTUnwrap(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review))
                let expectedAfter = chart
                for mutation in 0..<3 {
                    var divergent = expectedAfter
                    switch mutation {
                    case 0: divergent.updatedAt.addTimeInterval(1)
                    case 1: divergent.composerCredit = "A later edit"
                    default:
                        let measureID = try XCTUnwrap(divergent.measures.first?.id)
                        XCTAssertTrue(divergent.appendRecognizedChord(try ChordSymbolParser.parse("Dm7"),
                            rawInput: "Dm7", to: measureID, atFraction: 0, sourceInkData: Data([0x73, 0x01])))
                    }
                    let current = divergent
                    XCTAssertFalse(UnusedChartPageRemovalPolicy.undoRemoval(in: &divergent, undo: undo))
                    XCTAssertEqual(divergent, current, "Undo cannot overwrite any intervening chart change")
                }
                XCTAssertTrue(UnusedChartPageRemovalPolicy.undoRemoval(in: &chart, undo: undo))
                XCTAssertGreaterThan(chart.updatedAt, before.updatedAt)
                var expectedBefore = before
                expectedBefore.updatedAt = chart.updatedAt
                XCTAssertEqual(chart, expectedBefore,
                    "Only the fresh operation timestamp may differ after undo")
                XCTAssertEqual(try reopen(chart), chart)
                let restored = chart
                XCTAssertFalse(UnusedChartPageRemovalPolicy.undoRemoval(in: &chart, undo: undo))
                XCTAssertEqual(chart, restored)
            }
        }
    }

    func testRepeatedTailRemovalPreservesRichSurvivingSourcesAndRepositoryReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, pages: 3)
                let firstID = try XCTUnwrap(chart.measures.first?.id)
                XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Bbmaj7(#11)/D"),
                    rawInput: "Bbmaj7(#11)/D", to: firstID, atFraction: 0,
                    sourceInkData: Data("synthetic retained chord archive".utf8)))
                XCTAssertNotNil(chart.addCueText("Keep the surviving page", anchorMeasureID: firstID))
                XCTAssertNotNil(chart.addRepeatSpan(startMeasureID: firstID, endMeasureID: firstID))
                chart.sourcePDFLibraryItemID = UUID()
                chart.systems[0].usesImportedFullRowWidth = true
                chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 700, height: 3_100)
                let rich = chart
                for count in [3, 2] {
                    let review = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                    XCTAssertEqual(review.pages.count, count)
                    XCTAssertNotNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review))
                    assertSurvivingPayloads(from: rich, in: chart)
                    XCTAssertEqual(chart.cueTexts, rich.cueTexts)
                    XCTAssertEqual(chart.roadmapObjects, rich.roadmapObjects)
                    XCTAssertEqual(chart.sourcePDFLibraryItemID, rich.sourcePDFLibraryItemID)
                    XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, rich.pageHandwrittenNotationCoordinateSpace)
                }
                let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue)-\(paper).json"))
                try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id, entitlements: .free))
                let saved = try XCTUnwrap(repository.loadSnapshot())
                XCTAssertEqual(saved.selectedChartID, chart.id)
                XCTAssertEqual(saved.charts, [chart])
            }
        }
    }

    private enum Blocker: CaseIterable {
        case chord, pitchedNote, rhythm, rhythmSourceOnly, measureNotation
        case cue, danglingCueID, danglingRoadmapID, repeatSpan, section, freehand
        case attachedMarkWithEmptyArchive, meterOverride, keyChange, timeChange
    }

    private func add(_ blocker: Blocker, to id: UUID, in chart: inout Chart) throws {
        let row = try XCTUnwrap(chart.systems.firstIndex { $0.measures.contains { $0.id == id } })
        let column = try XCTUnwrap(chart.systems[row].measures.firstIndex { $0.id == id })
        switch blocker {
        case .chord:
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("G7"), rawInput: "G7", to: id,
                atFraction: 0, sourceInkData: Data([0x73, 0x01])))
        case .pitchedNote:
            chart.systems[row].measures[column].pitchedNoteEvents = [LeadSheetPitchedNoteEvent(
                rhythmSlotIndex: 0, staffPosition: .init(staffStep: 3))]
        case .rhythm:
            chart.systems[row].measures[column].rhythmMap = MeasureRhythmMap(values: [.quarter, .quarter, .quarter, .quarter])
        case .rhythmSourceOnly:
            var map = MeasureRhythmMap(values: [])
            map.drawingData = Data([0x73, 0x52, 0x01])
            map.drawingCoordinateSpace = PersistentInkCoordinateSpace(width: 100, height: 40)
            chart.systems[row].measures[column].rhythmMap = map
        case .measureNotation:
            chart.systems[row].measures[column].handwrittenRhythmicNotationData = Data([0x73, 0x4E, 0x01])
        case .cue: XCTAssertNotNil(chart.addCueText("Not unused", anchorMeasureID: id))
        case .danglingCueID: chart.systems[row].measures[column].cueTextIDs = [UUID()]
        case .danglingRoadmapID: chart.systems[row].measures[column].roadmapObjectIDs = [UUID()]
        case .repeatSpan: XCTAssertNotNil(chart.addRepeatSpan(startMeasureID: id, endMeasureID: id))
        case .section:
            chart.sectionLabels = [SectionLabel(id: UUID(), text: "Bridge", type: .sectionName,
                anchorMeasureID: id, anchorSystemID: chart.systems[row].id, rawInput: "Bridge")]
        case .freehand:
            chart.freehandSymbols = [FreehandSymbol(id: UUID(), anchorMeasureID: id, lane: .aboveMeasure,
                normalizedFrame: .init(x: 0.5, y: 0.5, width: 0.1, height: 0.2), drawingData: Data([0x73]), zIndex: 0)]
        case .attachedMarkWithEmptyArchive:
            chart.freeInkArticulations = [FreeInkArticulation(kind: .fermata, measureID: id,
                sourceInkData: Data(), attachment: .staff(xFraction: 0.5, yFraction: 0.5))]
        case .meterOverride: chart.systems[row].measures[column].meterOverride = Meter(numerator: 3, denominator: 4)
        case .keyChange: chart.keyChanges.append(KeyChange(measureID: id, key: .gMajor))
        case .timeChange:
            chart.timeSignatureChanges.append(TimeSignatureChange(id: UUID(), afterMeasureID: id,
                meter: Meter(numerator: 3, denominator: 4)))
        }
    }

    private func fixture(_ style: ChartLayoutStyle, paper: Bool, pages: Int) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic unused-page policy", measureCount: 1, layoutStyle: style)
        if paper { XCTAssertTrue(chart.initializePaperWritingRows(count: 2)) }
        for _ in 1..<pages { XCTAssertNotNil(chart.appendPage()) }
        chart.createdAt = Date(timeIntervalSinceReferenceDate: 73)
        chart.updatedAt = chart.createdAt
        return chart
    }
    private func trailingSourceIDs(_ review: UnusedChartPageRemovalReview) -> [UUID] {
        guard let page = review.pageLayout.pages.last else { return [] }
        return review.pageLayout.systems.filter { page.systemIDs.contains($0.id) }
            .flatMap(\.measures).compactMap(\.sourceMeasureID)
    }
    private func assertSurvivingPayloads(from source: Chart, in target: Chart,
        file: StaticString = #filePath, line: UInt = #line) {
        for measure in target.measures {
            XCTAssertEqual(source.measure(id: measure.id), measure, file: file, line: line)
        }
        let surviving = Set(target.measures.map(\.id))
        for system in target.systems {
            guard var expected = source.systems.first(where: { $0.id == system.id }) else {
                XCTFail("A surviving source system acquired a new ID", file: file, line: line); continue
            }
            expected.measures.removeAll { !surviving.contains($0.id) }
            XCTAssertEqual(system, expected, file: file, line: line)
        }
        XCTAssertEqual(target.createdAt, source.createdAt, file: file, line: line)
        XCTAssertEqual(target.sourcePDFLibraryItemID, source.sourcePDFLibraryItemID, file: file, line: line)
        XCTAssertEqual(target.keyChanges, source.keyChanges, file: file, line: line)
        XCTAssertEqual(target.timeSignatureChanges, source.timeSignatureChanges, file: file, line: line)
    }
    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }
}
