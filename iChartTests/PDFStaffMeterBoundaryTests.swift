#if canImport(PDFKit)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Selectable, normally positioned meter numerals must not turn a genuine
/// neighboring rule into a note stem. These tests certify boundaries only;
/// they do not assert conversion of source meters into native chart timing.
final class PDFStaffMeterBoundaryTests: XCTestCase {
    private let phases: [CGFloat] = [0, 0.125, 0.25, 0.375]

    func testRealRulesBesideStackedMeterNumeralsSurviveAllRasterPhases() {
        check([.twoFour, .threeFour, .fourFour, .sixEight])
    }

    func testRegionalMeterProtectionStillRejectsNearbyHollowNoteStems() {
        check([.twoFourWithDownHead, .twoFourWithUpHead])
    }

    func testSingleAndMisalignedDigitsDoNotExemptFalseNoteStems() {
        check([.singleDigit, .misalignedDigits])
    }

    private enum Kind: String {
        case twoFour, threeFour, fourFour, sixEight
        case twoFourWithDownHead, twoFourWithUpHead, singleDigit, misalignedDigits
    }

    private func check(_ kinds: [Kind], file: StaticString = #filePath, line: UInt = #line) {
        for kind in kinds {
            for x in phases {
                for y in phases {
                    let label = "\(kind.rawValue), phase (\(x), \(y))"
                    do {
                        let systems = try fixture(kind: kind, phaseX: x, phaseY: y)
                        XCTAssertEqual(systems.count, 1, label, file: file, line: line)
                        guard let system = systems.first else { continue }
                        let expected = [CGFloat(60), 180, 300, 420, 540].map { $0 + x }
                        XCTAssertEqual(system.barlineXs.count, expected.count,
                            "Retain genuine rules without adding numeral or note spines: \(label)",
                            file: file, line: line)
                        XCTAssertEqual(system.barlineTypes,
                            [.single, .single, .single, .single, .single], label, file: file, line: line)
                        for (actual, desired) in zip(system.barlineXs, expected) {
                            XCTAssertEqual(actual, desired, accuracy: 0.8, label, file: file, line: line)
                        }
                    } catch {
                        XCTFail("Synthetic meter PDF failed for \(label): \(error)", file: file, line: line)
                    }
                }
            }
        }
    }

    private func fixture(kind: Kind, phaseX: CGFloat, phaseY: CGFloat) throws -> [PDFStaffSystemGeometry] {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 180)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.translateBy(x: phaseX, y: phaseY)
        context.setLineWidth(0.8)
        for y in stride(from: CGFloat(70), through: 90, by: 5) {
            context.move(to: CGPoint(x: 60, y: y))
            context.addLine(to: CGPoint(x: 540, y: y))
        }
        context.strokePath()
        for x in [CGFloat(60), 180, 300, 420, 540] { drawRule(x: x, in: context) }
        draw(kind: kind, in: context)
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

    private func drawHead(x: CGFloat, y: CGFloat, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.rotate(by: .pi / 9)
        context.setLineWidth(0.65)
        context.strokeEllipse(in: CGRect(x: -3.1, y: -1.5, width: 6.2, height: 3))
        context.restoreGState()
    }

    private func draw(kind: Kind, in context: CGContext) {
        if kind == .singleDigit || kind == .misalignedDigits {
            drawRule(x: 240, in: context)
            context.fillEllipse(in: CGRect(x: 234, y: 86, width: 6, height: 3))
            drawText("2", x: 241, y: 80, in: context)
            if kind == .misalignedDigits { drawText("4", x: 250, y: 70, in: context) }
            return
        }
        let numerator = kind == .threeFour ? "3" : kind == .fourFour ? "4" : kind == .sixEight ? "6" : "2"
        drawText(numerator, x: 420.55, y: 80, in: context)
        drawText(kind == .sixEight ? "8" : "4", x: 420.55, y: 70, in: context)
        if kind == .twoFourWithDownHead {
            drawRule(x: 428.75, from: 70, to: 86.4, in: context)
            drawHead(x: 431.66, y: 87.46, in: context)
        } else if kind == .twoFourWithUpHead {
            drawRule(x: 171.25, from: 73.6, to: 90, in: context)
            drawHead(x: 168.34, y: 72.54, in: context)
        }
    }

    private func drawText(_ text: String, x: CGFloat, y: CGFloat, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 10, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text,
            attributes: attributes) as CFAttributedString)
        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
#endif
