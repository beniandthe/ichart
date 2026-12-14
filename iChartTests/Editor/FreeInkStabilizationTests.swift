#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import XCTest
@testable import iChart

@MainActor
final class FreeInkStabilizationTests: XCTestCase {
    func testSavedSmoothingAndBothTapersAreLiveAndNewOptionsAreIndependent() {
        XCTAssertEqual(FreeInkPenSettings.smoothingKey, "iChartFreeInkStabilization")
        XCTAssertNotEqual(FreeInkPenSettings.stabilizationKey, FreeInkPenSettings.smoothingKey)
        XCTAssertTrue(FreeInkPenSettings(smoothing: 1).adjustsPath)
        XCTAssertFalse(FreeInkPenSettings(expression: 1).adjustsPath)
        XCTAssertFalse(FreeInkPenSettings(taper: 1, endTaper: 0).adjustsPath)
        XCTAssertFalse(FreeInkPenSettings(pressureSmoothing: 1, pressureSensitivity: 1).adjustsPath)
        XCTAssertEqual(FreeInkPenSettings(taper: 0.7).endTaper, 0.7)
        XCTAssertEqual(FreeInkPenSettings(taper: 0.7, endTaper: 0).endTaper, 0)
        XCTAssertTrue(FreeInkPenSettings(streamLine: 0.01).adjustsPath)
        XCTAssertTrue(FreeInkPenSettings(motionFiltering: 0.01).adjustsPath)
    }

    func testFinishingRangeHandlesBroadWobbleAtFullStrength() throws {
        let points = (0...200).map { CGPoint(x: CGFloat($0), y: 60 + 3 * sin(CGFloat($0) * .pi / 20)) }
        let raw = stroke(points)
        let light = try XCTUnwrap(FreeInkStabilization.processed(raw, settings: .init(smoothing: 0.35)))
        let full = try XCTUnwrap(FreeInkStabilization.processed(raw, settings: .init(smoothing: 1)))
        XCTAssertGreaterThan(light.path[90].location.y, 62.5)
        XCTAssertLessThan(full.path[90].location.y, 61.2)
        XCTAssertGreaterThanOrEqual(full.path[90].location.y, 60)
    }

    func testFilteringTrimsAnIsolatedBumpRegardlessOfSpeedAndExpressionBringsSomeBack() throws {
        let input = (0...60).map { CGPoint(x: $0, y: $0 == 30 ? 5 : 0) }
        func peak(_ rate: Double, _ expression: Double) throws -> CGFloat {
            let output = try XCTUnwrap(FreeInkStabilization.processed(stroke(input, rate: rate),
                settings: .init(motionFiltering: 0.9, expression: expression)))
            return output.path[30].location.y
        }
        let slow = try peak(40, 0)
        XCTAssertLessThan(slow, 1)
        XCTAssertEqual(slow, try peak(400, 0), accuracy: 0.001)
        XCTAssertGreaterThan(try peak(100, 1), slow + 1)
        XCTAssertLessThan(try peak(100, 1), 5)
    }

    func testFilteringLeavesBothSidesOfAnIsolatedBumpFlat() {
        let raw = stroke((0...120).map { CGPoint(x: $0, y: $0 == 60 ? 5 : 0) })
        var peak: CGFloat = 5
        for strength in [0.25, 0.5, 0.75, 1] {
            let path = (FreeInkStabilization.processed(raw, settings: .init(motionFiltering: strength)) ?? raw).path
            let outside = path.indices.filter { $0 != 60 }.map { abs(path[$0].location.y) }.max()
            XCTAssertEqual(outside ?? .infinity, 0, accuracy: 0.001, "Filtering \(strength)")
            XCTAssertGreaterThanOrEqual(path[60].location.y, 0)
            XCTAssertLessThanOrEqual(path[60].location.y, peak)
            peak = path[60].location.y
        }
        XCTAssertLessThan(peak, 1)
    }

    func testFilteringDoesNotInvertOrOvershootBroadCurves() {
        let raw = reviewWave(amplitude: 3, period: 40, rate: 800)
        for strength in [0.25, 0.5, 0.75, 1] {
            let path = (FreeInkStabilization.processed(raw, settings: .init(motionFiltering: strength)) ?? raw).path
            for i in [30, 50, 70, 90] {
                let fraction = path[i].location.y / raw.path[i].location.y
                XCTAssertTrue((0...1).contains(fraction), "Filtering \(strength), extremum \(i): \(fraction)")
            }
        }
    }

    func testIncreasingMotionFilteringNeverRestoresFineShake() {
        for rate in [80.0, 800.0] {
            let raw = reviewWave(amplitude: 1, period: 6, rate: rate)
            for stabilization in [0.0, 1.0] {
                var previous = interiorRMS(raw)
                for strength in [0.0, 0.25, 0.5, 0.75, 1] {
                    let settings = FreeInkPenSettings(stabilization: stabilization, motionFiltering: strength)
                    let rms = interiorRMS(FreeInkStabilization.processed(raw, settings: settings) ?? raw)
                    XCTAssertLessThanOrEqual(rms, previous + 0.001,
                        "Rate \(rate), stabilization \(stabilization), filtering \(strength)")
                    previous = rms
                }
                XCTAssertLessThan(previous, interiorRMS(raw))
            }
        }
    }

    func testExpressionOnlyRestoresMotionRemovedByFiltering() {
        let raw = stroke((0...120).map { CGPoint(x: $0, y: $0 == 60 ? 5 : 0) })
        func peak(_ filtering: Double, _ expression: Double) -> CGFloat {
            let settings = FreeInkPenSettings(streamLine: 0.3, motionFiltering: filtering, expression: expression)
            return (FreeInkStabilization.processed(raw, settings: settings) ?? raw).path[60].location.y
        }
        let guided = peak(0, 0)
        XCTAssertEqual(peak(0, 1), guided)
        for strength in [0.5, 1.0] {
            XCTAssertGreaterThan(peak(strength, 1), peak(strength, 0))
            XCTAssertLessThan(peak(strength, 1), guided)
        }
    }

    func testFinishingCannotBringBackWobbleRemovedByFullStabilization() {
        let raw = reviewWave(amplitude: 3, period: 40, rate: 800)
        let guided = interiorRMS(FreeInkStabilization.processed(raw, settings: .init(stabilization: 1)) ?? raw)
        XCTAssertLessThan(guided, interiorRMS(raw))
        for strength in [0.25, 0.5, 0.75, 1] {
            let settings = FreeInkPenSettings(stabilization: 1, smoothing: strength)
            let rms = interiorRMS(FreeInkStabilization.processed(raw, settings: settings) ?? raw)
            XCTAssertLessThanOrEqual(rms, guided + 0.001, "Smoothing \(strength)")
        }
    }

    func testCombinedPathControlsKeepATightLoopOpenInside() {
        let raw = stroke((0...40).map { index in
            let angle = CGFloat(index % 40) * .pi / 20
            return CGPoint(x: 6 * cos(angle), y: 6 * sin(angle))
        }, rate: 800)
        let settings = FreeInkPenSettings(stabilization: 1, smoothing: 1, streamLine: 1, motionFiltering: 1)
        let path = (FreeInkStabilization.processed(raw, settings: settings) ?? raw).path
        XCTAssertEqual(path.first?.location, raw.path.first?.location)
        XCTAssertEqual(path.last?.location, raw.path.last?.location)
        // At each quarter turn the nib should still clear the center.
        XCTAssertGreaterThan(path[10].location.y, path[10].size.height / 2)
        XCTAssertLessThan(path[20].location.x, -path[20].size.width / 2)
        XCTAssertLessThan(path[30].location.y, -path[30].size.height / 2)
    }

    // Match the synthetic samples and interior measurement window in docs/free-ink-pen-review.md.
    private func reviewWave(amplitude: CGFloat, period: CGFloat, rate: Double) -> PKStroke {
        stroke((0...120).map { index in
            let x = CGFloat(index)
            return CGPoint(x: x, y: amplitude * sin(x * 2 * .pi / period))
        }, rate: rate)
    }

    private func interiorRMS(_ stroke: PKStroke) -> CGFloat {
        let samples = 20...100
        let squares = samples.reduce(CGFloat.zero) { total, index in
            let y = stroke.path[index].location.y
            return total + y * y
        }
        return (squares / CGFloat(samples.count)).squareRoot()
    }

    func testLiveCombinedFiltersNeverReviseSettledPointsAtUnevenSpeeds() {
        let settings = FreeInkPenSettings(stabilization: 0.85, streamLine: 1, motionFiltering: 0.8)
        let live = FreeInkLivePath(settings: settings)
        let finished = FreeInkLivePath(settings: settings)
        var settled: [Int: CGPoint] = [:]
        var x: CGFloat = 0
        for i in 0..<100 {
            x += [0.2, 0.75, 3.5, 9.0, 1.5][i % 5]
            let point = CGPoint(x: x, y: 3 * sin(x / 9) + (i % 13 == 0 ? 1.5 : 0))
            let time = Double(i) / 120
            live.append(point, at: time)
            finished.append(point, at: time)
            for j in max(0, i - 24)...i where settled[j] == nil {
                let p = live.position(at: j, drawing: true)
                if live.isSettled(j) { settled[j] = p }
            }
        }
        XCTAssertGreaterThan(settled.count, 70)
        for i in 0..<live.count {
            let p = settled[i] ?? live.position(at: i)
            let expected = finished.position(at: i)
            XCTAssertEqual(p.x, expected.x, accuracy: 0.001)
            XCTAssertEqual(p.y, expected.y, accuracy: 0.001)
        }
    }

    func testStreamLineIgnoresSpeedAndMatchesCommittedCenterlineBeforeLift() throws {
        let points = (0...90).map { CGPoint(x: CGFloat($0), y: sin(CGFloat($0) * .pi / 3)) }
        let settings = FreeInkPenSettings(streamLine: 0.9)
        let path = FreeInkLivePath(settings: settings)
        for p in points.prefix(60) { path.append(p, at: Double(p.x) / 180) }
        XCTAssertTrue(path.isSettled(44))
        let preview = path.position(at: 44, drawing: true)
        XCTAssertLessThan(abs(preview.y), abs(points[44].y) * 0.4)
        for rate in [40.0, 800.0] {
            let stored = try XCTUnwrap(FreeInkStabilization.processed(stroke(points, rate: rate), settings: settings))
            XCTAssertEqual(stored.path[44].location.y, preview.y, accuracy: 0.001)
        }
    }

    func testGuideShowsOnlyDuringNewContactAndCancelsWithoutWritingEitherChart() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 932, height: 1_200))
            host.chart = Chart.blank(title: "Trace", measureCount: 4, layoutStyle: style)
            host.interactionMode = .freeHand
            host.layoutIfNeeded()
            let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
            func guide() -> FreeInkLiveGuide? { canvas.gestureRecognizers?.compactMap { $0 as? FreeInkLiveGuide }.first }
            for pen in FreeInkPenStyle.allCases {
                host.freeInkPenSettings = .init(style: pen)
                XCTAssertNotNil(guide(), "Natural must show the same pen as the practice staff")
            }
            host.freeInkPenSettings = .init(stabilization: 1)
            let observer = try XCTUnwrap(guide())
            XCTAssertFalse(observer.canPrevent(canvas.drawingGestureRecognizer))
            XCTAssertFalse(observer.canBePrevented(by: canvas.drawingGestureRecognizer))
            XCTAssertFalse(observer.cancelsTouchesInView)
            XCTAssertFalse(observer.delaysTouchesEnded)
            XCTAssertFalse(observer.delaysTouchesBegan)
            canvas.isHidden = false
            canvas.drawing = PKDrawing(strokes: [wave()])
            let saved = canvas.drawing.dataRepresentation()
            let originalViews = host.subviews.count
            XCTAssertTrue(observer.begin(settings: host.freeInkPenSettings))
            for i in 0..<80 {
                observer.append(CGPoint(x: 20 + i, y: 65 + i % 2), at: Double(i) / 200)
                if i % 4 == 3 { observer.render() }
            }
            let paper = try XCTUnwrap(host.subviews[try XCTUnwrap(host.subviews.firstIndex(of: canvas)) + 1] as? PKCanvasView)
            XCTAssertFalse(paper.isUserInteractionEnabled)
            XCTAssertEqual(paper.drawing.strokes.count, 1)
            let trace = try XCTUnwrap(paper.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.last?.path)
            XCTAssertGreaterThan(trace.boundingBox.width, 45)
            XCTAssertNotNil(canvas.layer.mask)
            XCTAssertEqual(canvas.drawing.dataRepresentation(), saved)
            observer.cancelPreview()
            XCTAssertNil(canvas.layer.mask)
            XCTAssertEqual(host.subviews.count, originalViews)
            XCTAssertEqual(canvas.drawing.dataRepresentation(), saved)
            host.inkToolMode = .erase
            XCTAssertNil(guide())
            host.inkToolMode = .write
            XCTAssertNotNil(guide())
            host.interactionMode = .chordEntry
            XCTAssertNil(guide())
            host.interactionMode = .headerEntry
            XCTAssertNil(guide())
            host.inkToolMode = .erase
            XCTAssertNil(guide())
            host.inkToolMode = .write
            XCTAssertNil(guide())
            host.interactionMode = .browse
            XCTAssertNil(guide())
        }
    }

    func testPreviewBridgesLiftUntilNativeRenderWithoutDoubleInkOrBlockingTheNextContact() throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        let canvas = PKCanvasView(frame: host.bounds)
        host.addSubview(canvas)
        let settings = FreeInkPenSettings(style: .fountainPen, stabilization: 1)
        canvas.tool = settings.tool
        let guide = FreeInkLiveGuide(canvas: canvas)
        for i in 0...2 {
            XCTAssertTrue(guide.begin(settings: settings))
            guide.append(.zero, at: 0, force: 0.25)
            guide.append(CGPoint(x: 40, y: 20), at: 0.1, force: 1)
            guide.render()
            XCTAssertNotNil(canvas.layer.mask)
            guide.finishPreview()
            guide.reset()
            XCTAssertNotNil(canvas.layer.mask, "Only the guide should be visible before the native render")
            XCTAssertEqual(host.subviews.count, 2)
            guide.didRender(canvas)
            XCTAssertEqual(host.subviews.count, 2, "An older render should not hide the new stroke")
            if i == 0 { continue } // Start the next stroke before the redraw.
            if i == 1 {
                canvas.drawing = PKDrawing(strokes: [wave()])
                guide.didRender(canvas)
            } else {
                guide.cancelPreview()
            }
            XCTAssertEqual(host.subviews.count, 1)
            XCTAssertNil(canvas.layer.mask)
            XCTAssertEqual(canvas.drawing.strokes.count, 1)
        }
    }

    func testOffIsTheDefaultAndInvalidPreferencesAreSafe() {
        XCTAssertEqual(FreeInkPenSettings().stabilization, 0)
        XCTAssertEqual(FreeInkPenSettings(stabilization: .nan).stabilization, 0)
        XCTAssertEqual(FreeInkPenSettings(stabilization: -2).stabilization, 0)
        XCTAssertEqual(FreeInkPenSettings(stabilization: 5).stabilization, 1)
        XCTAssertNil(FreeInkStabilization.processed(wave(), settings: .init(stabilization: 0)))
    }

    func testWobbleDecreasesWithAmountWhileNibAndEndpointsStayIntact() throws {
        let raw = wave()
        let medium = try XCTUnwrap(FreeInkStabilization.processed(raw, settings: .init(stabilization: 0.5)))
        let strong = try XCTUnwrap(FreeInkStabilization.processed(raw, settings: .init(stabilization: 1)))
        func wobble(_ stroke: PKStroke) -> CGFloat {
            stroke.path.reduce(0) { $0 + abs($1.location.y - 60) }
        }
        XCTAssertLessThan(wobble(medium), wobble(raw))
        XCTAssertLessThan(wobble(strong), wobble(medium))
        XCTAssertLessThan(wobble(strong), 0.6 * wobble(raw))
        XCTAssertEqual(strong.path.count, raw.path.count)
        XCTAssertEqual(strong.path.first?.location, raw.path.first?.location)
        XCTAssertEqual(strong.path.last?.location, raw.path.last?.location)
        XCTAssertEqual(strong.path.creationDate, raw.path.creationDate)
        XCTAssertEqual(strong.randomSeed, raw.randomSeed)
        XCTAssertEqual(strong.ink.inkType, raw.ink.inkType)
        XCTAssertEqual(strong.ink.color, raw.ink.color)
        XCTAssertEqual(strong.transform, raw.transform)
        for (before, after) in zip(raw.path, strong.path) {
            XCTAssertEqual(before.timeOffset, after.timeOffset)
            XCTAssertEqual(before.size, after.size)
            XCTAssertEqual(before.opacity, after.opacity)
            XCTAssertEqual(before.force, after.force)
            XCTAssertEqual(before.azimuth, after.azimuth)
            // Reconstructing a native point can round its tilt once. Compare
            // against the same native round trip with no change in position.
            let copy = PKStrokePoint(location: before.location, timeOffset: before.timeOffset,
                size: before.size, opacity: before.opacity, force: before.force,
                azimuth: before.azimuth, altitude: before.altitude, secondaryScale: before.secondaryScale)
            XCTAssertTrue(after.altitude == before.altitude || after.altitude == copy.altitude)
            XCTAssertEqual(before.altitude, after.altitude, accuracy: 0.00005)
            XCTAssertEqual(before.secondaryScale, after.secondaryScale)
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                XCTAssertEqual(before.threshold, after.threshold)
            }
            #endif
            #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                XCTAssertEqual(before.lateralJitter, after.lateralJitter)
            }
            #endif
        }
    }

    func testFastWritingGetsMoreSupportWithoutReversingCurves() throws {
        let locations = (0...120).map { i in
            CGPoint(x: CGFloat(i), y: 60 + sin(CGFloat(i) * .pi / 10))
        }
        let slow = try XCTUnwrap(FreeInkStabilization.processed(stroke(locations, rate: 40), settings: .init(stabilization: 1)))
        let fast = try XCTUnwrap(FreeInkStabilization.processed(stroke(locations, rate: 800), settings: .init(stabilization: 1)))
        let crest = 45
        XCTAssertGreaterThanOrEqual(fast.path[crest].location.y, 60, "A crest should never become a trough")
        XCTAssertLessThan(fast.path[crest].location.y, slow.path[crest].location.y)
        XCTAssertLessThan(slow.path[crest].location.y, locations[crest].y)
    }

    func testSharpAccentsDotsAndErasedInkAreProtected() {
        let accent = (0...40).map { i in
            CGPoint(x: 60 - abs(i - 20), y: 40 + i)
        }
        let mark = stroke(accent)
        let adjusted = FreeInkStabilization.processed(mark, settings: .init(stabilization: 1)) ?? mark
        XCTAssertEqual(adjusted.path[20].location, mark.path[20].location)
        let combined = FreeInkPenSettings(stabilization: 1, smoothing: 1, streamLine: 1,
                                          motionFiltering: 1, pressureSmoothing: 1, taper: 1)
        let accentWithAllControls = FreeInkStabilization.processed(mark, settings: combined) ?? mark
        XCTAssertEqual(accentWithAllControls.path[20].location, mark.path[20].location)
        let filledDot = stroke(Array(repeating: [CGPoint.zero, CGPoint(x: 2, y: 3),
            CGPoint(x: 1, y: 3), CGPoint(x: 1, y: 1)], count: 5).flatMap { $0 })
        XCTAssertNil(FreeInkStabilization.processed(filledDot, settings: combined))
        let dot = stroke([.zero, .zero, CGPoint(x: 1, y: 2), CGPoint(x: 2, y: 1), .zero])
        XCTAssertNil(FreeInkStabilization.processed(dot, settings: .init(stabilization: 1)))
        var erased = wave()
        erased.mask = UIBezierPath(rect: CGRect(x: 0, y: 0, width: 50, height: 100))
        XCTAssertNil(FreeInkStabilization.processed(erased, settings: .init(stabilization: 1)))
        let straight = stroke([0, 1, 1, 1, 3, 13, 18, 35, 35].map { CGPoint(x: $0, y: 40) })
        XCTAssertNil(FreeInkStabilization.processed(straight, settings: .init(stabilization: 1)))
    }

    func testFastContactsWithLatePressureAreEachSmoothedOnceOnThePracticeStaff() throws {
        let coordinator = FreeInkPracticeCanvas.Coordinator(settings: .init(stabilization: 1))
        let canvas = PKCanvasView()
        let original = wave()
        let first = wave(seed: 2)
        let second = wave(seed: 3)
        canvas.drawing = PKDrawing(strokes: [original])
        coordinator.canvasViewDidBeginUsingTool(canvas)
        coordinator.canvasViewDidEndUsingTool(canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = PKDrawing(strokes: [original, first])
        coordinator.canvasViewDrawingDidChange(canvas)
        XCTAssertEqual(canvas.drawing.strokes.last?.path.map(\.location), first.path.map(\.location))
        coordinator.canvasViewDidEndUsingTool(canvas)
        let once = try XCTUnwrap(FreeInkStabilization.processed(first, settings: .init(stabilization: 1)))
        XCTAssertEqual(canvas.drawing.strokes.last?.path.map(\.location), once.path.map(\.location))
        canvas.drawing = canvas.drawing.appending(PKDrawing(strokes: [second]))
        coordinator.canvasViewDrawingDidChange(canvas)
        coordinator.canvasViewDrawingDidChange(canvas)
        let expected = [original, once, try XCTUnwrap(FreeInkStabilization.processed(second, settings: .init(stabilization: 1)))]
        XCTAssertEqual(canvas.drawing.strokes.map { $0.path.map(\.location) }, expected.map { $0.path.map(\.location) })
    }

    func testUnsolicitedDrawingAfterAnEraserSwitchBypassesStabilization() throws {
        for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 932, height: 1_200))
            var chart = Chart.blank(title: "Tool isolation", measureCount: 4, layoutStyle: layout)
            chart.headerInputMode = .handwritten
            host.chart = chart
            host.freeInkPenSettings = .init(stabilization: 1)
            let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
            for mode in [EditorCanvasMode.freeHand, .headerEntry] {
                host.interactionMode = mode
                host.layoutIfNeeded()
                host.canvasViewDidBeginUsingTool(canvas)
                host.canvasViewDidEndUsingTool(canvas) // Cancelled contact with no new stroke.
                host.inkToolMode = .erase
                host.inkToolMode = .write
                let original = PKDrawing(strokes: [wave()])
                canvas.drawing = original
                host.canvasViewDrawingDidChange(canvas)
                assertSameInk(original, canvas.drawing)
            }
        }
    }

    func testHeaderPreservesSavedInkAndWritesNativeStrokesInBothLayouts() throws {
        for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 932, height: 1_200))
            var chart = Chart.blank(title: "Header", measureCount: 4, layoutStyle: layout)
            chart.headerInputMode = .handwritten
            let page = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: host.bounds.size)
            let original = PKDrawing(strokes: [captureWave(seed: 1, type: .monoline)]).dataRepresentation()
            chart.pageHandwrittenHeaderData = original
            chart.pageHandwrittenHeaderCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(
                for: page.header.handwrittenFrame)
            host.chart = chart
            host.interactionMode = .headerEntry
            host.layoutIfNeeded()
            let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
            let settings = FreeInkPenSettings(style: .fountainPen, stabilization: 1, taper: 0.8)
            host.freeInkPenSettings = settings
            assertUsesNativeInk(canvas)
            let saved = try PKDrawing(data: original)
            assertSameInk(saved, canvas.drawing)
            let new = captureWave(seed: 2, type: .pen)
            let raw = saved.appending(PKDrawing(strokes: [new]))
            host.canvasViewDidBeginUsingTool(canvas)
            canvas.drawing = raw
            host.canvasViewDrawingDidChange(canvas)
            assertSameInk(raw, canvas.drawing)
            host.canvasViewDidEndUsingTool(canvas)
            let expected = raw
            assertSameInk(expected, canvas.drawing)
            host.canvasViewDrawingDidChange(canvas)
            host.freeInkPenSettings = .init(style: .monoline, width: 4)
            assertSameInk(expected, canvas.drawing)
            host.interactionMode = .browse
            let stored = try PKDrawing(data: XCTUnwrap(host.chart.pageHandwrittenHeaderData))
            assertSameInk(try PKDrawing(data: expected.dataRepresentation()), stored)
            XCTAssertNil(host.chart.pageHandwrittenNotationData)
            XCTAssertNil(host.chart.pageHandwrittenChordData)
        }
    }

    func testFreeInkSettingsLeaveAutomaticAndManualSourceInkUntouchedInBothLayouts() throws {
        for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 932, height: 1_200))
                host.chordInkOnlineRecognizer = nil
                host.chart = Chart.blank(title: "Chord source", measureCount: 4, layoutStyle: layout)
                host.manualRenderWithPreview = manual
                host.interactionMode = .chordEntry
                host.layoutIfNeeded()
                let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
                let settings = FreeInkPenSettings(style: .fountainPen, width: 4, stabilization: 1,
                    smoothing: 1, pressureSmoothing: 1, taper: 1)
                host.freeInkPenSettings = settings
                assertUsesNativeInk(canvas)
                let new = captureWave(seed: 2, type: .pen)
                XCTAssertNotNil(FreeInkStabilization.processed(new, settings: settings))
                let raw = PKDrawing(strokes: [captureWave(seed: 1, type: .pen), new])
                canvas.isHidden = false
                canvas.drawing = PKDrawing(strokes: [raw.strokes[0]])
                host.canvasViewDrawingDidChange(canvas)
                host.canvasViewDidBeginUsingTool(canvas)
                if manual { host.canvasViewDidEndUsingTool(canvas) }
                canvas.drawing = raw
                host.canvasViewDrawingDidChange(canvas)
                if !manual { host.canvasViewDidEndUsingTool(canvas) }
                assertSameInk(raw, canvas.drawing)
                assertUsesNativeInk(canvas)
                host.freeInkPenSettings = .init(style: .monoline, width: 3)
                host.inkToolMode = .erase
                assertSameInk(raw, canvas.drawing)
                host.interactionMode = .browse
                let stored = try PKDrawing(data: XCTUnwrap(host.chart.pageHandwrittenChordData))
                assertSameInk(try PKDrawing(data: raw.dataRepresentation()), stored)
                XCTAssertNil(host.chart.pageHandwrittenHeaderData)
                XCTAssertNil(host.chart.pageHandwrittenNotationData)
            }
        }
    }

    func testNativeDraftLosesOnlyConsumedInkThenClearsAfterFinalRender() async throws {
        for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.draft(title: "Selective render", layoutStyle: layout)
            chart.completeInitialSetup(title: chart.title, key: .cMajor, meter: .init(numerator: 4, denominator: 4),
                staffStyle: .fiveLine, startingMeasureCount: 4)
            let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 900, height: 1_400))
            host.recognizesChordInk = false // Supply the two recognized targets deterministically.
            host.chart = chart
            host.manualRenderWithPreview = true
            host.freeInkPenSettings = .init(style: .monoline, width: 4)
            host.interactionMode = .chordEntry
            host.layoutIfNeeded()
            let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
            canvas.isHidden = false
            let pair = PKDrawing(strokes: [captureWave(seed: 1, type: .pen), captureWave(seed: 5, type: .pen)])
            canvas.drawing = pair
            host.canvasViewDrawingDidChange(canvas)
            let drafts = pair.strokes.enumerated().map { index, stroke in
                let measure = chart.measures[index * 2]
                let text = index == 0 ? "C" : "G"
                return ChordInkDraft(input: ChordInkDraftInput(measureID: measure.id, measureIndex: measure.index,
                    targetFraction: 0.25, layoutPageSize: host.bounds.size,
                    drawingData: PKDrawing(strokes: [stroke]).dataRepresentation(), candidateTexts: [text],
                    bestCandidateText: text, confidence: 4, strokeCount: 1))
            }
            let state = ChordPreviewState(draftChords: drafts, layoutPageSize: host.bounds.size)
            assertUsesNativeInk(canvas)
            assertSameInk(pair, canvas.drawing)
            let first = try XCTUnwrap(host.renderChordDraftAtomically(chart: chart, state: state,
                independentOnly: true, excludingChordIDs: [drafts[1].id]))
            XCTAssertTrue(first.canConsumeSource)
            XCTAssertEqual(first.result.renderedChordCount, 1)
            let tail = try XCTUnwrap(first.retainedDraft)
            let expected = PKDrawing(strokes: [pair.strokes[1]])
            assertSameInk(expected, canvas.drawing)
            assertUsesNativeInk(canvas)

            let last = try XCTUnwrap(host.renderChordDraftAtomically(chart: first.chart, state: tail.state))
            XCTAssertTrue(last.canConsumeSource)
            XCTAssertEqual(last.result.renderedChordCount, 1)
            XCTAssertTrue(canvas.drawing.strokes.isEmpty)
            XCTAssertNil(canvas.layer.mask)
            host.canvasViewDidFinishRendering(canvas)
            await Task.yield()
            assertUsesNativeInk(canvas)
            XCTAssertTrue(canvas.drawing.strokes.isEmpty)
        }
    }

    func testNativeDraftKeepsSameCountReplacementThroughPenChangesThenClearsOnDiscard() throws {
        for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 932, height: 1_200))
                host.chordInkOnlineRecognizer = nil
                host.chart = Chart.blank(title: "Draft edits", measureCount: 4, layoutStyle: layout)
                host.manualRenderWithPreview = manual
                host.freeInkPenSettings = .init(style: .monoline, width: 4)
                host.interactionMode = .chordEntry
                host.layoutIfNeeded()
                let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
                canvas.isHidden = false
                var stroke = captureWave(seed: 1, type: .pen)
                let original = PKDrawing(strokes: [stroke])
                canvas.drawing = original
                host.canvasViewDrawingDidChange(canvas)
                assertUsesNativeInk(canvas)
                assertSameInk(original, canvas.drawing)

                // Keep the seed, timestamp and point count so a count-only cache would be stale.
                var points = Array(stroke.path)
                let adjusted = CGPoint(x: points[45].location.x, y: points[45].location.y + 7)
                points[45] = FreeInkStabilization.moving(points[45], to: adjusted)
                stroke.path = PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate)
                let replacement = PKDrawing(strokes: [stroke])
                canvas.drawing = replacement
                host.canvasViewDrawingDidChange(canvas)
                XCTAssertEqual(canvas.drawing.strokes.first?.path[45].location, adjusted)
                host.freeInkPenSettings = .init(style: .fountainPen, width: 4, stabilization: 1)
                host.inkToolMode = .erase
                assertSameInk(replacement, canvas.drawing)
                host.inkToolMode = .write
                assertUsesNativeInk(canvas)
                assertSameInk(replacement, canvas.drawing)
                host.handleChordDraftRenderInvalidationRequest(UUID())
                XCTAssertTrue(canvas.drawing.strokes.isEmpty)
                XCTAssertNil(canvas.layer.mask)
                assertUsesNativeInk(canvas)
            }
        }
    }

    private func assertUsesNativeInk(_ canvas: PKCanvasView, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(canvas.layer.mask, file: file, line: line)
        XCTAssertFalse(canvas.gestureRecognizers?.contains { $0 is FreeInkLiveGuide } == true, file: file, line: line)
        let siblings = canvas.superview?.subviews ?? []
        XCTAssertFalse(siblings.drop(while: { $0 !== canvas }).dropFirst().contains { $0 is PKCanvasView },
                       file: file, line: line)
    }

    private func captureWave(seed: UInt32, type: PKInkingTool.InkType) -> PKStroke {
        var mark = wave(seed: seed)
        mark.ink = PKInk(type, color: LeadSheetPersistentInkColorPolicy.inkColor)
        mark.transform = CGAffineTransform(translationX: CGFloat(seed - 1) * 100, y: -40)
        return mark
    }

    private func assertSameInk(_ expected: PKDrawing, _ actual: PKDrawing,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(expected.strokes.map(\.ink.inkType), actual.strokes.map(\.ink.inkType), file: file, line: line)
        XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(snapshot: expected, current: actual),
            "Stroke order, identity, transform, mask, geometry, pressure and timing must match", file: file, line: line)
    }

    private func wave(seed: UInt32 = 1) -> PKStroke {
        let locations = (0...90).map { i in
            CGPoint(x: 20 + CGFloat(i), y: 60 + sin(CGFloat(i) * .pi / 5))
        }
        return stroke(locations, seed: seed)
    }

    private func stroke(_ locations: [CGPoint], seed: UInt32 = 1, rate: Double = 200) -> PKStroke {
        let points = locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) / rate,
                size: CGSize(width: 2.5, height: 3), opacity: 0.9,
                force: 0.3 + CGFloat(index) / 200, azimuth: 0.2, altitude: 1.1, secondaryScale: 0.8)
        }
        return PKStroke(ink: PKInk(.fountainPen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Double(seed))),
            transform: CGAffineTransform(translationX: 2, y: 3), randomSeed: seed)
    }
}
#endif
