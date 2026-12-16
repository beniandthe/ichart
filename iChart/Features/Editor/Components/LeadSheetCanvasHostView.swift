#if canImport(UIKit)
import Foundation
import PencilKit
import SwiftUI
import UIKit

enum ChordDraftEndingPresentationPolicy {
    static func detectedContentMatches(_ current: [DraftEnding], _ incoming: [DraftEnding]) -> Bool {
        current.count == incoming.count
            && Set(current.map(\.identitySignature)) == Set(incoming.map(\.identitySignature))
    }

    /// Source geometry is local to the full writing canvas. Drawing and hit
    /// testing share this conversion rather than adding a row origin twice.
    static func sourceHighlightFrame(for ending: DraftEnding, sourceOrigin: CGPoint) -> CGRect? {
        guard !ending.sourceStrokeGeometry.isEmpty else { return nil }
        let bounds = InkBounds.enclosing(ending.sourceStrokeGeometry.map(\.bounds))
        guard [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].allSatisfy(\.isFinite),
              bounds.width > 0, bounds.height > 0 else { return nil }
        return CGRect(x: CGFloat(bounds.minX) + sourceOrigin.x,
            y: CGFloat(bounds.minY) + sourceOrigin.y,
            width: CGFloat(bounds.width), height: CGFloat(bounds.height)).insetBy(dx: -3, dy: -3)
    }

    /// Keep the label area writable after the bracket is detected. The review
    /// target hugs the roof and extends upward; labels are accepted only at
    /// least 3.5 points below the roof by the structural detector.
    static func reviewHitFrame(for ending: DraftEnding, sourceOrigin: CGPoint) -> CGRect? {
        if let fitted = ending.roofReviewFrame,
           !fitted.isNull, !fitted.isInfinite,
           [fitted.minX, fitted.minY, fitted.maxX, fitted.maxY].allSatisfy(\.isFinite),
           fitted.width > 0, fitted.height > 0 {
            return fitted.offsetBy(dx: sourceOrigin.x, dy: sourceOrigin.y)
        }
        guard let outline = sourceHighlightFrame(for: ending, sourceOrigin: sourceOrigin),
              let roof = ending.sourceStrokeGeometry.max(by: { $0.bounds.width < $1.bounds.width }) else { return nil }
        // A detached hook may start slightly above the roof. The roof is the
        // widest source stroke; every accepted label stays inside its ends.
        let roofY = CGFloat(roof.bounds.minY) + sourceOrigin.y
        return CGRect(x: outline.minX, y: roofY - 18, width: outline.width, height: 20)
    }

    static func remappingSourceIndices(_ endings: [DraftEnding], afterRemoving removed: Set<Int>) -> [DraftEnding] {
        endings.compactMap { original in
            guard original.sourceStrokeIndices.isDisjoint(with: removed) else { return nil }
            var result = original
            result.sourceStrokeIndices = Set(original.sourceStrokeIndices.map { index in
                index - removed.filter { $0 < index }.count
            })
            return result
        }
    }
}

enum ChordDraftBarlinePresentationPolicy {
    struct DetectionSignature: Hashable {
        let identity: ChordDraftBarlineIdentitySignature
        let measureIndex: Int
        let fraction: Double
        let laneLocation: ChordInkDraftLaneLocation?
        let layoutPageSize: CGSize?
        let metrics: DraftBarlineGestureMetrics
        let ambiguity: DraftBarlineAmbiguity

        init(_ barline: DraftBarline) {
            identity = barline.identitySignature
            measureIndex = barline.measureIndex
            fraction = barline.fraction
            laneLocation = barline.laneLocation
            layoutPageSize = barline.layoutPageSize
            metrics = barline.metrics
            ambiguity = barline.ambiguity
        }
    }

    static func detectedContentMatches(_ current: [DraftBarline], _ incoming: [DraftBarline]) -> Bool {
        current.count == incoming.count
            && Set(current.map(DetectionSignature.init)) == Set(incoming.map(DetectionSignature.init))
    }

    static func accessibilitySummary(for barlines: [DraftBarline]) -> String {
        barlines.isEmpty ? "no draft barlines" : "draft signs: " + barlines.map { $0.kind.displayName }.joined(separator: ", ")
    }

    static func previewText(for kind: DraftBarlineKind) -> String {
        switch kind {
        case .single: return "|"
        case .double: return "||"
        }
    }
}

enum ChordDraftBarlinePreviewDrawing {
    struct Geometry {
        let boundaryX: CGFloat
        let barXs: [CGFloat]
        let lineWidth: CGFloat
    }

    static func geometry(for barline: DraftBarline, in frame: CGRect, chart: Chart, selected: Bool) -> Geometry {
        let x = frame.minX + frame.width * CGFloat(barline.laneFraction)
        let metrics = LeadSheetRepeatReadabilityMetrics(chart: chart, staffHeight: frame.height)
        let lineWidth = selected ? max(3, metrics.lineWidth) : max(2, metrics.lineWidth)
        let separation = max(4, lineWidth * 2)
        let xs = barline.kind == .double ? [x - separation / 2, x + separation / 2] : [x]
        return Geometry(boundaryX: x, barXs: xs, lineWidth: lineWidth)
    }

    static func draw(_ barline: DraftBarline, in frame: CGRect, chart: Chart, color: UIColor, selected: Bool) {
        let geometry = geometry(for: barline, in: frame, chart: chart, selected: selected)
        let path = UIBezierPath()
        for lineX in geometry.barXs {
            path.move(to: CGPoint(x: lineX, y: frame.minY))
            path.addLine(to: CGPoint(x: lineX, y: frame.maxY))
        }
        color.setStroke()
        path.lineWidth = geometry.lineWidth
        path.lineCapStyle = .round
        if !selected { path.setLineDash([6, 3], count: 2, phase: 0) }
        path.stroke()
    }
}

enum ChordDraftBarlineDeletionPolicy {
    static func validatedSourceIndices(
        for barline: DraftBarline,
        state: ChordPreviewState,
        chart: Chart,
        currentDrawing: PKDrawing,
        pageLayout: LeadSheetPageLayout
    ) -> Set<Int>? {
        let indices = barline.ownedSourceStrokeIndices
        guard !indices.isEmpty,
              state.draftBarlines.contains(barline),
              state.draftBarlines.filter({ $0.id == barline.id }).count == 1,
              barline.layoutPageSize == state.layoutPageSize,
              state.layoutPageSize == pageLayout.pageBounds.size,
              state.draftBarlines.filter({ $0.id != barline.id }).allSatisfy({ $0.ownedSourceStrokeIndices.isDisjoint(with: indices) }),
              state.draftEndings.allSatisfy({ $0.sourceStrokeIndices.isDisjoint(with: indices) }),
              indices.allSatisfy({ currentDrawing.strokes.indices.contains($0)
                && PencilKitInkAdapter.visibleStrokeFragments(from: currentDrawing.strokes[$0]).count == 1 }) else { return nil }

        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: pageLayout)
        let context = ChordInkDraftVisibleStrokePolicy.structuralVisibleDrawingContext(
            from: currentDrawing, chordFrame: chordFrame, pageLayout: pageLayout)
        let detected = ChordDraftEndingRecognizer.recognizeBarlinesExcludingEndings(
            strokes: PencilKitInkAdapter.inkStrokes(from: context.drawing), chordFrame: chordFrame, pageLayout: pageLayout)
        let safe = context.barlineRecognitionWithUnambiguousSourceStrokes(detected)
        let current = context.remappedBarlineRecognition(safe).barlines.filter { $0.identitySignature == barline.identitySignature }
        guard current.count == 1,
              let verified = current.first,
              verified.isRenderable,
              ChordDraftBarlinePresentationPolicy.DetectionSignature(verified) == ChordDraftBarlinePresentationPolicy.DetectionSignature(barline) else { return nil }
        return indices
    }

    static func remappingSourceIndices(_ barlines: [DraftBarline], afterRemoving removed: Set<Int>) -> [DraftBarline] {
        barlines.compactMap { original in
            guard original.ownedSourceStrokeIndices.isDisjoint(with: removed) else { return nil }
            func remapped(_ index: Int) -> Int { index - removed.filter { $0 < index }.count }
            var result = original
            result.sourceStrokeIndex = original.sourceStrokeIndex.map(remapped)
            result.sourceStrokeIndices = Set(original.ownedSourceStrokeIndices.map(remapped))
            return result
        }
    }
}

private enum ChordLaneLocalBreadcrumbs {
    #if DEBUG
    private static let isEnabled = IChartStorageNamespace.defaults.bool(forKey: "iChartChordLaneBreadcrumbsEnabled")
    #else
    private static let isEnabled = false
    #endif
    private static let writeQueue = DispatchQueue(
        label: "com.ichart.chord-lane-breadcrumbs",
        qos: .utility
    )

    static func reset() {
        guard isEnabled else {
            return
        }

        writeQueue.async {
            try? FileManager.default.removeItem(at: logURL)
            appendLine(line(for: "reset", fieldText: ""))
        }
    }

    static func record(
        _ event: String,
        fields: @autoclosure () -> [String: Any?] = [:]
    ) {
        guard isEnabled else {
            return
        }

        // Most breadcrumb sites sit on interaction hot paths. Resolve their
        // metadata only after the debug switch is known to be enabled so a
        // production Pencil event does not build diagnostic dictionaries.
        let resolvedFields = fields()
        writeQueue.async {
            let fieldText = resolvedFields
                .compactMap { key, value -> String? in
                    guard let value else {
                        return nil
                    }
                    return "\(key)=\(sanitized(String(describing: value)))"
                }
                .sorted()
                .joined(separator: " ")
            appendLine(line(for: event, fieldText: fieldText))
        }
    }

    private static func line(for event: String, fieldText: String) -> String {
        let timestamp = String(format: "%.3f", Date().timeIntervalSince1970)
        return "t=\(timestamp) event=\(sanitized(event)) \(fieldText)\n"
    }

    private static func appendLine(_ line: String) {
        do {
            try FileManager.default.createDirectory(
                at: logURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: logURL.path) {
                let handle = try FileHandle(forWritingTo: logURL)
                try handle.seekToEnd()
                if let data = line.data(using: .utf8) {
                    try handle.write(contentsOf: data)
                }
                try handle.close()
            } else {
                try line.write(to: logURL, atomically: true, encoding: .utf8)
            }
        } catch {
            print("iChart chord lane breadcrumb error: \(error)")
        }

        print("iChart chord lane breadcrumb: \(line)", terminator: "")
    }

    private static var logURL: URL {
        let baseDirectory = IChartStorageNamespace.scopedDirectory(FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory)
        return baseDirectory.appendingPathComponent("chord-lane-breadcrumbs.log")
    }

    private static func sanitized(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\n", with: "_")
            .replacingOccurrences(of: "\r", with: "_")
            .replacingOccurrences(of: " ", with: "_")
    }
}

struct ChordDraftEndingBlockerFocus {
    let id = UUID()
    let chartID: UUID
    let sourceDrawingData: Data?
    let barline: DraftBarline

    func matches(chart: Chart, state: ChordPreviewState) -> Bool {
        chart.id == chartID && chart.pageHandwrittenChordData == sourceDrawingData
            && state.draftBarlines.contains(barline)
    }
}

struct LeadSheetCanvasHostView: UIViewRepresentable {
    @Binding var chart: Chart
    @Binding var selectedMeasureID: UUID?
    @Binding var selectedNoteSelection: LeadSheetNoteSelection?
    @Binding var selectedChordID: UUID?
    @Binding var selectedCommittedBarline: CommittedBarlineSelection?
    @Binding var selectedCueTextID: UUID?
    @Binding var selectedRoadmapMarkerID: UUID?
    var selectedEndingSpanID: Binding<UUID?> = .constant(nil)
    let interactionMode: EditorCanvasMode
    let inkToolMode: EditorInkToolMode
    var freeInkPenSettings = FreeInkPenSettings()
    var documentSize = CGSize(width: 932, height: 1_200)
    var isInteractionSuspended = false
    var recognizesChordInk: Bool = true
    var chordInkRecognizer: (any ChordInkRecognizing)? = nil
    var manualRenderWithPreview = ChordInkWorkflowSettings.defaultManualRenderWithPreview
    var chordPreviewState: ChordPreviewState = ChordPreviewState()
    var draftEndingBlockerFocus: ChordDraftEndingBlockerFocus?
    var cueTextPlacementPreview: EditorCueTextPlacementPreview? = nil
    var onTimeSignatureTargetRequested: ((UUID) -> Void)? = nil
    var onChordInkRecognitionProposal: ((UUID, ChordInkRecognitionResult, Data, Double?, ChordInkRecognitionTiming, ChordInkRecognitionFlow) -> Void)? = nil
    var onChordInkBatchRecognitionProposal: (([ChordInkRecognitionProposalPayload], ChordInkRecognitionFlow) -> Void)? = nil
    var onChordInkDraftPreviewChanged: (([ChordInkRecognitionProposalPayload]) -> Void)? = nil
    var onChordInkAutomaticActivityChanged: ((ChordInkAutomaticActivity) -> Void)? = nil
    var onChordInkDraftBarlinesChanged: (([DraftBarline]) -> Void)? = nil
    var onChordInkDraftEndingsChanged: (([DraftEnding]) -> Void)? = nil
    var onChordInkDraftEndingSelected: ((UUID) -> Void)? = nil
    var onManualChordPreviewReady: (() -> Void)? = nil
    var onChordCorrectionRequested: ((UUID) -> Void)? = nil
    var onNoteSelectionChanged: ((LeadSheetNoteSelection?) -> Void)? = nil
    var onMeasureSelectedFromCanvas: ((UUID) -> Void)? = nil
    var onCueTextPlacementRequested: ((UUID, Double) -> Void)? = nil
    var onChordSelectedFromCanvas: ((UUID) -> Void)? = nil
    var onCueTextSelectedFromCanvas: ((UUID) -> Void)? = nil
    var onCueTextEditRequested: ((UUID) -> Void)? = nil
    var onRoadmapMarkerSelectedFromCanvas: ((UUID) -> Void)? = nil
    var onRepeatSpanSelectedFromCanvas: ((UUID) -> Void)? = nil
    var onEndingSpanSelectedFromCanvas: ((UUID) -> Void)? = nil
    var onEndingSpanEditRequested: ((UUID) -> Void)? = nil
    var onTimeSignatureSelectedFromCanvas: ((UUID) -> Void)? = nil
    var onHeaderAuthoringRequested: (() -> Void)? = nil
    var chordDraftRenderCoordinator: ChordInkDraftRenderCoordinator? = nil
    var chordDraftRenderInvalidationRequestID: UUID? = nil
    var freeInkArticulationCoordinator: FreeInkArticulationCoordinator? = nil
    var onFreeInkArticulationWillSave: (() -> Void)? = nil
    var onFreeInkArticulationDeletionAvailabilityChanged: ((Bool) -> Void)? = nil
    var rhythmicNotationPreviewConfirmationRequestID: UUID? = nil
    var onRhythmicNotationPreviewChanged: ((LeadSheetRhythmicNotationPreviewState?) -> Void)? = nil
    var onRhythmicNotationDiagnostic: ((RhythmRecognitionDiagnosticEvent) -> Void)? = nil
    var unusedPageCanvasCoordinator: UnusedPageCanvasCoordinator? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(
            chart: $chart,
            selectedMeasureID: $selectedMeasureID,
            selectedNoteSelection: $selectedNoteSelection,
            selectedChordID: $selectedChordID,
            selectedCommittedBarline: $selectedCommittedBarline,
            selectedCueTextID: $selectedCueTextID,
            selectedRoadmapMarkerID: $selectedRoadmapMarkerID,
            selectedEndingSpanID: selectedEndingSpanID
        )
    }

    func makeUIView(context: Context) -> LeadSheetDocumentViewport {
        ChordLaneLocalBreadcrumbs.reset()
        ChordDraftPreviewDeviceDiagnostics.beginSession()
        ChordLaneLocalBreadcrumbs.record(
            "make_canvas",
            fields: [
                "mode": interactionMode,
                "inkTool": inkToolMode,
                "measureCount": chart.measures.count,
                "chordCount": chart.measures.reduce(0) { $0 + $1.chordEvents.count }
            ]
        )
        let frame = CGRect(origin: .zero, size: documentSize)
        let view: LeadSheetCanvasUIKitView
        if let chordInkRecognizer {
            view = LeadSheetCanvasUIKitView(frame: frame, chordInkRecognizer: chordInkRecognizer)
        } else {
            view = LeadSheetCanvasUIKitView(frame: frame)
        }
        // Attach the canvas to its navigation owner before configuring tools,
        // so the legacy parent gesture gate never claims this scroll view.
        let viewport = LeadSheetDocumentViewport(documentView: view)
        viewport.onZoomChanged = { [weak view] zoomScale in
            view?.updateDocumentDisplayScale(for: zoomScale)
        }
        configure(view, context: context)
        viewport.update(documentID: chart.id, documentSize: documentSize, interactionMode: interactionMode)
        view.handleDraftEndingBlockerFocus(draftEndingBlockerFocus)
        viewport.requestDocumentDisplayRefresh()
        return viewport
    }

    func updateUIView(_ uiView: LeadSheetDocumentViewport, context: Context) {
        guard let view = uiView.documentView as? LeadSheetCanvasUIKitView else {
            assertionFailure("The document viewport must retain its original notation canvas")
            return
        }
        configure(view, context: context)
        uiView.update(documentID: chart.id, documentSize: documentSize, interactionMode: interactionMode)
        view.handleDraftEndingBlockerFocus(draftEndingBlockerFocus)
        uiView.requestDocumentDisplayRefresh()
    }

    private func configure(_ view: LeadSheetCanvasUIKitView, context: Context) {
        unusedPageCanvasCoordinator?.preparer = { [weak view] latestChart in
            view?.prepareForUnusedPageRemoval(latestChart: latestChart) ?? .blocked(.unavailable)
        }
        chordDraftRenderCoordinator?.renderer = { [weak view] chart, state in
            view?.renderChordDraftAtomically(chart: chart, state: state)
        }
        chordDraftRenderCoordinator?.independentChordRenderer = { [weak view] chart, state, excludedIDs in
            view?.renderChordDraftAtomically(chart: chart, state: state,
                independentOnly: true, excludingChordIDs: excludedIDs)
        }
        chordDraftRenderCoordinator?.rewriter = { [weak view] chart, state, draft in
            view?.rewriteChordDraftAtomically(chart: chart, state: state, draft: draft)
        }
        chordDraftRenderCoordinator?.automaticRenderer = { [weak view] chart, state, now, lastInputAt in
            view?.renderChordDraftAutomatically(chart: chart, state: state, now: now, lastInputAt: lastInputAt)
        }
        chordDraftRenderCoordinator?.automaticAttempter = { [weak view] chart, state, now, lastInputAt in
            view?.attemptChordDraftAutomatically(chart: chart, state: state, now: now, lastInputAt: lastInputAt)
                ?? .init(feedback: .init(globalReason: .placementUnavailable))
        }
        chordDraftRenderCoordinator?.reviewedAutomaticAttempter = { [weak view] chart, state in
            view?.attemptReviewedChordDraftAutomatically(chart: chart, state: state)
                ?? .init(feedback: .init(globalReason: .placementUnavailable))
        }
        chordDraftRenderCoordinator?.automaticCensusReplayer = { [weak view] in
            view?.replayCurrentAutomaticChordCensus() ?? false
        }
        chordDraftRenderCoordinator?.manualPreviewPreparer = { [weak view] in
            view?.prepareManualPreviewForReview() ?? false
        }
        chordDraftRenderCoordinator?.manualPreviewDrawingProvider = { [weak view] in
            view?.currentManualPreviewDrawing()
        }
        chordDraftRenderCoordinator?.sourceDrawingProvider = { [weak view] in
            view?.currentChordInkSourceDrawing()
        }
        view.chordDraftRenderCoordinator = chordDraftRenderCoordinator
        view.manualRenderWithPreview = manualRenderWithPreview
        view.isInteractionSuspended = isInteractionSuspended
        view.freeInkPenSettings = freeInkPenSettings
        view.interactionMode = interactionMode
        // Explicit Discard must supersede a queued old ink writeback before
        // model synchronization. Rendering uses the synchronous bridge above.
        view.handleChordDraftRenderInvalidationRequest(chordDraftRenderInvalidationRequestID)
        view.chart = view.chartByApplyingPendingPersistedInk(to: chart)
        view.applyParentSelectionState(
            selectedMeasureID: selectedMeasureID,
            selectedNoteSelection: selectedNoteSelection,
            selectedChordID: selectedChordID,
            selectedCommittedBarlineMeasureID: selectedCommittedBarline,
            selectedCueTextID: selectedCueTextID,
            selectedRoadmapMarkerID: selectedRoadmapMarkerID,
            selectedEndingSpanID: selectedEndingSpanID.wrappedValue
        )
        view.inkToolMode = inkToolMode
        freeInkArticulationCoordinator?.restoration = { [weak view] articulationID in
            view?.restoreFreeInkArticulation(articulationID: articulationID) ?? false
        }
        freeInkArticulationCoordinator?.undoLastDeletion = { [weak view] in
            view?.undoFreeInkArticulationDeletion() ?? false
        }
        view.onFreeInkArticulationWillSave = onFreeInkArticulationWillSave
        view.onFreeInkArticulationDeletionAvailabilityChanged = onFreeInkArticulationDeletionAvailabilityChanged
        view.recognizesChordInk = recognizesChordInk
        view.chordPreviewState = chordPreviewState
        view.cueTextPlacementPreview = cueTextPlacementPreview
        view.restrictsParentScrollToOutsideMargins = interactionMode.restrictsPageScrollToOutsideMargins
        view.onMeasureSelectionChanged = { measureID in
            context.coordinator.selectedMeasureID.wrappedValue = measureID
        }
        view.onNoteSelectionChanged = { selection in
            context.coordinator.selectedNoteSelection.wrappedValue = selection
            onNoteSelectionChanged?(selection)
        }
        view.onChordSelectionChanged = { chordID in
            context.coordinator.selectedChordID.wrappedValue = chordID
        }
        view.onCommittedChordBarlineSelectionChanged = { selection in
            context.coordinator.selectedCommittedBarline.wrappedValue = selection
        }
        view.onCueTextSelectionChanged = { cueTextID in
            context.coordinator.selectedCueTextID.wrappedValue = cueTextID
        }
        view.onRoadmapMarkerSelectionChanged = { markerID in
            context.coordinator.selectedRoadmapMarkerID.wrappedValue = markerID
        }
        view.onEndingSpanSelectionChanged = { endingID in
            context.coordinator.selectedEndingSpanID.wrappedValue = endingID
        }
        view.onChartChanged = { updatedChart in
            context.coordinator.chart.wrappedValue = updatedChart
        }
        view.onTimeSignatureTargetRequested = onTimeSignatureTargetRequested
        view.onChordInkRecognitionProposal = onChordInkRecognitionProposal
        view.onChordInkBatchRecognitionProposal = onChordInkBatchRecognitionProposal
        view.onChordInkDraftPreviewChanged = onChordInkDraftPreviewChanged
        view.onChordInkAutomaticActivityChanged = onChordInkAutomaticActivityChanged
        view.onChordInkDraftBarlinesChanged = onChordInkDraftBarlinesChanged
        view.onChordInkDraftEndingsChanged = onChordInkDraftEndingsChanged
        view.onChordInkDraftEndingSelected = onChordInkDraftEndingSelected
        view.onManualChordPreviewReady = onManualChordPreviewReady
        view.onChordCorrectionRequested = onChordCorrectionRequested
        view.onMeasureSelectedFromCanvas = onMeasureSelectedFromCanvas
        view.onCueTextPlacementRequested = onCueTextPlacementRequested
        view.onChordSelectedFromCanvas = onChordSelectedFromCanvas
        view.onCueTextSelectedFromCanvas = onCueTextSelectedFromCanvas
        view.onCueTextEditRequested = onCueTextEditRequested
        view.onRoadmapMarkerSelectedFromCanvas = onRoadmapMarkerSelectedFromCanvas
        view.onRepeatSpanSelectedFromCanvas = onRepeatSpanSelectedFromCanvas
        view.onEndingSpanSelectedFromCanvas = onEndingSpanSelectedFromCanvas
        view.onEndingSpanEditRequested = onEndingSpanEditRequested
        view.onTimeSignatureSelectedFromCanvas = onTimeSignatureSelectedFromCanvas
        view.onHeaderAuthoringRequested = onHeaderAuthoringRequested
        view.onRhythmicNotationPreviewChanged = onRhythmicNotationPreviewChanged
        view.onRhythmicNotationDiagnostic = onRhythmicNotationDiagnostic
        view.handleRhythmicNotationPreviewConfirmationRequest(rhythmicNotationPreviewConfirmationRequestID)
        view.ensureAutomaticChordActivity()
    }

    final class Coordinator {
        var chart: Binding<Chart>
        var selectedMeasureID: Binding<UUID?>
        var selectedNoteSelection: Binding<LeadSheetNoteSelection?>
        var selectedChordID: Binding<UUID?>
        var selectedCommittedBarline: Binding<CommittedBarlineSelection?>
        var selectedCueTextID: Binding<UUID?>
        var selectedRoadmapMarkerID: Binding<UUID?>
        var selectedEndingSpanID: Binding<UUID?>

        init(
            chart: Binding<Chart>,
            selectedMeasureID: Binding<UUID?>,
            selectedNoteSelection: Binding<LeadSheetNoteSelection?>,
            selectedChordID: Binding<UUID?>,
            selectedCommittedBarline: Binding<CommittedBarlineSelection?>,
            selectedCueTextID: Binding<UUID?>,
            selectedRoadmapMarkerID: Binding<UUID?>,
            selectedEndingSpanID: Binding<UUID?> = .constant(nil)
        ) {
            self.chart = chart
            self.selectedMeasureID = selectedMeasureID
            self.selectedNoteSelection = selectedNoteSelection
            self.selectedChordID = selectedChordID
            self.selectedCommittedBarline = selectedCommittedBarline
            self.selectedCueTextID = selectedCueTextID
            self.selectedRoadmapMarkerID = selectedRoadmapMarkerID
            self.selectedEndingSpanID = selectedEndingSpanID
        }
    }
}

private final class LeadSheetChordInkConfirmOverlayView: UIView {
    var containsConfirmSurface: ((CGPoint) -> Bool)?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, isUserInteractionEnabled else {
            return false
        }

        return containsConfirmSurface?(point) ?? false
    }
}

enum ChordInkRestoredDraftPreviewPolicy {
    static func shouldBootstrap(
        interactionMode: EditorCanvasMode,
        recognizesChordInk: Bool,
        previewState: ChordPreviewState,
        restoredDrawingData: Data?,
        isDirtyChordInk: Bool,
        currentInkSnapshot: LeadSheetInkDrawingSnapshot?,
        lastBootstrappedSnapshot: LeadSheetInkDrawingSnapshot?
    ) -> Bool {
        guard interactionMode.allowsChordInkEditing,
              recognizesChordInk,
              previewState.isEmpty,
              restoredDrawingData?.isEmpty == false,
              !isDirtyChordInk,
              let currentInkSnapshot else {
            return false
        }

        return currentInkSnapshot != lastBootstrappedSnapshot
    }
}

enum ChordInkEmptyDraftPreviewPolicy {
    static func shouldHandleEmptyChordInk(
        interactionMode: EditorCanvasMode,
        activeRole: LeadSheetInkAuthoringSessionRole?,
        strokeCount: Int
    ) -> Bool {
        interactionMode.allowsChordInkEditing
            && activeRole == .chord
            && strokeCount == 0
    }

    static func shouldDiscardDraftPreview(_ previewState: ChordPreviewState) -> Bool {
        !previewState.isEmpty
    }
}

enum LeadSheetCanvasLayoutInvalidationPolicy {
    static func requiresLayoutRefresh(
        previousMode: EditorCanvasMode,
        nextMode: EditorCanvasMode
    ) -> Bool {
        previousMode.allowsChordInkEditing != nextMode.allowsChordInkEditing
    }
}

enum LeadSheetSavedRhythmicInkIndex {
    struct Entry {
        let drawingData: Data
        let coordinateSpace: PersistentInkCoordinateSpace?
    }

    static func entries<Measures: Sequence>(in measures: Measures) -> [UUID: Entry]
    where Measures.Element == Measure {
        var seenMeasureIDs = Set<UUID>()
        var entries: [UUID: Entry] = [:]
        for measure in measures {
            // Chart.measure(id:) selects the first occurrence, including a
            // first occurrence without ink. Preserve that behavior for old or
            // malformed archives instead of trapping on duplicate IDs.
            guard seenMeasureIDs.insert(measure.id).inserted,
                  let drawingData = measure.handwrittenRhythmicNotationData,
                  !drawingData.isEmpty else { continue }
            entries[measure.id] = Entry(
                drawingData: drawingData,
                coordinateSpace: measure.handwrittenRhythmicNotationCoordinateSpace
            )
        }
        return entries
    }
}

enum LeadSheetCanvasChartUpdatePolicy {
    static func requiresLayoutRefresh(previousChart: Chart, nextChart: Chart) -> Bool {
        guard previousChart != nextChart else {
            return false
        }

        var previousLayoutInput = previousChart
        var nextLayoutInput = nextChart
        removeNonLayoutPersistenceState(from: &previousLayoutInput)
        removeNonLayoutPersistenceState(from: &nextLayoutInput)
        return previousLayoutInput != nextLayoutInput
    }

    static func requiresBackingDisplayRefresh(
        previousChart: Chart,
        nextChart: Chart,
        activeInkScopeIdentity: LeadSheetActiveInkScope.Identity?
    ) -> Bool {
        guard previousChart != nextChart else {
            return false
        }

        // This policy is only an optimization for persistence-only updates.
        // Any notation or layout mutation still needs the normal full redraw.
        guard !requiresLayoutRefresh(
            previousChart: previousChart,
            nextChart: nextChart
        ) else {
            return true
        }

        let changedInkScopeIdentities = persistentInkScopeIdentitiesChanged(
            from: previousChart,
            to: nextChart
        )
        guard !changedInkScopeIdentities.isEmpty else {
            // Save and backup timestamps do not change a rendered pixel.
            return false
        }

        guard let activeInkScopeIdentity,
              activeInkScopeIdentity != .noteSelection else {
            return true
        }

        // The live PKCanvasView already owns the active scope's pixels. Repainting
        // the backing chart for that same save rasterizes every persisted page
        // stroke again and can block Pencil input for more than a frame. Ink in
        // any other scope is still backing-view content and must be refreshed.
        return changedInkScopeIdentities.contains { $0 != activeInkScopeIdentity }
    }

    private static func persistentInkScopeIdentitiesChanged(
        from previousChart: Chart,
        to nextChart: Chart
    ) -> Set<LeadSheetActiveInkScope.Identity> {
        var changedScopeIdentities = Set<LeadSheetActiveInkScope.Identity>()

        if previousChart.pageHandwrittenNotationData != nextChart.pageHandwrittenNotationData
            || previousChart.pageHandwrittenNotationCoordinateSpace
                != nextChart.pageHandwrittenNotationCoordinateSpace {
            changedScopeIdentities.insert(.page)
        }
        if previousChart.pageHandwrittenHeaderData != nextChart.pageHandwrittenHeaderData
            || previousChart.pageHandwrittenHeaderCoordinateSpace
                != nextChart.pageHandwrittenHeaderCoordinateSpace {
            changedScopeIdentities.insert(.header)
        }
        if previousChart.pageHandwrittenChordData != nextChart.pageHandwrittenChordData
            || previousChart.pageHandwrittenChordCoordinateSpace
                != nextChart.pageHandwrittenChordCoordinateSpace {
            changedScopeIdentities.insert(.chords)
        }

        let previousMeasuresByID = Dictionary(
            uniqueKeysWithValues: previousChart.measures.map { ($0.id, $0) }
        )
        let nextMeasuresByID = Dictionary(
            uniqueKeysWithValues: nextChart.measures.map { ($0.id, $0) }
        )
        for measureID in Set(previousMeasuresByID.keys).union(nextMeasuresByID.keys) {
            let previousMeasure = previousMeasuresByID[measureID]
            let nextMeasure = nextMeasuresByID[measureID]
            if previousMeasure?.handwrittenRhythmicNotationData
                    != nextMeasure?.handwrittenRhythmicNotationData
                || previousMeasure?.handwrittenRhythmicNotationCoordinateSpace
                    != nextMeasure?.handwrittenRhythmicNotationCoordinateSpace {
                changedScopeIdentities.insert(.rhythmicMeasure(measureID))
            }
        }

        return changedScopeIdentities
    }

    private static func removeNonLayoutPersistenceState(from chart: inout Chart) {
        chart.pageHandwrittenNotationData = nil
        chart.pageHandwrittenNotationCoordinateSpace = nil
        chart.pageHandwrittenHeaderData = nil
        chart.pageHandwrittenHeaderCoordinateSpace = nil
        chart.pageHandwrittenChordData = nil
        chart.pageHandwrittenChordCoordinateSpace = nil
        for systemIndex in chart.systems.indices {
            for measureIndex in chart.systems[systemIndex].measures.indices {
                chart.systems[systemIndex].measures[measureIndex].handwrittenRhythmicNotationData = nil
                chart.systems[systemIndex].measures[measureIndex].handwrittenRhythmicNotationCoordinateSpace = nil
            }
        }
        chart.updatedAt = .distantPast
        chart.cloudBackupStatus = .included
    }
}

enum LeadSheetCanvasChartUpdateReason {
    case deleteCommittedBarline
    case deleteChordEvent
    case resizeCueText
    case deleteCueText
    case deleteRoadmapMarker
    case resizeMeasure
    case moveMeasure
    case resizeChord
    case moveChord
    case moveCueText
    case moveRoadmapMarker
    case moveEndingSpan
    case resizeEndingSpan
    case adjustAnnotationPosition
    case persistActiveInk
    case prepareUnusedPageReview
    case convertFreeInkArticulation
    case moveFreeInkArticulation
    case deleteFreeInkArticulation
    case undoFreeInkArticulationDeletion
    case persistRhythmOnFinalize
    case finalizeRhythmTapRender
    case persistRhythmStable
    case confirmRhythmFeedback

    var isLiveInkPersistenceOnly: Bool {
        switch self {
        case .persistActiveInk,
             .persistRhythmOnFinalize,
             .persistRhythmStable:
            return true
        case .deleteCommittedBarline,
             .deleteChordEvent,
             .resizeCueText,
             .deleteCueText,
             .deleteRoadmapMarker,
             .resizeMeasure,
             .moveMeasure,
             .resizeChord,
             .moveChord,
             .moveCueText,
             .moveRoadmapMarker,
             .moveEndingSpan,
             .resizeEndingSpan,
             .adjustAnnotationPosition,
             .prepareUnusedPageReview,
             .convertFreeInkArticulation,
             .moveFreeInkArticulation,
             .deleteFreeInkArticulation,
             .undoFreeInkArticulationDeletion,
             .finalizeRhythmTapRender,
             .confirmRhythmFeedback:
            return false
        }
    }
}

enum LeadSheetCanvasBoundsLayoutPolicy {
    static func requiresLayoutRefresh(
        previousSize: CGSize?,
        currentSize: CGSize,
        hasLayout: Bool
    ) -> Bool {
        !hasLayout || previousSize != currentSize
    }
}

struct LeadSheetViewportAnchor: Equatable {
    enum Reference: Equatable {
        case documentTop
        case measure(UUID)
    }

    var reference: Reference
    var verticalOffset: CGFloat
}

enum LeadSheetViewportAnchorPolicy {
    static func anchor(
        forVisibleTopY visibleTopY: CGFloat,
        in pageLayout: LeadSheetPageLayout
    ) -> LeadSheetViewportAnchor {
        guard visibleTopY > pageLayout.header.frame.maxY,
              let system = pageLayout.systems.first(where: { $0.frame.maxY >= visibleTopY }),
              let measureID = system.measures.first?.sourceMeasureID else {
            return LeadSheetViewportAnchor(
                reference: .documentTop,
                verticalOffset: max(0, visibleTopY)
            )
        }

        return LeadSheetViewportAnchor(
            reference: .measure(measureID),
            verticalOffset: visibleTopY - system.frame.minY
        )
    }

    static func visibleTopY(
        for anchor: LeadSheetViewportAnchor,
        in pageLayout: LeadSheetPageLayout
    ) -> CGFloat {
        switch anchor.reference {
        case .documentTop:
            return anchor.verticalOffset
        case .measure(let measureID):
            guard let system = pageLayout.systems.first(where: { system in
                system.measures.contains(where: { $0.sourceMeasureID == measureID })
            }) else {
                return anchor.verticalOffset
            }
            return system.frame.minY + anchor.verticalOffset
        }
    }
}

enum LeadSheetRhythmicNotationAdvisoryPolicy {
    static let tapToRenderAdvisoryDelay: TimeInterval = 0.72

    static func canUseScheduledSnapshot(
        currentInkSnapshot: LeadSheetInkDrawingSnapshot?,
        scheduledInkSnapshot: LeadSheetInkDrawingSnapshot?
    ) -> Bool {
        guard currentInkSnapshot != nil,
              scheduledInkSnapshot != nil else {
            return false
        }

        return LeadSheetInkAuthoringSessionPolicy.canUseScheduledSnapshot(
            currentInkSnapshot: currentInkSnapshot,
            scheduledInkSnapshot: scheduledInkSnapshot
        )
    }

    static func canRenderProposal(
        _ proposal: RhythmicNotationMeasureProposal,
        requiresNaturalExactFitAfterErase: Bool,
        meter: Meter? = nil
    ) -> Bool {
        proposal.canRenderWithoutReview
            && LeadSheetRhythmicNotationFeedbackPolicy.valuesFitExactlyWithinMeter(proposal.values, meter: meter)
            && (!requiresNaturalExactFitAfterErase || proposal.isNaturalExactFit)
    }
}

enum LeadSheetRhythmicNotationLiveDecisionPolicy {
    enum Route: Equatable {
        case commit(proposal: RhythmicNotationMeasureProposal)
        case readyToRender(proposal: RhythmicNotationMeasureProposal)
        case preserveInk(showsUnreadFeedback: Bool)
    }

    static func route(
        for decision: RhythmRecognitionDecision,
        requiresNaturalExactFitAfterErase: Bool,
        allowsCommit: Bool = false,
        meter: Meter? = nil
    ) -> Route {
        switch decision {
        case .commit(let proposal, _)
            where LeadSheetRhythmicNotationAdvisoryPolicy.canRenderProposal(
                proposal,
                requiresNaturalExactFitAfterErase: requiresNaturalExactFitAfterErase,
                meter: meter
            ):
            guard allowsCommit else {
                return .readyToRender(proposal: proposal)
            }
            return .commit(proposal: proposal)
        case .commit, .keepWriting, .needsReview:
            return .preserveInk(
                showsUnreadFeedback: LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(
                    for: decision
                )
            )
        }
    }
}

enum LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy {
    static let persistsLiveInkDuringAdvisory = false

    static func shouldAnalyzeStableInk(
        interactionMode: EditorCanvasMode,
        selectedMeasureID: UUID?,
        targetMeasureID: UUID,
        currentInkSnapshot: LeadSheetInkDrawingSnapshot?,
        scheduledInkSnapshot: LeadSheetInkDrawingSnapshot?
    ) -> Bool {
        interactionMode.allowsDirectRhythmicNotationInk
            && selectedMeasureID == targetMeasureID
            && LeadSheetRhythmicNotationAdvisoryPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: currentInkSnapshot,
                scheduledInkSnapshot: scheduledInkSnapshot
            )
    }

    static func shouldCommitFromAdvisoryRoute(
        _ route: LeadSheetRhythmicNotationLiveDecisionPolicy.Route
    ) -> Bool {
        false
    }
}

private struct LeadSheetRhythmicNotationAnalysisRequest {
    var id: UUID
    var measureID: UUID
    var drawingData: Data
    var measure: Measure
    var defaultMeter: Meter
    var measureLayout: LeadSheetMeasureLayout
}

private struct LeadSheetRhythmicNotationAnalysisResult {
    var request: LeadSheetRhythmicNotationAnalysisRequest
    var decision: RhythmRecognitionDecision?
    var durationMilliseconds: Double
}

private struct LeadSheetCachedRhythmicNotationAnalysis {
    var measureID: UUID
    var inkRevision: UInt64
    var drawingData: Data
    var decision: RhythmRecognitionDecision
}

private final class LeadSheetRhythmicNotationAnalysisSession {
    private let queue = DispatchQueue(
        label: "com.ichart.rhythmic-notation-analysis",
        qos: .userInitiated
    )
    private let operationLock = NSLock()
    private var activeOperationID: UUID?

    var hasPendingWork: Bool {
        operationLock.lock()
        defer { operationLock.unlock() }
        return activeOperationID != nil
    }

    func start(
        request: LeadSheetRhythmicNotationAnalysisRequest,
        completion: @escaping (LeadSheetRhythmicNotationAnalysisResult) -> Void
    ) {
        let operationID = beginOperation()
        queue.async { [weak self] in
            guard let self,
                  self.isActive(operationID) else {
                return
            }
            let startedAt = ProcessInfo.processInfo.systemUptime
            let decision = try? LeadSheetRhythmicNotationFinalization.recognitionDecision(
                drawingData: request.drawingData,
                measure: request.measure,
                defaultMeter: request.defaultMeter,
                measureLayout: request.measureLayout
            )
            let result = LeadSheetRhythmicNotationAnalysisResult(
                request: request,
                decision: decision,
                durationMilliseconds: (ProcessInfo.processInfo.systemUptime - startedAt) * 1_000
            )
            guard self.isActive(operationID) else {
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard self?.finishOperation(operationID) == true else {
                    return
                }
                completion(result)
            }
        }
    }

    func cancelPendingWork() {
        operationLock.lock()
        activeOperationID = nil
        operationLock.unlock()
    }

    private func beginOperation() -> UUID {
        let operationID = UUID()
        operationLock.lock()
        activeOperationID = operationID
        operationLock.unlock()
        return operationID
    }

    private func isActive(_ operationID: UUID) -> Bool {
        operationLock.lock()
        defer { operationLock.unlock() }
        return activeOperationID == operationID
    }

    private func finishOperation(_ operationID: UUID) -> Bool {
        operationLock.lock()
        defer { operationLock.unlock() }
        guard activeOperationID == operationID else {
            return false
        }
        activeOperationID = nil
        return true
    }
}

private extension RhythmRecognitionDecision {
    var diagnosticDecisionText: String {
        switch self {
        case .commit:
            return "commit"
        case .keepWriting:
            return "keepWriting"
        case .needsReview:
            return "needsReview"
        }
    }
}

private extension LeadSheetRhythmicNotationLiveDecisionPolicy.Route {
    var isReadyToRender: Bool {
        if case .readyToRender = self {
            return true
        }

        return false
    }

    var diagnosticRouteText: String {
        switch self {
        case .commit:
            return "commit"
        case .readyToRender:
            return "readyToRender"
        case .preserveInk:
            return "preserveInk"
        }
    }
}

private extension RhythmicNotationMeasureProposalSafety {
    var diagnosticText: String {
        switch self {
        case .readyToRender:
            return "readyToRender"
        case .extendedStability:
            return "extendedStability"
        case .manualReview:
            return "manualReview"
        }
    }
}

struct LeadSheetRhythmicNotationPreviewState: Equatable {
    enum ConfirmationAction: Equatable {
        case none
        case confirmSuggestion
    }

    var measureID: UUID
    var meter: Meter
    var reason: RhythmRecognitionReason?
    var values: [RhythmValue]
    var tieOutSlotIndices: Set<Int> = []
    var confirmationAction: ConfirmationAction
    var isCertain: Bool

    var canConfirm: Bool {
        confirmationAction == .confirmSuggestion
    }
}

enum LeadSheetRhythmicNotationFeedbackPolicy {
    static func previewValues(for decision: RhythmRecognitionDecision, meter: Meter) -> [RhythmValue] {
        let values = previewValues(for: decision)
        guard valuesFitWithinMeter(values, meter: meter) else {
            return []
        }
        return values
    }

    static func previewValues(for decision: RhythmRecognitionDecision) -> [RhythmValue] {
        if decision.reason == .nonNaturalExactFit,
           let naturalValues = decision.phrase?.naturalValues,
           !naturalValues.isEmpty,
           naturalValues.contains(where: \.isDottedReferenceValue) {
            return naturalValues
        }

        if let values = decision.proposal?.values,
           !values.isEmpty {
            return values
        }

        if let values = decision.phrase?.naturalValues,
           !values.isEmpty {
            return values
        }

        return []
    }

    static func valuesFitWithinMeter(_ values: [RhythmValue], meter: Meter) -> Bool {
        guard !values.isEmpty else {
            return false
        }

        let units = values.reduce(0) { partialResult, value in
            partialResult + RhythmicNotationQuantizer.rhythmUnits(for: value, meter: meter)
        }
        return units <= RhythmicNotationQuantizer.rhythmUnits(forWholeNotes: meter.measureLengthInWholeNotes)
    }

    static func valuesFitExactlyWithinMeter(_ values: [RhythmValue], meter: Meter?) -> Bool {
        guard let meter else {
            return true
        }
        guard !values.isEmpty else {
            return false
        }

        let units = values.reduce(0) { partialResult, value in
            partialResult + RhythmicNotationQuantizer.rhythmUnits(for: value, meter: meter)
        }
        return units == RhythmicNotationQuantizer.rhythmUnits(forWholeNotes: meter.measureLengthInWholeNotes)
    }

    static func previewTieOutSlotIndices(for decision: RhythmRecognitionDecision) -> Set<Int> {
        decision.proposal?.tieOutSlotIndices ?? []
    }

    static func confirmationAction(
        for decision: RhythmRecognitionDecision,
        meter: Meter
    ) -> LeadSheetRhythmicNotationPreviewState.ConfirmationAction {
        guard hasFullPreviewSuggestion(for: decision, meter: meter) else {
            return .none
        }

        switch decision {
        case .commit:
            return .none
        case .needsReview:
            return .confirmSuggestion
        case .keepWriting(let reason, _):
            switch reason {
            case .ambiguousPhrase, .manualReview:
                return .confirmSuggestion
            case .noInk,
                 .underfilled,
                 .overflow,
                 .unsupported,
                 .nonNaturalExactFit,
                 .uncoveredStrokes:
                return .none
            }
        }
    }

    static func confirmationAction(for decision: RhythmRecognitionDecision) -> LeadSheetRhythmicNotationPreviewState.ConfirmationAction {
        guard hasFullPreviewSuggestion(for: decision) else {
            return .none
        }

        switch decision {
        case .commit:
            return .none
        case .needsReview:
            return .confirmSuggestion
        case .keepWriting(let reason, _):
            switch reason {
            case .ambiguousPhrase, .manualReview:
                return .confirmSuggestion
            case .noInk,
                 .underfilled,
                 .overflow,
                 .unsupported,
                 .nonNaturalExactFit,
                 .uncoveredStrokes:
                return .none
            }
        }
    }

    static func hasFullPreviewSuggestion(for decision: RhythmRecognitionDecision, meter: Meter) -> Bool {
        let values = previewValues(for: decision, meter: meter)
        guard !values.isEmpty,
              let phrase = decision.phrase,
              phrase.targetUnits > 0 else {
            return false
        }

        if let proposal = decision.proposal,
           proposal.values == values,
           proposal.isNaturalExactFit {
            return true
        }

        if values == phrase.naturalValues {
            return phrase.naturalUnits == phrase.targetUnits
        }

        return values.reduce(0) { partialResult, value in
            partialResult + RhythmicNotationQuantizer.rhythmUnits(for: value, meter: meter)
        } == phrase.targetUnits
    }

    static func hasFullPreviewSuggestion(for decision: RhythmRecognitionDecision) -> Bool {
        let values = previewValues(for: decision)
        guard !values.isEmpty,
              let phrase = decision.phrase,
              phrase.targetUnits > 0 else {
            return false
        }

        if let proposal = decision.proposal,
           proposal.values == values,
           proposal.isNaturalExactFit {
            return true
        }

        if values == phrase.naturalValues {
            return phrase.naturalUnits == phrase.targetUnits
        }

        return values.reduce(0) { partialResult, value in
            partialResult + RhythmicNotationQuantizer.rhythmUnits(for: value)
        } == phrase.targetUnits
    }

    static func shouldHighlightUnreadInk(for decision: RhythmRecognitionDecision) -> Bool {
        guard let phrase = decision.phrase else {
            return false
        }

        switch decision {
        case .commit:
            return false
        case .needsReview:
            guard phraseIsReadyForUnreadFeedback(phrase) else {
                return false
            }
            return true
        case .keepWriting(let reason, _):
            switch reason {
            case .noInk:
                return false
            case .underfilled:
                return phraseHasRecognizedInk(phrase)
            case .overflow,
                 .unsupported,
                 .nonNaturalExactFit,
                 .ambiguousPhrase,
                 .manualReview,
                 .uncoveredStrokes:
                return phraseIsReadyForUnreadFeedback(phrase)
            }
        }
    }

    static func feedbackMessage(for decision: RhythmRecognitionDecision) -> String? {
        guard let reason = decision.reason else {
            return nil
        }

        switch reason {
        case .noInk:
            return nil
        case .underfilled:
            guard let phrase = decision.phrase,
                  phrase.targetUnits > phrase.naturalUnits else {
                return "Measure is short"
            }
            return underfilledMessage(missingUnits: phrase.targetUnits - phrase.naturalUnits)
        case .overflow:
            return "Too many beats"
        case .unsupported, .uncoveredStrokes:
            return "Unread rhythm mark"
        case .nonNaturalExactFit:
            return "Does not fit measure"
        case .ambiguousPhrase, .manualReview:
            return "Check rhythm"
        }
    }

    static func unreadInkFrame(
        for drawing: PKDrawing,
        decision: RhythmRecognitionDecision,
        canvasFrame: CGRect,
        padding: CGFloat = 7
    ) -> CGRect? {
        guard let phrase = decision.phrase else {
            return nil
        }

        if decision.reason == .underfilled {
            guard phraseHasRecognizedInk(phrase) else {
                return nil
            }
            return unreadInkFrame(
                for: drawing,
                canvasFrame: canvasFrame,
                padding: padding
            )
        }

        guard phraseIsReadyForUnreadFeedback(phrase) else {
            return nil
        }

        if let phrase = decision.phrase,
           decision.reason == .uncoveredStrokes,
           let uncoveredFrame = unreadEvidenceFrame(
            phrase: phrase,
            strokeIndices: phrase.uncoveredStrokeIndices,
            canvasFrame: canvasFrame,
            padding: padding
           ) {
            return uncoveredFrame
        }

        if let phrase = decision.phrase,
           let unreadSymbolFrame = unreadSymbolFrame(
            phrase: phrase,
            canvasFrame: canvasFrame,
            padding: padding
           ) {
            return unreadSymbolFrame
        }

        return nil
    }

    static func staleInkFrame(
        for drawing: PKDrawing,
        decision: RhythmRecognitionDecision,
        canvasFrame: CGRect,
        padding: CGFloat = 7
    ) -> CGRect? {
        if let targetedFrame = unreadInkFrame(
            for: drawing,
            decision: decision,
            canvasFrame: canvasFrame,
            padding: padding
        ) {
            return targetedFrame
        }

        guard shouldShowStaleInkState(for: decision) else {
            return nil
        }

        return unreadInkFrame(
            for: drawing,
            canvasFrame: canvasFrame,
            padding: padding
        )
    }

    static func readyToRenderFrame(
        for drawing: PKDrawing,
        canvasFrame: CGRect,
        padding: CGFloat = 7
    ) -> CGRect? {
        unreadInkFrame(
            for: drawing,
            canvasFrame: canvasFrame,
            padding: padding
        )
    }

    static func unreadInkFrame(
        for drawing: PKDrawing,
        canvasFrame: CGRect,
        padding: CGFloat = 7
    ) -> CGRect? {
        let localBounds = drawing.strokes.reduce(into: CGRect.null) { partialResult, stroke in
            let points = Array(stroke.path).map(\.location)
            for point in points {
                partialResult = partialResult.union(CGRect(origin: point, size: .zero))
            }
        }
        guard !localBounds.isNull else {
            return nil
        }

        let paddedFrame = localBounds
            .insetBy(dx: -padding, dy: -padding)
            .offsetBy(dx: canvasFrame.minX, dy: canvasFrame.minY)
        return paddedFrame.isEmpty ? nil : paddedFrame
    }

    private static func phraseIsReadyForUnreadFeedback(_ phrase: RhythmPhraseHypothesis) -> Bool {
        phrase.targetUnits > 0 && phrase.naturalUnits >= phrase.targetUnits
    }

    private static func phraseHasRecognizedInk(_ phrase: RhythmPhraseHypothesis) -> Bool {
        phrase.naturalUnits > 0
            || !phrase.naturalValues.isEmpty
            || !phrase.symbols.isEmpty
            || !phrase.glyphEvidence.isEmpty
    }

    private static func underfilledMessage(missingUnits: Int) -> String {
        guard missingUnits > 0 else {
            return "Measure is short"
        }

        if missingUnits == 1 {
            return "Needs 1 more eighth"
        }
        if missingUnits % 2 == 0 {
            let beats = missingUnits / 2
            return beats == 1 ? "Needs 1 more beat" : "Needs \(beats) more beats"
        }
        return "Measure is short"
    }

    private static func shouldShowStaleInkState(for decision: RhythmRecognitionDecision) -> Bool {
        guard let phrase = decision.phrase else {
            return false
        }

        switch decision {
        case .commit:
            return false
        case .needsReview:
            return true
        case .keepWriting(let reason, _):
            switch reason {
            case .noInk:
                return false
            case .underfilled:
                return phrase.naturalUnits > 0
                    || !phrase.naturalValues.isEmpty
                    || !phrase.symbols.isEmpty
                    || !phrase.glyphEvidence.isEmpty
            case .overflow,
                 .unsupported,
                 .nonNaturalExactFit,
                 .ambiguousPhrase,
                 .manualReview,
                 .uncoveredStrokes:
                return true
            }
        }
    }

    private static func unreadEvidenceFrame(
        phrase: RhythmPhraseHypothesis,
        strokeIndices: [Int],
        canvasFrame: CGRect,
        padding: CGFloat
    ) -> CGRect? {
        guard !strokeIndices.isEmpty else {
            return nil
        }

        let indexedEvidence = Dictionary(
            uniqueKeysWithValues: phrase.glyphEvidence.flatMap { evidence in
                evidence.strokeIndices.map { strokeIndex in
                    (strokeIndex, evidence)
                }
            }
        )
        let localBounds = strokeIndices.reduce(into: CGRect.null) { partialResult, strokeIndex in
            guard let evidence = indexedEvidence[strokeIndex],
                  !evidence.bounds.isNull else {
                return
            }
            partialResult = partialResult.union(evidence.bounds)
        }
        guard !localBounds.isNull else {
            return nil
        }

        let paddedFrame = localBounds
            .insetBy(dx: -padding, dy: -padding)
            .offsetBy(dx: canvasFrame.minX, dy: canvasFrame.minY)
        return paddedFrame.isEmpty ? nil : paddedFrame
    }

    private static func unreadSymbolFrame(
        phrase: RhythmPhraseHypothesis,
        canvasFrame: CGRect,
        padding: CGFloat
    ) -> CGRect? {
        let unreadBounds = phrase.symbols.reduce(into: CGRect.null) { partialResult, symbol in
            guard symbol.selectedValue == nil,
                  !symbol.bounds.isNull,
                  !symbol.bounds.isEmpty else {
                return
            }
            partialResult = partialResult.union(symbol.bounds)
        }
        guard !unreadBounds.isNull else {
            return nil
        }

        let paddedFrame = unreadBounds
            .insetBy(dx: -padding, dy: -padding)
            .offsetBy(dx: canvasFrame.minX, dy: canvasFrame.minY)
        return paddedFrame.isEmpty ? nil : paddedFrame
    }
}

struct LeadSheetRhythmicNotationEraseRecovery {
    private(set) var measureRequiringNaturalExactFit: UUID?

    mutating func recordDrawingChange(
        selectedMeasureID: UUID?,
        inkToolMode: EditorInkToolMode
    ) -> Bool {
        guard let selectedMeasureID else {
            return false
        }

        switch inkToolMode {
        case .write:
            if measureRequiringNaturalExactFit == selectedMeasureID {
                measureRequiringNaturalExactFit = nil
            }
            return false
        case .erase:
            measureRequiringNaturalExactFit = selectedMeasureID
            return true
        }
    }

    mutating func reset() {
        measureRequiringNaturalExactFit = nil
    }

    func requiresNaturalExactFit(for measureID: UUID) -> Bool {
        measureRequiringNaturalExactFit == measureID
    }
}

enum LeadSheetLiveInkCanvasAppearancePolicy {
    static func configure(_ canvasView: PKCanvasView) {
        canvasView.overrideUserInterfaceStyle = .light
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
    }
}

final class LeadSheetCanvasUIKitView: UIView, PKCanvasViewDelegate, UIGestureRecognizerDelegate, LeadSheetDocumentInputRouting {
    func applyParentSelectionState(
        selectedMeasureID: UUID?,
        selectedNoteSelection: LeadSheetNoteSelection?,
        selectedChordID: UUID?,
        selectedCommittedBarlineMeasureID selectedCommittedBarline: CommittedBarlineSelection?,
        selectedCueTextID: UUID?,
        selectedRoadmapMarkerID: UUID?,
        selectedEndingSpanID: UUID? = nil
    ) {
        let previousSelection = renderedEditSelectionState()
        isSyncingSelectionFromSwiftUI = true
        defer {
            isSyncingSelectionFromSwiftUI = false
            if previousSelection != renderedEditSelectionState() {
                updateAnnotationPositionSelection()
            }
        }

        self.selectedMeasureID = selectedMeasureID
        self.selectedNoteSelection = selectedNoteSelection
        self.selectedChordID = selectedChordID
        self.selectedCommittedBarline = selectedCommittedBarline
        self.selectedCueTextID = selectedCueTextID
        self.selectedRoadmapMarkerID = selectedRoadmapMarkerID
        self.selectedEndingSpanID = selectedEndingSpanID
    }

    var chart: Chart = .draft(title: "Preview") {
        didSet {
            // A live ink persistence write-back serializes the PKCanvasView that
            // is already on screen. Re-syncing and redrawing the full notation
            // document here adds a large main-thread bubble after every chord
            // preview/free-write save without changing a visible pixel.
            if activeChartUpdateReason?.isLiveInkPersistenceOnly == true {
                return
            }

            guard oldValue != chart else {
                return
            }
            if let receipt = consumedChordSource,
               chart.id != receipt.chart.id
                || LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
                    previousChart: receipt.chart, nextChart: chart) {
                consumedChordSource = nil
            }
            let layoutChanged = LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
                previousChart: oldValue, nextChart: chart)
            if activePaperMeasureMove != nil {
                cancelPaperMeasureMove()
            }
            let movingChordID = activeChordMoveDrag?.chordID ?? activeChordResizeDrag?.chordID
            if let movingChordID, chart.chordEvent(id: movingChordID) == nil {
                cancelRenderedObjectGesture()
            } else if case .chord(let admittedID)? = renderedObjectMoveAdmittedDrag?.target.objectID,
                      chart.chordEvent(id: admittedID) == nil {
                cancelRenderedObjectGesture()
            }
            let resizingMeasure = activeMeasureResizeDrag ?? admittedMeasureResizeDrag
            let resizedMeasureWasRemoved = resizingMeasure.map {
                chart.id != oldValue.id || chart.measure(id: $0.measureID) == nil
            } ?? false
            // A surviving owner can still have stale captured row geometry
            // after a neighbor, meter or layout edit. Ink/timestamp echoes do
            // not change that geometry and must leave the active resize alone.
            let resizedMeasureGeometryChanged = resizingMeasure != nil && layoutChanged
            // Resize captures the chord's owner, width and page geometry at
            // contact. A surviving ID does not make that snapshot safe after a
            // layout/ownership edit. Ink and timestamp echoes stay compatible.
            let resizingChord = activeChordResizeDrag ?? admittedChordResizeDrag
            let resizedChordGeometryChanged = resizingChord != nil && layoutChanged
            let movedMarkerWasRemoved = activeRoadmapMarkerEditDrag.map {
                chart.id != oldValue.id || chart.roadmapObject(id: $0.markerID) == nil
            } ?? false
            if chart.id != oldValue.id || resizedMeasureWasRemoved
                || resizedMeasureGeometryChanged || resizedChordGeometryChanged || movedMarkerWasRemoved {
                cancelRenderedObjectGesture()
            }
            if !endingEditInteraction.isCompatible(chart: chart, pageLayout: pageLayout,
                selectedEndingID: selectedEndingSpanID) {
                cancelEndingEditDrag()
            }
            // The resident dirty page canvas outranks a delayed model echo.
            // Preserve its canonical source under the same condition as the
            // canvas sync policy, rather than adopting stale saved geometry.
            let hasDirtyResidentPageInk = activeCanvasScopeIdentity == .page
                && inkAuthoringSessionState.isDirty(.passive)
            if oldValue.id != chart.id
                || (!hasDirtyResidentPageInk
                    && (oldValue.pageHandwrittenNotationData != chart.pageHandwrittenNotationData
                        || oldValue.pageHandwrittenNotationCoordinateSpace != chart.pageHandwrittenNotationCoordinateSpace)) {
                pageInkReprojectionSource = nil
            }
            if oldValue.id != chart.id {
                resetChordContact()
                liveFreeInkGuide?.cancelPreview()
                freeInkStabilizer = FreeInkStrokeSession()
                cancelRenderedObjectGesture()
                selectedFreeInkArticulationID = nil
                currentAutomaticChordActivity = nil
                lastBootstrappedChordDraftPreviewSnapshot = nil
                chordInkEditedTargetState.reset()
                selectedEndingSpanID = nil
                chordDraftRenderCoordinator?.lastInputAt = nil
                chordDraftRenderCoordinator?.renderSessionReadyAt = nil
                resetIncrementalChordRecognition()
            }

            ChordLaneLocalBreadcrumbs.record(
                "chart_changed",
                fields: [
                    "mode": interactionMode,
                    "oldMeasureCount": oldValue.measures.count,
                    "newMeasureCount": chart.measures.count,
                    "oldChordCount": oldValue.measures.reduce(0) { $0 + $1.chordEvents.count },
                    "newChordCount": chart.measures.reduce(0) { $0 + $1.chordEvents.count }
                ]
            )
            if let selectedChordID,
               chart.chordEvent(id: selectedChordID) == nil {
                self.selectedChordID = nil
            }
            if let selectedCommittedBarline, !selectedCommittedBarline.isValid(in: chart) {
                self.selectedCommittedBarline = nil
            }
            if let selectedRoadmapMarkerID,
               chart.roadmapObject(id: selectedRoadmapMarkerID) == nil {
                updateSelectedRoadmapMarkerID(nil)
            }
            if let selectedEndingSpanID, chart.roadmapObject(id: selectedEndingSpanID)?.type.isEnding != true {
                self.selectedEndingSpanID = nil
            }
            if let selectedCueTextID,
               chart.cueText(id: selectedCueTextID) == nil {
                self.selectedCueTextID = nil
            }
            if let selectedFreeInkArticulationID,
               !chart.freeInkArticulations.contains(where: { $0.id == selectedFreeInkArticulationID }) {
                self.selectedFreeInkArticulationID = nil
            }
            if let activeCueTextMoveDrag,
               chart.cueText(id: activeCueTextMoveDrag.cueTextID) == nil {
                self.activeCueTextMoveDrag = nil
            }
            if layoutChanged {
                // An engraving edit can invalidate the deleted mark's anchor.
                if activeChartUpdateReason != .deleteFreeInkArticulation,
                   lastDeletedFreeInkArticulation != nil {
                    lastDeletedFreeInkArticulation = nil
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.lastDeletedFreeInkArticulation == nil else { return }
                        self.onFreeInkArticulationDeletionAvailabilityChanged?(false)
                    }
                }
                invalidateLayout()
            } else {
                let activeInkScopeIdentity = activeCanvasScope?.identity
                    ?? activeInkScope()?.identity
                syncPageInkCanvas()
                if LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                    previousChart: oldValue,
                    nextChart: chart,
                    activeInkScopeIdentity: activeInkScopeIdentity
                ) {
                    setNeedsDisplay()
                } else {
                    editorPerformanceMetrics.recordInkPersistenceBackingRedrawSkipped()
                }
            }
        }
    }
    var freeInkPenSettings = FreeInkPenSettings() {
        didSet {
            guard oldValue != freeInkPenSettings, interactionMode == .freeHand, inkToolMode == .write else { return }
            pageInkCanvasView.tool = freeInkPenSettings.tool
            configureFreeInkGuide()
        }
    }
    var inkToolMode: EditorInkToolMode = .write {
        didSet {
            guard oldValue != inkToolMode else {
                return
            }

            freeInkStabilizer = FreeInkStrokeSession()
            cancelAutomaticFreeInkArticulation()
            updateInteractionMode()
            scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
        }
    }
    var recognizesChordInk = true {
        didSet {
            guard oldValue != recognizesChordInk else {
                return
            }

            if !recognizesChordInk {
                automaticChordPreparationSource = nil
                chordInkRecognitionRequestState.cancelPendingRequest()
                inkSerializationSession.cancelPendingWork()
                chordInkPreparationSession.cancelPendingWork()
                chordInkRecognitionSession.cancelPendingWork()
                resetIncrementalChordRecognition()
            } else {
                scheduleFreshAutomaticChordCensusIfNeeded()
            }
            updateChordInkConfirmOverlayVisibility()
        }
    }
    var manualRenderWithPreview = ChordInkWorkflowSettings.defaultManualRenderWithPreview {
        didSet {
            guard oldValue != manualRenderWithPreview else { return }
            completedManualChordPreview = nil
            // Changing workflow requires a fresh current-source census. Its
            // own readiness deadline never fabricates a Pencil input time.
            chordDraftRenderCoordinator?.lastInputAt = nil
            chordDraftRenderCoordinator?.renderSessionReadyAt = nil
            currentAutomaticChordActivity = nil
            lastBootstrappedChordDraftPreviewSnapshot = nil
            cancelPendingInkSessionScheduledWork()
            selectedDraftBarlineID = nil
            setNeedsDisplay()
            scheduleFreshAutomaticChordCensusIfNeeded()
        }
    }
    var chordPreviewState = ChordPreviewState() {
        didSet {
            guard oldValue != chordPreviewState else {
                return
            }

            let barlineDisplayChanged = oldValue.draftBarlines != chordPreviewState.draftBarlines
            let endingDisplayChanged = oldValue.draftEndings != chordPreviewState.draftEndings
            if let selectedDraftBarlineID,
               !chordPreviewState.draftBarlines.contains(where: { $0.id == selectedDraftBarlineID }) {
                self.selectedDraftBarlineID = nil
            }
            // Draft chord text is surfaced by SwiftUI while its source ink is
            // already rendered by PKCanvasView. Structural previews are painted
            // by this backing view, so chord-only recognition updates must not
            // trigger a full-page notation redraw.
            if barlineDisplayChanged || endingDisplayChanged {
                setNeedsDisplay()
            }
        }
    }
    var selectedMeasureID: UUID? {
        didSet {
            guard oldValue != selectedMeasureID else {
                return
            }

            ChordLaneLocalBreadcrumbs.record(
                "selected_measure_changed",
                fields: [
                    "mode": interactionMode,
                    "hadOld": oldValue != nil,
                    "hasNew": selectedMeasureID != nil
                ]
            )
            if shouldFinalizeRhythmicNotation(from: oldValue, to: selectedMeasureID),
               let oldValue,
               !finalizeRhythmicNotationIfNeeded(for: oldValue) {
                restoreSelectedMeasureID(oldValue)
                return
            }

            clearRhythmicNotationUnreadInkFeedback()
            syncPageInkCanvas()
            setNeedsDisplay()
        }
    }
    var selectedNoteSelection: LeadSheetNoteSelection? {
        didSet {
            guard oldValue != selectedNoteSelection else {
                return
            }
            if selectedNoteSelection != nil, !isSyncingSelectionFromSwiftUI { selectedEndingSpanID = nil }
            setNeedsDisplay()
        }
    }
    var selectedCueTextID: UUID? {
        didSet {
            guard oldValue != selectedCueTextID else {
                return
            }
            if selectedCueTextID != nil, !isSyncingSelectionFromSwiftUI { selectedEndingSpanID = nil }
            if !isSyncingSelectionFromSwiftUI {
                onCueTextSelectionChanged?(selectedCueTextID)
                updateAnnotationPositionSelection()
            }
            setNeedsDisplay()
        }
    }
    var selectedRoadmapMarkerID: UUID? {
        didSet {
            guard oldValue != selectedRoadmapMarkerID else {
                return
            }
            if selectedRoadmapMarkerID != nil, !isSyncingSelectionFromSwiftUI { selectedEndingSpanID = nil }
            if !isSyncingSelectionFromSwiftUI { updateAnnotationPositionSelection() }
            setNeedsDisplay()
        }
    }
    var selectedEndingSpanID: UUID? {
        didSet {
            guard oldValue != selectedEndingSpanID else { return }
            cancelEndingEditDrag()
            if selectedEndingSpanID != nil, !isSyncingSelectionFromSwiftUI {
                selectedChordID = nil
                selectedCommittedBarlineMeasureID = nil
                selectedCueTextID = nil
                updateSelectedRoadmapMarkerID(nil)
                selectedNoteSelection = nil
            }
            if !isSyncingSelectionFromSwiftUI {
                onEndingSpanSelectionChanged?(selectedEndingSpanID)
                updateAnnotationPositionSelection()
            }
            setNeedsDisplay()
        }
    }
    var restrictsParentScrollToOutsideMargins: Bool = false {
        didSet {
            guard oldValue != restrictsParentScrollToOutsideMargins else {
                return
            }

            parentScrollGestureGate.updateCanvasView(self)
            setNeedsDisplay()
        }
    }
    var isInteractionSuspended = false {
        didSet {
            guard oldValue != isInteractionSuspended else { return }
            if isInteractionSuspended {
                liveFreeInkGuide?.cancelPreview()
                cancelRenderedObjectGesture()
                cancelFreeInkArticulationDrag()
                cancelAutomaticFreeInkArticulation()
                cancelEndingEditDrag()
                unlockParentScrollForChordMove()
            }
            updateInkCanvasFocus()
            refreshFreeInkArticulationDeleteButton()
            refreshAnnotationPositionHandles()
        }
    }

    private var wantsInkCanvasVisible = false
    private var wantsInkCanvasInteraction = false
    private var isInkFocusUpdatePending = false

    private var shouldOwnInkFocus: Bool {
        !isInteractionSuspended
            && interactionMode.allowsAnyInkEditing
            && pageInkCanvasView.window != nil
            && wantsInkCanvasVisible
            && wantsInkCanvasInteraction
    }

    private func setInkCanvasAvailability(isVisible: Bool? = nil, allowsInteraction: Bool? = nil) {
        if let isVisible { wantsInkCanvasVisible = isVisible }
        if let allowsInteraction { wantsInkCanvasInteraction = allowsInteraction }
        updateInkCanvasFocus()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Reject a newly suspended editor immediately without changing UIKit
        // availability inside SwiftUI's active representable update.
        !isInteractionSuspended && super.point(inside: point, with: event)
    }

    private func applyInkCanvasAvailability() {
        let allowsEditorInteraction = !isInteractionSuspended
        if isUserInteractionEnabled != allowsEditorInteraction {
            isUserInteractionEnabled = allowsEditorInteraction
        }
        let hidesInkCanvas = !wantsInkCanvasVisible
        if pageInkCanvasView.isHidden != hidesInkCanvas {
            pageInkCanvasView.isHidden = hidesInkCanvas
        }
        let allowsInkInteraction = allowsEditorInteraction && wantsInkCanvasInteraction
        if pageInkCanvasView.isUserInteractionEnabled != allowsInkInteraction {
            pageInkCanvasView.isUserInteractionEnabled = allowsInkInteraction
        }
    }

    private func updateInkCanvasFocus() {
        // PencilKit can focus an internal descendant while the canvas reports
        // isFirstResponder == false. Hiding or disabling either view can still
        // resign that descendant and synchronously query SwiftUI's responder
        // graph. Gate new input now; defer every responder-affecting setter.
        pageInkCanvasView.acceptsInkInput = !isInteractionSuspended
            && wantsInkCanvasVisible && wantsInkCanvasInteraction
        let wantsFocus = shouldOwnInkFocus
        let changesAvailability = isUserInteractionEnabled != !isInteractionSuspended
            || pageInkCanvasView.isHidden != !wantsInkCanvasVisible
            || pageInkCanvasView.isUserInteractionEnabled
                != (!isInteractionSuspended && wantsInkCanvasInteraction)
        let changesFocus = pageInkCanvasView.isFirstResponder != wantsFocus
        guard changesAvailability || changesFocus || isInkFocusUpdatePending else { return }
        pageInkCanvasView.allowsFirstResponder = false
        guard !isInkFocusUpdatePending else { return }
        isInkFocusUpdatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isInkFocusUpdatePending = false
            // Resolve current intent rather than replaying an earlier mode or
            // panel state after rapid tool changes.
            let wantsFocus = self.shouldOwnInkFocus
            self.pageInkCanvasView.allowsFirstResponder = false
            if !wantsFocus {
                self.pageInkCanvasView.endEditing(true)
            }
            self.applyInkCanvasAvailability()
            self.pageInkCanvasView.allowsFirstResponder = wantsFocus
            if wantsFocus, !self.pageInkCanvasView.isFirstResponder {
                self.pageInkCanvasView.becomeFirstResponder()
            }
        }
    }

    var interactionMode: EditorCanvasMode = .browse {
        didSet {
            guard oldValue != interactionMode else {
                return
            }

            consumedChordSource = nil
            removePenGuide()
            freeInkStabilizer = FreeInkStrokeSession()
            cancelAutomaticFreeInkArticulation()
            cancelFreeInkArticulationDrag()
            selectedFreeInkArticulationID = nil
            chordDraftRenderCoordinator?.lastInputAt = nil
            chordDraftRenderCoordinator?.renderSessionReadyAt = nil
            currentAutomaticChordActivity = nil
            lastBootstrappedChordDraftPreviewSnapshot = nil
            resetIncrementalChordRecognition()

            ChordLaneLocalBreadcrumbs.record(
                "interaction_mode_changed",
                fields: [
                    "oldMode": oldValue,
                    "newMode": interactionMode,
                    "canvasStrokes": activeCanvasStrokeCount,
                    "chordDraftCount": chordPreviewState.draftChords.count,
                    "barlineDraftCount": chordPreviewState.draftBarlines.count
                ]
            )
            let previousActiveInkScope = activeInkScope(for: oldValue)
            let nextActiveInkScope = activeInkScope(for: interactionMode)
            cancelRenderedObjectGesture()
            if LeadSheetInkCanvasSyncPolicy.shouldPersistOutgoingCanvas(
                previousActiveInkScope: previousActiveInkScope,
                nextActiveInkScope: nextActiveInkScope
            ) {
                persistActiveInkIfNeeded(activeInkScope: previousActiveInkScope)
            }

            if oldValue.allowsDirectRhythmicNotationInk && !interactionMode.allowsDirectRhythmicNotationInk {
                cancelPendingRhythmicNotationAdvisoryWork()
                clearRhythmicNotationUnreadInkFeedback()
            }

            if oldValue.allowsNoteSelectionInk && !interactionMode.allowsNoteSelectionInk {
                clearNoteSelectionInk()
            }

            if interactionMode != .browse {
                activeRoadmapMarkerEditDrag = nil
                cancelEndingEditDrag()
                selectedEndingSpanID = nil
            }

            if !interactionMode.allowsCueTextEditing {
                activeCueTextMoveDrag = nil
            }

            if oldValue.allowsChordObjectEditing && !interactionMode.allowsChordObjectEditing {
                selectedChordID = nil
                activeChordMoveDrag = nil
                activeChordResizeDrag = nil
                unlockParentScrollForChordMove()
            }

            updateInteractionMode()
            if LeadSheetCanvasLayoutInvalidationPolicy.requiresLayoutRefresh(
                previousMode: oldValue,
                nextMode: interactionMode
            ) {
                invalidateLayout()
            } else {
                syncPageInkCanvas()
                setNeedsDisplay()
            }
        }
    }
    var onMeasureSelectionChanged: ((UUID?) -> Void)?
    var onChartChanged: ((Chart) -> Void)?
    var onTimeSignatureTargetRequested: ((UUID) -> Void)?
    var onChordInkRecognitionProposal: ((UUID, ChordInkRecognitionResult, Data, Double?, ChordInkRecognitionTiming, ChordInkRecognitionFlow) -> Void)?
    var onChordInkBatchRecognitionProposal: (([ChordInkRecognitionProposalPayload], ChordInkRecognitionFlow) -> Void)?
    var onChordInkDraftPreviewChanged: (([ChordInkRecognitionProposalPayload]) -> Void)?
    var onChordInkAutomaticActivityChanged: ((ChordInkAutomaticActivity) -> Void)?
    private(set) var currentAutomaticChordActivity: ChordInkAutomaticActivity?
    weak var chordDraftRenderCoordinator: ChordInkDraftRenderCoordinator?
    var onChordInkDraftBarlinesChanged: (([DraftBarline]) -> Void)?
    var onChordInkDraftEndingsChanged: (([DraftEnding]) -> Void)?
    var onChordInkDraftEndingSelected: ((UUID) -> Void)?
    var onManualChordPreviewReady: (() -> Void)?
    var onChordCorrectionRequested: ((UUID) -> Void)?
    var onNoteSelectionChanged: ((LeadSheetNoteSelection?) -> Void)?
    var onChordSelectionChanged: ((UUID?) -> Void)?
    var onCommittedChordBarlineSelectionChanged: ((CommittedBarlineSelection?) -> Void)?
    var onCueTextSelectionChanged: ((UUID?) -> Void)?
    var onRoadmapMarkerSelectionChanged: ((UUID?) -> Void)?
    var onMeasureSelectedFromCanvas: ((UUID) -> Void)?
    var onCueTextPlacementRequested: ((UUID, Double) -> Void)?
    var onChordSelectedFromCanvas: ((UUID) -> Void)?
    var onCueTextSelectedFromCanvas: ((UUID) -> Void)?
    var onCueTextEditRequested: ((UUID) -> Void)?
    var onRoadmapMarkerSelectedFromCanvas: ((UUID) -> Void)?
    var onRepeatSpanSelectedFromCanvas: ((UUID) -> Void)?
    var onEndingSpanSelectedFromCanvas: ((UUID) -> Void)?
    var onEndingSpanEditRequested: ((UUID) -> Void)?
    var onEndingSpanSelectionChanged: ((UUID?) -> Void)?
    var onTimeSignatureSelectedFromCanvas: ((UUID) -> Void)?
    var onHeaderAuthoringRequested: (() -> Void)?
    var onRhythmicNotationPreviewChanged: ((LeadSheetRhythmicNotationPreviewState?) -> Void)?
    var onRhythmicNotationDiagnostic: ((RhythmRecognitionDiagnosticEvent) -> Void)?
    var onFreeInkArticulationWillSave: (() -> Void)?
    var onFreeInkArticulationDeletionAvailabilityChanged: ((Bool) -> Void)?
    private(set) var selectedFreeInkArticulationID: UUID? {
        didSet {
            guard oldValue != selectedFreeInkArticulationID else { return }
            refreshFreeInkArticulationDeleteButton()
            setNeedsDisplay()
        }
    }
    private var lastDeletedFreeInkArticulation: (chartID: UUID, mark: FreeInkArticulation, index: Int)?
    private let freeInkArticulationDeleteButton = PencilOnlyUIButton(type: .system)
    private let inputEnvironment: LeadSheetLiveInkInputPolicy.RuntimeEnvironment

    private struct FreeInkArticulationDrag {
        let chartID: UUID
        let mark: FreeInkArticulation
        let target: FreeInkArticulationPlacement.Target
        let startPoint: CGPoint
        let pageInkBounds: [CGRect]
        var measureInkBounds: [UUID: [CGRect]] = [:]
        var translation = CGPoint.zero
        var attachment: FreeInkArticulationPlacement.AttachmentMatch?

        var center: CGPoint {
            CGPoint(x: target.center.x + translation.x, y: target.center.y + translation.y)
        }
    }
    private var freeInkArticulationDrag: FreeInkArticulationDrag?
    private let freeInkArticulationDragOverlay = CALayer()
    private let freeInkArticulationDragGlyph = CALayer()
    private let freeInkArticulationDragGuide = CAShapeLayer()
    private let freeInkArticulationDragAnchor = CAShapeLayer()
    private let cueTextMoveOverlay = CALayer()
    private let cueTextMoveGlyph = CALayer()
    private let cueTextMoveSelection = CAShapeLayer()
    private let cueTextMoveGuide = CAShapeLayer()
    private let cueTextMoveAnchor = CAShapeLayer()
    private var cueTextMoveOverlayCueID: UUID?
    private var cueTextMoveRasterLayout: LeadSheetCueTextLayout?
    private var renderedObjectMoveTouchStart: CGPoint?
    private var renderedObjectMoveAdmittedDrag: RenderedEditDragState?
    private var admittedChordResizeDrag: ActiveChordResizeDrag?
    private var admittedMeasureResizeDrag: ActiveMeasureResizeDrag?
    private var measureResizeTouchStart: CGPoint?
    private var legacyPaperMeasureResizeRows: (
        rows: [[UUID: ClosedRange<Double>]], trailingInsetsByRow: [Int: Double]
    )?
    private var admittedCueTextMoveDrag: ActiveCueTextMoveDrag?
    private var admittedCueTextPressDrag: ActiveCueTextMoveDrag?
    private var cueTextPressIsActive = false
    private var cueTextAccessibilityViews: [LeadSheetCueTextAccessibilityView] = []
    private var renderedObjectMoveStartsOnFreeInkArticulation = false
    private var renderedEditTapIntent = RenderedEditTapIntent()
    var chordMovePreviewFrame: CGRect? { activeChordMoveDrag?.currentFrame }

    private struct FreeInkArticulationInput {
        let chartID: UUID
        let coordinateSpace: PersistentInkCoordinateSpace
        let firstNewStrokeIndex: Int
    }
    private var freeInkArticulationInput: FreeInkArticulationInput?
    private var automaticFreeInkArticulationTask: Task<Void, Never>?

    private var pageLayout: LeadSheetPageLayout?
    // Opt-in evaluation follows the ink revision from the drawing-change
    // callback, before debounce. A delayed result cannot attach to a later run.
    private var chordInkEvaluationSourceContext: (requestID: UUID, context: PersonalInkEvaluationContext)?
    // Saved page/header ink stays in noninteractive PencilKit surfaces while
    // another tool owns the authoring canvas. This keeps vector ink resident
    // across Browse/Chord/Edit transitions instead of synchronously flattening
    // it into a new UIImage during UIView.draw(_:).
    private let savedHeaderInkCanvasView = PKCanvasView()
    private let savedPageInkCanvasView = PKCanvasView()
    private let pageInkCanvasView = LeadSheetScopedInkCanvasView()
    private var liveFreeInkGuide: FreeInkLiveGuide?
    private var freeInkStabilizer = FreeInkStrokeSession()
    private var pencilKitToolActive = false
    private var chordContactBaseline: (count: Int, revision: UInt64, observedContact: Bool)?
    private var deferredChordReceipt: ConsumedChordSource?
    private var pendingChordDelivery: Task<Void, Never>?
    private var isUsingInkTool: Bool {
        pencilKitToolActive || chordContactBaseline != nil || pageInkCanvasView.chordContact.isDown
    }
    private let chordInkConfirmOverlayView = LeadSheetChordInkConfirmOverlayView()
    private let renderedEditHitOverlayView = RenderedEditHitOverlayView()
    private let parentScrollGestureGate = LeadSheetParentScrollGestureGate()
    private let chordInkRecognizer: any ChordInkRecognizing
    /// Shared by both chart styles; tests supply a fake instead of sending ink.
    var chordInkOnlineRecognizer: (any OnlineChordInkRecognizing)? = IChartOnlineChordRecognition.recognizer {
        didSet {
            // Mode setup can initialize the lazy session before a dependency is
            // supplied. Changing readers must not retain that old provider or
            // let its in-flight answer publish into the replacement session.
            chordInkRecognitionSession.cancelPendingWork()
            chordInkRecognitionSession = makeChordInkRecognitionSession()
        }
    }
    private let chordInkAutomaticFallbackRecognizers: [any ChordInkAutomaticFallbackRecognizing]
    private var chordInkRecognitionOptions: ChordInkRecognitionOptions {
        var options = ChordInkRecognitionOptions.live
        #if DEBUG && targetEnvironment(simulator)
        let processInfo = ProcessInfo.processInfo
        if processInfo.arguments.contains("-iChartSymbolLedgerDiagnostics")
            || processInfo.environment["ICHART_SYMBOL_LEDGER_DIAGNOSTICS"] == "1" {
            options.includesSymbolLedgerDiagnostics = true
        }
        #endif

        return options
    }
    private let chordInkRecognitionQueue = DispatchQueue(
        label: "com.ichart.chord-ink-recognition",
        qos: .userInitiated
    )
    private let inkSerializationQueue = DispatchQueue(
        label: "com.ichart.ink-serialization",
        qos: .userInitiated
    )
    private let savedInkPreparationQueue = DispatchQueue(
        label: "com.ichart.saved-ink-preparation",
        qos: .userInitiated
    )
    private let inkErasePreparationQueue = DispatchQueue(
        label: "com.ichart.ink-erase-preparation",
        qos: .userInitiated
    )
    private let chordInkPreparationQueue = DispatchQueue(
        label: "com.ichart.chord-ink-preparation",
        qos: .userInitiated
    )
    private lazy var chordInkRecognitionSession = makeChordInkRecognitionSession()
    private func makeChordInkRecognitionSession() -> ChordInkRecognitionSession {
        ChordInkRecognitionSession(
            queue: chordInkRecognitionQueue,
            recognizer: chordInkRecognizer,
            onlineRecognizer: chordInkOnlineRecognizer,
            personalProfile: HandwritingPersonalizationProductPolicy.isAvailable ? .shared : nil,
            allowsPersonalInk: HandwritingPersonalizationProductPolicy.isAvailable,
            automaticFallbackRecognizers: chordInkAutomaticFallbackRecognizers
        )
    }
    private lazy var inkSerializationSession = LeadSheetInkSerializationSession(
        queue: inkSerializationQueue
    )
    private lazy var savedHeaderInkPreparationSession = LeadSheetSavedInkPreparationSession(
        queue: savedInkPreparationQueue
    )
    private lazy var savedPageInkPreparationSession = LeadSheetSavedInkPreparationSession(
        queue: savedInkPreparationQueue
    )
    private lazy var activeInkErasePreparationSession = LeadSheetActiveInkErasePreparationSession(
        queue: inkErasePreparationQueue
    )
    private lazy var chordInkPreparationSession = ChordInkRecognitionPreparationSession(
        queue: chordInkPreparationQueue
    )
    #if DEBUG
    var chordInkPreparationTestHook: ((ChordInkRecognitionPreparationResult) -> Void)? {
        get { chordInkPreparationSession.beforeCompletionForTesting }
        set { chordInkPreparationSession.beforeCompletionForTesting = newValue }
    }
    var chordInkPreparationDebugState: [String: String] {
        var result: [String: String] = [:]
        result["sourceRevision"] = String(inkDrawingRevision)
        result["censusRevision"] = incrementalChordCensusRevision.map { String($0) } ?? "nil"
        result["currentCensus"] = String(hasCurrentAutomaticChordCensus)
        result["prefixCount"] = unchangedAutomaticChordPrefixCount.map { String($0) } ?? "nil"
        result["contextMatches"] = String(automaticChordCensusContextMatches)
        result["preparationInFlight"] = String(automaticChordPreparationSource != nil)
        result["usingPencil"] = String(isUsingInkTool)
        result["deferredGeometry"] = String(hasDeferredActiveInkGeometrySync)
        result["strokeCount"] = String(pageInkCanvasView.drawing.strokes.count)
        result["sourceFrame"] = String(describing: activeInkScope()?.frame)
        let maturityDeadline: Date? = chordDraftRenderCoordinator?.structuralMaturity.nextDeadline
        result["maturityNext"] = maturityDeadline.map { String($0.timeIntervalSinceNow) } ?? "nil"
        let input: Date? = chordDraftRenderCoordinator?.lastInputAt
        result["inputAge"] = input.map { String(-$0.timeIntervalSinceNow) } ?? "nil"
        let lastFeedback = chordDraftRenderCoordinator?.lastAutomaticAttempt?.feedback
        result["globalFeedback"] = lastFeedback?.globalReason?.rawValue ?? "nil"
        result["draftFeedback"] = String(describing: lastFeedback?.reasonsByDraftID.mapValues { $0.rawValue })
        result["drafts"] = String(describing: chordPreviewState.draftChords.map { draft in
            (draft.previewText ?? "nil") + ":" + String(describing: draft.targetLifecycle?.stage)
        })
        result["barlines"] = String(describing: chordPreviewState.draftBarlines.map { barline in
            "\(barline.fraction):\(barline.kind):\(barline.isRenderable):\(barline.ownedSourceStrokeIndices.sorted())"
        })
        return result
    }

    #endif
    private var chordInkEditedTargetState = ChordInkEditedTargetSessionState()
    private var incrementalChordDraftState = ChordInkIncrementalDraftState()
    private var incrementalChordCensusRevision: UInt64?
    private var incrementalChordCensusDrawing: PKDrawing?
    private var incrementalChordCensusScope: ChordInkEditedTargetSessionState.Scope?
    private var incrementalChordProfileRevision: UUID?
    private var incrementalChordOptions: ChordInkRecognitionOptions?
    private struct AutomaticChordPreparationSource {
        var requestID: UUID
        var revision: UInt64
        var drawing: PKDrawing
        var scope: ChordInkEditedTargetSessionState.Scope
        var options: ChordInkRecognitionOptions
        var profileRevision: UUID?
    }
    private var automaticChordPreparationSource: AutomaticChordPreparationSource?

    private var currentChordProfileRevision: UUID? {
        HandwritingPersonalizationProductPolicy.isAvailable
            ? PersonalInkProfileStore.shared.snapshot().profile.revision : nil
    }

    private var usesIncrementalChordRecognition: Bool {
        !manualRenderWithPreview && recognizesChordInk && interactionMode.allowsChordInkEditing
            && (!HandwritingPersonalizationProductPolicy.isAvailable
                || PersonalInkEvaluationStore.shared.context(chartID: chart.id) == nil)
    }

    var automaticChordInputRevision: UInt64 { inkDrawingRevision }

    private var chordRecognitionDelay: TimeInterval {
        usesIncrementalChordRecognition ? 0 : ChordInkDraftPreviewPolicy.recognitionDelay
    }
    private lazy var selectionTapRecognizer = UITapGestureRecognizer(
        target: self,
        action: #selector(handleTap(_:))
    )
    private lazy var inkSelectionTapRecognizer = UITapGestureRecognizer(
        target: self,
        action: #selector(handleTap(_:))
    )
    private lazy var measureResizePanRecognizer = UIPanGestureRecognizer(
        target: self,
        action: #selector(handleMeasureResizePan(_:))
    )
    private lazy var renderedObjectMovePanRecognizer = UIPanGestureRecognizer(
        target: self,
        action: #selector(handleRenderedObjectMovePan(_:))
    )
    private lazy var cueTextPressRecognizer = UILongPressGestureRecognizer(
        target: self,
        action: #selector(handleCueTextPressGesture(_:))
    )
    private lazy var renderedEditTapRecognizer = UITapGestureRecognizer(
        target: self,
        action: #selector(handleRenderedEditTapGesture(_:))
    )
    private lazy var chordCorrectionDoubleTapRecognizer = UITapGestureRecognizer(
        target: self,
        action: #selector(handleChordCorrectionDoubleTap(_:))
    )
    private lazy var chordInkConfirmTapRecognizer = UITapGestureRecognizer(
        target: self,
        action: #selector(handleChordInkConfirmTap(_:))
    )
    private var isSyncingInkCanvasFromModel = false
    private struct ConsumedChordSource {
        let chart: Chart
        let scopeIdentity: LeadSheetActiveInkScope.Identity
        let frame: CGRect
        let coordinateSpace: PersistentInkCoordinateSpace?
        let source: ChordInkConsumedSourceReceipt
    }
    private var consumedChordSource: ConsumedChordSource?
    private var pendingInkRenderingAcknowledgementRevision: UInt64?
    private struct ManualChordPreviewContext: Equatable {
        let revision: UInt64
        let scope: ChordInkEditedTargetSessionState.Scope
        let options: ChordInkRecognitionOptions
        let profileRevision: UUID?
    }

    private var completedManualChordPreview: ManualChordPreviewContext?
    private var inkDrawingRevision: UInt64 = 0
    // PKDrawing.strokes may materialize the complete stroke array. The delegate
    // and every programmatic drawing mutation already know the resulting count,
    // so retain it once for main-thread scheduling and empty checks.
    private var activeCanvasStrokeCount = 0
    private var inkAuthoringSessionState = LeadSheetInkAuthoringSessionState()
    private var inkSchedulingCoordinator = LeadSheetInkSchedulingCoordinator()
    private var inkSerializationCache = LeadSheetInkSerializationCache()
    private var activeInkEraseSpatialIndex: LeadSheetActiveInkEraseSpatialIndex?
    private var pendingActiveInkErasePreparationIdentity: LeadSheetActiveInkErasePreparationIdentity?
    private var rhythmicNotationEraseRecovery = LeadSheetRhythmicNotationEraseRecovery()
    private let rhythmicNotationAnalysisSession = LeadSheetRhythmicNotationAnalysisSession()
    private var cachedRhythmicNotationAnalysis: LeadSheetCachedRhythmicNotationAnalysis?
    private var activeCanvasScopeIdentity: LeadSheetActiveInkScope.Identity?
    private var activeCanvasScope: LeadSheetActiveInkScope?
    private var activeCanvasCoordinateSpace: PersistentInkCoordinateSpace?
    private struct PageInkReprojectionSource {
        let drawing: PKDrawing
        let coordinateSpace: PersistentInkCoordinateSpace
        // Preserve a saved archive verbatim when rotation has not edited ink.
        let originalDrawingData: Data?
    }
    // Reproject Free Ink from one source through geometry-only changes. Fitting
    // a wide phrase or changing nearby anchors must not progressively regroup
    // or shrink the already projected result on subsequent rotations.
    private var pageInkReprojectionSource: PageInkReprojectionSource?
    private var hasDeferredActiveInkGeometrySync = false
    private var savedHeaderInkCanvasState: LeadSheetSavedInkCanvasState?
    private var savedPageInkCanvasState: LeadSheetSavedInkCanvasState?
    private var savedHeaderInkCanvasStrokeCount = 0
    private var savedPageInkCanvasStrokeCount = 0
    private var pendingSavedHeaderInkCanvasState: LeadSheetSavedInkCanvasState?
    private var pendingSavedPageInkCanvasState: LeadSheetSavedInkCanvasState?
    private var inkPersistenceCoordinator = LeadSheetInkPersistenceCoordinator()
    private var activeChartUpdateReason: LeadSheetCanvasChartUpdateReason?
    private var lastHandledChordDraftRenderInvalidationRequestID: UUID?
    private var lastBootstrappedChordDraftPreviewSnapshot: LeadSheetInkDrawingSnapshot?
    private var lastHandledRhythmicNotationPreviewConfirmationRequestID: UUID?
    private var rhythmicNotationPreviewState: LeadSheetRhythmicNotationPreviewState? {
        didSet {
            guard oldValue != rhythmicNotationPreviewState else {
                return
            }
            onRhythmicNotationPreviewChanged?(rhythmicNotationPreviewState)
        }
    }
    private var chordInkRecognitionRequestState = LeadSheetChordInkRecognitionRequestState()
    private var activeMeasureResizeDrag: ActiveMeasureResizeDrag? {
        didSet {
            if activeMeasureResizeDrag == nil {
                clearMeasureResizeTouch()
                paperMeasureResizeSourcePositions.removeAll(keepingCapacity: true)
                measureResizePreviewLayer.removeFromSuperlayer()
            }
        }
    }
    private var paperMeasureResizeSourcePositions: [UUID: PaperMeasureLayout] = [:]
    private let measureResizePreviewLayer = CALayer()
    private let measureResizePreviewSelection = CAShapeLayer()
    private let measureResizePreviewGuides = CAShapeLayer()
    private let measureResizeLeftHandle = CALayer()
    private let measureResizeRightHandle = CALayer()
    private var activePaperMeasureMove: ActivePaperMeasureMove?
    private let measureMoveOverlay = CALayer()
    private let measureMoveDropGuide = CAShapeLayer()
    private var measureMoveOriginalPageInk: PKDrawing?
    private var measureMoveOriginalPageInkHidden = true
    private var activeChordMoveDrag: ActiveChordMoveDrag? {
        didSet {
            if activeChordMoveDrag == nil { chordMoveOverlayView.end() }
        }
    }
    private let chordMoveOverlayView = LeadSheetChordMoveOverlayView(frame: .zero)
    private var activeChordResizeDrag: ActiveChordResizeDrag? {
        didSet {
            if activeChordResizeDrag == nil {
                chordResizePreview.end()
                chordResizeGrip.removeFromSuperlayer()
                chordResizeGripImageSize = nil
            }
        }
    }
    private let chordResizePreview = LeadSheetCachedDragPreview(name: "chordResize.preview")
    private let chordResizeGrip = CALayer()
    private var chordResizeGripImageSize: CGSize?
    private let roadmapMovePreview = LeadSheetCachedDragPreview(name: "roadmapMove.preview")
    private var roadmapMovePreviewSourceFrame: CGRect?
    private let annotationMovePreview = LeadSheetCachedDragPreview(name: "annotationMove.preview")
    private var annotationMovePreviewSourceFrame: CGRect?
    private var paperMeasureMoveSourcePositions: [UUID: PaperMeasureLayout] = [:]
    private var paperMeasureMoveRequestedFraction: Double?
    #if DEBUG
    private var interactionPerformanceCounters = [
        "backing_draws": 0, "layout_builds": 0, "chart_writebacks": 0, "paper_move_model_updates": 0
    ]
    var interactionPerformanceTestSnapshot: [String: Int] { interactionPerformanceCounters }
    func resetInteractionPerformanceTestCounters() {
        for key in interactionPerformanceCounters.keys { interactionPerformanceCounters[key] = 0 }
    }
    #endif
    private var activeRoadmapMarkerEditDrag: ActiveRoadmapMarkerEditDrag? {
        didSet {
            if activeRoadmapMarkerEditDrag == nil {
                roadmapMovePreview.end()
                roadmapMovePreviewSourceFrame = nil
            }
            updateAnnotationPositionHandleFrames()
        }
    }
    private var activeCueTextMoveDrag: ActiveCueTextMoveDrag? {
        didSet {
            if activeCueTextMoveDrag == nil { endCueTextMoveOverlay() }
            updateAnnotationPositionHandleFrames()
        }
    }
    private var activeAnnotationPositionDrag: LeadSheetAnnotationPositionDrag?
    private var annotationPositionDragY: CGFloat = 0
    private var annotationPositionHandleID: RenderedEditObjectID?
    private var annotationPositionHandlePlacements: [LeadSheetAnnotationPositionEditOverlay.Handle] = []
    private var displayedAnnotationPositionHandles: [LeadSheetAnnotationPositionEditOverlay.Handle] = []
    private var annotationPositionHandleViews: [LeadSheetAnnotationPositionHandleView] = []
    private var endingEditInteraction = LeadSheetEndingEditInteraction()
    private var parentScrollLockCoordinator = LeadSheetParentScrollLockCoordinator()
    private var isSyncingSelectionFromSwiftUI = false
    var selectedChordID: UUID? {
        didSet {
            guard oldValue != selectedChordID else {
                return
            }
            if selectedChordID != nil, !isSyncingSelectionFromSwiftUI { selectedEndingSpanID = nil }

            if !isSyncingSelectionFromSwiftUI {
                onChordSelectionChanged?(selectedChordID)
            }
            setNeedsDisplay()
        }
    }
    private var selectedDraftBarlineID: UUID?
    private var revealedDraftEndingBlockerFocusID: UUID?
    private(set) var focusedDraftEndingBlocker: DraftBarline? {
        didSet {
            if oldValue != focusedDraftEndingBlocker { setNeedsDisplay() }
        }
    }
    var cueTextPlacementPreview: EditorCueTextPlacementPreview? {
        didSet {
            if oldValue != cueTextPlacementPreview { setNeedsDisplay() }
        }
    }
    var selectedCommittedBarlineMeasureID: UUID? {
        get { selectedCommittedBarline?.measureID }
        set { selectedCommittedBarline = newValue.map { CommittedBarlineSelection(measureID: $0) } }
    }
    var selectedCommittedBarline: CommittedBarlineSelection? {
        didSet {
            guard oldValue != selectedCommittedBarline else {
                return
            }
            if selectedCommittedBarlineMeasureID != nil, !isSyncingSelectionFromSwiftUI { selectedEndingSpanID = nil }

            if !isSyncingSelectionFromSwiftUI {
                onCommittedChordBarlineSelectionChanged?(selectedCommittedBarline)
                updateAnnotationPositionSelection()
            }
            setNeedsDisplay()
        }
    }
    private var isRestoringSelection = false
    private var isApplyingTapSelection = false
    private var performanceLayoutTraceCount = 0
    private var performanceDrawTraceCount = 0
    private var lastDocumentDisplayZoomScale: CGFloat?
    private var lastDocumentRasterScale: CGFloat?
    private var activePerformanceTraceDrawIndex: Int?
    private var editorPerformanceMetrics = LeadSheetEditorPerformanceMetrics()
    private var lastLayoutBoundsSize: CGSize?
    private var notationRenderer: LeadSheetNotationRenderer {
        LeadSheetNotationRenderer(chart: chart)
    }

    override init(frame: CGRect) {
        inputEnvironment = .current
        chordInkRecognizer = ChordInkMaximumTrustRecognizer()
        chordInkAutomaticFallbackRecognizers = ChordInkAutomaticFallbackProviders.live
        super.init(frame: frame)
        commonInit()
    }

    init(frame: CGRect, chordInkRecognizer: any ChordInkRecognizing,
        automaticFallbackRecognizers: [any ChordInkAutomaticFallbackRecognizing] = [],
        inputEnvironment: LeadSheetLiveInkInputPolicy.RuntimeEnvironment = .current) {
        self.inputEnvironment = inputEnvironment
        self.chordInkRecognizer = chordInkRecognizer
        self.chordInkAutomaticFallbackRecognizers = automaticFallbackRecognizers
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        inputEnvironment = .current
        chordInkRecognizer = ChordInkMaximumTrustRecognizer()
        chordInkAutomaticFallbackRecognizers = ChordInkAutomaticFallbackProviders.live
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        updateParentScrollGestureGate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            cancelRenderedObjectGesture()
            cancelFreeInkArticulationDrag()
            cancelAutomaticFreeInkArticulation()
            cancelEndingEditDrag()
            persistDirtyActiveInkIfNeeded()
            editorPerformanceMetrics.flush(reason: "removed_from_window")
            inkPersistenceCoordinator.flushMetrics(reason: "removed_from_window")
        }
        updateInkCanvasFocus()
        updateParentScrollGestureGate()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        chordInkConfirmOverlayView.frame = bounds
        renderedEditHitOverlayView.frame = bounds
        let requiresLayoutRefresh = LeadSheetCanvasBoundsLayoutPolicy.requiresLayoutRefresh(
            previousSize: lastLayoutBoundsSize,
            currentSize: bounds.size,
            hasLayout: pageLayout != nil
        )
        if requiresLayoutRefresh {
            cancelRenderedObjectGesture()
            cancelEndingEditDrag()
            let viewportState = captureParentViewportAnchor()
            lastLayoutBoundsSize = bounds.size
            invalidateLayout()
            restoreParentViewport(viewportState)
        }
        refreshFreeInkArticulationDeleteButton()
        updateParentScrollGestureGate()
    }

    func updateDocumentDisplayScale(for zoomScale: CGFloat) {
        guard zoomScale.isFinite, zoomScale > 0 else { return }
        let screenScale = window?.screen.scale ?? UIScreen.main.scale
        let displayScale = Self.boundedDocumentRasterScale(
            logicalSize: bounds.size, screenScale: screenScale, zoomScale: zoomScale)
        let displayViews: [UIView] = [self, chordInkConfirmOverlayView, renderedEditHitOverlayView]
        let rasterTargetChanged = lastDocumentRasterScale != displayScale
        let requiresScaleCorrection = displayViews.contains {
            abs($0.contentScaleFactor - displayScale) > 0.001
        }
        guard lastDocumentDisplayZoomScale != zoomScale
                || rasterTargetChanged || requiresScaleCorrection else { return }
        lastDocumentDisplayZoomScale = zoomScale
        lastDocumentRasterScale = displayScale
        // Native viewport zoom changes display magnification only. Refresh the
        // raster resolution and screen-sized controls without touching bounds,
        // notation layout, PencilKit drawing geometry or persistence metadata.
        for view in displayViews {
            if view.contentScaleFactor != displayScale,
               rasterTargetChanged || view.contentScaleFactor > displayScale
                || abs(view.contentScaleFactor - displayScale) > 0.001 {
                view.contentScaleFactor = displayScale
            }
            view.setNeedsDisplay()
        }
        refreshFreeInkArticulationDeleteButton()
        if let drag = freeInkArticulationDrag {
            prepareFreeInkArticulationDragOverlay(for: drag)
        }
        refreshAnnotationPositionHandles()
    }

    static func boundedDocumentRasterScale(
        logicalSize: CGSize,
        screenScale: CGFloat,
        zoomScale: CGFloat
    ) -> CGFloat {
        let resolvedScreenScale = screenScale.isFinite && screenScale > 0 ? screenScale : 1
        let resolvedZoomScale = zoomScale.isFinite && zoomScale > 0 ? zoomScale : 1
        let requestedScale = min(8, resolvedScreenScale * resolvedZoomScale)
        guard logicalSize.width.isFinite, logicalSize.height.isFinite,
              logicalSize.width > 0, logicalSize.height > 0 else {
            return max(CGFloat.leastNormalMagnitude, requestedScale)
        }

        // Limit the full canvas backing store to 16 megapixels (about 64 MiB
        // for RGBA), independently of how many logical paper pages it holds.
        // Separate square roots avoid overflowing width * height for a very
        // large finite document. Long documents may rasterize below 1x; their
        // logical geometry and vector PencilKit ink remain unchanged.
        let pixelBudget: CGFloat = 16 * 1_024 * 1_024
        let memoryLimitedScale = sqrt(pixelBudget) / sqrt(logicalSize.width) / sqrt(logicalSize.height)
        return max(CGFloat.leastNormalMagnitude, min(requestedScale, memoryLimitedScale))
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(),
              let pageLayout else {
            return
        }
        #if DEBUG
        interactionPerformanceCounters["backing_draws", default: 0] += 1
        #endif

        let drawStartedAt = ProcessInfo.processInfo.systemUptime
        let drawIndex = nextPerformanceDrawTraceIndex()
        let drawSpan = drawIndex.map { index in
            IChartPerformanceTrace.start(
                "editor.canvas.draw",
                metadata: canvasPerformanceTraceMetadata(
                    extra: [
                        "drawIndex": "\(index)",
                        "rect": "\(Int(rect.width))x\(Int(rect.height))",
                        "systems": "\(pageLayout.systems.count)"
                    ]
                )
            )
        }
        let firstDrawSpan = drawIndex == 1
            ? IChartPerformanceTrace.start(
                "editor.canvas.firstDraw",
                metadata: canvasPerformanceTraceMetadata(
                    extra: [
                        "rect": "\(Int(rect.width))x\(Int(rect.height))",
                        "systems": "\(pageLayout.systems.count)"
                    ]
                )
            )
            : nil
        activePerformanceTraceDrawIndex = drawIndex
        defer {
            if let firstDrawSpan {
                IChartPerformanceTrace.end(firstDrawSpan)
            }
            if let drawSpan {
                IChartPerformanceTrace.end(drawSpan)
            }
            let durationMilliseconds =
                (ProcessInfo.processInfo.systemUptime - drawStartedAt) * 1_000
            if drawSpan == nil,
               durationMilliseconds >= 8 {
                IChartPerformanceTrace.record(
                    "editor.canvas.slow_draw",
                    durationMilliseconds: durationMilliseconds,
                    metadata: canvasPerformanceTraceMetadata(
                        extra: [
                            "rect": "\(Int(rect.width))x\(Int(rect.height))",
                            "systems": "\(pageLayout.systems.count)",
                            "inkStrokes": "\(activeCanvasStrokeCount)",
                            "draftChords": "\(chordPreviewState.draftChords.count)",
                            "draftBarlines": "\(chordPreviewState.draftBarlines.count)"
                        ]
                    )
                )
            }
            activePerformanceTraceDrawIndex = nil
        }

        let renderer = notationRenderer
        context.clear(rect)
        for paperFrame in pageLayout.paperFrames {
            renderer.drawPaper(paperFrame, in: context)
        }
        if restrictsParentScrollToOutsideMargins {
            drawPageScrollDragAreas(pageLayout)
        }
        renderer.drawHeader(pageLayout.header)

        if interactionMode.allowsChordInkEditing {
            drawChordWritingLanes(pageLayout)
        }

        let savedRhythmicInk = LeadSheetSavedRhythmicInkIndex.entries(
            in: chart.systems.lazy.flatMap(\.measures)
        )
        for system in pageLayout.systems {
            drawSystem(
                system,
                paperFrame: pageLayout.paperFrame(for: system),
                using: renderer,
                savedRhythmicInk: savedRhythmicInk
            )
        }

        for page in pageLayout.pages where page.frame.intersects(rect) {
            renderer.drawFreeInkArticulations(for: page, pageLayout: pageLayout, in: context,
                excludingMarkID: freeInkArticulationDrag?.mark.id,
                excludingMeasureID: activePaperMeasureMove?.measureID)
        }
        if let selection = selectedFreeInkArticulationTarget() {
            let scale = max(canvasScreenPointsPerDisplayedPoint(), 0.1)
            let outline = UIBezierPath(roundedRect: selection.target.markFrame.insetBy(
                dx: -3 / scale, dy: -3 / scale), cornerRadius: 4 / scale)
            UIColor.systemBlue.setStroke()
            outline.lineWidth = 1.5 / scale
            outline.stroke()
        }

        if interactionMode == .browse, activeAnnotationPositionDrag == nil, let selectedEndingSpanID {
            LeadSheetEndingEditOverlay.draw(endingID: selectedEndingSpanID, chart: chart,
                pageLayout: pageLayout, previewChart: endingEditInteraction.previewChart,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint(),
                dragFeedback: endingEditInteraction.dragFeedback,
                projectedSegments: endingEditInteraction.projectedSegments)
        }
        drawAnnotationPositionFeedback()

        if interactionMode.allowsChordInkEditing {
            drawChordDraftPreview(pageLayout)
            drawDraftEndingBlocker(in: pageLayout)
        }

        if interactionMode.allowsChordInkEditing || interactionMode.allowsChordObjectEditing {
            drawSelectedCommittedChordBarline(in: pageLayout)
        }

        if showsSelectedMeasureResizeHandles, activePaperMeasureMove == nil, activeMeasureResizeDrag == nil {
            if let rowGroupAffordance = simpleRowGroupAffordance() {
                drawSimpleRowGroupAffordance(rowGroupAffordance)
            }
            if let preview = activeMeasureResizeDrag?.currentPreview {
                drawMeasureResizePreviewGuides(preview)
            }
            if let selectedMeasure = selectedDisplayMeasureLayout() {
                drawMeasureResizeHandles(for: selectedMeasure, using: renderer)
                if interactionMode == .browse, !selectedMeasure.isPaperWritingPlaceholder {
                    drawMeasureMoveHandle(for: selectedMeasure)
                }
            }
        }
        drawSelectedChordEditOverlay(in: pageLayout, using: renderer)
    }

    private func prepareFreeInkArticulationDragOverlay(for drag: FreeInkArticulationDrag) {
        let scale = max(canvasScreenPointsPerDisplayedPoint(), 0.1)
        let screenScale = window?.screen.scale ?? traitCollection.displayScale
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = min(8, max(1, screenScale * scale))
        let frame = drag.target.markFrame.insetBy(dx: -2, dy: -2)
        let image = UIGraphicsImageRenderer(size: frame.size, format: format).image { context in
            context.cgContext.translateBy(x: -frame.minX, y: -frame.minY)
            notationRenderer.drawFreeInkArticulation(drag.mark.kind, at: drag.target)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        freeInkArticulationDragOverlay.frame = bounds
        freeInkArticulationDragOverlay.bounds = bounds
        freeInkArticulationDragGlyph.bounds = CGRect(origin: .zero, size: frame.size)
        freeInkArticulationDragGlyph.contents = image.cgImage
        freeInkArticulationDragGlyph.contentsScale = image.scale
        let guideColor = UIColor.systemBlue.resolvedColor(with: traitCollection).cgColor
        for shape in [freeInkArticulationDragGuide, freeInkArticulationDragAnchor] {
            shape.fillColor = nil
            shape.strokeColor = guideColor
            shape.lineWidth = 1.5 / scale
            shape.contentsScale = image.scale
        }
        freeInkArticulationDragGuide.lineCap = .round
        freeInkArticulationDragGuide.lineDashPattern = [NSNumber(value: Double(4 / scale)),
                                                       NSNumber(value: Double(3 / scale))]
        let radius = 3 / scale
        let anchorBounds = CGRect(x: 0, y: 0, width: 4 * radius, height: 4 * radius)
        freeInkArticulationDragAnchor.bounds = anchorBounds
        freeInkArticulationDragAnchor.path = CGPath(ellipseIn: anchorBounds.insetBy(dx: radius, dy: radius),
            transform: nil)
        updateFreeInkArticulationDragOverlay(for: drag)
        if freeInkArticulationDragOverlay.superlayer == nil {
            layer.addSublayer(freeInkArticulationDragOverlay)
        }
        CATransaction.commit()
    }

    private func updateFreeInkArticulationDragOverlay(for drag: FreeInkArticulationDrag) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        freeInkArticulationDragGlyph.position = drag.center
        let anchor = drag.attachment?.guidePoint
        freeInkArticulationDragGuide.isHidden = anchor == nil
        freeInkArticulationDragAnchor.isHidden = anchor == nil
        guard let anchor else { return }
        let center = drag.center
        let segment = CGRect(x: min(center.x, anchor.x), y: min(center.y, anchor.y),
            width: abs(center.x - anchor.x), height: abs(center.y - anchor.y))
        let padding = freeInkArticulationDragGuide.lineWidth
        let frame = segment.insetBy(dx: -padding, dy: -padding)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: center.x - frame.minX, y: center.y - frame.minY))
        path.addLine(to: CGPoint(x: anchor.x - frame.minX, y: anchor.y - frame.minY))
        freeInkArticulationDragGuide.frame = frame
        freeInkArticulationDragGuide.path = path
        freeInkArticulationDragAnchor.position = anchor
    }

    private func updateCueTextMoveOverlay(_ preview: LeadSheetCueTextLayout, attachmentGuide: CGPoint?) {
        let scale = max(canvasScreenPointsPerDisplayedPoint(), 0.1)
        var rasterLayout = preview
        rasterLayout.frame.origin = .zero
        rasterLayout.hitFrame = .zero
        rasterLayout.beatFraction = nil
        rasterLayout.verticalOffset = 0
        rasterLayout.verticalOffsetFromDefault = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if cueTextMoveOverlayCueID != preview.id || cueTextMoveRasterLayout != rasterLayout {
            let format = UIGraphicsImageRendererFormat()
            format.opaque = false
            format.scale = min(8, max(1, (window?.screen.scale ?? traitCollection.displayScale) * scale))
            let imageFrame = rasterLayout.frame.insetBy(dx: -2, dy: -2)
            let image = UIGraphicsImageRenderer(size: imageFrame.size, format: format).image { context in
                context.cgContext.translateBy(x: -imageFrame.minX, y: -imageFrame.minY)
                notationRenderer.drawCueText(rasterLayout)
            }
            cueTextMoveGlyph.bounds = CGRect(origin: .zero, size: imageFrame.size)
            cueTextMoveGlyph.contents = image.cgImage
            cueTextMoveGlyph.contentsScale = image.scale
            cueTextMoveRasterLayout = rasterLayout
        }
        cueTextMoveOverlayCueID = preview.id
        cueTextMoveOverlay.frame = bounds
        cueTextMoveOverlay.bounds = bounds
        cueTextMoveGlyph.position = CGPoint(x: preview.frame.midX, y: preview.frame.midY)
        let color = UIColor.systemBlue.resolvedColor(with: traitCollection).cgColor
        cueTextMoveSelection.isHidden = selectedCueTextID != preview.id
        cueTextMoveSelection.frame = LeadSheetCueTextEditOverlayGeometry.editFrame(for: preview)
        cueTextMoveSelection.path = UIBezierPath(roundedRect: cueTextMoveSelection.bounds,
            cornerRadius: 7).cgPath
        cueTextMoveSelection.fillColor = UIColor(red: 0.91, green: 0.96, blue: 1, alpha: 0.5).cgColor
        cueTextMoveSelection.strokeColor = UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.78).cgColor
        cueTextMoveSelection.lineWidth = 1.2
        cueTextMoveGuide.isHidden = attachmentGuide == nil
        cueTextMoveAnchor.isHidden = attachmentGuide == nil
        if let anchor = attachmentGuide {
            let origin = CGPoint(x: min(max(anchor.x, preview.frame.minX), preview.frame.maxX),
                y: anchor.y < preview.frame.midY ? preview.frame.minY : preview.frame.maxY)
            let segment = CGRect(x: min(origin.x, anchor.x), y: min(origin.y, anchor.y),
                width: abs(origin.x - anchor.x), height: abs(origin.y - anchor.y)).insetBy(dx: -2 / scale, dy: -2 / scale)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: origin.x - segment.minX, y: origin.y - segment.minY))
            path.addLine(to: CGPoint(x: anchor.x - segment.minX, y: anchor.y - segment.minY))
            cueTextMoveGuide.frame = segment
            cueTextMoveGuide.path = path
            cueTextMoveGuide.fillColor = nil
            cueTextMoveGuide.strokeColor = color
            cueTextMoveGuide.lineWidth = 1.2 / scale
            cueTextMoveGuide.lineCap = .round
            cueTextMoveAnchor.bounds = CGRect(x: 0, y: 0, width: 6 / scale, height: 6 / scale)
            cueTextMoveAnchor.position = anchor
            cueTextMoveAnchor.path = CGPath(ellipseIn: cueTextMoveAnchor.bounds, transform: nil)
            cueTextMoveAnchor.fillColor = color
        } else {
            cueTextMoveGuide.path = nil
            cueTextMoveAnchor.path = nil
        }
        if cueTextMoveOverlay.superlayer == nil { layer.addSublayer(cueTextMoveOverlay) }
    }

    private func endCueTextMoveOverlay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cueTextMoveOverlay.removeFromSuperlayer()
        cueTextMoveGlyph.contents = nil
        cueTextMoveGuide.path = nil
        cueTextMoveAnchor.path = nil
        cueTextMoveOverlayCueID = nil
        cueTextMoveRasterLayout = nil
        CATransaction.commit()
    }

    private func commonInit() {
        isOpaque = false
        backgroundColor = .clear
        selectionTapRecognizer.delegate = self
        addGestureRecognizer(selectionTapRecognizer)
        measureResizePanRecognizer.name = "measure-resize"
        measureResizePanRecognizer.delegate = self
        selectionTapRecognizer.require(toFail: measureResizePanRecognizer)
        addGestureRecognizer(measureResizePanRecognizer)

        configureSavedInkCanvas(savedHeaderInkCanvasView)
        configureSavedInkCanvas(savedPageInkCanvasView)

        LeadSheetLiveInkCanvasAppearancePolicy.configure(pageInkCanvasView)
        pageInkCanvasView.delegate = self
        pageInkCanvasView.addGestureRecognizer(pageInkCanvasView.chordContact)
        pageInkCanvasView.chordContact.onBegin = { [weak self] in
            self?.pageInkCanvasView.liveInkInputBeganHandler?()
        }
        pageInkCanvasView.chordContact.onFinish = { [weak self] cancelled in
            guard let self, self.chordContactBaseline != nil, !self.pencilKitToolActive else { return }
            self.finishChordContact(cancelled: cancelled)
        }
        pageInkCanvasView.liveInkInputBeganHandler = { [weak self] in
            guard let self else { return }
            if self.interactionMode.allowsChordInkEditing, self.inkToolMode == .write {
                self.beginChordContact(observedContact: true)
            }
            self.consumedChordSource = nil
            self.cancelPendingInkSessionScheduledWork(
                preservesIncrementalTargets: self.usesIncrementalChordRecognition,
                preservesAutomaticPreparation: self.usesIncrementalChordRecognition,
                preservingManualSourcesIn: self.currentManualResourceLeaseDrawing())
            self.beginChordInkEvaluationInputIfNeeded()
        }
        pageInkCanvasView.manualEraseHandler = { [weak self] startPoint, endPoint in
            self?.eraseActiveInk(from: startPoint, to: endPoint)
        }
        pageInkCanvasView.isScrollEnabled = false
        pageInkCanvasView.bounces = false
        pageInkCanvasView.alwaysBounceVertical = false
        pageInkCanvasView.alwaysBounceHorizontal = false
        pageInkCanvasView.drawingPolicy = .anyInput
        pageInkCanvasView.tool = LeadSheetPersistentInkColorPolicy.inkingTool(width: 2.8)
        inkSelectionTapRecognizer.delegate = self
        inkSelectionTapRecognizer.cancelsTouchesInView = false
        pageInkCanvasView.addGestureRecognizer(inkSelectionTapRecognizer)
        pageInkCanvasView.isHidden = true
        addSubview(pageInkCanvasView)

        chordInkConfirmOverlayView.backgroundColor = .clear
        chordInkConfirmOverlayView.isOpaque = false
        chordInkConfirmOverlayView.isHidden = true
        chordInkConfirmOverlayView.containsConfirmSurface = { [weak self] location in
            self?.chordInkConfirmSurfaceContains(location) ?? false
        }
        chordInkConfirmTapRecognizer.delegate = self
        chordInkConfirmTapRecognizer.cancelsTouchesInView = false
        chordInkConfirmOverlayView.addGestureRecognizer(chordInkConfirmTapRecognizer)
        addSubview(chordInkConfirmOverlayView)

        renderedEditHitOverlayView.backgroundColor = .clear
        renderedEditHitOverlayView.isOpaque = false
        renderedEditHitOverlayView.isHidden = true
        renderedEditHitOverlayView.containsEditableControl = { [weak self] location in
            self?.editableOverlayHitTarget(at: location) != nil
        }
        renderedEditHitOverlayView.editableTouchMoved = { [weak self] location, touchType in
            guard let self, allowsRenderedEditTouch(touchType) else { return }
            renderedEditTapIntent.recordMovement(to:
                renderedEditHitOverlayView.convert(location, to: self))
        }
        renderedEditTapRecognizer.delegate = self
        chordCorrectionDoubleTapRecognizer.delegate = self
        chordCorrectionDoubleTapRecognizer.numberOfTapsRequired = 2
        renderedEditTapRecognizer.require(toFail: chordCorrectionDoubleTapRecognizer)
        renderedEditHitOverlayView.addGestureRecognizer(chordCorrectionDoubleTapRecognizer)
        renderedEditHitOverlayView.addGestureRecognizer(renderedEditTapRecognizer)
        renderedObjectMovePanRecognizer.maximumNumberOfTouches = 1
        renderedObjectMovePanRecognizer.delegate = self
        addGestureRecognizer(renderedObjectMovePanRecognizer)
        cueTextPressRecognizer.name = "cue-text-press-and-grab"
        cueTextPressRecognizer.minimumPressDuration = 0.28
        cueTextPressRecognizer.allowableMovement = 12
        cueTextPressRecognizer.numberOfTouchesRequired = 1
        cueTextPressRecognizer.delegate = self
        addGestureRecognizer(cueTextPressRecognizer)
        selectionTapRecognizer.require(toFail: cueTextPressRecognizer)
        inkSelectionTapRecognizer.require(toFail: cueTextPressRecognizer)
        renderedEditTapRecognizer.require(toFail: cueTextPressRecognizer)
        selectionTapRecognizer.require(toFail: renderedObjectMovePanRecognizer)
        inkSelectionTapRecognizer.require(toFail: renderedObjectMovePanRecognizer)
        renderedEditTapRecognizer.require(toFail: renderedObjectMovePanRecognizer)
        chordCorrectionDoubleTapRecognizer.require(toFail: renderedObjectMovePanRecognizer)
        addSubview(renderedEditHitOverlayView)
        addSubview(chordMoveOverlayView)
        freeInkArticulationDeleteButton.accessibilityIdentifier = "free-ink-articulation-delete"
        freeInkArticulationDeleteButton.tintColor = .systemRed
        freeInkArticulationDeleteButton.isHidden = true
        freeInkArticulationDeleteButton.addTarget(self,
            action: #selector(deleteSelectedFreeInkArticulation), for: .touchUpInside)
        addSubview(freeInkArticulationDeleteButton)
        freeInkArticulationDragOverlay.name = "free-ink-articulation-drag"
        freeInkArticulationDragGuide.name = "guide"
        freeInkArticulationDragAnchor.name = "anchor"
        freeInkArticulationDragGlyph.name = "glyph"
        freeInkArticulationDragOverlay.addSublayer(freeInkArticulationDragGuide)
        freeInkArticulationDragOverlay.addSublayer(freeInkArticulationDragAnchor)
        freeInkArticulationDragOverlay.addSublayer(freeInkArticulationDragGlyph)
        cueTextMoveOverlay.name = "cue-text-drag"
        for (name, shape) in [("selection", cueTextMoveSelection), ("guide", cueTextMoveGuide), ("anchor", cueTextMoveAnchor)] {
            shape.name = name
            cueTextMoveOverlay.addSublayer(shape)
        }
        cueTextMoveGlyph.name = "glyph"
        cueTextMoveOverlay.addSublayer(cueTextMoveGlyph)

        updateInteractionMode()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleApplicationWillResignActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        for name in [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
            NotificationCenter.default.addObserver(self,
                selector: #selector(handleAuthoringUndoRedoMutation(_:)), name: name, object: nil)
        }
    }

    private func configureSavedInkCanvas(_ canvasView: PKCanvasView) {
        LeadSheetLiveInkCanvasAppearancePolicy.configure(canvasView)
        canvasView.isUserInteractionEnabled = false
        canvasView.isScrollEnabled = false
        canvasView.bounces = false
        canvasView.alwaysBounceVertical = false
        canvasView.alwaysBounceHorizontal = false
        canvasView.showsVerticalScrollIndicator = false
        canvasView.showsHorizontalScrollIndicator = false
        canvasView.isAccessibilityElement = false
        canvasView.isHidden = true
        addSubview(canvasView)
    }

    @objc
    private func handleApplicationWillResignActive() {
        cancelRenderedObjectGesture()
        cancelFreeInkArticulationDrag()
        cancelAutomaticFreeInkArticulation()
        persistDirtyActiveInkIfNeeded()
    }

    @objc
    private func handleAuthoringUndoRedoMutation(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager,
              manager === pageInkCanvasView.undoManager || manager === undoManager else { return }
        consumedChordSource = nil
        liveFreeInkGuide?.cancelPreview()
        freeInkStabilizer = FreeInkStrokeSession()
        cancelAutomaticFreeInkArticulation()
    }

    private func persistDirtyActiveInkIfNeeded() {
        guard let activeInkScope = activeCanvasScope ?? activeInkScope(),
              let activeRole = LeadSheetInkAuthoringSessionRole.resolve(activeInkScope: activeInkScope),
              inkAuthoringSessionState.isDirty(activeRole) else {
            return
        }

        persistActiveInkIfNeeded(activeInkScope: activeInkScope)
    }

    private func updateParentScrollGestureGate() {
        guard window != nil, let scrollView = enclosingParentScrollView() else {
            parentScrollGestureGate.uninstall()
            return
        }

        guard !(scrollView is LeadSheetDocumentViewport) else {
            // The native document viewport owns both pan and pinch. Its touch
            // configuration must not be changed by the legacy margin gate.
            parentScrollGestureGate.uninstall()
            return
        }
        parentScrollGestureGate.install(in: scrollView, canvasView: self)
    }

    private func enclosingParentScrollView() -> UIScrollView? {
        var candidate = superview
        while let view = candidate {
            if let scrollView = view as? UIScrollView {
                return scrollView
            }

            candidate = view.superview
        }

        return nil
    }

    private func captureParentViewportAnchor() -> (UIScrollView, LeadSheetViewportAnchor)? {
        guard lastLayoutBoundsSize != nil,
              let pageLayout,
              let scrollView = enclosingParentScrollView(),
              !(scrollView is LeadSheetDocumentViewport),
              !scrollView.isTracking,
              !scrollView.isDragging else {
            return nil
        }

        let visibleTopY = convert(scrollView.bounds.origin, from: scrollView).y
        guard visibleTopY.isFinite else {
            return nil
        }
        return (
            scrollView,
            LeadSheetViewportAnchorPolicy.anchor(
                forVisibleTopY: visibleTopY,
                in: pageLayout
            )
        )
    }

    private func restoreParentViewport(
        _ state: (UIScrollView, LeadSheetViewportAnchor)?
    ) {
        guard let state,
              let pageLayout else {
            return
        }

        let targetVisibleTopY = LeadSheetViewportAnchorPolicy.visibleTopY(
            for: state.1,
            in: pageLayout
        )
        DispatchQueue.main.async { [weak self, weak scrollView = state.0] in
            guard let self,
                  let scrollView,
                  self.window != nil,
                  self.enclosingParentScrollView() === scrollView,
                  !(scrollView is LeadSheetDocumentViewport),
                  !scrollView.isTracking,
                  !scrollView.isDragging else {
                return
            }

            scrollView.layoutIfNeeded()
            let currentVisibleTopY = self.convert(scrollView.bounds.origin, from: scrollView).y
            let proposedOffsetY = scrollView.contentOffset.y + targetVisibleTopY - currentVisibleTopY
            let inset = scrollView.adjustedContentInset
            let minimumOffsetY = -inset.top
            let maximumOffsetY = max(
                minimumOffsetY,
                scrollView.contentSize.height - scrollView.bounds.height + inset.bottom
            )
            let resolvedOffsetY = min(maximumOffsetY, max(minimumOffsetY, proposedOffsetY))
            guard abs(resolvedOffsetY - scrollView.contentOffset.y) > 0.5 else {
                return
            }
            scrollView.setContentOffset(
                CGPoint(x: scrollView.contentOffset.x, y: resolvedOffsetY),
                animated: false
            )
        }
    }

    private func isParentScrollGesture(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView = enclosingParentScrollView() else {
            return false
        }

        return gestureRecognizer === scrollView.panGestureRecognizer
            || gestureRecognizer === scrollView.pinchGestureRecognizer
    }

    private func lockParentScrollForChordMove() {
        parentScrollLockCoordinator.lock(enclosingParentScrollView())
    }

    private func unlockParentScrollForChordMove() {
        parentScrollLockCoordinator.unlock()
    }

    fileprivate func allowsParentScrollGestureStart(at point: CGPoint) -> Bool {
        guard restrictsParentScrollToOutsideMargins else {
            return true
        }

        if measureResizeHandleHitTarget(at: point) != nil
            || editableOverlayHitTarget(at: point) != nil {
            return false
        }

        guard let pageLayout else {
            return true
        }

        return !pageLayout.containsPaper(point, hitSlop: LeadSheetScrollMarginPolicy.paperHitSlop)
    }

    func allowsDocumentVerticalScrollStart(at point: CGPoint, touchType: UITouch.TouchType) -> Bool {
        guard !isInteractionSuspended else { return false }
        if allowsRenderedEditTouch(touchType) {
            guard measureResizeHandleHitTarget(at: point) == nil,
                  freeInkArticulationHit(at: point) == nil,
                  freeInkArticulationDeleteButton.isHidden
                    || !freeInkArticulationDeleteButton.frame.contains(point),
                  !chordInkConfirmSurfaceContains(point) else { return false }
            if let target = editableOverlayHitTarget(at: point) {
                switch target {
                case .rendered(let rendered) where rendered.priority == .measureSelect:
                    // A measure can own a tap without owning a vertical drag.
                    if renderedEditDragTarget(at: point)?.objectID == rendered.objectID,
                       renderedEditDragTarget(at: point)?.action == .move { return false }
                default:
                    return false
                }
            }
        }
        guard !pageInkCanvasView.isHidden, pageInkCanvasView.isUserInteractionEnabled else { return true }
        let inkPoint = pageInkCanvasView.convert(point, from: self)
        let startsInWritingRegion = pageInkCanvasView.point(inside: inkPoint, with: nil)
        // A device's Pencil-only canvas leaves finger navigation available on
        // the paper. Simulator/finger-inking canvases retain their drawing input.
        let belongsToInk = touchType == .pencil || pageInkCanvasView.drawingPolicy != .pencilOnly
        return !belongsToInk || !startsInWritingRegion
    }

    fileprivate func shouldBlockParentScrollTouch(_ touch: UITouch) -> Bool {
        LeadSheetParentScrollTouchPolicy.blocksParentScrollStart(
            touchType: touch.type,
            interactionMode: interactionMode
        )
    }

    private func invalidateLayout() {
        cancelEndingEditDrag()
        cancelFreeInkArticulationDrag()
        cancelAnnotationPositionDrag()
        chordInkEditedTargetState.reset()
        editorPerformanceMetrics.recordLayoutInvalidation()
        #if DEBUG
        interactionPerformanceCounters["layout_builds", default: 0] += 1
        #endif
        guard bounds.width > 0, bounds.height > 0 else {
            pageLayout = nil
            syncPageInkCanvas()
            refreshFreeInkArticulationDeleteButton()
            refreshAnnotationPositionHandles()
            setNeedsDisplay()
            return
        }

        let layoutIndex = nextPerformanceLayoutTraceIndex()
        let layoutSpan = layoutIndex.map { index in
            IChartPerformanceTrace.start(
                "editor.canvas.layout",
                metadata: canvasPerformanceTraceMetadata(
                    extra: [
                        "layoutIndex": "\(index)",
                        "pageSize": "\(Int(bounds.width))x\(Int(bounds.height))"
                    ]
                )
            )
        }
        pageLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: bounds.size,
            includesChordInkContinuationLanes: interactionMode.allowsChordInkEditing
        )
        if let layoutSpan {
            IChartPerformanceTrace.end(layoutSpan)
        }
        syncPageInkCanvas()
        refreshFreeInkArticulationDeleteButton()
        refreshAnnotationPositionHandles()
        setNeedsDisplay()
    }

    private func nextPerformanceLayoutTraceIndex() -> Int? {
        guard performanceLayoutTraceCount < 8 else {
            return nil
        }

        performanceLayoutTraceCount += 1
        return performanceLayoutTraceCount
    }

    private func nextPerformanceDrawTraceIndex() -> Int? {
        guard performanceDrawTraceCount < 8 else {
            return nil
        }

        performanceDrawTraceCount += 1
        return performanceDrawTraceCount
    }

    private func canvasPerformanceTraceMetadata(extra: [String: String] = [:]) -> [String: String] {
        var metadata = [
            "layoutStyle": chart.layoutStyle.rawValue,
            "completedSetup": chart.hasCompletedInitialSetup ? "true" : "false",
            "measureCount": "\(chart.measures.count)",
            "interactionMode": interactionMode.activeToolTitle,
            "inkToolMode": inkToolMode.rawValue
        ]
        for (key, value) in extra {
            metadata[key] = value
        }
        return metadata
    }

    private func applyUpdatedChart(
        _ updatedChart: Chart,
        reason: LeadSheetCanvasChartUpdateReason
    ) {
        let previousReason = activeChartUpdateReason
        activeChartUpdateReason = reason
        chart = updatedChart
        activeChartUpdateReason = previousReason
        editorPerformanceMetrics.recordChartWriteBack()
        #if DEBUG
        interactionPerformanceCounters["chart_writebacks", default: 0] += 1
        #endif
        onChartChanged?(updatedChart)
    }

    private func drawSystem(
        _ system: LeadSheetSystemLayout,
        paperFrame: CGRect,
        using renderer: LeadSheetNotationRenderer,
        savedRhythmicInk: [UUID: LeadSheetSavedRhythmicInkIndex.Entry]
    ) {
        if let sectionTextFrame = system.sectionTextFrame,
           let sectionText = system.sectionText {
            renderer.drawSectionText(sectionText, in: sectionTextFrame)
        }

        if let roadmapTextFrame = system.roadmapTextFrame,
           let roadmapText = system.roadmapText {
            renderer.drawRoadmapText(roadmapText, in: roadmapTextFrame)
        }

        for roadmapMarkerLayout in system.roadmapMarkerLayouts {
            if roadmapMarkerLayout.anchorMeasureID == activePaperMeasureMove?.measureID { continue }
            if roadmapMovePreview.isActive, activeRoadmapMarkerEditDrag?.markerID == roadmapMarkerLayout.id { continue }
            if annotationMovePreview.isActive,
               activeAnnotationPositionDrag?.objectID == .roadmapMarker(roadmapMarkerLayout.id) { continue }
            let roadmapMarkerLayoutForDisplay = displayRoadmapMarkerLayout(for: roadmapMarkerLayout)
            renderer.drawRoadmapMarker(roadmapMarkerLayoutForDisplay)
            if roadmapMarkerLayoutForDisplay.id == selectedRoadmapMarkerID {
                drawRoadmapMarkerEditOverlay(roadmapMarkerLayoutForDisplay, using: renderer)
            }
        }

        for endingLayout in system.endingLayouts {
            if annotationMovePreview.isActive,
               activeAnnotationPositionDrag?.objectID == .endingSpan(endingLayout.roadmapObjectID) { continue }
            if endingLayout.roadmapObjectID == selectedEndingSpanID,
               endingEditInteraction.dragFeedback != nil,
               let context = UIGraphicsGetCurrentContext() {
                context.saveGState()
                context.setAlpha(0.18)
                renderer.drawEnding(endingLayout)
                context.restoreGState()
            } else {
                renderer.drawEnding(displayEndingLayout(for: endingLayout))
            }
        }

        if let activePerformanceTraceDrawIndex {
            let staffSpan = IChartPerformanceTrace.start(
                "editor.renderer.drawStaffLines",
                metadata: canvasPerformanceTraceMetadata(
                    extra: [
                        "drawIndex": "\(activePerformanceTraceDrawIndex)",
                        "systemIndex": "\(system.index)"
                    ]
                )
            )
            renderer.drawStaffLines(for: system)
            IChartPerformanceTrace.end(staffSpan)
        } else {
            renderer.drawStaffLines(for: system)
        }

        if let clefFrame = system.clefFrame {
            if let activePerformanceTraceDrawIndex {
                let clefSpan = IChartPerformanceTrace.start(
                    "editor.renderer.drawClef",
                    metadata: canvasPerformanceTraceMetadata(
                        extra: [
                            "drawIndex": "\(activePerformanceTraceDrawIndex)",
                            "systemIndex": "\(system.index)"
                        ]
                    )
                )
                renderer.drawClef(in: clefFrame)
                IChartPerformanceTrace.end(clefSpan)
            } else {
                renderer.drawClef(in: clefFrame)
            }
        }

        if let activePerformanceTraceDrawIndex {
            let keySignatureSpan = IChartPerformanceTrace.start(
                "editor.renderer.drawKeySignature",
                metadata: canvasPerformanceTraceMetadata(
                    extra: [
                        "drawIndex": "\(activePerformanceTraceDrawIndex)",
                        "systemIndex": "\(system.index)",
                        "symbolCount": "\(system.keySignatureLayouts.count)"
                    ]
                )
            )
            renderer.drawKeySignature(system.keySignatureLayouts)
            IChartPerformanceTrace.end(keySignatureSpan)
        } else {
            renderer.drawKeySignature(system.keySignatureLayouts)
        }

        if let keyTextFrame = system.keyTextFrame,
           let keyText = system.keyText {
            renderer.drawKeyText(keyText, in: keyTextFrame)
        }

        if chart.hasCompletedInitialSetup,
           let timeSignatureFrame = system.timeSignatureFrame {
            if let activePerformanceTraceDrawIndex {
                let timeSignatureSpan = IChartPerformanceTrace.start(
                    "editor.renderer.drawTimeSignature",
                    metadata: canvasPerformanceTraceMetadata(
                        extra: [
                            "drawIndex": "\(activePerformanceTraceDrawIndex)",
                            "systemIndex": "\(system.index)"
                        ]
                    )
                )
                renderer.drawTimeSignature(chart.defaultMeter, in: timeSignatureFrame)
                IChartPerformanceTrace.end(timeSignatureSpan)
            } else {
                renderer.drawTimeSignature(chart.defaultMeter, in: timeSignatureFrame)
            }
        }

        var drawnRepeatMarkerIDs = Set<String>()
        if !system.usesPaperMeasureLayout, let firstMeasure = system.measures.first {
            let leadingMarkers = LeadSheetRepeatBoundaryPolicy.leadingMarkers(atStartOf: firstMeasure)
            if leadingMarkers.isEmpty {
                renderer.drawLeadingBarline(
                    firstMeasure.leadingBarline ?? .single,
                    at: firstMeasure.leadingBarlineX,
                    from: firstMeasure.staffFrame.minY,
                    to: firstMeasure.staffFrame.maxY
                )
            } else {
                drawRepeatMarkers(leadingMarkers, using: renderer)
                drawnRepeatMarkerIDs.formUnion(LeadSheetRepeatBoundaryPolicy.markerIDs(leadingMarkers))
            }
        }

        for (measureIndex, measure) in system.measures.enumerated() {
            let context = UIGraphicsGetCurrentContext()
            context?.saveGState()
            if activePaperMeasureMove?.measureID == measure.sourceMeasureID {
                context?.setAlpha(0.12)
            }
            defer { context?.restoreGState() }
            let previous = measureIndex > 0 ? system.measures[measureIndex - 1] : nil
            if let leadingBarline = measure.explicitPaperLeadingBarline(after: previous) {
                renderer.drawLeadingBarline(leadingBarline, at: measure.leadingBarlineX,
                    from: measure.staffFrame.minY, to: measure.staffFrame.maxY)
            }
            if interactionMode.allowsMeasureSelection,
               selectedRoadmapMarkerID == nil,
               measure.sourceMeasureID == selectedMeasureID,
               activePaperMeasureMove == nil, activeMeasureResizeDrag == nil {
                drawMeasureSelection(measure, in: system)
            }

            let leadingMarkers = measure.repeatMarkerLayouts.filter {
                $0.edge == .leading && !drawnRepeatMarkerIDs.contains($0.id)
            }
            drawRepeatMarkers(leadingMarkers, using: renderer)
            drawnRepeatMarkerIDs.formUnion(LeadSheetRepeatBoundaryPolicy.markerIDs(leadingMarkers))

            for chordLayout in renderer.fittedChordLayouts(measure.chordLayouts) {
                if chordMoveOverlayView.isActive, activeChordMoveDrag?.chordID == chordLayout.id {
                    continue
                }
                if chordResizePreview.isActive, activeChordResizeDrag?.chordID == chordLayout.id { continue }
                let chordLayoutForDisplay = displayChordLayout(for: chordLayout)
                renderer.drawChord(chordLayoutForDisplay)
                if interactionMode.allowsChordObjectEditing,
                   measure.sourceMeasureID != nil,
                   shouldDrawChordEditOverlay(for: chordLayoutForDisplay),
                   chordLayoutForDisplay.id != selectedChordID {
                    drawChordEditOverlay(for: chordLayoutForDisplay, using: renderer)
                }
            }

            for (noteIndex, noteLayout) in measure.noteLayouts.enumerated() {
                if isSelectedNote(noteIndex: noteIndex, in: measure) {
                    drawNoteSelection(noteLayout)
                }
                renderer.drawNote(noteLayout)
            }

            for cueTextLayout in measure.cueTextLayouts {
                if cueTextMoveOverlayCueID == cueTextLayout.id { continue }
                if annotationMovePreview.isActive,
                   activeAnnotationPositionDrag?.objectID == .cueText(cueTextLayout.id) { continue }
                let cueTextLayoutForDisplay = displayCueTextLayout(for: cueTextLayout)
                if cueTextLayoutForDisplay.id == selectedCueTextID {
                    drawCueTextSelection(cueTextLayoutForDisplay)
                }
                renderer.drawCueText(cueTextLayoutForDisplay)
            }

            drawSavedMeasureRhythmicNotation(measure, savedRhythmicInk: savedRhythmicInk)

            if let placement = cueTextPlacementPreview, placement.measureID == measure.sourceMeasureID {
                drawCueTextPlacement(placement, in: measure)
            }

            if let meterChange = measure.meterChange,
               let meterChangeFrame = measure.meterChangeFrame {
                renderer.drawTimeSignature(meterChange, in: meterChangeFrame)
            }

            let nextMeasureIndex = measureIndex + 1
            let nextMeasure = system.measures.indices.contains(nextMeasureIndex)
                ? system.measures[nextMeasureIndex]
                : nil
            let boundary = LeadSheetSimpleChordTerminalBarlineGeometry.renderedBoundary(
                after: measure,
                before: nextMeasure,
                excludingRepeatMarkerIDs: drawnRepeatMarkerIDs,
                in: system,
                paperFrame: paperFrame,
                layoutStyle: chart.layoutStyle
            )

            switch boundary {
            case .repeatBoundary(let repeatBoundaryMarkers, let trailingLineX):
                drawRepeatMarkers(
                    repeatBoundaryMarkers,
                    trailingLineX: trailingLineX,
                    using: renderer
                )
                drawnRepeatMarkerIDs.formUnion(LeadSheetRepeatBoundaryPolicy.markerIDs(repeatBoundaryMarkers))
            case .normalBarline(let barline, let frame):
                renderer.drawBarline(barline, in: frame)
            case .none:
                if measure.isOpen && !measure.usesPaperMeasureLayout && chart.layoutStyle != .simpleChordSheet {
                    renderer.drawOpenMeasureHint(measure)
                }
            }
        }

        if LeadSheetSimpleChordTerminalBarlineGeometry.shouldDrawStandaloneTerminalBarline(
            for: system,
            paperFrame: paperFrame,
            layoutStyle: chart.layoutStyle
        ) {
            renderer.drawSimpleChordStanzaTerminalBarline(for: system, paperFrame: paperFrame)
        }
    }

    private func drawRepeatMarkers(
        _ repeatMarkers: [LeadSheetRepeatMarkerLayout],
        trailingLineX: CGFloat? = nil,
        using renderer: LeadSheetNotationRenderer
    ) {
        guard !repeatMarkers.isEmpty else {
            return
        }

        renderer.drawRepeatBoundary(
            repeatMarkers,
            trailingLineX: trailingLineX
        )
    }

    private func drawMeasureSelection(_ measure: LeadSheetMeasureLayout, in system: LeadSheetSystemLayout) {
        let displayMeasure = displayMeasureLayout(measure, in: system)
        var selectionRect = displayMeasure.frame.insetBy(dx: 2, dy: 10)
        if displayMeasure.trailingBarlineFrame.midX > measure.trailingBarlineFrame.midX {
            selectionRect.size.width = max(
                1,
                displayMeasure.trailingBarlineFrame.midX - selectionRect.minX
            )
        }
        let selectionPath = UIBezierPath(roundedRect: selectionRect, cornerRadius: 8)
        UIColor(red: 0.89, green: 0.94, blue: 1, alpha: 0.42).setFill()
        selectionPath.fill()
        UIColor(red: 0.21, green: 0.43, blue: 0.83, alpha: 0.45).setStroke()
        selectionPath.lineWidth = 1.2
        selectionPath.stroke()
    }

    private func drawNoteSelection(_ noteLayout: LeadSheetNoteLayout) {
        let selectionRect = noteLayout.selectionFrame.insetBy(dx: -3, dy: -3)
        let selectionPath = UIBezierPath(roundedRect: selectionRect, cornerRadius: 9)
        UIColor(red: 1.0, green: 0.85, blue: 0.18, alpha: 0.28).setFill()
        selectionPath.fill()
        UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.84).setStroke()
        selectionPath.lineWidth = 1.4
        selectionPath.stroke()
    }

    private func drawCueTextPlacement(_ placement: EditorCueTextPlacementPreview, in measure: LeadSheetMeasureLayout) {
        let staff = measure.staffFrame
        let requestedX = placement.beatFraction.map { staff.minX + CGFloat($0) * staff.width } ?? (staff.minX + 6)
        let x = min(max(requestedX, staff.minX + 4), max(staff.minX + 4, staff.maxX - 4))
        let below = placement.position == .below
        let edgeY = below ? staff.maxY : min(staff.minY, measure.chordBandFrame.minY)
        let markerY = edgeY + (below ? 9 : -9)
        let color = UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.9)

        let line = UIBezierPath()
        line.move(to: CGPoint(x: x, y: markerY))
        line.addLine(to: CGPoint(x: x, y: below ? staff.minY : staff.maxY))
        line.lineWidth = 1.25
        line.setLineDash([3, 3], count: 2, phase: 0)
        color.withAlphaComponent(0.55).setStroke()
        line.stroke()

        let mark = UIBezierPath(ovalIn: CGRect(x: x - 3.5, y: markerY - 3.5, width: 7, height: 7))
        color.setFill()
        mark.fill()
        UIColor.white.setStroke()
        mark.lineWidth = 1
        mark.stroke()
    }

    private func drawCueTextSelection(_ cueTextLayout: LeadSheetCueTextLayout) {
        let editFrame = LeadSheetCueTextEditOverlayGeometry.editFrame(for: cueTextLayout)
        let selectionPath = UIBezierPath(roundedRect: editFrame, cornerRadius: 7)
        UIColor(red: 0.91, green: 0.96, blue: 1.0, alpha: 0.5).setFill()
        selectionPath.fill()
        UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.78).setStroke()
        selectionPath.lineWidth = 1.2
        selectionPath.stroke()

        let controlFrames = LeadSheetCueTextEditOverlayGeometry.controlFrames(for: cueTextLayout,
            within: cueTextControlBounds(for: cueTextLayout))
        drawCueTextEditControl(controlFrames.edit, label: "Aa")
        drawCueTextEditControl(controlFrames.shrink, label: "-")
        drawCueTextEditControl(controlFrames.grow, label: "+")
        drawCueTextEditControl(
            controlFrames.delete,
            label: "x",
            fillColor: UIColor(red: 0.99, green: 0.91, blue: 0.89, alpha: 0.96),
            strokeColor: UIColor(red: 0.72, green: 0.18, blue: 0.15, alpha: 0.72),
            textColor: UIColor(red: 0.66, green: 0.12, blue: 0.11, alpha: 0.95)
        )
    }

    private func drawCueTextEditControl(
        _ frame: CGRect,
        label: String,
        fillColor: UIColor = UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98),
        strokeColor: UIColor = UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.72),
        textColor: UIColor = UIColor(red: 0.14, green: 0.27, blue: 0.58, alpha: 0.96)
    ) {
        let controlPath = UIBezierPath(roundedRect: frame, cornerRadius: 6)
        fillColor.setFill()
        controlPath.fill()
        strokeColor.setStroke()
        controlPath.lineWidth = 1
        controlPath.stroke()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11, weight: .bold),
            .foregroundColor: textColor
        ]
        let textSize = label.size(withAttributes: attributes)
        let textOrigin = CGPoint(
            x: frame.midX - textSize.width / 2,
            y: frame.midY - textSize.height / 2
        )
        label.draw(at: textOrigin, withAttributes: attributes)
    }

    private func drawObjectSelection(_ frame: CGRect, cornerRadius: CGFloat) {
        let selectionPath = UIBezierPath(roundedRect: frame, cornerRadius: cornerRadius)
        UIColor(red: 1.0, green: 0.85, blue: 0.18, alpha: 0.24).setFill()
        selectionPath.fill()
        UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.72).setStroke()
        selectionPath.lineWidth = 1.2
        selectionPath.stroke()
    }

    private func drawRoadmapMarkerEditOverlay(
        _ markerLayout: LeadSheetRoadmapMarkerLayout,
        using renderer: LeadSheetNotationRenderer
    ) {
        let isActiveMove = activeRoadmapMarkerEditDrag?.markerID == markerLayout.id
        let editFrame = LeadSheetRoadmapMarkerEditOverlayGeometry.editFrame(for: markerLayout)
        let controlFrames = LeadSheetRoadmapMarkerEditOverlayGeometry.controlFrames(for: markerLayout)
        let boxPath = UIBezierPath(roundedRect: editFrame, cornerRadius: 5)

        UIColor(
            red: 0.88,
            green: 0.93,
            blue: 1,
            alpha: isActiveMove ? 0.30 : 0.18
        ).setFill()
        boxPath.fill()
        UIColor(
            red: 0.16,
            green: 0.38,
            blue: 0.86,
            alpha: isActiveMove ? 0.92 : 0.62
        ).setStroke()
        boxPath.lineWidth = isActiveMove ? 1.4 : 1
        boxPath.stroke()

        let deletePath = UIBezierPath(ovalIn: controlFrames.delete)
        UIColor.white.withAlphaComponent(0.96).setFill()
        deletePath.fill()
        UIColor(red: 0.92, green: 0.16, blue: 0.20, alpha: 0.86).setStroke()
        deletePath.lineWidth = 1
        deletePath.stroke()
        renderer.drawText(
            "x",
            in: controlFrames.delete.insetBy(dx: 1, dy: -1),
            font: UIFont.systemFont(ofSize: 10, weight: .bold),
            color: UIColor(red: 0.82, green: 0.08, blue: 0.12, alpha: 1),
            alignment: .center
        )
    }

    private func isSelectedNote(noteIndex: Int, in measure: LeadSheetMeasureLayout) -> Bool {
        guard let sourceMeasureID = measure.sourceMeasureID,
              let selectedNoteSelection else {
            return false
        }

        return selectedNoteSelection.measureID == sourceMeasureID
            && selectedNoteSelection.noteIndex == noteIndex
    }

    private func drawMeasureResizeHandles(
        for measure: LeadSheetMeasureLayout,
        using renderer: LeadSheetNotationRenderer
    ) {
        let handleRects = LeadSheetMeasureResizeGeometry.handleFrames(for: measure)
        if showsLeadingMeasureResizeHandle(for: measure) {
            drawMeasureResizeHandle(handleRects.left, symbol: "⇠", using: renderer)
        }
        if showsTrailingMeasureResizeHandle(for: measure) {
            drawMeasureResizeHandle(handleRects.right, symbol: "⇢", using: renderer)
        }
    }

    private func showsLeadingMeasureResizeHandle(for measure: LeadSheetMeasureLayout) -> Bool {
        guard let id = measure.sourceMeasureID, let located = measureAndSystemLayout(for: id) else { return false }
        return LeadSheetMeasureResizeGeometry.showsLeadingResizeHandle(for: measure, in: located.system)
    }

    private func showsTrailingMeasureResizeHandle(for measure: LeadSheetMeasureLayout) -> Bool {
        guard let id = measure.sourceMeasureID, let located = measureAndSystemLayout(for: id) else { return false }
        return LeadSheetMeasureResizeGeometry.showsTrailingResizeHandle(for: measure, in: located.system)
    }

    private func drawMeasureResizeHandle(
        _ rect: CGRect,
        symbol: String,
        using renderer: LeadSheetNotationRenderer
    ) {
        let handlePath = UIBezierPath(roundedRect: rect, cornerRadius: 8)
        UIColor.white.withAlphaComponent(0.95).setFill()
        handlePath.fill()
        UIColor(red: 0.18, green: 0.38, blue: 0.78, alpha: 0.88).setStroke()
        handlePath.lineWidth = 1.2
        handlePath.stroke()

        renderer.drawText(
            symbol,
            in: rect.insetBy(dx: 1, dy: 3),
            font: UIFont.systemFont(ofSize: 16, weight: .semibold),
            color: UIColor(red: 0.16, green: 0.33, blue: 0.68, alpha: 1),
            alignment: .center
        )
    }

    private func drawMeasureMoveHandle(for measure: LeadSheetMeasureLayout) {
        let frame = LeadSheetMeasureResizeGeometry.moveHandleFrame(for: measure)
        let path = UIBezierPath(roundedRect: frame, cornerRadius: 5)
        UIColor.systemBlue.withAlphaComponent(0.12).setFill()
        path.fill()
        for index in 0..<2 {
            let ridge = UIBezierPath()
            let y = frame.midY - 2 + CGFloat(index) * 4
            ridge.move(to: CGPoint(x: frame.minX + 7, y: y))
            ridge.addLine(to: CGPoint(x: frame.maxX - 7, y: y))
            UIColor.systemBlue.withAlphaComponent(0.85).setStroke()
            ridge.lineWidth = 1.5
            ridge.lineCapStyle = .round
            ridge.stroke()
        }
    }

    private func drawMeasureResizePreviewGuides(_ preview: LeadSheetMeasureResizePreview) {
        let affectedFrames = preview.affectedMeasureIDs.compactMap { preview.measureFrames[$0] }
        guard !affectedFrames.isEmpty else {
            return
        }

        let isAlignedToEvenDivision = preview.activeEvenDivisionGuideX != nil
        let guideColor = isAlignedToEvenDivision
            ? UIColor(red: 0.02, green: 0.62, blue: 0.28, alpha: 1)
            : UIColor(red: 0.06, green: 0.31, blue: 0.94, alpha: 1)
        let affectedFillColor = isAlignedToEvenDivision
            ? UIColor(red: 0.02, green: 0.62, blue: 0.28, alpha: 0.08)
            : UIColor(red: 0.18, green: 0.43, blue: 0.96, alpha: 0.07)
        let affectedStrokeColor = isAlignedToEvenDivision
            ? UIColor(red: 0.02, green: 0.62, blue: 0.28, alpha: 0.40)
            : UIColor(red: 0.18, green: 0.43, blue: 0.96, alpha: 0.34)

        affectedFillColor.setFill()
        affectedStrokeColor.setStroke()

        for frame in affectedFrames {
            let fillRect = frame.insetBy(dx: 2, dy: 12)
            let path = UIBezierPath(roundedRect: fillRect, cornerRadius: 6)
            path.fill()
            path.lineWidth = 1
            path.stroke()
        }

        let rowGuide = UIBezierPath()
        rowGuide.move(to: CGPoint(x: preview.rowFrame.minX, y: preview.rowFrame.minY - 6))
        rowGuide.addLine(to: CGPoint(x: preview.rowFrame.maxX, y: preview.rowFrame.minY - 6))
        UIColor(red: 0.18, green: 0.43, blue: 0.96, alpha: 0.24).setStroke()
        rowGuide.lineWidth = 1
        rowGuide.setLineDash([6, 4], count: 2, phase: 0)
        rowGuide.stroke()

        for guideX in preview.evenDivisionGuideXs {
            let isActiveGuide = preview.activeEvenDivisionGuideX.map { abs($0 - guideX) < 0.5 } ?? false
            let evenGuide = UIBezierPath()
            evenGuide.move(to: CGPoint(x: guideX, y: preview.rowFrame.minY - 10))
            evenGuide.addLine(to: CGPoint(x: guideX, y: preview.rowFrame.maxY + 10))
            if isActiveGuide {
                guideColor.withAlphaComponent(0.72).setStroke()
                evenGuide.lineWidth = 1.5
                evenGuide.setLineDash([5, 2], count: 2, phase: 0)
            } else {
                UIColor(red: 0.18, green: 0.43, blue: 0.96, alpha: 0.20).setStroke()
                evenGuide.lineWidth = 0.8
                evenGuide.setLineDash([3, 6], count: 2, phase: 0)
            }
            evenGuide.stroke()
        }

        let edgeGuide = UIBezierPath()
        edgeGuide.move(to: CGPoint(x: preview.draggedEdgeX, y: preview.rowFrame.minY - 10))
        edgeGuide.addLine(to: CGPoint(x: preview.draggedEdgeX, y: preview.rowFrame.maxY + 10))
        guideColor.withAlphaComponent(0.82).setStroke()
        edgeGuide.lineWidth = isAlignedToEvenDivision ? 2.0 : 1.4
        edgeGuide.setLineDash([4, 3], count: 2, phase: 0)
        edgeGuide.stroke()

        guideColor.withAlphaComponent(isAlignedToEvenDivision ? 0.44 : 0.38).setStroke()
        for frame in affectedFrames {
            let leftGuide = UIBezierPath()
            leftGuide.move(to: CGPoint(x: frame.minX, y: preview.rowFrame.minY - 4))
            leftGuide.addLine(to: CGPoint(x: frame.minX, y: preview.rowFrame.maxY + 4))
            leftGuide.lineWidth = 0.8
            leftGuide.stroke()

            let rightGuide = UIBezierPath()
            rightGuide.move(to: CGPoint(x: frame.maxX, y: preview.rowFrame.minY - 4))
            rightGuide.addLine(to: CGPoint(x: frame.maxX, y: preview.rowFrame.maxY + 4))
            rightGuide.lineWidth = 0.8
            rightGuide.stroke()
        }
    }

    private func drawSimpleRowGroupAffordance(_ affordance: LeadSheetSimpleRowGroupAffordance) {
        let guideY = affordance.guideY
        let startX = affordance.groupFrame.minX + 4
        let endX = affordance.groupFrame.maxX - 4

        let guidePath = UIBezierPath()
        guidePath.move(to: CGPoint(x: startX, y: guideY))
        guidePath.addLine(to: CGPoint(x: endX, y: guideY))
        guidePath.move(to: CGPoint(x: startX, y: guideY))
        guidePath.addLine(to: CGPoint(x: startX, y: guideY + 7))
        guidePath.move(to: CGPoint(x: endX, y: guideY))
        guidePath.addLine(to: CGPoint(x: endX, y: guideY + 7))

        UIColor(red: 0.16, green: 0.33, blue: 0.68, alpha: 0.52).setStroke()
        guidePath.lineWidth = 1.1
        guidePath.setLineDash([5, 4], count: 2, phase: 0)
        guidePath.stroke()
    }

    private func drawChordWritingLanes(_ pageLayout: LeadSheetPageLayout) {
        for laneFrame in LeadSheetActiveInkScope.chordWritingInputFrames(for: pageLayout) {
            let maskPath = UIBezierPath(rect: laneFrame.insetBy(dx: -1, dy: -1))
            chordLanePaperFillColor.setFill()
            maskPath.fill()

            let lanePath = UIBezierPath(roundedRect: laneFrame, cornerRadius: 7)
            UIColor(red: 0.18, green: 0.36, blue: 0.78, alpha: 0.08).setFill()
            lanePath.fill()

            let railPath = UIBezierPath()
            railPath.move(to: CGPoint(x: laneFrame.minX, y: laneFrame.minY))
            railPath.addLine(to: CGPoint(x: laneFrame.maxX, y: laneFrame.minY))
            railPath.move(to: CGPoint(x: laneFrame.minX, y: laneFrame.maxY))
            railPath.addLine(to: CGPoint(x: laneFrame.maxX, y: laneFrame.maxY))
            UIColor(red: 0.18, green: 0.36, blue: 0.78, alpha: 0.22).setStroke()
            railPath.lineWidth = 1
            railPath.setLineDash([5, 4], count: 2, phase: 0)
            railPath.stroke()

            let leftGuidePath = UIBezierPath()
            leftGuidePath.move(to: CGPoint(x: laneFrame.minX, y: laneFrame.minY))
            leftGuidePath.addLine(to: CGPoint(x: laneFrame.minX, y: laneFrame.maxY))
            UIColor(red: 0.13, green: 0.34, blue: 0.78, alpha: 0.58).setStroke()
            leftGuidePath.lineWidth = 2
            leftGuidePath.lineCapStyle = .round
            leftGuidePath.stroke()
        }
    }

    private func drawChordDraftPreview(_ pageLayout: LeadSheetPageLayout) {
        guard manualRenderWithPreview, !chordPreviewState.isEmpty else {
            return
        }

        for barline in chordPreviewState.draftBarlines {
            guard let laneFrame = chordDraftLaneFrame(for: barline, in: pageLayout) else {
                continue
            }

            drawDraftBarline(barline, in: laneFrame)
        }
        let sourceOrigin = LeadSheetActiveInkScope.chordWritingFrame(for: pageLayout).origin
        for ending in chordPreviewState.draftEndings {
            guard let frame = ChordDraftEndingPresentationPolicy.sourceHighlightFrame(
                for: ending, sourceOrigin: sourceOrigin) else { continue }
            let path = UIBezierPath(roundedRect: frame, cornerRadius: 4)
            let color = ending.isReviewed ? UIColor.systemBlue : UIColor.systemOrange
            color.withAlphaComponent(0.75).setStroke()
            path.lineWidth = 1.2
            path.stroke()
        }
    }

    private func drawSelectedCommittedChordBarline(in pageLayout: LeadSheetPageLayout) {
        guard let selection = selectedCommittedBarline else { return }
        let lineFrame: CGRect
        let offsets: [CGFloat]
        if selection.doubleEdge != nil {
            guard interactionMode == .browse,
                  let line = LeadSheetCommittedChordBarlineOverlayGeometry.doubleLines(
                    in: pageLayout, layoutStyle: chart.layoutStyle
                  ).first(where: { $0.selection == selection }) else { return }
            lineFrame = line.frame
            offsets = [-line.separation / 2, line.separation / 2]
        } else {
            guard let measure = deletableCommittedChordBarlineMeasures(in: pageLayout).first(where: {
                $0.sourceMeasureID == selection.measureID
            }) else { return }
            lineFrame = LeadSheetCommittedChordBarlineOverlayGeometry.lineFrame(for: measure, layoutStyle: chart.layoutStyle)
            offsets = [0]
        }
        let selectedPath = UIBezierPath()
        for offset in offsets {
            let x = lineFrame.midX + offset
            selectedPath.move(to: CGPoint(x: x, y: lineFrame.minY))
            selectedPath.addLine(to: CGPoint(x: x, y: lineFrame.maxY))
        }
        UIColor(red: 0.06, green: 0.24, blue: 0.64, alpha: 0.92).setStroke()
        selectedPath.lineWidth = selection.doubleEdge == nil ? 3 : 1.8
        selectedPath.lineCapStyle = .round
        selectedPath.stroke()

        let controlFrames = LeadSheetCommittedChordBarlineOverlayGeometry.controlFrames(for: lineFrame)
        let deletePath = UIBezierPath(ovalIn: controlFrames.delete)
        UIColor.white.withAlphaComponent(0.98).setFill()
        deletePath.fill()
        UIColor(red: 0.92, green: 0.16, blue: 0.20, alpha: 0.86).setStroke()
        deletePath.lineWidth = 1
        deletePath.stroke()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10, weight: .bold),
            .foregroundColor: UIColor(red: 0.82, green: 0.08, blue: 0.12, alpha: 1)
        ]
        let label = "x"
        let labelSize = label.size(withAttributes: attributes)
        label.draw(
            at: CGPoint(
                x: controlFrames.delete.midX - labelSize.width / 2,
                y: controlFrames.delete.midY - labelSize.height / 2
            ),
            withAttributes: attributes
        )
    }

    private func deletableCommittedChordBarlineMeasures(in pageLayout: LeadSheetPageLayout) -> [LeadSheetMeasureLayout] {
        guard chart.layoutStyle == .simpleChordSheet || chart.layoutStyle == .rhythmSectionSheet else {
            return []
        }

        return pageLayout.systems.flatMap { system in
            system.measures.enumerated().compactMap { measureIndex, measure in
                let nextMeasureIndex = measureIndex + 1
                let nextMeasure = system.measures.indices.contains(nextMeasureIndex)
                    ? system.measures[nextMeasureIndex]
                    : nil
                guard let measureID = measure.sourceMeasureID,
                      nextMeasure != nil,
                      chart.canDeleteCommittedChordBarline(after: measureID),
                      LeadSheetRepeatBoundaryPolicy.shouldDrawNormalTrailingBarline(
                        after: measure,
                        before: nextMeasure
                      ) else {
                    return nil
                }

                return measure
            }
        }
    }

    private func chordDraftLaneFrameByMeasureID(in pageLayout: LeadSheetPageLayout) -> [UUID: CGRect] {
        pageLayout.systems.reduce(into: [UUID: CGRect]()) { result, system in
            guard let laneFrame = LeadSheetActiveInkScope.chordWritingSystemLaneFrame(
                for: system,
                paperFrame: pageLayout.paperFrame(for: system)
            ) else {
                return
            }

            for measure in system.measures {
                if let measureID = measure.sourceMeasureID,
                   result[measureID] == nil {
                    result[measureID] = laneFrame
                }
                if let measureID = measure.chordInkTargetMeasureID,
                   result[measureID] == nil {
                    result[measureID] = laneFrame
                }
            }
        }
    }

    private func chordDraftLaneFrame(for barline: DraftBarline, in pageLayout: LeadSheetPageLayout) -> CGRect? {
        if let laneLocation = barline.laneLocation,
           let system = pageLayout.systems.first(where: { $0.index == laneLocation.systemIndex }),
           let laneFrame = LeadSheetActiveInkScope.chordWritingSystemLaneFrame(
            for: system,
            paperFrame: pageLayout.paperFrame(for: system)
           ) {
            return laneFrame
        }

        return chordDraftLaneFrameByMeasureID(in: pageLayout)[barline.measureID]
    }

    func handleDraftEndingBlockerFocus(_ request: ChordDraftEndingBlockerFocus?) {
        guard interactionMode.allowsChordInkEditing, let request,
              request.matches(chart: chart, state: chordPreviewState) else {
            focusedDraftEndingBlocker = nil
            return
        }
        guard !isInteractionSuspended else { return }
        focusedDraftEndingBlocker = request.barline
        guard revealedDraftEndingBlockerFocusID != request.id,
              let pageLayout, let frame = draftEndingBlockerFrame(for: request.barline, in: pageLayout),
              let scrollView = enclosingParentScrollView() else { return }
        revealedDraftEndingBlockerFocusID = request.id
        // Focus is independent of the draft barline selection and its delete target.
        selectedDraftBarlineID = nil
        setNeedsDisplay()
        let target = convert(frame, to: scrollView).insetBy(dx: -24, dy: -36)
        scrollView.scrollRectToVisible(target, animated: true)
    }

    private func draftEndingBlockerFrame(for barline: DraftBarline, in pageLayout: LeadSheetPageLayout) -> CGRect? {
        let sourceOrigin = LeadSheetActiveInkScope.chordWritingFrame(for: pageLayout).origin
        if let sourceFrame = ChordDraftBarlineOverlayGeometry.sourceInkFrame(for: barline, sourceOrigin: sourceOrigin) {
            return sourceFrame.insetBy(dx: -5, dy: -5)
        }
        guard let laneFrame = chordDraftLaneFrame(for: barline, in: pageLayout) else { return nil }
        return ChordDraftBarlineOverlayGeometry.selectionFrame(for: barline, in: laneFrame)
            .insetBy(dx: -5, dy: -5)
    }

    private func drawDraftEndingBlocker(in pageLayout: LeadSheetPageLayout) {
        guard let focusedDraftEndingBlocker,
              let frame = draftEndingBlockerFrame(for: focusedDraftEndingBlocker, in: pageLayout) else { return }
        let path = UIBezierPath(roundedRect: frame, cornerRadius: 6)
        UIColor.systemOrange.withAlphaComponent(0.16).setFill()
        path.fill()
        UIColor.systemOrange.setStroke()
        path.lineWidth = 2.5 / canvasScreenPointsPerDisplayedPoint()
        path.stroke()
    }

    private func drawDraftBarline(_ barline: DraftBarline, in laneFrame: CGRect) {
        let laneFrame = laneFrame.insetBy(dx: 1, dy: 2)
        let color = barline.isRenderable
            ? UIColor(red: 0.08, green: 0.36, blue: 0.82, alpha: 0.72)
            : UIColor(red: 0.9, green: 0.46, blue: 0.12, alpha: 0.64)
        let selected = selectedDraftBarlineID == barline.id
        ChordDraftBarlinePreviewDrawing.draw(barline, in: laneFrame, chart: chart, color: color, selected: selected)

        guard selected else { return }

        let controlFrames = ChordDraftBarlineOverlayGeometry.controlFrames(for: barline, in: laneFrame)
        let deletePath = UIBezierPath(ovalIn: controlFrames.delete)
        UIColor.white.withAlphaComponent(0.98).setFill()
        deletePath.fill()
        UIColor(red: 0.92, green: 0.16, blue: 0.20, alpha: 0.86).setStroke()
        deletePath.lineWidth = 1
        deletePath.stroke()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10, weight: .bold),
            .foregroundColor: UIColor(red: 0.82, green: 0.08, blue: 0.12, alpha: 1)
        ]
        let label = "x"
        let labelSize = label.size(withAttributes: attributes)
        label.draw(
            at: CGPoint(
                x: controlFrames.delete.midX - labelSize.width / 2,
                y: controlFrames.delete.midY - labelSize.height / 2
            ),
            withAttributes: attributes
        )
    }

    private var chordLanePaperFillColor: UIColor {
        switch chart.layoutStyle {
        case .simpleChordSheet, .leadSheet:
            switch chart.stylePreset {
            case .cleanStudio:
                return UIColor(red: 1.0, green: 0.976, blue: 0.892, alpha: 1)
            case .gigSheet:
                return UIColor(red: 0.988, green: 0.965, blue: 0.906, alpha: 1)
            case .plainWhite, .rehearsalDraft:
                return UIColor(white: 1.0, alpha: 1)
            }
        case .rhythmSectionSheet:
            switch chart.stylePreset {
            case .cleanStudio:
                return UIColor(red: 0.992, green: 0.975, blue: 0.922, alpha: 1)
            case .gigSheet:
                return UIColor(red: 0.962, green: 0.986, blue: 0.982, alpha: 1)
            case .plainWhite:
                return UIColor(white: 1.0, alpha: 1)
            case .rehearsalDraft:
                return UIColor(red: 0.988, green: 0.992, blue: 0.996, alpha: 1)
            }
        }
    }

    private func drawPageScrollDragAreas(_ pageLayout: LeadSheetPageLayout) {
        let dragAreaFrames = LeadSheetScrollMarginPolicy.dragAreaFrames(
            in: bounds,
            paperFrame: pageLayout.paperEnvelope
        )

        for dragAreaFrame in dragAreaFrames {
            let areaPath = UIBezierPath(rect: dragAreaFrame)
            UIColor(red: 0.13, green: 0.34, blue: 0.78, alpha: 0.025).setFill()
            areaPath.fill()

            guard let railFrame = scrollDragRailFrame(
                in: dragAreaFrame,
                around: pageLayout.paperEnvelope
            ) else {
                continue
            }

            let railPath = UIBezierPath(roundedRect: railFrame, cornerRadius: min(6, min(railFrame.width, railFrame.height) / 2))
            UIColor(red: 0.13, green: 0.34, blue: 0.78, alpha: 0.055).setFill()
            railPath.fill()
            UIColor(red: 0.13, green: 0.34, blue: 0.78, alpha: 0.20).setStroke()
            railPath.lineWidth = 1
            railPath.stroke()
            drawScrollDragDots(in: railFrame)
        }
    }

    private func scrollDragRailFrame(
        in dragAreaFrame: CGRect,
        around paperFrame: CGRect
    ) -> CGRect? {
        let isVerticalRail = dragAreaFrame.height >= dragAreaFrame.width
        let minimumThickness: CGFloat = 8
        guard dragAreaFrame.width >= minimumThickness || dragAreaFrame.height >= minimumThickness else {
            return nil
        }

        if isVerticalRail {
            let railWidth = min(max(6, dragAreaFrame.width * 0.42), 12)
            let railHeight = min(max(72, dragAreaFrame.height * 0.16), 150)
            let railX = dragAreaFrame.midX - railWidth / 2
            let preferredY = paperFrame.midY - railHeight / 2
            let railY = min(
                max(preferredY, dragAreaFrame.minY + 18),
                max(dragAreaFrame.minY + 18, dragAreaFrame.maxY - railHeight - 18)
            )
            return CGRect(x: railX, y: railY, width: railWidth, height: railHeight)
        }

        let railWidth = min(max(88, dragAreaFrame.width * 0.18), 170)
        let railHeight = min(max(6, dragAreaFrame.height * 0.42), 12)
        let preferredX = paperFrame.midX - railWidth / 2
        let railX = min(
            max(preferredX, dragAreaFrame.minX + 18),
            max(dragAreaFrame.minX + 18, dragAreaFrame.maxX - railWidth - 18)
        )
        let railY = dragAreaFrame.midY - railHeight / 2
        return CGRect(x: railX, y: railY, width: railWidth, height: railHeight)
    }

    private func drawScrollDragDots(in railFrame: CGRect) {
        let isVerticalRail = railFrame.height >= railFrame.width
        let dotDiameter: CGFloat = 3
        let spacing: CGFloat = 8
        UIColor(red: 0.13, green: 0.34, blue: 0.78, alpha: 0.34).setFill()

        for offsetIndex in -1...1 {
            let center: CGPoint
            if isVerticalRail {
                center = CGPoint(
                    x: railFrame.midX,
                    y: railFrame.midY + CGFloat(offsetIndex) * spacing
                )
            } else {
                center = CGPoint(
                    x: railFrame.midX + CGFloat(offsetIndex) * spacing,
                    y: railFrame.midY
                )
            }
            UIBezierPath(
                ovalIn: CGRect(
                    x: center.x - dotDiameter / 2,
                    y: center.y - dotDiameter / 2,
                    width: dotDiameter,
                    height: dotDiameter
                )
            ).fill()
        }
    }

    private func displayChordLayout(for chordLayout: LeadSheetChordLayout) -> LeadSheetChordLayout {
        if let activeChordResizeDrag,
           activeChordResizeDrag.chordID == chordLayout.id {
            var previewLayout = chordLayout
            previewLayout.frame = activeChordResizeDrag.currentFrame
            previewLayout.fitFrame = activeChordResizeDrag.currentFrame
            previewLayout.renderFontSize = chordLayout.baseFontSize
            previewLayout.horizontalCompressionScale = CGFloat(LeadSheetChordResizeDragPolicy.horizontalScale(for: activeChordResizeDrag))
            previewLayout.usesManualHorizontalScale = true
            previewLayout.snapGuideTarget = CGPoint(
                x: activeChordResizeDrag.currentFrame.minX,
                y: activeChordResizeDrag.currentFrame.maxY + 1
            )
            return previewLayout
        }

        guard let activeChordMoveDrag,
              activeChordMoveDrag.chordID == chordLayout.id else {
            return chordLayout
        }

        var previewLayout = chordLayout
        previewLayout.frame = activeChordMoveDrag.currentFrame
        previewLayout.fitFrame = activeChordMoveDrag.currentFrame
        previewLayout.snapGuideTarget = CGPoint(
            x: activeChordMoveDrag.currentFrame.midX,
            y: activeChordMoveDrag.currentFrame.maxY + 1
        )
        return previewLayout
    }

    private func displayCueTextLayout(for cueTextLayout: LeadSheetCueTextLayout) -> LeadSheetCueTextLayout {
        guard let activeCueTextMoveDrag,
              activeCueTextMoveDrag.cueTextID == cueTextLayout.id else {
            return cueTextLayout
        }

        if let projection = activeCueTextMoveDrag.currentProjection {
            return projection.cueLayout
        }

        let deltaX = activeCueTextMoveDrag.currentFrame.minX - cueTextLayout.frame.minX
        let deltaY = activeCueTextMoveDrag.currentFrame.minY - cueTextLayout.frame.minY
        var previewLayout = cueTextLayout
        previewLayout.frame = activeCueTextMoveDrag.currentFrame
        previewLayout.hitFrame = cueTextLayout.hitFrame.offsetBy(dx: deltaX, dy: deltaY)
        return previewLayout
    }

    private func displayRoadmapMarkerLayout(
        for markerLayout: LeadSheetRoadmapMarkerLayout
    ) -> LeadSheetRoadmapMarkerLayout {
        if let dy = annotationPositionPreviewTranslation(for: .roadmapMarker(markerLayout.id)) {
            var preview = markerLayout
            preview.frame = preview.frame.offsetBy(dx: 0, dy: dy)
            return preview
        }
        guard let activeRoadmapMarkerEditDrag,
              activeRoadmapMarkerEditDrag.markerID == markerLayout.id else {
            return markerLayout
        }

        var previewLayout = markerLayout
        previewLayout.frame = activeRoadmapMarkerEditDrag.currentFrame
        return previewLayout
    }

    private func displayEndingLayout(for ending: LeadSheetEndingLayout) -> LeadSheetEndingLayout {
        guard let dy = annotationPositionPreviewTranslation(for: .endingSpan(ending.roadmapObjectID))
        else { return ending }
        var preview = ending
        preview.frame = preview.frame.offsetBy(dx: 0, dy: dy)
        if !preview.labelFrame.isEmpty {
            preview.labelFrame = preview.labelFrame.offsetBy(dx: 0, dy: dy)
        }
        return preview
    }

    private func drawSelectedChordEditOverlay(in pageLayout: LeadSheetPageLayout,
        using renderer: LeadSheetNotationRenderer) {
        guard interactionMode.allowsChordObjectEditing, let selectedChordID,
              !(chordMoveOverlayView.isActive && activeChordMoveDrag?.chordID == selectedChordID),
              !(chordResizePreview.isActive && activeChordResizeDrag?.chordID == selectedChordID) else { return }
        for measure in pageLayout.systems.flatMap(\.measures) where measure.sourceMeasureID != nil {
            guard let glyph = renderer.fittedChordLayouts(measure.chordLayouts).first(where: {
                $0.id == selectedChordID
            }) else { continue }
            // Local crowded grips must remain visible above later chords and
            // saved staff ink, matching their explicit painted-grip hit target.
            drawChordEditOverlay(for: displayChordLayout(for: glyph), using: renderer)
            return
        }
    }

    private func drawChordEditOverlay(
        for chordLayout: LeadSheetChordLayout,
        using renderer: LeadSheetNotationRenderer
    ) {
        let editFrame = LeadSheetChordEditOverlayGeometry.editFrame(for: chordLayout)
        let isActiveMove = activeChordMoveDrag?.chordID == chordLayout.id
        let isActiveResize = activeChordResizeDrag?.chordID == chordLayout.id
        let drawsControls = shouldDrawChordEditControls(for: chordLayout)

        if isActiveMove {
            drawChordSnapGuide(for: chordLayout)
        }

        let boxPath = UIBezierPath(roundedRect: editFrame, cornerRadius: 5)
        UIColor(
            red: 0.88,
            green: 0.93,
            blue: 1,
            alpha: (isActiveMove || isActiveResize) ? 0.30 : (drawsControls ? 0.18 : 0.08)
        ).setFill()
        boxPath.fill()
        UIColor(
            red: 0.16,
            green: 0.38,
            blue: 0.86,
            alpha: (isActiveMove || isActiveResize) ? 0.92 : (drawsControls ? 0.62 : 0.40)
        ).setStroke()
        boxPath.lineWidth = (isActiveMove || isActiveResize) ? 1.4 : 1
        boxPath.stroke()

        guard drawsControls else {
            return
        }

        let screenScale = canvasScreenPointsPerDisplayedPoint()
        let controlFrames = pageLayout.map {
            LeadSheetChordEditOverlayGeometry.controlFrames(for: chordLayout, in: $0,
                screenPointsPerDisplayedPoint: screenScale)
        } ?? LeadSheetChordEditOverlayGeometry.controlFrames(for: chordLayout, within: bounds,
            screenPointsPerDisplayedPoint: screenScale)

        let deletePath = UIBezierPath(ovalIn: controlFrames.delete)
        UIColor.white.withAlphaComponent(0.96).setFill()
        deletePath.fill()
        UIColor(red: 0.92, green: 0.16, blue: 0.20, alpha: 0.86).setStroke()
        deletePath.lineWidth = 1
        deletePath.stroke()
        renderer.drawText(
            "x",
            in: controlFrames.delete.insetBy(dx: 1, dy: -1),
            font: UIFont.systemFont(ofSize: 10, weight: .bold),
            color: UIColor(red: 0.82, green: 0.08, blue: 0.12, alpha: 1),
            alignment: .center
        )

        for (frame, edge): (CGRect, ActiveChordResizeDrag.Edge) in [
            (controlFrames.leadingResize, .leading), (controlFrames.trailingResize, .trailing)
        ] {
            drawChordResizeHandle(frame,
                isActive: activeChordResizeDrag?.chordID == chordLayout.id && activeChordResizeDrag?.edge == edge,
                screenPointsPerDisplayedPoint: screenScale)
        }
    }

    private func drawChordResizeHandle(_ frame: CGRect, isActive: Bool,
        screenPointsPerDisplayedPoint: CGFloat) {
        let handlePath = UIBezierPath(roundedRect: frame, cornerRadius: min(frame.width, frame.height) / 2)
        UIColor.white.withAlphaComponent(0.96).setFill()
        handlePath.fill()
        UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: isActive ? 0.95 : 0.72).setStroke()
        handlePath.lineWidth = (isActive ? 1.3 : 1) / max(0.05, screenPointsPerDisplayedPoint)
        handlePath.stroke()

        let barInset = frame.insetBy(dx: frame.width * 0.38, dy: frame.height * 0.22)
        let barPath = UIBezierPath(roundedRect: barInset, cornerRadius: 1.5)
        UIColor(red: 0.14, green: 0.27, blue: 0.58, alpha: 0.96).setFill()
        barPath.fill()
    }

    private func drawChordSnapGuide(for chordLayout: LeadSheetChordLayout) {
        if let activeChordMoveDrag,
           activeChordMoveDrag.chordID == chordLayout.id,
           let positionPreview = activeChordMoveDrag.currentPositionPreview {
            drawChordMovePositionGuides(positionPreview)
        }

        let startPoint = CGPoint(
            x: chordLayout.frame.midX,
            y: chordLayout.frame.maxY + 1
        )
        let endPoint = chordLayout.snapGuideTarget
        let deltaX = endPoint.x - startPoint.x
        let deltaY = endPoint.y - startPoint.y
        guard (deltaX * deltaX + deltaY * deltaY).squareRoot() > 4 else {
            return
        }

        let guidePath = UIBezierPath()
        guidePath.move(to: startPoint)
        guidePath.addLine(to: endPoint)
        UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.54).setStroke()
        guidePath.lineWidth = 1.2
        guidePath.lineCapStyle = .round
        guidePath.setLineDash([4, 4], count: 2, phase: 0)
        guidePath.stroke()

        let targetRect = CGRect(x: endPoint.x - 3.5, y: endPoint.y - 3.5, width: 7, height: 7)
        let targetPath = UIBezierPath(ovalIn: targetRect)
        UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 0.72).setFill()
        targetPath.fill()
    }

    private func drawChordMovePositionGuides(_ preview: LeadSheetChordMovePositionPreview) {
        let isAligned = preview.activeGuideX != nil
        let activeColor = isAligned
            ? UIColor(red: 0.02, green: 0.62, blue: 0.28, alpha: 1)
            : UIColor(red: 0.06, green: 0.31, blue: 0.94, alpha: 1)
        let fieldFrame = preview.guideFrame.insetBy(dx: -4, dy: -8)
        let fieldPath = UIBezierPath(roundedRect: fieldFrame, cornerRadius: 5)
        activeColor.withAlphaComponent(isAligned ? 0.08 : 0.06).setFill()
        fieldPath.fill()
        activeColor.withAlphaComponent(isAligned ? 0.34 : 0.22).setStroke()
        fieldPath.lineWidth = 1
        fieldPath.stroke()

        let guideColor = UIColor(red: 0.16, green: 0.38, blue: 0.86, alpha: 1)
        for (index, guideX) in preview.guideXs.enumerated() {
            let isActiveGuide = preview.activeGuideX.map { abs($0 - guideX) < 0.5 } ?? false
            let guidePath = UIBezierPath()
            guidePath.move(to: CGPoint(x: guideX, y: fieldFrame.minY - 2))
            guidePath.addLine(to: CGPoint(x: guideX, y: fieldFrame.maxY + 2))
            if isActiveGuide {
                activeColor.withAlphaComponent(0.82).setStroke()
                guidePath.lineWidth = 1.7
                guidePath.setLineDash([5, 2], count: 2, phase: 0)
            } else if index == 0 {
                guideColor.withAlphaComponent(0.65).setStroke()
                guidePath.lineWidth = 1.3
            } else {
                guideColor.withAlphaComponent(0.24).setStroke()
                guidePath.lineWidth = 0.9
                guidePath.setLineDash([3, 6], count: 2, phase: 0)
            }
            guidePath.stroke()
            if index == 0 {
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                ("1" as NSString).draw(in: CGRect(x: guideX - 7, y: fieldFrame.minY - 16, width: 14, height: 13),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 11),
                        .foregroundColor: isActiveGuide ? activeColor : guideColor, .paragraphStyle: style])
            }
        }

        let targetPath = UIBezierPath()
        targetPath.move(to: CGPoint(x: preview.targetX, y: fieldFrame.minY - 4))
        targetPath.addLine(to: CGPoint(x: preview.targetX, y: fieldFrame.maxY + 4))
        activeColor.withAlphaComponent(isAligned ? 0.88 : 0.60).setStroke()
        targetPath.lineWidth = isAligned ? 2.0 : 1.3
        targetPath.lineCapStyle = .round
        targetPath.stroke()
    }

    private func drawSavedMeasureRhythmicNotation(
        _ measure: LeadSheetMeasureLayout,
        savedRhythmicInk: [UUID: LeadSheetSavedRhythmicInkIndex.Entry]
    ) {
        guard let sourceMeasureID = measure.sourceMeasureID else {
            return
        }

        if interactionMode.allowsDirectRhythmicNotationInk,
           selectedMeasureID == sourceMeasureID {
            return
        }

        guard let savedInk = savedRhythmicInk[sourceMeasureID] else {
            return
        }

        LeadSheetSavedInkRenderer.drawRhythmicNotationInk(
            savedInk.drawingData,
            coordinateSpace: savedInk.coordinateSpace,
            in: measure
        )
    }

    private func selectedMeasureLayout() -> LeadSheetMeasureLayout? {
        guard let selectedMeasureID else {
            return nil
        }

        return measureLayout(for: selectedMeasureID)
    }

    private func selectedDisplayMeasureLayout() -> LeadSheetMeasureLayout? {
        guard let selectedMeasureID,
              let pageLayout else {
            return nil
        }

        for system in pageLayout.systems {
            if let measure = system.measures.first(where: { $0.sourceMeasureID == selectedMeasureID }) {
                return displayMeasureLayout(measure, in: system)
            }
        }

        return nil
    }

    private var showsSelectedMeasureResizeHandles: Bool {
        interactionMode.showsMeasureResizeHandles
            && selectedMeasureID != nil
            && selectedChordID == nil
            && selectedCommittedBarlineMeasureID == nil
            && selectedCueTextID == nil
            && selectedRoadmapMarkerID == nil
            && selectedEndingSpanID == nil
    }

    private func displayMeasureLayout(
        _ measure: LeadSheetMeasureLayout,
        in system: LeadSheetSystemLayout
    ) -> LeadSheetMeasureLayout {
        guard let pageLayout else {
            return measure
        }

        let renderedMeasure = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(
            measure,
            in: system,
            paperFrame: pageLayout.paperFrame(for: system),
            layoutStyle: chart.layoutStyle
        )
        let displayMeasure = LeadSheetMeasureResizeGeometry.editableMeasureLayout(
            renderedMeasure,
            layoutStyle: chart.layoutStyle
        )
        return displayMeasureResizePreviewLayout(displayMeasure)
    }

    private func displayMeasureResizePreviewLayout(
        _ measure: LeadSheetMeasureLayout
    ) -> LeadSheetMeasureLayout {
        guard let activeMeasureResizeDrag,
              let previewFrame = activeMeasureResizeDrag.currentPreview?.frame(for: measure.sourceMeasureID)
                ?? (activeMeasureResizeDrag.measureID == measure.sourceMeasureID
                    ? activeMeasureResizeDrag.currentFrame
                    : nil) else {
            return measure
        }

        let deltaX = previewFrame.minX - measure.frame.minX
        let widthDelta = previewFrame.width - measure.frame.width
        var previewMeasure = measure
        previewMeasure.frame = previewFrame
        previewMeasure.staffFrame.origin.x += deltaX
        previewMeasure.staffFrame.size.width = max(1, previewMeasure.staffFrame.width + widthDelta)
        previewMeasure.chordBandFrame.origin.x += deltaX
        previewMeasure.chordBandFrame.size.width = max(1, previewMeasure.chordBandFrame.width + widthDelta)
        previewMeasure.writableFrame.origin.x += deltaX
        previewMeasure.writableFrame.size.width = max(1, previewMeasure.writableFrame.width + widthDelta)
        previewMeasure.trailingBarlineFrame = previewMeasure.trailingBarlineFrame.offsetBy(
            dx: previewFrame.maxX - measure.frame.maxX,
            dy: 0
        )
        return previewMeasure
    }

    private func simpleRowGroupAffordance() -> LeadSheetSimpleRowGroupAffordance? {
        LeadSheetSimpleRowGroupAffordanceGeometry.affordance(
            for: selectedMeasureID,
            in: pageLayout,
            layoutStyle: chart.layoutStyle
        )
    }

    private func measureAndSystemLayout(
        for measureID: UUID
    ) -> (measure: LeadSheetMeasureLayout, system: LeadSheetSystemLayout)? {
        for system in pageLayout?.systems ?? [] {
            if let measure = system.measures.first(where: { $0.sourceMeasureID == measureID }) {
                return (measure, system)
            }
        }

        return nil
    }

    private func measureLayout(for measureID: UUID) -> LeadSheetMeasureLayout? {
        measureAndSystemLayout(for: measureID)?.measure
    }

    private func measureResizeDisplayedToManualWidthScale(
        rowMeasures: [LeadSheetMeasureResizeMeasureSnapshot],
        in system: LeadSheetSystemLayout
    ) -> CGFloat {
        guard chart.layoutStyle == .simpleChordSheet || chart.layoutStyle == .rhythmSectionSheet,
              let pageLayout else {
            return 1
        }

        return LeadSheetMeasureResizeGeometry.displayedToManualWidthScale(
            rowMeasures: rowMeasures,
            chart: chart,
            maxSystemWidth: max(1, pageLayout.paperFrame(for: system).width - 68)
        )
    }

    private func canvasScreenPointsPerDisplayedPoint() -> CGFloat {
        let origin = convert(CGPoint.zero, to: window)
        let unitX = convert(CGPoint(x: 1, y: 0), to: window)
        return max(0.0001, hypot(unitX.x - origin.x, unitX.y - origin.y))
    }

    private func measureResizeTransaction(
        for measureID: UUID,
        edge: ActiveMeasureResizeDrag.Edge,
        in system: LeadSheetSystemLayout
    ) -> LeadSheetMeasureResizeTransaction? {
        let snapshots = system.measures.compactMap { measure -> LeadSheetMeasureResizeMeasureSnapshot? in
            guard let sourceMeasureID = measure.sourceMeasureID else {
                return nil
            }

            let editableMeasure = LeadSheetMeasureResizeGeometry.editableMeasureLayout(
                measure,
                layoutStyle: chart.layoutStyle
            )
            return LeadSheetMeasureResizeMeasureSnapshot(
                measureID: sourceMeasureID,
                frame: editableMeasure.frame
            )
        }
        let evenDivisionCommitManualWidths: [UUID: CGFloat]
        if chart.layoutStyle == .simpleChordSheet,
           let pageLayout {
            evenDivisionCommitManualWidths = LeadSheetSimpleChordRowEqualizationPolicy.manualLayoutWidths(
                for: system,
                in: pageLayout,
                chart: chart
            )
        } else if chart.layoutStyle == .rhythmSectionSheet,
                  let pageLayout {
            evenDivisionCommitManualWidths = LeadSheetRhythmSectionRowEqualizationPolicy.manualLayoutWidths(
                for: system,
                in: pageLayout,
                chart: chart
            )
        } else {
            evenDivisionCommitManualWidths = [:]
        }

        let displayedToManualWidthScale = measureResizeDisplayedToManualWidthScale(
            rowMeasures: snapshots,
            in: system
        )
        return LeadSheetMeasureResizeTransaction(
            selectedMeasureID: measureID,
            edge: edge,
            rowMeasures: snapshots,
            displayedToManualWidthScale: displayedToManualWidthScale,
            evenDivisionCommitManualWidths: evenDivisionCommitManualWidths,
            screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint(),
            baselineCommitManualWidths: LeadSheetMeasureResizeGeometry.baselineManualWidthsForPrecisionEdit(
                rowMeasures: snapshots,
                chart: chart,
                displayedToManualWidthScale: displayedToManualWidthScale
            )
        )
    }

    @discardableResult
    func beginMeasureResizeTouch(at location: CGPoint, touchType: UITouch.TouchType) -> Bool {
        guard activeMeasureResizeDrag == nil else { return false }
        clearMeasureResizeTouch()
        guard !isInteractionSuspended,
              LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(touchType: touchType,
                interactionMode: interactionMode, environment: inputEnvironment),
              allowsRenderedEditTouch(touchType),
              let drag = measureResizeHandleHitTarget(at: location) else { return false }
        if drag.paperRowFrame != nil, !chart.usesPaperMeasureLayout {
            guard let pageLayout, let rows = paperMeasureAdoptionRows(in: pageLayout) else { return false }
            legacyPaperMeasureResizeRows = rows
        }
        // Preserve the contacted measure and edge while UIKit waits for its
        // pan threshold. The current Pencil point may have left this grip.
        admittedMeasureResizeDrag = drag
        measureResizeTouchStart = location
        return true
    }

    private var hasValidMeasureResizeAdmission: Bool {
        guard !isInteractionSuspended, showsSelectedMeasureResizeHandles,
              let drag = admittedMeasureResizeDrag, measureResizeTouchStart != nil else { return false }
        // A deliberate selection change cancels a pending grip. Do not route
        // the old contact to the newly selected measure or reopen selection UI.
        return selectedMeasureID == drag.measureID && chart.measure(id: drag.measureID) != nil
    }

    private func clearMeasureResizeTouch() {
        admittedMeasureResizeDrag = nil
        measureResizeTouchStart = nil
        legacyPaperMeasureResizeRows = nil
    }

    private func measureResizeTranslationX(for recognizer: UIPanGestureRecognizer) -> CGFloat {
        guard let start = measureResizeTouchStart else { return 0 }
        return recognizer.location(in: self).x - start.x
    }

    private func measureResizeHandleHitTarget(at location: CGPoint) -> ActiveMeasureResizeDrag? {
        guard showsSelectedMeasureResizeHandles,
              let hitTarget = renderedEditDragTarget(at: location),
              case .measure(let measureID) = hitTarget.objectID,
              let measureAndSystem = measureAndSystemLayout(for: measureID),
              let pageLayout else { return nil }
        let edge: ActiveMeasureResizeDrag.Edge
        switch hitTarget.action {
        case .resizeLeft: edge = .left
        case .resizeRight: edge = .right
        default: return nil
        }
        let measure = measureAndSystem.measure
        let system = measureAndSystem.system
        let rendered = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(measure,
            in: system, paperFrame: pageLayout.paperFrame(for: system), layoutStyle: chart.layoutStyle)
        let displayed = LeadSheetMeasureResizeGeometry.editableMeasureLayout(rendered, layoutStyle: chart.layoutStyle)
        if measure.usesPaperMeasureLayout, let rowFrame = system.paperWritingFrame {
            return ActiveMeasureResizeDrag(measureID: measureID, edge: edge,
                initialWidth: displayed.frame.width, initialFrame: displayed.frame,
                currentFrame: displayed.frame, paperRowFrame: rowFrame)
        }
        let transaction = measureResizeTransaction(for: measureID, edge: edge, in: system)
        if chart.layoutStyle == .simpleChordSheet || chart.layoutStyle == .rhythmSectionSheet,
           let rowFrame = paperMeasureResizeAdoptionFrame(for: system, in: pageLayout) {
            let visible = system.measures.compactMap { source -> LeadSheetMeasureResizeMeasureSnapshot? in
                guard let id = source.sourceMeasureID else { return nil }
                let rendered = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(source,
                    in: system, paperFrame: pageLayout.paperFrame(for: system), layoutStyle: chart.layoutStyle)
                let editable = LeadSheetMeasureResizeGeometry.editableMeasureLayout(rendered, layoutStyle: chart.layoutStyle)
                return LeadSheetMeasureResizeMeasureSnapshot(measureID: id, frame: editable.frame)
            }
            if LeadSheetMeasureResizeGeometry.requiresPaperLayoutForResize(of: measureID,
                edge: edge, displayedRowMeasures: visible, transaction: transaction, availableRowFrame: rowFrame) {
                return ActiveMeasureResizeDrag(measureID: measureID, edge: edge,
                    initialWidth: displayed.frame.width, initialFrame: displayed.frame,
                    currentFrame: displayed.frame, paperRowFrame: rowFrame)
            }
        }
        return ActiveMeasureResizeDrag(measureID: measureID, edge: edge,
            initialWidth: displayed.frame.width, initialFrame: displayed.frame,
            currentFrame: displayed.frame, transaction: transaction,
            currentPreview: transaction?.preview(for: 0))
    }

    private func shouldDrawChordEditOverlay(for chordLayout: LeadSheetChordLayout) -> Bool {
        LeadSheetChordObjectInteractionPolicy.shouldDrawBox(
            for: chordLayout.id,
            selectedChordID: selectedChordID,
            activeMoveChordID: activeChordMoveDrag?.chordID ?? activeChordResizeDrag?.chordID,
            drawsAllBoxes: interactionMode.drawsAllChordObjectEditBoxes
        )
    }

    private func shouldDrawChordEditControls(for chordLayout: LeadSheetChordLayout) -> Bool {
        LeadSheetChordObjectInteractionPolicy.shouldDrawControls(
            for: chordLayout.id,
            selectedChordID: selectedChordID,
            activeMoveChordID: activeChordMoveDrag?.chordID ?? activeChordResizeDrag?.chordID,
            drawsAllControls: interactionMode.drawsAllChordObjectEditControls
        )
    }

    private func chordEditHitTarget(at location: CGPoint) -> ChordEditHitTarget? {
        guard interactionMode.allowsChordObjectEditing,
              let pageLayout else {
            return nil
        }

        return LeadSheetChordObjectInteractionPolicy.resolvedTapTarget(
            LeadSheetChordEditOverlayGeometry.hitTarget(at: location, in: pageLayout,
                selectedChordID: selectedChordID,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint()),
            selectedChordID: selectedChordID,
            requiresSelectionBeforeAction: interactionMode.requiresChordSelectionBeforeObjectActions
        )
    }

    private func renderedEditSelectionState() -> RenderedEditSelectionState {
        if let selectedEndingSpanID {
            return RenderedEditSelectionState(selectedObjectID: .endingSpan(selectedEndingSpanID))
        }
        if let selectedCommittedBarline {
            return RenderedEditSelectionState(selectedObjectID: selectedCommittedBarline.objectID)
        }

        if let selectedCueTextID {
            return RenderedEditSelectionState(selectedObjectID: .cueText(selectedCueTextID))
        }

        if let selectedRoadmapMarkerID {
            return RenderedEditSelectionState(selectedObjectID: .roadmapMarker(selectedRoadmapMarkerID))
        }

        if let selectedChordID {
            return RenderedEditSelectionState(selectedObjectID: .chord(selectedChordID))
        }

        if let selectedMeasureID {
            return RenderedEditSelectionState(selectedObjectID: .measure(selectedMeasureID))
        }

        return RenderedEditSelectionState()
    }

    private func renderedEditTapProviders() -> [any RenderedEditHitTargetProvider] {
        var providers = [any RenderedEditHitTargetProvider]()

        if interactionMode.allowsChordInkEditing || interactionMode.allowsChordObjectEditing {
            providers.append(CommittedChordBarlineRenderedEditHitTargetProvider())
        }

        if interactionMode.allowsCueTextEditing {
            providers.append(CueTextRenderedEditHitTargetProvider())
        }

        if interactionMode == .browse {
            providers.append(DoubleBarlineRenderedEditHitTargetProvider())
            providers.append(RoadmapMarkerRenderedEditHitTargetProvider())
        }

        if interactionMode.allowsChordObjectEditing {
            providers.append(ChordRenderedEditHitTargetProvider())
        }

        if interactionMode == .browse {
            providers.append(RepeatSpanRenderedEditHitTargetProvider())
            providers.append(EndingSpanRenderedEditHitTargetProvider())
            providers.append(TimeSignatureRenderedEditHitTargetProvider())
        }

        if interactionMode.allowsMeasureSelection {
            providers.append(MeasureRenderedEditHitTargetProvider())
        }

        if interactionMode.allowsHeaderAuthoringSelection {
            providers.append(HeaderRenderedEditHitTargetProvider())
        }

        return providers
    }

    private func renderedEditContext() -> RenderedEditContext? {
        guard let pageLayout else {
            return nil
        }

        let committedBarlineMeasures = (interactionMode.allowsChordInkEditing || interactionMode.allowsChordObjectEditing)
            ? deletableCommittedChordBarlineMeasures(in: pageLayout)
            : []

        return RenderedEditContext(
            pageLayout: pageLayout,
            layoutStyle: chart.layoutStyle,
            selection: renderedEditSelectionState(),
            committedChordBarlineMeasures: committedBarlineMeasures,
            screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint(),
            allowsUnselectedChordMove: interactionMode == .browse,
            allowsSelectedMeasureMove: interactionMode == .browse
        )
    }

    private func renderedEditTapTarget(at location: CGPoint) -> RenderedEditHitTarget? {
        if let placement = annotationPositionTarget(at: location, action: .select) { return placement }
        guard let context = renderedEditContext() else {
            return nil
        }

        return RenderedEditRouter(providers: renderedEditTapProviders())
            .tapTarget(at: location, in: context)
    }

    private func renderedEditDragTarget(at location: CGPoint) -> RenderedEditHitTarget? {
        if let placement = annotationPositionTarget(at: location, action: .moveVertically) { return placement }
        guard let context = renderedEditContext() else {
            return nil
        }

        return RenderedEditRouter(providers: renderedEditTapProviders())
            .dragTarget(at: location, in: context)
    }

    private func renderedEditDragState(at location: CGPoint) -> RenderedEditDragState? {
        guard let target = renderedEditDragTarget(at: location) else {
            return nil
        }

        return RenderedEditDragState(target: target, startLocation: location)
    }

    private func chordMoveHitTarget(at location: CGPoint) -> ChordEditHitTarget? {
        guard interactionMode.allowsChordObjectEditing,
              let pageLayout else {
            return nil
        }

        return LeadSheetChordObjectInteractionPolicy.resolvedMoveTarget(
            LeadSheetChordEditOverlayGeometry.moveHitTarget(at: location, in: pageLayout,
                selectedChordID: selectedChordID,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint()),
            selectedChordID: selectedChordID,
            requiresSelectionBeforeMove: false
        )
    }

    private func chordResizeHitTarget(at location: CGPoint) -> ChordEditHitTarget? {
        guard interactionMode.allowsChordObjectEditing,
              let pageLayout else {
            return nil
        }

        return LeadSheetChordEditOverlayGeometry.resizeHitTarget(
            at: location,
            in: pageLayout,
            selectedChordID: selectedChordID,
            screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint()
        )
    }

    private func chordReviewHitTarget(at location: CGPoint) -> ChordEditHitTarget? {
        guard interactionMode.allowsChordObjectEditing,
              let pageLayout else {
            return nil
        }

        // Correction is a double tap on the rendered glyph itself. Padded
        // single-tap controls can cover an entire narrow C/G; their precedence
        // must not make that visible chord impossible to correct.
        for system in pageLayout.systems.reversed() {
            for measure in system.measures.reversed() {
                guard let measureID = measure.sourceMeasureID else { continue }
                for chord in measure.chordLayouts.reversed() where chord.frame.contains(location) {
                    // A selected X can be drawn over another row. Its visible
                    // circle owns the tap, while the surrounding glyph still
                    // accepts double-tap correction.
                    if LeadSheetChordEditOverlayGeometry.selectedDeleteHitTarget(at: location, in: pageLayout,
                        selectedChordID: selectedChordID,
                        screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint()) != nil { return nil }
                    return ChordEditHitTarget(measureID: measureID, chordID: chord.id, action: .review)
                }
            }
        }
        return nil
    }

    private enum EditableOverlayHitTarget {
        case draftBarline(ChordDraftBarlineHitTarget)
        case draftEnding(UUID)
        case rendered(RenderedEditHitTarget)
    }

    private func editableOverlayHitTarget(at location: CGPoint) -> EditableOverlayHitTarget? {
        if let endingID = chordDraftEndingHitTarget(at: location) {
            return .draftEnding(endingID)
        }
        if let draftBarlineTarget = chordDraftBarlineHitTarget(at: location) {
            return .draftBarline(draftBarlineTarget)
        }

        if let renderedTarget = renderedEditTapTarget(at: location) {
            return .rendered(renderedTarget)
        }

        return nil
    }

    private func committedChordBarlineHitTarget(at location: CGPoint) -> CommittedChordBarlineHitTarget? {
        guard (interactionMode.allowsChordInkEditing || interactionMode.allowsChordObjectEditing),
              let pageLayout else {
            return nil
        }

        return LeadSheetCommittedChordBarlineOverlayGeometry.hitTarget(
            at: location,
            measures: deletableCommittedChordBarlineMeasures(in: pageLayout),
            selectedMeasureID: selectedCommittedBarlineMeasureID,
            layoutStyle: chart.layoutStyle
        )
    }

    private func chordDraftBarlineHitTarget(at location: CGPoint) -> ChordDraftBarlineHitTarget? {
        guard manualRenderWithPreview, interactionMode.allowsChordInkEditing,
              let pageLayout,
              !chordPreviewState.draftBarlines.isEmpty else {
            return nil
        }

        return ChordDraftBarlineOverlayGeometry.hitTarget(
            at: location,
            barlines: chordPreviewState.draftBarlines,
            laneFrameForBarline: { [weak self] barline in
                self?.chordDraftLaneFrame(for: barline, in: pageLayout)
            },
            selectedBarlineID: selectedDraftBarlineID,
            sourceOrigin: LeadSheetActiveInkScope.chordWritingFrame(for: pageLayout).origin
        )
    }

    private func chordDraftEndingHitTarget(at location: CGPoint) -> UUID? {
        guard interactionMode.allowsChordInkEditing, inkToolMode == .write,
              !isInteractionSuspended, let pageLayout else { return nil }
        let origin = LeadSheetActiveInkScope.chordWritingFrame(for: pageLayout).origin
        return chordPreviewState.draftEndings.first { ending in
            ChordDraftEndingPresentationPolicy.reviewHitFrame(for: ending, sourceOrigin: origin)?
                .contains(location) == true
        }?.id
    }

    private func roadmapMarkerLayouts() -> [LeadSheetRoadmapMarkerLayout] {
        pageLayout?.systems.flatMap(\.roadmapMarkerLayouts) ?? []
    }

    private func cueTextLayouts() -> [LeadSheetCueTextLayout] {
        pageLayout?.systems.flatMap { system in
            system.measures.flatMap(\.cueTextLayouts)
        } ?? []
    }

    private func cueTextControlBounds(for cue: LeadSheetCueTextLayout) -> CGRect {
        let point = CGPoint(x: cue.frame.midX, y: cue.frame.midY)
        return pageLayout?.pages.first(where: { $0.frame.contains(point) })?.frame ?? bounds
    }

    private func cueTextEditHitTarget(at location: CGPoint) -> CueTextEditHitTarget? {
        guard interactionMode.allowsCueTextEditing else {
            return nil
        }

        return LeadSheetCueTextEditOverlayGeometry.hitTarget(
            at: location,
            in: cueTextLayouts(),
            selectedCueTextID: selectedCueTextID,
            controlBounds: cueTextLayouts().first(where: { $0.id == selectedCueTextID })
                .map { cueTextControlBounds(for: $0) }
        )
    }

    private func cueTextMoveHitTarget(at location: CGPoint) -> LeadSheetCueTextLayout? {
        guard interactionMode.allowsCueTextEditing else {
            return nil
        }

        return LeadSheetCueTextEditOverlayGeometry.moveHitTarget(
            at: location,
            in: cueTextLayouts()
        )
    }

    private func roadmapMarkerEditHitTarget(at location: CGPoint) -> RoadmapMarkerEditHitTarget? {
        guard interactionMode == .browse else {
            return nil
        }

        return LeadSheetRoadmapMarkerEditOverlayGeometry.hitTarget(
            at: location,
            in: roadmapMarkerLayouts(),
            selectedMarkerID: selectedRoadmapMarkerID
        )
    }

    private func roadmapMarkerMoveHitTarget(at location: CGPoint) -> LeadSheetRoadmapMarkerLayout? {
        guard interactionMode == .browse else {
            return nil
        }

        return LeadSheetRoadmapMarkerEditOverlayGeometry.moveHitTarget(
            at: location,
            in: roadmapMarkerLayouts()
        )
    }

    private func roadmapMarkerHitTarget(at location: CGPoint) -> LeadSheetRoadmapMarkerLayout? {
        guard let pageLayout else {
            return nil
        }

        for system in pageLayout.systems.reversed() {
            for markerLayout in system.roadmapMarkerLayouts.reversed() {
                if LeadSheetRoadmapMarkerEditOverlayGeometry.editHitFrame(for: markerLayout).contains(location) {
                    return markerLayout
                }
            }
        }

        return nil
    }

    private func cueTextHitTarget(at location: CGPoint) -> LeadSheetCueTextLayout? {
        LeadSheetCueTextEditOverlayGeometry.bodyHitTarget(at: location, in: cueTextLayouts())
    }

    @discardableResult
    func beginCueTextPressTouch(at location: CGPoint, touchType: UITouch.TouchType) -> Bool {
        guard !cueTextPressIsActive else { return false }
        admittedCueTextPressDrag = nil
        guard !isInteractionSuspended, interactionMode.allowsCueTextEditing,
              LeadSheetObjectMoveTouchPolicy.allowsMovePan(touchType: touchType,
                startsOnMoveTarget: true, environment: inputEnvironment),
              let pageLayout else { return false }
        let cues = cueTextLayouts()
        // A hold grabs the visible text or its existing selected box. The
        // generous tap halo and neighboring edit controls are not grab areas.
        let visible = cues.filter { $0.frame.contains(location) }
        let candidates = visible.isEmpty ? cues.filter {
            $0.id == selectedCueTextID && LeadSheetCueTextEditOverlayGeometry.editFrame(for: $0).contains(location)
        } : visible
        guard let cue = LeadSheetCueTextEditOverlayGeometry.bodyHitTarget(at: location, in: candidates),
              let drag = ActiveCueTextMoveDrag(cueTextID: cue.id, chart: chart,
                pageLayout: pageLayout, pageSize: bounds.size, startLocation: location,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint()) else { return false }
        admittedCueTextPressDrag = drag
        return true
    }

    @objc
    func handleCueTextPressGesture(_ recognizer: UILongPressGestureRecognizer) {
        if recognizer.state == .began {
            guard activeCueTextMoveDrag == nil, var drag = admittedCueTextPressDrag else { return }
            let location = recognizer.location(in: self)
            // Touchdown identifies the cue. Translation starts when the hold
            // takes effect so Pencil drift during the hold does not move it.
            drag.startLocation = location
            cueTextPressIsActive = true
            renderedEditTapIntent.cancelForDrag()
            handleCueTextMove(state: .began, location: location, admittedDrag: drag)
            if activeCueTextMoveDrag == nil { cueTextPressIsActive = false }
        } else if cueTextPressIsActive {
            handleCueTextMove(state: recognizer.state, location: recognizer.location(in: self), admittedDrag: nil)
        }
        if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
            cueTextPressIsActive = false
            admittedCueTextPressDrag = nil
        }
    }

    private func refreshCueTextAccessibility() {
        let cues = interactionMode.allowsCueTextEditing && !isInteractionSuspended ? cueTextLayouts() : []
        while cueTextAccessibilityViews.count > cues.count {
            cueTextAccessibilityViews.removeLast().removeFromSuperview()
        }
        while cueTextAccessibilityViews.count < cues.count {
            let view = LeadSheetCueTextAccessibilityView()
            cueTextAccessibilityViews.append(view)
            addSubview(view)
        }
        for (view, cue) in zip(cueTextAccessibilityViews, cues) {
            view.frame = cue.frame
            view.accessibilityLabel = "Text cue, \(cue.text)"
            view.accessibilityIdentifier = "cue-text.\(cue.id.uuidString.lowercased())"
            view.activation = { [weak self] in
                guard let self, let cue = self.chart.cueText(id: cue.id) else { return false }
                self.selectCueTextFromCanvas(cue)
                return true
            }
            view.adjustment = { [weak self] dx, dy in
                self?.moveCueTextAccessibly(cue.id, dx: dx, dy: dy) ?? false
            }
        }
    }

    private func moveCueTextAccessibly(_ id: UUID, dx: CGFloat, dy: CGFloat) -> Bool {
        guard !isInteractionSuspended, interactionMode.allowsCueTextEditing,
              activeCueTextMoveDrag == nil, let pageLayout,
              let cue = cueTextLayouts().first(where: { $0.id == id }) else { return false }
        let start = CGPoint(x: cue.frame.midX, y: cue.frame.midY)
        guard var drag = ActiveCueTextMoveDrag(cueTextID: id, chart: chart, pageLayout: pageLayout,
            pageSize: bounds.size, startLocation: start,
            screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint()) else { return false }
        LeadSheetCueTextMoveDragPolicy.update(&drag, at: CGPoint(x: start.x + dx, y: start.y + dy))
        LeadSheetCueTextMoveDragPolicy.finish(&drag)
        var updated = chart
        guard LeadSheetCueTextMoveDragPolicy.commit(drag, in: &updated) else { return false }
        applyUpdatedChart(updated, reason: .moveCueText)
        return true
    }

    @discardableResult
    func beginRenderedObjectMoveTouch(at location: CGPoint, touchType: UITouch.TouchType) -> Bool {
        guard !isInteractionSuspended, allowsRenderedEditTouch(touchType) else { return false }
        let drag = renderedEditDragState(at: location)
        let articulation = drag?.target.action != .moveVertically && freeInkArticulationHit(at: location) != nil
        guard LeadSheetObjectMoveTouchPolicy.allowsMovePan(touchType: touchType,
            startsOnMoveTarget: articulation || drag != nil, environment: inputEnvironment) else {
            clearRenderedObjectMoveTouch()
            return false
        }
        renderedObjectMoveTouchStart = location
        renderedObjectMoveAdmittedDrag = drag
        admittedChordResizeDrag = nil
        admittedCueTextMoveDrag = nil
        if let target = drag?.target, target.action == .move,
           case .cueText(let cueID) = target.objectID, let pageLayout {
            admittedCueTextMoveDrag = ActiveCueTextMoveDrag(cueTextID: cueID,
                chart: chart, pageLayout: pageLayout, pageSize: bounds.size, startLocation: location,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint())
        }
        if let target = drag?.target, case .chord(let chordID) = target.objectID,
           target.action == .resizeLeading || target.action == .resizeTrailing,
           let pageLayout, let glyph = chordLayout(for: chordID, in: pageLayout) {
            // The grip owns this immutable chord/frame snapshot from Pencil
            // contact, before the pan threshold or a selection/layout echo.
            admittedChordResizeDrag = ActiveChordResizeDrag(chordID: chordID,
                sourcePageLayout: pageLayout,
                edge: target.action == .resizeLeading ? .leading : .trailing,
                initialFrame: glyph.frame, currentFrame: glyph.frame, startLocation: location,
                initialHorizontalScale: glyph.horizontalCompressionScale,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint())
        }
        renderedObjectMoveStartsOnFreeInkArticulation = articulation
        return true
    }

    private func clearRenderedObjectMoveTouch() {
        renderedObjectMoveTouchStart = nil
        renderedObjectMoveAdmittedDrag = nil
        admittedChordResizeDrag = nil
        admittedCueTextMoveDrag = nil
        renderedObjectMoveStartsOnFreeInkArticulation = false
    }

    private func cancelRenderedObjectGesture() {
        cueTextPressIsActive = false
        admittedCueTextPressDrag = nil
        clearRenderedObjectMoveTouch()
        renderedEditTapIntent.cancelForDrag()
        activeChordMoveDrag = nil
        cancelPaperMeasureMove()
        activeChordResizeDrag = nil
        activeMeasureResizeDrag = nil
        clearMeasureResizeTouch()
        activeCueTextMoveDrag = nil
        activeRoadmapMarkerEditDrag = nil
        cancelAnnotationPositionDrag()
        cancelEndingEditDrag()
        cancelFreeInkArticulationDrag()
        unlockParentScrollForChordMove()
        setNeedsDisplay()
    }

    private func renderedObjectMoveStartLocation(for recognizer: UIPanGestureRecognizer) -> CGPoint {
        renderedObjectMoveTouchStart ?? panStartLocation(for: recognizer)
    }

    func beginRenderedEditTap(at location: CGPoint, touchType: UITouch.TouchType = .pencil) {
        guard allowsRenderedEditTouch(touchType) else { return }
        renderedEditTapIntent.begin(target: renderedEditTapTarget(at: location), startLocation: location,
            screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint(),
            maximumScreenMovement: touchType == .pencil ? 4 : 6)
    }

    private func panStartLocation(for recognizer: UIPanGestureRecognizer) -> CGPoint {
        let location = recognizer.location(in: self)
        let translation = recognizer.translation(in: self)
        return CGPoint(
            x: location.x - translation.x,
            y: location.y - translation.y
        )
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        guard canvasView === pageInkCanvasView else { return }
        if interactionMode.allowsChordInkEditing, inkToolMode == .write, chordContactBaseline == nil {
            beginChordContact(observedContact: false)
        }
        consumedChordSource = nil
        beginFreeInkInput()
        pencilKitToolActive = true
        if activeInkAuthoringSessionRole() == .chord {
            // Invalidate a deadline even before PencilKit sends the first
            // drawing-change callback for this stroke.
            chordDraftRenderCoordinator?.lastInputAt = Date()
            chordDraftRenderCoordinator?.renderSessionReadyAt = nil
            publishAutomaticChordActivity(phase: .waiting)
        }
        beginChordInkEvaluationInputIfNeeded()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        guard canvasView === pageInkCanvasView else { return }
        pencilKitToolActive = false
        if chordContactBaseline != nil {
            guard !pageInkCanvasView.chordContact.isDown else { return }
            finishChordContact(cancelled: canvasView.drawingGestureRecognizer.state == .cancelled)
            return
        }
        finishInkToolUse(canvasView)
    }

    private func resetChordContact() {
        pendingChordDelivery?.cancel()
        pendingChordDelivery = nil
        chordContactBaseline = nil
        deferredChordReceipt = nil
    }

    private func beginChordContact(observedContact: Bool) {
        pendingChordDelivery?.cancel()
        pendingChordDelivery = nil
        // A delayed PencilKit echo may already contain an exact consumed
        // original. Remember only a pre-existing match. Even at first contact
        // assigning a cleaned drawing could interrupt the *next* stroke.
        var baseline = activeCanvasStrokeCount
        if let receipt = consumedChordSource {
            let drawing = pageInkCanvasView.drawing
            baseline = drawing.strokes.count
            if baseline > activeCanvasStrokeCount,
               receipt.source.removingReappearedSource(from: drawing) != nil {
                deferredChordReceipt = receipt
            }
        }
        chordContactBaseline = (baseline, inkDrawingRevision, observedContact)
    }

    private func finishChordContact(cancelled: Bool, deliveringChange: Bool = false) {
        guard let baseline = chordContactBaseline else { return }
        // Tool activity by itself can end without a new touch. Only wait for a
        // late append if the canvas actually observed a writing contact.
        if !cancelled, baseline.observedContact, baseline.count > 0, baseline.revision == inkDrawingRevision,
           pageInkCanvasView.drawing.strokes.count == baseline.count, pendingChordDelivery == nil {
            // PencilKit ended the tool without publishing an append. Protect
            // the tail from an already-mature prefix until drawingDidChange.
            // An unchanged/cancelled tap must also release the pending render.
            pendingChordDelivery = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self, !self.pencilKitToolActive,
                      !self.pageInkCanvasView.chordContact.isDown else { return }
                self.finishChordContact(cancelled: true)
            }
            return
        }
        let receipt = deferredChordReceipt
        resetChordContact()
        if let receipt {
            consumedChordSource = receipt
            reconcileConsumedChordSourceIfNeeded(in: pageInkCanvasView)
            consumedChordSource = nil
        }
        if deliveringChange || receipt != nil {
            // The contact is closed. Record the actual drawing before
            // publishing a new render deadline for the earlier source.
            canvasViewDrawingDidChange(pageInkCanvasView)
        }
        finishInkToolUse(pageInkCanvasView)
    }

    private func finishInkToolUse(_ canvasView: PKCanvasView) {
        freeInkStabilizer.end()
        if settleFreeInkIfReady() {
            // Record the settled geometry before a deferred rotation or save
            // reads the canvas, even if PencilKit sends no further callback.
            canvasViewDrawingDidChange(canvasView)
        } else {
            scheduleAutomaticFreeInkArticulation()
        }
        let resumesDeferredGeometry = hasDeferredActiveInkGeometrySync
        if resumesDeferredGeometry {
            // The completed stroke still belongs to the old canvas geometry.
            // Apply the latest layout to the whole resident drawing before any
            // subsequent stroke or recognition request can use the new frame.
            syncPageInkCanvas()
            hasDeferredActiveInkGeometrySync = false
            scheduleInkSessionWorkAfterDrawingChange(
                strokeCount: activeCanvasStrokeCount,
                activeRole: activeInkAuthoringSessionRole()
            )
        }
        // PencilKit may already own the new stroke without having sent
        // drawingDidChange. Reconcile it now, before the next touchesBegan
        // can cancel queued work. A later delegate still owns any revisions.
        let deliveredAtLift = !resumesDeferredGeometry && !isSyncingInkCanvasFromModel
            && usesIncrementalChordRecognition && activeInkAuthoringSessionRole() == .chord
            && canvasView.drawing.strokes.count > activeCanvasStrokeCount
        if deliveredAtLift { canvasViewDrawingDidChange(canvasView) }
        if activeInkAuthoringSessionRole() == .chord {
            chordDraftRenderCoordinator?.lastInputAt = Date()
            publishAutomaticChordActivity(phase: activeCanvasStrokeCount == 0 ? .empty : .reading)
        }
        if !resumesDeferredGeometry, !deliveredAtLift,
           activeInkAuthoringSessionRole() == .chord,
           (!manualRenderWithPreview || (HandwritingPersonalizationProductPolicy.isAvailable
                && PersonalInkEvaluationStore.shared.context(chartID: chart.id) != nil)) {
            // PencilKit may deliver a final pressure update after tool end, or
            // none for a cancelled interaction. Recheck the current source;
            // a later drawing callback cancels and replaces this request.
            scheduleInkSessionWorkAfterDrawingChange(strokeCount: activeCanvasStrokeCount, activeRole: .chord,
                                                     atToolLift: true)
        }
        if activeCanvasStrokeCount == 0 {
            publishManualChordPreviewReady(completedManualChordPreview)
        }
    }

    @discardableResult
    private func settleFreeInkIfReady() -> Bool {
        guard !isUsingInkTool, !isSyncingInkCanvasFromModel,
              interactionMode == .freeHand, activeCanvasScopeIdentity == .page, inkToolMode == .write,
              let drawing = freeInkStabilizer.settledDrawing(in: pageInkCanvasView, guide: liveFreeInkGuide) else { return false }
        isSyncingInkCanvasFromModel = true
        pageInkCanvasView.drawing = drawing
        isSyncingInkCanvasFromModel = false
        return true
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isSyncingInkCanvasFromModel else {
            ChordLaneLocalBreadcrumbs.record(
                "canvas_drawing_change_ignored_model_sync",
                fields: [
                    "mode": interactionMode,
                    "strokeCount": activeCanvasStrokeCount
                ]
            )
            return
        }

        if canvasView === pageInkCanvasView {
            if pendingChordDelivery != nil, let baseline = chordContactBaseline,
               !pencilKitToolActive, !pageInkCanvasView.chordContact.isDown,
               canvasView.drawing.strokes.count > baseline.count {
                finishChordContact(cancelled: false, deliveringChange: true)
                return
            }
            settleFreeInkIfReady()
        }
        reconcileConsumedChordSourceIfNeeded(in: canvasView)
        let drawing = canvasView.drawing
        if canvasView === pageInkCanvasView, activeInkAuthoringSessionRole() == .chord {
            chordDraftRenderCoordinator?.lastInputAt = Date()
            chordDraftRenderCoordinator?.structuralMaturity.retainPresentSource(in: drawing)
        }
        let strokes = drawing.strokes
        let strokeCount = strokes.count
        let deliveredAfterLift = !isUsingInkTool && strokeCount > activeCanvasStrokeCount
        updateActiveCanvasStrokeCount(strokeCount)

        handleActiveCanvasDrawingChange(
            eventName: "canvas_drawing_changed",
            drawing: drawing,
            strokeCount: strokeCount,
            lastStroke: strokes.last,
            deliveredAfterLift: deliveredAfterLift
        )
    }

    func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
        guard canvasView === pageInkCanvasView, !isSyncingInkCanvasFromModel,
              !isUsingInkTool else { return }
        liveFreeInkGuide?.didRender(canvasView)
        let revision = inkDrawingRevision
        guard pendingInkRenderingAcknowledgementRevision != revision else { return }
        pendingInkRenderingAcknowledgementRevision = revision
        // Rendering acknowledgements may arrive while UIKit is painting a
        // representable. Keep model callbacks outside that turn, and discard
        // this check if newer input has already established another revision.
        DispatchQueue.main.async { [weak self, weak canvasView] in
            guard let self, let canvasView,
                  self.pendingInkRenderingAcknowledgementRevision == revision else { return }
            self.pendingInkRenderingAcknowledgementRevision = nil
            guard self.inkDrawingRevision == revision, !self.isSyncingInkCanvasFromModel,
                  !self.isUsingInkTool, canvasView === self.pageInkCanvasView else { return }
            if self.settleFreeInkIfReady() {
                self.canvasViewDrawingDidChange(canvasView)
                return
            }
            self.reconcileConsumedChordSourceIfNeeded(in: canvasView)
            let drawing = canvasView.drawing
            let strokes = drawing.strokes
            guard strokes.count != self.activeCanvasStrokeCount else { return }
            self.updateActiveCanvasStrokeCount(strokes.count)
            self.handleActiveCanvasDrawingChange(eventName: "canvas_rendered_source_count_changed",
                drawing: drawing, strokeCount: strokes.count, lastStroke: strokes.last)
        }
    }

    private func recordConsumedChordSource(
        before: PKDrawing, retained: PKDrawing, committedChart: Chart, scope: LeadSheetActiveInkScope
    ) {
        guard case .chords = scope,
              let source = ChordInkConsumedSourceReceipt(before: before, retained: retained) else {
            consumedChordSource = nil
            return
        }
        consumedChordSource = ConsumedChordSource(chart: committedChart, scopeIdentity: scope.identity,
            frame: scope.frame, coordinateSpace: persistedCoordinateSpace(for: scope), source: source)
    }

    private func reconcileConsumedChordSourceIfNeeded(in canvasView: PKCanvasView) {
        guard canvasView === pageInkCanvasView, let receipt = consumedChordSource else { return }
        guard !isUsingInkTool, interactionMode.allowsChordInkEditing,
              chart.id == receipt.chart.id,
              !LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(previousChart: receipt.chart, nextChart: chart),
              let scope = activeInkScope(), case .chords = scope,
              activeCanvasScope?.identity == receipt.scopeIdentity,
              scope.frame == receipt.frame,
              persistedCoordinateSpace(for: scope) == receipt.coordinateSpace else {
            consumedChordSource = nil
            return
        }
        let current = canvasView.drawing
        guard let corrected = receipt.source.removingReappearedSource(from: current) else { return }
        // Correct only exact already-consumed originals, before this delegate
        // can mark them as new handwriting or persist them over the remainder.
        // No timer, redraw guess, extra recognition gate or Free Ink mutation.
        isSyncingInkCanvasFromModel = true
        canvasView.drawing = corrected
        isSyncingInkCanvasFromModel = false
        let resident = canvasView.drawing
        let serialization = LeadSheetPersistentInkColorPolicy.serialization(for: resident)
        inkPersistenceCoordinator.recordPendingPersistedInk(activeInkScope: scope,
            drawingData: serialization.drawingData,
            coordinateSpace: resident.strokes.isEmpty ? nil : persistedCoordinateSpace(for: scope))
        ChordLaneLocalBreadcrumbs.record("reconcile_consumed_chord_source", fields: [
            "beforeStrokes": current.strokes.count,
            "intendedStrokes": corrected.strokes.count,
            "residentStrokes": resident.strokes.count
        ])
    }

    private func handleActiveCanvasDrawingChange(
        eventName: String,
        drawing: PKDrawing,
        strokeCount: Int,
        lastStroke: PKStroke?,
        deliveredAfterLift: Bool = false,
        preservesActiveEraseSpatialIndex: Bool = false
    ) {
        ChordLaneLocalBreadcrumbs.record(
            eventName,
            fields: [
                "mode": interactionMode,
                "strokeCount": strokeCount
            ]
        )
        inkPersistenceCoordinator.recordDrawingChange(strokeCount: strokeCount)
        updateChordInkConfirmOverlayVisibility()

        guard !isSyncingInkCanvasFromModel else {
            return
        }

        if activeCanvasScopeIdentity == .page {
            // A PencilKit edit or manual erase establishes new source geometry.
            // Programmatic layout projections bypass this drawing-change path.
            pageInkReprojectionSource = nil
        }
        advanceInkDrawingRevision(
            invalidatesEraseSpatialIndex: !preservesActiveEraseSpatialIndex
        )
        if !isUsingInkTool {
            scheduleAutomaticFreeInkArticulation()
        }

        let activeRole = activeInkAuthoringSessionRole()
        if activeRole == .chord,
           currentAutomaticChordActivity?.phase == .settled || currentAutomaticChordActivity?.phase == .restored {
            publishAutomaticChordActivity(phase: .reading)
        }
        if let role = activeRole {
            inkAuthoringSessionState.markDirty(role)
        }
        if handleEmptyChordInkDrawingChangeIfNeeded(
            drawing: drawing,
            rawStrokeCount: strokeCount,
            lastStroke: lastStroke,
            activeRole: activeRole
        ) {
            return
        }
        if interactionMode.allowsDirectRhythmicNotationInk {
            clearRhythmicNotationUnreadInkFeedback()
            recordRhythmicNotationDrawingChange()
        }

        scheduleInkSessionWorkAfterDrawingChange(
            strokeCount: strokeCount,
            activeRole: activeRole,
            atToolLift: deliveredAfterLift && !hasDeferredActiveInkGeometrySync
        )
    }

    private func handleEmptyChordInkDrawingChangeIfNeeded(
        drawing: PKDrawing,
        rawStrokeCount: Int,
        lastStroke: PKStroke?,
        activeRole: LeadSheetInkAuthoringSessionRole?
    ) -> Bool {
        guard interactionMode.allowsChordInkEditing,
              activeRole == .chord else {
            return false
        }

        if let lastStroke,
           ChordInkDraftVisibleStrokePolicy.isVisible(lastStroke) {
            return false
        }
        let visibleStrokeCount = ChordInkDraftVisibleStrokePolicy.visibleStrokeCount(
            in: drawing
        )
        guard ChordInkEmptyDraftPreviewPolicy.shouldHandleEmptyChordInk(
            interactionMode: interactionMode,
            activeRole: activeRole,
            strokeCount: visibleStrokeCount
        ) else {
            return false
        }
        chordInkEditedTargetState.reset()

        ChordLaneLocalBreadcrumbs.record(
            "clear_chord_draft_preview_empty_ink",
            fields: [
                "mode": interactionMode,
                "draftChordCount": chordPreviewState.draftChords.count,
                "draftBarlineCount": chordPreviewState.draftBarlines.count,
                "rawStrokeCount": rawStrokeCount,
                "visibleStrokeCount": visibleStrokeCount
            ]
        )
        lastBootstrappedChordDraftPreviewSnapshot = nil
        if ChordInkEmptyDraftPreviewPolicy.shouldDiscardDraftPreview(chordPreviewState) {
            var updatedPreviewState = chordPreviewState
            updatedPreviewState.discard()
            chordPreviewState = updatedPreviewState
            onChordInkDraftPreviewChanged?([])
            onChordInkDraftBarlinesChanged?([])
            onChordInkDraftEndingsChanged?([])
        }

        persistActiveInkIfNeeded(knownInkSnapshot: currentCanvasInkSnapshot())
        publishAutomaticChordActivity(phase: .empty)
        completedManualChordPreview = currentManualChordPreviewContext
        publishManualChordPreviewReady(completedManualChordPreview)
        if HandwritingPersonalizationProductPolicy.isAvailable,
           PersonalInkEvaluationStore.shared.context(chartID: chart.id) != nil {
            // Empty/fully erased ink must replace older source evidence too.
            // The ordinary empty-preview flow remains unchanged outside tests.
            scheduleInkSessionWorkAfterDrawingChange(strokeCount: rawStrokeCount, activeRole: activeRole)
        }
        return true
    }

    private func eraseActiveInk(from startPoint: CGPoint, to endPoint: CGPoint) {
        let eraseScanStartedAt = ProcessInfo.processInfo.systemUptime
        let sourceDrawing = pageInkCanvasView.drawing
        let sourceStrokeCount = activeCanvasStrokeCount
        if activeInkEraseSpatialIndex == nil {
            activeInkErasePreparationSession.cancelPendingWork()
            pendingActiveInkErasePreparationIdentity = nil
            let preparationStartedAt = ProcessInfo.processInfo.systemUptime
            activeInkEraseSpatialIndex = LeadSheetActiveInkEraseSpatialIndex(drawing: sourceDrawing)
            IChartPerformanceTrace.record(
                "editor.active_ink_erase.index_prepare",
                durationMilliseconds: (ProcessInfo.processInfo.systemUptime - preparationStartedAt) * 1_000,
                metadata: canvasPerformanceTraceMetadata(
                    extra: [
                        "strokeCount": "\(sourceStrokeCount)",
                        "execution": "main",
                        "source": "first_contact_fallback"
                    ]
                )
            )
        }
        let eraseQuery = activeInkEraseSpatialIndex?.query(
            from: startPoint,
            to: endPoint
        ) ?? LeadSheetActiveInkEraseQueryResult(
            strokeIndices: [],
            candidateCount: 0,
            totalStrokeCount: sourceStrokeCount
        )
        let indicesToErase = eraseQuery.strokeIndices
        guard !indicesToErase.isEmpty else {
            inkPersistenceCoordinator.recordManualErase(
                strokeCount: eraseQuery.totalStrokeCount,
                candidateCount: eraseQuery.candidateCount,
                removedStrokeCount: 0,
                durationMilliseconds: (ProcessInfo.processInfo.systemUptime - eraseScanStartedAt) * 1_000
            )
            return
        }

        isSyncingInkCanvasFromModel = true
        let removal = sourceDrawing.removingStrokesAndSummarizing(at: indicesToErase)
        let updatedDrawing = removal.drawing
        let remainingStrokeCount = removal.strokeCount
        updateActiveCanvasStrokeCount(remainingStrokeCount)
        pageInkCanvasView.drawing = updatedDrawing
        isSyncingInkCanvasFromModel = false
        activeInkEraseSpatialIndex?.removeStrokes(at: indicesToErase)

        ChordLaneLocalBreadcrumbs.record(
            "active_ink_erase_applied",
            fields: [
                "mode": interactionMode,
                "removedStrokeCount": indicesToErase.count,
                "remainingStrokeCount": remainingStrokeCount
            ]
        )
        inkPersistenceCoordinator.recordManualErase(
            strokeCount: eraseQuery.totalStrokeCount,
            candidateCount: eraseQuery.candidateCount,
            removedStrokeCount: indicesToErase.count,
            durationMilliseconds: (ProcessInfo.processInfo.systemUptime - eraseScanStartedAt) * 1_000
        )
        handleActiveCanvasDrawingChange(
            eventName: "active_ink_erase_changed",
            drawing: updatedDrawing,
            strokeCount: remainingStrokeCount,
            lastStroke: removal.lastStroke,
            preservesActiveEraseSpatialIndex: true
        )
        scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
    }

    private func scheduleActiveInkEraseSpatialIndexPreparationIfNeeded() {
        guard inkToolMode == .erase,
              pageInkCanvasView.manualEraseEnabled,
              !pageInkCanvasView.isHidden,
              let activeCanvasScope,
              activeCanvasScope.identity == activeCanvasScopeIdentity,
              activeInkEraseSpatialIndex == nil,
              activeCanvasStrokeCount > 0 else {
            activeInkErasePreparationSession.cancelPendingWork()
            pendingActiveInkErasePreparationIdentity = nil
            return
        }

        let preparationIdentity = LeadSheetActiveInkErasePreparationIdentity(
            drawingRevision: inkDrawingRevision,
            scopeIdentity: activeCanvasScope.identity
        )
        guard pendingActiveInkErasePreparationIdentity != preparationIdentity else {
            return
        }

        let drawing = pageInkCanvasView.drawing
        pendingActiveInkErasePreparationIdentity = preparationIdentity
        activeInkErasePreparationSession.start(drawing: drawing) { [weak self] result in
            self?.finishActiveInkEraseSpatialIndexPreparation(
                result,
                identity: preparationIdentity
            )
        }
    }

    private func finishActiveInkEraseSpatialIndexPreparation(
        _ result: LeadSheetActiveInkErasePreparationResult,
        identity: LeadSheetActiveInkErasePreparationIdentity
    ) {
        guard pendingActiveInkErasePreparationIdentity == identity,
              inkToolMode == .erase,
              pageInkCanvasView.manualEraseEnabled,
              activeCanvasScopeIdentity == identity.scopeIdentity,
              inkDrawingRevision == identity.drawingRevision,
              activeInkEraseSpatialIndex == nil else {
            return
        }

        pendingActiveInkErasePreparationIdentity = nil
        activeInkEraseSpatialIndex = result.spatialIndex
        IChartPerformanceTrace.record(
            "editor.active_ink_erase.index_prepare",
            durationMilliseconds: result.durationMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "strokeCount": "\(result.strokeCount)",
                    "execution": result.preparedOnMainThread ? "main" : "background",
                    "source": "tool_selection_prewarm"
                ]
            )
        )
    }

    @objc
    private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let location = recognizer.location(in: self)
        if interactionMode.allowsChordInkEditing {
            handleChordEntryTap(at: location)
            return
        }

        if interactionMode.allowsNoteSelection {
            handleNoteSelectionTap(at: location)
            return
        }

        if handleFreeInkArticulationTap(at: location) { return }
        if interactionMode.allowsHeaderAuthoringSelection,
           LeadSheetCanvasInteractionTargeting.headerAuthoringContains(location, in: pageLayout) {
            onHeaderAuthoringRequested?()
            return
        }

        if interactionMode == .browse,
           let roadmapMarkerLayout = roadmapMarkerHitTarget(at: location) {
            selectRoadmapMarkerFromCanvas(roadmapMarkerLayout)
            return
        }

        if interactionMode.allowsCueTextEditing,
           let cueTextLayout = cueTextHitTarget(at: location),
           let cueText = chart.cueText(id: cueTextLayout.id) {
            selectCueTextFromCanvas(cueText)
            return
        }

        guard interactionMode.allowsMeasureSelection else {
            return
        }

        let tappedMeasure = LeadSheetCanvasInteractionTargeting.measure(
            at: location,
            in: pageLayout,
            layoutStyle: chart.layoutStyle
        )
        if interactionMode == .browse, tappedMeasure?.isPaperWritingPlaceholder == true {
            applyTapSelection(nil)
            return
        }
        let tappedMeasureID = tappedMeasure?.sourceMeasureID

        if shouldFinalizeRhythmicNotationTap(at: location, nextMeasureID: tappedMeasureID),
           let activeMeasureID = selectedMeasureID,
           !finalizeRhythmicNotationIfNeeded(for: activeMeasureID) {
            restoreSelectedMeasureID(activeMeasureID)
            return
        }

        if let tappedMeasureID {
            selectMeasureFromCanvas(tappedMeasureID, at: location)
        } else {
            selectedEndingSpanID = nil
            applyTapSelection(nil)
        }

        if interactionMode.showsTimeSignatureTargeting,
           let tappedMeasureID {
            onTimeSignatureTargetRequested?(tappedMeasureID)
        }
    }

    private func selectRoadmapMarkerFromCanvas(_ markerLayout: LeadSheetRoadmapMarkerLayout) {
        updateSelectedRoadmapMarkerID(markerLayout.id)
        selectedCueTextID = nil
        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedNoteSelection = nil
        applyTapSelection(markerLayout.anchorMeasureID)
        onRoadmapMarkerSelectedFromCanvas?(markerLayout.id)
        setNeedsDisplay()
    }

    private func updateSelectedRoadmapMarkerID(_ markerID: UUID?) {
        selectedRoadmapMarkerID = markerID
        onRoadmapMarkerSelectionChanged?(markerID)
    }

    private func selectCueTextFromCanvas(_ cueText: CueText) {
        selectedCueTextID = cueText.id
        updateSelectedRoadmapMarkerID(nil)
        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedNoteSelection = nil
        applyTapSelection(cueText.anchorMeasureID)
        onCueTextSelectedFromCanvas?(cueText.id)
        setNeedsDisplay()
    }

    @objc
    func handleRenderedEditTapGesture(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else {
            if recognizer.state == .cancelled || recognizer.state == .failed {
                renderedEditTapIntent.cancelForDrag()
            }
            return
        }
        let canvasLocation = recognizer.location(in: self)
        defer { renderedEditTapIntent.reset() }

        if handleFreeInkArticulationTap(at: canvasLocation) { return }
        let location = recognizer.location(in: renderedEditHitOverlayView)
        if let endingID = chordDraftEndingHitTarget(at: location) {
            onChordInkDraftEndingSelected?(endingID)
            return
        }
        if let hitTarget = chordDraftBarlineHitTarget(at: location) {
            handleDraftBarlineTap(hitTarget)
            return
        }

        if let hitTarget = renderedEditTapTarget(at: location) {
            handleRenderedEditTap(hitTarget, at: location)
        }
    }

    private func handleRenderedEditTap(_ hitTarget: RenderedEditHitTarget, at location: CGPoint? = nil) {
        if case .chord = hitTarget.objectID, hitTarget.action.isDestructive {
            guard renderedEditTapIntent.resolvedTarget(at: hitTarget, endLocation: location) != nil else { return }
        }
        switch hitTarget.objectID {
        case .chord(let chordID):
            handleRenderedChordTap(chordID: chordID, action: hitTarget.action)
        case .committedChordBarline(let measureID):
            handleRenderedCommittedBarlineTap(.init(measureID: measureID), action: hitTarget.action)
        case .doubleBarline(let measureID, let edge):
            handleRenderedCommittedBarlineTap(.init(measureID: measureID, doubleEdge: edge), action: hitTarget.action)
        case .cueText(let cueTextID):
            handleRenderedCueTextTap(cueTextID: cueTextID, action: hitTarget.action)
        case .roadmapMarker(let markerID):
            handleRenderedRoadmapMarkerTap(markerID: markerID, action: hitTarget.action)
        case .header:
            if hitTarget.action == .openInspector, let request = onHeaderAuthoringRequested {
                request()
                return
            }
        case .measure(let measureID):
            guard interactionMode.allowsMeasureSelection, chart.measure(id: measureID) != nil else {
                return
            }
            selectMeasureFromCanvas(measureID, at: location)
            return
        case .repeatSpan(let roadmapObjectID):
            if hitTarget.action == .openInspector, chart.roadmapObject(id: roadmapObjectID)?.type == .repeatSpan {
                selectRepeatSpanFromCanvas(roadmapObjectID)
                return
            }
        case .endingSpan(let roadmapObjectID):
            guard chart.roadmapObject(id: roadmapObjectID)?.type.isEnding == true else { return }
            if hitTarget.action == .select {
                selectEndingSpanFromCanvas(roadmapObjectID)
                return
            } else if hitTarget.action == .openInspector, let request = onEndingSpanEditRequested {
                cancelEndingEditDrag()
                request(roadmapObjectID)
                return
            }
        case .timeSignatureChange(let measureID):
            if hitTarget.action == .openInspector, chart.measure(id: measureID) != nil {
                selectTimeSignatureFromCanvas(measureID)
                return
            }
        case .keyChange:
            break
        }
    }

    private func selectMeasureFromCanvas(_ measureID: UUID, at location: CGPoint? = nil) {
        selectedEndingSpanID = nil
        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedCueTextID = nil
        updateSelectedRoadmapMarkerID(nil)
        selectedNoteSelection = nil
        applyTapSelection(measureID)
        if interactionMode == .browse {
            onMeasureSelectedFromCanvas?(measureID)
        } else if interactionMode == .textEdit, let location,
                  let measure = pageLayout?.systems.lazy.flatMap(\.measures)
                    .first(where: { $0.sourceMeasureID == measureID }) {
            let fraction = (location.x - measure.staffFrame.minX) / max(1, measure.staffFrame.width)
            onCueTextPlacementRequested?(measureID, Double(fraction))
        }
        setNeedsDisplay()
    }

    private func selectRepeatSpanFromCanvas(_ roadmapObjectID: UUID) {
        guard let roadmapObject = chart.roadmapObject(id: roadmapObjectID),
              roadmapObject.type == .repeatSpan else {
            return
        }

        selectStructuralMeasureAnchor(roadmapObject.startMeasureID)
        if interactionMode == .browse {
            onRepeatSpanSelectedFromCanvas?(roadmapObjectID)
        }
    }

    private func selectEndingSpanFromCanvas(_ roadmapObjectID: UUID) {
        guard let roadmapObject = chart.roadmapObject(id: roadmapObjectID),
              roadmapObject.type.isEnding else {
            return
        }

        selectStructuralMeasureAnchor(roadmapObject.startMeasureID)
        selectedEndingSpanID = roadmapObjectID
        if interactionMode == .browse {
            onEndingSpanSelectedFromCanvas?(roadmapObjectID)
        }
    }

    private func selectTimeSignatureFromCanvas(_ measureID: UUID) {
        guard chart.measure(id: measureID) != nil else {
            return
        }

        selectStructuralMeasureAnchor(measureID)
        if interactionMode == .browse {
            onTimeSignatureSelectedFromCanvas?(measureID)
        }
    }

    private func selectStructuralMeasureAnchor(_ measureID: UUID) {
        selectedEndingSpanID = nil
        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedCueTextID = nil
        updateSelectedRoadmapMarkerID(nil)
        selectedNoteSelection = nil
        applyTapSelection(measureID)
        setNeedsDisplay()
    }

    private func handleRenderedChordTap(chordID: UUID, action: RenderedEditAction) {
        guard chart.chordEvent(id: chordID) != nil else { return }
        switch action {
        case .delete:
            deleteChordEvent(chordID)
        case .select, .move, .resizeLeading, .resizeTrailing, .correctChord:
            selectRenderedChordFromCanvas(chordID)
            return
        case .moveVertically, .resizeLeft, .resizeRight, .grow, .shrink, .editText, .openInspector:
            return
        }
    }

    private func selectRenderedChordFromCanvas(_ chordID: UUID, opensInspector: Bool = true) {
        selectedChordID = chordID
        selectedCommittedBarlineMeasureID = nil
        selectedCueTextID = nil
        updateSelectedRoadmapMarkerID(nil)
        selectedNoteSelection = nil
        if interactionMode == .browse && opensInspector {
            onChordSelectedFromCanvas?(chordID)
        }
        setNeedsDisplay()
    }

    private func handleRenderedCueTextTap(cueTextID: UUID, action: RenderedEditAction) {
        guard let cueText = chart.cueText(id: cueTextID) else { return }
        switch action {
        case .select, .move:
            selectCueTextFromCanvas(cueText)
            return
        case .editText:
            selectedCueTextID = cueTextID
            updateSelectedRoadmapMarkerID(nil)
            selectedChordID = nil
            selectedCommittedBarlineMeasureID = nil
            selectedNoteSelection = nil
            onCueTextEditRequested?(cueTextID)
            setNeedsDisplay()
            return
        case .shrink:
            selectedCommittedBarlineMeasureID = nil
            resizeCueText(cueTextID, by: -CueText.scaleStep)
        case .grow:
            selectedCommittedBarlineMeasureID = nil
            resizeCueText(cueTextID, by: CueText.scaleStep)
        case .delete:
            deleteCueText(cueTextID)
        case .moveVertically, .resizeLeading, .resizeTrailing, .resizeLeft, .resizeRight, .correctChord, .openInspector:
            return
        }
    }

    private func handleRenderedRoadmapMarkerTap(markerID: UUID, action: RenderedEditAction) {
        guard chart.roadmapObject(id: markerID) != nil else { return }
        switch action {
        case .delete:
            deleteRoadmapMarker(markerID)
        case .select, .move:
            handleRoadmapMarkerEditTap(RoadmapMarkerEditHitTarget(markerID: markerID, action: .select))
            return
        case .moveVertically, .resizeLeading, .resizeTrailing, .resizeLeft, .resizeRight,
             .grow, .shrink, .editText, .correctChord, .openInspector:
            return
        }
    }

    private func handleCueTextEditTap(_ hitTarget: CueTextEditHitTarget) {
        guard let cueText = chart.cueText(id: hitTarget.cueTextID) else {
            return
        }

        switch hitTarget.action {
        case .select:
            selectCueTextFromCanvas(cueText)
        case .edit:
            selectedCueTextID = hitTarget.cueTextID
            onCueTextEditRequested?(hitTarget.cueTextID)
            setNeedsDisplay()
        case .shrink:
            resizeCueText(hitTarget.cueTextID, by: -CueText.scaleStep)
        case .grow:
            resizeCueText(hitTarget.cueTextID, by: CueText.scaleStep)
        case .delete:
            deleteCueText(hitTarget.cueTextID)
        }
    }

    private func handleRoadmapMarkerEditTap(_ hitTarget: RoadmapMarkerEditHitTarget) {
        switch hitTarget.action {
        case .delete:
            deleteRoadmapMarker(hitTarget.markerID)
        case .move, .select:
            guard let markerLayout = roadmapMarkerLayouts().first(where: { $0.id == hitTarget.markerID }) else {
                updateSelectedRoadmapMarkerID(hitTarget.markerID)
                setNeedsDisplay()
                return
            }

            selectRoadmapMarkerFromCanvas(markerLayout)
        }
    }

    @objc
    private func handleChordCorrectionDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else {
            return
        }

        let location = recognizer.location(in: renderedEditHitOverlayView)
        guard let hitTarget = chordReviewHitTarget(at: location) else {
            return
        }

        selectedChordID = hitTarget.chordID
        onChordCorrectionRequested?(hitTarget.chordID)
        setNeedsDisplay()
    }

    private func handleChordEntryTap(at location: CGPoint) {
        guard let pageLayout else {
            return
        }

        if let endingID = chordDraftEndingHitTarget(at: location) {
            onChordInkDraftEndingSelected?(endingID)
            return
        }
        if let hitTarget = chordDraftBarlineHitTarget(at: location) {
            handleDraftBarlineTap(hitTarget)
            return
        }

        if let hitTarget = renderedEditTapTarget(at: location) {
            handleRenderedEditTap(hitTarget, at: location)
            return
        }

        if LeadSheetCanvasInteractionTargeting.chordWritingBandContains(location, in: pageLayout) {
            return
        }
    }

    private func handleDraftBarlineTap(_ hitTarget: ChordDraftBarlineHitTarget) {
        switch hitTarget.action {
        case .select:
            selectedDraftBarlineID = hitTarget.barlineID
            selectedChordID = nil
            selectedCommittedBarlineMeasureID = nil
            setNeedsDisplay()
            return
        case .delete:
            deleteDraftBarline(hitTarget.barlineID)
        }
    }

    private func handleRenderedCommittedBarlineTap(_ selection: CommittedBarlineSelection, action: RenderedEditAction) {
        guard selection.isValid(in: chart) else { return }
        ChordLaneLocalBreadcrumbs.record(
            "committed_barline_tap",
            fields: [
                "mode": interactionMode,
                "action": action,
                "measureID": selection.measureID
            ]
        )
        switch action {
        case .select:
            selectedCommittedBarline = selection
            selectedDraftBarlineID = nil
            selectedChordID = nil
            selectedCueTextID = nil
            updateSelectedRoadmapMarkerID(nil)
            selectedNoteSelection = nil
            setNeedsDisplay()
            return
        case .delete:
            guard selectedCommittedBarline == selection else { return }
            if let edge = selection.doubleEdge {
                var updatedChart = chart
                guard updatedChart.makeBarlineSingle(measureID: selection.measureID, edge: edge) else { return }
                selectedCommittedBarline = nil
                applyUpdatedChart(updatedChart, reason: .deleteCommittedBarline)
            } else {
                deleteCommittedBarline(after: selection.measureID)
            }
        default:
            return
        }
    }

    private func deleteCommittedBarline(after measureID: UUID) {
        var updatedChart = chart
        if let pageLayout {
            updatedChart = FreeInkArticulationPlacement.preservingVisiblePagePoints(in: updatedChart,
                pageLayout: pageLayout)
        }
        let oldMeasureCount = chart.measures.count
        let sourceWidths: [UUID: Double] = (pageLayout?.systems.flatMap(\.measures) ?? []).reduce(into: [:]) { widths, measure in
            guard let id = measure.sourceMeasureID else { return }
            let width = chart.layoutStyle == .simpleChordSheet ? measure.frame.width : measure.staffFrame.width
            if width.isFinite, width > 0 { widths[id] = Double(width) }
        }
        let canDelete = updatedChart.canDeleteCommittedChordBarline(after: measureID)
        ChordLaneLocalBreadcrumbs.record(
            "committed_barline_delete_attempt",
            fields: [
                "mode": interactionMode,
                "measureID": measureID,
                "measureCount": chart.measures.count,
                "canDelete": canDelete
            ]
        )
        guard updatedChart.deleteCommittedChordBarline(after: measureID,
            sourceMeasureWidths: sourceWidths) else {
            selectedCommittedBarlineMeasureID = nil
            setNeedsDisplay()
            return
        }

        selectedCommittedBarlineMeasureID = nil
        selectedChordID = nil
        selectedDraftBarlineID = nil
        applyUpdatedChart(updatedChart, reason: .deleteCommittedBarline)
        ChordLaneLocalBreadcrumbs.record(
            "committed_barline_deleted",
            fields: [
                "mode": interactionMode,
                "measureID": measureID,
                "oldMeasureCount": oldMeasureCount,
                "newMeasureCount": chart.measures.count
            ]
        )
        setNeedsDisplay()
    }

    private func deleteDraftBarline(_ barlineID: UUID) {
        guard !isUsingInkTool,
              let scope = activeInkScope(), case .chords = scope,
              activeCanvasScope?.identity == scope.identity,
              let pageLayout,
              let barline = chordPreviewState.draftBarlines.first(where: { $0.id == barlineID }),
              let indices = ChordDraftBarlineDeletionPolicy.validatedSourceIndices(
                for: barline, state: chordPreviewState, chart: chart,
                currentDrawing: pageInkCanvasView.drawing, pageLayout: pageLayout
              ) else {
            selectedDraftBarlineID = nil
            setNeedsDisplay()
            return
        }

        var updatedPreviewState = chordPreviewState
        _ = updatedPreviewState.removeDraftBarline(id: barlineID)
        updatedPreviewState.draftBarlines = ChordDraftBarlineDeletionPolicy.remappingSourceIndices(
            updatedPreviewState.draftBarlines, afterRemoving: indices)
        updatedPreviewState.draftEndings = ChordDraftEndingPresentationPolicy.remappingSourceIndices(
            updatedPreviewState.draftEndings, afterRemoving: indices)
        selectedDraftBarlineID = nil
        chordPreviewState = updatedPreviewState
        removeDraftBarlineSourceStrokes(at: indices)
        onChordInkDraftBarlinesChanged?(updatedPreviewState.draftBarlines)
        onChordInkDraftEndingsChanged?(updatedPreviewState.draftEndings)
        setNeedsDisplay()
    }

    private func removeDraftBarlineSourceStrokes(at indices: Set<Int>) {
        chordInkRecognitionRequestState.cancelPendingRequest()
        chordInkPreparationSession.cancelPendingWork()
        let removal = pageInkCanvasView.drawing.removingStrokesAndSummarizing(at: indices)
        isSyncingInkCanvasFromModel = true
        updateActiveCanvasStrokeCount(removal.strokeCount)
        pageInkCanvasView.drawing = removal.drawing
        isSyncingInkCanvasFromModel = false
        advanceInkDrawingRevision()
        inkAuthoringSessionState.markDirty(.chord)
        persistActiveInkIfNeeded(cancelPendingRecognition: false)

        let requestID = UUID()
        let scheduledAt = Date()
        beginChordInkEvaluationSource(requestID: requestID, inkRevision: inkDrawingRevision)
        chordInkRecognitionRequestState.beginRequest(requestID)
        recognizeChordInkIfNeeded(
            requestID: requestID,
            scheduledAt: scheduledAt,
            requestedDelay: 0,
            scheduledInkRevision: inkDrawingRevision,
            flow: .draftPreview
        )
    }

    @objc
    private func handleChordInkConfirmTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended,
              chordInkConfirmSurfaceContains(recognizer.location(in: self)) else {
            return
        }
    }

    private func chordInkConfirmSurfaceContains(_: CGPoint) -> Bool {
        false
    }

    private func deleteChordEvent(_ chordID: UUID) {
        var updatedChart = chart
        if let pageLayout {
            updatedChart = FreeInkArticulationPlacement.preservingVisiblePagePoints(in: updatedChart,
                pageLayout: pageLayout)
        }
        guard updatedChart.deleteChordEvent(chordID) else {
            return
        }

        applyUpdatedChart(updatedChart, reason: .deleteChordEvent)
        selectedChordID = nil
        setNeedsDisplay()
    }

    private func resizeCueText(_ cueTextID: UUID, by scaleDelta: Double) {
        var updatedChart = chart
        guard updatedChart.resizeCueText(cueTextID, byScaleDelta: scaleDelta) else {
            return
        }

        applyUpdatedChart(updatedChart, reason: .resizeCueText)
        selectedCueTextID = cueTextID
        setNeedsDisplay()
    }

    private func deleteCueText(_ cueTextID: UUID) {
        var updatedChart = chart
        guard updatedChart.deleteCueText(cueTextID) else {
            return
        }

        if selectedCueTextID == cueTextID {
            selectedCueTextID = nil
        }
        if activeCueTextMoveDrag?.cueTextID == cueTextID {
            activeCueTextMoveDrag = nil
        }

        applyUpdatedChart(updatedChart, reason: .deleteCueText)
        setNeedsDisplay()
    }

    private func deleteRoadmapMarker(_ markerID: UUID) {
        var updatedChart = chart
        guard updatedChart.deleteRoadmapObject(markerID) else {
            return
        }

        if selectedRoadmapMarkerID == markerID {
            updateSelectedRoadmapMarkerID(nil)
        }
        if activeRoadmapMarkerEditDrag?.markerID == markerID {
            activeRoadmapMarkerEditDrag = nil
        }

        applyUpdatedChart(updatedChart, reason: .deleteRoadmapMarker)
        setNeedsDisplay()
    }

    private func handleNoteSelectionTap(at location: CGPoint) {
        guard let pageLayout,
              pageLayout.containsPaper(location) else {
            return
        }

        guard let lassoFrame = LeadSheetNoteSelectionLassoTargeting.lassoFrame(
            for: pageInkCanvasView.drawing,
            activeInkScope: activeInkScope(),
            ignoringTapAt: location,
            allowsNoteSelection: interactionMode.allowsNoteSelection
        ) else {
            return
        }

        let selection = pageLayout.noteSelection(in: lassoFrame)
        selectedNoteSelection = selection
        onNoteSelectionChanged?(selection)

        if selection != nil {
            selectedMeasureID = nil
            onMeasureSelectionChanged?(nil)
        }

        clearNoteSelectionInk()
        clearNoteSelectionInkAfterPencilKitSettles()
        setNeedsDisplay()
    }

    private func paperMeasureResizeAdoptionFrame(
        for system: LeadSheetSystemLayout, in pageLayout: LeadSheetPageLayout
    ) -> CGRect? {
        let paper = pageLayout.paperFrame(for: system)
        guard var row = system.paperMeasurePositioningFrame(in: paper) else { return nil }
        if chart.layoutStyle == .simpleChordSheet && !chart.usesPaperMeasureLayout {
            let visibleRight = system.measures.filter { $0.sourceMeasureID != nil }.reduce(row.maxX) { right, measure in
                let rendered = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(measure,
                    in: system, paperFrame: paper, layoutStyle: chart.layoutStyle)
                return max(right, LeadSheetMeasureResizeGeometry.editableMeasureLayout(rendered,
                    layoutStyle: chart.layoutStyle).frame.maxX)
            }
            row.size.width = min(paper.maxX - 14, visibleRight) - row.minX
        }
        return row.width > 0 ? row : nil
    }

    private func paperMeasureAdoptionRows(in pageLayout: LeadSheetPageLayout) -> (
        rows: [[UUID: ClosedRange<Double>]], trailingInsetsByRow: [Int: Double]
    )? {
        var rows: [[UUID: ClosedRange<Double>]] = []
        var trailingInsetsByRow: [Int: Double] = [:]
        for system in pageLayout.systems {
            guard system.measures.contains(where: { $0.sourceMeasureID != nil }) else { continue }
            guard let row = paperMeasureResizeAdoptionFrame(for: system, in: pageLayout),
                  row.width > 0 else { return nil }
            let positions: [UUID: ClosedRange<Double>] = Dictionary(uniqueKeysWithValues: system.measures.compactMap { measure in
                guard let id = measure.sourceMeasureID else { return nil }
                let rendered = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(measure,
                    in: system, paperFrame: pageLayout.paperFrame(for: system), layoutStyle: chart.layoutStyle)
                let editable = LeadSheetMeasureResizeGeometry.editableMeasureLayout(rendered, layoutStyle: chart.layoutStyle)
                let left = max(0, min(1, Double((editable.frame.minX - row.minX) / row.width)))
                let right = max(left, min(1, Double((editable.frame.maxX - row.minX) / row.width)))
                return (id, left...right)
            })
            guard !positions.isEmpty else { return nil }
            if chart.layoutStyle == .simpleChordSheet {
                let inset = Double(pageLayout.paperFrame(for: system).maxX - row.maxX)
                if inset < 40 - 0.0001 { trailingInsetsByRow[rows.count] = inset }
            }
            rows.append(positions)
        }
        let capturedIDs = rows.flatMap { $0.keys }
        guard !rows.isEmpty, capturedIDs.count == chart.measures.count,
              Set(capturedIDs).count == capturedIDs.count,
              Set(capturedIDs) == Set(chart.measures.map(\.id)),
              rows.allSatisfy({ $0.values.allSatisfy { $0.upperBound - $0.lowerBound >= 0.0001 } }) else {
            return nil
        }
        return (rows, trailingInsetsByRow)
    }

    private func paperMeasureRequestedResizeFrame(
        _ drag: ActiveMeasureResizeDrag, translationX: CGFloat, rowFrame: CGRect
    ) -> CGRect {
        let minimumWidth = min(drag.initialFrame.width, max(12, rowFrame.width * 0.015))
        var frame = drag.initialFrame
        if drag.edge == .left {
            let left = min(frame.maxX - minimumWidth, max(rowFrame.minX, frame.minX + translationX))
            frame.size.width = frame.maxX - left
            frame.origin.x = left
        } else {
            frame.size.width = max(minimumWidth, min(rowFrame.maxX, frame.maxX + translationX) - frame.minX)
        }
        return frame
    }

    private func paperMeasureResizeFrame(
        _ drag: ActiveMeasureResizeDrag, translationX: CGFloat, rowFrame: CGRect
    ) -> CGRect {
        var frame = paperMeasureRequestedResizeFrame(drag, translationX: translationX, rowFrame: rowFrame)
        guard let positions = PaperMeasureResizeProposal.positions(
            resizing: drag.measureID,
            startFraction: Double((frame.minX - rowFrame.minX) / rowFrame.width),
            endFraction: Double((frame.maxX - rowFrame.minX) / rowFrame.width),
            among: paperMeasureResizeSourcePositions),
              let selected = positions[drag.measureID] else { return drag.initialFrame }
        // Preview the exact selected bounds that the model will commit. The
        // lightweight proposal shares edge/overlap policy with resizePaperMeasure.
        frame.origin.x = rowFrame.minX + CGFloat(selected.startFraction) * rowFrame.width
        frame.size.width = CGFloat(selected.widthFraction) * rowFrame.width
        return frame
    }

    private func handlePaperMeasureMovePan(_ recognizer: UIPanGestureRecognizer) {
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            guard interactionMode == .browse,
                  let target = renderedObjectMoveAdmittedDrag?.target,
                  case .measure(let measureID) = target.objectID,
                  target.action == .move, let pageLayout,
                  let located = measureAndSystemLayout(for: measureID),
                  !located.measure.isPaperWritingPlaceholder,
                  let rowFrame = located.system.paperMeasurePositioningFrame(
                    in: pageLayout.paperFrame(for: located.system)) else { return }
            var paperChart = chart
            if !chart.usesPaperMeasureLayout {
                let rows = pageLayout.systems.compactMap { system -> [UUID: ClosedRange<Double>]? in
                    guard let row = system.paperMeasurePositioningFrame(in: pageLayout.paperFrame(for: system)),
                          row.width > 0 else { return nil }
                    return Dictionary(uniqueKeysWithValues: system.measures.compactMap { measure in
                        guard let id = measure.sourceMeasureID else { return nil }
                        let left = max(0, min(1, Double((measure.staffFrame.minX - row.minX) / row.width)))
                        let right = max(left, min(1, Double((measure.staffFrame.maxX - row.minX) / row.width)))
                        return (id, left...right)
                    })
                }
                guard paperChart.adoptPaperMeasureLayout(rows) else { return }
            }
            guard let positions = paperChart.paperMeasureMovePositions(for: measureID) else { return }
            paperMeasureMoveSourcePositions = positions
            paperMeasureMoveRequestedFraction = nil
            let measure = displayMeasureLayout(located.measure, in: located.system)
            let pageInk = paperMeasurePageInk(for: measureID, in: pageLayout)
            let inkFrame = pageInk.selected.bounds.isNull ? CGRect.null : pageInk.selected.bounds.offsetBy(
                dx: pageInk.frame.minX, dy: pageInk.frame.minY)
            let attachedFrames = measure.chordLayouts.map(\.naturalFrame)
                + measure.noteLayouts.map(\.selectionFrame)
                + measure.cueTextLayouts.map(\.frame)
                + located.system.roadmapMarkerLayouts.filter { $0.anchorMeasureID == measureID }
                    .map { LeadSheetCachedDragPreview.markerContentFrame(for: $0) }
                + chart.freeInkArticulations.compactMap { mark -> CGRect? in
                    guard let target = FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: pageLayout),
                          target.measureID == measureID else { return nil }
                    return target.markFrame
                }
            let snapshotFrame = attachedFrames.reduce(measure.frame.union(inkFrame)) { $0.union($1) }
                .insetBy(dx: -12, dy: -12).intersection(bounds)
            guard !snapshotFrame.isEmpty else { return }
            layer.displayIfNeeded()
            let format = UIGraphicsImageRendererFormat()
            format.scale = min(3, max(1, window?.screen.scale ?? UIScreen.main.scale))
            let image = UIGraphicsImageRenderer(size: snapshotFrame.size, format: format).image { output in
                output.cgContext.translateBy(x: -snapshotFrame.minX, y: -snapshotFrame.minY)
                drawPaperMeasureSnapshot(measure, in: located.system, pageLayout: pageLayout,
                    selectedPageInk: pageInk.selected, pageInkFrame: pageInk.frame)
            }
            activePaperMeasureMove = ActivePaperMeasureMove(measureID: measureID, originalChart: chart,
                paperChart: paperChart, rowFrame: rowFrame, initialFrame: measure.frame,
                startLocation: renderedObjectMoveStartLocation(for: recognizer), currentFrame: measure.frame,
                snapshotFrame: snapshotFrame)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            measureMoveOverlay.name = "measureMove.snapshot"
            measureMoveOverlay.frame = snapshotFrame
            measureMoveOverlay.contents = image.cgImage
            measureMoveOverlay.contentsScale = image.scale
            measureMoveDropGuide.name = "measureMove.dropGuide"
            measureMoveDropGuide.fillColor = UIColor.systemBlue.withAlphaComponent(0.06).cgColor
            measureMoveDropGuide.strokeColor = UIColor.systemBlue.withAlphaComponent(0.85).cgColor
            measureMoveDropGuide.lineWidth = 1.5
            measureMoveDropGuide.lineDashPattern = [5, 3]
            layer.addSublayer(measureMoveDropGuide)
            layer.addSublayer(measureMoveOverlay)
            measureMoveOriginalPageInk = savedPageInkCanvasView.drawing
            measureMoveOriginalPageInkHidden = savedPageInkCanvasView.isHidden
            savedPageInkPreparationSession.cancelPendingWork()
            pendingSavedPageInkCanvasState = nil
            savedPageInkCanvasView.frame = pageInk.frame
            savedPageInkCanvasView.drawing = pageInk.remaining
            savedPageInkCanvasView.isHidden = pageInk.remaining.strokes.isEmpty
            CATransaction.commit()
            lockParentScrollForChordMove()
            updatePaperMeasureMove(to: point)
            setNeedsDisplay()
        case .changed:
            updatePaperMeasureMove(to: point)
        case .ended:
            updatePaperMeasureMove(to: point)
            guard let drag = activePaperMeasureMove else { return }
            let moved = chart == drag.originalChart
                && LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(
                    drag.currentFrame.minX - drag.initialFrame.minX,
                    screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint())
            var updated = drag.paperChart
            let requested = paperMeasureMoveRequestedFraction
            var committed = false
            if moved, let requested {
                #if DEBUG
                interactionPerformanceCounters["paper_move_model_updates", default: 0] += 1
                #endif
                committed = updated.movePaperMeasure(drag.measureID, toStartFraction: requested)
            }
            cancelPaperMeasureMove()
            if committed { applyUpdatedChart(updated, reason: .moveMeasure) }
        case .cancelled, .failed:
            cancelPaperMeasureMove()
        default:
            break
        }
    }

    private func updatePaperMeasureMove(to point: CGPoint) {
        guard var drag = activePaperMeasureMove else { return }
        let proposedX = drag.initialFrame.minX + point.x - drag.startLocation.x
        let left = min(drag.rowFrame.maxX - drag.initialFrame.width, max(drag.rowFrame.minX, proposedX))
        let requested = Double((left - drag.rowFrame.minX) / drag.rowFrame.width)
        guard let proposal = PaperMeasureMoveProposal.positions(moving: drag.measureID,
                toStartFraction: requested, among: paperMeasureMoveSourcePositions),
              let placement = proposal[drag.measureID] else { return }
        drag.currentFrame.origin.x = drag.rowFrame.minX + CGFloat(placement.startFraction) * drag.rowFrame.width
        drag.currentFrame.size.width = CGFloat(placement.widthFraction) * drag.rowFrame.width
        paperMeasureMoveRequestedFraction = requested
        activePaperMeasureMove = drag
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The grabbed contents follow every Pencil sample. Packing/reordering
        // only determines the dashed drop slot; snapping the image itself to
        // that slot makes smooth input look like a low-frame-rate drag.
        measureMoveOverlay.frame = drag.snapshotFrame.offsetBy(dx: left - drag.initialFrame.minX, dy: 0)
        measureMoveDropGuide.frame = drag.currentFrame
        measureMoveDropGuide.path = UIBezierPath(roundedRect: CGRect(origin: .zero,
            size: drag.currentFrame.size).insetBy(dx: 2, dy: 10), cornerRadius: 6).cgPath
        measureMoveDropGuide.isHidden = abs(drag.currentFrame.minX - left) < 0.5
            && abs(drag.currentFrame.width - drag.initialFrame.width) < 0.5
        CATransaction.commit()
    }

    private func cancelPaperMeasureMove() {
        guard activePaperMeasureMove != nil else { return }
        activePaperMeasureMove = nil
        paperMeasureMoveSourcePositions = [:]
        paperMeasureMoveRequestedFraction = nil
        measureMoveOverlay.removeFromSuperlayer()
        measureMoveOverlay.contents = nil
        measureMoveDropGuide.removeFromSuperlayer()
        measureMoveDropGuide.path = nil
        if let drawing = measureMoveOriginalPageInk {
            savedPageInkCanvasView.drawing = drawing
        }
        savedPageInkCanvasView.isHidden = measureMoveOriginalPageInkHidden
        measureMoveOriginalPageInk = nil
        syncSavedPageInkCanvas()
        unlockParentScrollForChordMove()
        setNeedsDisplay()
    }

    private func drawPaperMeasureSnapshot(
        _ measure: LeadSheetMeasureLayout, in system: LeadSheetSystemLayout,
        pageLayout: LeadSheetPageLayout, selectedPageInk: PKDrawing, pageInkFrame: CGRect
    ) {
        let renderer = notationRenderer
        drawMeasureSelection(measure, in: system)
        for chord in renderer.fittedChordLayouts(measure.chordLayouts) { renderer.drawChord(chord) }
        for note in measure.noteLayouts { renderer.drawNote(note) }
        for cue in measure.cueTextLayouts { renderer.drawCueText(cue) }
        if let measureID = measure.sourceMeasureID, let source = chart.measure(id: measureID) {
            LeadSheetSavedInkRenderer.drawRhythmicNotationInk(source.handwrittenRhythmicNotationData,
                coordinateSpace: source.handwrittenRhythmicNotationCoordinateSpace, in: measure)
            for marker in system.roadmapMarkerLayouts where marker.anchorMeasureID == measureID {
                renderer.drawRoadmapMarker(marker)
            }
            for mark in chart.freeInkArticulations {
                guard let target = FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: pageLayout),
                      target.measureID == measureID else { continue }
                renderer.drawFreeInkArticulation(mark.kind, at: target)
            }
        }
        if !selectedPageInk.strokes.isEmpty {
            let bounds = selectedPageInk.bounds.insetBy(dx: -2, dy: -2)
            selectedPageInk.image(from: bounds, scale: window?.screen.scale ?? UIScreen.main.scale)
                .draw(in: bounds.offsetBy(dx: pageInkFrame.minX, dy: pageInkFrame.minY))
        }
        if let meter = measure.meterChange, let frame = measure.meterChangeFrame {
            renderer.drawTimeSignature(meter, in: frame)
        }
        if let leading = measure.leadingBarline {
            renderer.drawLeadingBarline(leading, at: measure.leadingBarlineX,
                from: measure.staffFrame.minY, to: measure.staffFrame.maxY)
        }
        if !measure.isOpen {
            renderer.drawBarline(measure.barlineAfter, in: measure.trailingBarlineFrame)
        }
        renderer.drawRepeatBoundary(measure.repeatMarkerLayouts)
        drawMeasureResizeHandles(for: measure, using: renderer)
        drawMeasureMoveHandle(for: measure)
    }

    private func paperMeasurePageInk(
        for measureID: UUID, in pageLayout: LeadSheetPageLayout
    ) -> (selected: PKDrawing, remaining: PKDrawing, frame: CGRect) {
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: pageLayout)
        guard let sourceSpace = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: pageLayout, relativeTo: frame),
              let visible = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                from: chart.pageHandwrittenNotationData,
                sourceCoordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                    chart.pageHandwrittenNotationCoordinateSpace, chart: chart),
                targetCoordinateSpace: sourceSpace) else { return (PKDrawing(), PKDrawing(), frame) }
        var probeSpace = sourceSpace
        probeSpace.measureAnchors = sourceSpace.measureAnchors?.map { anchor in
            var moved = anchor
            if anchor.measureID == measureID {
                moved.frame.x += 1
                if moved.staffFrame != nil { moved.staffFrame?.x += 1 }
            }
            return moved
        }
        probeSpace.chordAnchors = sourceSpace.chordAnchors?.map { anchor in
            var moved = anchor
            if anchor.measureID == measureID {
                moved.frame.x += 1
                if moved.registrationPoint != nil { moved.registrationPoint?.x += 1 }
            }
            return moved
        }
        // Reuse the saved-ink ownership rules to keep connected phrases and
        // neighboring chord ink with the same owner during preview and commit.
        let projected = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(visible,
            sourceCoordinateSpace: sourceSpace, targetCoordinateSpace: probeSpace)
        var selected: [PKStroke] = []
        var remaining: [PKStroke] = []
        for (original, moved) in zip(visible.strokes, projected.strokes) {
            if original.renderBounds != moved.renderBounds { selected.append(original) }
            else { remaining.append(original) }
        }
        return (PKDrawing(strokes: selected), PKDrawing(strokes: remaining), frame)
    }

    @objc
    private func handleMeasureResizePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            guard hasValidMeasureResizeAdmission, let drag = admittedMeasureResizeDrag else {
                clearMeasureResizeTouch()
                return
            }
            admittedMeasureResizeDrag = nil
            activeMeasureResizeDrag = drag
            renderedEditTapIntent.cancelForDrag()
            if drag.paperRowFrame != nil {
                // Capture once: Pencil samples must not scan/decode saved ink
                // or build a modified Chart to preview a shared boundary.
                if let rows = legacyPaperMeasureResizeRows {
                    var paperChart = chart
                    guard paperChart.adoptPaperMeasureLayout(rows.rows, trailingInsetsByRow: rows.trailingInsetsByRow) else {
                        activeMeasureResizeDrag = nil
                        return
                    }
                    paperMeasureResizeSourcePositions = paperChart.paperMeasureResizePositions(for: drag.measureID) ?? [:]
                } else {
                    paperMeasureResizeSourcePositions = chart.paperMeasureResizePositions(for: drag.measureID) ?? [:]
                }
                guard !paperMeasureResizeSourcePositions.isEmpty else {
                    activeMeasureResizeDrag = nil
                    return
                }
            }
            if activeMeasureResizeDrag != nil {
                editorPerformanceMetrics.recordDragState(kind: .measureResize, state: recognizer.state)
                beginMeasureResizePreview()
                lockParentScrollForChordMove()
                updateMeasureResizeDrag(translationX: measureResizeTranslationX(for: recognizer))
            }
            setNeedsDisplay()
        case .changed:
            guard activeMeasureResizeDrag != nil else { return }
            editorPerformanceMetrics.recordDragState(kind: .measureResize, state: recognizer.state)
            updateMeasureResizeDrag(translationX: measureResizeTranslationX(for: recognizer))
        case .ended:
            guard let activeMeasureResizeDrag else {
                clearMeasureResizeTouch()
                return
            }
            defer { unlockParentScrollForChordMove() }

            editorPerformanceMetrics.recordDragState(kind: .measureResize, state: recognizer.state)
            var updatedChart = chart
            let translationX = measureResizeTranslationX(for: recognizer)
            guard LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(
                translationX,
                screenPointsPerDisplayedPoint: activeMeasureResizeDrag.transaction?.screenPointsPerDisplayedPoint
                    ?? canvasScreenPointsPerDisplayedPoint()
            ) else {
                self.activeMeasureResizeDrag = nil
                setNeedsDisplay()
                return
            }
            if let rowFrame = activeMeasureResizeDrag.paperRowFrame {
                // Submit the original request: preview and model each apply
                // the shared proposal once to the same captured row geometry.
                let frame = paperMeasureRequestedResizeFrame(activeMeasureResizeDrag,
                    translationX: translationX, rowFrame: rowFrame)
                if let rows = legacyPaperMeasureResizeRows {
                    guard let proposal = PaperMeasureResizeProposal.positions(resizing: activeMeasureResizeDrag.measureID,
                        startFraction: Double((frame.minX - rowFrame.minX) / rowFrame.width),
                        endFraction: Double((frame.maxX - rowFrame.minX) / rowFrame.width),
                        among: paperMeasureResizeSourcePositions),
                          proposal.contains(where: { id, position in
                              guard let source = paperMeasureResizeSourcePositions[id] else { return true }
                              return abs(position.startFraction - source.startFraction) > 0.000_000_1
                                  || abs(position.endFraction - source.endFraction) > 0.000_000_1
                          }),
                          updatedChart.adoptPaperMeasureLayout(rows.rows, trailingInsetsByRow: rows.trailingInsetsByRow) else {
                        self.activeMeasureResizeDrag = nil
                        setNeedsDisplay()
                        return
                    }
                }
                let changed = updatedChart.resizePaperMeasure(activeMeasureResizeDrag.measureID,
                    startFraction: Double((frame.minX - rowFrame.minX) / rowFrame.width),
                    endFraction: Double((frame.maxX - rowFrame.minX) / rowFrame.width))
                self.activeMeasureResizeDrag = nil
                if changed { applyUpdatedChart(updatedChart, reason: .resizeMeasure) }
                setNeedsDisplay()
                return
            }
            let committedWidths: [UUID: CGFloat]
            if let transaction = activeMeasureResizeDrag.transaction {
                let preview = transaction.preview(for: translationX)
                guard transaction.rowMeasures.contains(where: { snapshot in
                    preview.frame(for: snapshot.measureID) != snapshot.frame
                }) else {
                    // A genuine limit can block the requested Pencil motion.
                    // Do not freeze or normalize unchanged display widths.
                    self.activeMeasureResizeDrag = nil
                    setNeedsDisplay()
                    return
                }
                committedWidths = preview.committedManualWidths
            } else {
                committedWidths = [:]
            }
            var didApplyResize = false
            if committedWidths.isEmpty {
                let proposedWidth = LeadSheetMeasureResizePreviewPolicy.proposedModelWidth(
                    initialWidth: activeMeasureResizeDrag.initialWidth,
                    edge: activeMeasureResizeDrag.edge,
                    translationX: translationX
                )
                didApplyResize = updatedChart.setMeasureManualLayoutWidth(
                    proposedWidth,
                    for: activeMeasureResizeDrag.measureID
                ) != nil
            } else {
                for (measureID, width) in committedWidths {
                    didApplyResize = updatedChart.setMeasureManualLayoutWidth(width, for: measureID) != nil
                        || didApplyResize
                }
            }

            if didApplyResize {
                applyUpdatedChart(updatedChart, reason: .resizeMeasure)
            }

            self.activeMeasureResizeDrag = nil
            setNeedsDisplay()
        case .cancelled, .failed:
            if activeMeasureResizeDrag != nil {
                editorPerformanceMetrics.recordDragState(kind: .measureResize, state: recognizer.state)
            }
            activeMeasureResizeDrag = nil
            unlockParentScrollForChordMove()
            setNeedsDisplay()
        default:
            break
        }
    }

    private func updateMeasureResizeDrag(translationX: CGFloat) {
        guard var drag = activeMeasureResizeDrag else { return }
        if let rowFrame = drag.paperRowFrame {
            drag.currentFrame = paperMeasureResizeFrame(drag, translationX: translationX, rowFrame: rowFrame)
        } else if let transaction = drag.transaction {
            let preview = transaction.preview(for: translationX)
            drag.currentPreview = preview
            drag.currentFrame = preview.frame(for: drag.measureID) ?? drag.currentFrame
        } else {
            drag.currentFrame = LeadSheetMeasureResizePreviewPolicy.previewFrame(
                initialFrame: drag.initialFrame, edge: drag.edge, translationX: translationX)
        }
        activeMeasureResizeDrag = drag
        updateMeasureResizePreview()
    }

    private func beginMeasureResizePreview() {
        guard let measure = selectedDisplayMeasureLayout() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        measureResizePreviewLayer.name = "measureResize.preview"
        measureResizePreviewLayer.frame = bounds
        measureResizePreviewLayer.bounds = bounds
        measureResizePreviewSelection.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        measureResizePreviewSelection.strokeColor = UIColor.systemBlue.withAlphaComponent(0.5).cgColor
        measureResizePreviewSelection.lineWidth = 1.2
        measureResizePreviewGuides.fillColor = nil
        measureResizePreviewGuides.strokeColor = UIColor.systemBlue.withAlphaComponent(0.65).cgColor
        measureResizePreviewGuides.lineWidth = 1.2
        for shape in [measureResizePreviewSelection, measureResizePreviewGuides] {
            shape.frame = bounds
            shape.bounds = bounds
            measureResizePreviewLayer.addSublayer(shape)
        }
        let frames = LeadSheetMeasureResizeGeometry.handleFrames(for: measure)
        measureResizeLeftHandle.isHidden = !showsLeadingMeasureResizeHandle(for: measure)
        measureResizeRightHandle.isHidden = !showsTrailingMeasureResizeHandle(for: measure)
        for (handle, frame, symbol) in [
            (measureResizeLeftHandle, frames.left, "⇠"),
            (measureResizeRightHandle, frames.right, "⇢")
        ] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = window?.screen.scale ?? UIScreen.main.scale
            let image = UIGraphicsImageRenderer(size: frame.size, format: format).image { context in
                context.cgContext.translateBy(x: -frame.minX, y: -frame.minY)
                drawMeasureResizeHandle(frame, symbol: symbol, using: notationRenderer)
            }
            handle.contents = image.cgImage
            handle.contentsScale = image.scale
            measureResizePreviewLayer.addSublayer(handle)
        }
        layer.addSublayer(measureResizePreviewLayer)
        CATransaction.commit()
        updateMeasureResizePreview()
    }

    private func updateMeasureResizePreview() {
        guard let drag = activeMeasureResizeDrag, let selected = selectedDisplayMeasureLayout() else { return }
        let frames = drag.currentPreview?.affectedMeasureIDs.compactMap {
            drag.currentPreview?.measureFrames[$0]
        } ?? [drag.currentFrame]
        let selection = UIBezierPath()
        for frame in frames { selection.append(UIBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 10), cornerRadius: 6)) }
        let guides = UIBezierPath()
        for frame in frames {
            for x in [frame.minX, frame.maxX] {
                guides.move(to: CGPoint(x: x, y: frame.minY + 8))
                guides.addLine(to: CGPoint(x: x, y: frame.maxY - 8))
            }
        }
        if let preview = drag.currentPreview {
            for x in preview.evenDivisionGuideXs {
                guides.move(to: CGPoint(x: x, y: preview.rowFrame.minY - 6))
                guides.addLine(to: CGPoint(x: x, y: preview.rowFrame.maxY + 6))
            }
        }
        let aligned = drag.currentPreview?.activeEvenDivisionGuideX != nil
        let color = aligned ? UIColor.systemGreen : UIColor.systemBlue
        let handles = LeadSheetMeasureResizeGeometry.handleFrames(for: selected)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        measureResizePreviewSelection.path = selection.cgPath
        measureResizePreviewGuides.path = guides.cgPath
        measureResizePreviewGuides.strokeColor = color.withAlphaComponent(0.65).cgColor
        measureResizeLeftHandle.frame = handles.left
        measureResizeRightHandle.frame = handles.right
        CATransaction.commit()
    }

    @objc
    func handleRenderedObjectMovePan(_ recognizer: UIPanGestureRecognizer) {
        // A stationary hold wins the cue grab. The competing immediate pan
        // may fail/cancel, but must not clear the hold's frozen drag.
        if cueTextPressIsActive { return }
        defer {
            if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
                clearRenderedObjectMoveTouch()
            }
        }
        if recognizer.state == .began
            || ((recognizer.state == .cancelled || recognizer.state == .failed)
                && (renderedObjectMoveAdmittedDrag != nil || renderedObjectMoveStartsOnFreeInkArticulation)) {
            renderedEditTapIntent.cancelForDrag()
        }
        if recognizer.state == .began {
            guard !isInteractionSuspended, renderedObjectMoveTouchStart != nil else { return }
            let startPoint = renderedObjectMoveStartLocation(for: recognizer)
            if renderedObjectMoveStartsOnFreeInkArticulation,
               beginFreeInkArticulationDrag(at: startPoint) {
                updateFreeInkArticulationDrag(to: recognizer.location(in: self))
                return
            }
        } else if freeInkArticulationDrag != nil {
            switch recognizer.state {
            case .changed:
                updateFreeInkArticulationDrag(to: recognizer.location(in: self))
            case .ended:
                endFreeInkArticulationDrag(at: recognizer.location(in: self))
            case .cancelled, .failed:
                cancelFreeInkArticulationDrag()
            default:
                break
            }
            return
        }
        let location = recognizer.location(in: self)
        if activePaperMeasureMove != nil {
            handlePaperMeasureMovePan(recognizer)
            return
        }
        if activeAnnotationPositionDrag != nil {
            handleAnnotationPositionPan(recognizer)
            return
        }
        if endingEditInteraction.isActive {
            handleEndingEditPan(recognizer)
            return
        }
        if activeCueTextMoveDrag != nil {
            handleCueTextMovePan(recognizer)
            return
        }

        if activeRoadmapMarkerEditDrag != nil {
            handleRoadmapMarkerEditPan(recognizer)
            return
        }

        if activeChordResizeDrag != nil {
            handleChordResizePan(recognizer)
            return
        }

        if recognizer.state == .began {
            guard let dragState = renderedObjectMoveAdmittedDrag else {
                activeChordMoveDrag = nil
                setNeedsDisplay()
                return
            }

            switch (dragState.target.objectID, dragState.target.action) {
            case (.measure(_), .move):
                handlePaperMeasureMovePan(recognizer)
                return
            case (_, .moveVertically):
                if beginAnnotationPositionDrag(dragState, at: location) { return }
            case (.endingSpan(_), .move), (.endingSpan(_), .resizeTrailing):
                handleEndingEditPan(recognizer)
                return
            case (.cueText(_), .move):
                if beginsAsVerticalAnnotationDrag(dragState, at: location) { return }
                handleCueTextMovePan(recognizer)
                return
            case (.roadmapMarker(_), .move):
                if beginsAsVerticalAnnotationDrag(dragState, at: location) { return }
                handleRoadmapMarkerEditPan(recognizer)
                return
            case (.chord(_), .resizeLeading), (.chord(_), .resizeTrailing):
                handleChordResizePan(recognizer)
                return
            case (.chord(_), .move):
                break
            default:
                activeChordMoveDrag = nil
                setNeedsDisplay()
                return
            }
        }

        switch recognizer.state {
        case .began:
            let startLocation = renderedObjectMoveStartLocation(for: recognizer)
            guard let pageLayout,
                  let target = renderedObjectMoveAdmittedDrag?.target,
                  case .chord(let chordID) = target.objectID,
                  target.action == .move,
                  let chordLayout = chordLayout(
                    for: chordID,
                    in: pageLayout
                  ) else {
                activeChordMoveDrag = nil
                setNeedsDisplay()
                return
            }

            selectRenderedChordFromCanvas(chordID, opensInspector: false)
            let initialDrag = ActiveChordMoveDrag(
                chordID: chordID,
                sourcePageLayout: pageLayout,
                initialFrame: chordLayout.frame,
                currentFrame: chordLayout.frame,
                startLocation: startLocation,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint()
            )
            // UIPan has already crossed its threshold before .began. Draw that
            // accumulated movement immediately instead of waiting for .changed.
            activeChordMoveDrag = chordMoveDragWithPositionPreview(initialDrag,
                at: location, in: pageLayout)
            let renderer = notationRenderer
            chordMoveOverlayView.begin(chordLayout: chordLayout, canvasBounds: bounds,
                screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint(),
                screenScale: window?.screen.scale ?? UIScreen.main.scale,
                drawChord: renderer.drawChord)
            if let activeChordMoveDrag {
                chordMoveOverlayView.update(frame: activeChordMoveDrag.currentFrame,
                    positionPreview: activeChordMoveDrag.currentPositionPreview)
            }
            editorPerformanceMetrics.recordDragState(kind: .chordMove, state: recognizer.state)
            lockParentScrollForChordMove()
            setNeedsDisplay()
        case .changed, .ended:
            guard var activeChordMoveDrag,
                  let pageLayout else {
                if recognizer.state == .ended {
                    self.activeChordMoveDrag = nil
                    unlockParentScrollForChordMove()
                    setNeedsDisplay()
                }
                return
            }

            editorPerformanceMetrics.recordDragState(kind: .chordMove, state: recognizer.state)
            activeChordMoveDrag = chordMoveDragWithPositionPreview(
                activeChordMoveDrag,
                at: location,
                in: pageLayout
            )
            self.activeChordMoveDrag = activeChordMoveDrag
            chordMoveOverlayView.update(frame: activeChordMoveDrag.currentFrame,
                positionPreview: activeChordMoveDrag.currentPositionPreview)

            if recognizer.state == .ended {
                commitChordMove(activeChordMoveDrag, at: location)
                self.activeChordMoveDrag = nil
                unlockParentScrollForChordMove()
                setNeedsDisplay()
            }
        case .cancelled, .failed:
            if activeChordMoveDrag != nil {
                editorPerformanceMetrics.recordDragState(kind: .chordMove, state: recognizer.state)
            }
            activeChordMoveDrag = nil
            unlockParentScrollForChordMove()
            setNeedsDisplay()
        default:
            break
        }
    }

    private func handleEndingEditPan(_ recognizer: UIPanGestureRecognizer) {
        guard interactionMode == .browse, !isInteractionSuspended else {
            cancelEndingEditDrag()
            return
        }
        let start = renderedObjectMoveStartLocation(for: recognizer)
        let effect = endingEditInteraction.handle(state: recognizer.state, startLocation: start,
            location: recognizer.location(in: self), chart: chart, pageLayout: pageLayout,
            selectedEndingID: selectedEndingSpanID,
            target: recognizer.state == .began ? renderedObjectMoveAdmittedDrag?.target : nil,
            screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint())
        if effect.finished { unlockParentScrollForChordMove() }
        if effect.began { lockParentScrollForChordMove() }
        if let committed = effect.committedChart {
            applyCommittedEndingEdit(committed, action: effect.action)
        }
        if effect.needsDisplay {
            updateAnnotationPositionHandleFrames()
            setNeedsDisplay()
        }
    }

    private func beginsAsVerticalAnnotationDrag(_ admitted: RenderedEditDragState, at point: CGPoint) -> Bool {
        abs(point.y - admitted.startLocation.y) > abs(point.x - admitted.startLocation.x)
            && beginAnnotationPositionDrag(admitted, at: point)
    }

    private func beginAnnotationPositionDrag(_ admitted: RenderedEditDragState, at point: CGPoint) -> Bool {
        let objectID = admitted.target.objectID
        guard interactionMode == .browse, !isInteractionSuspended,
              renderedEditSelectionState().contains(objectID),
              let modelOffset = LeadSheetAnnotationPositionDrag.modelOffset(for: objectID, in: chart)
        else { return false }
        let visualOffset: CGFloat
        if let handle = annotationPositionHandlePlacements.first(where: { $0.frame.contains(admitted.startLocation) }) {
            visualOffset = handle.offsetFromDefault
        } else {
            switch objectID {
            case .roadmapMarker(let id):
                visualOffset = roadmapMarkerLayouts().first(where: { $0.id == id })?.verticalOffsetFromDefault ?? CGFloat(modelOffset)
            default:
                return false
            }
        }
        activeAnnotationPositionDrag = LeadSheetAnnotationPositionDrag(objectID: objectID, chartID: chart.id,
            modelOffset: modelOffset, startingOffsetFromDefault: visualOffset, startY: admitted.startLocation.y,
            screenPointsPerDisplayedPoint: canvasScreenPointsPerDisplayedPoint())
        annotationPositionDragY = point.y
        beginAnnotationMovePreview(for: objectID)
        updateAnnotationMovePreview()
        lockParentScrollForChordMove()
        setNeedsDisplay()
        return true
    }

    private func handleAnnotationPositionPan(_ recognizer: UIPanGestureRecognizer) {
        guard let drag = activeAnnotationPositionDrag else { return }
        annotationPositionDragY = recognizer.location(in: self).y
        switch recognizer.state {
        case .changed:
            updateAnnotationMovePreview()
        case .ended:
            var updated = chart
            let changed = drag.commit(in: &updated,
                selected: renderedEditSelectionState().selectedObjectID, at: annotationPositionDragY)
            cancelAnnotationPositionDrag()
            if changed { applyUpdatedChart(updated, reason: .adjustAnnotationPosition) }
        case .cancelled, .failed:
            cancelAnnotationPositionDrag()
        default:
            break
        }
    }

    private func cancelAnnotationPositionDrag() {
        guard activeAnnotationPositionDrag != nil else { return }
        activeAnnotationPositionDrag = nil
        annotationMovePreview.end()
        annotationMovePreviewSourceFrame = nil
        unlockParentScrollForChordMove()
        setNeedsDisplay()
    }

    private func annotationPositionPreviewTranslation(for objectID: RenderedEditObjectID) -> CGFloat? {
        guard let drag = activeAnnotationPositionDrag, drag.objectID == objectID else { return nil }
        return drag.previewTranslation(at: annotationPositionDragY)
    }

    private func beginAnnotationMovePreview(for objectID: RenderedEditObjectID) {
        guard let pageLayout else { return }
        let cues = pageLayout.systems.flatMap(\.measures).flatMap(\.cueTextLayouts).filter {
            objectID == .cueText($0.id)
        }
        let markers = pageLayout.systems.flatMap(\.roadmapMarkerLayouts).filter {
            objectID == .roadmapMarker($0.id)
        }
        let endings = pageLayout.systems.flatMap(\.endingLayouts).filter {
            objectID == .endingSpan($0.roadmapObjectID)
        }
        let frames = cues.map(\.frame) + markers.map { LeadSheetCachedDragPreview.markerContentFrame(for: $0) }
            + endings.map(\.occupiedFrame)
        let source = frames.reduce(CGRect.null) { $0.union($1) }
        guard !source.isNull, !source.isEmpty else { return }
        annotationMovePreviewSourceFrame = source
        let renderer = notationRenderer
        annotationMovePreview.begin(contentFrame: source, in: layer,
            scale: (window?.screen.scale ?? UIScreen.main.scale) * canvasScreenPointsPerDisplayedPoint(),
            showsOutline: endings.isEmpty) {
            for cue in cues { renderer.drawCueText(cue) }
            for marker in markers { renderer.drawRoadmapMarker(marker) }
            for ending in endings { renderer.drawEnding(ending) }
        }
    }

    private func updateAnnotationMovePreview() {
        guard let drag = activeAnnotationPositionDrag, let source = annotationMovePreviewSourceFrame else { return }
        let dy = drag.previewTranslation(at: annotationPositionDragY)
        annotationMovePreview.update(contentFrame: source.offsetBy(dx: 0, dy: dy))
        let guides = UIBezierPath()
        for placement in annotationPositionHandlePlacements {
            let frame = placement.annotationFrame.offsetBy(dx: 0, dy: dy)
            let handle = placement.frame
            let start = CGPoint(x: min(max(frame.midX, handle.minX), handle.maxX),
                y: min(max(frame.midY, handle.minY), handle.maxY))
            guides.move(to: start)
            guides.addLine(to: CGPoint(x: min(max(start.x, frame.minX), frame.maxX),
                y: min(max(start.y, frame.minY), frame.maxY)))
        }
        annotationMovePreview.updateGuide(guides.cgPath)
    }

    private func updateAnnotationPositionSelection() {
        if let drag = activeAnnotationPositionDrag, !renderedEditSelectionState().contains(drag.objectID) {
            cancelAnnotationPositionDrag()
        }
        refreshAnnotationPositionHandles()
    }

    private func refreshAnnotationPositionHandles() {
        refreshCueTextAccessibility()
        let selection = renderedEditSelectionState()
        let scale = max(canvasScreenPointsPerDisplayedPoint(), 0.1)
        var placements: [LeadSheetAnnotationPositionEditOverlay.Handle] = []
        var objectID: RenderedEditObjectID?
        var modelOffset: Double = 0
        if interactionMode == .browse, !isInteractionSuspended, let pageLayout,
           let selected = selection.selectedObjectID,
           let offset = LeadSheetAnnotationPositionDrag.modelOffset(for: selected, in: chart) {
            placements = LeadSheetAnnotationPositionEditOverlay.handles(for: RenderedEditContext(
                pageLayout: pageLayout, layoutStyle: chart.layoutStyle, selection: selection,
                screenPointsPerDisplayedPoint: scale))
            objectID = selected
            modelOffset = offset
        }
        annotationPositionHandleID = objectID
        annotationPositionHandlePlacements = placements
        while annotationPositionHandleViews.count > placements.count {
            annotationPositionHandleViews.removeLast().removeFromSuperview()
        }
        while annotationPositionHandleViews.count < placements.count {
            let view = LeadSheetAnnotationPositionHandleView()
            annotationPositionHandleViews.append(view)
            addSubview(view)
        }
        for (view, placement) in zip(annotationPositionHandleViews, placements) {
            view.updateFrame(placement.frame, scale: scale, modelOffset: modelOffset)
            view.adjustment = { [weak self] movement in
                guard let self, let objectID, self.renderedEditSelectionState().contains(objectID) else { return }
                var updated = self.chart
                let offset = Double(placement.offsetFromDefault + movement / scale)
                let changed = LeadSheetAnnotationPositionDrag.setOffset(offset, for: objectID, in: &updated)
                if changed {
                    self.applyUpdatedChart(updated, reason: .adjustAnnotationPosition)
                }
            }
        }
        updateAnnotationPositionHandleFrames()
    }

    private func updateAnnotationPositionHandleFrames() {
        let placements = annotationPositionHandlePlacements
        let scale = max(canvasScreenPointsPerDisplayedPoint(), 0.1)
        displayedAnnotationPositionHandles = annotationPositionHandlePreview(from: placements, scale: scale)
        for (index, view) in annotationPositionHandleViews.enumerated() {
            if index < displayedAnnotationPositionHandles.count {
                view.frame = displayedAnnotationPositionHandles[index].frame
                view.isHidden = false
            } else {
                view.isHidden = true
            }
        }
    }

    private func annotationPositionHandlePreview(
        from placements: [LeadSheetAnnotationPositionEditOverlay.Handle], scale: CGFloat
    ) -> [LeadSheetAnnotationPositionEditOverlay.Handle] {
        let dx: CGFloat
        let dy: CGFloat
        switch annotationPositionHandleID {
        case .roadmapMarker(let id) where activeRoadmapMarkerEditDrag?.markerID == id:
            guard let drag = activeRoadmapMarkerEditDrag else { return placements }
            dx = drag.currentFrame.minX - drag.initialFrame.minX
            dy = 0
        case .endingSpan:
            guard let segments = endingEditInteraction.projectedSegments, let pageLayout else { return placements }
            var pairs = Array(zip(placements, segments))
            if !pairs.isEmpty, endingEditInteraction.dragFeedback?.action == .resizeTrailing,
               let trailingPlacement = placements.last, let trailingSegment = segments.last {
                pairs[pairs.count - 1] = (trailingPlacement, trailingSegment)
            }
            return pairs.map { placement, segment in
                let paper = pageLayout.systems.first { $0.index == segment.systemIndex }
                    .map { pageLayout.paperFrame(for: $0) }
                return placement.following(segment.occupiedFrame, in: paper, scale: scale)
            }
        default:
            return placements
        }
        return placements.map {
            $0.following($0.annotationFrame.offsetBy(dx: dx, dy: dy), scale: scale)
        }
    }

    private func annotationPositionTarget(at point: CGPoint, action: RenderedEditAction) -> RenderedEditHitTarget? {
        guard let objectID = annotationPositionHandleID,
              renderedEditSelectionState().contains(objectID),
              let placement = displayedAnnotationPositionHandles.first(where: { $0.frame.contains(point) })
        else { return nil }
        return RenderedEditHitTarget(objectID: objectID, action: action, priority: .selectedObjectEditControl,
            frame: placement.frame, requiresSelection: true, mutationRisk: action.isMove ? .visual : .nonMutating)
    }

    private func drawAnnotationPositionFeedback() {
        if annotationMovePreview.isActive { return }
        guard let objectID = annotationPositionHandleID else { return }
        let scale = max(canvasScreenPointsPerDisplayedPoint(), 0.1)
        let dy = annotationPositionPreviewTranslation(for: objectID)
        for placement in displayedAnnotationPositionHandles {
            let frame = placement.annotationFrame.offsetBy(dx: 0, dy: dy ?? 0)
            let path = UIBezierPath()
            let nearest = CGPoint(x: min(max(frame.midX, placement.frame.minX), placement.frame.maxX),
                y: min(max(frame.midY, placement.frame.minY), placement.frame.maxY))
            path.move(to: nearest)
            path.addLine(to: CGPoint(x: min(max(nearest.x, frame.minX), frame.maxX),
                y: min(max(nearest.y, frame.minY), frame.maxY)))
            if dy != nil {
                path.append(UIBezierPath(roundedRect: frame.insetBy(dx: -3 / scale, dy: -3 / scale),
                    cornerRadius: 4 / scale))
            }
            UIColor.systemBlue.withAlphaComponent(dy == nil ? 0.44 : 0.85).setStroke()
            path.lineWidth = 1.3 / scale
            path.stroke()
        }
    }

    private func freeInkArticulationHit(at point: CGPoint)
        -> (mark: FreeInkArticulation, target: FreeInkArticulationPlacement.Target)? {
        guard interactionMode == .browse, !isInteractionSuspended, let pageLayout else { return nil }
        let padding = 12 / max(canvasScreenPointsPerDisplayedPoint(), 0.1)
        var nearest: (mark: FreeInkArticulation, target: FreeInkArticulationPlacement.Target)?
        var nearestDistance = CGFloat.infinity
        for mark in chart.freeInkArticulations.reversed() {
            guard let target = FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: pageLayout),
                  target.markFrame.insetBy(dx: -padding, dy: -padding).contains(point) else { continue }
            let distance = hypot(point.x - target.center.x, point.y - target.center.y)
            guard distance < nearestDistance else { continue }
            nearest = (mark, target)
            nearestDistance = distance
        }
        return nearest
    }

    func beginFreeInkArticulationDrag(at point: CGPoint) -> Bool {
        guard let hit = freeInkArticulationHit(at: point) else { return false }
        let pageInkBounds = savedPageInkCanvasView.isHidden ? [] :
            savedPageInkCanvasView.drawing.strokes.map { convert($0.renderBounds, from: savedPageInkCanvasView) }
        let drag = FreeInkArticulationDrag(chartID: chart.id,
            mark: hit.mark, target: hit.target, startPoint: point, pageInkBounds: pageInkBounds)
        freeInkArticulationDrag = drag
        selectFreeInkArticulation(hit.mark.id)
        refreshFreeInkArticulationDeleteButton()
        lockParentScrollForChordMove()
        prepareFreeInkArticulationDragOverlay(for: drag)
        setNeedsDisplay()
        return true
    }

    @discardableResult
    func updateFreeInkArticulationDrag(to point: CGPoint) -> FreeInkArticulationPlacement.AttachmentMatch? {
        guard var drag = freeInkArticulationDrag, let pageLayout else { return nil }
        drag.translation = CGPoint(x: point.x - drag.startPoint.x, y: point.y - drag.startPoint.y)
        if drag.attachment?.retains(at: drag.center) != true {
            let usesStaffAnchors = chart.layoutStyle == .rhythmSectionSheet
            let nearbyInk = usesStaffAnchors
                ? measureInkBounds(near: drag.center, in: pageLayout, cache: &drag.measureInkBounds) : []
            drag.attachment = FreeInkArticulationPlacement.attachment(near: drag.center, chart: chart,
                pageLayout: pageLayout, staffInkBounds: usesStaffAnchors ? drag.pageInkBounds + nearbyInk : [],
                allowsBareStaff: usesStaffAnchors)
        }
        freeInkArticulationDrag = drag
        // Keep the chart backing clean during the pan. Only the glyph and guide move.
        updateFreeInkArticulationDragOverlay(for: drag)
        return drag.attachment
    }

    @discardableResult
    func endFreeInkArticulationDrag(at point: CGPoint) -> Bool {
        updateFreeInkArticulationDrag(to: point)
        guard let drag = freeInkArticulationDrag else { return false }
        cancelFreeInkArticulationDrag()
        guard drag.chartID == chart.id, chart.freeInkArticulations.contains(drag.mark) else { return false }
        return commitFreeInkArticulationMove(id: drag.mark.id, to: drag.center, attachment: drag.attachment)
    }

    func cancelFreeInkArticulationDrag() {
        guard freeInkArticulationDrag != nil else { return }
        freeInkArticulationDrag = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        freeInkArticulationDragOverlay.removeFromSuperlayer()
        freeInkArticulationDragGlyph.contents = nil
        CATransaction.commit()
        unlockParentScrollForChordMove()
        refreshFreeInkArticulationDeleteButton()
        setNeedsDisplay()
    }

    @discardableResult
    func handleFreeInkArticulationTap(at point: CGPoint) -> Bool {
        guard let hit = freeInkArticulationHit(at: point) else {
            selectedFreeInkArticulationID = nil
            return false
        }
        selectFreeInkArticulation(hit.mark.id)
        return true
    }

    private func selectFreeInkArticulation(_ id: UUID) {
        guard selectedFreeInkArticulationID != id else { return }
        selectedFreeInkArticulationID = id
        selectedEndingSpanID = nil
        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedCueTextID = nil
        updateSelectedRoadmapMarkerID(nil)
        selectedNoteSelection = nil
        applyTapSelection(nil)
    }

    private func selectedFreeInkArticulationTarget()
        -> (mark: FreeInkArticulation, target: FreeInkArticulationPlacement.Target)? {
        guard interactionMode == .browse, !isInteractionSuspended,
              freeInkArticulationDrag == nil, let pageLayout, let selectedFreeInkArticulationID,
              let mark = chart.freeInkArticulations.first(where: { $0.id == selectedFreeInkArticulationID }),
              let target = FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: pageLayout)
        else { return nil }
        return (mark, target)
    }

    private func refreshFreeInkArticulationDeleteButton() {
        guard let selection = selectedFreeInkArticulationTarget() else {
            freeInkArticulationDeleteButton.isHidden = true
            return
        }

        let scale = max(canvasScreenPointsPerDisplayedPoint(), 0.1)
        var availableFrame = bounds
        if let viewport = enclosingParentScrollView() {
            let visibleFrame = convert(viewport.bounds, from: viewport).intersection(bounds)
            if visibleFrame.contains(selection.target.center) {
                availableFrame = visibleFrame
            }
        }
        let size = min(44 / scale, availableFrame.width, availableFrame.height)
        let markFrame = selection.target.markFrame
        let gap = 4 / scale
        let right = markFrame.maxX + gap
        let left = markFrame.minX - gap - size
        let x = right + size <= availableFrame.maxX ? right : left
        let y = markFrame.midY - size / 2
        freeInkArticulationDeleteButton.frame = CGRect(
            x: min(max(x, availableFrame.minX), availableFrame.maxX - size),
            y: min(max(y, availableFrame.minY), availableFrame.maxY - size), width: size, height: size)
        freeInkArticulationDeleteButton.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17 / scale, weight: .semibold)),
            for: .normal)
        freeInkArticulationDeleteButton.accessibilityLabel = "Delete \(selection.mark.kind.title.lowercased())"
        freeInkArticulationDeleteButton.isHidden = false
    }

    @objc
    private func deleteSelectedFreeInkArticulation() {
        guard interactionMode == .browse, !isInteractionSuspended, freeInkArticulationDrag == nil,
              let selectedFreeInkArticulationID,
              let index = chart.freeInkArticulations.firstIndex(where: { $0.id == selectedFreeInkArticulationID })
        else { return }

        var updated = chart
        let mark = updated.freeInkArticulations.remove(at: index)
        updated.updatedAt = .now
        lastDeletedFreeInkArticulation = (chart.id, mark, index)
        self.selectedFreeInkArticulationID = nil
        onFreeInkArticulationWillSave?()
        applyUpdatedChart(updated, reason: .deleteFreeInkArticulation)
        onFreeInkArticulationDeletionAvailabilityChanged?(true)
    }

    @discardableResult
    func undoFreeInkArticulationDeletion() -> Bool {
        guard interactionMode == .browse, !isInteractionSuspended,
              let deleted = lastDeletedFreeInkArticulation, deleted.chartID == chart.id,
              !chart.freeInkArticulations.contains(where: { $0.id == deleted.mark.id })
        else { return false }

        var updated = chart
        updated.freeInkArticulations.insert(deleted.mark,
            at: min(deleted.index, updated.freeInkArticulations.count))
        updated.updatedAt = .now
        lastDeletedFreeInkArticulation = nil
        onFreeInkArticulationWillSave?()
        applyUpdatedChart(updated, reason: .undoFreeInkArticulationDeletion)
        selectFreeInkArticulation(deleted.mark.id)
        onFreeInkArticulationDeletionAvailabilityChanged?(false)
        return true
    }

    private func commitFreeInkArticulationMove(id: UUID, to point: CGPoint,
        attachment: FreeInkArticulationPlacement.AttachmentMatch?) -> Bool {
        guard interactionMode == .browse, !isInteractionSuspended, let pageLayout,
              let pagePoint = FreeInkArticulationPlacement.pagePoint(at: point, pageLayout: pageLayout),
              let index = chart.freeInkArticulations.firstIndex(where: { $0.id == id }) else { return false }
        var updated = chart
        updated.freeInkArticulations[index].measureID = attachment?.measureID
        updated.freeInkArticulations[index].beatIndex = nil
        updated.freeInkArticulations[index].attachment = attachment?.attachment
        updated.freeInkArticulations[index].pagePoint = pagePoint
        guard updated != chart else { return false }
        updated.updatedAt = .now
        onFreeInkArticulationWillSave?()
        applyUpdatedChart(updated, reason: .moveFreeInkArticulation)
        return true
    }

    private func cancelEndingEditDrag() {
        guard endingEditInteraction.cancel() else { return }
        updateAnnotationPositionHandleFrames()
        unlockParentScrollForChordMove()
        setNeedsDisplay()
    }

    /// Keep the contextual Measures/Repeats anchor with the selected ending
    /// after a move. Updating that anchor does not deselect the ending.
    func applyCommittedEndingEdit(_ committed: Chart, action: RenderedEditAction?) {
        guard committed.id == chart.id, committed != chart,
              action == .move || action == .resizeTrailing,
              let endingID = selectedEndingSpanID,
              let ending = committed.roadmapObject(id: endingID), ending.type.isEnding else { return }
        applyUpdatedChart(committed, reason: action == .resizeTrailing ? .resizeEndingSpan : .moveEndingSpan)
        applyTapSelection(ending.startMeasureID)
    }

    private func beginChordResizeGripPreview(for drag: ActiveChordResizeDrag) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chordResizeGrip.name = "chordResize.activeGrip"
        layer.addSublayer(chordResizeGrip)
        CATransaction.commit()
        updateChordResizeGripPreview(for: drag)
    }

    private func updateChordResizeGripPreview(for drag: ActiveChordResizeDrag) {
        guard chordResizeGrip.superlayer != nil else { return }
        let frame = LeadSheetChordEditOverlayGeometry.resizeControlFrame(forChordFrame: drag.currentFrame,
            edge: drag.edge, screenPointsPerDisplayedPoint: drag.screenPointsPerDisplayedPoint)
        var image: UIImage?
        if chordResizeGripImageSize != frame.size || chordResizeGrip.contents == nil {
            let format = UIGraphicsImageRendererFormat()
            format.scale = (window?.screen.scale ?? UIScreen.main.scale) * max(0.05, drag.screenPointsPerDisplayedPoint)
            image = UIGraphicsImageRenderer(size: frame.size, format: format).image { context in
                context.cgContext.translateBy(x: -frame.minX, y: -frame.minY)
                drawChordResizeHandle(frame, isActive: true,
                    screenPointsPerDisplayedPoint: drag.screenPointsPerDisplayedPoint)
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let image {
            chordResizeGrip.contents = image.cgImage
            chordResizeGrip.contentsScale = image.scale
            chordResizeGripImageSize = frame.size
        }
        chordResizeGrip.frame = frame
        CATransaction.commit()
    }

    private func handleChordResizePan(_ recognizer: UIPanGestureRecognizer) {
        let location = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            guard let pageLayout,
                  let target = renderedObjectMoveAdmittedDrag?.target,
                  case .chord(let chordID) = target.objectID,
                  target.action == .resizeLeading || target.action == .resizeTrailing,
                  var drag = admittedChordResizeDrag,
                  drag.chordID == chordID,
                  chart.chordEvent(id: chordID) != nil else {
                activeChordResizeDrag = nil
                setNeedsDisplay()
                return
            }

            selectedChordID = chordID
            drag.currentFrame = LeadSheetChordResizeDragPolicy.previewFrame(for: drag,
                at: location, boundedBy: paperFrame(containing: drag.initialFrame, in: pageLayout))
            activeChordResizeDrag = drag
            if let glyph = chordLayout(for: chordID, in: drag.sourcePageLayout) {
                let renderer = notationRenderer
                chordResizePreview.begin(contentFrame: glyph.frame, in: layer,
                    scale: (window?.screen.scale ?? UIScreen.main.scale) * canvasScreenPointsPerDisplayedPoint()) {
                    renderer.drawChord(glyph)
                }
                beginChordResizeGripPreview(for: drag)
                chordResizePreview.update(contentFrame: drag.currentFrame)
                updateChordResizeGripPreview(for: drag)
            }
            editorPerformanceMetrics.recordDragState(kind: .chordResize, state: recognizer.state)
            lockParentScrollForChordMove()
            setNeedsDisplay()

        case .changed, .ended:
            guard var activeChordResizeDrag,
                  let pageLayout else {
                if recognizer.state == .ended {
                    self.activeChordResizeDrag = nil
                    unlockParentScrollForChordMove()
                    setNeedsDisplay()
                }
                return
            }

            editorPerformanceMetrics.recordDragState(kind: .chordResize, state: recognizer.state)
            let activePaperFrame = paperFrame(containing: activeChordResizeDrag.initialFrame, in: pageLayout)
            activeChordResizeDrag.currentFrame = LeadSheetChordResizeDragPolicy.previewFrame(
                for: activeChordResizeDrag,
                at: location,
                boundedBy: activePaperFrame
            )
            self.activeChordResizeDrag = activeChordResizeDrag
            chordResizePreview.update(contentFrame: activeChordResizeDrag.currentFrame)
            updateChordResizeGripPreview(for: activeChordResizeDrag)

            if recognizer.state == .ended {
                if LeadSheetChordResizeDragPolicy.hasMeaningfulTranslation(for: activeChordResizeDrag, at: location) {
                    commitChordResize(activeChordResizeDrag)
                }
                self.activeChordResizeDrag = nil
                unlockParentScrollForChordMove()
                setNeedsDisplay()
            }

        case .cancelled, .failed:
            if activeChordResizeDrag != nil {
                editorPerformanceMetrics.recordDragState(kind: .chordResize, state: recognizer.state)
            }
            activeChordResizeDrag = nil
            unlockParentScrollForChordMove()
            setNeedsDisplay()

        default:
            break
        }
    }

    private func commitChordResize(_ activeChordResizeDrag: ActiveChordResizeDrag) {
        var updatedChart = chart
        var didChange = false

        didChange = updatedChart.setChordEventManualHorizontalScale(
            LeadSheetChordResizeDragPolicy.horizontalScale(for: activeChordResizeDrag),
            for: activeChordResizeDrag.chordID
        ) != nil || didChange

        if let placement = LeadSheetChordResizeDragPolicy.visualPlacement(for: activeChordResizeDrag) {
            didChange = updatedChart.moveChordEventInCommittedChordLane(
                activeChordResizeDrag.chordID,
                to: placement.measureID,
                atFraction: nil,
                visualFraction: placement.fraction,
                preserveMusicalPlacement: true,
                allowsLeadingVisualInset: activeChordResizeDrag.edge == .leading ? true : nil
            ) || didChange
        }

        guard didChange else {
            return
        }

        applyUpdatedChart(updatedChart, reason: .resizeChord)
        selectedChordID = activeChordResizeDrag.chordID
    }

    private func chordLayout(
        for chordID: UUID,
        in pageLayout: LeadSheetPageLayout
    ) -> LeadSheetChordLayout? {
        pageLayout.systems
            .flatMap(\.measures)
            .flatMap(\.chordLayouts)
            .first { $0.id == chordID }
    }

    private func paperFrame(containing frame: CGRect, in pageLayout: LeadSheetPageLayout) -> CGRect {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return pageLayout.paperFrame(containing: center) ?? pageLayout.paperFrame
    }

    private func chordMoveDragWithPositionPreview(
        _ drag: ActiveChordMoveDrag,
        at location: CGPoint,
        in pageLayout: LeadSheetPageLayout
    ) -> ActiveChordMoveDrag {
        var updatedDrag = drag
        let activePaperFrame = paperFrame(containing: drag.initialFrame, in: pageLayout)
        updatedDrag.currentFrame = LeadSheetChordMoveDragPolicy.previewFrame(
            for: drag,
            at: location,
            boundedBy: activePaperFrame
        )
        updatedDrag.currentPositionPreview = LeadSheetChordMoveDragPolicy.positionPreview(
            at: location,
            for: updatedDrag,
            chart: chart
        )

        guard let positionPreview = updatedDrag.currentPositionPreview else {
            return updatedDrag
        }

        var positionedFrame = updatedDrag.currentFrame
        positionedFrame.origin.x = positionPreview.targetX
        updatedDrag.currentFrame = positionedFrame
        return updatedDrag
    }

    private func commitChordMove(
        _ activeChordMoveDrag: ActiveChordMoveDrag,
        at location: CGPoint
    ) {
        var updatedChart = chart
        guard LeadSheetChordMoveDragPolicy.commit(activeChordMoveDrag, at: location, in: &updatedChart) else {
            return
        }

        applyUpdatedChart(updatedChart, reason: .moveChord)
    }

    private func handleCueTextMovePan(_ recognizer: UIPanGestureRecognizer) {
        handleCueTextMove(state: recognizer.state, location: recognizer.location(in: self),
            admittedDrag: admittedCueTextMoveDrag)
    }

    private func handleCueTextMove(state: UIGestureRecognizer.State, location: CGPoint,
        admittedDrag: ActiveCueTextMoveDrag?) {
        switch state {
        case .began:
            guard var drag = admittedDrag,
                  let cueText = chart.cueText(id: drag.cueTextID), cueText == drag.sourceCue else {
                activeCueTextMoveDrag = nil
                setNeedsDisplay()
                return
            }

            LeadSheetCueTextMoveDragPolicy.update(&drag, at: location)
            activeCueTextMoveDrag = drag
            if let projection = drag.currentProjection {
                updateCueTextMoveOverlay(projection.cueLayout, attachmentGuide: projection.attachmentGuide)
            }
            editorPerformanceMetrics.recordDragState(kind: .cueTextMove, state: state)
            lockParentScrollForChordMove()
            setNeedsDisplay()

        case .changed, .ended:
            guard var activeCueTextMoveDrag else {
                if state == .ended {
                    unlockParentScrollForChordMove()
                }
                return
            }

            editorPerformanceMetrics.recordDragState(kind: .cueTextMove, state: state)
            LeadSheetCueTextMoveDragPolicy.update(&activeCueTextMoveDrag, at: location)
            self.activeCueTextMoveDrag = activeCueTextMoveDrag
            if let projection = activeCueTextMoveDrag.currentProjection {
                updateCueTextMoveOverlay(projection.cueLayout, attachmentGuide: projection.attachmentGuide)
            }

            if state == .ended {
                LeadSheetCueTextMoveDragPolicy.finish(&activeCueTextMoveDrag)
                self.activeCueTextMoveDrag = nil
                var updatedChart = chart
                if LeadSheetCueTextMoveDragPolicy.commit(activeCueTextMoveDrag, in: &updatedChart) {
                    applyUpdatedChart(updatedChart, reason: .moveCueText)
                    if let moved = updatedChart.cueText(id: activeCueTextMoveDrag.cueTextID) {
                        if cueTextPressIsActive {
                            if selectedCueTextID == moved.id, selectedMeasureID != moved.anchorMeasureID {
                                applyTapSelection(moved.anchorMeasureID)
                            }
                        } else {
                            selectCueTextFromCanvas(moved)
                        }
                    }
                }
                unlockParentScrollForChordMove()
                setNeedsDisplay()
            }

        case .cancelled, .failed:
            if activeCueTextMoveDrag != nil {
                editorPerformanceMetrics.recordDragState(kind: .cueTextMove, state: state)
            }
            activeCueTextMoveDrag = nil
            unlockParentScrollForChordMove()
            setNeedsDisplay()

        default:
            break
        }
    }

    private func handleRoadmapMarkerEditPan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            guard let target = renderedObjectMoveAdmittedDrag?.target,
                  case .roadmapMarker(let markerID) = target.objectID,
                  let markerLayout = roadmapMarkerLayouts().first(where: { $0.id == markerID }) else {
                activeRoadmapMarkerEditDrag = nil
                setNeedsDisplay()
                return
            }

            selectRoadmapMarkerFromCanvas(markerLayout)
            activeRoadmapMarkerEditDrag = ActiveRoadmapMarkerEditDrag(
                markerID: markerLayout.id,
                initialFrame: markerLayout.frame,
                currentFrame: markerLayout.frame,
                movementFrame: markerLayout.movementFrame
            )
            let renderer = notationRenderer
            let contentFrame = LeadSheetCachedDragPreview.markerContentFrame(for: markerLayout)
            roadmapMovePreviewSourceFrame = contentFrame
            roadmapMovePreview.begin(contentFrame: contentFrame, in: layer,
                scale: (window?.screen.scale ?? UIScreen.main.scale) * canvasScreenPointsPerDisplayedPoint()) {
                renderer.drawRoadmapMarker(markerLayout)
            }
            editorPerformanceMetrics.recordDragState(kind: .roadmapMarkerMove, state: recognizer.state)
            lockParentScrollForChordMove()
            setNeedsDisplay()

        case .changed, .ended:
            guard var activeRoadmapMarkerEditDrag else {
                if recognizer.state == .ended {
                    unlockParentScrollForChordMove()
                }
                return
            }

            editorPerformanceMetrics.recordDragState(kind: .roadmapMarkerMove, state: recognizer.state)
            let translation = recognizer.translation(in: self)
            let proposedFrame = activeRoadmapMarkerEditDrag.initialFrame.offsetBy(
                dx: translation.x,
                dy: 0
            )
            let clampedFrame = LeadSheetRoadmapMarkerEditOverlayGeometry.clampedFrame(
                proposedFrame,
                in: activeRoadmapMarkerEditDrag.movementFrame
            )
            activeRoadmapMarkerEditDrag.currentFrame = clampedFrame
            self.activeRoadmapMarkerEditDrag = activeRoadmapMarkerEditDrag
            if let source = roadmapMovePreviewSourceFrame {
                roadmapMovePreview.update(contentFrame: source.offsetBy(
                    dx: clampedFrame.minX - activeRoadmapMarkerEditDrag.initialFrame.minX, dy: 0))
            }

            if recognizer.state == .ended {
                self.activeRoadmapMarkerEditDrag = nil
                let normalizedOffset = LeadSheetRoadmapMarkerEditOverlayGeometry.normalizedOffset(
                    for: clampedFrame,
                    in: activeRoadmapMarkerEditDrag.movementFrame
                )
                var updatedChart = chart
                if updatedChart.movePointRoadmapMarkerHorizontally(
                    activeRoadmapMarkerEditDrag.markerID,
                    toNormalizedOffset: normalizedOffset
                ) {
                    applyUpdatedChart(updatedChart, reason: .moveRoadmapMarker)
                }
                unlockParentScrollForChordMove()
                setNeedsDisplay()
            }

        case .cancelled, .failed:
            if activeRoadmapMarkerEditDrag != nil {
                editorPerformanceMetrics.recordDragState(kind: .roadmapMarkerMove, state: recognizer.state)
            }
            activeRoadmapMarkerEditDrag = nil
            unlockParentScrollForChordMove()
            setNeedsDisplay()

        default:
            break
        }
    }

    private func syncPageInkCanvas() {
        syncSavedHeaderInkCanvas()
        syncSavedPageInkCanvas()
        ChordLaneLocalBreadcrumbs.record(
            "sync_page_ink_canvas",
            fields: [
                "mode": interactionMode,
                "hasActiveScope": activeInkScope() != nil,
                "canvasStrokes": activeCanvasStrokeCount,
                "isDirtyChord": inkAuthoringSessionState.isDirty(.chord)
            ]
        )
        guard let activeInkScope = activeInkScope() else {
            hasDeferredActiveInkGeometrySync = false
            if !interactionMode.allowsAnyInkEditing {
                ChordLaneLocalBreadcrumbs.record(
                    "sync_hide_no_ink_mode",
                    fields: ["mode": interactionMode]
                )
                setInkCanvasAvailability(isVisible: false, allowsInteraction: false)
                pageInkCanvasView.localInputFrames = []
                activeCanvasScopeIdentity = nil
                activeCanvasScope = nil
                activeCanvasCoordinateSpace = nil
                pageInkReprojectionSource = nil
                updateChordInkConfirmOverlayVisibility()
                return
            }

            persistActiveInkIfNeeded()
            ChordLaneLocalBreadcrumbs.record(
                "sync_hide_no_active_scope",
                fields: ["mode": interactionMode]
            )
            setInkCanvasAvailability(isVisible: false)
            pageInkCanvasView.localInputFrames = []
            activeCanvasScopeIdentity = nil
            activeCanvasScope = nil
            activeCanvasCoordinateSpace = nil
            pageInkReprojectionSource = nil
            updateChordInkConfirmOverlayVisibility()
            return
        }

        LeadSheetLiveInkCanvasAppearancePolicy.configure(pageInkCanvasView)
        let targetScopeIdentity = activeInkScope.identity
        let outgoingCanvasScope = activeCanvasScope
        let switchedInkScope = activeCanvasScopeIdentity != nil
            && activeCanvasScopeIdentity != targetScopeIdentity
        let targetCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(
            for: activeInkScope,
            pageLayout: pageLayout
        )
        let residentCoordinateSpace = activeCanvasCoordinateSpace
            ?? PersistentInkCoordinateSpace(size: pageInkCanvasView.bounds.size)
        let hasCoordinateSpaceChange = residentCoordinateSpace != targetCoordinateSpace
        let hasResidentGeometryChange = activeCanvasScopeIdentity == targetScopeIdentity
            && (pageInkCanvasView.frame != activeInkScope.frame || hasCoordinateSpaceChange)
        if isUsingInkTool, hasResidentGeometryChange {
            // Keep the in-flight stroke, frame and coordinate metadata together.
            // Drawing callbacks may continue, but no old-frame background work
            // may resume until the completed stroke has been reprojected.
            hasDeferredActiveInkGeometrySync = true
            if let role = activeInkAuthoringSessionRole() {
                // A final PencilKit drawing callback can lag tool end. The
                // resident source still owns this deferred handoff.
                inkAuthoringSessionState.markDirty(role)
            }
            cancelPendingInkSessionScheduledWork()
            return
        }
        // A chart echo can arrive before a newly started stroke has marked
        // its canvas dirty. Same-frame reloads would still cancel native ink.
        if chordContactBaseline != nil, interactionMode.allowsChordInkEditing,
           activeCanvasScopeIdentity == targetScopeIdentity, !hasResidentGeometryChange {
            return
        }
        let shouldPreserveDirtyActiveCanvas = LeadSheetInkCanvasSyncPolicy.shouldPreserveDirtyActiveCanvas(
            activeInkScope: activeInkScope,
            interactionMode: interactionMode,
            sessionState: inkAuthoringSessionState,
            didSwitchInkScope: switchedInkScope
        )
        var didReprojectActiveCanvas = false
        if switchedInkScope {
            hasDeferredActiveInkGeometrySync = false
            if let outgoingCanvasScope {
                persistActiveInkIfNeeded(activeInkScope: outgoingCanvasScope)
            }
            activeCanvasCoordinateSpace = nil
            pageInkReprojectionSource = nil
        } else if LeadSheetInkCanvasSyncPolicy.shouldReprojectActiveCanvas(
            currentScopeIdentity: activeCanvasScopeIdentity,
            targetScopeIdentity: targetScopeIdentity,
            shouldPreserveDirtyActiveCanvas: shouldPreserveDirtyActiveCanvas,
            hasCoordinateSpaceChange: hasCoordinateSpaceChange
        ) {
            didReprojectActiveCanvas = reprojectActiveCanvasDrawingIfNeeded(
                activeInkScope: activeInkScope,
                to: targetCoordinateSpace
            )
        }
        if hasResidentGeometryChange, !didReprojectActiveCanvas {
            consumedChordSource = nil
            // An origin-only frame change still invalidates captured targeting
            // geometry even though the drawing's local coordinates are equal.
            invalidatePendingInkWorkAfterProgrammaticCanvasChange(
                strokeCount: pageInkCanvasView.drawing.strokes.count,
                preservesPageInkReprojectionSource: true
            )
        }
        setInkCanvasAvailability(isVisible: true, allowsInteraction: true)
        pageInkCanvasView.frame = activeInkScope.frame
        pageInkCanvasView.contentSize = activeInkScope.frame.size
        pageInkCanvasView.localInputFrames = activeInkScope.localInputFrames
        updateChordInkConfirmOverlayVisibility()
        if shouldPreserveDirtyActiveCanvas {
            ChordLaneLocalBreadcrumbs.record(
                "sync_preserve_dirty_active_canvas",
                fields: [
                    "mode": interactionMode,
                    "canvasStrokes": activeCanvasStrokeCount,
                    "switchedScope": switchedInkScope
                ]
            )
            activeCanvasScopeIdentity = targetScopeIdentity
            activeCanvasScope = activeInkScope
            if hasResidentGeometryChange, !hasDeferredActiveInkGeometrySync {
                scheduleInkSessionWorkAfterDrawingChange(
                    strokeCount: activeCanvasStrokeCount,
                    activeRole: activeInkAuthoringSessionRole()
                )
            }
            updateInkCanvasFocus()
            scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
            bootstrapRestoredChordDraftPreviewIfNeeded(reason: "preserved_dirty_active_canvas")
            return
        }

        let desiredData = activeInkScope.drawingData(in: chart)
        let desiredCoordinateSpace = activeInkScope.drawingCoordinateSpace(in: chart)
        let sourceCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.sourceCoordinateSpace(
            desiredCoordinateSpace,
            for: activeInkScope,
            chart: chart
        )
        if let migrated = LeadSheetPersistentInkCoordinateSpacePolicy.migratingLegacyChordScopeDrawing(
            from: desiredData, sourceCoordinateSpace: sourceCoordinateSpace,
            activeInkScope: activeInkScope, pageLayout: pageLayout) {
            let serialization = LeadSheetPersistentInkColorPolicy.serialization(for: migrated)
            inkPersistenceCoordinator.recordPendingPersistedInk(activeInkScope: activeInkScope,
                drawingData: serialization.drawingData, coordinateSpace: targetCoordinateSpace)
            inkAuthoringSessionState.markDirty(.chord)
            loadActiveInkDrawing(migrated, activeInkScope: activeInkScope,
                targetCoordinateSpace: targetCoordinateSpace, currentDrawingData: nil,
                desiredDrawingData: nil, sourceDrawingData: desiredData,
                sourceCoordinateSpace: sourceCoordinateSpace, source: "legacy_chord_lane_translation")
            let migratedRevision = inkDrawingRevision
            let migratedChartID = chart.id
            DispatchQueue.main.async { [weak self] in
                guard let self, self.chart.id == migratedChartID,
                      self.inkDrawingRevision == migratedRevision,
                      self.activeCanvasScope?.identity == activeInkScope.identity,
                      self.activeCanvasScope?.frame == activeInkScope.frame,
                      self.activeCanvasScope?.localInputFrames == activeInkScope.localInputFrames else { return }
                self.persistActiveInkIfNeeded(cancelPendingRecognition: false,
                    activeInkScope: activeInkScope, knownSerialization: serialization)
                self.bootstrapRestoredChordDraftPreviewIfNeeded(reason: "migrated_legacy_chord_lane")
            }
            return
        }
        if !(activeInkScope.identity == .page && pageInkReprojectionSource != nil),
           transferResidentSavedInkIfPossible(
            activeInkScope: activeInkScope,
            drawingData: desiredData,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        ) {
            return
        }

        let desiredDrawing: PKDrawing?
        if activeInkScope.identity == .page, let source = pageInkReprojectionSource {
            desiredDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                source.drawing,
                sourceCoordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                    source.coordinateSpace, chart: chart),
                targetCoordinateSpace: targetCoordinateSpace
            )
        } else {
            desiredDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                from: desiredData,
                sourceCoordinateSpace: sourceCoordinateSpace,
                targetCoordinateSpace: targetCoordinateSpace
            )
        }
        if LeadSheetInkCanvasSyncPolicy.shouldLoadIncomingCanvasDirectly(
            currentScopeIdentity: activeCanvasScopeIdentity,
            targetScopeIdentity: targetScopeIdentity
        ) {
            loadActiveInkDrawing(
                desiredDrawing,
                activeInkScope: activeInkScope,
                targetCoordinateSpace: targetCoordinateSpace,
                currentDrawingData: nil,
                desiredDrawingData: nil,
                sourceDrawingData: desiredData,
                sourceCoordinateSpace: sourceCoordinateSpace,
                source: "fresh_or_switched_scope"
            )
            return
        }

        normalizePersistentInkCanvasIfNeeded(activeInkScope: activeInkScope)
        let desiredCanvasData = desiredDrawing.flatMap { drawing in
            drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
        }
        let currentData = currentCanvasDrawingData()
        if LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
            activeInkScope: activeInkScope,
            interactionMode: interactionMode,
            sessionState: inkAuthoringSessionState,
            currentDrawingData: currentData,
            desiredDrawingData: desiredCanvasData,
            didSwitchInkScope: switchedInkScope
        ) {
            ChordLaneLocalBreadcrumbs.record(
                "sync_preserve_active_canvas",
                fields: [
                    "mode": interactionMode,
                    "canvasStrokes": activeCanvasStrokeCount,
                    "desiredBytes": desiredCanvasData?.count,
                    "switchedScope": switchedInkScope
                ]
            )
            activeCanvasScopeIdentity = targetScopeIdentity
            activeCanvasScope = activeInkScope
            updateInkCanvasFocus()
            scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
            bootstrapRestoredChordDraftPreviewIfNeeded(reason: "preserved_active_canvas")
            return
        }

        guard currentData != desiredCanvasData else {
            ChordLaneLocalBreadcrumbs.record(
                "sync_canvas_already_current",
                fields: [
                    "mode": interactionMode,
                    "canvasStrokes": activeCanvasStrokeCount,
                    "desiredBytes": desiredCanvasData?.count
                ]
            )
            activeCanvasScopeIdentity = targetScopeIdentity
            activeCanvasScope = activeInkScope
            activeCanvasCoordinateSpace = targetCoordinateSpace
            updateInkCanvasFocus()
            scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
            bootstrapRestoredChordDraftPreviewIfNeeded(reason: "already_current")
            return
        }

        if LeadSheetInkCanvasSyncPolicy.shouldTreatCanvasAsSynced(
            currentInkSnapshot: currentCanvasInkSnapshot(),
            desiredDrawingData: desiredCanvasData
        ) {
            ChordLaneLocalBreadcrumbs.record(
                "sync_treat_canvas_as_synced",
                fields: [
                    "mode": interactionMode,
                    "canvasStrokes": activeCanvasStrokeCount,
                    "desiredBytes": desiredCanvasData?.count
                ]
            )
            activeCanvasScopeIdentity = targetScopeIdentity
            activeCanvasScope = activeInkScope
            activeCanvasCoordinateSpace = targetCoordinateSpace
            updateInkCanvasFocus()
            scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
            bootstrapRestoredChordDraftPreviewIfNeeded(reason: "treated_as_synced")
            return
        }

        loadActiveInkDrawing(
            desiredDrawing,
            activeInkScope: activeInkScope,
            targetCoordinateSpace: targetCoordinateSpace,
            currentDrawingData: currentData,
            desiredDrawingData: desiredCanvasData,
            sourceDrawingData: desiredData,
            sourceCoordinateSpace: sourceCoordinateSpace,
            source: "model_changed_for_resident_scope"
        )
    }

    private func loadActiveInkDrawing(
        _ drawing: PKDrawing?,
        activeInkScope: LeadSheetActiveInkScope,
        targetCoordinateSpace: PersistentInkCoordinateSpace?,
        currentDrawingData: Data?,
        desiredDrawingData: Data?,
        sourceDrawingData: Data?,
        sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        source: String
    ) {
        let incomingDrawing = drawing ?? PKDrawing()
        let incomingStrokeCount = incomingDrawing.strokes.count
        inkPersistenceCoordinator.recordSyncLoad(strokeCount: incomingStrokeCount)
        isSyncingInkCanvasFromModel = true
        ChordLaneLocalBreadcrumbs.record(
            "sync_load_model_drawing",
            fields: [
                "mode": interactionMode,
                "currentBytes": currentDrawingData?.count,
                "desiredBytes": desiredDrawingData?.count,
                "sourceBytes": sourceDrawingData?.count,
                "source": source
            ]
        )
        updateActiveCanvasStrokeCount(incomingStrokeCount)
        pageInkCanvasView.drawing = incomingDrawing
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(
            strokeCount: incomingStrokeCount
        )
        ChordLaneLocalBreadcrumbs.record(
            "sync_loaded_model_drawing",
            fields: [
                "mode": interactionMode,
                "canvasStrokes": incomingStrokeCount,
                "source": source
            ]
        )
        activeCanvasScopeIdentity = activeInkScope.identity
        activeCanvasScope = activeInkScope
        activeCanvasCoordinateSpace = targetCoordinateSpace
        replacePageInkReprojectionSource(
            drawingData: sourceDrawingData,
            coordinateSpace: sourceCoordinateSpace,
            activeInkScope: activeInkScope
        )
        updateChordInkConfirmOverlayVisibility()
        updateInkCanvasFocus()
        scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
        bootstrapRestoredChordDraftPreviewIfNeeded(reason: "loaded_model_drawing")
    }

    private func transferResidentSavedInkIfPossible(
        activeInkScope: LeadSheetActiveInkScope,
        drawingData: Data?,
        sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        targetCoordinateSpace: PersistentInkCoordinateSpace?
    ) -> Bool {
        guard let drawingData,
              !drawingData.isEmpty else {
            return false
        }

        let targetState = LeadSheetSavedInkCanvasState(
            drawingData: drawingData,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace,
            frame: activeInkScope.frame
        )
        let residentDrawing: PKDrawing
        let residentStrokeCount: Int
        let residentSource: String
        switch activeInkScope.identity {
        case .page:
            guard savedPageInkCanvasState == targetState else {
                return false
            }
            savedPageInkPreparationSession.cancelPendingWork()
            pendingSavedPageInkCanvasState = nil
            savedPageInkCanvasView.isHidden = true
            residentDrawing = savedPageInkCanvasView.drawing
            residentStrokeCount = savedPageInkCanvasStrokeCount
            residentSource = "saved_page_canvas"

        case .header:
            guard savedHeaderInkCanvasState == targetState else {
                return false
            }
            savedHeaderInkPreparationSession.cancelPendingWork()
            pendingSavedHeaderInkCanvasState = nil
            savedHeaderInkCanvasView.isHidden = true
            residentDrawing = savedHeaderInkCanvasView.drawing
            residentStrokeCount = savedHeaderInkCanvasStrokeCount
            residentSource = "saved_header_canvas"

        case .chords,
             .rhythmicMeasure,
             .noteSelection:
            return false
        }

        let transferStartedAt = ProcessInfo.processInfo.systemUptime
        inkPersistenceCoordinator.recordSyncLoad(strokeCount: residentStrokeCount)
        isSyncingInkCanvasFromModel = true
        updateActiveCanvasStrokeCount(residentStrokeCount)
        pageInkCanvasView.drawing = residentDrawing
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(
            strokeCount: residentStrokeCount
        )
        activeCanvasScopeIdentity = activeInkScope.identity
        activeCanvasScope = activeInkScope
        activeCanvasCoordinateSpace = targetCoordinateSpace
        replacePageInkReprojectionSource(
            drawingData: drawingData,
            coordinateSpace: sourceCoordinateSpace,
            activeInkScope: activeInkScope
        )
        updateChordInkConfirmOverlayVisibility()
        updateInkCanvasFocus()
        scheduleActiveInkEraseSpatialIndexPreparationIfNeeded()
        bootstrapRestoredChordDraftPreviewIfNeeded(reason: "resident_saved_ink_transfer")
        IChartPerformanceTrace.record(
            "editor.active_ink_canvas.resident_transfer",
            durationMilliseconds: (ProcessInfo.processInfo.systemUptime - transferStartedAt) * 1_000,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "source": residentSource,
                    "sourceBytes": "\(drawingData.count)",
                    "strokeCount": "\(residentStrokeCount)",
                    "execution": "main"
                ]
            )
        )
        return true
    }

    private func syncSavedHeaderInkCanvas() {
        guard let pageLayout,
              !interactionMode.allowsHeaderInkEditing,
              chart.headerInputMode == .handwritten,
              let drawingData = chart.pageHandwrittenHeaderData,
              !drawingData.isEmpty else {
            savedHeaderInkPreparationSession.cancelPendingWork()
            pendingSavedHeaderInkCanvasState = nil
            savedHeaderInkCanvasView.isHidden = true
            if chart.pageHandwrittenHeaderData?.isEmpty != false {
                if savedHeaderInkCanvasStrokeCount > 0 {
                    savedHeaderInkCanvasView.drawing = PKDrawing()
                }
                savedHeaderInkCanvasStrokeCount = 0
                savedHeaderInkCanvasState = nil
            }
            return
        }

        let frame = pageLayout.header.handwrittenFrame
        let sourceCoordinateSpace = chart.pageHandwrittenHeaderCoordinateSpace
        let targetCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(
            for: frame
        )
        let targetState = LeadSheetSavedInkCanvasState(
            drawingData: drawingData,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace,
            frame: frame
        )

        if savedHeaderInkCanvasState == targetState {
            savedHeaderInkPreparationSession.cancelPendingWork()
            pendingSavedHeaderInkCanvasState = nil
            savedHeaderInkCanvasView.frame = frame
            savedHeaderInkCanvasView.contentSize = frame.size
            savedHeaderInkCanvasView.contentOffset = .zero
            savedHeaderInkCanvasView.isHidden = savedHeaderInkCanvasStrokeCount == 0
            return
        }

        if activeCanvasScopeIdentity == .header,
           activeCanvasCoordinateSpace == targetCoordinateSpace {
            savedHeaderInkPreparationSession.cancelPendingWork()
            pendingSavedHeaderInkCanvasState = nil
            applySavedHeaderInkDrawing(
                pageInkCanvasView.drawing,
                strokeCount: activeCanvasStrokeCount,
                targetState: targetState,
                preparationMilliseconds: 0,
                preparationExecution: "resident",
                source: "authoring_canvas"
            )
            return
        }

        guard pendingSavedHeaderInkCanvasState != targetState else {
            return
        }

        let preparationDelay = savedHeaderInkCanvasState == nil
            ? 0
            : LeadSheetSavedInkCanvasReloadPolicy.geometrySettleDelay
        pendingSavedHeaderInkCanvasState = targetState
        savedHeaderInkPreparationSession.start(
            request: LeadSheetSavedInkPreparationRequest(
                drawingData: drawingData,
                sourceCoordinateSpace: sourceCoordinateSpace,
                targetCoordinateSpace: targetCoordinateSpace
            ),
            after: preparationDelay
        ) { [weak self] result in
            self?.finishSavedHeaderInkPreparation(result, targetState: targetState)
        }
    }

    private func finishSavedHeaderInkPreparation(
        _ result: LeadSheetSavedInkPreparationResult,
        targetState: LeadSheetSavedInkCanvasState
    ) {
        guard pendingSavedHeaderInkCanvasState == targetState,
              !interactionMode.allowsHeaderInkEditing else {
            return
        }

        pendingSavedHeaderInkCanvasState = nil
        let preparationSource = savedHeaderInkCanvasState == nil
            ? "initial"
            : "deferred_reprojection"
        recordSavedInkPreparation(
            result,
            eventPrefix: "editor.saved_header_ink_canvas",
            execution: "background"
        )
        applySavedHeaderInkDrawing(
            result.drawing,
            strokeCount: result.strokeCount,
            targetState: targetState,
            preparationMilliseconds: result.durationMilliseconds,
            preparationExecution: "background",
            source: preparationSource
        )
    }

    private func applySavedHeaderInkDrawing(
        _ drawing: PKDrawing,
        strokeCount: Int,
        targetState: LeadSheetSavedInkCanvasState,
        preparationMilliseconds: Double,
        preparationExecution: String,
        source: String
    ) {
        let applyStartedAt = ProcessInfo.processInfo.systemUptime
        savedHeaderInkCanvasView.frame = targetState.frame
        savedHeaderInkCanvasView.contentSize = targetState.frame.size
        savedHeaderInkCanvasView.contentOffset = .zero
        savedHeaderInkCanvasView.drawing = drawing
        savedHeaderInkCanvasStrokeCount = strokeCount
        savedHeaderInkCanvasState = targetState
        savedHeaderInkCanvasView.isHidden = strokeCount == 0
        let applyMilliseconds =
            (ProcessInfo.processInfo.systemUptime - applyStartedAt) * 1_000
        IChartPerformanceTrace.record(
            "editor.saved_header_ink_canvas.load",
            durationMilliseconds: applyMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "sourceBytes": "\(targetState.drawingData.count)",
                    "strokeCount": "\(strokeCount)",
                    "execution": "main",
                    "preparationExecution": preparationExecution,
                    "preparationMilliseconds": String(format: "%.3f", preparationMilliseconds),
                    "source": source
                ]
            )
        )
    }

    private func syncSavedPageInkCanvas() {
        guard let pageLayout,
              !interactionMode.allowsPageInkEditing,
              let drawingData = chart.pageHandwrittenNotationData,
              !drawingData.isEmpty else {
            savedPageInkPreparationSession.cancelPendingWork()
            pendingSavedPageInkCanvasState = nil
            savedPageInkCanvasView.isHidden = true
            if chart.pageHandwrittenNotationData?.isEmpty != false {
                if savedPageInkCanvasStrokeCount > 0 {
                    savedPageInkCanvasView.drawing = PKDrawing()
                }
                savedPageInkCanvasStrokeCount = 0
                savedPageInkCanvasState = nil
            }
            return
        }

        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: pageLayout)
        let sourceCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy
            .pageSourceCoordinateSpace(
                chart.pageHandwrittenNotationCoordinateSpace,
                chart: chart
            )
        let targetCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy
            .pageCoordinateSpace(for: pageLayout, relativeTo: frame)
        let targetState = LeadSheetSavedInkCanvasState(
            drawingData: drawingData,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace,
            frame: frame
        )

        if savedPageInkCanvasState == targetState {
            savedPageInkPreparationSession.cancelPendingWork()
            pendingSavedPageInkCanvasState = nil
            savedPageInkCanvasView.frame = frame
            savedPageInkCanvasView.contentSize = frame.size
            savedPageInkCanvasView.contentOffset = .zero
            savedPageInkCanvasView.isHidden = savedPageInkCanvasStrokeCount == 0
            return
        }

        if activeCanvasScopeIdentity == .page,
           activeCanvasCoordinateSpace == targetCoordinateSpace {
            savedPageInkPreparationSession.cancelPendingWork()
            pendingSavedPageInkCanvasState = nil
            applySavedPageInkDrawing(
                pageInkCanvasView.drawing,
                strokeCount: activeCanvasStrokeCount,
                targetState: targetState,
                preparationMilliseconds: 0,
                preparationExecution: "resident",
                source: "authoring_canvas"
            )
            return
        }

        guard pendingSavedPageInkCanvasState != targetState else {
            return
        }

        let preparationDelay = savedPageInkCanvasState == nil
            ? 0
            : LeadSheetSavedInkCanvasReloadPolicy.geometrySettleDelay
        pendingSavedPageInkCanvasState = targetState
        savedPageInkPreparationSession.start(
            request: LeadSheetSavedInkPreparationRequest(
                drawingData: drawingData,
                sourceCoordinateSpace: sourceCoordinateSpace,
                targetCoordinateSpace: targetCoordinateSpace
            ),
            after: preparationDelay
        ) { [weak self] result in
            self?.finishSavedPageInkPreparation(result, targetState: targetState)
        }
    }

    private func finishSavedPageInkPreparation(
        _ result: LeadSheetSavedInkPreparationResult,
        targetState: LeadSheetSavedInkCanvasState
    ) {
        guard pendingSavedPageInkCanvasState == targetState,
              !interactionMode.allowsPageInkEditing else {
            return
        }

        pendingSavedPageInkCanvasState = nil
        let preparationSource = savedPageInkCanvasState == nil
            ? "initial"
            : "deferred_reprojection"
        recordSavedInkPreparation(
            result,
            eventPrefix: "editor.saved_page_ink_canvas",
            execution: "background"
        )
        applySavedPageInkDrawing(
            result.drawing,
            strokeCount: result.strokeCount,
            targetState: targetState,
            preparationMilliseconds: result.durationMilliseconds,
            preparationExecution: "background",
            source: preparationSource
        )
    }

    private func applySavedPageInkDrawing(
        _ drawing: PKDrawing,
        strokeCount: Int,
        targetState: LeadSheetSavedInkCanvasState,
        preparationMilliseconds: Double,
        preparationExecution: String,
        source: String
    ) {
        let applyStartedAt = ProcessInfo.processInfo.systemUptime
        savedPageInkCanvasView.frame = targetState.frame
        savedPageInkCanvasView.contentSize = targetState.frame.size
        savedPageInkCanvasView.contentOffset = .zero
        savedPageInkCanvasView.drawing = drawing
        savedPageInkCanvasStrokeCount = strokeCount
        savedPageInkCanvasState = targetState
        savedPageInkCanvasView.isHidden = strokeCount == 0
        let applyMilliseconds =
            (ProcessInfo.processInfo.systemUptime - applyStartedAt) * 1_000
        IChartPerformanceTrace.record(
            "editor.saved_page_ink_canvas.load",
            durationMilliseconds: applyMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "sourceBytes": "\(targetState.drawingData.count)",
                    "strokeCount": "\(strokeCount)",
                    "execution": "main",
                    "preparationExecution": preparationExecution,
                    "preparationMilliseconds": String(format: "%.3f", preparationMilliseconds),
                    "source": source
                ]
            )
        )
    }

    private func recordSavedInkPreparation(
        _ result: LeadSheetSavedInkPreparationResult,
        eventPrefix: String,
        execution: String
    ) {
        IChartPerformanceTrace.record(
            "\(eventPrefix).prepare",
            durationMilliseconds: result.durationMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "strokeCount": "\(result.strokeCount)",
                    "execution": execution
                ]
            )
        )
    }

    /// Only explicit page review/removal calls this barrier. No recognition
    /// request is started or cancelled, and canonical ink is never consumed.
    func prepareForUnusedPageRemoval(latestChart: Chart) -> UnusedPageCanvasCoordinator.Preparation {
        guard latestChart.id == chart.id, pageLayout != nil, window != nil else {
            return .blocked(.unavailable)
        }
        guard !isUsingInkTool else { return .blocked(.activeInput) }
        let scope = activeCanvasScope ?? activeInkScope()
        let role = scope.flatMap(LeadSheetInkAuthoringSessionRole.resolve(activeInkScope:))
        guard !hasDeferredActiveInkGeometrySync,
              pendingInkRenderingAcknowledgementRevision == nil,
              chordInkRecognitionRequestState.activeRequestID == nil,
              automaticFreeInkArticulationTask == nil,
              !rhythmicNotationAnalysisSession.hasPendingWork,
              !inkSerializationSession.hasPendingWork,
              rhythmicNotationPreviewState == nil,
              !(role == .chord && recognizesChordInk && inkSchedulingCoordinator.hasScheduledWork),
              activePaperMeasureMove == nil, activeMeasureResizeDrag == nil,
              activeChordResizeDrag == nil, activeChordMoveDrag == nil,
              activeCueTextMoveDrag == nil, activeRoadmapMarkerEditDrag == nil,
              activeAnnotationPositionDrag == nil,
              !LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(previousChart: chart, nextChart: latestChart) else {
            return .blocked(.pendingInk)
        }
        var prepared = chartByApplyingPendingPersistedInk(to: latestChart)
        if let scope, let role, inkAuthoringSessionState.isDirty(role) {
            // Concurrent parent ink cannot be ranked against dirty resident ink.
            // Wait for ordinary synchronization rather than overwrite either.
            guard scope.drawingData(in: prepared) == scope.drawingData(in: chart),
                  scope.drawingCoordinateSpace(in: prepared) == scope.drawingCoordinateSpace(in: chart) else {
                return .blocked(.pendingInk)
            }
            persistActiveInkIfNeeded(cancelPendingRecognition: false, activeInkScope: scope,
                persistenceBaseChart: prepared, writebackReason: .prepareUnusedPageReview)
            guard !inkAuthoringSessionState.isDirty(role) else { return .blocked(.pendingInk) }
            prepared = chartByApplyingPendingPersistedInk(to: prepared)
        }
        if chart != prepared { applyUpdatedChart(prepared, reason: .prepareUnusedPageReview) }
        return .ready(prepared)
    }

    fileprivate func chartByApplyingPendingPersistedInk(to incomingChart: Chart) -> Chart {
        inkPersistenceCoordinator.chartByApplyingPendingPersistedInk(to: incomingChart)
    }

    private func reprojectActiveCanvasDrawingIfNeeded(
        activeInkScope: LeadSheetActiveInkScope,
        to targetCoordinateSpace: PersistentInkCoordinateSpace?
    ) -> Bool {
        guard let targetCoordinateSpace else {
            activeCanvasCoordinateSpace = nil
            pageInkReprojectionSource = nil
            return false
        }

        let sourceCoordinateSpace = activeCanvasCoordinateSpace
            ?? PersistentInkCoordinateSpace(size: pageInkCanvasView.bounds.size)
        guard let sourceCoordinateSpace,
              sourceCoordinateSpace != targetCoordinateSpace else {
            activeCanvasCoordinateSpace = targetCoordinateSpace
            return false
        }

        let currentDrawing = pageInkCanvasView.drawing
        let strokeCount = currentDrawing.strokes.count
        guard strokeCount > 0 else {
            invalidatePendingInkWorkAfterProgrammaticCanvasChange(strokeCount: 0)
            activeCanvasCoordinateSpace = targetCoordinateSpace
            return true
        }

        consumedChordSource = nil
        let projectionDrawing: PKDrawing
        let projectionCoordinateSpace: PersistentInkCoordinateSpace
        if activeInkScope.identity == .page {
            let source = pageInkReprojectionSource ?? PageInkReprojectionSource(
                drawing: currentDrawing,
                coordinateSpace: sourceCoordinateSpace,
                originalDrawingData: nil
            )
            pageInkReprojectionSource = source
            projectionDrawing = source.drawing
            projectionCoordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                source.coordinateSpace, chart: chart) ?? source.coordinateSpace
        } else {
            projectionDrawing = currentDrawing
            projectionCoordinateSpace = sourceCoordinateSpace
        }
        isSyncingInkCanvasFromModel = true
        updateActiveCanvasStrokeCount(strokeCount)
        pageInkCanvasView.drawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            projectionDrawing,
            sourceCoordinateSpace: projectionCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(
            strokeCount: strokeCount,
            preservesPageInkReprojectionSource: activeInkScope.identity == .page
        )
        activeCanvasCoordinateSpace = targetCoordinateSpace
        return true
    }

    private func updateChordInkConfirmOverlayVisibility() {
        if !chordInkConfirmOverlayView.isHidden {
            chordInkConfirmOverlayView.isHidden = true
        }
        if chordInkConfirmOverlayView.isUserInteractionEnabled {
            chordInkConfirmOverlayView.isUserInteractionEnabled = false
        }
    }

    private func beginChordInkEvaluationSource(requestID: UUID, inkRevision: UInt64) {
        guard HandwritingPersonalizationProductPolicy.isAvailable,
              let context = PersonalInkEvaluationStore.shared.context(chartID: chart.id) else {
            chordInkEvaluationSourceContext = nil
            return
        }
        chordInkEvaluationSourceContext = (requestID, context)
        PersonalInkEvaluationStore.shared.beginSourceCapture(runID: context.runID,
            requestID: requestID, inkRevision: inkRevision)
    }

    private func beginChordInkEvaluationInputIfNeeded() {
        guard HandwritingPersonalizationProductPolicy.isAvailable,
              !isSyncingInkCanvasFromModel,
              activeInkAuthoringSessionRole() == .chord,
              PersonalInkEvaluationStore.shared.context(chartID: chart.id) != nil else { return }
        beginChordInkEvaluationSource(requestID: UUID(), inkRevision: inkDrawingRevision)
    }

    private func schedulePersistActiveInk(evaluationRequestID: UUID? = nil) {
        switch activeInkAuthoringSessionRole() {
        case .chord:
            inkSchedulingCoordinator.cancelPersistence()
            lastBootstrappedChordDraftPreviewSnapshot = nil
            let scheduledInkRevision = inkDrawingRevision
            let scheduledAt = Date()
            ChordLaneLocalBreadcrumbs.record(
                "schedule_chord_draft_preview",
                fields: [
                    "mode": interactionMode,
                    "strokeCount": activeCanvasStrokeCount,
                    "delay": chordRecognitionDelay
                ]
            )
            let workItem = DispatchWorkItem { [weak self] in
                self?.inkSchedulingCoordinator.clearPersistence()
                self?.startDraftChordInkPreviewIfStable(
                    scheduledInkRevision: scheduledInkRevision,
                    scheduledAt: scheduledAt,
                    evaluationRequestID: evaluationRequestID
                )
            }
            inkSchedulingCoordinator.schedulePersistence(
                workItem,
                after: chordRecognitionDelay
            )
            return

        case .rhythm:
            guard let selectedMeasureID else {
                return
            }
            inkSchedulingCoordinator.cancelPersistence()
            let scheduledInkRevision = inkDrawingRevision
            let workItem = DispatchWorkItem { [weak self] in
                self?.prepareRhythmicNotationTapToRenderIfStable(
                    for: selectedMeasureID,
                    scheduledInkRevision: scheduledInkRevision
                )
            }
            inkSchedulingCoordinator.schedulePersistence(
                workItem,
                after: LeadSheetRhythmicNotationAdvisoryPolicy.tapToRenderAdvisoryDelay
            )
            return

        case .passive:
            inkSchedulingCoordinator.cancelPersistence()
            let activeInkScope = activeInkScope()
            let workItem = DispatchWorkItem { [weak self] in
                self?.persistPassiveInkAfterIdle()
            }
            inkSchedulingCoordinator.schedulePersistence(
                workItem,
                after: LeadSheetPassiveInkPersistencePolicy.idleDelay(
                    for: activeInkScope,
                    strokeCount: activeCanvasStrokeCount
                )
            )
            return

        case nil:
            break
        }

        let workItem = DispatchWorkItem { [weak self] in
            self?.persistActiveInkIfNeeded()
        }
        inkSchedulingCoordinator.schedulePersistence(workItem, after: 0.22)
    }

    private func scheduleInkSessionWorkAfterDrawingChange(
        strokeCount: Int,
        activeRole: LeadSheetInkAuthoringSessionRole?,
        atToolLift: Bool = false
    ) {
        cancelPendingInkSessionScheduledWork(preservesIncrementalTargets: usesIncrementalChordRecognition,
            preservesAutomaticPreparation: usesIncrementalChordRecognition,
            preservingManualSourcesIn: activeRole == .chord ? currentManualResourceLeaseDrawing() : nil)
        guard !hasDeferredActiveInkGeometrySync else { return }
        let evaluationRequestID: UUID?
        if activeRole == .chord {
            let requestID = UUID()
            beginChordInkEvaluationSource(requestID: requestID, inkRevision: inkDrawingRevision)
            evaluationRequestID = requestID
        } else {
            evaluationRequestID = nil
        }
        inkPersistenceCoordinator.recordScheduledWork(strokeCount: strokeCount)
        // A new Pencil-down cancels delayed work. At lift, give Automatic
        // its immutable snapshot immediately, even between very fast marks.
        // The existing single-flight worker drains newer revisions. No
        // placement or clearing is allowed while the next stroke is active.
        if atToolLift, activeRole == .chord, usesIncrementalChordRecognition,
           !isUsingInkTool, strokeCount > 0 {
            lastBootstrappedChordDraftPreviewSnapshot = nil
            startDraftChordInkPreviewIfStable(scheduledInkRevision: inkDrawingRevision,
                scheduledAt: Date(), evaluationRequestID: evaluationRequestID)
            return
        }
        ChordLaneLocalBreadcrumbs.record(
            "schedule_ink_session_after_drawing",
            fields: [
                "mode": interactionMode,
                "role": activeRole,
                "strokeCount": strokeCount,
                "coalescingDelay": LeadSheetInkSchedulingCoordinator.inputCoalescingDelay
            ]
        )
        let workItem = DispatchWorkItem { [weak self] in
            self?.inkSchedulingCoordinator.clearInputCoalescing()
            self?.schedulePersistActiveInk(evaluationRequestID: evaluationRequestID)
        }
        inkSchedulingCoordinator.scheduleInputCoalescing(
            workItem,
            after: LeadSheetInkSchedulingCoordinator.inputCoalescingDelay
        )
    }

    private func currentManualResourceLeaseDrawing() -> PKDrawing? {
        guard manualRenderWithPreview, recognizesChordInk,
              interactionMode.allowsChordInkEditing,
              activeInkAuthoringSessionRole() == .chord,
              !hasDeferredActiveInkGeometrySync else { return nil }
        return pageInkCanvasView.drawing
    }

    private func cancelPendingInkSessionScheduledWork(
        preservesIncrementalTargets: Bool = false, preservesAutomaticPreparation: Bool = false,
        preservingManualSourcesIn manualSourceDrawing: PKDrawing? = nil
    ) {
        inkSchedulingCoordinator.cancelAll()
        if !preservesAutomaticPreparation || !usesIncrementalChordRecognition {
            automaticChordPreparationSource = nil
            chordInkRecognitionRequestState.cancelPendingRequest()
            inkSerializationSession.cancelPendingWork()
            chordInkPreparationSession.cancelPendingWork()
        }
        if preservesIncrementalTargets {
            chordInkRecognitionSession.cancelBatchWork()
        } else {
            chordInkRecognitionSession.cancelPendingWork(preservingManualSourcesIn: manualSourceDrawing)
            resetIncrementalChordRecognition()
        }
        rhythmicNotationAnalysisSession.cancelPendingWork()
    }

    private func resetIncrementalChordRecognition(
        replacingOnlineSources requests: [ChordInkRecognitionSessionRequest]? = nil
    ) {
        chordDraftRenderCoordinator?.renderSessionReadyAt = nil
        incrementalChordDraftState.reset()
        incrementalChordCensusRevision = nil
        incrementalChordCensusDrawing = nil
        incrementalChordCensusScope = nil
        incrementalChordProfileRevision = nil
        incrementalChordOptions = nil
        chordInkRecognitionSession.cancelIncrementalWork(replacingOnlineSources: requests)
    }

    private func scheduleFreshAutomaticChordCensusIfNeeded() {
        guard !manualRenderWithPreview, recognizesChordInk,
              interactionMode.allowsChordInkEditing, !isUsingInkTool,
              activeCanvasStrokeCount > 0 else { return }
        scheduleInkSessionWorkAfterDrawingChange(strokeCount: activeCanvasStrokeCount, activeRole: .chord)
    }

    private func persistPassiveInkAfterIdle() {
        guard let activeInkScope = activeInkScope(),
              LeadSheetInkAuthoringSessionRole.resolve(activeInkScope: activeInkScope) == .passive,
              inkAuthoringSessionState.isDirty(.passive) else {
            return
        }

        let scheduledInkRevision = inkDrawingRevision
        let scheduledScopeIdentity = activeInkScope.identity
        let drawing = activeInkScope.identity == .page
            ? pageInkReprojectionSource?.drawing ?? pageInkCanvasView.drawing
            : pageInkCanvasView.drawing
        inkSerializationSession.start(
            request: LeadSheetInkSerializationRequest(
                drawing: drawing,
                normalizesPersistentInk: true,
                capturesSnapshot: true,
                knownStrokeCount: activeCanvasStrokeCount
            )
        ) { [weak self] result in
            self?.finishPassiveInkSerialization(
                result,
                scheduledInkRevision: scheduledInkRevision,
                scheduledScopeIdentity: scheduledScopeIdentity
            )
        }
    }

    private func finishPassiveInkSerialization(
        _ result: LeadSheetInkSerializationResult,
        scheduledInkRevision: UInt64,
        scheduledScopeIdentity: LeadSheetActiveInkScope.Identity
    ) {
        guard scheduledInkRevision == inkDrawingRevision,
              let activeInkScope = activeInkScope(),
              activeInkScope.identity == scheduledScopeIdentity,
              LeadSheetInkAuthoringSessionRole.resolve(activeInkScope: activeInkScope) == .passive,
              inkAuthoringSessionState.isDirty(.passive) else {
            return
        }

        // The ordinary cache describes visible canvas geometry. A canonical
        // page source may be wider than its fitted on-screen projection.
        if scheduledScopeIdentity != .page || pageInkReprojectionSource == nil {
            inkSerializationCache.record(
                result.serialization,
                drawingRevision: scheduledInkRevision,
                scopeIdentity: scheduledScopeIdentity
            )
        }

        recordInkSerializationPerformance(result, role: .passive)

        let currentPersistedSnapshot = LeadSheetPersistedInkSnapshot(
            inkSnapshot: result.inkSnapshot,
            coordinateSpace: persistedCoordinateSpace(for: activeInkScope)
        )
        if inkPersistenceCoordinator.shouldSkipPersistence(
            activeInkScope: activeInkScope,
            currentSnapshot: currentPersistedSnapshot
        ) {
            inkPersistenceCoordinator.recordSkippedPersistence(strokeCount: result.strokeCount)
            clearDirtyInkAuthoringRole(.passive)
            return
        }

        persistActiveInkIfNeeded(
            cancelPendingRecognition: false,
            activeInkScope: activeInkScope,
            knownInkSnapshot: result.inkSnapshot,
            knownSerialization: result.serialization
        )
    }

    private func startDraftChordInkPreviewIfStable(
        scheduledInkRevision: UInt64,
        scheduledAt: Date,
        evaluationRequestID: UUID? = nil
    ) {
        guard scheduledInkRevision == inkDrawingRevision,
              interactionMode.allowsChordInkEditing,
              recognizesChordInk,
              (!usesIncrementalChordRecognition || !isUsingInkTool),
              case .chords = activeInkScope() else { return }
        // Keep one immutable pass in flight. Its completion drains the newest
        // live revision; a stream of new strokes must not continually cancel
        // preparation of already completed, independent earlier targets.
        if usesIncrementalChordRecognition, automaticChordPreparationSource != nil { return }
        inkSchedulingCoordinator.cancelPersistence()

        ChordLaneLocalBreadcrumbs.record(
            "start_draft_chord_preview_if_stable",
            fields: [
                "mode": interactionMode,
                "strokeCount": activeCanvasStrokeCount,
                "scheduledRevision": scheduledInkRevision,
                "currentRevision": inkDrawingRevision
            ]
        )
        let requestID = evaluationRequestID ?? UUID()
        if evaluationRequestID == nil {
            beginChordInkEvaluationSource(requestID: requestID, inkRevision: scheduledInkRevision)
        }
        chordInkRecognitionRequestState.beginRequest(requestID)
        recognizeChordInkIfNeeded(
            requestID: requestID,
            scheduledAt: scheduledAt,
            requestedDelay: chordRecognitionDelay,
            scheduledInkRevision: scheduledInkRevision,
            flow: .draftPreview
        )
    }

    private var currentManualChordPreviewContext: ManualChordPreviewContext? {
        guard manualRenderWithPreview, recognizesChordInk, interactionMode.allowsChordInkEditing,
              let scope = activeInkScope(), case .chords(let frame, _) = scope else { return nil }
        return ManualChordPreviewContext(revision: inkDrawingRevision,
            scope: .init(chartID: chart.id, chordFrame: frame, pageLayout: pageLayout, layoutStyle: chart.layoutStyle),
            options: chordInkRecognitionOptions, profileRevision: currentChordProfileRevision)
    }

    func prepareManualPreviewForReview() -> Bool {
        guard recognizesChordInk else { return true }
        guard let current = currentManualChordPreviewContext, !isUsingInkTool,
              !hasDeferredActiveInkGeometrySync,
              chordInkRecognitionRequestState.activeRequestID == nil,
              !inkSchedulingCoordinator.hasScheduledWork else { return false }
        if activeCanvasStrokeCount == 0 {
            publishEmptyChordDraftPreview(clearsBarlines: true)
            return true
        }
        guard completedManualChordPreview != current else { return true }

        // A layout change or cancelled read may have left old rows on screen.
        // Read the current canvas without clearing ink or starting a render.
        startDraftChordInkPreviewIfStable(scheduledInkRevision: current.revision, scheduledAt: Date())
        return false
    }

    func currentManualPreviewDrawing() -> PKDrawing? {
        guard manualRenderWithPreview, recognizesChordInk, interactionMode.allowsChordInkEditing,
              let scope = activeCanvasScope, case .chords = scope else { return nil }
        return pageInkCanvasView.drawing
    }

    func currentChordInkSourceDrawing() -> PKDrawing? {
        guard interactionMode.allowsChordInkEditing,
              let scope = activeCanvasScope, case .chords = scope else { return nil }
        return pageInkCanvasView.drawing
    }

    private func publishManualChordPreviewReady(_ preview: ManualChordPreviewContext?) {
        guard let preview, onManualChordPreviewReady != nil else { return }
        // The reducer receives the full current preview before an explicit
        // intent can resume, and no view binding is mutated during layout.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.completedManualChordPreview == preview,
                  self.currentManualChordPreviewContext == preview,
                  !self.isUsingInkTool, !self.hasDeferredActiveInkGeometrySync,
                  self.chordInkRecognitionRequestState.activeRequestID == nil,
                  !self.inkSchedulingCoordinator.hasScheduledWork else { return }
            self.onManualChordPreviewReady?()
        }
    }

    private func bootstrapRestoredChordDraftPreviewIfNeeded(reason: String) {
        guard interactionMode.allowsChordInkEditing,
              recognizesChordInk,
              (chordPreviewState.isEmpty || (!manualRenderWithPreview && !hasCurrentAutomaticChordCensus)),
              chart.pageHandwrittenChordData?.isEmpty == false,
              !inkAuthoringSessionState.isDirty(.chord) else {
            return
        }
        let currentInkSnapshot = currentCanvasInkSnapshot()
        let legacyBootstrap = ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
            interactionMode: interactionMode,
            recognizesChordInk: recognizesChordInk,
            previewState: chordPreviewState,
            restoredDrawingData: chart.pageHandwrittenChordData,
            isDirtyChordInk: inkAuthoringSessionState.isDirty(.chord),
            currentInkSnapshot: currentInkSnapshot,
            lastBootstrappedSnapshot: lastBootstrappedChordDraftPreviewSnapshot
        )
        let automaticBootstrap = !manualRenderWithPreview && !hasCurrentAutomaticChordCensus
            && currentInkSnapshot != lastBootstrappedChordDraftPreviewSnapshot
        guard legacyBootstrap || automaticBootstrap else {
            return
        }

        guard case .chords = activeInkScope() else {
            return
        }

        ChordLaneLocalBreadcrumbs.record(
            "bootstrap_restored_chord_draft_preview",
            fields: [
                "reason": reason,
                "strokeCount": activeCanvasStrokeCount,
                "hasSavedChordInk": chart.pageHandwrittenChordData != nil
            ]
        )
        lastBootstrappedChordDraftPreviewSnapshot = currentInkSnapshot
        publishAutomaticChordActivity(phase: manualRenderWithPreview ? .restored : .reading)
        let requestID = UUID()
        let scheduledAt = Date()
        let scheduledInkRevision = inkDrawingRevision
        beginChordInkEvaluationSource(requestID: requestID, inkRevision: scheduledInkRevision)
        chordInkRecognitionRequestState.beginRequest(requestID)
        inkSchedulingCoordinator.cancelPersistence()
        let workItem = DispatchWorkItem { [weak self] in
            self?.inkSchedulingCoordinator.clearPersistence()
            self?.recognizeChordInkIfNeeded(
                requestID: requestID,
                scheduledAt: scheduledAt,
                requestedDelay: ChordInkDraftPreviewPolicy.recognitionDelay,
                scheduledInkRevision: scheduledInkRevision,
                flow: .draftPreview
            )
        }
        inkSchedulingCoordinator.schedulePersistence(
            workItem,
            after: ChordInkDraftPreviewPolicy.recognitionDelay
        )
    }

    private func persistActiveInkIfNeeded(
        cancelPendingRecognition: Bool = true,
        activeInkScope explicitActiveInkScope: LeadSheetActiveInkScope? = nil,
        clearsDirtyAuthoringRole: Bool = true,
        knownInkSnapshot: LeadSheetInkDrawingSnapshot? = nil,
        knownSerialization: LeadSheetPersistentInkSerialization? = nil,
        persistenceBaseChart: Chart? = nil,
        writebackReason: LeadSheetCanvasChartUpdateReason = .persistActiveInk
    ) {
        inkSchedulingCoordinator.cancelInputCoalescing()

        if cancelPendingRecognition {
            automaticChordPreparationSource = nil
            inkSchedulingCoordinator.cancelPersistence()
            chordInkRecognitionRequestState.cancelPendingRequest()
            inkSerializationSession.cancelPendingWork()
            chordInkPreparationSession.cancelPendingWork()
            chordInkRecognitionSession.cancelPendingWork()
        }

        guard let activeInkScope = explicitActiveInkScope ?? activeInkScope() else {
            return
        }

        let activeInkRole = LeadSheetInkAuthoringSessionRole.resolve(activeInkScope: activeInkScope)
        let strokeCount = activeCanvasStrokeCount
        let persistenceStartedAt = ProcessInfo.processInfo.systemUptime
        let serialization: LeadSheetPersistentInkSerialization
        if activeInkScope.identity == .page, let source = pageInkReprojectionSource {
            if let originalDrawingData = source.originalDrawingData {
                serialization = LeadSheetPersistentInkSerialization(
                    drawingData: originalDrawingData,
                    normalizationNeeded: false
                )
            } else {
                serialization = knownSerialization
                    ?? LeadSheetPersistentInkColorPolicy.serialization(for: source.drawing)
            }
        } else {
            serialization = knownSerialization
                ?? currentCanvasDrawingSerialization(activeInkScope: activeInkScope)
        }
        let drawingData = serialization.drawingData
        let coordinateSpace = persistedCoordinateSpace(for: activeInkScope)
        let isDirtyAuthoringRole = activeInkRole.map { inkAuthoringSessionState.isDirty($0) } ?? false
        let persistenceDurationMilliseconds = (ProcessInfo.processInfo.systemUptime - persistenceStartedAt) * 1_000
        inkPersistenceCoordinator.recordPersistence(
            strokeCount: strokeCount,
            bytes: drawingData?.count ?? 0,
            durationMilliseconds: persistenceDurationMilliseconds
        )
        let writebackStartedAt = ProcessInfo.processInfo.systemUptime
        guard let updatedChart = activeInkScope.chartByPersistingDrawingData(
            drawingData,
            coordinateSpace: coordinateSpace,
            in: persistenceBaseChart ?? chart,
            assumesNormalizedPersistentInk: true
        ) else {
            recordInkPersistenceWriteback(
                durationMilliseconds: (ProcessInfo.processInfo.systemUptime - writebackStartedAt) * 1_000,
                activeInkScope: activeInkScope,
                strokeCount: strokeCount,
                changedChart: false
            )
            if LeadSheetPendingPersistedInkPolicy.shouldRecordEraseTombstone(
                activeInkScope: activeInkScope,
                drawingData: drawingData,
                isDirtyAuthoringRole: isDirtyAuthoringRole
            ) {
                inkPersistenceCoordinator.recordPendingPersistedInk(
                    activeInkScope: activeInkScope,
                    drawingData: nil,
                    coordinateSpace: nil
                )
                if activeInkRole == .passive {
                    inkPersistenceCoordinator.recordPersistedSnapshot(
                        activeInkScope: activeInkScope,
                        inkSnapshot: knownInkSnapshot ?? currentPersistentInkSnapshot(for: activeInkScope),
                        coordinateSpace: nil
                    )
                }
            }
            if clearsDirtyAuthoringRole {
                clearDirtyInkAuthoringRole(activeInkRole)
            }
            return
        }

        inkPersistenceCoordinator.recordPendingPersistedInk(
            activeInkScope: activeInkScope,
            drawingData: drawingData,
            coordinateSpace: coordinateSpace
        )
        if activeInkRole == .passive {
            inkPersistenceCoordinator.recordPersistedSnapshot(
                activeInkScope: activeInkScope,
                inkSnapshot: knownInkSnapshot ?? currentPersistentInkSnapshot(for: activeInkScope),
                coordinateSpace: coordinateSpace
            )
        }
        applyUpdatedChart(updatedChart, reason: writebackReason)
        recordInkPersistenceWriteback(
            durationMilliseconds: (ProcessInfo.processInfo.systemUptime - writebackStartedAt) * 1_000,
            activeInkScope: activeInkScope,
            strokeCount: strokeCount,
            changedChart: true
        )
        if clearsDirtyAuthoringRole {
            clearDirtyInkAuthoringRole(activeInkRole)
        }
    }

    private func recordInkPersistenceWriteback(
        durationMilliseconds: Double,
        activeInkScope: LeadSheetActiveInkScope,
        strokeCount: Int,
        changedChart: Bool
    ) {
        IChartPerformanceTrace.record(
            "ink.persistence.writeback",
            durationMilliseconds: durationMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "scope": activeInkScope.telemetryValue,
                    "strokeCount": "\(strokeCount)",
                    "changedChart": changedChart ? "true" : "false",
                    "execution": "main"
                ]
            )
        )
    }

    private func recognizeChordInkIfNeeded(
        requestID: UUID,
        scheduledAt: Date,
        requestedDelay: TimeInterval,
        scheduledInkRevision: UInt64,
        flow: ChordInkRecognitionFlow
    ) {
        let captureStartedAt = ProcessInfo.processInfo.systemUptime
        ChordLaneLocalBreadcrumbs.record(
            "recognize_chord_ink_enter",
            fields: [
                "flow": flow,
                "mode": interactionMode,
                "strokeCount": activeCanvasStrokeCount
            ]
        )
        guard chordInkRecognitionRequestState.isActive(requestID) else {
            return
        }
        guard scheduledInkRevision == inkDrawingRevision else {
            ChordLaneLocalBreadcrumbs.record(
                "recognize_chord_ink_stale_revision",
                fields: [
                    "flow": flow,
                    "scheduledRevision": scheduledInkRevision,
                    "currentRevision": inkDrawingRevision
                ]
            )
            chordInkRecognitionRequestState.clearActiveRequest()
            return
        }
        guard interactionMode.allowsChordInkEditing,
              recognizesChordInk,
              let activeInkScope = activeInkScope(),
              case .chords = activeInkScope else {
            chordInkRecognitionRequestState.clearActiveRequest()
            return
        }

        let drawing = pageInkCanvasView.drawing
        if flow == .draftPreview, usesIncrementalChordRecognition {
            automaticChordPreparationSource = AutomaticChordPreparationSource(
                requestID: requestID, revision: scheduledInkRevision, drawing: drawing,
                scope: .init(chartID: chart.id, chordFrame: activeInkScope.frame,
                    pageLayout: pageLayout, layoutStyle: chart.layoutStyle),
                options: chordInkRecognitionOptions, profileRevision: currentChordProfileRevision)
        }
        let captureDurationMilliseconds =
            (ProcessInfo.processInfo.systemUptime - captureStartedAt) * 1_000
        IChartPerformanceTrace.record(
            "chord.recognition.capture",
            durationMilliseconds: captureDurationMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "flow": flow.telemetryValue,
                    "strokeCount": "\(activeCanvasStrokeCount)",
                    "execution": "main"
                ]
            )
        )

        inkSerializationSession.start(
            request: LeadSheetInkSerializationRequest(
                drawing: drawing,
                normalizesPersistentInk: true,
                capturesSnapshot: false,
                knownStrokeCount: activeCanvasStrokeCount,
                capturesEmptyDrawingForEvaluation: chordInkEvaluationSourceContext?.requestID == requestID
            )
        ) { [weak self] result in
            self?.finishChordInkSerialization(
                result,
                capturedDrawing: drawing,
                requestID: requestID,
                scheduledAt: scheduledAt,
                requestedDelay: requestedDelay,
                scheduledInkRevision: scheduledInkRevision,
                flow: flow
            )
        }
    }

    private func finishChordInkSerialization(
        _ result: LeadSheetInkSerializationResult,
        capturedDrawing: PKDrawing,
        requestID: UUID,
        scheduledAt: Date,
        requestedDelay: TimeInterval,
        scheduledInkRevision: UInt64,
        flow: ChordInkRecognitionFlow
    ) {
        var startedPreparation = false
        defer {
            if !startedPreparation { finishAutomaticChordPreparation(requestID: requestID) }
        }
        guard chordInkRecognitionRequestState.isActive(requestID),
              automaticChordSourcePassIsUsable(requestID: requestID, revision: scheduledInkRevision),
              interactionMode.allowsChordInkEditing,
              recognizesChordInk,
              let activeInkScope = activeInkScope(),
              case .chords(let chordFrame, _) = activeInkScope else {
            return
        }

        let isCurrentSource = scheduledInkRevision == inkDrawingRevision
            && ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
                snapshot: capturedDrawing, current: pageInkCanvasView.drawing)
        guard isCurrentSource || (usesIncrementalChordRecognition
            && ChordInkAutomaticSourcePrefixPolicy.unchangedLeadingStrokeCount(
                snapshot: capturedDrawing, current: pageInkCanvasView.drawing) != nil) else { return }
        if isCurrentSource {
            inkSerializationCache.record(result.serialization, drawingRevision: scheduledInkRevision,
                scopeIdentity: activeInkScope.identity)
        }

        recordInkSerializationPerformance(result, role: .chord)
        persistActiveInkIfNeeded(
            cancelPendingRecognition: false,
            activeInkScope: activeInkScope,
            clearsDirtyAuthoringRole: flow != .draftPreview,
            // Never write an older source over ink drawn while serialization
            // ran. A prefix pass persists the current resident drawing.
            knownSerialization: isCurrentSource ? result.serialization
                : LeadSheetPersistentInkColorPolicy.serialization(for: pageInkCanvasView.drawing)
        )
        guard chordInkRecognitionRequestState.isActive(requestID),
              automaticChordSourcePassIsUsable(requestID: requestID, revision: scheduledInkRevision) else {
            return
        }

        guard let drawingData = result.serialization.drawingData ?? result.emptyDrawingDataForEvaluation else {
            chordInkRecognitionRequestState.clearActiveRequest()
            if flow == .draftPreview {
                publishEmptyChordDraftPreview(clearsBarlines: true)
                completedManualChordPreview = currentManualChordPreviewContext
                publishManualChordPreviewReady(completedManualChordPreview)
            }
            return
        }

        let editScope = ChordInkEditedTargetSessionState.Scope(
            chartID: chart.id, chordFrame: chordFrame, pageLayout: pageLayout,
            layoutStyle: chart.layoutStyle)
        let manualPreview = flow == .draftPreview ? currentManualChordPreviewContext : nil
        let preparationRequest = ChordInkRecognitionPreparationRequest(
            requestID: requestID,
            scheduledAt: scheduledAt,
            requestedDelay: requestedDelay,
            drawingData: drawingData,
            chordFrame: chordFrame,
            pageLayout: pageLayout,
            flow: flow,
            options: chordInkRecognitionOptions,
            layoutStyle: chart.layoutStyle,
            editOwnership: chordInkEditedTargetState.snapshot(in: editScope),
            allowsPausedSuffixContinuation: manualRenderWithPreview,
            capturesEvaluationSource: chordInkEvaluationSourceContext?.requestID == requestID
        )
        startedPreparation = true
        chordInkPreparationSession.start(request: preparationRequest) { [weak self] result in
            self?.finishChordInkPreparation(
                result,
                flow: flow,
                scheduledInkRevision: scheduledInkRevision,
                editScope: editScope,
                manualPreview: manualPreview
            )
        }
    }

    private func finishChordInkPreparation(
        _ result: ChordInkRecognitionPreparationResult,
        flow: ChordInkRecognitionFlow,
        scheduledInkRevision: UInt64,
        editScope: ChordInkEditedTargetSessionState.Scope,
        manualPreview: ManualChordPreviewContext?
    ) {
        defer { finishAutomaticChordPreparation(requestID: result.requestID) }
        guard chordInkRecognitionRequestState.isActive(result.requestID),
              automaticChordSourcePassIsUsable(requestID: result.requestID, revision: scheduledInkRevision) else {
            return
        }
        guard editScope.chartID == chart.id,
              editScope.pageLayout == pageLayout,
              editScope.layoutStyle == chart.layoutStyle,
              let currentScope = activeInkScope(),
              case .chords(let currentFrame, _) = currentScope,
              editScope.chordFrame == currentFrame else {
            chordInkRecognitionRequestState.clearActiveRequest()
            return
        }
        var result = result
        let capturedSource = automaticChordPreparationSource?.requestID == result.requestID
            ? automaticChordPreparationSource?.drawing : nil
        let isCurrentPreparedSource = scheduledInkRevision == inkDrawingRevision
            && (capturedSource.map { ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
                snapshot: $0, current: pageInkCanvasView.drawing) } ?? true)
        if !isCurrentPreparedSource {
            guard let capturedSource,
                  let unchangedCount = ChordInkAutomaticSourcePrefixPolicy.unchangedLeadingStrokeCount(
                    snapshot: capturedSource, current: pageInkCanvasView.drawing) else { return }
            let prefix = PKDrawing(strokes: Array(pageInkCanvasView.drawing.strokes.prefix(unchangedCount)))
            result.barlines.removeAll { !$0.ownedSourceStrokeIndices.allSatisfy { $0 < unchangedCount } }
            result.endings.removeAll { !$0.sourceStrokeIndices.allSatisfy { $0 < unchangedCount } }
            switch result.outcome {
            case .ready(let requests, let usesBatch):
                let belongsToPrefix = ChordInkDraftSourceCoveragePolicy.visibleTargetMembership(in: prefix)
                result.outcome = .ready(requests: requests.filter { belongsToPrefix($0.drawingData) },
                                        usesBatch: usesBatch)
            case .noRecognitionData where !result.barlines.isEmpty || !result.endings.isEmpty:
                break
            default:
                // An obsolete empty/error pass must never clear the current
                // preview or classify newly appended live ink as unread.
                return
            }
            result.nextEditOwnership = nil
        }
        if let manualPreview, manualPreview != currentManualChordPreviewContext {
            chordInkRecognitionRequestState.clearActiveRequest()
            _ = prepareManualPreviewForReview()
            return
        }
        if let nextOwnership = result.nextEditOwnership {
            chordInkEditedTargetState.accept(nextOwnership, in: editScope)
        }

        if HandwritingPersonalizationProductPolicy.isAvailable,
           flow == .draftPreview,
           let capture = chordInkEvaluationSourceContext,
           capture.requestID == result.requestID,
           let source = result.evaluationSource {
            PersonalInkEvaluationCapture.recordSource(source, requestID: result.requestID,
                inkRevision: scheduledInkRevision, runID: capture.context.runID)
        }

        if flow == .draftPreview {
            publishChordDraftBarlinesIfChanged(result.barlines)
            publishChordDraftEndingsIfChanged(result.endings)
        }
        let preparedTargetCount: Int
        if case .ready(let requests, _) = result.outcome {
            preparedTargetCount = requests.count
        } else {
            preparedTargetCount = result.boundedBatchTargetCount
        }
        recordChordRecognitionPreparation(
            durationMilliseconds: result.durationMilliseconds,
            flow: flow,
            strokeCount: result.recognitionStrokeCount,
            targetCount: preparedTargetCount
        )

        if let properties = ChordInkRecognitionPreparationTelemetry.failureProperties(
            for: result,
            flow: flow,
            layoutStyle: chart.layoutStyle
        ) {
            IChartTelemetry.record("chord.recognition_failed", properties: properties)
        }

        switch result.outcome {
        case .cancelled:
            chordInkRecognitionRequestState.clearActiveRequest()
            return

        case .ready(let requests, let usesBatch):
            let evaluation = HandwritingPersonalizationProductPolicy.isAvailable
                ? chordInkEvaluationSourceContext.flatMap {
                    $0.requestID == result.requestID ? $0.context : nil
                }
                : nil
            let requests = requests.map { request in
                var request = request
                request.evaluationContext = evaluation
                return request
            }
            if flow == .draftPreview, usesIncrementalChordRecognition {
                chordInkRecognitionRequestState.clearActiveRequest()
                if installAutomaticChordCensus(requests, forInkRevision: scheduledInkRevision,
                    sourceDrawing: capturedSource) {
                    // Record first validated source observation synchronously.
                    // The next Pencil stroke can begin before SwiftUI runs its
                    // queued render attempt; that must not postpone this age.
                    _ = chordDraftRenderCoordinator?.structuralMaturity.observe(chartID: chart.id,
                        state: .init(draftBarlines: result.barlines, draftEndings: result.endings,
                            layoutPageSize: pageLayout?.pageBounds.size),
                        drawing: pageInkCanvasView.drawing, now: Date())
                }
                return
            }
            ChordLaneLocalBreadcrumbs.record(
                usesBatch
                    ? "recognize_chord_ink_start_batch"
                    : "recognize_chord_ink_start_single",
                fields: [
                    "flow": flow,
                    "requestCount": requests.count,
                    "sourceStrokeCount": result.sourceStrokeCount,
                    "recognitionStrokeCount": result.recognitionStrokeCount,
                    "ignoredInvisibleStrokeCount": result.ignoredInvisibleStrokeCount
                ]
            )
            if usesBatch && !requests.isEmpty {
                chordInkRecognitionSession.startBatch(requests: requests) { [weak self] payloads in
                    self?.finishChordInkBatchRecognition(payloads, flow: flow, manualPreview: manualPreview)
                }
            } else if let request = requests.first {
                chordInkRecognitionSession.start(request: request) { [weak self] payload in
                    self?.finishChordInkRecognition(payload, flow: flow, manualPreview: manualPreview)
                }
            } else {
                chordInkRecognitionRequestState.clearActiveRequest()
                if let manualPreview {
                    completedManualChordPreview = manualPreview
                    publishEmptyChordDraftPreview(clearsBarlines: false)
                    publishManualChordPreviewReady(manualPreview)
                }
            }

        case .noVisibleStrokes:
            chordInkRecognitionRequestState.clearActiveRequest()
            completedManualChordPreview = manualPreview
            resetIncrementalChordRecognition()
            chordDraftRenderCoordinator?.structuralMaturity.reset()
            if flow == .draftPreview {
                publishEmptyChordDraftPreview(clearsBarlines: true)
                publishAutomaticChordActivity(phase: .empty)
                publishManualChordPreviewReady(manualPreview)
            }

        case .noRecognitionData where usesIncrementalChordRecognition && (!result.barlines.isEmpty || !result.endings.isEmpty):
            chordInkRecognitionRequestState.clearActiveRequest()
            // A barline-only source has a valid empty chord census. The
            // ordinary full-source coverage check still owns its consumption.
            if installAutomaticChordCensus([], forInkRevision: scheduledInkRevision,
                sourceDrawing: capturedSource) {
                _ = chordDraftRenderCoordinator?.structuralMaturity.observe(chartID: chart.id,
                    state: .init(draftBarlines: result.barlines, draftEndings: result.endings,
                        layoutPageSize: pageLayout?.pageBounds.size),
                    drawing: pageInkCanvasView.drawing, now: Date())
            }

        case .invalidDrawingData,
             .noRecognitionData,
             .skippedWeakBatchTargets,
             .skippedSingleTarget,
             .noTarget:
            chordInkRecognitionRequestState.clearActiveRequest()
            completedManualChordPreview = manualPreview
            resetIncrementalChordRecognition()
            if flow == .draftPreview {
                publishEmptyChordDraftPreview(clearsBarlines: false)
                let reason: ChordInkAutomaticRenderReason
                if case .invalidDrawingData = result.outcome { reason = .needsSourceRefresh }
                else { reason = .unrepresentedInk }
                publishAutomaticChordActivity(phase: .settled, feedback: .init(globalReason: reason))
                publishManualChordPreviewReady(manualPreview)
            }
        }
    }

    private func automaticChordSourcePassIsUsable(requestID: UUID, revision: UInt64) -> Bool {
        guard let source = automaticChordPreparationSource, source.requestID == requestID else {
            return revision == inkDrawingRevision
        }
        guard usesIncrementalChordRecognition,
              source.revision == revision, source.options == chordInkRecognitionOptions,
              source.profileRevision == currentChordProfileRevision,
              let scope = activeInkScope(), case .chords(let frame, _) = scope,
              source.scope == .init(chartID: chart.id, chordFrame: frame,
                pageLayout: pageLayout, layoutStyle: chart.layoutStyle) else { return false }
        return ChordInkAutomaticSourcePrefixPolicy.unchangedLeadingStrokeCount(
            snapshot: source.drawing, current: pageInkCanvasView.drawing) != nil
    }

    private func finishAutomaticChordPreparation(requestID: UUID) {
        guard let source = automaticChordPreparationSource, source.requestID == requestID else { return }
        automaticChordPreparationSource = nil
        _ = chordInkRecognitionRequestState.finishActiveRequest(requestID)
        let sourceChanged = source.revision != inkDrawingRevision
            || !ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
                snapshot: source.drawing, current: pageInkCanvasView.drawing)
        guard sourceChanged, usesIncrementalChordRecognition,
              !isUsingInkTool, !hasDeferredActiveInkGeometrySync, activeCanvasStrokeCount > 0 else { return }
        // Drain the newest source now rather than waiting for a passage-wide
        // idle. At most one immutable preparation is in flight at a time.
        startDraftChordInkPreviewIfStable(scheduledInkRevision: inkDrawingRevision, scheduledAt: Date())
    }

    private var unchangedAutomaticChordPrefixCount: Int? {
        guard !hasCurrentAutomaticChordCensus, automaticChordCensusContextMatches,
              let snapshot = incrementalChordCensusDrawing else { return nil }
        return ChordInkAutomaticSourcePrefixPolicy.unchangedLeadingStrokeCount(
            snapshot: snapshot, current: pageInkCanvasView.drawing)
    }

    private var hasUsableAutomaticChordCensus: Bool {
        hasCurrentAutomaticChordCensus || unchangedAutomaticChordPrefixCount != nil
    }

    private func automaticPayloadsForCurrentSource(
        _ payloads: [ChordInkRecognitionProposalPayload]
    ) -> [ChordInkRecognitionProposalPayload] {
        guard !hasCurrentAutomaticChordCensus else { return payloads }
        guard let count = unchangedAutomaticChordPrefixCount else { return [] }
        let prefix = PKDrawing(strokes: Array(pageInkCanvasView.drawing.strokes.prefix(count)))
        let belongsToPrefix = ChordInkDraftSourceCoveragePolicy.visibleTargetMembership(in: prefix)
        return payloads.filter { belongsToPrefix($0.drawingData) }
    }

    /// Installs current ownership or a separately validated unchanged leading
    /// source. A prefix stays explicitly noncurrent, and may only enter the
    /// partial path which preserves and revalidates every newer live stroke.
    @discardableResult
    func installAutomaticChordCensus(
        _ requests: [ChordInkRecognitionSessionRequest], forInkRevision revision: UInt64,
        sourceDrawing: PKDrawing? = nil
    ) -> Bool {
        guard usesIncrementalChordRecognition,
              let scope = activeInkScope(), case .chords(let frame, _) = scope else { return false }
        guard revision == inkDrawingRevision || sourceDrawing.map({
            ChordInkAutomaticSourcePrefixPolicy.unchangedLeadingStrokeCount(
                snapshot: $0, current: pageInkCanvasView.drawing) != nil
        }) == true else { return false }
        let context = ChordInkEditedTargetSessionState.Scope(
            chartID: chart.id, chordFrame: frame, pageLayout: pageLayout, layoutStyle: chart.layoutStyle)
        let profileRevision = currentChordProfileRevision
        if let previous = incrementalChordCensusScope,
           previous.chartID != context.chartID || previous.chordFrame != context.chordFrame
                || previous.layoutStyle != context.layoutStyle
                || incrementalChordProfileRevision != profileRevision
                || incrementalChordOptions != chordInkRecognitionOptions {
            chordDraftRenderCoordinator?.structuralMaturity.reset()
        }
        if incrementalChordCensusScope != context || incrementalChordProfileRevision != profileRevision
            || incrementalChordOptions != chordInkRecognitionOptions {
            // These successor requests have passed the current source/revision
            // checks above. Invalidate old placement work while atomically
            // leasing only the unchanged inputs in this validated census.
            resetIncrementalChordRecognition(replacingOnlineSources: requests)
        }
        incrementalChordCensusScope = context
        incrementalChordCensusRevision = revision
        incrementalChordCensusDrawing = sourceDrawing ?? pageInkCanvasView.drawing
        incrementalChordProfileRevision = profileRevision
        incrementalChordOptions = chordInkRecognitionOptions
        if chordDraftRenderCoordinator?.lastInputAt == nil,
           chordDraftRenderCoordinator?.renderSessionReadyAt == nil {
            chordDraftRenderCoordinator?.renderSessionReadyAt = Date()
        }
        let payloads = incrementalChordDraftState.acceptCensus(requests, contextRevision: profileRevision)
        onChordInkDraftPreviewChanged?(automaticPayloadsForCurrentSource(payloads))
        publishAutomaticChordActivity(
            phase: incrementalChordDraftState.pendingRequests.isEmpty ? .settled : .reading)
        chordInkRecognitionSession.startIncremental(
            requests: requests, alreadyPublished: incrementalChordDraftState.completedTargetKeys
        ) { [weak self] payload in
            self?.finishIncrementalChordRecognition(payload)
        }
        return true
    }

    private func finishIncrementalChordRecognition(_ payload: ChordInkRecognitionProposalPayload) {
        guard usesIncrementalChordRecognition,
              incrementalChordProfileRevision == currentChordProfileRevision,
              let payloads = incrementalChordDraftState.accept(payload) else { return }
        // An unchanged completed target may progress while a later target is
        // changing. A prefix publication never grants whole-source clearing.
        guard hasUsableAutomaticChordCensus else { return }
        LeadSheetChordInkRecognitionTimingLogger.log(payload.timing, result: payload.result)
        let primaryDecision = ChordInkRecognitionPolicy.decision(for: payload.result)
        // Opt-in DEBUG breadcrumbs are local support evidence. These fields
        // are not added to network telemetry or to its allowlist.
        ChordLaneLocalBreadcrumbs.record("incremental_target_read", fields: [
            "requestID": payload.requestID,
            "primaryDecision": primaryDecision.action.rawValue,
            "primaryReason": primaryDecision.reason,
            "hasSupportedRead": payload.result.match != nil,
            "pendingTargets": incrementalChordDraftState.pendingRequests.count
        ])
        onChordInkDraftPreviewChanged?(automaticPayloadsForCurrentSource(payloads))
        publishAutomaticChordActivity(
            phase: incrementalChordDraftState.pendingRequests.isEmpty ? .settled : .reading)
    }

    var hasCurrentAutomaticChordCensus: Bool {
        incrementalChordCensusRevision == inkDrawingRevision && automaticChordCensusContextMatches
            && incrementalChordCensusDrawing.map {
                ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
                    snapshot: $0, current: pageInkCanvasView.drawing)
            } == true
    }

    private var automaticChordCensusContextMatches: Bool {
        guard incrementalChordCensusRevision != nil,
              incrementalChordProfileRevision == currentChordProfileRevision,
              incrementalChordOptions == chordInkRecognitionOptions,
              let scope = activeInkScope(), case .chords(let frame, _) = scope else { return false }
        return incrementalChordCensusScope == ChordInkEditedTargetSessionState.Scope(
            chartID: chart.id, chordFrame: frame, pageLayout: pageLayout, layoutStyle: chart.layoutStyle)
    }

    /// A review panel may have hidden a completed callback from the editor.
    /// Replay only current ownership/results after dismissal, without starting
    /// a read, touching source, or arming/changing an automatic deadline.
    @discardableResult
    func replayCurrentAutomaticChordCensus() -> Bool {
        guard usesIncrementalChordRecognition, !isUsingInkTool,
              recognizesChordInk, interactionMode.allowsChordInkEditing,
              hasCurrentAutomaticChordCensus else { return false }
        onChordInkDraftPreviewChanged?(incrementalChordDraftState.payloads)
        let restored = chordDraftRenderCoordinator?.automaticRenderReferenceAt == nil
        publishAutomaticChordActivity(
            phase: restored ? .restored : (incrementalChordDraftState.pendingRequests.isEmpty ? .settled : .reading),
            feedback: restored ? .init(globalReason: .restoredInk) : .init())
        return true
    }

    private func publishChordDraftBarlinesIfChanged(_ barlines: [DraftBarline]) {
        guard !ChordDraftBarlinePresentationPolicy.detectedContentMatches(chordPreviewState.draftBarlines, barlines) else {
            return
        }
        onChordInkDraftBarlinesChanged?(barlines)
    }

    private func publishChordDraftEndingsIfChanged(_ endings: [DraftEnding]) {
        guard !ChordDraftEndingPresentationPolicy.detectedContentMatches(chordPreviewState.draftEndings, endings) else {
            return
        }
        onChordInkDraftEndingsChanged?(endings)
    }

    private func publishEmptyChordDraftPreview(clearsBarlines: Bool) {
        if clearsBarlines { chordInkEditedTargetState.reset() }
        if !chordPreviewState.draftChords.isEmpty {
            onChordInkDraftPreviewChanged?([])
        }
        if clearsBarlines,
           !chordPreviewState.draftBarlines.isEmpty {
            onChordInkDraftBarlinesChanged?([])
        }
        if clearsBarlines, !chordPreviewState.draftEndings.isEmpty {
            onChordInkDraftEndingsChanged?([])
        }
    }

    private func recordChordRecognitionPreparation(
        durationMilliseconds: Double,
        flow: ChordInkRecognitionFlow,
        strokeCount: Int,
        targetCount: Int
    ) {
        IChartPerformanceTrace.record(
            "chord.recognition.prepare",
            durationMilliseconds: durationMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "flow": flow.telemetryValue,
                    "strokeCount": "\(strokeCount)",
                    "targetCount": "\(targetCount)",
                    "execution": "background"
                ]
            )
        )
    }

    private func recordInkSerializationPerformance(
        _ result: LeadSheetInkSerializationResult,
        role: LeadSheetInkAuthoringSessionRole
    ) {
        let roleText: String
        switch role {
        case .chord:
            roleText = "chord"
        case .rhythm:
            roleText = "rhythm"
        case .passive:
            roleText = "passive"
        }
        IChartPerformanceTrace.record(
            "ink.serialization",
            durationMilliseconds: result.durationMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "role": roleText,
                    "strokeCount": "\(result.strokeCount)",
                    "bytes": "\(result.serialization.drawingData?.count ?? 0)",
                    "normalized": result.serialization.normalizationNeeded ? "true" : "false",
                    "execution": "background"
                ]
            )
        )
    }

    private func finishChordInkRecognition(
        _ payload: ChordInkRecognitionProposalPayload,
        flow: ChordInkRecognitionFlow,
        manualPreview: ManualChordPreviewContext?
    ) {
        ChordLaneLocalBreadcrumbs.record(
            "finish_chord_ink_single",
            fields: [
                "flow": flow,
                "candidateCount": payload.result.rawCandidates.count,
                "strokeCount": payload.timing.strokeCount
            ]
        )
        guard chordInkRecognitionRequestState.finishActiveRequest(payload.requestID) else {
            ChordLaneLocalBreadcrumbs.record(
                "finish_chord_ink_single_inactive",
                fields: ["flow": flow]
            )
            return
        }

        guard acceptManualChordPreview(manualPreview) else { return }
        LeadSheetChordInkRecognitionTimingLogger.log(payload.timing, result: payload.result)
        IChartPerformanceTrace.record(
            "chord.recognition.cache",
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "targets": "1",
                    "hits": payload.timing.cacheHit ? "1" : "0"
                ]
            )
        )
        ChordDraftPreviewDeviceDiagnostics.recordPayloads(
            [payload],
            flow: flow,
            stage: "finish_single",
            layoutStyle: chart.layoutStyle
        )

        if flow == .draftPreview {
            if HandwritingPersonalizationProductPolicy.isAvailable {
                PersonalInkEvaluationCapture.record([payload], chart: chart, bindsSource: true)
            }
            // A stable no-read still carries authoritative target ownership.
            // Publish it so the per-target reducer can preserve an unchanged
            // frozen target or reopen only the target whose ink changed.
            onChordInkDraftPreviewChanged?([payload])
            publishManualChordPreviewReady(manualPreview)
            return
        }

        guard interactionMode.allowsChordInkEditing,
              recognizesChordInk,
              !payload.result.rawCandidates.isEmpty else {
            return
        }

        onChordInkRecognitionProposal?(
            payload.target.measureID,
            payload.result,
            payload.drawingData,
            payload.target.fraction,
            payload.timing,
            flow
        )
    }

    private func finishChordInkBatchRecognition(
        _ payloads: [ChordInkRecognitionProposalPayload],
        flow: ChordInkRecognitionFlow,
        manualPreview: ManualChordPreviewContext?
    ) {
        ChordLaneLocalBreadcrumbs.record(
            "finish_chord_ink_batch",
            fields: [
                "flow": flow,
                "payloadCount": payloads.count,
                "candidatePayloadCount": payloads.filter { !$0.result.rawCandidates.isEmpty }.count
            ]
        )
        guard let requestID = payloads.first?.requestID,
              chordInkRecognitionRequestState.finishActiveRequest(requestID) else {
            ChordLaneLocalBreadcrumbs.record(
                "finish_chord_ink_batch_inactive",
                fields: ["flow": flow]
            )
            return
        }

        guard acceptManualChordPreview(manualPreview) else { return }
        for payload in payloads {
            LeadSheetChordInkRecognitionTimingLogger.log(payload.timing, result: payload.result)
        }
        IChartPerformanceTrace.record(
            "chord.recognition.cache",
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "targets": "\(payloads.count)",
                    "hits": "\(payloads.filter { $0.timing.cacheHit }.count)"
                ]
            )
        )
        ChordDraftPreviewDeviceDiagnostics.recordPayloads(
            payloads,
            flow: flow,
            stage: "finish_batch",
            layoutStyle: chart.layoutStyle
        )

        if flow == .draftPreview {
            if HandwritingPersonalizationProductPolicy.isAvailable {
                PersonalInkEvaluationCapture.record(payloads, chart: chart, bindsSource: true)
            }
            // Do not erase no-read targets from the batch. Their lifecycle and
            // exact prepared-stroke identity are needed to keep unrelated ink
            // from retroactively replacing an earlier frozen target.
            onChordInkDraftPreviewChanged?(payloads)
            publishManualChordPreviewReady(manualPreview)
            return
        }

        guard interactionMode.allowsChordInkEditing,
              recognizesChordInk,
              payloads.count > 1 else {
            return
        }

        onChordInkBatchRecognitionProposal?(payloads, flow)
    }

    private func acceptManualChordPreview(_ preview: ManualChordPreviewContext?) -> Bool {
        guard let preview else { return true }
        guard preview == currentManualChordPreviewContext else {
            _ = prepareManualPreviewForReview()
            return false
        }
        completedManualChordPreview = preview
        return true
    }

    private func shouldFinalizeRhythmicNotation(from previousMeasureID: UUID?, to nextMeasureID: UUID?) -> Bool {
        LeadSheetRhythmicNotationFinalization.shouldFinalizeSelectionChange(
            interactionMode: interactionMode,
            isRestoringSelection: isRestoringSelection,
            isApplyingTapSelection: isApplyingTapSelection,
            previousMeasureID: previousMeasureID,
            nextMeasureID: nextMeasureID
        )
    }

    private func shouldFinalizeRhythmicNotationTap(
        at location: CGPoint,
        nextMeasureID: UUID?
    ) -> Bool {
        LeadSheetRhythmicNotationFinalization.shouldFinalizeTap(
            interactionMode: interactionMode,
            selectedMeasureID: selectedMeasureID,
            activeMeasureLayout: selectedMeasureID.flatMap { measureLayout(for: $0) },
            location: location,
            nextMeasureID: nextMeasureID
        )
    }

    private func finalizeRhythmicNotationIfNeeded(for measureID: UUID) -> Bool {
        let liveDrawingData: Data?
        if let cachedRhythmicNotationAnalysis,
           cachedRhythmicNotationAnalysis.measureID == measureID,
           cachedRhythmicNotationAnalysis.inkRevision == inkDrawingRevision {
            liveDrawingData = cachedRhythmicNotationAnalysis.drawingData
        } else {
            liveDrawingData = currentCanvasDrawingData()
        }
        let liveDrawingCoordinateSpace = activeCanvasCoordinateSpace
        var workingChart = chart
        if interactionMode.allowsDirectRhythmicNotationInk,
           let updatedChart = LeadSheetRhythmicNotationFinalization.chartByPersistingLiveDrawing(
               liveDrawingData,
               coordinateSpace: liveDrawingCoordinateSpace,
               for: measureID,
               in: workingChart,
               assumesNormalizedPersistentInk: true
            ) {
            clearDirtyInkAuthoringRole(.rhythm)
            applyUpdatedChart(updatedChart, reason: .persistRhythmOnFinalize)
            workingChart = updatedChart
        }

        guard let measure = workingChart.measure(id: measureID),
              let drawingData = measure.handwrittenRhythmicNotationData,
              !drawingData.isEmpty,
              let measureLayout = measureLayout(for: measureID) else {
            clearRhythmicNotationUnreadInkFeedback()
            return true
        }

        do {
            let requiresNaturalExactFitAfterErase = rhythmicNotationEraseRecovery.requiresNaturalExactFit(
                for: measureID
            )
            let decision: RhythmRecognitionDecision
            if let cachedRhythmicNotationAnalysis,
               cachedRhythmicNotationAnalysis.measureID == measureID,
               cachedRhythmicNotationAnalysis.drawingData == drawingData {
                decision = cachedRhythmicNotationAnalysis.decision
            } else {
                decision = try LeadSheetRhythmicNotationFinalization.recognitionDecision(
                    drawingData: drawingData,
                    measure: measure,
                    defaultMeter: chart.defaultMeter,
                    measureLayout: measureLayout
                )
                cachedRhythmicNotationAnalysis = LeadSheetCachedRhythmicNotationAnalysis(
                    measureID: measureID,
                    inkRevision: inkDrawingRevision,
                    drawingData: drawingData,
                    decision: decision
                )
            }
            let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
                for: decision,
                requiresNaturalExactFitAfterErase: requiresNaturalExactFitAfterErase,
                allowsCommit: true,
                meter: measure.resolvedMeter(defaultMeter: chart.defaultMeter)
            )
            guard case .commit(let proposal) = route else {
                recordRhythmicNotationDiagnostic(
                    for: decision,
                    route: route,
                    stage: .inkPreserved,
                    measureID: measureID,
                    measure: measure,
                    drawingStrokeCount: drawingStrokeCount(from: drawingData),
                    drawingData: drawingData,
                    measureLayout: measureLayout
                )
                applyRhythmicNotationUnreadInkFeedback(for: decision, route: route, measureID: measureID)
                return false
            }

            if let updatedChart = LeadSheetRhythmicNotationFinalization.chartByApplyingQuantizedRhythmMap(
                proposal.values,
                drawingData: drawingData,
                drawingCoordinateSpace: measure.handwrittenRhythmicNotationCoordinateSpace,
                tieOutSlotIndices: proposal.tieOutSlotIndices,
                for: measureID,
                measureLayout: measureLayout,
                in: workingChart
            ) {
                clearRhythmicNotationUnreadInkFeedback()
                clearRhythmicNotationCanvas()
                applyUpdatedChart(updatedChart, reason: .finalizeRhythmTapRender)
                setNeedsDisplay()
                recordRhythmicNotationDiagnostic(
                    for: decision,
                    route: route,
                    stage: .tapRendered,
                    measureID: measureID,
                    measure: measure,
                    drawingStrokeCount: drawingStrokeCount(from: drawingData),
                    drawingData: drawingData,
                    measureLayout: measureLayout
                )
            }

            return true
        } catch _ as RhythmicNotationQuantizationError {
            clearRhythmicNotationUnreadInkFeedback()
            return false
        } catch {
            clearRhythmicNotationUnreadInkFeedback()
            return false
        }
    }

    private func persistRhythmicNotationInkIfStable(
        for measureID: UUID,
        scheduledInkSnapshot: LeadSheetInkDrawingSnapshot?
    ) {
        guard interactionMode.allowsDirectRhythmicNotationInk,
              selectedMeasureID == measureID,
              LeadSheetRhythmicNotationAdvisoryPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: currentCanvasInkSnapshot(),
                scheduledInkSnapshot: scheduledInkSnapshot
              ) else {
            return
        }

        if let updatedChart = LeadSheetRhythmicNotationFinalization.chartByPersistingLiveDrawing(
            currentCanvasDrawingData(),
            coordinateSpace: activeCanvasCoordinateSpace,
            for: measureID,
            in: chart,
            assumesNormalizedPersistentInk: true
        ) {
            clearDirtyInkAuthoringRole(.rhythm)
            applyUpdatedChart(updatedChart, reason: .persistRhythmStable)
            setNeedsDisplay()
        }
        clearRhythmicNotationUnreadInkFeedback()
    }

    private func prepareRhythmicNotationTapToRenderIfStable(
        for measureID: UUID,
        scheduledInkRevision: UInt64
    ) {
        let captureStartedAt = ProcessInfo.processInfo.systemUptime
        guard interactionMode.allowsDirectRhythmicNotationInk,
              selectedMeasureID == measureID,
              scheduledInkRevision == inkDrawingRevision else {
            return
        }

        let drawing = pageInkCanvasView.drawing
        let strokeCount = activeCanvasStrokeCount
        guard strokeCount > 0 else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        IChartPerformanceTrace.record(
            "rhythm.recognition.capture",
            durationMilliseconds: (ProcessInfo.processInfo.systemUptime - captureStartedAt) * 1_000,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "strokeCount": "\(strokeCount)",
                    "execution": "main"
                ]
            )
        )

        inkSerializationSession.start(
            request: LeadSheetInkSerializationRequest(
                drawing: drawing,
                normalizesPersistentInk: true,
                capturesSnapshot: false,
                knownStrokeCount: activeCanvasStrokeCount
            )
        ) { [weak self] result in
            self?.finishRhythmicNotationSerialization(
                result,
                measureID: measureID,
                scheduledInkRevision: scheduledInkRevision
            )
        }
    }

    private func finishRhythmicNotationSerialization(
        _ result: LeadSheetInkSerializationResult,
        measureID: UUID,
        scheduledInkRevision: UInt64
    ) {
        guard interactionMode.allowsDirectRhythmicNotationInk,
              selectedMeasureID == measureID,
              scheduledInkRevision == inkDrawingRevision,
              let drawingData = result.serialization.drawingData,
              let measure = chart.measure(id: measureID),
              let measureLayout = measureLayout(for: measureID) else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        if let activeInkScope = activeInkScope(),
           activeInkScope.identity == .rhythmicMeasure(measureID) {
            inkSerializationCache.record(
                result.serialization,
                drawingRevision: scheduledInkRevision,
                scopeIdentity: activeInkScope.identity
            )
        }

        recordInkSerializationPerformance(result, role: .rhythm)
        let request = LeadSheetRhythmicNotationAnalysisRequest(
            id: UUID(),
            measureID: measureID,
            drawingData: drawingData,
            measure: measure,
            defaultMeter: chart.defaultMeter,
            measureLayout: measureLayout
        )
        rhythmicNotationAnalysisSession.start(request: request) { [weak self] result in
            self?.finishRhythmicNotationAnalysis(
                result,
                scheduledInkRevision: scheduledInkRevision
            )
        }
    }

    private func finishRhythmicNotationAnalysis(
        _ result: LeadSheetRhythmicNotationAnalysisResult,
        scheduledInkRevision: UInt64
    ) {
        let request = result.request
        guard interactionMode.allowsDirectRhythmicNotationInk,
              selectedMeasureID == request.measureID,
              scheduledInkRevision == inkDrawingRevision else {
            return
        }
        guard let decision = result.decision else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        let strokeCount = activeCanvasStrokeCount
        IChartPerformanceTrace.record(
            "rhythm.recognition.analyze",
            durationMilliseconds: result.durationMilliseconds,
            metadata: canvasPerformanceTraceMetadata(
                extra: [
                    "strokeCount": "\(strokeCount)",
                    "execution": "background"
                ]
            )
        )
        cachedRhythmicNotationAnalysis = LeadSheetCachedRhythmicNotationAnalysis(
            measureID: request.measureID,
            inkRevision: scheduledInkRevision,
            drawingData: request.drawingData,
            decision: decision
        )
        let requiresNaturalExactFitAfterErase = rhythmicNotationEraseRecovery.requiresNaturalExactFit(
            for: request.measureID
        )
        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: requiresNaturalExactFitAfterErase,
            allowsCommit: false,
            meter: request.measure.resolvedMeter(defaultMeter: request.defaultMeter)
        )
        guard !LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy.shouldCommitFromAdvisoryRoute(route) else {
            return
        }
        recordRhythmicNotationDiagnostic(
            for: decision,
            route: route,
            stage: route.isReadyToRender ? .tapToRenderCandidate : .inkPreserved,
            measureID: request.measureID,
            measure: request.measure,
            drawingStrokeCount: strokeCount,
            drawingData: request.drawingData,
            measureLayout: request.measureLayout
        )
        applyRhythmicNotationReadyOrUnreadFeedback(
            for: decision,
            route: route,
            measureID: request.measureID,
            showsUnreadFeedback: false
        )
    }

    private func confirmRhythmicNotationFeedback(_ feedback: LeadSheetRhythmicNotationPreviewState) {
        rhythmicNotationPreviewState = nil

        guard feedback.confirmationAction == .confirmSuggestion,
              let drawingData = currentCanvasDrawingData(),
              let measure = chart.measure(id: feedback.measureID),
              let measureLayout = measureLayout(for: feedback.measureID) else {
            return
        }

        let meter = measure.resolvedMeter(defaultMeter: chart.defaultMeter)
        guard RhythmicNotationCompendium.accepts(feedback.values, in: meter),
              let updatedChart = LeadSheetRhythmicNotationFinalization.chartByApplyingQuantizedRhythmMap(
                feedback.values,
                drawingData: drawingData,
                drawingCoordinateSpace: activeCanvasCoordinateSpace,
                tieOutSlotIndices: feedback.tieOutSlotIndices,
                for: feedback.measureID,
                measureLayout: measureLayout,
                in: chart
              ) else {
            return
        }

        inkSchedulingCoordinator.cancelPersistence()
        clearRhythmicNotationCanvas()
        applyUpdatedChart(updatedChart, reason: .confirmRhythmFeedback)
        setNeedsDisplay()

        if let appliedMeasure = updatedChart.measure(id: feedback.measureID) {
            let event = RhythmRecognitionDiagnosticEvent(
                id: UUID(),
                timestamp: .now,
                chartID: updatedChart.id,
                chartTitle: updatedChart.title,
                measureID: feedback.measureID,
                measureIndex: appliedMeasure.index,
                layoutStyle: updatedChart.layoutStyle,
                meterText: meter.displayText,
                stage: .tapRendered,
                decision: "manualConfirm",
                route: "confirmSuggestion",
                reason: feedback.reason?.rawValue,
                proposalValues: feedback.values,
                proposalSafety: "manualReview",
                proposalIsNaturalExactFit: true,
                phraseSource: nil,
                naturalValues: feedback.values,
                naturalUnits: feedback.values.reduce(0) { partialResult, value in
                    partialResult + RhythmicNotationQuantizer.rhythmUnits(for: value, meter: meter)
                },
                targetUnits: RhythmicNotationQuantizer.rhythmUnits(
                    forWholeNotes: meter.measureLengthInWholeNotes
                ),
                passesCompendium: true,
                glyphEvidenceCount: nil,
                symbolCount: nil,
                unreadSymbolCount: nil,
                uncoveredStrokeCount: nil,
                inkStrokeCount: drawingStrokeCount(from: drawingData),
                pipelinePreview: nil
            )
            publishRhythmicNotationDiagnostic(event)
        }
    }

    func handleRhythmicNotationPreviewConfirmationRequest(_ requestID: UUID?) {
        guard let requestID,
              lastHandledRhythmicNotationPreviewConfirmationRequestID != requestID else {
            return
        }

        lastHandledRhythmicNotationPreviewConfirmationRequestID = requestID
        guard let rhythmicNotationPreviewState else {
            return
        }

        confirmRhythmicNotationFeedback(rhythmicNotationPreviewState)
    }

    private func removePenGuide() {
        guard let guide = liveFreeInkGuide else { return }
        guide.cancelPreview()
        pageInkCanvasView.removeGestureRecognizer(guide)
        liveFreeInkGuide = nil
    }

    private func configureFreeInkGuide() {
        guard interactionMode == .freeHand, inkToolMode == .write else {
            removePenGuide()
            return
        }
        guard liveFreeInkGuide == nil else { return }
        let guide = FreeInkLiveGuide(canvas: pageInkCanvasView)
        guide.scaleAtContact = { [weak self] in self?.canvasScreenPointsPerDisplayedPoint() ?? 1 }
        guide.currentSettings = { [weak self] in
            guard let self, self.inkToolMode == .write, !self.isInteractionSuspended,
                  self.pageInkCanvasView.acceptsInkInput,
                  self.chart.layoutStyle == .simpleChordSheet || self.chart.layoutStyle == .rhythmSectionSheet,
                  self.interactionMode == .freeHand, self.activeCanvasScopeIdentity == .page
            else { return nil }
            return self.freeInkPenSettings
        }
        liveFreeInkGuide = guide
    }

    private func beginFreeInkInput() {
        automaticFreeInkArticulationTask?.cancel()
        automaticFreeInkArticulationTask = nil
        guard inkToolMode == .write, activeFreeInkScope() != nil else {
            freeInkStabilizer = FreeInkStrokeSession()
            freeInkArticulationInput = nil
            return
        }
        freeInkStabilizer.begin(in: pageInkCanvasView, settings: freeInkPenSettings)
        guard let coordinateSpace = activeCanvasCoordinateSpace else {
            freeInkArticulationInput = nil
            return
        }
        if freeInkArticulationInput?.chartID != chart.id
            || freeInkArticulationInput?.coordinateSpace != coordinateSpace {
            freeInkArticulationInput = FreeInkArticulationInput(
                chartID: chart.id, coordinateSpace: coordinateSpace,
                firstNewStrokeIndex: pageInkCanvasView.drawing.strokes.count
            )
        }
    }

    private func cancelAutomaticFreeInkArticulation() {
        automaticFreeInkArticulationTask?.cancel()
        automaticFreeInkArticulationTask = nil
        freeInkArticulationInput = nil
    }

    private func scheduleAutomaticFreeInkArticulation() {
        guard freeInkArticulationInput != nil else { return }
        automaticFreeInkArticulationTask?.cancel()
        let revision = inkDrawingRevision
        automaticFreeInkArticulationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 850_000_000)
            guard !Task.isCancelled, let self, self.inkDrawingRevision == revision else { return }
            self.convertAutomaticFreeInkArticulation()
        }
    }

    private func convertAutomaticFreeInkArticulation() {
        let input = freeInkArticulationInput
        cancelAutomaticFreeInkArticulation()
        guard let input, input.chartID == chart.id, inkToolMode == .write,
              let scope = activeFreeInkScope(),
              input.coordinateSpace == activeCanvasCoordinateSpace, let pageLayout,
              let candidate = FreeInkArticulationSourceInk.automaticCandidate(
                  in: pageInkCanvasView.drawing, firstNewStrokeIndex: input.firstNewStrokeIndex
              ) else { return }
        guard chart.layoutStyle != .simpleChordSheet || candidate.kind == .fermata || candidate.kind == .accent
        else { return }

        let bounds = candidate.source.bounds
        let center = convert(CGPoint(x: bounds.midX, y: bounds.midY), from: pageInkCanvasView)
        guard let pagePoint = FreeInkArticulationPlacement.pagePoint(at: center, pageLayout: pageLayout) else { return }
        let usesStaffAnchors = chart.layoutStyle == .rhythmSectionSheet
        let pageInkBounds = usesStaffAnchors
            ? candidate.remaining.strokes.map { convert($0.renderBounds, from: pageInkCanvasView) } : []
        var measureInkCache: [UUID: [CGRect]] = [:]
        let requiresConcreteAnchor = candidate.kind == .marcato
        // Measure the reach of a caret from its drawn edge so nearby staff ink can
        // be an anchor while the recognizer's stroke-ownership clearance still holds.
        let attachment = FreeInkArticulationPlacement.attachment(near: center, chart: chart,
            pageLayout: pageLayout, staffInkBounds: pageInkBounds
                + (usesStaffAnchors ? measureInkBounds(near: center, in: pageLayout, cache: &measureInkCache) : []),
            allowsBareStaff: usesStaffAnchors && !requiresConcreteAnchor,
            staffInkVerticalAllowance: requiresConcreteAnchor ? bounds.height / 2 : 0)
        // A caret needs musical context before its handwritten strokes can be consumed.
        guard !requiresConcreteAnchor || attachment != nil else { return }
        var sourceSpace = input.coordinateSpace
        sourceSpace.measureAnchors = usesStaffAnchors ? attachment.flatMap { attached in
            input.coordinateSpace.measureAnchors?.first { $0.measureID == attached.measureID }.map { [$0] }
        } : nil
        sourceSpace.chordAnchors = nil
        var updated = chart
        updated.freeInkArticulations.append(FreeInkArticulation(
            kind: candidate.kind, measureID: attachment?.measureID,
            sourceInkData: candidate.source.dataRepresentation(), sourceCoordinateSpace: sourceSpace,
            attachment: attachment?.attachment, pagePoint: pagePoint, sourcePagePoint: pagePoint
        ))
        onFreeInkArticulationWillSave?()
        applyFreeInkArticulationTransaction(updated, drawing: candidate.remaining, scope: scope,
            coordinateSpace: input.coordinateSpace)
    }

    private func measureInkBounds(near point: CGPoint, in pageLayout: LeadSheetPageLayout,
        cache: inout [UUID: [CGRect]]) -> [CGRect] {
        var bounds: [CGRect] = []
        for system in pageLayout.systems where system.frame.insetBy(dx: -24, dy: -24).contains(point) {
            for layout in system.measures where layout.frame.insetBy(dx: -24, dy: -24).contains(point) {
                if let cached = cache[layout.id] {
                    bounds.append(contentsOf: cached)
                    continue
                }
                guard let id = layout.sourceMeasureID, let measure = chart.measure(id: id),
                      let data = measure.handwrittenRhythmicNotationData else { continue }
                let frame = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: layout)
                guard let drawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                    from: data, sourceCoordinateSpace: measure.handwrittenRhythmicNotationCoordinateSpace,
                    targetCoordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: frame)
                ) else { continue }
                let strokeBounds = drawing.strokes.map {
                    $0.renderBounds.offsetBy(dx: frame.minX, dy: frame.minY)
                }
                cache[layout.id] = strokeBounds
                bounds.append(contentsOf: strokeBounds)
            }
        }
        return bounds
    }

    func restoreFreeInkArticulation(articulationID: UUID) -> Bool {
        guard let scope = activeFreeInkScope(),
              let coordinateSpace = activeCanvasCoordinateSpace,
              let index = chart.freeInkArticulations.firstIndex(where: { $0.id == articulationID }) else {
            return false
        }
        let articulation = chart.freeInkArticulations[index]
        guard let archive = try? PKDrawing(data: articulation.sourceInkData) else { return false }
        let restored: PKDrawing
        if let aligned = FreeInkArticulationSourceInk.restore(archive,
            source: articulation.sourceCoordinateSpace, destination: coordinateSpace) {
            restored = aligned
        } else if let sourcePagePoint = articulation.sourcePagePoint, let pageLayout,
                  let center = FreeInkArticulationPlacement.center(for: sourcePagePoint, pageLayout: pageLayout),
                  !archive.strokes.isEmpty {
            let point = convert(center, to: pageInkCanvasView)
            let offset = CGAffineTransform(translationX: point.x - archive.bounds.midX,
                y: point.y - archive.bounds.midY)
            restored = offset.isIdentity ? archive : archive.transformed(using: offset)
        } else if let source = articulation.sourceCoordinateSpace,
                  source.measureAnchors?.isEmpty != false, !archive.strokes.isEmpty,
                  source.width == coordinateSpace.width, source.height == coordinateSpace.height {
            // An earlier reader may save the archive without its page point.
            // Exact canvas dimensions still make the original paths usable.
            restored = archive
        } else {
            return false
        }
        let combined = PKDrawing(strokes: pageInkCanvasView.drawing.strokes + restored.strokes)
        var updated = chart
        updated.freeInkArticulations.remove(at: index)
        applyFreeInkArticulationTransaction(updated, drawing: combined, scope: scope,
            coordinateSpace: coordinateSpace)
        return true
    }

    private func activeFreeInkScope() -> LeadSheetActiveInkScope? {
        guard chart.layoutStyle == .rhythmSectionSheet || chart.layoutStyle == .simpleChordSheet,
              interactionMode == .freeHand,
              !isInteractionSuspended, !isUsingInkTool, let scope = activeCanvasScope,
              scope.identity == .page else { return nil }
        return scope
    }

    private func applyFreeInkArticulationTransaction(
        _ stagedChart: Chart, drawing: PKDrawing, scope: LeadSheetActiveInkScope,
        coordinateSpace: PersistentInkCoordinateSpace
    ) {
        let drawingData = LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: drawing)
        var updated = stagedChart
        _ = updated.setPageHandwrittenNotationDrawing(drawingData,
            coordinateSpace: coordinateSpace, assumesNormalizedPersistentInk: true)
        updated.updatedAt = .now

        isSyncingInkCanvasFromModel = true
        pageInkCanvasView.drawing = drawing
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(strokeCount: drawing.strokes.count)
        clearDirtyInkAuthoringRole(.passive)
        // Publish the notation and ink together. A queued passive writeback
        // must not apply the old page drawing to this transaction.
        inkPersistenceCoordinator.discardPendingPersistedInk(for: scope.identity)
        inkPersistenceCoordinator.recordPersistedSnapshot(activeInkScope: scope,
            inkSnapshot: LeadSheetInkDrawingSnapshot(drawing: drawing),
            coordinateSpace: updated.pageHandwrittenNotationCoordinateSpace)
        applyUpdatedChart(updated, reason: .convertFreeInkArticulation)
    }

    func renderChordDraftAtomically(
        chart incomingChart: Chart,
        state: ChordPreviewState,
        independentOnly: Bool = false,
        excludingChordIDs: Set<UUID> = []
    ) -> ChordInkDraftRenderCoordinator.Outcome? {
        guard incomingChart.id == chart.id,
              !isUsingInkTool,
              let scope = activeInkScope(),
              case .chords = scope,
              activeCanvasScope?.identity == scope.identity else { return nil }

        // Do not use the serialization cache or sampled drawing snapshot as
        // clearing authority: a PencilKit delegate/revision can lag the ink.
        let sourceDrawing = pageInkCanvasView.drawing
        let coordinateSpace = persistedCoordinateSpace(for: scope)
        let outcome: ChordInkDraftRenderCoordinator.Outcome
        if independentOnly {
            guard let independent = ChordInkDraftRenderCoordinator.prepareIndependentChords(
                chart: incomingChart, state: state, currentDrawing: sourceDrawing,
                coordinateSpace: coordinateSpace, usesAutomaticPositioning: !manualRenderWithPreview,
                sourcePageLayout: pageLayout, sourceChordFrame: scope.frame,
                excludingChordIDs: excludingChordIDs) else { return nil }
            outcome = independent
        } else {
            outcome = ChordInkDraftRenderCoordinator.prepareManual(
                chart: incomingChart, state: state, currentDrawing: sourceDrawing, coordinateSpace: coordinateSpace,
                sourcePageLayout: pageLayout, sourceChordFrame: scope.frame)
        }
        guard outcome.canConsumeSource else {
            return outcome
        }

        // Validation, commit preparation and live consumption occur in one
        // main-actor call with no binding callback or deferred invalidation.
        if let retained = outcome.retainedDraft {
            consumeSelectiveChordOutcome(chart: outcome.chart, drawing: retained.drawing, state: retained.state, scope: scope)
        } else {
            recordConsumedChordSource(before: sourceDrawing, retained: PKDrawing(), committedChart: outcome.chart, scope: scope)
            cancelPendingInkSessionScheduledWork()
            inkPersistenceCoordinator.recordPendingPersistedInk(
                activeInkScope: scope,
                drawingData: nil,
                coordinateSpace: nil
            )
            updateActiveCanvasStrokeCount(pageInkCanvasView.drawing.strokes.count)
            clearChordDraftInkCanvas()
        }
        return outcome
    }

    func renderChordDraftAutomatically(
        chart incomingChart: Chart,
        state: ChordPreviewState,
        now: Date,
        lastInputAt: Date?
    ) -> ChordInkDraftRenderCoordinator.AutomaticOutcome? {
        attemptChordDraftAutomatically(chart: incomingChart, state: state, now: now, lastInputAt: lastInputAt).outcome
    }

    func attemptChordDraftAutomatically(
        chart incomingChart: Chart, state: ChordPreviewState, now: Date, lastInputAt: Date?
    ) -> ChordInkDraftRenderCoordinator.AutomaticAttempt {
        guard !manualRenderWithPreview,
              !isInteractionSuspended,
              recognizesChordInk,
              interactionMode.allowsChordInkEditing else {
            return .init(feedback: .init(globalReason: .placementUnavailable))
        }
        guard incomingChart.id == chart.id else {
            return .init(feedback: .init(globalReason: .needsSourceRefresh))
        }
        guard !isUsingInkTool else { return .init(feedback: .init(globalReason: .waiting)) }
        guard !pageInkCanvasView.drawing.strokes.isEmpty else {
            chordDraftRenderCoordinator?.structuralMaturity.reset()
            publishAutomaticChordActivity(phase: .empty)
            return .init(feedback: .init())
        }
        guard let lastInputAt = lastInputAt ?? chordDraftRenderCoordinator?.automaticRenderReferenceAt else {
            let feedback = ChordInkAutomaticRenderFeedback(globalReason: .restoredInk)
            publishAutomaticChordActivity(phase: .restored, feedback: feedback)
            return .init(feedback: feedback)
        }
        guard chordDraftRenderCoordinator?.automaticRenderReferenceAt == lastInputAt else {
            return .init(feedback: .init(globalReason: .needsSourceRefresh))
        }
        let prefixCount = unchangedAutomaticChordPrefixCount
        guard !usesIncrementalChordRecognition || hasCurrentAutomaticChordCensus || prefixCount != nil else {
            let feedback: ChordInkAutomaticRenderFeedback
            if let activity = currentAutomaticChordActivity, activity.sourceRevision == inkDrawingRevision,
               activity.phase == .settled, activity.feedback.globalReason != nil {
                feedback = activity.feedback
            } else { feedback = .init(globalReason: .reading) }
            return .init(feedback: feedback)
        }
        guard let scope = activeInkScope(), case .chords = scope,
              activeCanvasScope?.identity == scope.identity else {
            return .init(feedback: .init(globalReason: .needsSourceRefresh))
        }
        let currentState = prefixCount.map {
            ChordInkAutomaticSourcePrefixPolicy.retainingUnchangedTargets(
                in: state, current: pageInkCanvasView.drawing, prefixCount: $0)
        } ?? state
        let matureStructuralIDs = chordDraftRenderCoordinator?.structuralMaturity.observe(
            chartID: incomingChart.id, state: currentState, drawing: pageInkCanvasView.drawing, now: now) ?? []
        let attempt = ChordInkDraftRenderCoordinator.prepareAutomaticAttempt(
            chart: incomingChart, state: currentState, currentDrawing: pageInkCanvasView.drawing,
            coordinateSpace: persistedCoordinateSpace(for: scope), now: now, lastInputAt: lastInputAt,
            isUsingTool: isUsingInkTool, allowsImmediateSpatialCompletion: usesIncrementalChordRecognition,
            sourcePageLayout: pageLayout, sourceChordFrame: scope.frame,
            matureStructuralIDs: matureStructuralIDs, allowsIndependentTrailingInk: prefixCount != nil)
        if let outcome = attempt.outcome { consumeAutomaticChordOutcome(outcome, scope: scope) }
        publishAutomaticChordActivity(
            phase: incrementalChordDraftState.pendingRequests.isEmpty ? .settled : .reading,
            feedback: attempt.feedback)
        return attempt
    }

    func attemptReviewedChordDraftAutomatically(
        chart incomingChart: Chart, state: ChordPreviewState
    ) -> ChordInkDraftRenderCoordinator.AutomaticAttempt {
        // An explicit review sheet suspends direct canvas interaction while
        // its Render action runs. That suspension is not a refusal of the
        // user's confirmed transaction; live tool/source checks still apply.
        guard !manualRenderWithPreview,
              recognizesChordInk, interactionMode.allowsChordInkEditing,
              incomingChart.id == chart.id,
              let scope = activeInkScope(), case .chords = scope,
              activeCanvasScope?.identity == scope.identity else {
            return .init(feedback: .init(globalReason: .needsSourceRefresh))
        }
        let attempt = ChordInkDraftRenderCoordinator.prepareReviewedAutomaticAttempt(
            chart: incomingChart, state: state, currentDrawing: pageInkCanvasView.drawing,
            coordinateSpace: persistedCoordinateSpace(for: scope), isUsingTool: isUsingInkTool,
            sourcePageLayout: pageLayout, sourceChordFrame: scope.frame)
        if let outcome = attempt.outcome { consumeAutomaticChordOutcome(outcome, scope: scope) }
        publishAutomaticChordActivity(phase: .settled, feedback: attempt.feedback)
        return attempt
    }

    private func consumeAutomaticChordOutcome(
        _ outcome: ChordInkDraftRenderCoordinator.AutomaticOutcome, scope: LeadSheetActiveInkScope
    ) {
        consumeSelectiveChordOutcome(chart: outcome.chart, drawing: outcome.drawing,
            state: outcome.remainingState, scope: scope)
    }

    private func consumeSelectiveChordOutcome(
        chart updatedChart: Chart, drawing: PKDrawing, state: ChordPreviewState, scope: LeadSheetActiveInkScope
    ) {
        recordConsumedChordSource(before: pageInkCanvasView.drawing, retained: drawing,
            committedChart: updatedChart, scope: scope)
        // Selective consumption has the same synchronous live-source authority
        // as manual rendering. Retained ink is recorded before publishing the
        // new model so an older pending writeback cannot restore used strokes.
        cancelPendingInkSessionScheduledWork(preservesIncrementalTargets: usesIncrementalChordRecognition)
        inkPersistenceCoordinator.recordPendingPersistedInk(
            activeInkScope: scope,
            drawingData: updatedChart.pageHandwrittenChordData,
            coordinateSpace: updatedChart.pageHandwrittenChordCoordinateSpace
        )
        isSyncingInkCanvasFromModel = true
        pageInkCanvasView.drawing = drawing
        updateActiveCanvasStrokeCount(drawing.strokes.count)
        isSyncingInkCanvasFromModel = false
        advanceInkDrawingRevision()
        incrementalChordDraftState.retainTargets(in: state)
        incrementalChordCensusRevision = nil
        incrementalChordCensusDrawing = nil
        chordPreviewState = state
        inkAuthoringSessionState.markDirty(.chord)
        chart = updatedChart
        if drawing.strokes.isEmpty {
            clearDirtyInkAuthoringRole(.chord)
            chordDraftRenderCoordinator?.lastInputAt = nil
        } else {
            scheduleInkSessionWorkAfterDrawingChange(strokeCount: activeCanvasStrokeCount, activeRole: .chord)
        }
    }

    /// Phase changes are bounded to pen begin/end, preparation, result, and
    /// render/clear. Drawing-point callbacks never invalidate the whole editor.
    private func publishAutomaticChordActivity(
        phase: ChordInkAutomaticActivity.Phase, feedback: ChordInkAutomaticRenderFeedback = .init()
    ) {
        guard !manualRenderWithPreview, interactionMode.allowsChordInkEditing else { return }
        let hasInk = phase != .empty && (activeCanvasStrokeCount > 0 || isUsingInkTool)
        let activity = ChordInkAutomaticActivity(chartID: chart.id, sourceRevision: inkDrawingRevision,
            hasSourceInk: hasInk, phase: hasInk ? phase : .empty,
            pendingTargetCount: incrementalChordDraftState.pendingRequests.count,
            inputAt: chordDraftRenderCoordinator?.lastInputAt,
            renderReadyAt: chordDraftRenderCoordinator?.renderSessionReadyAt, feedback: hasInk ? feedback : .init())
        guard currentAutomaticChordActivity != activity else { return }
        currentAutomaticChordActivity = activity
        onChordInkAutomaticActivityChanged?(activity)
    }

    func ensureAutomaticChordActivity() {
        guard currentAutomaticChordActivity == nil, !manualRenderWithPreview,
              interactionMode.allowsChordInkEditing else { return }
        // Initial representable configuration may be inside a SwiftUI update.
        // Deliver the initial saved-ink state only after that update completes.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.currentAutomaticChordActivity == nil else { return }
            let restored = self.chordDraftRenderCoordinator?.automaticRenderReferenceAt == nil
            self.publishAutomaticChordActivity(phase: restored ? .restored : .reading,
                feedback: restored ? .init(globalReason: .restoredInk) : .init())
        }
    }

    func rewriteChordDraftAtomically(
        chart incomingChart: Chart, state: ChordPreviewState, draft: ChordInkDraft
    ) -> ChordInkDraftRenderCoordinator.RewriteOutcome? {
        guard incomingChart.id == chart.id, !isUsingInkTool,
              let scope = activeInkScope(), case .chords = scope,
              activeCanvasScope?.identity == scope.identity,
              let outcome = ChordInkDraftRenderCoordinator.prepareRewrite(
                chart: incomingChart, state: state, draft: draft, currentDrawing: pageInkCanvasView.drawing,
                coordinateSpace: persistedCoordinateSpace(for: scope)
              ) else { return nil }

        consumedChordSource = nil
        cancelPendingInkSessionScheduledWork()
        inkPersistenceCoordinator.recordPendingPersistedInk(
            activeInkScope: scope, drawingData: outcome.chart.pageHandwrittenChordData,
            coordinateSpace: outcome.chart.pageHandwrittenChordCoordinateSpace
        )
        chart = outcome.chart
        isSyncingInkCanvasFromModel = true
        pageInkCanvasView.drawing = outcome.drawing
        updateActiveCanvasStrokeCount(outcome.drawing.strokes.count)
        isSyncingInkCanvasFromModel = false
        advanceInkDrawingRevision()
        chordDraftRenderCoordinator?.lastInputAt = nil
        inkAuthoringSessionState.markDirty(.chord)
        publishAutomaticChordActivity(phase: outcome.drawing.strokes.isEmpty ? .empty : .restored,
            feedback: outcome.drawing.strokes.isEmpty ? .init() : .init(globalReason: .restoredInk))
        scheduleInkSessionWorkAfterDrawingChange(strokeCount: activeCanvasStrokeCount, activeRole: .chord)
        return outcome
    }

    func handleChordDraftRenderInvalidationRequest(_ requestID: UUID?) {
        guard let requestID,
              lastHandledChordDraftRenderInvalidationRequestID != requestID else {
            return
        }

        lastHandledChordDraftRenderInvalidationRequestID = requestID
        consumedChordSource = nil
        ChordLaneLocalBreadcrumbs.record(
            "chord_draft_render_invalidation",
            fields: [
                "mode": interactionMode,
                "canvasStrokes": activeCanvasStrokeCount,
                "draftChordCount": chordPreviewState.draftChords.count,
                "draftBarlineCount": chordPreviewState.draftBarlines.count
            ]
        )
        cancelPendingInkSessionScheduledWork()
        // This deferred request now belongs only to explicit Discard. Prevent
        // an older pending writeback from restoring intentionally removed ink.
        if let scope = activeInkScope(), case .chords = scope {
            inkPersistenceCoordinator.recordPendingPersistedInk(
                activeInkScope: scope,
                drawingData: nil,
                coordinateSpace: nil
            )
        }
        updateActiveCanvasStrokeCount(pageInkCanvasView.drawing.strokes.count)
        clearChordDraftInkCanvas()
    }

    private func clearChordDraftInkCanvas() {
        chordInkEditedTargetState.reset()
        ChordLaneLocalBreadcrumbs.record(
            "clear_chord_draft_ink_canvas",
            fields: [
                "mode": interactionMode,
                "canvasStrokes": activeCanvasStrokeCount
            ]
        )
        guard let activeInkScope = activeInkScope(),
              case .chords = activeInkScope,
              activeCanvasStrokeCount > 0 else {
            clearDirtyInkAuthoringRole(.chord)
            return
        }

        isSyncingInkCanvasFromModel = true
        updateActiveCanvasStrokeCount(0)
        pageInkCanvasView.drawing = PKDrawing()
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(strokeCount: 0)
        activeCanvasCoordinateSpace = nil
        clearDirtyInkAuthoringRole(.chord)
        updateChordInkConfirmOverlayVisibility()
    }

    private func recordRhythmicNotationDiagnostic(
        for decision: RhythmRecognitionDecision,
        route: LeadSheetRhythmicNotationLiveDecisionPolicy.Route,
        stage: RhythmRecognitionDiagnosticStage,
        measureID: UUID,
        measure: Measure,
        drawingStrokeCount: Int,
        drawingData: Data? = nil,
        measureLayout: LeadSheetMeasureLayout? = nil
    ) {
        guard IChartRuntimeDiagnostics.isRhythmRecognitionDiagnosticsEnabled else {
            return
        }

        let meter = measure.resolvedMeter(defaultMeter: chart.defaultMeter)
        let pipelinePreview = drawingData.flatMap { drawingData in
            measureLayout.flatMap { measureLayout in
                RhythmRecognitionPipelinePreview.make(
                    drawingData: drawingData,
                    meter: meter,
                    drawingFrame: CGRect(
                        origin: .zero,
                        size: LeadSheetRhythmicNotationInkCapturePolicy.analysisFrame(
                            for: measureLayout
                        ).size
                    ),
                    decision: decision,
                    decisionText: decision.diagnosticDecisionText,
                    routeText: route.diagnosticRouteText
                )
            }
        }
        let event = RhythmRecognitionDiagnosticEvent(
            id: UUID(),
            timestamp: .now,
            chartID: chart.id,
            chartTitle: chart.title,
            measureID: measureID,
            measureIndex: measure.index,
            layoutStyle: chart.layoutStyle,
            meterText: meter.displayText,
            stage: stage,
            decision: decision.diagnosticDecisionText,
            route: route.diagnosticRouteText,
            reason: decision.reason?.rawValue,
            proposalValues: decision.proposal?.values ?? [],
            proposalSafety: decision.proposal?.safety.diagnosticText,
            proposalIsNaturalExactFit: decision.proposal?.isNaturalExactFit,
            phraseSource: decision.phrase?.source.rawValue,
            naturalValues: decision.phrase?.naturalValues ?? [],
            naturalUnits: decision.phrase?.naturalUnits,
            targetUnits: decision.phrase?.targetUnits,
            passesCompendium: decision.phrase?.passesCompendium,
            glyphEvidenceCount: decision.phrase?.glyphEvidence.count,
            symbolCount: decision.phrase?.symbols.count,
            unreadSymbolCount: decision.phrase?.symbols.filter { $0.selectedValue == nil }.count,
            uncoveredStrokeCount: decision.phrase?.uncoveredStrokeIndices.count,
            inkStrokeCount: drawingStrokeCount,
            pipelinePreview: pipelinePreview
        )
        publishRhythmicNotationDiagnostic(event)
    }

    private func publishRhythmicNotationDiagnostic(_ event: RhythmRecognitionDiagnosticEvent) {
        #if DEBUG && targetEnvironment(simulator)
        guard IChartRuntimeDiagnostics.isRhythmRecognitionDiagnosticsEnabled else {
            return
        }

        onRhythmicNotationDiagnostic?(event)
        do {
            try RhythmRecognitionDiagnosticsRecorder.live().append(event)
        } catch {
            print("iChart rhythm diagnostic error: \(error)")
        }
        #endif
    }

    private func drawingStrokeCount(from drawingData: Data) -> Int {
        (try? PKDrawing(data: drawingData).strokes.count) ?? 0
    }

    private func cancelPendingRhythmicNotationAdvisoryWork() {
        inkSchedulingCoordinator.cancelAll()
        rhythmicNotationAnalysisSession.cancelPendingWork()
    }

    private func clearRhythmicNotationCanvas() {
        guard activeCanvasStrokeCount > 0 else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        rhythmicNotationEraseRecovery.reset()
        cachedRhythmicNotationAnalysis = nil
        clearRhythmicNotationUnreadInkFeedback()
        isSyncingInkCanvasFromModel = true
        updateActiveCanvasStrokeCount(0)
        pageInkCanvasView.drawing = PKDrawing()
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(strokeCount: 0)
        activeCanvasCoordinateSpace = nil
        clearDirtyInkAuthoringRole(.rhythm)
    }

    private func showRhythmicNotationUnreadInkFeedback(
        for decision: RhythmRecognitionDecision,
        measureID: UUID
    ) {
        let meter = rhythmicNotationPreviewMeter(for: measureID)
        let values = LeadSheetRhythmicNotationFeedbackPolicy.previewValues(for: decision, meter: meter)
        guard LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(for: decision),
              !values.isEmpty,
              let reason = decision.reason else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        rhythmicNotationPreviewState = LeadSheetRhythmicNotationPreviewState(
            measureID: measureID,
            meter: meter,
            reason: reason,
            values: values,
            tieOutSlotIndices: LeadSheetRhythmicNotationFeedbackPolicy.previewTieOutSlotIndices(for: decision),
            confirmationAction: LeadSheetRhythmicNotationFeedbackPolicy.confirmationAction(for: decision, meter: meter),
            isCertain: false
        )
    }

    private func showRhythmicNotationStaleInkFeedback(
        for decision: RhythmRecognitionDecision,
        measureID: UUID
    ) {
        let meter = rhythmicNotationPreviewMeter(for: measureID)
        let values = LeadSheetRhythmicNotationFeedbackPolicy.previewValues(for: decision, meter: meter)
        guard !values.isEmpty,
              let reason = decision.reason else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        rhythmicNotationPreviewState = LeadSheetRhythmicNotationPreviewState(
            measureID: measureID,
            meter: meter,
            reason: reason,
            values: values,
            tieOutSlotIndices: LeadSheetRhythmicNotationFeedbackPolicy.previewTieOutSlotIndices(for: decision),
            confirmationAction: LeadSheetRhythmicNotationFeedbackPolicy.confirmationAction(for: decision, meter: meter),
            isCertain: false
        )
    }

    private func showRhythmicNotationReadyToRenderFeedback(
        for decision: RhythmRecognitionDecision,
        measureID: UUID
    ) {
        let meter = rhythmicNotationPreviewMeter(for: measureID)
        let values = LeadSheetRhythmicNotationFeedbackPolicy.previewValues(for: decision, meter: meter)
        guard !values.isEmpty else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        rhythmicNotationPreviewState = LeadSheetRhythmicNotationPreviewState(
            measureID: measureID,
            meter: meter,
            reason: nil,
            values: values,
            tieOutSlotIndices: LeadSheetRhythmicNotationFeedbackPolicy.previewTieOutSlotIndices(for: decision),
            confirmationAction: .none,
            isCertain: true
        )
    }

    private func showRhythmicNotationLivePreviewFeedback(
        for decision: RhythmRecognitionDecision,
        measureID: UUID
    ) {
        let meter = rhythmicNotationPreviewMeter(for: measureID)
        let values = LeadSheetRhythmicNotationFeedbackPolicy.previewValues(for: decision, meter: meter)
        guard !values.isEmpty else {
            clearRhythmicNotationUnreadInkFeedback()
            return
        }

        rhythmicNotationPreviewState = LeadSheetRhythmicNotationPreviewState(
            measureID: measureID,
            meter: meter,
            reason: decision.reason,
            values: values,
            tieOutSlotIndices: LeadSheetRhythmicNotationFeedbackPolicy.previewTieOutSlotIndices(for: decision),
            confirmationAction: LeadSheetRhythmicNotationFeedbackPolicy.confirmationAction(for: decision, meter: meter),
            isCertain: decision.proposal?.isNaturalExactFit == true
        )
    }

    private func rhythmicNotationPreviewMeter(for measureID: UUID) -> Meter {
        chart.measure(id: measureID)?.resolvedMeter(defaultMeter: chart.defaultMeter) ?? chart.defaultMeter
    }

    @discardableResult
    private func applyRhythmicNotationUnreadInkFeedback(
        for decision: RhythmRecognitionDecision,
        route: LeadSheetRhythmicNotationLiveDecisionPolicy.Route,
        measureID: UUID
    ) -> Bool {
        guard case .preserveInk(let showsUnreadFeedback) = route else {
            clearRhythmicNotationUnreadInkFeedback()
            return false
        }

        if showsUnreadFeedback {
            showRhythmicNotationUnreadInkFeedback(for: decision, measureID: measureID)
        } else {
            showRhythmicNotationLivePreviewFeedback(for: decision, measureID: measureID)
        }
        return rhythmicNotationPreviewState != nil
    }

    @discardableResult
    private func applyRhythmicNotationReadyOrUnreadFeedback(
        for decision: RhythmRecognitionDecision,
        route: LeadSheetRhythmicNotationLiveDecisionPolicy.Route,
        measureID: UUID,
        showsUnreadFeedback: Bool = true
    ) -> Bool {
        if case .readyToRender = route {
            showRhythmicNotationReadyToRenderFeedback(for: decision, measureID: measureID)
            return rhythmicNotationPreviewState != nil
        }

        guard showsUnreadFeedback else {
            showRhythmicNotationLivePreviewFeedback(for: decision, measureID: measureID)
            return rhythmicNotationPreviewState != nil
        }

        return applyRhythmicNotationUnreadInkFeedback(
            for: decision,
            route: route,
            measureID: measureID
        )
    }

    private func clearRhythmicNotationUnreadInkFeedback() {
        rhythmicNotationPreviewState = nil
    }

    private func recordRhythmicNotationDrawingChange() {
        guard let selectedMeasureID else {
            return
        }

        rhythmicNotationAnalysisSession.cancelPendingWork()
        cachedRhythmicNotationAnalysis = nil

        if rhythmicNotationEraseRecovery.recordDrawingChange(
            selectedMeasureID: selectedMeasureID,
            inkToolMode: inkToolMode
        ) {
            cancelPendingRhythmicNotationAdvisoryWork()
        }
    }

    private func restoreSelectedMeasureID(_ measureID: UUID?) {
        guard !isRestoringSelection else {
            return
        }

        isRestoringSelection = true
        selectedMeasureID = measureID
        isRestoringSelection = false

        DispatchQueue.main.async { [weak self] in
            self?.onMeasureSelectionChanged?(measureID)
        }
    }

    private func applyTapSelection(_ measureID: UUID?) {
        isApplyingTapSelection = true
        selectedMeasureID = measureID
        isApplyingTapSelection = false
        onMeasureSelectionChanged?(measureID)
    }

    private func currentCanvasDrawingData() -> Data? {
        currentCanvasDrawingData(activeInkScope: activeInkScope())
    }

    private func currentCanvasDrawingData(activeInkScope: LeadSheetActiveInkScope?) -> Data? {
        currentCanvasDrawingSerialization(activeInkScope: activeInkScope).drawingData
    }

    private func currentCanvasDrawingSerialization(
        activeInkScope: LeadSheetActiveInkScope?
    ) -> LeadSheetPersistentInkSerialization {
        if activeCanvasStrokeCount == 0, !pageInkCanvasView.drawing.strokes.isEmpty {
            // A late SDK update can precede its drawing delegate. Cached zero
            // is never authority to serialize a nonempty resident canvas as nil.
            reconcileConsumedChordSourceIfNeeded(in: pageInkCanvasView)
            let residentStrokeCount = pageInkCanvasView.drawing.strokes.count
            if residentStrokeCount > 0 {
                updateActiveCanvasStrokeCount(residentStrokeCount)
                advanceInkDrawingRevision()
                if let activeInkScope,
                   let role = LeadSheetInkAuthoringSessionRole.resolve(activeInkScope: activeInkScope) {
                    inkAuthoringSessionState.markDirty(role)
                }
            }
        }
        if let activeInkScope,
           let cachedSerialization = inkSerializationCache.serialization(
               drawingRevision: inkDrawingRevision,
               scopeIdentity: activeInkScope.identity
           ) {
            return cachedSerialization
        }

        let drawing = pageInkCanvasView.drawing
        let serialization: LeadSheetPersistentInkSerialization
        if activeCanvasStrokeCount == 0 {
            serialization = LeadSheetPersistentInkSerialization(
                drawingData: nil,
                normalizationNeeded: false
            )
        } else if case .noteSelection? = activeInkScope {
            serialization = LeadSheetPersistentInkSerialization(
                drawingData: drawing.dataRepresentation(),
                normalizationNeeded: false
            )
        } else {
            serialization = LeadSheetPersistentInkColorPolicy.serialization(for: drawing)
        }

        if let activeInkScope {
            inkSerializationCache.record(
                serialization,
                drawingRevision: inkDrawingRevision,
                scopeIdentity: activeInkScope.identity
            )
        }
        return serialization
    }

    private func persistedCoordinateSpace(for activeInkScope: LeadSheetActiveInkScope) -> PersistentInkCoordinateSpace? {
        guard activeInkScope.persistsDrawingData else {
            return nil
        }

        if activeInkScope.identity == .page, let source = pageInkReprojectionSource {
            return source.coordinateSpace
        }
        return activeCanvasCoordinateSpace
            ?? LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(
                for: activeInkScope,
                pageLayout: pageLayout
            )
    }

    private func replacePageInkReprojectionSource(
        drawingData: Data?,
        coordinateSpace: PersistentInkCoordinateSpace?,
        activeInkScope: LeadSheetActiveInkScope
    ) {
        pageInkReprojectionSource = nil
        guard activeInkScope.identity == .page,
              let drawingData,
              let coordinateSpace,
              let drawing = try? PKDrawing(data: drawingData),
              !drawing.strokes.isEmpty else {
            return
        }

        let needsNormalization = LeadSheetPersistentInkColorPolicy.needsNormalization(drawing)
        pageInkReprojectionSource = PageInkReprojectionSource(
            drawing: needsNormalization
                ? LeadSheetPersistentInkColorPolicy.normalizedDrawing(drawing) : drawing,
            coordinateSpace: coordinateSpace,
            originalDrawingData: needsNormalization ? nil : drawingData
        )
    }

    private func currentPersistentInkSnapshot(
        for activeInkScope: LeadSheetActiveInkScope
    ) -> LeadSheetInkDrawingSnapshot? {
        if activeInkScope.identity == .page, let source = pageInkReprojectionSource {
            return LeadSheetInkDrawingSnapshot(drawing: source.drawing)
        }
        return currentCanvasInkSnapshot()
    }

    private func currentCanvasInkSnapshot() -> LeadSheetInkDrawingSnapshot? {
        LeadSheetInkDrawingSnapshot(drawing: pageInkCanvasView.drawing)
    }

    private func normalizePersistentInkCanvasIfNeeded(activeInkScope explicitActiveInkScope: LeadSheetActiveInkScope? = nil) {
        guard let activeInkScope = explicitActiveInkScope ?? activeInkScope(),
              let activeInkRole = LeadSheetInkAuthoringSessionRole.resolve(activeInkScope: activeInkScope),
              LeadSheetLiveInkNormalizationPolicy.shouldNormalizeLiveCanvas(
                activeInkRole: activeInkRole,
                sessionState: inkAuthoringSessionState
              ),
              LeadSheetPersistentInkColorPolicy.needsNormalization(pageInkCanvasView.drawing) else {
            return
        }

        let strokeCount = pageInkCanvasView.drawing.strokes.count
        isSyncingInkCanvasFromModel = true
        updateActiveCanvasStrokeCount(strokeCount)
        pageInkCanvasView.drawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(pageInkCanvasView.drawing)
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(
            strokeCount: strokeCount
        )
    }

    private func updateInteractionMode() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(
            for: interactionMode,
            inkToolMode: inkToolMode,
            freeInkPenSettings: freeInkPenSettings
        )
        selectionTapRecognizer.isEnabled = policy.selectionTapEnabled
        inkSelectionTapRecognizer.isEnabled = policy.inkSelectionTapEnabled
        measureResizePanRecognizer.isEnabled = policy.measureResizePanEnabled
        renderedEditTapRecognizer.isEnabled = policy.renderedEditTapEnabled
        chordCorrectionDoubleTapRecognizer.isEnabled = policy.renderedEditTapEnabled
        renderedObjectMovePanRecognizer.isEnabled = policy.renderedObjectMovePanEnabled
        cueTextPressRecognizer.isEnabled = interactionMode.allowsCueTextEditing && !isInteractionSuspended
        renderedEditHitOverlayView.isHidden = policy.renderedEditOverlayHidden
        renderedEditHitOverlayView.isUserInteractionEnabled = policy.renderedEditOverlayInteractionEnabled
        LeadSheetLiveInkCanvasAppearancePolicy.configure(pageInkCanvasView)
        setInkCanvasAvailability(isVisible: policy.hidesPageInkCanvas ? false : nil,
            allowsInteraction: policy.pageInkCanvasInteractionEnabled)
        let observesChordContact = interactionMode.allowsChordInkEditing && inkToolMode == .write
        if !observesChordContact { resetChordContact() }
        pageInkCanvasView.chordContact.isEnabled = observesChordContact
        pageInkCanvasView.drawingPolicy = policy.drawingPolicy
        pageInkCanvasView.tool = policy.canvasTool
        pageInkCanvasView.manualEraseEnabled = policy.pageInkCanvasInteractionEnabled
            && policy.inkToolMode == .erase
        configureFreeInkGuide()

        if policy.clearsMeasureResizeDrag {
            activeMeasureResizeDrag = nil
        }

        if policy.clearsRenderedObjectInteractionState {
            cueTextPressIsActive = false
            admittedCueTextPressDrag = nil
            activeChordMoveDrag = nil
            activeChordResizeDrag = nil
            activeRoadmapMarkerEditDrag = nil
            activeCueTextMoveDrag = nil
            unlockParentScrollForChordMove()
        }

        if !interactionMode.allowsChordInkEditing {
            chordInkRecognitionRequestState.clearForChordEditingDisabled()
        }

        parentScrollGestureGate.updateCanvasView(self)
        updateChordInkConfirmOverlayVisibility()
        refreshAnnotationPositionHandles()
    }

    private func clearNoteSelectionInk() {
        guard activeCanvasStrokeCount > 0 else {
            return
        }

        isSyncingInkCanvasFromModel = true
        updateActiveCanvasStrokeCount(0)
        pageInkCanvasView.drawing = PKDrawing()
        isSyncingInkCanvasFromModel = false
        invalidatePendingInkWorkAfterProgrammaticCanvasChange(strokeCount: 0)
        activeCanvasCoordinateSpace = nil
    }

    private func invalidatePendingInkWorkAfterProgrammaticCanvasChange(
        strokeCount: Int,
        preservesPageInkReprojectionSource: Bool = false
    ) {
        freeInkStabilizer = FreeInkStrokeSession()
        cancelAutomaticFreeInkArticulation()
        if !preservesPageInkReprojectionSource {
            pageInkReprojectionSource = nil
        }
        // Background serialization and recognition results are valid only for
        // the exact drawing coordinate space they captured. A model sync,
        // rotation reprojection, normalization, or clear must invalidate them
        // even though PKCanvasView's delegate callback is intentionally muted.
        updateActiveCanvasStrokeCount(strokeCount)
        advanceInkDrawingRevision()
        cancelPendingInkSessionScheduledWork()
    }

    private func updateActiveCanvasStrokeCount(_ strokeCount: Int) {
        activeCanvasStrokeCount = strokeCount
        pageInkCanvasView.manualEraseSamplingStrokeCount = strokeCount
    }

    private func advanceInkDrawingRevision(invalidatesEraseSpatialIndex: Bool = true) {
        inkDrawingRevision &+= 1
        chordDraftRenderCoordinator?.invalidateAutomaticFeedback()
        chordDraftRenderCoordinator?.renderSessionReadyAt = nil
        inkSerializationCache.invalidate()
        activeInkErasePreparationSession.cancelPendingWork()
        pendingActiveInkErasePreparationIdentity = nil
        if invalidatesEraseSpatialIndex {
            activeInkEraseSpatialIndex = nil
        }
    }

    private func clearNoteSelectionInkAfterPencilKitSettles() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  interactionMode.allowsNoteSelectionInk else {
                return
            }

            clearNoteSelectionInk()
        }
    }

    private func activeInkScope() -> LeadSheetActiveInkScope? {
        activeInkScope(for: interactionMode)
    }

    private func activeInkAuthoringSessionRole() -> LeadSheetInkAuthoringSessionRole? {
        // The active canvas scope is already resolved whenever the live canvas
        // is visible. Reusing it keeps Pencil callbacks from walking the page
        // layout again just to identify chord/rhythm/passive work.
        guard let activeInkScope = activeCanvasScope ?? activeInkScope() else {
            return nil
        }

        return LeadSheetInkAuthoringSessionRole.resolve(
            activeInkScope: activeInkScope,
            interactionMode: interactionMode
        )
    }

    private func clearDirtyInkAuthoringRole(_ role: LeadSheetInkAuthoringSessionRole?) {
        guard let role else {
            return
        }

        inkAuthoringSessionState.clear(role)
    }

    private func activeInkScope(for interactionMode: EditorCanvasMode) -> LeadSheetActiveInkScope? {
        LeadSheetActiveInkScope.resolve(
            interactionMode: interactionMode,
            chartLayoutStyle: chart.layoutStyle,
            selectedMeasureID: selectedMeasureID,
            selectedMeasureLayout: selectedMeasureID.flatMap { measureLayout(for: $0) },
            pageLayout: pageLayout
        )
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === measureResizePanRecognizer {
            return hasValidMeasureResizeAdmission
        }

        if gestureRecognizer === selectionTapRecognizer,
           chordInkConfirmSurfaceContains(gestureRecognizer.location(in: self)) {
            return false
        }

        if gestureRecognizer === chordInkConfirmTapRecognizer {
            return chordInkConfirmSurfaceContains(gestureRecognizer.location(in: self))
        }

        if gestureRecognizer === cueTextPressRecognizer {
            return !isInteractionSuspended && !cueTextPressIsActive
                && admittedCueTextPressDrag.map { chart.cueText(id: $0.cueTextID) == $0.sourceCue } == true
        }

        if gestureRecognizer === renderedObjectMovePanRecognizer {
            return !isInteractionSuspended && renderedObjectMoveTouchStart != nil
                && (renderedObjectMoveStartsOnFreeInkArticulation || renderedObjectMoveAdmittedDrag != nil)
        }

        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if (gestureRecognizer === cueTextPressRecognizer && otherGestureRecognizer === renderedObjectMovePanRecognizer)
            || (otherGestureRecognizer === cueTextPressRecognizer && gestureRecognizer === renderedObjectMovePanRecognizer) {
            return false
        }
        let involvesRenderedObjectMove = gestureRecognizer === renderedObjectMovePanRecognizer
            || otherGestureRecognizer === renderedObjectMovePanRecognizer
            || gestureRecognizer === cueTextPressRecognizer || otherGestureRecognizer === cueTextPressRecognizer
        if involvesRenderedObjectMove,
           gestureRecognizer is UITapGestureRecognizer || otherGestureRecognizer is UITapGestureRecognizer {
            return false
        }
        let involvesParentScroll = isParentScrollGesture(gestureRecognizer)
            || isParentScrollGesture(otherGestureRecognizer)
        if !LeadSheetRenderedObjectMoveScrollLockPolicy.allowsSimultaneousRecognition(
            involvesRenderedObjectMove: involvesRenderedObjectMove,
            involvesParentScroll: involvesParentScroll
        ) {
            return false
        }

        return gestureRecognizer === inkSelectionTapRecognizer
            || otherGestureRecognizer === inkSelectionTapRecognizer
            || involvesRenderedObjectMove
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        if touch.view?.isDescendant(of: freeInkArticulationDeleteButton) == true {
            return false
        }
        let isRenderedEditTouch = allowsRenderedEditTouch(touch.type)
        if gestureRecognizer === chordCorrectionDoubleTapRecognizer {
            return isRenderedEditTouch
                && chordReviewHitTarget(at: touch.location(in: self)) != nil
        }
        if gestureRecognizer === cueTextPressRecognizer {
            guard gestureRecognizer.numberOfTouches == 0 else { return false }
            return beginCueTextPressTouch(at: touch.location(in: self), touchType: touch.type)
        }
        if gestureRecognizer === renderedObjectMovePanRecognizer {
            guard gestureRecognizer.numberOfTouches == 0 else { return false }
            let location = touch.location(in: self)
            return beginRenderedObjectMoveTouch(at: location, touchType: touch.type)
        }
        if gestureRecognizer === measureResizePanRecognizer {
            guard gestureRecognizer.numberOfTouches == 0 else { return false }
            return beginMeasureResizeTouch(at: touch.location(in: self), touchType: touch.type)
        }
        let allowed = LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(
            touchType: touch.type,
            interactionMode: interactionMode,
            environment: inputEnvironment
        )
        guard allowed else { return false }
        if gestureRecognizer === renderedEditTapRecognizer {
            guard isRenderedEditTouch else { return false }
        }
        if gestureRecognizer === selectionTapRecognizer {
            let location = touch.location(in: self)
            if interactionMode == .browse && !isRenderedEditTouch { return false }
            if interactionMode == .textEdit && !isRenderedEditTouch {
                // Keep finger measure targeting in Text. The ancestor tap
                // also selects cues, which are reserved for Pencil.
                return cueTextHitTarget(at: location) == nil
            }
            if renderedEditTapRecognizer.isEnabled,
               !renderedEditHitOverlayView.isHidden,
               renderedEditHitOverlayView.isUserInteractionEnabled,
               editableOverlayHitTarget(at: location) != nil {
                // Only a live overlay can own this touch. Repeat, Measures and
                // Time Signature keep the overlay hidden and select on the canvas.
                return false
            }
        }
        if gestureRecognizer === renderedEditTapRecognizer || gestureRecognizer === inkSelectionTapRecognizer {
            beginRenderedEditTap(at: touch.location(in: self), touchType: touch.type)
        }
        return true
    }

    private func allowsRenderedEditTouch(_ touchType: UITouch.TouchType) -> Bool {
        LeadSheetRenderedEditTouchPolicy.allowsTouch(touchType: touchType, environment: inputEnvironment)
    }
}

private final class LeadSheetParentScrollGestureGate: NSObject, UIGestureRecognizerDelegate {
    weak var canvasView: LeadSheetCanvasUIKitView?
    weak var scrollView: UIScrollView?
    private var panBlocker: UIPanGestureRecognizer?
    private var pinchBlocker: UIPinchGestureRecognizer?
    private var blocksCurrentParentScrollGesture = false
    private var originalParentPanConfiguration: LeadSheetFreeInkNavigationPolicy.ParentPanConfiguration?

    func install(in scrollView: UIScrollView, canvasView: LeadSheetCanvasUIKitView) {
        if self.scrollView !== scrollView {
            uninstall()
            self.scrollView = scrollView

            let panBlocker = UIPanGestureRecognizer(target: self, action: #selector(handleBlockerGesture(_:)))
            panBlocker.name = "LeadSheetParentScrollPanBlocker"
            configureBlocker(panBlocker)
            self.panBlocker = panBlocker
            scrollView.addGestureRecognizer(panBlocker)
            scrollView.panGestureRecognizer.require(toFail: panBlocker)

            if let pinchGestureRecognizer = scrollView.pinchGestureRecognizer {
                let pinchBlocker = UIPinchGestureRecognizer(target: self, action: #selector(handleBlockerGesture(_:)))
                configureBlocker(pinchBlocker)
                self.pinchBlocker = pinchBlocker
                scrollView.addGestureRecognizer(pinchBlocker)
                pinchGestureRecognizer.require(toFail: pinchBlocker)
            }
        }

        self.canvasView = canvasView
        updateParentPanConfiguration()
    }

    func updateCanvasView(_ canvasView: LeadSheetCanvasUIKitView) {
        self.canvasView = canvasView
        updateParentPanConfiguration()
    }

    func uninstall() {
        if let scrollView {
            originalParentPanConfiguration?.restore(to: scrollView.panGestureRecognizer)
            if let panBlocker {
                scrollView.removeGestureRecognizer(panBlocker)
            }
            if let pinchBlocker {
                scrollView.removeGestureRecognizer(pinchBlocker)
            }
        }

        scrollView = nil
        canvasView = nil
        panBlocker = nil
        pinchBlocker = nil
        originalParentPanConfiguration = nil
        blocksCurrentParentScrollGesture = false
    }

    private var usesFreeInkNavigation: Bool {
        canvasView.map { LeadSheetFreeInkNavigationPolicy.usesTwoFingerPan(in: $0.interactionMode) } ?? false
    }

    private func updateParentPanConfiguration() {
        guard let scrollView else { return }
        let navigationEnabled = usesFreeInkNavigation
        let shouldEnablePanBlocker = !navigationEnabled
        if let panBlocker, panBlocker.isEnabled != shouldEnablePanBlocker {
            // Resolve the native pan's failure dependency explicitly. An
            // enabled blocker that receives no touches must not keep it waiting.
            panBlocker.isEnabled = shouldEnablePanBlocker
        }
        if navigationEnabled {
            if originalParentPanConfiguration == nil {
                originalParentPanConfiguration = .init(scrollView.panGestureRecognizer)
            }
            LeadSheetFreeInkNavigationPolicy.configureParentPan(scrollView.panGestureRecognizer)
        } else if let originalParentPanConfiguration {
            originalParentPanConfiguration.restore(to: scrollView.panGestureRecognizer)
            self.originalParentPanConfiguration = nil
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isBlockerGesture(gestureRecognizer),
              let canvasView else {
            return true
        }

        if gestureRecognizer === panBlocker, usesFreeInkNavigation {
            // Defensive fallback; Free Ink normally disables this recognizer.
            return false
        }

        if blocksCurrentParentScrollGesture {
            return true
        }

        return !canvasView.allowsParentScrollGestureStart(at: gestureRecognizer.location(in: canvasView))
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        isBlockerGesture(gestureRecognizer) && !isScrollGesture(otherGestureRecognizer)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        guard isBlockerGesture(gestureRecognizer),
              let canvasView else {
            return true
        }

        if gestureRecognizer === panBlocker, usesFreeInkNavigation {
            return false
        }

        let blocksTouch = canvasView.shouldBlockParentScrollTouch(touch)
        blocksCurrentParentScrollGesture = blocksTouch
        return blocksTouch || !canvasView.allowsParentScrollGestureStart(at: touch.location(in: canvasView))
    }

    private func isScrollGesture(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView else {
            return false
        }

        return gestureRecognizer === scrollView.panGestureRecognizer
            || gestureRecognizer === scrollView.pinchGestureRecognizer
    }

    private func isBlockerGesture(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let panBlocker,
           gestureRecognizer === panBlocker {
            return true
        }
        if let pinchBlocker,
           gestureRecognizer === pinchBlocker {
            return true
        }
        return false
    }

    private func configureBlocker(_ recognizer: UIGestureRecognizer) {
        recognizer.delegate = self
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
    }

    @objc private func handleBlockerGesture(_ recognizer: UIGestureRecognizer) {
        // The blocker only exists to make the parent scroll recognizer wait/fail.
        switch recognizer.state {
        case .ended, .cancelled, .failed:
            blocksCurrentParentScrollGesture = false
        default:
            break
        }
    }

    deinit {
        uninstall()
    }
}

extension PKDrawing {
    func removingStrokesAndSummarizing(
        at indices: Set<Int>
    ) -> (drawing: PKDrawing, strokeCount: Int, lastStroke: PKStroke?) {
        let retainedStrokes = strokes.enumerated().compactMap { index, stroke in
            indices.contains(index) ? nil : stroke
        }
        return (
            drawing: PKDrawing(strokes: retainedStrokes),
            strokeCount: retainedStrokes.count,
            lastStroke: retainedStrokes.last
        )
    }

    func removingStrokes(at indices: Set<Int>) -> PKDrawing {
        guard !indices.isEmpty else {
            return self
        }

        return removingStrokesAndSummarizing(at: indices).drawing
    }
}

#endif
