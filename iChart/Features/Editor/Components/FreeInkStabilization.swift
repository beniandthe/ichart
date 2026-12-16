#if canImport(UIKit)
import PencilKit

/// PencilKit can publish the final stroke before lift, after lift, or during
/// the next contact. Never replace the drawing while the Pencil is down.
@MainActor
struct FreeInkStrokeSession {
    private var settings = FreeInkPenSettings()
    private var firstNewIndex = 0
    private var pendingContacts = 0
    private var pencilDown = false

    mutating func begin(in canvas: PKCanvasView, settings: FreeInkPenSettings) {
        if pendingContacts == 0 || self.settings != settings {
            firstNewIndex = canvas.drawing.strokes.count
            pendingContacts = 0
            self.settings = settings
        }
        pendingContacts += 1
        pencilDown = true
    }

    mutating func end() {
        pencilDown = false
    }

    mutating func settledDrawing(in canvas: PKCanvasView, guide: FreeInkLiveGuide? = nil) -> PKDrawing? {
        guard pendingContacts > 0, !pencilDown else { return nil }
        var strokes = canvas.drawing.strokes
        let appended = strokes.count - firstNewIndex
        guard appended >= 0, appended <= pendingContacts else {
            // An erase, replacement, or restoration isn't a Pencil append.
            self = Self()
            return nil
        }
        guard appended > 0 else { return nil }
        let range = firstNewIndex..<strokes.count
        firstNewIndex = strokes.count
        pendingContacts -= appended
        var changed = false
        for index in range {
            let stroke = strokes[index]
            if let settled = guide?.takeContact(for: stroke)?.stroke(for: stroke, using: settings)
                ?? FreeInkStabilization.styled(stroke, settings: settings, scale: guide?.scaleAtContact() ?? 1) {
                strokes[index] = settled
                changed = true
            }
        }
        return changed ? PKDrawing(strokes: strokes) : nil
    }
}

struct HandwritingPenSample {
    let raw: PKStroke
    let pen: FreeInkPenSettings?
    var contact: HandwritingContact?

    func replay(with settings: FreeInkPenSettings) -> PKStroke? {
        guard pen != nil, raw.mask == nil else { return nil }
        if let rendered = contact?.stroke(for: raw, using: settings) { return rendered }
        return FreeInkStabilization.styled(raw, settings: settings)
    }
}

extension FreeInkPenSettings {
    // A constant practice source lets sliders replay the same unmodified strokes.
    static let practiceCapture = FreeInkPenSettings(style: .chartPen, width: 2.5)
}

enum FreeInkStabilization {
    // Only new, owned contacts or practice samples reach this fallback.
    // Work in visible widths just as the live guide does. Never infer the
    // diameter from the raw tool's encoded size, or rescale existing ink.
    static func styled(_ raw: PKStroke, settings: FreeInkPenSettings, scale: CGFloat = 1) -> PKStroke? {
        guard raw.mask == nil, !raw.path.isEmpty else { return nil }
        // Late PencilKit delivery uses the same pressure, direction, speed
        // and taper as a live contact, without rounding intermediate sizes.
        let contact = HandwritingContact(settings: settings, scale: scale)
        let hasPressure = raw.path.contains { $0.force > 0 }
        for p in raw.path {
            contact.append(p.location, at: p.timeOffset, force: hasPressure ? p.force : nil, fromPencilKit: true)
        }
        guard contact.count == raw.path.count else { return nil }
        let encoded = raw.path.indices.map { index -> PKStrokePoint in
            let p = raw.path[index]
            return FreeInkNib.inkPoint(location: contact.position(at: index), timeOffset: p.timeOffset,
                diameter: contact.width(at: index), opacity: p.opacity, force: p.force,
                azimuth: p.azimuth, altitude: p.altitude, style: settings.style)
        }
        var stroke = raw
        stroke.ink = PKInk(settings.style.inkType, color: raw.ink.color)
        stroke.path = PKStrokePath(controlPoints: encoded, creationDate: raw.path.creationDate)
        return stroke
    }

    static func processed(_ stroke: PKStroke, settings: FreeInkPenSettings) -> PKStroke? {
        guard stroke.mask == nil, stroke.path.count >= 3 else { return nil }
        var points = Array(stroke.path)
        guard adjust(&points, inkType: stroke.ink.inkType, settings: settings) else { return nil }
        var result = stroke
        result.path = PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate)
        return result
    }

    private static func adjust(_ points: inout [PKStrokePoint], inkType: PKInkingTool.InkType,
                               settings: FreeInkPenSettings) -> Bool {
        guard points.count >= 3 else { return false }
        var changed = false
        if settings.adjustsPath {
            let guide = FreeInkLivePath(settings: settings)
            for point in points {
                guide.append(point.location, at: point.timeOffset)
            }
            for i in points.indices {
                let position = guide.position(at: i)
                if position != points[i].location {
                    points[i] = moving(points[i], to: position)
                    changed = true
                }
            }
        }
        if FreeInkNib.apply(to: &points, inkType: inkType,
                            pressureSmoothing: settings.pressureSmoothing, taper: settings.taper,
                            endTaper: settings.endTaper, pressureSensitivity: settings.pressureSensitivity) {
            changed = true
        }
        return changed
    }

    // PKStrokePoint.location is read-only. Keep the native nib data from
    // the originating tool, including newer PencilKit rendering attributes.
    static func moving(_ point: PKStrokePoint, to location: CGPoint, size: CGSize? = nil) -> PKStrokePoint {
        let size = size ?? point.size
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            return PKStrokePoint(location: location, timeOffset: point.timeOffset, size: size,
                opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude,
                secondaryScale: point.secondaryScale, threshold: point.threshold, lateralJitter: point.lateralJitter)
        }
        #endif
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return PKStrokePoint(location: location, timeOffset: point.timeOffset, size: size,
                opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude,
                secondaryScale: point.secondaryScale, threshold: point.threshold)
        }
        #endif
        return PKStrokePoint(location: location, timeOffset: point.timeOffset, size: size,
            opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude,
            secondaryScale: point.secondaryScale)
    }
}
#endif
