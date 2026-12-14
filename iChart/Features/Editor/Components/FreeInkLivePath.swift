#if canImport(UIKit)
import UIKit

/// One instance per contact. Clean local excursions before either averaging
/// stage so a spike cannot become the reference line for its neighbours.
final class FreeInkLivePath {
    private struct Sample {
        let point: CGPoint
        let time: TimeInterval
        let distance: CGFloat
        var filtered: CGPoint
        var streamlined: CGPoint?
        var cachedAtCount = 0
    }

    // Twice integrate the piecewise-linear path over distance. A second
    // difference of this prefix sum gives the exact triangular average
    // without a fixed tap grid aliasing against unevenly spaced samples.
    private struct Integral {
        var area: CGPoint = .zero
        var moment: CGPoint = .zero

        func adding(from a: CGPoint, to b: CGPoint, length: CGFloat) -> Self {
            let half = length / 2, sixth = length * length / 6
            return Self(
                area: CGPoint(x: area.x + (a.x + b.x) * half, y: area.y + (a.y + b.y) * half),
                moment: CGPoint(x: moment.x + area.x * length + (2 * a.x + b.x) * sixth,
                                y: moment.y + area.y * length + (2 * a.y + b.y) * sixth)
            )
        }
    }

    private var samples: [Sample] = []
    private var hasSpan = false
    private let settings: FreeInkPenSettings
    private let smallRadius: CGFloat
    private let shortBlend: CGFloat
    private let smoothingRadius: CGFloat
    private var integrals: [Integral] = []
    private static let stabilizationSpan: CGFloat = 48
    private static let turnSpan: CGFloat = 10
    private var nextCandidate = 1
    private var turns: [Int] = []
    private var stabilizationGain: CGFloat = 0
    private let lookahead: Int
    var count: Int { samples.count }

    init(settings: FreeInkPenSettings) {
        self.settings = settings
        smallRadius = settings.streamLine > 0 ? 7 : 0
        // Give the first half of StreamLine useful leverage on small letters.
        let amount = CGFloat(settings.streamLine)
        shortBlend = amount * (2 - amount)
        smoothingRadius = 24 * CGFloat(settings.smoothing)
        lookahead = settings.motionFiltering > 0 ? 3 : 0
    }

    func append(_ point: CGPoint, at time: TimeInterval) {
        let previous = samples.last
        let delta = previous.map { hypot(point.x - $0.point.x, point.y - $0.point.y) } ?? 0
        let distance = (previous?.distance ?? 0) + delta
        if !hasSpan, let origin = samples.first?.point {
            hasSpan = max(abs(point.x - origin.x), abs(point.y - origin.y)) >= 4
        }
        samples.append(Sample(point: point, time: time, distance: distance, filtered: point))
        // Need three samples on both sides. Leave the first and last contacts
        // of short marks on their original path instead of borrowing endpoints.
        if lookahead > 0, count > 2 * lookahead {
            let i = count - 1 - lookahead
            let clean = rejectingExcursion(at: i)
            samples[i].filtered = clean
        }
        if settings.stabilization > 0 {
            // Set a single gain for the stroke after its first eight points
            // of travel. A fast start gives a little more support. Varying
            // it at each sample put new bends into a smooth change of pace.
            if let previous, previous.distance < 8 {
                let elapsed = time - samples[0].time
                let speed = elapsed > 0 ? distance / CGFloat(elapsed) : 0
                // Retain a little of the original at full strength so very
                // short S shapes don't cancel out and reverse direction.
                stabilizationGain = CGFloat(settings.stabilization) * (0.95 + 0.04 * min(1, speed / 650))
            }
            recordTurns(through: distance)
            // Only the latest Motion Filtering correction can change a prior term.
            integrals.append(Integral())
            guard count > 1 else { return }
            for i in max(1, count - 1 - lookahead)..<count {
                let a = samples[i - 1], b = samples[i]
                integrals[i] = integrals[i - 1].adding(from: a.filtered, to: b.filtered, length: b.distance - a.distance)
            }
        }
    }

    /// The distance of a point to the line through a pair of neighbours.
    /// Uneven sampling on a straight stroke must yield zero correction.
    private func residual(at i: Int, span: Int) -> CGVector {
        let p = samples[i].point
        let a = samples[i - span].point, b = samples[i + span].point
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0.0001 else { return .zero }
        let t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
        guard t > 0 && t < 1 else { return .zero }
        return CGVector(dx: a.x + t * dx - p.x, dy: a.y + t * dy - p.y)
    }

    private func rejectingExcursion(at i: Int) -> CGPoint {
        let p = samples[i].point
        let near = residual(at: i, span: 1)
        let size = hypot(near.dx, near.dy)
        guard size > 0.001 else { return p }
        let middle = residual(at: i, span: 2)
        let far = residual(at: i, span: 3)
        // Only remove motion supported by all three baselines. A single
        // bad anchor on either side cannot pull a good point off the line.
        let agreement = min(near.dx * middle.dx + near.dy * middle.dy,
                            near.dx * far.dx + near.dy * far.dy) / size
        guard agreement > 0.001 else { return p }
        let spread = max(hypot(near.dx - middle.dx, near.dy - middle.dy),
                         hypot(near.dx - far.dx, near.dy - far.dy))
        // A lone spike has essentially identical offsets at every scale.
        // At a corner the offset grows with the span. Protect the tip.
        let a = samples[i - 1].point, b = samples[i + 1].point
        let alignment = (p.x - a.x) * (b.x - p.x) + (p.y - a.y) * (b.y - p.y)
        let isolated = spread < size * 0.25
        guard isolated || alignment > 0.000001 else { return p }
        let amount = CGFloat(settings.motionFiltering)
        let restore = CGFloat(settings.expression) * (1 - 0.65 * amount)
        let correction = min(size, agreement) * (isolated ? 1 : 0.5)
        let factor = correction / size * amount * (1 - restore)
        return CGPoint(x: p.x + near.dx * factor, y: p.y + near.dy * factor)
    }

    // Cache only values with their full lookahead. A later touch can
    // still change the provisional tip but never a frozen prefix.
    private func ready(_ i: Int, radius: CGFloat) -> Bool {
        guard count > lookahead, hasSpan else { return false }
        return samples[count - 1 - lookahead].distance - samples[i].distance >= radius
    }

    func isSettled(_ index: Int) -> Bool {
        if index == 0 { return true }
        // A new turn near the outside edge may still split the window.
        let radius = settings.stabilization > 0 ? Self.stabilizationSpan : smoothingRadius
        let extra = settings.stabilization > 0 ? Self.turnSpan : smallRadius
        guard ready(index, radius: radius + extra) else { return false }
        guard smoothingRadius > 0, smallRadius > 0 else { return true }
        // At uneven speeds, the sample just beyond the averaging window can
        // still move. Both interpolation anchors need a complete short pass.
        let anchor = upperAnchor(for: samples[index].distance + smoothingRadius)
        return ready(anchor, radius: smallRadius)
    }

    private func point(at i: Int, useStreamLine: Bool) -> CGPoint {
        guard useStreamLine, smallRadius > 0, i > 0, i < count - 1 else { return samples[i].filtered }
        if samples[i].cachedAtCount >= count, let cached = samples[i].streamlined { return cached }
        let result = average(at: i, radius: smallRadius, blend: shortBlend, useStreamLine: false)
        // Adjacent windows reuse most of the same tip samples during one
        // frame. Invalidate only the provisional results on the next append.
        samples[i].streamlined = result
        samples[i].cachedAtCount = ready(i, radius: smallRadius) ? .max : count
        return result
    }

    private func upperAnchor(for distance: CGFloat) -> Int {
        var low = 0
        var high = count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if samples[mid].distance < distance { low = mid } else { high = mid }
        }
        return high
    }

    /// Measure direction on the visible stroke, including its provisional tip.
    /// A fixed distance avoids both sample-rate dependence and unbounded scans.
    func travel(endingAt index: Int, over span: CGFloat) -> CGVector {
        guard index > 0 else { return .zero }
        let distance = max(0, samples[index].distance - span)
        let high = upperAnchor(for: distance)
        let a = interpolate(distance, high: high, from: position(at: high - 1), to: position(at: high))
        let b = position(at: index)
        return CGVector(dx: b.x - a.x, dy: b.y - a.y)
    }

    /// Interpolation by arc length prevents pauses from stacking weight.
    private func sample(_ distance: CGFloat, useStreamLine: Bool) -> CGPoint {
        let high = upperAnchor(for: distance)
        let low = high - 1
        let a = point(at: low, useStreamLine: useStreamLine)
        let b = point(at: high, useStreamLine: useStreamLine)
        return interpolate(distance, high: high, from: a, to: b)
    }

    private func interpolate(_ distance: CGFloat, high: Int, from a: CGPoint, to b: CGPoint) -> CGPoint {
        let low = high - 1
        let length = samples[high].distance - samples[low].distance
        guard length > 0 else { return a }
        let t = (distance - samples[low].distance) / length
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    private func average(at index: Int, radius: CGFloat, blend: CGFloat,
                         useStreamLine: Bool) -> CGPoint {
        let current = samples[index]
        let p = point(at: index, useStreamLine: useStreamLine)
        let end = samples[count - 1].distance
        // Shrink the window symmetrically near both ends. A trailing-only
        // window would leave the tip behind the Pencil until lift.
        let reach = min(radius, current.distance, end - current.distance)
        guard reach > 0 else { return p }
        let behind = sample(current.distance - reach, useStreamLine: useStreamLine)
        let ahead = sample(min(end, current.distance + reach), useStreamLine: useStreamLine)
        let dot = (p.x - behind.x) * (ahead.x - p.x) + (p.y - behind.y) * (ahead.y - p.y)
        guard dot > 0.000001 * reach * reach else { return p }
        let dx = ahead.x - behind.x, dy = ahead.y - behind.y
        var previous = behind
        var x: CGFloat = 0, y: CGFloat = 0, weight: CGFloat = 0
        for i in -8...8 {
            let distance = min(end, current.distance + reach * CGFloat(i) / 8)
            let q = sample(distance, useStreamLine: useStreamLine)
            // A wide window can span an entire loop inside a letter. Its
            // ends may agree even though the Pencil turned back in between.
            let progress = (q.x - previous.x) * dx + (q.y - previous.y) * dy
            if progress < -0.000001 * reach * reach { return p }
            previous = q
            let w = CGFloat(9 - abs(i))
            x += w * (q.x - p.x)
            y += w * (q.y - p.y)
            weight += w
        }
        // Do not replace a straight line because of interpolation roundoff.
        guard hypot(x, y) * blend > 0.00001 * weight else { return p }
        return CGPoint(x: p.x + x * blend / weight, y: p.y + y * blend / weight)
    }

    private func moment(at distance: CGFloat) -> CGPoint {
        let high = upperAnchor(for: distance)
        let a = samples[high - 1]
        let q = interpolate(distance, high: high, from: a.filtered, to: samples[high].filtered)
        return integrals[high - 1].adding(from: a.filtered, to: q, length: distance - a.distance).moment
    }

    // Split the stroke at intentional turns so a broad correction cannot
    // collapse a loop or round over the vertex of a written accent.
    private func recordTurns(through end: CGFloat) {
        let span = Self.turnSpan
        while nextCandidate < count, samples[nextCandidate].distance + span <= end {
            let i = nextCandidate
            nextCandidate += 1
            let d = samples[i].distance
            let right = raw(d + span)
            // Two straight legs meeting at a sharp angle form an accent.
            if d >= span {
                let p = samples[i].point, left = raw(d - span)
                let u = CGVector(dx: p.x - left.x, dy: p.y - left.y)
                let v = CGVector(dx: right.x - p.x, dy: right.y - p.y)
                if u.dx * v.dx + u.dy * v.dy < 0.4 * span * span,
                   min(hypot(u.dx, u.dy), hypot(v.dx, v.dy)) > 0.99 * span {
                    turns.append(i)
                    continue
                }
            }
            if wrapsAround(endingAt: d + span, tip: right) { turns.append(i) }
        }
    }

    // Look for more than a half turn in the same direction at 3-point
    // intervals over the filter's reach. Ordinary arcs and alternating
    // tremor should stay on one continuous, uniformly filtered path.
    private func wrapsAround(endingAt d: CGFloat, tip: CGPoint) -> Bool {
        var a = tip
        var b = raw(d - 3)
        var rotation: CGFloat = 0
        for step in 2...Int(Self.stabilizationSpan / 3) {
            let distance = d - CGFloat(step * 3)
            guard distance >= 0 else { break }
            let c = raw(distance)
            let dx = b.x - a.x, dy = b.y - a.y
            let angle = atan2(dx * (c.y - b.y) - dy * (c.x - b.x),
                              dx * (c.x - b.x) + dy * (c.y - b.y))
            guard rotation * angle >= 0, abs(angle) < 1.8 else { break }
            rotation += angle
            if abs(rotation) > .pi { return true }
            a = b
            b = c
        }
        return false
    }

    private func raw(_ distance: CGFloat) -> CGPoint {
        let high = upperAnchor(for: distance)
        return interpolate(distance, high: high, from: samples[high - 1].point, to: samples[high].point)
    }

    private func bounds(at index: Int) -> (Int, Int) {
        var low = 0, high = turns.count
        while low < high {
            let mid = (low + high) / 2
            if turns[mid] < index { low = mid + 1 } else { high = mid }
        }
        return (low > 0 ? turns[low - 1] : 0, low < turns.count ? turns[low] : count - 1)
    }

    /// Blend toward one fixed reference curve computed from the motion-filtered
    /// points. Mixing the slider between two paths avoids varying its strength
    /// with local curvature, which put ripples at the shoulders of clean arches.
    private func stabilized(at index: Int, from base: CGPoint) -> CGPoint {
        let (start, finish) = bounds(at: index)
        let a = samples[start].distance, end = samples[finish].distance
        let d = samples[index].distance
        let reach = min(end - a, Self.stabilizationSpan)
        if index == finish || reach < 0.5 {
            let anchor = samples[index].filtered
            return CGPoint(x: base.x + (anchor.x - base.x) * stabilizationGain,
                           y: base.y + (anchor.y - base.y) * stabilizationGain)
        }

        // Reflect the path around each endpoint, including the live tip.
        // For its second integral this adds p(edge) * offset² to the mirror.
        func extended(_ distance: CGFloat) -> CGPoint {
            if distance >= a, distance <= end { return moment(at: distance) }
            let edge = distance < a ? start : finish
            let offset = distance - samples[edge].distance
            let mirrored = samples[edge].distance - offset
            let q = moment(at: min(end, max(a, mirrored)))
            let m = integrals[edge].moment, p = samples[edge].filtered
            return CGPoint(x: 2 * m.x - q.x + p.x * offset * offset,
                           y: 2 * m.y - q.y + p.y * offset * offset)
        }

        let left = extended(d - reach), right = extended(d + reach)
        let center = integrals[index].moment
        let x = (left.x - 2 * center.x + right.x) / (reach * reach) - base.x
        let y = (left.y - 2 * center.y + right.y) / (reach * reach) - base.y
        guard hypot(x, y) > 0.00001 else { return base }
        return CGPoint(x: base.x + x * stabilizationGain, y: base.y + y * stabilizationGain)
    }

    /// Each preview is the exact line that lifting now would keep. Only
    /// collecting additional samples can change the provisional tip.
    func position(at index: Int, drawing _: Bool = false) -> CGPoint {
        guard index > 0, hasSpan, index < count - 1 else { return samples[index].point }
        let base = smoothingRadius > 0
            ? average(at: index, radius: smoothingRadius, blend: CGFloat(settings.smoothing), useStreamLine: true)
            : point(at: index, useStreamLine: true)
        guard settings.stabilization > 0 else { return base }
        return stabilized(at: index, from: base)
    }
}
#endif
