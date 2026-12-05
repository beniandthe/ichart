import CoreGraphics
import Foundation
import PDFKit

struct PDFStaffSystemGeometry {
    let staffFrame: CGRect
    let barlineXs: [CGFloat]
    /// One style for each boundary, including the two outside edges. An empty
    /// array keeps existing geometry-only callers compatible.
    var barlineTypes: [BarlineType] = []
}

/// Reads staff and barline geometry from rendered PDF rules. Coordinates
/// returned to text extraction use the PDF crop box's bottom-up space.
enum PDFStaffBarlineDetector {
    private struct StaffLine {
        var firstRow: Int
        var lastRow: Int
        var startX: Int
        var endX: Int
        var parallelRun: Range<Int>? = nil
        var hasConflictingParallelRuns = false

        var centerY: CGFloat { CGFloat(firstRow + lastRow) / 2 }
        var width: Int { endX - startX }
    }

    private struct Raster {
        let bounds: CGRect
        let scale: CGFloat
        let width: Int
        let height: Int
        let pixels: [UInt8]

        func isDark(x: Int, y: Int) -> Bool {
            pixels[y * width + x] < 150
        }

        func pdfX(_ x: CGFloat) -> CGFloat { bounds.minX + x / scale }
        func pdfY(_ y: CGFloat) -> CGFloat { bounds.maxY - y / scale }
    }

    private struct BarlineStroke {
        let firstColumn: Int
        let lastColumn: Int
        var x: CGFloat { CGFloat(firstColumn + lastColumn + 1) / 2 }
        let width: CGFloat
    }

    private struct Boundary {
        let x: CGFloat
        let type: BarlineType
    }

    private struct TextGlyph {
        let text: String
        let frame: CGRect
    }

    enum DetectionError: LocalizedError {
        case unableToRender
        case unsupportedLayout

        var errorDescription: String? {
            switch self {
            case .unableToRender:
                "The staff lines could not be read from this PDF page."
            case .unsupportedLayout:
                "This PDF page has a short or side-by-side staff that cannot be converted completely."
            }
        }
    }

    static func detect(in page: PDFPage) throws -> [PDFStaffSystemGeometry] {
        let raster = try render(page)
        let candidates = try staffLines(in: raster)
        let glyphs = textGlyphs(in: page, raster: raster)
        // Keep the original admission threshold. Shorter rules are retained
        // only to detect an unsupported staff instead of returning a partial draft.
        let minimumLength = Int(CGFloat(raster.width) * 0.35)
        let lines = candidates.filter { $0.width >= minimumLength }
        var systems: [PDFStaffSystemGeometry] = []
        var index = 0
        while index + 4 < lines.count {
            try Task.checkCancellation()
            let group = Array(lines[index..<(index + 5)])
            guard let spacing = staffSpacing(for: group, raster: raster) else {
                index += 1
                continue
            }
            let left = group.map(\.startX).max()!
            let right = group.map(\.endX).min()!
            let top = group.first!.centerY
            let bottom = group.last!.centerY
            let courtesy = courtesyTimeSignature(in: glyphs, left: left, right: right,
                top: top, bottom: bottom, spacing: spacing, scale: raster.scale)
            let meterGlyphRegions = stackedMeterGlyphRegions(in: glyphs, left: left, right: right,
                top: top, bottom: bottom, spacing: spacing, scale: raster.scale)
            let strokes = barlineStrokes(in: raster, lines: group,
                left: left, right: right, spacing: spacing, courtesy: courtesy,
                meterGlyphRegions: meterGlyphRegions)
            // A crop can cut through the middle of a measure. Do not turn
            // that clipped staff edge into an invented outside divider.
            let edgeTolerance = max(1, raster.scale)
            if (left <= 1 && !strokes.contains(where: { abs($0.x - CGFloat(left)) <= edgeTolerance }))
                || (right >= raster.width - 1
                    && !strokes.contains(where: { abs($0.x - CGFloat(right)) <= edgeTolerance })) {
                throw DetectionError.unableToRender
            }
            // A five-line group alone is insufficient. Require an interior
            // divider or a closing rule to establish a measurable system.
            if !strokes.isEmpty {
                let boundaries = mergedBoundaries(strokes, left: CGFloat(left), right: CGFloat(right),
                    tolerance: spacing * 0.85, scale: raster.scale,
                    courtesyStartX: courtesy?.lowerBound)
                if boundaries.count >= 2 {
                    systems.append(PDFStaffSystemGeometry(
                        staffFrame: CGRect(x: raster.pdfX(CGFloat(left)), y: raster.pdfY(bottom),
                            width: CGFloat(right - left) / raster.scale,
                            height: (bottom - top) / raster.scale),
                        barlineXs: boundaries.map { raster.pdfX($0.x) },
                        barlineTypes: boundaries.map(\.type)))
                }
            }
            index += 5
        }
        try rejectUnsupportedStaffGroups(candidates, coveredBy: systems, raster: raster)
        return systems
    }

    private static func render(_ page: PDFPage) throws -> Raster {
        let bounds = page.bounds(for: .cropBox)
        guard bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0,
              page.rotation.isMultiple(of: 360),
              let pageRef = page.pageRef else { throw DetectionError.unableToRender }
        let scale = min(2, 2_200 / max(bounds.width, bounds.height))
        guard scale >= 0.5 else { throw DetectionError.unableToRender }
        let width = Int(ceil(bounds.width * scale))
        let height = Int(ceil(bounds.height * scale))
        var pixels = [UInt8](repeating: 255, count: width * height)
        let rendered = pixels.withUnsafeMutableBytes { storage -> Bool in
            guard let context = CGContext(data: storage.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            // Draw in original PDF coordinates. PDFPage.draw applies its own
            // crop-origin transform, which would shift a nonzero crop twice.
            context.drawPDFPage(pageRef)
            return true
        }
        guard rendered else { throw DetectionError.unableToRender }
        return Raster(bounds: bounds, scale: scale, width: width, height: height, pixels: pixels)
    }

    private static func staffLines(in raster: Raster) throws -> [StaffLine] {
        let minimumLength = min(Int(CGFloat(raster.width) * 0.35), Int(64 * raster.scale))
        var lines: [StaffLine] = []
        for y in 0..<raster.height {
            if y.isMultiple(of: 128) { try Task.checkCancellation() }
            var start = 0
            var runs: [Range<Int>] = []
            for x in 0...raster.width {
                if x < raster.width, raster.isDark(x: x, y: y) { continue }
                if x - start >= minimumLength { runs.append(start..<x) }
                start = x + 1
            }
            runs.sort {
                $0.count == $1.count ? $0.lowerBound < $1.lowerBound : $0.count > $1.count
            }
            guard let longest = runs.first else { continue }
            let parallel = runs.dropFirst().first
            if let last = lines.last, y == last.lastRow + 1,
               abs(longest.lowerBound - last.startX) <= 2,
               abs(longest.upperBound - last.endX) <= 2 {
                lines[lines.count - 1].lastRow = y
                if let parallel, !last.hasConflictingParallelRuns {
                    if let previous = last.parallelRun {
                        if abs(previous.lowerBound - parallel.lowerBound) <= 2,
                           abs(previous.upperBound - parallel.upperBound) <= 2 {
                            let lower = min(previous.lowerBound, parallel.lowerBound)
                            let upper = max(previous.upperBound, parallel.upperBound)
                            lines[lines.count - 1].parallelRun = lower..<upper
                        } else {
                            lines[lines.count - 1].parallelRun = nil
                            lines[lines.count - 1].hasConflictingParallelRuns = true
                        }
                    } else {
                        // The other column can use a thinner rule. Keep its
                        // coherent extent even if it occupies fewer raster rows.
                        lines[lines.count - 1].parallelRun = parallel
                    }
                }
            } else {
                lines.append(StaffLine(firstRow: y, lastRow: y,
                    startX: longest.lowerBound, endX: longest.upperBound, parallelRun: parallel))
            }
        }
        return lines
    }

    private static func rejectUnsupportedStaffGroups(
        _ lines: [StaffLine], coveredBy systems: [PDFStaffSystemGeometry], raster: Raster
    ) throws {
        // Guard-only evidence includes the other column's rules, even when it
        // starts at a different height. It never adds a measure to the draft.
        let evidence = lines.flatMap { line -> [StaffLine] in
            guard let run = line.parallelRun else { return [line] }
            return [line, StaffLine(firstRow: line.firstRow, lastRow: line.lastRow,
                startX: run.lowerBound, endX: run.upperBound)]
        }.sorted { $0.firstRow < $1.firstRow }
        var columns: [[StaffLine]] = []
        for line in evidence {
            try Task.checkCancellation()
            if let column = columns.firstIndex(where: { column in
                let reference = column[0]
                let shared = min(reference.endX, line.endX) - max(reference.startX, line.startX)
                return CGFloat(shared) >= CGFloat(max(reference.width, line.width)) * 0.85
            }) {
                if let last = columns[column].last, line.firstRow <= last.lastRow + 1,
                   abs(last.startX - line.startX) <= 2, abs(last.endX - line.endX) <= 2 {
                    columns[column][columns[column].count - 1].lastRow = max(last.lastRow, line.lastRow)
                } else {
                    columns[column].append(line)
                }
            } else {
                columns.append([line])
            }
        }
        for column in columns {
            var index = 0
            while index + 4 < column.count {
                try Task.checkCancellation()
                let group = Array(column[index..<(index + 5)])
                guard let spacing = staffSpacing(for: group, raster: raster) else {
                    index += 1
                    continue
                }
                let left = group.map(\.startX).max()!
                let right = group.map(\.endX).min()!
                let top = group.first!.centerY
                let bottom = group.last!.centerY
                let frame = CGRect(x: raster.pdfX(CGFloat(left)), y: raster.pdfY(bottom),
                    width: CGFloat(right - left) / raster.scale, height: (bottom - top) / raster.scale)
                let tolerance = max(1, spacing / raster.scale * 0.15)
                guard systems.contains(where: {
                    $0.staffFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(frame)
                }) else { throw DetectionError.unsupportedLayout }
                index += 5
            }
        }
    }

    private static func staffSpacing(for lines: [StaffLine], raster: Raster) -> CGFloat? {
        let gaps = zip(lines, lines.dropFirst()).map { $1.centerY - $0.centerY }
        let spacing = gaps.reduce(0, +) / CGFloat(gaps.count)
        guard (2 * raster.scale...15 * raster.scale).contains(spacing),
              gaps.allSatisfy({ abs($0 - spacing) <= max(1, spacing * 0.12) }),
              lines.allSatisfy({ CGFloat($0.lastRow - $0.firstRow + 1) <= spacing * 0.35 }),
              let minimumWidth = lines.map(\.width).min(),
              let maximumWidth = lines.map(\.width).max(),
              CGFloat(minimumWidth) >= CGFloat(maximumWidth) * 0.85 else { return nil }
        let sharedWidth = lines.map(\.endX).min()! - lines.map(\.startX).max()!
        return CGFloat(sharedWidth) >= CGFloat(maximumWidth) * 0.85 ? spacing : nil
    }

    private static func textGlyphs(in page: PDFPage, raster: Raster) -> [TextGlyph] {
        let text = (page.string ?? "") as NSString
        var glyphs: [TextGlyph] = []
        var offset = 0
        while offset < text.length {
            let range = text.rangeOfComposedCharacterSequence(at: offset)
            defer { offset = NSMaxRange(range) }
            let value = text.substring(with: range)
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let selection = page.selection(for: range) else { continue }
            let frame = selection.bounds(for: page).standardized
            guard frame.minX.isFinite, frame.minY.isFinite,
                  frame.width.isFinite, frame.height.isFinite,
                  frame.width > 0, frame.height > 0 else { continue }
            glyphs.append(TextGlyph(text: value, frame: CGRect(
                x: (frame.minX - raster.bounds.minX) * raster.scale,
                y: (raster.bounds.maxY - frame.maxY) * raster.scale,
                width: frame.width * raster.scale, height: frame.height * raster.scale)))
        }
        return glyphs
    }

    private static func courtesyTimeSignature(in glyphs: [TextGlyph], left: Int, right: Int,
        top: CGFloat, bottom: CGFloat, spacing: CGFloat, scale: CGFloat
    ) -> Range<CGFloat>? {
        // A short horizontal staff tail may carry a courtesy meter after its
        // closing double. Require two explicitly readable stacked numerals;
        // neither an empty tail nor arbitrary notation proves a courtesy.
        let nearby = glyphs.filter {
            $0.frame.minX >= CGFloat(right) - spacing * 4
                && $0.frame.maxX <= CGFloat(right) + spacing * 0.5
                && $0.frame.midY >= top - spacing * 1.25
                && $0.frame.midY <= bottom + spacing * 1.25
        }
        let digits = nearby.filter {
            $0.text.count == 1 && $0.text.first?.isASCII == true
                && Int($0.text).map { (1...9).contains($0) } == true
        }
        for upper in digits {
            for lower in digits where lower.frame.midY > upper.frame.midY {
                guard [1, 2, 4, 8].contains(Int(lower.text)!),
                      abs(upper.frame.midX - lower.frame.midX) <= spacing * 0.4,
                      abs(lower.frame.midY - upper.frame.midY - spacing * 2)
                        <= max(scale, spacing * 0.3),
                      abs((upper.frame.midY + lower.frame.midY) / 2 - (top + bottom) / 2)
                        <= spacing * 1.25 else { continue }
                let start = min(upper.frame.minX, lower.frame.minX)
                let height = bottom - top
                let chordBandBottom = top - height * 0.05
                let chordBandTop = chordBandBottom - max(30 * scale, height * 1.8)
                let tail = glyphs.filter {
                    $0.frame.minX >= start - spacing
                        && $0.frame.midX <= CGFloat(right) + height * 2
                        && (($0.frame.midY >= top - spacing * 1.25
                                && $0.frame.midY <= bottom + spacing * 1.25)
                            || ($0.frame.minY >= chordBandTop && $0.frame.maxY <= chordBandBottom))
                }
                guard tail.count == 2, start > CGFloat(left) else { continue }
                return floor(start)..<ceil(max(upper.frame.maxX, lower.frame.maxX))
            }
        }
        return nil
    }

    /// Positive, selectable stacked numerals are notation, not lateral bodies
    /// belonging to an adjacent rule. Keep their individual two-dimensional
    /// regions so neither a staff-wide band nor a candidate rule is exempted.
    private static func stackedMeterGlyphRegions(in glyphs: [TextGlyph], left: Int, right: Int,
        top: CGFloat, bottom: CGFloat, spacing: CGFloat, scale: CGFloat
    ) -> [CGRect] {
        let digits = glyphs.filter {
            $0.text.count == 1 && $0.text.first?.isASCII == true
                && Int($0.text).map { (1...9).contains($0) } == true
                && $0.frame.minX >= CGFloat(left) - spacing * 0.5
                && $0.frame.maxX <= CGFloat(right) + spacing * 0.5
                && $0.frame.midY >= top - spacing * 1.25
                && $0.frame.midY <= bottom + spacing * 1.25
        }
        var regions: [CGRect] = []
        for upper in digits {
            for lower in digits where lower.frame.midY > upper.frame.midY {
                guard [1, 2, 4, 8].contains(Int(lower.text)!),
                      abs(upper.frame.midX - lower.frame.midX) <= spacing * 0.4,
                      abs(lower.frame.midY - upper.frame.midY - spacing * 2)
                        <= max(scale, spacing * 0.3),
                      abs((upper.frame.midY + lower.frame.midY) / 2 - (top + bottom) / 2)
                        <= spacing * 1.25 else { continue }
                for frame in [upper.frame, lower.frame] where !regions.contains(frame) {
                    regions.append(frame)
                }
            }
        }
        return regions
    }

    private static func barlineStrokes(
        in raster: Raster, lines: [StaffLine], left: Int, right: Int, spacing: CGFloat,
        courtesy: Range<CGFloat>?, meterGlyphRegions: [CGRect]
    ) -> [BarlineStroke] {
        let top = Int(ceil(lines.first!.centerY))
        let bottom = Int(floor(lines.last!.centerY))
        let height = bottom - top + 1
        func spansStaff(at x: Int) -> Bool {
            var darkCount = 0
            var gap = 0
            var longestGap = 0
            for y in top...bottom {
                if raster.isDark(x: x, y: y) {
                    darkCount += 1
                    gap = 0
                } else {
                    gap += 1
                    longestGap = max(longestGap, gap)
                }
            }
            // Staff intersections and a hollow notehead can complete the
            // total dark count of a shorter stem. A printed divider also
            // needs continuous vertical support through the interline gaps.
            return CGFloat(darkCount) >= CGFloat(height) * 0.90
                && longestGap <= max(1, Int(floor(spacing * 0.20)))
        }
        var columns: [[Int]] = []
        for x in left..<right {
            guard spansStaff(at: x) else { continue }
            if let last = columns.last?.last, x <= last + 1 {
                columns[columns.count - 1].append(x)
            } else {
                columns.append([x])
            }
        }
        let nonStaffRows = (top...bottom).filter { y in
            !lines.contains(where: { y >= $0.firstRow - 1 && y <= $0.lastRow + 1 })
        }
        let strokes = columns.map { column -> BarlineStroke in
            var first = column.first!
            var last = column.last!
            // Horizontal staff rules can end at the middle of a closing
            // vertical stroke. Measure its complete band, including the part
            // beyond that horizontal extent, before comparing rule widths.
            while first > 0 && spansStaff(at: first - 1) { first -= 1 }
            while last + 1 < raster.width && spansStaff(at: last + 1) { last += 1 }
            let lower = max(0, first - 1)
            let upper = min(raster.width - 1, last + 1)
            // Binary thresholding can round a heavy stroke down to an
            // ordinary rule. Include its antialiased edge coverage. A median
            // between staff lines ignores localized notehead or tie contact.
            let widths = nonStaffRows.map { y in
                (lower...upper).reduce(CGFloat.zero) { width, x in
                    width + CGFloat(255 - Int(raster.pixels[y * raster.width + x])) / 255
                }
            }.sorted()
            let width = widths.isEmpty ? CGFloat(last - first + 1) : widths[widths.count / 2]
            return BarlineStroke(firstColumn: first, lastColumn: last, width: width)
        }
        let ruleStrokes = strokes.filter { stroke in
            if courtesy?.contains(stroke.x) == true,
               abs(stroke.x - CGFloat(right)) > max(1, raster.scale) { return false }
            if stroke.width <= spacing * 0.60 { return true }
            // A final bar's heavy stroke can exceed the ordinary rule-width
            // limit. Admit it only with a nearby, thinner leading partner.
            guard stroke.width <= spacing * 0.85 else { return false }
            return strokes.contains { other in
                other.width <= spacing * 0.60 && stroke.width >= other.width * 1.5
                    && other.x < stroke.x && stroke.x - other.x <= spacing * 0.85
            }
        }
        // A nearby parallel bar is another vertical rule, not a notehead or
        // flag attached to this candidate. Exclude its support from the local
        // glyph-contact test, retaining double and thin/heavy final bars.
        var verticalSupport = [Bool](repeating: false, count: raster.width)
        for stroke in ruleStrokes {
            for x in stroke.firstColumn...stroke.lastColumn { verticalSupport[x] = true }
        }
        return ruleStrokes.compactMap { stroke in
            let x = (stroke.firstColumn + stroke.lastColumn) / 2
            let outside = max(2, Int(spacing * 0.50))
            let upperRow = max(0, top - outside)
            let lowerRow = min(raster.height - 1, bottom + outside)
            // Stems and clef spines usually continue outside the staff;
            // a barline has its vertical endpoints at the outer staff lines.
            guard !raster.isDark(x: x, y: upperRow),
                  !raster.isDark(x: x, y: lowerRow),
                  !hasGlyphBody(around: Array(stroke.firstColumn...stroke.lastColumn),
                                raster: raster, lines: lines, spacing: spacing,
                                verticalSupport: verticalSupport,
                                ignoringInkIn: courtesy, meterGlyphRegions: meterGlyphRegions)
            else { return nil }
            return stroke
        }
    }

    private static func hasGlyphBody(
        around columns: [Int], raster: Raster, lines: [StaffLine], spacing: CGFloat,
        verticalSupport: [Bool], ignoringInkIn courtesy: Range<CGFloat>?,
        meterGlyphRegions: [CGRect]
    ) -> Bool {
        let first = columns.first!
        let last = columns.last!
        let reach = max(3, Int(ceil(spacing * 0.8)))
        let bodyWidth = max(2, Int(ceil(spacing * 0.35)))
        let minimumBodyRows = max(2, Int(ceil(spacing * 0.15)))
        // Mask only neighboring numerals. A candidate running through a
        // numeral's own horizontal region must retain its body test; otherwise
        // the stack's spines could become artificial measure boundaries.
        let candidateX = CGFloat(first + last + 1) / 2
        let lateralMeterGlyphRegions = meterGlyphRegions.filter {
            $0.maxX <= candidateX || $0.minX >= candidateX
        }
        func isMeterGlyphInk(x: Int, y: Int) -> Bool {
            let point = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
            return lateralMeterGlyphRegions.contains { $0.contains(point) }
        }
        func attachedInkWidth(from edge: Int, direction: Int, y: Int) -> Int {
            var ink = 0
            var gap = 0
            for distance in 1...reach {
                let x = edge + direction * distance
                guard x >= 0, x < raster.width, !verticalSupport[x] else { break }
                if courtesy?.contains(CGFloat(x)) == true || isMeterGlyphInk(x: x, y: y) { break }
                if raster.isDark(x: x, y: y) {
                    ink += 1
                    gap = 0
                } else {
                    if ink == 0 { break }
                    gap += 1
                    if gap > 1 { break }
                }
            }
            return ink
        }
        var bodyRows = 0
        for y in Int(ceil(lines.first!.centerY))...Int(floor(lines.last!.centerY)) {
            guard !lines.contains(where: { y >= $0.firstRow - 1 && y <= $0.lastRow + 1 }) else { continue }
            let leftInk = attachedInkWidth(from: first, direction: -1, y: y)
            let rightInk = attachedInkWidth(from: last, direction: 1, y: y)
            // A tie or slur can cross a genuine barline, leaving connected
            // ink on both sides. A notehead or flag extends mainly from one
            // side of its stem; nearby ink without contact does not count.
            let widestSide = max(leftInk, rightInk)
            let otherSide = min(leftInk, rightInk)
            if widestSide >= bodyWidth, otherSide <= max(1, widestSide / 3) {
                bodyRows += 1
                // A compact notehead can occupy only a few rows. Requiring
                // 45% of the entire staff height admitted these stems as bars.
                if bodyRows >= minimumBodyRows { return true }
            } else {
                bodyRows = 0
            }
        }
        // A hollow notehead's contour may meet the stem through neighboring
        // rows, and its upper/lower lobes need not land on consecutive raster
        // rows. This fallback keeps real edge contact and measures the same
        // side within one compact, staff-relative vertical window.
        func grayAttachedInkWidth(from edge: Int, direction: Int, y: Int) -> CGFloat {
            var ink: CGFloat = 0
            var gap = 0
            for distance in 1...reach {
                let x = edge + direction * distance
                guard x >= 0, x < raster.width, !verticalSupport[x] else { break }
                if courtesy?.contains(CGFloat(x)) == true || isMeterGlyphInk(x: x, y: y) { break }
                let coverage = CGFloat(255 - Int(raster.pixels[y * raster.width + x])) / 255
                if coverage > 0.06 {
                    ink += coverage
                    gap = 0
                } else {
                    // Antialiased contact is admissible; an initially white
                    // pixel must still separate a detached neighboring glyph.
                    if ink == 0 { break }
                    gap += 1
                    if gap > 1 { break }
                }
            }
            return ink
        }
        let rows = (Int(ceil(lines.first!.centerY))...Int(floor(lines.last!.centerY))).compactMap {
            y -> (y: Int, left: CGFloat, right: CGFloat)? in
            guard !lines.contains(where: { y >= $0.firstRow - 1 && y <= $0.lastRow + 1 }) else { return nil }
            return (y, grayAttachedInkWidth(from: first, direction: -1, y: y),
                    grayAttachedInkWidth(from: last, direction: 1, y: y))
        }
        let windowHeight = max(minimumBodyRows, Int(ceil(spacing)))
        for start in rows.indices {
            let window = rows[start...].prefix { $0.y - rows[start].y < windowHeight }
            let leftBodyRows = window.filter { $0.left >= CGFloat(bodyWidth) }.count
            let rightBodyRows = window.filter { $0.right >= CGFloat(bodyWidth) }.count
            guard leftBodyRows >= minimumBodyRows || rightBodyRows >= minimumBodyRows else { continue }
            // Do not let a later unilateral suffix discard an earlier opposite
            // branch of the same sloped crossing. Body evidence stays within
            // one staff space; bilateral protection includes its surrounding
            // one-space neighborhood above and below.
            let contextTop = rows[start].y - windowHeight
            let contextBottom = (window.last?.y ?? rows[start].y) + windowHeight
            let context = rows.filter { $0.y >= contextTop && $0.y <= contextBottom }
            // Discount at most one pixel of the stroke's antialiased fringe.
            let leftSupport = context.reduce(CGFloat.zero) { $0 + max(0, $1.left - 1) }
            let rightSupport = context.reduce(CGFloat.zero) { $0 + max(0, $1.right - 1) }
            let allowedOpposite = max(CGFloat(minimumBodyRows), max(leftSupport, rightSupport) / 3)
            if leftBodyRows >= minimumBodyRows && rightSupport <= allowedOpposite
                || rightBodyRows >= minimumBodyRows && leftSupport <= allowedOpposite {
                return true
            }
        }
        return false
    }

    private static func mergedBoundaries(
        _ strokes: [BarlineStroke], left: CGFloat, right: CGFloat, tolerance: CGFloat, scale: CGFloat,
        courtesyStartX: CGFloat?
    ) -> [Boundary] {
        var groups: [[BarlineStroke]] = []
        for stroke in strokes.sorted(by: { $0.x < $1.x }) {
            // Bound the whole cluster; adjacent stroke pairs must not chain
            // across an arbitrarily wide series of distinct boundaries.
            if let first = groups.last?.first, stroke.x - first.x <= tolerance {
                groups[groups.count - 1].append(stroke)
            } else {
                groups.append([stroke])
            }
        }
        var boundaries = groups.map { group -> Boundary in
            let first = group.first!
            let last = group.last!
            let type: BarlineType
            if group.count == 1 {
                type = .single
            } else if last.width >= first.width * 1.5,
                      last.width - first.width >= max(1, scale * 0.5) {
                type = .final
            } else {
                type = .double
            }
            return Boundary(x: group.map(\.x).reduce(0, +) / CGFloat(group.count), type: type)
        }
        if let first = boundaries.first, first.x - left <= tolerance {
            boundaries[0] = Boundary(x: left, type: first.type)
        } else {
            boundaries.insert(Boundary(x: left, type: .single), at: 0)
        }
        if let last = boundaries.last, let courtesyStartX,
           last.type != .single, last.x < courtesyStartX,
           courtesyStartX - last.x <= tolerance * 1.5 {
            // The paired rule closes the music before the identified courtesy
            // numerals. Their short staff extension is not an empty measure.
            return boundaries
        }
        if let last = boundaries.last, right - last.x <= tolerance {
            boundaries[boundaries.count - 1] = Boundary(x: right, type: last.type)
        } else {
            boundaries.append(Boundary(x: right, type: .single))
        }
        return boundaries
    }
}
