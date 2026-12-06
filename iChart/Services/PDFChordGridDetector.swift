import CoreGraphics
import Foundation
import PDFKit

struct PDFChordGridSystemGeometry {
    let contentFrame: CGRect
    let barlineXs: [CGFloat]
    /// Observed styles parallel to `barlineXs`; empty for geometry-only callers.
    var barlineTypes: [BarlineType] = []
    var uncertainCellIndices: Set<Int> = []
}

/// Conservative geometry for unrotated, staffless rows with drawn outside rules.
/// Coordinates use the PDF crop box's original, bottom-up coordinate space.
enum PDFChordGridDetector {
    enum DetectionError: LocalizedError {
        case unableToRender
        case unsupportedLayout

        var errorDescription: String? {
            switch self {
            case .unableToRender: "The chord-grid rules could not be read from this PDF page."
            case .unsupportedLayout: "This PDF page has an incomplete or ambiguous chord-grid row."
            }
        }
    }

    private struct Raster {
        let bounds: CGRect
        let scale: CGFloat
        let width: Int
        let height: Int
        let pixels: [UInt8]
        func dark(_ x: Int, _ y: Int) -> Bool { pixels[y * width + x] < 150 }
        func pdfX(_ x: CGFloat) -> CGFloat { bounds.minX + x / scale }
        func pdfY(_ y: CGFloat) -> CGFloat { bounds.maxY - y / scale }
    }

    private struct Glyph {
        let text: String
        let frame: CGRect
    }

    private struct Stroke {
        var minX: Int
        var maxX: Int
        var minTop: Int
        var maxTop: Int
        var minBottom: Int
        var maxBottom: Int
        var x: CGFloat { CGFloat(minX + maxX) / 2 }
        var top: CGFloat { CGFloat(minTop + maxTop) / 2 }
        var bottom: CGFloat { CGFloat(minBottom + maxBottom) / 2 }
    }

    private struct Row {
        var strokes: [Stroke]
        var minTop: CGFloat
        var maxTop: CGFloat
        var minBottom: CGFloat
        var maxBottom: CGFloat
        var top: CGFloat { maxTop }
        var bottom: CGFloat { minBottom }
    }

    private struct Boundary {
        let x: CGFloat
        let type: BarlineType
    }

    private struct ResidualComponent {
        let pixelCount: Int
        let frame: CGRect
    }

    static func detect(in page: PDFPage) throws -> [PDFChordGridSystemGeometry] {
        let raster = try render(page)
        let glyphs = try selectableGlyphs(in: page)
        let strokes = try verticalStrokes(in: raster).filter { stroke in
            let frame = CGRect(x: raster.pdfX(CGFloat(stroke.minX)), y: raster.pdfY(stroke.bottom),
                width: CGFloat(stroke.maxX - stroke.minX + 1) / raster.scale,
                height: (stroke.bottom - stroke.top) / raster.scale)
            return !glyphs.contains { glyph in
                let overlap = frame.intersection(glyph.frame)
                return !overlap.isNull && overlap.width >= frame.width * 0.25
                    && overlap.height >= max(3, frame.height * 0.15)
            }
        }
        let rows = groupedRows(strokes, scale: raster.scale)
        let textMask = try glyphMask(glyphs, in: raster)
        let minimumSpan = max(72 * raster.scale, CGFloat(raster.width) * 0.12)
        var candidates: [(row: Row, xs: [CGFloat], barlineTypes: [BarlineType])] = []
        var incompleteRows: [Row] = []
        for row in rows {
            try Task.checkCancellation()
            let boundaries = consolidatedBoundaries(row.strokes, glyphs: glyphs, raster: raster)
            let xs = boundaries.map(\.x)
            guard xs.count >= 2, let first = xs.first, let last = xs.last,
                  last - first >= max(minimumSpan, (row.bottom - row.top) * 1.5) else {
                incompleteRows.append(row)
                continue
            }
            // Close rules represent bar styles, not tiny invented measures.
            guard zip(xs, xs.dropFirst()).allSatisfy({ $1 - $0 >= 12 * raster.scale }) else {
                throw DetectionError.unsupportedLayout
            }
            candidates.append((row, xs, boundaries.map(\.type)))
        }

        let established = candidates.filter { $0.xs.count >= 3 }
        for row in incompleteRows {
            // Compare against established music rows before treating a lone
            // rule and nearby A–G text as an incomplete row. A smaller boxed
            // form label or ending hook is not another measure system.
            let matchesHeight = established.contains {
                abs(($0.row.bottom - $0.row.top) - (row.bottom - row.top)) <= 2 * raster.scale
            }
            if matchesHeight && hasPotentialChord(in: row, glyphs: glyphs, raster: raster) {
                throw DetectionError.unsupportedLayout
            }
        }
        var systems: [PDFChordGridSystemGeometry] = []
        for candidate in candidates {
            let row = candidate.row
            // Two sides alone can also be a boxed heading or ending bracket.
            // Permit a one-cell continuation only with an established row of
            // the same height. Neither outside edge is inferred or added.
            if candidate.xs.count == 2 {
                guard established.contains(where: {
                    abs(($0.row.bottom - $0.row.top) - (row.bottom - row.top)) <= 2 * raster.scale
                }) else { throw DetectionError.unsupportedLayout }
            }
            let xs = candidate.xs
            let frame = CGRect(x: raster.pdfX(xs[0]), y: raster.pdfY(row.bottom),
                width: (xs[xs.count - 1] - xs[0]) / raster.scale,
                height: (row.bottom - row.top) / raster.scale)
            let uncertain = try uncertainCells(in: row, boundaries: xs, textMask: textMask, raster: raster)
            systems.append(.init(contentFrame: frame, barlineXs: xs.map(raster.pdfX),
                barlineTypes: candidate.barlineTypes,
                uncertainCellIndices: uncertain))
        }
        return systems
    }

    private static func render(_ page: PDFPage) throws -> Raster {
        let bounds = page.bounds(for: .cropBox)
        guard [bounds.minX, bounds.minY, bounds.width, bounds.height].allSatisfy(\.isFinite),
              bounds.width > 0, bounds.height > 0, page.rotation.isMultiple(of: 360),
              let reference = page.pageRef else { throw DetectionError.unableToRender }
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
            context.drawPDFPage(reference)
            return true
        }
        guard rendered else { throw DetectionError.unableToRender }
        return Raster(bounds: bounds, scale: scale, width: width, height: height, pixels: pixels)
    }

    private static func selectableGlyphs(in page: PDFPage) throws -> [Glyph] {
        let text = (page.string ?? "") as NSString
        var offset = 0
        var result: [Glyph] = []
        while offset < text.length {
            if offset.isMultiple(of: 128) { try Task.checkCancellation() }
            let range = text.rangeOfComposedCharacterSequence(at: offset)
            offset = NSMaxRange(range)
            let string = text.substring(with: range)
            guard !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let selection = page.selection(for: range) else { continue }
            let frame = selection.bounds(for: page).standardized
            // Tiny invisible accessibility labels are not visible glyph bodies.
            guard [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite),
                  frame.height >= 4, frame.width >= 0.3 else { continue }
            result.append(Glyph(text: string, frame: frame))
        }
        return result
    }

    private static func verticalStrokes(in raster: Raster) throws -> [Stroke] {
        let minimumHeight = Int(ceil(18 * raster.scale))
        let maximumHeight = min(Int(floor(150 * raster.scale)), Int(CGFloat(raster.height) * 0.3) - 1)
        let gapLimit = max(1, Int(floor(raster.scale * 0.5)))
        let endpointTolerance = max(1, Int(ceil(raster.scale)))
        let maximumWidth = max(1, Int(ceil(3 * raster.scale)))
        var strokes: [Stroke] = []
        for x in 0..<raster.width {
            if x.isMultiple(of: 32) { try Task.checkCancellation() }
            var y = 0
            while y < raster.height {
                while y < raster.height && !raster.dark(x, y) { y += 1 }
                let start = y
                var lastDark = y - 1
                var darkCount = 0
                while y < raster.height {
                    if raster.dark(x, y) {
                        lastDark = y
                        darkCount += 1
                    } else if y - lastDark > gapLimit { break }
                    y += 1
                }
                let bottom = lastDark + 1
                let length = bottom - start
                guard length >= minimumHeight, length <= maximumHeight,
                      CGFloat(darkCount) / CGFloat(length) >= 0.94 else { continue }
                if let index = strokes.indices.reversed().first(where: { index in
                    let stroke = strokes[index]
                    return x <= stroke.maxX + 1 && x >= stroke.minX
                        && x - stroke.minX + 1 <= maximumWidth
                        && max(stroke.maxTop, start) - min(stroke.minTop, start) <= endpointTolerance
                        && max(stroke.maxBottom, bottom) - min(stroke.minBottom, bottom) <= endpointTolerance
                }) {
                    strokes[index].maxX = x
                    strokes[index].minTop = min(strokes[index].minTop, start)
                    strokes[index].maxTop = max(strokes[index].maxTop, start)
                    strokes[index].minBottom = min(strokes[index].minBottom, bottom)
                    strokes[index].maxBottom = max(strokes[index].maxBottom, bottom)
                } else {
                    strokes.append(.init(minX: x, maxX: x, minTop: start, maxTop: start,
                        minBottom: bottom, maxBottom: bottom))
                }
            }
        }
        return strokes
    }

    private static func groupedRows(_ strokes: [Stroke], scale: CGFloat) -> [Row] {
        let tolerance = max(1, 2 * scale)
        var rows: [Row] = []
        for stroke in strokes.sorted(by: { $0.top == $1.top ? $0.x < $1.x : $0.top < $1.top }) {
            if let index = rows.firstIndex(where: {
                max($0.maxTop, stroke.top) - min($0.minTop, stroke.top) <= tolerance
                    && max($0.maxBottom, stroke.bottom) - min($0.minBottom, stroke.bottom) <= tolerance
            }) {
                rows[index].strokes.append(stroke)
                rows[index].minTop = min(rows[index].minTop, stroke.top)
                rows[index].maxTop = max(rows[index].maxTop, stroke.top)
                rows[index].minBottom = min(rows[index].minBottom, stroke.bottom)
                rows[index].maxBottom = max(rows[index].maxBottom, stroke.bottom)
            } else {
                rows.append(.init(strokes: [stroke], minTop: stroke.top, maxTop: stroke.top,
                    minBottom: stroke.bottom, maxBottom: stroke.bottom))
            }
        }
        return rows.sorted { $0.top < $1.top }
    }

    private static func consolidatedBoundaries(_ strokes: [Stroke], glyphs: [Glyph], raster: Raster) -> [Boundary] {
        let ordered = strokes.sorted { $0.x < $1.x }
        var clusters: [[Stroke]] = []
        for stroke in ordered {
            if let last = clusters.last, let first = last.first, let previous = last.last,
               // Exported double/repeat rules can be four points apart.
               // Bound the entire cluster so neighboring measures cannot
               // collapse through a chain of individually close strokes.
               stroke.x - first.x <= 4.25 * raster.scale,
               stroke.x - previous.x <= 4.25 * raster.scale,
               !glyphs.contains(where: {
                   let x = ($0.frame.midX - raster.bounds.minX) * raster.scale
                   let y = (raster.bounds.maxY - $0.frame.midY) * raster.scale
                   return x > previous.x && x < stroke.x && y >= stroke.top && y <= stroke.bottom
               }) {
                clusters[clusters.count - 1].append(stroke)
            } else { clusters.append([stroke]) }
        }
        return clusters.enumerated().map { index, cluster in
            // Keep real outside rules instead of extending or averaging them.
            let x: CGFloat
            if index == 0 { x = cluster.first!.x }
            else if index == clusters.count - 1 { x = cluster.last!.x }
            else { x = cluster.map(\.x).reduce(0, +) / CGFloat(cluster.count) }
            return Boundary(x: x, type: barlineType(for: cluster, raster: raster))
        }
    }

    private static func barlineType(for cluster: [Stroke], raster: Raster) -> BarlineType {
        // The stroke-width cap can split one thick rule into adjacent pieces.
        // Count connected ink rules, without changing the boundary cluster.
        var rules: [ClosedRange<Int>] = []
        for stroke in cluster.sorted(by: { $0.minX < $1.minX }) {
            if let last = rules.last, stroke.minX <= last.upperBound + 1 {
                rules[rules.count - 1] = last.lowerBound...max(last.upperBound, stroke.maxX)
            } else { rules.append(stroke.minX...stroke.maxX) }
        }
        guard rules.count >= 2 else { return .single }
        guard rules.count == 2,
              let sharedTop = cluster.map(\.top).max(),
              let sharedBottom = cluster.map(\.bottom).min() else { return .double }
        let height = sharedBottom - sharedTop
        let top = max(0, Int(ceil(sharedTop + height * 0.25)))
        let bottom = min(raster.height, Int(floor(sharedBottom - height * 0.25)))
        guard top < bottom else { return .double }

        func inkWidth(_ rule: ClosedRange<Int>) -> CGFloat {
            // Include the antialias fringe and average the shared middle of
            // both rules. Binary widths vary with subpixel placement alone.
            let left = max(0, rule.lowerBound - 1)
            let right = min(raster.width - 1, rule.upperBound + 1)
            var coverage: CGFloat = 0
            for y in top..<bottom {
                for x in left...right {
                    coverage += CGFloat(255 - raster.pixels[y * raster.width + x]) / 255
                }
            }
            return coverage / CGFloat(bottom - top)
        }
        let leftWidth = inkWidth(rules[0])
        let rightWidth = inkWidth(rules[1])
        // A final barline needs an observed thin-then-thick pair, wherever it
        // occurs. A row's last boundary alone is never evidence of a final.
        return rightWidth >= leftWidth * 1.6 && rightWidth - leftWidth >= 0.5 * raster.scale
            ? .final : .double
    }

    private static func hasPotentialChord(in row: Row, glyphs: [Glyph], raster: Raster) -> Bool {
        glyphs.contains { glyph in
            let y = (raster.bounds.maxY - glyph.frame.midY) * raster.scale
            guard y >= row.top, y <= row.bottom, let first = glyph.text.first else { return false }
            return "ABCDEFG".contains(first)
        }
    }

    private static func glyphMask(_ glyphs: [Glyph], in raster: Raster) throws -> [UInt8] {
        var mask = [UInt8](repeating: 0, count: raster.width * raster.height)
        for (index, glyph) in glyphs.enumerated() {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            let frame = glyph.frame.insetBy(dx: -0.75, dy: -0.75).intersection(raster.bounds)
            guard !frame.isNull, !frame.isEmpty else { continue }
            let left = max(0, Int(floor((frame.minX - raster.bounds.minX) * raster.scale)))
            let right = min(raster.width, Int(ceil((frame.maxX - raster.bounds.minX) * raster.scale)))
            let top = max(0, Int(floor((raster.bounds.maxY - frame.maxY) * raster.scale)))
            let bottom = min(raster.height, Int(ceil((raster.bounds.maxY - frame.minY) * raster.scale)))
            guard left < right, top < bottom else { continue }
            for y in top..<bottom { for x in left..<right { mask[y * raster.width + x] = 1 } }
        }
        return mask
    }

    private static func uncertainCells(in row: Row, boundaries: [CGFloat], textMask: [UInt8],
        raster: Raster) throws -> Set<Int> {
        var result: Set<Int> = []
        let inset = max(1, Int(ceil(1.5 * raster.scale)))
        let top = max(0, Int(ceil(row.top)) + inset)
        let bottom = min(raster.height, Int(floor(row.bottom)) - inset)
        guard top < bottom else { return result }
        for cell in 0..<(boundaries.count - 1) {
            try Task.checkCancellation()
            let left = max(0, Int(ceil(boundaries[cell])) + inset)
            let right = min(raster.width, Int(floor(boundaries[cell + 1])) - inset)
            guard left < right else { continue }
            let width = right - left
            let height = bottom - top
            var ink = [UInt8](repeating: 0, count: width * height)
            var components: [ResidualComponent] = []
            for y in top..<bottom { for x in left..<right {
                guard raster.dark(x, y), textMask[y * raster.width + x] == 0 else { continue }
                // Mask the actual strokes, including paired final/repeat rules.
                if row.strokes.contains(where: {
                    x >= $0.minX - inset && x <= $0.maxX + inset
                }) { continue }
                ink[(y - top) * width + x - left] = 1
            } }
            for start in ink.indices where ink[start] == 1 {
                var queue = [start]
                ink[start] = 0
                var cursor = 0
                var minX = width, maxX = 0, minY = height, maxY = 0
                while cursor < queue.count {
                    let point = queue[cursor]
                    cursor += 1
                    let x = point % width, y = point / width
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                    for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 {
                        let nextX = x + dx, nextY = y + dy
                        guard nextX >= 0, nextX < width, nextY >= 0, nextY < height else { continue }
                        let next = nextY * width + nextX
                        if ink[next] == 1 { ink[next] = 0; queue.append(next) }
                    } }
                }
                components.append(.init(pixelCount: queue.count,
                    frame: CGRect(x: left + minX, y: top + minY,
                        width: maxX - minX + 1, height: maxY - minY + 1)))
            }
            for (index, component) in components.enumerated() {
                if component.pixelCount >= max(3, Int(ceil(1.5 * raster.scale * raster.scale))),
                   component.frame.width >= raster.scale, component.frame.height >= raster.scale,
                   !isPairedRepeatDot(index, components: components, row: row, scale: raster.scale) {
                    result.insert(cell)
                    break
                }
            }
        }
        return result
    }

    private static func isPairedRepeatDot(_ index: Int, components: [ResidualComponent], row: Row,
        scale: CGFloat) -> Bool {
        func isDot(_ component: ResidualComponent) -> Bool {
            let frame = component.frame
            return frame.width >= scale && frame.height >= scale
                && frame.width <= 3.5 * scale && frame.height <= 3.5 * scale
                && frame.width >= frame.height * 0.5 && frame.height >= frame.width * 0.5
        }
        let component = components[index]
        guard isDot(component) else { return false }
        let center = CGPoint(x: component.frame.midX, y: component.frame.midY)
        let middle = (row.top + row.bottom) / 2
        guard abs(center.y - middle) <= 10 * scale else { return false }
        let nearbyRules = row.strokes.filter { abs($0.x - center.x) <= 12 * scale }
        let hasPairedRules = nearbyRules.contains { first in
            nearbyRules.contains { second in
                let gap = abs(first.x - second.x)
                return gap >= scale && gap <= 4 * scale
            }
        }
        guard hasPairedRules else { return false }
        return components.enumerated().contains { otherIndex, other in
            guard otherIndex != index, isDot(other) else { return false }
            let otherCenter = CGPoint(x: other.frame.midX, y: other.frame.midY)
            return abs(otherCenter.x - center.x) <= scale
                && abs(otherCenter.y - middle) <= 10 * scale
                && (center.y - middle) * (otherCenter.y - middle) < 0
                && abs((center.y + otherCenter.y) / 2 - middle) <= 2 * scale
        }
    }
}
