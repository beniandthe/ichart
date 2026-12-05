#if canImport(PDFKit)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Synthetic staff contacts exercise the geometry without any private PDF,
/// selectable speech labels, chord parser, or chart-creation defaults.
final class PDFStaffBoundaryContactTests: XCTestCase {
    func testTieCrossingAGenuineRuleDoesNotRemoveTheBoundary() throws {
        let system = try readSystem { context in
            context.setLineWidth(1.2)
            context.move(to: CGPoint(x: 160, y: 513))
            context.addCurve(to: CGPoint(x: 200, y: 513),
                control1: CGPoint(x: 170, y: 520), control2: CGPoint(x: 190, y: 520))
            context.strokePath()
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 540],
            types: [.single, .single, .single, .single, .single])
    }

    func testCompactOneSidedNoteheadAndFlagRejectOtherwiseFullHeightStems() throws {
        let system = try readSystem { context in
            // Both spines stop at the staff edges, so outside-endpoint checks
            // alone cannot distinguish them from real measure dividers.
            drawRule(x: 240, width: 0.8, in: context)
            context.fillEllipse(in: CGRect(x: 234, y: 516, width: 6, height: 3))
            drawRule(x: 360, width: 0.8, in: context)
            context.move(to: CGPoint(x: 360, y: 518))
            context.addLine(to: CGPoint(x: 367, y: 516))
            context.addLine(to: CGPoint(x: 360, y: 513))
            context.closePath()
            context.fillPath()
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 540],
            types: [.single, .single, .single, .single, .single])
    }

    func testNearbyDetachedNoteheadDoesNotCountAsAttachedBody() throws {
        let system = try readSystem { context in
            // The narrow white gap is deliberate: proximity to a notehead
            // does not make the genuine rule its stem.
            context.fillEllipse(in: CGRect(x: 171, y: 516, width: 7.4, height: 3))
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 540],
            types: [.single, .single, .single, .single, .single])
    }

    func testParallelRulesAndBoundedThinHeavyFinalEachDescribeOneBoundary() throws {
        let system = try readSystem(right: 542, closingRule: false) { context in
            drawRule(x: 303, width: 0.8, in: context)
            drawRule(x: 536, width: 0.8, in: context)
            // At this staff scale the heavy stroke exceeds the ordinary
            // rule-width admission; its thin leading partner proves the pair.
            drawRule(x: 540, width: 3.4, in: context)
            context.fillEllipse(in: CGRect(x: 308, y: 516, width: 6, height: 3))
        }
        assertBoundaries(system, xs: [60, 180, 301.5, 420, 542],
            types: [.single, .single, .double, .single, .final])
    }

    func testUnpairedOverwideMarkDoesNotGainTheFinalBarException() throws {
        let system = try readSystem { context in
            drawRule(x: 240, width: 3.4, in: context)
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 540],
            types: [.single, .single, .single, .single, .single])
    }

    func testCourtesyMeterAfterClosingDoubleDoesNotCreateAnEmptyTailCell() throws {
        let system = try readSystem(right: 552, closingRule: false) { context in
            drawRule(x: 536, width: 0.8, in: context)
            drawRule(x: 540, width: 0.8, in: context)
            drawCourtesyMeter(in: context)
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 538],
            types: [.single, .single, .single, .single, .double])
    }

    func testReadableChordAboveCourtesyLookingMeterKeepsTheTailCell() throws {
        let system = try readSystem(right: 552, closingRule: false) { context in
            drawRule(x: 536, width: 0.8, in: context)
            drawRule(x: 540, width: 0.8, in: context)
            drawCourtesyMeter(in: context)
            drawText("C", at: CGPoint(x: 543, y: 532), size: 12, in: context)
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 538, 552],
            types: [.single, .single, .single, .single, .double, .single])
    }

    func testRealClosingRuleAfterMeterPreservesThePrintedEmptyMeasure() throws {
        let system = try readSystem(right: 552) { context in
            drawRule(x: 536, width: 0.8, in: context)
            drawRule(x: 540, width: 0.8, in: context)
            drawCourtesyMeter(in: context)
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 538, 552],
            types: [.single, .single, .single, .single, .double, .single])
    }

    func testNumericStackWithoutClosingPairDoesNotRemoveTheTailCell() throws {
        let system = try readSystem(right: 552, closingRule: false) { context in
            drawRule(x: 540, width: 0.8, in: context)
            drawCourtesyMeter(in: context)
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 540, 552],
            types: [.single, .single, .single, .single, .single, .single])
    }

    func testClosingDoubleWithoutCourtesyNumeralsPreservesTheEmptyTailCell() throws {
        let system = try readSystem(right: 552, closingRule: false) { context in
            drawRule(x: 536, width: 0.8, in: context)
            drawRule(x: 540, width: 0.8, in: context)
        }
        assertBoundaries(system, xs: [60, 180, 300, 420, 538, 552],
            types: [.single, .single, .single, .single, .double, .single])
    }

    private func readSystem(right: CGFloat = 540, closingRule: Bool = true,
        draw: (CGContext) -> Void) throws -> PDFStaffSystemGeometry {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(0.8)
        for y in stride(from: CGFloat(500), through: 520, by: 5) {
            context.move(to: CGPoint(x: 60, y: y))
            context.addLine(to: CGPoint(x: right, y: y))
        }
        context.strokePath()
        for x in [CGFloat(60), 180, 300, 420] { drawRule(x: x, width: 0.8, in: context) }
        if closingRule { drawRule(x: right, width: 0.8, in: context) }
        draw(context)
        context.endPDFPage()
        context.closePDF()
        let document = try XCTUnwrap(PDFDocument(data: data as Data))
        let page = try XCTUnwrap(document.page(at: 0))
        let systems = try PDFStaffBarlineDetector.detect(in: page)
        XCTAssertEqual(systems.count, 1, "The complete five-line staff remains detectable")
        return try XCTUnwrap(systems.first)
    }

    private func drawRule(x: CGFloat, width: CGFloat, in context: CGContext) {
        context.setLineWidth(width)
        context.move(to: CGPoint(x: x, y: 500))
        context.addLine(to: CGPoint(x: x, y: 520))
        context.strokePath()
    }

    private func drawCourtesyMeter(in context: CGContext) {
        drawText("4", at: CGPoint(x: 543, y: 510), size: 10, in: context)
        drawText("4", at: CGPoint(x: 543, y: 500), size: 10, in: context)
    }

    private func drawText(_ text: String, at origin: CGPoint, size: CGFloat, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text,
            attributes: attributes) as CFAttributedString)
        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = origin
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private func assertBoundaries(_ system: PDFStaffSystemGeometry,
        xs: [CGFloat], types: [BarlineType], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(system.barlineXs.count, xs.count,
            "Only the drawn measure boundaries may create cells", file: file, line: line)
        XCTAssertEqual(system.barlineTypes, types, file: file, line: line)
        for (actual, expected) in zip(system.barlineXs, xs) {
            XCTAssertEqual(actual, expected, accuracy: 0.8, file: file, line: line)
        }
    }
}
#endif
