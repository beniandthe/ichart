#if canImport(PDFKit)
import CoreGraphics
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Generic drawn notation only. This runs through the platform's actual PDF
/// rasterizer without private documents, production fonts or UIKit helpers.
final class PDFStaffHollowNoteBoundaryTests: XCTestCase {
    private let phases: [CGFloat] = [0, 0.125, 0.25, 0.375]
    private let outlines: [CGFloat] = [0.45, 0.65, 0.8]

    func testHollowNoteheadsDoNotInventBoundariesAcrossRasterPhases() {
        check(kinds: [.hollowDown, .hollowUp], outlines: outlines)
    }

    func testHollowHeadWithApproachingTieDoesNotInventBoundariesAcrossRasterPhases() {
        check(kinds: [.hollowDownTie, .hollowUpTie], outlines: outlines)
    }

    func testTrueBarsCrossedBySymmetricAndSkewedTiesRemainAcrossRasterPhases() {
        check(kinds: [.trueTie, .trueTieSkewed], outlines: [0.65])
    }

    func testDetachedHollowHeadAndPlainStaffKeepTheirBoundariesAcrossRasterPhases() {
        check(kinds: [.detachedHollow, .plain], outlines: [0.65])
    }

    private enum Kind: String {
        case hollowDown, hollowUp, hollowDownTie, hollowUpTie
        case trueTie, trueTieSkewed, detachedHollow, plain

        var isHollow: Bool { rawValue.hasPrefix("hollow") }
        var isMirrored: Bool { self == .hollowUp || self == .hollowUpTie }
        var hasApproachingTie: Bool { self == .hollowDownTie || self == .hollowUpTie }
    }

    private func check(kinds: [Kind], outlines: [CGFloat],
        file: StaticString = #filePath, line: UInt = #line) {
        for kind in kinds {
            for outline in outlines {
                for x in phases {
                    for y in phases {
                        let label = "\(kind.rawValue), outline \(outline), phase (\(x), \(y))"
                        do {
                            let systems = try fixture(kind: kind, outline: outline, phaseX: x, phaseY: y)
                            XCTAssertEqual(systems.count, 1, label, file: file, line: line)
                            guard let system = systems.first else { continue }
                            let expected = [CGFloat(60), 180, 300, 420, 540].map { $0 + x }
                            XCTAssertEqual(system.barlineXs.count, expected.count,
                                "A note spine must not create a measure: \(label)", file: file, line: line)
                            XCTAssertEqual(system.barlineTypes,
                                [.single, .single, .single, .single, .single], label, file: file, line: line)
                            for (actual, desired) in zip(system.barlineXs, expected) {
                                XCTAssertEqual(actual, desired, accuracy: 0.8, label, file: file, line: line)
                            }
                        } catch {
                            XCTFail("Synthetic PDF failed for \(label): \(error)", file: file, line: line)
                        }
                    }
                }
            }
        }
    }

    private func fixture(kind: Kind, outline: CGFloat, phaseX: CGFloat, phaseY: CGFloat) throws
        -> [PDFStaffSystemGeometry] {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 180)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        // At the detector's 2x raster scale these translations cover the four
        // quarter-pixel phases in both axes, including staff-line placement.
        context.translateBy(x: phaseX, y: phaseY)
        context.setLineWidth(0.8)
        for y in stride(from: CGFloat(70), through: 90, by: 5) {
            context.move(to: CGPoint(x: 60, y: y))
            context.addLine(to: CGPoint(x: 540, y: y))
        }
        context.strokePath()
        for x in [CGFloat(60), 180, 300, 420, 540] { drawRule(x: x, in: context) }
        draw(kind: kind, outline: outline, in: context)
        context.endPDFPage()
        context.closePDF()
        let document = try XCTUnwrap(PDFDocument(data: data as Data))
        let page = try XCTUnwrap(document.page(at: 0))
        return try PDFStaffBarlineDetector.detect(in: page)
    }

    private func drawRule(x: CGFloat, from: CGFloat = 70, to: CGFloat = 90, in context: CGContext) {
        context.setLineWidth(0.8)
        context.move(to: CGPoint(x: x, y: from))
        context.addLine(to: CGPoint(x: x, y: to))
        context.strokePath()
    }

    private func drawHead(x: CGFloat, y: CGFloat, outline: CGFloat, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.rotate(by: .pi / 9)
        context.setLineWidth(outline)
        context.strokeEllipse(in: CGRect(x: -3.1, y: -1.5, width: 6.2, height: 3))
        context.restoreGState()
    }

    private func draw(kind: Kind, outline: CGFloat, in context: CGContext) {
        if kind.isHollow {
            if kind.isMirrored {
                drawRule(x: 171.25, from: 73.6, to: 90, in: context)
                drawHead(x: 168.34, y: 72.54, outline: outline, in: context)
            } else {
                drawRule(x: 428.75, from: 70, to: 86.4, in: context)
                drawHead(x: 431.66, y: 87.46, outline: outline, in: context)
            }
            if kind.hasApproachingTie {
                context.saveGState()
                if kind.isMirrored {
                    context.translateBy(x: 600, y: 160)
                    context.scaleBy(x: -1, y: -1)
                }
                context.setLineWidth(0.7)
                context.move(to: CGPoint(x: 380, y: 87))
                context.addCurve(to: CGPoint(x: 432, y: 88),
                    control1: CGPoint(x: 395, y: 92), control2: CGPoint(x: 418, y: 93))
                context.strokePath()
                context.restoreGState()
            }
        } else if kind == .trueTie || kind == .trueTieSkewed {
            context.setLineWidth(0.7)
            context.move(to: CGPoint(x: 160, y: 83))
            context.addCurve(to: CGPoint(x: 200, y: kind == .trueTie ? 83 : 85),
                control1: CGPoint(x: 170, y: 90), control2: CGPoint(x: 190, y: 90))
            context.strokePath()
        } else if kind == .detachedHollow {
            drawHead(x: 186, y: 87.4, outline: outline, in: context)
        }
    }
}
#endif
