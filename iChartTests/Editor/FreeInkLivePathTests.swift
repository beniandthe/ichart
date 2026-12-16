#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import XCTest
@testable import iChart

@MainActor
final class FreeInkLivePathTests: XCTestCase {
    func testLiftingAtAnyPointKeepsThePreviewAndTheTipOnThePencil() {
        let settings = [
            FreeInkPenSettings(smoothing: 1),
            FreeInkPenSettings(stabilization: 1),
            FreeInkPenSettings(stabilization: 0.65, smoothing: 0.75, streamLine: 0.6, motionFiltering: 0.8)
        ]
        for pen in settings {
            let path = FreeInkLivePath(settings: pen)
            var points = [PKStrokePoint]()
            var frozen = [Int: CGPoint]()
            var x: CGFloat = 0
            for i in 0..<60 {
                x += [0.5, 1.5, 3.75, 5, 0.25][i % 5]
                let point = CGPoint(x: x, y: 18 + 2 * sin(x / 5))
                let time = Double(i) / 120
                path.append(point, at: time)
                points.append(PKStrokePoint(location: point, timeOffset: time,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: 1))
                XCTAssertEqual(path.position(at: i, drawing: true), point)
                let stroke = PKStroke(ink: PKInk(.pen, color: .black),
                    path: PKStrokePath(controlPoints: points, creationDate: Date()))
                let kept = FreeInkStabilization.processed(stroke, settings: pen) ?? stroke
                for j in 0...i {
                    let preview = frozen[j] ?? path.position(at: j, drawing: true)
                    if path.isSettled(j) { frozen[j] = preview }
                    let saved = kept.path[j].location
                    XCTAssertEqual(preview.x, saved.x, accuracy: 0.001)
                    XCTAssertEqual(preview.y, saved.y, accuracy: 0.001)
                }
            }
            XCTAssertGreaterThan(frozen.count, 30)
        }
    }

    func testSmoothingReducesBroadSwayWhileWritingAndStreamLineReducesSmallShake() {
        func rms(_ pen: FreeInkPenSettings, amplitude: CGFloat, period: CGFloat) -> CGFloat {
            let path = FreeInkLivePath(settings: pen)
            for i in 0...120 {
                let x = CGFloat(i)
                path.append(CGPoint(x: x, y: amplitude * sin(x * 2 * .pi / period)), at: Double(i) / 120)
            }
            var sum: CGFloat = 0
            for i in 20...100 {
                let y = path.position(at: i, drawing: true).y
                sum += y * y
            }
            return (sum / 81).squareRoot()
        }
        let sway = rms(.init(), amplitude: 3, period: 40)
        let shake = rms(.init(), amplitude: 1, period: 6)
        var broad = sway
        var fine = shake
        for amount in [0.25, 0.35, 0.5, 0.75, 1.0] {
            let smoothed = rms(.init(smoothing: amount), amplitude: 3, period: 40)
            let guided = rms(.init(streamLine: amount), amplitude: 1, period: 6)
            XCTAssertLessThan(smoothed, broad)
            XCTAssertLessThan(guided, fine)
            if amount == 0.35 { XCTAssertLessThan(guided, shake * 0.55) }
            broad = smoothed
            fine = guided
        }
        XCTAssertLessThan(broad, sway * 0.3)
        XCTAssertLessThan(fine, shake * 0.15)
    }

    func testMoreStabilizationReducesWobbleThroughFullStrengthAtSlowAndFastSpeeds() {
        // A point can be closer to center but still turn more sharply than
        // its neighbors. Check both amplitude and local bends through the tips.
        for speed in [65.0, 800.0] {
            for (amplitude, period) in [(CGFloat(3), CGFloat(6)), (5, 12), (1, 6), (3, 40)] {
                var previousBends = CGFloat.infinity
                var previousRMS = CGFloat.infinity
                var originalBends: CGFloat = 0
                var originalRMS: CGFloat = 0
                for amount in [0.0, 0.25, 0.5, 0.75, 0.90, 0.95, 1] {
                    let path = FreeInkLivePath(settings: .init(stabilization: amount))
                    for i in 0...120 {
                        let x = CGFloat(i)
                        let y = amplitude * sin(2 * .pi * x / period)
                        path.append(CGPoint(x: x, y: y), at: Double(i) / speed)
                    }
                    let y = (0..<path.count).map { path.position(at: $0, drawing: true).y }
                    var bends: CGFloat = 0
                    for i in 1..<(y.count - 1) {
                        bends += abs(y[i + 1] - 2 * y[i] + y[i - 1])
                    }
                    let energy = y[20...100].reduce(CGFloat.zero) { $0 + $1 * $1 }
                    let rms = (energy / 81).squareRoot()
                    if amount == 0 {
                        originalBends = bends
                        originalRMS = rms
                    }
                    if amount == 1, amplitude == 3, period == 6 {
                        XCTAssertEqual(y.last ?? .infinity, 0, accuracy: 0.001)
                        XCTAssertLessThan(y.suffix(6).map { abs($0) }.max() ?? .infinity, 0.4)
                    }
                    let context = "\(speed) samples/s, amplitude \(amplitude), period \(period), level \(amount)"
                    XCTAssertLessThan(bends, previousBends, context)
                    XCTAssertLessThan(rms, previousRMS, context)
                    previousBends = bends
                    previousRMS = rms
                }
                XCTAssertLessThan(previousBends, originalBends * 0.5)
                XCTAssertLessThan(previousRMS, originalRMS * 0.5)
            }
        }
    }

    func testIncreasingStabilizationStraightensArchesAndSCurvesWithoutAddingTurns() {
        // Vary point density through both shoulders. A clean arch bends in
        // one direction, an S changes direction exactly once.
        for (length, height, halves) in [(90.0, 42.0, 1), (90, 14, 2), (40, 5, 2)] {
            let steps: [CGFloat] = [0.2, 0.7, 2.8, 1.4, 0.4, 0.9, 2, 3.7]
            var input: [CGPoint] = []
            var x: CGFloat = 0
            while true {
                let phase = x / CGFloat(length) * .pi * CGFloat(halves)
                input.append(CGPoint(x: x, y: CGFloat(height) * sin(phase)))
                if x >= CGFloat(length) { break }
                x = min(CGFloat(length), x + steps[input.count % steps.count])
            }
            for rate in [65.0, 800.0] {
                var lastTurn = CGFloat.infinity, lastHeight = CGFloat.infinity
                for amount in [0.0, 0.25, 0.5, 0.75, 0.9, 0.95, 1] {
                    let path = FreeInkLivePath(settings: .init(stabilization: amount))
                    for (i, p) in input.enumerated() { path.append(p, at: Double(i) / rate) }
                    let line = input.indices.map { path.position(at: $0, drawing: true) }
                    var inflections = 0
                    var turn: CGFloat = 0, previous: CGFloat = 0
                    for i in 1..<(line.count - 1) {
                        let a = line[i - 1], b = line[i], c = line[i + 1]
                        let dx = b.x - a.x, dy = b.y - a.y
                        let angle = atan2(dx * (c.y - b.y) - dy * (c.x - b.x),
                                          dx * (c.x - b.x) + dy * (c.y - b.y))
                        turn += abs(angle)
                        if abs(angle) > 0.000005 {
                            if previous * angle < 0 { inflections += 1 }
                            previous = angle
                        }
                    }
                    let peak = line.map { abs($0.y) }.max() ?? 0
                    let context = "Height \(height), rate \(rate), level \(amount)"
                    XCTAssertEqual(inflections, halves - 1, context)
                    XCTAssertLessThan(turn, lastTurn, context)
                    XCTAssertLessThan(peak, lastHeight, context)
                    XCTAssertEqual(line.first, input.first)
                    XCTAssertEqual(line.last, input.last)
                    lastTurn = turn
                    lastHeight = peak
                }
                XCTAssertLessThan(lastHeight, CGFloat(height) * (halves == 1 ? 0.9 : 0.6))
            }
        }
    }

    func testLaterCornersAndLoopsCannotReshapeSettledInk() {
        let path = FreeInkLivePath(settings: .init(stabilization: 1, motionFiltering: 1))
        var points = (0...100).map { CGPoint(x: $0, y: 40) }
        points += (1...40).map { CGPoint(x: 100, y: 40 + $0) }
        for i in 1...40 {
            let angle = CGFloat(i) * .pi / 20
            points.append(CGPoint(x: 94 + 6 * cos(angle), y: 80 + 6 * sin(angle)))
        }
        points += (1...95).map { CGPoint(x: 100, y: 80 + $0) }
        var frozen: [Int: CGPoint] = [:]
        for (i, p) in points.enumerated() {
            path.append(p, at: Double(i) / 120)
            for j in 0...i where frozen[j] == nil && path.isSettled(j) {
                frozen[j] = path.position(at: j, drawing: true)
            }
            XCTAssertEqual(path.position(at: i, drawing: true), p)
        }
        XCTAssertNotNil(frozen[160])
        for (j, preview) in frozen {
            XCTAssertEqual(path.position(at: j), preview)
        }
    }

    func testStabilizationPreservesTheShouldersOfAnIntentionalCorner() {
        let path = FreeInkLivePath(settings: .init(stabilization: 1))
        for i in 0...40 {
            path.append(CGPoint(x: 60 - abs(i - 20), y: 40 + i), at: Double(i) / 200)
        }
        for i in 15...25 {
            XCTAssertEqual(path.position(at: i).x, CGFloat(60 - abs(i - 20)), accuracy: 0.001)
            XCTAssertEqual(path.position(at: i).y, CGFloat(40 + i), accuracy: 0.001)
        }
    }

    func testWideWindowCannotFlattenASmallLoopBetweenStraightStrokes() {
        let pen = FreeInkPenSettings(stabilization: 1, smoothing: 1, streamLine: 1, motionFiltering: 1)
        let path = FreeInkLivePath(settings: pen)
        var points = (-36..<0).map { CGPoint(x: $0, y: 0) }
        for i in 0...32 {
            let angle = CGFloat(i) * .pi / 16
            points.append(CGPoint(x: 3 * sin(angle), y: 3 * (1 - cos(angle))))
        }
        points += (1...36).map { CGPoint(x: $0, y: 0) }
        for (i, point) in points.enumerated() { path.append(point, at: Double(i) / 1_500) }
        // Follow the direction of the turn and retain a visible opening.
        XCTAssertGreaterThan(path.position(at: 44, drawing: true).x, 2)
        XCTAssertLessThan(path.position(at: 60, drawing: true).x, -2)
        XCTAssertGreaterThan(path.position(at: 52, drawing: true).y, 5)
    }

    func testSteadySlashesAndRetracedDotsStayPutDuringLiveCorrection() {
        let pen = FreeInkPenSettings(stabilization: 1, smoothing: 1, streamLine: 1, motionFiltering: 1)
        let slash = [0, 1, 1, 3, 4, 12, 22, 23, 23, 25].map { CGPoint(x: $0, y: 50 - 2 * $0) }
        let dot = Array(repeating: [CGPoint.zero, CGPoint(x: 1, y: 2), CGPoint(x: 2, y: 1)], count: 8).flatMap { $0 }
        for points in [slash, dot] {
            let path = FreeInkLivePath(settings: pen)
            for (i, point) in points.enumerated() {
                path.append(point, at: Double(i) / 120)
                for j in 0...i {
                    let visible = path.position(at: j, drawing: true)
                    XCTAssertEqual(visible.x, points[j].x, accuracy: 0.001)
                    XCTAssertEqual(visible.y, points[j].y, accuracy: 0.001)
                }
            }
        }
    }
}
#endif
