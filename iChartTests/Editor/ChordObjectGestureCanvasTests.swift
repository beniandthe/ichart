#if canImport(UIKit)
import UIKit
import PencilKit
import XCTest
@testable import iChart

@MainActor
final class ChordObjectGestureCanvasTests: XCTestCase {
    func testCanvasEdgeWidthControlMatchesVisibleRoutingInBothStyles() throws {
        for style in [ChartLayoutStyle.rhythmSectionSheet, .simpleChordSheet] {
            for edge in [ActiveChordResizeDrag.Edge.leading, .trailing] {
                let authored = try chart(style: style, text: "Db7(b9)")
                var event = authored.measures[0].chordEvents[0]
                var original = Chart.blank(title: "Canvas edge controls", measureCount: 4, layoutStyle: style)
                for systemIndex in original.systems.indices {
                    for measureIndex in original.systems[systemIndex].measures.indices {
                        original.systems[systemIndex].measures[measureIndex].authoringState = .committed
                    }
                }
                event.manualDisplayWidth = 60
                event.manualLaneFraction = 0.55
                event.manualVisualLaneFraction = 0.55
                let lastMeasureIndex = original.systems[0].measures.count - 1
                XCTAssertGreaterThan(lastMeasureIndex, 0)
                original.systems[0].measures[lastMeasureIndex].chordEvents = [event]
                let neighbor = try chart(style: style, text: "C7").measures[0].chordEvents[0]
                original.systems[0].measures[0].chordEvents = [neighbor]
                let pageInk = try XCTUnwrap(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(sourceArchive()))
                XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(try PKDrawing(data: pageInk)))
                original.pageHandwrittenNotationData = pageInk
                let host = mount(original)
                defer { host.close() }
                host.canvas.selectedChordID = event.id
                let glyph = try chordLayout(id: event.id, in: host.canvas)
                let page = LeadSheetPageLayoutEngine.pageLayout(for: host.canvas.chart,
                    pageSize: host.canvas.bounds.size)
                let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: glyph, in: page)
                let owner = try XCTUnwrap(page.systems.first {
                    $0.measures.contains { $0.chordLayouts.contains { $0.id == event.id } }
                })
                let box = LeadSheetChordEditOverlayGeometry.editFrame(for: glyph)
                let paper = page.paperFrame(for: owner)
                XCTAssertTrue(paper.contains(box), "The selected chord must actually be visible on the paper")
                XCTAssertLessThan(paper.maxX - box.maxX, 120,
                    "This fixture exercises a visible chord near the right paper edge")
                for (grip, expectedX) in [(controls.leadingResize, box.minX), (controls.trailingResize, box.maxX)] {
                    XCTAssertEqual(grip.midX, expectedX, accuracy: 0.001)
                    XCTAssertEqual(grip.midY, box.midY, accuracy: 0.001)
                    XCTAssertEqual(grip.width, min(8, box.width / 3), accuracy: 0.001)
                    XCTAssertEqual(grip.height, 18, accuracy: 0.001)
                }
                let grip = edge == .leading ? controls.leadingResize : controls.trailingResize
                let start = CGPoint(x: grip.midX, y: grip.midY)
                let context = RenderedEditContext(pageLayout: page, layoutStyle: style,
                    selection: .init(selectedObjectID: .chord(event.id)), allowsUnselectedChordMove: true)
                let target = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
                    .dragTarget(at: start, in: context)
                XCTAssertEqual(target?.objectID, .chord(event.id))
                XCTAssertEqual(target?.action, edge == .leading ? .resizeLeading : .resizeTrailing)
                let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: host.canvas.bounds).image { _ in
                    host.canvas.drawHierarchy(in: host.canvas.bounds, afterScreenUpdates: true)
                })
                attachment.name = "chord-edge-attached-controls-\(style)-\(edge)"
                attachment.lifetime = .keepAlways
                add(attachment)
                var writes = 0
                host.canvas.onChartChanged = { _ in writes += 1 }
                XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
                let pan = ChordMovePanFixture(point: start,
                    translation: .zero, state: .began, coordinateView: host.canvas)
                host.canvas.handleRenderedObjectMovePan(pan)
                let movement: CGFloat = edge == .leading ? 10 : -10
                pan.point.x += movement
                pan.movement.x = movement
                pan.simulatedState = .changed
                host.canvas.handleRenderedObjectMovePan(pan)
                XCTAssertEqual(writes, 0)
                pan.simulatedState = .ended
                host.canvas.handleRenderedObjectMovePan(pan)
                let resized = try XCTUnwrap(host.canvas.chart.chordEvent(id: event.id))
                XCTAssertNotEqual(resized.manualHorizontalScale, event.manualHorizontalScale)
                XCTAssertEqual(resized.sourceInkData, event.sourceInkData)
                XCTAssertEqual(resized.symbol, event.symbol)
                XCTAssertEqual(resized.rawInput, event.rawInput)
                XCTAssertEqual(host.canvas.chart.chordEvent(id: neighbor.id), neighbor)
                XCTAssertEqual(host.canvas.chart.pageHandwrittenNotationData, original.pageHandwrittenNotationData)
                XCTAssertEqual(host.canvas.chart.measures.map(\.id), original.measures.map(\.id))
                XCTAssertEqual(writes, 1)
                let persisted = host.canvas.chart
                let encodedBefore = try ChartPersistenceCoders.encoder.encode(persisted)
                let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: encodedBefore)
                let encodedAfter = try ChartPersistenceCoders.encoder.encode(reopened)
                let diagnosticContext = "style=\(style), edge=\(edge)"
                func dateDetails(_ name: String, _ before: Date, _ after: Date) -> String {
                    let lhs = before.timeIntervalSinceReferenceDate
                    let rhs = after.timeIntervalSinceReferenceDate
                    return "\(name): DateEqual=\(before == after), intervalEqual=\(lhs == rhs), before=\(String(format: "%.17g", lhs)) [0x\(String(lhs.bitPattern, radix: 16))], after=\(String(format: "%.17g", rhs)) [0x\(String(rhs.bitPattern, radix: 16))], delta=\(String(format: "%.17g", rhs - lhs))"
                }
                let beforeLayout = LeadSheetPageLayoutEngine.pageLayout(for: persisted, pageSize: host.canvas.bounds.size)
                let afterLayout = LeadSheetPageLayoutEngine.pageLayout(for: reopened, pageSize: host.canvas.bounds.size)
                let diagnostic = [
                    diagnosticContext,
                    dateDetails("createdAt", persisted.createdAt, reopened.createdAt),
                    dateDetails("updatedAt", persisted.updatedAt, reopened.updatedAt),
                    "encodedJSONEqual=\(encodedBefore == encodedAfter), beforeBytes=\(encodedBefore.count), afterBytes=\(encodedAfter.count)",
                    "systemsEqual=\(persisted.systems == reopened.systems)",
                    "chordSourceBytesEqual=\(persisted.measures.flatMap(\.chordEvents).map(\.sourceInkData) == reopened.measures.flatMap(\.chordEvents).map(\.sourceInkData))",
                    "pageInkBytesEqual=\(persisted.pageHandwrittenNotationData == reopened.pageHandwrittenNotationData)",
                    "pageInkSpaceEqual=\(persisted.pageHandwrittenNotationCoordinateSpace == reopened.pageHandwrittenNotationCoordinateSpace)",
                    "layoutFramesEqual=\(beforeLayout.pageBounds == afterLayout.pageBounds && beforeLayout.paperFrames == afterLayout.paperFrames && beforeLayout.systems.map(\.frame) == afterLayout.systems.map(\.frame))"
                ].joined(separator: "\n")
                if reopened != persisted {
                    let ledger = XCTAttachment(string: diagnostic)
                    ledger.name = "Synthetic roundtrip diagnostics \(diagnosticContext)"
                    ledger.lifetime = .keepAlways
                    add(ledger)
                    for (name, bytes) in [("before", encodedBefore), ("after", encodedAfter)] {
                        let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.json")
                        attachment.name = "Synthetic roundtrip \(name) \(diagnosticContext)"
                        attachment.lifetime = .keepAlways
                        add(attachment)
                    }
                }
                XCTAssertEqual(reopened.createdAt, persisted.createdAt, diagnostic)
                XCTAssertEqual(reopened.updatedAt, persisted.updatedAt, diagnostic)
                XCTAssertEqual(reopened.createdAt.timeIntervalSinceReferenceDate,
                    persisted.createdAt.timeIntervalSinceReferenceDate, diagnostic)
                XCTAssertEqual(reopened.updatedAt.timeIntervalSinceReferenceDate,
                    persisted.updatedAt.timeIntervalSinceReferenceDate, diagnostic)
                XCTAssertEqual(encodedAfter, encodedBefore, diagnostic)
                XCTAssertEqual(reopened.systems, persisted.systems, diagnostic)
                XCTAssertEqual(reopened.measures.flatMap(\.chordEvents).map(\.sourceInkData),
                    persisted.measures.flatMap(\.chordEvents).map(\.sourceInkData), diagnostic)
                XCTAssertEqual(reopened.pageHandwrittenNotationData, persisted.pageHandwrittenNotationData, diagnostic)
                XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace,
                    persisted.pageHandwrittenNotationCoordinateSpace, diagnostic)
                // Runtime layout IDs can be regenerated for synthetic rows;
                // persisted source identities and actual geometry must remain exact.
                XCTAssertEqual(afterLayout.pageBounds, beforeLayout.pageBounds, diagnostic)
                XCTAssertEqual(afterLayout.paperFrames, beforeLayout.paperFrames, diagnostic)
                XCTAssertEqual(afterLayout.systems.map(\.frame), beforeLayout.systems.map(\.frame), diagnostic)
                let beforeMeasures = beforeLayout.systems.flatMap(\.measures)
                let afterMeasures = afterLayout.systems.flatMap(\.measures)
                XCTAssertEqual(afterMeasures.map(\.sourceMeasureID), beforeMeasures.map(\.sourceMeasureID), diagnostic)
                XCTAssertEqual(afterMeasures.map(\.frame), beforeMeasures.map(\.frame), diagnostic)
                XCTAssertEqual(afterMeasures.map(\.staffFrame), beforeMeasures.map(\.staffFrame), diagnostic)
                XCTAssertEqual(afterMeasures.map(\.chordBandFrame), beforeMeasures.map(\.chordBandFrame), diagnostic)
                XCTAssertEqual(afterMeasures.flatMap(\.chordLayouts).map(\.id),
                    beforeMeasures.flatMap(\.chordLayouts).map(\.id), diagnostic)
                XCTAssertEqual(afterMeasures.flatMap(\.chordLayouts).map(\.frame),
                    beforeMeasures.flatMap(\.chordLayouts).map(\.frame), diagnostic)
                XCTAssertEqual(reopened, host.canvas.chart, diagnostic)
            }
        }
    }

    func testMountedAttachedControlsOnFirstMiddleAndLaterPapersInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var original = Chart.blank(title: "Synthetic attached chord controls", measureCount: 27, layoutStyle: style)
            original.hasCompletedInitialSetup = true
            original.customSystemSpacingScale = 0.55
            let measures = original.measures
            original.systems = (0..<9).map { row in
                ChartSystem(id: UUID(), index: row, spacingMode: .automatic, lineBreakRule: .forced,
                    startsNewPage: row == 3 || row == 6, measures: Array(measures[(row * 3)..<(row * 3 + 3)]))
            }
            for (index, measure) in original.measures.enumerated() {
                let text = ["Dbmaj7(#11)/Ab", "Cm7/Bb", "G7(b9)"][index % 3]
                XCTAssertNotNil(original.appendRecognizedChordEvent(try ChordSymbolParser.parse(text),
                    rawInput: text, to: measure.id, atFraction: 0))
            }
            let plan = LeadSheetPageLayoutEngine.pageLayout(for: original,
                pageSize: CGSize(width: 900, height: 1_400))
            XCTAssertGreaterThanOrEqual(plan.pages.count, 3)
            let host = mount(original, size: plan.pageBounds.size)
            defer { host.close() }
            var writes = 0
            host.canvas.onChartChanged = { _ in writes += 1 }
            let page = LeadSheetPageLayoutEngine.pageLayout(for: original, pageSize: host.canvas.bounds.size)
            for paperIndex in [0, page.pages.count / 2, page.pages.count - 1] {
                let paper = page.pages[paperIndex]
                let rows = page.systems.filter { paper.systemIDs.contains($0.id) }
                let row = try XCTUnwrap(rows.dropFirst().first)
                let glyph = try XCTUnwrap(row.measures[1].chordLayouts.first)
                host.canvas.selectedChordID = glyph.id
                host.canvas.layer.displayIfNeeded()
                let box = LeadSheetChordEditOverlayGeometry.editFrame(for: glyph)
                let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: glyph, in: page)
                XCTAssertEqual(controls.leadingResize.midX, box.minX, accuracy: 0.001)
                XCTAssertEqual(controls.trailingResize.midX, box.maxX, accuracy: 0.001)
                XCTAssertEqual(controls.leadingResize.midY, box.midY, accuracy: 0.001)
                XCTAssertEqual(controls.trailingResize.midY, box.midY, accuracy: 0.001)
                let image = UIGraphicsImageRenderer(size: paper.frame.size).image { context in
                    context.cgContext.translateBy(x: -paper.frame.minX, y: -paper.frame.minY)
                    host.canvas.drawHierarchy(in: host.canvas.bounds, afterScreenUpdates: true)
                }
                let attachment = XCTAttachment(image: image)
                attachment.name = "attached-chord-controls-\(style)-paper-\(paper.index + 1)"
                attachment.lifetime = .keepAlways
                add(attachment)
                XCTAssertEqual(host.canvas.chart, original)
                XCTAssertEqual(writes, 0)
            }
        }
    }

    func testMovingPreviewReusesGlyphWithoutBackingRedrawOrChartWrites() throws {
        for style in [ChartLayoutStyle.rhythmSectionSheet, .simpleChordSheet] {
            let original = try chart(style: style, text: "C")
            let host = mount(original)
            defer { host.close() }
            let id = original.measures[0].chordEvents[0].id
            let chord = try chordLayout(id: id, in: host.canvas)
            let start = CGPoint(x: chord.frame.midX, y: chord.frame.midY)
            XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
            let event = ChordMovePanFixture(point: CGPoint(x: start.x + 24, y: start.y),
                translation: CGPoint(x: 24, y: 0), state: .began, coordinateView: host.canvas)
            var writes = 0
            host.canvas.onChartChanged = { _ in writes += 1 }
            host.canvas.handleRenderedObjectMovePan(event)
            let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? LeadSheetChordMoveOverlayView }.first)
            let glyph = try XCTUnwrap(overlay.layer.sublayers?.first { $0.name == "chordMove.glyph" })
            let image = try XCTUnwrap(glyph.contents)
            let width = glyph.bounds.width
            XCTAssertTrue(overlay.isActive)
            host.canvas.layer.displayIfNeeded()
            XCTAssertFalse(host.canvas.layer.needsDisplay())
            event.simulatedState = .changed
            for step in 1...60 {
                event.point = CGPoint(x: start.x + 24 + CGFloat(step), y: start.y + 3)
                host.canvas.handleRenderedObjectMovePan(event)
                XCTAssertFalse(host.canvas.layer.needsDisplay(), "A movement update must not redraw the document")
                XCTAssertTrue((glyph.contents as AnyObject?) === (image as AnyObject))
                XCTAssertEqual(glyph.bounds.width, width)
            }
            XCTAssertEqual(host.canvas.chart, original)
            XCTAssertEqual(writes, 0)
            let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: host.canvas.bounds).image { _ in
                host.canvas.drawHierarchy(in: host.canvas.bounds, afterScreenUpdates: true)
            })
            attachment.name = "chord-drag-preview-\(style)"
            attachment.lifetime = .keepAlways
            add(attachment)
            event.simulatedState = .cancelled
            host.canvas.handleRenderedObjectMovePan(event)
            XCTAssertFalse(overlay.isActive)
            XCTAssertTrue(overlay.isHidden)
            XCTAssertNil(glyph.contents)
            XCTAssertEqual(writes, 0)
        }
    }

    func testModeAndBoundsChangesCancelTheMovingOverlayWithoutWriting() throws {
        for changesMode in [false, true] {
            let original = try chart(style: .rhythmSectionSheet, text: "G")
            let host = mount(original)
            defer { host.close() }
            let id = original.measures[0].chordEvents[0].id
            let chord = try chordLayout(id: id, in: host.canvas)
            let start = CGPoint(x: chord.frame.midX, y: chord.frame.midY)
            XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
            let event = ChordMovePanFixture(point: CGPoint(x: start.x + 24, y: start.y),
                translation: CGPoint(x: 24, y: 0), state: .began, coordinateView: host.canvas)
            var writes = 0
            host.canvas.onChartChanged = { _ in writes += 1 }
            host.canvas.handleRenderedObjectMovePan(event)
            let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? LeadSheetChordMoveOverlayView }.first)
            XCTAssertTrue(overlay.isActive)
            if changesMode {
                host.canvas.interactionMode = .measureEdit
            } else {
                host.canvas.bounds.size.width += 30
                host.canvas.setNeedsLayout()
                host.canvas.layoutIfNeeded()
            }
            XCTAssertFalse(overlay.isActive)
            XCTAssertNil(host.canvas.chordMovePreviewFrame)
            event.simulatedState = .ended
            host.canvas.handleRenderedObjectMovePan(event)
            XCTAssertEqual(host.canvas.chart, original)
            XCTAssertEqual(writes, 0)
        }
    }

    func testPencilLeavingAndReturningToXCannotReviveDeleteIntent() throws {
        let original = try chart(style: .rhythmSectionSheet, text: "C")
        let host = mount(original)
        defer { host.close() }
        let id = original.measures[0].chordEvents[0].id
        host.canvas.selectedChordID = id
        let chord = try chordLayout(id: id, in: host.canvas)
        let control = LeadSheetChordEditOverlayGeometry.controlFrames(for: chord).delete
        let start = CGPoint(x: control.midX, y: control.midY)
        let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? RenderedEditHitOverlayView }.first)
        host.canvas.beginRenderedEditTap(at: start, touchType: .pencil)
        let excursion = ChordPencilTouchFixture(point: CGPoint(x: start.x + 8, y: start.y), coordinateView: host.canvas)
        overlay.touchesMoved([excursion], with: nil)
        overlay.touchesMoved([ChordPencilTouchFixture(point: start, coordinateView: host.canvas)], with: nil)
        host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: start, coordinateView: host.canvas))
        XCTAssertEqual(host.canvas.chart, original)
        host.canvas.beginRenderedEditTap(at: start, touchType: .pencil)
        host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: start, coordinateView: host.canvas))
        XCTAssertNil(host.canvas.chart.chordEvent(id: id))
    }

    func testPencilSelectMovesUnselectedNarrowChordInOneGestureAndAppliesBeganDelta() throws {
        for style in [ChartLayoutStyle.rhythmSectionSheet, .simpleChordSheet] {
            for text in ["C", "G"] {
                let original = try chart(style: style, text: text)
                let host = mount(original)
                defer { host.close() }
                let chordID = original.measures[0].chordEvents[0].id
                let glyph = try chordLayout(id: chordID, in: host.canvas)
                let start = CGPoint(x: glyph.frame.midX, y: glyph.frame.midY)
                let current = CGPoint(x: start.x + 54, y: start.y + 6)
                let pan = try installedMovePan(in: host.canvas)
                var writes = [Chart]()
                host.canvas.onChartChanged = { writes.append($0) }

                XCTAssertNil(host.canvas.selectedChordID)
                XCTAssertTrue(try receivesPencil(pan, at: start, in: host.canvas))
                XCTAssertTrue(host.canvas.gestureRecognizerShouldBegin(pan),
                    "The exact admitted Pencil body target must survive the pan threshold")
                // A retained touch-down is authoritative even when translation is
                // reset before UIKit delivers began. Startup must not hit-test current.
                let event = ChordMovePanFixture(point: current, translation: .zero,
                    state: .began, coordinateView: host.canvas)
                host.canvas.handleRenderedObjectMovePan(event)

                XCTAssertEqual(host.canvas.selectedChordID, chordID)
                let preview = try XCTUnwrap(host.canvas.chordMovePreviewFrame)
                XCTAssertGreaterThan(preview.minX, glyph.frame.minX + 30,
                    "The movement already accumulated before began must appear immediately")
                XCTAssertEqual(preview.minY, glyph.frame.minY + 6, accuracy: 0.001)
                XCTAssertTrue(writes.isEmpty, "Previewing a move must not save on each Pencil event")

                event.simulatedState = .ended
                host.canvas.handleRenderedObjectMovePan(event)

                XCTAssertEqual(writes.count, 1)
                XCTAssertNil(host.canvas.chordMovePreviewFrame)
                XCTAssertEqual(host.canvas.chart.measures.flatMap(\.chordEvents).map(\.id),
                    original.measures.flatMap(\.chordEvents).map(\.id))
                let moved = try XCTUnwrap(host.canvas.chart.chordEvent(id: chordID))
                XCTAssertEqual(moved.rawInput, text)
                XCTAssertNotEqual(moved.manualVisualLaneFraction,
                    original.chordEvent(id: chordID)?.manualVisualLaneFraction)
                XCTAssertEqual(moved.sourceInkData, original.chordEvent(id: chordID)?.sourceInkData)
                let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                    from: ChartPersistenceCoders.encoder.encode(host.canvas.chart))
                XCTAssertEqual(reopened, host.canvas.chart)
                let archive = try XCTUnwrap(reopened.chordEvent(id: chordID)?.sourceInkData)
                XCTAssertEqual(try PKDrawing(data: archive).strokes.count, 1)
            }
        }
    }

    func testFreshlyRenderedChordMovesImmediatelyAfterSwitchingToSelect() throws {
        let rendered = try chart(style: .rhythmSectionSheet, text: "C")
        var beforeRender = rendered
        beforeRender.systems[0].measures[0].chordEvents = []
        let host = mount(beforeRender)
        defer { host.close() }
        host.canvas.interactionMode = .chordEntry
        host.canvas.chart = rendered
        host.canvas.interactionMode = .browse
        host.canvas.layoutIfNeeded()
        let id = rendered.measures[0].chordEvents[0].id
        let glyph = try chordLayout(id: id, in: host.canvas)
        let start = CGPoint(x: glyph.frame.midX, y: glyph.frame.midY)

        XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil),
            "Fresh rendering must not impose a timed Select-mode editing dead zone")
        let event = ChordMovePanFixture(point: CGPoint(x: start.x + 24, y: start.y),
            translation: CGPoint(x: 24, y: 0), state: .began, coordinateView: host.canvas)
        host.canvas.handleRenderedObjectMovePan(event)
        XCTAssertEqual(host.canvas.selectedChordID, id)
        XCTAssertNotNil(host.canvas.chordMovePreviewFrame)
        event.simulatedState = .cancelled
        host.canvas.handleRenderedObjectMovePan(event)
        XCTAssertEqual(host.canvas.chart, rendered)
    }

    func testAdmittedChordRemainsTheDragOwnerWhenSelectionChangesBeforeBegan() throws {
        var original = try chart(style: .rhythmSectionSheet, text: "C")
        var neighbor = original.measures[0].chordEvents[0]
        neighbor.id = UUID()
        neighbor.manualLaneFraction = 0.6
        neighbor.manualVisualLaneFraction = 0.6
        original.systems[0].measures[0].chordEvents.append(neighbor)
        let host = mount(original)
        defer { host.close() }
        let id = original.measures[0].chordEvents[0].id
        let glyph = try chordLayout(id: id, in: host.canvas)
        let start = CGPoint(x: glyph.frame.midX, y: glyph.frame.midY)
        XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
        host.canvas.selectedChordID = neighbor.id
        let event = ChordMovePanFixture(point: CGPoint(x: start.x + 40, y: start.y),
            translation: .zero, state: .began, coordinateView: host.canvas)

        host.canvas.handleRenderedObjectMovePan(event)

        XCTAssertEqual(host.canvas.selectedChordID, id,
            "Startup must consume the admitted chord ID rather than re-resolving selection")
        XCTAssertNotNil(host.canvas.chordMovePreviewFrame)
        event.simulatedState = .cancelled
        host.canvas.handleRenderedObjectMovePan(event)
        XCTAssertEqual(host.canvas.chart, original)
    }

    func testSelectedNarrowGlyphTapCannotDeleteAndBodyToXDoesNotAcquireDeleteIntent() throws {
        for style in [ChartLayoutStyle.rhythmSectionSheet, .simpleChordSheet] {
            let original = try chart(style: style, text: "C")
            let host = mount(original)
            defer { host.close() }
            let chordID = original.measures[0].chordEvents[0].id
            host.canvas.selectedChordID = chordID
            let glyph = try chordLayout(id: chordID, in: host.canvas)
            let body = CGPoint(x: glyph.frame.midX, y: glyph.frame.midY)
            let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: glyph)
            let delete = CGPoint(x: controls.delete.midX, y: controls.delete.midY)
            var writes = 0
            host.canvas.onChartChanged = { _ in writes += 1 }

            host.canvas.beginRenderedEditTap(at: body)
            host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: body, coordinateView: host.canvas))
            XCTAssertEqual(host.canvas.chart, original)
            host.canvas.beginRenderedEditTap(at: body)
            host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: delete, coordinateView: host.canvas))

            XCTAssertEqual(host.canvas.chart, original,
                "Touching the body and lifting on the X must not delete")
            XCTAssertEqual(host.canvas.selectedChordID, chordID)
            XCTAssertEqual(writes, 0)
        }
    }

    func testStableExplicitXPencilTapDeletesExactlyOnce() throws {
        let original = try chart(style: .rhythmSectionSheet, text: "G")
        let host = mount(original)
        defer { host.close() }
        let chordID = original.measures[0].chordEvents[0].id
        host.canvas.selectedChordID = chordID
        let glyph = try chordLayout(id: chordID, in: host.canvas)
        let control = LeadSheetChordEditOverlayGeometry.controlFrames(for: glyph).delete
        let point = CGPoint(x: control.midX, y: control.midY)
        let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? RenderedEditHitOverlayView }.first)
        let tap = try XCTUnwrap(overlay.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }
            .first { $0.numberOfTapsRequired == 1 })
        var writes = [Chart]()
        host.canvas.onChartChanged = { writes.append($0) }

        XCTAssertTrue(try receivesPencil(tap, at: point, in: host.canvas))
        host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: point, coordinateView: host.canvas))
        XCTAssertNil(host.canvas.chart.chordEvent(id: chordID))
        XCTAssertEqual(writes.count, 1)
        host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: point, coordinateView: host.canvas))
        XCTAssertEqual(writes.count, 1, "Lift handling must consume destructive tap intent")
    }

    func testPencilMovementWithinTheSameXTargetCannotDeleteButStableTapStillCan() throws {
        let original = try chart(style: .rhythmSectionSheet, text: "C")
        let host = mount(original)
        defer { host.close() }
        let chordID = original.measures[0].chordEvents[0].id
        host.canvas.selectedChordID = chordID
        let glyph = try chordLayout(id: chordID, in: host.canvas)
        let control = LeadSheetChordEditOverlayGeometry.controlFrames(for: glyph).delete
        let start = CGPoint(x: control.midX, y: control.midY)
        let shiftedLift = CGPoint(x: start.x + 8, y: start.y)
        let page = LeadSheetPageLayoutEngine.pageLayout(for: original, pageSize: host.canvas.bounds.size)
        let context = RenderedEditContext(pageLayout: page,
            selection: RenderedEditSelectionState(selectedObjectID: .chord(chordID)))
        let router = RenderedEditRouter(providers: [ChordRenderedEditHitTargetProvider()])
        XCTAssertEqual(router.tapTarget(at: start, in: context)?.action, .delete)
        XCTAssertEqual(router.tapTarget(at: shiftedLift, in: context)?.action, .delete)
        var writes = 0
        host.canvas.onChartChanged = { _ in writes += 1 }

        host.canvas.beginRenderedEditTap(at: start, touchType: .pencil)
        host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: shiftedLift, coordinateView: host.canvas))

        XCTAssertEqual(host.canvas.chart, original,
            "An attempted eight-point Pencil move must not become delete merely because it remains inside the X target")
        XCTAssertEqual(writes, 0)
        host.canvas.beginRenderedEditTap(at: start, touchType: .pencil)
        host.canvas.handleRenderedEditTapGesture(ChordTapFixture(
            point: CGPoint(x: start.x + 1, y: start.y), coordinateView: host.canvas))
        XCTAssertNil(host.canvas.chart.chordEvent(id: chordID))
        XCTAssertEqual(writes, 1, "The same explicit control must still accept an ordinary stable tap")
    }

    func testCancelledRecognizedMoveCannotFallThroughToDelete() throws {
        let original = try chart(style: .rhythmSectionSheet, text: "C")
        let host = mount(original)
        defer { host.close() }
        let chordID = original.measures[0].chordEvents[0].id
        host.canvas.selectedChordID = chordID
        let glyph = try chordLayout(id: chordID, in: host.canvas)
        let start = CGPoint(x: glyph.frame.midX, y: glyph.frame.midY)
        let control = LeadSheetChordEditOverlayGeometry.controlFrames(for: glyph).delete
        let delete = CGPoint(x: control.midX, y: control.midY)
        var writes = 0
        host.canvas.onChartChanged = { _ in writes += 1 }

        host.canvas.beginRenderedEditTap(at: delete)
        XCTAssertTrue(host.canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
        let event = ChordMovePanFixture(point: CGPoint(x: start.x + 24, y: start.y),
            translation: CGPoint(x: 24, y: 0), state: .began, coordinateView: host.canvas)
        host.canvas.handleRenderedObjectMovePan(event)
        event.simulatedState = .cancelled
        host.canvas.handleRenderedObjectMovePan(event)
        host.canvas.handleRenderedEditTapGesture(ChordTapFixture(point: delete, coordinateView: host.canvas))

        XCTAssertEqual(host.canvas.chart, original)
        XCTAssertNil(host.canvas.chordMovePreviewFrame)
        XCTAssertEqual(writes, 0)
    }

    func testExplicitResizeAndCorrectionStayAvailableAndTapsAreExclusiveWithMoves() throws {
        let original = try chart(style: .rhythmSectionSheet, text: "G")
        let host = mount(original)
        defer { host.close() }
        let chordID = original.measures[0].chordEvents[0].id
        host.canvas.selectedChordID = chordID
        let glyph = try chordLayout(id: chordID, in: host.canvas)
        let controls = LeadSheetChordEditOverlayGeometry.controlFrames(for: glyph)
        let point = CGPoint(x: controls.trailingResize.midX, y: controls.trailingResize.midY)
        let pan = try installedMovePan(in: host.canvas)
        let overlay = try XCTUnwrap(host.canvas.subviews.compactMap { $0 as? RenderedEditHitOverlayView }.first)
        let taps = try XCTUnwrap(overlay.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer })
        for tap in taps {
            XCTAssertFalse(host.canvas.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: tap))
        }
        XCTAssertTrue(try receivesPencil(pan, at: point, in: host.canvas))
        XCTAssertTrue(host.canvas.gestureRecognizerShouldBegin(pan))
        let event = ChordMovePanFixture(point: CGPoint(x: point.x + 20, y: point.y),
            translation: CGPoint(x: 20, y: 0), state: .began, coordinateView: host.canvas)
        host.canvas.handleRenderedObjectMovePan(event)
        event.simulatedState = .ended
        host.canvas.handleRenderedObjectMovePan(event)
        let resized = try XCTUnwrap(host.canvas.chart.chordEvent(id: chordID))
        XCTAssertNotEqual(resized.manualHorizontalScale, original.chordEvent(id: chordID)?.manualHorizontalScale)
        XCTAssertEqual(host.canvas.chart.measures.flatMap(\.chordEvents).map(\.id), [chordID])

        let resizedGlyph = try chordLayout(id: chordID, in: host.canvas)
        let body = CGPoint(x: resizedGlyph.frame.midX, y: resizedGlyph.frame.midY)
        let correction = try XCTUnwrap(taps.first { $0.numberOfTapsRequired == 2 })
        XCTAssertTrue(try receivesPencil(correction, at: body, in: host.canvas))
        var corrections = [UUID]()
        host.canvas.onChordCorrectionRequested = { corrections.append($0) }
        let selector = NSSelectorFromString("handleChordCorrectionDoubleTap:")
        XCTAssertTrue(host.canvas.responds(to: selector))
        _ = host.canvas.perform(selector, with: ChordTapFixture(point: body, coordinateView: host.canvas))
        XCTAssertEqual(corrections, [chordID])
    }

    func testPencilMoveSnapsToBeatOneThenReachesLeftBarlineBeforeCrossingInBothStyles() throws {
        for style in [ChartLayoutStyle.rhythmSectionSheet, .simpleChordSheet] {
            var original = try chart(style: style, text: "Db7(b9)")
            let event = original.systems[0].measures[0].chordEvents.removeFirst()
            original.systems[0].measures[1].authoringState = .committed
            original.systems[0].measures[1].chordEvents = [event]
            let previousID = original.measures[0].id
            let selectedID = original.measures[1].id
            let host = mount(original)
            defer { host.close() }

            let page = LeadSheetPageLayoutEngine.pageLayout(for: original, pageSize: host.canvas.bounds.size)
            let measure = try XCTUnwrap(page.systems.flatMap(\.measures).first { $0.sourceMeasureID == selectedID })
            let guideX = LeadSheetChordPlacementGuidePolicy.guideFrame(
                for: measure, referenceFrame: measure.chordBandFrame
            ).minX
            let barlineX = measure.staffFrame.minX
            XCTAssertGreaterThan(guideX - barlineX, 8, "The fixture needs room between the barline and beat 1")
            let chord = try chordLayout(id: event.id, in: host.canvas)
            let start = CGPoint(x: chord.frame.midX, y: chord.frame.midY)
            let grabOffset = start.x - chord.frame.minX
            let installedPan = try installedMovePan(in: host.canvas)
            XCTAssertTrue(try receivesPencil(installedPan, at: start, in: host.canvas))
            XCTAssertTrue(host.canvas.gestureRecognizerShouldBegin(installedPan))

            let pan = ChordMovePanFixture(point: CGPoint(x: guideX + grabOffset + 0.5, y: start.y),
                translation: .zero, state: .began, coordinateView: host.canvas)
            host.canvas.handleRenderedObjectMovePan(pan)
            XCTAssertEqual(try XCTUnwrap(host.canvas.chordMovePreviewFrame).minX, guideX, accuracy: 0.05)

            pan.simulatedState = .changed
            pan.point.x = barlineX + grabOffset + 1
            host.canvas.handleRenderedObjectMovePan(pan)
            let insidePreview = try XCTUnwrap(host.canvas.chordMovePreviewFrame)
            XCTAssertGreaterThanOrEqual(insidePreview.minX, barlineX)
            XCTAssertLessThan(insidePreview.minX - barlineX, 6, "The chord should reach the left barline margin")
            XCTAssertEqual(host.canvas.chart, original, "Previewing a move leaves the saved chart alone")

            pan.simulatedState = .ended
            host.canvas.handleRenderedObjectMovePan(pan)
            XCTAssertEqual(host.canvas.chart.measureContainingChordEvent(id: event.id)?.id, selectedID)
            let placed = try XCTUnwrap(host.canvas.chart.chordEvent(id: event.id))
            XCTAssertEqual(placed.startPosition.beat, 1)
            XCTAssertEqual(placed.sourceInkData, event.sourceInkData)
            let persisted = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(host.canvas.chart))
            XCTAssertEqual(persisted, host.canvas.chart)
            let committedGlyph = try chordLayout(id: event.id, in: host.canvas)
            XCTAssertEqual(committedGlyph.frame.minX, insidePreview.minX, accuracy: 0.05)

            host.canvas.layoutIfNeeded()
            let nextStart = CGPoint(x: committedGlyph.frame.midX, y: committedGlyph.frame.midY)
            let leftOfBarline = CGPoint(
                x: barlineX - 2 + nextStart.x - committedGlyph.frame.minX,
                y: nextStart.y
            )
            XCTAssertGreaterThan(leftOfBarline.x, barlineX,
                "The Pencil is still on the right when the chord edge crosses left")
            XCTAssertTrue(try receivesPencil(installedPan, at: nextStart, in: host.canvas))
            XCTAssertTrue(host.canvas.gestureRecognizerShouldBegin(installedPan))
            let crossing = ChordMovePanFixture(point: leftOfBarline, translation: .zero,
                state: .began, coordinateView: host.canvas)
            host.canvas.handleRenderedObjectMovePan(crossing)
            crossing.simulatedState = .ended
            host.canvas.handleRenderedObjectMovePan(crossing)

            XCTAssertEqual(host.canvas.chart.measureContainingChordEvent(id: event.id)?.id, previousID)
            XCTAssertEqual(host.canvas.chart.chordEvent(id: event.id)?.sourceInkData, event.sourceInkData)
            XCTAssertEqual(host.canvas.chart.measures.flatMap(\.chordEvents).map(\.id), [event.id])
        }
    }

    private func chart(style: ChartLayoutStyle, text: String) throws -> Chart {
        var chart = Chart.blank(title: "Pencil chord gesture", measureCount: 2, layoutStyle: style)
        chart.systems[0].measures[0].authoringState = .committed
        chart.systems[0].measures[0].manualLayoutWidth = 280
        chart.systems[0].measures[0].chordEvents = [ChordEvent(id: UUID(),
            symbol: try ChordSymbolParser.parse(text), spellingIntent: .explicit,
            startPosition: BeatPosition(beat: 2, subdivision: 0, subdivisionsPerBeat: 1),
            duration: .quarter, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
            rawInput: text, sourceInkData: sourceArchive(), manualDisplayWidth: 20,
            manualLaneFraction: 0.3, manualVisualLaneFraction: 0.3)]
        return chart
    }

    private func sourceArchive() -> Data {
        let points = [CGPoint(x: 8, y: 14), CGPoint(x: 12, y: 10), CGPoint(x: 16, y: 14)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1,
                azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 20))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path,
            transform: .identity, mask: nil, randomSeed: 21)]).dataRepresentation()
    }

    @MainActor
    private struct Host {
        let canvas: LeadSheetCanvasUIKitView
        let window: UIWindow
        let previousWindow: UIWindow?
        func close() {
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKey()
        }
    }

    private func mount(_ chart: Chart, size: CGSize = CGSize(width: 900, height: 1_400)) -> Host {
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: size))
        canvas.recognizesChordInk = false
        canvas.chart = chart
        canvas.interactionMode = .browse
        let controller = UIViewController()
        controller.view = canvas
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(frame: canvas.frame)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        canvas.setNeedsLayout()
        canvas.layoutIfNeeded()
        return Host(canvas: canvas, window: window, previousWindow: previous)
    }

    private func chordLayout(id: UUID, in canvas: LeadSheetCanvasUIKitView) throws -> LeadSheetChordLayout {
        let page = LeadSheetPageLayoutEngine.pageLayout(for: canvas.chart, pageSize: canvas.bounds.size)
        return try XCTUnwrap(page.systems.flatMap(\.measures).flatMap(\.chordLayouts).first { $0.id == id })
    }

    private func installedMovePan(in canvas: LeadSheetCanvasUIKitView) throws -> UIPanGestureRecognizer {
        try XCTUnwrap(canvas.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }
            .first { $0.maximumNumberOfTouches == 1 })
    }

    private func receivesPencil(_ recognizer: UIGestureRecognizer, at point: CGPoint,
        in canvas: LeadSheetCanvasUIKitView) throws -> Bool {
        let touch = ChordPencilTouchFixture(point: point, coordinateView: canvas)
        return try XCTUnwrap(recognizer.delegate?.gestureRecognizer?(recognizer, shouldReceive: touch))
    }
}

@MainActor
private final class ChordPencilTouchFixture: UITouch {
    let point: CGPoint
    let coordinateView: UIView
    init(point: CGPoint, coordinateView: UIView) {
        self.point = point
        self.coordinateView = coordinateView
        super.init()
    }
    override var type: UITouch.TouchType { .pencil }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}

@MainActor
private final class ChordMovePanFixture: UIPanGestureRecognizer {
    var point: CGPoint
    var movement: CGPoint
    var simulatedState: UIGestureRecognizer.State
    let coordinateView: UIView
    init(point: CGPoint, translation: CGPoint, state: UIGestureRecognizer.State, coordinateView: UIView) {
        self.point = point
        movement = translation
        simulatedState = state
        self.coordinateView = coordinateView
        super.init(target: nil, action: nil)
    }
    override var state: UIGestureRecognizer.State {
        get { simulatedState }
        set { simulatedState = newValue }
    }
    override var numberOfTouches: Int { 1 }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
    override func translation(in view: UIView?) -> CGPoint { movement }
}

@MainActor
private final class ChordTapFixture: UITapGestureRecognizer {
    let point: CGPoint
    let coordinateView: UIView
    init(point: CGPoint, coordinateView: UIView) {
        self.point = point
        self.coordinateView = coordinateView
        super.init(target: nil, action: nil)
    }
    override var state: UIGestureRecognizer.State {
        get { .ended }
        set { }
    }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}
#endif
