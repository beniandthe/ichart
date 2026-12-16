#if canImport(UIKit)
import PencilKit
import UIKit

/// The native canvas still owns touches, pressure updates, erasing and undo.
/// During a guided contact the surface above it shows committed ink plus a
/// transient line. No drawing is assigned to the input canvas during a drag.
@MainActor
final class FreeInkLiveGuide: UIGestureRecognizer {
    var currentSettings: (() -> FreeInkPenSettings?)?
    private weak var pencil: UITouch?
    private let cover = CALayer()
    private var paper: PKCanvasView?
    private let trace = CAShapeLayer()
    private var line: HandwritingContact?
    private var pending: [HandwritingContact] = []
    var scaleAtContact: () -> CGFloat = { 1 }
    private var prefix = Trace()
    private var next = 0
    private var initialCount = 0
    private var awaitingRender = false
    private var releaseTask: Task<Void, Never>?

    init(canvas: PKCanvasView) {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        #if targetEnvironment(simulator)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue),
                             NSNumber(value: UITouch.TouchType.direct.rawValue)]
        #else
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        #endif
        trace.lineCap = .round
        trace.lineJoin = .round
        canvas.addGestureRecognizer(self)
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        beginNextContact()
        guard pencil == nil, let touch = touches.first, let canvas = view as? PKCanvasView,
              touch.type == .pencil || canvas.drawingPolicy == .anyInput,
              let settings = currentSettings?(), begin(settings: settings) else {
            cancelPreview()
            state = .failed
            return
        }
        pencil = touch
        collect(touch, event: event, in: canvas)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let pencil, touches.contains(pencil), let canvas = view else { return }
        collect(pencil, event: event, in: canvas)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let pencil, touches.contains(pencil), let canvas = view {
            collect(pencil, event: event, in: canvas)
            finishPreview()
        } else {
            cancelPreview()
        }
        // Observe only. Never recognize a gesture that could block a native tool.
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        cancelPreview()
        state = .failed
    }

    override func reset() {
        if !awaitingRender && line != nil { cancelPreview() }
        super.reset()
    }

    // Delegate delivery and touchesEnded can arrive in either order.
    // Accept a contact once, only for the new matching stroke. Never apply
    // a cancelled gesture, a different mark, or a previous draft by index.
    func takeContact(for stroke: PKStroke) -> HandwritingContact? {
        if let index = pending.firstIndex(where: { $0.matches(stroke) }) {
            return pending.remove(at: index)
        }
        guard let line, line.matches(stroke), !claimed else { return nil }
        claimed = true
        return line
    }

    private var claimed = false

    private func rememberDelayedContact() {
        guard !claimed, let line, line.count > 0 else { return }
        if pending.count >= 3 { pending.removeFirst() }
        pending.append(line)
        claimed = true
    }

    private func beginNextContact() {
        guard awaitingRender else { return }
        rememberDelayedContact()
        clearTrace()
        unmaskCanvas()
    }

    func finishPreview() {
        guard line != nil, !awaitingRender else { return }
        pencil = nil
        awaitingRender = true
        releaseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.cancelPreview()
        }
    }

    func didRender(_ canvas: PKCanvasView) {
        if view === canvas, awaitingRender, canvas.drawing.strokes.count > initialCount {
            cancelPreview()
        }
    }

    private func unmaskCanvas() {
        guard view?.layer.mask === cover else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view?.layer.mask = nil
        CATransaction.commit()
    }

    private func collect(_ touch: UITouch, event: UIEvent, in canvas: UIView) {
        for sample in event.coalescedTouches(for: touch) ?? [touch] {
            let hasPressure = sample.type == .pencil && sample.maximumPossibleForce > 0
            line?.append(sample.preciseLocation(in: canvas), at: sample.timestamp,
                         force: hasPressure ? sample.force : nil,
                         azimuth: sample.azimuthAngle(in: canvas), altitude: sample.altitudeAngle)
        }
        render()
    }

    @discardableResult
    func begin(settings: FreeInkPenSettings) -> Bool {
        beginNextContact()
        guard let canvas = view as? PKCanvasView,
              let parent = canvas.superview, canvas.layer.mask == nil || canvas.layer.mask === cover,
              canvas.tool is PKInkingTool, !canvas.isHidden else { return false }
        let display: PKCanvasView
        if let paper {
            display = paper
        } else {
            display = PKCanvasView()
            display.isScrollEnabled = false
            LeadSheetLiveInkCanvasAppearancePolicy.configure(display)
            display.isUserInteractionEnabled = false
            display.accessibilityElementsHidden = true
            paper = display
        }
        display.frame = canvas.frame
        display.contentSize = canvas.contentSize
        display.contentOffset = canvas.contentOffset
        if display.superview !== parent { parent.insertSubview(display, aboveSubview: canvas) }
        let source = canvas.drawing
        initialCount = source.strokes.count
        display.drawing = source
        display.layer.addSublayer(trace)
        claimed = false
        trace.fillColor = LeadSheetPersistentInkColorPolicy.inkColor.cgColor
        trace.strokeColor = nil
        line = HandwritingContact(settings: settings, scale: scaleAtContact())
        return true
    }

    func append(_ point: CGPoint, at time: TimeInterval, force: CGFloat? = nil) {
        line?.append(point, at: time, force: force)
    }

    // Use one filled path for the pressure-sensitive pens. Every segment
    // has the same winding so overlaps stay solid when a stroke doubles back.
    private struct Trace {
        var path = CGMutablePath()
        var previous: CGPoint?
        var previousRadius: CGFloat = 0

        mutating func add(_ point: CGPoint, width: CGFloat) {
            let radius = width / 2
            defer { previous = point; previousRadius = radius }
            guard let a = previous, a != point else {
                path.move(to: CGPoint(x: point.x + radius, y: point.y))
                path.addArc(center: point, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                path.closeSubpath()
                return
            }
            let angle = atan2(point.y - a.y, point.x - a.x) - .pi / 2
            let dx = cos(angle), dy = sin(angle)
            path.move(to: CGPoint(x: a.x + dx * previousRadius, y: a.y + dy * previousRadius))
            path.addLine(to: CGPoint(x: point.x + dx * radius, y: point.y + dy * radius))
            path.addArc(center: point, radius: radius, startAngle: angle, endAngle: angle + .pi, clockwise: false)
            path.addLine(to: CGPoint(x: a.x - dx * previousRadius, y: a.y - dy * previousRadius))
            path.closeSubpath()
        }
    }

    func render() {
        guard let line, line.count > 0, let canvas = view, let paper else { return }
        while next < line.count, line.isSettled(next) {
            prefix.add(line.position(at: next), width: line.width(at: next))
            next += 1
        }
        guard let path = prefix.path.mutableCopy() else { return }
        var preview = Trace(path: path, previous: prefix.previous, previousRadius: prefix.previousRadius)
        // Bound the active tip cost while retaining its whole length, even
        // for a slow curve with hundreds of closely spaced samples.
        let step = max(1, (line.count - next + 95) / 96)
        for i in stride(from: next, to: line.count - 1, by: step) {
            preview.add(line.position(at: i), width: line.width(at: i))
        }
        if next < line.count {
            preview.add(line.position(at: line.count - 1), width: line.width(at: line.count - 1))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trace.path = path
        // Mask only the presentation, never the view's hit testing or saved ink.
        if canvas.layer.mask == nil, paper.superview != nil {
            canvas.layer.mask = cover
        }
        CATransaction.commit()
    }

    private func clearTrace() {
        releaseTask?.cancel()
        releaseTask = nil
        awaitingRender = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trace.path = nil
        trace.removeFromSuperlayer()
        CATransaction.commit()
        pencil = nil
        line = nil
        prefix = Trace()
        next = 0
    }

    func cancelPreview() {
        pending.removeAll()
        unmaskCanvas()
        guard line != nil || paper?.superview != nil else { return }
        clearTrace()
        paper?.removeFromSuperview()
        paper?.drawing = PKDrawing()
    }
}
#endif
