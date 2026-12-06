#if canImport(PDFKit)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import XCTest
@testable import iChart

/// Selectable synthetic chords are read against supplied measure geometry so
/// grouping regressions do not depend on the separate boundary detector.
final class PDFStaffChordGroupingTests: XCTestCase {
    func testCompleteRootedChordsWithSmallGapsRemainSeparateInsideOneCell() throws {
        for chords in [["C7", "Fmaj7", "Fm"], ["Bm7(b5)", "E7(b9)"], ["Dm7", "G7"]] {
            let rows = try readFixture { context in
                drawSequence(chords, at: CGPoint(x: 76, y: 540), gap: 10, in: context)
            }
            XCTAssertEqual(rows, [[chords.joined(separator: " "), "G7"]],
                "Separate roots inside a drawn measure must not become one invalid concatenated label")
            XCTAssertEqual(try rows[0][0].split(separator: " ").map { try ChordSymbolParser.parse(String($0)) },
                try chords.map(ChordSymbolParser.parse))
        }
    }

    func testDistinctRootsWithAMeasuredSmallNativeGapRemainSeparate() throws {
        let rows = try readFixture(verifyPage: { page in
            let source = try XCTUnwrap(page.string) as NSString
            let left = source.range(of: "Bm7(b5)")
            let right = source.range(of: "E7(b9)")
            XCTAssertNotEqual(left.location, NSNotFound)
            XCTAssertNotEqual(right.location, NSNotFound)
            guard left.location != NSNotFound, right.location != NSNotFound else { return }
            let lastGlyph = try XCTUnwrap(page.selection(for: NSRange(location: NSMaxRange(left) - 1, length: 1)))
                .bounds(for: page)
            let nextRoot = try XCTUnwrap(page.selection(for: NSRange(location: right.location, length: 1)))
                .bounds(for: page)
            let nativeGap = nextRoot.minX - lastGlyph.maxX
            XCTAssertGreaterThan(nativeGap, 2,
                "The fixture must establish real selected whitespace, not just a CoreText advance offset")
            XCTAssertLessThan(nativeGap, min(lastGlyph.height, nextRoot.height) * 0.65,
                "This gap must still reproduce the earlier height-based overjoin")
        }) { context in
            // PDFKit absorbs the 2.2pt CoreText offset into adjacent glyph
            // selection widths. Four points produces measurable whitespace;
            // the native bounds above verify the actual regression condition.
            drawSequence(["Bm7(b5)", "E7(b9)"], at: CGPoint(x: 76, y: 540), gap: 4, in: context)
        }
        XCTAssertEqual(rows, [["Bm7(b5) E7(b9)", "G7"]],
            "A small positive gap between complete roots can be narrower than inflated font selection height")
    }

    func testMajorAddedToneAndAlteredSlashSuffixesDoNotBecomeChordRoots() throws {
        let chords = ["Cmaj7", "FADD9", "Bb7(b9)/D"]
        let rows = try readFixture { context in
            drawSequence(chords, at: CGPoint(x: 76, y: 540), gap: 10, in: context)
        }
        XCTAssertEqual(rows, [["Cmaj7 FADD9 Bb7(b9)/D", "G7"]])
        XCTAssertEqual(try rows[0][0].split(separator: " ").map { try ChordSymbolParser.parse(String($0)) },
            try ["Cmaj7", "Fadd9", "Bb7(b9)/D"].map(ChordSymbolParser.parse),
            "Capital letters inside ADD and the slash bass stay part of their existing harmony")
    }

    func testSmallSpacesAroundSlashBassDoNotCreateExtraChordChanges() throws {
        let rows = try readFixture { context in
            var x: CGFloat = 76
            for (text, gap) in [("C", CGFloat(4)), ("/", 4), ("E", 10), ("G7", 4), ("/", 4), ("D", 0)] {
                x += drawText(text, at: CGPoint(x: x, y: 540), in: context) + gap
            }
        }
        XCTAssertEqual(rows, [["C/E G7/D", "G7"]],
            "A root following a slash completes the bass; it does not start another harmony")
    }

    func testAnIndependentBassOnlyChangeRepeatsThePreviousHarmonyInTheSameCell() throws {
        let changedBass = try readFixture { context in
            drawSequence(["Am(b5)", "/Eb"], at: CGPoint(x: 76, y: 540), gap: 8, in: context)
        }
        XCTAssertEqual(changedBass, [["Am(b5) Am(b5)/Eb", "G7"]],
            "A separately positioned slash-bass change retains both source events inside their one measure")

        let attachedBass = try readFixture { context in
            drawText("Am(b5)/Eb", at: CGPoint(x: 76, y: 540), in: context)
        }
        XCTAssertEqual(attachedBass, [["Am(b5)/Eb", "G7"]],
            "An ordinary tight slash chord stays one harmony rather than becoming a separate bass event")
    }

    func testUnknownChordLikeModifierStaysAvailableForReview() throws {
        let rows = try readFixture { context in
            drawSequence(["C7?", "Fmaj7"], at: CGPoint(x: 76, y: 540), gap: 10, in: context)
        }
        XCTAssertEqual(rows.map(\.count), [2])
        XCTAssertTrue(rows[0][0].contains("C7?"), "Do not accept the known root by deleting its unknown modifier")
        XCTAssertTrue(rows[0][0].contains("Fmaj7"), "Neighboring source harmony must remain available too")
        XCTAssertNotNil(PDFEditableChartDraft.issue(forMeasure: rows[0][0]))
        XCTAssertEqual(rows[0][1], "G7")
    }

    func testAnActuallyEnclosedRehearsalLetterDoesNotPrefixTheFollowingSlashChord() throws {
        let rows = try rehearsalFixture(box: .closed)
        XCTAssertEqual(rows, [["C/E G7/D", "G7"]],
            "A boxed rehearsal marker is annotation; its nearby overprint is not another chord letter")
    }

    func testTheSameBareLetterRemainsAChordAtTheSamePosition() throws {
        let rows = try rehearsalFixture(box: .none)
        XCTAssertEqual(rows, [["A C/E G7/D", "G7"]],
            "Neither the letter A nor its location is enough evidence to remove a printed chord")
    }

    func testAnOpenThreeSidedDecorationDoesNotHideTheLetter() throws {
        let rows = try rehearsalFixture(box: .open)
        XCTAssertEqual(rows, [["A C/E G7/D", "G7"]],
            "An incomplete enclosure is not positive evidence of a boxed rehearsal marker")
    }

    func testAClosedRetracedLDoesNotHideTheLetterInsideItsBounds() throws {
        let rows = try rehearsalFixture(box: .degenerateL)
        XCTAssertEqual(rows, [["A C/E G7/D", "G7"]],
            "Closing a four-vertex path does not establish an enclosure when a corner is retraced")
    }

    func testBoxedMultiCharacterChordLabelsRemainHarmony() throws {
        for chord in ["C7", "Am"] {
            let rows = try readFixture { context in
                let width = drawText(chord, at: CGPoint(x: 68, y: 540), in: context)
                context.setLineWidth(1)
                context.stroke(CGRect(x: 64, y: 535, width: width + 8, height: 31))
                drawText("Fmaj7", at: CGPoint(x: 68 + width + 18, y: 540), in: context)
            }
            XCTAssertEqual(rows, [["\(chord) Fmaj7", "G7"]],
                "A complete chord in a rectangle is not a single-letter rehearsal marker")
        }
    }

    func testBoxedBareRootsInsideAMeasureRemainHarmony() throws {
        for chord in ["A", "C"] {
            let rows = try readFixture { context in
                let width = drawText(chord, at: CGPoint(x: 180, y: 540), in: context)
                context.setLineWidth(1)
                context.stroke(CGRect(x: 176, y: 535, width: width + 8, height: 31))
                drawText("Fmaj7", at: CGPoint(x: 180 + width + 18, y: 540), in: context)
            }
            XCTAssertEqual(rows, [["\(chord) Fmaj7", "G7"]],
                "A closed rectangle inside a measure is not sufficient evidence to delete its bare chord root")
        }
    }

    private enum Box { case none, closed, open, degenerateL }

    private func rehearsalFixture(box: Box) throws -> [[String]] {
        try readFixture { context in
            drawText("A", at: CGPoint(x: 68, y: 540), in: context)
            if box == .closed {
                // The actual boxed-letter case has a duplicate text fragment.
                // Bare and incomplete-enclosure controls contain one real A.
                drawText("A", at: CGPoint(x: 68.2, y: 540), in: context)
            }
            if box != .none {
                context.setLineWidth(1)
                let frame = CGRect(x: 64, y: 535, width: 26, height: 31)
                if box == .closed {
                    context.stroke(frame)
                } else if box == .degenerateL {
                    context.move(to: CGPoint(x: frame.minX, y: frame.minY))
                    context.addLine(to: CGPoint(x: frame.minX, y: frame.maxY))
                    context.addLine(to: CGPoint(x: frame.minX, y: frame.minY))
                    context.addLine(to: CGPoint(x: frame.maxX, y: frame.minY))
                    context.closePath()
                    context.strokePath()
                } else {
                    context.move(to: CGPoint(x: frame.minX, y: frame.minY))
                    context.addLine(to: CGPoint(x: frame.minX, y: frame.maxY))
                    context.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
                    context.addLine(to: CGPoint(x: frame.maxX, y: frame.minY))
                    context.strokePath()
                }
            }
            drawSequence(["C/E", "G7/D"], at: CGPoint(x: 98, y: 540), gap: 10, in: context)
        }
    }

    private func readFixture(verifyPage: ((PDFPage) throws -> Void)? = nil,
                             draw: (CGContext) -> Void) throws -> [[String]] {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(0.8)
        for y in stride(from: CGFloat(500), through: 524, by: 6) {
            context.move(to: CGPoint(x: 56, y: y))
            context.addLine(to: CGPoint(x: 556, y: y))
        }
        for x in [CGFloat(56), 400, 556] {
            context.move(to: CGPoint(x: x, y: 500))
            context.addLine(to: CGPoint(x: x, y: 524))
        }
        context.strokePath()
        draw(context)
        drawText("G7", at: CGPoint(x: 420, y: 540), in: context)
        context.endPDFPage()
        context.closePDF()

        let document = try XCTUnwrap(PDFDocument(data: data as Data))
        let page = try XCTUnwrap(document.page(at: 0))
        let text = try XCTUnwrap(page.string)
        XCTAssertTrue(text.contains("G7"), "The synthetic fixture must retain selectable chord text")
        try verifyPage?(page)
        let geometry = PDFStaffSystemGeometry(staffFrame: CGRect(x: 56, y: 500, width: 500, height: 24),
            barlineXs: [56, 400, 556])
        return try PDFStaffChordReader.read(from: page, systems: [geometry])
    }

    private func drawSequence(_ values: [String], at origin: CGPoint, gap: CGFloat, in context: CGContext) {
        var x = origin.x
        for text in values {
            x += drawText(text, at: CGPoint(x: x, y: origin.y), in: context) + gap
        }
    }

    @discardableResult
    private func drawText(_ text: String, at origin: CGPoint, in context: CGContext) -> CGFloat {
        let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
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
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }
}
#endif
