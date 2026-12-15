#if canImport(UIKit)
import CoreGraphics
import XCTest
@testable import iChart

final class RenderedEditTargetProvidersTests: XCTestCase {
    func testProviderSetExposesRenderedObjectFamilies() {
        let fixture = pageFixture()
        let context = RenderedEditContext(
            pageLayout: fixture.pageLayout,
            committedChordBarlineMeasures: [fixture.measure]
        )

        let objectIDs = Set(
            RenderedEditTargetProviderSet.renderedPageProviders
                .flatMap { $0.hitTargets(in: context) }
                .map(\.objectID)
        )

        XCTAssertTrue(objectIDs.contains(.chord(fixture.chordID)))
        XCTAssertTrue(objectIDs.contains(.committedChordBarline(afterMeasureID: fixture.measureID)))
        XCTAssertTrue(objectIDs.contains(.cueText(fixture.cueTextID)))
        XCTAssertTrue(objectIDs.contains(.roadmapMarker(fixture.roadmapID)))
        XCTAssertTrue(objectIDs.contains(.measure(fixture.measureID)))
        XCTAssertTrue(objectIDs.contains(.header))
    }

    func testChordProviderMatchesExistingBodyAndSelectedControls() throws {
        let fixture = pageFixture()
        let chordObjectID = RenderedEditObjectID.chord(fixture.chordID)
        let router = RenderedEditRouter()
        var selection = RenderedEditSelectionState()
        selection.select(chordObjectID)
        let context = RenderedEditContext(pageLayout: fixture.pageLayout, selection: selection)

        let bodyLocation = CGPoint(x: fixture.chordLayout.frame.midX, y: fixture.chordLayout.frame.midY)
        let legacyBodyTarget = LeadSheetChordEditOverlayGeometry.hitTarget(
            at: bodyLocation,
            in: fixture.pageLayout
        )
        let bodyTarget = try XCTUnwrap(router.tapTarget(at: bodyLocation, in: context))

        XCTAssertEqual(legacyBodyTarget?.chordID, fixture.chordID)
        XCTAssertEqual(bodyTarget.objectID, chordObjectID)
        XCTAssertEqual(bodyTarget.action, .select)

        let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: fixture.chordLayout)
        let legacyDeleteTarget = LeadSheetChordEditOverlayGeometry.hitTarget(
            at: CGPoint(x: controls.delete.midX, y: controls.delete.midY),
            in: fixture.pageLayout
        )
        let deleteTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: controls.delete.midX, y: controls.delete.midY),
                in: context
            )
        )

        XCTAssertEqual(legacyDeleteTarget?.chordID, fixture.chordID)
        XCTAssertEqual(legacyDeleteTarget?.action, .delete)
        XCTAssertEqual(deleteTarget.objectID, chordObjectID)
        XCTAssertEqual(deleteTarget.action, .delete)
        XCTAssertEqual(deleteTarget.priority, .selectedObjectDestructiveControl)
    }

    func testSelectedChordResizeHandleBeatsMoveBodyForDrag() throws {
        let fixture = pageFixture()
        let chordObjectID = RenderedEditObjectID.chord(fixture.chordID)
        let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: fixture.chordLayout)
        var selection = RenderedEditSelectionState()
        selection.select(chordObjectID)
        let context = RenderedEditContext(pageLayout: fixture.pageLayout, selection: selection)

        let dragTarget = try XCTUnwrap(
            RenderedEditRouter().dragTarget(
                at: CGPoint(x: controls.trailingResize.midX, y: controls.trailingResize.midY),
                in: context
            )
        )

        XCTAssertEqual(dragTarget.objectID, chordObjectID)
        XCTAssertEqual(dragTarget.action, .resizeTrailing)
        XCTAssertEqual(dragTarget.priority, .selectedObjectResizeHandle)

        let leadingDragTarget = RenderedEditRouter().dragTarget(
            at: CGPoint(x: controls.leadingResize.midX, y: controls.leadingResize.midY),
            in: context
        )
        XCTAssertEqual(leadingDragTarget?.objectID, chordObjectID)
        XCTAssertEqual(leadingDragTarget?.action, .resizeLeading)
    }

    func testNarrowChordBodyInteriorStaysSelectableAndMovableBetweenAttachedPills() throws {
        for width: CGFloat in [14, 20, 28] {
            let fixture = pageFixture(chordFrame: CGRect(x: 130, y: 128, width: width, height: 28))
            let objectID = RenderedEditObjectID.chord(fixture.chordID)
            let context = RenderedEditContext(pageLayout: fixture.pageLayout,
                selection: RenderedEditSelectionState(selectedObjectID: objectID))
            let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: fixture.chordLayout)
            let deleteHit = controls.delete.insetBy(dx: -LeadSheetChordEditOverlayGeometry.controlHitOutset,
                dy: -LeadSheetChordEditOverlayGeometry.controlHitOutset)
            let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
            let box = LeadSheetChordEditOverlayGeometry.editFrame(for: fixture.chordLayout)
            for fraction: CGFloat in [0.25, 0.5, 0.75] {
                let point = CGPoint(x: box.minX + box.width * fraction, y: box.midY)
                XCTAssertFalse(deleteHit.contains(point))
                XCTAssertFalse(controls.leadingResize.contains(point))
                XCTAssertFalse(controls.trailingResize.contains(point))
                XCTAssertEqual(router.tapTarget(at: point, in: context)?.action, .select)
                let move = try XCTUnwrap(router.dragTarget(at: point, in: context))
                XCTAssertEqual(move.objectID, objectID)
                XCTAssertEqual(move.action, .move)
            }
            for (pill, edgeX, action) in [
                (controls.leadingResize, box.minX, RenderedEditAction.resizeLeading),
                (controls.trailingResize, box.maxX, .resizeTrailing)
            ] {
                XCTAssertEqual(pill.midX, edgeX, accuracy: 0.000_001)
                XCTAssertEqual(pill.midY, box.midY, accuracy: 0.000_001)
                XCTAssertEqual(pill.width, min(8, box.width / 3), accuracy: 0.000_001)
                XCTAssertEqual(pill.height, 18, accuracy: 0.001)
                let target = try XCTUnwrap(router.dragTarget(at: CGPoint(x: pill.midX, y: pill.midY), in: context))
                XCTAssertEqual(target.objectID, objectID)
                XCTAssertEqual(target.action, action)
            }
        }
    }

    func testSelectContextAllowsUnselectedChordBodyMoveWithoutStealingOutsideHalo() throws {
        let fixture = pageFixture(chordFrame: CGRect(x: 130, y: 128, width: 20, height: 28))
        let context = RenderedEditContext(pageLayout: fixture.pageLayout, allowsUnselectedChordMove: true)
        let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
        let center = CGPoint(x: fixture.chordLayout.frame.midX, y: fixture.chordLayout.frame.midY)
        let target = try XCTUnwrap(router.dragTarget(at: center, in: context))
        XCTAssertEqual(target.objectID, .chord(fixture.chordID))
        XCTAssertEqual(target.action, .move)
        XCTAssertFalse(target.requiresSelection)

        let selectionFrame = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: fixture.chordLayout)
        let outsideBody = CGPoint(x: selectionFrame.minX - 4, y: selectionFrame.midY)
        XCTAssertNil(router.dragTarget(at: outsideBody, in: context),
            "Direct movement must not give every unselected chord the selected movement halo")
    }

    func testSelectedChordXOwnsOnlyItsPaintedCircleOverAnotherChordInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for scale: CGFloat in [0.5, 1, 2.5] {
                let fixture = pageFixture(chordFrame: CGRect(x: 130, y: 220, width: 20, height: 28))
                let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: fixture.chordLayout,
                    in: fixture.pageLayout, screenPointsPerDisplayedPoint: scale)
                let center = CGPoint(x: controls.delete.midX, y: controls.delete.midY)
                let neighbor = LeadSheetChordLayout(id: UUID(), text: "G",
                    frame: controls.delete.insetBy(dx: -5 / scale, dy: -5 / scale), snapGuideTarget: center)
                var page = fixture.pageLayout
                page.systems[0].measures[0].chordLayouts.append(neighbor)
                var context = RenderedEditContext(pageLayout: page, layoutStyle: style,
                    screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
                let router = RenderedEditRouter()
                XCTAssertEqual(router.tapTarget(at: center, in: context)?.objectID, .chord(neighbor.id))
                XCTAssertEqual(router.dragTarget(at: center, in: context)?.objectID, .chord(neighbor.id))

                context.selection.select(.chord(fixture.chordID))
                for point in [center, CGPoint(x: center.x + 8 / scale, y: center.y)] {
                    let tap = try XCTUnwrap(router.tapTarget(at: point, in: context))
                    XCTAssertEqual(tap.objectID, .chord(fixture.chordID))
                    XCTAssertEqual(tap.action, .delete)
                    XCTAssertTrue(tap.requiresSelection)
                    XCTAssertNil(router.dragTarget(at: point, in: context))
                    let hit = LeadSheetChordEditOverlayGeometry.hitTarget(at: point, in: page,
                        selectedChordID: fixture.chordID, screenPointsPerDisplayedPoint: scale)
                    XCTAssertEqual(hit?.chordID, fixture.chordID)
                    XCTAssertEqual(hit?.action, .delete)
                    XCTAssertNil(LeadSheetChordEditOverlayGeometry.moveHitTarget(at: point, in: page,
                        selectedChordID: fixture.chordID, screenPointsPerDisplayedPoint: scale))
                }

                // The corner of the bounding square and the larger invisible
                // tap padding belong to the visible chord underneath.
                let corner = CGPoint(x: center.x + 8 / scale, y: center.y + 8 / scale)
                XCTAssertTrue(controls.delete.contains(corner))
                for point in [corner, CGPoint(x: center.x + 11 / scale, y: center.y)] {
                    XCTAssertTrue(neighbor.frame.contains(point))
                    let tap = try XCTUnwrap(router.tapTarget(at: point, in: context))
                    XCTAssertEqual(tap.objectID, .chord(neighbor.id))
                    XCTAssertEqual(tap.action, .select)
                    let drag = try XCTUnwrap(router.dragTarget(at: point, in: context))
                    XCTAssertEqual(drag.objectID, .chord(neighbor.id))
                    XCTAssertEqual(drag.action, .move)
                    XCTAssertNil(LeadSheetChordEditOverlayGeometry.selectedDeleteHitTarget(at: point, in: page,
                        selectedChordID: fixture.chordID, screenPointsPerDisplayedPoint: scale))
                }
                var intent = RenderedEditTapIntent()
                intent.begin(target: router.tapTarget(at: corner, in: context), startLocation: corner,
                    screenPointsPerDisplayedPoint: scale)
                let edge = CGPoint(x: center.x + 6 / scale, y: center.y + 6 / scale)
                let end = try XCTUnwrap(router.tapTarget(at: edge, in: context))
                XCTAssertEqual(end.action, .delete)
                XCTAssertNil(intent.resolvedTarget(at: end, endLocation: edge),
                    "A slight drift from the neighboring chord onto the X cannot acquire delete intent")
            }
        }
    }

    func testUnselectedChordBodyCannotStartMove() {
        let fixture = pageFixture()
        let context = RenderedEditContext(pageLayout: fixture.pageLayout)
        let bodyLocation = CGPoint(x: fixture.chordLayout.frame.midX, y: fixture.chordLayout.frame.midY)

        XCTAssertNil(RenderedEditRouter().dragTarget(at: bodyLocation, in: context))
    }

    func testUnselectedChordMoveHaloDoesNotStealMeasureTap() throws {
        let fixture = pageFixture()
        let selectionFrame = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: fixture.chordLayout)
        let previousMoveHalo = LeadSheetChordEditOverlayGeometry.selectedMoveBodyFrame(for: fixture.chordLayout)
        let location = CGPoint(x: selectionFrame.minX - 4, y: selectionFrame.midY)

        XCTAssertTrue(previousMoveHalo.contains(location))
        XCTAssertFalse(selectionFrame.contains(location))
        XCTAssertTrue(fixture.measure.frame.insetBy(dx: -6, dy: -6).contains(location))

        let target = try XCTUnwrap(
            RenderedEditRouter().tapTarget(
                at: location,
                in: RenderedEditContext(pageLayout: fixture.pageLayout)
            )
        )

        XCTAssertEqual(target.objectID, .measure(fixture.measureID))
        XCTAssertEqual(target.action, .select)
    }

    func testSelectedChordKeepsForgivingMoveHaloForDrag() throws {
        let fixture = pageFixture()
        let chordObjectID = RenderedEditObjectID.chord(fixture.chordID)
        let selectionFrame = LeadSheetChordEditOverlayGeometry.bodySelectionFrame(for: fixture.chordLayout)
        let moveFrame = LeadSheetChordEditOverlayGeometry.selectedMoveBodyFrame(for: fixture.chordLayout)
        let location = CGPoint(x: selectionFrame.midX, y: selectionFrame.minY - 6)
        var selection = RenderedEditSelectionState()
        selection.select(chordObjectID)

        XCTAssertTrue(moveFrame.contains(location))
        XCTAssertFalse(selectionFrame.contains(location))

        let dragTarget = try XCTUnwrap(
            RenderedEditRouter().dragTarget(
                at: location,
                in: RenderedEditContext(pageLayout: fixture.pageLayout, selection: selection)
            )
        )

        XCTAssertEqual(dragTarget.objectID, chordObjectID)
        XCTAssertEqual(dragTarget.action, .move)
    }

    func testOverlappingChordTapSelectsChordNearestToTouch() throws {
        let leftChordID = UUID()
        let rightChordID = UUID()
        let provider = FixedHitTargetProvider(targets: [
            RenderedEditHitTarget(
                objectID: .chord(leftChordID),
                action: .select,
                priority: .objectBodySelect,
                frame: CGRect(x: 100, y: 100, width: 52, height: 36),
                requiresSelection: false,
                mutationRisk: .nonMutating
            ),
            RenderedEditHitTarget(
                objectID: .chord(rightChordID),
                action: .select,
                priority: .objectBodySelect,
                frame: CGRect(x: 132, y: 100, width: 52, height: 36),
                requiresSelection: false,
                mutationRisk: .nonMutating
            )
        ])

        let target = try XCTUnwrap(
            RenderedEditRouter(providers: [provider]).tapTarget(
                at: CGPoint(x: 148, y: 118),
                in: RenderedEditContext(pageLayout: pageFixture().pageLayout)
            )
        )

        XCTAssertEqual(target.objectID, .chord(rightChordID))
    }

    func testOverlappingUnselectedChordMoveHaloCannotBlockSelectedChordDrag() throws {
        let blockingChordID = UUID()
        let selectedChordID = UUID()
        let overlapFrame = CGRect(x: 100, y: 100, width: 72, height: 44)
        let provider = FixedHitTargetProvider(targets: [
            RenderedEditHitTarget(
                objectID: .chord(blockingChordID),
                action: .move,
                priority: .selectedObjectMoveBody,
                frame: overlapFrame,
                requiresSelection: true,
                mutationRisk: .visual
            ),
            RenderedEditHitTarget(
                objectID: .chord(selectedChordID),
                action: .move,
                priority: .selectedObjectMoveBody,
                frame: overlapFrame,
                requiresSelection: true,
                mutationRisk: .visual
            )
        ])
        var selection = RenderedEditSelectionState()
        selection.select(.chord(selectedChordID))

        let target = try XCTUnwrap(
            RenderedEditRouter(providers: [provider]).dragTarget(
                at: CGPoint(x: overlapFrame.midX, y: overlapFrame.midY),
                in: RenderedEditContext(
                    pageLayout: pageFixture().pageLayout,
                    selection: selection
                )
            )
        )

        XCTAssertEqual(target.objectID, .chord(selectedChordID))
        XCTAssertEqual(target.action, .move)
    }

    func testCompactSimpleSheetMeasureLetsSecondOverlappingChordStartDrag() throws {
        var chart = Chart.blank(
            title: "Compact Chord Drag",
            measureCount: 6,
            layoutStyle: .simpleChordSheet
        )
        let measureIDs = chart.measures.map(\.id)
        for measureID in measureIDs {
            _ = chart.setMeasureManualLayoutWidth(96, for: measureID)
        }
        let targetMeasureID = try XCTUnwrap(measureIDs.first)
        let leftChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Bb"),
                rawInput: "Bb",
                to: targetMeasureID,
                atFraction: 0.14
            )
        )
        let rightChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: targetMeasureID,
                atFraction: 0.35
            )
        )
        XCTAssertTrue(
            chart.moveChordEventInCommittedChordLane(
                leftChordID,
                to: targetMeasureID,
                atFraction: 0.14
            )
        )
        XCTAssertTrue(
            chart.moveChordEventInCommittedChordLane(
                rightChordID,
                to: targetMeasureID,
                atFraction: 0.35
            )
        )

        let pageLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 768, height: 1_024)
        )
        let measure = try XCTUnwrap(
            pageLayout.systems
                .flatMap(\.measures)
                .first { $0.sourceMeasureID == targetMeasureID }
        )
        let leftChord = try XCTUnwrap(measure.chordLayouts.first { $0.id == leftChordID })
        let rightChord = try XCTUnwrap(measure.chordLayouts.first { $0.id == rightChordID })
        let overlap = LeadSheetChordEditOverlayGeometry
            .selectedMoveBodyFrame(for: leftChord)
            .intersection(
                LeadSheetChordEditOverlayGeometry.selectedMoveBodyFrame(for: rightChord)
            )
        XCTAssertFalse(overlap.isNull)
        XCTAssertGreaterThan(overlap.width, 0)

        var selection = RenderedEditSelectionState()
        selection.select(.chord(rightChordID))
        let target = try XCTUnwrap(
            RenderedEditRouter().dragTarget(
                at: CGPoint(x: overlap.midX, y: overlap.midY),
                in: RenderedEditContext(pageLayout: pageLayout, selection: selection)
            )
        )

        XCTAssertEqual(target.objectID, .chord(rightChordID))
        XCTAssertEqual(target.action, .move)
    }

    func testSelectedRenderedObjectsCanStartMoveThroughRouter() throws {
        let fixture = pageFixture()
        let router = RenderedEditRouter()

        var chordSelection = RenderedEditSelectionState()
        chordSelection.select(.chord(fixture.chordID))
        let chordDrag = try XCTUnwrap(
            router.dragTarget(
                at: CGPoint(x: fixture.chordLayout.frame.midX, y: fixture.chordLayout.frame.midY),
                in: RenderedEditContext(pageLayout: fixture.pageLayout, selection: chordSelection)
            )
        )
        XCTAssertEqual(chordDrag.objectID, .chord(fixture.chordID))
        XCTAssertEqual(chordDrag.action, .move)

        var cueSelection = RenderedEditSelectionState()
        cueSelection.select(.cueText(fixture.cueTextID))
        let cueDrag = try XCTUnwrap(
            router.dragTarget(
                at: CGPoint(x: fixture.cueTextLayout.frame.midX, y: fixture.cueTextLayout.frame.midY),
                in: RenderedEditContext(pageLayout: fixture.pageLayout, selection: cueSelection)
            )
        )
        XCTAssertEqual(cueDrag.objectID, .cueText(fixture.cueTextID))
        XCTAssertEqual(cueDrag.action, .move)

        var roadmapSelection = RenderedEditSelectionState()
        roadmapSelection.select(.roadmapMarker(fixture.roadmapID))
        let roadmapDrag = try XCTUnwrap(
            router.dragTarget(
                at: CGPoint(x: fixture.roadmapLayout.frame.midX, y: fixture.roadmapLayout.frame.midY),
                in: RenderedEditContext(pageLayout: fixture.pageLayout, selection: roadmapSelection)
            )
        )
        XCTAssertEqual(roadmapDrag.objectID, .roadmapMarker(fixture.roadmapID))
        XCTAssertEqual(roadmapDrag.action, .move)
    }

    func testCommittedBarlineProviderMatchesExistingLineAndSelectedDeleteControl() throws {
        let fixture = pageFixture()
        let barlineObjectID = RenderedEditObjectID.committedChordBarline(afterMeasureID: fixture.measureID)
        var selection = RenderedEditSelectionState()
        selection.select(barlineObjectID)
        let context = RenderedEditContext(
            pageLayout: fixture.pageLayout,
            selection: selection,
            committedChordBarlineMeasures: [fixture.measure]
        )
        let router = RenderedEditRouter()
        let lineFrame = LeadSheetCommittedChordBarlineOverlayGeometry.lineFrame(for: fixture.measure)
        let lineLocation = CGPoint(x: lineFrame.midX, y: lineFrame.midY)

        let legacyLineTarget = LeadSheetCommittedChordBarlineOverlayGeometry.hitTarget(
            at: lineLocation,
            measures: [fixture.measure],
            selectedMeasureID: fixture.measureID
        )
        let lineTarget = try XCTUnwrap(router.tapTarget(at: lineLocation, in: context))

        XCTAssertEqual(legacyLineTarget, CommittedChordBarlineHitTarget(measureID: fixture.measureID, action: .select))
        XCTAssertEqual(lineTarget.objectID, barlineObjectID)
        XCTAssertEqual(lineTarget.action, .select)

        let deleteFrame = LeadSheetCommittedChordBarlineOverlayGeometry.controlFrames(for: fixture.measure).delete
        let legacyDeleteTarget = LeadSheetCommittedChordBarlineOverlayGeometry.hitTarget(
            at: CGPoint(x: deleteFrame.midX, y: deleteFrame.midY),
            measures: [fixture.measure],
            selectedMeasureID: fixture.measureID
        )
        let deleteTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: deleteFrame.midX, y: deleteFrame.midY),
                in: context
            )
        )

        XCTAssertEqual(
            legacyDeleteTarget,
            CommittedChordBarlineHitTarget(measureID: fixture.measureID, action: .delete)
        )
        XCTAssertEqual(deleteTarget.objectID, barlineObjectID)
        XCTAssertEqual(deleteTarget.action, .delete)
        XCTAssertEqual(deleteTarget.mutationRisk, .structural)
    }

    func testCommittedBarlineProviderOmitsSimpleChordTerminalBoundary() throws {
        let fixture = pageFixture(isOpen: false)
        let barlineObjectID = RenderedEditObjectID.committedChordBarline(afterMeasureID: fixture.measureID)
        var selection = RenderedEditSelectionState()
        selection.select(barlineObjectID)
        let context = RenderedEditContext(
            pageLayout: fixture.pageLayout,
            layoutStyle: .simpleChordSheet,
            selection: selection,
            committedChordBarlineMeasures: [fixture.measure]
        )
        let router = RenderedEditRouter(providers: [CommittedChordBarlineRenderedEditHitTargetProvider()])
        let lineFrame = LeadSheetCommittedChordBarlineOverlayGeometry.lineFrame(for: fixture.measure)
        let deleteFrame = LeadSheetCommittedChordBarlineOverlayGeometry.controlFrames(for: fixture.measure).delete

        XCTAssertTrue(
            LeadSheetSimpleChordTerminalBarlineGeometry.usesTerminalBarlineAsTrailingBoundary(
                for: fixture.pageLayout.systems[0],
                paperFrame: fixture.pageLayout.paperFrame,
                layoutStyle: .simpleChordSheet
            )
        )
        XCTAssertNil(
            router.tapTarget(
                at: CGPoint(x: lineFrame.midX, y: lineFrame.midY),
                in: context
            )
        )
        XCTAssertNil(
            router.tapTarget(
                at: CGPoint(x: deleteFrame.midX, y: deleteFrame.midY),
                in: context
            )
        )
    }

    func testCommittedBarlineLineWinsOverOverlappingChordBody() throws {
        let fixture = pageFixture(
            chordFrame: CGRect(x: 292, y: 128, width: 56, height: 28)
        )
        let lineFrame = LeadSheetCommittedChordBarlineOverlayGeometry.lineFrame(for: fixture.measure)
        let context = RenderedEditContext(
            pageLayout: fixture.pageLayout,
            committedChordBarlineMeasures: [fixture.measure]
        )

        let target = try XCTUnwrap(
            RenderedEditRouter().tapTarget(
                at: CGPoint(x: lineFrame.midX, y: lineFrame.midY),
                in: context
            )
        )

        XCTAssertEqual(target.objectID, .committedChordBarline(afterMeasureID: fixture.measureID))
        XCTAssertEqual(target.action, .select)
    }

    func testMeasureBodyLosesToChordCueAndRoadmapObjectHits() throws {
        let fixture = pageFixture()
        let router = RenderedEditRouter()
        let context = RenderedEditContext(pageLayout: fixture.pageLayout)

        let chordTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: fixture.chordLayout.frame.midX, y: fixture.chordLayout.frame.midY),
                in: context
            )
        )
        let cueTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: fixture.cueTextLayout.frame.midX, y: fixture.cueTextLayout.frame.midY),
                in: context
            )
        )
        let roadmapTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: fixture.roadmapLayout.frame.midX, y: fixture.roadmapLayout.frame.midY),
                in: context
            )
        )

        XCTAssertEqual(chordTarget.objectID, .chord(fixture.chordID))
        XCTAssertEqual(cueTarget.objectID, .cueText(fixture.cueTextID))
        XCTAssertEqual(roadmapTarget.objectID, .roadmapMarker(fixture.roadmapID))
    }

    func testMeasureResizeHandlesRequireSelectedMeasure() throws {
        let fixture = pageFixture()
        let router = RenderedEditRouter()
        let handles = LeadSheetMeasureResizeGeometry.handleFrames(for: fixture.measure)
        let leftHandlePoint = CGPoint(x: handles.left.midX, y: handles.left.midY)
        let rightHandlePoint = CGPoint(x: handles.right.midX, y: handles.right.midY)

        XCTAssertNil(
            router.dragTarget(
                at: leftHandlePoint,
                in: RenderedEditContext(pageLayout: fixture.pageLayout)
            )
        )

        var selection = RenderedEditSelectionState()
        selection.select(.measure(fixture.measureID))
        let context = RenderedEditContext(pageLayout: fixture.pageLayout, selection: selection)

        let leftTarget = try XCTUnwrap(router.dragTarget(at: leftHandlePoint, in: context))
        XCTAssertEqual(leftTarget.objectID, .measure(fixture.measureID))
        XCTAssertEqual(leftTarget.action, .resizeLeft)
        XCTAssertEqual(leftTarget.priority, .selectedObjectResizeHandle)
        XCTAssertEqual(leftTarget.mutationRisk, .visual)

        let rightTarget = try XCTUnwrap(router.dragTarget(at: rightHandlePoint, in: context))
        XCTAssertEqual(rightTarget.objectID, .measure(fixture.measureID))
        XCTAssertEqual(rightTarget.action, .resizeRight)
        XCTAssertEqual(rightTarget.priority, .selectedObjectResizeHandle)
        XCTAssertEqual(rightTarget.mutationRisk, .visual)
    }

    func testShippedMeasureResizeEdgesMatchLegacyAndPaperAvailability() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                var chart = Chart.blank(title: "Measure edge availability", measureCount: 3, layoutStyle: style)
                chart.hasCompletedInitialSetup = true
                for row in chart.systems.indices {
                    for index in chart.systems[row].measures.indices {
                        chart.systems[row].measures[index].authoringState = .committed
                    }
                }
                let ids = chart.measures.map(\.id)
                if paper {
                    XCTAssertTrue(chart.adoptPaperMeasureLayout([[
                        ids[0]: 0...0.3, ids[1]: 0.3...0.6, ids[2]: 0.6...0.9
                    ]]))
                }
                let page = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                    pageSize: CGSize(width: 900, height: 1_400))
                let system = try XCTUnwrap(page.systems.first)
                for index in [0, 1] {
                    let source = try XCTUnwrap(system.measures.first { $0.sourceMeasureID == ids[index] })
                    let measure = LeadSheetMeasureResizeGeometry.editableMeasureLayout(source, layoutStyle: style)
                    let handles = LeadSheetMeasureResizeGeometry.handleFrames(for: measure)
                    let left = CGPoint(x: handles.left.midX, y: handles.left.midY)
                    let right = CGPoint(x: handles.right.midX, y: handles.right.midY)
                    let router = RenderedEditRouter(providers: [MeasureRenderedEditHitTargetProvider()])
                    let unselected = RenderedEditContext(pageLayout: page, layoutStyle: style)
                    XCTAssertNil(router.dragTarget(at: left, in: unselected))
                    XCTAssertNil(router.dragTarget(at: right, in: unselected))
                    let selected = RenderedEditContext(pageLayout: page, layoutStyle: style,
                        selection: RenderedEditSelectionState(selectedObjectID: .measure(ids[index])))
                    let leadingTarget = try XCTUnwrap(router.dragTarget(at: left, in: selected))
                    XCTAssertEqual(leadingTarget.objectID, .measure(ids[index]))
                    XCTAssertEqual(leadingTarget.action, .resizeLeft)
                    XCTAssertEqual(leadingTarget.priority, .selectedObjectResizeHandle)
                    XCTAssertEqual(leadingTarget.mutationRisk, .visual)
                    let target = try XCTUnwrap(router.dragTarget(at: right, in: selected))
                    XCTAssertEqual(target.objectID, .measure(ids[index]))
                    XCTAssertEqual(target.action, .resizeRight)
                    XCTAssertEqual(target.priority, .selectedObjectResizeHandle)
                    XCTAssertEqual(target.mutationRisk, .visual)
                }
            }
        }
    }

    func testOpenSimpleChordRowEndMeasureResizeHitTargetMatchesDisplayedHandle() throws {
        let fixture = pageFixture(isOpen: true)
        let router = RenderedEditRouter()
        let displayMeasure = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(
            fixture.measure,
            in: fixture.pageLayout.systems[0],
            paperFrame: fixture.pageLayout.paperFrame,
            layoutStyle: .simpleChordSheet
        )
        let displayedHandles = LeadSheetMeasureResizeGeometry.handleFrames(for: displayMeasure)
        let unextendedHandles = LeadSheetMeasureResizeGeometry.handleFrames(for: fixture.measure)

        XCTAssertGreaterThan(displayMeasure.frame.maxX, fixture.measure.frame.maxX)

        var selection = RenderedEditSelectionState()
        selection.select(.measure(fixture.measureID))
        let context = RenderedEditContext(
            pageLayout: fixture.pageLayout,
            layoutStyle: .simpleChordSheet,
            selection: selection
        )

        let displayedRightTarget = try XCTUnwrap(
            router.dragTarget(
                at: CGPoint(x: displayedHandles.right.midX, y: displayedHandles.right.midY),
                in: context
            )
        )
        XCTAssertEqual(displayedRightTarget.objectID, .measure(fixture.measureID))
        XCTAssertEqual(displayedRightTarget.action, .resizeRight)

        XCTAssertNil(
            router.dragTarget(
                at: CGPoint(x: unextendedHandles.right.midX, y: unextendedHandles.right.midY),
                in: context
            )
        )
    }

    func testStructuralProvidersOpenEditorsOrSelectAnEndingBeforeEditing() throws {
        var fixture = pageFixture()
        let repeatID = UUID()
        let endingID = UUID()
        let repeatMarker = LeadSheetRepeatMarkerLayout(
            roadmapObjectID: repeatID,
            edge: .leading,
            frame: CGRect(x: 96, y: 156, width: 16, height: 34)
        )
        let endingLayout = LeadSheetEndingLayout(
            roadmapObjectID: endingID,
            systemIndex: 0,
            type: .ending1,
            text: "1.",
            frame: CGRect(x: 112, y: 96, width: 140, height: 20),
            showsText: true,
            showsLeadingHook: true,
            showsTrailingHook: true
        )
        let timeFrame = CGRect(x: 64, y: 144, width: 34, height: 58)

        fixture.measure.repeatMarkerLayouts = [repeatMarker]
        fixture.pageLayout.systems[0].measures[0] = fixture.measure
        fixture.pageLayout.systems[0].endingLayouts = [endingLayout]
        fixture.pageLayout.systems[0].timeSignatureFrame = timeFrame

        let router = RenderedEditRouter()
        let context = RenderedEditContext(pageLayout: fixture.pageLayout)

        let repeatTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: repeatMarker.frame.midX, y: repeatMarker.frame.midY),
                in: context
            )
        )
        XCTAssertEqual(repeatTarget.objectID, .repeatSpan(repeatID))
        XCTAssertEqual(repeatTarget.action, .openInspector)
        XCTAssertEqual(repeatTarget.mutationRisk, .nonMutating)
        XCTAssertNil(
            router.dragTarget(
                at: CGPoint(x: repeatMarker.frame.midX, y: repeatMarker.frame.midY),
                in: context
            )
        )

        let endingTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: endingLayout.frame.midX, y: endingLayout.frame.midY),
                in: context
            )
        )
        XCTAssertEqual(endingTarget.objectID, .endingSpan(endingID))
        XCTAssertEqual(endingTarget.action, .select)
        XCTAssertEqual(endingTarget.mutationRisk, .nonMutating)
        XCTAssertNil(
            router.dragTarget(
                at: CGPoint(x: endingLayout.frame.midX, y: endingLayout.frame.midY),
                in: context
            )
        )

        let timeTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: timeFrame.midX, y: timeFrame.midY),
                in: context
            )
        )
        XCTAssertEqual(timeTarget.objectID, .timeSignatureChange(afterMeasureID: fixture.measureID))
        XCTAssertEqual(timeTarget.action, .openInspector)
        XCTAssertEqual(timeTarget.mutationRisk, .nonMutating)
        XCTAssertNil(
            router.dragTarget(
                at: CGPoint(x: timeFrame.midX, y: timeFrame.midY),
                in: context
            )
        )
    }

    func testTerminalRepeatHitTargetUsesRenderedTerminalFrame() throws {
        var chart = Chart.blank(title: "Terminal Repeat Target", measureCount: 6, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)
        XCTAssertTrue(chart.insertSimpleSystemBreak(before: measureIDs[4]))
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureIDs[0], endMeasureID: measureIDs[3])
        )
        let pageLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1400)
        )
        let firstSystem = try XCTUnwrap(pageLayout.systems.first)
        let terminalMeasure = try XCTUnwrap(firstSystem.measures.last)
        let trailingMarker = try XCTUnwrap(
            terminalMeasure.repeatMarkerLayouts.first { $0.edge == .trailing }
        )
        let terminalTrailingRepeatLineX = try XCTUnwrap(
            LeadSheetSimpleChordTerminalBarlineGeometry.terminalTrailingRepeatLineX(
                after: terminalMeasure,
                in: firstSystem,
                paperFrame: pageLayout.paperFrame,
                layoutStyle: chart.layoutStyle
            )
        )
        let router = RenderedEditRouter()
        let context = RenderedEditContext(pageLayout: pageLayout, layoutStyle: chart.layoutStyle)

        XCTAssertGreaterThan(terminalTrailingRepeatLineX, trailingMarker.frame.maxX)

        let visibleRepeatTarget = try XCTUnwrap(
            router.tapTarget(
                at: CGPoint(x: terminalTrailingRepeatLineX - 6, y: trailingMarker.frame.midY),
                in: context
            )
        )
        XCTAssertEqual(visibleRepeatTarget.objectID, .repeatSpan(repeatID))
        XCTAssertEqual(visibleRepeatTarget.action, .openInspector)

        let oldMarkerRepeatTargets = router.hitTargets(
            at: CGPoint(x: trailingMarker.frame.midX, y: trailingMarker.frame.midY),
            in: context
        )
        .filter { $0.objectID == .repeatSpan(repeatID) }
        XCTAssertTrue(oldMarkerRepeatTargets.isEmpty)
    }

    func testCueTextAndRoadmapControlsUseExistingSelectedControlFrames() throws {
        let fixture = pageFixture()
        var cueSelection = RenderedEditSelectionState()
        cueSelection.select(.cueText(fixture.cueTextID))
        let cueContext = RenderedEditContext(pageLayout: fixture.pageLayout, selection: cueSelection)
        let cueControls = LeadSheetCueTextEditOverlayGeometry.controlFrames(for: fixture.cueTextLayout)

        let cueDeleteTarget = try XCTUnwrap(
            RenderedEditRouter().tapTarget(
                at: CGPoint(x: cueControls.delete.midX, y: cueControls.delete.midY),
                in: cueContext
            )
        )
        XCTAssertEqual(cueDeleteTarget.objectID, .cueText(fixture.cueTextID))
        XCTAssertEqual(cueDeleteTarget.action, .delete)

        var roadmapSelection = RenderedEditSelectionState()
        roadmapSelection.select(.roadmapMarker(fixture.roadmapID))
        let roadmapContext = RenderedEditContext(pageLayout: fixture.pageLayout, selection: roadmapSelection)
        let roadmapDelete = LeadSheetRoadmapMarkerEditOverlayGeometry
            .controlFrames(for: fixture.roadmapLayout)
            .delete

        let roadmapDeleteTarget = try XCTUnwrap(
            RenderedEditRouter().tapTarget(
                at: CGPoint(x: roadmapDelete.midX, y: roadmapDelete.midY),
                in: roadmapContext
            )
        )
        XCTAssertEqual(roadmapDeleteTarget.objectID, .roadmapMarker(fixture.roadmapID))
        XCTAssertEqual(roadmapDeleteTarget.action, .delete)
    }

    func testHeaderProviderMatchesHeaderAuthoringTargetFrame() throws {
        let fixture = pageFixture()
        let context = RenderedEditContext(pageLayout: fixture.pageLayout)
        let location = CGPoint(
            x: fixture.pageLayout.header.handwrittenFrame.midX,
            y: fixture.pageLayout.header.handwrittenFrame.midY
        )

        XCTAssertTrue(
            LeadSheetCanvasInteractionTargeting.headerAuthoringContains(
                location,
                in: fixture.pageLayout
            )
        )

        let target = try XCTUnwrap(RenderedEditRouter().tapTarget(at: location, in: context))
        XCTAssertEqual(target.objectID, .header)
        XCTAssertEqual(target.action, .openInspector)
    }

    private struct PageFixture {
        var measureID: UUID
        var chordID: UUID
        var cueTextID: UUID
        var roadmapID: UUID
        var chordLayout: LeadSheetChordLayout
        var cueTextLayout: LeadSheetCueTextLayout
        var roadmapLayout: LeadSheetRoadmapMarkerLayout
        var measure: LeadSheetMeasureLayout
        var pageLayout: LeadSheetPageLayout
    }

    private struct FixedHitTargetProvider: RenderedEditHitTargetProvider {
        var targets: [RenderedEditHitTarget]

        func hitTargets(in context: RenderedEditContext) -> [RenderedEditHitTarget] {
            targets
        }
    }

    private func pageFixture(
        chordFrame: CGRect = CGRect(x: 130, y: 128, width: 60, height: 28),
        isOpen: Bool = false
    ) -> PageFixture {
        let measureID = UUID()
        let chordID = UUID()
        let cueTextID = UUID()
        let roadmapID = UUID()
        let measureFrame = CGRect(x: 100, y: 120, width: 240, height: 90)
        let chordLayout = LeadSheetChordLayout(
            id: chordID,
            text: "D7",
            frame: chordFrame,
            snapGuideTarget: CGPoint(x: chordFrame.midX, y: 178)
        )
        let cueTextLayout = LeadSheetCueTextLayout(
            id: cueTextID,
            text: "Solo",
            frame: CGRect(x: 202, y: 132, width: 44, height: 22),
            hitFrame: CGRect(x: 194, y: 126, width: 60, height: 34),
            position: .above,
            emphasis: .normal,
            scale: 1,
            beatFraction: 0.5,
            verticalOffset: 0
        )
        let roadmapLayout = LeadSheetRoadmapMarkerLayout(
            roadmapObjectID: roadmapID,
            type: .codaMarker,
            text: NotationGlyphCatalog.coda,
            frame: CGRect(x: 264, y: 128, width: 34, height: 34),
            movementFrame: measureFrame,
            anchorMeasureID: measureID,
            scale: 1
        )
        let measure = LeadSheetMeasureLayout(
            id: UUID(),
            sourceMeasureID: measureID,
            chordInkTargetMeasureID: measureID,
            index: 0,
            frame: measureFrame,
            staffFrame: CGRect(x: 108, y: 156, width: 224, height: 34),
            chordBandFrame: CGRect(x: 104, y: 124, width: 232, height: 34),
            writableFrame: CGRect(x: 104, y: 124, width: 232, height: 78),
            chordLayouts: [chordLayout],
            noteLayouts: [],
            repeatMarkerLayouts: [],
            cueTextLayouts: [cueTextLayout],
            leadingBarline: nil,
            barlineAfter: .single,
            meterChange: nil,
            meterChangeFrame: nil,
            trailingBarlineFrame: CGRect(x: 340, y: 156, width: 1.6, height: 34),
            isOpen: isOpen
        )
        let system = LeadSheetSystemLayout(
            id: UUID(),
            index: 0,
            frame: CGRect(x: 100, y: 120, width: 240, height: 90),
            staffLineYPositions: [],
            clefFrame: nil,
            keySignatureLayouts: [],
            keyTextFrame: nil,
            keyText: nil,
            timeSignatureFrame: nil,
            sectionTextFrame: nil,
            sectionText: nil,
            roadmapTextFrame: nil,
            roadmapText: nil,
            roadmapMarkerLayouts: [roadmapLayout],
            endingLayouts: [],
            measures: [measure]
        )
        let pageLayout = LeadSheetPageLayout(
            pageBounds: CGRect(x: 0, y: 0, width: 500, height: 600),
            paperFrame: CGRect(x: 40, y: 30, width: 420, height: 540),
            header: LeadSheetHeaderLayout(
                frame: CGRect(x: 60, y: 46, width: 380, height: 62),
                handwrittenFrame: CGRect(x: 60, y: 46, width: 380, height: 62),
                titleFrame: CGRect(x: 130, y: 58, width: 240, height: 34),
                composerFrame: nil,
                styleNoteFrame: nil,
                keyFrame: nil,
                meterFrame: nil
            ),
            systems: [system]
        )

        return PageFixture(
            measureID: measureID,
            chordID: chordID,
            cueTextID: cueTextID,
            roadmapID: roadmapID,
            chordLayout: chordLayout,
            cueTextLayout: cueTextLayout,
            roadmapLayout: roadmapLayout,
            measure: measure,
            pageLayout: pageLayout
        )
    }
}
#endif
