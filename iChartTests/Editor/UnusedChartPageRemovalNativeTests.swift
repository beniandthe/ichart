#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Synthetic native archives only. These are model/layout preservation checks,
/// not physical Pencil or private-chart evidence.
@MainActor
final class UnusedChartPageRemovalNativeTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let pageSize = CGSize(width: 932, height: 1_400)

    func testFirstPageInkAndOldCanvasCapacityAllowOnlyTheEmptyTrailingPageToBeRemoved() throws {
        for style in styles {
            for hasInk in [false, true] {
                let fixture = try twoPageFixture(style)
                var chart = fixture.chart
                // Capacity describes the old two-page canvas; it is not ink.
                chart.pageHandwrittenNotationCoordinateSpace = fixture.space
                let sourceDrawing = drawing(at: fixture.firstStaffPoint, seed: 731)
                if hasInk {
                    XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(sourceDrawing.dataRepresentation(),
                        coordinateSpace: fixture.space))
                }
                let original = chart
                let review = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                XCTAssertEqual(review.pageLayout.pages.count, 2)
                XCTAssertEqual(review.removablePageIndex, 1, "\(style), ink=\(hasInk)")
                XCTAssertTrue(try XCTUnwrap(review.pages.first { $0.index == 1 }).canDelete)
                XCTAssertTrue(review.pages.filter { $0.index != 1 }.allSatisfy { !$0.canDelete })

                let undo = try XCTUnwrap(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review))

                XCTAssertEqual(chart.measures.map(\.id), fixture.firstMeasureIDs)
                XCTAssertFalse(chart.measures.isEmpty)
                XCTAssertEqual(chart.measures, original.measures.filter { fixture.firstMeasureIDs.contains($0.id) })
                XCTAssertEqual(chart.pageHandwrittenNotationData, original.pageHandwrittenNotationData)
                XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, original.pageHandwrittenNotationCoordinateSpace)
                XCTAssertEqual(chart.pageHandwrittenChordData, original.pageHandwrittenChordData)
                XCTAssertEqual(chart.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
                XCTAssertEqual(chart.roadmapObjects, original.roadmapObjects)
                XCTAssertEqual(chart.cueTexts, original.cueTexts)
                let after = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
                XCTAssertEqual(after.pageLayout.pages.count, 1)
                XCTAssertNil(after.removablePageIndex)
                assertFirstPageGeometry(before: review.pageLayout, after: after.pageLayout)
                let saved = try reopen(chart)
                XCTAssertEqual(saved, chart, "Reopen must preserve the native source archives exactly")
                XCTAssertEqual(UnusedChartPageRemovalPolicy.review(for: saved, pageSize: pageSize).pageLayout.pages.count, 1)
                if hasInk {
                    let archived = try PKDrawing(data: XCTUnwrap(saved.pageHandwrittenNotationData))
                    let frame = LeadSheetActiveInkScope.pageWritingFrame(for: after.pageLayout)
                    let target = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                        for: after.pageLayout, relativeTo: frame))
                    let projected = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(archived,
                        sourceCoordinateSpace: saved.pageHandwrittenNotationCoordinateSpace,
                        targetCoordinateSpace: target)
                    assertSameStrokes(projected, sourceDrawing)
                }
                XCTAssertTrue(UnusedChartPageRemovalPolicy.undoRemoval(in: &chart, undo: undo))
                // Undo is an edit, so its timestamp may advance; document
                // content, archive bytes and every source identity must match.
                chart.updatedAt = original.updatedAt
                XCTAssertEqual(chart, original)
            }
        }
    }

    func testNativeInkOnTrailingPaperItsGapOrAcrossPagesAndPendingChordInkBlocksRemoval() throws {
        enum Occupancy: CaseIterable {
            case trailingPaper, trailingPaperOutsideInkCanvas, interpageGap, crossPageStroke, pendingChord
        }
        for style in styles {
            for occupancy in Occupancy.allCases {
                let fixture = try twoPageFixture(style)
                var chart = fixture.chart
                let first = try XCTUnwrap(fixture.layout.pages.first)
                let last = try XCTUnwrap(fixture.layout.pages.last)
                switch occupancy {
                case .trailingPaper:
                    let point = CGPoint(x: last.frame.midX, y: last.frame.maxY - 55)
                    chart.setPageHandwrittenNotationDrawing(drawing(at: local(point, in: fixture.writingFrame),
                        seed: 732).dataRepresentation(), coordinateSpace: fixture.space)
                case .trailingPaperOutsideInkCanvas:
                    let point = CGPoint(x: last.frame.midX,
                        y: (fixture.writingFrame.maxY + last.frame.maxY) / 2)
                    let ink = drawing(at: local(point, in: fixture.writingFrame), seed: 739)
                    let paperBounds = ink.bounds.offsetBy(dx: fixture.writingFrame.minX,
                        dy: fixture.writingFrame.minY)
                    XCTAssertTrue(last.frame.contains(paperBounds), "The stroke is on real trailing paper")
                    XCTAssertGreaterThan(paperBounds.minY, fixture.writingFrame.maxY,
                        "This ink lies beyond the inset canvas, even if its projected points stay unchanged")
                    chart.setPageHandwrittenNotationDrawing(ink.dataRepresentation(), coordinateSpace: fixture.space)
                case .interpageGap:
                    let point = CGPoint(x: last.frame.midX, y: (first.frame.maxY + last.frame.minY) / 2)
                    chart.setPageHandwrittenNotationDrawing(drawing(at: local(point, in: fixture.writingFrame),
                        seed: 733).dataRepresentation(), coordinateSpace: fixture.space)
                case .crossPageStroke:
                    let points = [CGPoint(x: last.frame.midX, y: first.frame.maxY - 12),
                        CGPoint(x: last.frame.midX, y: last.frame.minY + 12)]
                        .map { local($0, in: fixture.writingFrame) }
                    chart.setPageHandwrittenNotationDrawing(drawing(points: points, seed: 734).dataRepresentation(),
                        coordinateSpace: fixture.space)
                case .pendingChord:
                    let measure = try XCTUnwrap(fixture.layout.systems.flatMap(\.measures)
                        .first { $0.sourceMeasureID == fixture.lastPageFirstID })
                    let frame = LeadSheetActiveInkScope.chordWritingFrame(for: fixture.layout)
                    let space = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                        for: fixture.layout, relativeTo: frame))
                    let point = CGPoint(x: measure.chordWritingFrame.midX, y: measure.chordWritingFrame.midY)
                    chart.setPageHandwrittenChordDrawing(drawing(at: local(point, in: frame),
                        seed: 735).dataRepresentation(), coordinateSpace: space)
                }
                try assertBlockedWithoutMutation(chart, label: "\(style), \(occupancy)")
                XCTAssertEqual(try reopen(chart), chart)
            }
        }
    }

    func testCurrentAndHiddenOriginalFloatingMarkPagesBlockRemovalEvenWithAnEmptyArchive() throws {
        enum MarkCase: CaseIterable, Equatable {
            case currentAndSource, hiddenOriginalSource, renderedWithoutArchive, unresolvedRestoreSource
        }
        for style in styles {
            for markCase in MarkCase.allCases {
                let fixture = try twoPageFixture(style)
                var chart = fixture.chart
                let last = try XCTUnwrap(fixture.layout.pages.last)
                let sourceCenter = CGPoint(x: last.frame.midX, y: last.frame.maxY - 55)
                let sourcePoint = try XCTUnwrap(FreeInkArticulationPlacement.pagePoint(at: sourceCenter,
                    pageLayout: fixture.layout))
                XCTAssertEqual(sourcePoint.pageIndex, 1)
                var sourceSpace = fixture.space
                sourceSpace.measureAnchors = nil
                sourceSpace.chordAnchors = nil
                let archive = drawing(at: local(sourceCenter, in: fixture.writingFrame), seed: 736).dataRepresentation()
                let current = markCase == .hiddenOriginalSource || markCase == .unresolvedRestoreSource
                    ? FreeInkArticulationPagePoint(pageIndex: 0, x: 200, y: 200) : sourcePoint
                if markCase == .unresolvedRestoreSource {
                    // No explicit original paper point exists. The sole
                    // source anchor is unknown to the actual destination,
                    // and its presence disables dimension-only restoration.
                    let raw = try PKDrawing(data: archive)
                    sourceSpace.measureAnchors = [try XCTUnwrap(PersistentInkMeasureAnchor(measureID: UUID(),
                        frame: raw.bounds.insetBy(dx: -8, dy: -8)))]
                    XCTAssertNil(FreeInkArticulationSourceInk.restore(raw, source: sourceSpace,
                        destination: fixture.space), "Use the real Restore Ink failure as the oracle")
                }
                chart.freeInkArticulations = [FreeInkArticulation(kind: .accent,
                    sourceInkData: markCase == .renderedWithoutArchive ? Data() : archive,
                    sourceCoordinateSpace: markCase == .renderedWithoutArchive ? nil : sourceSpace,
                    pagePoint: current, sourcePagePoint:
                        markCase == .renderedWithoutArchive || markCase == .unresolvedRestoreSource ? nil : sourcePoint)]
                let mark = try XCTUnwrap(chart.freeInkArticulations.first)
                let target = try XCTUnwrap(FreeInkArticulationPlacement.target(for: mark,
                    chart: chart, pageLayout: fixture.layout))
                XCTAssertEqual(FreeInkArticulationPlacement.pagePoint(at: target.center,
                    pageLayout: fixture.layout)?.pageIndex, current.pageIndex)
                XCTAssertNil(chart.pageHandwrittenNotationData)

                try assertBlockedWithoutMutation(chart, label: "\(style), \(markCase)")

                let saved = try reopen(chart)
                XCTAssertEqual(saved, chart)
                XCTAssertEqual(saved.freeInkArticulations, [mark])
                if let originalPoint = mark.sourcePagePoint {
                    let after = UnusedChartPageRemovalPolicy.review(for: saved, pageSize: pageSize).pageLayout
                    XCTAssertEqual(FreeInkArticulationPlacement.center(for: originalPoint, pageLayout: after),
                        FreeInkArticulationPlacement.center(for: originalPoint, pageLayout: fixture.layout))
                }
            }
        }
    }

    func testCorruptOrUnprojectableNativeArchivesAndStaleInkReviewsFailClosed() throws {
        enum UncertainArchive: CaseIterable { case corruptNotation, corruptChord, invalidSourceGeometry }
        for style in styles {
            for archive in UncertainArchive.allCases {
                let fixture = try twoPageFixture(style)
                var chart = fixture.chart
                switch archive {
                case .corruptNotation:
                    chart.pageHandwrittenNotationData = Data([0xff, 0x00, 0x73])
                    chart.pageHandwrittenNotationCoordinateSpace = fixture.space
                case .corruptChord:
                    chart.pageHandwrittenChordData = Data([0xff, 0x00, 0x74])
                    chart.pageHandwrittenChordCoordinateSpace = fixture.space
                case .invalidSourceGeometry:
                    chart.pageHandwrittenNotationData = drawing(at: fixture.firstStaffPoint, seed: 737).dataRepresentation()
                    chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 0, height: 0)
                }
                try assertBlockedWithoutMutation(chart, label: "\(style), \(archive)")
            }
            // Both archive channels need a complete, validated source space.
            // Drafts use their actual plain chord-canvas space; notation uses
            // captured page anchors. Invalid page anchors on a draft are also
            // deliberately rejected, rather than guessed into plain geometry.
            let sourceFixture = try twoPageFixture(style)
            var seeded = sourceFixture.chart
            let chordID = try XCTUnwrap(seeded.appendRecognizedChordEvent(try ChordSymbolParser.parse("C7"),
                rawInput: "C7", to: sourceFixture.firstMeasureIDs[0], atFraction: 0))
            let sourceLayout = LeadSheetPageLayoutEngine.pageLayout(for: seeded, pageSize: pageSize)
            let measure = try XCTUnwrap(sourceLayout.systems.flatMap(\.measures)
                .first { $0.sourceMeasureID == sourceFixture.firstMeasureIDs[0] })
            let glyph = try XCTUnwrap(measure.chordLayouts.first { $0.id == chordID })
            for channel in ArchiveChannel.allCases {
                let frame = channel == .notation ? LeadSheetActiveInkScope.pageWritingFrame(for: sourceLayout)
                    : LeadSheetActiveInkScope.chordWritingFrame(for: sourceLayout)
                let validSpace: PersistentInkCoordinateSpace
                if channel == .notation {
                    validSpace = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                        for: sourceLayout, relativeTo: frame))
                } else {
                    validSpace = try XCTUnwrap(PersistentInkCoordinateSpace(size: frame.size))
                }
                let sourceInk = drawing(at: local(CGPoint(x: glyph.frame.midX, y: glyph.frame.midY), in: frame),
                    seed: 740).dataRepresentation()
                let measureFrame = measure.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
                let staffFrame = measure.staffFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
                let chordFrame = glyph.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
                let measureAnchor = try XCTUnwrap(PersistentInkMeasureAnchor(measureID: sourceFixture.firstMeasureIDs[0],
                    frame: measureFrame, staffFrame: staffFrame))
                let chordAnchor = try XCTUnwrap(PersistentInkChordAnchor(measureID: sourceFixture.firstMeasureIDs[0],
                    chordID: chordID, frame: chordFrame, registrationPoint:
                        local(glyph.snapGuideTarget, in: frame)))
                for defect in SourceSpaceDefect.allCases {
                    var chart = seeded
                    let broken = try defectiveSpace(validSpace, defect: defect,
                        measureAnchor: measureAnchor, chordAnchor: chordAnchor,
                        otherMeasureID: sourceFixture.lastPageFirstID)
                    if channel == .notation {
                        chart.pageHandwrittenNotationData = sourceInk
                        chart.pageHandwrittenNotationCoordinateSpace = broken
                    } else {
                        chart.pageHandwrittenChordData = sourceInk
                        chart.pageHandwrittenChordCoordinateSpace = broken
                    }
                    try assertBlockedWithoutMutation(chart, label: "\(style), \(channel), \(defect)")
                }
            }
            let fixture = try twoPageFixture(style)
            var chart = fixture.chart
            let stale = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
            XCTAssertEqual(stale.removablePageIndex, 1)
            XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(drawing(at: fixture.firstStaffPoint,
                seed: 738).dataRepresentation(), coordinateSpace: fixture.space))
            let latest = chart
            XCTAssertNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: stale))
            XCTAssertEqual(chart, latest, "A stale review must not discard a newer ink save")
            XCTAssertEqual(UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize).removablePageIndex, 1,
                "Fresh first-page ink still permits a new review of the empty tail")
        }
    }

    private struct Fixture {
        let chart: Chart
        let firstMeasureIDs: [UUID]
        let lastPageFirstID: UUID
        let layout: LeadSheetPageLayout
        let writingFrame: CGRect
        let space: PersistentInkCoordinateSpace
        let firstStaffPoint: CGPoint
    }

    private enum ArchiveChannel: CaseIterable, Equatable { case notation, chord }
    private enum SourceSpaceDefect: CaseIterable, Equatable {
        case missing, zeroWidth, zeroHeight, nanWidth, nanHeight, infiniteWidth, infiniteHeight
        case invalidMeasureFrame, invalidStaffFrame, duplicateMeasureAnchor, danglingMeasureID
        case invalidChordFrame, duplicateChordAnchor, danglingChordID, mismatchedChordOwner
        case nanRegistration, infiniteRegistration
    }

    private func defectiveSpace(_ valid: PersistentInkCoordinateSpace, defect: SourceSpaceDefect,
        measureAnchor: PersistentInkMeasureAnchor, chordAnchor: PersistentInkChordAnchor,
        otherMeasureID: UUID) throws -> PersistentInkCoordinateSpace? {
        var space = valid
        switch defect {
        case .missing: return nil
        case .zeroWidth: space.width = 0
        case .zeroHeight: space.height = 0
        case .nanWidth: space.width = .nan
        case .nanHeight: space.height = .nan
        case .infiniteWidth: space.width = .infinity
        case .infiniteHeight: space.height = .infinity
        case .invalidMeasureFrame:
            var anchor = measureAnchor
            anchor.frame.width = 0
            space.measureAnchors = [anchor]
        case .invalidStaffFrame:
            var anchor = measureAnchor
            var staff = try XCTUnwrap(anchor.staffFrame)
            staff.x = .nan
            anchor.staffFrame = staff
            space.measureAnchors = [anchor]
        case .duplicateMeasureAnchor: space.measureAnchors = [measureAnchor, measureAnchor]
        case .danglingMeasureID:
            var anchor = measureAnchor
            anchor.measureID = UUID()
            space.measureAnchors = [anchor]
        case .invalidChordFrame:
            var anchor = chordAnchor
            anchor.frame.height = 0
            space.chordAnchors = [anchor]
        case .duplicateChordAnchor: space.chordAnchors = [chordAnchor, chordAnchor]
        case .danglingChordID:
            var anchor = chordAnchor
            anchor.chordID = UUID()
            space.chordAnchors = [anchor]
        case .mismatchedChordOwner:
            var anchor = chordAnchor
            anchor.measureID = otherMeasureID
            space.chordAnchors = [anchor]
        case .nanRegistration, .infiniteRegistration:
            var anchor = chordAnchor
            var point = try XCTUnwrap(anchor.registrationPoint)
            point.x = defect == .nanRegistration ? .nan : .infinity
            anchor.registrationPoint = point
            space.chordAnchors = [anchor]
        }
        return space
    }

    private func twoPageFixture(_ style: ChartLayoutStyle) throws -> Fixture {
        var chart = Chart.blank(title: "Synthetic unused-page native preservation", measureCount: 4, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        let firstIDs = chart.measures.map(\.id)
        let lastFirstID = try XCTUnwrap(chart.appendPage())
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        XCTAssertEqual(layout.pages.count, 2)
        let writingFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let space = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: layout, relativeTo: writingFrame))
        let measure = try XCTUnwrap(layout.systems.flatMap(\.measures).first { $0.sourceMeasureID == firstIDs[0] })
        let firstStaffPoint = CGPoint(x: measure.staffFrame.midX - writingFrame.minX,
            y: measure.staffFrame.midY - writingFrame.minY)
        return Fixture(chart: chart, firstMeasureIDs: firstIDs, lastPageFirstID: lastFirstID,
            layout: layout, writingFrame: writingFrame, space: space, firstStaffPoint: firstStaffPoint)
    }

    private func assertBlockedWithoutMutation(_ source: Chart, label: String,
        file: StaticString = #filePath, line: UInt = #line) throws {
        var chart = source
        let review = UnusedChartPageRemovalPolicy.review(for: chart, pageSize: pageSize)
        let last = try XCTUnwrap(review.pages.last, file: file, line: line)
        XCTAssertFalse(last.canDelete, label, file: file, line: line)
        XCTAssertFalse(try XCTUnwrap(last.reasonText, file: file, line: line).isEmpty, label, file: file, line: line)
        XCTAssertNil(review.removablePageIndex, label, file: file, line: line)
        XCTAssertTrue(review.pages.allSatisfy { !$0.canDelete }, label, file: file, line: line)
        XCTAssertNil(UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review), label,
            file: file, line: line)
        if sourceGeometryValues(source).contains(where: \.isNaN) {
            // Double.nan is intentionally not equal to itself. Preserve the
            // complete encoded chart and every source float's exact bits;
            // otherwise a correct no-op would fail synthesized Chart equality.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.nonConformingFloatEncodingStrategy = .convertToString(
                positiveInfinity: "+Infinity", negativeInfinity: "-Infinity", nan: "NaN")
            XCTAssertEqual(try encoder.encode(chart), try encoder.encode(source), label, file: file, line: line)
            XCTAssertEqual(sourceGeometryValues(chart).map(\.bitPattern),
                sourceGeometryValues(source).map(\.bitPattern), label, file: file, line: line)
        } else {
            XCTAssertEqual(chart, source, "Protected-page rejection must preserve the complete chart: \(label)",
                file: file, line: line)
        }
    }

    private func sourceGeometryValues(_ chart: Chart) -> [Double] {
        func frameValues(_ frame: PersistentInkFrame) -> [Double] {
            [frame.x, frame.y, frame.width, frame.height]
        }
        return [chart.pageHandwrittenNotationCoordinateSpace, chart.pageHandwrittenChordCoordinateSpace]
            .compactMap { $0 }.flatMap { space in
                var values = [space.width, space.height]
                for anchor in space.measureAnchors ?? [] {
                    values += frameValues(anchor.frame)
                    if let staff = anchor.staffFrame { values += frameValues(staff) }
                }
                for anchor in space.chordAnchors ?? [] {
                    values += frameValues(anchor.frame)
                    if let point = anchor.registrationPoint { values += [point.x, point.y] }
                }
                return values
            }
    }

    private func assertFirstPageGeometry(before: LeadSheetPageLayout, after: LeadSheetPageLayout,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(after.header, before.header, file: file, line: line)
        guard let oldPaper = before.pages.first, var newPaper = after.pages.first else {
            XCTFail("Both layouts must retain their first paper", file: file, line: line)
            return
        }
        let oldSystems = before.systems.filter { oldPaper.systemIDs.contains($0.id) }
        let newSystems = after.systems.filter { newPaper.systemIDs.contains($0.id) }
        XCTAssertEqual(newSystems.count, oldSystems.count, file: file, line: line)
        for (old, current) in zip(oldSystems, newSystems) {
            var normalized = current
            normalized.id = old.id // Rhythm layout plans use transient system IDs.
            XCTAssertEqual(normalized, old, file: file, line: line)
        }
        newPaper.systemIDs = oldPaper.systemIDs
        XCTAssertEqual(newPaper, oldPaper, file: file, line: line)
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }

    private func drawing(at point: CGPoint, seed: UInt32) -> PKDrawing {
        drawing(points: [CGPoint(x: point.x - 4, y: point.y - 2),
            CGPoint(x: point.x + 4, y: point.y + 2)], seed: seed)
    }

    private func local(_ point: CGPoint, in frame: CGRect) -> CGPoint {
        CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
    }

    private func drawing(points: [CGPoint], seed: UInt32) -> PKDrawing {
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                opacity: 1, force: 0.7, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 73))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: seed)])
    }

    private func assertSameStrokes(_ actual: PKDrawing, _ expected: PKDrawing,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.strokes.count, expected.strokes.count, file: file, line: line)
        for (current, source) in zip(actual.strokes, expected.strokes) {
            XCTAssertEqual(current.randomSeed, source.randomSeed, file: file, line: line)
            XCTAssertEqual(current.transform, source.transform, file: file, line: line)
            XCTAssertEqual(current.path.creationDate, source.path.creationDate, file: file, line: line)
            XCTAssertEqual(current.path.count, source.path.count, file: file, line: line)
            for (point, original) in zip(current.path, source.path) {
                XCTAssertEqual(point.location.x, original.location.x, accuracy: 0.01, file: file, line: line)
                XCTAssertEqual(point.location.y, original.location.y, accuracy: 0.01, file: file, line: line)
                XCTAssertEqual(point.timeOffset, original.timeOffset, accuracy: 0.001, file: file, line: line)
                XCTAssertEqual(point.force, original.force, accuracy: 0.01, file: file, line: line)
                XCTAssertEqual(point.opacity, original.opacity, accuracy: 0.01, file: file, line: line)
                XCTAssertEqual(point.azimuth, original.azimuth, accuracy: 0.01, file: file, line: line)
                XCTAssertEqual(point.altitude, original.altitude, accuracy: 0.01, file: file, line: line)
                XCTAssertEqual(point.size.width, original.size.width, accuracy: 0.01, file: file, line: line)
                XCTAssertEqual(point.size.height, original.size.height, accuracy: 0.01, file: file, line: line)
            }
        }
    }
}
#endif
