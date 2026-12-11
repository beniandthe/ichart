#if canImport(UIKit) && canImport(PencilKit)
import CoreGraphics
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Synthetic archives only. Direct remap cases exercise legal model-produced
/// before/after geometry without adding a production callback or import seam.
@MainActor
final class ChartPageInkDeletionPartitionTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_100)
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testRetainedFreeInkPartitionsDifferentMeasureTransformsAndKeepsPaperRemainder() throws {
        for style in styles { try assertPiecewiseRemap(style: style, scope: .page) }
    }

    func testRetainedChordDraftPartitionsAdmittedLaneCellsAndKeepsEveryFragmentVisible() throws {
        for style in styles { try assertPiecewiseRemap(style: style, scope: .draft) }
    }

    func testDraftStartingInBlueAndContinuingAboveItStaysInsideTheFirstPageCanvas() throws {
        for style in styles {
            try assertPiecewiseRemap(style: style, scope: .draft, includesDraftContinuation: true)
        }
    }

    func testDenseRetainedInkHasNoPairComparisonBudgetAndSurvivesReopenAndUndo() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let population = 710
        XCTAssertGreaterThan(population * (population - 1) / 2, 250_000,
            "All coincident bounds would exceed the former grouping comparison budget")
        for style in styles {
            var original = try fixture(style)
            let before = layout(original)
            let frame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
            let retainedPage = before.pages[1]
            let point = CGPoint(x: retainedPage.frame.minX + 32 - frame.minX,
                y: retainedPage.frame.minY + 200 - frame.minY)
            let strokes = (0..<population).map { index in
                stroke(points: [point, CGPoint(x: point.x + 7, y: point.y + 2)], seed: UInt32(index + 1))
            }
            let rawData = PKDrawing(strokes: strokes).dataRepresentation()
            let canonical = try PKDrawing(data: rawData)
            original.pageHandwrittenNotationData = rawData
            original.pageHandwrittenNotationCoordinateSpace =
                LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: before, relativeTo: frame)
            let mark = try sourceMark(in: original, layout: before, onPage: 1)
            original.freeInkArticulations = [mark]
            let frozen = original
            let review = ChartPageDeletionPolicy.review(for: original, pageSize: pageSize)
            let assessment = ChartPageDeletionPolicy.plan(for: original, review: review, selectedPageIndices: [0])
            let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "Dense valid ink must remain deletable")
            XCTAssertEqual(original, frozen, "Planning cannot rewrite source data")
            var result = original
            let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &result, plan: plan))
            let after = layout(result)
            XCTAssertEqual(after.pages.count, 2)
            let newFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
            let oldContext = try chordContextBand(for: retainedPage.index, in: before, canvas: frame)
                .offsetBy(dx: -frame.minX, dy: -frame.minY)
            let newContext = try chordContextBand(for: after.pages[0].index, in: after, canvas: newFrame)
                .offsetBy(dx: -newFrame.minX, dy: -newFrame.minY)
            let paperTransform = frameTransform(from: oldContext, to: newContext)
            let moved = try PKDrawing(data: XCTUnwrap(result.pageHandwrittenNotationData))
            XCTAssertEqual(moved.strokes.count, population)
            XCTAssertEqual(moved.strokes.map(\.randomSeed), canonical.strokes.map(\.randomSeed))
            for (actual, source) in zip(moved.strokes, canonical.strokes) {
                assertSourceMetadata(actual, equals: source)
                assertTransform(actual.transform, equals: source.transform.concatenating(paperTransform))
                assertOriginalMask(actual, equals: source)
                XCTAssertTrue(CGRect(origin: .zero, size: newFrame.size)
                    .insetBy(dx: -0.01, dy: -0.01).contains(actual.renderBounds))
            }
            let keptMark = try XCTUnwrap(result.freeInkArticulations.first)
            XCTAssertEqual(keptMark.id, mark.id)
            XCTAssertEqual(keptMark.sourceInkData, mark.sourceInkData)
            XCTAssertEqual(keptMark.sourceCoordinateSpace, mark.sourceCoordinateSpace)
            XCTAssertEqual(keptMark.measureID, mark.measureID)
            XCTAssertEqual(keptMark.attachment, mark.attachment)
            let markTarget = try XCTUnwrap(FreeInkArticulationPlacement.target(for: keptMark, chart: result, pageLayout: after))
            XCTAssertTrue(after.pages[0].frame.contains(markTarget.center))
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [result], selectedChartID: result.id, entitlements: .free))
            result = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
            XCTAssertEqual(result, undo.expectedAfter)
            XCTAssertEqual(result.freeInkArticulations.first?.sourceInkData, mark.sourceInkData)
            XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &result, undo: undo))
            var expected = original
            expected.updatedAt = result.updatedAt
            XCTAssertEqual(result, expected, "Undo restores the entire original archive, source metadata and chart")
            XCTAssertEqual(result.pageHandwrittenNotationData, rawData)
            XCTAssertEqual(original, frozen)
        }
    }

    func testOffCanvasDraftSourceKeepsFirstMiddleAndLastPaperOwnersThroughSaveAndUndo() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        // First paper remains first; interior paper becomes first; last paper
        // remains last after preceding paper deletion. The off-canvas source
        // sits on real retained paper, never on an invented target canvas.
        let cases: [(sourcePage: Int, deleted: Set<Int>)] = [(0, [1]), (1, [0]), (2, [0])]
        for style in styles {
            for item in cases {
                var original = try fixture(style)
                let before = layout(original)
                let paper = before.pages[item.sourcePage]
                let row = try XCTUnwrap(before.systems.first { paper.systemIDs.contains($0.id) })
                let owner = try XCTUnwrap(row.measures.compactMap(\.sourceMeasureID).first)
                let beforePageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
                let oldScope = LeadSheetActiveInkScope.chordWritingFrame(for: before)
                let sourceCell = try admittedDraftCell(for: owner, in: before, relativeTo: beforePageFrame)
                    .offsetBy(dx: beforePageFrame.minX, dy: beforePageFrame.minY)
                let blue = CGPoint(x: floor(sourceCell.midX), y: floor(sourceCell.midY))
                let offCanvas = CGPoint(x: oldScope.minX - 24, y: blue.y)
                XCTAssertTrue(sourceCell.contains(blue))
                XCTAssertFalse(oldScope.contains(offCanvas), "This source window is genuinely outside the current chord canvas")
                XCTAssertTrue(paper.frame.contains(offCanvas), "Historical margin source still belongs to its real retained paper")
                let sourceTransform = CGAffineTransform(translationX: 11, y: -7)
                let globalToScope = CGAffineTransform(translationX: -oldScope.minX, y: -oldScope.minY)
                let pathPoints = [blue, offCanvas].map {
                    $0.applying(globalToScope).applying(sourceTransform.inverted())
                }
                let unmasked = stroke(points: pathPoints, seed: UInt32(8_800 + item.sourcePage),
                    transform: sourceTransform, size: CGSize(width: 8, height: 8))
                // Both windows lie well inside the connected original path
                // and away from an owner boundary; integer contours avoid
                // adding an unrelated fractional-edge raster requirement.
                let mask = UIBezierPath(rect: CGRect(x: pathPoints[0].x - 1, y: pathPoints[0].y - 1, width: 2, height: 2))
                mask.append(UIBezierPath(rect: CGRect(x: pathPoints[1].x - 1, y: pathPoints[1].y - 1, width: 2, height: 2)))
                let sourceStroke = PKStroke(ink: unmasked.ink, path: unmasked.path, transform: unmasked.transform,
                    mask: mask, randomSeed: unmasked.randomSeed)
                let sourceData = PKDrawing(strokes: [sourceStroke]).dataRepresentation()
                let canonical = try XCTUnwrap(PKDrawing(data: sourceData).strokes.first)
                original.pageHandwrittenChordData = sourceData
                original.pageHandwrittenChordCoordinateSpace = PersistentInkCoordinateSpace(size: oldScope.size)
                let mark = try sourceMark(in: original, layout: before, onPage: item.sourcePage)
                original.freeInkArticulations = [mark]
                let frozen = original
                let review = ChartPageDeletionPolicy.review(for: original, pageSize: pageSize)
                XCTAssertEqual(review.pages.count, 3)
                XCTAssertEqual(LeadSheetActiveInkScope.chordWritingFrame(for: review.pageLayout), oldScope,
                    "Archived horizontal margin source must not silently enlarge or change the original authoring frame")
                let assessment = ChartPageDeletionPolicy.plan(for: original, review: review, selectedPageIndices: item.deleted)
                let plan = try XCTUnwrap(assessment.plan, assessment.reasonText ?? "Retained off-canvas source cannot block page deletion")
                var result = original
                let undo = try XCTUnwrap(ChartPageDeletionPolicy.execute(in: &result, plan: plan))
                let after = layout(result)
                let newScope = LeadSheetActiveInkScope.chordWritingFrame(for: after)
                let afterPageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
                let targetCell = try admittedDraftCell(for: owner, in: after, relativeTo: afterPageFrame)
                    .offsetBy(dx: afterPageFrame.minX, dy: afterPageFrame.minY)
                let rank = item.sourcePage - item.deleted.filter { $0 < item.sourcePage }.count
                let oldBand = try chordContextBand(for: item.sourcePage, in: before, canvas: oldScope)
                let newBand = try chordContextBand(for: rank, in: after, canvas: newScope)
                let toGlobal = CGAffineTransform(translationX: oldScope.minX, y: oldScope.minY)
                let toTargetScope = CGAffineTransform(translationX: -newScope.minX, y: -newScope.minY)
                let paperAffine = frameTransform(from: oldBand, to: newBand)
                let blueAffine = frameTransform(from: sourceCell, to: targetCell)
                let expectedPaper = canonical.transform.concatenating(toGlobal)
                    .concatenating(paperAffine).concatenating(toTargetScope)
                let expectedBlue = canonical.transform.concatenating(toGlobal)
                    .concatenating(blueAffine).concatenating(toTargetScope)
                let moved = try PKDrawing(data: XCTUnwrap(result.pageHandwrittenChordData))
                XCTAssertFalse(moved.strokes.isEmpty)
                for fragment in moved.strokes {
                    assertSourceMetadata(fragment, equals: canonical)
                    XCTAssertTrue(sameTransform(fragment.transform, expectedPaper) || sameTransform(fragment.transform, expectedBlue),
                        "Every fragment uses an independently registered real measure or retained rank-paper transform")
                }
                func owners(of point: CGPoint) -> [PKStroke] {
                    moved.strokes.filter { fragment in
                        guard let fragmentMask = fragment.mask else { return true }
                        return fragmentMask.cgPath.contains(point,
                            using: fragmentMask.usesEvenOddFillRule ? .evenOdd : .winding)
                    }
                }
                let offOwners = owners(of: pathPoints[1])
                let blueOwners = owners(of: pathPoints[0])
                XCTAssertEqual(offOwners.count, 1, "The complete original margin-source window survives exactly once")
                XCTAssertEqual(blueOwners.count, 1)
                let offOwner = try XCTUnwrap(offOwners.first)
                let blueOwner = try XCTUnwrap(blueOwners.first)
                assertTransform(offOwner.transform, equals: expectedPaper)
                assertTransform(blueOwner.transform, equals: expectedBlue)
                let expectedOffGlobal = offCanvas.applying(paperAffine)
                let actualOffGlobal = pathPoints[1].applying(offOwner.transform)
                    .applying(CGAffineTransform(translationX: newScope.minX, y: newScope.minY))
                XCTAssertEqual(actualOffGlobal.x, expectedOffGlobal.x, accuracy: 0.001)
                XCTAssertEqual(actualOffGlobal.y, expectedOffGlobal.y, accuracy: 0.001)
                XCTAssertFalse(newScope.contains(actualOffGlobal), "Do not silently clip or relocate historical margin source into the canvas")
                XCTAssertTrue(after.pages[rank].frame.contains(actualOffGlobal))
                try assertOffCanvasBitmap(moved.strokes, original: canonical,
                    context: "\(style.rawValue) sourcePage=\(item.sourcePage) targetRank=\(rank)")
                let retainedMark = try XCTUnwrap(result.freeInkArticulations.first)
                XCTAssertEqual(retainedMark.id, mark.id)
                XCTAssertEqual(retainedMark.sourceInkData, mark.sourceInkData)
                XCTAssertEqual(retainedMark.sourceCoordinateSpace, mark.sourceCoordinateSpace)
                XCTAssertEqual(retainedMark.attachment, mark.attachment)
                let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue)-\(item.sourcePage).json"))
                try repository.saveSnapshot(ChartLibrarySnapshot(charts: [result], selectedChartID: result.id, entitlements: .free))
                result = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
                XCTAssertEqual(result, undo.expectedAfter)
                XCTAssertEqual(result.freeInkArticulations.first?.sourceInkData, mark.sourceInkData)
                XCTAssertTrue(ChartPageDeletionPolicy.undo(in: &result, undo: undo))
                var expectedUndo = original
                expectedUndo.updatedAt = result.updatedAt
                XCTAssertEqual(result, expectedUndo)
                XCTAssertEqual(result.pageHandwrittenChordData, sourceData, "Undo restores the exact original opaque drawing archive")
                XCTAssertEqual(original, frozen)
            }
        }
    }

    private func assertOffCanvasBitmap(_ fragments: [PKStroke], original: PKStroke, context: String,
        file: StaticString = #filePath, line: UInt = #line) throws {
        let extent = original.renderBounds.insetBy(dx: -2, dy: -2).integral
        let sourceImage = PKDrawing(strokes: [original]).image(from: extent, scale: 4)
        let cg = try XCTUnwrap(sourceImage.cgImage, file: file, line: line)
        let source = try rgbaPixels(cg)
        let count = cg.width * cg.height
        XCTAssertLessThanOrEqual(count, 16_000_000, file: file, line: line)
        guard count <= 16_000_000 else { throw NSError(domain: "OffCanvasSyntheticRaster", code: 1) }
        var sums = [UInt32](repeating: 0, count: count)
        for fragment in fragments {
            var restored = fragment
            restored.transform = original.transform
            let image = PKDrawing(strokes: [restored]).image(from: extent, scale: 4)
            let fragmentCG = try XCTUnwrap(image.cgImage, file: file, line: line)
            XCTAssertEqual(fragmentCG.width, cg.width, file: file, line: line)
            XCTAssertEqual(fragmentCG.height, cg.height, file: file, line: line)
            guard fragmentCG.width == cg.width, fragmentCG.height == cg.height else { continue }
            let rgba = try rgbaPixels(fragmentCG)
            for pixel in 0..<count { sums[pixel] += UInt32(rgba[pixel * 4 + 3]) }
        }
        var missing = 0, added = 0, changed = 0
        for pixel in 0..<count {
            let first = UInt32(source[pixel * 4 + 3]), second = sums[pixel]
            if first > 0 && second == 0 { missing += 1 }
            if first == 0 && second > 0 { added += 1 }
            if first != second { changed += 1 }
        }
        let evidence = "Off-canvas source reconstruction \(context): pixels=\(count), missing=\(missing), added=\(added), changedAlpha=\(changed)"
        print(evidence)
        XCTAssertEqual(missing, 0, evidence, file: file, line: line)
        XCTAssertEqual(added, 0, evidence, file: file, line: line)
        XCTAssertEqual(changed, 0, evidence, file: file, line: line)
    }

    func testUnmaskedContinuousPageAndDraftInkKeepsDifferentMeasureOwners() throws {
        for style in styles {
            try assertPiecewiseRemap(style: style, scope: .page, usesOriginalMask: false)
            try assertPiecewiseRemap(style: style, scope: .draft, usesOriginalMask: false)
        }
    }

    private enum Scope { case page, draft }

    private struct ExpectedPartition {
        let sourceRegion: CGPath
        let transform: CGAffineTransform
    }

    private func assertPiecewiseRemap(style: ChartLayoutStyle, scope: Scope,
        includesDraftContinuation: Bool = false, usesOriginalMask: Bool = true) throws {
        var original = try fixture(style)
        let before = layout(original)
        XCTAssertEqual(before.pages.count, 3)
        let oldPage = before.pages[1]
        let beforeFrame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
        let beforeSpace = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: before, relativeTo: beforeFrame))
        let retainedIDs = Array(original.measures.dropFirst(2).map(\.id))
        let a = try XCTUnwrap(beforeSpace.measureAnchors?.first { $0.measureID == retainedIDs[0] })
        let b = try XCTUnwrap(beforeSpace.measureAnchors?.first { $0.measureID == retainedIDs[1] })
        let sourcePage = oldPage.frame.offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY)
        let sourceRow = try XCTUnwrap(before.systems.first { row in
            row.measures.contains { $0.sourceMeasureID == a.measureID }
        })
        let sourceInputLane = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemInputFrame(
            for: sourceRow, paperFrame: before.paperFrame(for: sourceRow)))
        let localInputLane = sourceInputLane.offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY)
        let sourceCellA = try admittedDraftCell(for: a.measureID, in: before, relativeTo: beforeFrame)
        let sourceCellB = try admittedDraftCell(for: b.measureID, in: before, relativeTo: beforeFrame)
        let aRegistration = scope == .draft ? sourceCellA : registrationFrame(a)
        let bRegistration = scope == .draft ? sourceCellB : registrationFrame(b)
        let aCapture = a.frame.rect
        let bCapture = b.frame.rect
        XCTAssertLessThanOrEqual(aCapture.maxX, bCapture.minX + 0.01)
        let commonY = max(aRegistration.minY, bRegistration.minY)
            + min(aRegistration.height, bRegistration.height) / 2
        let aboveCaptureY = (localInputLane.minY + min(aCapture.minY, bCapture.minY)) / 2
        let aboveA = CGPoint(x: aCapture.midX, y: scope == .draft ? aboveCaptureY : aCapture.midY)
        let aboveB = CGPoint(x: bCapture.midX, y: scope == .draft ? aboveCaptureY : bCapture.midY)
        var lowerDraftY: CGFloat?
        if scope == .draft {
            XCTAssertLessThan(aboveA.y, aCapture.minY)
            XCTAssertLessThan(aboveB.y, bCapture.minY)
            XCTAssertTrue(localInputLane.contains(aboveA) && localInputLane.contains(aboveB),
                "Both styles admit these above-capture vertices in the real blue input lane")
            XCTAssertEqual(sourceCellA.union(sourceCellB), localInputLane,
                "The fixture's two complete admitted cells tile the row without a capture-padding gap")
            if style == .simpleChordSheet {
                let y = (max(aCapture.maxY, bCapture.maxY) + localInputLane.maxY) / 2
                XCTAssertGreaterThan(y, max(aCapture.maxY, bCapture.maxY))
                XCTAssertTrue(localInputLane.contains(CGPoint(x: aCapture.midX, y: y)))
                lowerDraftY = y
            }
        } else if let staff = a.staffFrame?.rect {
            XCTAssertLessThan(aboveA.y, staff.minY,
                "Page ink includes a painted vertex above the staff but inside its capture frame")
        }
        let left = CGPoint(x: sourcePage.minX + 32, y: aboveA.y)
        let middleA = CGPoint(x: aRegistration.midX, y: commonY)
        let middleB = CGPoint(x: bRegistration.midX, y: commonY)
        var plannedPoints = scope == .page
            ? [left, aboveA, middleA, CGPoint(x: (middleA.x + middleB.x) / 2, y: commonY), middleB, aboveB]
            : [aboveA, CGPoint(x: (aboveA.x + aboveB.x) / 2, y: aboveA.y), aboveB]
        if !usesOriginalMask && scope == .draft {
            // Continuous ordinary ink must begin safely inside the complete
            // admitted lane. The masked fixture's above-capture windows are
            // only two points tall; exposing its 8pt stroke would test an
            // unrelated blue-lane admission failure.
            plannedPoints = [middleA, middleB]
        }
        if usesOriginalMask, let y = lowerDraftY {
            plannedPoints.append(CGPoint(x: aboveB.x, y: y))
            plannedPoints.append(CGPoint(x: aboveA.x, y: y))
        }
        let oldScope = scope == .page ? beforeFrame : LeadSheetActiveInkScope.chordWritingFrame(for: before)
        let continuation = includesDraftContinuation
            ? CGPoint(x: aboveA.x, y: localInputLane.minY - 12) : nil
        let sourceContextBand = try chordContextBand(for: oldPage.index, in: before, canvas: oldScope)
        let halfGap = scope == .page || includesDraftContinuation
            ? CGPoint(x: scope == .page ? left.x : aboveA.x,
                y: (sourceContextBand.minY + oldPage.frame.minY) / 2 - beforeFrame.minY) : nil
        if let continuation, let halfGap {
            plannedPoints.insert(contentsOf: [halfGap, continuation, aboveA], at: 1)
        } else if scope == .page, let halfGap {
            plannedPoints.insert(contentsOf: [halfGap, left], at: 1)
        }
        let sourceTransform = CGAffineTransform(translationX: 11, y: -7)
        let originalToPage = sourceTransform
        let originalPoints = plannedPoints.map { $0.applying(originalToPage.inverted()) }
        let pageToScope = CGAffineTransform(translationX: beforeFrame.minX - oldScope.minX,
            y: beforeFrame.minY - oldScope.minY)
        let unmasked = stroke(points: originalPoints, seed: 77,
            transform: originalToPage.concatenating(pageToScope), size: CGSize(width: 8, height: 8))
        // Small windows lie on the original path, not merely in its bounding
        // box. The hole is nonrectangular and uses the original even-odd rule.
        let pageMask = UIBezierPath(rect: CGRect(x: aboveA.x - 2, y: aboveA.y - 1, width: 4, height: 2))
        pageMask.append(UIBezierPath(rect: CGRect(x: aboveB.x - 2, y: aboveB.y - 1, width: 4, height: 2)))
        let ribbonStart = scope == .page ? middleA.x + 8 : aboveA.x + 8
        let ribbonEnd = scope == .page ? middleB.x - 8 : aboveB.x - 8
        let ribbonY = scope == .page ? commonY : aboveA.y
        pageMask.append(UIBezierPath(rect: CGRect(x: ribbonStart, y: ribbonY - 1,
            width: ribbonEnd - ribbonStart, height: 2)))
        if scope == .page {
            pageMask.append(UIBezierPath(rect: CGRect(x: left.x - 2, y: left.y - 1, width: 4, height: 2)))
            let halfGap = try XCTUnwrap(halfGap)
            pageMask.append(UIBezierPath(rect: CGRect(x: halfGap.x - 1, y: halfGap.y - 1,
                width: 2, height: left.y - halfGap.y + 2)))
        }
        if let y = lowerDraftY {
            pageMask.append(UIBezierPath(rect: CGRect(x: aboveA.x - 2, y: y - 1, width: 4, height: 2)))
            pageMask.append(UIBezierPath(rect: CGRect(x: aboveB.x - 2, y: y - 1, width: 4, height: 2)))
            pageMask.append(UIBezierPath(rect: CGRect(x: ribbonStart, y: y - 1,
                width: ribbonEnd - ribbonStart, height: 2)))
        }
        if let continuation, let halfGap {
            let top = min(halfGap.y, continuation.y)
            pageMask.append(UIBezierPath(rect: CGRect(x: continuation.x - 1, y: top - 1,
                width: 2, height: aboveA.y - top + 2)))
        }
        let hole = UIBezierPath()
        let holeX = (ribbonStart + ribbonEnd) / 2
        hole.move(to: CGPoint(x: holeX - 2, y: ribbonY - 0.7))
        hole.addLine(to: CGPoint(x: holeX + 2, y: ribbonY - 0.7))
        hole.addLine(to: CGPoint(x: holeX, y: ribbonY + 0.7))
        hole.close()
        pageMask.append(hole)
        pageMask.usesEvenOddFillRule = true
        var inverse = originalToPage.inverted()
        let localMask = UIBezierPath(cgPath: try XCTUnwrap(pageMask.cgPath.copy(using: &inverse)))
        localMask.usesEvenOddFillRule = true
        let sourceStroke = PKStroke(ink: unmasked.ink, path: unmasked.path, transform: unmasked.transform,
            mask: usesOriginalMask ? localMask : nil, randomSeed: unmasked.randomSeed)
        let data = PKDrawing(strokes: [sourceStroke]).dataRepresentation()
        let canonical = try XCTUnwrap(PKDrawing(data: data).strokes.first)
        XCTAssertEqual(canonical.mask == nil, !usesOriginalMask,
            "The unmasked regression must actually create new owner clip masks")
        if scope == .draft {
            let admittedBounds = canonical.renderBounds.offsetBy(dx: oldScope.minX, dy: oldScope.minY)
            if let continuation {
                let firstPoint = try XCTUnwrap(canonical.path.first).location.applying(canonical.transform)
                let globalStart = CGPoint(x: firstPoint.x + oldScope.minX, y: firstPoint.y + oldScope.minY)
                XCTAssertTrue(sourceInputLane.contains(globalStart), "The continued stroke starts in admitted blue input")
                let globalContinuation = CGPoint(x: continuation.x + beforeFrame.minX,
                    y: continuation.y + beforeFrame.minY)
                XCTAssertFalse(sourceInputLane.contains(globalContinuation))
                XCTAssertTrue(oldScope.contains(globalContinuation),
                    "The above-blue continuation was visible in the actual original chord canvas")
                let halfGap = try XCTUnwrap(halfGap)
                let globalHalfGap = CGPoint(x: halfGap.x + beforeFrame.minX,
                    y: halfGap.y + beforeFrame.minY)
                XCTAssertFalse(oldPage.frame.contains(globalHalfGap),
                    "The continued path reaches the retained half-gap outside bare paper")
                XCTAssertTrue(sourceContextBand.contains(globalHalfGap))
                XCTAssertTrue(oldScope.contains(globalHalfGap),
                    "The half-gap continuation was visible in the original chord canvas")
                XCTAssertFalse(sourceInputLane.contains(globalHalfGap))
                XCTAssertTrue(oldScope.insetBy(dx: -0.01, dy: -0.01).contains(admittedBounds))
            } else {
                XCTAssertTrue(sourceInputLane.insetBy(dx: -0.01, dy: -0.01).contains(admittedBounds),
                    "Every original draft pixel starts inside the actual admitted blue input lane")
            }
        }
        if scope == .page {
            let halfGap = try XCTUnwrap(halfGap)
            let globalHalfGap = CGPoint(x: halfGap.x + beforeFrame.minX,
                y: halfGap.y + beforeFrame.minY)
            XCTAssertFalse(oldPage.frame.contains(globalHalfGap),
                "Free Ink includes a painted retained half-gap outside bare paper")
            XCTAssertTrue(sourceContextBand.contains(globalHalfGap))
            XCTAssertTrue(oldScope.contains(globalHalfGap))
            let visibleSourceBounds = canonical.renderBounds.offsetBy(dx: oldScope.minX, dy: oldScope.minY)
            XCTAssertTrue(oldScope.insetBy(dx: -0.01, dy: -0.01).contains(visibleSourceBounds))
            original.pageHandwrittenNotationData = data
            original.pageHandwrittenNotationCoordinateSpace = beforeSpace
        } else {
            original.pageHandwrittenChordData = data
            original.pageHandwrittenChordCoordinateSpace = PersistentInkCoordinateSpace(size: oldScope.size)
        }
        let mark = try sourceMark(in: original, layout: before, onPage: 1)
        original.freeInkArticulations = [mark]
        let frozen = original
        // Use real model adoption to create a legal target with A and B on
        // different papers. This isolates the remapper's general contract;
        // the dense case separately exercises confirmed public deletion/Undo.
        var candidate = original
        candidate.systems.removeFirst()
        XCTAssertTrue(candidate.adoptPaperMeasureLayout([
            [retainedIDs[0]: 0...1], [retainedIDs[1]: 0...1],
            [retainedIDs[2]: 0...0.5, retainedIDs[3]: 0.5...1]
        ]))
        for index in candidate.systems.indices { candidate.systems[index].startsNewPage = index > 0 }
        var geometry = candidate
        geometry.pageHandwrittenNotationData = nil
        geometry.pageHandwrittenChordData = nil
        geometry.freeInkArticulations = []
        let after = layout(geometry)
        XCTAssertEqual(after.pages.count, 3)
        let afterFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
        let newScope = scope == .page ? afterFrame : LeadSheetActiveInkScope.chordWritingFrame(for: after)
        let afterSpace = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: after, relativeTo: afterFrame))
        let targetA = try XCTUnwrap(afterSpace.measureAnchors?.first { $0.measureID == a.measureID })
        let targetB = try XCTUnwrap(afterSpace.measureAnchors?.first { $0.measureID == b.measureID })
        XCTAssertTrue(after.pages[0].systemIDs.contains(try XCTUnwrap(after.systems.first).id))
        XCTAssertTrue(after.pages[1].systemIDs.contains(after.systems[1].id))
        let result = ChartPageInkDeletion.remap(original: original, candidate: candidate,
            deletedPageIndices: [0], before: before, after: after)
        let chart = try XCTUnwrap(result.chart, result.reason ?? "Explicit retained areas need independent measure transforms")
        XCTAssertNil(result.reason)
        XCTAssertEqual(original, frozen)
        let outputData = try XCTUnwrap(scope == .page ? chart.pageHandwrittenNotationData : chart.pageHandwrittenChordData)
        let output = try PKDrawing(data: outputData)
        XCTAssertGreaterThanOrEqual(output.strokes.count, scope == .draft ? 2 : 3)
        let scopeToPage = CGAffineTransform(translationX: oldScope.minX - beforeFrame.minX,
            y: oldScope.minY - beforeFrame.minY)
        let pageToNewScope = CGAffineTransform(translationX: afterFrame.minX - newScope.minX,
            y: afterFrame.minY - newScope.minY)
        let archiveToPage = canonical.transform.concatenating(scopeToPage)
        var pathInverse = archiveToPage.inverted()
        let sourceRegion = try maskRegion(canonical)
        let ownerA = (scope == .draft ? CGPath(rect: sourceCellA, transform: nil) : ownerRegion(a))
            .intersection(CGPath(rect: sourcePage, transform: nil))
        let ownerB = (scope == .draft ? CGPath(rect: sourceCellB, transform: nil) : ownerRegion(b))
            .intersection(CGPath(rect: sourcePage, transform: nil))
        XCTAssertTrue(ownerA.intersection(ownerB).isEmpty, "The oracle's two authoritative regions do not overlap")
        let aRegion = sourceRegion.intersection(try XCTUnwrap(ownerA.copy(using: &pathInverse)))
        let bRegion = sourceRegion.intersection(try XCTUnwrap(ownerB.copy(using: &pathInverse)))
        XCTAssertFalse(aRegion.isEmpty)
        XCTAssertFalse(bRegion.isEmpty)
        let remainder = sourceRegion.subtracting(aRegion.union(bRegion))
        let targetCellA = try admittedDraftCell(for: a.measureID, in: after, relativeTo: afterFrame)
        let targetCellB = try admittedDraftCell(for: b.measureID, in: after, relativeTo: afterFrame)
        let aTransform = frameTransform(from: aRegistration,
            to: scope == .draft ? targetCellA : registrationFrame(targetA))
        let bTransform = frameTransform(from: bRegistration,
            to: scope == .draft ? targetCellB : registrationFrame(targetB))
        var expected = [ExpectedPartition(sourceRegion: aRegion,
            transform: archiveToPage.concatenating(aTransform).concatenating(pageToNewScope)),
            ExpectedPartition(sourceRegion: bRegion,
                transform: archiveToPage.concatenating(bTransform).concatenating(pageToNewScope))]
        if scope == .page {
            XCTAssertFalse(remainder.isEmpty, "Paper Free Ink outside the owned regions remains paper-owned")
            // Rank is explicit: retained old page 1 becomes page 0. Its complete
            // midpoint-bounded context preserves visible half-gap ink as well.
            let sourceContext = sourceContextBand
                .offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY)
            let targetContext = try chordContextBand(for: after.pages[0].index, in: after, canvas: newScope)
                .offsetBy(dx: -afterFrame.minX, dy: -afterFrame.minY)
            let paper = frameTransform(from: sourceContext, to: targetContext)
            expected.append(.init(sourceRegion: remainder,
                transform: archiveToPage.concatenating(paper).concatenating(pageToNewScope)))
            let halfGap = try XCTUnwrap(halfGap)
            if usesOriginalMask {
                let witness = CGPath(rect: CGRect(x: halfGap.x - 0.25, y: halfGap.y - 0.25,
                    width: 0.5, height: 0.5), transform: nil)
                let halfGapRegion = sourceRegion.intersection(try XCTUnwrap(witness.copy(using: &pathInverse)))
                XCTAssertFalse(halfGapRegion.isEmpty, "A Free Ink half-gap window is present in the canonical mask")
            } else {
                XCTAssertTrue(canonical.path.contains { $0.location.applying(archiveToPage) == halfGap },
                    "The unmasked fixture retains its deliberate half-gap source control point")
            }
            // The exact source-cell edge-grid tests prove ownership.
            // The full inverse-rendered bitmap below checks every painted
            // half-gap pixel without numerically repeating CGPath identities.
            let barePaperTransform = frameTransform(
                from: oldPage.frame.intersection(oldScope)
                    .offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY),
                to: after.pages[0].frame.intersection(newScope)
                    .offsetBy(dx: -afterFrame.minX, dy: -afterFrame.minY))
            XCTAssertLessThan(halfGap.applying(barePaperTransform).applying(pageToNewScope).y, 0,
                "Bare-paper registration would hide this previously visible Free Ink half-gap")
        } else if let continuation {
            XCTAssertFalse(remainder.isEmpty, "The above-blue continuation must not disappear from the test fixture")
            let sourceContext = sourceContextBand
                .offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY)
            let targetContext = try chordContextBand(for: after.pages[0].index, in: after, canvas: newScope)
                .offsetBy(dx: -afterFrame.minX, dy: -afterFrame.minY)
            XCTAssertFalse(sourceContext.isEmpty || targetContext.isEmpty)
            let contextTransform = frameTransform(from: sourceContext, to: targetContext)
            expected.append(.init(sourceRegion: remainder,
                transform: archiveToPage.concatenating(contextTransform).concatenating(pageToNewScope)))
            let rigidPaperY = continuation.y + beforeFrame.minY
                + after.pages[0].frame.minY - oldPage.frame.minY - newScope.minY
            XCTAssertLessThan(rigidPaperY, 0,
                "This first-page case would hide the continued ink under the former rigid-paper fallback")
            let halfGap = try XCTUnwrap(halfGap)
            let witness = CGPath(rect: CGRect(x: halfGap.x - 0.25, y: halfGap.y - 0.25,
                width: 0.5, height: 0.5), transform: nil)
            let halfGapRegion = sourceRegion.intersection(try XCTUnwrap(witness.copy(using: &pathInverse)))
            XCTAssertFalse(halfGapRegion.isEmpty, "A painted half-gap window is present in the canonical source mask")
            // Exact cell ownership plus the full rendered support check
            // establishes retention without a noisy Boolean subset identity.
            let bareContextTransform = frameTransform(
                from: oldPage.frame.intersection(oldScope)
                    .offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY),
                to: after.pages[0].frame.intersection(newScope)
                    .offsetBy(dx: -afterFrame.minX, dy: -afterFrame.minY))
            XCTAssertLessThan(halfGap.applying(bareContextTransform).applying(pageToNewScope).y, 0,
                "A bare-paper context affine would still hide the visible retained half-gap continuation")
        } else {
            XCTAssertTrue(sourceInputLane.insetBy(dx: -0.01, dy: -0.01).contains(
                canonical.renderBounds.offsetBy(dx: oldScope.minX, dy: oldScope.minY)),
                "The complete real admitted source extent remains within the blue lane")
        }
        // Independent exact source-domain arrangement; capture/staff bases
        // claim before below allowances, then the rank-paper remainder.
        let coverageBand = try OwnerCoverageRect(sourceContextBand
            .offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY))
        var coverageClaims: [OwnerCoverageClaim] = []
        if scope == .draft {
            coverageClaims = [OwnerCoverageClaim(bounds: try OwnerCoverageRect(sourceCellA), owner: 0),
                OwnerCoverageClaim(bounds: try OwnerCoverageRect(sourceCellB), owner: 1)]
        } else {
            for (owner, anchor) in [a, b].enumerated() {
                coverageClaims.append(OwnerCoverageClaim(bounds: try OwnerCoverageRect(anchor.frame.rect), owner: owner))
                if let staff = anchor.staffFrame {
                    coverageClaims.append(OwnerCoverageClaim(bounds: try OwnerCoverageRect(staff.rect), owner: owner))
                }
            }
            for (owner, anchor) in [a, b].enumerated() {
                let frame = registrationFrame(anchor)
                let below = CGRect(x: frame.minX, y: frame.maxY, width: frame.width, height: min(64, frame.height))
                coverageClaims.append(OwnerCoverageClaim(bounds: try OwnerCoverageRect(below), owner: owner))
            }
        }
        let coverageDomains = expected.indices.map { index in
            ownerCoverageDomains(in: coverageBand, claims: coverageClaims, owner: index < 2 ? index : nil)
        }
        try assertFragmentSourcesAndOwners(output.strokes, original: canonical, expected: expected)
        try assertWholeBitmapSupport(output.strokes, original: canonical,
            sourceTransform: archiveToPage,
            context: "style=\(style.rawValue) scope=\(String(describing: scope)) "
                + "continued=\(includesDraftContinuation) originalMask=\(usesOriginalMask)")
        let targetCanvas = CGRect(origin: .zero, size: newScope.size).insetBy(dx: -0.01, dy: -0.01)
        for fragment in output.strokes {
            XCTAssertTrue(targetCanvas.contains(fragment.renderBounds),
                "Every retained fragment stays visible inside its actual destination canvas")
            let owner = expected.indices.first { sameTransform(fragment.transform, expected[$0].transform) }
            let index = try XCTUnwrap(owner)
            try assertPaintedOwner(fragment, sourceDomains: coverageDomains[index],
                sourceTransform: archiveToPage,
                context: "style=\(style.rawValue) scope=\(String(describing: scope)) "
                    + "continued=\(includesDraftContinuation) originalMask=\(usesOriginalMask) owner=\(index)")
        }
        let kept = try XCTUnwrap(chart.freeInkArticulations.first)
        XCTAssertEqual(kept.id, mark.id)
        XCTAssertEqual(kept.sourceInkData, mark.sourceInkData, "Converted archives are opaque source objects, not raw page strokes")
        XCTAssertEqual(kept.sourceCoordinateSpace, mark.sourceCoordinateSpace)
        XCTAssertEqual(kept.measureID, mark.measureID)
        XCTAssertEqual(kept.attachment, mark.attachment)
        let keptTarget = try XCTUnwrap(FreeInkArticulationPlacement.target(for: kept, chart: chart, pageLayout: after))
        XCTAssertTrue(after.pages[0].frame.contains(keptTarget.center))
        XCTAssertEqual(try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(chart)), chart)
    }

    private func fixture(_ style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic partition regression", measureCount: 6, layoutStyle: style)
        let ids = chart.measures.map(\.id)
        XCTAssertTrue(chart.adoptPaperMeasureLayout((0..<3).map { row in
            [ids[row * 2]: 0...0.5, ids[row * 2 + 1]: 0.5...1]
        }))
        for row in chart.systems.indices {
            chart.systems[row].startsNewPage = row > 0
            for index in chart.systems[row].measures.indices { chart.systems[row].measures[index].authoringState = .committed }
        }
        for id in ids {
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C7"), rawInput: "C7", to: id, atFraction: 0))
        }
        XCTAssertEqual(layout(chart).pages.count, 3)
        return chart
    }

    private func sourceMark(in chart: Chart, layout: LeadSheetPageLayout, onPage pageIndex: Int) throws -> FreeInkArticulation {
        let page = layout.pages[pageIndex]
        let row = try XCTUnwrap(layout.systems.first { page.systemIDs.contains($0.id) })
        let id = try XCTUnwrap(row.measures.first?.sourceMeasureID)
        let chord = try XCTUnwrap(chart.measure(id: id)?.chordEvents.first)
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let space = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: layout, relativeTo: frame))
        let anchor = try XCTUnwrap(space.measureAnchors?.first { $0.measureID == id })
        let point = CGPoint(x: anchor.frame.rect.midX, y: anchor.frame.rect.midY)
        let source = PKDrawing(strokes: [stroke(points: [point, CGPoint(x: point.x + 5, y: point.y + 2)], seed: 9901)])
        let paperPoint = try XCTUnwrap(FreeInkArticulationPlacement.pagePoint(at:
            CGPoint(x: source.bounds.midX + frame.minX, y: source.bounds.midY + frame.minY), pageLayout: layout))
        return FreeInkArticulation(kind: .accent, measureID: id, sourceInkData: source.dataRepresentation(),
            sourceCoordinateSpace: PersistentInkCoordinateSpace(width: space.width, height: space.height,
                measureAnchors: [anchor], engravingPreset: space.engravingPreset),
            attachment: .chord(id: chord.id), sourcePagePoint: paperPoint)
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
    }

    private func registrationFrame(_ anchor: PersistentInkMeasureAnchor) -> CGRect {
        (anchor.staffFrame ?? anchor.frame).rect
    }

    private func ownerRegion(_ anchor: PersistentInkMeasureAnchor) -> CGPath {
        let capture = CGPath(rect: anchor.frame.rect, transform: nil)
        guard let staff = anchor.staffFrame else { return capture }
        return capture.union(CGPath(rect: staff.rect, transform: nil))
    }

    /// Independent geometry oracle: complete admitted cells split at actual
    /// staff/barline X positions. Contiguous explicit fallback targets own the
    /// full union, including the row's input margins and tail.
    private func admittedDraftCell(for id: UUID, in page: LeadSheetPageLayout,
        relativeTo frame: CGRect) throws -> CGRect {
        let row = try XCTUnwrap(page.systems.first { system in
            system.measures.contains { $0.chordInkTargetMeasureID == id }
        })
        let lane = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemInputFrame(
            for: row, paperFrame: page.paperFrame(for: row)))
        let measures = row.measures.filter { $0.chordInkTargetMeasureID != nil }
            .sorted { $0.leadingBarlineX < $1.leadingBarlineX }
        var owned = CGRect.null
        var hadOwner = false
        var leftOwner = false
        for index in measures.indices {
            let left = index == 0 ? lane.minX : max(lane.minX, measures[index].leadingBarlineX)
            let right = index + 1 < measures.count ? min(lane.maxX, measures[index + 1].leadingBarlineX) : lane.maxX
            XCTAssertGreaterThan(right, left)
            if measures[index].chordInkTargetMeasureID == id {
                XCTAssertFalse(leftOwner, "The fixture uses one contiguous explicit owner interval")
                owned = owned.union(CGRect(x: left, y: lane.minY, width: right - left, height: lane.height))
                hadOwner = true
            } else if hadOwner { leftOwner = true }
        }
        XCTAssertFalse(owned.isNull || owned.isEmpty)
        return owned.offsetBy(dx: -frame.minX, dy: -frame.minY)
    }

    /// Rank-paper context spans the full retained half-gaps, clipped only to
    /// the actual ink canvas. First/last bounds come from the canvas itself,
    /// never the source stroke bounds or the bare paper rectangle.
    private func chordContextBand(for pageIndex: Int, in page: LeadSheetPageLayout,
        canvas: CGRect) throws -> CGRect {
        let offset = try XCTUnwrap(page.pages.firstIndex { $0.index == pageIndex })
        let paper = page.pages[offset]
        let top = offset == 0 ? canvas.minY
            : (page.pages[offset - 1].frame.maxY + paper.frame.minY) / 2
        let bottom = offset + 1 == page.pages.count ? canvas.maxY
            : (paper.frame.maxY + page.pages[offset + 1].frame.minY) / 2
        let band = CGRect(x: canvas.minX, y: top, width: canvas.width, height: bottom - top)
            .intersection(canvas)
        XCTAssertFalse(band.isNull || band.isEmpty)
        return band
    }

    private func frameTransform(from source: CGRect, to target: CGRect) -> CGAffineTransform {
        let sx = target.width / source.width, sy = target.height / source.height
        return CGAffineTransform(a: sx, b: 0, c: 0, d: sy,
            tx: target.minX - source.minX * sx, ty: target.minY - source.minY * sy)
    }

    private func stroke(points: [CGPoint], seed: UInt32, transform: CGAffineTransform = .identity,
        size: CGSize = CGSize(width: 4, height: 4)) -> PKStroke {
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            if #available(iOS 26.0, *) {
                return PKStrokePoint(location: point, timeOffset: Double(index) * 0.125, size: size,
                    opacity: 1, force: 0.75, azimuth: 0.25, altitude: .pi / 3,
                    secondaryScale: 0.8, threshold: 0.2)
            }
            return PKStrokePoint(location: point, timeOffset: Double(index) * 0.125, size: size,
                opacity: 1, force: 0.75, azimuth: 0.25, altitude: .pi / 3, secondaryScale: 0.8)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 731))
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: transform, mask: nil, randomSeed: seed)
    }

    private func maskRegion(_ stroke: PKStroke) throws -> CGPath {
        if let mask = stroke.mask {
            return mask.cgPath.normalized(using: mask.usesEvenOddFillRule ? .evenOdd : .winding)
        }
        var inverse = stroke.transform.inverted()
        return CGPath(rect: stroke.renderBounds, transform: &inverse).normalized()
    }

    /// Source ownership coverage is proved by the independent exact-edge-grid
    /// tests on SourceCell, not repeated approximate CGPath Boolean identities.
    /// This checks every resulting source object and expected destination, while
    /// the whole-bitmap oracle below checks every actually painted source pixel.
    private func assertFragmentSourcesAndOwners(_ fragments: [PKStroke], original: PKStroke,
        expected: [ExpectedPartition], file: StaticString = #filePath, line: UInt = #line) throws {
        var ownerCounts = expected.map { _ in 0 }
        for fragment in fragments {
            assertSourceMetadata(fragment, equals: original, file: file, line: line)
            let matches = expected.indices.filter { sameTransform(fragment.transform, expected[$0].transform) }
            XCTAssertEqual(matches.count, 1, "Each fragment has one independently derived destination transform", file: file, line: line)
            let index = try XCTUnwrap(matches.first, file: file, line: line)
            ownerCounts[index] += 1
        }
        for count in ownerCounts {
            XCTAssertGreaterThan(count, 0, "Every painted expected owner retains a source fragment", file: file, line: line)
        }
    }

    /// Native clipping preserves source/ownership, while assigning even the
    /// original mask through PencilKit's public setter can re-tessellate its
    /// contour. A geometrically identity setter reference isolates that native
    /// operation without a numeric allowance or a fixed expected pixel count.
    /// BOTH untouched-source support and exact canonical-reference alpha are
    /// required. Alpha contributions are per original and NEVER clamped, so
    /// duplicated opaque coverage cannot hide under saturation.
    private func assertWholeBitmapSupport(_ fragments: [PKStroke], original: PKStroke,
        sourceTransform: CGAffineTransform, context: String,
        file: StaticString = #filePath, line: UInt = #line) throws {
        var restoredOriginal = original
        restoredOriginal.transform = sourceTransform
        let restored = fragments.map { source -> PKStroke in
            var fragment = source
            fragment.transform = sourceTransform
            return fragment
        }
        let extent = restoredOriginal.renderBounds.insetBy(dx: -2, dy: -2).integral
        let scale: CGFloat = 4
        let sourceImage = PKDrawing(strokes: [restoredOriginal]).image(from: extent, scale: scale)
        let sourceCG = try XCTUnwrap(sourceImage.cgImage, file: file, line: line)
        let count = sourceCG.width * sourceCG.height
        XCTAssertLessThanOrEqual(count, 16_000_000,
            "The synthetic renderer check must remain bounded", file: file, line: line)
        guard count <= 16_000_000 else { throw NSError(domain: "SyntheticInkRendererEvidence", code: 1) }
        let sourcePixels = try rgbaPixels(sourceCG)

        // Public identity operation: same original source mask, no Boolean
        // operation, no ownership cut, no geometry/opacity change. Preserve
        // source parameters and verify its painted support before using alpha.
        let originalMask = original.mask
        var setterReference = original
        setterReference.mask = originalMask
        let canonicalDrawing = try PKDrawing(data: PKDrawing(strokes: [setterReference]).dataRepresentation())
        XCTAssertEqual(canonicalDrawing.strokes.count, 1, file: file, line: line)
        var canonical = try XCTUnwrap(canonicalDrawing.strokes.first, file: file, line: line)
        assertSourceMetadata(canonical, equals: original, file: file, line: line)
        canonical.transform = sourceTransform
        XCTAssertTrue(extent.contains(canonical.renderBounds),
            "The identity control must stay within the complete bounded renderer window", file: file, line: line)
        let canonicalImage = PKDrawing(strokes: [canonical]).image(from: extent, scale: scale)
        let canonicalCG = try XCTUnwrap(canonicalImage.cgImage, file: file, line: line)
        XCTAssertEqual(canonicalCG.width, sourceCG.width, file: file, line: line)
        XCTAssertEqual(canonicalCG.height, sourceCG.height, file: file, line: line)
        guard canonicalCG.width == sourceCG.width, canonicalCG.height == sourceCG.height else { return }
        let canonicalPixels = try rgbaPixels(canonicalCG)
        var referenceMissing = 0, referenceAdded = 0, referenceAlphaChanges = 0
        for pixel in 0..<count {
            let index = pixel * 4 + 3
            let first = sourcePixels[index], second = canonicalPixels[index]
            if first > 0 && second == 0 { referenceMissing += 1 }
            if first == 0 && second > 0 { referenceAdded += 1 }
            if first != second { referenceAlphaChanges += 1 }
        }
        let referenceSummary = "IDENTITY original-mask native setter \(context): pixels=\(count), "
            + "missingSupport=\(referenceMissing), addedSupport=\(referenceAdded), "
            + "alphaRetessellated=\(referenceAlphaChanges)"
        XCTAssertEqual(referenceMissing, 0, referenceSummary, file: file, line: line)
        XCTAssertEqual(referenceAdded, 0, referenceSummary, file: file, line: line)

        var sums = [UInt32](repeating: 0, count: count)
        var contributors = [UInt16](repeating: 0, count: count)
        for fragment in restored {
            let image = PKDrawing(strokes: [fragment]).image(from: extent, scale: scale)
            let cg = try XCTUnwrap(image.cgImage, file: file, line: line)
            XCTAssertEqual(cg.width, sourceCG.width, file: file, line: line)
            XCTAssertEqual(cg.height, sourceCG.height, file: file, line: line)
            guard cg.width == sourceCG.width, cg.height == sourceCG.height else { continue }
            let pixels = try rgbaPixels(cg)
            for pixel in 0..<count {
                let alpha = UInt32(pixels[pixel * 4 + 3])
                sums[pixel] += alpha
                if alpha > 0 { contributors[pixel] += 1 }
            }
        }
        var missing = 0, added = 0, changedCanonicalAlpha = 0, deficient = 0, excess = 0, above255 = 0
        var maximumDeficit = 0, maximumExcess = 0
        var maximumSum: UInt32 = 0, maximumContributors: UInt16 = 0
        var firstDifferences: [String] = []
        for pixel in 0..<count {
            let index = pixel * 4 + 3
            let untouchedAlpha = Int(sourcePixels[index])
            let expectedAlpha = Int(canonicalPixels[index])
            let actualAlpha = Int(sums[pixel])
            if untouchedAlpha > 0 && actualAlpha == 0 { missing += 1 }
            if untouchedAlpha == 0 && actualAlpha > 0 { added += 1 }
            if actualAlpha < expectedAlpha { deficient += 1 }
            if actualAlpha > expectedAlpha { excess += 1 }
            if actualAlpha > 255 { above255 += 1 }
            maximumDeficit = max(maximumDeficit, expectedAlpha - actualAlpha)
            maximumExcess = max(maximumExcess, actualAlpha - expectedAlpha)
            maximumSum = max(maximumSum, sums[pixel])
            maximumContributors = max(maximumContributors, contributors[pixel])
            if actualAlpha != expectedAlpha {
                changedCanonicalAlpha += 1
                if firstDifferences.count < 24 {
                    firstDifferences.append("index=\(pixel) untouched=\(untouchedAlpha) "
                        + "nativeReference=\(expectedAlpha) actualSum=\(actualAlpha) active=\(contributors[pixel])")
                }
            }
        }
        let summary = "4x native-reference source coverage \(context): pixels=\(count), "
            + "missingSupport=\(missing), addedSupport=\(added), changedCanonicalAlpha=\(changedCanonicalAlpha), "
            + "deficient=\(deficient), excess=\(excess), above255=\(above255), "
            + "maxDeficit=\(maximumDeficit), maxExcess=\(maximumExcess), maxUnclampedSum=\(maximumSum), "
            + "maxContributors=\(maximumContributors), differences=[\(firstDifferences.joined(separator: "; "))]"
        print(referenceSummary)
        print(summary)
        XCTContext.runActivity(named: "Exact native mask reference and untouched source support") { activity in
            let text = XCTAttachment(string: referenceSummary + "\n" + summary)
            text.lifetime = .keepAlways
            activity.add(text)
            let reconstructed = PKDrawing(strokes: restored).image(from: extent, scale: scale)
            for (name, image) in [("untouched-source", sourceImage), ("identity-native-mask-reference", canonicalImage),
                ("inverse-projected-fragments-source-over", reconstructed)] {
                let attachment = XCTAttachment(image: image)
                attachment.name = name
                attachment.lifetime = .keepAlways
                activity.add(attachment)
            }
        }
        XCTAssertEqual(missing, 0, summary, file: file, line: line)
        XCTAssertEqual(added, 0, summary, file: file, line: line)
        XCTAssertEqual(changedCanonicalAlpha, 0, summary, file: file, line: line)
    }

    private func assertOriginalMask(_ actual: PKStroke, equals original: PKStroke,
        file: StaticString = #filePath, line: UInt = #line) {
        if let first = actual.mask, let second = original.mask {
            XCTAssertTrue(CFEqual(first.cgPath, second.cgPath),
                "An unsplit original mask must remain exact through native affine/archive round trips", file: file, line: line)
            XCTAssertEqual(first.usesEvenOddFillRule, second.usesEvenOddFillRule, file: file, line: line)
        } else {
            XCTAssertEqual(actual.mask == nil, original.mask == nil, file: file, line: line)
        }
    }

    private func rgbaPixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try XCTUnwrap(CGContext(data: storage.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.setBlendMode(.copy)
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height)))
        }
        return bytes
    }

    private func assertSourceMetadata(_ actual: PKStroke, equals source: PKStroke,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.ink.inkType, source.ink.inkType, file: file, line: line)
        XCTAssertTrue(actual.ink.color.isEqual(source.ink.color), file: file, line: line)
        XCTAssertEqual(actual.randomSeed, source.randomSeed, file: file, line: line)
        XCTAssertEqual(actual.path.creationDate, source.path.creationDate, file: file, line: line)
        XCTAssertEqual(actual.path.count, source.path.count, file: file, line: line)
        for (a, b) in zip(actual.path, source.path) {
            XCTAssertEqual(a.location, b.location, file: file, line: line)
            XCTAssertEqual(a.timeOffset, b.timeOffset, file: file, line: line)
            XCTAssertEqual(a.size, b.size, file: file, line: line)
            XCTAssertEqual(a.opacity, b.opacity, file: file, line: line)
            XCTAssertEqual(a.force, b.force, file: file, line: line)
            XCTAssertEqual(a.azimuth, b.azimuth, file: file, line: line)
            XCTAssertEqual(a.altitude, b.altitude, file: file, line: line)
            XCTAssertEqual(a.secondaryScale, b.secondaryScale, file: file, line: line)
            if #available(iOS 26.0, *) { XCTAssertEqual(a.threshold, b.threshold, file: file, line: line) }
        }
    }

    private func sameTransform(_ a: CGAffineTransform, _ b: CGAffineTransform) -> Bool {
        zip([a.a, a.b, a.c, a.d, a.tx, a.ty], [b.a, b.b, b.c, b.d, b.tx, b.ty])
            .allSatisfy { pair in abs(pair.0 - pair.1) < 0.0001 }
    }

    private func assertTransform(_ actual: CGAffineTransform, equals expected: CGAffineTransform,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(sameTransform(actual, expected), "The original stroke receives exactly its proved transform", file: file, line: line)
    }
}
// OFF-REPOSITORY proposal. Integrate within the existing native test file.
// Assumes its existing CoreGraphics, PencilKit, UIKit and XCTest imports.
// The original exact source-cell proof, source metadata checks, whole-bitmap
// support evidence and actual-canvas bounds assertion remain separate.
extension ChartPageInkDeletionPartitionTests {
    private struct OwnerCoverageRect {
        let x0: CGFloat
        let x1: CGFloat
        let y0: CGFloat
        let y1: CGFloat

        init(_ rect: CGRect) throws {
            guard [rect.minX, rect.maxX, rect.minY, rect.maxY].allSatisfy(\.isFinite),
                rect.minX < rect.maxX, rect.minY < rect.maxY else { throw OwnerCoverageError.invalidDomain }
            x0 = rect.minX; x1 = rect.maxX; y0 = rect.minY; y1 = rect.maxY
        }

        init(x0: CGFloat, x1: CGFloat, y0: CGFloat, y1: CGFloat) {
            self.x0 = x0; self.x1 = x1; self.y0 = y0; self.y1 = y1
        }
    }

    private struct OwnerCoverageClaim {
        let bounds: OwnerCoverageRect
        let owner: Int
    }

    /// Independent full edge arrangement. Call with every source capture/staff
    /// base first, then every below-staff allowance, in the documented priority.
    /// DRAFT claims are the complete admitted input cells. `owner: nil` selects
    /// the source-band remainder; no production partition helper is called.
    private func ownerCoverageDomains(in band: OwnerCoverageRect,
        claims: [OwnerCoverageClaim], owner: Int?) -> [OwnerCoverageRect] {
        var xs = [band.x0, band.x1], ys = [band.y0, band.y1]
        for claim in claims {
            xs += [max(band.x0, min(band.x1, claim.bounds.x0)),
                max(band.x0, min(band.x1, claim.bounds.x1))]
            ys += [max(band.y0, min(band.y1, claim.bounds.y0)),
                max(band.y0, min(band.y1, claim.bounds.y1))]
        }
        xs = Array(Set(xs)).sorted(); ys = Array(Set(ys)).sorted()
        var result: [OwnerCoverageRect] = []
        for xi in 0..<(xs.count - 1) {
            for yi in 0..<(ys.count - 1) {
                let tile = OwnerCoverageRect(x0: xs[xi], x1: xs[xi + 1], y0: ys[yi], y1: ys[yi + 1])
                let assigned = claims.first {
                    $0.bounds.x0 <= tile.x0 && tile.x1 <= $0.bounds.x1
                        && $0.bounds.y0 <= tile.y0 && tile.y1 <= $0.bounds.y1
                }?.owner
                if assigned == owner { result.append(tile) }
            }
        }
        return result
    }

    /// Restore only the affine to the original page-local coordinate grid.
    /// In this test sourceTransform is archiveToPage. Exact source metadata and
    /// expected FINAL affine are checked separately, tying this source clip to
    /// its real destination. Keep the existing actual destination-canvas bound.
    /// This never substitutes freshly measured target capture geometry for the
    /// actual image of a source capture/staff/allowance owner.
    private func assertPaintedOwner(_ fragment: PKStroke, sourceDomains: [OwnerCoverageRect],
        sourceTransform: CGAffineTransform, context: String,
        file: StaticString = #filePath, line: UInt = #line) throws {
        var restored = fragment
        restored.transform = sourceTransform
        let scale: CGFloat = 4
        let bounds = restored.renderBounds
        guard !bounds.isNull, !bounds.isInfinite,
            [bounds.minX, bounds.maxX, bounds.minY, bounds.maxY].allSatisfy(\.isFinite),
            bounds.width > 0, bounds.height > 0 else {
            throw OwnerCoverageError.invalidRenderBounds
        }
        // One guard pixel captures edge antialiasing. It is a raster window,
        // never an ownership tolerance or the ownership proof itself.
        let x0 = (floor(bounds.minX * scale) - 1) / scale
        let y0 = (floor(bounds.minY * scale) - 1) / scale
        let x1 = (ceil(bounds.maxX * scale) + 1) / scale
        let y1 = (ceil(bounds.maxY * scale) + 1) / scale
        let extent = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        let width = Int((x1 - x0) * scale), height = Int((y1 - y0) * scale)
        guard width > 0, height > 0, width <= 16_000_000 / height else {
            throw OwnerCoverageError.excessiveSyntheticRaster
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale; format.opaque = false; format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: extent.size, format: format)
        let native = PKDrawing(strokes: [restored]).image(from: extent, scale: scale)
        // UIKit normalizes the native UIImage into the very same top-left
        // point grid used below for the classifier image. Both then use the
        // same CGImage->RGBA conversion, so no byte-row/Y flip is guessed.
        let actualImage = renderer.image { output in
            output.cgContext.setBlendMode(.copy)
            output.cgContext.interpolationQuality = .none
            native.draw(in: CGRect(origin: .zero, size: extent.size))
        }
        let ownerImage = ownerCoverageClassificationImage(sourceDomains, renderer: renderer,
            extent: extent, width: width, height: height, scale: scale)
        let actual = try ownerCoverageRGBA(actualImage, width: width, height: height)
        let ownerMask = try ownerCoverageRGBA(ownerImage, width: width, height: height)
        var painted = 0, outsideOwner = 0
        for pixel in 0..<(width * height) where actual[pixel * 4 + 3] != 0 {
            painted += 1
            if ownerMask[pixel * 4 + 3] == 0 { outsideOwner += 1 }
        }
        let evidence = "4x CLOSED pixel-footprint ownership: \(context), "
            + "painted=\(painted), outsideOwner=\(outsideOwner)"
        XCTAssertEqual(outsideOwner, 0, evidence, file: file, line: line)
    }

    /// An opaque whole-pixel block classifies every pixel whose CLOSED full
    /// footprint intersects a domain. A pixel ending exactly at owner x=98
    /// belongs to the classifier (e.g. [97.75,98] at4x); the next pixel away does
    /// not. This is the explicit raster footprint, not a .02pt product allowance.
    private func ownerCoverageClassificationImage(_ domains: [OwnerCoverageRect],
        renderer: UIGraphicsImageRenderer, extent: CGRect, width: Int, height: Int,
        scale: CGFloat) -> UIImage {
        renderer.image { output in
            output.cgContext.setAllowsAntialiasing(false)
            output.cgContext.setShouldAntialias(false)
            output.cgContext.setBlendMode(.copy)
            output.cgContext.setFillColor(UIColor.white.cgColor)
            for domain in domains {
                guard let columns = ownerCoveragePixelSpan(lower: domain.x0, upper: domain.x1,
                    origin: extent.minX, count: width, scale: scale),
                    let rows = ownerCoveragePixelSpan(lower: domain.y0, upper: domain.y1,
                        origin: extent.minY, count: height, scale: scale) else { continue }
                output.cgContext.fill(CGRect(x: CGFloat(columns.lowerBound) / scale,
                    y: CGFloat(rows.lowerBound) / scale, width: CGFloat(columns.count) / scale,
                    height: CGFloat(rows.count) / scale))
            }
        }
    }

    private func ownerCoveragePixelSpan(lower: CGFloat, upper: CGFloat, origin: CGFloat,
        count: Int, scale: CGFloat) -> ClosedRange<Int>? {
        let end = origin + CGFloat(count) / scale
        guard lower <= end, origin <= upper else { return nil }
        let lo = max(origin, lower), hi = min(end, upper)
        var first = max(0, min(count - 1, Int(ceil((lo - origin) * scale)) - 1))
        var last = max(0, min(count - 1, Int(floor((hi - origin) * scale))))
        // Verify endpoint inequalities directly, including exact-edge contact;
        // analytic index rounding cannot silently gain/drop a boundary pixel.
        while first > 0 && origin + CGFloat(first) / scale >= lo { first -= 1 }
        while first < count && origin + CGFloat(first + 1) / scale < lo { first += 1 }
        while last + 1 < count && origin + CGFloat(last + 1) / scale <= hi { last += 1 }
        while last >= 0 && origin + CGFloat(last) / scale > hi { last -= 1 }
        return first <= last ? first...last : nil
    }

    private func ownerCoverageRGBA(_ image: UIImage, width: Int, height: Int) throws -> [UInt8] {
        let cgImage = try XCTUnwrap(image.cgImage)
        guard cgImage.width == width, cgImage.height == height else { throw OwnerCoverageError.rasterGridChanged }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { storage in
            let cg = try XCTUnwrap(CGContext(data: storage.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            cg.setBlendMode(.copy); cg.interpolationQuality = .none
            cg.draw(cgImage, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        }
        return bytes
    }

    private enum OwnerCoverageError: Error {
        case invalidDomain, invalidRenderBounds, excessiveSyntheticRaster, rasterGridChanged
    }
}

#endif
