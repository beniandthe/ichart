import CoreGraphics
import Foundation

/// A derived display choice. No fit result is written into a chord's manual
/// fields, musical position, or source archives.
enum ImportedChordAutomaticFitPolicy {
    static let minimumScale = CGFloat(ChordEvent.minimumManualHorizontalScale)
    static let minimumGap: CGFloat = 3
    static let paintOutset: CGFloat = 1

    struct Result: Equatable {
        var scale: CGFloat
        var needsMoreSpace: Bool
    }

    /// Ink bounds are uncompressed and relative to the unchanged drawing
    /// anchor. The fixed final outset covers raster antialiasing after the
    /// horizontal transform, rather than shrinking that allowance with ink.
    static func proposal(naturalInkBounds: CGRect, anchorX: CGFloat,
        minimumX: CGFloat, maximumX: CGFloat) -> Result {
        guard !naturalInkBounds.isNull, !naturalInkBounds.isEmpty,
              [naturalInkBounds.minX, naturalInkBounds.maxX, anchorX, minimumX, maximumX]
                .allSatisfy({ $0.isFinite }) else {
            return Result(scale: 1, needsMoreSpace: true)
        }
        let left = minimumX + paintOutset - anchorX
        let right = maximumX - paintOutset - anchorX
        var lower = minimumScale
        var upper: CGFloat = 1
        var impossible = minimumX > maximumX
        if naturalInkBounds.minX > 0 {
            lower = max(lower, left / naturalInkBounds.minX)
        } else if naturalInkBounds.minX < 0 {
            upper = min(upper, left / naturalInkBounds.minX)
        } else if left > 0 {
            impossible = true
        }
        if naturalInkBounds.maxX > 0 {
            upper = min(upper, right / naturalInkBounds.maxX)
        } else if naturalInkBounds.maxX < 0 {
            lower = max(lower, right / naturalInkBounds.maxX)
        } else if right < 0 {
            impossible = true
        }
        let scale = impossible || upper + 0.0001 < lower
            ? minimumScale : min(1, max(minimumScale, upper))
        let paintedMinX = anchorX + naturalInkBounds.minX * scale - paintOutset
        let paintedMaxX = anchorX + naturalInkBounds.maxX * scale + paintOutset
        return Result(scale: scale, needsMoreSpace: impossible
            || paintedMinX < minimumX - 0.0001 || paintedMaxX > maximumX + 0.0001)
    }

    /// Closest least-squares placement of ordered natural painted rectangles.
    /// The caller supplies widths/left edges INCLUDING the fixed paint outset.
    /// Prefix offsets turn the gap constraints into monotonic coordinates;
    /// pooled adjacent blocks give the projection in linear time.
    static func naturalPositions(preferredMinXs: [CGFloat], paintedWidths: [CGFloat],
        minimumX: CGFloat, maximumX: CGFloat, gap: CGFloat = minimumGap) -> [CGFloat]? {
        guard preferredMinXs.count == paintedWidths.count,
              minimumX.isFinite, maximumX.isFinite, maximumX >= minimumX,
              gap.isFinite, gap >= 0, preferredMinXs.allSatisfy(\.isFinite),
              paintedWidths.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        guard !paintedWidths.isEmpty else { return [] }
        var offsets: [CGFloat] = []
        var totalSpan: CGFloat = 0
        for index in paintedWidths.indices {
            offsets.append(totalSpan)
            totalSpan += paintedWidths[index]
            if index < paintedWidths.count - 1 { totalSpan += gap }
            guard totalSpan.isFinite else { return nil }
        }
        let upper = maximumX - totalSpan
        guard upper.isFinite, upper >= minimumX else { return nil }
        struct Block { var start: Int; var end: Int; var mean: CGFloat; var count: Int }
        var blocks: [Block] = []
        for index in preferredMinXs.indices {
            let desired = preferredMinXs[index] - offsets[index]
            guard desired.isFinite else { return nil }
            blocks.append(Block(start: index, end: index, mean: desired, count: 1))
            while blocks.count > 1, blocks[blocks.count - 2].mean > blocks[blocks.count - 1].mean {
                let right = blocks.removeLast()
                let left = blocks.removeLast()
                let count = left.count + right.count
                let mean = left.mean * (CGFloat(left.count) / CGFloat(count))
                    + right.mean * (CGFloat(right.count) / CGFloat(count))
                guard mean.isFinite else { return nil }
                blocks.append(Block(start: left.start, end: right.end, mean: mean, count: count))
            }
        }
        var result = [CGFloat](repeating: 0, count: preferredMinXs.count)
        for block in blocks {
            let projected = min(upper, max(minimumX, block.mean))
            for index in block.start...block.end {
                result[index] = projected + offsets[index]
                guard result[index].isFinite else { return nil }
            }
        }
        return result
    }
}
