#if canImport(UIKit)
import SwiftUI
import UIKit

/// A read-only engraving of the proposed chart with measure-selection targets.
/// The review owns its scrolling, text fields and source PDF; this view changes
/// neither the chart nor the scroll/focus state when its inputs are updated.
@MainActor
struct PDFChartReviewCanvas: View {
    let preview: PDFChartReviewPreview
    let selectedLocation: PDFImportedMeasureLocation?
    let width: CGFloat
    var isEnabled = true
    let onSelect: (PDFImportedMeasureLocation) -> Void

    var body: some View {
        let layout = PDFChartReviewLayoutCache.layout(for: preview.chart)
        let projection = PDFChartReviewProjection(layout: layout, width: width)
        ZStack(alignment: .topLeading) {
            PDFChartReviewDrawing(preview: preview, layout: layout, projection: projection,
                selectedLocation: selectedLocation, isEnabled: isEnabled, onSelect: onSelect)
            // ScrollViewReader can target a source measure without a second
            // visual control or a separate scrolling surface in the canvas.
            ForEach(preview.measures) { measure in
                if let frame = projection.measureFrames[measure.id] {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .id("pdf-preview-measure-\(measure.number)")
                        .position(x: frame.midX, y: frame.midY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: projection.size.width, height: projection.size.height)
    }
}

/// Selection is intentionally not part of this bounded cache's key. A tap only
/// changes the small overlay; it does not run the page packer or redraw ink.
@MainActor
private enum PDFChartReviewLayoutCache {
    private static var entries: [(chart: Chart, layout: LeadSheetPageLayout)] = []

    static func layout(for chart: Chart) -> LeadSheetPageLayout {
        if let index = entries.firstIndex(where: { $0.chart == chart }) {
            let entry = entries.remove(at: index)
            entries.append(entry)
            return entry.layout
        }
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth,
                             height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight))
        entries.append((chart, layout))
        if entries.count > 4 { entries.removeFirst(entries.count - 4) }
        return layout
    }
}

private struct PDFChartReviewProjection {
    let paperBounds: CGRect
    let scale: CGFloat
    let size: CGSize
    let measureFrames: [UUID: CGRect]

    init(layout: LeadSheetPageLayout, width: CGFloat) {
        let papers = layout.pages.map(\.frame)
        let bounds = papers.dropFirst().reduce(papers.first ?? layout.paperFrame) { $0.union($1) }
        let fittedWidth = width.isFinite ? max(1, width) : 1
        paperBounds = bounds
        scale = fittedWidth / max(1, bounds.width)
        size = CGSize(width: fittedWidth, height: max(1, bounds.height * scale))
        var frames = [UUID: CGRect]()
        for measure in layout.systems.flatMap(\.measures) {
            guard let sourceID = measure.sourceMeasureID, frames[sourceID] == nil else { continue }
            let frame = measure.frame
            frames[sourceID] = CGRect(x: (frame.minX - bounds.minX) * scale,
                y: (frame.minY - bounds.minY) * scale,
                width: max(1, frame.width * scale), height: max(1, frame.height * scale))
        }
        measureFrames = frames
    }
}

private struct PDFChartReviewDrawing: UIViewRepresentable {
    let preview: PDFChartReviewPreview
    let layout: LeadSheetPageLayout
    let projection: PDFChartReviewProjection
    let selectedLocation: PDFImportedMeasureLocation?
    let isEnabled: Bool
    let onSelect: (PDFImportedMeasureLocation) -> Void

    func makeUIView(context: Context) -> PDFChartReviewDrawingView {
        PDFChartReviewDrawingView()
    }

    func updateUIView(_ view: PDFChartReviewDrawingView, context: Context) {
        view.apply(preview: preview, layout: layout, projection: projection,
            selectedLocation: selectedLocation, isEnabled: isEnabled, onSelect: onSelect)
    }
}

@MainActor
private final class PDFChartReviewDrawingView: UIView {
    private var chart: Chart?
    private var pageLayout: LeadSheetPageLayout?
    private var projection: PDFChartReviewProjection?
    private var buttons = [UUID: PDFChartReviewMeasureButton]()
    private let selectionLayer = CAShapeLayer()
    private let issuesLayer = CAShapeLayer()
    private var onSelect: ((PDFImportedMeasureLocation) -> Void)?

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = false
        accessibilityIdentifier = "pdf.editable-chart.chart-canvas"
        selectionLayer.fillColor = UIColor.clear.cgColor
        selectionLayer.strokeColor = UIColor.systemBlue.cgColor
        selectionLayer.lineWidth = 1.5
        issuesLayer.fillColor = UIColor.systemOrange.cgColor
        layer.addSublayer(selectionLayer)
        layer.addSublayer(issuesLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func apply(preview: PDFChartReviewPreview, layout: LeadSheetPageLayout,
               projection: PDFChartReviewProjection, selectedLocation: PDFImportedMeasureLocation?,
               isEnabled: Bool, onSelect: @escaping (PDFImportedMeasureLocation) -> Void) {
        let drawingChanged = chart != preview.chart || self.projection?.size != projection.size
        chart = preview.chart
        pageLayout = layout
        self.projection = projection
        self.onSelect = onSelect

        let wanted = Set(preview.measures.map(\.id))
        for id in Set(buttons.keys).subtracting(wanted) { buttons.removeValue(forKey: id)?.removeFromSuperview() }
        var accessibilityOrder = [UIView]()
        for measure in preview.measures {
            guard let frame = projection.measureFrames[measure.id] else { continue }
            let button: PDFChartReviewMeasureButton
            if let existing = buttons[measure.id] {
                button = existing
            } else {
                button = PDFChartReviewMeasureButton(type: .custom)
                button.backgroundColor = .clear
                button.addTarget(self, action: #selector(selectMeasure(_:)), for: .touchUpInside)
                addSubview(button)
                buttons[measure.id] = button
            }
            button.location = measure.location
            button.frame = frame
            button.isEnabled = isEnabled
            button.isAccessibilityElement = true
            button.accessibilityIdentifier = "pdf.editable-chart.select-measure.\(measure.number)"
            button.accessibilityLabel = "Measure \(measure.number)"
            var value = [measure.previewText.isEmpty ? "No chord change" : measure.previewText]
            if !measure.cueText.isEmpty { value.append("Retained text: \(measure.cueText)") }
            if measure.issue != nil { value.append("Check chords") }
            if let page = measure.sourcePageNumber { value.append("PDF page \(page)") }
            button.accessibilityValue = value.joined(separator: ". ")
            button.accessibilityHint = "Review this measure's chords."
            button.accessibilityTraits = selectedLocation == measure.location ? [.button, .selected] : [.button]
            accessibilityOrder.append(button)
        }
        accessibilityElements = accessibilityOrder

        let selected = UIBezierPath()
        if let location = selectedLocation, let id = preview.measureIDsByLocation[location],
           let frame = projection.measureFrames[id] {
            selected.append(UIBezierPath(roundedRect: frame.insetBy(dx: -2, dy: -2), cornerRadius: 3))
        }
        let issues = UIBezierPath()
        for measure in preview.measures where measure.issue != nil {
            guard let frame = projection.measureFrames[measure.id] else { continue }
            // A small status mark, never a second actionable control or box.
            issues.append(UIBezierPath(ovalIn: CGRect(x: frame.maxX - 9, y: frame.minY + 3, width: 6, height: 6)))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selectionLayer.path = selected.cgPath
        issuesLayer.path = issues.cgPath
        CATransaction.commit()
        if drawingChanged { setNeedsDisplay() }
    }

    @objc private func selectMeasure(_ sender: PDFChartReviewMeasureButton) {
        if let location = sender.location { onSelect?(location) }
    }

    override func draw(_ rect: CGRect) {
        guard let chart, let pageLayout, let projection,
              let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: projection.scale, y: projection.scale)
        context.translateBy(x: -projection.paperBounds.minX, y: -projection.paperBounds.minY)
        let renderer = LeadSheetNotationRenderer(chart: chart)
        for page in pageLayout.pages { renderer.drawPaper(page.frame, in: context, showsShadow: false) }
        renderer.drawHeader(pageLayout.header)
        for system in pageLayout.systems {
            draw(system, chart: chart, paper: pageLayout.paperFrame(for: system), renderer: renderer)
        }
        for page in pageLayout.pages {
            renderer.drawFreeInkArticulations(for: page, pageLayout: pageLayout, in: context)
        }
    }

    /// The same production layout, engraving calls and boundary policies used
    /// by PDF export. There are no review-specific chord/staff approximations.
    private func draw(_ system: LeadSheetSystemLayout, chart: Chart, paper: CGRect,
                      renderer: LeadSheetNotationRenderer) {
        if let frame = system.sectionTextFrame, let text = system.sectionText { renderer.drawSectionText(text, in: frame) }
        if let frame = system.roadmapTextFrame, let text = system.roadmapText { renderer.drawRoadmapText(text, in: frame) }
        for marker in system.roadmapMarkerLayouts { renderer.drawRoadmapMarker(marker) }
        for ending in system.endingLayouts { renderer.drawEnding(ending) }
        renderer.drawStaffLines(for: system)
        if let frame = system.clefFrame { renderer.drawClef(in: frame) }
        renderer.drawKeySignature(system.keySignatureLayouts)
        if let frame = system.keyTextFrame, let text = system.keyText { renderer.drawKeyText(text, in: frame) }
        if let frame = system.timeSignatureFrame { renderer.drawTimeSignature(chart.defaultMeter, in: frame) }

        var drawnMarkers = Set<String>()
        if let first = system.measures.first, !first.usesPaperMeasureLayout {
            let markers = LeadSheetRepeatBoundaryPolicy.leadingMarkers(atStartOf: first)
            if markers.isEmpty {
                renderer.drawLeadingBarline(first.leadingBarline ?? .single, at: first.leadingBarlineX,
                    from: first.staffFrame.minY, to: first.staffFrame.maxY)
            } else {
                renderer.drawRepeatBoundary(markers)
                drawnMarkers.formUnion(LeadSheetRepeatBoundaryPolicy.markerIDs(markers))
            }
        }
        for (index, measure) in system.measures.enumerated() {
            let previous = index > 0 ? system.measures[index - 1] : nil
            if let barline = measure.explicitPaperLeadingBarline(after: previous) {
                renderer.drawLeadingBarline(barline, at: measure.leadingBarlineX,
                    from: measure.staffFrame.minY, to: measure.staffFrame.maxY)
            }
            let leading = measure.repeatMarkerLayouts.filter { $0.edge == .leading && !drawnMarkers.contains($0.id) }
            if !leading.isEmpty {
                renderer.drawRepeatBoundary(leading)
                drawnMarkers.formUnion(LeadSheetRepeatBoundaryPolicy.markerIDs(leading))
            }
            for chord in renderer.fittedChordLayouts(measure.chordLayouts) { renderer.drawChord(chord) }
            for note in measure.noteLayouts { renderer.drawNote(note) }
            for cue in measure.cueTextLayouts { renderer.drawCueText(cue) }
            if let meter = measure.meterChange, let frame = measure.meterChangeFrame { renderer.drawTimeSignature(meter, in: frame) }
            let next = system.measures.indices.contains(index + 1) ? system.measures[index + 1] : nil
            switch LeadSheetSimpleChordTerminalBarlineGeometry.renderedBoundary(after: measure, before: next,
                excludingRepeatMarkerIDs: drawnMarkers, in: system, paperFrame: paper, layoutStyle: chart.layoutStyle) {
            case .repeatBoundary(let markers, let lineX):
                renderer.drawRepeatBoundary(markers, trailingLineX: lineX)
                drawnMarkers.formUnion(LeadSheetRepeatBoundaryPolicy.markerIDs(markers))
            case .normalBarline(let barline, let frame):
                renderer.drawBarline(barline, in: frame)
            case .none:
                if measure.isOpen && !measure.usesPaperMeasureLayout && chart.layoutStyle != .simpleChordSheet {
                    renderer.drawOpenMeasureHint(measure)
                }
            }
        }
        if LeadSheetSimpleChordTerminalBarlineGeometry.shouldDrawStandaloneTerminalBarline(
            for: system, paperFrame: paper, layoutStyle: chart.layoutStyle) {
            renderer.drawSimpleChordStanzaTerminalBarline(for: system, paperFrame: paper)
        }
    }
}

private final class PDFChartReviewMeasureButton: UIButton {
    var location: PDFImportedMeasureLocation?
}
#endif
