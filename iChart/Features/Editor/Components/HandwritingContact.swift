#if canImport(UIKit)
import PencilKit

/// A contact lives only for the current gesture and its PencilKit handoff.
/// The visible trace and the finished stroke read the same positions and
/// widths. Once stored, the stroke no longer depends on the pen settings.
final class HandwritingContact {
    private struct Sample {
        let location: CGPoint
        let time: TimeInterval
        let force: CGFloat?
        let azimuth: CGFloat
        let altitude: CGFloat
        let distance: CGFloat
        let width: CGFloat
        let adjusted: CGFloat
    }

    let settings: FreeInkPenSettings
    private let scale: CGFloat
    private let line: FreeInkLivePath
    private var samples: [Sample] = []
    private var pressure: FreeInkNib.PressureResponse
    private var span = FreeInkNib.Span()
    private var motion = FreeInkNib.ChartPenMotion()
    private var extent = CGRect.null
    var count: Int { samples.count }

    init(settings: FreeInkPenSettings, scale: CGFloat = 1) {
        self.settings = settings
        self.scale = scale.isFinite && scale > 0 ? scale : 1
        line = FreeInkLivePath(settings: settings)
        pressure = .init(inkType: settings.style.inkType, smoothing: settings.pressureSmoothing,
                         sensitivity: settings.pressureSensitivity)
    }

    func append(_ point: CGPoint, at time: TimeInterval, force: CGFloat?,
                azimuth: CGFloat = 0, altitude: CGFloat = .pi / 2, fromPencilKit: Bool = false) {
        guard point.x.isFinite, point.y.isFinite, time.isFinite else { return }
        // Coalesced touches can repeat a sample. A delivered PencilKit path
        // already owns its control points and must retain them one for one.
        if !fromPencilKit, let last = samples.last,
           time < last.time || (time == last.time && point == last.location) { return }
        let screenPoint = CGPoint(x: point.x * scale, y: point.y * scale)
        span.append(screenPoint)
        line.append(screenPoint, at: time)
        extent = extent.union(CGRect(origin: point, size: .zero))
        let width = FreeInkNib.guideWidth(settings: settings, force: force)
        let adjusted = pressure.adjusted(CGSize(width: width, height: width), force: force, at: time)
        let shape = settings.style == .chartPen ? motion.scale(at: screenPoint, time: time) : 1
        samples.append(Sample(location: point, time: time, force: force, azimuth: azimuth,
                              altitude: altitude, distance: span.length,
                              width: width * shape, adjusted: adjusted.width * shape))
    }

    func position(at index: Int) -> CGPoint {
        let point = line.position(at: index)
        return CGPoint(x: point.x / scale, y: point.y / scale)
    }

    func width(at index: Int) -> CGFloat {
        let sample = samples[index]
        // The direction at the wet tip can change as more ink arrives. Use the
        // same stabilized positions for the broad nib and its saved footprint.
        let shape = settings.style == .fountainPen
            ? FreeInkNib.fountainScale(line.travel(endingAt: index, over: 5)) : 1
        guard count >= 3, span.allowsAdjustment else { return FreeInkNib.visibleWidth(sample.width * shape) }
        let taper = FreeInkNib.tipScale(at: sample.distance, span: span,
            start: CGFloat(settings.taper), end: CGFloat(settings.endTaper))
        return FreeInkNib.visibleWidth(sample.adjusted * shape, tipScale: taper)
    }

    func isSettled(_ index: Int) -> Bool {
        guard line.isSettled(index) else { return false }
        if pressure.isActive && !span.allowsAdjustment { return false }
        // Keep the moving end and the first few millimeters mutable until
        // the tip reaches its full length. Nothing is added on Pencil lift.
        if settings.taper > 0, samples[index].distance < 14, span.length * 0.22 < 14 { return false }
        return settings.endTaper == 0 || span.length - samples[index].distance >= 14
    }

    /// PencilKit can send an older callback while the next mark is being
    /// written. Never substitute a contact based on stroke count alone.
    func matches(_ stroke: PKStroke) -> Bool {
        let tolerance = 3 / scale
        guard stroke.mask == nil, stroke.transform.isIdentity,
              let start = samples.first, let end = samples.last,
              let a = stroke.path.first, let b = stroke.path.last else { return false }
        func near(_ p: CGPoint, _ q: CGPoint) -> Bool { hypot(p.x - q.x, p.y - q.y) <= tolerance }
        guard near(start.location, a.location), near(end.location, b.location),
              abs(end.time - start.time - (b.timeOffset - a.timeOffset)) <= 0.12 else { return false }
        let bounds = stroke.path.reduce(CGRect.null) { $0.union(CGRect(origin: $1.location, size: .zero)) }
        return extent.insetBy(dx: -tolerance, dy: -tolerance).contains(bounds)
            && bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(extent)
    }

    func stroke(for original: PKStroke, using target: FreeInkPenSettings) -> PKStroke? {
        guard matches(original), let start = samples.first else { return nil }
        if target != settings {
            let replay = HandwritingContact(settings: target, scale: scale)
            for point in samples {
                replay.append(point.location, at: point.time, force: point.force,
                              azimuth: point.azimuth, altitude: point.altitude)
            }
            return replay.stroke(for: original, using: target)
        }
        // Zero-area contacts are valid dots. Keep them as PencilKit strokes.
        guard samples.count >= 2 else { return nil }
        let points = samples.indices.map { i -> PKStrokePoint in
            let sample = samples[i]
            return FreeInkNib.inkPoint(location: position(at: i), timeOffset: sample.time - start.time,
                diameter: width(at: i), opacity: 1, force: sample.force ?? 1,
                azimuth: sample.azimuth, altitude: sample.altitude, style: target.style)
        }
        var stroke = original
        stroke.ink = PKInk(target.style.inkType, color: original.ink.color)
        stroke.path = PKStrokePath(controlPoints: points, creationDate: original.path.creationDate)
        return stroke
    }
}
#endif
