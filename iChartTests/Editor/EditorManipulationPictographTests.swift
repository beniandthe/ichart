#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Native artwork, complete touch targets and ordinary canvas mutations are
/// checked together: changing the picture must not change the operation.
@MainActor
final class EditorManipulationPictographTests: XCTestCase {
    func testMoveAndHeightAreSeparateOpposingArrowsWhileLengthenHasOneContinuousShaft() throws {
        for side: CGFloat in [20, 24, 32] {
            for role in EditorManipulationPictograph.allCases {
                let image = raster(size: CGSize(width: 44, height: 44), scale: 4) { _ in
                    role.draw(in: CGRect(x: 22 - side / 2, y: 22 - side / 2, width: side, height: side), color: .black)
                }
                let pixels = try Pixels(image)
                let mask = pixels.mask { _, _, _, alpha in alpha > 128 }
                try assertGlyph(mask, role: role)
            }
        }
    }

    func testTemplateImagesActuallyTintAndKeepTheSameGlyphAgainstActiveAndInactiveBackgrounds() throws {
        for role in EditorManipulationPictograph.allCases {
            let template = role.image(pointSize: 24)
            XCTAssertEqual(template.renderingMode, .alwaysTemplate)
            for active in [false, true] {
                let imageView = UIImageView(image: template)
                imageView.frame = CGRect(x: 10, y: 10, width: 24, height: 24)
                imageView.tintColor = active ? .white : .systemBlue
                let image = raster(size: CGSize(width: 44, height: 44), scale: 4) { context in
                    (active ? UIColor.systemBlue : .white).setFill()
                    context.fill(CGRect(x: 0, y: 0, width: 44, height: 44))
                    context.cgContext.translateBy(x: 10, y: 10)
                    imageView.layer.render(in: context.cgContext)
                }
                let pixels = try Pixels(image)
                let mask = pixels.mask { red, green, blue, _ in
                    active ? min(red, min(green, blue)) > 230 : blue > 200 && red < 20 && green < 145
                }
                try assertGlyph(mask, role: role)
                let background = pixels.rgb(x: 4, y: 4)
                let foreground = try XCTUnwrap(mask.indices.first { mask.values[$0] })
                let foregroundColor = pixels.rgb(x: foreground % pixels.width, y: foreground / pixels.width)
                XCTAssertGreaterThan(contrast(foregroundColor, background), 3,
                    "Actual tinted artwork needs contrast in both button states")
            }
        }
    }

    func testEveryCornerOfTheSquareEndingGripsRoutesItsOwnActionInBothStylesAndNarrowWindows() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for viewportWidth: CGFloat in [900, 520] {
                let fixture = try fixture(style: style)
                let mounted = mount(fixture.chart, endingID: fixture.endingID, viewportWidth: viewportWidth)
                defer { mounted.close() }
                let canvas = mounted.canvas, page = layout(canvas)
                var selection = RenderedEditSelectionState()
                selection.select(.endingSpan(fixture.endingID))
                let context = RenderedEditContext(pageLayout: page, layoutStyle: style, selection: selection,
                    screenPointsPerDisplayedPoint: mounted.scale, allowsUnselectedChordMove: true)
                let controls = try XCTUnwrap(LeadSheetEndingEditOverlay.controlFrames(for: fixture.endingID, in: page,
                    screenPointsPerDisplayedPoint: mounted.scale).first)
                let length = try XCTUnwrap(controls.lengthenHandle)
                XCTAssertFalse(controls.moveHandle.intersects(length))
                for (frame, action) in [(controls.moveHandle, RenderedEditAction.move), (length, .resizeTrailing)] {
                    XCTAssertEqual(frame.width * mounted.scale, 44, accuracy: 0.001)
                    XCTAssertEqual(frame.height * mounted.scale, 44, accuracy: 0.001)
                    XCTAssertTrue(controls.paperFrame.contains(frame))
                    let glyphImage = raster(size: CGSize(width: 32, height: 32), scale: 4) { context in
                        context.cgContext.scaleBy(x: mounted.scale, y: mounted.scale)
                        context.cgContext.translateBy(x: 16 / mounted.scale - frame.midX, y: 16 / mounted.scale - frame.midY)
                        canvas.draw(canvas.bounds)
                    }
                    let painted = try Pixels(glyphImage)
                    try assertGlyph(painted.mask { red, _, blue, alpha in alpha > 128 && blue > red + 100 },
                        role: action == .move ? .moveHorizontal : .lengthen)
                    for point in probes(frame, inset: 1 / mounted.scale) {
                        let target = try XCTUnwrap(RenderedEditRouter().dragTarget(at: point, in: context))
                        XCTAssertEqual(target.objectID, .endingSpan(fixture.endingID))
                        XCTAssertEqual(target.action, action)
                        XCTAssertEqual(RenderedEditRouter().tapTarget(at: point, in: context)?.action, .select)
                        XCTAssertTrue(canvas.beginRenderedObjectMoveTouch(at: point, touchType: .pencil))
                        let pan = PictographPan(point: point)
                        canvas.handleRenderedObjectMovePan(pan)
                        pan.simulatedState = .cancelled
                        canvas.handleRenderedObjectMovePan(pan)
                        XCTAssertEqual(canvas.chart, fixture.chart)
                    }
                }
            }
        }
    }

    func testTheVisibleSharedHeightHandlePaintsVerticalArrowsAndRetainsItsWholeTargetAndAdjustment() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let fixture = try fixture(style: style)
            let mounted = mount(fixture.chart, endingID: fixture.endingID, viewportWidth: 520)
            defer { mounted.close() }
            let canvas = mounted.canvas
            for isMarker in [false, true] {
                canvas.applyParentSelectionState(selectedMeasureID: fixture.ids[1], selectedNoteSelection: nil,
                    selectedChordID: nil, selectedCommittedBarlineMeasureID: nil, selectedCueTextID: nil,
                    selectedRoadmapMarkerID: isMarker ? fixture.markerID : nil,
                    selectedEndingSpanID: isMarker ? nil : fixture.endingID)
                let handle = try XCTUnwrap(canvas.subviews.compactMap { $0 as? LeadSheetAnnotationPositionHandleView }
                    .first { !$0.isHidden })
                XCTAssertNil(handle.text, "Only the pictograph is painted; spoken semantics remain available")
                XCTAssertEqual(handle.accessibilityIdentifier, "annotation.move-up-or-down")
                XCTAssertEqual(handle.accessibilityLabel, "Move Up or Down")
                XCTAssertTrue(handle.accessibilityTraits.contains(.adjustable))
                XCTAssertEqual(handle.bounds.width * mounted.scale, 44, accuracy: 0.001)
                XCTAssertEqual(handle.bounds.height * mounted.scale, 44, accuracy: 0.001)
                let image = raster(size: CGSize(width: 44, height: 44), scale: 4) { context in
                    context.cgContext.scaleBy(x: mounted.scale, y: mounted.scale)
                    handle.draw(handle.bounds)
                }
                let pixels = try Pixels(image)
                try assertGlyph(pixels.mask { red, _, blue, alpha in alpha > 100 && blue > red + 45 }, role: .moveVertical)
                for point in probes(handle.frame, inset: 1 / mounted.scale) {
                    XCTAssertTrue(canvas.beginRenderedObjectMoveTouch(at: point, touchType: .pencil))
                    let pan = PictographPan(point: point)
                    canvas.handleRenderedObjectMovePan(pan)
                    pan.simulatedState = .cancelled
                    canvas.handleRenderedObjectMovePan(pan)
                    XCTAssertEqual(canvas.chart, fixture.chart)
                }
                var deltas: [CGFloat] = []
                handle.adjustment = { deltas.append($0) }
                handle.accessibilityIncrement()
                handle.accessibilityDecrement()
                XCTAssertEqual(deltas, [-8, 8])
            }
        }
    }

    func testPictographicCanvasGesturesCommitOnlyTheirOperationAndReopenWithFixedStaffsAndOriginalInk() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for viewportWidth: CGFloat in [900, 520] {
                for role in EditorManipulationPictograph.allCases {
                    let fixture = try fixture(style: style)
                    let mounted = mount(fixture.chart, endingID: fixture.endingID, viewportWidth: viewportWidth)
                    defer { mounted.close() }
                    let canvas = mounted.canvas, before = layout(canvas)
                    let controls = try XCTUnwrap(LeadSheetEndingEditOverlay.controlFrames(for: fixture.endingID, in: before,
                        screenPointsPerDisplayedPoint: mounted.scale).first)
                    let measures = before.systems.flatMap(\.measures)
                    let handleFrame: CGRect
                    let delta: CGPoint
                    switch role {
                    case .moveHorizontal:
                        handleFrame = controls.moveHandle
                        delta = CGPoint(x: measures[2].staffFrame.midX - measures[1].staffFrame.midX, y: 0)
                    case .lengthen:
                        handleFrame = try XCTUnwrap(controls.lengthenHandle)
                        delta = CGPoint(x: measures[3].staffFrame.maxX - measures[2].staffFrame.maxX, y: 0)
                    case .moveVertical:
                        handleFrame = try XCTUnwrap(canvas.subviews.compactMap { $0 as? LeadSheetAnnotationPositionHandleView }
                            .first { !$0.isHidden }).frame
                        delta = CGPoint(x: 0, y: -20 / mounted.scale)
                    }
                    let start = CGPoint(x: handleFrame.midX, y: handleFrame.midY)
                    var writes: [Chart] = []
                    canvas.onChartChanged = { writes.append($0) }
                    XCTAssertTrue(canvas.beginRenderedObjectMoveTouch(at: start, touchType: .pencil))
                    let pan = PictographPan(point: start)
                    canvas.handleRenderedObjectMovePan(pan)
                    pan.point = CGPoint(x: start.x + delta.x, y: start.y + delta.y)
                    pan.simulatedTranslation = delta
                    pan.simulatedState = .changed
                    canvas.handleRenderedObjectMovePan(pan)
                    XCTAssertTrue(writes.isEmpty)
                    XCTAssertEqual(canvas.chart, fixture.chart)
                    pan.simulatedState = .ended
                    canvas.handleRenderedObjectMovePan(pan)
                    XCTAssertEqual(writes.count, 1)
                    let changed = canvas.chart
                    var expected = fixture.chart
                    switch role {
                    case .moveHorizontal:
                        XCTAssertTrue(expected.updateEndingSpan(fixture.endingID, startMeasureID: fixture.ids[2], endMeasureID: fixture.ids[3]))
                    case .lengthen:
                        XCTAssertTrue(expected.updateEndingSpan(fixture.endingID, startMeasureID: fixture.ids[1], endMeasureID: fixture.ids[3]))
                    case .moveVertical:
                        let offset = try XCTUnwrap(changed.roadmapObject(id: fixture.endingID)?.verticalOffset)
                        XCTAssertLessThan(offset, 0)
                        XCTAssertTrue(LeadSheetAnnotationPositionDrag.setOffset(offset, for: .endingSpan(fixture.endingID), in: &expected))
                    }
                    expected.updatedAt = changed.updatedAt
                    XCTAssertEqual(changed, expected, "The role must not alter another action, object, measure, chord or ink archive")
                    canvas.handleRenderedObjectMovePan(pan)
                    XCTAssertEqual(writes.count, 1)
                    let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(changed))
                    XCTAssertEqual(reopened, changed)
                    XCTAssertEqual(reopened.pageHandwrittenChordData, fixture.chart.pageHandwrittenChordData)
                    XCTAssertEqual(reopened.roadmapObject(id: fixture.endingID)?.sourceInkData,
                        fixture.chart.roadmapObject(id: fixture.endingID)?.sourceInkData)
                    canvas.chart = reopened
                    canvas.selectedEndingSpanID = fixture.endingID
                    canvas.layoutIfNeeded()
                    let after = layout(canvas)
                    XCTAssertEqual(after.pages.map(\.frame), before.pages.map(\.frame))
                    XCTAssertEqual(after.systems.map(\.frame), before.systems.map(\.frame))
                    XCTAssertEqual(after.systems.flatMap(\.measures).map(\.staffFrame), measures.map(\.staffFrame))
                    XCTAssertFalse(LeadSheetEndingEditOverlay.controlFrames(for: fixture.endingID, in: after,
                        screenPointsPerDisplayedPoint: mounted.scale).isEmpty)
                }
            }
        }
    }

    private func assertGlyph(_ original: Mask, role: EditorManipulationPictograph,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let mask = role == .moveVertical ? original.transposed() : original
        let components = mask.components().filter { $0.count > 12 }
        XCTAssertEqual(components.count, role == .lengthen ? 1 : 2,
            "Move has two disconnected arrows; Lengthen joins its two heads", file: file, line: line)
        if role == .lengthen {
            let component = try XCTUnwrap(components.first, file: file, line: line)
            let bounds = mask.bounds(component)
            XCTAssertGreaterThan(bounds.width, bounds.height * 1.7, file: file, line: line)
            let centerY = Int(bounds.midY)
            let start = Int(bounds.minX) + 3, end = Int(bounds.maxX) - 3
            XCTAssertTrue((start...end).allSatisfy { x in
                (-2...2).contains { dy in mask.contains(x: x, y: centerY + dy) }
            }, "Lengthen must have an unbroken shaft between its heads", file: file, line: line)
            let third = max(1, Int(bounds.width) / 3)
            let spans = (Int(bounds.minX)..<Int(bounds.maxX)).map { x in
                let ys = component.filter { $0 % mask.width == x }.map { $0 / mask.width }
                return (ys.max() ?? 0) - (ys.min() ?? 0)
            }
            let middle = spans.dropFirst(third).dropLast(third).max() ?? 0
            for endSpan in [spans.prefix(third).max() ?? 0, spans.suffix(third).max() ?? 0] {
                XCTAssertGreaterThan(endSpan, middle + 3, "Both ends must have arrowheads broader than the shaft", file: file, line: line)
            }
        } else {
            var headDirections: [Int] = []
            for component in components {
                let bounds = mask.bounds(component)
                XCTAssertGreaterThan(bounds.width, bounds.height * 1.35,
                    "Each arrow must point along the intended axis, without a four-way arm", file: file, line: line)
                let third = max(1, Int(bounds.width) / 3)
                func breadth(_ columns: Range<Int>) -> Int {
                    columns.map { x in
                        let ys = component.filter { $0 % mask.width == x }.map { $0 / mask.width }
                        return (ys.max() ?? 0) - (ys.min() ?? 0)
                    }.max() ?? 0
                }
                let left = breadth(Int(bounds.minX)..<(Int(bounds.minX) + third))
                let right = breadth((Int(bounds.maxX) - third)..<Int(bounds.maxX))
                XCTAssertGreaterThan(abs(left - right), 3, file: file, line: line)
                headDirections.append(left > right ? -1 : 1)
            }
            XCTAssertEqual(headDirections.sorted(), [-1, 1], "The two arrows must oppose one another", file: file, line: line)
        }
    }

    private struct Fixture { var chart: Chart; let endingID: UUID; let markerID: UUID; let ids: [UUID] }
    private func fixture(style: ChartLayoutStyle) throws -> Fixture {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        var chart = Chart.blank(title: "Pictograph gesture preservation", measureCount: 8, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        let ids = chart.measures.map(\.id)
        for row in chart.systems.indices { for index in chart.systems[row].measures.indices {
            chart.systems[row].measures[index].authoringState = .committed
            chart.systems[row].measures[index].barlineAfter = .single
        } }
        var paperRows: [[UUID: ClosedRange<Double>]] = []
        for row in 0..<2 {
            var positions: [UUID: ClosedRange<Double>] = [:]
            for column in 0..<4 {
                let lower: Double = Double(column) / 4.0
                let upper: Double = Double(column + 1) / 4.0
                positions[ids[row * 4 + column]] = lower...upper
            }
            paperRows.append(positions)
        }
        XCTAssertTrue(chart.adoptPaperMeasureLayout(paperRows))
        let source = sourceInk()
        for id in ids {
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Bbmaj7"), rawInput: "Bbmaj7", to: id, atFraction: 0.2))
            let location = try XCTUnwrap(chart.measureLocation(id: id))
            chart.systems[location.systemIndex].measures[location.measureIndex].chordEvents[0].sourceInkData = source
        }
        let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[1], endMeasureID: ids[2], displayText: "1.", endStyle: .open))
        chart.roadmapObjects[try XCTUnwrap(chart.roadmapObjects.firstIndex { $0.id == endingID })].sourceInkData = source
        let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.segno, anchorMeasureID: ids[4]))
        _ = chart.setPageHandwrittenChordDrawing(source)
        XCTAssertEqual(try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart)), chart,
            "Canonical fixture bytes must already survive decode before testing an edit")
        return Fixture(chart: chart, endingID: endingID, markerID: markerID, ids: ids)
    }

    private struct Mounted {
        let canvas: LeadSheetCanvasUIKitView; let window: UIWindow; let previous: UIWindow?; let scale: CGFloat
        @MainActor func close() { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
    }
    private func mount(_ chart: Chart, endingID: UUID, viewportWidth: CGFloat) -> Mounted {
        let width = viewportWidth == 900 ? 900 : LeadSheetPageLayoutEngine.resolvedCanvasWidth(forViewportWidth: viewportWidth)
        let scale = viewportWidth / width
        let canvas = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: width, height: 1400),
            chordInkRecognizer: ChordInkMaximumTrustRecognizer(), inputEnvironment: .simulator)
        canvas.recognizesChordInk = false
        canvas.chart = chart
        canvas.interactionMode = .browse
        canvas.overrideUserInterfaceStyle = .light
        let controller = UIViewController()
        controller.view = UIView(frame: CGRect(x: 0, y: 0, width: viewportWidth, height: 1400 * scale))
        controller.view.addSubview(canvas)
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
        canvas.frame.origin = .zero
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(frame: controller.view.bounds)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        canvas.layoutIfNeeded()
        canvas.selectedEndingSpanID = endingID
        canvas.layoutIfNeeded()
        return Mounted(canvas: canvas, window: window, previous: previous, scale: scale)
    }
    private func layout(_ canvas: LeadSheetCanvasUIKitView) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: canvas.chart, pageSize: canvas.bounds.size)
    }
    private func probes(_ frame: CGRect, inset: CGFloat) -> [CGPoint] {
        [CGPoint(x: frame.midX, y: frame.midY)] + [frame.minX + inset, frame.maxX - inset].flatMap { x in
            [frame.minY + inset, frame.maxY - inset].map { CGPoint(x: x, y: $0) }
        }
    }
    private func raster(size: CGSize, scale: CGFloat, draw: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = scale; format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image(actions: draw)
    }
    private func contrast(_ first: [Double], _ second: [Double]) -> Double {
        func luminance(_ rgb: [Double]) -> Double {
            zip(rgb, [0.2126, 0.7152, 0.0722]).reduce(0) { result, pair in
                let value = pair.0 / 255
                return result + (value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)) * pair.1
            }
        }
        let a = luminance(first), b = luminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    private func sourceInk() -> Data {
        let path = PKStrokePath(controlPoints: [CGPoint(x: 20, y: 20), CGPoint(x: 35, y: 30)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 100))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: 3)]).dataRepresentation()
    }

    private struct Pixels {
        let width: Int; let height: Int; let values: [UInt8]
        init(_ image: UIImage) throws {
            let cg = try XCTUnwrap(image.cgImage)
            width = cg.width; height = cg.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let success = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: cg.width, height: cg.height,
                    bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height)); return true
            }
            XCTAssertTrue(success); values = bytes
        }
        func rgb(x: Int, y: Int) -> [Double] { (0..<3).map { Double(values[(y * width + x) * 4 + $0]) } }
        func mask(_ predicate: (Int, Int, Int, Int) -> Bool) -> Mask {
            var includedPixels: [Bool] = []
            includedPixels.reserveCapacity(values.count / 4)
            for offset in stride(from: 0, to: values.count, by: 4) {
                let red: Int = Int(values[offset])
                let green: Int = Int(values[offset + 1])
                let blue: Int = Int(values[offset + 2])
                let alpha: Int = Int(values[offset + 3])
                let isIncluded: Bool = predicate(red, green, blue, alpha)
                includedPixels.append(isIncluded)
            }
            return Mask(width: width, height: height, values: includedPixels)
        }
    }
    private struct Mask {
        let width: Int; let height: Int; let values: [Bool]
        var indices: Range<Int> { values.indices }
        func contains(x: Int, y: Int) -> Bool { x >= 0 && y >= 0 && x < width && y < height && values[y * width + x] }
        func transposed() -> Mask {
            Mask(width: height, height: width, values: (0..<width).flatMap { x in (0..<height).map { y in values[y * width + x] } })
        }
        func bounds(_ component: [Int]) -> CGRect {
            let xs = component.map { $0 % width }, ys = component.map { $0 / width }
            let minX = xs.min() ?? 0, minY = ys.min() ?? 0
            return CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX + 1, height: (ys.max() ?? 0) - minY + 1)
        }
        func components() -> [[Int]] {
            var visited = Set<Int>(), result: [[Int]] = []
            for start in values.indices where values[start] && !visited.contains(start) {
                var queue = [start], cursor = 0
                visited.insert(start)
                while cursor < queue.count {
                    let next = queue[cursor]; cursor += 1
                    for dy in -1...1 { for dx in -1...1 {
                        let x = next % width + dx, y = next / width + dy, index = y * width + x
                        if contains(x: x, y: y) && visited.insert(index).inserted { queue.append(index) }
                    } }
                }
                result.append(queue)
            }
            return result
        }
    }
}

@MainActor
private final class PictographPan: UIPanGestureRecognizer {
    var point: CGPoint; var simulatedState: UIGestureRecognizer.State = .began; var simulatedTranslation: CGPoint = .zero
    init(point: CGPoint) { self.point = point; super.init(target: nil, action: nil) }
    override var state: UIGestureRecognizer.State { get { simulatedState } set { simulatedState = newValue } }
    override var numberOfTouches: Int { 1 }
    override func location(in view: UIView?) -> CGPoint { point }
    override func translation(in view: UIView?) -> CGPoint { simulatedTranslation }
}
#endif
