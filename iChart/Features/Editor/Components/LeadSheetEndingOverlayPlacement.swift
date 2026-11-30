#if canImport(UIKit)
import CoreGraphics
import Foundation

/// A bounded search for editor controls, without changing notation layout.
enum LeadSheetEndingOverlayPlacement {
    /// Essential controls stay with the artifact even when the nearby notation
    /// is crowded. Remote blank paper is not a usable substitute for locality.
    // A clear slot below the owner can be farther from an above-owner
    // preferred origin. Its actual leader remains independently capped.
    static let essentialMaximumScreenOriginTravel: CGFloat = 160
    static let essentialMaximumScreenAttachmentDistance: CGFloat = 80

    static func notationObstacles(in layout: LeadSheetPageLayout, scale: CGFloat) -> [CGRect] {
        var frames = [layout.header.frame, layout.header.handwrittenFrame]
        for system in layout.systems {
            frames += system.endingLayouts.map(\.occupiedFrame)
            frames += system.roadmapMarkerLayouts.map {
                $0.frame.union(LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: $0))
            }
            frames += system.keySignatureLayouts.map(\.frame)
            frames += [system.clefFrame, system.keyTextFrame, system.timeSignatureFrame,
                system.sectionTextFrame, system.roadmapTextFrame].compactMap { $0 }
            for measure in system.measures {
                if system.layoutStyle != .simpleChordSheet { frames.append(measure.staffFrame) }
                frames += measure.chordLayouts.map { $0.frame.union($0.naturalFrame) }
                frames += measure.noteLayouts.map(\.selectionFrame)
                frames += measure.cueTextLayouts.map(\.frame)
                frames += measure.repeatMarkerLayouts.map(\.occupiedFrame)
                if let meter = measure.meterChangeFrame { frames.append(meter) }
                frames.append(CGRect(x: measure.staffFrame.minX - 1 / scale, y: measure.staffFrame.minY,
                    width: 2 / scale, height: measure.staffFrame.height))
                frames.append(measure.trailingBarlineFrame.insetBy(dx: -1 / scale, dy: 0))
            }
        }
        return frames.filter(valid).map { $0.insetBy(dx: -3 / scale, dy: -3 / scale) }
    }

    static func frame(
        size: CGSize, preferredOrigin: CGPoint, inside paper: CGRect,
        obstacles: [CGRect], reserved: [CGRect], scale: CGFloat,
        requiresClearSpace: Bool = false,
        maximumScreenOriginTravel: CGFloat? = nil,
        clearanceScreenPoints: CGFloat = 6,
        attachmentPoint: CGPoint? = nil,
        maximumScreenAttachmentDistance: CGFloat? = nil
    ) -> CGRect? {
        let usable = paper.insetBy(dx: 6 / scale, dy: 6 / scale)
        guard valid(usable), size.width > 0, size.height > 0,
              size.width <= usable.width, size.height <= usable.height else { return nil }
        let gap = clearanceScreenPoints / scale
        let blocked = obstacles.filter { $0.intersects(usable) }
        let hard = reserved.filter { $0.intersects(usable) }.map { $0.insetBy(dx: -gap, dy: -gap) }
        let hasLocalEssentialLimit = !requiresClearSpace && maximumScreenOriginTravel != nil
        // A preferred slot beside a right-edge annotation can begin outside
        // paper. Start its local search at the closest usable slot rather than
        // spending the movement allowance merely fitting the control on paper.
        let searchOrigin = hasLocalEssentialLimit
            ? CGPoint(x: min(max(preferredOrigin.x, usable.minX), usable.maxX - size.width),
                y: min(max(preferredOrigin.y, usable.minY), usable.maxY - size.height))
            : preferredOrigin
        let preferred = CGRect(origin: searchOrigin, size: size)
        let nearest = (blocked + hard).sorted {
            distance($0.origin, searchOrigin) < distance($1.origin, searchOrigin)
        }.prefix(12)
        var xs = [preferred.minX, usable.minX, usable.maxX - size.width, usable.midX - size.width / 2]
        var ys = [preferred.minY, usable.minY, usable.maxY - size.height, usable.midY - size.height / 2]
        // A nearby band can be fully occupied by music. In that case obstacle
        // edges alone offer no local fallback for independent essential handles.
        // Include compact rows/columns around the owner before scoring overlap.
        if hasLocalEssentialLimit {
            // Reserved controls are hard constraints. Always consider their
            // usable edges even when nearby music fills the nearest twelve.
            for frame in hard {
                xs += [frame.minX - size.width, frame.maxX]
                ys += [frame.minY - size.height, frame.maxY]
            }
            // Full control-width offsets exceed the local allowance. Compact
            // screen-space alternatives can fit the third grip beside peers.
            for offset: CGFloat in [-20, 20, -40, 40, -60, 60, -80, 80] {
                xs.append(preferred.minX + offset / scale)
                ys.append(preferred.minY + offset / scale)
            }
        }
        for frame in nearest {
            xs += [frame.minX - gap - size.width, frame.maxX + gap]
            ys += [frame.minY - gap - size.height, frame.maxY + gap]
        }
        // The clear-space card must consider both edges of all twelve nearby
        // obstacles. Truncating their first sixteen coordinates can discard a
        // later clear inter-row gap, even within the allowed travel distance.
        // Retain every hard edge plus the compact local and nearby notation
        // options; dropping a reserved edge can make a usable grip disappear.
        let coordinateLimit = requiresClearSpace ? 32 : (hasLocalEssentialLimit ? 40 + hard.count * 2 : 16)
        xs = coordinates(xs, lower: usable.minX, upper: usable.maxX - size.width, scale: scale, limit: coordinateLimit)
        ys = coordinates(ys, lower: usable.minY, upper: usable.maxY - size.height, scale: scale, limit: coordinateLimit)
        var best: CGRect?
        var bestOverlap = CGFloat.infinity
        var bestDistance = CGFloat.infinity
        for x in xs {
            for y in ys {
                let candidate = CGRect(x: x, y: y, width: size.width, height: size.height)
                let travel = distance(candidate.origin, searchOrigin)
                if let maximumScreenOriginTravel,
                   travel * scale * scale > maximumScreenOriginTravel * maximumScreenOriginTravel { continue }
                if let attachmentPoint, let maximumScreenAttachmentDistance {
                    let nearestPoint = CGPoint(x: min(max(attachmentPoint.x, candidate.minX), candidate.maxX),
                        y: min(max(attachmentPoint.y, candidate.minY), candidate.maxY))
                    if distance(nearestPoint, attachmentPoint) * scale * scale
                        > maximumScreenAttachmentDistance * maximumScreenAttachmentDistance { continue }
                }
                guard !hard.contains(where: { candidate.intersects($0) }) else { continue }
                var overlap: CGFloat = 0
                for obstacle in blocked {
                    let intersection = candidate.intersection(obstacle)
                    if !intersection.isNull { overlap += intersection.width * intersection.height }
                }
                if overlap < bestOverlap || (overlap == bestOverlap && travel < bestDistance) {
                    best = candidate
                    bestOverlap = overlap
                    bestDistance = travel
                }
            }
        }
        // Essential handles retain the least obstructive usable placement.
        // Supplementary status can disappear when no clear space exists.
        return requiresClearSpace && bestOverlap > 0 ? nil : best
    }

    private static func coordinates(_ values: [CGFloat], lower: CGFloat, upper: CGFloat, scale: CGFloat, limit: Int) -> [CGFloat] {
        var result: [CGFloat] = []
        for value in values where value.isFinite {
            let value = min(max(value, lower), upper)
            if !result.contains(where: { abs($0 - value) < 0.5 / scale }) { result.append(value) }
            if result.count == limit { break }
        }
        return result
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let x = a.x - b.x, y = a.y - b.y
        return x * x + y * y
    }

    private static func valid(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isEmpty && !frame.isInfinite
            && [frame.minX, frame.minY, frame.maxX, frame.maxY].allSatisfy(\.isFinite)
    }
}
#endif
