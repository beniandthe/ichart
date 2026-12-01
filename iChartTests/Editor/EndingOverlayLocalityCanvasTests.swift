#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Synthetic crowded chart coverage through the actual canvas, its visible
/// adjustment label and its ordinary rendered-object gesture routing.
@MainActor
final class EndingOverlayLocalityCanvasTests: XCTestCase {
    func testSelectedSecondEndingKeepsItsVerticalControlAndRangeGripsLocalInBothStylesAndZooms() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let narrowWidth = LeadSheetPageLayoutEngine.resolvedCanvasWidth(forViewportWidth: 520)
            let cases: [(CGFloat, CGFloat, CGSize, String?)] = [
                (900, 1, CGSize(width: 900, height: 1400), "900-point canvas"),
                (900, 0.5, CGSize(width: 450, height: 700), nil),
                (narrowWidth, 520 / narrowWidth, CGSize(width: 520, height: 900), "520-point viewport")
            ]
            for (logicalWidth, scale, viewport, attachmentName) in cases {
                let fixture = try crowdedChart(style: style)
                let mounted = mount(fixture.chart, endingID: fixture.secondEndingID,
                    canvasSize: CGSize(width: logicalWidth, height: 1400), scale: scale, viewport: viewport)
                defer { mounted.close() }
                let page = pageLayout(mounted.canvas)
                let selected = try XCTUnwrap(page.systems.flatMap(\.endingLayouts).first {
                    $0.roadmapObjectID == fixture.secondEndingID
                })
                XCTAssertEqual(selected.systemIndex, 2, "The selected second ending begins at measure17 in the third row")
                try assertLocalControls(mounted, endingID: fixture.secondEndingID, ending: selected, page: page)
                if let attachmentName {
                    try attachCanvas(mounted, name: "\(style.rawValue) measure17 ending - \(attachmentName)")
                }
            }
        }
    }

    func testVerticalAdjustmentChangesOnlySelectedEndingAndKeepsAllStaffFrames() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let fixture = try crowdedChart(style: style)
            let mounted = mount(fixture.chart, endingID: fixture.secondEndingID,
                canvasSize: CGSize(width: 900, height: 1400), scale: 1)
            defer { mounted.close() }
            let original = mounted.canvas.chart
            let before = pageLayout(mounted.canvas)
            let handle = try verticalHandle(in: mounted.canvas)
            var writes: [Chart] = []
            mounted.canvas.onChartChanged = { writes.append($0) }
            handle.adjustment?(8)
            XCTAssertEqual(writes.count, 1, "One accepted adjustment must publish one chart edit")
            let changed = mounted.canvas.chart
            let object = try XCTUnwrap(changed.roadmapObject(id: fixture.secondEndingID))
            XCTAssertNotEqual(object.verticalOffset, original.roadmapObject(id: fixture.secondEndingID)?.verticalOffset)
            var expected = original
            let index = try XCTUnwrap(expected.roadmapObjects.firstIndex { $0.id == fixture.secondEndingID })
            expected.roadmapObjects[index].verticalOffset = object.verticalOffset
            expected.updatedAt = changed.updatedAt
            XCTAssertEqual(changed, expected,
                "The adjustment cannot edit ending ranges, music, layout ownership, source ink or another marker")
            let after = pageLayout(mounted.canvas)
            XCTAssertEqual(after.systems.flatMap(\.measures).map(\.staffFrame),
                before.systems.flatMap(\.measures).map(\.staffFrame),
                "Moving an ending cannot change the staff layout")
            XCTAssertEqual(after.systems.map(\.frame), before.systems.map(\.frame))
            let ending = try XCTUnwrap(after.systems.flatMap(\.endingLayouts).first { $0.roadmapObjectID == fixture.secondEndingID })
            XCTAssertNotEqual(ending.frame.minY, before.systems.flatMap(\.endingLayouts)
                .first { $0.roadmapObjectID == fixture.secondEndingID }?.frame.minY)
            try assertLocalControls(mounted, endingID: fixture.secondEndingID, ending: ending, page: after)
            XCTAssertEqual(try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(changed)), changed)
        }
    }

    func testTopEndingControlsRemainNearTheirBracketInNarrowCanvas() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let fixture = try crowdedChart(style: style)
            let viewportWidth: CGFloat = 520
            let logicalWidth = LeadSheetPageLayoutEngine.resolvedCanvasWidth(forViewportWidth: viewportWidth)
            let mounted = mount(fixture.chart, endingID: fixture.topEndingID,
                canvasSize: CGSize(width: logicalWidth, height: 1400), scale: viewportWidth / logicalWidth,
                viewport: CGSize(width: viewportWidth, height: 900))
            defer { mounted.close() }
            let page = pageLayout(mounted.canvas)
            let ending = try XCTUnwrap(page.systems.flatMap(\.endingLayouts).first { $0.roadmapObjectID == fixture.topEndingID })
            XCTAssertEqual(ending.systemIndex, 0)
            try assertLocalControls(mounted, endingID: fixture.topEndingID, ending: ending, page: page)
            let handle = try verticalHandle(in: mounted.canvas)
            XCTAssertTrue(mounted.window.bounds.contains(handle.convert(handle.bounds, to: mounted.window)),
                "A visible first-row ending cannot send its adjustment label below the narrow viewport")
        }
    }

    func testFullBrowseRouterKeepsSelectedEndingGripsAboveOverlappingChordBodies() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let fixture = try crowdedChart(style: style)
            let original = fixture.chart
            for scale in [CGFloat(1), 0.5] {
                var page = LeadSheetPageLayoutEngine.pageLayout(for: fixture.chart, pageSize: CGSize(width: 900, height: 1400))
                let system = try XCTUnwrap(page.systems.firstIndex {
                    $0.endingLayouts.contains { $0.roadmapObjectID == fixture.secondEndingID }
                })
                let ending = try XCTUnwrap(page.systems[system].endingLayouts.first {
                    $0.roadmapObjectID == fixture.secondEndingID
                })
                // Layout-only adversarial body: any nearby grip must coexist with
                // a chord move target. No chart/glyph placement is changed.
                let body = ending.occupiedFrame.insetBy(dx: -220 / scale, dy: -220 / scale)
                    .intersection(page.paperFrame(for: page.systems[system]))
                let chordID = try XCTUnwrap(page.systems[system].measures[0].chordLayouts.first?.id)
                page.systems[system].measures[0].chordLayouts[0].frame = body
                page.systems[system].measures[0].chordLayouts[0].naturalFrame = body
                page.systems[system].measures[0].chordLayouts[0].fitFrame = body
                var selection = RenderedEditSelectionState()
                selection.select(.endingSpan(fixture.secondEndingID))
                let context = RenderedEditContext(pageLayout: page, layoutStyle: style, selection: selection,
                    screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
                let controls = try XCTUnwrap(LeadSheetEndingEditOverlay.controlFrames(for: fixture.secondEndingID, in: page,
                    screenPointsPerDisplayedPoint: scale).first)
                let length = try XCTUnwrap(controls.lengthenHandle)
                let router = RenderedEditRouter()
                for (frame, action) in [(controls.moveHandle, RenderedEditAction.move), (length, .resizeTrailing)] {
                    let point = CGPoint(x: frame.midX, y: frame.midY)
                    XCTAssertTrue(router.hitTargets(at: point, in: context).contains {
                        $0.objectID == .chord(chordID) && $0.action == .move
                    }, "The probe must include the real overlapping chord body candidate")
                    XCTAssertEqual(router.dragTarget(at: point, in: context)?.objectID, .endingSpan(fixture.secondEndingID))
                    XCTAssertEqual(router.dragTarget(at: point, in: context)?.action, action)
                    XCTAssertEqual(router.tapTarget(at: point, in: context)?.objectID, .endingSpan(fixture.secondEndingID))
                    XCTAssertEqual(router.tapTarget(at: point, in: context)?.action, .select)
                }
                XCTAssertEqual(fixture.chart, original)
            }
        }
    }

    private func assertLocalControls(_ mounted: Mounted, endingID: UUID, ending: LeadSheetEndingLayout,
                                     page: LeadSheetPageLayout,
                                     file: StaticString = #filePath, line: UInt = #line) throws {
        let canvas = mounted.canvas
        let scale = screenScale(mounted)
        let handle = try verticalHandle(in: canvas)
        XCTAssertFalse(handle.isHidden, file: file, line: line)
        XCTAssertEqual(handle.accessibilityIdentifier, "annotation.move-up-or-down", file: file, line: line)
        XCTAssertLessThanOrEqual(edgeDistance(handle.frame, ending.occupiedFrame) * scale, 80.001,
            "The selected ending's adjustment label must stay nearby, even when notation overlaps its preferred slot",
            file: file, line: line)
        var selection = RenderedEditSelectionState()
        selection.select(.endingSpan(endingID))
        let context = RenderedEditContext(pageLayout: page, layoutStyle: canvas.chart.layoutStyle,
            selection: selection, screenPointsPerDisplayedPoint: scale, allowsUnselectedChordMove: true)
        let expectedHandle = try XCTUnwrap(LeadSheetAnnotationPositionEditOverlay.handles(for: context).first,
            file: file, line: line)
        XCTAssertEqual(handle.frame.minX, expectedHandle.frame.minX, accuracy: 0.000001, file: file, line: line)
        XCTAssertEqual(handle.frame.minY, expectedHandle.frame.minY, accuracy: 0.000001, file: file, line: line)
        XCTAssertEqual(handle.frame.width, expectedHandle.frame.width, accuracy: 0.000001, file: file, line: line)
        XCTAssertEqual(handle.frame.height, expectedHandle.frame.height, accuracy: 0.000001, file: file, line: line)
        let controls = try XCTUnwrap(LeadSheetEndingEditOverlay.controlFrames(for: endingID, in: page,
            screenPointsPerDisplayedPoint: scale).first, file: file, line: line)
        let length = try XCTUnwrap(controls.lengthenHandle, file: file, line: line)
        let router = RenderedEditRouter()
        let raster = backingImage(canvas)
        for (frame, action) in [(controls.moveHandle, RenderedEditAction.move), (length, .resizeTrailing)] {
            XCTAssertLessThanOrEqual(edgeDistance(frame, ending.occupiedFrame) * scale, 80.001,
                "Essential move and length grips must remain near the selected bracket", file: file, line: line)
            XCTAssertFalse(frame.intersects(handle.frame), file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.height * scale, 44 - 0.001, file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.width * scale, 44 - 0.001, file: file, line: line)
            let point = CGPoint(x: frame.midX, y: frame.midY)
            let target = try XCTUnwrap(router.dragTarget(at: point, in: context), file: file, line: line)
            XCTAssertEqual(target.objectID, .endingSpan(endingID), file: file, line: line)
            XCTAssertEqual(target.action, action, file: file, line: line)
            XCTAssertEqual(target.frame, frame, file: file, line: line)
            XCTAssertEqual(router.tapTarget(at: point, in: context)?.action, .select, file: file, line: line)
            XCTAssertGreaterThan(try bluePixelCount(in: raster, region: frame), 20,
                "The actual backing canvas must paint the grip at its published routing frame", file: file, line: line)
            let original = canvas.chart
            var writes = 0
            canvas.onChartChanged = { _ in writes += 1 }
            XCTAssertTrue(canvas.beginRenderedObjectMoveTouch(at: point, touchType: .pencil), file: file, line: line)
            let pan = EndingLocalityPan(point: point)
            canvas.handleRenderedObjectMovePan(pan)
            pan.simulatedState = .cancelled
            canvas.handleRenderedObjectMovePan(pan)
            XCTAssertEqual(canvas.chart, original, file: file, line: line)
            XCTAssertEqual(writes, 0, file: file, line: line)
            XCTAssertEqual(canvas.selectedEndingSpanID, endingID, file: file, line: line)
        }
    }

    private func crowdedChart(style: ChartLayoutStyle) throws -> Fixture {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        var chart = Chart.blank(title: "Crowded ending controls", measureCount: 32, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        chart.staffSystemDensity = .dense
        let ids = chart.measures.map(\.id)
        for row in chart.systems.indices {
            for index in chart.systems[row].measures.indices {
                chart.systems[row].measures[index].authoringState = .committed
                chart.systems[row].measures[index].barlineAfter = .single
            }
        }
        var rows: [[UUID: ClosedRange<Double>]] = []
        for row in 0..<4 {
            var positions: [UUID: ClosedRange<Double>] = [:]
            for column in 0..<8 {
                let lower = Double(column) / 8.0
                let upper = Double(column + 1) / 8.0
                positions[ids[row * 8 + column]] = lower...upper
            }
            rows.append(positions)
        }
        XCTAssertTrue(chart.adoptPaperMeasureLayout(rows))
        let names = ["Bbmaj7", "Dm7", "G7", "Cmaj7"]
        let source = sourceInk()
        for (index, id) in ids.enumerated() {
            let eventID = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(names[index % names.count]),
                rawInput: names[index % names.count], to: id, atFraction: 0.2))
            let location = try XCTUnwrap(chart.measureLocation(id: id))
            let event = try XCTUnwrap(chart.systems[location.systemIndex].measures[location.measureIndex]
                .chordEvents.firstIndex { $0.id == eventID })
            chart.systems[location.systemIndex].measures[location.measureIndex].chordEvents[event].sourceInkData = source
            XCTAssertNotNil(chart.addCueText("rit.", anchorMeasureID: id, position: .above, atFraction: 0.5))
        }
        let top = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[0], endMeasureID: ids[7],
            displayText: "1.", endStyle: .closed))
        _ = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[8], endMeasureID: ids[15],
            displayText: "1.", endStyle: .closed))
        let second = try XCTUnwrap(chart.addEndingSpan(.ending2, startMeasureID: ids[16], endMeasureID: ids[23],
            displayText: "2.", endStyle: .closed))
        for id in [top, second] {
            let index = try XCTUnwrap(chart.roadmapObjects.firstIndex { $0.id == id })
            chart.roadmapObjects[index].sourceInkData = source
        }
        return Fixture(chart: chart, topEndingID: top, secondEndingID: second)
    }

    private func mount(_ chart: Chart, endingID: UUID, canvasSize: CGSize, scale: CGFloat,
                       viewport: CGSize? = nil) -> Mounted {
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: canvasSize),
            chordInkRecognizer: ChordInkMaximumTrustRecognizer(), inputEnvironment: .simulator)
        canvas.recognizesChordInk = false
        canvas.chart = chart
        canvas.interactionMode = .browse
        canvas.overrideUserInterfaceStyle = .light
        let viewport = viewport ?? CGSize(width: canvasSize.width * scale, height: canvasSize.height * scale)
        let controller = UIViewController()
        controller.view = UIView(frame: CGRect(origin: .zero, size: viewport))
        controller.view.addSubview(canvas)
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
        canvas.frame.origin = .zero
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(frame: CGRect(origin: .zero, size: viewport))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        canvas.layoutIfNeeded()
        canvas.selectedEndingSpanID = endingID
        canvas.layoutIfNeeded()
        return Mounted(canvas: canvas, window: window, previous: previous)
    }

    private func pageLayout(_ canvas: LeadSheetCanvasUIKitView) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: canvas.chart, pageSize: canvas.bounds.size)
    }

    private func verticalHandle(in canvas: LeadSheetCanvasUIKitView) throws -> LeadSheetAnnotationPositionHandleView {
        try XCTUnwrap(canvas.subviews.compactMap { $0 as? LeadSheetAnnotationPositionHandleView }
            .first { !$0.isHidden && $0.accessibilityIdentifier == "annotation.move-up-or-down" })
    }

    private func screenScale(_ mounted: Mounted) -> CGFloat {
        let origin = mounted.canvas.convert(CGPoint.zero, to: mounted.window)
        let unit = mounted.canvas.convert(CGPoint(x: 1, y: 0), to: mounted.window)
        return hypot(unit.x - origin.x, unit.y - origin.y)
    }

    private func edgeDistance(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let dx = max(0, max(first.minX - second.maxX, second.minX - first.maxX))
        let dy = max(0, max(first.minY - second.maxY, second.minY - first.maxY))
        return hypot(dx, dy)
    }

    private func backingImage(_ canvas: LeadSheetCanvasUIKitView) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: canvas.bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(canvas.bounds)
            canvas.draw(canvas.bounds)
        }
    }

    private func attachCanvas(_ mounted: Mounted, name: String) throws {
        let handle = try verticalHandle(in: mounted.canvas)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: mounted.window.bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(mounted.window.bounds)
            let scale = screenScale(mounted)
            context.cgContext.scaleBy(x: scale, y: scale)
            mounted.canvas.draw(mounted.canvas.bounds)
            // Canvas drawing paints the range grips. The visible vertical
            // adjustment label is a native subview, composited at its frame.
            context.cgContext.saveGState()
            context.cgContext.translateBy(x: handle.frame.minX, y: handle.frame.minY)
            handle.layer.render(in: context.cgContext)
            context.cgContext.restoreGState()
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func bluePixelCount(in image: UIImage, region: CGRect) throws -> Int {
        let image = try XCTUnwrap(image.cgImage?.cropping(to: region.integral))
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        XCTAssertTrue(didDraw)
        return stride(from: 0, to: pixels.count, by: 4).reduce(0) {
            $0 + (Int(pixels[$1 + 2]) > Int(pixels[$1]) + 45 && pixels[$1 + 2] > 120 ? 1 : 0)
        }
    }

    private func sourceInk() -> Data {
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 25)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 10))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor), path: path,
            transform: .identity, mask: nil, randomSeed: 3)]).dataRepresentation()
    }

    private struct Fixture { let chart: Chart; let topEndingID: UUID; let secondEndingID: UUID }
    @MainActor
    private struct Mounted {
        let canvas: LeadSheetCanvasUIKitView
        let window: UIWindow
        let previous: UIWindow?
        func close() { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
    }
}

@MainActor
private final class EndingLocalityPan: UIPanGestureRecognizer {
    let point: CGPoint
    var simulatedState: UIGestureRecognizer.State = .began
    init(point: CGPoint) { self.point = point; super.init(target: nil, action: nil) }
    override var state: UIGestureRecognizer.State { get { simulatedState } set { simulatedState = newValue } }
    override func location(in view: UIView?) -> CGPoint { point }
    override func translation(in view: UIView?) -> CGPoint { .zero }
}
#endif
