import CoreGraphics
import Foundation
import XCTest
@testable import iChart

#if canImport(UIKit)
import PDFKit
import UIKit
#endif

final class AnnotationPlacementRegressionTests: XCTestCase {
    private static let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testCrowdedAnnotationsKeepClearanceThroughRowsAndPagesInBothStyles() throws {
        for style in Self.styles {
            let fixture = try Self.crowdedChart(style: style, measureCount: 30)
            let persisted = fixture.chart
            let measureIDs = persisted.measures.map(\.id)
            let original = layout(persisted)
            XCTAssertGreaterThan(original.pages.count, 1)
            try assertCrowdedAnnotations(fixture, in: original)

            var reflowed = persisted
            XCTAssertTrue(reflowed.insertSystemBreak(before: measureIDs[1]))
            let afterReflow = layout(reflowed, width: 640)
            XCTAssertEqual(reflowed.measures.map(\.id), measureIDs)
            XCTAssertEqual(reflowed.cueTexts, persisted.cueTexts)
            for originalObject in persisted.roadmapObjects {
                let object = try XCTUnwrap(reflowed.roadmapObject(id: originalObject.id))
                XCTAssertEqual(object.startMeasureID, originalObject.startMeasureID)
                XCTAssertEqual(object.endMeasureID, originalObject.endMeasureID)
            }
            let firstRow = try XCTUnwrap(afterReflow.systems.first)
            XCTAssertFalse(firstRow.measures.contains { $0.sourceMeasureID == measureIDs[1] })
            try assertCrowdedAnnotations(fixture, in: afterReflow, chart: reflowed)
            XCTAssertEqual(fixture.chart, persisted)
        }
    }

    func testManualMovesSurviveReopeningAndResetToDefaultWithoutMovingAnchors() throws {
        for style in Self.styles {
            var chart = Chart.blank(title: "Movable annotations", measureCount: 4, layoutStyle: style)
            let ids = chart.measures.map(\.id)
            let cueID = try XCTUnwrap(chart.addCueText("Softer here", anchorMeasureID: ids[0], position: .below))
            XCTAssertTrue(chart.moveCueText(cueID, to: ids[0], atFraction: 0.25))
            let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: ids[1]))
            let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[2], endMeasureID: ids[3],
                displayText: "First time", endStyle: .open))
            let endingIndex = try XCTUnwrap(chart.roadmapObjects.firstIndex { $0.id == endingID })
            let sourceInk = Data([0x01, 0x02, 0x03])
            chart.roadmapObjects[endingIndex].sourceInkData = sourceInk
            let before = try annotationOffsets(in: layout(chart), ids: (cueID, markerID, endingID), anchors: ids)

            XCTAssertTrue(chart.setCueTextVerticalOffset(cueID, to: 28))
            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(markerID, to: -28))
            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(endingID, to: -28))
            let data = try ChartPersistenceCoders.encoder.encode(chart)
            var reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: data)
            XCTAssertEqual(reopened.measures.map(\.id), ids)
            let cue = try XCTUnwrap(reopened.cueTexts.first { $0.id == cueID })
            XCTAssertEqual(cue.anchorMeasureID, ids[0])
            XCTAssertEqual(cue.beatFraction, 0.25)
            XCTAssertEqual(cue.position, .below)
            XCTAssertEqual(cue.verticalOffset, 28)
            let marker = try XCTUnwrap(reopened.roadmapObject(id: markerID))
            XCTAssertEqual(marker.startMeasureID, ids[1])
            XCTAssertEqual(marker.verticalOffset, -28)
            let ending = try XCTUnwrap(reopened.roadmapObject(id: endingID))
            XCTAssertEqual(ending.startMeasureID, ids[2])
            XCTAssertEqual(ending.endMeasureID, ids[3])
            XCTAssertEqual(ending.endingEndStyle, .open)
            XCTAssertEqual(ending.displayText, "First time")
            XCTAssertEqual(ending.sourceInkData, sourceInk)
            XCTAssertEqual(ending.verticalOffset, -28)

            let after = try annotationOffsets(in: layout(reopened), ids: (cueID, markerID, endingID), anchors: ids)
            XCTAssertGreaterThan(after.cue, before.cue + 1)
            XCTAssertLessThan(after.marker, before.marker - 1)
            XCTAssertLessThan(after.ending, before.ending - 1)

            XCTAssertTrue(reopened.setCueTextVerticalOffset(cueID, to: 0))
            XCTAssertTrue(reopened.setRoadmapAnnotationVerticalOffset(markerID, to: 0))
            XCTAssertTrue(reopened.setRoadmapAnnotationVerticalOffset(endingID, to: 0))
            XCTAssertNil(reopened.roadmapObject(id: markerID)?.verticalOffset)
            XCTAssertNil(reopened.roadmapObject(id: endingID)?.verticalOffset)
            let reset = try annotationOffsets(in: layout(reopened), ids: (cueID, markerID, endingID), anchors: ids)
            XCTAssertEqual(reset.cue, before.cue, accuracy: 0.001)
            XCTAssertEqual(reset.marker, before.marker, accuracy: 0.001)
            XCTAssertEqual(reset.ending, before.ending, accuracy: 0.001)
        }
    }

    func testManualOffsetsUseExistingInterSystemSpaceInBothStyles() throws {
        for style in Self.styles {
            var chart = chartWithThreeSystems(style: style, density: .close)
            let ids = chart.measures.map(\.id)
            let cueID = try XCTUnwrap(chart.addCueText("Hold back", anchorMeasureID: ids[2], position: .below))
            let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: ids[2]))
            let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[4], endMeasureID: ids[5]))
            let before = layout(chart)
            let cue = try cueFrame(cueID, in: before)
            let marker = try markerLayout(markerID, in: before).frame
            let ending = try endingFrame(endingID, in: before)

            XCTAssertTrue(chart.setCueTextVerticalOffset(cueID, to: 6))
            let afterCueMove = layout(chart)
            let cueTravel = try cueFrame(cueID, in: afterCueMove).minY - cue.minY
            XCTAssertGreaterThanOrEqual(cueTravel, -0.001, "\(style) legacy cue offset stays in its available space")
            XCTAssertLessThanOrEqual(cueTravel, 6.001, "\(style) legacy cue offset does not create row clearance")
            assertSameGeometry(afterCueMove, before, context: "\(style) cue")
            XCTAssertTrue(chart.setCueTextVerticalOffset(cueID, to: 0))

            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(markerID, to: -6))
            let afterMarkerMove = layout(chart)
            XCTAssertEqual(try markerLayout(markerID, in: afterMarkerMove).frame, marker.offsetBy(dx: 0, dy: -6), "\(style) form")
            assertSameGeometry(afterMarkerMove, before, context: "\(style) form")
            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(markerID, to: 0))

            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(endingID, to: -6))
            let afterEndingMove = layout(chart)
            XCTAssertEqual(try endingFrame(endingID, in: afterEndingMove), ending.offsetBy(dx: 0, dy: -6), "\(style) ending")
            assertSameGeometry(afterEndingMove, before, context: "\(style) ending")
            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(endingID, to: 0))

            let reset = layout(chart)
            assertSameGeometry(reset, before, context: "\(style) Reset Position")
            XCTAssertEqual(try cueFrame(cueID, in: reset), cue)
            XCTAssertEqual(try markerLayout(markerID, in: reset).frame, marker)
            XCTAssertEqual(try endingFrame(endingID, in: reset), ending)
        }
    }

    func testManualFormOffsetKeepsAdjacentSystemsFixedEvenWhenMovedIntoTheirSpaceInBothStyles() throws {
        for style in Self.styles {
            var chart = chartWithThreeSystems(style: style, density: .dense)
            let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: chart.measures[2].id))
            let before = layout(chart)
            let previousContent = before.systems[0].spacingContentBounds(for: chart)
            let marker = try markerLayout(markerID, in: before)
            let markerLabel = LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: marker)
            let offset = CueText.minimumVerticalOffset
            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(markerID, to: offset))
            let moved = layout(chart)
            let label = LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: try markerLayout(markerID, in: moved))

            assertSameGeometry(moved, before, context: "\(style) deliberately moved form marker")
            XCTAssertEqual(label.minY, markerLabel.minY + CGFloat(offset), accuracy: 0.001,
                "\(style) the visual move must not be converted into system clearance")
            XCTAssertLessThan(label.minY, previousContent.maxY,
                "\(style) deliberately entering earlier content must leave the staff geometry fixed")
        }
    }

    func testMovingCueVerticallyKeepsCrowdedStavesAndAnnotationsFixedInBothStyles() throws {
        for style in Self.styles {
            for density in StaffSystemDensity.allCases {
                var chart = chartWithThreeSystems(style: style, density: density)
                let ids = chart.measures.map(\.id)
                if style == .rhythmSectionSheet {
                    for id in ids {
                        XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: id))
                    }
                }
                for id in ids {
                    _ = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("Cmaj7"),
                        rawInput: "Cmaj7", to: id, atFraction: 0))
                }
                let lowerCue = try XCTUnwrap(chart.addCueText("Hold the note\nThen release",
                    anchorMeasureID: ids[2], position: .below, atFraction: 0.25))
                let upperCue = try XCTUnwrap(chart.addCueText("Horn cue", anchorMeasureID: ids[4],
                    position: .above, atFraction: 0.25))
                let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[4], endMeasureID: ids[5]))
                let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: ids[2]))
                XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(markerID, to: -8))
                let before = layout(chart)
                let original = chart
                let context = "\(style) \(density)"
                for cueID in [lowerCue, upperCue] {
                    let originalFrame = try cueFrame(cueID, in: before)
                    for offset: Double in [-8, 8] {
                        var nudged = chart
                        XCTAssertTrue(nudged.setCueTextVerticalOffset(cueID, to: offset))
                        let nudge = layout(nudged)
                        let travel = try cueFrame(cueID, in: nudge).minY - originalFrame.minY
                        XCTAssertGreaterThanOrEqual(travel * (offset < 0 ? -1 : 1), -0.001, context)
                        XCTAssertLessThanOrEqual(abs(travel), abs(offset) + 0.001, context)
                        assertSameGeometry(nudge, before, context: context)
                    }
                }

                XCTAssertTrue(chart.setCueTextVerticalOffset(lowerCue, to: CueText.maximumVerticalOffset))
                XCTAssertTrue(chart.setCueTextVerticalOffset(upperCue, to: CueText.minimumVerticalOffset))
                let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                    from: ChartPersistenceCoders.encoder.encode(chart))
                let after = layout(reopened)
                assertSameGeometry(after, before, context: context)
                XCTAssertEqual(after.systems.map(\.staffLineYPositions), before.systems.map(\.staffLineYPositions), context)
                XCTAssertEqual(after.systems.flatMap(\.measures).flatMap(\.chordLayouts),
                    before.systems.flatMap(\.measures).flatMap(\.chordLayouts), context)
                XCTAssertEqual(after.systems.flatMap(\.measures).flatMap(\.noteLayouts).map {
                    $0.paintedBounds(for: reopened)
                }, before.systems.flatMap(\.measures).flatMap(\.noteLayouts).map {
                    $0.paintedBounds(for: original)
                }, context)
                XCTAssertEqual(try markerLayout(markerID, in: after), try markerLayout(markerID, in: before), context)
                XCTAssertEqual(try endingFrame(endingID, in: after), try endingFrame(endingID, in: before), context)
                XCTAssertEqual(reopened.systems, original.systems, context)
                XCTAssertEqual(reopened.roadmapObjects, original.roadmapObjects, context)
                let lower = try cueFrame(lowerCue, in: after)
                let upper = try cueFrame(upperCue, in: after)
                XCTAssertFalse(lower.intersects(upper), context)
                let lowerBaseline = try cueFrame(lowerCue, in: before)
                let upperBaseline = try cueFrame(upperCue, in: before)
                XCTAssertGreaterThanOrEqual(lower.minY + 0.001, lowerBaseline.minY, context)
                XCTAssertLessThanOrEqual(upper.minY, upperBaseline.minY + 0.001, context)

                XCTAssertTrue(chart.setCueTextVerticalOffset(lowerCue, to: 0))
                XCTAssertTrue(chart.setCueTextVerticalOffset(upperCue, to: 0))
                let reset = layout(chart)
                assertSameGeometry(reset, before, context: context)
                XCTAssertEqual(try cueFrame(lowerCue, in: reset), lowerBaseline, context)
                XCTAssertEqual(try cueFrame(upperCue, in: reset), upperBaseline, context)
            }
        }
    }

    func testVerticalMoveCannotPushAnExistingSystemToAnotherPage() throws {
        for style in Self.styles {
            var fixture = try Self.crowdedChart(style: style, measureCount: 30)
            let unmodified = layout(fixture.chart)
            let firstPage = try XCTUnwrap(unmodified.pages.first)
            let lastSystemID = try XCTUnwrap(firstPage.systemIDs.last)
            let measureID = try XCTUnwrap(unmodified.systems.first { $0.id == lastSystemID }?
                .measures.last?.sourceMeasureID)
            let cueID = try XCTUnwrap(fixture.chart.addCueText("Quietly\nWait for the downbeat",
                anchorMeasureID: measureID, position: .below, emphasis: .strong))
            let before = layout(fixture.chart)
            let owner = try XCTUnwrap(before.systems.first { system in
                system.measures.contains { $0.sourceMeasureID == measureID }
            })
            let paper = try XCTUnwrap(before.pages.first { $0.systemIDs.contains(owner.id) })
            XCTAssertGreaterThan(before.pages.count, 1)
            let baseline = try cueFrame(cueID, in: before)

            let requested = CueText.maximumVerticalOffset
            let preview = try XCTUnwrap(LeadSheetPageLayoutEngine.cueTextMovePreview(chart: fixture.chart,
                sourcePageLayout: before, cueID: cueID, targetMeasureID: measureID,
                fraction: nil, verticalOffset: requested))
            XCTAssertTrue(fixture.chart.setCueTextVerticalOffset(cueID, to: requested))
            let after = layout(fixture.chart)
            assertSameGeometry(after, before, context: "\(style) page-end movement")
            let actual = try cueFrame(cueID, in: after)
            XCTAssertEqual(actual, preview.frame)
            XCTAssertTrue(paper.frame.contains(actual))
            XCTAssertGreaterThanOrEqual(actual.minY + 0.001, baseline.minY)
            try assertCrowdedAnnotations(fixture, in: after)
        }
    }

    private func chartWithThreeSystems(style: ChartLayoutStyle, density: StaffSystemDensity) -> Chart {
        var chart = Chart.blank(title: "Annotations between systems", measureCount: 6, layoutStyle: style)
        chart.staffSystemDensity = density
        let ids = chart.measures.map(\.id)
        XCTAssertTrue(chart.insertSystemBreak(before: ids[2]))
        XCTAssertTrue(chart.insertSystemBreak(before: ids[4]))
        XCTAssertEqual(layout(chart).systems.count, 3)
        return chart
    }

    private func cueFrame(_ cueID: UUID, in layout: LeadSheetPageLayout) throws -> CGRect {
        try XCTUnwrap(layout.systems.flatMap(\.measures).flatMap(\.cueTextLayouts).first { $0.id == cueID }).frame
    }

    private func endingFrame(_ endingID: UUID, in layout: LeadSheetPageLayout) throws -> CGRect {
        try XCTUnwrap(layout.systems.flatMap(\.endingLayouts).first { $0.roadmapObjectID == endingID }).frame
    }

    private func markerLayout(_ markerID: UUID, in layout: LeadSheetPageLayout) throws -> LeadSheetRoadmapMarkerLayout {
        try XCTUnwrap(layout.systems.flatMap(\.roadmapMarkerLayouts).first { $0.roadmapObjectID == markerID })
    }

    private func pageMeasureIDs(_ layout: LeadSheetPageLayout) -> [[UUID]] {
        layout.pages.map { page in
            layout.systems.filter { page.systemIDs.contains($0.id) }.flatMap(\.measures).compactMap(\.sourceMeasureID)
        }
    }

    private func assertSameGeometry(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout, context: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(pageMeasureIDs(actual), pageMeasureIDs(expected), context, file: file, line: line)
        XCTAssertEqual(actual.pages.map(\.frame), expected.pages.map(\.frame), context, file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), context, file: file, line: line)
        XCTAssertEqual(actual.systems.flatMap(\.measures).map(\.staffFrame),
            expected.systems.flatMap(\.measures).map(\.staffFrame), context, file: file, line: line)
    }

    private func annotationOffsets(in layout: LeadSheetPageLayout,
        ids: (cue: UUID, marker: UUID, ending: UUID), anchors: [UUID]
    ) throws -> (cue: CGFloat, marker: CGFloat, ending: CGFloat) {
        let measures = layout.systems.flatMap(\.measures)
        let cueMeasure = try XCTUnwrap(measures.first { $0.sourceMeasureID == anchors[0] })
        let markerMeasure = try XCTUnwrap(measures.first { $0.sourceMeasureID == anchors[1] })
        let endingMeasure = try XCTUnwrap(measures.first { $0.sourceMeasureID == anchors[2] })
        let cue = try XCTUnwrap(cueMeasure.cueTextLayouts.first { $0.id == ids.cue })
        let marker = try XCTUnwrap(layout.systems.flatMap(\.roadmapMarkerLayouts).first { $0.roadmapObjectID == ids.marker })
        let ending = try XCTUnwrap(layout.systems.flatMap(\.endingLayouts).first { $0.roadmapObjectID == ids.ending && $0.showsText })
        return (cue.frame.minY - cueMeasure.staffFrame.minY,
            marker.frame.minY - markerMeasure.staffFrame.minY,
            ending.frame.minY - endingMeasure.staffFrame.minY)
    }

    #if canImport(UIKit)
    @MainActor
    func testExportUsesResolvedAnnotationPositionsInBothStyles() async throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = PDFChartExporter(exportDirectory: directory)
        for style in Self.styles {
            var fixture = try Self.crowdedChart(style: style)
            XCTAssertTrue(fixture.chart.setRoadmapAnnotationVerticalOffset(fixture.markerID, to: -20))
            XCTAssertTrue(fixture.chart.setCueTextVerticalOffset(fixture.cueID, to: CueText.minimumVerticalOffset))
            let pageLayout = layout(fixture.chart, width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth)
            try assertCrowdedAnnotations(fixture, in: pageLayout)
            let system = try XCTUnwrap(pageLayout.systems.first)
            let paper = try XCTUnwrap(pageLayout.pages.first { $0.systemIDs.contains(system.id) })
            let cue = try XCTUnwrap(system.measures.flatMap(\.cueTextLayouts).first { $0.id == fixture.cueID })
            let ending = try XCTUnwrap(system.endingLayouts.first { $0.roadmapObjectID == fixture.endingID })
            let marker = try XCTUnwrap(system.roadmapMarkerLayouts.first { $0.roadmapObjectID == fixture.markerID })
            let file = try await exporter.exportPDF(for: fixture.chart)
            let proof = XCTAttachment(data: try Data(contentsOf: file.url), uniformTypeIdentifier: "com.adobe.pdf")
            proof.name = "Annotation-clearance-\(style.rawValue).pdf"
            proof.lifetime = .keepAlways
            add(proof)
            let pdf = try XCTUnwrap(PDFDocument(url: file.url))
            XCTAssertEqual(pdf.pageCount, pageLayout.pages.count)
            let page = try XCTUnwrap(pdf.page(at: paper.index))
            let text = try XCTUnwrap(page.string) as NSString
            for (label, rect) in [
                ("Muted attack", cue.frame),
                ("Build to chorus", cue.frame),
                ("First pass", ending.labelFrame)
            ] {
                let range = text.range(of: label, options: .caseInsensitive)
                guard range.location != NSNotFound else {
                    XCTFail("\(style) PDF omitted \(label)")
                    continue
                }
                let selection = try XCTUnwrap(page.selection(for: range))
                let ink = selection.bounds(for: page)
                let expected = CGRect(x: rect.minX - paper.frame.minX, y: paper.frame.maxY - rect.maxY,
                    width: rect.width, height: rect.height)
                XCTAssertFalse(ink.isEmpty)
                XCTAssertTrue(expected.insetBy(dx: -2, dy: -2).contains(ink),
                    "\(style) PDF \(label) painted \(ink) outside resolved frame \(expected)")
            }

            let markerLabel = LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: marker)
            let markerRange = text.range(of: "FINE AT CUE", options: .caseInsensitive)
            XCTAssertNotEqual(markerRange.location, NSNotFound, "The exported form label must retain its complete text")
            if markerRange.location != NSNotFound {
                let pdfBounds = try XCTUnwrap(page.selection(for: markerRange)).bounds(for: page)
                let expected = CGRect(x: markerLabel.minX - paper.frame.minX,
                    y: paper.frame.maxY - markerLabel.maxY, width: markerLabel.width, height: markerLabel.height)
                XCTAssertFalse(pdfBounds.isEmpty)
                XCTAssertEqual(pdfBounds.midX, expected.midX, accuracy: 2,
                    "The exported form label must remain centered at its resolved position")
                XCTAssertTrue(pdfBounds.intersects(expected))
            }
            // PDFSelection includes this font's unpainted em box above the
            // glyphs. Keep strict glyph containment using the actual shared
            // renderer, alongside the actual-PDF position/music-paint test.
            try assertFormMarkerPaintFits(marker, chart: fixture.chart)
        }
    }

    @MainActor
    private func assertFormMarkerPaintFits(_ marker: LeadSheetRoadmapMarkerLayout, chart: Chart) throws {
        let label = LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: marker)
        let padding: CGFloat = 12
        let sample = label.insetBy(dx: -padding, dy: -padding)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: sample.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: sample.size))
            context.cgContext.translateBy(x: -sample.minX, y: -sample.minY)
            LeadSheetNotationRenderer(chart: chart).drawRoadmapMarker(marker)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "\(chart.layoutStyle.rawValue) - isolated form glyph containment"
        attachment.lifetime = .keepAlways
        add(attachment)
        let pixels = try XCTUnwrap(image.cgImage)
        var rgba = [UInt8](repeating: 0, count: pixels.width * pixels.height * 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress,
                width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                bytesPerRow: pixels.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(pixels, in: CGRect(x: 0, y: 0,
                width: CGFloat(pixels.width), height: CGFloat(pixels.height)))
        }
        var painted = CGRect.null
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let index = (y * pixels.width + x) * 4
                if rgba[index] < 130 && rgba[index + 1] < 130 && rgba[index + 2] < 130 && rgba[index + 3] > 200 {
                    painted = painted.union(CGRect(x: CGFloat(x) / format.scale, y: CGFloat(y) / format.scale,
                        width: 1 / format.scale, height: 1 / format.scale))
                }
            }
        }
        XCTAssertFalse(painted.isNull, "The actual form marker must paint visible glyphs")
        let localLabel = CGRect(x: padding, y: padding, width: label.width, height: label.height)
        XCTAssertTrue(localLabel.insetBy(dx: -1, dy: -1).contains(painted),
            "Actual form glyphs \(painted) must fit the resolved label \(localLabel)")
    }
    #endif

    private func assertCrowdedAnnotations(_ fixture: Fixture, in layout: LeadSheetPageLayout, chart: Chart? = nil,
        file: StaticString = #filePath, line: UInt = #line) throws {
        let displayedChart = chart ?? fixture.chart
        var musicalChart = displayedChart
        musicalChart.cueTexts = []
        musicalChart.roadmapObjects.removeAll { $0.type.isPointMarker }
        let musicalLayout = self.layout(musicalChart, width: layout.pageBounds.width)
        assertSameGeometry(layout, musicalLayout, context: "Decorative annotations cannot move musical rows",
            file: file, line: line)
        let occurrences = layout.systems.flatMap { system in
            system.endingLayouts.filter { $0.roadmapObjectID == fixture.continuingEndingID }
        }
        XCTAssertGreaterThan(occurrences.count, 1, file: file, line: line)
        XCTAssertEqual(occurrences.filter(\.showsText).count, 1, file: file, line: line)
        XCTAssertEqual(occurrences.filter(\.showsLeadingHook).count, 1, file: file, line: line)
        XCTAssertEqual(occurrences.filter(\.showsTrailingHook).count, 1, file: file, line: line)
        XCTAssertTrue(occurrences.last?.showsTrailingHook == true, file: file, line: line)

        for page in layout.pages {
            let systems = layout.systems.filter { page.systemIDs.contains($0.id) }
            for system in systems {
                let boxes = annotationBoxes(system, chart: displayedChart)
                for (index, box) in boxes.enumerated() {
                    XCTAssertTrue(page.frame.insetBy(dx: -0.01, dy: -0.01).contains(box.frame),
                        "\(fixture.chart.layoutStyle) \(box.label) extends outside page \(page.index)", file: file, line: line)
                    for other in boxes.dropFirst(index + 1) {
                        // Explicit moves and a paper-edge clamp can exhaust
                        // the available blank space. Those artifacts remain
                        // visible and movable without creating staff clearance.
                        if box.allowsVisualOverlap || other.allowsVisualOverlap { continue }
                        let overlap = box.frame.intersection(other.frame)
                        XCTAssertTrue(overlap.isNull || overlap.width < 0.01 || overlap.height < 0.01,
                            "\(fixture.chart.layoutStyle) row \(system.index): \(box.label) and \(other.label) overlap by \(overlap)",
                            file: file, line: line)
                    }
                }
            }
        }
    }

    private func annotationBoxes(_ system: LeadSheetSystemLayout, chart: Chart)
        -> [(label: String, frame: CGRect, allowsVisualOverlap: Bool)] {
        let cues = system.measures.flatMap(\.cueTextLayouts).map { layout in
            let model = chart.cueText(id: layout.id)
            let authoredOffset = model?.manualVerticalOffset ?? model?.verticalOffset ?? 0
            return ("cue \(layout.text)", layout.frame,
                model?.manualVerticalOffset != nil || authoredOffset != 0
                    || abs(layout.verticalOffsetFromDefault - CGFloat(authoredOffset)) > 0.001)
        }
        let endings = system.endingLayouts.map { layout in
            let authoredOffset = chart.roadmapObject(id: layout.roadmapObjectID)?.resolvedVerticalOffset ?? 0
            return ("ending \(layout.text)", layout.occupiedFrame,
                authoredOffset != 0 || abs(layout.verticalOffsetFromDefault - CGFloat(authoredOffset)) > 0.001)
        }
        let markers = system.roadmapMarkerLayouts.map {
            ("form \($0.text)", LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: $0),
                (chart.roadmapObject(id: $0.roadmapObjectID)?.resolvedVerticalOffset ?? 0) != 0
                    || abs($0.verticalOffsetFromDefault) > 0.001)
        }
        return cues + endings + markers
    }

    private func layout(_ chart: Chart, width: CGFloat = 932) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: width, height: 1_100))
    }

    private struct Fixture {
        var chart: Chart
        let cueID: UUID
        let endingID: UUID
        let markerID: UUID
        let continuingEndingID: UUID
    }

    private static func crowdedChart(style: ChartLayoutStyle, measureCount: Int = 6) throws -> Fixture {
        var chart = Chart.blank(title: "Overlapping chart annotations", measureCount: measureCount, layoutStyle: style)
        chart.engravingPreset = .balanced
        chart.staffSystemDensity = .dense
        let measures = chart.measures
        chart.systems = stride(from: 0, to: measures.count, by: 3).enumerated().map { index, start in
            ChartSystem(id: UUID(), index: index, spacingMode: .automatic, lineBreakRule: .forced,
                measures: Array(measures[start..<min(start + 3, measures.count)]))
        }
        for id in measures.map(\.id) {
            chart.setMeasureManualLayoutWidth(144, for: id)
        }
        let anchor = measures[0].id
        let cue = try XCTUnwrap(chart.addCueText("Muted attack\nBuild to chorus", anchorMeasureID: anchor, position: .above))
        let ending = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: anchor, endMeasureID: anchor,
            displayText: "First pass only", endStyle: .open))
        let marker = try XCTUnwrap(chart.addPointRoadmapMarker(.fine, anchorMeasureID: anchor, displayText: "Fine at cue"))
        _ = try XCTUnwrap(chart.addPointRoadmapMarker(.dcAlFine, anchorMeasureID: anchor))
        _ = try XCTUnwrap(chart.addCueText("Wait for the count", anchorMeasureID: anchor, position: .below))
        let continuing = try XCTUnwrap(chart.addEndingSpan(.ending2, startMeasureID: anchor,
            endMeasureID: try XCTUnwrap(measures.last?.id), displayText: "Second pass", endStyle: .closed))
        for index in stride(from: 3, to: measures.count, by: 3) {
            _ = try XCTUnwrap(chart.addCueText("Listen for the downbeat", anchorMeasureID: measures[index].id, position: .above))
            _ = try XCTUnwrap(chart.addPointRoadmapMarker(.dc, anchorMeasureID: measures[index].id))
        }
        return Fixture(chart: chart, cueID: cue, endingID: ending, markerID: marker, continuingEndingID: continuing)
    }
}
