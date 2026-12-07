#if canImport(UIKit)
import UIKit
import XCTest
@testable import iChart

/// Explicit covered-grip geometry exercises fixed attachment and routing.
/// This is a synthetic routing fixture, not a replay of private chart content.
@MainActor
final class ChordResizeCrowdingTests: XCTestCase {
    func testCoveredAttachedPillsOwnTheirPaintedContactsWhileTheHaloYieldsToNeighbors() throws {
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
            // The neighbor covers every grip location. Pills stay on the
            // selected box; only their painted rectangle wins over this body.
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
                for (frame, hit, edgeX, action, leading) in [
                    (controls.leadingResize, leadingHit, body.minX, RenderedEditAction.resizeLeading, true),
                    (controls.trailingResize, trailingHit, body.maxX, .resizeTrailing, false)
                ] {
                    assertAttached(frame, hit: hit, box: body, edgeX: edgeX, scale: scale)
                    XCTAssertFalse(frame.intersects(deleteHit))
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
                let center = CGPoint(x: body.midX, y: body.midY)
                XCTAssertFalse(controls.leadingResize.contains(center))
                XCTAssertFalse(controls.trailingResize.contains(center))
                XCTAssertEqual(router.tapTarget(at: center, in: context)?.objectID, .chord(selectedID))
                XCTAssertEqual(router.tapTarget(at: center, in: context)?.action, .select)
                XCTAssertEqual(router.dragTarget(at: center, in: context)?.objectID, .chord(selectedID))
                XCTAssertEqual(router.dragTarget(at: center, in: context)?.action, .move)
            }
        }
    }

    func testOffPaperBoxEdgesKeepTheirGripsAttachedInsteadOfClampingToPaper() throws {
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
                    for (grip, hit, edgeX, action) in [
                        (controls.leadingResize, leadingHit, body.minX, RenderedEditAction.resizeLeading),
                        (controls.trailingResize, trailingHit, body.maxX, .resizeTrailing)
                    ] {
                        assertAttached(grip, hit: hit, box: body, edgeX: edgeX, scale: scale)
                        XCTAssertFalse(grip.intersects(deleteHit))
                        let point = CGPoint(x: grip.midX, y: grip.midY)
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.objectID, .chord(selectedID))
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action)
                    }
                    let attachedOffPaperGrip = extendsRight ? controls.trailingResize : controls.leadingResize
                    XCTAssertFalse(paper.contains(CGPoint(x: attachedOffPaperGrip.midX, y: attachedOffPaperGrip.midY)),
                        "The off-paper box edge takes precedence over relocating its grip onto paper")
                }
            }
        }
    }

    func testTallCoveredBodyKeepsBothPillsAtItsExactEdgeMidpoints() throws {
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
            for scale: CGFloat in [0.5, 1, 2.5] {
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
                for (grip, hit, edgeX, action) in [
                    (controls.leadingResize, leadingHit, body.minX, RenderedEditAction.resizeLeading),
                    (controls.trailingResize, trailingHit, body.maxX, .resizeTrailing)
                ] {
                    assertAttached(grip, hit: hit, box: body, edgeX: edgeX, scale: scale)
                    XCTAssertFalse(grip.intersects(deleteHit))
                    let point = CGPoint(x: grip.midX, y: grip.midY)
                    XCTAssertTrue(neighborBody.contains(point),
                        "The attached pill stays covered; its painted contact must still resize the selected chord")
                    XCTAssertEqual(router.dragTarget(at: point, in: context)?.objectID, .chord(selectedID))
                    XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action)
                }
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
                    XCTAssertTrue(paper.contains(deleteHit))
                    XCTAssertFalse(deleteHit.intersects(body), "The delete action must leave the body selectable")
                    XCTAssertEqual(deleteHit.width * scale, 42, accuracy: 0.001)
                    XCTAssertEqual(deleteHit.height * scale, 42, accuracy: 0.001)
                    if scale == 0.5 {
                        XCTAssertLessThan(body.minY - paper.minY, 42 / scale,
                            "The original above-glyph target cannot fit above this continuation-row glyph")
                    }
                    let context = RenderedEditContext(pageLayout: page, layoutStyle: style,
                        selection: .init(selectedObjectID: .chord(selectedID)),
                        screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
                    let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
                    let deletePoint = CGPoint(x: controls.delete.midX, y: controls.delete.midY)
                    XCTAssertEqual(router.tapTarget(at: deletePoint, in: context)?.objectID, .chord(selectedID))
                    XCTAssertEqual(router.tapTarget(at: deletePoint, in: context)?.action, .delete)
                    for (grip, hit, edgeX, action) in [
                        (controls.leadingResize, leadingHit, body.minX, RenderedEditAction.resizeLeading),
                        (controls.trailingResize, trailingHit, body.maxX, .resizeTrailing)
                    ] {
                        assertAttached(grip, hit: hit, box: body, edgeX: edgeX, scale: scale)
                        let point = CGPoint(x: grip.midX, y: grip.midY)
                        XCTAssertFalse(grip.contains(deletePoint),
                            "The delete button center must remain separate from each painted pill")
                        XCTAssertNotEqual(router.tapTarget(at: point, in: context)?.action, .delete,
                            "An overlapping delete halo must yield at the painted grip")
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.objectID, .chord(selectedID))
                        XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action)
                    }
                }
            }
        }
    }

    private func assertAttached(_ grip: CGRect, hit: CGRect, box: CGRect, edgeX: CGFloat, scale: CGFloat,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(grip.midX, edgeX, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(grip.midY, box.midY, accuracy: 0.000_001, file: file, line: line)
        XCTAssertGreaterThan(grip.width, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(grip.width * scale, 8.000_001, file: file, line: line)
        XCTAssertLessThanOrEqual(grip.width, box.width / 3 + 0.000_001, file: file, line: line)
        XCTAssertEqual(grip.height * scale, 18, accuracy: 0.001, file: file, line: line)
        XCTAssertGreaterThanOrEqual(hit.width * scale, 41.999, file: file, line: line)
        XCTAssertGreaterThanOrEqual(hit.height * scale, 41.999, file: file, line: line)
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
