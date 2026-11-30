import XCTest
#if canImport(UIKit)
import PencilKit
import UIKit
#endif
@testable import iChart

final class ChartEditingTests: XCTestCase {
    func testAddCueTextUpdatesChartAndMeasure() {
        var chart = Chart.blank(title: "Test Chart")

        chart.addCueText("hits")

        XCTAssertEqual(chart.cueTexts.count, 1)
        XCTAssertEqual(chart.cueTexts.first?.text, "hits")
        XCTAssertEqual(chart.cueTexts.first?.scale, CueText.defaultScale)
        XCTAssertEqual(chart.systems[0].measures[0].cueTextIDs, [chart.cueTexts[0].id])
    }

    func testAddCueTextCanAttachToSelectedMeasureWithPositionAndEmphasis() throws {
        var chart = Chart.blank(title: "Cue Text", measureCount: 3)
        let targetMeasureID = chart.measures[1].id

        let cueTextID = try XCTUnwrap(
            chart.addCueText(
                "  tacet  ",
                anchorMeasureID: targetMeasureID,
                position: .above,
                emphasis: .strong
            )
        )

        let cueText = try XCTUnwrap(chart.cueText(id: cueTextID))
        XCTAssertEqual(cueText.text, "tacet")
        XCTAssertEqual(cueText.rawInput, "tacet")
        XCTAssertEqual(cueText.anchorMeasureID, targetMeasureID)
        XCTAssertEqual(cueText.position, .above)
        XCTAssertEqual(cueText.emphasis, .strong)
        XCTAssertEqual(chart.measure(id: targetMeasureID)?.cueTextIDs, [cueTextID])
        XCTAssertTrue(chart.measure(id: chart.measures[0].id)?.cueTextIDs.isEmpty == true)
    }

    func testAddCueTextRejectsEmptyOrMissingMeasure() {
        var chart = Chart.blank(title: "Cue Text", measureCount: 1)

        XCTAssertNil(chart.addCueText("   "))
        XCTAssertNil(chart.addCueText("hits", anchorMeasureID: UUID()))
        XCTAssertTrue(chart.cueTexts.isEmpty)
        XCTAssertTrue(chart.measures.allSatisfy(\.cueTextIDs.isEmpty))
    }

    func testDeleteCueTextsAttachedToMeasureClearsBackReferences() throws {
        var chart = Chart.blank(title: "Cue Text", measureCount: 2)
        let firstMeasureID = chart.measures[0].id
        let secondMeasureID = chart.measures[1].id
        let firstCueID = try XCTUnwrap(chart.addCueText("stop time", anchorMeasureID: firstMeasureID))
        let secondCueID = try XCTUnwrap(chart.addCueText("build", anchorMeasureID: secondMeasureID))

        XCTAssertEqual(chart.deleteCueTexts(attachedTo: firstMeasureID), 1)

        XCTAssertNil(chart.cueText(id: firstCueID))
        XCTAssertNotNil(chart.cueText(id: secondCueID))
        XCTAssertTrue(chart.measure(id: firstMeasureID)?.cueTextIDs.isEmpty == true)
        XCTAssertEqual(chart.measure(id: secondMeasureID)?.cueTextIDs, [secondCueID])
    }

    func testCueTextCanUpdateResizeAndDeleteSingleObject() throws {
        var chart = Chart.blank(title: "Cue Text", measureCount: 1)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let cueTextID = try XCTUnwrap(chart.addCueText("hits", anchorMeasureID: measureID))

        XCTAssertTrue(
            chart.updateCueText(
                cueTextID,
                text: "  stop time  ",
                scale: CueText.maximumScale + 4,
                emphasis: .strong,
                position: .above,
                verticalOffset: CueText.maximumVerticalOffset + 40
            )
        )

        var cueText = try XCTUnwrap(chart.cueText(id: cueTextID))
        XCTAssertEqual(cueText.text, "stop time")
        XCTAssertEqual(cueText.rawInput, "stop time")
        XCTAssertEqual(cueText.scale, CueText.maximumScale)
        XCTAssertEqual(cueText.verticalOffset, CueText.maximumVerticalOffset)
        XCTAssertEqual(cueText.emphasis, .strong)
        XCTAssertEqual(cueText.position, .above)
        XCTAssertEqual(chart.measure(id: measureID)?.cueTextIDs, [cueTextID])

        XCTAssertTrue(chart.resizeCueText(cueTextID, byScaleDelta: -10))
        cueText = try XCTUnwrap(chart.cueText(id: cueTextID))
        XCTAssertEqual(cueText.scale, CueText.minimumScale)

        XCTAssertFalse(chart.updateCueText(cueTextID, text: "   "))
        XCTAssertTrue(chart.deleteCueText(cueTextID))
        XCTAssertNil(chart.cueText(id: cueTextID))
        XCTAssertTrue(chart.measure(id: measureID)?.cueTextIDs.isEmpty == true)
        XCTAssertFalse(chart.deleteCueText(cueTextID))
    }

    func testCueTextMoveSnapsToPlacementSubdivisionAndUpdatesMeasureBackReferences() throws {
        var chart = Chart.blank(title: "Cue Text", measureCount: 2)
        let measureIDs = chart.measures.map(\.id)
        let cueTextID = try XCTUnwrap(chart.addCueText("hits", anchorMeasureID: measureIDs[0]))

        XCTAssertTrue(
            chart.moveCueText(
                cueTextID,
                to: measureIDs[1],
                atFraction: 0.38,
                verticalOffset: -22
            )
        )

        let cueText = try XCTUnwrap(chart.cueText(id: cueTextID))
        XCTAssertEqual(cueText.anchorMeasureID, measureIDs[1])
        XCTAssertEqual(try XCTUnwrap(cueText.beatFraction), 0.375, accuracy: 0.0001)
        XCTAssertEqual(cueText.verticalOffset, -22)
        XCTAssertTrue(chart.measure(id: measureIDs[0])?.cueTextIDs.isEmpty == true)
        XCTAssertEqual(chart.measure(id: measureIDs[1])?.cueTextIDs, [cueTextID])
    }

    func testCueTextMoveUsesSixteenthPlacementSubdivisionForEighthNoteMeter() throws {
        var chart = Chart.blank(title: "Cue Text", measureCount: 1)
        chart.defaultMeter = Meter(numerator: 6, denominator: 8)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let cueTextID = try XCTUnwrap(chart.addCueText("hits", anchorMeasureID: measureID))

        XCTAssertTrue(chart.moveCueText(cueTextID, to: measureID, atFraction: 0.10))

        let cueText = try XCTUnwrap(chart.cueText(id: cueTextID))
        XCTAssertEqual(try XCTUnwrap(cueText.beatFraction), 1.0 / 12.0, accuracy: 0.0001)
    }

    func testAddRoadmapObjectUpdatesChartAndMeasure() {
        var chart = Chart.blank(title: "Test Chart")

        chart.addRoadmapObject(.dcAlFine)

        XCTAssertEqual(chart.roadmapObjects.count, 1)
        XCTAssertEqual(chart.roadmapObjects.first?.type, .dcAlFine)
        XCTAssertEqual(chart.systems[0].measures[0].roadmapObjectIDs, [chart.roadmapObjects[0].id])
    }

    func testAddPointRoadmapMarkerCreatesMeasureAttachedNavigationMarker() throws {
        var chart = Chart.blank(title: "Roadmap Markers", measureCount: 2)
        let targetMeasureID = chart.measures[1].id

        let markerID = try XCTUnwrap(
            chart.addPointRoadmapMarker(.segno, anchorMeasureID: targetMeasureID)
        )

        let marker = try XCTUnwrap(chart.roadmapObject(id: markerID))
        XCTAssertEqual(marker.type, .segno)
        XCTAssertEqual(marker.startMeasureID, targetMeasureID)
        XCTAssertNil(marker.endMeasureID)
        XCTAssertEqual(marker.placement, .snappedTop)
        XCTAssertEqual(marker.rawInput, RoadmapType.segno.defaultDisplayText)
        XCTAssertEqual(chart.measure(id: targetMeasureID)?.roadmapObjectIDs, [markerID])
        XCTAssertTrue(chart.measure(id: chart.measures[0].id)?.roadmapObjectIDs.isEmpty == true)
    }

    func testPointRoadmapMarkersRejectSpanAndDeferredTypes() {
        var chart = Chart.blank(title: "Roadmap Markers", measureCount: 1)
        let measureID = chart.measures[0].id

        XCTAssertNil(chart.addPointRoadmapMarker(.repeatSpan, anchorMeasureID: measureID))
        XCTAssertNil(chart.addPointRoadmapMarker(.ending1, anchorMeasureID: measureID))
        XCTAssertNil(chart.addPointRoadmapMarker(.vampCount, anchorMeasureID: measureID))
        XCTAssertNil(chart.addPointRoadmapMarker(.fine, anchorMeasureID: UUID()))
        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        XCTAssertTrue(chart.measures.allSatisfy(\.roadmapObjectIDs.isEmpty))
    }

    func testPointRoadmapMarkersAvoidDuplicateSameTypeAtSameMeasure() throws {
        var chart = Chart.blank(title: "Roadmap Markers", measureCount: 1)
        let measureID = chart.measures[0].id

        let firstMarkerID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: measureID))
        let secondMarkerID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: measureID))
        let thirdMarkerID = try XCTUnwrap(chart.addPointRoadmapMarker(.noChord, anchorMeasureID: measureID))

        XCTAssertEqual(firstMarkerID, secondMarkerID)
        XCTAssertNotEqual(firstMarkerID, thirdMarkerID)
        XCTAssertEqual(chart.roadmapObjects.count, 2)
        XCTAssertEqual(Set(chart.pointRoadmapMarkerIDs(attachedTo: measureID)), [firstMarkerID, thirdMarkerID])
    }

    func testDeletePointRoadmapMarkersAttachedToMeasureClearsBackReferences() throws {
        var chart = Chart.blank(title: "Roadmap Markers", measureCount: 2)
        let firstMeasureID = chart.measures[0].id
        let secondMeasureID = chart.measures[1].id
        let firstMarkerID = try XCTUnwrap(chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: firstMeasureID))
        let secondMarkerID = try XCTUnwrap(chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: secondMeasureID))

        XCTAssertEqual(chart.deletePointRoadmapMarkers(attachedTo: firstMeasureID), 1)

        XCTAssertNil(chart.roadmapObject(id: firstMarkerID))
        XCTAssertNotNil(chart.roadmapObject(id: secondMarkerID))
        XCTAssertTrue(chart.measure(id: firstMeasureID)?.roadmapObjectIDs.isEmpty == true)
        XCTAssertEqual(chart.measure(id: secondMeasureID)?.roadmapObjectIDs, [secondMarkerID])
    }

    func testMovePointRoadmapMarkerRelocatesMeasureBackReferences() throws {
        var chart = Chart.blank(title: "Roadmap Markers", measureCount: 3)
        let measureIDs = chart.measures.map(\.id)
        let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.segno, anchorMeasureID: measureIDs[0]))
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureIDs[0], endMeasureID: measureIDs[1])
        )

        XCTAssertTrue(chart.movePointRoadmapMarker(markerID, to: measureIDs[2]))

        let marker = try XCTUnwrap(chart.roadmapObject(id: markerID))
        XCTAssertEqual(marker.startMeasureID, measureIDs[2])
        XCTAssertEqual(marker.anchorSystemID, chart.systems[0].id)
        XCTAssertTrue(chart.measure(id: measureIDs[0])?.roadmapObjectIDs.contains(markerID) == false)
        XCTAssertEqual(chart.measure(id: measureIDs[2])?.roadmapObjectIDs, [markerID])
        XCTAssertFalse(chart.movePointRoadmapMarker(markerID, to: measureIDs[2]))
        XCTAssertFalse(chart.movePointRoadmapMarker(repeatID, to: measureIDs[2]))
        XCTAssertFalse(chart.movePointRoadmapMarker(markerID, to: UUID()))
    }

    func testMovePointRoadmapMarkerHorizontallyClampsWithinMeasure() throws {
        var chart = Chart.blank(title: "Roadmap Markers", measureCount: 2)
        let measureIDs = chart.measures.map(\.id)
        let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.segno, anchorMeasureID: measureIDs[0]))
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureIDs[0], endMeasureID: measureIDs[1])
        )

        XCTAssertTrue(chart.movePointRoadmapMarkerHorizontally(markerID, toNormalizedOffset: 1.4))
        XCTAssertEqual(chart.roadmapObject(id: markerID)?.horizontalOffsetWithinMeasure, 1)
        XCTAssertFalse(chart.movePointRoadmapMarkerHorizontally(markerID, toNormalizedOffset: 1))
        XCTAssertTrue(chart.movePointRoadmapMarkerHorizontally(markerID, toNormalizedOffset: -0.25))
        XCTAssertEqual(chart.roadmapObject(id: markerID)?.horizontalOffsetWithinMeasure, 0)
        XCTAssertFalse(chart.movePointRoadmapMarkerHorizontally(repeatID, toNormalizedOffset: 0.5))
        XCTAssertFalse(chart.movePointRoadmapMarkerHorizontally(UUID(), toNormalizedOffset: 0.5))
        XCTAssertFalse(chart.movePointRoadmapMarkerHorizontally(markerID, toNormalizedOffset: .nan))
    }

    func testResizePointRoadmapMarkerClampsScale() throws {
        var chart = Chart.blank(title: "Roadmap Markers", measureCount: 2)
        let measureIDs = chart.measures.map(\.id)
        let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.segno, anchorMeasureID: measureIDs[0]))
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureIDs[0], endMeasureID: measureIDs[1])
        )

        XCTAssertEqual(chart.roadmapObject(id: markerID)?.resolvedScale, RoadmapObject.defaultScale)
        XCTAssertTrue(chart.resizePointRoadmapMarker(markerID, byScaleDelta: 10))
        XCTAssertEqual(chart.roadmapObject(id: markerID)?.scale, RoadmapObject.maximumScale)
        XCTAssertFalse(chart.resizePointRoadmapMarker(markerID, byScaleDelta: 1))
        XCTAssertTrue(chart.resizePointRoadmapMarker(markerID, byScaleDelta: -10))
        XCTAssertEqual(chart.roadmapObject(id: markerID)?.scale, RoadmapObject.minimumScale)
        XCTAssertFalse(chart.resizePointRoadmapMarker(repeatID, byScaleDelta: 1))
        XCTAssertFalse(chart.resizePointRoadmapMarker(UUID(), byScaleDelta: 1))
        XCTAssertFalse(chart.resizePointRoadmapMarker(markerID, byScaleDelta: .nan))
    }

    func testPointRoadmapMarkersAutoLinkToDirectionalTargets() throws {
        var chart = Chart.blank(title: "Roadmap Links", measureCount: 5)
        let measureIDs = chart.measures.map(\.id)
        let codaID = try XCTUnwrap(chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: measureIDs[4]))
        let segnoID = try XCTUnwrap(chart.addPointRoadmapMarker(.segno, anchorMeasureID: measureIDs[0]))
        let fineID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: measureIDs[1]))

        let toCodaID = try XCTUnwrap(chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: measureIDs[2]))
        let dsID = try XCTUnwrap(chart.addPointRoadmapMarker(.dsAlCoda, anchorMeasureID: measureIDs[3]))
        let dcFineID = try XCTUnwrap(chart.addPointRoadmapMarker(.dcAlFine, anchorMeasureID: measureIDs[4]))

        XCTAssertEqual(chart.roadmapObject(id: toCodaID)?.linkedTargetID, codaID)
        XCTAssertEqual(chart.roadmapObject(id: dsID)?.linkedTargetID, segnoID)
        XCTAssertEqual(chart.roadmapObject(id: dcFineID)?.linkedTargetID, fineID)
    }

    func testPointRoadmapMarkersCanLinkAfterTargetAppears() throws {
        var chart = Chart.blank(title: "Roadmap Links", measureCount: 3)
        let measureIDs = chart.measures.map(\.id)
        let toCodaID = try XCTUnwrap(chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: measureIDs[0]))

        XCTAssertNil(chart.roadmapObject(id: toCodaID)?.linkedTargetID)

        let codaID = try XCTUnwrap(chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: measureIDs[2]))

        XCTAssertEqual(chart.linkPointRoadmapMarkers(attachedTo: measureIDs[0]), 1)
        XCTAssertEqual(chart.roadmapObject(id: toCodaID)?.linkedTargetID, codaID)
        XCTAssertEqual(chart.linkPointRoadmapMarkers(attachedTo: measureIDs[0]), 0)
    }

    func testPointRoadmapLinksRejectInvalidTargetsAndCanClear() throws {
        var chart = Chart.blank(title: "Roadmap Links", measureCount: 3)
        let measureIDs = chart.measures.map(\.id)
        let segnoID = try XCTUnwrap(chart.addPointRoadmapMarker(.segno, anchorMeasureID: measureIDs[0]))
        let fineID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: measureIDs[1]))
        let toCodaID = try XCTUnwrap(chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: measureIDs[2]))
        let dcFineID = try XCTUnwrap(chart.addPointRoadmapMarker(.dcAlFine, anchorMeasureID: measureIDs[2]))

        XCTAssertFalse(chart.linkRoadmapObject(toCodaID, to: segnoID))
        XCTAssertEqual(chart.roadmapObject(id: dcFineID)?.linkedTargetID, fineID)
        XCTAssertTrue(chart.clearRoadmapLink(dcFineID))
        XCTAssertTrue(chart.linkRoadmapObject(dcFineID, to: fineID))
        XCTAssertEqual(chart.roadmapObject(id: dcFineID)?.linkedTargetID, fineID)
        XCTAssertEqual(chart.clearRoadmapLinks(attachedTo: measureIDs[2]), 1)
        XCTAssertNil(chart.roadmapObject(id: dcFineID)?.linkedTargetID)
    }

    func testDeletingLinkedTargetClearsSourceLink() throws {
        var chart = Chart.blank(title: "Roadmap Links", measureCount: 3)
        let measureIDs = chart.measures.map(\.id)
        let codaID = try XCTUnwrap(chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: measureIDs[2]))
        let toCodaID = try XCTUnwrap(chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: measureIDs[0]))

        XCTAssertEqual(chart.roadmapObject(id: toCodaID)?.linkedTargetID, codaID)
        XCTAssertEqual(chart.deletePointRoadmapMarkers(attachedTo: measureIDs[2]), 1)

        XCTAssertNotNil(chart.roadmapObject(id: toCodaID))
        XCTAssertNil(chart.roadmapObject(id: codaID))
        XCTAssertNil(chart.roadmapObject(id: toCodaID)?.linkedTargetID)
    }

    func testDeletingMeasureWithLinkedTargetClearsSourceLink() throws {
        var chart = Chart.blank(title: "Roadmap Links", measureCount: 3)
        let measureIDs = chart.measures.map(\.id)
        let codaID = try XCTUnwrap(chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: measureIDs[2]))
        let toCodaID = try XCTUnwrap(chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: measureIDs[0]))

        XCTAssertEqual(chart.roadmapObject(id: toCodaID)?.linkedTargetID, codaID)
        XCTAssertTrue(chart.deleteMeasure(id: measureIDs[2]))

        XCTAssertNil(chart.roadmapObject(id: codaID))
        XCTAssertNil(chart.roadmapObject(id: toCodaID)?.linkedTargetID)
    }

    func testAddRepeatSpanCreatesSingleObjectAttachedToBoundaryMeasures() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let startMeasureID = chart.measures[1].id
        let middleMeasureID = chart.measures[2].id
        let endMeasureID = chart.measures[3].id

        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertEqual(chart.roadmapObjects.count, 1)
        let repeatSpan = try XCTUnwrap(chart.roadmapObject(id: repeatID))
        XCTAssertEqual(repeatSpan.type, .repeatSpan)
        XCTAssertEqual(repeatSpan.startMeasureID, startMeasureID)
        XCTAssertEqual(repeatSpan.endMeasureID, endMeasureID)
        XCTAssertEqual(repeatSpan.placement, .snappedTop)
        XCTAssertTrue(chart.measure(id: startMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
        XCTAssertTrue(chart.measure(id: endMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
        XCTAssertFalse(chart.measure(id: middleMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
    }

    func testAddRepeatSpanSupportsOneMeasureRepeatWithoutDuplicateBackReference() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)

        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureID, endMeasureID: measureID)
        )

        XCTAssertEqual(chart.roadmapObjects.count, 1)
        XCTAssertEqual(chart.measure(id: measureID)?.roadmapObjectIDs, [repeatID])
    }

    func testAddRepeatSpanRejectsMissingOrInvertedMeasures() {
        var chart = Chart.blank(title: "Repeats", measureCount: 3)
        let firstMeasureID = chart.measures[0].id
        let lastMeasureID = chart.measures[2].id

        XCTAssertNil(chart.addRepeatSpan(startMeasureID: lastMeasureID, endMeasureID: firstMeasureID))
        XCTAssertNil(chart.addRepeatSpan(startMeasureID: firstMeasureID, endMeasureID: UUID()))
        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        XCTAssertTrue(chart.measures.allSatisfy(\.roadmapObjectIDs.isEmpty))
    }

    func testAddRepeatSpanReturnsExistingSpanForSameBoundaryMeasures() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 2)
        let startMeasureID = chart.measures[0].id
        let endMeasureID = chart.measures[1].id
        let firstRepeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        let secondRepeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertEqual(secondRepeatID, firstRepeatID)
        XCTAssertEqual(chart.roadmapObjects.count, 1)
        XCTAssertEqual(chart.measure(id: startMeasureID)?.roadmapObjectIDs, [firstRepeatID])
        XCTAssertEqual(chart.measure(id: endMeasureID)?.roadmapObjectIDs, [firstRepeatID])
    }

    func testUpdateRepeatSpanMovesBoundaryBackReferences() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 4)
        let firstMeasureID = chart.measures[0].id
        let secondMeasureID = chart.measures[1].id
        let thirdMeasureID = chart.measures[2].id
        let fourthMeasureID = chart.measures[3].id
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: firstMeasureID, endMeasureID: secondMeasureID)
        )

        XCTAssertTrue(
            chart.updateRepeatSpan(
                repeatID,
                startMeasureID: thirdMeasureID,
                endMeasureID: fourthMeasureID
            )
        )

        let repeatSpan = try XCTUnwrap(chart.roadmapObject(id: repeatID))
        XCTAssertEqual(repeatSpan.startMeasureID, thirdMeasureID)
        XCTAssertEqual(repeatSpan.endMeasureID, fourthMeasureID)
        XCTAssertFalse(chart.measure(id: firstMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
        XCTAssertFalse(chart.measure(id: secondMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
        XCTAssertTrue(chart.measure(id: thirdMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
        XCTAssertTrue(chart.measure(id: fourthMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
    }

    func testDeleteRoadmapObjectClearsMeasureBackReferences() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 2)
        let startMeasureID = chart.measures[0].id
        let endMeasureID = chart.measures[1].id
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertTrue(chart.deleteRoadmapObject(repeatID))

        XCTAssertNil(chart.roadmapObject(id: repeatID))
        XCTAssertTrue(chart.measure(id: startMeasureID)?.roadmapObjectIDs.isEmpty == true)
        XCTAssertTrue(chart.measure(id: endMeasureID)?.roadmapObjectIDs.isEmpty == true)
    }

    func testDeleteRepeatSpansAttachedToBoundaryMeasureClearsBackReferences() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 3)
        let startMeasureID = chart.measures[0].id
        let endMeasureID = chart.measures[2].id
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertEqual(chart.repeatSpanIDs(attachedTo: startMeasureID), [repeatID])
        XCTAssertEqual(chart.deleteRepeatSpans(attachedTo: startMeasureID), 1)

        XCTAssertNil(chart.roadmapObject(id: repeatID))
        XCTAssertTrue(chart.measure(id: startMeasureID)?.roadmapObjectIDs.isEmpty == true)
        XCTAssertTrue(chart.measure(id: endMeasureID)?.roadmapObjectIDs.isEmpty == true)
    }

    func testDeleteRepeatSpansDoesNotRemoveInteriorSpan() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 3)
        let startMeasureID = chart.measures[0].id
        let middleMeasureID = chart.measures[1].id
        let endMeasureID = chart.measures[2].id
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertTrue(chart.repeatSpanIDs(attachedTo: middleMeasureID).isEmpty)
        XCTAssertEqual(chart.deleteRepeatSpans(attachedTo: middleMeasureID), 0)

        XCTAssertNotNil(chart.roadmapObject(id: repeatID))
        XCTAssertTrue(chart.measure(id: startMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
        XCTAssertTrue(chart.measure(id: endMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
    }

    func testDeleteRepeatSpansRemovesAllBoundaryRepeatsAtMeasure() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 3)
        let firstMeasureID = chart.measures[0].id
        let secondMeasureID = chart.measures[1].id
        let thirdMeasureID = chart.measures[2].id
        let firstRepeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: firstMeasureID, endMeasureID: secondMeasureID)
        )
        let secondRepeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: secondMeasureID, endMeasureID: thirdMeasureID)
        )

        XCTAssertEqual(
            Set(chart.repeatSpanIDs(attachedTo: secondMeasureID)),
            [firstRepeatID, secondRepeatID]
        )
        XCTAssertEqual(chart.deleteRepeatSpans(attachedTo: secondMeasureID), 2)

        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        XCTAssertTrue(chart.measures.allSatisfy(\.roadmapObjectIDs.isEmpty))
    }

    func testRepeatSpanAnchorsSurviveInsertionByMeasureID() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 3)
        let startMeasureID = chart.measures[0].id
        let endMeasureID = chart.measures[2].id
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        let insertedID = chart.insertMeasureAtBeginning()

        let repeatSpan = try XCTUnwrap(chart.roadmapObject(id: repeatID))
        XCTAssertEqual(chart.measures.first?.id, insertedID)
        XCTAssertEqual(repeatSpan.startMeasureID, startMeasureID)
        XCTAssertEqual(repeatSpan.endMeasureID, endMeasureID)
        XCTAssertTrue(chart.measure(id: startMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
        XCTAssertTrue(chart.measure(id: endMeasureID)?.roadmapObjectIDs.contains(repeatID) == true)
    }

    func testAddOneAfterOpenRepeatKeepsItsAnchorsAndTheNewMeasureAfterReopen() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.draft(title: "Last Measure Repeat", layoutStyle: style)
            chart.completeInitialSetup(title: chart.title, key: .cMajor,
                meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine)
            let repeatMeasureID = try XCTUnwrap(chart.measures.first?.id)
            let original = try XCTUnwrap(chart.measure(id: repeatMeasureID))
            XCTAssertEqual(original.authoringState, .open)
            XCTAssertFalse(original.isExplicitlyAddedOpenMeasure)
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C7"), rawInput: "C7",
                to: repeatMeasureID, atFraction: 0.4))
            let chordID = try XCTUnwrap(chart.measure(id: repeatMeasureID)?.chordEvents.first?.id)
            let repeatID = try XCTUnwrap(
                chart.addRepeatSpan(startMeasureID: repeatMeasureID, endMeasureID: repeatMeasureID)
            )

            let row = style == .rhythmSectionSheet
                ? (measureIDs: [repeatMeasureID], availableWidth: CGFloat(720)) : nil
            let insertedID = try XCTUnwrap(chart.insertOneMeasureAfterForEditing(repeatMeasureID, rhythmRow: row))

            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(chart))
            XCTAssertEqual(reopened.measures.map(\.id), [repeatMeasureID, insertedID])
            XCTAssertEqual(reopened.measures.map(\.authoringState), [.committed, .open])
            XCTAssertEqual(reopened.measures[0].chordEvents.map(\.id), [chordID])
            XCTAssertEqual(reopened.measures[0].roadmapObjectIDs, [repeatID])
            XCTAssertTrue(reopened.measures[1].chordEvents.isEmpty)
            XCTAssertTrue(reopened.measures[1].roadmapObjectIDs.isEmpty)
            XCTAssertTrue(reopened.measures[1].isExplicitlyAddedOpenMeasure)
            XCTAssertEqual(reopened.roadmapObject(id: repeatID)?.startMeasureID, repeatMeasureID)
            XCTAssertEqual(reopened.roadmapObject(id: repeatID)?.endMeasureID, repeatMeasureID)
        }
    }

    func testAddOneInsideLastRepeatMovesOnlyItsClosingEdgeAndPreservesSourceOnReopen() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.draft(title: "Extend the Repeat", layoutStyle: style)
            chart.completeInitialSetup(title: chart.title, key: .cMajor,
                meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine,
                startingMeasureCount: 2)
            let ids = chart.measures.map(\.id)
            let anchor = ids[1]
            let repeatID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: anchor, endMeasureID: anchor))
            let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: anchor,
                endMeasureID: anchor, displayText: "1.", endStyle: .closed))
            let originalEnding = try XCTUnwrap(chart.roadmapObject(id: endingID))
            let source = Data([4, 3, 2, 1])
            let chordID = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("C7"),
                rawInput: "C7", to: anchor, atFraction: 0.4, sourceInkData: source))
            let row = style == .rhythmSectionSheet ? (measureIDs: ids, availableWidth: CGFloat(720)) : nil

            let inserted = try XCTUnwrap(chart.insertOneMeasureAfterForEditing(anchor,
                extendingRepeat: repeatID, rhythmRow: row))
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(chart))

            XCTAssertEqual(reopened.measures.map(\.id), ids + [inserted])
            XCTAssertEqual(reopened.roadmapObject(id: repeatID)?.startMeasureID, anchor)
            XCTAssertEqual(reopened.roadmapObject(id: repeatID)?.endMeasureID, inserted)
            XCTAssertEqual(reopened.roadmapObject(id: endingID), originalEnding)
            XCTAssertEqual(reopened.measure(id: anchor)?.chordEvents.first?.id, chordID)
            XCTAssertEqual(reopened.measure(id: anchor)?.chordEvents.first?.sourceInkData, source)
            XCTAssertEqual(reopened.measure(id: inserted)?.authoringState, .open)
            XCTAssertEqual(reopened.measure(id: inserted)?.roadmapObjectIDs, [repeatID])
            XCTAssertTrue(reopened.measure(id: inserted)?.chordEvents.isEmpty == true)
            if style == .rhythmSectionSheet {
                let rowID = try XCTUnwrap(reopened.measure(id: anchor)?.rhythmFittedRowID)
                XCTAssertTrue(reopened.measures.allSatisfy { $0.rhythmFittedRowID == rowID })
            }
        }
    }

    func testInsertStackAtSharedRepeatEndUsesOutermostAndPreservesOtherRanges() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Shared Repeat End", measureCount: 5, layoutStyle: style)
            let ids = chart.measures.map(\.id)
            let anchor = ids[2]
            let innerID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: ids[1], endMeasureID: anchor))
            let outerID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: ids[0], endMeasureID: anchor))
            let laterID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: anchor, endMeasureID: ids[4]))
            XCTAssertEqual(chart.closingRepeatSpans(at: anchor).map(\.id), [outerID, innerID])
            let before = chart
            XCTAssertNil(chart.insertMeasureStackAfterForEditing(anchor, count: 2, extendingRepeat: innerID))
            XCTAssertNil(chart.insertMeasureStackAfterForEditing(anchor, count: 2, extendingRepeat: laterID))
            XCTAssertEqual(chart, before)

            var outside = before
            let outsideIDs = try XCTUnwrap(outside.insertMeasureStackAfterForEditing(anchor, count: 2))
            XCTAssertEqual(outside.measures.map(\.id), Array(ids.prefix(3)) + outsideIDs + Array(ids.suffix(2)))
            XCTAssertEqual(outside.roadmapObjects, before.roadmapObjects)

            let insertedIDs = try XCTUnwrap(chart.insertMeasureStackAfterForEditing(anchor, count: 2,
                extendingRepeat: outerID))
            XCTAssertEqual(chart.measures.map(\.id), Array(ids.prefix(3)) + insertedIDs + Array(ids.suffix(2)))
            XCTAssertEqual(chart.roadmapObject(id: outerID)?.id, outerID)
            XCTAssertEqual(chart.roadmapObject(id: outerID)?.startMeasureID, ids[0])
            XCTAssertEqual(chart.roadmapObject(id: outerID)?.endMeasureID, insertedIDs.last)
            XCTAssertEqual(chart.roadmapObject(id: innerID), before.roadmapObject(id: innerID))
            XCTAssertEqual(chart.roadmapObject(id: laterID), before.roadmapObject(id: laterID))
            XCTAssertFalse(chart.measure(id: anchor)?.roadmapObjectIDs.contains(outerID) == true)
            XCTAssertEqual(chart.measure(id: try XCTUnwrap(insertedIDs.last))?.roadmapObjectIDs, [outerID])
        }
    }

    func testFailedRepeatInsertionDoesNotCommitOpenMeasureOrMoveRepeat() throws {
        var chart = Chart.draft(title: "Failed Repeat Insertion", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4), staffStyle: .fiveLine)
        let anchor = try XCTUnwrap(chart.measures.first?.id)
        let repeatID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: anchor, endMeasureID: anchor))
        let before = chart

        XCTAssertNil(chart.insertOneMeasureAfterForEditing(anchor, extendingRepeat: repeatID,
            rhythmRow: (measureIDs: [anchor], availableWidth: 0)))
        XCTAssertEqual(chart, before)
        XCTAssertNil(chart.insertOneMeasureAfterForEditing(anchor, extendingRepeat: UUID()))
        XCTAssertEqual(chart, before)
    }

    func testInsertMeasureAfterSelectedAddsMeasureWithoutMovingTrailingOpenMeasure() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )

        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        let trailingOpenMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        let insertedID = try XCTUnwrap(chart.insertMeasure(after: firstMeasureID))

        XCTAssertEqual(chart.measures.map(\.id), [
            firstMeasureID,
            insertedID,
            secondMeasureID,
            trailingOpenMeasureID
        ])
        XCTAssertEqual(chart.measure(id: insertedID)?.authoringState, .committed)
        XCTAssertEqual(chart.measure(id: trailingOpenMeasureID)?.authoringState, .open)
        XCTAssertEqual(chart.measures.map(\.index), Array(1...4))
    }

    func testInsertMeasureStackAfterSelectedAddsChosenMeasuresWithoutMovingTrailingOpenMeasure() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )

        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        let trailingOpenMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        let insertedIDs = try XCTUnwrap(chart.insertMeasures(after: firstMeasureID, count: 3))

        XCTAssertEqual(chart.measures.map(\.id), [
            firstMeasureID,
            insertedIDs[0],
            insertedIDs[1],
            insertedIDs[2],
            secondMeasureID,
            trailingOpenMeasureID
        ])
        XCTAssertEqual(insertedIDs.count, 3)
        XCTAssertTrue(insertedIDs.allSatisfy { chart.measure(id: $0)?.authoringState == .committed })
        XCTAssertEqual(chart.measure(id: trailingOpenMeasureID)?.authoringState, .open)
        XCTAssertEqual(chart.measures.map(\.index), Array(1...6))
    }

    func testInsertMeasureStackRejectsZeroCountAndMissingAnchor() throws {
        var chart = Chart.blank(title: "Stack Gate", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)

        XCTAssertNil(chart.insertMeasures(after: measureIDs[0], count: 0))
        XCTAssertNil(chart.insertMeasures(after: UUID(), count: 4))
        XCTAssertEqual(chart.measures.map(\.id), measureIDs)
        XCTAssertEqual(chart.measures.map(\.index), [1, 2])
    }

    func testInsertMeasureStackAfterOpenAnchorLeavesTrailingOpenMeasure() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )

        let openAnchorID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertEqual(chart.measure(id: openAnchorID)?.authoringState, .open)

        let trailingOpenMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        let insertedIDs = try XCTUnwrap(chart.insertMeasures(after: openAnchorID, count: 2))

        XCTAssertEqual(chart.measures.map(\.id), [
            openAnchorID,
            insertedIDs[0],
            insertedIDs[1],
            trailingOpenMeasureID
        ])
        XCTAssertEqual(chart.measure(id: openAnchorID)?.authoringState, .committed)
        XCTAssertTrue(insertedIDs.allSatisfy { chart.measure(id: $0)?.authoringState == .committed })
        XCTAssertEqual(chart.measures.last?.authoringState, .open)
        XCTAssertEqual(chart.measures.map(\.index), Array(1...4))
    }

    func testAppendPageAddsSimpleChordStarterMeasureAndPreservesChartSettings() throws {
        var chart = Chart.blank(
            title: "Second Page",
            key: .bFlatMajor,
            measureCount: 8,
            layoutStyle: .simpleChordSheet
        )
        chart.setMatchedFontFamily(.finaleJazz)
        chart.setInstrumentTranspositionView(.bb)
        chart.setEngravingPreset(.wide)
        let defaults = chart.layoutStyle.profile.measureDefaults
        let originalMeasureCount = chart.measures.count
        let secondMeasureID = chart.measures[1].id
        let thirdMeasureID = chart.measures[2].id
        let activeMeter = Meter(numerator: 3, denominator: 4)
        _ = chart.applyMeterChange(activeMeter, after: secondMeasureID, scope: .toEndOfPiece)
        XCTAssertTrue(chart.setKeyChange(.eFlatMajor, atStartOf: thirdMeasureID))

        let firstNewMeasureID = try XCTUnwrap(chart.appendPage())
        let addedMeasures = Array(chart.measures.dropFirst(originalMeasureCount))
        let addedRow = try XCTUnwrap(
            chart.systems.first { $0.measures.first?.id == firstNewMeasureID }
        )

        XCTAssertEqual(addedMeasures.count, defaults.addedPageMeasureCount)
        XCTAssertEqual(addedMeasures.first?.id, firstNewMeasureID)
        XCTAssertEqual(addedMeasures.count, 1)
        XCTAssertEqual(addedRow.lineBreakRule, .forced)
        XCTAssertTrue(addedRow.startsNewPage)
        XCTAssertFalse(chart.canRemoveSystemBreak(before: firstNewMeasureID))
        XCTAssertEqual(addedRow.measures.map(\.id), [firstNewMeasureID])
        XCTAssertTrue(addedMeasures.allSatisfy { $0.chordEvents.isEmpty })
        XCTAssertTrue(addedMeasures.allSatisfy { $0.cueTextIDs.isEmpty })
        XCTAssertTrue(addedMeasures.allSatisfy { $0.roadmapObjectIDs.isEmpty })
        XCTAssertTrue(addedMeasures.allSatisfy { $0.authoringState == .committed })
        XCTAssertTrue(addedMeasures.allSatisfy { $0.beatGridPreset == .simple })
        XCTAssertTrue(addedMeasures.allSatisfy { $0.resolvedMeter(defaultMeter: chart.defaultMeter) == activeMeter })
        XCTAssertTrue(addedMeasures.allSatisfy { chart.effectiveKey(for: $0) == .eFlatMajor })
        XCTAssertEqual(addedMeasures.first?.barlineAfter, .double)
        XCTAssertEqual(chart.documentKey, .bFlatMajor)
        XCTAssertEqual(chart.defaultTranspositionView, .bb)
        XCTAssertEqual(chart.notationFont, .finaleJazz)
        XCTAssertEqual(chart.typography.matchedSet, .finaleJazz)
        XCTAssertEqual(chart.engravingPreset, .wide)
        XCTAssertEqual(chart.measures.map(\.index), Array(1...(originalMeasureCount + defaults.addedPageMeasureCount)))
    }

    func testAppendPageAddsRhythmSectionStarterMeasureWithRhythmDefaults() throws {
        var chart = Chart.blank(
            title: "Second Rhythm Page",
            key: .eFlatMajor,
            measureCount: 4,
            layoutStyle: .rhythmSectionSheet
        )
        chart.defaultMeter = Meter(numerator: 6, denominator: 8)
        chart.setStylePreset(.rehearsalDraft)
        chart.setInstrumentTranspositionView(.eb)
        let defaults = chart.layoutStyle.profile.measureDefaults
        let originalMeasureCount = chart.measures.count

        let firstNewMeasureID = try XCTUnwrap(chart.appendPage())
        let addedMeasures = Array(chart.measures.dropFirst(originalMeasureCount))
        let addedRow = try XCTUnwrap(
            chart.systems.first { $0.measures.first?.id == firstNewMeasureID }
        )

        XCTAssertEqual(addedMeasures.count, defaults.addedPageMeasureCount)
        XCTAssertEqual(addedMeasures.first?.id, firstNewMeasureID)
        XCTAssertEqual(addedMeasures.count, 1)
        XCTAssertEqual(addedRow.lineBreakRule, .forced)
        XCTAssertTrue(addedRow.startsNewPage)
        XCTAssertFalse(chart.canRemoveSystemBreak(before: firstNewMeasureID))
        XCTAssertEqual(addedRow.measures.map(\.id), [firstNewMeasureID])
        XCTAssertTrue(addedMeasures.allSatisfy { $0.beatGridPreset == .eighthSubdivision })
        XCTAssertTrue(addedMeasures.allSatisfy { $0.resolvedMeter(defaultMeter: chart.defaultMeter) == chart.defaultMeter })
        XCTAssertTrue(addedMeasures.allSatisfy { $0.authoringState == .committed })
        XCTAssertEqual(addedMeasures.first?.barlineAfter, .double)
        XCTAssertEqual(chart.documentKey, .eFlatMajor)
        XCTAssertEqual(chart.defaultTranspositionView, .eb)
        XCTAssertEqual(chart.stylePreset, .rehearsalDraft)
        XCTAssertEqual(chart.layoutStyle, .rhythmSectionSheet)
    }

    func testAppendPageRejectsChartsBeforeInitialSetup() {
        var chart = Chart.draft(title: "Pending Setup", layoutStyle: .simpleChordSheet)
        let originalChart = chart

        XCTAssertNil(chart.appendPage())
        XCTAssertEqual(chart, originalChart)
    }

    func testAddEndingSpanCreatesTypedSpanAttachedToBoundaryMeasures() throws {
        var chart = Chart.blank(title: "Endings", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let startMeasureID = chart.measures[1].id
        let middleMeasureID = chart.measures[2].id
        let endMeasureID = chart.measures[3].id

        let endingID = try XCTUnwrap(
            chart.addEndingSpan(.ending1, startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        let ending = try XCTUnwrap(chart.roadmapObject(id: endingID))
        XCTAssertEqual(ending.type, .ending1)
        XCTAssertEqual(ending.startMeasureID, startMeasureID)
        XCTAssertEqual(ending.endMeasureID, endMeasureID)
        XCTAssertEqual(ending.placement, .snappedTop)
        XCTAssertEqual(ending.rawInput, RoadmapType.ending1.defaultDisplayText)
        XCTAssertTrue(chart.measure(id: startMeasureID)?.roadmapObjectIDs.contains(endingID) == true)
        XCTAssertTrue(chart.measure(id: endMeasureID)?.roadmapObjectIDs.contains(endingID) == true)
        XCTAssertFalse(chart.measure(id: middleMeasureID)?.roadmapObjectIDs.contains(endingID) == true)
    }

    func testEndingSpansRejectMissingInvertedOrNonEndingTypes() {
        var chart = Chart.blank(title: "Endings", measureCount: 3)
        let firstMeasureID = chart.measures[0].id
        let lastMeasureID = chart.measures[2].id

        XCTAssertNil(chart.addEndingSpan(.ending1, startMeasureID: lastMeasureID, endMeasureID: firstMeasureID))
        XCTAssertNil(chart.addEndingSpan(.ending2, startMeasureID: firstMeasureID, endMeasureID: UUID()))
        XCTAssertNil(chart.addEndingSpan(.repeatSpan, startMeasureID: firstMeasureID, endMeasureID: lastMeasureID))
        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        XCTAssertTrue(chart.measures.allSatisfy(\.roadmapObjectIDs.isEmpty))
    }

    func testFirstAndSecondEndingsCanShareTheSameRange() throws {
        var chart = Chart.blank(title: "Endings", measureCount: 2)
        let startMeasureID = chart.measures[0].id
        let endMeasureID = chart.measures[1].id

        let firstEndingID = try XCTUnwrap(
            chart.addEndingSpan(.ending1, startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )
        let secondEndingID = try XCTUnwrap(
            chart.addEndingSpan(.ending2, startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )
        let duplicateFirstEndingID = try XCTUnwrap(
            chart.addEndingSpan(.ending1, startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertNotEqual(firstEndingID, secondEndingID)
        XCTAssertEqual(duplicateFirstEndingID, firstEndingID)
        XCTAssertEqual(chart.roadmapObjects.count, 2)
        XCTAssertEqual(Set(chart.endingSpanIDs(attachedTo: startMeasureID)), [firstEndingID, secondEndingID])
        XCTAssertEqual(Set(chart.measure(id: endMeasureID)?.roadmapObjectIDs ?? []), [firstEndingID, secondEndingID])
    }

    func testDeleteEndingSpansAttachedToBoundaryMeasureClearsBackReferences() throws {
        var chart = Chart.blank(title: "Endings", measureCount: 3)
        let startMeasureID = chart.measures[0].id
        let middleMeasureID = chart.measures[1].id
        let endMeasureID = chart.measures[2].id
        let endingID = try XCTUnwrap(
            chart.addEndingSpan(.ending2, startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertTrue(chart.endingSpanIDs(attachedTo: middleMeasureID).isEmpty)
        XCTAssertEqual(chart.deleteEndingSpans(attachedTo: middleMeasureID), 0)
        XCTAssertNotNil(chart.roadmapObject(id: endingID))
        XCTAssertEqual(chart.deleteEndingSpans(attachedTo: endMeasureID), 1)

        XCTAssertNil(chart.roadmapObject(id: endingID))
        XCTAssertTrue(chart.measure(id: startMeasureID)?.roadmapObjectIDs.isEmpty == true)
        XCTAssertTrue(chart.measure(id: endMeasureID)?.roadmapObjectIDs.isEmpty == true)
    }

    func testUpdateEndingSpanMovesBoundaryBackReferences() throws {
        var chart = Chart.blank(title: "Endings", measureCount: 4)
        let firstMeasureID = chart.measures[0].id
        let secondMeasureID = chart.measures[1].id
        let thirdMeasureID = chart.measures[2].id
        let fourthMeasureID = chart.measures[3].id
        let endingID = try XCTUnwrap(
            chart.addEndingSpan(.ending1, startMeasureID: firstMeasureID, endMeasureID: secondMeasureID)
        )

        XCTAssertTrue(
            chart.updateEndingSpan(
                endingID,
                startMeasureID: thirdMeasureID,
                endMeasureID: fourthMeasureID
            )
        )

        let ending = try XCTUnwrap(chart.roadmapObject(id: endingID))
        XCTAssertEqual(ending.startMeasureID, thirdMeasureID)
        XCTAssertEqual(ending.endMeasureID, fourthMeasureID)
        XCTAssertFalse(chart.measure(id: firstMeasureID)?.roadmapObjectIDs.contains(endingID) == true)
        XCTAssertFalse(chart.measure(id: secondMeasureID)?.roadmapObjectIDs.contains(endingID) == true)
        XCTAssertTrue(chart.measure(id: thirdMeasureID)?.roadmapObjectIDs.contains(endingID) == true)
        XCTAssertTrue(chart.measure(id: fourthMeasureID)?.roadmapObjectIDs.contains(endingID) == true)
    }

    func testDeleteRepeatBoundaryMeasureDeletesWholeRepeatSpan() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 3)
        let startMeasureID = chart.measures[0].id
        let endMeasureID = chart.measures[2].id
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: startMeasureID, endMeasureID: endMeasureID)
        )

        XCTAssertTrue(chart.deleteMeasure(id: startMeasureID))

        XCTAssertNil(chart.roadmapObject(id: repeatID))
        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        XCTAssertEqual(chart.measures.count, 2)
        XCTAssertTrue(chart.measures.allSatisfy(\.roadmapObjectIDs.isEmpty))
    }

    func testDeleteMeasureRemovesAttachedLabelsAndObjects() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 3, layoutStyle: .simpleChordSheet)
        let firstMeasureID = chart.measures[0].id
        let thirdMeasureID = chart.measures[2].id
        chart.addSectionLabel(text: "A")
        chart.addCueText("stop time")
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: firstMeasureID, endMeasureID: thirdMeasureID)
        )

        XCTAssertTrue(chart.deleteMeasure(id: firstMeasureID))

        XCTAssertNil(chart.roadmapObject(id: repeatID))
        XCTAssertTrue(chart.sectionLabels.isEmpty)
        XCTAssertTrue(chart.cueTexts.isEmpty)
        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        XCTAssertTrue(chart.freehandSymbols.isEmpty)
        XCTAssertEqual(chart.measures.count, 2)
    }

    func testDeleteOnlyMeasureClearsFirstTrailingBarlineBeforeBlockingDeletion() throws {
        var chart = Chart.blank(title: "Repeats", measureCount: 1)
        let onlyMeasureID = try XCTUnwrap(chart.measures.first?.id)

        XCTAssertEqual(chart.measures.first?.barlineAfter, .double)
        XCTAssertTrue(chart.canDeleteMeasure(id: onlyMeasureID))
        XCTAssertTrue(chart.deleteMeasure(id: onlyMeasureID))

        XCTAssertEqual(chart.measures.count, 1)
        XCTAssertEqual(chart.measures.first?.id, onlyMeasureID)
        XCTAssertEqual(chart.measures.first?.barlineAfter, .single)
        XCTAssertFalse(chart.canDeleteMeasure(id: onlyMeasureID))
        XCTAssertFalse(chart.deleteMeasure(id: onlyMeasureID))
    }

    func testDeleteFirstMeasureWithDoubleTrailingBarlineClearsBarlineWithoutRemovingMeasure() throws {
        var chart = Chart.blank(title: "First Double", measureCount: 3, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)
        chart.systems[0].measures[0].barlineAfter = .double

        XCTAssertTrue(chart.deletingMeasureResetsBarline(id: measureIDs[0]))
        XCTAssertFalse(chart.deletingMeasureResetsBarline(id: measureIDs[1]))
        XCTAssertTrue(chart.canDeleteMeasure(id: measureIDs[0]))
        XCTAssertTrue(chart.deleteMeasure(id: measureIDs[0]))

        XCTAssertEqual(chart.measures.map(\.id), measureIDs)
        XCTAssertEqual(chart.measure(id: measureIDs[0])?.barlineAfter, .single)
        XCTAssertFalse(chart.deletingMeasureResetsBarline(id: measureIDs[0]))
    }

    func testCanDeleteMeasureRequiresExistingMeasureAndSpareMeasure() throws {
        var chart = Chart.blank(title: "Delete Gate", measureCount: 2)
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.measures.last?.id)

        XCTAssertTrue(chart.canDeleteMeasure(id: firstMeasureID))
        XCTAssertFalse(chart.canDeleteMeasure(id: UUID()))

        XCTAssertTrue(chart.deleteMeasure(id: secondMeasureID))
        XCTAssertFalse(chart.canDeleteMeasure(id: firstMeasureID))
    }

    func testDeleteMeasureRangeRemovesSelectedRangeStacks() throws {
        var chart = Chart.blank(title: "Range Delete", measureCount: 5, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)
        let keptMarkerID = try XCTUnwrap(
            chart.addPointRoadmapMarker(.toCoda, anchorMeasureID: measureIDs[0])
        )
        let deletedMarkerID = try XCTUnwrap(
            chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: measureIDs[3])
        )
        XCTAssertEqual(chart.linkPointRoadmapMarkers(attachedTo: measureIDs[0]), 1)
        XCTAssertEqual(chart.roadmapObject(id: keptMarkerID)?.linkedTargetID, deletedMarkerID)
        let deletedRepeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: measureIDs[1], endMeasureID: measureIDs[3])
        )
        let deletedCueID = try XCTUnwrap(
            chart.addCueText("break", anchorMeasureID: measureIDs[3])
        )
        let deletedChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                ChordSymbol(root: .c, accidental: .natural, quality: "7", extensions: [], alterations: [], slashBass: nil),
                rawInput: "C7",
                to: measureIDs[2],
                atFraction: 0.1
            )
        )
        XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: measureIDs[2]))

        XCTAssertTrue(chart.canDeleteMeasures(from: measureIDs[3], through: measureIDs[2]))
        XCTAssertTrue(chart.deleteMeasures(from: measureIDs[3], through: measureIDs[2]))

        XCTAssertEqual(chart.measures.map(\.id), [measureIDs[0], measureIDs[1], measureIDs[4]])
        XCTAssertNil(chart.roadmapObject(id: deletedMarkerID))
        XCTAssertNil(chart.roadmapObject(id: deletedRepeatID))
        XCTAssertNil(chart.cueText(id: deletedCueID))
        XCTAssertTrue(chart.freehandSymbols.isEmpty)
        XCTAssertNil(chart.chordEvent(id: deletedChordID))
        XCTAssertNil(chart.roadmapObject(id: keptMarkerID)?.linkedTargetID)
        XCTAssertTrue(chart.measures.allSatisfy { $0.roadmapObjectIDs.allSatisfy { $0 == keptMarkerID } })
        XCTAssertTrue(chart.measures.allSatisfy(\.cueTextIDs.isEmpty))
        XCTAssertEqual(chart.measures.map(\.index), [1, 2, 3])
    }

    func testDeleteMeasureRangePreservesOneMeasureMinimum() throws {
        var chart = Chart.blank(title: "Range Delete Gate", measureCount: 3, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)

        XCTAssertFalse(chart.canDeleteMeasures(from: measureIDs[0], through: measureIDs[2]))
        XCTAssertFalse(chart.deleteMeasures(from: measureIDs[0], through: measureIDs[2]))
        XCTAssertEqual(chart.measures.map(\.id), measureIDs)
        XCTAssertEqual(chart.measures.map(\.index), [1, 2, 3])

        XCTAssertTrue(chart.canDeleteMeasures(from: measureIDs[0], through: measureIDs[1]))
        XCTAssertTrue(chart.deleteMeasures(from: measureIDs[0], through: measureIDs[1]))

        XCTAssertEqual(chart.measures.map(\.id), [measureIDs[2]])
        XCTAssertEqual(chart.measures.map(\.index), [1])
        XCTAssertFalse(chart.canDeleteMeasures(from: measureIDs[2], through: measureIDs[2]))
    }

    func testDocumentKeyTransposesForBbView() {
        let displayedKey = DocumentKey.cMajor.transposed(for: .bb)

        XCTAssertEqual(displayedKey.tonic, .d)
        XCTAssertEqual(displayedKey.accidental, .natural)
        XCTAssertEqual(displayedKey.mode, .major)
    }

    func testDocumentKeyTranspositionStaysInsideStandardKeyCatalog() {
        XCTAssertEqual(DocumentKey.cSharpMajor.transposed(for: .bb), .eFlatMajor)
        XCTAssertEqual(DocumentKey.fSharpMajor.transposed(for: .bb), .aFlatMajor)
        XCTAssertEqual(DocumentKey.aSharpMinor.transposed(for: .bb), .cMinor)
        XCTAssertEqual(DocumentKey.gFlatMajor.transposed(for: .bb), .aFlatMajor)
    }

    func testDocumentKeyTitleDisplayTextPreservesFlatAccidentalCase() {
        XCTAssertEqual(DocumentKey.bFlatMajor.titleDisplayText, "Bb Major")
        XCTAssertEqual(DocumentKey.eFlatMinor.titleDisplayText, "Eb Minor")
    }

    func testDisplayedDocumentKeyTracksInstrumentViewAndWritesBackToConcertKey() {
        var chart = Chart.blank(title: "Written Key", key: .cMajor, measureCount: 4, layoutStyle: .rhythmSectionSheet)

        XCTAssertEqual(chart.displayedDocumentKey, .cMajor)

        chart.setInstrumentTranspositionView(.bb)

        XCTAssertEqual(chart.documentKey, .cMajor)
        XCTAssertEqual(chart.displayedDocumentKey, .dMajor)

        XCTAssertTrue(chart.setDisplayedDocumentKey(.eFlatMajor))

        XCTAssertEqual(chart.defaultTranspositionView, .bb)
        XCTAssertEqual(chart.documentKey, .dFlatMajor)
        XCTAssertEqual(chart.displayedDocumentKey, .eFlatMajor)

        chart.setInstrumentTranspositionView(.concert)

        XCTAssertEqual(chart.displayedDocumentKey, .dFlatMajor)
    }

    func testDisplayedDocumentKeyChangeTransposesChordsAndModulationKeys() throws {
        var chart = Chart.blank(title: "Key Transpose", key: .cMajor, measureCount: 3, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)
        _ = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: measureIDs[0],
                atFraction: 0.1
            )
        )
        XCTAssertTrue(chart.setKeyChange(.fMajor, atStartOf: measureIDs[2]))
        _ = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("F"),
                rawInput: "F",
                to: measureIDs[2],
                atFraction: 0.1
            )
        )

        XCTAssertTrue(chart.setDisplayedDocumentKey(.dMajor))

        XCTAssertEqual(chart.documentKey, .dMajor)
        XCTAssertEqual(chart.keyChange(atStartOf: measureIDs[2])?.key, .gMajor)
        XCTAssertEqual(chart.measure(id: measureIDs[0])?.chordEvents.map(\.symbol.displayText), ["D"])
        XCTAssertEqual(chart.measure(id: measureIDs[2])?.chordEvents.map(\.symbol.displayText), ["G"])
    }

    func testDisplayedKeyChangesWriteConcertKeyForCurrentInstrumentView() throws {
        var chart = Chart.blank(title: "Written Modulation", key: .cMajor, measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)

        chart.setInstrumentTranspositionView(.bb)

        XCTAssertTrue(chart.setDisplayedKeyChange(.fMajor, atStartOf: measureIDs[2]))

        XCTAssertEqual(chart.keyChange(atStartOf: measureIDs[2])?.key, .eFlatMajor)
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[1]), .cMajor)
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[2]), .eFlatMajor)
        XCTAssertEqual(chart.displayedEffectiveKey(forMeasureID: measureIDs[1]), .dMajor)
        XCTAssertEqual(chart.displayedEffectiveKey(forMeasureID: measureIDs[2]), .fMajor)
    }

    func testMeasureKeyChangeTransposesOnlyAffectedSection() throws {
        var chart = Chart.blank(title: "Scoped Modulation", key: .cMajor, measureCount: 4, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)
        for measureID in measureIDs {
            _ = try XCTUnwrap(
                chart.appendRecognizedChordEvent(
                    try ChordSymbolParser.parse("C"),
                    rawInput: "C",
                    to: measureID,
                    atFraction: 0.1
                )
            )
        }

        XCTAssertTrue(chart.setKeyChange(.fMajor, atStartOf: measureIDs[3]))
        XCTAssertTrue(chart.setKeyChange(.dMajor, atStartOf: measureIDs[1]))

        XCTAssertEqual(chart.measure(id: measureIDs[0])?.chordEvents.map(\.symbol.displayText), ["C"])
        XCTAssertEqual(chart.measure(id: measureIDs[1])?.chordEvents.map(\.symbol.displayText), ["D"])
        XCTAssertEqual(chart.measure(id: measureIDs[2])?.chordEvents.map(\.symbol.displayText), ["D"])
        XCTAssertEqual(chart.measure(id: measureIDs[3])?.chordEvents.map(\.symbol.displayText), ["F"])
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[1]), .dMajor)
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[3]), .fMajor)
    }

    func testDocumentKeyConcertViewPreservesWrittenEnharmonicSpelling() {
        let writtenKey = DocumentKey(tonic: .c, accidental: .flat, mode: .major)
        let displayedKey = writtenKey.transposed(for: .concert)

        XCTAssertEqual(displayedKey.tonic, .c)
        XCTAssertEqual(displayedKey.accidental, .flat)
        XCTAssertEqual(displayedKey.displayText, "Cb major")
    }

    func testDocumentKeyCatalogCoversStandardMajorAndMinorSignatures() {
        XCTAssertEqual(DocumentKey.standardMajorKeys.count, 15)
        XCTAssertEqual(DocumentKey.standardMinorKeys.count, 15)
        XCTAssertEqual(DocumentKey.allStandardKeys.count, 30)
        XCTAssertEqual(Set(DocumentKey.allStandardKeys).count, 30)
        XCTAssertNil(DocumentKey.cMajor.keySignature)
        XCTAssertNil(DocumentKey.aMinor.keySignature)
        XCTAssertEqual(DocumentKey.dMajor.keySignature, KeySignature(kind: .sharps, count: 2))
        XCTAssertEqual(DocumentKey.bFlatMajor.keySignature, KeySignature(kind: .flats, count: 2))
        XCTAssertEqual(DocumentKey.cSharpMajor.keySignature, KeySignature(kind: .sharps, count: 7))
        XCTAssertEqual(DocumentKey.cFlatMajor.keySignature, KeySignature(kind: .flats, count: 7))
        XCTAssertEqual(DocumentKey.bMinor.keySignature, KeySignature(kind: .sharps, count: 2))
        XCTAssertEqual(DocumentKey.gMinor.keySignature, KeySignature(kind: .flats, count: 2))
        XCTAssertEqual(DocumentKey.aSharpMinor.keySignature, KeySignature(kind: .sharps, count: 7))
        XCTAssertEqual(DocumentKey.aFlatMinor.keySignature, KeySignature(kind: .flats, count: 7))
    }

    func testMeasureStartKeyChangesDriveEffectiveKeyAndCleanup() throws {
        var chart = Chart.blank(title: "Modulation", measureCount: 5, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)

        XCTAssertTrue(chart.keyChanges.isEmpty)
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[1]), .cMajor)

        XCTAssertTrue(chart.setKeyChange(.eFlatMajor, atStartOf: measureIDs[3]))

        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[2]), .cMajor)
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[3]), .eFlatMajor)
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[4]), .eFlatMajor)
        XCTAssertEqual(chart.systems.dropFirst().first?.measures.first?.id, measureIDs[3])

        XCTAssertTrue(chart.deleteMeasure(id: measureIDs[3]))

        XCTAssertTrue(chart.keyChanges.isEmpty)
        XCTAssertEqual(chart.effectiveKey(forMeasureID: measureIDs[4]), .cMajor)
    }

    func testLeadSheetKeyChangeCreatesSystemBoundary() throws {
        var chart = Chart.blank(title: "Lead Modulation", measureCount: 6, layoutStyle: .leadSheet)
        let measureIDs = chart.measures.map(\.id)

        XCTAssertTrue(chart.setKeyChange(.eFlatMajor, atStartOf: measureIDs[2]))

        XCTAssertEqual(chart.systems.first?.measures.map(\.id), Array(measureIDs[0..<2]))
        XCTAssertEqual(chart.systems.dropFirst().first?.measures.first?.id, measureIDs[2])
        XCTAssertEqual(chart.systems.dropFirst().first?.lineBreakRule, .forced)
    }

    func testRemovingKeyChangeRemovesOnlyModulationCreatedSystemBreak() throws {
        var chart = Chart.blank(title: "Remove Modulation", measureCount: 6, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)

        XCTAssertTrue(chart.setKeyChange(.eFlatMajor, atStartOf: measureIDs[3]))
        XCTAssertEqual(chart.systems.dropFirst().first?.measures.first?.id, measureIDs[3])

        XCTAssertTrue(chart.removeKeyChange(atStartOf: measureIDs[3]))

        XCTAssertTrue(chart.keyChanges.isEmpty)
        XCTAssertNotEqual(chart.systems.dropFirst().first?.measures.first?.id, measureIDs[3])
    }

    func testRemovingKeyChangePreservesExistingManualSystemBreak() throws {
        var chart = Chart.blank(title: "Manual Break Modulation", measureCount: 6, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)

        XCTAssertTrue(chart.insertSystemBreak(before: measureIDs[3]))
        XCTAssertEqual(chart.systems.dropFirst().first?.measures.first?.id, measureIDs[3])
        XCTAssertTrue(chart.setKeyChange(.eFlatMajor, atStartOf: measureIDs[3]))

        XCTAssertTrue(chart.removeKeyChange(atStartOf: measureIDs[3]))

        XCTAssertTrue(chart.keyChanges.isEmpty)
        XCTAssertEqual(chart.systems.dropFirst().first?.measures.first?.id, measureIDs[3])
        XCTAssertEqual(chart.systems.dropFirst().first?.lineBreakRule, .forced)
    }

    func testFirstMeasureKeyChangeCollapsesToDocumentKey() throws {
        var chart = Chart.blank(title: "First Key", measureCount: 3, layoutStyle: .simpleChordSheet)
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)

        XCTAssertTrue(chart.setKeyChange(.dMajor, atStartOf: firstMeasureID))

        XCTAssertEqual(chart.documentKey, .dMajor)
        XCTAssertTrue(chart.keyChanges.isEmpty)
    }

    func testChordDisplaySpellsAutomaticChordsByActiveKeyAndPreservesExplicitOverride() throws {
        var chart = Chart.blank(title: "Enharmonics", key: .dMajor, measureCount: 2, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)

        let automaticSharpID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Db7/F"),
                rawInput: "Db7/F",
                to: measureIDs[0],
                atFraction: 0.1,
                spellingIntent: .automatic
            )
        )
        let explicitFlatID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Db7/F"),
                rawInput: "Db7/F",
                to: measureIDs[0],
                atFraction: 0.6,
                spellingIntent: .explicit
            )
        )
        XCTAssertTrue(chart.replaceChordEvent(explicitFlatID,
            with: try ChordSymbolParser.parse("Db7/F"), rawInput: "Db7/F"))

        XCTAssertTrue(chart.setKeyChange(.eFlatMajor, atStartOf: measureIDs[1]))
        let automaticFlatID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("F#7/C#"),
                rawInput: "F#7/C#",
                to: measureIDs[1],
                atFraction: 0.1,
                spellingIntent: .automatic
            )
        )

        XCTAssertEqual(
            chart.displayedChordSymbol(
                for: try XCTUnwrap(chart.chordEvent(id: automaticSharpID)),
                in: measureIDs[0]
            ).displayText,
            "C#7/E#"
        )
        XCTAssertEqual(
            chart.displayedChordSymbol(
                for: try XCTUnwrap(chart.chordEvent(id: explicitFlatID)),
                in: measureIDs[0]
            ).displayText,
            "Db7/F"
        )
        XCTAssertEqual(
            chart.displayedChordSymbol(
                for: try XCTUnwrap(chart.chordEvent(id: automaticFlatID)),
                in: measureIDs[1]
            ).displayText,
            "F#7/C#"
        )
        XCTAssertEqual(
            chart.enharmonicChordSpellingTexts(
                for: try XCTUnwrap(chart.chordEvent(id: automaticSharpID)),
                in: measureIDs[0]
            ),
            ["Db7/F", "C#7/E#"]
        )

        var neutralChart = Chart.blank(title: "Neutral", key: .cMajor, measureCount: 1, layoutStyle: .simpleChordSheet)
        let neutralMeasureID = try XCTUnwrap(neutralChart.measures.first?.id)
        let neutralChordID = try XCTUnwrap(
            neutralChart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("F#"),
                rawInput: "F#",
                to: neutralMeasureID,
                atFraction: 0.1,
                spellingIntent: .automatic
            )
        )
        XCTAssertEqual(
            neutralChart.displayedChordSymbol(
                for: try XCTUnwrap(neutralChart.chordEvent(id: neutralChordID)),
                in: neutralMeasureID
            ).displayText,
            "F#"
        )
    }

    func testRecognizedChordsDefaultToAutomaticAndFollowDisplayedKeyChanges() throws {
        var chart = Chart.blank(title: "Automatic Enharmonics", key: .dMajor, measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Db7/F"),
                rawInput: "Db7/F",
                to: measureID,
                atFraction: 0.1
            )
        )

        var chord = try XCTUnwrap(chart.chordEvent(id: chordID))
        XCTAssertEqual(chord.spellingIntent, .automatic)
        XCTAssertEqual(chart.displayedChordSymbol(for: chord, in: measureID).displayText, "C#7/E#")

        XCTAssertTrue(chart.setDisplayedDocumentKey(.eFlatMajor))

        chord = try XCTUnwrap(chart.chordEvent(id: chordID))
        XCTAssertEqual(chord.spellingIntent, .automatic)
        XCTAssertEqual(chord.symbol.displayText, "D7/F#")
        XCTAssertEqual(chart.displayedChordSymbol(for: chord, in: measureID).displayText, "D7/F#")
    }

    func testInstrumentTranspositionRespellsAutomaticChordDisplay() throws {
        var chart = Chart.blank(title: "Instrument Enharmonics", key: .cMajor, measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Db7/F"),
                rawInput: "Db7/F",
                to: measureID,
                atFraction: 0.1
            )
        )

        let concertChord = try XCTUnwrap(chart.chordEvent(id: chordID))
        XCTAssertEqual(chart.displayedChordSymbol(for: concertChord, in: measureID).displayText, "Db7/F")

        chart.setInstrumentTranspositionView(.bb)

        let transposedChord = try XCTUnwrap(chart.chordEvent(id: chordID))
        XCTAssertEqual(chart.displayedDocumentKey, .dMajor)
        XCTAssertEqual(chart.displayedChordSymbol(for: transposedChord, in: measureID).displayText, "Eb7/G")
    }

    func testLegacyChartAndChordEventDecodingDefaultsV11Fields() throws {
        let event = ChordEvent(
            id: UUID(),
            symbol: try ChordSymbolParser.parse("C7"),
            startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 2),
            duration: .quarter,
            rhythmPlacement: .inline,
            tieOut: false,
            hitStyle: .none,
            rawInput: "C7"
        )
        let encodedEvent = try JSONEncoder().encode(event)
        var eventObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedEvent) as? [String: Any])
        eventObject.removeValue(forKey: "spellingIntent")
        let legacyEventData = try JSONSerialization.data(withJSONObject: eventObject)
        let decodedEvent = try JSONDecoder().decode(ChordEvent.self, from: legacyEventData)

        XCTAssertEqual(decodedEvent.spellingIntent, .automatic)

        var legacyExplicitEventObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedEvent) as? [String: Any])
        legacyExplicitEventObject["spellingIntent"] = ChordSpellingIntent.explicit.rawValue
        legacyExplicitEventObject.removeValue(forKey: "spellingOverrideSource")
        let legacyExplicitEventData = try JSONSerialization.data(withJSONObject: legacyExplicitEventObject)
        let decodedLegacyExplicitEvent = try JSONDecoder().decode(ChordEvent.self, from: legacyExplicitEventData)

        XCTAssertEqual(decodedLegacyExplicitEvent.spellingIntent, .automatic)
        XCTAssertNil(decodedLegacyExplicitEvent.spellingOverrideSource)

        let explicitEvent = ChordEvent(
            id: UUID(),
            symbol: try ChordSymbolParser.parse("Db7"),
            spellingIntent: .explicit,
            startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 2),
            duration: .quarter,
            rhythmPlacement: .inline,
            tieOut: false,
            hitStyle: .none,
            rawInput: "Db7"
        )
        let decodedExplicitEvent = try JSONDecoder().decode(
            ChordEvent.self,
            from: try JSONEncoder().encode(explicitEvent)
        )

        XCTAssertEqual(decodedExplicitEvent.spellingIntent, .explicit)
        XCTAssertEqual(decodedExplicitEvent.spellingOverrideSource, .userSelection)

        let chart = Chart.blank(title: "Legacy", measureCount: 2)
        let encodedChart = try JSONEncoder().encode(chart)
        var chartObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedChart) as? [String: Any])
        chartObject.removeValue(forKey: "keyChanges")
        let legacyChartData = try JSONSerialization.data(withJSONObject: chartObject)
        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyChartData)

        XCTAssertTrue(decodedChart.keyChanges.isEmpty)
    }

    func testInstrumentTranspositionViewsExposeInstrumentLabelsAndIntervals() {
        XCTAssertEqual(TranspositionView.concert.displayText, "Concert")
        XCTAssertEqual(TranspositionView.concert.intervalDisplayText, "No transpose")
        XCTAssertEqual(TranspositionView.bb.displayText, "Bb Horn")
        XCTAssertEqual(TranspositionView.bb.intervalDisplayText, "+M2")
        XCTAssertEqual(TranspositionView.eb.displayText, "Eb Horn")
        XCTAssertEqual(TranspositionView.eb.intervalDisplayText, "+M6")
        XCTAssertEqual(TranspositionView.f.displayText, "F Horn")
        XCTAssertEqual(TranspositionView.f.intervalDisplayText, "+P5")
    }

    func testChordTranspositionAppliesOnceAndReturnsDisplayOffsetToWritten() throws {
        var chart = Chart.blank(title: "Transposition", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(
            chart.appendRecognizedChord(
                try ChordSymbolParser.parse("Bb△7"),
                rawInput: "Bb△7",
                to: measureID,
                atFraction: 0.05
            )
        )

        chart.setChordTranspositionSemitones(14)

        XCTAssertEqual(chart.chordTranspositionSemitones, 0)
        XCTAssertEqual(chart.chordTranspositionDisplayText, "Written")
        XCTAssertEqual(chart.measures.first?.chordEvents.map(\.symbol.displayText), ["C△7"])

        chart.transposeChordsByHalfSteps(-3)

        XCTAssertEqual(chart.chordTranspositionSemitones, 0)
        XCTAssertEqual(chart.chordTranspositionDisplayText, "Written")
        XCTAssertEqual(chart.measures.first?.chordEvents.map(\.symbol.displayText), ["A△7"])
    }

    func testInstrumentTranspositionPresetResetsManualOffset() {
        var chart = Chart.blank(title: "Transposition", measureCount: 1, layoutStyle: .simpleChordSheet)

        chart.setChordTranspositionSemitones(5)
        chart.setInstrumentTranspositionView(.bb)

        XCTAssertEqual(chart.defaultTranspositionView, .bb)
        XCTAssertEqual(chart.chordTranspositionSemitones, 0)
        XCTAssertEqual(chart.libraryTranspositionText, "Bb Horn")
    }

    func testChordTranspositionMutatesExistingChordsButNotFutureChords() throws {
        var chart = Chart.blank(title: "Transposition", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let sourceSymbol = try ChordSymbolParser.parse("G/B")
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                sourceSymbol,
                rawInput: "G/B",
                to: measureID,
                atFraction: 0.05,
                sourceInkData: Data([1, 2, 3]),
                sourceCandidateSignature: ["G/B"]
            )
        )

        chart.setChordTranspositionSemitones(1)
        XCTAssertTrue(
            chart.appendRecognizedChord(
                try ChordSymbolParser.parse("D"),
                rawInput: "D",
                to: measureID,
                atFraction: 0.62
            )
        )

        let storedChord = try XCTUnwrap(chart.chordEvent(id: chordID))
        XCTAssertEqual(storedChord.symbol.displayText, "G#/B#")
        XCTAssertEqual(storedChord.rawInput, "G#/B#")
        XCTAssertEqual(chart.displayedChordSymbol(for: storedChord).displayText, "G#/B#")
        XCTAssertEqual(chart.chordTranspositionSemitones, 0)
        XCTAssertEqual(chart.measures.first?.chordEvents.map(\.symbol.displayText), ["G#/B#", "D"])
    }

    func testAppliedChordTranspositionPreservesAccidentalFamilyForFlatChords() throws {
        var chart = Chart.blank(title: "Transposition", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let sourceSymbol = try ChordSymbolParser.parse("Db7(b9)/Ab")
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                sourceSymbol,
                rawInput: "Db7(b9)/Ab",
                to: measureID,
                atFraction: 0.05
            )
        )

        chart.setChordTranspositionSemitones(2)

        let storedChord = try XCTUnwrap(chart.chordEvent(id: chordID))
        XCTAssertEqual(chart.displayedChordSymbol(for: storedChord).displayText, "Eb7(b9)/Bb")
        XCTAssertEqual(storedChord.symbol.displayText, "Eb7(b9)/Bb")
        XCTAssertEqual(storedChord.rawInput, "Eb7(b9)/Bb")
        XCTAssertEqual(chart.chordTranspositionSemitones, 0)
    }

    func testLegacyChartDecodingDefaultsChordTranspositionToWritten() throws {
        let chart = Chart.blank(title: "Legacy", measureCount: 1, layoutStyle: .simpleChordSheet)
        let encodedChart = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedChart) as? [String: Any])

        object.removeValue(forKey: "chordTranspositionSemitones")

        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)

        XCTAssertEqual(decodedChart.chordTranspositionSemitones, 0)
        XCTAssertEqual(decodedChart.chordTranspositionDisplayText, "Written")
    }

    func testLegacyChartDecodingAppliesStoredChordTranspositionOnce() throws {
        var chart = Chart.blank(title: "Legacy Transposed", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(
            chart.appendRecognizedChord(
                try ChordSymbolParser.parse("G/B"),
                rawInput: "G/B",
                to: measureID,
                atFraction: 0.05
            )
        )
        let encodedChart = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedChart) as? [String: Any])

        object["chordTranspositionSemitones"] = 1

        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)
        let decodedChord = try XCTUnwrap(decodedChart.measures.first?.chordEvents.first)

        XCTAssertEqual(decodedChart.chordTranspositionSemitones, 0)
        XCTAssertEqual(decodedChart.chordTranspositionDisplayText, "Written")
        XCTAssertEqual(decodedChord.symbol.displayText, "G#/B#")
        XCTAssertEqual(decodedChord.rawInput, "G#/B#")
    }

    func testLegacyChartDecodingDefaultsHeaderInputModeToTyped() throws {
        let chart = Chart.blank(title: "Legacy Header", measureCount: 1, layoutStyle: .simpleChordSheet)
        let encodedChart = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedChart) as? [String: Any])

        object.removeValue(forKey: "headerInputMode")
        object.removeValue(forKey: "pageHandwrittenHeaderData")

        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)

        XCTAssertEqual(decodedChart.headerInputMode, .typed)
        XCTAssertNil(decodedChart.pageHandwrittenHeaderData)
    }

    func testLegacyChartDecodingDropsFreehandSymbolsButKeepsRawPageInk() throws {
        var chart = Chart.blank(title: "Legacy Free-Hand", measureCount: 1, layoutStyle: .simpleChordSheet)
        let pageInkData = Data([7, 8, 9])
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(pageInkData))

        let encodedChart = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedChart) as? [String: Any])
        object["freehandSymbols"] = [[
            "id": UUID().uuidString,
            "anchorMeasureID": measureID.uuidString,
            "lane": "chartArea",
            "normalizedFrame": ["x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4],
            "measureRelativeFrame": ["offsetX": 12, "offsetY": 8, "width": 32, "height": 18],
            "drawingData": Data([1, 2, 3]).base64EncodedString(),
            "zIndex": 0
        ]]

        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)

        XCTAssertEqual(decodedChart.pageHandwrittenNotationData, pageInkData)
        XCTAssertTrue(decodedChart.freehandSymbols.isEmpty)
    }

    func testCompleteInitialSetupStoresPromptSelections() {
        var chart = Chart.draft(title: "New Chart")

        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .bFlatMajor,
            meter: Meter(numerator: 6, denominator: 8),
            staffStyle: .fiveLine
        )

        XCTAssertEqual(chart.title, "Pocket Groove")
        XCTAssertEqual(chart.documentKey, .bFlatMajor)
        XCTAssertEqual(chart.defaultMeter, Meter(numerator: 6, denominator: 8))
        XCTAssertEqual(chart.staffStyle, .fiveLine)
        XCTAssertEqual(chart.defaultClef, .treble)
        XCTAssertTrue(chart.hasExplicitClefSelection)
        XCTAssertTrue(chart.hasCompletedInitialSetup)
        XCTAssertEqual(chart.systems.count, 1)
        XCTAssertEqual(chart.systems[0].spacingMode, .automatic)
        XCTAssertEqual(chart.systems[0].measures.count, 1)
        XCTAssertEqual(chart.systems[0].measures[0].authoringState, .open)
        XCTAssertEqual(chart.systems[0].measures[0].beatGridPreset, .simple)
    }

    func testCompleteInitialSetupAppliesStartingMeasureCountAndLayoutDefaults() {
        var chart = Chart.draft(title: "Pocket Chart", layoutStyle: .rhythmSectionSheet)

        chart.completeInitialSetup(
            title: "Pocket Chart",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 8,
            clef: .bass
        )

        XCTAssertEqual(chart.defaultClef, .bass)
        XCTAssertTrue(chart.hasExplicitClefSelection)
        XCTAssertEqual(chart.systems.count, 1)
        XCTAssertEqual(chart.systems[0].spacingMode, .relaxed)
        XCTAssertEqual(chart.measures.count, 8)
        XCTAssertEqual(chart.measures.first?.barlineAfter, .single)
        XCTAssertTrue(chart.measures.allSatisfy { $0.beatGridPreset == .eighthSubdivision })
        XCTAssertTrue(chart.measures.dropLast().allSatisfy { $0.authoringState == .committed })
        XCTAssertEqual(chart.measures.last?.authoringState, .open)
    }

    func testRhythmSectionSetupCanStoreTrebleClefChoice() {
        var chart = Chart.draft(title: "Pocket Chart", layoutStyle: .rhythmSectionSheet)

        chart.completeInitialSetup(
            title: "Pocket Chart",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 8,
            clef: .treble
        )

        XCTAssertEqual(chart.defaultClef, .treble)
        XCTAssertTrue(chart.hasExplicitClefSelection)
        XCTAssertEqual(chart.renderedClef, .treble)
    }

    func testCompletedSetupDoesNotChangeClefAfterCreation() {
        var chart = Chart.draft(title: "Pocket Chart", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Pocket Chart",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 8,
            clef: .bass
        )

        chart.completeInitialSetup(
            title: "Pocket Chart",
            key: .dMajor,
            meter: Meter(numerator: 3, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 8,
            clef: .treble
        )

        XCTAssertEqual(chart.defaultClef, .bass)
        XCTAssertEqual(chart.renderedClef, .bass)
    }

    func testRenderedClefUsesStoredClefWithLegacyRhythmBassFallback() {
        var rhythmChart = Chart.blank(title: "Pocket", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        var leadChart = Chart.blank(title: "Lead", measureCount: 4, layoutStyle: .leadSheet)

        rhythmChart.defaultClef = .treble
        rhythmChart.hasExplicitClefSelection = true
        leadChart.defaultClef = .treble

        XCTAssertEqual(rhythmChart.renderedClef, .treble)
        XCTAssertEqual(leadChart.renderedClef, .treble)

        rhythmChart.hasExplicitClefSelection = false
        XCTAssertEqual(rhythmChart.renderedClef, .bass)

        leadChart.defaultClef = .bass

        XCTAssertEqual(leadChart.renderedClef, .bass)
    }

    func testCompleteInitialSetupNeverCreatesZeroStartingMeasures() {
        var chart = Chart.draft(title: "No Zero Measures", layoutStyle: .simpleChordSheet)

        chart.completeInitialSetup(
            title: "No Zero Measures",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 0
        )

        XCTAssertEqual(chart.systems.count, 1)
        XCTAssertEqual(chart.measures.count, 1)
        XCTAssertEqual(chart.measures[0].authoringState, .open)
        XCTAssertEqual(chart.measures[0].barlineAfter, .single)
    }

    func testCompleteInitialSetupStoresSelectedSheetStyle() {
        var chordChart = Chart.draft(title: "Staff Chords", layoutStyle: .simpleChordSheet)
        var rhythmChart = Chart.draft(title: "Plain Rhythm", layoutStyle: .rhythmSectionSheet)

        chordChart.completeInitialSetup(
            title: chordChart.title,
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            stylePreset: .gigSheet
        )
        rhythmChart.completeInitialSetup(
            title: rhythmChart.title,
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            stylePreset: .rehearsalDraft
        )

        XCTAssertEqual(chordChart.stylePreset, .gigSheet)
        XCTAssertEqual(rhythmChart.stylePreset, .rehearsalDraft)
    }

    func testDraftStoresSelectedLayoutStyleAndDefaults() {
        let chordSheet = Chart.draft(title: "Quick Roadmap", layoutStyle: .simpleChordSheet)
        let rhythmSheet = Chart.draft(title: "Pocket Chart", layoutStyle: .rhythmSectionSheet)
        let leadSheet = Chart.draft(title: "Lead Sheet", layoutStyle: .leadSheet)

        XCTAssertEqual(chordSheet.layoutStyle, .simpleChordSheet)
        XCTAssertEqual(chordSheet.engravingPreset, .compact)
        XCTAssertEqual(chordSheet.stylePreset, .cleanStudio)
        XCTAssertEqual(rhythmSheet.layoutStyle, .rhythmSectionSheet)
        XCTAssertEqual(rhythmSheet.engravingPreset, .wide)
        XCTAssertEqual(rhythmSheet.stylePreset, .gigSheet)
        XCTAssertEqual(leadSheet.layoutStyle, .leadSheet)
        XCTAssertEqual(leadSheet.engravingPreset, .balanced)
        XCTAssertEqual(leadSheet.stylePreset, .cleanStudio)
    }

    func testStylePresetsUseLayoutSpecificSheetLabels() {
        XCTAssertEqual(StylePreset.cleanStudio.sheetDisplayText(for: .simpleChordSheet), "Real Book")
        XCTAssertEqual(StylePreset.gigSheet.sheetDisplayText(for: .simpleChordSheet), "Staff Paper")
        XCTAssertEqual(StylePreset.plainWhite.sheetDisplayText(for: .simpleChordSheet), "White")
        XCTAssertEqual(StylePreset.rehearsalDraft.sheetDisplayText(for: .simpleChordSheet), "White Staff")

        XCTAssertEqual(StylePreset.cleanStudio.sheetDisplayText(for: .rhythmSectionSheet), "Paper")
        XCTAssertEqual(StylePreset.gigSheet.sheetDisplayText(for: .rhythmSectionSheet), "Warm Paper")
        XCTAssertEqual(StylePreset.rehearsalDraft.sheetDisplayText(for: .rhythmSectionSheet), "White")
        XCTAssertEqual(
            StylePreset.sheetPresets(for: .simpleChordSheet),
            [.cleanStudio, .gigSheet, .plainWhite, .rehearsalDraft]
        )
        XCTAssertEqual(StylePreset.sheetPresets(for: .rhythmSectionSheet), [.cleanStudio, .gigSheet, .rehearsalDraft])
    }

    func testLayoutProfilesDefineSeparateChartStructureContracts() {
        let chordProfile = ChartLayoutStyle.simpleChordSheet.profile
        let rhythmProfile = ChartLayoutStyle.rhythmSectionSheet.profile
        let leadProfile = ChartLayoutStyle.leadSheet.profile

        XCTAssertEqual(chordProfile.toolbarEmphasis, .chordRoadmap)
        XCTAssertEqual(chordProfile.primaryToolFocus, [.chordEntry, .sectionRoadmap, .cueText, .measureLayout, .appearance])
        XCTAssertEqual(chordProfile.setupPolicy.includesKeySelection, true)
        XCTAssertEqual(chordProfile.setupPolicy.includesTimeSignatureSelection, true)
        XCTAssertEqual(chordProfile.setupPolicy.includesStartingMeasureSelection, true)
        XCTAssertEqual(chordProfile.setupPolicy.clefOptions, [])
        XCTAssertEqual(chordProfile.notationLanePolicy, .chordGrid)
        XCTAssertFalse(chordProfile.allowsRhythmicNotationInk)
        XCTAssertFalse(chordProfile.allowsUserFacingRhythmNoteEditing)
        XCTAssertEqual(chordProfile.measureDefaults.initialMeasureCount, 1)
        XCTAssertEqual(chordProfile.measureDefaults.preferredMeasuresPerSystem, 4)
        XCTAssertEqual(chordProfile.measureDefaults.maximumMeasuresPerSystem, 20)
        XCTAssertEqual(chordProfile.measureDefaults.addedPageMeasureCount, 1)
        XCTAssertEqual(chordProfile.measureDefaults.systemSpacingMode, .compact)
        XCTAssertEqual(chordProfile.measureDefaults.beatGridPreset, .simple)

        XCTAssertEqual(rhythmProfile.toolbarEmphasis, .rhythmAndHits)
        XCTAssertEqual(rhythmProfile.primaryToolFocus, [.chordEntry, .rhythmNotation, .sectionRoadmap, .cueText, .measureLayout, .appearance])
        XCTAssertEqual(rhythmProfile.setupPolicy.includesKeySelection, true)
        XCTAssertEqual(rhythmProfile.setupPolicy.includesTimeSignatureSelection, true)
        XCTAssertEqual(rhythmProfile.setupPolicy.includesStartingMeasureSelection, true)
        XCTAssertEqual(rhythmProfile.setupPolicy.clefOptions, [.bass, .treble])
        XCTAssertEqual(rhythmProfile.notationLanePolicy, .rhythmHits)
        XCTAssertTrue(rhythmProfile.allowsRhythmicNotationInk)
        XCTAssertFalse(rhythmProfile.allowsUserFacingRhythmNoteEditing)
        XCTAssertEqual(rhythmProfile.measureDefaults.initialMeasureCount, 8)
        XCTAssertEqual(rhythmProfile.measureDefaults.preferredMeasuresPerSystem, 3)
        XCTAssertNil(rhythmProfile.measureDefaults.maximumMeasuresPerSystem)
        XCTAssertEqual(rhythmProfile.measureDefaults.addedPageMeasureCount, 1)
        XCTAssertEqual(rhythmProfile.measureDefaults.systemSpacingMode, .relaxed)
        XCTAssertEqual(rhythmProfile.measureDefaults.beatGridPreset, .eighthSubdivision)

        XCTAssertEqual(leadProfile.toolbarEmphasis, .leadSheetPage)
        XCTAssertEqual(leadProfile.primaryToolFocus, [.pageSetup, .chordEntry, .rhythmNotation, .appearance])
        XCTAssertEqual(leadProfile.setupPolicy.includesKeySelection, true)
        XCTAssertEqual(leadProfile.setupPolicy.includesTimeSignatureSelection, true)
        XCTAssertEqual(leadProfile.setupPolicy.includesStartingMeasureSelection, true)
        XCTAssertEqual(leadProfile.setupPolicy.clefOptions, [.treble, .bass])
        XCTAssertEqual(leadProfile.notationLanePolicy, .leadSheetStaff)
        XCTAssertTrue(leadProfile.allowsRhythmicNotationInk)
        XCTAssertTrue(leadProfile.allowsUserFacingRhythmNoteEditing)
        XCTAssertEqual(leadProfile.measureDefaults.initialMeasureCount, 4)
        XCTAssertEqual(leadProfile.measureDefaults.preferredMeasuresPerSystem, 4)
        XCTAssertNil(leadProfile.measureDefaults.maximumMeasuresPerSystem)
        XCTAssertEqual(leadProfile.measureDefaults.addedPageMeasureCount, 1)
        XCTAssertEqual(leadProfile.measureDefaults.systemSpacingMode, .automatic)
        XCTAssertEqual(leadProfile.measureDefaults.beatGridPreset, .simple)
    }

    func testLayoutProfilesOwnDefaultsWithoutBranchingRendererYet() {
        let profiles = ChartLayoutStyle.allCases.map(\.profile)
        let rendererRoutes = Set(profiles.map(\.rendererRoute))

        XCTAssertEqual(rendererRoutes, [.currentLeadSheetRenderer])
        XCTAssertEqual(ChartLayoutStyle.simpleChordSheet.defaultStylePreset, ChartLayoutStyle.simpleChordSheet.profile.defaultStylePreset)
        XCTAssertEqual(ChartLayoutStyle.simpleChordSheet.defaultEngravingPreset, ChartLayoutStyle.simpleChordSheet.profile.defaultEngravingPreset)
        XCTAssertEqual(ChartLayoutStyle.rhythmSectionSheet.defaultStylePreset, ChartLayoutStyle.rhythmSectionSheet.profile.defaultStylePreset)
        XCTAssertEqual(ChartLayoutStyle.rhythmSectionSheet.defaultEngravingPreset, ChartLayoutStyle.rhythmSectionSheet.profile.defaultEngravingPreset)
        XCTAssertEqual(ChartLayoutStyle.leadSheet.defaultStylePreset, ChartLayoutStyle.leadSheet.profile.defaultStylePreset)
        XCTAssertEqual(ChartLayoutStyle.leadSheet.defaultEngravingPreset, ChartLayoutStyle.leadSheet.profile.defaultEngravingPreset)
    }

    func testLayoutMeasureDefaultsAndBlankChartsNeverAllowZeroMeasures() {
        let sanitizedDefaults = ChartLayoutMeasureDefaults(
            initialMeasureCount: 0,
            preferredMeasuresPerSystem: 0,
            maximumMeasuresPerSystem: 0,
            addedPageMeasureCount: 0,
            systemSpacingMode: .compact,
            beatGridPreset: .simple
        )
        let blankChart = Chart.blank(title: "No Zero Measures", measureCount: 0)
        let rhythmChart = Chart.blank(
            title: "Rhythm Defaults",
            measureCount: 2,
            layoutStyle: .rhythmSectionSheet
        )

        XCTAssertEqual(sanitizedDefaults.initialMeasureCount, 1)
        XCTAssertEqual(sanitizedDefaults.preferredMeasuresPerSystem, 1)
        XCTAssertEqual(sanitizedDefaults.maximumMeasuresPerSystem, 1)
        XCTAssertEqual(sanitizedDefaults.addedPageMeasureCount, 1)
        XCTAssertTrue(ChartLayoutStyle.allCases.allSatisfy { $0.profile.measureDefaults.initialMeasureCount >= 1 })
        XCTAssertEqual(blankChart.measures.count, 1)
        XCTAssertEqual(blankChart.measures.first?.barlineAfter, .double)
        XCTAssertEqual(rhythmChart.systems[0].spacingMode, .relaxed)
        XCTAssertEqual(rhythmChart.measures.first?.barlineAfter, .single)
        XCTAssertTrue(rhythmChart.measures.allSatisfy { $0.beatGridPreset == .eighthSubdivision })
    }

    func testFirstMeasureDoesNotForceTrailingDoubleBarlineAfterInsertAndDelete() throws {
        var chart = Chart.blank(title: "Double Start", measureCount: 3, layoutStyle: .rhythmSectionSheet)
        let originalFirstID = try XCTUnwrap(chart.measures.first?.id)
        let originalSecondID = chart.measures[1].id

        XCTAssertEqual(chart.measure(id: originalFirstID)?.barlineAfter, .single)
        XCTAssertEqual(chart.measure(id: originalSecondID)?.barlineAfter, .single)

        let insertedID = chart.insertMeasureAtBeginning()
        XCTAssertEqual(chart.measures.first?.id, insertedID)
        XCTAssertEqual(chart.measures.first?.barlineAfter, .single)

        XCTAssertTrue(chart.deleteMeasure(id: insertedID))
        XCTAssertEqual(chart.measures.first?.id, originalFirstID)
        XCTAssertEqual(chart.measure(id: originalFirstID)?.barlineAfter, .single)

        XCTAssertTrue(chart.deleteMeasure(id: originalFirstID))
        XCTAssertEqual(chart.measures.first?.id, originalSecondID)
        XCTAssertEqual(chart.measure(id: originalSecondID)?.barlineAfter, .single)
    }

    func testCommitOpenMeasureCanCreateDoubleBarlineMeasure() throws {
        var chart = Chart.draft(title: "Open Double", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Open Double",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 2
        )
        let openMeasureID = try XCTUnwrap(chart.measures.last?.id)

        let nextOpenMeasureID = try XCTUnwrap(chart.commitOpenMeasure(barlineAfter: .double))

        XCTAssertEqual(chart.measure(id: openMeasureID)?.authoringState, .committed)
        XCTAssertEqual(chart.measure(id: openMeasureID)?.barlineAfter, .double)
        XCTAssertEqual(chart.measure(id: nextOpenMeasureID)?.authoringState, .open)
        XCTAssertEqual(chart.measure(id: nextOpenMeasureID)?.barlineAfter, .single)
    }

    func testChartInitializationPreservesFirstMeasureTrailingBarline() {
        let chart = Chart(
            id: UUID(),
            title: "Legacy Single Start",
            chartType: .chordChart,
            documentKey: .cMajor,
            documentFont: .classic,
            defaultTranspositionView: .concert,
            defaultMeter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            systems: [
                ChartSystem(
                    id: UUID(),
                    index: 0,
                    spacingMode: .automatic,
                    lineBreakRule: .automatic,
                    measures: [
                        makeMeasure(index: 1, barlineAfter: .single),
                        makeMeasure(index: 2, barlineAfter: .single)
                    ]
                )
            ],
            sectionLabels: [],
            cueTexts: [],
            roadmapObjects: [],
            stylePreset: .rehearsalDraft,
            createdAt: .now,
            updatedAt: .now
        )

        XCTAssertEqual(chart.measures.first?.barlineAfter, .single)
        XCTAssertEqual(chart.measures.last?.barlineAfter, .single)
    }

    func testSimpleChordSheetManualSystemBreakSplitsAndRemovesRows() throws {
        var chart = Chart.blank(title: "Manual Rows", measureCount: 6, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)

        XCTAssertTrue(chart.canInsertSimpleSystemBreak(before: measureIDs[4]))
        XCTAssertTrue(chart.insertSimpleSystemBreak(before: measureIDs[4]))

        XCTAssertEqual(chart.systems.count, 2)
        XCTAssertEqual(chart.systems.map { $0.measures.map(\.id) }, [
            Array(measureIDs[0..<4]),
            Array(measureIDs[4..<6])
        ])
        XCTAssertEqual(chart.systems[0].lineBreakRule, .automatic)
        XCTAssertEqual(chart.systems[1].lineBreakRule, .forced)
        XCTAssertFalse(chart.canInsertSimpleSystemBreak(before: measureIDs[4]))
        XCTAssertTrue(chart.canRemoveSimpleSystemBreak(before: measureIDs[4]))

        XCTAssertTrue(chart.removeSimpleSystemBreak(before: measureIDs[4]))

        XCTAssertEqual(chart.systems.count, 1)
        XCTAssertEqual(chart.measures.map(\.id), measureIDs)
        XCTAssertEqual(chart.systems[0].lineBreakRule, .automatic)
    }

    func testSimpleChordSheetInsertionsPreserveManualBreakByMeasureIdentity() throws {
        var chart = Chart.blank(title: "Manual Rows", measureCount: 4, layoutStyle: .simpleChordSheet)
        let originalMeasureIDs = chart.measures.map(\.id)

        XCTAssertTrue(chart.insertSimpleSystemBreak(before: originalMeasureIDs[2]))
        let insertedID = chart.insertMeasureAtBeginning()

        XCTAssertEqual(chart.systems.count, 2)
        XCTAssertEqual(chart.systems[0].measures.map(\.id), [
            insertedID,
            originalMeasureIDs[0],
            originalMeasureIDs[1]
        ])
        XCTAssertEqual(chart.systems[1].measures.map(\.id), Array(originalMeasureIDs[2..<4]))
        XCTAssertEqual(chart.systems[1].lineBreakRule, .forced)
        XCTAssertEqual(chart.measures.map(\.index), Array(1...5))
    }

    func testSimpleChordSheetMeasureCapStartsAutomaticNewSystem() throws {
        var chart = Chart.blank(title: "Manual Rows", measureCount: 20, layoutStyle: .simpleChordSheet)

        let appendedID = chart.appendMeasure()

        XCTAssertEqual(chart.systems.count, 2)
        XCTAssertEqual(chart.systems[0].measures.count, 20)
        XCTAssertEqual(chart.systems[1].measures.count, 1)
        XCTAssertEqual(chart.systems[1].measures.first?.id, appendedID)
        XCTAssertEqual(chart.systems[1].lineBreakRule, .automatic)
        XCTAssertEqual(chart.measures.map(\.index), Array(1...21))
    }

    func testRhythmSectionManualSystemBreakSplitsAndRemovesRows() throws {
        var chart = Chart.blank(title: "Rhythm Rows", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)
        let secondMeasureID = try XCTUnwrap(measureIDs.dropFirst().first)

        XCTAssertFalse(chart.canInsertSystemBreak(before: measureIDs[0]))
        XCTAssertTrue(chart.canInsertSystemBreak(before: secondMeasureID))
        XCTAssertTrue(chart.insertSystemBreak(before: secondMeasureID))

        XCTAssertEqual(chart.systems.count, 2)
        XCTAssertEqual(chart.systems[0].measures.map(\.id), [measureIDs[0]])
        XCTAssertEqual(chart.systems[1].measures.map(\.id), Array(measureIDs[1..<4]))
        XCTAssertEqual(chart.systems[1].lineBreakRule, .forced)
        XCTAssertFalse(chart.canInsertSystemBreak(before: secondMeasureID))
        XCTAssertTrue(chart.canRemoveSystemBreak(before: secondMeasureID))
        XCTAssertTrue(chart.removeSystemBreak(before: secondMeasureID))

        XCTAssertEqual(chart.systems.count, 1)
        XCTAssertEqual(chart.measures.map(\.id), measureIDs)
        XCTAssertEqual(chart.systems[0].lineBreakRule, .automatic)
    }

    func testReflowMeasureRowsPreservesMusicalContentAndDraftInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Move row break", measureCount: 6, layoutStyle: style)
            let ids = chart.measures.map(\.id)
            let chordID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Bb7"), rawInput: "Bb7", to: ids[3], atFraction: 0.25
            ))
            let repeatID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: ids[0], endMeasureID: ids[4]))
            let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[3], endMeasureID: ids[4]))
            _ = chart.applyMeterChange(Meter(numerator: 3, denominator: 4), after: ids[2], scope: .toEndOfPiece)
            XCTAssertTrue(chart.insertSystemBreak(before: ids[2]))
            let draftID = chart.appendMeasure(authoringState: .open)
            let draft = try XCTUnwrap(chart.measure(id: draftID))
            let timeSignatureChanges = chart.timeSignatureChanges

            let originalRows = [Array(ids[..<2]), Array(ids[2...]) + [draftID]]
            let rows = [Array(ids[..<4]), Array(ids[4...]) + [draftID]]
            XCTAssertTrue(chart.reflowMeasureRows(originalRows, into: rows, equalizedWidthPerMeasure: [120, 160]))

            XCTAssertEqual(chart.measures.map(\.id), ids + [draftID])
            XCTAssertEqual(chart.systems.map { $0.measures.map(\.id) }, rows)
            XCTAssertEqual(chart.chordEvent(id: chordID)?.symbol.displayText, "Bb7")
            XCTAssertEqual(chart.roadmapObject(id: repeatID)?.endMeasureID, ids[4])
            XCTAssertEqual(chart.roadmapObject(id: endingID)?.startMeasureID, ids[3])
            XCTAssertEqual(chart.roadmapObject(id: endingID)?.endMeasureID, ids[4])
            XCTAssertEqual(chart.timeSignatureChanges, timeSignatureChanges)
            XCTAssertEqual(chart.measure(id: draftID)?.authoringState, draft.authoringState)
            XCTAssertEqual(chart.measure(id: ids[3])?.manualLayoutWidth, 120)
            XCTAssertEqual(chart.measure(id: ids[4])?.manualLayoutWidth, 160)
        }
    }

    func testReflowMeasureRowsRejectsMissingWidthsAndChangedOrderAtomically() {
        var chart = Chart.blank(title: "Move row guard", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let ids = chart.measures.map(\.id)
        let original = chart
        let originalRows = [Array(ids[..<2]), Array(ids[2...])]
        XCTAssertFalse(chart.reflowMeasureRows(
            originalRows, into: [[ids[0]], Array(ids[1...])], equalizedWidthPerMeasure: [120]
        ))
        XCTAssertFalse(chart.reflowMeasureRows(
            originalRows, into: [[ids[0], ids[2], ids[1], ids[3]]], equalizedWidthPerMeasure: [120]
        ))
        XCTAssertEqual(chart, original)
    }

    func testReflowMeasureRowsPreservesExplicitPageAndKeyBreaks() throws {
        var pageChart = Chart.blank(title: "Keep page break", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let firstPageIDs = pageChart.measures.map(\.id)
        let nextPageID = try XCTUnwrap(pageChart.appendPage())
        let originalPageChart = pageChart
        XCTAssertFalse(pageChart.reflowMeasureRows(
            [firstPageIDs, [nextPageID]], into: [firstPageIDs + [nextPageID]], equalizedWidthPerMeasure: [100]
        ))
        XCTAssertEqual(pageChart, originalPageChart)

        var keyChart = Chart.blank(title: "Keep key break", measureCount: 6, layoutStyle: .rhythmSectionSheet)
        let ids = keyChart.measures.map(\.id)
        XCTAssertTrue(keyChart.setKeyChange(.fMajor, atStartOf: ids[3]))
        let originalKeyChart = keyChart
        XCTAssertFalse(keyChart.reflowMeasureRows(
            [Array(ids[..<3]), Array(ids[3...])], into: [ids], equalizedWidthPerMeasure: [100]
        ))
        XCTAssertEqual(keyChart, originalKeyChart)
    }

    func testSimpleNamedSystemBreakControlsRemainSimpleOnly() throws {
        var chart = Chart.blank(title: "Rhythm Rows", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let secondMeasureID = try XCTUnwrap(chart.measures.dropFirst().first?.id)

        XCTAssertFalse(chart.canInsertSimpleSystemBreak(before: secondMeasureID))
        XCTAssertFalse(chart.insertSimpleSystemBreak(before: secondMeasureID))
        XCTAssertFalse(chart.removeSimpleSystemBreak(before: secondMeasureID))
        XCTAssertEqual(chart.systems.count, 1)
    }

    func testLeadSheetRejectsManualSystemBreakControlsForNow() throws {
        var chart = Chart.blank(title: "Lead Rows", measureCount: 4, layoutStyle: .leadSheet)
        let secondMeasureID = try XCTUnwrap(chart.measures.dropFirst().first?.id)

        XCTAssertFalse(chart.canInsertSystemBreak(before: secondMeasureID))
        XCTAssertFalse(chart.insertSystemBreak(before: secondMeasureID))
        XCTAssertFalse(chart.removeSystemBreak(before: secondMeasureID))
        XCTAssertEqual(chart.systems.count, 1)
    }

    func testAppearanceSettersUpdateDocumentAppearanceChoices() {
        var chart = Chart.blank(title: "Test Chart")

        chart.setStylePreset(.gigSheet)
        chart.setNotationFont(.finaleJazz)
        chart.setEngravingPreset(.wide)

        XCTAssertEqual(chart.stylePreset, .gigSheet)
        XCTAssertEqual(chart.notationFont, .finaleJazz)
        XCTAssertEqual(chart.engravingPreset, .wide)
    }

    func testFinaleJazzUsesLowercaseSafeChordTextFace() {
        XCTAssertEqual(NotationFontPreset.finaleJazz.textPostScriptName, "FinaleJazzText")
        XCTAssertEqual(NotationFontPreset.finaleJazz.chordTextPostScriptName, "FinaleJazzTextLowercase")
        XCTAssertEqual(NotationFontPreset.petaluma.chordTextPostScriptName, NotationFontPreset.petaluma.textPostScriptName)
    }

    func testFinaleAshSettersNormalizeToLowercaseSafeFinaleJazz() {
        var chart = Chart.blank(title: "Ash Fonts")

        chart.setNotationFont(.finaleAsh)
        chart.setMatchedFontFamily(.finaleAsh)
        chart.setChordFontOverride(.finaleAsh)
        chart.setHeaderFontOverride(.finaleAsh)
        chart.setTextFontOverride(.finaleAsh)

        XCTAssertEqual(chart.notationFont, .finaleJazz)
        XCTAssertEqual(chart.typography.matchedSet, .finaleJazz)
        XCTAssertEqual(chart.typography.chordOverride, .finaleJazz)
        XCTAssertEqual(chart.typography.headerOverride, .finaleJazz)
        XCTAssertEqual(chart.typography.textOverride, .finaleJazz)
    }

    func testBravuraSettersNormalizeToLeland() {
        var chart = Chart.blank(title: "Bravura Fonts")

        chart.setNotationFont(.bravura)
        chart.setMatchedFontFamily(.bravura)
        chart.setChordFontOverride(.bravura)
        chart.setHeaderFontOverride(.bravura)
        chart.setTextFontOverride(.bravura)

        XCTAssertEqual(chart.notationFont, .leland)
        XCTAssertEqual(chart.typography.matchedSet, .leland)
        XCTAssertEqual(chart.typography.chordOverride, .leland)
        XCTAssertEqual(chart.typography.headerOverride, .leland)
        XCTAssertEqual(chart.typography.textOverride, .leland)
    }

    func testChartDecodingDefaultsMissingAppearanceFieldsForOlderSnapshots() throws {
        let chart = Chart.blank(title: "Older Snapshot")
        let encodedData = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedData) as? [String: Any])
        object.removeValue(forKey: "layoutStyle")
        object.removeValue(forKey: "notationFont")
        object.removeValue(forKey: "engravingPreset")
        object.removeValue(forKey: "defaultClef")
        object.removeValue(forKey: "hasExplicitClefSelection")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)

        XCTAssertEqual(decodedChart.layoutStyle, .leadSheet)
        XCTAssertEqual(decodedChart.notationFont, .petaluma)
        XCTAssertEqual(decodedChart.engravingPreset, .balanced)
        XCTAssertEqual(decodedChart.defaultClef, .treble)
        XCTAssertFalse(decodedChart.hasExplicitClefSelection)
    }

    func testLegacyRhythmChartWithoutExplicitClefSelectionRendersBass() throws {
        let chart = Chart.blank(title: "Older Rhythm Snapshot", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let encodedData = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedData) as? [String: Any])
        object["defaultClef"] = ChartClef.treble.rawValue
        object.removeValue(forKey: "hasExplicitClefSelection")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)

        XCTAssertEqual(decodedChart.layoutStyle, .rhythmSectionSheet)
        XCTAssertEqual(decodedChart.defaultClef, .treble)
        XCTAssertFalse(decodedChart.hasExplicitClefSelection)
        XCTAssertEqual(decodedChart.renderedClef, .bass)
    }

    func testChordEventDecodingDefaultsMissingRecognitionProvenance() throws {
        var chart = Chart.blank(title: "Older Chord Snapshot", key: .cMajor, measureCount: 1)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let symbol = try XCTUnwrap(ChordRecognitionCompendium.match("C")?.symbol)
        _ = chart.appendRecognizedChordEvent(
            symbol,
            rawInput: "C",
            to: measureID,
            atFraction: 0.05,
            sourceInkData: Data([1, 2, 3])
        )
        let encodedData = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedData) as? [String: Any])
        var systems = try XCTUnwrap(object["systems"] as? [[String: Any]])
        var firstSystem = try XCTUnwrap(systems.first)
        var measures = try XCTUnwrap(firstSystem["measures"] as? [[String: Any]])
        var firstMeasure = try XCTUnwrap(measures.first)
        var chordEvents = try XCTUnwrap(firstMeasure["chordEvents"] as? [[String: Any]])
        var firstChordEvent = try XCTUnwrap(chordEvents.first)
        firstChordEvent.removeValue(forKey: "sourceCandidateSignature")
        firstChordEvent.removeValue(forKey: "sourceRecognitionPipelineVersion")
        chordEvents[0] = firstChordEvent
        firstMeasure["chordEvents"] = chordEvents
        measures[0] = firstMeasure
        firstSystem["measures"] = measures
        systems[0] = firstSystem
        object["systems"] = systems
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)

        XCTAssertEqual(decodedChart.measures.first?.chordEvents.first?.sourceCandidateSignature, [])
        XCTAssertNil(
            decodedChart.measures.first?.chordEvents.first?.sourceRecognitionPipelineVersion
        )
    }

    func testChartSystemDecodingDefaultsMissingPageBreakFlagForOlderSnapshots() throws {
        var chart = Chart.blank(title: "Legacy Page Break Snapshot", measureCount: 8, layoutStyle: .simpleChordSheet)
        _ = chart.appendPage()
        let encodedData = try JSONEncoder().encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedData) as? [String: Any])
        var systems = try XCTUnwrap(object["systems"] as? [[String: Any]])
        systems = systems.map { system in
            var legacySystem = system
            legacySystem.removeValue(forKey: "startsNewPage")
            return legacySystem
        }
        object["systems"] = systems
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decodedChart = try JSONDecoder().decode(Chart.self, from: legacyData)

        XCTAssertTrue(decodedChart.systems.allSatisfy { !$0.startsNewPage })
        XCTAssertEqual(decodedChart.measures.count, chart.measures.count)
    }

    func testNotationGlyphCatalogProvidesSemanticSmuflSymbols() {
        XCTAssertEqual(NotationGlyphCatalog.trebleClef, "\u{E050}")
        XCTAssertEqual(NotationGlyphCatalog.bassClef, "\u{E062}")
        XCTAssertEqual(NotationGlyphCatalog.noteheadWhole, "\u{E0A2}")
        XCTAssertEqual(NotationGlyphCatalog.noteheadHalf, "\u{E0A3}")
        XCTAssertEqual(NotationGlyphCatalog.noteheadBlack, "\u{E0A4}")
        XCTAssertEqual(NotationGlyphCatalog.slashNotehead, "\u{E100}")
        XCTAssertEqual(NotationGlyphCatalog.slashWholeNotehead, "\u{E102}")
        XCTAssertEqual(NotationGlyphCatalog.slashHalfNotehead, "\u{E103}")
        XCTAssertEqual(NotationGlyphCatalog.augmentationDot, "\u{E1E7}")
        XCTAssertEqual(NotationGlyphCatalog.flag8thUp, "\u{E240}")
        XCTAssertEqual(NotationGlyphCatalog.flag8thDown, "\u{E241}")
        XCTAssertEqual(NotationGlyphCatalog.wholeRest, "\u{E4E3}")
        XCTAssertEqual(NotationGlyphCatalog.halfRest, "\u{E4E4}")
        XCTAssertEqual(NotationGlyphCatalog.quarterRest, "\u{E4E5}")
        XCTAssertEqual(NotationGlyphCatalog.eighthRest, "\u{E4E6}")
        XCTAssertEqual(NotationGlyphCatalog.sixteenthRest, "\u{E4E7}")
        XCTAssertEqual(NotationGlyphCatalog.accidentalFlat, "\u{E260}")
        XCTAssertEqual(NotationGlyphCatalog.accidentalSharp, "\u{E262}")
        XCTAssertEqual(NotationGlyphCatalog.timeSignatureDigit(4), "\u{E084}")
        XCTAssertNil(NotationGlyphCatalog.timeSignatureDigit(12))
        XCTAssertEqual(NotationGlyphCatalog.glyph(for: .trebleClef), NotationGlyphCatalog.trebleClef)
        XCTAssertEqual(NotationGlyphCatalog.glyph(for: .bassClef), NotationGlyphCatalog.bassClef)
        XCTAssertEqual(NotationGlyphCatalog.glyph(for: .accidentalFlat), NotationGlyphCatalog.accidentalFlat)
        XCTAssertEqual(NotationGlyphCatalog.glyph(for: .accidentalSharp), NotationGlyphCatalog.accidentalSharp)
        XCTAssertEqual(NotationGlyphCatalog.glyph(for: .noteheadBlack), NotationGlyphCatalog.noteheadBlack)
        XCTAssertEqual(NotationGlyphCatalog.glyph(for: .timeSignatureDigit(4)), "\u{E084}")
        XCTAssertNil(NotationGlyphCatalog.glyph(for: .timeSignatureDigit(12)))
        XCTAssertEqual(NotationGlyphCatalog.pointSize(for: .trebleClef, staffSpace: 10.5), 42, accuracy: 0.001)
    }

    func testNotationFontPresetsExposeOfficialSmuflEngravingDefaults() {
        XCTAssertEqual(NotationFontPreset.bravura.smuflEngravingDefaults.staffLineThickness, 0.13)
        XCTAssertEqual(NotationFontPreset.finaleJazz.smuflEngravingDefaults.stemThickness, 0.15)
        XCTAssertEqual(NotationFontPreset.leland.smuflEngravingDefaults.thickBarlineThickness, 0.55)
        XCTAssertEqual(NotationFontPreset.finaleEngraver.smuflEngravingDefaults.tieMidpointThickness, 0.25)
    }

    func testSetPageHandwrittenNotationDrawingStoresAndClearsRawInk() {
        var chart = Chart.draft(title: "New Chart")
        let drawingData = Data([4, 3, 2, 1])

        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(drawingData))
        XCTAssertEqual(chart.pageHandwrittenNotationData, drawingData)
        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(nil))
        XCTAssertNil(chart.pageHandwrittenNotationData)
    }

    func testClearingPageHandwritingRetainsItsSavedPaperCoordinateSpace() {
        var chart = Chart.draft(title: "New Chart")
        let drawingData = Data([4, 3, 2, 1])
        let coordinateSpace = PersistentInkCoordinateSpace(width: 1024, height: 720)

        XCTAssertTrue(
            chart.setPageHandwrittenNotationDrawing(
                drawingData,
                coordinateSpace: coordinateSpace
            )
        )

        XCTAssertEqual(chart.pageHandwrittenNotationData, drawingData)
        XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, coordinateSpace)
        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(nil))
        XCTAssertNil(chart.pageHandwrittenNotationData)
        XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, coordinateSpace,
            "Clearing the final stroke must not reset the paper width or reflow staff systems")
    }

    func testFreeInkArticulationRoundTripsWithItsSourceAndRemainingInk() throws {
        var chart = Chart.blank(title: "Articulation", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let sourceMeasureID = chart.measures[0].id
        let targetMeasureID = chart.measures[1].id
        let sourceAnchor = try XCTUnwrap(PersistentInkMeasureAnchor(
            measureID: sourceMeasureID, frame: CGRect(x: 20, y: 100, width: 200, height: 60)
        ))
        let sourceSpace = PersistentInkCoordinateSpace(
            width: 720,
            height: 1024,
            measureAnchors: [sourceAnchor]
        )
        let mark = FreeInkArticulation(
            kind: .fermata,
            measureID: targetMeasureID,
            beatIndex: 2,
            sourceInkData: Data([4, 3, 2, 1]),
            sourceCoordinateSpace: sourceSpace
        )
        let remainingInk = Data([8, 7, 6, 5])
        chart.freeInkArticulations = [mark]
        chart.setPageHandwrittenNotationDrawing(remainingInk, coordinateSpace: sourceSpace)

        let encoded = try JSONEncoder().encode(chart)
        let reopened = try JSONDecoder().decode(Chart.self, from: encoded)
        XCTAssertEqual(reopened.freeInkArticulations, [mark])
        XCTAssertEqual(reopened.pageHandwrittenNotationData, remainingInk)
        XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, sourceSpace)

        var oldPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        oldPayload.removeValue(forKey: "freeInkArticulations")
        let legacy = try JSONDecoder().decode(Chart.self, from: JSONSerialization.data(withJSONObject: oldPayload))
        XCTAssertTrue(legacy.freeInkArticulations.isEmpty)
        XCTAssertEqual(legacy.pageHandwrittenNotationData, remainingInk)
        XCTAssertEqual(legacy.pageHandwrittenNotationCoordinateSpace, sourceSpace)
    }

    func testFreeInkArticulationRoundTripsAttachmentsAndFloatingPlacement() throws {
        var chart = Chart.blank(title: "Articulation Placement", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let measureID = chart.measures[1].id
        let attachments: [FreeInkArticulationAttachment] = [
            .chord(id: UUID()),
            .note(beat: 1, subdivision: 2),
            .staff(xFraction: 0.3, yFraction: -0.25)
        ]
        let source = FreeInkArticulationPagePoint(pageIndex: 0, x: 100, y: 210)
        let destination = FreeInkArticulationPagePoint(pageIndex: 1, x: 310, y: 420)
        let sourceInk = Data([4, 3, 2, 1])
        chart.freeInkArticulations = attachments.map { attachment in
            FreeInkArticulation(
                kind: .accent,
                measureID: measureID,
                sourceInkData: sourceInk,
                attachment: attachment,
                pagePoint: destination,
                sourcePagePoint: source
            )
        }
        chart.freeInkArticulations.append(FreeInkArticulation(
            kind: .fermata,
            sourceInkData: sourceInk,
            pagePoint: destination,
            sourcePagePoint: source
        ))

        let encoded = try JSONEncoder().encode(chart)
        let reopened = try JSONDecoder().decode(Chart.self, from: encoded)
        XCTAssertEqual(reopened.freeInkArticulations, chart.freeInkArticulations)
        let floating = try XCTUnwrap(reopened.freeInkArticulations.last)
        XCTAssertNil(floating.measureID)
        XCTAssertNil(floating.attachment)
        XCTAssertEqual(floating.sourcePagePoint, source)
        XCTAssertEqual(floating.pagePoint, destination)
    }

    private struct PreMarcatoArticulationRecord: Codable {
        enum Kind: String, Codable { case fermata, accent }

        var id: UUID
        var kind: Kind
        var measureID: UUID
        var beatIndex: Int
        var sourceInkData: Data
        var sourceCoordinateSpace: PersistentInkCoordinateSpace?
        var attachment: FreeInkArticulationAttachment?
        var pagePoint: FreeInkArticulationPagePoint?
        var sourcePagePoint: FreeInkArticulationPagePoint?
    }

    private struct PreMarcatoChartRecord: Decodable {
        var freeInkArticulations: [PreMarcatoArticulationRecord]
    }

    func testFreeInkArticulationChartRemainsReadableByLegacyDecoder() throws {
        var chart = Chart.blank(title: "Legacy Reader", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let measureID = chart.measures[1].id
        let point = FreeInkArticulationPagePoint(pageIndex: 0, x: 100, y: 210)
        let space = PersistentInkCoordinateSpace(width: 720, height: 1024)
        let attached = FreeInkArticulation(
            kind: .accent,
            measureID: measureID,
            sourceInkData: Data([1]),
            sourceCoordinateSpace: space,
            attachment: .note(beat: 1, subdivision: 0),
            pagePoint: point,
            sourcePagePoint: point
        )
        let floating = FreeInkArticulation(
            kind: .fermata,
            sourceInkData: Data([2]),
            sourceCoordinateSpace: space,
            pagePoint: point,
            sourcePagePoint: point
        )
        chart.freeInkArticulations = [attached, floating]

        let oldChart = try JSONDecoder().decode(PreMarcatoChartRecord.self, from: JSONEncoder().encode(chart))
        XCTAssertEqual(oldChart.freeInkArticulations.map(\.id), [attached.id, floating.id])
        XCTAssertEqual(oldChart.freeInkArticulations.map(\.kind), [.accent, .fermata])
        XCTAssertEqual(oldChart.freeInkArticulations.map(\.sourceInkData), [Data([1]), Data([2])])
        XCTAssertEqual(oldChart.freeInkArticulations.map(\.sourceCoordinateSpace), [space, space])
        XCTAssertEqual(oldChart.freeInkArticulations.map(\.measureID.uuidString), [
            measureID.uuidString,
            "00000000-0000-0000-0000-000000000000"
        ])
        XCTAssertEqual(oldChart.freeInkArticulations.map(\.beatIndex), [-1, -1])

        let encodedFloating = try JSONEncoder().encode(floating)
        var interimPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedFloating) as? [String: Any])
        interimPayload.removeValue(forKey: "measureID")
        interimPayload.removeValue(forKey: "beatIndex")
        let interimData = try JSONSerialization.data(withJSONObject: interimPayload)
        XCTAssertEqual(try JSONDecoder().decode(FreeInkArticulation.self, from: interimData), floating)
    }

    func testFreeInkArticulationMarcatoArchiveSurvivesLegacySave() throws {
        var chart = Chart.blank(title: "Marcato", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let source = FreeInkArticulationPagePoint(pageIndex: 0, x: 100, y: 210)
        let destination = FreeInkArticulationPagePoint(pageIndex: 1, x: 310, y: 420)
        let sourceSpace = PersistentInkCoordinateSpace(width: 720, height: 1024)
        let mark = FreeInkArticulation(
            kind: .marcato,
            measureID: chart.measures[1].id,
            sourceInkData: Data([4, 3, 2, 1]),
            sourceCoordinateSpace: sourceSpace,
            attachment: .chord(id: UUID()),
            pagePoint: destination,
            sourcePagePoint: source
        )
        chart.freeInkArticulations = [mark]
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let encoded = try encoder.encode(chart)
        let reopened = try decoder.decode(Chart.self, from: encoded)
        XCTAssertEqual(reopened.freeInkArticulations, [mark])

        // Builds 112–116 accept only the two original kinds. A recognized
        // legacy record must have no visible placement and retain the archive.
        let legacyChart = try decoder.decode(PreMarcatoChartRecord.self, from: encoded)
        var legacy = try XCTUnwrap(legacyChart.freeInkArticulations.first)
        XCTAssertEqual(legacy.kind, .accent)
        XCTAssertEqual(legacy.measureID.uuidString, "00000000-0000-0000-0000-000000000000")
        XCTAssertEqual(legacy.beatIndex, -2)
        XCTAssertNil(legacy.attachment)
        XCTAssertNil(legacy.pagePoint)
        XCTAssertEqual(legacy.sourceInkData, mark.sourceInkData)
        XCTAssertEqual(legacy.sourceCoordinateSpace, sourceSpace)
        XCTAssertEqual(legacy.sourcePagePoint, source)

        let afterBuild116 = try decoder.decode(FreeInkArticulation.self, from: encoder.encode(legacy))
        XCTAssertEqual(afterBuild116, FreeInkArticulation(
            id: mark.id,
            kind: .marcato,
            sourceInkData: mark.sourceInkData,
            sourceCoordinateSpace: sourceSpace,
            pagePoint: source,
            sourcePagePoint: source
        ))

        // Build 112 also predates the source page point.
        legacy.sourcePagePoint = nil
        let afterBuild112 = try decoder.decode(FreeInkArticulation.self, from: encoder.encode(legacy))
        XCTAssertEqual(afterBuild112, FreeInkArticulation(
            id: mark.id,
            kind: .marcato,
            sourceInkData: mark.sourceInkData,
            sourceCoordinateSpace: sourceSpace
        ))
    }

    func testFreeInkArticulationProtectsBothAnchorsAndFollowsSystemReflow() throws {
        var chart = Chart.draft(title: "Articulation Anchors", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Articulation Anchors", key: .cMajor, meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine, startingMeasureCount: 4
        )
        let measureIDs = chart.measures.map(\.id)
        let sourceID = measureIDs[1]
        let targetID = measureIDs[3]
        let sourceAnchor = try XCTUnwrap(PersistentInkMeasureAnchor(
            measureID: sourceID, frame: CGRect(x: 20, y: 100, width: 200, height: 60)
        ))
        let mark = FreeInkArticulation(
            kind: .accent,
            measureID: targetID,
            beatIndex: 1,
            sourceInkData: Data([4, 3, 2, 1]),
            sourceCoordinateSpace: PersistentInkCoordinateSpace(
                width: 720, height: 1024,
                measureAnchors: [sourceAnchor]
            )
        )
        XCTAssertTrue(chart.canJoinMeasure(after: measureIDs[0]))
        XCTAssertEqual(chart.measure(id: targetID)?.authoringState, .open)
        chart.freeInkArticulations = [mark]

        XCTAssertFalse(chart.deleteMeasure(id: sourceID))
        XCTAssertFalse(chart.deleteMeasure(id: targetID))
        XCTAssertFalse(chart.deleteMeasures(from: sourceID, through: measureIDs[2]))
        XCTAssertFalse(chart.joinMeasure(after: measureIDs[0]))
        XCTAssertNil(chart.splitOpenRhythmSectionMeasure(targetID, atFraction: 0.5))
        XCTAssertEqual(chart.positionOpenMeasure(after: measureIDs[0]), targetID)
        XCTAssertEqual(chart.measures.map(\.id), measureIDs)

        XCTAssertTrue(chart.insertSystemBreak(before: targetID))
        XCTAssertEqual(chart.measures.map(\.id), measureIDs)
        XCTAssertEqual(chart.freeInkArticulations, [mark])
    }

    func testFreeInkArticulationProtectsLiveChordMeasureAfterChordMoves() throws {
        var chart = Chart.blank(title: "Moving Chord", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)
        let originalChordMeasureID = measureIDs[1]
        let newChordMeasureID = measureIDs[2]
        let chord = try XCTUnwrap(ChordRecognitionCompendium.match("G7")?.symbol)
        let chordID = try XCTUnwrap(chart.appendRecognizedChordEvent(
            chord, rawInput: "G7", to: originalChordMeasureID, atFraction: 0.5
        ))
        let point = FreeInkArticulationPagePoint(pageIndex: 0, x: 100, y: 210)
        let mark = FreeInkArticulation(
            kind: .fermata,
            measureID: originalChordMeasureID,
            sourceInkData: Data([1]),
            attachment: .chord(id: chordID),
            pagePoint: point
        )
        chart.freeInkArticulations = [mark]

        XCTAssertFalse(chart.canDeleteMeasure(id: originalChordMeasureID))
        XCTAssertTrue(chart.canDeleteMeasure(id: newChordMeasureID))

        XCTAssertTrue(chart.moveChordEvent(chordID, to: newChordMeasureID, atFraction: 0.5))
        XCTAssertTrue(chart.canDeleteMeasure(id: originalChordMeasureID))
        XCTAssertFalse(chart.canDeleteMeasure(id: newChordMeasureID))

        XCTAssertTrue(chart.deleteChordEvent(chordID))
        XCTAssertTrue(chart.canDeleteMeasure(id: newChordMeasureID))
        XCTAssertEqual(chart.freeInkArticulations, [mark])
    }

    func testFreeInkArticulationMeterEditsPreserveTargetBeatWithinScope() {
        var chart = Chart.blank(title: "Articulation Meter", measureCount: 5, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)
        chart.freeInkArticulations = [measureIDs[0], measureIDs[3]].map { measureID in
            FreeInkArticulation(
                kind: .accent,
                measureID: measureID,
                beatIndex: 3,
                sourceInkData: Data([4, 3, 2, 1]),
                sourceCoordinateSpace: nil
            )
        }
        let original = chart
        let shorterMeter = Meter(numerator: 3, denominator: 4)
        let longerMeter = Meter(numerator: 5, denominator: 4)

        XCTAssertFalse(chart.canApplyMeterToFreeInkArticulations(
            shorterMeter, startingAt: measureIDs[0], scope: .fixedMeasureCount(0)
        ))
        XCTAssertNil(chart.applyMeterChange(
            shorterMeter, startingAt: measureIDs[0], scope: .fixedMeasureCount(0)
        ))
        XCTAssertNil(chart.applyMeterChange(
            shorterMeter, after: measureIDs[1], scope: .toEndOfPiece
        ))
        XCTAssertEqual(chart, original)

        XCTAssertEqual(chart.applyMeterChange(
            longerMeter, startingAt: measureIDs[3], scope: .toEndOfPiece
        ), measureIDs[3])
        XCTAssertTrue(chart.canApplyMeterToFreeInkArticulations(
            shorterMeter, startingAt: measureIDs[1], scope: .toNextTimeSignature
        ))
        XCTAssertEqual(chart.applyMeterChange(
            shorterMeter, startingAt: measureIDs[1], scope: .toNextTimeSignature
        ), measureIDs[1])
        XCTAssertEqual(chart.measure(id: measureIDs[2])?.meterOverride, shorterMeter)
        XCTAssertEqual(chart.measure(id: measureIDs[3])?.meterOverride, longerMeter)
        XCTAssertEqual(chart.freeInkArticulations, original.freeInkArticulations)
    }

    func testFreeInkArticulationNewPlacementsDoNotBlockMeterEdits() {
        var chart = Chart.blank(title: "Attached and Floating", measureCount: 3, layoutStyle: .rhythmSectionSheet)
        let measureIDs = chart.measures.map(\.id)
        chart.freeInkArticulations = [
            FreeInkArticulation(
                kind: .accent,
                measureID: measureIDs[1],
                beatIndex: 3,
                sourceInkData: Data([1]),
                attachment: .note(beat: 3, subdivision: 0)
            ),
            FreeInkArticulation(
                kind: .fermata,
                measureID: measureIDs[2],
                beatIndex: 3,
                sourceInkData: Data([2]),
                pagePoint: FreeInkArticulationPagePoint(pageIndex: 0, x: 140, y: 350)
            )
        ]
        let marks = chart.freeInkArticulations
        let meter = Meter(numerator: 3, denominator: 4)

        XCTAssertTrue(chart.canApplyMeterToFreeInkArticulations(
            meter, startingAt: measureIDs[0], scope: .toEndOfPiece
        ))
        XCTAssertEqual(chart.applyMeterChange(
            meter, startingAt: measureIDs[0], scope: .toEndOfPiece
        ), measureIDs[0])
        XCTAssertEqual(chart.defaultMeter, meter)
        XCTAssertEqual(chart.freeInkArticulations, marks)
    }

    func testSetPageHandwrittenChordDrawingStoresSeparatelyFromFreeHandInk() {
        var chart = Chart.draft(title: "New Chart")
        let freeHandData = Data([4, 3, 2, 1])
        let chordData = Data([8, 7, 6, 5])

        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(freeHandData))
        XCTAssertTrue(chart.setPageHandwrittenChordDrawing(chordData))
        XCTAssertEqual(chart.pageHandwrittenNotationData, freeHandData)
        XCTAssertEqual(chart.pageHandwrittenChordData, chordData)
        XCTAssertTrue(chart.setPageHandwrittenChordDrawing(nil))
        XCTAssertNil(chart.pageHandwrittenChordData)
        XCTAssertEqual(chart.pageHandwrittenNotationData, freeHandData)
    }

    func testSetPageHandwrittenHeaderDrawingStoresSeparatelyFromPageAndChordInk() {
        var chart = Chart.draft(title: "New Chart")
        let pageInkData = Data([4, 3, 2, 1])
        let headerInkData = Data([1, 3, 5, 7])
        let chordInkData = Data([8, 7, 6, 5])

        chart.setHeaderInputMode(.handwritten)

        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(pageInkData))
        XCTAssertTrue(chart.setPageHandwrittenHeaderDrawing(headerInkData))
        XCTAssertTrue(chart.setPageHandwrittenChordDrawing(chordInkData))
        XCTAssertEqual(chart.headerInputMode, .handwritten)
        XCTAssertEqual(chart.pageHandwrittenNotationData, pageInkData)
        XCTAssertEqual(chart.pageHandwrittenHeaderData, headerInkData)
        XCTAssertEqual(chart.pageHandwrittenChordData, chordInkData)

        XCTAssertTrue(chart.setPageHandwrittenHeaderDrawing(nil))
        XCTAssertNil(chart.pageHandwrittenHeaderData)
        XCTAssertEqual(chart.pageHandwrittenNotationData, pageInkData)
        XCTAssertEqual(chart.pageHandwrittenChordData, chordInkData)
    }

    func testSetMeasureHandwrittenRhythmicNotationDrawingStoresAndClearsRawInk() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let drawingData = Data([9, 8, 7, 6])

        XCTAssertTrue(chart.setMeasureHandwrittenRhythmicNotationDrawing(drawingData, for: measureID))
        XCTAssertEqual(chart.measure(id: measureID)?.handwrittenRhythmicNotationData, drawingData)
        XCTAssertTrue(chart.setMeasureHandwrittenRhythmicNotationDrawing(nil, for: measureID))
        XCTAssertNil(chart.measure(id: measureID)?.handwrittenRhythmicNotationData)
    }

    #if canImport(UIKit)
    func testPersistentInkSettersNormalizeWhitePencilKitInkAcrossChartFields() throws {
        var chart = Chart.blank(title: "Ink Safety", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let whiteData = whiteInkDrawingData()

        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(whiteData))
        XCTAssertTrue(chart.setPageHandwrittenHeaderDrawing(whiteData))
        XCTAssertTrue(chart.setPageHandwrittenChordDrawing(whiteData))
        XCTAssertTrue(chart.setMeasureHandwrittenRhythmicNotationDrawing(whiteData, for: measureID))
        XCTAssertTrue(
            chart.setMeasureRhythmMap(
                [.quarter, .quarter, .quarter, .quarter],
                drawingData: whiteData,
                for: measureID
            )
        )
        XCTAssertTrue(
            chart.appendRecognizedChord(
                try ChordSymbolParser.parse("C7"),
                rawInput: "C7",
                to: measureID,
                atFraction: 0.1,
                sourceInkData: whiteData
            )
        )

        try assertPersistentInkDataIsDark(chart.pageHandwrittenNotationData)
        try assertPersistentInkDataIsDark(chart.pageHandwrittenHeaderData)
        try assertPersistentInkDataIsDark(chart.pageHandwrittenChordData)
        try assertPersistentInkDataIsDark(chart.measure(id: measureID)?.handwrittenRhythmicNotationData)
        try assertPersistentInkDataIsDark(chart.measure(id: measureID)?.rhythmMap?.drawingData)
        try assertPersistentInkDataIsDark(chart.measure(id: measureID)?.chordEvents.first?.sourceInkData)
    }

    func testDecodedChartNormalizesLegacyWhitePencilKitInkAcrossPersistentFields() throws {
        var chart = Chart.blank(title: "Legacy White Ink", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let whiteData = whiteInkDrawingData()

        chart.pageHandwrittenNotationData = whiteData
        chart.pageHandwrittenHeaderData = whiteData
        chart.pageHandwrittenChordData = whiteData
        chart.systems[0].measures[0].handwrittenRhythmicNotationData = whiteData
        var rhythmMap = MeasureRhythmMap(values: [.quarter, .quarter, .quarter, .quarter])
        rhythmMap.drawingData = whiteData
        chart.systems[0].measures[0].rhythmMap = rhythmMap
        _ = chart.appendRecognizedChord(
            try ChordSymbolParser.parse("F7"),
            rawInput: "F7",
            to: measureID,
            atFraction: 0.25
        )
        chart.systems[0].measures[0].chordEvents[0].sourceInkData = whiteData

        let decodedChart = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))

        try assertPersistentInkDataIsDark(decodedChart.pageHandwrittenNotationData)
        try assertPersistentInkDataIsDark(decodedChart.pageHandwrittenHeaderData)
        try assertPersistentInkDataIsDark(decodedChart.pageHandwrittenChordData)
        try assertPersistentInkDataIsDark(decodedChart.measure(id: measureID)?.handwrittenRhythmicNotationData)
        try assertPersistentInkDataIsDark(decodedChart.measure(id: measureID)?.rhythmMap?.drawingData)
        try assertPersistentInkDataIsDark(decodedChart.measure(id: measureID)?.chordEvents.first?.sourceInkData)
    }

    func testActiveInkScopePersistsNormalizationOnlyChangeForLegacyWhiteInk() throws {
        var chart = Chart.blank(title: "Normalize Existing Ink", measureCount: 1)
        let whiteData = whiteInkDrawingData()
        let coordinateSpace = PersistentInkCoordinateSpace(width: 1024, height: 720)
        chart.pageHandwrittenNotationData = whiteData

        let updatedChart = try XCTUnwrap(
            LeadSheetActiveInkScope.page(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
                .chartByPersistingDrawingData(
                    whiteData,
                    coordinateSpace: coordinateSpace,
                    in: chart
                )
        )

        try assertPersistentInkDataIsDark(updatedChart.pageHandwrittenNotationData)
        XCTAssertEqual(updatedChart.pageHandwrittenNotationCoordinateSpace, coordinateSpace)
    }
    #endif

    func testInsertMeasureAtBeginningReindexesWithoutDroppingExistingMeasures() throws {
        var chart = Chart.blank(title: "Pocket", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let originalFirstID = try XCTUnwrap(chart.measures.first?.id)
        let originalSecondID = try XCTUnwrap(chart.measures.last?.id)
        chart.addSectionLabel(text: "A")

        let insertedID = chart.insertMeasureAtBeginning()

        XCTAssertEqual(chart.measures.count, 3)
        XCTAssertEqual(chart.measures.map(\.index), [1, 2, 3])
        XCTAssertEqual(chart.measures.first?.id, insertedID)
        XCTAssertEqual(chart.measures[1].id, originalFirstID)
        XCTAssertEqual(chart.measures[2].id, originalSecondID)
        XCTAssertEqual(chart.measures.first?.beatGridPreset, .eighthSubdivision)
        XCTAssertEqual(chart.measure(id: originalFirstID)?.index, 2)
        XCTAssertEqual(chart.sectionLabels.first?.anchorMeasureID, originalFirstID)
    }

    func testSetMeasureRhythmMapStoresAndClearsQuantizedRhythm() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)

        XCTAssertTrue(
            chart.setMeasureRhythmMap(
                [.quarter, .quarter, .quarter, .quarter],
                drawingData: Data([1, 2, 3]),
                for: measureID
            )
        )
        XCTAssertEqual(
            chart.measure(id: measureID)?.rhythmMap?.values,
            [.quarter, .quarter, .quarter, .quarter]
        )

        XCTAssertTrue(chart.clearMeasureRhythmicNotation(for: measureID, clearRhythmMap: true))
        XCTAssertNil(chart.measure(id: measureID)?.rhythmMap)
    }

    func testSetLeadSheetPitchedNotesStoresExactRhythmAndClampedStaffPositions() throws {
        var chart = Chart.draft(title: "Lead", layoutStyle: .leadSheet)
        chart.completeInitialSetup(
            title: "Lead",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)

        XCTAssertTrue(
            chart.setLeadSheetPitchedNotes(
                [
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: -2)),
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 4)),
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 8)),
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 12))
                ],
                for: measureID
            )
        )

        let measure = try XCTUnwrap(chart.measure(id: measureID))
        XCTAssertEqual(measure.rhythmMap?.values, [.quarter, .quarter, .quarter, .quarter])
        XCTAssertEqual(measure.pitchedNoteEvents.map(\.rhythmSlotIndex), [0, 1, 2, 3])
        XCTAssertEqual(measure.pitchedNoteEvents.map(\.staffPosition.staffStep), [0, 4, 8, 8])
        XCTAssertNil(measure.handwrittenRhythmicNotationData)

        XCTAssertTrue(chart.clearMeasureRhythmicNotation(for: measureID, clearRhythmMap: true))
        XCTAssertTrue(chart.measure(id: measureID)?.pitchedNoteEvents.isEmpty == true)
    }

    func testSetLeadSheetPitchedNotesRejectsNonLeadSheetAndUnsupportedDurations() throws {
        var rhythmChart = Chart.blank(title: "Pocket", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let rhythmMeasureID = try XCTUnwrap(rhythmChart.measures.first?.id)
        XCTAssertFalse(
            rhythmChart.setLeadSheetPitchedNotes(
                [LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 4))],
                for: rhythmMeasureID
            )
        )

        var leadChart = Chart.blank(title: "Lead", measureCount: 1, layoutStyle: .leadSheet)
        let leadMeasureID = try XCTUnwrap(leadChart.measures.first?.id)
        XCTAssertFalse(
            leadChart.setLeadSheetPitchedNotes(
                [
                    LeadSheetPitchedNoteInput(rhythmValue: .slash, staffPosition: LeadSheetStaffPosition(staffStep: 4)),
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 4)),
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 4)),
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 4))
                ],
                for: leadMeasureID
            )
        )
        XCTAssertFalse(
            leadChart.setLeadSheetPitchedNotes(
                [
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 4)),
                    LeadSheetPitchedNoteInput(rhythmValue: .quarter, staffPosition: LeadSheetStaffPosition(staffStep: 4))
                ],
                for: leadMeasureID
            )
        )
        XCTAssertTrue(leadChart.measure(id: leadMeasureID)?.pitchedNoteEvents.isEmpty == true)
    }

    func testSetLeadSheetRhythmMapAllowsMixedNotesAndRestsWithPitchedSlotsOnly() throws {
        var chart = Chart.blank(title: "Lead", measureCount: 1, layoutStyle: .leadSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)

        XCTAssertTrue(
            chart.setLeadSheetRhythmMap(
                [.quarter, .quarterRest, .quarter, .quarterRest],
                pitchedNotes: [
                    LeadSheetPitchedNoteSlotInput(
                        rhythmSlotIndex: 0,
                        staffPosition: LeadSheetStaffPosition(staffStep: 1)
                    ),
                    LeadSheetPitchedNoteSlotInput(
                        rhythmSlotIndex: 2,
                        staffPosition: LeadSheetStaffPosition(staffStep: 7)
                    )
                ],
                for: measureID
            )
        )

        let measure = try XCTUnwrap(chart.measure(id: measureID))
        XCTAssertEqual(measure.rhythmMap?.values, [.quarter, .quarterRest, .quarter, .quarterRest])
        XCTAssertEqual(measure.pitchedNoteEvents.map(\.rhythmSlotIndex), [0, 2])
        XCTAssertEqual(measure.pitchedNoteEvents.map(\.staffPosition.staffStep), [1, 7])

        XCTAssertFalse(
            chart.setLeadSheetRhythmMap(
                [.quarter, .quarterRest, .quarter, .quarterRest],
                pitchedNotes: [
                    LeadSheetPitchedNoteSlotInput(
                        rhythmSlotIndex: 1,
                        staffPosition: LeadSheetStaffPosition(staffStep: 4)
                    )
                ],
                for: measureID
            ),
            "Rest slots cannot carry pitched-note events"
        )
        XCTAssertFalse(
            chart.setLeadSheetRhythmMap(
                [.quarter, .quarterRest, .quarter, .quarterRest],
                pitchedNotes: [
                    LeadSheetPitchedNoteSlotInput(
                        rhythmSlotIndex: 0,
                        staffPosition: LeadSheetStaffPosition(staffStep: 4)
                    )
                ],
                for: measureID
            ),
            "Every note-capable Lead Sheet rhythm slot needs a pitched-note event"
        )
    }

    func testAppendRecognizedChordAddsCleanChordSymbolAtRequestedFraction() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let symbol = try XCTUnwrap(BasicMajorChordCompendium.match("Db")?.symbol)
        let sourceInkData = Data([1, 9, 7, 5])

        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                symbol,
                rawInput: "D flat",
                to: measureID,
                atFraction: 0.55,
                sourceInkData: sourceInkData,
                sourceCandidateSignature: ["Db", "D"]
            )
        )

        let chord = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first)
        XCTAssertEqual(chord.id, chordID)
        XCTAssertEqual(chord.symbol.displayText, "Db")
        XCTAssertEqual(chord.rawInput, "D flat")
        XCTAssertEqual(chord.sourceInkData, sourceInkData)
        XCTAssertEqual(chord.sourceCandidateSignature, ["Db", "D"])
        XCTAssertEqual(
            chord.sourceRecognitionPipelineVersion,
            ChordInkRecognitionPipelineIdentity.version
        )
        XCTAssertEqual(chord.startPosition.displayText, "3")
    }

    func testReplaceChordEventUpdatesSymbolWithoutMovingPlacementOrInkSource() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let sourceInkData = Data([9, 8, 7])
        let initialSymbol = try XCTUnwrap(ChordRecognitionCompendium.match("Bb/A")?.symbol)
        let correctedSymbol = try XCTUnwrap(ChordRecognitionCompendium.match("Db/A")?.symbol)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                initialSymbol,
                rawInput: "Bb/A",
                to: measureID,
                atFraction: 0.55,
                sourceInkData: sourceInkData,
                sourceCandidateSignature: ["Bb/A", "Db/A"]
            )
        )

        XCTAssertTrue(chart.replaceChordEvent(chordID, with: correctedSymbol, rawInput: "Db/A"))

        let chord = try XCTUnwrap(chart.chordEvent(id: chordID))
        XCTAssertEqual(chord.symbol.displayText, "Db/A")
        XCTAssertEqual(chord.spellingIntent, .explicit)
        XCTAssertEqual(chord.spellingOverrideSource, .userSelection)
        XCTAssertEqual(chord.rawInput, "Db/A")
        XCTAssertEqual(chord.sourceInkData, sourceInkData)
        XCTAssertEqual(chord.sourceCandidateSignature, ["Bb/A", "Db/A"])
        XCTAssertEqual(chord.startPosition.displayText, "3")
        XCTAssertEqual(chart.measureContainingChordEvent(id: chordID)?.id, measureID)
    }

    func testChordWritingLoopOnDisposableTestChartCommitsStructuredChords() throws {
        var chart = Chart.blank(title: "Chord Writing Test Chart", measureCount: 8)
        let chordLoopCases = [
            (written: "C", expected: "C"),
            (written: "Bb7", expected: "Bb7"),
            (written: "F#-11", expected: "F#-11"),
            (written: "Db7b9", expected: "Db7(b9)"),
            (written: "G/B", expected: "G/B")
        ]

        for (index, chordCase) in chordLoopCases.enumerated() {
            let measureID = chart.measures[index].id
            let inkData = Data("ink-\(chordCase.written)".utf8)
            let match = try XCTUnwrap(ChordRecognitionCompendium.match(chordCase.written))

            XCTAssertTrue(chart.setPageHandwrittenChordDrawing(inkData))
            let chordID = try XCTUnwrap(
                chart.commitRecognizedChordInk(
                    match.symbol,
                    rawInput: chordCase.written,
                    to: measureID,
                    atFraction: 0.05,
                    sourceInkData: inkData,
                    sourceCandidateSignature: [chordCase.expected]
                ),
                chordCase.written
            )

            let chord = try XCTUnwrap(chart.chordEvent(id: chordID))
            XCTAssertEqual(chord.symbol.displayText, chordCase.expected)
            XCTAssertEqual(chord.rawInput, chordCase.written)
            XCTAssertEqual(chord.sourceInkData, inkData)
            XCTAssertEqual(chord.sourceCandidateSignature, [chordCase.expected])
            XCTAssertEqual(chord.startPosition.displayText, "1")
            XCTAssertNil(chart.pageHandwrittenChordData)
        }
    }

    func testRecognizedChordInkCommitKeepsInkWhenMeasureIsUnavailable() throws {
        var chart = Chart.blank(title: "Chord Writing Test Chart", measureCount: 1)
        let inkData = Data("ink-C".utf8)
        let match = try XCTUnwrap(ChordRecognitionCompendium.match("C"))

        XCTAssertTrue(chart.setPageHandwrittenChordDrawing(inkData))
        XCTAssertNil(
            chart.commitRecognizedChordInk(
                match.symbol,
                rawInput: "C",
                to: UUID(),
                atFraction: 0.05,
                sourceInkData: inkData
            )
        )

        XCTAssertEqual(chart.pageHandwrittenChordData, inkData)
        XCTAssertTrue(chart.measures.allSatisfy(\.chordEvents.isEmpty))
    }

    func testDeleteChordEventRemovesRenderedChordFromMeasure() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let symbol = ChordSymbol(root: .c, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)
        XCTAssertTrue(chart.appendRecognizedChord(symbol, rawInput: "C", to: measureID, atFraction: 0.03))
        let chordID = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first?.id)

        XCTAssertTrue(chart.deleteChordEvent(chordID))

        XCTAssertTrue(chart.measure(id: measureID)?.chordEvents.isEmpty == true)
        XCTAssertFalse(chart.deleteChordEvent(chordID))
    }

    func testMoveChordEventSnapsExistingChordToRequestedPlacementSubdivision() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let symbol = ChordSymbol(root: .f, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)
        XCTAssertTrue(chart.appendRecognizedChord(symbol, rawInput: "F", to: measureID, atFraction: 0.03))
        let chordID = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first?.id)

        XCTAssertTrue(chart.moveChordEvent(chordID, to: measureID, atFraction: 0.68))

        let movedChord = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first)
        XCTAssertEqual(movedChord.id, chordID)
        XCTAssertEqual(movedChord.startPosition.displayText, "3&")
        XCTAssertEqual(movedChord.startPosition.subdivisionsPerBeat, 2)
        XCTAssertNil(movedChord.mappedRhythmSlotIndex)
    }

    func testSimpleChordSheetFirstChordAlwaysStartsAtBeatOne() throws {
        var chart = Chart.blank(title: "Simple Chords", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let symbol = ChordSymbol(root: .c, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)

        XCTAssertTrue(chart.appendRecognizedChord(symbol, rawInput: "C", to: measureID, atFraction: 0.72))

        let chord = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first)
        XCTAssertEqual(chord.startPosition.displayText, "1")
        XCTAssertNil(chord.mappedRhythmSlotIndex)
    }

    func testRhythmSectionFirstChordWithoutRhythmStartsAtBeatOneButCanMove() throws {
        var chart = Chart.blank(title: "Rhythm Chords", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let symbol = ChordSymbol(root: .c, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)

        XCTAssertTrue(chart.appendRecognizedChord(symbol, rawInput: "C", to: measureID, atFraction: 0.72))

        let chordID = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first?.id)
        let insertedChord = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first)
        XCTAssertEqual(insertedChord.startPosition.displayText, "1")
        XCTAssertNil(insertedChord.mappedRhythmSlotIndex)

        XCTAssertTrue(chart.moveChordEvent(chordID, to: measureID, atFraction: 0.68))

        let movedChord = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first)
        XCTAssertEqual(movedChord.startPosition.displayText, "3&")
        XCTAssertNil(movedChord.mappedRhythmSlotIndex)
    }

    func testRhythmSectionDownbeatChordKeepsItsPositionWhenRhythmIsAddedLater() throws {
        var chart = Chart.blank(title: "Rhythm Chords", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C"),
            rawInput: "C", to: measureID, atFraction: 0.8))

        let rhythm: [RhythmValue] = [.eighthRest, .eighth, .quarter, .quarter, .quarter]
        XCTAssertTrue(chart.setMeasureRhythmMap(rhythm, for: measureID))
        XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("G"),
            rawInput: "G", to: measureID, atFraction: 0.125))

        let measure = try XCTUnwrap(chart.measure(id: measureID))
        let placements = measure.renderedChordPlacements(defaultMeter: chart.defaultMeter)
        XCTAssertEqual(placements.map(\.startPosition.displayText), ["1", "1&"])
        XCTAssertEqual(placements.map(\.duration), [.eighth, .eighth])
        XCTAssertEqual(measure.chordEvents.map(\.duration), [.eighth, .eighth])
        XCTAssertEqual(placements.map(\.resolvedRhythmSlotIndex), [nil, 1])
        XCTAssertEqual(measure.rhythmMap?.values, rhythm)
    }

    func testSimpleChordSheetSecondChordAutomaticallyStartsAtBeatThree() throws {
        var chart = Chart.blank(title: "Simple Chords", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let firstSymbol = ChordSymbol(root: .c, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)
        let secondSymbol = ChordSymbol(root: .f, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)

        XCTAssertTrue(chart.appendRecognizedChord(firstSymbol, rawInput: "C", to: measureID, atFraction: 0.72))
        XCTAssertTrue(chart.appendRecognizedChord(secondSymbol, rawInput: "F", to: measureID, atFraction: 0.08))

        let chords = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents)
        XCTAssertEqual(chords.map(\.startPosition.displayText), ["1", "3"])
        XCTAssertTrue(chords.allSatisfy { $0.mappedRhythmSlotIndex == nil })
    }

    func testSimpleChordSheetAppendAfterExistingLaterBeatKeepsWrittenOrder() throws {
        var chart = Chart.blank(title: "Simple Chords", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let firstSymbol = try ChordSymbolParser.parse("C-7")
        let secondSymbol = try ChordSymbolParser.parse("D-7")

        XCTAssertTrue(chart.appendRecognizedChord(firstSymbol, rawInput: "C-7", to: measureID, atFraction: 0.05))
        let firstChordID = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first?.id)
        XCTAssertTrue(chart.moveChordEvent(firstChordID, to: measureID, atFraction: 0.62))
        XCTAssertTrue(chart.appendRecognizedChord(secondSymbol, rawInput: "D-7", to: measureID, atFraction: 0.86))

        let chords = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents)
        XCTAssertEqual(chords.map(\.rawInput), ["C-7", "D-7"])
        XCTAssertEqual(chords.map(\.startPosition.displayText), ["3&", "4"])
        XCTAssertTrue(chords.allSatisfy { $0.mappedRhythmSlotIndex == nil })
    }

    func testSimpleChordSheetMoveSnapsChordToRequestedPlacementSubdivisionWithoutChangingSizeManually() throws {
        var chart = Chart.blank(title: "Simple Chords", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let symbol = ChordSymbol(root: .f, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)
        XCTAssertTrue(chart.appendRecognizedChord(symbol, rawInput: "F", to: measureID, atFraction: 0.03))
        let chordID = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first?.id)

        XCTAssertTrue(chart.moveChordEvent(chordID, to: measureID, atFraction: 0.68))

        let movedChord = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first)
        XCTAssertEqual(movedChord.id, chordID)
        XCTAssertEqual(movedChord.startPosition.displayText, "3&")
        XCTAssertEqual(movedChord.duration, .quarter)
        XCTAssertNil(movedChord.mappedRhythmSlotIndex)
    }

    func testSimpleChordSheetCommittedLaneMoveStoresFreeLaneFractionWithoutReassigningOtherChords() throws {
        var chart = Chart.blank(title: "Simple Lane Move", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let firstChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("B-9"),
                rawInput: "B-9",
                to: measureID,
                atFraction: 0.05
            )
        )
        let movedChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("G7"),
                rawInput: "G7",
                to: measureID,
                atFraction: 0.42
            )
        )
        let lastChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("A7sus"),
                rawInput: "A7sus",
                to: measureID,
                atFraction: 0.68
            )
        )
        let originalFirstStart = try XCTUnwrap(chart.chordEvent(id: firstChordID)?.startPosition)
        let originalLastStart = try XCTUnwrap(chart.chordEvent(id: lastChordID)?.startPosition)

        XCTAssertTrue(
            chart.moveChordEventInCommittedChordLane(
                movedChordID,
                to: measureID,
                atFraction: 0.92
            )
        )

        let placements = try XCTUnwrap(chart.measure(id: measureID)?.renderedChordPlacements(defaultMeter: chart.defaultMeter))
            .sorted {
                ($0.startPosition.startOffset(in: chart.defaultMeter) ?? 0)
                    < ($1.startPosition.startOffset(in: chart.defaultMeter) ?? 0)
            }
        let chords = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents)

        XCTAssertEqual(placements.map { $0.chordEvent.symbol.displayText }, ["B-9", "A7sus", "G7"])
        XCTAssertEqual(chords.map(\.symbol.displayText), ["B-9", "A7sus", "G7"])
        XCTAssertEqual(placements.map(\.startPosition), chords.map(\.startPosition))
        XCTAssertEqual(try XCTUnwrap(chart.chordEvent(id: movedChordID)?.manualLaneFraction), 0.92, accuracy: 0.0001)
        XCTAssertEqual(chart.chordEvent(id: firstChordID)?.startPosition, originalFirstStart)
        XCTAssertEqual(chart.chordEvent(id: lastChordID)?.startPosition, originalLastStart)
        XCTAssertNil(chart.chordEvent(id: firstChordID)?.manualLaneFraction)
        XCTAssertNil(chart.chordEvent(id: lastChordID)?.manualLaneFraction)
        XCTAssertTrue(chords.allSatisfy { $0.mappedRhythmSlotIndex == nil })
    }

    func testSimpleChordSheetCommittedLaneMoveCanRetargetAnotherMeasure() throws {
        var chart = Chart.blank(title: "Cross Measure Move", measureCount: 2, layoutStyle: .simpleChordSheet)
        let sourceMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let targetMeasureID = try XCTUnwrap(chart.measures.dropFirst().first?.id)
        let movedChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("D-7"),
                rawInput: "D-7",
                to: sourceMeasureID,
                atFraction: 0.18
            )
        )

        XCTAssertTrue(
            chart.moveChordEventInCommittedChordLane(
                movedChordID,
                to: targetMeasureID,
                atFraction: 0.12
            )
        )

        let sourceChords = try XCTUnwrap(chart.measure(id: sourceMeasureID)?.chordEvents)
        let targetChords = try XCTUnwrap(chart.measure(id: targetMeasureID)?.chordEvents)

        XCTAssertTrue(sourceChords.isEmpty)
        XCTAssertEqual(targetChords.map(\.id), [movedChordID])
        XCTAssertEqual(targetChords.map(\.symbol.displayText), ["D-7"])
        XCTAssertEqual(try XCTUnwrap(targetChords.first?.manualLaneFraction), 0.12, accuracy: 0.0001)
        XCTAssertNil(targetChords.first?.mappedRhythmSlotIndex)
    }

    func testSimpleChordSheetCommittedLaneMoveCanBecomeLeftmostAtBarlineEdge() throws {
        var chart = Chart.blank(title: "Simple Lane Edge Move", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let firstChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: measureID,
                atFraction: 0.05
            )
        )
        let movedChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("D-7"),
                rawInput: "D-7",
                to: measureID,
                atFraction: 0.42
            )
        )

        XCTAssertTrue(
            chart.moveChordEventInCommittedChordLane(
                movedChordID,
                to: measureID,
                atFraction: 0.01
            )
        )

        let chords = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents)

        XCTAssertEqual(chords.map(\.id), [movedChordID, firstChordID])
        XCTAssertEqual(chords.map(\.symbol.displayText), ["D-7", "C"])
        XCTAssertEqual(try XCTUnwrap(chart.chordEvent(id: movedChordID)?.manualLaneFraction), 0.01, accuracy: 0.0001)
        XCTAssertNil(chart.chordEvent(id: firstChordID)?.manualLaneFraction)
    }

    func testMoveChordEventSnapsExistingChordToRhythmSlot() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: measureID))
        let symbol = ChordSymbol(root: .g, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil)
        XCTAssertTrue(chart.appendRecognizedChord(symbol, rawInput: "G", to: measureID, atFraction: 0.03))
        let chordID = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first?.id)

        XCTAssertTrue(chart.moveChordEvent(chordID, to: measureID, atFraction: 0.62))

        let movedChord = try XCTUnwrap(chart.measure(id: measureID)?.chordEvents.first)
        XCTAssertEqual(movedChord.startPosition.displayText, "3")
        XCTAssertEqual(movedChord.mappedRhythmSlotIndex, 2)
        XCTAssertEqual(movedChord.duration, .quarter)
    }

    func testReplaceMeasureRhythmValueUpdatesSelectedSlotWhenMeasureStillFits() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(
            chart.setMeasureRhythmMap(
                [.dottedQuarter, .eighth, .half],
                drawingData: Data([1, 2, 3]),
                for: measureID
            )
        )

        let result = chart.replaceMeasureRhythmValue(.eighthRest, at: 1, in: measureID)

        XCTAssertEqual(result, .applied)
        XCTAssertEqual(chart.measure(id: measureID)?.rhythmMap?.values, [.dottedQuarter, .eighthRest, .half])
        XCTAssertNil(chart.measure(id: measureID)?.rhythmMap?.drawingData)
    }

    func testReplaceMeasureRhythmValueAllowsSlashWhenDurationStillFits() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(
            chart.setMeasureRhythmMap(
                [.quarter, .quarter, .quarter, .quarter],
                for: measureID
            )
        )

        let result = chart.replaceMeasureRhythmValue(.slash, at: 1, in: measureID)

        XCTAssertEqual(result, .applied)
        XCTAssertEqual(chart.measure(id: measureID)?.rhythmMap?.values, [.quarter, .slash, .quarter, .quarter])
    }

    func testReplaceMeasureRhythmValueRejectsChangesThatBreakMeterLength() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(
            chart.setMeasureRhythmMap(
                [.quarter, .quarter, .quarter, .quarter],
                for: measureID
            )
        )

        let result = chart.replaceMeasureRhythmValue(.half, at: 0, in: measureID)

        XCTAssertEqual(result, .invalidMeterFit(.overflow(1)))
        XCTAssertEqual(chart.measure(id: measureID)?.rhythmMap?.values, [.quarter, .quarter, .quarter, .quarter])
    }

    func testSetMeasureManualLayoutWidthStoresClampedOverride() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)

        let appliedLargeWidth = try XCTUnwrap(chart.setMeasureManualLayoutWidth(1200, for: measureID))
        XCTAssertEqual(appliedLargeWidth, Measure.maximumManualLayoutWidth)
        XCTAssertEqual(chart.measure(id: measureID)?.manualLayoutWidth, Double(Measure.maximumManualLayoutWidth))

        let appliedSmallWidth = try XCTUnwrap(chart.setMeasureManualLayoutWidth(44, for: measureID))
        XCTAssertEqual(appliedSmallWidth, Measure.minimumManualLayoutWidth)
        XCTAssertEqual(chart.measure(id: measureID)?.manualLayoutWidth, Double(Measure.minimumManualLayoutWidth))

        _ = chart.setMeasureManualLayoutWidth(nil, for: measureID)
        XCTAssertNil(chart.measure(id: measureID)?.manualLayoutWidth)
    }

    func testSetChordEventManualDisplayWidthStoresClampedOverride() throws {
        var chart = Chart.blank(title: "Chord Width", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7",
                to: measureID,
                atFraction: 0.1
            )
        )

        let appliedLargeWidth = try XCTUnwrap(
            chart.setChordEventManualDisplayWidth(999, for: chordID)
        )
        XCTAssertEqual(appliedLargeWidth, ChordEvent.maximumManualDisplayWidth)
        XCTAssertEqual(chart.chordEvent(id: chordID)?.manualDisplayWidth, ChordEvent.maximumManualDisplayWidth)

        let appliedSmallWidth = try XCTUnwrap(
            chart.setChordEventManualDisplayWidth(4, for: chordID)
        )
        XCTAssertEqual(appliedSmallWidth, ChordEvent.minimumManualDisplayWidth)
        XCTAssertEqual(chart.chordEvent(id: chordID)?.manualDisplayWidth, ChordEvent.minimumManualDisplayWidth)

        _ = chart.setChordEventManualDisplayWidth(nil, for: chordID)
        XCTAssertNil(chart.chordEvent(id: chordID)?.manualDisplayWidth)
    }

    func testSetChordEventManualLaneFractionStoresClampedOverride() throws {
        var chart = Chart.blank(title: "Chord Lane", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7",
                to: measureID,
                atFraction: 0.1
            )
        )

        let appliedLargeFraction = try XCTUnwrap(
            chart.setChordEventManualLaneFraction(2.4, for: chordID)
        )
        XCTAssertEqual(appliedLargeFraction, ChordEvent.maximumManualLaneFraction)
        XCTAssertEqual(chart.chordEvent(id: chordID)?.manualLaneFraction, ChordEvent.maximumManualLaneFraction)

        let appliedSmallFraction = try XCTUnwrap(
            chart.setChordEventManualLaneFraction(-0.5, for: chordID)
        )
        XCTAssertEqual(appliedSmallFraction, ChordEvent.minimumManualLaneFraction)
        XCTAssertEqual(chart.chordEvent(id: chordID)?.manualLaneFraction, ChordEvent.minimumManualLaneFraction)

        _ = chart.setChordEventManualLaneFraction(nil, for: chordID)
        XCTAssertNil(chart.chordEvent(id: chordID)?.manualLaneFraction)
    }

    func testCommitOpenMeasureMarksCurrentMeasureCommittedAndAppendsNextOpenMeasure() {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )

        let appendedOpenMeasureID = chart.commitOpenMeasure()

        XCTAssertNotNil(appendedOpenMeasureID)
        XCTAssertEqual(chart.measures.count, 2)
        XCTAssertEqual(chart.measures[0].authoringState, .committed)
        XCTAssertEqual(chart.measures[1].authoringState, .open)
        XCTAssertEqual(chart.measures[1].index, 2)
    }

    func testDeleteCommittedSimpleChordBarlineMergesRightMeasureIntoLeftLane() throws {
        var chart = Chart.draft(title: "Merged Chord Lane", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Merged Chord Lane",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let leftMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let rightMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        let leftChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: leftMeasureID,
                atFraction: 0.1
            )
        )
        let rightChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("F7"),
                rawInput: "F7",
                to: rightMeasureID,
                atFraction: 0.8
            )
        )
        _ = chart.setMeasureManualLayoutWidth(120, for: leftMeasureID)
        _ = chart.setMeasureManualLayoutWidth(240, for: rightMeasureID)
        _ = chart.setChordEventManualLaneFraction(0.1, for: leftChordID)
        _ = chart.setChordEventManualLaneFraction(0.8, for: rightChordID)

        XCTAssertTrue(chart.canDeleteCommittedSimpleChordBarline(after: leftMeasureID))
        XCTAssertTrue(chart.deleteCommittedSimpleChordBarline(after: leftMeasureID))

        let mergedMeasure = try XCTUnwrap(chart.measures.first)
        let mergedChords = mergedMeasure.chordEvents

        XCTAssertEqual(chart.measures.count, 1)
        XCTAssertEqual(mergedMeasure.id, leftMeasureID)
        XCTAssertEqual(mergedMeasure.authoringState, .open)
        XCTAssertEqual(mergedMeasure.manualLayoutWidth, 360)
        XCTAssertEqual(mergedChords.map { $0.symbol.displayText }, ["C", "F7"])
        XCTAssertEqual(try XCTUnwrap(mergedChords[0].manualLaneFraction), 0.1 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(mergedChords[1].manualLaneFraction), 0.333333 + 0.8 * 0.666667, accuracy: 0.0002)
        XCTAssertFalse(chart.canDeleteCommittedSimpleChordBarline(after: leftMeasureID))
    }

    func testDeleteCommittedSimpleChordBarlineRejectsRightMeasureKeyChange() throws {
        var chart = Chart.draft(title: "Key Change Boundary", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Key Change Boundary",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let leftMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let rightMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        XCTAssertTrue(chart.setKeyChange(.dMajor, atStartOf: rightMeasureID))
        XCTAssertFalse(chart.canDeleteCommittedSimpleChordBarline(after: leftMeasureID))
        XCTAssertFalse(chart.deleteCommittedSimpleChordBarline(after: leftMeasureID))
        XCTAssertEqual(chart.measures.map(\.id), [leftMeasureID, rightMeasureID])
        XCTAssertEqual(chart.keyChange(atStartOf: rightMeasureID)?.key, .dMajor)
    }

    func testDeleteCommittedSimpleChordBarlineRejectsRightMeasureMeterChange() throws {
        var chart = Chart.draft(title: "Meter Boundary", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Meter Boundary",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let leftMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let rightMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        XCTAssertEqual(
            chart.applyMeterChange(
                Meter(numerator: 3, denominator: 4),
                startingAt: rightMeasureID,
                scope: .toNextTimeSignature
            ),
            rightMeasureID
        )
        XCTAssertFalse(chart.canDeleteCommittedSimpleChordBarline(after: leftMeasureID))
        XCTAssertFalse(chart.deleteCommittedSimpleChordBarline(after: leftMeasureID))
        XCTAssertEqual(chart.measures.map(\.id), [leftMeasureID, rightMeasureID])
        XCTAssertEqual(chart.measure(id: rightMeasureID)?.meterOverride, Meter(numerator: 3, denominator: 4))
    }

    func testJoinRhythmMeasuresPreservesSupportedChordsAndRepeatAnchors() throws {
        var chart = Chart.blank(title: "Join Rhythm Measures", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let leftMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let rightMeasureID = try XCTUnwrap(chart.measures.last?.id)
        XCTAssertNotNil(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: leftMeasureID,
                atFraction: 0.10
            )
        )
        XCTAssertNotNil(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("G7"),
                rawInput: "G7",
                to: rightMeasureID,
                atFraction: 0.80
            )
        )
        let repeatID = try XCTUnwrap(
            chart.addRepeatSpan(startMeasureID: leftMeasureID, endMeasureID: rightMeasureID)
        )

        XCTAssertTrue(chart.canJoinMeasure(after: leftMeasureID))
        XCTAssertTrue(chart.joinMeasure(after: leftMeasureID))

        let mergedMeasure = try XCTUnwrap(chart.measures.first)
        let repeatSpan = try XCTUnwrap(chart.roadmapObject(id: repeatID))
        XCTAssertEqual(chart.measures.count, 1)
        XCTAssertEqual(mergedMeasure.id, leftMeasureID)
        XCTAssertEqual(mergedMeasure.chordEvents.map { $0.symbol.displayText }, ["C", "G7"])
        XCTAssertLessThan(try XCTUnwrap(mergedMeasure.chordEvents[0].manualLaneFraction), 0.5)
        XCTAssertEqual(
            try XCTUnwrap(mergedMeasure.chordEvents[1].manualLaneFraction),
            0.5,
            accuracy: 0.0001
        )
        XCTAssertEqual(repeatSpan.startMeasureID, leftMeasureID)
        XCTAssertEqual(repeatSpan.endMeasureID, leftMeasureID)
        XCTAssertTrue(mergedMeasure.roadmapObjectIDs.contains(repeatID))
    }

    func testJoinRhythmMeasuresRefusesRhythmInkAndManualRowBoundaries() throws {
        var rhythmMapChart = Chart.blank(
            title: "Guard Rhythm Join",
            measureCount: 2,
            layoutStyle: .rhythmSectionSheet
        )
        let rhythmLeftID = try XCTUnwrap(rhythmMapChart.measures.first?.id)
        let rhythmRightID = try XCTUnwrap(rhythmMapChart.measures.last?.id)
        XCTAssertTrue(
            rhythmMapChart.setMeasureRhythmMap(
                [.quarter, .quarter, .quarter, .quarter],
                for: rhythmRightID
            )
        )
        XCTAssertFalse(rhythmMapChart.canJoinMeasure(after: rhythmLeftID))
        XCTAssertFalse(rhythmMapChart.joinMeasure(after: rhythmLeftID))
        XCTAssertEqual(rhythmMapChart.measures.map(\.id), [rhythmLeftID, rhythmRightID])

        var rowBreakChart = Chart.blank(
            title: "Guard Rhythm Row",
            measureCount: 2,
            layoutStyle: .rhythmSectionSheet
        )
        let rowLeftID = try XCTUnwrap(rowBreakChart.measures.first?.id)
        let rowRightID = try XCTUnwrap(rowBreakChart.measures.last?.id)
        XCTAssertTrue(rowBreakChart.insertSystemBreak(before: rowRightID))
        XCTAssertFalse(rowBreakChart.canJoinMeasure(after: rowLeftID))
        XCTAssertFalse(rowBreakChart.joinMeasure(after: rowLeftID))
        XCTAssertEqual(rowBreakChart.measures.map(\.id), [rowLeftID, rowRightID])
    }

    func testJoinRhythmMeasuresRefusesRightMeasureFreehandAttachment() throws {
        var chart = Chart.blank(title: "Guard Attached Ink", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let leftMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let rightMeasureID = try XCTUnwrap(chart.measures.last?.id)
        chart.freehandSymbols = [
            FreehandSymbol(
                id: UUID(),
                anchorMeasureID: rightMeasureID,
                lane: .belowMeasure,
                normalizedFrame: FreehandSymbolNormalizedFrame(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
                drawingData: Data([0x01]),
                zIndex: 0
            )
        ]

        XCTAssertFalse(chart.canJoinMeasure(after: leftMeasureID))
        XCTAssertFalse(chart.joinMeasure(after: leftMeasureID))
        XCTAssertEqual(chart.measures.map(\.id), [leftMeasureID, rightMeasureID])
        XCTAssertEqual(chart.freehandSymbols.first?.anchorMeasureID, rightMeasureID)
    }

    func testSplitSimpleChordMeasureCreatesCommittedBoundaryAndDistributesChords() throws {
        var chart = Chart.blank(title: "Split Chord Lane", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let leftChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: measureID,
                atFraction: 0.2
            )
        )
        let rightChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("G7"),
                rawInput: "G7",
                to: measureID,
                atFraction: 0.8
            )
        )
        _ = chart.setChordEventManualLaneFraction(0.2, for: leftChordID)
        _ = chart.setChordEventManualLaneFraction(0.8, for: rightChordID)
        _ = chart.setMeasureManualLayoutWidth(240, for: measureID)

        let rightMeasureID = try XCTUnwrap(chart.splitSimpleChordMeasure(measureID, atFraction: 0.5))

        let leftMeasure = try XCTUnwrap(chart.measure(id: measureID))
        let rightMeasure = try XCTUnwrap(chart.measure(id: rightMeasureID))

        XCTAssertEqual(chart.measures.count, 2)
        XCTAssertEqual(leftMeasure.authoringState, .committed)
        XCTAssertEqual(rightMeasure.authoringState, .committed)
        XCTAssertEqual(leftMeasure.barlineAfter, .single)
        XCTAssertEqual(leftMeasure.manualLayoutWidth, 120)
        XCTAssertEqual(rightMeasure.manualLayoutWidth, 120)
        XCTAssertEqual(leftMeasure.chordEvents.map { $0.symbol.displayText }, ["C"])
        XCTAssertEqual(rightMeasure.chordEvents.map { $0.symbol.displayText }, ["G7"])
        for measure in [leftMeasure, rightMeasure] {
            let chord = try XCTUnwrap(measure.chordEvents.first)
            XCTAssertEqual(chord.startPosition, BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1))
            XCTAssertTrue(chord.anchorsToMeasureStart)
            XCTAssertNil(chord.manualLaneFraction)
            XCTAssertNil(chord.manualVisualLaneFraction)
        }
    }

    #if canImport(UIKit)
    func testSplitCommittedRhythmMeasurePreservesChordReceiptsRangesAndPageInkOnReopen() throws {
        var chart = Chart.blank(title: "Committed divider", measureCount: 2, layoutStyle: .rhythmSectionSheet)
        let measureID = chart.measures[0].id
        let laterID = chart.measures[1].id
        let cID = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("C"),
            rawInput: "C", to: measureID, atFraction: 0.2))
        let gID = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("G7"),
            rawInput: "G7", to: measureID, atFraction: 0.7))
        chart.systems[0].measures[0].chordEvents[0].duration = .half
        chart.systems[0].measures[0].chordEvents[0].tieOut = true
        chart.systems[0].measures[0].chordEvents[1].hitStyle = .accent
        chart.systems[0].measures[0].chordEvents[1].manualDisplayWidth = 53
        let archivedInk = PKDrawing(strokes: [testStroke(color: UIColor(white: 0.06, alpha: 1))]).dataRepresentation()
        chart.systems[0].measures[0].chordEvents[0].sourceInkData = archivedInk
        chart.systems[0].measures[0].chordEvents[1].sourceInkData = archivedInk
        chart.systems[0].measures[0].barlineAfter = .double
        _ = chart.setMeasureManualLayoutWidth(320, for: measureID)
        let repeatID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: measureID, endMeasureID: measureID))
        let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1,
            startMeasureID: measureID, endMeasureID: measureID))
        let originalChords = chart.measures[0].chordEvents
        let anchor = try XCTUnwrap(PersistentInkMeasureAnchor(measureID: measureID,
            frame: CGRect(x: 40, y: 80, width: 320, height: 100),
            staffFrame: CGRect(x: 40, y: 120, width: 320, height: 40)))
        chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 700, height: 1000,
            measureAnchors: [anchor])
        // These bytes are deliberately opaque to the structural operation.
        // No split path may decode, normalize, or replace the page archive.
        chart.pageHandwrittenNotationData = archivedInk

        let rightID = try XCTUnwrap(chart.splitCommittedRhythmSectionMeasure(measureID, atFraction: 0.5,
            visualChordFractions: [cID: 0.2, gID: 0.7]))
        let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
        XCTAssertEqual(reopened.measures.map(\.id), [measureID, rightID, laterID])
        XCTAssertEqual(reopened.measures.map(\.authoringState), [.committed, .committed, .committed])
        XCTAssertEqual(reopened.measures[0].chordEvents.map(\.id), [cID])
        XCTAssertEqual(reopened.measures[1].chordEvents.map(\.id), [gID])
        XCTAssertEqual(reopened.measures[1].barlineAfter, .double)
        XCTAssertEqual(reopened.measures[0].rhythmSectionSplitLayoutSource,
            reopened.measures[1].rhythmSectionSplitLayoutSource)
        XCTAssertEqual(reopened.measures[0].rhythmSectionSplitLayoutSource?.groupID, measureID)
        for original in originalChords {
            let preserved = try XCTUnwrap(reopened.measures.flatMap(\.chordEvents).first { $0.id == original.id })
            XCTAssertEqual(preserved.symbol, original.symbol)
            XCTAssertEqual(preserved.sourceInkData, original.sourceInkData)
            XCTAssertEqual(preserved.rawInput, original.rawInput)
            XCTAssertEqual(preserved.duration, original.duration)
            XCTAssertEqual(preserved.tieOut, original.tieOut)
            XCTAssertEqual(preserved.hitStyle, original.hitStyle)
            XCTAssertEqual(preserved.manualDisplayWidth, original.manualDisplayWidth)
        }
        XCTAssertEqual(reopened.measures[1].chordEvents[0].startPosition.beat, 1)
        XCTAssertEqual(reopened.roadmapObjects.first { $0.id == repeatID }?.endMeasureID, rightID)
        XCTAssertEqual(reopened.roadmapObjects.first { $0.id == endingID }?.endMeasureID, rightID)
        // The model split leaves the live archive untouched. Its stored source
        // anchors partition the same authored rectangle for future reflow.
        XCTAssertEqual(chart.pageHandwrittenNotationData, archivedInk)
        XCTAssertEqual(reopened.pageHandwrittenNotationData, archivedInk)
        let anchors = try XCTUnwrap(chart.pageHandwrittenNotationCoordinateSpace?.measureAnchors)
        XCTAssertEqual(anchors.map(\.measureID), [measureID, rightID])
        XCTAssertEqual(anchors[0].staffFrame?.rect.maxX, anchors[1].staffFrame?.rect.minX)
        XCTAssertEqual(anchors[0].frame.rect.minX, anchor.frame.rect.minX)
        XCTAssertEqual(anchors[1].frame.rect.maxX, anchor.frame.rect.maxX)
    }
    #endif

    func testSplitCommittedRhythmMapAtExistingSlotPreservesNotesAndPadsSilence() throws {
        var chart = Chart.blank(title: "Timed divider", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let id = chart.measures[0].id
        chart.systems[0].measures[0].rhythmMap = MeasureRhythmMap(values: [.quarter, .quarter, .quarter, .quarter])
        let notes = (0..<4).map { LeadSheetPitchedNoteEvent(rhythmSlotIndex: $0,
            staffPosition: LeadSheetStaffPosition(staffStep: $0)) }
        chart.systems[0].measures[0].pitchedNoteEvents = notes
        let rightID = try XCTUnwrap(chart.splitCommittedRhythmSectionMeasure(id, atFraction: 0.5))
        let left = try XCTUnwrap(chart.measure(id: id))
        let right = try XCTUnwrap(chart.measure(id: rightID))
        XCTAssertEqual(left.rhythmMap?.values, [.quarter, .quarter, .halfRest])
        XCTAssertEqual(right.rhythmMap?.values, [.quarter, .quarter, .halfRest])
        XCTAssertEqual(left.rhythmMap?.status(for: chart.defaultMeter), .exact)
        XCTAssertEqual(right.rhythmMap?.status(for: chart.defaultMeter), .exact)
        XCTAssertEqual(left.pitchedNoteEvents.map(\.id), Array(notes.prefix(2)).map(\.id))
        XCTAssertEqual(right.pitchedNoteEvents.map(\.id), Array(notes.suffix(2)).map(\.id))
        XCTAssertEqual(right.pitchedNoteEvents.map(\.rhythmSlotIndex), [0, 1])
        XCTAssertEqual(right.pitchedNoteEvents.map(\.staffPosition), Array(notes.suffix(2)).map(\.staffPosition))
    }

    func testSplitCommittedRhythmMeasureRefusesCrossSlotAndCrossBoundaryTieAtomically() throws {
        for map in [MeasureRhythmMap(values: [.whole]),
                    MeasureRhythmMap(values: [.half, .half], tieOutSlotIndices: [0])] {
            var chart = Chart.blank(title: "Unsupported divider", measureCount: 1, layoutStyle: .rhythmSectionSheet)
            chart.systems[0].measures[0].rhythmMap = map
            let original = chart
            XCTAssertNil(chart.splitCommittedRhythmSectionMeasure(chart.measures[0].id, atFraction: 0.5))
            XCTAssertEqual(chart, original)
        }
    }

    func testCommittedRhythmSplitUsesPhysicalSlotToleranceAndCompoundMeterLengths() throws {
        var chart = Chart.blank(title: "Compound divider", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        chart.defaultMeter = Meter(numerator: 6, denominator: 8)
        let id = chart.measures[0].id
        chart.systems[0].measures[0].rhythmMap = MeasureRhythmMap(values: Array(repeating: .slash, count: 6))
        let original = chart
        XCTAssertNil(chart.splitCommittedRhythmSectionMeasure(id, atFraction: 0.44, sourceWidth: 200))
        XCTAssertEqual(chart, original)
        let rightID = try XCTUnwrap(chart.splitCommittedRhythmSectionMeasure(id, atFraction: 0.47, sourceWidth: 200))
        for measureID in [id, rightID] {
            let measure = try XCTUnwrap(chart.measure(id: measureID))
            XCTAssertEqual(measure.rhythmMap?.values, [.slash, .slash, .slash, .dottedQuarterRest])
            XCTAssertEqual(measure.rhythmMap?.status(for: chart.defaultMeter), .exact)
        }
    }

    #if canImport(UIKit)
    func testCommittedRhythmSplitKeepsArticulationRestoreSourceSingleAndSixteenthAttachmentExact() throws {
        var chart = Chart.blank(title: "Articulated divider", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let id = chart.measures[0].id
        chart.systems[0].measures[0].rhythmMap = MeasureRhythmMap(values: Array(repeating: .sixteenth, count: 16))
        let archive = PKDrawing(strokes: [testStroke(color: UIColor(white: 0.06, alpha: 1))]).dataRepresentation()
        let anchor = try XCTUnwrap(PersistentInkMeasureAnchor(measureID: id,
            frame: CGRect(x: 0, y: 0, width: 320, height: 120),
            staffFrame: CGRect(x: 0, y: 60, width: 320, height: 40)))
        chart.freeInkArticulations = [FreeInkArticulation(kind: .accent, measureID: id,
            sourceInkData: archive, sourceCoordinateSpace: PersistentInkCoordinateSpace(width: 700, height: 1000,
                measureAnchors: [anchor]), attachment: .note(beat: 3, subdivision: 3))]
        let rightID = try XCTUnwrap(chart.splitCommittedRhythmSectionMeasure(id, atFraction: 0.5))
        let mark = try XCTUnwrap(chart.freeInkArticulations.first)
        XCTAssertEqual(mark.measureID, rightID)
        XCTAssertEqual(mark.attachment, .note(beat: 1, subdivision: 3))
        XCTAssertEqual(mark.sourceInkData, archive)
        XCTAssertEqual(mark.sourceCoordinateSpace?.measureAnchors?.count, 1)
        // The archived handwriting is physically on the left, independently
        // of the rendered mark's right-hand note attachment.
        XCTAssertEqual(mark.sourceCoordinateSpace?.measureAnchors?.first?.measureID, id)
    }
    #endif

    func testSplitOpenRhythmSectionMeasureCreatesCommittedBoundaryAndOpenRightMeasure() throws {
        var chart = Chart.draft(title: "Split Rhythm Lane", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Split Rhythm Lane",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1,
            clef: .bass
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        _ = chart.setMeasureManualLayoutWidth(300, for: measureID)

        let rightMeasureID = try XCTUnwrap(chart.splitOpenRhythmSectionMeasure(measureID, atFraction: 0.4))

        let leftMeasure = try XCTUnwrap(chart.measure(id: measureID))
        let rightMeasure = try XCTUnwrap(chart.measure(id: rightMeasureID))

        XCTAssertEqual(chart.measures.count, 2)
        XCTAssertEqual(leftMeasure.authoringState, .committed)
        XCTAssertEqual(rightMeasure.authoringState, .open)
        XCTAssertEqual(leftMeasure.barlineAfter, .single)
        XCTAssertEqual(leftMeasure.manualLayoutWidth, 120)
        XCTAssertEqual(rightMeasure.manualLayoutWidth, 180)
        XCTAssertTrue(leftMeasure.chordEvents.isEmpty)
        XCTAssertTrue(rightMeasure.chordEvents.isEmpty)
        XCTAssertEqual(leftMeasure.beatGridPreset, .eighthSubdivision)
        XCTAssertEqual(rightMeasure.beatGridPreset, .eighthSubdivision)
    }

    func testSplitOpenRhythmSectionMeasureRejectsCommittedMeasureAndRedistributesFreeChords() throws {
        var chart = Chart.draft(title: "Guard Rhythm Split", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Guard Rhythm Split",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 2,
            clef: .bass
        )
        let committedMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let openMeasureID = try XCTUnwrap(chart.measures.last?.id)
        XCTAssertTrue(
            chart.appendRecognizedChord(
                ChordSymbol(root: .c, accidental: .natural, quality: "", extensions: [], alterations: [], slashBass: nil),
                rawInput: "C",
                to: openMeasureID,
                atFraction: 0.2
            )
        )

        XCTAssertNil(chart.splitOpenRhythmSectionMeasure(committedMeasureID, atFraction: 0.5))
        let originalChord = try XCTUnwrap(chart.measure(id: openMeasureID)?.chordEvents.first)
        let rightMeasureID = try XCTUnwrap(chart.splitOpenRhythmSectionMeasure(openMeasureID, atFraction: 0.5))
        XCTAssertEqual(chart.measures.count, 3)
        XCTAssertEqual(chart.measure(id: openMeasureID)?.chordEvents.map(\.id), [originalChord.id])
        XCTAssertTrue(try XCTUnwrap(chart.measure(id: rightMeasureID)).chordEvents.isEmpty)
        XCTAssertEqual(chart.measure(id: openMeasureID)?.chordEvents.first?.symbol, originalChord.symbol)
        XCTAssertEqual(chart.measure(id: openMeasureID)?.chordEvents.first?.duration, originalChord.duration)
        XCTAssertEqual(chart.measure(id: openMeasureID)?.authoringState, .committed)
        XCTAssertEqual(chart.measure(id: rightMeasureID)?.authoringState, .open)
    }

    func testSplitOpenRhythmSectionMeasureRejectsAnchoredObjectsThatWouldNeedRedistribution() throws {
        let cases: [(name: String, mutate: (inout Chart, UUID, UUID) -> Void)] = [
            (
                "meter override",
                { chart, _, _ in
                    chart.systems[0].measures[0].meterOverride = Meter(numerator: 3, denominator: 4)
                }
            ),
            (
                "pitched notes",
                { chart, _, _ in
                    chart.systems[0].measures[0].pitchedNoteEvents = [
                        LeadSheetPitchedNoteEvent(
                            rhythmSlotIndex: 0,
                            staffPosition: LeadSheetStaffPosition(staffStep: 4)
                        )
                    ]
                }
            ),
            (
                "rhythm coordinate space",
                { chart, _, _ in
                    chart.systems[0].measures[0].handwrittenRhythmicNotationCoordinateSpace =
                        PersistentInkCoordinateSpace(width: 320, height: 120)
                }
            ),
            (
                "section label",
                { chart, measureID, systemID in
                    chart.sectionLabels.append(
                        SectionLabel(
                            id: UUID(),
                            text: "A",
                            type: .rehearsalMark,
                            anchorMeasureID: measureID,
                            anchorSystemID: systemID,
                            rawInput: "A"
                        )
                    )
                }
            ),
            (
                "key change",
                { chart, measureID, _ in
                    chart.keyChanges.append(KeyChange(measureID: measureID, key: .cMajor))
                }
            ),
            (
                "time signature change",
                { chart, measureID, _ in
                    chart.timeSignatureChanges.append(
                        TimeSignatureChange(
                            id: UUID(),
                            afterMeasureID: measureID,
                            meter: Meter(numerator: 3, denominator: 4)
                        )
                    )
                }
            ),
            (
                "roadmap object",
                { chart, measureID, _ in
                    chart.roadmapObjects.append(
                        RoadmapObject(
                            id: UUID(),
                            type: .segno,
                            startMeasureID: measureID,
                            endMeasureID: nil,
                            anchorSystemID: nil,
                            placement: .snappedTop,
                            displayText: nil,
                            count: nil,
                            linkedTargetID: nil,
                            rawInput: nil
                        )
                    )
                }
            ),
            (
                "freehand symbol",
                { chart, measureID, _ in
                    chart.freehandSymbols.append(
                        FreehandSymbol(
                            id: UUID(),
                            anchorMeasureID: measureID,
                            lane: .belowMeasure,
                            normalizedFrame: FreehandSymbolNormalizedFrame(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
                            drawingData: Data([0x01]),
                            zIndex: 0
                        )
                    )
                }
            )
        ]

        for testCase in cases {
            var chart = Chart.draft(title: "Guard \(testCase.name)", layoutStyle: .rhythmSectionSheet)
            chart.completeInitialSetup(
                title: "Guard \(testCase.name)",
                key: .cMajor,
                meter: Meter(numerator: 4, denominator: 4),
                staffStyle: .fiveLine,
                startingMeasureCount: 1,
                clef: .bass
            )
            let measureID = try XCTUnwrap(chart.measures.first?.id)
            let systemID = try XCTUnwrap(chart.systems.first?.id)
            testCase.mutate(&chart, measureID, systemID)

            XCTAssertNil(
                chart.splitOpenRhythmSectionMeasure(measureID, atFraction: 0.5),
                "Expected split to refuse \(testCase.name)"
            )
            XCTAssertEqual(chart.measures.count, 1)
        }
    }

    func testResolvedAuthoringMeasurePreservesValidPreferredMeasure() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let openMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        XCTAssertEqual(
            chart.resolvedAuthoringMeasureID(preferredMeasureID: firstMeasureID),
            firstMeasureID
        )
        XCTAssertNotEqual(firstMeasureID, openMeasureID)
    }

    func testResolvedAuthoringMeasureFallsBackToOpenMeasureThenLastMeasure() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let openMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        XCTAssertEqual(
            chart.resolvedAuthoringMeasureID(preferredMeasureID: UUID()),
            openMeasureID
        )

        chart.systems[0].measures[1].authoringState = .committed
        XCTAssertEqual(chart.resolvedAuthoringMeasureID(), openMeasureID)
        XCTAssertNotEqual(firstMeasureID, openMeasureID)
    }

    func testPositionOpenMeasureAfterCommittedMeasureMovesBlankOpenSlotBehindSelection() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )

        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        let trailingOpenMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        let repositionedOpenMeasureID = try XCTUnwrap(chart.positionOpenMeasure(after: firstMeasureID))

        XCTAssertEqual(repositionedOpenMeasureID, trailingOpenMeasureID)
        XCTAssertEqual(chart.measures.map(\.id), [firstMeasureID, trailingOpenMeasureID, secondMeasureID])
        XCTAssertEqual(chart.measure(id: trailingOpenMeasureID)?.authoringState, .open)
        XCTAssertEqual(chart.measure(id: secondMeasureID)?.authoringState, .committed)
    }

    func testPositionOpenMeasureKeepsNonBlankOpenMeasureInPlace() throws {
        var chart = Chart.draft(title: "New Chart")
        chart.completeInitialSetup(
            title: "Pocket Groove",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )

        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        let trailingOpenMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        chart.systems[0].measures[2].chordEvents = [demoChordEvent(root: .c)]

        let resolvedOpenMeasureID = try XCTUnwrap(chart.positionOpenMeasure(after: firstMeasureID))

        XCTAssertEqual(resolvedOpenMeasureID, trailingOpenMeasureID)
        XCTAssertEqual(chart.measures.map(\.id), [firstMeasureID, secondMeasureID, trailingOpenMeasureID])
        XCTAssertEqual(chart.measure(id: trailingOpenMeasureID)?.authoringState, .open)
        XCTAssertEqual(chart.measure(id: secondMeasureID)?.authoringState, .committed)
    }

    func testPositionOpenMeasureReanchorsAnnotationsWhenLaterMeasureShiftsSystems() throws {
        let firstSystemID = UUID()
        let secondSystemID = UUID()
        let measure1 = makeMeasure(index: 1)
        let measure2 = makeMeasure(index: 2)
        let measure3 = makeMeasure(index: 3)
        let annotatedMeasure = makeMeasure(index: 4, barlineAfter: .double)
        let laterMeasure = makeMeasure(index: 5)
        let openMeasure = makeMeasure(index: 6, authoringState: .open)

        var chart = Chart(
            id: UUID(),
            title: "Anchored Chart",
            chartType: .chordChart,
            documentKey: .cMajor,
            documentFont: .classic,
            defaultTranspositionView: .concert,
            defaultMeter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            hasCompletedInitialSetup: true,
            systems: [
                ChartSystem(
                    id: firstSystemID,
                    index: 0,
                    spacingMode: .automatic,
                    lineBreakRule: .automatic,
                    measures: [measure1, measure2, measure3, annotatedMeasure]
                ),
                ChartSystem(
                    id: secondSystemID,
                    index: 1,
                    spacingMode: .automatic,
                    lineBreakRule: .automatic,
                    measures: [laterMeasure, openMeasure]
                )
            ],
            sectionLabels: [
                SectionLabel(
                    id: UUID(),
                    text: "B",
                    type: .sectionName,
                    anchorMeasureID: annotatedMeasure.id,
                    anchorSystemID: firstSystemID,
                    rawInput: "B"
                )
            ],
            cueTexts: [],
            roadmapObjects: [
                RoadmapObject(
                    id: UUID(),
                    type: .dc,
                    startMeasureID: annotatedMeasure.id,
                    endMeasureID: nil,
                    anchorSystemID: firstSystemID,
                    placement: .floatingTop,
                    displayText: nil,
                    count: nil,
                    linkedTargetID: nil,
                    rawInput: "D.C."
                )
            ],
            stylePreset: .cleanStudio,
            createdAt: .now,
            updatedAt: .now
        )

        let repositionedOpenMeasureID = try XCTUnwrap(chart.positionOpenMeasure(after: measure1.id))

        XCTAssertEqual(repositionedOpenMeasureID, openMeasure.id)
        XCTAssertEqual(chart.measures[0].id, measure1.id)
        XCTAssertEqual(chart.measures[1].id, openMeasure.id)
        XCTAssertEqual(chart.measure(id: annotatedMeasure.id)?.index, 5)
        XCTAssertEqual(chart.sectionLabels.first?.anchorSystemID, secondSystemID)
        XCTAssertEqual(chart.roadmapObjects.first?.anchorSystemID, secondSystemID)
    }

    func testApplyMeterChangeToNextTimeSignaturePersistsIntoFutureMeasures() throws {
        var chart = Chart.draft(title: "Time Changes")
        chart.completeInitialSetup(
            title: "Time Changes",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        let changedMeasureID = try XCTUnwrap(
            chart.applyMeterChange(
                Meter(numerator: 3, denominator: 4),
                after: firstMeasureID,
                scope: .toNextTimeSignature
            )
        )
        let appendedMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        XCTAssertEqual(changedMeasureID, secondMeasureID)
        XCTAssertNil(chart.measure(id: firstMeasureID)?.meterOverride)
        XCTAssertEqual(chart.measure(id: secondMeasureID)?.meterOverride, Meter(numerator: 3, denominator: 4))
        XCTAssertEqual(chart.measure(id: appendedMeasureID)?.meterOverride, Meter(numerator: 3, denominator: 4))
    }

    func testApplyMeterChangeFixedMeasureCountRestoresSourceMeterAfterSpecifiedSpan() throws {
        var chart = Chart.draft(title: "Time Changes")
        chart.completeInitialSetup(
            title: "Time Changes",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        _ = chart.applyMeterChange(
            Meter(numerator: 3, denominator: 4),
            after: firstMeasureID,
            scope: .fixedMeasureCount(1)
        )

        XCTAssertEqual(chart.measures.count, 3)
        XCTAssertEqual(chart.measures[1].meterOverride, Meter(numerator: 3, denominator: 4))
        XCTAssertEqual(chart.measures[2].meterOverride, Meter(numerator: 3, denominator: 4))

        let revertedMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        XCTAssertNil(chart.measure(id: revertedMeasureID)?.meterOverride)
    }

    func testApplyMeterChangeToEndOfPieceOverridesLaterTimeSignatures() throws {
        var chart = Chart.draft(title: "Time Changes")
        chart.completeInitialSetup(
            title: "Time Changes",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        _ = chart.commitOpenMeasure()

        _ = chart.applyMeterChange(
            Meter(numerator: 5, denominator: 4),
            after: secondMeasureID,
            scope: .toNextTimeSignature
        )
        _ = chart.applyMeterChange(
            Meter(numerator: 3, denominator: 4),
            after: firstMeasureID,
            scope: .toEndOfPiece
        )

        XCTAssertEqual(chart.measures[1].meterOverride, Meter(numerator: 3, denominator: 4))
        XCTAssertEqual(chart.measures[2].meterOverride, Meter(numerator: 3, denominator: 4))
        XCTAssertTrue(chart.timeSignatureChanges.allSatisfy { $0.afterMeasureID == firstMeasureID })
    }

    func testApplyMeterChangeStartingAtSelectedMeasureTargetsSelectedMeasure() throws {
        var chart = Chart.draft(title: "Selected Time Change")
        chart.completeInitialSetup(
            title: "Selected Time Change",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine
        )
        let firstMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let secondMeasureID = try XCTUnwrap(chart.commitOpenMeasure())
        let thirdMeasureID = try XCTUnwrap(chart.commitOpenMeasure())

        let changedMeasureID = try XCTUnwrap(
            chart.applyMeterChange(
                Meter(numerator: 3, denominator: 4),
                startingAt: secondMeasureID,
                scope: .toNextTimeSignature
            )
        )

        XCTAssertEqual(changedMeasureID, secondMeasureID)
        XCTAssertNil(chart.measure(id: firstMeasureID)?.meterOverride)
        XCTAssertEqual(chart.measure(id: secondMeasureID)?.meterOverride, Meter(numerator: 3, denominator: 4))
        XCTAssertEqual(chart.measure(id: thirdMeasureID)?.meterOverride, Meter(numerator: 3, denominator: 4))
        XCTAssertEqual(chart.timeSignatureChanges.first?.afterMeasureID, firstMeasureID)
    }

    func testApplyMeterChangeStartingAtFirstMeasureRestoresPreviousMeterAfterFixedSpan() throws {
        var chart = Chart.blank(title: "First Measure Time", measureCount: 3, layoutStyle: .simpleChordSheet)
        let firstMeasureID = chart.measures[0].id
        let secondMeasureID = chart.measures[1].id
        let thirdMeasureID = chart.measures[2].id

        let changedMeasureID = try XCTUnwrap(
            chart.applyMeterChange(
                Meter(numerator: 3, denominator: 4),
                startingAt: firstMeasureID,
                scope: .fixedMeasureCount(1)
            )
        )

        XCTAssertEqual(changedMeasureID, firstMeasureID)
        XCTAssertEqual(chart.defaultMeter, Meter(numerator: 3, denominator: 4))
        XCTAssertNil(chart.measure(id: firstMeasureID)?.meterOverride)
        XCTAssertNil(chart.measure(id: secondMeasureID)?.meterOverride)
        XCTAssertEqual(chart.measure(id: thirdMeasureID)?.meterOverride, Meter(numerator: 4, denominator: 4))
        XCTAssertEqual(chart.timeSignatureChanges.first?.afterMeasureID, secondMeasureID)
        XCTAssertEqual(chart.timeSignatureChanges.first?.meter, Meter(numerator: 4, denominator: 4))
    }

    private func makeMeasure(
        index: Int,
        barlineAfter: BarlineType = .single,
        authoringState: MeasureAuthoringState = .committed
    ) -> Measure {
        Measure(
            id: UUID(),
            index: index,
            meterOverride: nil,
            beatGridPreset: .simple,
            barlineAfter: barlineAfter,
            chordEvents: [],
            cueTextIDs: [],
            roadmapObjectIDs: [],
            authoringState: authoringState
        )
    }

    private func demoChordEvent(root: ChordRoot) -> ChordEvent {
        ChordEvent(
            id: UUID(),
            symbol: ChordSymbol(root: root, accidental: .natural, quality: "7", extensions: [], alterations: [], slashBass: nil),
            startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 2),
            duration: .quarter,
            rhythmPlacement: .belowChord,
            tieOut: false,
            hitStyle: .none,
            rawInput: nil
        )
    }

    #if canImport(UIKit)
    private func whiteInkDrawingData() -> Data {
        PKDrawing(strokes: [
            testStroke(color: .white)
        ]).dataRepresentation()
    }

    private func assertPersistentInkDataIsDark(
        _ drawingData: Data?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let drawingData = try XCTUnwrap(drawingData, file: file, line: line)
        let drawing = try PKDrawing(data: drawingData)
        XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(drawing), file: file, line: line)
        let color = try XCTUnwrap(drawing.strokes.first?.ink.color, file: file, line: line)

        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha), file: file, line: line)
        XCTAssertEqual(red, 0.06, accuracy: 0.015, file: file, line: line)
        XCTAssertEqual(green, 0.06, accuracy: 0.015, file: file, line: line)
        XCTAssertEqual(blue, 0.06, accuracy: 0.015, file: file, line: line)
        XCTAssertGreaterThanOrEqual(alpha, 0.98, file: file, line: line)
    }

    private func testStroke(color: UIColor) -> PKStroke {
        let controlPoints = [
            CGPoint(x: 3, y: 6),
            CGPoint(x: 12, y: 16),
            CGPoint(x: 22, y: 9)
        ].enumerated().map { index, point in
            PKStrokePoint(
                location: point,
                timeOffset: TimeInterval(index) * 0.05,
                size: CGSize(width: 2, height: 2),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            )
        }

        return PKStroke(
            ink: PKInk(.pen, color: color),
            path: PKStrokePath(controlPoints: controlPoints, creationDate: Date(timeIntervalSince1970: 20))
        )
    }
    #endif
}
