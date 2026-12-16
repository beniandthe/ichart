#if canImport(UIKit)
import PencilKit

enum FreeInkNib {
    // A light touch, high sensitivity and taper multiply. Limit the body
    // after applying pressure, then let only the tips go below one point.
    static let minimumBodyWidth: CGFloat = 1
    static let minimumTipWidth: CGFloat = 0.35

    static func visibleWidth(_ width: CGFloat, tipScale: CGFloat = 1) -> CGFloat {
        max(minimumTipWidth, max(minimumBodyWidth, width) * tipScale)
    }

    // Calibrated on rasterized PencilKit strokes. A 1 pt line needs a
    // point size of 2.5 and a 4 pt line needs 4. Only encode custom points.
    // Test the actual raster because a nonzero point size can paint no pixels.
    static func pointWidth(for diameter: CGFloat) -> CGFloat {
        2 + max(minimumTipWidth, diameter) * 0.5
    }

    static func inkPoint(location: CGPoint, timeOffset: TimeInterval, diameter: CGFloat, opacity: CGFloat,
                         force: CGFloat, azimuth: CGFloat, altitude: CGFloat, style: FreeInkPenStyle) -> PKStrokePoint {
        let radius = pointWidth(for: diameter)
        // The live nib already accounts for pressure and taper. A second,
        // directional reduction on Fountain Pen can erase horizontal lines.
        return PKStrokePoint(location: location, timeOffset: timeOffset, size: CGSize(width: radius, height: radius),
            opacity: opacity, force: force, azimuth: azimuth, altitude: altitude,
            secondaryScale: style == .fountainPen ? 0 : 1)
    }

    static func guideWidth(settings: FreeInkPenSettings, force: CGFloat?) -> CGFloat {
        let width = CGFloat(settings.width)
        let pressure = FreeInkNib.clampedForce(force)
        switch settings.style {
        case .monoline: return width
        case .chartPen: return width * (1.18 + 0.14 * sqrt(pressure))
        case .fountainPen: return visibleWidth(width * (0.65 + 0.15 * sqrt(pressure)))
        }
    }

    // Broad stems and fine crossbars in either direction. Bound the change
    // on tiny taps, where the direction of travel is not yet well defined.
    static func fountainScale(_ travel: CGVector) -> CGFloat {
        let vertical = travel.dy * travel.dy
        return 0.675 + 1.45 * vertical / max(1, travel.dx * travel.dx + vertical)
    }

    struct ChartPenMotion {
        private var previous: (point: CGPoint, time: TimeInterval)?
        private var speed: CGFloat = 180

        mutating func scale(at point: CGPoint, time: TimeInterval) -> CGFloat {
            if let previous, time > previous.time {
                let distance = hypot(point.x - previous.point.x, point.y - previous.point.y)
                let rate = distance / CGFloat(time - previous.time)
                speed += (min(360, rate) - speed) * (1 - exp(-distance / 2.5))
            }
            previous = (point, time)
            // Round Chart Pen leaves a fuller deliberate line, a finer flick.
            return 1 + (180 - speed) / 1500
        }
    }

    private static func clampedForce(_ force: CGFloat?) -> CGFloat {
        guard let force, force.isFinite else { return 1 }
        return min(4, max(0, force))
    }

    private static func strength(_ amount: Double) -> CGFloat {
        amount.isFinite ? CGFloat(min(1, max(0, amount))) : 0
    }

    struct PressureResponse {
        private let sensitivity: CGFloat
        private let timeConstant: TimeInterval
        private var previous: (size: CGSize, time: TimeInterval)?

        init(inkType: PKInkingTool.InkType, smoothing: Double, sensitivity: Double) {
            let expressive = inkType == .pen || inkType == .fountainPen
            self.sensitivity = expressive ? FreeInkNib.strength(sensitivity) : 0
            timeConstant = expressive ? 0.030 * Double(FreeInkNib.strength(smoothing)) : 0
        }

        var isActive: Bool { sensitivity > 0 || timeConstant > 0 }

        mutating func adjusted(_ native: CGSize, force: CGFloat?, at time: TimeInterval) -> CGSize {
            guard isActive else { return native }
            // A neutral contact keeps its native width. A bounded gain keeps
            // light strokes visible and limits heavy strokes to 130% of native.
            let pressure = FreeInkNib.clampedForce(force)
            let scale = 1 + 0.5 * sensitivity * (pressure - 1) / (pressure + 1)
            var size = CGSize(width: native.width * scale, height: native.height * scale)
            guard timeConstant > 0 else { return size }

            // A causal low-pass filter with the same response time at different
            // sample rates. Never feed tapered tips back into the filter.
            if let previous, time.isFinite, previous.time.isFinite, time >= previous.time {
                let retained = CGFloat(exp(-(time - previous.time) / timeConstant))
                size.width += (previous.size.width - size.width) * retained
                size.height += (previous.size.height - size.height) * retained
            }
            previous = (size, time)
            return size
        }
    }

    /// Repeatedly traced dots may have a long path within a tiny area.
    struct Span {
        private var origin: CGPoint?
        private var previous: CGPoint?
        private var extent: CGFloat = 0
        private(set) var length: CGFloat = 0

        mutating func append(_ point: CGPoint) {
            if let origin, let previous {
                length += hypot(point.x - previous.x, point.y - previous.y)
                extent = max(extent, abs(point.x - origin.x), abs(point.y - origin.y))
            } else {
                origin = point
            }
            previous = point
        }

        var allowsAdjustment: Bool { length.isFinite && length > 12 && extent >= 8 }
    }

    static func tipScale(at distance: CGFloat, span: Span, start: CGFloat, end: CGFloat) -> CGFloat {
        guard span.allowsAdjustment else { return 1 }
        let length = span.length
        let reach = min(14, length * 0.22)
        let amount = distance < length / 2 ? start : end
        let fromTip = min(distance, length - distance)
        guard amount > 0, fromTip < reach else { return 1 }
        let t = max(0, fromTip / reach)
        let depth = 0.8 * min(1, (length - 12) / 20)
        return 1 - depth * amount * (1 - t * t * (3 - 2 * t))
    }

    static func apply(
        to points: inout [PKStrokePoint],
        inkType: PKInkingTool.InkType,
        pressureSmoothing: Double,
        taper: Double,
        endTaper: Double? = nil,
        pressureSensitivity: Double = 0
    ) -> Bool {
        var pressure = PressureResponse(inkType: inkType, smoothing: pressureSmoothing, sensitivity: pressureSensitivity)
        let start = strength(taper)
        let end = strength(endTaper ?? taper)
        guard points.count >= 3 else { return false }
        let adjust = pressure.isActive || start > 0 || end > 0
        guard adjust || points.contains(where: { $0.size.width < minimumBodyWidth }) else { return false }

        var span = Span()
        var hasPressure = false
        let distance = points.map { point in
            span.append(point.location)
            if point.force > 0 { hasPressure = true }
            return span.length
        }
        let adjustNib = adjust && span.allowsAdjustment

        // Fade in on short marks and reserve the center of the line at full
        // width. Cap the reach on long strokes so both ends stay local.
        var changed = false
        for i in points.indices {
            let point = points[i]
            var size = adjustNib
                ? pressure.adjusted(point.size, force: hasPressure ? point.force : nil, at: point.timeOffset)
                : point.size
            let scale = tipScale(at: distance[i], span: span, start: start, end: end)
            let width = visibleWidth(size.width, tipScale: scale)
            // Preserve the aspect ratio when a native stroke arrives without
            // an exact contact match. New live marks use the same width floor.
            if width != size.width {
                size.height = size.width > 0 ? size.height * (width / size.width) : width
                size.width = width
            }
            guard size != point.size else { continue }
            points[i] = FreeInkStabilization.moving(point, to: point.location, size: size)
            changed = true
        }
        return changed
    }
}
#endif
