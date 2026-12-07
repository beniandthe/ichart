#if canImport(UIKit)
import UIKit
import XCTest
@testable import iChart

/// Explicit impossible-to-clear neighbor geometry exercises the local fallback.
/// This is a synthetic routing fixture, not a replay of private chart content.
@MainActor
final class ChordResizeCrowdingTests: XCTestCase {
    func testFullyCrowdedFallbackKeepsPaintedGripsUsableWithoutTakingNeighborBodyThroughTheHalo() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Synthetic covered grips", measureCount: 4, layoutStyle: style)
            let selectedID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C7"), rawInput: "C7", to: chart.measures[0].id, atFraction: 0))
            let neighborID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("G7"), rawInput: "G7", to: chart.measures[1].id, atFraction: 0))
            var page = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                pageSize: CGSize(width: 900, height: 1_200))
            let owner = try XCTUnwrap(page.systems.first {
                $0.measures.contains { $0.chordLayouts.contains { $0.id == selectedID } }
            })
            let paper = page.paperFrame(for: owner)
            let selectedFrame = CGRect(x: paper.midX - 40, y: paper.minY + 220, width: 80, height: 30)
            replace(selectedID, frame: selectedFrame, in: &page)
            // No nearby location can avoid this neighbor. A painted handle
            // remains usable; its invisible padding must yield to the glyph.
            replace(neighborID, frame: paper, in: &page)
            let selected = try XCTUnwrap(page.systems.flatMap(\.measures)
                .flatMap(\.chordLayouts).first { $0.id == selectedID })
            let body = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: selected)
            for scale: CGFloat in [0.5, 1, 2.5] {
                let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: selected,
                    in: page, screenPointsPerDisplayedPoint: scale)
                let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
                let context = RenderedEditContext(pageLayout: page, layoutStyle: style,
                    selection: .init(selectedObjectID: .chord(selectedID)),
                    screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
                let deleteHit = controls.delete.insetBy(dx: -12 / scale, dy: -12 / scale)
                let leadingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.leadingResize,
                    edge: .leading, screenPointsPerDisplayedPoint: scale)
                let trailingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.trailingResize,
                    edge: .trailing, screenPointsPerDisplayedPoint: scale)
                XCTAssertFalse(leadingHit.intersects(trailingHit))
                for (frame, hit, edgeX, action, leading) in [
                    (controls.leadingResize, leadingHit, body.minX, RenderedEditAction.resizeLeading, true),
                    (controls.trailingResize, trailingHit, body.maxX, .resizeTrailing, false)
                ] {
                    XCTAssertTrue(paper.contains(hit))
                    XCTAssertFalse(hit.intersects(body))
                    XCTAssertFalse(hit.intersects(deleteHit))
                    XCTAssertEqual(frame.width * scale, 18, accuracy: 0.001)
                    XCTAssertEqual(hit.width * scale, 42, accuracy: 0.001)
                    XCTAssertEqual(hit.height * scale, 42, accuracy: 0.001)
                    XCTAssertLessThanOrEqual(abs(frame.midX - edgeX) * scale, 64.001)
                    XCTAssertLessThanOrEqual(abs(frame.midY - body.midY) * scale, 64.001)
                    let visiblePoint = CGPoint(x: frame.midX, y: frame.midY)
                    XCTAssertEqual(router.dragTarget(at: visiblePoint, in: context)?.objectID, .chord(selectedID))
                    XCTAssertEqual(router.dragTarget(at: visiblePoint, in: context)?.action, action)

                    let haloPoint = CGPoint(x: leading ? hit.minX + 1 / scale : hit.maxX - 1 / scale,
                        y: frame.midY)
                    XCTAssertTrue(hit.contains(haloPoint))
                    XCTAssertFalse(frame.contains(haloPoint))
                    XCTAssertFalse(body.contains(haloPoint))
                    XCTAssertEqual(router.dragTarget(at: haloPoint, in: context)?.objectID, .chord(neighborID))
                    XCTAssertEqual(router.dragTarget(at: haloPoint, in: context)?.action, .move)
                    XCTAssertEqual(router.tapTarget(at: haloPoint, in: context)?.objectID, .chord(neighborID))
                    XCTAssertEqual(router.tapTarget(at: haloPoint, in: context)?.action, .select)
                }
            }
        }
    }

    func testPartiallyOffPaperLongGlyphKeepsBothCompleteTargetsOnItsOwnPaper() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for extendsRight in [false, true] {
                var chart = Chart.blank(title: "Synthetic off-paper grips", measureCount: 4, layoutStyle: style)
                let selectedID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                    try ChordSymbolParser.parse("Dbmaj7(#11)/Ab"), rawInput: "Dbmaj7(#11)/Ab",
                    to: chart.measures[0].id, atFraction: 0))
                var page = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                    pageSize: CGSize(width: 900, height: 1_200))
                let owner = try XCTUnwrap(page.systems.first {
                    $0.measures.contains { $0.chordLayouts.contains { $0.id == selectedID } }
                })
                let paper = page.paperFrame(for: owner)
                let frame = CGRect(x: extendsRight ? paper.maxX - 24 : paper.minX - 350,
                    y: paper.minY + 220, width: 380, height: 30)
                replace(selectedID, frame: frame, in: &page)
                let selected = try XCTUnwrap(page.systems.flatMap(\.measures)
                    .flatMap(\.chordLayouts).first { $0.id == selectedID })
                let body = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: selected)
                for scale: CGFloat in [0.5, 1, 2.5] {
                    let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: selected,
                        in: page, screenPointsPerDisplayedPoint: scale)
                    let leadingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.leadingResize,
                        edge: .leading, screenPointsPerDisplayedPoint: scale)
                    let trailingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.trailingResize,
                        edge: .trailing, screenPointsPerDisplayedPoint: scale)
                    let deleteHit = controls.delete.insetBy(dx: -12 / scale, dy: -12 / scale)
                    let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
                    let context = RenderedEditContext(pageLayout: page, layoutStyle: style,
                        selection: .init(selectedObjectID: .chord(selectedID)),
                        screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
                    XCTAssertFalse(leadingHit.intersects(trailingHit))
                    for (grip, hit, action) in [
                        (controls.leadingResize, leadingHit, RenderedEditAction.resizeLeading),
                        (controls.trailingResize, trailingHit, .resizeTrailing)
                    ] {
                        XCTAssertTrue(paper.contains(hit), "Off-paper glyph edges must not strand their resize controls")
                        XCTAssertFalse(hit.intersects(body))
                        XCTAssertFalse(hit.intersects(deleteHit))
                        XCTAssertLessThanOrEqual(abs(grip.midY - body.midY) * scale, 64.001)
                        let point = CGPoint(x: grip.midX, y: grip.midY)
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.objectID, .chord(selectedID))
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action)
                    }
                }
            }
        }
    }

    func testTallBodyKeepsLocalFallbackBeforeClearNeighborSpaceOutsideTheOrdinaryRange() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Synthetic tall crowded grips", measureCount: 4, layoutStyle: style)
            let selectedID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C7"), rawInput: "C7", to: chart.measures[0].id, atFraction: 0))
            let neighborID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("G7"), rawInput: "G7", to: chart.measures[1].id, atFraction: 0))
            var page = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                pageSize: CGSize(width: 900, height: 1_200))
            let owner = try XCTUnwrap(page.systems.first {
                $0.measures.contains { $0.chordLayouts.contains { $0.id == selectedID } }
            })
            let paper = page.paperFrame(for: owner)
            let frame = CGRect(x: paper.midX - 40, y: paper.minY + 220, width: 80, height: 96)
            replace(selectedID, frame: frame, in: &page)
            let neighborFrame = CGRect(x: paper.minX, y: frame.minY, width: paper.width, height: frame.height)
            replace(neighborID, frame: neighborFrame, in: &page)
            let selected = try XCTUnwrap(page.systems.flatMap(\.measures)
                .flatMap(\.chordLayouts).first { $0.id == selectedID })
            let body = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: selected)
            let neighborBody = neighborFrame.insetBy(dx: -2, dy: -2)
            let scale: CGFloat = 2.5
            let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: selected,
                in: page, screenPointsPerDisplayedPoint: scale)
            let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
            let context = RenderedEditContext(pageLayout: page, layoutStyle: style,
                selection: .init(selectedObjectID: .chord(selectedID)),
                screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
            let leadingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.leadingResize,
                edge: .leading, screenPointsPerDisplayedPoint: scale)
            let trailingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.trailingResize,
                edge: .trailing, screenPointsPerDisplayedPoint: scale)
            let deleteHit = controls.delete.insetBy(dx: -12 / scale, dy: -12 / scale)
            XCTAssertGreaterThan(body.height * scale / 2 + 21, 64,
                "This tall fixture has clear expanded space beyond the ordinary range")
            XCTAssertFalse(leadingHit.intersects(trailingHit))
            for (grip, hit, action) in [
                (controls.leadingResize, leadingHit, RenderedEditAction.resizeLeading),
                (controls.trailingResize, trailingHit, .resizeTrailing)
            ] {
                XCTAssertTrue(paper.contains(hit))
                XCTAssertFalse(hit.intersects(body))
                XCTAssertFalse(hit.intersects(deleteHit))
                XCTAssertLessThanOrEqual(abs(grip.midY - body.midY) * scale, 64.001,
                    "A usable local fallback must win before clear space beyond the ordinary range")
                let point = CGPoint(x: grip.midX, y: grip.midY)
                XCTAssertTrue(neighborBody.contains(point),
                    "The ordinary local corridor is crowded; the visible grip still owns its contact")
                XCTAssertEqual(router.dragTarget(at: point, in: context)?.objectID, .chord(selectedID))
                XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action)
            }
        }
    }

    func testTopOfLaterPaperDeleteTargetClearsTheSelectedBodyAndKeepsBothGripsReachable() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Synthetic later-paper controls", measureCount: 6, layoutStyle: style)
            chart.hasCompletedInitialSetup = true
            let measures = chart.measures
            chart.systems = [
                ChartSystem(id: chart.systems[0].id, index: 0, spacingMode: .automatic,
                    lineBreakRule: .automatic, measures: Array(measures.prefix(3))),
                ChartSystem(id: UUID(), index: 1, spacingMode: .automatic, lineBreakRule: .forced,
                    startsNewPage: true, measures: Array(measures.suffix(3)))
            ]
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("G7"),
                rawInput: "G7", to: measures[0].id, atFraction: 0))
            let selectedID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C7"), rawInput: "C7", to: measures[3].id, atFraction: 0))
            let originalPage = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                pageSize: CGSize(width: 900, height: 1_200))
            let owner = try XCTUnwrap(originalPage.systems.first {
                $0.measures.contains { $0.chordLayouts.contains { $0.id == selectedID } }
            })
            let paper = originalPage.paperFrame(for: owner)
            XCTAssertGreaterThan(paper.minY, originalPage.paperFrame.minY)
            for height: CGFloat in [28, 66] {
                var page = originalPage
                replace(selectedID, frame: CGRect(x: paper.minX + 285, y: paper.minY + 54,
                    width: 90, height: height), in: &page)
                let selected = try XCTUnwrap(page.systems.flatMap(\.measures)
                    .flatMap(\.chordLayouts).first { $0.id == selectedID })
                let body = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: selected)
                for scale: CGFloat in [0.5, 1, 2.5] {
                    let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: selected,
                        in: page, screenPointsPerDisplayedPoint: scale)
                    let deleteHit = controls.delete.insetBy(dx: -12 / scale, dy: -12 / scale)
                    let leadingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.leadingResize,
                        edge: .leading, screenPointsPerDisplayedPoint: scale)
                    let trailingHit = LeadSheetChordEditOverlayGeometry.resizeHitFrame(for: controls.trailingResize,
                        edge: .trailing, screenPointsPerDisplayedPoint: scale)
                    for hit in [deleteHit, leadingHit, trailingHit] {
                        XCTAssertTrue(paper.contains(hit))
                        XCTAssertFalse(hit.intersects(body), "Clamping to the later paper must not cover the selected glyph")
                        XCTAssertEqual(hit.width * scale, 42, accuracy: 0.001)
                        XCTAssertEqual(hit.height * scale, 42, accuracy: 0.001)
                    }
                    XCTAssertFalse(deleteHit.intersects(leadingHit))
                    XCTAssertFalse(deleteHit.intersects(trailingHit))
                    XCTAssertFalse(leadingHit.intersects(trailingHit))
                    if scale == 0.5 {
                        XCTAssertLessThan(body.minY - paper.minY, 42 / scale,
                            "The original above-glyph target cannot fit above this continuation-row glyph")
                        XCTAssertLessThan(deleteHit.maxX, body.minX,
                            "The nearby clear left side is closer than the below-glyph alternative")
                    }
                    let context = RenderedEditContext(pageLayout: page, layoutStyle: style,
                        selection: .init(selectedObjectID: .chord(selectedID)),
                        screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
                    let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
                    let deletePoint = CGPoint(x: controls.delete.midX, y: controls.delete.midY)
                    XCTAssertEqual(router.tapTarget(at: deletePoint, in: context)?.objectID, .chord(selectedID))
                    XCTAssertEqual(router.tapTarget(at: deletePoint, in: context)?.action, .delete)
                    for (grip, action) in [
                        (controls.leadingResize, RenderedEditAction.resizeLeading),
                        (controls.trailingResize, .resizeTrailing)
                    ] {
                        let point = CGPoint(x: grip.midX, y: grip.midY)
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.objectID, .chord(selectedID))
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action)
                    }
                }
            }
        }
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
