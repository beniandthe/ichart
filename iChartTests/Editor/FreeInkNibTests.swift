#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import XCTest
@testable import iChart

final class FreeInkNibTests: XCTestCase {
    func testLiveGuideRespondsToPressureOnlyOnExpressivePens() {
        for style in FreeInkPenStyle.allCases {
            let settings = FreeInkPenSettings(style: style, width: 3)
            let light = FreeInkNib.guideWidth(settings: settings, force: 0.25)
            let neutral = FreeInkNib.guideWidth(settings: settings, force: nil)
            let firm = FreeInkNib.guideWidth(settings: settings, force: 3)
            XCTAssertEqual(neutral, FreeInkNib.guideWidth(settings: settings, force: 1))
            if style == .monoline {
                XCTAssertEqual(light, firm)
                XCTAssertEqual(light, 3)
            } else {
                XCTAssertGreaterThan(light, 0)
                XCTAssertLessThan(light, neutral)
                XCTAssertLessThan(neutral, firm)
            }
            if style == .fountainPen {
                XCTAssertLessThan(neutral, CGFloat(settings.width))
                XCTAssertGreaterThan(neutral, 2)
            }
        }
    }

    @MainActor
    func testSameWidthPensPaintDistinctCrossbarsAndStemsAfterLiftAndReopen() throws {
        // The practice pad captures the same source pen for every style.
        // Exercise both a matched touch and the late/native replay path.
        for force: CGFloat? in [nil, 0.01, 1] {
            for vertical in [false, true] {
                let raw = lightStroke(style: .chartPen, width: 2.5, force: force ?? 0, vertical: vertical)
                for style in FreeInkPenStyle.allCases {
                    let settings = FreeInkPenSettings(style: style, width: 2.8)
                    let contact = HandwritingContact(settings: settings)
                    for p in raw.path {
                        contact.append(p.location, at: p.timeOffset, force: force == nil ? nil : p.force)
                    }
                    let diameter = contact.width(at: 48)
                    switch style {
                    case .monoline:
                        XCTAssertEqual(diameter, 2.8, accuracy: 0.01)
                    case .chartPen:
                        XCTAssertGreaterThan(diameter, 3.2)
                        XCTAssertLessThan(diameter, 3.8)
                    case .fountainPen:
                        if vertical { XCTAssertGreaterThan(diameter, 3.85) }
                        else { XCTAssertLessThan(diameter, 1.6) }
                    }
                    let lifted = try XCTUnwrap(contact.stroke(for: raw, using: settings))
                    let replay = HandwritingPenSample(raw: raw, pen: .practiceCapture)
                    let late = try XCTUnwrap(replay.replay(with: settings))
                    XCTAssertEqual(lifted.path.map(\.size), late.path.map(\.size))
                    let drawing = PKDrawing(strokes: [lifted])
                    let reopened = try PKDrawing(data: drawing.dataRepresentation())
                    for ink in [drawing, reopened] {
                        let context = "\(style.rawValue), force \(String(describing: force)), vertical \(vertical)"
                        try assertLineVisible(ink, context: context, diameter: diameter, vertical: vertical)
                    }
                }
            }
        }
    }

    /// Keep actual PencilKit output for visual comparisons. All cells use
    /// identical source paths, contact times and force, even after reopening.
    @MainActor
    func testReopenedPensOnIdenticalCurvedSource() throws {
        let box = CGRect(x: 0, y: 0, width: 178, height: 68)
        func sample(_ count: Int, _ point: (CGFloat) -> CGPoint) -> PKStroke {
            let path = (0...count).map { i in
                PKStrokePoint(location: point(CGFloat(i)), timeOffset: Double(i) / 180,
                    size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black),
                path: PKStrokePath(controlPoints: path, creationDate: Date()))
        }
        let raw = [
            sample(36) { CGPoint(x: 28, y: 16 + $0) },
            sample(36) { CGPoint(x: 10 + $0, y: 34) },
            sample(104) { x in
                let y = 34 - 17 * sin(x * .pi / 52) + 1.6 * sin(x * .pi / 5.2)
                return CGPoint(x: 60 + x, y: y)
            }
        ]
        let levels = [0.0, 0.5, 1.0]
        var images: [UIImage] = []
        for style in FreeInkPenStyle.allCases {
            var previousHeight = CGFloat.infinity
            var previousWidthVariation = CGFloat.infinity
            for level in levels {
                let pen = FreeInkPenSettings(style: style, width: 2.8, stabilization: level)
                let painted = try raw.map { try XCTUnwrap(FreeInkStabilization.styled($0, settings: pen)) }
                let reopened = try PKDrawing(data: PKDrawing(strokes: painted).dataRepresentation())
                let curve = try XCTUnwrap(reopened.strokes.last)
                let peak = try XCTUnwrap(curve.path.map { abs($0.location.y - 34) }.max())
                XCTAssertLessThan(peak, previousHeight)
                previousHeight = peak
                if style == .fountainPen {
                    // Removing jitter from the line must remove its impression
                    // on the outline as well, even after a PencilKit round trip.
                    let widths = curve.path.map { $0.size.width }
                    let variation = zip(widths, widths.dropFirst()).reduce(CGFloat.zero) {
                        $0 + abs($1.1 - $1.0)
                    }
                    XCTAssertLessThan(variation, previousWidthVariation)
                    previousWidthVariation = variation
                }
                UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                    images.append(reopened.image(from: box, scale: 3))
                }
            }
        }
        let size = CGSize(width: 702, height: 302)
        let sheet = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let text: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: UIColor.black
            ]
            "Pen at 2.8 pt".draw(at: CGPoint(x: 18, y: 19), withAttributes: text)
            for (column, level) in levels.enumerated() {
                let x = CGFloat(148 + column * 178)
                "Stabilization \(Int(level * 100))%".draw(at: CGPoint(x: x + 16, y: 19), withAttributes: text)
                for (row, style) in FreeInkPenStyle.allCases.enumerated() {
                    let y = CGFloat(55 + row * 80)
                    if column == 0 { style.displayName.draw(at: CGPoint(x: 18, y: y + 24), withAttributes: text) }
                    images[row * levels.count + column].draw(at: CGPoint(x: x, y: y))
                }
            }
        }
        let attachment = XCTAttachment(image: sheet)
        attachment.name = "Reopened pen comparison"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testMinimumLineWidthStaysVisibleAfterLiftAndDrawingRoundTrip() throws {
        for style in FreeInkPenStyle.allCases {
            for amount: Double in [0, 1] {
                let pen = FreeInkPenSettings(style: style, width: FreeInkPenSettings.widthRange.lowerBound,
                    pressureSmoothing: amount, taper: amount, pressureSensitivity: amount)
                let host = UIView(frame: CGRect(x: 0, y: 0, width: 120, height: 32))
                let canvas = PKCanvasView(frame: host.bounds)
                host.addSubview(canvas)
                canvas.tool = pen.tool
                let guide = FreeInkLiveGuide(canvas: canvas)
                defer { guide.cancelPreview() }
                var session = FreeInkStrokeSession()
                session.begin(in: canvas, settings: pen)
                XCTAssertTrue(guide.begin(settings: pen))
                let raw = lightStroke(style: style, width: CGFloat(pen.width), force: 0)
                for p in raw.path {
                    guide.append(p.location, at: p.timeOffset, force: p.force)
                }
                guide.render()
                let layer = try XCTUnwrap(host.subviews.last?.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.last)
                let path = try XCTUnwrap(layer.path)
                let previewDiameter = path.boundingBoxOfPath.height
                XCTAssertGreaterThanOrEqual(previewDiameter, 0.99)
                guide.finishPreview()
                session.end()
                // PencilKit may deliver this mark after the contact ends.
                canvas.drawing = PKDrawing(strokes: [raw])
                canvas.drawing = try XCTUnwrap(session.settledDrawing(in: canvas, guide: guide))
                guide.didRender(canvas)
                XCTAssertNil(canvas.layer.mask)
                let context = "\(style.rawValue), sensitivity \(amount)"
                let lifted = canvas.drawing
                let restored = try PKDrawing(data: lifted.dataRepresentation())
                // PencilKit may store constant-width Monoline as a pen.
                XCTAssertEqual(lifted.strokes.first?.ink.inkType, style.inkType, context)
                for drawing in [lifted, restored] {
                    let stroke = try XCTUnwrap(drawing.strokes.first)
                    XCTAssertGreaterThanOrEqual(stroke.path[48].size.width, 2.49, context)
                    XCTAssertGreaterThanOrEqual(stroke.path[0].size.width, 2.17, context)
                    try assertLineVisible(drawing, context: context, diameter: previewDiameter)
                }
            }
        }
    }

    @MainActor
    func testPracticeStrokeRemainsVisibleWhenSlidersMoveAllTheWayLeft() async throws {
        let capture = FreeInkPenSettings.practiceCapture
        let pad = FreeInkPracticeCanvas.Coordinator(settings: capture)
        let canvas = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 120, height: 32))
        canvas.tool = capture.tool
        pad.guide = FreeInkLiveGuide(canvas: canvas)
        let original = lightStroke(style: .chartPen, width: 0.55, force: 0.01)
        pad.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = PKDrawing(strokes: [original])
        pad.canvasViewDidEndUsingTool(canvas)
        for style in FreeInkPenStyle.allCases {
            let minimum = FreeInkPenSettings(style: style, width: FreeInkPenSettings.widthRange.lowerBound)
            pad.update(canvas, settings: minimum, showsOriginal: false)
            let replay = try XCTUnwrap(pad.scheduledReplay)
            await replay.value
            XCTAssertEqual(canvas.drawing.strokes.first?.ink.inkType, style.inkType)
            let diameter = FreeInkNib.guideWidth(settings: minimum, force: 0.01)
            try assertLineVisible(canvas.drawing, context: "Minimum width practice \(style.rawValue)", diameter: diameter)
        }
        pad.update(canvas, settings: capture, showsOriginal: true)
        XCTAssertEqual(canvas.drawing.strokes.first?.path.map(\.size), original.path.map(\.size))
    }

    @MainActor
    func testThinNativeFallbackIsVisibleWithoutChangingPreviouslySavedInk() throws {
        let pen = FreeInkPenSettings(style: .fountainPen, width: FreeInkPenSettings.widthRange.lowerBound)
        let raw = lightStroke(style: .fountainPen, width: 0.18, force: 0.01)
        let canvas = PKCanvasView()
        let earlier = PKDrawing(strokes: [raw])
        canvas.drawing = earlier
        var session = FreeInkStrokeSession()
        session.begin(in: canvas, settings: pen)
        let fresh = lightStroke(style: .fountainPen, width: 0.2, force: 0.01)
        canvas.drawing = earlier.appending(PKDrawing(strokes: [fresh]))
        session.end()
        let lifted = try XCTUnwrap(session.settledDrawing(in: canvas))
        XCTAssertEqual(lifted.strokes[0].path.map(\.size), raw.path.map(\.size))
        let newInk = PKDrawing(strokes: [lifted.strokes[1]])
        try assertLineVisible(newInk, context: "Native fallback after lift")
        try assertLineVisible(PKDrawing(data: newInk.dataRepresentation()), context: "Native fallback after reopen")
    }

    private func lightStroke(style: FreeInkPenStyle, width: CGFloat, force: CGFloat, vertical: Bool = false) -> PKStroke {
        let points = (0...96).map { index in
            let position = vertical ? CGPoint(x: 16, y: 12 + index) : CGPoint(x: 12 + index, y: 16)
            return PKStrokePoint(location: position, timeOffset: Double(index) / 180,
                size: CGSize(width: width, height: width), opacity: 1, force: force,
                azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(style.inkType, color: .black),
                        path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }

    @MainActor
    private func assertLineVisible(_ drawing: PKDrawing, context: String, diameter: CGFloat = 1,
                                   vertical: Bool = false, scale: CGFloat = 2, file: StaticString = #filePath, line: UInt = #line) throws {
        // Measure the ink itself in a fixed crop. A nonempty path or positive
        // renderBounds alone does not prove that PencilKit painted the mark.
        let region = vertical ? CGRect(x: 8, y: 30, width: 16, height: 60)
                              : CGRect(x: 30, y: 8, width: 60, height: 16)
        // iChart displays dark notation on light paper in both app themes.
        var raster: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            raster = drawing.image(from: region, scale: scale)
        }
        let image = try XCTUnwrap(raster?.cgImage)
        var pixels = [UInt8](repeating: 255, count: image.width * image.height)
        try pixels.withUnsafeMutableBytes { bytes in
            let cg = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
            let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            cg.setFillColor(gray: 1, alpha: 1)
            cg.fill(rect)
            cg.draw(image, in: rect)
        }
        let length = vertical ? image.height : image.width
        let breadth = vertical ? image.width : image.height
        let covered = (0..<length).filter { i in
            (0..<breadth).contains { j in
                pixels[vertical ? i * image.width + j : j * image.width + i] < 155
            }
        }
        let mass = Double(pixels.reduce(0) { $0 + 255 - Int($1) }) / Double(length) / 255 / Double(scale)
        XCTAssertGreaterThan(covered.count, length * 9 / 10, context, file: file, line: line)
        XCTAssertEqual(mass, Double(diameter), accuracy: 0.2, context, file: file, line: line)
    }

    @MainActor
    func testFountainPenKeepsMinimumWidthAtDifferentPencilAngles() throws {
        let target = FreeInkPenSettings(style: .fountainPen, width: 1, pressureSensitivity: 1)
        let raw = lightStroke(style: .fountainPen, width: 1, force: 0.01)
        for angle: CGFloat in [0, .pi / 4, .pi / 2] {
            let contact = HandwritingContact(settings: target)
            for p in raw.path {
                contact.append(p.location, at: p.timeOffset, force: p.force, azimuth: angle, altitude: .pi / 4)
            }
            let stroke = try XCTUnwrap(contact.stroke(for: raw, using: target))
            let lifted = PKDrawing(strokes: [stroke])
            for drawing in [lifted, try PKDrawing(data: lifted.dataRepresentation())] {
                try assertLineVisible(drawing, context: "Fountain Pen angle \(angle)")
            }
        }
    }

    func testSmoothingRespondsToSuddenChangesWithoutAnticipatingThem() {
        let raw = samples([0, 10, 20, 30, 40, 50, 60], peak: 3)
        for ink in [PKInkingTool.InkType.pen, .fountainPen] {
            var points = raw
            XCTAssertTrue(FreeInkNib.apply(to: &points, inkType: ink, pressureSmoothing: 1, taper: 0))
            XCTAssertEqual(points.prefix(3).map(\.size), raw.prefix(3).map(\.size))
            XCTAssertGreaterThan(points[3].size.width, 2)
            XCTAssertLessThan(points[3].size.width, raw[3].size.width)
            XCTAssertLessThan(points[4].size.width, points[3].size.width)
            XCTAssertGreaterThan(points[4].size.width, points[5].size.width)
            var gentle = raw
            XCTAssertTrue(FreeInkNib.apply(to: &gentle, inkType: ink, pressureSmoothing: 0.5, taper: 0))
            XCTAssertGreaterThan(gentle[3].size.width, points[3].size.width)
        }
        var monoline = raw
        XCTAssertFalse(FreeInkNib.apply(to: &monoline, inkType: .monoline,
            pressureSmoothing: 1, taper: 0, pressureSensitivity: 1))
        XCTAssertEqual(monoline.map(\.size), raw.map(\.size))
    }

    func testResponseTimingIsIndependentOfSampleRate() {
        func stepResponse(sampleCount: Int) -> CGSize {
            var response = FreeInkNib.PressureResponse(inkType: .pen, smoothing: 1, sensitivity: 0)
            var size = response.adjusted(CGSize(width: 1, height: 2), force: 1, at: 0)
            for i in 1...sampleCount {
                size = response.adjusted(CGSize(width: 3, height: 6), force: 1, at: 0.05 * Double(i) / Double(sampleCount))
            }
            return size
        }
        let slow = stepResponse(sampleCount: 3)
        let fast = stepResponse(sampleCount: 12)
        XCTAssertGreaterThan(slow.width, 1)
        XCTAssertLessThan(slow.width, 3)
        XCTAssertEqual(slow.width, fast.width, accuracy: 0.00001)
        XCTAssertEqual(slow.height, fast.height, accuracy: 0.00001)
    }

    func testSensitivityAmplifiesPressureAroundNeutralAndPreservesForce() {
        let raw = samples([0, 10, 20, 30, 40], forces: [0.25, 0.5, 1, 2, 3])
        for ink in [PKInkingTool.InkType.pen, .fountainPen] {
            var points = raw
            XCTAssertTrue(FreeInkNib.apply(to: &points, inkType: ink, pressureSmoothing: 0,
                                           taper: 0, pressureSensitivity: 1))
            XCTAssertLessThan(points[0].size.width, raw[0].size.width)
            XCTAssertEqual(points[2].size, raw[2].size)
            XCTAssertGreaterThan(points[4].size.width, raw[4].size.width)
            XCTAssertEqual(points.map(\.force), raw.map(\.force))
        }
        var unsupported = samples([0, 10, 20], forces: [0, 0, 0])
        XCTAssertFalse(FreeInkNib.apply(to: &unsupported, inkType: .pen, pressureSmoothing: 0,
                                        taper: 0, pressureSensitivity: 1))
    }

    @MainActor
    func testLiveGuideRespondsToSensitivityAndSmoothingBeforeLift() throws {
        func thickness(_ settings: FreeInkPenSettings, forces: [CGFloat]) throws -> CGFloat {
            let host = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
            let canvas = PKCanvasView(frame: host.bounds)
            canvas.tool = settings.tool
            host.addSubview(canvas)
            let guide = FreeInkLiveGuide(canvas: canvas)
            XCTAssertTrue(guide.begin(settings: settings))
            defer { guide.cancelPreview() }
            for (i, force) in forces.enumerated() {
                guide.append(CGPoint(x: 10 + 8 * i, y: 30), at: Double(i) / 120, force: force)
                guide.render()
            }
            let paper = try XCTUnwrap(host.subviews.last as? PKCanvasView)
            let trace = try XCTUnwrap(paper.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.last?.path)
            XCTAssertTrue(canvas.drawing.strokes.isEmpty)
            return trace.boundingBoxOfPath.height
        }

        for style in [FreeInkPenStyle.chartPen, .fountainPen] {
            let native = FreeInkPenSettings(style: style, streamLine: 0.2)
            let sensitive = FreeInkPenSettings(style: style, pressureSensitivity: 1)
            let smoothed = FreeInkPenSettings(style: style, pressureSmoothing: 1, pressureSensitivity: 1)
            let sudden: [CGFloat] = [1, 1, 1, 3, 1, 1]
            let peak = try thickness(sensitive, forces: sudden)
            XCTAssertGreaterThan(peak, try thickness(native, forces: sudden))
            XCTAssertLessThan(try thickness(smoothed, forces: sudden), peak)
            XCTAssertEqual(try thickness(sensitive, forces: [3, 3]),
                           try thickness(native, forces: [3, 3]), accuracy: 0.001)
        }
    }

    func testStartAndEndTaperControlEachTipIndependently() {
        for style in FreeInkPenStyle.allCases {
            let raw = samples([0, 5, 20, 35, 40])
            var leading = raw
            var trailing = raw
            XCTAssertTrue(FreeInkNib.apply(to: &leading, inkType: style.inkType, pressureSmoothing: 0,
                                           taper: 1, endTaper: 0))
            XCTAssertTrue(FreeInkNib.apply(to: &trailing, inkType: style.inkType, pressureSmoothing: 0,
                                           taper: 0, endTaper: 1))
            XCTAssertLessThan(leading[0].size.width, raw[0].size.width)
            XCTAssertEqual(leading.suffix(3).map(\.size), raw.suffix(3).map(\.size))
            XCTAssertEqual(trailing.map(\.size), leading.reversed().map(\.size))
        }
    }

    func testLinkedTaperUsesDistanceAndLeavesTheMiddleAtFullWidth() {
        let raw = samples([0, 1, 2, 5, 10, 40, 70, 75, 80])
        for style in FreeInkPenStyle.allCases {
            var points = raw
            XCTAssertTrue(FreeInkNib.apply(to: &points, inkType: style.inkType, pressureSmoothing: 0, taper: 1))
            let widths = points.map { $0.size.width }
            XCTAssertGreaterThan(widths[0], 0)
            XCTAssertLessThan(widths[0], widths[3])
            XCTAssertLessThan(widths[3], widths[4])
            XCTAssertLessThan(widths[4], widths[5])
            XCTAssertEqual(points[5].size, raw[5].size)
            XCTAssertEqual(points[0].size, points[8].size)
            XCTAssertEqual(points[3].size, points[7].size)
            XCTAssertEqual(points[4].size, points[6].size)
        }
        var shorter = samples([0, 5, 10, 15, 20])
        XCTAssertTrue(FreeInkNib.apply(to: &shorter, inkType: .pen, pressureSmoothing: 0, taper: 1))
        XCTAssertGreaterThan(shorter[0].size.width, 1)
        XCTAssertLessThan(shorter[0].size.width, 2)
    }

    func testSmallMarksAndDisabledControlsPreserveSizes() {
        for raw in [samples([0]), samples([0, 5, 10], peak: 1), samples([0, 3, 0, 3, 0, 3, 0], peak: 2)] {
            var points = raw
            XCTAssertFalse(FreeInkNib.apply(to: &points, inkType: .pen, pressureSmoothing: 1, taper: 1, endTaper: 0.5, pressureSensitivity: 1))
            XCTAssertEqual(points.map(\.size), raw.map(\.size))
        }
        var line = samples([0, 10, 20, 30, 40], peak: 2)
        XCTAssertFalse(FreeInkNib.apply(to: &line, inkType: .pen, pressureSmoothing: 0, taper: 0))
    }

    func testCombinedControlsOnlyChangeFootprint() {
        let raw = samples([0, 8, 16, 24, 32], peak: 2)
        var adjusted = raw
        XCTAssertTrue(FreeInkNib.apply(to: &adjusted, inkType: .fountainPen, pressureSmoothing: 1, taper: 0.6))
        XCTAssertLessThan(adjusted[0].size.width, raw[0].size.width)
        XCTAssertLessThan(adjusted[2].size.width, raw[2].size.width)
        XCTAssertEqual(adjusted.count, raw.count)
        var previousWidth: CGFloat = raw[0].size.width
        for (index, before) in raw.enumerated() {
            let after = adjusted[index]
            XCTAssertEqual(before.location, after.location)
            XCTAssertEqual(before.timeOffset, after.timeOffset)
            XCTAssertEqual(before.force, after.force)
            XCTAssertEqual(before.opacity, after.opacity)
            XCTAssertEqual(before.azimuth, after.azimuth, accuracy: 0.00005)
            XCTAssertEqual(before.altitude, after.altitude, accuracy: 0.00005)
            // Compare against the expected nib before PencilKit rounds the
            // size. Reading that size back first would round it a second time.
            if index > 0 {
                let elapsed = before.timeOffset - raw[index - 1].timeOffset
                previousWidth = before.size.width + (previousWidth - before.size.width) * CGFloat(exp(-elapsed / 0.03))
            }
            let width = previousWidth * (index == 0 || index == raw.count - 1 ? 0.52 : 1)
            let native = PKStrokePoint(location: before.location, timeOffset: before.timeOffset,
                size: CGSize(width: width, height: width / 2), opacity: before.opacity, force: before.force,
                azimuth: before.azimuth, altitude: before.altitude, secondaryScale: before.secondaryScale)
            XCTAssertEqual(after.size, native.size)
            XCTAssertEqual(native.secondaryScale, after.secondaryScale)
            XCTAssertEqual(before.secondaryScale, after.secondaryScale, accuracy: CGFloat(Float.ulpOfOne))
        }
    }

    private func samples(_ positions: [CGFloat], peak: Int? = nil, forces: [CGFloat]? = nil) -> [PKStrokePoint] {
        positions.enumerated().map { index, x in
            let width: CGFloat = index == peak ? 6 : 2
            return PKStrokePoint(location: CGPoint(x: x, y: 30), timeOffset: Double(index) / 120,
                size: CGSize(width: width, height: width / 2), opacity: 0.9,
                force: forces?[index] ?? (0.3 + CGFloat(index) / 100), azimuth: 0.2, altitude: 1.1, secondaryScale: 0.8)
        }
    }
}
#endif
