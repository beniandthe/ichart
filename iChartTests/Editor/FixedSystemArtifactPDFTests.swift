#if canImport(UIKit) && canImport(PDFKit) && canImport(PencilKit)
import PDFKit
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Actual exported PDF paint, distinct from model/layout-only evidence. Every
/// comparison uses synthetic valid archives and one runtime/font environment.
@MainActor
final class FixedSystemArtifactPDFTests: XCTestCase {
    func testAddingEndingsSectionsAndRehearsalLabelsKeepsPDFSystemsFixed() async throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for density in [StaffSystemDensity.standard, .dense] {
                let baseline = try fixture(style: style, density: density)
                var edited = baseline
                let ids = edited.measures.map(\.id)
                XCTAssertNotNil(edited.addEndingSpan(.ending1, startMeasureID: ids[3], endMeasureID: ids[8],
                    displayText: "1, 3 — Play softly, listen for the conductor cue and keep the final note ringing until the cutoff", endStyle: .open))
                appendLabel("VERSE", type: .sectionName, measureIndex: 10, to: &edited)
                appendLabel("B", type: .rehearsalMark, measureIndex: 14, to: &edited)
                try await assertFixedExport(from: baseline, to: edited,
                    expectedPDFText: ["softly", "conductor", "cutoff", "VERSE"],
                    name: "add-\(style.rawValue)-\(density.rawValue)")
            }
        }
    }

    func testEditingEndingRangeLabelAndHeightKeepsReopenedPDFSystemsFixed() async throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for density in [StaffSystemDensity.standard, .dense] {
                var baseline = try fixture(style: style, density: density)
                let ids = baseline.measures.map(\.id)
                XCTAssertNotNil(baseline.addRepeatSpan(startMeasureID: ids[2], endMeasureID: ids[9]))
                let first = try XCTUnwrap(baseline.addEndingSpan(.ending1,
                    startMeasureID: ids[4], endMeasureID: ids[5]))
                let second = try XCTUnwrap(baseline.addEndingSpan(.ending2,
                    startMeasureID: ids[6], endMeasureID: ids[7]))
                appendLabel("VERSE", type: .sectionName, measureIndex: 10, to: &baseline)
                appendLabel("B", type: .rehearsalMark, measureIndex: 14, to: &baseline)
                var edited = baseline
                XCTAssertTrue(edited.updateEndingDetails(first, startMeasureID: ids[3], endMeasureID: ids[10],
                    displayText: "1, 3 — Until conductor cue, carry the phrase and wait for a clear cutoff before repeating", endStyle: .open))
                XCTAssertTrue(edited.setRoadmapAnnotationVerticalOffset(first, to: 60))
                XCTAssertTrue(edited.updateEndingDetails(second, startMeasureID: ids[8], endMeasureID: ids[11],
                    displayText: "2, 4 — After the solo, return quietly and wait for the bandleader", endStyle: .closed))
                XCTAssertTrue(edited.setRoadmapAnnotationVerticalOffset(second, to: -60))
                edited.sectionLabels[0].text = "CHORUS LAST TIME"
                edited.sectionLabels[1].text = "C"
                try await assertFixedExport(from: baseline, to: edited,
                    expectedPDFText: ["conductor", "cutoff", "bandleader", "CHORUS"],
                    name: "edit-\(style.rawValue)-\(density.rawValue)")
            }
        }
    }

    func testPDFPaintOracleRejectsRealOnePixelMovementAndContentLoss() async throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let chart = try fixture(style: .rhythmSectionSheet, density: .standard)
        let page = layout(chart)
        let paper = try XCTUnwrap(page.pages.first)
        let glyph = try XCTUnwrap(page.systems.first?.measures.first?.chordLayouts.first)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exported = try await PDFChartExporter(exportDirectory: directory).exportPDF(for: chart)
        let document = try XCTUnwrap(PDFDocument(url: exported.url))
        let image = try raster(XCTUnwrap(document.page(at: 0)))
        let region = glyph.naturalFrame.insetBy(dx: -3, dy: -3)
            .offsetBy(dx: -paper.frame.minX, dy: -paper.frame.minY).integral
        let original = try XCTUnwrap(image.cropping(to: region))
        let originalBounds = CGRect(x: 0, y: 0, width: original.width, height: original.height)
        let originalSamples = try paintSamples(original, region: originalBounds)
        XCTAssertGreaterThan(originalSamples.filter(\.isDark).count, 6,
            "The negative control must contain actual exported chord paint")
        for offset in [CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let shifted = UIGraphicsImageRenderer(size: originalBounds.size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(originalBounds)
                UIImage(cgImage: original).draw(at: offset)
            }
            let shiftedSamples = try paintSamples(XCTUnwrap(shifted.cgImage), region: originalBounds)
            XCTAssertGreaterThan(zip(originalSamples, shiftedSamples).filter { pair in
                pair.0.isMeaningfullyDifferent(from: pair.1)
            }.count, 0, "A real one-pixel translation must not pass as PDF edge quantization: \(offset)")
        }

        let observedPairs: [(UInt8, UInt8)] = [(141, 110), (132, 100), (138, 115), (123, 136), (139, 109), (121, 148)]
        for pair in observedPairs {
            XCTAssertFalse(PaintSample(gray: pair.0).isMeaningfullyDifferent(from: PaintSample(gray: pair.1)),
                "The observed subpixel edge quantization must not become a false musical movement")
        }
        let rejectedPairs: [(UInt8, UInt8)] = [(0, 255), (255, 0), (95, 128), (127, 161), (96, 160)]
        for pair in rejectedPairs {
            XCTAssertTrue(PaintSample(gray: pair.0).isMeaningfullyDifferent(from: PaintSample(gray: pair.1)),
                "Content loss/addition, values outside the mid-gray band, and deltas over32 remain failures")
        }
        XCTAssertTrue(PaintSample(red: 110, green: 120, blue: 110)
            .isMeaningfullyDifferent(from: PaintSample(gray: 140)),
            "The quantization exception applies only to achromatic samples")
        XCTAssertTrue(originalSamples.contains {
            $0.isMeaningfullyDifferent(from: PaintSample(gray: 255))
        }, "Removing actual exported chord ink must fail")
    }

    private func fixture(style: ChartLayoutStyle, density: StaffSystemDensity) throws -> Chart {
        var chart = Chart.blank(title: "Fixed artifact PDF fixture", measureCount: 20, layoutStyle: style)
        chart.stylePreset = .plainWhite
        chart.staffSystemDensity = density
        chart.repeatWings = true
        let originalMeasures = chart.measures
        chart.systems = stride(from: 0, to: originalMeasures.count, by: 2).enumerated().map { row, start in
            ChartSystem(id: UUID(), index: row, spacingMode: .automatic, lineBreakRule: .forced,
                measures: Array(originalMeasures[start..<start + 2]))
        }
        XCTAssertTrue(chart.adoptPaperMeasureLayout(chart.systems.map { system in
            Dictionary(uniqueKeysWithValues: system.measures.enumerated().map { index, measure in
                (measure.id, Double(index) / 2...Double(index + 1) / 2)
            })
        }))
        for (index, id) in chart.measures.map(\.id).enumerated() {
            let text = index.isMultiple(of: 2) ? "C7" : "G7"
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text), rawInput: text,
                to: id, atFraction: 0, sourceInkData: ink(seed: UInt32(100 + index)).dataRepresentation()))
            if style == .rhythmSectionSheet {
                XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter],
                    drawingData: ink(seed: UInt32(200 + index)).dataRepresentation(), for: id))
            }
        }
        let page = layout(chart)
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: page)
        XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(ink(seed: 400).dataRepresentation(),
            coordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: page, relativeTo: pageFrame)))
        XCTAssertTrue(chart.setPageHandwrittenHeaderDrawing(ink(seed: 401).dataRepresentation(),
            coordinateSpace: PersistentInkCoordinateSpace(size: page.header.handwrittenFrame.size)))
        return chart
    }

    private func ink(seed: UInt32) -> PKDrawing {
        let points = [CGPoint(x: 12, y: 10), CGPoint(x: 18, y: 8), CGPoint(x: 24, y: 12)]
            .enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 0.8, azimuth: 0, altitude: .pi / 2)
            }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: UIColor(white: 0.06, alpha: 1)),
            path: PKStrokePath(controlPoints: points,
                creationDate: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)])
    }

    private func appendLabel(_ text: String, type: SectionLabelType, measureIndex: Int, to chart: inout Chart) {
        let measureID = chart.measures[measureIndex].id
        let system = chart.systems.first { $0.measures.contains { $0.id == measureID } }!
        chart.sectionLabels.append(SectionLabel(id: UUID(), text: text, type: type,
            anchorMeasureID: measureID, anchorSystemID: system.id, rawInput: text))
    }

    private func assertFixedExport(from baseline: Chart, to edited: Chart,
                                   expectedPDFText: [String], name: String) async throws {
        let encoded = try ChartPersistenceCoders.encoder.encode(edited)
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: encoded)
        XCTAssertEqual(reopened, edited)
        XCTAssertEqual(try sourceArchives(reopened), try sourceArchives(baseline),
            "Artifact changes and reopen must preserve every original source/drawing archive byte")
        XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, baseline.pageHandwrittenNotationCoordinateSpace)
        XCTAssertEqual(reopened.pageHandwrittenHeaderCoordinateSpace, baseline.pageHandwrittenHeaderCoordinateSpace)
        XCTAssertEqual(reopened.measures.map(\.chordEvents), baseline.measures.map(\.chordEvents))
        XCTAssertEqual(reopened.measures.map(\.rhythmMap), baseline.measures.map(\.rhythmMap))
        let before = layout(baseline)
        let after = layout(reopened)
        XCTAssertGreaterThanOrEqual(before.pages.count, 2, "The fixture must exercise page ownership")
        XCTAssertEqual(after.pages, before.pages)
        XCTAssertEqual(after.paperFrames, before.paperFrames)
        XCTAssertEqual(after.systems.map(\.frame), before.systems.map(\.frame))
        XCTAssertEqual(after.systems.map(\.staffLineYPositions), before.systems.map(\.staffLineYPositions))
        XCTAssertEqual(pageOwners(after), pageOwners(before))
        let oldMeasures = before.systems.flatMap(\.measures)
        let newMeasures = after.systems.flatMap(\.measures)
        XCTAssertEqual(newMeasures.map(\.staffFrame), oldMeasures.map(\.staffFrame))
        XCTAssertEqual(newMeasures.map(\.chordBandFrame), oldMeasures.map(\.chordBandFrame))
        XCTAssertEqual(newMeasures.map(\.writableFrame), oldMeasures.map(\.writableFrame))
        XCTAssertEqual(newMeasures.map(\.chordLayouts), oldMeasures.map(\.chordLayouts))
        XCTAssertEqual(newMeasures.map { $0.noteLayouts.map(NoteGeometry.init) },
            oldMeasures.map { $0.noteLayouts.map(NoteGeometry.init) })

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = PDFChartExporter(exportDirectory: directory)
        let firstPDF = try await exporter.exportPDF(for: baseline)
        let secondPDF = try await exporter.exportPDF(for: reopened)
        let first = try XCTUnwrap(PDFDocument(url: firstPDF.url))
        let second = try XCTUnwrap(PDFDocument(url: secondPDF.url))
        XCTAssertEqual(first.pageCount, before.pages.count)
        XCTAssertEqual(second.pageCount, first.pageCount)
        let exclusions = (annotationFrames(before) + annotationFrames(after)).map { $0.insetBy(dx: -4, dy: -4) }
        var visibleMusic = 0
        var changedMusic = 0
        var rawThresholdChanges = 0
        var ignoredEdgeFlips = 0
        for (index, paper) in before.pages.enumerated() {
            let oldPage = try XCTUnwrap(first.page(at: index))
            let newPage = try XCTUnwrap(second.page(at: index))
            XCTAssertEqual(oldPage.bounds(for: .mediaBox), newPage.bounds(for: .mediaBox))
            let oldImage = try raster(oldPage)
            let newImage = try raster(newPage)
            for measure in before.systems.filter({ paper.systemIDs.contains($0.id) }).flatMap(\.measures)
                where !measure.isPaperWritingPlaceholder {
                var regions = [measure.staffFrame.union(measure.chordBandFrame).insetBy(dx: -3, dy: -3)
                    .intersection(paper.frame)]
                for exclusion in exclusions { regions = regions.flatMap { subtract(exclusion, from: $0) } }
                for region in regions where region.width >= 2 && region.height >= 2 {
                    let local = region.offsetBy(dx: -paper.frame.minX, dy: -paper.frame.minY)
                    let oldMask = try paintSamples(oldImage, region: local)
                    let newMask = try paintSamples(newImage, region: local)
                    XCTAssertEqual(oldMask.count, newMask.count)
                    visibleMusic += oldMask.filter(\.isDark).count
                    let rawDifference = zip(oldMask, newMask).filter { pair in pair.0.isDark != pair.1.isDark }.count
                    let difference = zip(oldMask, newMask).filter { pair in
                        pair.0.isMeaningfullyDifferent(from: pair.1)
                    }.count
                    rawThresholdChanges += rawDifference
                    ignoredEdgeFlips += rawDifference - difference
                    changedMusic += difference
                    if difference > 0 {
                        let imageBounds = CGRect(x: 0, y: 0, width: oldImage.width, height: oldImage.height)
                        let crop = local.integral.intersection(imageBounds)
                        attach(try XCTUnwrap(oldImage.cropping(to: crop)),
                            name: "\(name)-page-\(index + 1)-measure-\(measure.index)-music-before")
                        attach(try XCTUnwrap(newImage.cropping(to: crop)),
                            name: "\(name)-page-\(index + 1)-measure-\(measure.index)-music-after")
                        let diagnostic = XCTAttachment(string: "case=\(name); page=\(index + 1); measure=\(measure.index); localMusicRegion=\(local); crop=\(crop); meaningfulChangedSamples=\(difference); rawThresholdFlips=\(rawDifference); beforeDarkSamples=\(oldMask.filter(\.isDark).count); afterDarkSamples=\(newMask.filter(\.isDark).count)")
                        diagnostic.name = "\(name)-page-\(index + 1)-measure-\(measure.index)-music-difference"
                        diagnostic.lifetime = .keepAlways
                        add(diagnostic)
                    }
                }
            }
            attach(oldImage, name: "\(name)-baseline-page-\(index + 1)")
            let attachment = XCTAttachment(image: UIImage(cgImage: newImage))
            attachment.name = "\(name)-export-page-\(index + 1)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertGreaterThan(visibleMusic, 1_000, "The comparison must cover real music paint outside annotation masks")
        XCTAssertEqual(changedMusic, 0,
            "\(name): Artifact edits must leave exported musical paint fixed outside old/new artifact frames")
        let paintSummary = XCTAttachment(string: "case=\(name); sampledDarkMusicPixels=\(visibleMusic); raw128ThresholdFlips=\(rawThresholdChanges); ignoredAchromaticEdgeFlips=\(ignoredEdgeFlips); meaningfulPaintChanges=\(changedMusic); exception=both samples achromatic96...160 and absolute intensity delta<=32; all other threshold changes must be zero")
        paintSummary.name = "\(name)-paint-comparison-summary"
        paintSummary.lifetime = .keepAlways
        add(paintSummary)
        let text = (0..<second.pageCount).compactMap { second.page(at: $0)?.string }.joined(separator: "\n")
        for expected in expectedPDFText {
            XCTAssertTrue(text.contains(expected), "Actual PDF must retain the edited artifact label: \(expected)")
        }
        XCTAssertEqual(try sourceArchives(reopened), try sourceArchives(baseline),
            "Export must not rewrite the original ink archives")
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth, height: 1_100))
    }

    private func attach(_ image: CGImage, name: String) {
        let attachment = XCTAttachment(image: UIImage(cgImage: image))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pageOwners(_ page: LeadSheetPageLayout) -> [UUID: Int] {
        var owners: [UUID: Int] = [:]
        for paper in page.pages {
            for system in page.systems where paper.systemIDs.contains(system.id) {
                for measure in system.measures {
                    if let id = measure.sourceMeasureID { owners[id] = paper.index }
                }
            }
        }
        return owners
    }

    private func annotationFrames(_ page: LeadSheetPageLayout) -> [CGRect] {
        page.systems.flatMap { system -> [CGRect] in
            system.endingLayouts.map(\.occupiedFrame)
                + system.roadmapMarkerLayouts.map { $0.frame.union(LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: $0)) }
                + [system.sectionTextFrame, system.roadmapTextFrame].compactMap { $0 }
                + system.measures.flatMap { $0.cueTextLayouts.map(\.frame) + $0.repeatMarkerLayouts.map(\.occupiedFrame) }
        }
    }

    private func sourceArchives(_ chart: Chart) throws -> [String: String] {
        let object = try JSONSerialization.jsonObject(with: ChartPersistenceCoders.encoder.encode(chart))
        var result: [String: String] = [:]
        func collect(_ object: Any, path: String) {
            if let values = object as? [String: Any] {
                for (key, value) in values {
                    if key.hasSuffix("Data"), let data = value as? String { result[path + "." + key] = data }
                    else { collect(value, path: path + "." + key) }
                }
            } else if let values = object as? [Any] {
                for (index, value) in values.enumerated() { collect(value, path: path + "[\(index)]") }
            }
        }
        collect(object, path: "chart")
        XCTAssertFalse(result.isEmpty)
        return result
    }

    private struct NoteGeometry: Equatable {
        let symbol: LeadSheetNoteLayout.SymbolStyle
        let glyph: NotationGlyphCatalog.Symbol?
        let frame: CGRect
        let staffSpace: CGFloat
        let head: LeadSheetNoteLayout.HeadStyle
        let stemStart: CGPoint?
        let stemEnd: CGPoint?
        let stemUp: Bool
        let flag: LeadSheetNoteLayout.FlagStyle
        let dot: CGRect?
        let tie: CGRect?
        let beam: CGPoint?
        init(_ note: LeadSheetNoteLayout) {
            symbol = note.symbolStyle; glyph = note.noteheadSymbol; frame = note.noteheadFrame
            staffSpace = note.staffSpace; head = note.headStyle; stemStart = note.stemStart; stemEnd = note.stemEnd
            stemUp = note.stemGoesUp; flag = note.flagStyle; dot = note.dotFrame; tie = note.tieFrame; beam = note.beamEndPoint
        }
    }

    private func raster(_ page: PDFPage) throws -> CGImage {
        let size = page.bounds(for: .mediaBox).size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.scaleBy(x: 1, y: -1)
            page.draw(with: .mediaBox, to: context.cgContext)
        }
        return try XCTUnwrap(image.cgImage)
    }

    private struct PaintSample {
        let red: UInt8
        let green: UInt8
        let blue: UInt8

        init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red; self.green = green; self.blue = blue
        }
        init(gray: UInt8) { self.init(red: gray, green: gray, blue: gray) }
        var isDark: Bool { red < 128 && green < 128 && blue < 128 }
        private var isAchromatic: Bool { red == green && green == blue }

        func isMeaningfullyDifferent(from other: PaintSample) -> Bool {
            guard isDark != other.isDark else { return false }
            // Adding ending/section text changed only3–4 mid-gray curve-edge
            // samples per C/G glyph in the captured regression, with exact
            // geometry and sub0.052px ink-centroid movement. Permit only that
            // bounded coverage quantization; never permit a pixel translation.
            let midGray: ClosedRange<UInt8> = 96...160
            let boundedCoverageQuantization = isAchromatic && other.isAchromatic
                && midGray.contains(red) && midGray.contains(other.red)
                && abs(Int(red) - Int(other.red)) <= 32
            return !boundedCoverageQuantization
        }
    }

    private func paintSamples(_ image: CGImage, region: CGRect) throws -> [PaintSample] {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let crop = try XCTUnwrap(image.cropping(to: region.integral.intersection(bounds)))
        var rgba = [UInt8](repeating: 255, count: crop.width * crop.height * 4)
        try rgba.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        }
        return stride(from: 0, to: rgba.count, by: 4).map {
            PaintSample(red: rgba[$0], green: rgba[$0 + 1], blue: rgba[$0 + 2])
        }
    }

    private func subtract(_ obstacle: CGRect, from frame: CGRect) -> [CGRect] {
        let shared = frame.intersection(obstacle)
        guard !frame.isNull, !frame.isEmpty, !shared.isNull, !shared.isEmpty else { return [frame] }
        return [CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: shared.minY - frame.minY),
            CGRect(x: frame.minX, y: shared.maxY, width: frame.width, height: frame.maxY - shared.maxY),
            CGRect(x: frame.minX, y: shared.minY, width: shared.minX - frame.minX, height: shared.height),
            CGRect(x: shared.maxX, y: shared.minY, width: frame.maxX - shared.maxX, height: shared.height)]
            .filter { $0.width > 0 && $0.height > 0 }
    }
}
#endif
