#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import XCTest
@testable import iChart

@MainActor
final class HandwritingContactTests: XCTestCase {
    private func input(scale: CGFloat = 1, y: CGFloat = 30) -> PKStroke {
        let points = (0...96).map { i -> PKStrokePoint in
            let x = CGFloat(i)
            let point = CGPoint(x: (10 + x) / scale, y: (y + sin(x * 0.75)) / scale)
            return PKStrokePoint(location: point, timeOffset: Double(i) / 180,
                size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: i < 42 ? 0.45 : 2,
                azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black),
                        path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }

    private func settings(_ style: FreeInkPenStyle) -> FreeInkPenSettings {
        FreeInkPenSettings(style: style, width: 4.2, stabilization: 0.6, smoothing: 0.7, streamLine: 0.45,
            motionFiltering: 0.3, pressureSmoothing: 0.5, taper: 0.7, endTaper: 0.85, pressureSensitivity: 0.8)
    }

    func testPenProfilesRespondDuringContactWithoutPressureAndKeepDrawnWidths() {
        for style in FreeInkPenStyle.allCases {
            let pen = FreeInkPenSettings(style: style, width: 3)
            let line = HandwritingContact(settings: pen)
            let fast = HandwritingContact(settings: pen)
            for i in 0...20 {
                let point = CGPoint(x: 10 + i, y: 10)
                line.append(point, at: Double(i) / 60, force: nil)
                fast.append(point, at: Double(i) / 480, force: nil)
            }
            let horizontal = line.width(at: 20)
            if style == .chartPen {
                XCTAssertGreaterThan(horizontal, fast.width(at: 20) * 1.2)
            } else {
                XCTAssertEqual(horizontal, fast.width(at: 20))
            }
            for i in 1...20 {
                line.append(CGPoint(x: 30, y: 10 + i), at: Double(20 + i) / 60, force: nil)
            }
            let vertical = line.width(at: 40)
            XCTAssertEqual(line.width(at: 20), horizontal)
            if style == .fountainPen {
                XCTAssertGreaterThan(vertical, horizontal * 2.8)
                XCTAssertGreaterThan(line.width(at: 24), horizontal * 2, "Broaden within a short stem")
            } else {
                XCTAssertEqual(vertical, horizontal, accuracy: 0.005)
            }
        }
    }

    func testLivePressureTaperAndGeometryMatchFinishedPointsAtTwoZoomLevels() throws {
        for style in FreeInkPenStyle.allCases {
            let pen = settings(style)
            let reference = HandwritingContact(settings: pen)
            for p in input().path { reference.append(p.location, at: p.timeOffset, force: p.force) }
            for scale: CGFloat in [0.75, 1.8] {
                let raw = input(scale: scale)
                let contact = HandwritingContact(settings: pen, scale: scale)
                for p in raw.path { contact.append(p.location, at: p.timeOffset, force: p.force) }
                let result = try XCTUnwrap(contact.stroke(for: raw, using: pen))
                let late = try XCTUnwrap(FreeInkStabilization.styled(raw, settings: pen, scale: scale))
                XCTAssertEqual(late.path.map(\.size), result.path.map(\.size))
                XCTAssertEqual(late.path.map(\.location), result.path.map(\.location))
                XCTAssertEqual(result.ink.inkType, style.inkType)
                XCTAssertEqual(result.path.count, reference.count)
                for i in result.path.indices {
                    XCTAssertEqual(result.path[i].location.x * scale, reference.position(at: i).x, accuracy: 0.005)
                    XCTAssertEqual(result.path[i].location.y * scale, reference.position(at: i).y, accuracy: 0.005)
                    XCTAssertEqual(result.path[i].size.width, FreeInkNib.pointWidth(for: reference.width(at: i)), accuracy: 0.005)
                }
                XCTAssertLessThan(contact.width(at: 0), contact.width(at: 20))
                XCTAssertLessThan(contact.width(at: 96), contact.width(at: 72))
                XCTAssertNil(contact.stroke(for: input(scale: scale, y: 60), using: pen))
            }
        }
    }

    func testPracticeAndFreeInkReplayIdenticalLiveSamplesWithDelayedNativeDelivery() throws {
        for style in FreeInkPenStyle.allCases {
            let pen = settings(style)
            let parent = UIView(frame: CGRect(x: 0, y: 0, width: 240, height: 160))
            let raw = input()
            let practice = PKCanvasView(frame: parent.bounds)
            let page = PKCanvasView(frame: parent.bounds)
            let coordinator = FreeInkPracticeCanvas.Coordinator(settings: pen)
            let practiceGuide = FreeInkLiveGuide(canvas: practice)
            let pageGuide = FreeInkLiveGuide(canvas: page)
            coordinator.guide = practiceGuide
            parent.addSubview(practice)
            parent.addSubview(page)
            practice.tool = FreeInkPenSettings.practiceCapture.tool
            page.tool = pen.tool
            var session = FreeInkStrokeSession()
            session.begin(in: page, settings: pen)
            coordinator.canvasViewDidBeginUsingTool(practice)
            for guide in [practiceGuide, pageGuide] {
                guide.currentSettings = { pen }
                XCTAssertTrue(guide.begin(settings: pen))
                for p in raw.path { guide.append(p.location, at: p.timeOffset, force: p.force) }
                guide.render()
                guide.finishPreview()
                XCTAssertNotNil(guide.view?.layer.mask)
            }
            session.end()
            coordinator.canvasViewDidEndUsingTool(practice)
            practice.drawing = PKDrawing(strokes: [raw])
            coordinator.canvasViewDrawingDidChange(practice)
            practiceGuide.didRender(practice)
            var pageStroke = raw
            pageStroke.ink = PKInk(style.inkType, color: raw.ink.color)
            page.drawing = PKDrawing(strokes: [pageStroke])
            let finished = try XCTUnwrap(session.settledDrawing(in: page, guide: pageGuide))
            page.drawing = finished
            pageGuide.didRender(page)
            let fromPad = try XCTUnwrap(practice.drawing.strokes.first)
            let fromPage = try XCTUnwrap(finished.strokes.first)
            XCTAssertEqual(fromPad.ink.inkType, style.inkType)
            XCTAssertEqual(fromPage.ink.inkType, style.inkType)
            XCTAssertEqual(fromPage.path.map(\.location), fromPad.path.map(\.location))
            XCTAssertEqual(fromPage.path.map(\.size), fromPad.path.map(\.size))
            XCTAssertNotEqual(fromPage.path.map(\.location), raw.path.map(\.location))
            XCTAssertNil(practice.layer.mask)
            XCTAssertNil(page.layer.mask)
        }
    }

    func testSmallWritingReducesFineShakeAtNormalSpeedWithAnAnchoredTip() {
        let pen = FreeInkPenSettings(streamLine: PenLinePreset.smallWriting.streamLine)
        let contact = HandwritingContact(settings: pen)
        var raw = 0.0
        var guided = 0.0
        for i in 0...120 {
            let y = sin(Double(i) * 0.75)
            contact.append(CGPoint(x: Double(i), y: y), at: Double(i) / 180, force: nil)
            XCTAssertEqual(contact.position(at: i).y, y, accuracy: 0.0001)
            if (20...100).contains(i) { raw += y * y }
        }
        for i in 20...100 {
            let y = Double(contact.position(at: i).y)
            guided += y * y
        }
        print("SmallWritingRMS natural=\(sqrt(raw/81)) assisted=\(sqrt(guided/81))")
        XCTAssertLessThan(sqrt(guided/raw), 0.70)
    }
}
#endif
