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
}
