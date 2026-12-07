#if canImport(UIKit)
import UIKit
import XCTest
@testable import iChart

/// Native layout and routing coverage. Synthetic frame replacements below are
/// explicit stress geometry, not a replay of the user's chart or Pencil input.
@MainActor
final class ChordResizeLocalityTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let scales: [CGFloat] = [0.5, 1, 2.5]

    func testActualCompactRowsKeepControlsLocalOnFirstMiddleLastAndLaterPages() throws {
        for style in styles {
            let page = try compactPage(style)
            XCTAssertGreaterThan(page.pages.count, 1)
            for paper in page.pages {
                let rows = page.systems.filter { paper.systemIDs.contains($0.id) }
                XCTAssertGreaterThanOrEqual(rows.count, 3,
                    "The fixture needs genuine first, interior and last rows on each paper")
                for index in Set([0, rows.count / 2, rows.count - 1]) {
                    let selected = try XCTUnwrap(rows[index].measures.dropFirst().first?.chordLayouts.first)
                    for scale in scales {
                        try assertLocalAndReachable(selected, in: page, style: style, scale: scale)
                    }
                }
            }
        }
    }

    func testDenseColumnsUseNearbyHorizontalSpaceInsteadOfEscapingSeveralSystems() throws {
        for style in styles {
            var page = try compactPage(style)
            let paper = try XCTUnwrap(page.pages.last)
            XCTAssertGreaterThan(paper.index, 0)
            let rows = page.systems.filter { paper.systemIDs.contains($0.id) }
            XCTAssertGreaterThanOrEqual(rows.count, 3)
            let middle = rows.count / 2
            let selectedID = try XCTUnwrap(rows[middle].measures[1].chordLayouts.first?.id)
            let original = try chord(selectedID, in: page)
            let selectedFrame = CGRect(x: paper.frame.midX - 40,
                y: original.frame.minY, width: 80, height: 30)

            // Ordinary-height glyphs share columns across compact rows. At
            // half scale, 84-display-point targets cannot fit their vertical
            // gaps, but there is ample clear space immediately to either side.
            for (index, row) in rows.enumerated() {
                let y = selectedFrame.minY + CGFloat(index - middle) * 80
                let leftID = try XCTUnwrap(row.measures[0].chordLayouts.first?.id)
                let rightID = try XCTUnwrap(row.measures[2].chordLayouts.first?.id)
                replace(leftID, frame: CGRect(x: selectedFrame.minX - 50, y: y,
                    width: 60, height: 30), in: &page)
                replace(rightID, frame: CGRect(x: selectedFrame.maxX - 4, y: y,
                    width: 60, height: 30), in: &page)
                if index != middle, let centerID = row.measures[1].chordLayouts.first?.id {
                    replace(centerID, frame: CGRect(x: paper.frame.maxX - 110, y: y,
                        width: 60, height: 30), in: &page)
                }
            }
            replace(selectedID, frame: selectedFrame, in: &page)
            let selected = try chord(selectedID, in: page)
            for scale in scales {
                try assertLocalAndReachable(selected, in: page, style: style, scale: scale,
                    requireFullNeighborClearance: true)
            }
            let neighborID = try XCTUnwrap(rows[middle].measures[0].chordLayouts.first?.id)
            let neighbor = try chord(neighborID, in: page)
            let neighborPoint = CGPoint(x: neighbor.frame.minX + 3, y: neighbor.frame.midY)
            XCTAssertFalse(LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: selected).contains(neighborPoint))
            for scale in scales {
                let context = context(page, selectedID: selectedID, style: style, scale: scale)
                let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
                XCTAssertEqual(router.tapTarget(at: neighborPoint, in: context)?.objectID, .chord(neighborID))
                XCTAssertEqual(router.tapTarget(at: neighborPoint, in: context)?.action, .select)
                XCTAssertEqual(router.dragTarget(at: neighborPoint, in: context)?.objectID, .chord(neighborID))
                XCTAssertEqual(router.dragTarget(at: neighborPoint, in: context)?.action, .move)
            }
        }
    }

    func testOtherPaperChordChangesCannotMoveSelectedLocalControls() throws {
        for style in styles {
            let page = try compactPage(style)
            let paper = try XCTUnwrap(page.pages.last)
            XCTAssertGreaterThan(paper.index, 0)
            let rows = page.systems.filter { paper.systemIDs.contains($0.id) }
            let selected = try XCTUnwrap(rows[rows.count / 2].measures[1].chordLayouts.first)
            var changed = page
            for row in page.systems where !paper.systemIDs.contains(row.id) {
                for glyph in row.measures.flatMap(\.chordLayouts) {
                    replace(glyph.id, frame: CGRect(x: selected.frame.minX - 35,
                        y: glyph.frame.minY, width: selected.frame.width + 70,
                        height: glyph.frame.height), in: &changed)
                }
            }
            for scale in scales {
                let before = LeadSheetChordEditOverlayGeometry.controlFrames(for: selected,
                    in: page, screenPointsPerDisplayedPoint: scale)
                let after = LeadSheetChordEditOverlayGeometry.controlFrames(for: selected,
                    in: changed, screenPointsPerDisplayedPoint: scale)
                XCTAssertEqual(before.leadingResize, after.leadingResize)
                XCTAssertEqual(before.trailingResize, after.trailingResize)
                XCTAssertEqual(before.delete, after.delete)
                try assertLocalAndReachable(selected, in: changed, style: style, scale: scale)
            }
        }
    }

    private func assertLocalAndReachable(_ selected: LeadSheetChordLayout, in page: LeadSheetPageLayout,
        style: ChartLayoutStyle, scale: CGFloat, requireFullNeighborClearance: Bool = false,
        file: StaticString = #filePath, line: UInt = #line) throws {
        let owner = try XCTUnwrap(page.systems.first {
            $0.measures.contains { $0.chordLayouts.contains { $0.id == selected.id } }
        }, file: file, line: line)
        let paper = page.paperFrame(for: owner)
        let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: selected,
            in: page, screenPointsPerDisplayedPoint: scale)
        let body = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: selected)
        let neighbors = page.systems.flatMap(\.measures).flatMap(\.chordLayouts)
            .filter { $0.id != selected.id }.map { LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: $0) }
        let context = context(page, selectedID: selected.id, style: style, scale: scale)
        let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
        let leadingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.leadingResize,
            edge: .leading, screenPointsPerDisplayedPoint: scale)
        let trailingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.trailingResize,
            edge: .trailing, screenPointsPerDisplayedPoint: scale)
        let outset = LeadSheetChordEditOverlayGeometry.controlHitOutset / scale
        let deleteHit = controls.delete.insetBy(dx: -outset, dy: -outset)
        let hits = [leadingHit, trailingHit, deleteHit]
        let geometryDescription = "Synthetic geometry: style=\(style), scale=\(scale), body=\(body), paper=\(paper), leading=\(leadingHit), trailing=\(trailingHit), delete=\(deleteHit)"
        for hit in hits {
            XCTAssertEqual(hit.width * scale, 42, accuracy: 0.001, file: file, line: line)
            XCTAssertEqual(hit.height * scale, 42, accuracy: 0.001, file: file, line: line)
            XCTAssertTrue(paper.contains(hit), "A selected chord's complete target belongs on its own paper",
                file: file, line: line)
            XCTAssertFalse(body.intersects(hit), "Body overlap: \(geometryDescription)", file: file, line: line)
        }
        XCTAssertFalse(leadingHit.intersects(trailingHit), "Grip overlap: \(geometryDescription)", file: file, line: line)
        XCTAssertFalse(leadingHit.intersects(deleteHit), "Leading/delete overlap: \(geometryDescription)", file: file, line: line)
        XCTAssertFalse(trailingHit.intersects(deleteHit), "Trailing/delete overlap: \(geometryDescription)", file: file, line: line)
        for (frame, hit, preferredX, action) in [
            (controls.leadingResize, leadingHit, body.minX - 11 / scale, RenderedEditAction.resizeLeading),
            (controls.trailingResize, trailingHit, body.maxX + 11 / scale, .resizeTrailing)
        ] {
            // 64 screen points permits a whole accessible target to lift or
            // shift around a neighbor, while ruling out multi-system escape.
            XCTAssertLessThanOrEqual(abs(frame.midY - body.midY) * scale, 64.001,
                "Keep the handle vertically near its selected glyph", file: file, line: line)
            XCTAssertLessThanOrEqual(abs(frame.midX - preferredX) * scale, 64.001,
                "Keep the handle horizontally near its preferred edge grip", file: file, line: line)
            let point = CGPoint(x: frame.midX, y: frame.midY)
            XCTAssertFalse(neighbors.contains { $0.contains(point) },
                "Synthetic geometry: style=\(style), scale=\(scale), body=\(body), grip=\(frame), paper=\(paper), neighbors=\(neighbors.filter { $0.intersects(hit) })",
                file: file, line: line)
            if requireFullNeighborClearance {
                XCTAssertFalse(neighbors.contains { $0.intersects(hit) },
                    "This stress fixture has clear horizontal space for a full target", file: file, line: line)
            }
            let target = try XCTUnwrap(router.dragTarget(at: point, in: context), file: file, line: line)
            XCTAssertEqual(target.objectID, .chord(selected.id), file: file, line: line)
            XCTAssertEqual(target.action, action, file: file, line: line)
            XCTAssertEqual(target.mutationRisk, .visual, file: file, line: line)
        }
    }

    private func compactPage(_ style: ChartLayoutStyle) throws -> LeadSheetPageLayout {
        var chart = Chart.blank(title: "Synthetic compact chord locality", measureCount: 30, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        chart.customSystemSpacingScale = 0.55
        let measures = chart.measures
        chart.systems = (0..<10).map { row in
            ChartSystem(id: row == 0 ? chart.systems[0].id : UUID(), index: row,
                spacingMode: .automatic, lineBreakRule: row == 0 ? .automatic : .forced,
                startsNewPage: row == 5, measures: Array(measures[(row * 3)..<(row * 3 + 3)]))
        }
        for (index, measure) in chart.measures.enumerated() {
            let text = ["Dbmaj7(#11)/Ab", "Cm7/Bb", "G7(b9)"][index % 3]
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text),
                rawInput: text, to: measure.id, atFraction: 0))
        }
        return LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: 900, height: 1_400))
    }

    private func context(_ page: LeadSheetPageLayout, selectedID: UUID,
        style: ChartLayoutStyle, scale: CGFloat) -> RenderedEditContext {
        RenderedEditContext(pageLayout: page, layoutStyle: style,
            selection: .init(selectedObjectID: .chord(selectedID)),
            screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
    }

    private func chord(_ id: UUID, in page: LeadSheetPageLayout) throws -> LeadSheetChordLayout {
        try XCTUnwrap(page.systems.flatMap(\.measures).flatMap(\.chordLayouts).first { $0.id == id })
    }

    private func replace(_ id: UUID, frame: CGRect, in page: inout LeadSheetPageLayout) {
        for row in page.systems.indices {
            for measure in page.systems[row].measures.indices {
                if let glyph = page.systems[row].measures[measure].chordLayouts.firstIndex(where: { $0.id == id }) {
                    page.systems[row].measures[measure].chordLayouts[glyph].frame = frame
                    page.systems[row].measures[measure].chordLayouts[glyph].fitFrame = frame
                    page.systems[row].measures[measure].chordLayouts[glyph].naturalFrame = frame
                }
            }
        }
    }
}
#endif
