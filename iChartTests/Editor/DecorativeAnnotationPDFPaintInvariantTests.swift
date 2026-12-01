#if canImport(UIKit) && canImport(PDFKit)
import CoreText
import PDFKit
import UIKit
import XCTest
@testable import iChart

/// Export/raster evidence complements the layout-only staff invariants. All
/// pixel comparisons use two exports in the same process and font environment.
@MainActor
final class DecorativeAnnotationPDFPaintInvariantTests: XCTestCase {
    func testMovedFormattedCuesAndFormsLeaveActualPDFMusicPaintFixedInBothStyles() async throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = PDFChartExporter(exportDirectory: directory)

        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var baseline = try fixture(style)
            let cueOwner = baseline.measures[4].id
            let markerOwner = baseline.measures[6].id
            let cueID = try XCTUnwrap(baseline.addCueText("Softly", anchorMeasureID: cueOwner, position: .above))
            let markerID = try XCTUnwrap(baseline.addPointRoadmapMarker(.dcAlFine, anchorMeasureID: markerOwner))
            let beforeLayout = layout(baseline)

            var edited = baseline
            XCTAssertTrue(edited.updateCueText(cueID, text: "First entrance\nSecond release", scale: 1.5))
            XCTAssertTrue(edited.setCueTextFormatting(cueID,
                to: CueTextFormatting(isBold: true, isItalic: true, alignment: .center)))
            XCTAssertTrue(edited.moveCueText(cueID, to: cueOwner, atFraction: 0.25,
                horizontalPlacement: .init(region: .measure, fraction: 0.25, wrapWidth: 180),
                manualVerticalOffset: -52))
            XCTAssertTrue(edited.setRoadmapAnnotationVerticalOffset(markerID, to: -72))
            XCTAssertTrue(edited.resizePointRoadmapMarker(markerID, byScaleDelta: 0.5))
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(edited))
            XCTAssertEqual(reopened, edited)
            let afterLayout = layout(reopened)
            assertFixedMusic(afterLayout, beforeLayout)
            XCTAssertEqual(reopened.measures.map(\.chordEvents), baseline.measures.map(\.chordEvents))

            let beforePDF = try await exporter.exportPDF(for: baseline)
            let afterPDF = try await exporter.exportPDF(for: reopened)
            let beforeDocument = try XCTUnwrap(PDFDocument(url: beforePDF.url))
            let afterDocument = try XCTUnwrap(PDFDocument(url: afterPDF.url))
            XCTAssertEqual(afterDocument.pageCount, beforeDocument.pageCount)
            XCTAssertEqual(afterDocument.pageCount, afterLayout.pages.count)
            let oldCue = try cue(cueID, in: beforeLayout)
            let newCue = try cue(cueID, in: afterLayout)
            let oldMarker = try marker(markerID, in: beforeLayout)
            let newMarker = try marker(markerID, in: afterLayout)
            XCTAssertNotEqual(newCue.frame, oldCue.frame)
            XCTAssertNotEqual(newMarker.frame, oldMarker.frame)
            let exclusions = [oldCue.frame, newCue.frame, oldMarker.frame, newMarker.frame]
                .map { $0.insetBy(dx: -4, dy: -4) }

            var comparedMusicInk = 0
            var changedMusicPixels = 0
            for (pageIndex, paper) in beforeLayout.pages.enumerated() {
                let beforePage = try XCTUnwrap(beforeDocument.page(at: pageIndex))
                let afterPage = try XCTUnwrap(afterDocument.page(at: pageIndex))
                XCTAssertEqual(afterPage.bounds(for: .mediaBox), beforePage.bounds(for: .mediaBox))
                let beforeImage = try raster(beforePage)
                let afterImage = try raster(afterPage)
                let systems = beforeLayout.systems.filter { paper.systemIDs.contains($0.id) }
                for measure in systems.flatMap(\.measures) where !measure.isPaperWritingPlaceholder {
                    let music = measure.staffFrame.union(measure.chordBandFrame).insetBy(dx: -3, dy: -3)
                    var regions = [music.intersection(paper.frame)]
                    for exclusion in exclusions {
                        regions = regions.flatMap { subtract(exclusion, from: $0) }
                    }
                    for region in regions where region.width >= 2 && region.height >= 2 {
                        let local = region.offsetBy(dx: -paper.frame.minX, dy: -paper.frame.minY)
                        let beforeMask = try darkMask(beforeImage, in: local)
                        let afterMask = try darkMask(afterImage, in: local)
                        XCTAssertEqual(afterMask.count, beforeMask.count)
                        comparedMusicInk += beforeMask.filter { $0 }.count
                        changedMusicPixels += zip(beforeMask, afterMask).filter { pair in pair.0 != pair.1 }.count
                    }
                }
                attach(afterImage, name: "\(style.rawValue) - actual PDF after cue and form edits - page \(pageIndex + 1)")
            }
            XCTAssertGreaterThan(comparedMusicInk, 400, "The export comparison must cover real staff, barline and chord paint")
            XCTAssertLessThanOrEqual(changedMusicPixels, max(4, comparedMusicInk / 1_000),
                "Moving decorations must not translate or reflow the exported music outside their own paint frames")

            let cuePageIndex = try XCTUnwrap(afterLayout.pages.firstIndex { paper in
                afterLayout.systems.contains { paper.systemIDs.contains($0.id)
                    && $0.measures.contains { $0.cueTextLayouts.contains { $0.id == cueID } } }
            })
            let cuePage = try XCTUnwrap(afterDocument.page(at: cuePageIndex))
            let cuePaper = afterLayout.pages[cuePageIndex].frame
            let cueText = (cuePage.string ?? "") as NSString
            for line in ["First entrance", "Second release"] {
                let range = cueText.range(of: line)
                XCTAssertNotEqual(range.location, NSNotFound, "The formatted PDF must retain both entered lines")
                if range.location != NSNotFound {
                    let textBounds = try XCTUnwrap(cuePage.selection(for: range)).bounds(for: cuePage)
                    let expected = CGRect(x: newCue.frame.minX - cuePaper.minX,
                        y: cuePaper.maxY - newCue.frame.maxY, width: newCue.frame.width, height: newCue.frame.height)
                    XCTAssertFalse(textBounds.isEmpty)
                    XCTAssertTrue(expected.insetBy(dx: -3, dy: -3).contains(textBounds),
                        "Formatted PDF text must use the same cue frame as the editor layout")
                }
            }

            let markerPageIndex = try XCTUnwrap(afterLayout.pages.firstIndex { paper in
                afterLayout.systems.contains { paper.systemIDs.contains($0.id)
                    && $0.roadmapMarkerLayouts.contains { $0.roadmapObjectID == markerID } }
            })
            let markerPaper = afterLayout.pages[markerPageIndex].frame
            let markerRegion = newMarker.frame.insetBy(dx: -3, dy: -3)
                .offsetBy(dx: -markerPaper.minX, dy: -markerPaper.minY)
            let oldPaint = try darkMask(raster(XCTUnwrap(beforeDocument.page(at: markerPageIndex))), in: markerRegion)
            let newPaint = try darkMask(raster(XCTUnwrap(afterDocument.page(at: markerPageIndex))), in: markerRegion)
            XCTAssertGreaterThan(zip(oldPaint, newPaint).filter { pair in !pair.0 && pair.1 }.count, 4,
                "The moved form mark must actually paint at its new shared-layout position in the PDF")
            XCTAssertEqual(reopened, edited, "Export must not modify saved formatting, ownership or source data")
        }
    }

    func testIndependentCueStylesChangePaintWithinSameFamilyAndFalsePreservesLegacy() throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for family in [ChartFontFamilyPreset?.none, .some(.petaluma)] {
                var chart = Chart.blank(title: "Cue style paint", measureCount: 1, layoutStyle: style)
                if let family { chart.setMatchedFontFamily(family) }
                let cueID = try XCTUnwrap(chart.addCueText("Hold softly\nThen release", anchorMeasureID: chart.measures[0].id))
                let cue = try XCTUnwrap(chart.cueText(id: cueID))
                let renderer = LeadSheetNotationRenderer(chart: chart)
                let baseFont = renderer.cueTextFont(emphasis: .normal, scale: 1.5)
                let baseMetrics = renderer.cueTextRenderMetrics(for: cue, maximumWidth: 300)
                let plain = try cueRaster(cue, formatting: nil, renderer: renderer)
                try assertVisibleCuePaint(plain)
                var explicitlyPlain = cue
                explicitlyPlain.formatting = CueTextFormatting()
                let falseMetrics = renderer.cueTextRenderMetrics(for: explicitlyPlain, maximumWidth: 300)
                XCTAssertEqual(falseMetrics.size, baseMetrics.size)
                XCTAssertEqual(falseMetrics.lineCount, baseMetrics.lineCount)
                let falsePaint = try cueRaster(cue, formatting: CueTextFormatting(), renderer: renderer)
                try assertVisibleCuePaint(falsePaint)
                XCTAssertEqual(try XCTUnwrap(falsePaint.pngData()),
                    try XCTUnwrap(plain.pngData()), "Explicit false formatting must preserve legacy pixels")

                for formatting in [CueTextFormatting(isBold: true), CueTextFormatting(isItalic: true)] {
                    let styledFont = renderer.cueTextFont(emphasis: .normal, scale: 1.5, formatting: formatting)
                    XCTAssertEqual(styledFont.familyName, baseFont.familyName,
                        "Styling must preserve the chart's text family, including single-face bundled fonts")
                    XCTAssertEqual(styledFont.pointSize, baseFont.pointSize)
                    assertFiniteNonsingular(CTFontGetMatrix(styledFont as CTFont))
                    let styled = try cueRaster(cue, formatting: formatting, renderer: renderer)
                    try assertVisibleCuePaint(styled)
                    XCTAssertNotEqual(try XCTUnwrap(styled.pngData()), try XCTUnwrap(plain.pngData()),
                        "Bold and Italic must each produce a visible change rather than silently retaining plain paint")
                }
            }
        }
    }

    func testItalicFallbackNormalizesZeroAndNonfiniteInheritedFontMatrices() {
        let shear = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        for inherited in [
            CGAffineTransform(a: 0, b: 0, c: 0, d: 0, tx: 0, ty: 0),
            CGAffineTransform(a: .nan, b: 0, c: 0, d: 1, tx: 0, ty: 0)
        ] {
            let transformed = LeadSheetCueTextFontMatrix.italicTransform(inheriting: inherited)
            assertFiniteNonsingular(transformed)
            XCTAssertEqual(transformed, shear,
                "An omitted/default or invalid font matrix must not turn explicit italic styling into a singular transform")
        }
        assertFiniteNonsingular(LeadSheetCueTextFontMatrix.italicTransform(inheriting: .identity))
    }

    private func fixture(_ style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Annotation PDF music invariant", measureCount: 8, layoutStyle: style)
        chart.stylePreset = .plainWhite
        let measures = chart.measures
        chart.systems = stride(from: 0, to: measures.count, by: 2).enumerated().map { row, start in
            ChartSystem(id: UUID(), index: row, spacingMode: .automatic, lineBreakRule: .forced,
                measures: Array(measures[start..<start + 2]))
        }
        XCTAssertTrue(chart.adoptPaperMeasureLayout(chart.systems.map { system in
            Dictionary(uniqueKeysWithValues: system.measures.enumerated().map { index, measure in
                (measure.id, Double(index) / 2...Double(index + 1) / 2)
            })
        }))
        for (index, id) in chart.measures.map(\.id).enumerated() {
            let text = index.isMultiple(of: 2) ? "C7" : "G7"
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text), rawInput: text,
                to: id, atFraction: 0))
            if style == .rhythmSectionSheet {
                XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: id))
            }
        }
        return chart
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth, height: 1_100))
    }

    private func assertFixedMusic(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.pages, expected.pages, file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.staffLineYPositions), expected.systems.map(\.staffLineYPositions), file: file, line: line)
        let actualMeasures = actual.systems.flatMap(\.measures)
        let expectedMeasures = expected.systems.flatMap(\.measures)
        XCTAssertEqual(actualMeasures.map(\.staffFrame), expectedMeasures.map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(actualMeasures.map(\.chordLayouts), expectedMeasures.map(\.chordLayouts), file: file, line: line)
        // Slash/rest layout IDs are generated per layout pass. Compare every
        // paint/style input rather than treating those ephemeral IDs as music.
        XCTAssertEqual(actualMeasures.map { $0.noteLayouts.map(NotePaintGeometry.init) },
            expectedMeasures.map { $0.noteLayouts.map(NotePaintGeometry.init) }, file: file, line: line)
    }

    private struct NotePaintGeometry: Equatable {
        let symbolStyle: LeadSheetNoteLayout.SymbolStyle
        let noteheadSymbol: NotationGlyphCatalog.Symbol?
        let noteheadFrame: CGRect
        let staffSpace: CGFloat
        let headStyle: LeadSheetNoteLayout.HeadStyle
        let stemStart: CGPoint?
        let stemEnd: CGPoint?
        let stemGoesUp: Bool
        let flagStyle: LeadSheetNoteLayout.FlagStyle
        let dotFrame: CGRect?
        let tieFrame: CGRect?
        let beamEndPoint: CGPoint?

        init(_ note: LeadSheetNoteLayout) {
            symbolStyle = note.symbolStyle
            noteheadSymbol = note.noteheadSymbol
            noteheadFrame = note.noteheadFrame
            staffSpace = note.staffSpace
            headStyle = note.headStyle
            stemStart = note.stemStart
            stemEnd = note.stemEnd
            stemGoesUp = note.stemGoesUp
            flagStyle = note.flagStyle
            dotFrame = note.dotFrame
            tieFrame = note.tieFrame
            beamEndPoint = note.beamEndPoint
        }
    }

    private func assertVisibleCuePaint(_ image: UIImage, file: StaticString = #filePath, line: UInt = #line) throws {
        let bitmap = try XCTUnwrap(image.cgImage, file: file, line: line)
        let mask = try darkMask(bitmap, in: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
        XCTAssertGreaterThan(mask.filter { $0 }.count, 6,
            "A style succeeds only if it paints visible cue text; a blank image differing from plain is a failure",
            file: file, line: line)
    }

    private func assertFiniteNonsingular(_ matrix: CGAffineTransform,
                                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue([matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty].allSatisfy(\.isFinite),
            "The actual text transform must be finite", file: file, line: line)
        let determinant = matrix.a * matrix.d - matrix.b * matrix.c
        XCTAssertTrue(determinant.isFinite && abs(determinant) > 0.000_001,
            "A singular text transform makes styled cues invisible", file: file, line: line)
    }

    private func cue(_ id: UUID, in layout: LeadSheetPageLayout) throws -> LeadSheetCueTextLayout {
        try XCTUnwrap(layout.systems.flatMap(\.measures).flatMap(\.cueTextLayouts).first { $0.id == id })
    }

    private func marker(_ id: UUID, in layout: LeadSheetPageLayout) throws -> LeadSheetRoadmapMarkerLayout {
        try XCTUnwrap(layout.systems.flatMap(\.roadmapMarkerLayouts).first { $0.roadmapObjectID == id })
    }

    private func raster(_ page: PDFPage) throws -> CGImage {
        let bounds = page.bounds(for: .mediaBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(origin: .zero, size: bounds.size))
            renderer.cgContext.translateBy(x: 0, y: bounds.height)
            renderer.cgContext.scaleBy(x: 1, y: -1)
            page.draw(with: .mediaBox, to: renderer.cgContext)
        }
        return try XCTUnwrap(image.cgImage)
    }

    private func cueRaster(_ cue: CueText, formatting: CueTextFormatting?,
                           renderer: LeadSheetNotationRenderer) throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 360, height: 150), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 360, height: 150))
            renderer.drawCueText(LeadSheetCueTextLayout(id: cue.id, text: cue.text,
                frame: CGRect(x: 20, y: 20, width: 300, height: 110),
                hitFrame: CGRect(x: 20, y: 20, width: 300, height: 110),
                position: cue.position, emphasis: .normal, scale: 1.5, beatFraction: nil,
                verticalOffset: 0, formatting: formatting))
        }
    }

    private func darkMask(_ image: CGImage, in rectangle: CGRect) throws -> [Bool] {
        let imageBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let clipped = rectangle.integral.intersection(imageBounds)
        let crop = try XCTUnwrap(image.cropping(to: clipped))
        var bytes = [UInt8](repeating: 255, count: crop.width * crop.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        }
        return stride(from: 0, to: bytes.count, by: 4).map {
            bytes[$0] < 128 && bytes[$0 + 1] < 128 && bytes[$0 + 2] < 128
        }
    }

    private func subtract(_ obstacle: CGRect, from frame: CGRect) -> [CGRect] {
        let intersection = frame.intersection(obstacle)
        guard !frame.isNull, !frame.isEmpty, !intersection.isNull, !intersection.isEmpty else { return [frame] }
        return [
            CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: intersection.minY - frame.minY),
            CGRect(x: frame.minX, y: intersection.maxY, width: frame.width, height: frame.maxY - intersection.maxY),
            CGRect(x: frame.minX, y: intersection.minY, width: intersection.minX - frame.minX, height: intersection.height),
            CGRect(x: intersection.maxX, y: intersection.minY, width: frame.maxX - intersection.maxX, height: intersection.height)
        ].filter { $0.width > 0 && $0.height > 0 }
    }

    private func attach(_ image: CGImage, name: String) {
        let attachment = XCTAttachment(image: UIImage(cgImage: image))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
