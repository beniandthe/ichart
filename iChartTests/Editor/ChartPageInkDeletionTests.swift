#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class ChartPageInkDeletionTests: XCTestCase {
    private let size = CGSize(width: 932, height: 1_100)
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testInteriorDeletionRemovesOnlySelectedFloatingInkAndKeepsHeaderAndStrokeOrder() throws {
        for style in styles {
            var original = try fixture(style)
            let before = layout(original)
            let frame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
            let source = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: before, relativeTo: frame))
            let strokes = before.pages.map { page in
                stroke(at: CGPoint(x: page.frame.minX + 24 - frame.minX,
                    y: page.frame.minY + 200 - frame.minY), seed: UInt32(page.index + 1), masked: true)
            }
            original.pageHandwrittenNotationData = PKDrawing(strokes: strokes).dataRepresentation()
            original.pageHandwrittenNotationCoordinateSpace = source
            original.pageHandwrittenHeaderData = PKDrawing(strokes: [stroke(at: CGPoint(x: 30, y: 20), seed: 99)]).dataRepresentation()
            let frozen = original
            let result = try remap(original, deleting: [1])
            XCTAssertEqual(original, frozen)
            XCTAssertEqual(result.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(result.pageHandwrittenHeaderCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
            let after = layout(result)
            XCTAssertEqual(after.pages.count, 2)
            let archive = try PKDrawing(data: XCTUnwrap(result.pageHandwrittenNotationData))
            XCTAssertEqual(archive.strokes.map(\.randomSeed), [1, 3])
            let afterFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
            let dy = after.pages[1].frame.minY - before.pages[2].frame.minY + frame.minY - afterFrame.minY
            let expected = PKDrawing(strokes: [strokes[2]]).transformed(using: CGAffineTransform(translationX: 0, y: dy)).strokes[0]
            assertStroke(archive.strokes[0], strokes[0])
            assertStroke(archive.strokes[1], expected)
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(result))
            XCTAssertEqual(reopened, result)
        }
    }

    func testFirstPageDeletionProjectsStaffInkToItsRetainedMeasureAndKeepsLocalSourceArchives() throws {
        for style in styles {
            var original = try fixture(style)
            let initial = layout(original)
            let oldPage = initial.pages[1]
            let keptID = try XCTUnwrap(initial.systems.filter { oldPage.systemIDs.contains($0.id) }
                .flatMap(\.measures).compactMap(\.sourceMeasureID).first)
            original.keyChanges = [KeyChange(measureID: keptID, key: .fMajor)]
            let precedingID = try XCTUnwrap(original.measures.first?.id)
            XCTAssertNotNil(original.applyMeterChange(Meter(numerator: 3, denominator: 4),
                after: precedingID, scope: .toEndOfPiece))
            let before = layout(original)
            let frame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
            let space = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: before, relativeTo: frame))
            let oldAnchor = try XCTUnwrap(space.measureAnchors?.first { $0.measureID == keptID })
            let oldStaff = (oldAnchor.staffFrame ?? oldAnchor.frame).rect
            original.pageHandwrittenNotationData = PKDrawing(strokes: [stroke(at:
                CGPoint(x: oldStaff.midX, y: oldStaff.midY), seed: 411)]).dataRepresentation()
            original.pageHandwrittenNotationCoordinateSpace = space
            let oldMeasure = try XCTUnwrap(before.systems.flatMap(\.measures).first { $0.sourceMeasureID == keptID })
            let capture = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: oldMeasure)
            let localArchive = PKDrawing(strokes: [stroke(at: CGPoint(x: capture.width / 2,
                y: capture.height / 2), seed: 412)]).dataRepresentation()
            let localSpace = try XCTUnwrap(PersistentInkCoordinateSpace(size: capture.size))
            let location = try XCTUnwrap(original.systems.indices.first { original.systems[$0].measures.contains { $0.id == keptID } })
            let column = try XCTUnwrap(original.systems[location].measures.firstIndex { $0.id == keptID })
            original.systems[location].measures[column].handwrittenRhythmicNotationData = localArchive
            original.systems[location].measures[column].handwrittenRhythmicNotationCoordinateSpace = localSpace
            var result = original
            let review = ChartPageDeletionPolicy.review(for: original, pageSize: size)
            let assessment = ChartPageDeletionPolicy.plan(for: original, review: review, selectedPageIndices: [0])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "Expected a first-page ink-preserving plan")
            XCTAssertEqual(result, original, "Planning must not apply the ink transformation")
            let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &result, plan: plan))
            let after = layout(result)
            let afterFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
            let afterSpace = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: after, relativeTo: afterFrame))
            let newAnchor = try XCTUnwrap(afterSpace.measureAnchors?.first { $0.measureID == keptID })
            let newStaff = (newAnchor.staffFrame ?? newAnchor.frame).rect
            let projected = try PKDrawing(data: XCTUnwrap(result.pageHandwrittenNotationData))
            let points = projected.strokes[0].path.map { $0.location.applying(projected.strokes[0].transform) }
            XCTAssertEqual((points[0].x + points[1].x) / 2, newStaff.midX, accuracy: 0.001)
            XCTAssertEqual((points[0].y + points[1].y) / 2, newStaff.midY, accuracy: 0.001)
            XCTAssertEqual(result.measure(id: keptID)?.handwrittenRhythmicNotationData, localArchive)
            XCTAssertEqual(result.measure(id: keptID)?.handwrittenRhythmicNotationCoordinateSpace, localSpace)
            let target = try XCTUnwrap(after.systems.flatMap(\.measures).first { $0.sourceMeasureID == keptID })
            let targetCapture = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: target)
            let localProjected = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.drawing(from: localArchive,
                sourceCoordinateSpace: localSpace, targetFrame: targetCapture))
            XCTAssertTrue(CGRect(origin: .zero, size: targetCapture.size).contains(localProjected.bounds))
            XCTAssertTrue(after.pages[0].frame.contains(localProjected.bounds.offsetBy(dx: targetCapture.minX, dy: targetCapture.minY)))
            XCTAssertEqual(result.documentKey, .fMajor)
            XCTAssertEqual(result.defaultMeter, Meter(numerator: 3, denominator: 4))
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(result))
            XCTAssertEqual(reopened, result)
            XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &result, undo: undo))
            var expectedUndo = original
            expectedUndo.updatedAt = result.updatedAt
            XCTAssertEqual(result, expectedUndo)
        }
    }

    func testVisibleAndOriginalMarkPointsRemapIndependentlyWithoutChangingSourceBytes() throws {
        for style in styles {
            var original = try fixture(style)
            let source = PKDrawing(strokes: [stroke(at: CGPoint(x: 25, y: 25), seed: 733)]).dataRepresentation()
            let mark = FreeInkArticulation(kind: .accent, sourceInkData: source,
                pagePoint: FreeInkArticulationPagePoint(pageIndex: 0, x: 60, y: 200),
                sourcePagePoint: FreeInkArticulationPagePoint(pageIndex: 2, x: 24, y: 200))
            original.freeInkArticulations = [mark]
            let result = try remap(original, deleting: [1])
            let saved = try XCTUnwrap(result.freeInkArticulations.first)
            XCTAssertEqual(saved.id, mark.id)
            XCTAssertEqual(saved.sourceInkData, source)
            XCTAssertEqual(saved.pagePoint?.pageIndex, 0)
            XCTAssertEqual(saved.pagePoint?.x, 60)
            XCTAssertEqual(saved.sourcePagePoint?.pageIndex, 1)
            XCTAssertEqual(saved.sourcePagePoint?.x, 24)
            XCTAssertEqual(saved.sourcePagePoint?.y, 200)
            XCTAssertNil(saved.sourceCoordinateSpace, "The unchanged archive uses the real page-point Restore Ink fallback")
        }
    }

    func testFirstPageDeletionKeepsDraftInkInItsRetainedChordLaneRatherThanTheHeader() throws {
        // Independent public-layout oracle: real barline intervals partition
        // the complete blue input lane, including its padding and row tail.
        func admittedCell(for id: UUID, in page: LeadSheetPageLayout) throws -> CGRect {
            let row = try XCTUnwrap(page.systems.first { row in
                row.measures.contains { $0.chordInkTargetMeasureID == id }
            })
            let lane = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                for: row, paperFrame: page.paperFrame(for: row)))
            let targets = row.measures.filter { $0.chordInkTargetMeasureID != nil }
                .sorted { $0.leadingBarlineX < $1.leadingBarlineX }
            let indices = targets.indices.filter { targets[$0].chordInkTargetMeasureID == id }
            let first = try XCTUnwrap(indices.first), last = try XCTUnwrap(indices.last)
            XCTAssertEqual(indices, Array(first...last), "An explicit input owner occupies contiguous real cells")
            let left = first == targets.startIndex ? lane.minX : max(lane.minX, targets[first].leadingBarlineX)
            let right = last + 1 == targets.endIndex ? lane.maxX : min(lane.maxX, targets[last + 1].leadingBarlineX)
            XCTAssertGreaterThan(right, left)
            return CGRect(x: left, y: lane.minY, width: right - left, height: lane.height)
        }
        for style in styles {
            var original = try fixture(style)
            let before = layout(original)
            let oldPage = before.pages[1]
            let keptID = try XCTUnwrap(before.systems.filter { oldPage.systemIDs.contains($0.id) }
                .flatMap(\.measures).compactMap(\.sourceMeasureID).first)
            let oldPageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
            let oldDraftFrame = LeadSheetActiveInkScope.chordWritingFrame(for: before)
            let oldSpace = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: before, relativeTo: oldPageFrame))
            let oldAnchor = try XCTUnwrap(oldSpace.measureAnchors?.first { $0.measureID == keptID }).frame.rect
            original.pageHandwrittenChordData = PKDrawing(strokes: [stroke(at: CGPoint(
                x: oldAnchor.midX + oldPageFrame.minX - oldDraftFrame.minX,
                y: oldAnchor.midY + oldPageFrame.minY - oldDraftFrame.minY), seed: 513)]).dataRepresentation()
            original.pageHandwrittenChordCoordinateSpace = try XCTUnwrap(PersistentInkCoordinateSpace(size: oldDraftFrame.size))
            let sourceDrawing = try PKDrawing(data: XCTUnwrap(original.pageHandwrittenChordData))
            let sourceStroke = try XCTUnwrap(sourceDrawing.strokes.first)
            let sourcePoints = sourceStroke.path.map { $0.location.applying(sourceStroke.transform) }
            let sourceCenter = CGPoint(x: (sourcePoints[0].x + sourcePoints[1].x) / 2 + oldDraftFrame.minX,
                y: (sourcePoints[0].y + sourcePoints[1].y) / 2 + oldDraftFrame.minY)
            let sourceCell = try admittedCell(for: keptID, in: before)
            XCTAssertTrue(sourceCell.contains(sourceDrawing.bounds.offsetBy(dx: oldDraftFrame.minX, dy: oldDraftFrame.minY)))
            let frozen = original
            var result = original
            let review = ChartPageDeletionPolicy.review(for: original, pageSize: size)
            let assessment = ChartPageDeletionPolicy.plan(for: original, review: review, selectedPageIndices: [0])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "Expected retained draft admission")
            XCTAssertNotNil(ChartPageDeletionPolicy.execute(in: &result, plan: plan))
            XCTAssertEqual(original, frozen)
            let after = layout(result)
            let newDraftFrame = LeadSheetActiveInkScope.chordWritingFrame(for: after)
            let targetCell = try admittedCell(for: keptID, in: after)
            // Drafts register full admitted cells, not inset capture frames.
            // Continuation/first-page lanes have different vertical padding,
            // so the capture center need not map to the new capture center.
            let expectedCenter = CGPoint(
                x: targetCell.minX + (sourceCenter.x - sourceCell.minX) / sourceCell.width * targetCell.width,
                y: targetCell.minY + (sourceCenter.y - sourceCell.minY) / sourceCell.height * targetCell.height)
            let drawing = try PKDrawing(data: XCTUnwrap(result.pageHandwrittenChordData))
            XCTAssertEqual(drawing.strokes.map(\.randomSeed), [513])
            let points = drawing.strokes[0].path.map { $0.location.applying(drawing.strokes[0].transform) }
            let globalCenter = CGPoint(x: (points[0].x + points[1].x) / 2 + newDraftFrame.minX,
                y: (points[0].y + points[1].y) / 2 + newDraftFrame.minY)
            XCTAssertEqual(globalCenter.x, expectedCenter.x, accuracy: 0.001)
            XCTAssertEqual(globalCenter.y, expectedCenter.y, accuracy: 0.001)
            XCTAssertTrue(targetCell.contains(drawing.bounds.offsetBy(dx: newDraftFrame.minX, dy: newDraftFrame.minY)))
            XCTAssertTrue(CGRect(origin: .zero, size: newDraftFrame.size).contains(drawing.bounds))
            XCTAssertEqual(drawing.strokes[0].path.count, sourceStroke.path.count)
            XCTAssertEqual(drawing.strokes[0].path.creationDate, sourceStroke.path.creationDate)
            for (actual, source) in zip(drawing.strokes[0].path, sourceStroke.path) {
                XCTAssertEqual(actual.location, source.location)
                XCTAssertEqual(actual.timeOffset, source.timeOffset)
                XCTAssertEqual(actual.size, source.size)
                XCTAssertEqual(actual.opacity, source.opacity)
                XCTAssertEqual(actual.force, source.force)
                XCTAssertEqual(actual.azimuth, source.azimuth)
                XCTAssertEqual(actual.altitude, source.altitude)
                XCTAssertEqual(actual.secondaryScale, source.secondaryScale)
            }
            XCTAssertGreaterThan(globalCenter.y, after.header.handwrittenFrame.maxY)
            XCTAssertNil(result.pageHandwrittenNotationData, "Draft ink must not become saved Free Ink")
            XCTAssertEqual(result.pageHandwrittenChordCoordinateSpace?.width, Double(newDraftFrame.width))
            XCTAssertEqual(result.pageHandwrittenChordCoordinateSpace?.height, Double(newDraftFrame.height))
        }
    }

    func testCrossPageStrokeMasksKeepUnselectedPaperPixelsAndSourcePaths() throws {
        for style in styles {
            for hasExistingMask in [false, true] {
                var original = try fixture(style)
                let before = layout(original)
                let frame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
                let x = before.pages[0].frame.minX + 28 - frame.minX
                let firstY = before.pages[0].frame.minY + 100 - frame.minY
                let lastY = before.pages[2].frame.minY + 300 - frame.minY
                let unmasked = stroke(points: [CGPoint(x: x, y: firstY), CGPoint(x: x, y: lastY)], seed: 901)
                let authoredStroke: PKStroke
                if hasExistingMask {
                    let mask = UIBezierPath(rect: unmasked.renderBounds.insetBy(dx: -2, dy: -2))
                    mask.append(UIBezierPath(rect: CGRect(x: x - 4, y: firstY + 70, width: 8, height: 30)))
                    mask.usesEvenOddFillRule = true
                    authoredStroke = PKStroke(ink: unmasked.ink, path: unmasked.path, transform: unmasked.transform,
                        mask: mask, randomSeed: unmasked.randomSeed)
                } else { authoredStroke = unmasked }
                let archived = PKDrawing(strokes: [authoredStroke]).dataRepresentation()
                original.pageHandwrittenNotationData = archived
                // Persistence is the app's actual input. PencilKit serializes
                // authored UIColors into its archive representation; compare
                // exact path/ink fields against that decoded source archive.
                let source = try PKDrawing(data: archived)
                let sourceStroke = try XCTUnwrap(source.strokes.first)
                original.pageHandwrittenNotationCoordinateSpace =
                    LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: before, relativeTo: frame)
                let frozen = original
                var result = original
                let review = ChartPageDeletionPolicy.review(for: original, pageSize: size)
                let assessment = ChartPageDeletionPolicy.plan(for: original, review: review, selectedPageIndices: [1])
                let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "Cross-page ink has explicit retained page bands")
                let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &result, plan: plan))
                XCTAssertEqual(original, frozen)
                let after = layout(result)
                XCTAssertEqual(after.pages.count, 2)
                let afterFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
                let moved = try PKDrawing(data: XCTUnwrap(result.pageHandwrittenNotationData))
                XCTAssertEqual(moved.strokes.count, 2)
                for fragment in moved.strokes {
                    XCTAssertNotNil(fragment.mask)
                    XCTAssertEqual(fragment.randomSeed, sourceStroke.randomSeed)
                    XCTAssertEqual(fragment.path.creationDate, sourceStroke.path.creationDate)
                    XCTAssertEqual(fragment.path.count, sourceStroke.path.count)
                    XCTAssertEqual(fragment.ink.inkType, sourceStroke.ink.inkType)
                    XCTAssertTrue(fragment.ink.color.isEqual(sourceStroke.ink.color))
                    for (a, b) in zip(fragment.path, sourceStroke.path) {
                        XCTAssertEqual(a.location, b.location); XCTAssertEqual(a.timeOffset, b.timeOffset)
                        XCTAssertEqual(a.force, b.force); XCTAssertEqual(a.size, b.size)
                    }
                }
                for (oldIndex, newIndex) in [(0, 0), (2, 1)] {
                    let sourceRect = before.pages[oldIndex].frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
                        .insetBy(dx: 4, dy: 4)
                    let targetRect = after.pages[newIndex].frame.offsetBy(dx: -afterFrame.minX, dy: -afterFrame.minY)
                        .insetBy(dx: 4, dy: 4)
                    let beforeImage = source.image(from: sourceRect, scale: 1)
                    let afterImage = moved.image(from: targetRect, scale: 1)
                    let beforePixels = try XCTUnwrap(beforeImage.cgImage?.dataProvider?.data) as Data
                    let afterPixels = try XCTUnwrap(afterImage.cgImage?.dataProvider?.data) as Data
                    XCTAssertEqual(afterPixels, beforePixels,
                        "Retained page pixels, including the original eraser mask, must remain exact")
                }
                XCTAssertEqual(try ChartPersistenceCoders.decoder.decode(Chart.self,
                    from: ChartPersistenceCoders.encoder.encode(result)), result)
                XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &result, undo: undo))
                result.updatedAt = original.updatedAt
                XCTAssertEqual(result, original)
            }
        }
    }

    func testMissingLegacyPageSpaceUsesTheSameVisibleDrawingAndCorruptArchivesStillFail() throws {
        for style in styles {
            var original = try fixture(style)
            let source = stroke(at: CGPoint(x: 30, y: 200), seed: 9)
            original.pageHandwrittenNotationData = PKDrawing(strokes: [source]).dataRepresentation()
            original.pageHandwrittenNotationCoordinateSpace = nil
            let result = try remap(original, deleting: [1])
            let moved = try PKDrawing(data: XCTUnwrap(result.pageHandwrittenNotationData))
            assertStroke(try XCTUnwrap(moved.strokes.first), source)
            var corrupt = original
            corrupt.pageHandwrittenNotationData = Data([0xff, 0x00, 0x7f])
            let before = layout(corrupt)
            let rejected = ChartPageInkDeletion.remap(original: corrupt,
                candidate: trimmed(corrupt, deleting: [1], before: before),
                deletedPageIndices: [1], before: before,
                after: layout(trimmed(corrupt, deleting: [1], before: before)))
            XCTAssertNil(rejected.chart)
            XCTAssertNotNil(rejected.reason)
        }
    }

    func testDeletingMusicalPagesKeepsTheAppendedInkPageWithoutChangingBarStateAndReopens() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            // fixture uses the supported appendPage() workflow. The retained
            // page retains its normal empty writing regions and bar state;
            // this does not claim to exercise the defensive no-original-
            // measures neutral fallback.
            var original = try fixture(style)
            let musicalID = try XCTUnwrap(original.measures.first?.id)
            XCTAssertTrue(original.appendRecognizedChord(try ChordSymbolParser.parse("C7"), rawInput: "C7",
                to: musicalID, atFraction: 0.1))
            let initial = layout(original)
            let keptRows = Set(initial.pages[1].systemIDs)
            let keptIDs = Set(initial.systems.filter { keptRows.contains($0.id) }
                .flatMap(\.measures).compactMap(\.sourceMeasureID))
            XCTAssertFalse(keptIDs.isEmpty)
            let frame = LeadSheetActiveInkScope.pageWritingFrame(for: initial)
            let ink = stroke(at: CGPoint(x: initial.pages[1].frame.minX + 32 - frame.minX,
                y: initial.pages[1].frame.minY + 300 - frame.minY), seed: 990)
            original.pageHandwrittenNotationData = PKDrawing(strokes: [ink]).dataRepresentation()
            original.pageHandwrittenNotationCoordinateSpace =
                LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: initial, relativeTo: frame)
            XCTAssertEqual(layout(original).pages.count, 3)
            let frozen = original
            let review = ChartPageDeletionPolicy.review(for: original, pageSize: size)
            let assessment = ChartPageDeletionPolicy.plan(for: original, review: review, selectedPageIndices: [0, 2])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "Retained open ink paper must remain usable")
            let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &original, plan: plan))
            XCTAssertEqual(Set(original.measures.map(\.id)), keptIDs)
            XCTAssertNil(original.measure(id: musicalID))
            for measure in original.measures {
                let previous = try XCTUnwrap(frozen.measure(id: measure.id))
                XCTAssertEqual(measure.authoringState, previous.authoringState)
                XCTAssertEqual(measure.barlineAfter, previous.barlineAfter)
                XCTAssertEqual(measure.leadingBarlineOverride, previous.leadingBarlineOverride)
                XCTAssertTrue(measure.chordEvents.isEmpty && measure.pitchedNoteEvents.isEmpty)
            }
            XCTAssertEqual(layout(original).pages.count, 1)
            let archive = try PKDrawing(data: XCTUnwrap(original.pageHandwrittenNotationData))
            XCTAssertEqual(archive.strokes.map(\.randomSeed), [990])
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [original], selectedChartID: original.id, entitlements: .free))
            original = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
            XCTAssertEqual(original, undo.expectedAfter)
            XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &original, undo: undo))
            original.updatedAt = frozen.updatedAt
            XCTAssertEqual(original, frozen)
        }
    }

    private func fixture(_ style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic selected-page ink", measureCount: 1, layoutStyle: style)
        XCTAssertNotNil(chart.appendPage()); XCTAssertNotNil(chart.appendPage())
        XCTAssertEqual(layout(chart).pages.count, 3)
        return chart
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
    }

    private func trimmed(_ original: Chart, deleting: Set<Int>, before: LeadSheetPageLayout) -> Chart {
        let systems = Set(before.pages.filter { deleting.contains($0.index) }.flatMap(\.systemIDs))
        let removed = Set(before.systems.filter { systems.contains($0.id) }.flatMap(\.measures).compactMap(\.sourceMeasureID))
        var result = original
        if let first = original.measures.first(where: { !removed.contains($0.id) }) {
            result.documentKey = original.effectiveKey(forMeasureID: first.id)
            result.defaultMeter = first.resolvedMeter(defaultMeter: original.defaultMeter)
        }
        for index in result.systems.indices { result.systems[index].measures.removeAll { removed.contains($0.id) } }
        result.systems.removeAll { $0.measures.isEmpty }
        for index in result.systems.indices { result.systems[index].index = index }
        let firstID = result.measures.first?.id
        result.keyChanges.removeAll { removed.contains($0.measureID) || $0.measureID == firstID }
        result.timeSignatureChanges.removeAll { removed.contains($0.afterMeasureID) }
        return result
    }

    private func remap(_ original: Chart, deleting: Set<Int>) throws -> Chart {
        let before = layout(original)
        var result = trimmed(original, deleting: deleting, before: before)
        for _ in 0..<2 {
            let plan = ChartPageInkDeletion.remap(original: original, candidate: result,
                deletedPageIndices: deleting, before: before, after: layout(result))
            XCTAssertNil(plan.reason)
            result = try XCTUnwrap(plan.chart)
        }
        return result
    }

    private func stroke(at point: CGPoint, seed: UInt32, masked: Bool = false) -> PKStroke {
        stroke(points: [CGPoint(x: point.x - 4, y: point.y - 2), CGPoint(x: point.x + 4, y: point.y + 2)],
            seed: seed, masked: masked)
    }

    private func stroke(points: [CGPoint], seed: UInt32, masked: Bool = false) -> PKStroke {
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                opacity: 1, force: 0.7, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 731))
        let mask = masked ? UIBezierPath(rect: CGRect(x: points[0].x - 1, y: points[0].y - 2, width: 8, height: 6)) : nil
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: mask, randomSeed: seed)
    }

    private func assertStroke(_ actual: PKStroke, _ expected: PKStroke,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.randomSeed, expected.randomSeed, file: file, line: line)
        XCTAssertEqual(actual.transform, expected.transform, file: file, line: line)
        XCTAssertEqual(actual.renderBounds, expected.renderBounds, file: file, line: line)
        XCTAssertEqual(actual.path.creationDate, expected.path.creationDate, file: file, line: line)
        XCTAssertEqual(actual.path.count, expected.path.count, file: file, line: line)
        if let first = actual.mask, let second = expected.mask {
            XCTAssertTrue(CFEqual(first.cgPath, second.cgPath), file: file, line: line)
            XCTAssertEqual(first.usesEvenOddFillRule, second.usesEvenOddFillRule, file: file, line: line)
        } else { XCTAssertEqual(actual.mask == nil, expected.mask == nil, file: file, line: line) }
        for (a, b) in zip(actual.path, expected.path) {
            XCTAssertEqual(a.location, b.location, file: file, line: line)
            XCTAssertEqual(a.size, b.size, file: file, line: line)
            XCTAssertEqual(a.opacity, b.opacity, file: file, line: line)
            XCTAssertEqual(a.force, b.force, file: file, line: line)
        }
    }
}
#endif
