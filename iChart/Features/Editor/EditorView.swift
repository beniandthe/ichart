import Foundation
import SwiftUI
import PencilKit
#if canImport(UIKit)
import UIKit
#endif

struct ChordInkAutomaticFeedbackPresentation: Equatable {
    var title: String
    var detail: String
    var accessibilityLabel: String
    var canReview: Bool
    var isReading: Bool
}

enum ChordInkAutomaticFeedbackPresentationPolicy {
    static let progressDelay: TimeInterval = 0.18

    /// A page-level source or placement refusal must remain visible even when
    /// the same source also contains recognized chord drafts.
    static func prefersGlobalStatus(for reason: ChordInkAutomaticRenderReason?) -> Bool {
        guard let reason else { return false }
        switch reason {
        case .needsSpace, .needsSourceRefresh, .placementUnavailable, .barlinePlacementUnavailable,
             .endingReview, .adjacentWriting, .unrepresentedInk, .restoredInk:
            return true
        default:
            return false
        }
    }

    static func status(
        for draft: ChordInkDraft, activity: ChordInkAutomaticActivity?,
        feedback: ChordInkAutomaticRenderFeedback, now: Date,
        manualRenderWithPreview: Bool = false
    ) -> ChordInkAutomaticFeedbackPresentation? {
        guard !manualRenderWithPreview, activity?.hasSourceInk != false else { return nil }
        let elapsed = (activity?.inputAt ?? activity?.renderReadyAt).map { max(0, now.timeIntervalSince($0)) } ?? .infinity
        let restored = activity?.phase == .restored
        if !restored, elapsed < progressDelay { return nil }
        if activity?.phase == .waiting {
            return writing()
        }
        let reason = feedback.reasonsByDraftID[draft.id]
            ?? activity?.feedback.reasonsByDraftID[draft.id]
            ?? ChordInkAutomaticFeedbackPolicy.recognitionReason(for: draft)
        if reason == .needsSpace || reason == .adjacentWriting || reason == .needsSourceRefresh || reason == .placementUnavailable
            || reason == .endingReview || reason == .barlinePlacementUnavailable {
            let currentText = reason == .needsSourceRefresh ? nil
                : ChordInkAutomaticRenderPolicy.automaticCandidateText(for: draft) ?? draft.previewText
            let read = currentText.map { "\($0) · " } ?? ""
            let title = reason == .needsSpace ? "\(read)Needs room" : "\(read)Fix writing"
            return .init(title: title, detail: reason.userMessage,
                accessibilityLabel: "\(currentText ?? "Chord"). \(reason.userMessage) Fix writing",
                canReview: true, isReading: false)
        }
        if draft.targetLifecycle?.stage == .collecting {
            return reading("Reading…")
        }
        guard restored || elapsed >= ChordInkAutomaticRenderPolicy.idleDelay else {
            return reading("Finishing…")
        }
        if reason == .triangleQualityReview {
            return .init(title: "Review Chord", detail: reason.userMessage,
                accessibilityLabel: "Review Chord. \(reason.userMessage)", canReview: true, isReading: false)
        }
        if let text = ChordInkAutomaticRenderPolicy.automaticCandidateText(for: draft) {
            if activity?.phase == .reading { return reading("Reading…") }
            return .init(title: "Recognized \(text)", detail: "Waiting for a safe placement.",
                accessibilityLabel: "Recognized \(text). Waiting for a safe placement. Fix writing",
                canReview: true, isReading: false)
        }
        if activity?.phase == .reading || restored || activity == nil {
            return reading("Reading…")
        }
        return .init(title: "Couldn’t read this chord", detail: "Enter the chord or rewrite this handwriting.",
            accessibilityLabel: "No supported read. Fix writing", canReview: true, isReading: false)
    }

    static func globalStatus(
        activity: ChordInkAutomaticActivity?, feedback: ChordInkAutomaticRenderFeedback,
        hasSourceInk: Bool, now: Date, manualRenderWithPreview: Bool = false,
        requiredIdleDelay: TimeInterval = ChordInkAutomaticRenderPolicy.idleDelay
    ) -> ChordInkAutomaticFeedbackPresentation? {
        guard !manualRenderWithPreview, hasSourceInk else { return nil }
        let elapsed = (activity?.inputAt ?? activity?.renderReadyAt).map { max(0, now.timeIntervalSince($0)) } ?? .infinity
        let restored = activity?.phase == .restored
        let providedReason = feedback.globalReason ?? activity?.feedback.globalReason
        if !restored, elapsed < progressDelay { return nil }
        if !restored, activity?.phase == .waiting { return writing() }
        let hasSafetyRefusal = providedReason.map {
            $0 == .needsSpace || $0 == .needsSourceRefresh || $0 == .placementUnavailable || $0 == .barlinePlacementUnavailable
                || $0 == .endingReview || $0 == .adjacentWriting || $0 == .unrepresentedInk
        } ?? false
        if !hasSafetyRefusal,
           (activity?.phase == .reading || (activity == nil && providedReason != .restoredInk)) {
            return reading("Reading ink…")
        }
        if (restored && providedReason == nil) || providedReason == .restoredInk {
            let detail = "Your handwriting is saved. Keep writing, or tap Fix Writing to check it."
            return .init(title: "Saved handwriting", detail: detail,
                accessibilityLabel: "Saved handwriting. \(detail)", canReview: true, isReading: false)
        }
        if !restored, !hasSafetyRefusal, elapsed < requiredIdleDelay {
            return reading("Finishing ink…")
        }
        let reason = providedReason ?? (restored ? .restoredInk : .unrepresentedInk)
        if reason == .endingReview {
            return .init(title: "Review ending", detail: reason.userMessage,
                accessibilityLabel: "Review ending label and measure range", canReview: true, isReading: false)
        }
        if reason == .barlinePlacementUnavailable {
            return .init(title: "Barline needs attention", detail: reason.userMessage,
                accessibilityLabel: reason.userMessage, canReview: true, isReading: false)
        }
        if reason == .waiting { return reading("Finishing ink…") }
        return .init(title: "Writing needs attention",
            detail: reason.userMessage, accessibilityLabel: "\(reason.userMessage) Fix writing",
            canReview: true, isReading: false)
    }

    private static func reading(_ title: String) -> ChordInkAutomaticFeedbackPresentation {
        .init(title: title, detail: "", accessibilityLabel: "Reading chord", canReview: false, isReading: true)
    }

    private static func writing() -> ChordInkAutomaticFeedbackPresentation {
        .init(title: "Writing…", detail: "", accessibilityLabel: "Writing chord", canReview: false, isReading: true)
    }
}

private enum ChordDraftToolbarAction: Equatable {
    case render
    case review
}

private enum ManualChordRenderAction {
    case toolbar(ChordDraftToolbarAction)
    case review(PendingChordInkBatchConfirmation, [UUID: String])
}

private struct PendingManualChordRender {
    let chartID: UUID
    let source: PKDrawing
    let action: ManualChordRenderAction
    var sourceChanged = false
}

private struct PendingChordRenderTimingEvidence {
    var event: ChordEntryDiagnosticEvent
    var committedAt: Date
}

/// Temporary user edits for an exact review source. A row ID may change on a
/// new read, but a suggestion has no entry in this cache until the user edits it.
struct ChordInkReviewEditCache {
    private struct Source: Hashable {
        var chartID: UUID
        var measureID: UUID
        var drawingData: Data

        init(chartID: UUID, measureID: UUID, drawingData: Data) {
            self.chartID = chartID
            self.measureID = measureID
            self.drawingData = drawingData
        }

        init(_ confirmation: PendingChordInkConfirmation, chartID: UUID) {
            self.init(chartID: chartID, measureID: confirmation.measureID, drawingData: confirmation.drawingData)
        }
    }

    private var textBySource: [Source: String] = [:]

    func hasEdits(for drafts: [ChordInkDraft], chartID: UUID) -> Bool {
        drafts.contains { draft in
            textBySource[Source(chartID: chartID, measureID: draft.measureID, drawingData: draft.drawingData)] != nil
        }
    }

    func initialEdits(for batch: PendingChordInkBatchConfirmation, chartID: UUID) -> [UUID: String] {
        batch.confirmations.reduce(into: [:]) { edits, confirmation in
            edits[confirmation.id] = textBySource[Source(confirmation, chartID: chartID)]
        }
    }

    mutating func storeEdits(
        _ edits: [UUID: String], for batch: PendingChordInkBatchConfirmation, chartID: UUID
    ) {
        for confirmation in batch.confirmations {
            if let editedText = edits[confirmation.id] {
                textBySource[Source(confirmation, chartID: chartID)] = editedText
            }
        }
    }

    mutating func removeEdit(for confirmation: PendingChordInkConfirmation, chartID: UUID) {
        textBySource.removeValue(forKey: Source(confirmation, chartID: chartID))
    }

    mutating func removeAll() {
        textBySource.removeAll()
    }
}

private struct PendingMeasureStackInsertion: Identifiable {
    let id = UUID()
    let chartID: UUID
    let anchorMeasureID: UUID
    let closingRepeatID: UUID?
}

private enum MeasureStackPlacement: String, Hashable {
    case afterRepeat = "After Repeat"
    case insideRepeat = "Inside Repeat"
}

private struct MeasureDeletionRequest {
    let chartID: UUID
    let measureID: UUID
    let measureNumber: Int
    let resetsBarline: Bool
}

private enum RepeatTargetOperation {
    case removeRepeat
    case editEnding
    case removeEnding

    var choiceTitle: String {
        switch self {
        case .removeRepeat: "Choose a repeat to remove"
        case .editEnding: "Choose an ending to edit"
        case .removeEnding: "Choose an ending to remove"
        }
    }
}

private struct RepeatTargetChoice {
    let operation: RepeatTargetOperation
    let chartID: UUID
    let measureID: UUID
    let targets: [RoadmapObject]
}

private enum EditorToolAccent {
    static let semanticRead = Color(red: 0.16, green: 0.38, blue: 0.82)
    static let persistentInk = Color.orange
}

private struct ActiveToolDoneButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 10)
            .frame(minHeight: EditorCommandLayoutPolicy.minimumTapTarget)
            .foregroundStyle(configuration.isPressed ? Color.white : EditorToolAccent.semanticRead)
            .background(
                configuration.isPressed
                    ? EditorToolAccent.semanticRead
                    : Color(uiColor: .systemBackground)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        EditorToolAccent.semanticRead.opacity(configuration.isPressed ? 0 : 0.48),
                        lineWidth: 1.25
                    )
                    .allowsHitTesting(false)
            )
            .iChartRaisedToolFace(isPressed: configuration.isPressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct EditorHorizontalToolActions<Content: View>: View {
    let minWidth: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            content().fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal) {
                content().frame(minWidth: minWidth, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

private struct EditorActionLabel: View {
    let title: String
    let systemImage: String?
    var showsActionName = false

    var body: some View {
        Group {
            if showsActionName {
                HStack(spacing: 5) {
                    EditorPictographLabel(title: title, systemImage: systemImage)
                        .scaleEffect(0.6)
                        .frame(width: 32, height: 24)
                        .accessibilityHidden(true)
                    Text(title)
                        .frame(maxWidth: .infinity)
                }
            } else {
                EditorPictographLabel(title: title, systemImage: systemImage,
                    showsCaption: EditorActionPictograph.resolve(title: title, systemImage: systemImage)?.hybridCaption != nil,
                    caption: EditorActionPictograph.resolve(title: title, systemImage: systemImage)?.hybridCaption == nil ? nil : title)
            }
        }
    }
}

/// A concrete boundary keeps a button's nested style metadata out of the
/// editor toolbar's conditional generic types. Resolving the combined type
/// overflowed the physical iPad's stack when entering Write & Render.
private struct EditorToolActionButton: View {
    let title: String
    let systemImage: String?
    let isSelected: Bool
    let isDestructive: Bool
    let isTourHighlighted: Bool
    let isDisabled: Bool
    var sizingLabel: (title: String, systemImage: String?)?
    var fillsAvailableWidth = false
    var showsActionName = false
    let action: () -> Void

    var body: some View {
        let selectedBackgroundColor = isDestructive
            ? Color.red
            : Color(red: 0.16, green: 0.38, blue: 0.82)

        let hasCaption = EditorActionPictograph.resolve(title: title, systemImage: systemImage)?.hybridCaption != nil
        let expandsActionLabel = fillsAvailableWidth || sizingLabel != nil || hasCaption
        return IChartTapFeedbackButton(isRaised: true, action: action) {
            ZStack {
                if let sizingLabel {
                    EditorActionLabel(title: sizingLabel.title, systemImage: sizingLabel.systemImage, showsActionName: showsActionName)
                        .hidden()
                        .accessibilityHidden(true)
                }
                EditorActionLabel(title: title, systemImage: systemImage, showsActionName: showsActionName)
            }
            .font(.caption.weight(.semibold))
            .lineLimit(expandsActionLabel ? nil : 1)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: expandsActionLabel)
            .padding(.horizontal, 8)
            .frame(
                minWidth: EditorCommandLayoutPolicy.minimumTapTarget,
                maxWidth: expandsActionLabel ? .infinity : nil,
                minHeight: hasCaption ? 62 : EditorCommandLayoutPolicy.minimumTapTarget
            )
            .foregroundStyle(
                isSelected
                ? Color.white
                : (isDestructive ? Color.red : Color.primary)
            )
            .background(
                isSelected
                ? selectedBackgroundColor
                : Color(uiColor: .tertiarySystemBackground)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .tourActionHighlight(
            isActive: isTourHighlighted && !isDisabled,
            cornerRadius: 9,
            tint: isDestructive ? .red : Color(red: 0.16, green: 0.38, blue: 0.82)
        )
    }
}

enum IChartEditorGuidedTourStep: String, Identifiable {
    case setup
    case writeChords
    case renderChords
    case shapeForm
    case addCue
    case review
    case export
    case finish

    var id: String { rawValue }

    static let quickStartSteps: [IChartEditorGuidedTourStep] = [
        .setup,
        .writeChords,
        .renderChords,
        .shapeForm,
        .addCue,
        .review,
        .export,
        .finish
    ]

    var progressText: String? {
        guard let index = Self.quickStartSteps.firstIndex(of: self) else {
            return nil
        }

        return "\(index + 1) of \(Self.quickStartSteps.count)"
    }

    var title: String {
        switch self {
        case .setup:
            "Create A Page"
        case .writeChords:
            "Write Four Chords"
        case .renderChords:
            "Check The Chords"
        case .shapeForm:
            "Shape The Form"
        case .addCue:
            "Add A Cue"
        case .review:
            "Review The Page"
        case .export:
            "Export When Ready"
        case .finish:
            "Quick Start Complete"
        }
    }

    var message: String {
        switch self {
        case .setup:
            "Choose the page settings, then create a blank page. You can write your own measure boundaries."
        case .writeChords:
            "Tap Write & Render. Write C | F | G | C | across a blue lane with Apple Pencil. Each nearly vertical barline closes a measure; iChart adds the first missing left edge. Leave space around chords and barlines. Complete chords render as you move on; pause to finish the last mark."
        case .renderChords:
            "Double-tap a rendered chord with Apple Pencil to edit it. Use Fix Writing if handwriting needs attention. Choose Manual in Rendering to check previews, then use Render Chords or Review & Render. In Review Chords, check each recognition guess."
        case .shapeForm:
            "Tap Measures, select one of your measures, then try Add bar after. The row layout buttons are in Quick Actions. Try one change, or continue."
        case .addCue:
            "Tap Add Text in Quick Actions, tap where the cue should start, then choose Above or Below. Choose Keyboard to type, or choose Scribble and tap the field with Apple Pencil before writing. Tap Add."
        case .review:
            "Tap Done. In Select, use Apple Pencil to select, move, resize, or delete items on the chart."
        case .export:
            "Tap Export PDF when the chart is ready. Your editable chart stays in Charts."
        case .finish:
            "You know the core loop. Free Ink and every advanced structure tool remain available in Help > How To."
        }
    }

    var targetText: String? {
        switch self {
        case .setup:
            "Create Blank Page"
        case .writeChords:
            "Write & Render • C | F | G | C |"
        case .renderChords:
            "Check notation • review remaining ink"
        case .shapeForm:
            "Measures • Add bar after"
        case .addCue:
            "Add Text"
        case .review:
            "Done • then Select"
        case .export:
            "Export PDF"
        case .finish:
            nil
        }
    }

    var forwardActionTitle: String? {
        switch self {
        case .setup:
            nil
        case .export:
            "Skip Export"
        case .finish:
            "Done"
        default:
            "Continue"
        }
    }

    var nextStep: IChartEditorGuidedTourStep? {
        guard let index = Self.quickStartSteps.firstIndex(of: self) else {
            return nil
        }

        let nextIndex = index + 1
        guard Self.quickStartSteps.indices.contains(nextIndex) else {
            return nil
        }

        return Self.quickStartSteps[nextIndex]
    }
}

private struct IChartEditorGuidedTourRail: View {
    let step: IChartEditorGuidedTourStep
    let onNext: () -> Void
    let onFinish: () -> Void

    private let accent = IChartTourStyle.navy
    private let actionAccent = IChartTourStyle.orange
    private let paper = IChartTourStyle.paper
    private let ink = IChartTourStyle.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(actionAccent)
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Quick Start")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(actionAccent)

                        if let progressText = step.progressText {
                            Text(progressText)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(accent.opacity(0.74))
                        }

                        Text(step.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(accent)
                    }

                    Text(step.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onFinish) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.iChartTapFeedback)
                .foregroundStyle(accent.opacity(0.72))
                .accessibilityLabel("End Quick Start")
            }

            HStack(spacing: 10) {
                if let targetText = step.targetText {
                    Label(targetText, systemImage: "hand.tap")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(IChartTourStyle.orangeSoft)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 0)

                if let forwardActionTitle = step.forwardActionTitle {
                    Button {
                        if step == .finish {
                            onFinish()
                        } else {
                            onNext()
                        }
                    } label: {
                        EditorPictographLabel(title: forwardActionTitle,
                            systemImage: step == .finish ? "checkmark" : "arrow.right")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(forwardActionTitle)
                    .buttonStyle(.borderedProminent)
                    .tint(actionAccent)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(paper.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(accent.opacity(0.88), lineWidth: IChartTourStyle.borderLineWidth)
        }
        .shadow(color: accent.opacity(0.12), radius: 10, y: 5)
        .accessibilityElement(children: .contain)
    }
}

private struct IChartEditorOperationOverlay: View {
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .progressViewStyle(.circular)

            Text(message)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .foregroundStyle(.primary)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 18, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
    }
}

struct EditorView: View {

    private static let showsChordFixtureCaptureTools = false

    private enum DocumentSettingsMenuPage: Equatable {
        case root, header, key, chartKey, measureKey, instrument, transpose, style, engraving, spacing

        var title: String {
            switch self {
            case .root: "Document Settings"
            case .header: "Header"
            case .key: "Key"
            case .chartKey: "Chart Key"
            case .measureKey: "Key Change at Selected Measure"
            case .instrument: "Instrument"
            case .transpose: "Transpose"
            case .style: "Style"
            case .engraving: "Engraving"
            case .spacing: "System Spacing"
            }
        }

        var parent: Self {
            switch self {
            case .chartKey, .measureKey: .key
            default: .root
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var automaticFeedbackHeight: CGFloat = 60
    @EnvironmentObject private var store: ChartLibraryStore
    @EnvironmentObject private var pdfLibraryStore: IChartPDFLibraryStore
    @Binding var chart: Chart
    @State private var activeSheet: EditorSheet?
    @State private var exportAlertMessage = ""
    @State private var showingExportAlert = false
    @State private var showingSetupSheet = false
    @State private var showingHeaderSheet = false
    @State private var showingTypographySheet = false
    @State private var showingNotationReadabilitySheet = false
    @State private var documentSettingsMenuPage: DocumentSettingsMenuPage = .root
    @State private var endingEditorRequest: EndingEditorRequest?
    @State private var repeatTargetChoice: RepeatTargetChoice?
    @State private var repeatEndingToRemove: RoadmapObject?
    @State private var isExporting = false
    @State private var activeEditorOperationMessage: String?
    @State private var activeEditorOperationID = UUID()
    @State private var didRecordFirstCanvasAppear = false
    @State private var selectedMeasureID: UUID?
    @State private var selectedNoteSelection: LeadSheetNoteSelection?
    @State private var selectedChordID: UUID?
    @State private var selectedCommittedBarlineMeasureID: UUID?
    @State private var selectedCueTextID: UUID?
    @State private var selectedRoadmapMarkerID: UUID?
    @State private var selectedEndingSpanID: UUID?
    @State private var isNoteEditMenuPresented = false
    @State private var noteEditMenuStage: NoteEditMenuStage = .actions
    @State private var noteEditErrorMessage = ""
    @State private var showingNoteEditError = false
    @State private var pendingChordInkConfirmation: PendingChordInkConfirmation?
    @State private var pendingChordInkBatchConfirmation: PendingChordInkBatchConfirmation?
    @State private var pendingChordCorrection: PendingChordCorrection?
    @State private var showingPersonalHandwriting = false
    @State private var personalHandwritingStartsWithEvaluation = false
    @State private var personalLearningSessionID = UUID()
    @AppStorage("iChartOfferedPersonalHandwritingV1", store: IChartStorageNamespace.defaults) private var offeredPersonalHandwriting = false
    @AppStorage(IChartAppAppearance.preferenceKey, store: IChartStorageNamespace.defaults) private var appAppearanceValue = IChartAppAppearance.light.rawValue
    @State private var chordPreviewState = ChordPreviewState()
    @State private var chordDraftRenderCoordinator = ChordInkDraftRenderCoordinator()
    @State private var pendingAutomaticChordRenderWorkItem: DispatchWorkItem?
    @State private var automaticChordRenderRequestID: UUID?
    @State private var automaticChordActivity: ChordInkAutomaticActivity?
    @State private var automaticChordFeedback = ChordInkAutomaticRenderFeedback()
    @State private var automaticChordFeedbackNow = Date()
    @State private var automaticChordFeedbackWorkItem: DispatchWorkItem?
    @State private var automaticChordFeedbackClockID: UUID?
    @State private var automaticReviewFocusedDraftID: UUID?
    @State private var isReplayingAutomaticChordCensus = false
    @State private var chordReviewEditCache = ChordInkReviewEditCache()
    @State private var chordDraftRenderInvalidationRequestID: UUID?
    @State private var pendingChordRenderTimingEvidence: [UUID: PendingChordRenderTimingEvidence] = [:]
    @State private var chordInkUserCorrectionMemory: ChordInkUserCorrectionMemory
    @State private var chordInkAutomaticRewriteFailures = ChordInkAutomaticRewriteFailureTracker()
    @State private var chordRenderStatus: String?
    @State private var chordRenderStatusSourceData: Data?
    @State private var pendingManualChordRender: PendingManualChordRender?
    @State private var pendingChordDraftClearChartID: UUID?
    @State private var pendingChordDraftEndingReview: PendingChordDraftEndingReview?
    @State private var draftEndingBlockerFocus: ChordDraftEndingBlockerFocus?
    @State private var resumeRenderAfterEndingReview = false
    @State private var pendingTimeSignaturePlacement: PendingTimeSignaturePlacement?
    @State private var pendingRepeatStart: PendingRepeatStart?
    @State private var isQuickActionsOpen = true
    @State private var pendingDeleteStartMeasureID: UUID?
    @State private var pendingSingleMeasureDeletion: MeasureDeletionRequest?
    @State private var pendingEndingStartMeasureID: UUID?
    @State private var pendingEndingType: RoadmapType?
    @State private var pendingMeasureStackInsertion: PendingMeasureStackInsertion?
    @State private var cueTextPlacement: EditorCueTextPlacementPreview?
    @State private var cueTextEntryRequest: EditorCueTextEntryRequest?
    @State private var cueTextDraft = ""
    @State private var cueTextDraftScale = CueText.defaultScale
    @State private var cueTextDraftFormatting: CueTextFormatting?
    @State private var showingToolGuide = false
    @State private var toolGuideResumeSnapshot: ToolGuideResumeSnapshot?
    @State private var canvasMode: EditorCanvasMode = .browse
    @State private var inkToolMode: EditorInkToolMode = .write
    @State private var freeInkArticulationCoordinator = FreeInkArticulationCoordinator()
    @State private var canUndoFreeInkArticulationDeletion = false
    @State private var freeInkArticulationMessage = ""
    @State private var showsFreeInkArticulationMessage = false
    @State private var isRetryingChartSave = false
    @State private var editorGuidedTourStep: IChartEditorGuidedTourStep?
    @StateObject private var canvasGeometryCache = EditorCanvasGeometryCache()
    @State private var latestEditorContentSize = CGSize(width: 900, height: 1400)
    @State private var freeInkDocumentCanvasWidth: CGFloat?
    @State private var pendingChordDiagnosticReconciliationWorkItem: DispatchWorkItem?
    @State private var latestRhythmPreview: LeadSheetRhythmicNotationPreviewState?
    @State private var rhythmPreviewConfirmationRequestID: UUID?
    @AppStorage("iChartPendingSimpleChartTour", store: IChartStorageNamespace.defaults) private var pendingSimpleChartTour = false
    @AppStorage(ChordInkWorkflowSettings.manualRenderWithPreviewKey, store: IChartStorageNamespace.defaults)
    private var manualRenderWithPreview = ChordInkWorkflowSettings.defaultManualRenderWithPreview
    private let exporter: any ChartExporting
    private let chordInkUserCorrectionMemoryStore: ChordInkUserCorrectionMemoryStore
    private let onExit: (() -> Void)?
    // Production uses the default reader. Hosted UI fixtures can freeze reads
    // at construction rather than toggling the live canvas during layout.
    private let recognizesChordInk: Bool
    private let chordInkRecognizer: (any ChordInkRecognizing)?

    private static func releaseSafeInitialCanvasMode(_ mode: EditorCanvasMode) -> EditorCanvasMode {
        guard mode != .rhythmicNotationEdit
                || RhythmRecognitionOverhaulGate.shipsDedicatedRhythmTool else {
            return .browse
        }

        return mode
    }

    init(
        chart: Binding<Chart>,
        exporter: any ChartExporting = PDFChartExporter.live(),
        chordInkUserCorrectionMemoryStore: ChordInkUserCorrectionMemoryStore = .live(),
        initialCanvasMode: EditorCanvasMode = .browse,
        recognizesChordInk: Bool = true,
        chordInkRecognizer: (any ChordInkRecognizing)? = nil,
        onExit: (() -> Void)? = nil
    ) {
        self._chart = chart
        self.exporter = exporter
        self.chordInkUserCorrectionMemoryStore = chordInkUserCorrectionMemoryStore
        self.onExit = onExit
        self.recognizesChordInk = recognizesChordInk
        self.chordInkRecognizer = chordInkRecognizer
        _canvasMode = State(initialValue: Self.releaseSafeInitialCanvasMode(initialCanvasMode))
        _freeInkDocumentCanvasWidth = State(initialValue:
            LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: chart.wrappedValue)
                ?? LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth)
        _chordInkUserCorrectionMemory = State(initialValue:
            HandwritingPersonalizationProductPolicy.isAvailable
                ? ((try? chordInkUserCorrectionMemoryStore.load()) ?? ChordInkUserCorrectionMemory())
                : ChordInkUserCorrectionMemory()
        )
    }

    var body: some View {
        editorContent
            .alert("Free Ink", isPresented: $showsFreeInkArticulationMessage) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(freeInkArticulationMessage)
            }
            .confirmationDialog(
                "Clear draft ink?",
                isPresented: isChordDraftClearPresented,
                titleVisibility: .visible,
                presenting: pendingChordDraftClearChartID
            ) { requestedChartID in
                Button("Clear Draft Ink", role: .destructive) {
                    pendingChordDraftClearChartID = nil
                    guard requestedChartID == chart.id else { return }
                    handleDiscardChordDrafts()
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This removes all unrendered writing in Write & Render. Rendered notation and Free Ink stay unchanged.")
            }
            .onChange(of: chart.id) { _, _ in
                cancelAutomaticChordRendering()
                resetAutomaticChordFeedback()
                chordReviewEditCache.removeAll()
                pendingManualChordRender = nil
                chordRenderStatus = nil
                chordDraftRenderCoordinator.lastInputAt = nil
                chordDraftRenderCoordinator.renderSessionReadyAt = nil
                freeInkDocumentCanvasWidth = LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: chart)
                    ?? LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth
                pendingChordDraftClearChartID = nil
                pendingChordDraftEndingReview = nil
                draftEndingBlockerFocus = nil
                resumeRenderAfterEndingReview = false
                selectedEndingSpanID = nil
                repeatTargetChoice = nil
                repeatEndingToRemove = nil
                pendingSingleMeasureDeletion = nil
                cueTextEntryRequest = nil
                cueTextPlacement = nil
                cueTextDraft = ""
            }
    }

    private var editorContent: some View {
        VStack(spacing: 0) {
            editorNavigationChrome

            if let editorGuidedTourStep,
               editorGuidedTourStep != .setup {
                IChartEditorGuidedTourRail(
                    step: editorGuidedTourStep,
                    onNext: advanceEditorGuidedTourManually,
                    onFinish: finishEditorGuidedTour
                )
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.regularMaterial)
                .overlay(alignment: .bottom) {
                    Divider()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            GeometryReader { proxy in
                editorSurface(availableSize: proxy.size)
            }
            .frame(maxWidth: IChartSimulatorPreviewLaunch.editorWidthLimit)
        }
        // Keep the paper viewport fixed under text entry. The inline cue
        // panel sits at the top so a docked keyboard leaves it reachable.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .allowsHitTesting(!showingCueTextEntry)
        .background(
            LinearGradient(
                colors: [
                    appAppearance.isDark ? Color(red: 0.06, green: 0.08, blue: 0.11) : Color(red: 0.95, green: 0.94, blue: 0.91),
                    appAppearance.isDark ? Color(red: 0.09, green: 0.12, blue: 0.15) : Color(red: 0.90, green: 0.93, blue: 0.96)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay {
            if let activeEditorOperationMessage {
                IChartEditorOperationOverlay(message: activeEditorOperationMessage)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .overlay {
            if let request = cueTextEntryRequest {
                CueTextEntryPanelView(
                    text: $cueTextDraft,
                    scale: $cueTextDraftScale,
                    formatting: $cueTextDraftFormatting,
                    chart: chart,
                    position: request.placement.position ?? .below,
                    emphasis: request.cueTextID.flatMap { chart.cueText(id: $0)?.emphasis } ?? .normal,
                    actionTitle: request.cueTextID == nil ? "Add" : "Apply",
                    destination: request.destinationDescription(in: chart),
                    highlightsAction: editorGuidedTourStep == .addCue,
                    onAdd: handleCueTextEntryAccepted,
                    onCancel: clearPendingCueTextEntry
                )
                .id(request.id)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: activeEditorOperationMessage)
        .animation(.easeOut(duration: 0.16), value: showingCueTextEntry)
        .navigationTitle(chart.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(appAppearance.colorScheme)
        .environment(\.colorScheme, appAppearance.colorScheme)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .upgrade(let feature):
                UpgradeSheetView(feature: feature)
                    .environmentObject(store)
            case .export(let exportedPDF):
                PDFExportPreviewView(exportedPDF: exportedPDF,
                    usesEditorPictographs: true,
                    pdfItemID: pdfLibraryStore.itemID(forExportedURL: exportedPDF.url))
            }
        }
        .sheet(isPresented: $showingSetupSheet) {
            ChartSetupSheetView(
                chart: $chart,
                isCreateActionHighlighted: editorGuidedTourStep == .setup,
                showsCreateTourBanner: editorGuidedTourStep == .setup,
                onSkipTour: finishEditorGuidedTour,
                onOperationStarted: showEditorOperation,
                onOperationFinished: clearEditorOperation
            )
        }
        .sheet(isPresented: $showingHeaderSheet) {
            ChartHeaderSheetView(chart: $chart)
        }
        .sheet(isPresented: $showingTypographySheet) {
            ChartTypographySheetView(chart: $chart,
                premiumFontAccess: { store.entitlements.canUsePremiumFonts })
        }
        .sheet(isPresented: $showingNotationReadabilitySheet) {
            ChartAppearanceSheetView(chart: $chart, panel: .engraving,
                premiumFontAccess: { store.entitlements.canUsePremiumFonts })
        }
        .sheet(item: $endingEditorRequest, onDismiss: handleEndingEditorDismissed) { request in
            EndingEditorSheet(
                chart: $chart,
                request: request,
                onApplied: { endingID in
                    selectedMeasureID = chart.roadmapObject(id: endingID)?.startMeasureID
                    selectedEndingSpanID = endingID
                },
                onDeleted: {
                    selectedMeasureID = chart.measure(id: request.startMeasureID)?.id
                    selectedEndingSpanID = nil
                }
            )
        }
        .sheet(item: $pendingChordDraftEndingReview, onDismiss: handleChordDraftEndingReviewDismissed) { request in
            ChordDraftEndingReviewSheet(
                request: request,
                continuesRendering: request.continuesRendering || !manualRenderWithPreview,
                onApply: { label, endStyle, measureRange in
                    handleChordDraftEndingReviewed(request, label: label, endStyle: endStyle, measureRange: measureRange)
                },
                onBackToWriting: { blocker in
                    draftEndingBlockerFocus = blocker.map {
                        ChordDraftEndingBlockerFocus(chartID: request.chartID,
                            sourceDrawingData: request.sourceDrawingData, barline: $0)
                    }
                    resumeRenderAfterEndingReview = false
                    pendingChordDraftEndingReview = nil
                }
            )
            .id(request.id)
        }
        .sheet(isPresented: $showingPersonalHandwriting) {
            if HandwritingPersonalizationProductPolicy.isAvailable {
                PersonalHandwritingView(chartID: chart.id, layoutStyle: chart.layoutStyle,
                                        hasChordInk: hasUnrenderedChordInkForEvaluation,
                                        startsWithEvaluation: personalHandwritingStartsWithEvaluation)
            }
        }
        .sheet(item: $pendingMeasureStackInsertion) { insertion in
            MeasureStackInsertionSheetView(
                highlightsAddAction: editorGuidedTourStep == .shapeForm,
                offersRepeatPlacement: insertion.closingRepeatID != nil,
                onAdd: { measureCount, placement in
                    handleMeasureStackInsertionAccepted(measureCount, placement: placement, insertion: insertion)
                },
                onCancel: {
                    pendingMeasureStackInsertion = nil
                }
            )
        }
        .sheet(item: $pendingChordInkConfirmation) { confirmation in
            ChordInkConfirmationSheetView(
                confirmation: confirmation,
                showsFixtureCaptureTools: Self.showsChordFixtureCaptureTools,
                highlightsForwardActions: editorGuidedTourStep == .renderChords,
                onAcceptCandidate: { candidateText in
                    handleChordInkCandidateAccepted(candidateText, confirmation: confirmation)
                },
                onCopyFixtureJSON: { candidateText in
                    #if DEBUG && targetEnvironment(simulator)
                    handleChordInkFixtureCopyRequested(candidateText, confirmation: confirmation)
                    #else
                    _ = candidateText
                    return .unavailable
                    #endif
                },
                onClearAndRewrite: {
                    handleChordInkRewriteRequested()
                },
                onBackToInk: handleBackToChordInk,
                onRewriteChord: nil,
                renderStatus: chordRenderStatus
            )
        }
        .sheet(item: $pendingChordInkBatchConfirmation, onDismiss: handleChordBatchReviewDismissed) { batch in
            let reviewChartID = chart.id
            ChordInkBatchConfirmationSheetView(
                batch: batch,
                highlightsForwardActions: editorGuidedTourStep == .renderChords,
                onAcceptAll: { candidateTextByID in
                    handleChordInkBatchAccepted(candidateTextByID, batch: batch)
                },
                onClearAndRewrite: {
                    handleChordInkRewriteRequested()
                },
                onBackToInk: handleBackToChordInk,
                onRewriteChord: batch.source == .draftPreview ? handleChordDraftRewriteRequested : nil,
                initialEditedTextsByID: chordReviewEditCache.initialEdits(for: batch, chartID: reviewChartID),
                initialFocusedConfirmationID: automaticReviewFocusedDraftID,
                onEditedTextsChanged: { edits in
                    guard chart.id == reviewChartID, pendingChordInkBatchConfirmation?.id == batch.id else { return }
                    chordReviewEditCache.storeEdits(edits, for: batch, chartID: reviewChartID)
                    cancelQueuedManualReviewIfEntriesChanged(edits, batch: batch)
                },
                renderError: $chordRenderStatus
            )
            .id(batch.id)
        }
        .sheet(item: $pendingChordCorrection) { correction in
            ChordCorrectionSheetView(
                correction: correction,
                canTeachHandwriting: HandwritingPersonalizationProductPolicy.isAvailable
                    && PersonalInkProfileStore.shared.snapshot().profile.isEnabled
                    && chart.chordEvent(id: correction.chordEventID)?.sourceInkData != nil,
                onAcceptCandidate: { candidateText, teachesHandwriting in
                    handleChordCorrectionAccepted(candidateText, correction: correction, teachesHandwriting: teachesHandwriting)
                },
                onCancel: {
                    pendingChordCorrection = nil
                    chordRenderStatus = nil
                },
                renderStatus: chordRenderStatus
            )
        }
        .sheet(item: $pendingTimeSignaturePlacement) { placement in
            TimeSignaturePlacementFlow(initialMeter: placement.meter,
                startsWithCustomEntry: placement.startsWithCustomEntry) { meter in
                TimeSignatureScopeSheetView(
                    meter: meter,
                    highlightsApplyActions: false,
                    onApplyCount: { applyTimeSignature(meter, placement: placement, scope: .fixedMeasureCount($0)) },
                    onApplyToEndOfPiece: { applyTimeSignature(meter, placement: placement, scope: .toEndOfPiece) },
                    onApplyToNextTimeSignature: { applyTimeSignature(meter, placement: placement, scope: .toNextTimeSignature) }
                )
            }
        }
        .alert("Export PDF", isPresented: $showingExportAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportAlertMessage)
        }
        .alert("Rhythm Edit", isPresented: $showingNoteEditError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(noteEditErrorMessage)
        }
        .onChange(of: selectedNoteSelection) { _, selection in
            if selection == nil {
                isNoteEditMenuPresented = false
                noteEditMenuStage = .actions
            } else if canvasMode == .noteEdit,
                      allowsUserFacingRhythmNoteEditing {
                noteEditMenuStage = .actions
                isNoteEditMenuPresented = true
            }
        }
        .onChange(of: canvasMode) { previousMode, mode in
            if previousMode == .chordEntry, mode != .chordEntry,
               chart.usesPaperMeasureLayout {
                _ = chart.finishPaperWritingRows()
            }
            if mode != .chordEntry { draftEndingBlockerFocus = nil }
            cancelAutomaticChordRendering()
            if previousMode != mode {
                resetAutomaticChordFeedback()
                pendingManualChordRender = nil
                chordRenderStatus = nil
            }
            if mode == .freeHand {
                retainFreeInkDocumentWidth()
            }
            guard mode != .rhythmicNotationEdit || isDedicatedRhythmToolAvailable else {
                latestRhythmPreview = nil
                rhythmPreviewConfirmationRequestID = nil
                canvasMode = .browse
                return
            }
            if mode != .noteEdit {
                isNoteEditMenuPresented = false
                noteEditMenuStage = .actions
            }
            if mode != .browse {
                clearSelectedCanvasObjectIDs()
            }
            if mode.allowsAnyInkEditing {
                inkToolMode = .write
            }
        }
        .onChange(of: chart) { previousChart, updatedChart in
            if previousChart.id != updatedChart.id {
                canUndoFreeInkArticulationDeletion = false
            }
            if let endingID = selectedEndingSpanID,
               previousChart.id != updatedChart.id || updatedChart.roadmapObject(id: endingID)?.type.isEnding != true {
                selectedEndingSpanID = nil
            }
            cancelAutomaticChordRendering()
            if previousChart.id == updatedChart.id {
                scheduleAutomaticChordRendering()
            }
            if freeInkDocumentCanvasWidth == nil {
                freeInkDocumentCanvasWidth = LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: updatedChart)
            }
            scheduleChordEntryDiagnosticReconciliation(for: updatedChart)
            advanceEditorGuidedTourAfterSetupIfNeeded(updatedChart)
            #if DEBUG && targetEnvironment(simulator)
            recordPendingChordRenderHandoff()
            #endif
        }
        .onReceive(store.$persistenceStatus) { _ in
            isRetryingChartSave = false
        }
        .onChange(of: inkToolMode) { _, _ in
            pendingManualChordRender = nil
            chordRenderStatus = nil
        }
        .onChange(of: chart.pageHandwrittenChordData) { _, data in
            if pendingManualChordRender == nil, chordRenderStatusSourceData != data {
                chordRenderStatus = nil
            }
            guard let queued = pendingManualChordRender,
                  let drawing = chordDraftRenderCoordinator.currentManualPreviewDrawing(),
                  !ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: queued.source, current: drawing)
            else { return }
            pendingManualChordRender?.sourceChanged = true
        }
        .onDisappear {
            pendingManualChordRender = nil
            cancelAutomaticChordRendering()
            resetAutomaticChordFeedback()
            chordDraftRenderCoordinator.lastInputAt = nil
            chordDraftRenderCoordinator.renderSessionReadyAt = nil
            pendingChordDiagnosticReconciliationWorkItem?.cancel()
            pendingChordDiagnosticReconciliationWorkItem = nil
        }
        .onChange(of: manualRenderWithPreview) { _, _ in
            cancelAutomaticChordRendering()
            resetAutomaticChordFeedback()
            // Invalidate the earlier workflow deadline. Automatic rendering
            // requires a fresh current-source census or new ink input.
            chordDraftRenderCoordinator.lastInputAt = nil
            chordDraftRenderCoordinator.renderSessionReadyAt = nil
        }
        .onChange(of: isPresentingEditorPanel) { _, isPresented in
            if isPresented {
                cancelAutomaticChordRendering()
                chordDraftRenderCoordinator.lastInputAt = nil
                chordDraftRenderCoordinator.renderSessionReadyAt = nil
            }
        }
        .task {
            startPendingSimpleChartTourIfNeeded()

            if chart.staffStyle != .fiveLine {
                chart.staffStyle = .fiveLine
                chart.updatedAt = .now
            }
            if !chart.hasCompletedInitialSetup {
                showingSetupSheet = true
            }
        }
    }

    private func startPendingSimpleChartTourIfNeeded() {
        guard pendingSimpleChartTour,
              chart.layoutStyle == .simpleChordSheet else {
            return
        }

        pendingSimpleChartTour = false
        if chart.hasCompletedInitialSetup {
            canvasMode = .browse
            editorGuidedTourStep = .writeChords
        } else {
            editorGuidedTourStep = .setup
        }
    }

    private func advanceEditorGuidedTourAfterSetupIfNeeded(_ updatedChart: Chart) {
        guard editorGuidedTourStep == .setup,
              updatedChart.hasCompletedInitialSetup else {
            return
        }

        canvasMode = .browse
        completeEditorGuidedTourStep(.setup)
    }

    private func advanceEditorGuidedTourManually() {
        guard let currentStep = editorGuidedTourStep else {
            return
        }

        switch currentStep {
        case .finish:
            finishEditorGuidedTour()
        case .review:
            activateSelectTool()
            completeEditorGuidedTourStep(currentStep)
        case .setup:
            break
        case .writeChords, .renderChords, .shapeForm, .addCue, .export:
            completeEditorGuidedTourStep(currentStep)
        }
    }

    private func completeEditorGuidedTourStep(_ completedStep: IChartEditorGuidedTourStep) {
        guard editorGuidedTourStep == completedStep else {
            return
        }

        guard let nextStep = completedStep.nextStep else {
            finishEditorGuidedTour()
            return
        }

        editorGuidedTourStep = nextStep
    }

    private func finishEditorGuidedTour() {
        pendingSimpleChartTour = false
        withAnimation(.easeInOut(duration: 0.18)) {
            editorGuidedTourStep = nil
        }
    }

    private func runEditorOperation(_ message: String, perform work: @escaping () -> Void) {
        let operationID = UUID()
        activeEditorOperationID = operationID
        activeEditorOperationMessage = message

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            work()
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard activeEditorOperationID == operationID else {
                return
            }

            activeEditorOperationMessage = nil
        }
    }

    private func showEditorOperation(_ message: String) {
        activeEditorOperationID = UUID()
        activeEditorOperationMessage = message
    }

    private func clearEditorOperation() {
        activeEditorOperationMessage = nil
    }

    private var editorNavigationChrome: some View {
        GeometryReader { geometry in
            let columnWidth = EditorCommandLayoutPolicy.navigationColumnWidth(
                for: geometry.size.width
            )

            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Button {
                        exitEditor()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.iChartTapFeedback)
                    .accessibilityLabel("Exit Chart")

                    if store.retryableSaveFailureMessage != nil {
                        chartSaveRetryButton
                    }
                }
                .frame(width: columnWidth, alignment: .leading)

                EditorToolActionMenu(menuIdentifier: "editor-document-settings-popover", onPresent: {
                    documentSettingsMenuPage = .root
                }) {
                    if documentSettingsMenuPage == .root && HandwritingPersonalizationProductPolicy.isAvailable {
                        personalHandwritingMenuButton
                        Divider()
                    }
                    if canvasMode.locksDocumentActions {
                        Text("Choose Done before changing other document settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                    }

                    Group {
                        pageToolMenuContent
                    }
                    .environment(\.editorToolMenuUsesReadableCommands, true)
                    .disabled(
                        !EditorCommandLayoutPolicy.canActivate(
                            .documentSettings,
                            chartIsReady: chart.hasCompletedInitialSetup,
                            from: canvasMode
                        )
                    )
                } label: {
                    HStack(spacing: 5) {
                        Text(chart.title)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .font(.headline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(width: columnWidth)
                    .frame(minHeight: EditorCommandLayoutPolicy.minimumTapTarget)
                    .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Document settings for \(chart.title)")
                .accessibilityIdentifier("editor-document-settings")

                Button {
                    activateSelectTool(clearsMeasureSelection: true)
                    handleExportTapped()
                } label: {
                    Group {
                        if isExporting {
                            ProgressView()
                                .progressViewStyle(.circular)
                        } else {
                            EditorPictographLabel(title: exportButtonTitle, systemImage: "square.and.arrow.up")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(minHeight: EditorCommandLayoutPolicy.minimumTapTarget)
                    .contentShape(Rectangle())
                }
                .disabled(isExporting || !chart.hasCompletedInitialSetup || !canvasMode.allowsTopBarExport)
                .accessibilityLabel(isExporting ? "Exporting PDF" : exportButtonTitle)
                .accessibilityHint(personalPDFExportContext.showsIChartCredit
                    ? "Includes a small Made with iChart credit on the first page."
                    : "")
                .tourActionHighlight(
                    isActive: editorGuidedTourStep == .export,
                    cornerRadius: 10,
                    tint: IChartTourStyle.orange
                )
                .frame(width: columnWidth, alignment: .trailing)
            }
        }
        .frame(height: EditorCommandLayoutPolicy.minimumTapTarget)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var chartSaveRetryButton: some View {
        Button {
            guard store.retryableSaveFailureMessage != nil, !isRetryingChartSave else { return }
            isRetryingChartSave = true
            store.retrySavingCurrentSnapshot()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label("Chart not saved", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                if isRetryingChartSave {
                    ProgressView().controlSize(.small)
                } else {
                    EditorPictographLabel(title: "Retry Save", systemImage: "arrow.clockwise")
                        .foregroundStyle(Color.accentColor)
                }
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(minHeight: EditorCommandLayoutPolicy.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.iChartTapFeedback)
        .disabled(isRetryingChartSave)
        .accessibilityLabel(isRetryingChartSave ? "Saving chart" : "Retry Save")
        .accessibilityValue("Chart not saved")
        .accessibilityHint("Save your latest edits before closing the chart.")
        .accessibilityIdentifier("editor-retry-chart-save")
    }

    @ViewBuilder
    private func editorSurface(availableSize: CGSize) -> some View {
        let horizontalPadding = editorHorizontalPadding(for: availableSize.width)
        let verticalPadding = editorVerticalPadding(for: availableSize.height)
        let contentSize = CGSize(
            width: max(1, availableSize.width - horizontalPadding * 2),
            height: max(1, availableSize.height - verticalPadding * 2)
        )
        let logicalContentSize = CGSize(
            width: LeadSheetFreeInkDocumentLayoutPolicy.resolvedCanvasWidth(
                retainedWidth: freeInkDocumentCanvasWidth,
                chart: chart,
                viewportWidth: contentSize.width
            ),
            height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight
        )
        let documentSize = CGSize(width: logicalContentSize.width,
            height: canvasHeight(for: logicalContentSize))

        let hasQuickActions = chart.hasCompletedInitialSetup
        let showsQuickActionsInLeftMargin = hasQuickActions && isQuickActionsOpen && contentSize.width >= 600
        let quickActionsWidth: CGFloat = 120
        let canvasSpacing: CGFloat = 8
        let canvasLeadingInset = showsQuickActionsInLeftMargin ? quickActionsWidth + canvasSpacing : 0

        VStack(spacing: 0) {
            editorToolChrome(minWidth: contentSize.width, canvasLeadingInset: canvasLeadingInset)
                .padding(.horizontal, horizontalPadding)
                .padding(.top, 10)
                .padding(.bottom, 12)

            if hasQuickActions && !showsQuickActionsInLeftMargin {
                VStack(alignment: .leading, spacing: 5) {
                    quickActionsHeader
                    if isQuickActionsOpen {
                        measureLayoutActions(pageSize: documentSize, inLeftMargin: false)
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.bottom, 8)
            }

            HStack(alignment: .top, spacing: canvasSpacing) {
                if showsQuickActionsInLeftMargin {
                    VStack(alignment: .leading, spacing: 5) {
                        quickActionsHeader
                        measureLayoutActions(pageSize: documentSize, inLeftMargin: true)
                    }
                    .frame(width: quickActionsWidth)
                }

                canvasView(documentSize: documentSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.bottom, verticalPadding)
        }
        .onAppear {
            latestEditorContentSize = documentSize
            if canvasMode == .freeHand {
                retainFreeInkDocumentWidth(logicalContentSize.width)
            }
        }
        .onChange(of: documentSize) { _, newContentSize in
            latestEditorContentSize = newContentSize
        }
    }

    @ViewBuilder
    private var quickActionsHeader: some View {
        if isQuickActionsOpen {
            let tapTarget = EditorCommandLayoutPolicy.minimumTapTarget
            ViewThatFits(in: .horizontal) {
                quickActionsTitle
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, tapTarget)
                    .frame(maxWidth: .infinity, minHeight: tapTarget)
                    .overlay(alignment: .trailing) {
                        quickActionsToggle
                    }

                VStack(spacing: 0) {
                    quickActionsToggle.frame(maxWidth: .infinity, alignment: .trailing)
                    quickActionsTitle.frame(maxWidth: .infinity)
                }
            }
        } else {
            HStack(spacing: 0) {
                quickActionsToggle
                quickActionsTitle
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var quickActionsTitle: some View {
        Text("Quick Actions")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(IChartInterfaceStyle.actionText)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("editor-quick-actions-title")
    }

    private var quickActionsToggle: some View {
        let tapTarget = EditorCommandLayoutPolicy.minimumTapTarget
        return IChartTapFeedbackButton {
            isQuickActionsOpen.toggle()
        } label: {
            Image(systemName: isQuickActionsOpen ? "chevron.left" : "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: tapTarget, height: tapTarget)
        }
        .accessibilityLabel(isQuickActionsOpen ? "Collapse Quick Actions" : "Open Quick Actions")
        .accessibilityValue(isQuickActionsOpen ? "Open" : "Hidden")
        .accessibilityHint(isQuickActionsOpen
            ? "Hide Quick Actions and give the chart more room."
            : "Show Quick Actions.")
        .accessibilityIdentifier("editor-quick-actions-toggle")
    }

    private func retainFreeInkDocumentWidth(_ width: CGFloat? = nil) {
        guard freeInkDocumentCanvasWidth == nil else { return }
        freeInkDocumentCanvasWidth = LeadSheetFreeInkDocumentLayoutPolicy.canvasWidthToRetain(
            for: chart,
            viewportWidth: width ?? latestEditorContentSize.width
        )
    }

    private func editorToolChrome(minWidth: CGFloat, canvasLeadingInset: CGFloat) -> some View {
        VStack(alignment: .center, spacing: 8) {
            toolStrip(minWidth: minWidth)
                .frame(maxWidth: .infinity, alignment: .center)

            if chart.hasCompletedInitialSetup {
                EditorToolGuidanceView(
                    guidance: activeToolGuidance,
                    reservedGuidance: canvasMode == .chordEntry ? defaultToolGuidance : nil,
                    statusMessage: canvasMode == .chordEntry ? chordRenderStatus : nil,
                    onGuidePresentationChanged: handleToolGuidePresentationChanged
                )
                .frame(maxWidth: minWidth, alignment: .center)
            }

            Group {
                if showsActiveToolControls {
                    activeToolControls(minWidth: minWidth, canvasLeadingInset: canvasLeadingInset)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.16), value: canvasMode)
            .animation(.easeOut(duration: 0.16), value: selectedRoadmapMarkerID)

            if showsSelectedRenderedEditActions {
                selectedRenderedEditActionTray(minWidth: minWidth)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.16), value: selectedChordID)
        .animation(.easeOut(duration: 0.16), value: selectedCommittedBarlineMeasureID)
        .animation(.easeOut(duration: 0.16), value: selectedMeasureID)
        .animation(.easeOut(duration: 0.16), value: selectedCueTextID)
        .animation(.easeOut(duration: 0.16), value: selectedRoadmapMarkerID)
        .animation(.easeOut(duration: 0.16), value: selectedEndingSpanID)
    }

    private var showsActiveToolControls: Bool {
        canvasMode.showsActiveToolControls
    }

    private var showsSelectedRenderedEditActions: Bool {
        canvasMode == .browse && (canUndoFreeInkArticulationDeletion || hasSelectedRenderedObject)
    }

    private var hasSelectedRenderedObject: Bool {
        selectedChord != nil
            || selectedCommittedBarlineMeasureID != nil
            || selectedCueText != nil
            || selectedRoadmapMarker != nil
            || selectedEndingSpan != nil
    }

    private var isEditorGuidedTourDoneActionHighlighted: Bool {
        editorGuidedTourStep == .review
    }

    private var isChordTourSectionActive: Bool {
        switch editorGuidedTourStep {
        case .writeChords, .renderChords:
            true
        default:
            false
        }
    }

    private var isMeasureTourSectionActive: Bool {
        editorGuidedTourStep == .shapeForm
    }

    private var isTextTourSectionActive: Bool {
        editorGuidedTourStep == .addCue
    }

    private var isDedicatedRhythmToolAvailable: Bool {
        RhythmRecognitionOverhaulGate.shipsDedicatedRhythmTool
            && chart.layoutStyle.profile.allowsRhythmicNotationInk
    }

    private var personalHandwritingMenuButton: some View {
        let captureActive = HandwritingPersonalizationProductPolicy.isAvailable
            && PersonalInkEvaluationStore.shared.context(chartID: chart.id) != nil
        return EditorToolMenuRow(captureActive ? "Saved Chart Test" : "My Handwriting",
            systemImage: "hand.draw", identifier: "personal.open") {
            guard HandwritingPersonalizationProductPolicy.isAvailable else { return }
            personalHandwritingStartsWithEvaluation = captureActive
            showingPersonalHandwriting = true
            offeredPersonalHandwriting = true
        }
        .disabled(!HandwritingPersonalizationProductPolicy.isAvailable
            || (canvasMode.locksDocumentActions && !captureActive))
    }

    private func documentSettingsNavigationRow(
        _ title: String, systemImage: String, page: DocumentSettingsMenuPage, identifier: String
    ) -> some View {
        let pictograph: EditorActionPictograph
        switch page {
        case .header: pictograph = .header
        case .key, .chartKey, .measureKey: pictograph = .keySignature
        case .instrument: pictograph = .systemSymbol("pianokeys")
        case .transpose: pictograph = .transpose
        case .style: pictograph = .appearance
        case .engraving: pictograph = .engraving
        case .spacing: pictograph = .staffSpacing
        case .root: pictograph = .systemSymbol(systemImage)
        }
        let valueText: String?
        switch page {
        case .key: valueText = chart.displayedDocumentKey.compactDisplayText
        case .instrument: valueText = chart.defaultTranspositionView.displayText
        default: valueText = nil
        }
        return EditorToolMenuRow(title, systemImage: systemImage, pictograph: pictograph, valueText: valueText,
            identifier: identifier, dismissesMenu: false, showsDisclosureIndicator: true) {
            documentSettingsMenuPage = page
        }
    }

    @ViewBuilder
    private var pageToolMenuContent: some View {
        if documentSettingsMenuPage != .root {
            EditorToolMenuRow("Back", systemImage: "chevron.left", identifier: "document-settings-back",
                dismissesMenu: false) {
                documentSettingsMenuPage = documentSettingsMenuPage.parent
            }
            EditorToolMenuHeading(documentSettingsMenuPage.title)
        }

        switch documentSettingsMenuPage {
        case .root:
            EditorToolMenuHeading("Chart Details")
            if !chart.hasCompletedInitialSetup {
                EditorToolMenuRow("Setup", systemImage: "doc.text", identifier: "document-settings-setup") {
                    activateSelectTool(clearsMeasureSelection: true)
                    showingSetupSheet = true
                }
            }
            EditorToolMenuRow("Add Page", systemImage: "doc.badge.plus", identifier: "document-settings-add-page",
                action: handleAddPageTapped)
                .disabled(!chart.hasCompletedInitialSetup || canvasMode.locksDocumentActions)
            documentSettingsNavigationRow("Header (\(chart.headerInputMode.displayText))",
                systemImage: "character.cursor.ibeam", page: .header, identifier: "document-settings-header")

            EditorToolMenuHeading("Key & Transposition")
            documentSettingsNavigationRow("Key (\(chart.displayedDocumentKey.compactDisplayText))",
                systemImage: "key", page: .key, identifier: "document-settings-key")
            documentSettingsNavigationRow("Instrument (\(chart.defaultTranspositionView.displayText))",
                systemImage: "music.note", page: .instrument, identifier: "document-settings-instrument")
            documentSettingsNavigationRow("Transpose", systemImage: "arrow.up.arrow.down",
                page: .transpose, identifier: "document-settings-transpose")

            EditorToolMenuHeading("Appearance & Layout")
            documentSettingsNavigationRow("Style", systemImage: "paintpalette", page: .style,
                identifier: "document-settings-style")
            EditorToolMenuRow("Fonts", systemImage: "textformat", identifier: "document-settings-fonts") {
                activateSelectTool(clearsMeasureSelection: true)
                showingTypographySheet = true
            }
            documentSettingsNavigationRow("Engraving", systemImage: "slider.horizontal.3", page: .engraving,
                identifier: "document-settings-engraving")
            documentSettingsNavigationRow("System Spacing", systemImage: "arrow.up.and.down", page: .spacing,
                identifier: "document-settings-spacing")

        case .header:
            documentSettingsMenuNote("Choose Typed for the title, credit and style note, or Handwritten to write in the page header. Switching keeps both versions; Clear Handwritten Header removes the handwriting.")
            EditorToolMenuRow("Typed", isSelected: chart.headerInputMode == .typed,
                identifier: "document-settings-header-typed") {
                activateSelectTool(clearsMeasureSelection: true)
                chart.setHeaderInputMode(.typed)
                showingHeaderSheet = true
            }
            EditorToolMenuRow("Handwritten", isSelected: chart.headerInputMode == .handwritten,
                identifier: "document-settings-header-handwritten", action: activateHeaderWritingTool)
            if chart.pageHandwrittenHeaderData != nil {
                EditorToolMenuRow("Clear Handwritten Header", systemImage: "trash", role: .destructive,
                    identifier: "document-settings-header-clear") {
                    activateSelectTool(clearsMeasureSelection: true)
                    chart.setPageHandwrittenHeaderDrawing(nil)
                }
            }

        case .key:
            documentSettingsMenuNote("Chart Key changes the key and chord pitches. For a change partway through the chart, first select its starting measure in Select, then choose Key Change at Selected Measure. Spellings follow the active key and harmony.")
            documentSettingsNavigationRow("Chart Key", systemImage: "key", page: .chartKey,
                identifier: "document-settings-chart-key")
            documentSettingsNavigationRow("Key Change at Selected Measure", systemImage: "arrow.triangle.branch",
                page: .measureKey, identifier: "document-settings-measure-key")
                .disabled(resolvedMeasureActionTargetID() == nil)
            if let targetMeasureID = resolvedMeasureActionTargetID(),
               chart.keyChange(atStartOf: targetMeasureID) != nil {
                EditorToolMenuRow("Remove Selected Key Change", systemImage: "trash", role: .destructive,
                    identifier: "document-settings-remove-key-change", action: handleRemoveKeyChangeAtSelectedMeasure)
            }

        case .chartKey:
            keySelectionMenuItems(selectedKey: chart.displayedDocumentKey) { key in
                activateSelectTool(clearsMeasureSelection: true)
                chart.setDisplayedDocumentKey(key)
            }

        case .measureKey:
            documentSettingsMenuNote("Starts at the selected measure and runs to the next key change or chart end. A new row starts here. On the first measure, this changes Chart Key.")
            keySelectionMenuItems(selectedKey: selectedMeasureDisplayedEffectiveKey, action: handleKeyChangeSelection)

        case .instrument:
            documentSettingsMenuNote("Choose the instrument view for displayed pitches.")
            ForEach(TranspositionView.instrumentOptions) { view in
                EditorToolMenuRow("\(view.displayText) (\(view.intervalDisplayText))",
                    preservesValue: true, isSelected: chart.defaultTranspositionView == view && chart.chordTranspositionSemitones == 0,
                    identifier: "document-settings-instrument-\(view.rawValue)") {
                    activateSelectTool(clearsMeasureSelection: true)
                    chart.setInstrumentTranspositionView(view)
                }
            }

        case .transpose:
            documentSettingsMenuNote("The arrow actions move chord pitches by one half step. Applying another interval adds another shift.")
            EditorToolMenuRow("Up Half Step", systemImage: "arrow.up", identifier: "document-settings-transpose-up") {
                activateSelectTool(clearsMeasureSelection: true)
                chart.transposeChordsByHalfSteps(1)
            }
            EditorToolMenuRow("Down Half Step", systemImage: "arrow.down", identifier: "document-settings-transpose-down") {
                activateSelectTool(clearsMeasureSelection: true)
                chart.transposeChordsByHalfSteps(-1)
            }
            EditorToolMenuRow("Reset Display Offset", systemImage: "arrow.uturn.backward",
                identifier: "document-settings-transpose-reset") {
                activateSelectTool(clearsMeasureSelection: true)
                chart.setChordTranspositionSemitones(0)
            }
            .accessibilityHint("Clear the display offset without undoing earlier changes to chord pitches")
            Divider()
            ForEach(Array(0...11), id: \.self) { semitones in
                EditorToolMenuRow(chordTranspositionOptionTitle(semitones), preservesValue: true,
                    identifier: "document-settings-transpose-\(semitones)") {
                    activateSelectTool(clearsMeasureSelection: true)
                    chart.setChordTranspositionSemitones(semitones)
                }
            }

        case .style:
            documentSettingsMenuNote("Change this chart's page style. The musical layout stays the same. Export again to save a PDF with the new appearance.")
            ForEach(StylePreset.sheetPresets(for: chart.layoutStyle), id: \.self) { preset in
                EditorToolMenuRow(preset.sheetDisplayText(for: chart.layoutStyle), preservesValue: true, isSelected: chart.stylePreset == preset,
                    identifier: "document-settings-style-\(preset.rawValue)") {
                    activateSelectTool(clearsMeasureSelection: true)
                    runEditorOperation("Updating page style...") { chart.setStylePreset(preset) }
                }
            }

        case .engraving:
            documentSettingsMenuNote("Choose notation spacing and stroke weight. Notation Readability adjusts repeat signs and other notation. Changes apply to this chart and future PDF exports.")
            ForEach(EngravingPreset.allCases, id: \.self) { preset in
                EditorToolMenuRow(preset.displayText, preservesValue: true, isSelected: chart.engravingPreset == preset,
                    identifier: "document-settings-engraving-\(preset.rawValue)") {
                    activateSelectTool(clearsMeasureSelection: true)
                    runEditorOperation("Updating engraving...") { chart.setEngravingPreset(preset) }
                }
            }
            Divider()
            EditorToolMenuRow("Notation Readability…", systemImage: "repeat",
                identifier: "document-settings-readability") {
                activateSelectTool(clearsMeasureSelection: true)
                showingNotationReadabilitySheet = true
            }

        case .spacing:
            documentSettingsMenuNote("Change the gap between systems. Staff and text sizes stay the same; moving text or marks does not change this spacing.")
            ForEach(StaffSystemDensity.allCases, id: \.self) { density in
                EditorToolMenuRow(density.displayText, preservesValue: true, isSelected: chart.staffSystemDensity == density,
                    identifier: "document-settings-spacing-\(density.rawValue)") {
                    activateSelectTool(clearsMeasureSelection: true)
                    runEditorOperation("Updating system spacing...") { chart.setStaffSystemDensity(density) }
                }
            }
        }
    }

    private func documentSettingsMenuNote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func keySelectionMenuItems(
        selectedKey: DocumentKey,
        action: @escaping (DocumentKey) -> Void
    ) -> some View {
        EditorToolMenuHeading("Major")
        ForEach(DocumentKey.standardMajorKeys) { key in
            EditorToolMenuRow(key.titleDisplayText, preservesValue: true, isSelected: selectedKey == key,
                identifier: "document-settings-key-\(key.id)") { action(key) }
        }
        EditorToolMenuHeading("Minor")
        ForEach(DocumentKey.standardMinorKeys) { key in
            EditorToolMenuRow(key.titleDisplayText, preservesValue: true, isSelected: selectedKey == key,
                identifier: "document-settings-key-\(key.id)") { action(key) }
        }
    }

    private var selectedMeasureDisplayedEffectiveKey: DocumentKey {
        resolvedMeasureActionTargetID()
            .map { chart.displayedEffectiveKey(forMeasureID: $0) }
            ?? chart.displayedDocumentKey
    }

    private func toolStrip(minWidth: CGFloat) -> some View {
        HStack(spacing: 4) {
            ForEach(EditorCommandLayoutPolicy.primaryDestinations) { destination in
                primaryToolControl(for: destination, usesCompactLabel: minWidth < 500)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(4)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
        .frame(width: minWidth, alignment: .center)
    }

    @ViewBuilder
    private func primaryToolControl(
        for destination: EditorCommandDestination,
        usesCompactLabel: Bool
    ) -> some View {
        switch destination {
        case .select:
            IChartTapFeedbackButton(cornerRadius: 12, isRaised: true) {
                handleActiveToolDoneTapped()
            } label: {
                EditorMenuTabLabel(
                    title: "Select",
                    systemImage: "cursorarrow",
                    isSelected: canvasMode == .browse,
                    usesCompactLabel: usesCompactLabel
                )
            }
            .accessibilityHint(
                EditorCanvasMode.browse.toolGuidance(
                    layoutStyle: chart.layoutStyle,
                    manualRenderWithPreview: manualRenderWithPreview,
                    hasFreeInkArticulations: !chart.freeInkArticulations.isEmpty
                ).accessibilitySummary
            )

        case .chords:
            IChartTapFeedbackButton(cornerRadius: 12, isRaised: true) {
                handleChordTabTapped()
            } label: {
                EditorMenuTabLabel(
                    title: EditorCanvasMode.chordEntry.activeToolTitle,
                    systemImage: "pencil",
                    isSelected: canvasMode == .chordEntry,
                    selectedColor: EditorToolAccent.semanticRead,
                    isTourHighlighted: isChordTourSectionActive,
                    usesCompactLabel: usesCompactLabel
                )
            }
            .disabled(
                !EditorCommandLayoutPolicy.canActivate(
                    .chords,
                    chartIsReady: chart.hasCompletedInitialSetup,
                    from: canvasMode
                )
            )
            .accessibilityHint("Write with Apple Pencil in the highlighted lanes to render chart notation")

        case .ink:
            IChartTapFeedbackButton(cornerRadius: 12, isRaised: true) {
                selectedMeasureID = nil
                selectedNoteSelection = nil
                pendingTimeSignaturePlacement = nil
                toggleFreeHandMode()
            } label: {
                EditorMenuTabLabel(
                    title: EditorCanvasMode.freeHand.activeToolTitle,
                    systemImage: canvasMode.freeHandTabSymbol,
                    isSelected: canvasMode == .freeHand,
                    selectedColor: EditorToolAccent.persistentInk,
                    usesCompactLabel: usesCompactLabel
                )
            }
            .disabled(
                !EditorCommandLayoutPolicy.canActivate(
                    .ink,
                    chartIsReady: chart.hasCompletedInitialSetup,
                    from: canvasMode
                )
            )
            .accessibilityLabel(EditorCanvasMode.freeHand.activeToolTitle)
            .accessibilityHint(
                EditorCanvasMode.freeHand.toolGuidance(
                    layoutStyle: chart.layoutStyle,
                    manualRenderWithPreview: manualRenderWithPreview
                ).accessibilitySummary
            )

        case .measures:
            IChartTapFeedbackButton(cornerRadius: 12, isRaised: true) {
                handleMeasureEditRequested()
            } label: {
                EditorMenuTabLabel(
                    title: "Measures",
                    systemImage: "rectangle.split.3x1",
                    isSelected: canvasMode == .measureEdit || isMeasureDeleteContinuationActive,
                    isTourHighlighted: isMeasureTourSectionActive,
                    usesCompactLabel: usesCompactLabel
                )
            }
            .disabled(
                !EditorCommandLayoutPolicy.canActivate(
                    .measures,
                    chartIsReady: chart.hasCompletedInitialSetup,
                    from: canvasMode
                )
            )

        case .repeats:
            IChartTapFeedbackButton(cornerRadius: 12, isRaised: true, action: handleRepeatToolTapped) {
                EditorMenuTabLabel(
                    title: "Repeats",
                    systemImage: "repeat",
                    isSelected: canvasMode == .repeatEdit,
                    usesCompactLabel: usesCompactLabel
                )
            }
            .disabled(!chart.hasCompletedInitialSetup)
            .accessibilityHint("Repeat measures and add endings.")

        case .documentSettings, .timeSignature, .rhythm, .text, .formMarkers:
            EmptyView()
        }
    }

    @ViewBuilder
    private func activeToolControls(minWidth: CGFloat, canvasLeadingInset: CGFloat) -> some View {
        if canvasMode == .chordEntry, !manualRenderWithPreview {
            automaticChordToolControls(minWidth: minWidth)
        } else if canvasMode == .chordEntry {
            manualChordToolControls(minWidth: minWidth)
        } else if canvasMode == .repeatEdit {
            repeatToolControls
                .frame(maxWidth: minWidth)
        } else if canvasMode == .measureEdit {
            measureToolControls
                .frame(maxWidth: minWidth)
        } else if canvasMode == .formMarkerEdit {
            FormMarkerToolControls(isEnabled: sidebarMeasureTargetID != nil) { type in
                guard canvasMode == .formMarkerEdit, let measureID = sidebarMeasureTargetID else { return }
                handleAddPointRoadmapMarker(type, at: measureID)
            } done: {
                activeToolDoneButton
            }
            .frame(width: max(1, minWidth - canvasLeadingInset))
            .padding(.leading, canvasLeadingInset)
        } else if canvasMode == .timeSignatureEdit {
            TimeSignatureToolControls(hasTarget: sidebarMeasureTargetID != nil,
                onChoosePreset: { requestTimeSignaturePlacement(meter: $0) },
                onCustom: { requestTimeSignaturePlacement(meter: nil) }) {
                    activeToolDoneButton
                }
                .frame(width: max(1, minWidth - canvasLeadingInset))
                .padding(.leading, canvasLeadingInset)
        } else {
            HStack(spacing: 8) {
                EditorHorizontalToolActions(minWidth: max(1, minWidth - 94)) {
                    activeToolControlStrip
                }

                activeToolDoneButton
                    .layoutPriority(1)
            }
            .frame(maxWidth: minWidth, alignment: .center)
        }
    }

    private func manualChordToolControls(minWidth: CGFloat) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                InkToolModeTab(mode: $inkToolMode).fixedSize()
                renderingModeMenu
                Spacer(minLength: 0)
                activeToolDoneButton
            }
            .frame(height: max(52, automaticFeedbackHeight))
            HStack(spacing: 8) {
                // Keep render/review actions first and outside the scrolling
                // preview strip so they remain visible when a draft arrives.
                chordDraftActiveToolActions
                    .opacity(hasPendingChordDraftInk || hasAutomaticSourceInk ? 1 : 0)
                    .allowsHitTesting(hasPendingChordDraftInk || hasAutomaticSourceInk)
                    .accessibilityHidden(!hasPendingChordDraftInk && !hasAutomaticSourceInk)
                    .layoutPriority(1)
                ScrollView(.horizontal, showsIndicators: true) {
                    if !chordPreviewState.isEmpty { chordDiagnosticStatusChip }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(height: max(52, automaticFeedbackHeight))
        }
        .frame(maxWidth: minWidth)
    }

    @ViewBuilder
    private func automaticChordToolControls(minWidth: CGFloat) -> some View {
        if minWidth < 700 || dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 6) {
                automaticChordFeedbackControls.frame(height: automaticFeedbackHeight)
                automaticChordCommandControls
            }
            .frame(height: automaticFeedbackHeight + 62)
            .frame(maxWidth: minWidth)
        } else {
            HStack(spacing: 8) {
                automaticChordFeedbackControls
                    .frame(width: min(320, max(240, minWidth * 0.34)), height: automaticFeedbackHeight)
                automaticChordCommandControls
            }
            // The reservation depends on text size and width, never recognition state.
            .frame(height: max(66, automaticFeedbackHeight + 8))
            .frame(maxWidth: minWidth)
        }
    }

    private var automaticChordCommandControls: some View {
        HStack(spacing: 8) {
            InkToolModeTab(mode: $inkToolMode).fixedSize()
            renderingModeMenu
            ScrollView(.horizontal, showsIndicators: true) {
                chordDraftActiveToolActions
                    .opacity(hasPendingChordDraftInk || hasAutomaticSourceInk ? 1 : 0)
                    .allowsHitTesting(hasPendingChordDraftInk || hasAutomaticSourceInk)
                    .accessibilityHidden(!hasPendingChordDraftInk && !hasAutomaticSourceInk)
            }
            .frame(maxWidth: .infinity)
            activeToolDoneButton.layoutPriority(1)
        }
    }

    private var renderingModeMenu: some View {
        EditorToolActionMenu(menuIdentifier: "editor-rendering-mode-popover") {
            EditorToolMenuRow("Automatic — render as you write", pictograph: .automaticRender,
                valueText: "Automatic — render as you write", isSelected: !manualRenderWithPreview) {
                manualRenderWithPreview = false
            }
            EditorToolMenuRow("Manual — check previews, then render", pictograph: .manualRender,
                valueText: "Manual — check previews, then render", isSelected: manualRenderWithPreview) {
                manualRenderWithPreview = true
            }
        } label: {
            activeToolMenuLabel(title: manualRenderWithPreview ? "Manual" : "Automatic",
                systemImage: "slider.horizontal.3", showsActionName: true)
        }
        .accessibilityLabel("Rendering: \(manualRenderWithPreview ? "Manual" : "Automatic")")
        .accessibilityHint("Choose automatic rendering between strokes as you move on, or manual previews and render actions")
        .accessibilityIdentifier("editor-rendering-mode")
    }

    private var activeToolControlStrip: some View {
        HStack(spacing: 8) {
            activeToolControlItems
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var activeToolControlItems: some View {
        EditorPictographLabel(title: canvasMode.activeToolTitle, systemImage: canvasMode.activeToolSymbol)
            .font(.subheadline.weight(.semibold))
            .fixedSize()

        if canvasMode.allowsAnyInkEditing {
            InkToolModeTab(mode: $inkToolMode)
        }

        if canvasMode == .chordEntry {
            renderingModeMenu
        }

        if canvasMode == .freeHand
            && (chart.layoutStyle == .simpleChordSheet || chart.layoutStyle == .rhythmSectionSheet)
            && !chart.freeInkArticulations.isEmpty {
            restoreFreeInkMenu
        }

        if canvasMode == .headerEntry {
            headerActiveToolActions
        }

        if canvasMode == .rhythmicNotationEdit,
           isDedicatedRhythmToolAvailable {
            rhythmActiveToolActions
            if latestRhythmPreview != nil {
                rhythmDiagnosticStatusChip
            }
        }

        if canvasMode == .chordEntry {
            if hasPendingChordDraftInk || hasAutomaticSourceInk {
                chordDraftActiveToolActions
            }
            if manualRenderWithPreview, !chordPreviewState.isEmpty {
                chordDiagnosticStatusChip
            } else if !manualRenderWithPreview {
                automaticChordFeedbackControls
            }
        }

        if canvasMode == .textEdit {
            textActiveToolActions
        }
    }

    private var defaultToolGuidance: EditorToolGuidance {
        canvasMode.toolGuidance(layoutStyle: chart.layoutStyle,
            manualRenderWithPreview: manualRenderWithPreview,
            hasFreeInkArticulations: !chart.freeInkArticulations.isEmpty,
            isClosingRepeatSelected: canvasMode == .measureEdit && closingRepeatForMeasureInsertion != nil,
            isLayoutMeasureSelected: isQuickActionsOpen && canvasMode == .browse && measureLayoutTargetID != nil,
            usesPaperMeasureLayout: chart.usesPaperMeasureLayout)
    }

    private func handleToolGuidePresentationChanged(_ isPresented: Bool) {
        if isPresented {
            if canvasMode == .chordEntry, !manualRenderWithPreview,
               chordDraftRenderCoordinator.automaticRenderReferenceAt != nil,
               let source = chordDraftRenderCoordinator.currentSourceDrawing() {
                toolGuideResumeSnapshot = ToolGuideResumeSnapshot(chartID: chart.id, source: source,
                    lastInputAt: chordDraftRenderCoordinator.lastInputAt,
                    readyAt: chordDraftRenderCoordinator.renderSessionReadyAt)
            } else {
                toolGuideResumeSnapshot = nil
            }
            showingToolGuide = true
            return
        }
        showingToolGuide = false
        let snapshot = toolGuideResumeSnapshot
        toolGuideResumeSnapshot = nil
        guard let snapshot, snapshot.chartID == chart.id, canvasMode == .chordEntry,
              !manualRenderWithPreview, !isPresentingEditorPanel,
              let current = chordDraftRenderCoordinator.currentSourceDrawing(),
              ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: snapshot.source, current: current) else { return }
        // Read-only help pauses the existing episode. Refresh ownership before
        // restoring its original timing; never invent a new pen-input event.
        isReplayingAutomaticChordCensus = true
        let refreshed = chordDraftRenderCoordinator.replayCurrentAutomaticChordCensus()
        isReplayingAutomaticChordCensus = false
        guard refreshed else { return }
        chordDraftRenderCoordinator.lastInputAt = snapshot.lastInputAt
        chordDraftRenderCoordinator.renderSessionReadyAt = snapshot.readyAt
        scheduleAutomaticChordRendering()
    }

    private var activeToolGuidance: EditorToolGuidance {
        var guidance = defaultToolGuidance
        switch canvasMode {
        case .browse where selectedCueText != nil, .textEdit where selectedCueText != nil:
            guidance = guidance.replacingNextAction("Hold the cue, then drag it to move it.")
        case .browse where selectedEndingSpan != nil:
            guidance = guidance.replacingNextAction("Horizontal arrows move, the connected arrow lengthens, and vertical arrows change height. Staff spacing stays fixed.")
        case .browse where selectedRoadmapMarker != nil:
            guidance = guidance.replacingNextAction("Drag the opposing vertical arrows to change the marker's height. Staff systems stay fixed.")
        case .chordEntry:
            if let focus = draftEndingBlockerFocus, focus.matches(chart: chart, state: chordPreviewState) {
                guidance = guidance.replacingNextAction("Use Erase on the highlighted barline. Switch to Write to redraw it, then review the ending again.")
            }
        case .measureEdit:
            if pendingDeleteStartMeasureID != nil {
                guidance = guidance.replacingNextAction("Tap the last measure, then the checked measure-span icon (Delete To).")
            } else if freeInkArticulationBlocksMeasureEdit {
                guidance = guidance.replacingNextAction("Choose a measure action. If a converted mark blocks an edit, use Restore Ink in Free Ink first.")
            }
        case .repeatEdit:
            if pendingRepeatStart != nil {
                guidance = guidance.replacingNextAction(usesQuickActionsForRepeatEnd
                    ? "Tap the last measure, then End Repeat in Quick Actions."
                    : "Tap the last measure, then the closing repeat-bar icon (End Repeat).")
            } else if let pendingEndingType {
                guidance = guidance.replacingNextAction("Tap the last measure, then the numbered ending bracket to finish \(endingToolTitle(for: pendingEndingType)).")
            }
        case .headerEntry where chart.headerInputMode == .typed:
            guidance = guidance.replacingNextAction("Tap Typed to edit the header, or Handwritten to write in the page header.")
        default:
            break
        }
        if let target = measureActionContext {
            guidance = guidance.withContext([guidance.context, target].compactMap { $0 }.joined(separator: " · "))
        }
        return guidance
    }

    private var measureActionContext: String? {
        if canvasMode == .textEdit || canvasMode == .browse,
           let margin = selectedCueText?.horizontalPlacement?.region.marginLabel {
            return margin
        }
        guard canvasMode != .chordEntry, canvasMode != .freeHand, canvasMode != .headerEntry,
              canvasMode != .browse || selectedMeasureID != nil,
              let targetID = canvasMode == .textEdit ? selectedTextMeasureID : resolvedMeasureActionTargetID(),
              let target = chart.measure(id: targetID) else { return nil }
        if let startID = pendingDeleteStartMeasureID, let start = chart.measure(id: startID) {
            return "Delete range: measures \(min(start.index, target.index))–\(max(start.index, target.index))"
        }
        if let startID = pendingRepeatStart?.measureID, let start = chart.measure(id: startID) {
            return "Start: \(start.index) · End: \(target.index)"
        }
        if let startID = pendingEndingStartMeasureID, let start = chart.measure(id: startID) {
            return "Start: measure \(start.index) · Current end: measure \(target.index)"
        }
        return "Measure \(target.index) selected"
    }

    private var restoreFreeInkMenu: some View {
        EditorToolActionMenu(menuIdentifier: "editor-restore-ink-popover") {
            ForEach(chart.freeInkArticulations) { mark in
                EditorToolMenuRow(restoreFreeInkLabel(for: mark), preservesValue: true) {
                    restoreFreeInkArticulation(mark.id)
                }
            }
        } label: {
            activeToolMenuLabel(title: "Restore Ink", systemImage: "arrow.uturn.backward")
        }
        .accessibilityHint("Bring back the original handwriting for a converted mark")
    }

    private func restoreFreeInkLabel(for mark: FreeInkArticulation) -> String {
        let targetMeasureID: UUID?
        if chart.layoutStyle == .simpleChordSheet, case .chord(let chordID) = mark.attachment {
            targetMeasureID = chart.measureContainingChordEvent(id: chordID)?.id
        } else {
            targetMeasureID = mark.measureID
        }
        guard let measureID = targetMeasureID, let measure = chart.measure(id: measureID) else {
            let label = "\(mark.kind.title), floating"
            if let pageIndex = mark.pagePoint?.pageIndex, (0..<Int.max).contains(pageIndex) {
                return "\(label), page \(pageIndex + 1)"
            }
            return label
        }
        let label = "\(mark.kind.title), measure \(measure.index)"
        if let beatIndex = mark.legacyBeatIndex, (0..<Int.max).contains(beatIndex) {
            return "\(label), beat \(beatIndex + 1)"
        }
        if case let .note(beat, _)? = mark.attachment {
            return "\(label), beat \(beat)"
        }
        return label
    }

    private var freeInkArticulationBlocksMeasureEdit: Bool {
        guard chart.layoutStyle != .simpleChordSheet,
              !chart.freeInkArticulations.isEmpty,
              let target = resolvedMeasureActionTargetID(),
              let targetIndex = chart.measures.firstIndex(where: { $0.id == target }) else { return false }
        let measures = chart.measures
        if let start = pendingDeleteStartMeasureID,
           let startIndex = measures.firstIndex(where: { $0.id == start }) {
            return chart.hasFreeInkArticulations(in: Set(measures[min(startIndex, targetIndex)...max(startIndex, targetIndex)].map(\.id)))
        }
        let nextIndex = min(targetIndex + 1, measures.count - 1)
        return chart.hasFreeInkArticulations(in: Set(measures[targetIndex...nextIndex].map(\.id)))
    }

    private func restoreFreeInkArticulation(_ id: UUID) {
        if !freeInkArticulationCoordinator.restore(articulationID: id) {
            presentFreeInkArticulationMessage("Couldn’t restore this mark at its original position. The source ink is still saved with the mark.")
        }
    }

    private func presentFreeInkArticulationMessage(_ message: String) {
        freeInkArticulationMessage = message
        showsFreeInkArticulationMessage = true
    }

    private var activeToolDoneButton: some View {
        Button(action: handleActiveToolDoneTapped) {
            EditorPictographLabel(title: "Done", systemImage: "checkmark")
        }
        .buttonStyle(ActiveToolDoneButtonStyle())
        .fixedSize()
        .accessibilityLabel("Done")
        .tourActionHighlight(
            isActive: isEditorGuidedTourDoneActionHighlighted,
            cornerRadius: 10,
            tint: EditorToolAccent.semanticRead
        )
    }

    private func selectedRenderedEditActionTray(minWidth: CGFloat) -> some View {
        EditorHorizontalToolActions(minWidth: minWidth) {
            HStack(spacing: 8) {
                if canUndoFreeInkArticulationDeletion {
                    activeToolButton(title: "Undo Delete", systemImage: "arrow.uturn.backward") {
                        if !freeInkArticulationCoordinator.undoDeletion() {
                            presentFreeInkArticulationMessage("Couldn’t bring back the deleted mark.")
                        }
                    }
                    .accessibilityHint("Bring back the last deleted converted mark")
                }
                selectedRenderedEditLabel

                if selectedChord != nil {
                    activeToolButton(
                        title: "Correct",
                        systemImage: "text.badge.checkmark",
                        action: handleCorrectSelectedChord
                    )

                    if canResetSelectedChordWidth {
                        activeToolButton(
                            title: "Reset Width",
                            systemImage: "arrow.uturn.backward",
                            action: resetSelectedChordWidth
                        )
                        .accessibilityHint("Restore the chord's natural width without moving it")
                    }

                    activeToolButton(
                        title: "Delete",
                        systemImage: "trash",
                        isDestructive: true,
                        action: deleteSelectedChord
                    )
                } else if selectedCommittedBarlineMeasureID != nil {
                    activeToolButton(
                        title: "Delete",
                        systemImage: "trash",
                        isDestructive: true,
                        isDisabled: !canDeleteSelectedCommittedChordBarline,
                        action: deleteSelectedCommittedChordBarline
                    )
                } else if selectedCueText != nil {
                    activeToolButton(
                        title: "Edit",
                        systemImage: "pencil",
                        action: handleEditSelectedCueText
                    )

                    activeToolButton(
                        title: "Larger",
                        systemImage: "plus.magnifyingglass",
                        isDisabled: !canGrowSelectedCueText
                    ) {
                        resizeSelectedCueText(by: CueText.scaleStep)
                    }

                    activeToolButton(
                        title: "Smaller",
                        systemImage: "minus.magnifyingglass",
                        isDisabled: !canShrinkSelectedCueText
                    ) {
                        resizeSelectedCueText(by: -CueText.scaleStep)
                    }

                    activeToolButton(
                        title: "Delete",
                        systemImage: "trash",
                        isDestructive: true,
                        action: deleteSelectedCueText
                    )
                } else if let marker = selectedRoadmapMarker {
                    activeToolButton(
                        title: "Larger",
                        systemImage: "plus.magnifyingglass",
                        isDisabled: !canGrowSelectedRoadmapMarker
                    ) {
                        resizeSelectedRoadmapMarker(by: RoadmapObject.scaleStep)
                    }

                    activeToolButton(
                        title: "Smaller",
                        systemImage: "minus.magnifyingglass",
                        isDisabled: !canShrinkSelectedRoadmapMarker
                    ) {
                        resizeSelectedRoadmapMarker(by: -RoadmapObject.scaleStep)
                    }

                    if marker.resolvedVerticalOffset != 0 {
                        resetAnnotationPositionButton {
                            _ = chart.setRoadmapAnnotationVerticalOffset(marker.id, to: 0)
                        }
                    }

                    activeToolButton(
                        title: "Delete",
                        systemImage: "trash",
                        isDestructive: true,
                        action: deleteSelectedRoadmapMarker
                    )
                } else if let ending = selectedEndingSpan {
                    activeToolButton(
                        title: "Edit Ending",
                        systemImage: "pencil",
                        action: { presentEndingEditor(endingID: ending.id) }
                    )
                    if ending.resolvedVerticalOffset != 0 {
                        resetAnnotationPositionButton {
                            _ = chart.setRoadmapAnnotationVerticalOffset(ending.id, to: 0)
                        }
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Color(uiColor: .secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func resetAnnotationPositionButton(action: @escaping () -> Void) -> some View {
        activeToolButton(title: "Reset Position", systemImage: "arrow.uturn.backward", action: action)
            .accessibilityHint("Return to automatic vertical placement")
    }

    @ViewBuilder
    private var selectedRenderedEditLabel: some View {
        if selectedChord != nil {
            EditorPictographLabel(title: "Chord", pictograph: .chord)
                .accessibilityHint(EditorChordWidthAdjustmentPolicy.selectionInstruction)
        } else if selectedCommittedBarlineMeasureID != nil {
            EditorPictographLabel(title: "Barline", pictograph: .barline)
        } else if selectedCueText != nil {
            EditorPictographLabel(title: "Text", pictograph: .text)
        } else if selectedRoadmapMarker != nil {
            EditorPictographLabel(title: "Marker", pictograph: .formMarkers)
        } else if selectedEndingSpan != nil {
            EditorPictographLabel(title: "Ending", pictograph: .ending)
                .accessibilityHint("Drag the separate horizontal arrows to move the range or the connected arrow to lengthen it.")
        } else if selectedMeasureID != nil {
            EditorPictographLabel(title: "Measure", pictograph: .measures)
        }
    }

    private var measureToolControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                measureInsertionActions(compact: false).fixedSize(horizontal: true, vertical: false)
                measureDeleteActions(compact: false).fixedSize(horizontal: true, vertical: false)
            }
            VStack(spacing: 6) {
                measureInsertionActions(compact: true)
                measureDeleteActions(compact: true)
            }
        }
        .alert(
            pendingSingleMeasureDeletion?.resetsBarline == true ? "Reset Barline?" : "Delete Measure?",
            isPresented: Binding(
                get: { pendingSingleMeasureDeletion != nil },
                set: { if !$0 { pendingSingleMeasureDeletion = nil } }
            ),
            presenting: pendingSingleMeasureDeletion
        ) { request in
            Button("Cancel", role: .cancel) {}
            Button(request.resetsBarline ? "Reset Barline" : "Delete Measure", role: .destructive) {
                pendingSingleMeasureDeletion = nil
                handleDeleteSelectedMeasure(request)
            }
        } message: { request in
            Text(request.resetsBarline
                ? "Restore the single barline after Measure \(request.measureNumber)."
                : "Delete Measure \(request.measureNumber) and its contents?")
        }
        .onDisappear { pendingSingleMeasureDeletion = nil }
    }

    private var closingRepeatForMeasureInsertion: RoadmapObject? {
        guard let target = pendingDeleteStartMeasureID ?? resolvedMeasureActionTargetID() else { return nil }
        return chart.closingRepeatSpans(at: target).first
    }

    private func measureInsertionActions(compact: Bool) -> some View {
        Group {
            if compact {
                FlowLayout(spacing: 5, rowSpacing: 5, centersRows: true) {
                    measureInsertionItems(compact: true)
                }
            } else {
                HStack(spacing: 5) {
                    measureInsertionItems(compact: false)
                }
            }
        }
        // Keep the chart and range action slots steady while choosing a range.
        .opacity(isMeasureDeleteContinuationActive ? 0 : 1)
        .accessibilityHidden(isMeasureDeleteContinuationActive)
    }

    @ViewBuilder
    private func measureInsertionItems(compact: Bool) -> some View {
        let repeatEnd = closingRepeatForMeasureInsertion
        Group {
            if let repeatEnd {
                measureInsertionButton("Add Inside Repeat", symbol: "repeat", compact: compact) {
                    handleAddMeasureAfterSelected(barlineAfter: .single, extendingRepeat: repeatEnd.id)
                }
                .accessibilityHint("Insert one measure and move the end of the repeat to include it.")
                measureInsertionButton("Add After Repeat", symbol: "plus.square", compact: compact,
                    action: handleAddMeasureAfterSelected)
                    .accessibilityHint("Insert one measure immediately after the repeat ends.")
            } else {
                measureInsertionButton("Add bar after", symbol: "plus.square", compact: compact,
                    action: handleAddMeasureAfterSelected)
            }
            measureInsertionButton("Add bar stack",
                symbol: "square.stack.3d.up", compact: compact, action: handleAddMeasureStackAfterSelectedRequested)
            measureInsertionButton("Add opening bar", symbol: "backward.end", compact: compact,
                action: handleAddMeasureAtBeginning)
            measureInsertionButton("Add double bar", symbol: "pause", compact: compact,
                action: handleAddDoubleBarlineMeasure)
        }
    }

    private func measureInsertionButton(
        _ title: String,
        symbol: String,
        compact: Bool,
        action: @escaping () -> Void
    ) -> some View {
        activeToolButton(
            title: title,
            systemImage: compact ? nil : symbol,
            isTourHighlighted: editorGuidedTourStep == .shapeForm,
            isDisabled: isMeasureDeleteContinuationActive,
            fillsAvailableWidth: true,
            action: action
        )
        .frame(width: compact ? 96 : 110)
    }

    private func measureDeleteActions(compact: Bool) -> some View {
        let choosingEnd = isMeasureDeleteContinuationActive
        let rangeLabel = ("Delete Range…", compact ? nil : "trash.circle")
        let endLabel = ("Delete To", compact ? nil : "checkmark.circle")
        let singleLabel = (measureDeletionSlotResetsBarline ? "Reset Barline…" : "Delete Measure…",
            compact ? nil : "trash")
        let cancelLabel = ("Cancel", compact ? nil : "xmark.circle")

        return HStack(spacing: 5) {
            activeToolButton(
                title: choosingEnd ? endLabel.0 : rangeLabel.0,
                systemImage: choosingEnd ? endLabel.1 : rangeLabel.1,
                isSelected: choosingEnd,
                isDestructive: true,
                isTourHighlighted: editorGuidedTourStep == .shapeForm,
                isDisabled: choosingEnd ? !canDeleteThroughSelectedMeasure : !canStartMeasureDeletionRange,
                sizingLabel: choosingEnd ? rangeLabel : endLabel,
                action: handleMeasureRangeDeleteTapped
            )
            .accessibilityHint(choosingEnd
                ? "Delete the range through the selected measure."
                : "Use the selected measure as the beginning of a deletion range.")

            activeToolButton(
                title: choosingEnd ? cancelLabel.0 : singleLabel.0,
                systemImage: choosingEnd ? cancelLabel.1 : singleLabel.1,
                isDestructive: !choosingEnd,
                isTourHighlighted: editorGuidedTourStep == .shapeForm,
                isDisabled: !choosingEnd && !canDeleteSelectedMeasure,
                sizingLabel: choosingEnd ? singleLabel : cancelLabel
            ) {
                if isMeasureDeleteContinuationActive {
                    clearPendingMeasureDeleteState()
                } else {
                    requestSingleMeasureDeletion()
                }
            }
            .accessibilityHint(choosingEnd
                ? "Clear the pending range."
                : "Review the action for the selected measure before applying it.")

            activeToolDoneButton
        }
    }

    private var repeatToolControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                repeatSpanActions(compact: false).fixedSize(horizontal: true, vertical: false)
                repeatEndingActions(compact: false).fixedSize(horizontal: true, vertical: false)
                activeToolDoneButton
            }
            VStack(spacing: 6) {
                repeatSpanActions(compact: true)
                HStack(spacing: 8) {
                    repeatEndingActions(compact: true)
                    activeToolDoneButton
                }
            }
        }
        .confirmationDialog(
            repeatTargetChoice?.operation.choiceTitle ?? "Choose a mark",
            isPresented: Binding(
                get: { repeatTargetChoice != nil },
                set: { if !$0 { repeatTargetChoice = nil } }
            ),
            titleVisibility: .visible,
            presenting: repeatTargetChoice
        ) { request in
            ForEach(request.targets) { target in
                Button(repeatTargetTitle(for: target), role: request.operation == .editEnding ? nil : .destructive) {
                    repeatTargetChoice = nil
                    applyRepeatTargetAction(request, targetID: target.id, confirmedEndingRemoval: true)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Delete Ending?",
            isPresented: Binding(
                get: { repeatEndingToRemove != nil },
                set: { if !$0 { repeatEndingToRemove = nil } }
            ),
            presenting: repeatEndingToRemove
        ) { ending in
            Button("Cancel", role: .cancel) {}
            Button("Delete Ending", role: .destructive) {
                repeatEndingToRemove = nil
                guard canvasMode == .repeatEdit, !isPlacingRepeatBoundary,
                      endingSpansAtSelectedMeasure.contains(where: { $0.id == ending.id }) else { return }
                _ = chart.deleteRoadmapObject(ending.id)
            }
        } message: { ending in
            Text("Delete the ending \(repeatTargetTitle(for: ending))?")
        }
    }

    private var isPlacingRepeatBoundary: Bool {
        pendingRepeatStart != nil || pendingEndingType != nil
    }

    private var usesQuickActionsForRepeatEnd: Bool {
        isQuickActionsOpen && pendingRepeatStart?.fromQuickActions == true
    }

    private func repeatSpanActions(compact: Bool) -> some View {
        HStack(spacing: 5) {
            repeatPrimaryActions(compact: compact)
            repeatSecondaryButton(
                title: "Remove Repeat",
                systemImage: compact ? nil : "trash",
                operation: .removeRepeat,
                hasTarget: !repeatSpansAtSelectedBoundary.isEmpty
            )
            .accessibilityHint("Select a start or end measure of an existing repeat.")
        }
    }

    @ViewBuilder
    private func repeatPrimaryActions(compact: Bool) -> some View {
        let isPlacingBoundary = isPlacingRepeatBoundary
        let startLabel = ("Start Repeat", compact ? nil : "repeat")
        let endTitle = pendingEndingType.map { "End \(endingToolTitle(for: $0))" } ?? "End Repeat"
        let endSymbol = pendingEndingType.map { $0 == .ending1 ? "1.circle" : "2.circle" } ?? "checkmark.circle"
        let endLabel = (endTitle, compact ? nil : endSymbol)
        let singleMeasureLabel = ("Repeat This Measure", compact ? nil : "repeat.1")
        let cancelLabel = ("Cancel", compact ? nil : "xmark.circle")

        if !usesQuickActionsForRepeatEnd {
            activeToolButton(
                title: isPlacingBoundary ? endLabel.0 : startLabel.0,
                systemImage: isPlacingBoundary ? endLabel.1 : startLabel.1,
                isSelected: isPlacingBoundary,
                sizingLabel: isPlacingBoundary ? startLabel : endLabel
            ) {
                if let pendingEndingType {
                    handleRepeatActiveEndingTapped(pendingEndingType)
                } else if pendingRepeatStart != nil {
                    handleEndRepeatHere()
                } else {
                    handleStartRepeatHere(fromQuickActions: false)
                }
            }
            .accessibilityHint(isPlacingBoundary
                ? "Apply the range through the selected measure."
                : "Use the selected measure as the start of a repeat.")
            .accessibilityIdentifier("editor-repeat-top-boundary")
        }

        activeToolButton(
            title: isPlacingBoundary ? cancelLabel.0 : singleMeasureLabel.0,
            systemImage: isPlacingBoundary ? cancelLabel.1 : singleMeasureLabel.1,
            sizingLabel: isPlacingBoundary ? singleMeasureLabel : cancelLabel
        ) {
            if isPlacingRepeatBoundary {
                clearPendingRepeatState()
            } else {
                handleRepeatSelectedMeasure()
            }
        }
        .accessibilityHint(isPlacingBoundary
            ? "Clear the pending range without changing the chart."
            : "Place a repeat around the selected measure.")
    }

    private func repeatEndingActions(compact: Bool) -> some View {
        let hasEnding = !endingSpansAtSelectedMeasure.isEmpty
        return HStack(spacing: 5) {
            EditorToolActionMenu(menuIdentifier: "editor-add-ending-popover") {
                EditorToolMenuRow("1st Ending…") { openEndingPreset(.ending1) }
                EditorToolMenuRow("2nd Ending…") { openEndingPreset(.ending2) }
                EditorToolMenuRow("Custom Ending…", action: handleCustomEndingTapped)
                EditorToolMenuHeading("Or select a range on the page")
                EditorToolMenuRow("Start 1st Ending Here") { handleRepeatActiveEndingTapped(.ending1) }
                EditorToolMenuRow("Start 2nd Ending Here") { handleRepeatActiveEndingTapped(.ending2) }
            } label: {
                activeToolMenuLabel(
                    title: "Add Ending",
                    systemImage: compact ? nil : "text.badge.plus",
                    fillsAvailableWidth: true
                )
            }
            .disabled(isPlacingRepeatBoundary)
            .opacity(isPlacingRepeatBoundary ? 0 : 1)
            .accessibilityHidden(isPlacingRepeatBoundary)

            repeatSecondaryButton(
                title: "Edit Ending…",
                systemImage: compact ? nil : "pencil",
                operation: .editEnding,
                hasTarget: hasEnding
            )
            .accessibilityHint("Select a measure under an ending bracket.")

            repeatSecondaryButton(
                title: "Remove Ending",
                systemImage: compact ? nil : "trash",
                operation: .removeEnding,
                hasTarget: hasEnding
            )
            .accessibilityHint("Select a measure under the ending bracket to remove.")
        }
    }

    /// Keep the toolbar's height and the repeat buttons in place while a
    /// range is pending; other actions cannot change the pending range.
    private func repeatSecondaryButton(
        title: String,
        systemImage: String?,
        operation: RepeatTargetOperation,
        hasTarget: Bool
    ) -> some View {
        activeToolButton(
            title: title,
            systemImage: systemImage,
            isDestructive: operation != .editEnding && hasTarget,
            isDisabled: isPlacingRepeatBoundary || !hasTarget,
            fillsAvailableWidth: true
        ) {
            requestRepeatTargetAction(operation)
        }
        .opacity(isPlacingRepeatBoundary ? 0 : 1)
        .accessibilityHidden(isPlacingRepeatBoundary)
    }

    private var headerActiveToolActions: some View {
        HStack(spacing: 5) {
            activeToolButton(
                title: "Typed",
                systemImage: "keyboard",
                isSelected: chart.headerInputMode == .typed
            ) {
                chart.setHeaderInputMode(.typed)
                showingHeaderSheet = true
            }

            activeToolButton(
                title: "Handwritten",
                systemImage: "pencil.and.scribble",
                isSelected: chart.headerInputMode == .handwritten
            ) {
                activateHeaderWritingTool()
            }
        }
    }

    private var rhythmActiveToolActions: some View {
        HStack(spacing: 5) {
            activeToolButton(
                title: "Clear",
                systemImage: "trash",
                isDestructive: true,
                isDisabled: !canClearRenderedRhythmAtSelectedMeasure,
                action: handleClearRenderedRhythmAtSelectedMeasure
            )
        }
    }

    // Erase the row after its concrete buttons are composed so both rendering
    // layouts reserve the same controls without expanding their conditional
    // button types through the rest of the editor toolbar.
    private var chordDraftActiveToolActions: AnyView {
        AnyView(HStack(spacing: 5) {
            if manualRenderWithPreview {
                if hasIndependentlyRenderableNotation || !chordDraftNeedsReview {
                    activeToolButton(
                        title: "Render Chords",
                        systemImage: "checkmark.circle",
                        isTourHighlighted: editorGuidedTourStep == .renderChords && !chordDraftNeedsReview,
                        isDisabled: !hasPendingChordDraftInk
                    ) {
                        handleRenderChordDrafts(action: .render)
                    }
                }
                if chordDraftNeedsReview {
                    activeToolButton(
                        title: "Review & Render",
                        systemImage: "checkmark.message",
                        isTourHighlighted: editorGuidedTourStep == .renderChords,
                        isDisabled: !canRenderChordDrafts
                    ) {
                        handleRenderChordDrafts()
                    }
                }
            }

            activeToolButton(
                title: "Clear Draft Ink",
                systemImage: "xmark.circle",
                isDestructive: true,
                isDisabled: !hasPendingChordDraftInk,
                action: requestClearChordDraftInk
            )
        })
    }

    @ViewBuilder
    private var textActiveToolActions: some View {
        if selectedCueText != nil {
            HStack(spacing: 5) {
                activeToolButton(
                    title: "Edit",
                    systemImage: "pencil",
                    action: handleEditSelectedCueText
                )

                activeToolButton(
                    title: "Larger",
                    systemImage: "plus.magnifyingglass",
                    isDisabled: !canGrowSelectedCueText
                ) {
                    resizeSelectedCueText(by: CueText.scaleStep)
                }

                activeToolButton(
                    title: "Smaller",
                    systemImage: "minus.magnifyingglass",
                    isDisabled: !canShrinkSelectedCueText
                ) {
                    resizeSelectedCueText(by: -CueText.scaleStep)
                }

                activeToolButton(
                    title: "Delete",
                    systemImage: "trash",
                    isDestructive: true,
                    action: deleteSelectedCueText
                )
            }
        } else {
            HStack(spacing: 5) {
                activeToolButton(
                    title: "Above",
                    systemImage: "text.line.first.and.arrowtriangle.forward",
                    isTourHighlighted: editorGuidedTourStep == .addCue,
                    isDisabled: selectedTextMeasureID == nil
                ) {
                    handleAddCueText(position: .above)
                }

                activeToolButton(
                    title: "Below",
                    systemImage: "text.line.last.and.arrowtriangle.forward",
                    isDisabled: selectedTextMeasureID == nil
                ) {
                    handleAddCueText(position: .below)
                }

                activeToolButton(
                    title: "Remove",
                    systemImage: "trash",
                    isDestructive: true,
                    isDisabled: !canRemoveCueTextAtSelectedMeasure,
                    action: handleRemoveCueTextsAtSelectedMeasure
                )
            }
        }
    }

    private var canRenderChordDrafts: Bool {
        chordPreviewState.canReviewChordDrafts || chordPreviewState.canRenderAny
    }

    private var chordIDsWithPendingReviewEdits: Set<UUID> {
        Set(chordPreviewState.draftChords.filter {
            $0.selectedText == nil && chordReviewEditCache.hasEdits(for: [$0], chartID: chart.id)
        }.map(\.id))
    }

    private var hasIndependentlyRenderableChords: Bool {
        let editedIDs = chordIDsWithPendingReviewEdits
        return chordPreviewState.draftChords.contains {
            !editedIDs.contains($0.id) && !$0.isStale && $0.isRenderable
                && (!$0.requiresConfirmation || $0.selectedText != nil)
        }
    }

    private var hasIndependentlyRenderableNotation: Bool {
        hasIndependentlyRenderableChords
            || !ChordInkDraftRenderCoordinator.independentlyRenderableStructuralIDs(in: chordPreviewState).isEmpty
    }

    private var requiresChordDraftReview: Bool {
        chordPreviewState.requiresChordConfirmation
            || (manualRenderWithPreview && chordReviewEditCache.hasEdits(for: chordPreviewState.draftChords, chartID: chart.id))
    }

    private var chordDraftNeedsReview: Bool {
        requiresChordDraftReview
            || ChordDraftEndingReviewPolicy.firstEndingNeedingReview(chart: chart, state: chordPreviewState) != nil
    }

    private var shouldOfferAutomaticInkReview: Bool {
        hasAutomaticSourceInk && primaryAutomaticChordFeedback?.status.canReview == true
    }

    private var hasAutomaticSourceInk: Bool {
        automaticChordActivity?.hasSourceInk ?? hasPendingChordDraftInk
    }

    @ViewBuilder
    private var automaticChordFeedbackControls: some View {
        if let primary = primaryAutomaticChordFeedback {
            automaticFeedbackButton(primary.status,
                identifier: primary.draftID.map { "Chord automatic feedback \($0.uuidString)" } ?? "Chord automatic ink feedback") {
                openAutomaticChordReview(focusedDraftID: primary.draftID)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ready for chords").font(.caption.weight(.semibold))
                Text("Double-tap a chord with Apple Pencil to edit.").font(.caption2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 9)
            .background(Color.blue.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel("Ready for chords. Double-tap a chord with Apple Pencil to edit.")
        }
    }

    private var primaryAutomaticChordFeedback: (draftID: UUID?, status: ChordInkAutomaticFeedbackPresentation, globalReason: ChordInkAutomaticRenderReason?)? {
        let global = automaticChordFeedback.globalReason ?? automaticChordActivity?.feedback.globalReason
        let usesGlobal = chordPreviewState.draftChords.isEmpty || automaticChordActivity?.phase == .waiting
            || ChordInkAutomaticFeedbackPresentationPolicy.prefersGlobalStatus(for: global)
        if usesGlobal, let status = ChordInkAutomaticFeedbackPresentationPolicy.globalStatus(
            activity: automaticChordActivity, feedback: automaticChordFeedback,
            hasSourceInk: hasAutomaticSourceInk, now: automaticChordFeedbackNow,
            requiredIdleDelay: ChordInkAutomaticRenderPolicy.requiredIdleDelay(for: chordPreviewState)) {
            return (nil, status, global)
        }
        let statuses = chordPreviewState.draftChords.compactMap { draft -> (UUID, ChordInkAutomaticFeedbackPresentation)? in
            ChordInkAutomaticFeedbackPresentationPolicy.status(for: draft,
                activity: automaticChordActivity, feedback: automaticChordFeedback,
                now: automaticChordFeedbackNow).map { (draft.id, $0) }
        }
        if let primary = statuses.last(where: { $0.1.canReview }) ?? statuses.last {
            return (primary.0, primary.1, nil)
        }
        return nil
    }

    private func automaticFeedbackButton(
        _ status: ChordInkAutomaticFeedbackPresentation, identifier: String,
        pendingSummary: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if status.isReading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "exclamationmark.bubble")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title).font(.caption.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if let pendingSummary {
                        Text(pendingSummary).font(.caption2).lineLimit(1)
                    } else if !status.detail.isEmpty {
                        Text(status.detail).font(.caption2).lineLimit(status.canReview ? 1 : 2)
                    }
                    if status.canReview {
                        EditorPictographLabel(title: primaryAutomaticChordFeedback?.globalReason == .endingReview
                            ? "Review Ending" : (status.title == "Review Chord" ? "Review Chord" : "Fix Writing"),
                            systemImage: "checkmark.message")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: automaticFeedbackHeight, maxHeight: automaticFeedbackHeight)
            .background((status.isReading ? Color.blue : Color.orange).opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.iChartRaisedToolTapFeedback)
        .foregroundStyle(status.isReading ? Color.secondary : Color.primary)
        .disabled(!status.canReview)
        .accessibilityLabel(status.accessibilityLabel)
        .accessibilityValue(pendingSummary ?? "")
        .accessibilityHint(status.detail)
        .accessibilityIdentifier(identifier)
    }

    private var barlineRecoveryMessage: String {
        // The presence of a converted mark does not identify the failed guard.
        // Committed Rhythm splits preserve marks and their source anchors.
        if chart.usesPaperMeasureLayout {
            return "Your barline is still on the page. Keep writing in the lane, or use Erase to change just that mark."
        }
        if chart.layoutStyle == .rhythmSectionSheet {
            return "Draw barlines on their own at the empty end of a row, or at a rhythmic boundary inside a measure. A note cannot sustain across the split. Use Measures for other form edits."
        }
        return "Your draft ink is still on the page."
    }

    private func openAutomaticChordReview(focusedDraftID: UUID?) {
        cancelAutomaticChordRendering()
        chordRenderStatus = nil
        automaticReviewFocusedDraftID = focusedDraftID
        let globalReason = automaticChordFeedback.globalReason ?? automaticChordActivity?.feedback.globalReason
        if let focusedDraftID, let reason = automaticChordFeedback.reasonsByDraftID[focusedDraftID]
            ?? automaticChordActivity?.feedback.reasonsByDraftID[focusedDraftID],
           [.endingReview, .barlinePlacementUnavailable].contains(reason) {
            showAutomaticInkRecovery(reason: reason)
            return
        }
        if focusedDraftID == nil {
            if globalReason == .endingReview,
               let ending = ChordDraftEndingReviewPolicy.firstEndingNeedingReview(chart: chart, state: chordPreviewState) {
                handleChordInkDraftEndingSelected(ending.id)
                return
            }
            if globalReason == .unrepresentedInk || globalReason == .needsSourceRefresh
                || globalReason == .barlinePlacementUnavailable {
                showAutomaticInkRecovery(reason: globalReason)
                return
            }
        }
        if let batch = ChordInkDraftReviewPolicy.batch(for: chordPreviewState) {
            pendingChordInkBatchConfirmation = batch
            return
        }
        if let ending = ChordDraftEndingReviewPolicy.firstEndingNeedingReview(chart: chart, state: chordPreviewState) {
            handleChordInkDraftEndingSelected(ending.id)
        } else {
            showAutomaticInkRecovery(reason: globalReason)
        }
    }

    private func showAutomaticInkRecovery(reason: ChordInkAutomaticRenderReason?) {
        if reason == .barlinePlacementUnavailable {
            let plainBarlines = chordPreviewState.draftBarlines
            if plainBarlines.count == 1, let barline = plainBarlines.first {
                draftEndingBlockerFocus = ChordDraftEndingBlockerFocus(chartID: chart.id,
                    sourceDrawingData: chart.pageHandwrittenChordData, barline: barline)
                presentChordRenderError("Use Erase on the highlighted barline, or keep writing.")
            } else {
                presentChordRenderError(barlineRecoveryMessage)
            }
        } else if reason == .endingReview {
            presentChordRenderError("Tap the ending preview to choose its label and measures, or keep writing.")
        } else if reason == .needsSourceRefresh,
                  chordDraftRenderCoordinator.replayCurrentAutomaticChordCensus() {
            scheduleAutomaticChordRendering()
        } else {
            presentChordRenderError("Use Erase on the unclear writing, or keep writing.")
        }
    }

    private func handleActiveToolDoneTapped() {
        let completedStep = editorGuidedTourStep
        activateSelectTool()

        guard let completedStep else {
            return
        }

        switch completedStep {
        case .review:
            completeEditorGuidedTourStep(completedStep)
        default:
            break
        }
    }

    private func activeToolButton(
        title: String,
        systemImage: String?,
        isSelected: Bool = false,
        isDestructive: Bool = false,
        isTourHighlighted: Bool = false,
        isDisabled: Bool = false,
        sizingLabel: (title: String, systemImage: String?)? = nil,
        fillsAvailableWidth: Bool = false,
        showsActionName: Bool = false,
        action: @escaping () -> Void
    ) -> EditorToolActionButton {
        EditorToolActionButton(
            title: title,
            systemImage: systemImage,
            isSelected: isSelected,
            isDestructive: isDestructive,
            isTourHighlighted: isTourHighlighted,
            isDisabled: isDisabled,
            sizingLabel: sizingLabel,
            fillsAvailableWidth: fillsAvailableWidth,
            showsActionName: showsActionName,
            action: action
        )
    }

    private func activeToolMenuLabel(
        title: String,
        systemImage: String?,
        isSelected: Bool = false,
        isDestructive: Bool = false,
        isTourHighlighted: Bool = false,
        fillsAvailableWidth: Bool = false,
        showsActionName: Bool = false
    ) -> some View {
        let selectedBackgroundColor = isDestructive
            ? Color.red
            : Color(red: 0.16, green: 0.38, blue: 0.82)

        return Group {
            if showsActionName, let picture = EditorActionPictograph.resolve(title: title, systemImage: systemImage) {
                // Name the rendering mode without widening the writing strip:
                // its existing 64-point picture slot also holds this caption.
                VStack(spacing: 1) {
                    Image(uiImage: picture.templateImage)
                        .renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 32, height: 20).accessibilityHidden(true)
                    Text(title).font(.caption2.weight(.semibold))
                }
                .frame(minWidth: 64)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
            } else {
                EditorActionLabel(title: title, systemImage: systemImage)
            }
        }
            .font(.caption.weight(.semibold))
            .lineLimit(fillsAvailableWidth ? nil : 1)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: fillsAvailableWidth)
            .padding(.horizontal, 8)
            .frame(
                minWidth: fillsAvailableWidth ? EditorCommandLayoutPolicy.minimumTapTarget : nil,
                maxWidth: fillsAvailableWidth ? .infinity : nil,
                minHeight: EditorCommandLayoutPolicy.minimumTapTarget
            )
            .foregroundStyle(
                isSelected
                    ? Color.white
                    : (isDestructive ? Color.red : Color.primary)
            )
            .background(
                isSelected
                    ? selectedBackgroundColor
                    : Color(uiColor: .tertiarySystemBackground)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .tourActionHighlight(
                isActive: isTourHighlighted,
                cornerRadius: 9,
                tint: isDestructive ? .red : Color(red: 0.16, green: 0.38, blue: 0.82)
            )
    }

    private var isMeasureDeleteContinuationActive: Bool {
        pendingDeleteStartMeasureID != nil
    }

    private var isRepeatContinuationActive: Bool {
        pendingRepeatStart != nil || pendingEndingStartMeasureID != nil
    }

    private func pendingEndingButtonTitle(for type: RoadmapType) -> String {
        pendingEndingType == type ? "End \(endingToolTitle(for: type))" : endingToolTitle(for: type)
    }

    private func endingToolTitle(for type: RoadmapType) -> String {
        switch type {
        case .ending1:
            return "1st"
        case .ending2:
            return "2nd"
        default:
            return type.defaultDisplayText
        }
    }

    private func isEndingButtonDisabled(for type: RoadmapType) -> Bool {
        guard pendingEndingType != nil else {
            return false
        }

        return pendingEndingType != type
    }

    @ViewBuilder
    private func canvasView(documentSize: CGSize) -> some View {
        LeadSheetCanvasHostView(
            chart: $chart,
            selectedMeasureID: $selectedMeasureID,
            selectedNoteSelection: $selectedNoteSelection,
            selectedChordID: $selectedChordID,
            selectedCommittedBarlineMeasureID: $selectedCommittedBarlineMeasureID,
            selectedCueTextID: $selectedCueTextID,
            selectedRoadmapMarkerID: $selectedRoadmapMarkerID,
            selectedEndingSpanID: $selectedEndingSpanID,
            interactionMode: canvasMode,
            inkToolMode: inkToolMode,
            documentSize: documentSize,
            isInteractionSuspended: isPresentingEditorPanel,
            recognizesChordInk: recognizesChordInk,
            chordInkRecognizer: chordInkRecognizer,
            manualRenderWithPreview: manualRenderWithPreview,
            chordPreviewState: chordPreviewState,
            draftEndingBlockerFocus: draftEndingBlockerFocus,
            cueTextPlacementPreview: cueTextPlacementPreview,
            onTimeSignatureTargetRequested: handleTimeSignatureTargetRequested,
            onChordInkRecognitionProposal: handleChordInkRecognitionProposal,
            onChordInkBatchRecognitionProposal: handleChordInkBatchRecognitionProposal,
            onChordInkDraftPreviewChanged: handleChordInkDraftPreviewChanged,
            onChordInkAutomaticActivityChanged: handleAutomaticChordActivityChanged,
            onChordInkDraftBarlinesChanged: handleChordInkDraftBarlinesChanged,
            onChordInkDraftEndingsChanged: handleChordInkDraftEndingsChanged,
            onChordInkDraftEndingSelected: handleChordInkDraftEndingSelected,
            onManualChordPreviewReady: resumePendingManualChordRender,
            onChordCorrectionRequested: handleChordCorrectionRequested,
            onNoteSelectionChanged: handleNoteSelectionChanged,
            onMeasureSelectedFromCanvas: handleMeasureSelectedFromCanvas,
            onCueTextPlacementRequested: handleCueTextPlacementRequested,
            onChordSelectedFromCanvas: handleChordSelectedFromCanvas,
            onCueTextSelectedFromCanvas: handleCueTextSelectedFromCanvas,
            onCueTextEditRequested: handleCueTextEditRequestedFromCanvas,
            onRoadmapMarkerSelectedFromCanvas: handleRoadmapMarkerSelectedFromCanvas,
            onRepeatSpanSelectedFromCanvas: handleRepeatSpanSelectedFromCanvas,
            onEndingSpanSelectedFromCanvas: handleEndingSpanSelectedFromCanvas,
            onEndingSpanEditRequested: handleEndingSpanEditRequested,
            onTimeSignatureSelectedFromCanvas: handleTimeSignatureSelectedFromCanvas,
            onHeaderAuthoringRequested: handleHeaderAuthoringRequestedFromCanvas,
            chordDraftRenderCoordinator: chordDraftRenderCoordinator,
            chordDraftRenderInvalidationRequestID: chordDraftRenderInvalidationRequestID,
            freeInkArticulationCoordinator: freeInkArticulationCoordinator,
            onFreeInkArticulationDeletionAvailabilityChanged: { canUndoFreeInkArticulationDeletion = $0 },
            rhythmicNotationPreviewConfirmationRequestID: isDedicatedRhythmToolAvailable
                ? rhythmPreviewConfirmationRequestID
                : nil,
            onRhythmicNotationPreviewChanged: isDedicatedRhythmToolAvailable
                ? handleRhythmicNotationPreviewChanged
                : nil
        )
        .ichartDocumentDisplayAppearance()
        .onAppear {
            guard !didRecordFirstCanvasAppear else {
                return
            }

            didRecordFirstCanvasAppear = true
            IChartPerformanceTrace.record(
                "editor.canvas.firstAppear",
                metadata: editorPerformanceTraceMetadata
            )
        }
    }

    // A review or typed editor owns input until it is dismissed. Keep the
    // drawing resident without letting PencilKit reclaim keyboard focus or
    // accept a stray stroke behind that panel.
    private var isPresentingEditorPanel: Bool {
        activeSheet != nil || showingSetupSheet || showingHeaderSheet
            || showingTypographySheet || showingNotationReadabilitySheet || showingPersonalHandwriting
            || showingToolGuide
            || pendingSingleMeasureDeletion != nil
            || endingEditorRequest != nil
            || showingCueTextEntry || pendingMeasureStackInsertion != nil
            || pendingChordInkConfirmation != nil || pendingChordInkBatchConfirmation != nil
            || pendingChordDraftEndingReview != nil
            || pendingChordCorrection != nil || pendingTimeSignaturePlacement != nil
    }

    private var appAppearance: IChartAppAppearance {
        IChartAppAppearance(persistedValue: appAppearanceValue)
    }

    private var editorPerformanceTraceMetadata: [String: String] {
        [
            "layoutStyle": chart.layoutStyle.rawValue,
            "completedSetup": chart.hasCompletedInitialSetup ? "true" : "false",
            "measureCount": "\(chart.measures.count)",
            "canvasMode": canvasMode.activeToolTitle,
            "inkToolMode": inkToolMode.rawValue,
            "chordToolInputMode": manualRenderWithPreview ? "draftPreview" : "automatic"
        ]
    }

    private var rhythmDiagnosticStatusChip: some View {
        let preview = latestRhythmPreview
        let tint = preview?.canConfirm == true
            ? Color.orange
            : Color(red: 0.16, green: 0.38, blue: 0.82)

        return HStack(spacing: 8) {
            Image(systemName: preview?.canConfirm == true ? "questionmark.circle.fill" : "waveform.path.ecg")
                .font(.caption.weight(.bold))
                .frame(width: 15)

            RhythmDiagnosticPreviewStrip(
                values: preview?.values ?? [],
                meter: preview?.meter ?? chart.defaultMeter,
                tieOutSlotIndices: preview?.tieOutSlotIndices ?? []
            )

            if let preview {
                if preview.canConfirm {
                    HStack(spacing: 7) {
                        Text("Is this correct?")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)

                        Button {
                            latestRhythmPreview = nil
                            rhythmPreviewConfirmationRequestID = UUID()
                        } label: {
                            Text("Confirm")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 9)
                                .frame(height: 26)
                                .foregroundStyle(Color.white)
                                .background(tint)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.iChartRaisedToolTapFeedback)
                    }
                    .frame(width: RhythmDiagnosticPreviewMetrics.statusWidth, alignment: .leading)
                } else if preview.isCertain {
                    Text("Tap outside measure to render")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                        .frame(width: RhythmDiagnosticPreviewMetrics.statusWidth, alignment: .leading)
                } else {
                    Text("Reading")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .frame(width: RhythmDiagnosticPreviewMetrics.statusWidth, alignment: .leading)
                }
            } else {
                Text("Waiting for ink")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .frame(width: RhythmDiagnosticPreviewMetrics.statusWidth, alignment: .leading)
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .frame(height: 50)
        .background(tint.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel(rhythmPreviewAccessibilityLabel)
    }

    private var rhythmPreviewAccessibilityLabel: String {
        guard let preview = latestRhythmPreview,
              !preview.values.isEmpty else {
            return "Rhythm preview, waiting for ink"
        }

        let statusText = preview.canConfirm
            ? "needs confirmation"
            : preview.isCertain ? "ready to render" : "reading"
        return "Rhythm preview, \(preview.values.map(\.displayText).joined(separator: ", ")), \(statusText)"
    }

    private var chordDiagnosticStatusChip: some View {
        let isReady = canRenderChordDrafts
        let hasDrafts = !chordPreviewState.isEmpty
        let needsReview = chordDraftNeedsReview
        let tint = hasDrafts && (!isReady || needsReview)
            ? Color.orange
            : Color(red: 0.16, green: 0.38, blue: 0.82)

        return HStack(spacing: 8) {
            Image(
                systemName: needsReview
                    ? "exclamationmark.bubble.fill"
                    : isReady ? "checkmark.circle.fill" : "waveform.path.ecg"
            )
                .font(.caption.weight(.bold))
                .frame(width: 15)

            ChordDiagnosticPreviewStrip(
                items: chordDiagnosticPreviewItems
            )

            Text(chordPreviewStatusText)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.86)
                .frame(width: ChordDiagnosticPreviewMetrics.statusWidth, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .frame(height: 50)
        .background(tint.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel(chordPreviewAccessibilityLabel)
        .accessibilityHint(chordPreviewAccessibilityHint)
    }

    private var chordPreviewAccessibilityHint: String {
        if manualRenderWithPreview, chordDraftNeedsReview, hasIndependentlyRenderableNotation {
            return "Render Chords renders the ready notation. Review & Render checks the other entries."
        }
        if chordPreviewState.draftChords.contains(where: \.requiresSeparatedChordInk) {
            return "Use Review & Render to see which writing needs more space between chords."
        }
        if chordPreviewState.unresolvedChordCount > 0 {
            return "Use Review & Render to check guesses and enter missing chords."
        }
        return manualRenderWithPreview && requiresChordDraftReview
            ? "Use Review & Render to check the chord entries." : ""
    }

    private var chordDiagnosticPreviewItems: [ChordDiagnosticPreviewItem] {
        let chordItems = chordPreviewState.draftChords.map { draft in
            ChordDiagnosticPreviewItem(
                id: "chord-\(draft.id.uuidString)",
                visualOrder: ChordDiagnosticPreviewOrderPolicy.visualOrder(for: draft),
                kind: .chord(draft.previewDisplayText)
            )
        }
        let barlineItems = chordPreviewState.draftBarlines.map { barline in
            ChordDiagnosticPreviewItem(
                id: "barline-\(barline.id.uuidString)",
                visualOrder: barline.visualOrder,
                kind: .barline(barline.kind)
            )
        }
        let endingItems = chordPreviewState.draftEndings.map { ending in
            let needsReview = !ending.isRenderable
                || chart.draftEndingMeasureRange(for: ending, state: chordPreviewState) == nil
            return ChordDiagnosticPreviewItem(
                id: "ending-\(ending.id.uuidString)",
                visualOrder: ending.visualOrder,
                kind: .ending(needsReview ? "Ending?" : ending.normalizedLabel)
            )
        }
        let implicitBarlineItems = ChordDraftPreviewImplicitBarlinePolicy
            .terminalBarlines(for: chordPreviewState, chart: chart)
            .map { barline in
                ChordDiagnosticPreviewItem(
                    id: "implicit-barline-\(barline.id)",
                    visualOrder: barline.visualOrder,
                    kind: .barline(.single)
                )
            }

        return (chordItems + barlineItems + endingItems + implicitBarlineItems).sorted { lhs, rhs in
            if lhs.visualOrder == rhs.visualOrder {
                return lhs.id < rhs.id
            }

            return lhs.visualOrder < rhs.visualOrder
        }
    }

    private var chordPreviewStatusText: String {
        guard !chordPreviewState.isEmpty else {
            return "Waiting for ink"
        }

        if canRenderChordDrafts {
            return chordDraftNeedsReview
                ? "Needs review"
                : "Preview ready"
        }

        return "Previewing"
    }

    private var chordPreviewAccessibilityLabel: String {
        guard !chordPreviewState.isEmpty else {
            return "Chord preview, waiting for ink"
        }

        let chordText = chordPreviewState.draftChords
            .map(\.previewDisplayText)
            .joined(separator: ", ")
        let barlineText = ChordDraftBarlinePresentationPolicy.accessibilitySummary(for: chordPreviewState.draftBarlines)
        let endingText = chordPreviewState.draftEndings.map { ending in
            ending.isRenderable && chart.draftEndingMeasureRange(for: ending, state: chordPreviewState) != nil
                ? "Ending \(ending.normalizedLabel)" : "Ending needs review"
        }.joined(separator: ", ")
        return "Chord preview, \(chordText), \(barlineText), \(endingText), \(chordPreviewStatusText)"
    }

    private func exitEditor() {
        if let onExit {
            onExit()
        }
        dismiss()
    }

    private var exportButtonTitle: String {
        "Export PDF"
    }

    private func handleAddPageTapped() {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return
        }

        activateSelectTool(clearsMeasureSelection: true)
        runEditorOperation("Adding page...") {
            selectedMeasureID = chart.appendPage()
        }
    }

    private var personalPDFExportContext: ChartPDFExportContext {
        .personalChart(entitlements: store.entitlements)
    }

    private func handleExportTapped() {
        let chartToExport = chart
        let exportContext = personalPDFExportContext
        isExporting = true
        let exportStartedAt = Date()

        Task {
            do {
                let exportedPDF = try await exporter.exportPDF(for: chartToExport, context: exportContext)
                try await MainActor.run {
                    let libraryPDF = try pdfLibraryStore.save(exportedPDF, source: .chartExport)
                    activeSheet = .export(libraryPDF)
                    isExporting = false
                    completeEditorGuidedTourStep(.export)
                    IChartTelemetry.record(
                        "pdf.export_succeeded",
                        properties: [
                            "duration_ms": .double(Date().timeIntervalSince(exportStartedAt) * 1_000)
                        ]
                    )
                }
            } catch {
                await MainActor.run {
                    exportAlertMessage = "Couldn’t generate the PDF right now. \(error.localizedDescription)"
                    showingExportAlert = true
                    isExporting = false
                    IChartTelemetry.record(
                        "pdf.export_failed",
                        properties: [
                            "duration_ms": .double(Date().timeIntervalSince(exportStartedAt) * 1_000),
                            "error_code": .string("export_error")
                        ]
                    )
                }
            }
        }
    }

    private var allowsUserFacingRhythmNoteEditing: Bool {
        RhythmRecognitionOverhaulGate.shipsDedicatedRhythmTool
            && chart.layoutStyle.profile.allowsUserFacingRhythmNoteEditing
    }

    private var selectedRhythmActionMeasureID: UUID? {
        selectedNoteSelection?.measureID ?? selectedMeasureID
    }

    private var canClearRenderedRhythmAtSelectedMeasure: Bool {
        guard isDedicatedRhythmToolAvailable,
              let measureID = selectedRhythmActionMeasureID,
              let measure = chart.measure(id: measureID) else {
            return false
        }

        return measure.rhythmMap != nil || measure.handwrittenRhythmicNotationData != nil
    }

    private static func chordTelemetryProperties(
        confirmation: PendingChordInkConfirmation,
        resolution _: ChordEntryDiagnosticResolution,
        errorCode: String? = nil
    ) -> IChartTelemetryProperties {
        var properties: IChartTelemetryProperties = [
            "error_code": .string(errorCode ?? "recognition_failed")
        ]
        if let timing = confirmation.recognitionTiming {
            properties["duration_ms"] = .double(timing.recognitionMilliseconds)
        }
        return properties
    }

    private var repeatSpansAtSelectedBoundary: [RoadmapObject] {
        guard let measureID = selectedMeasureID else { return [] }
        return chart.repeatSpanIDs(attachedTo: measureID).compactMap { chart.roadmapObject(id: $0) }
    }

    private var endingSpansAtSelectedMeasure: [RoadmapObject] {
        let endings = chart.roadmapObjects.filter { $0.type.isEnding }
        guard !endings.isEmpty, let measureID = selectedMeasureID else { return [] }

        let measureOffsets = Dictionary(
            chart.measures.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        guard let selectedOffset = measureOffsets[measureID] else { return [] }
        return endings.filter { ending in
            guard let start = measureOffsets[ending.startMeasureID],
                  let end = measureOffsets[ending.endMeasureID ?? ending.startMeasureID] else { return false }
            return (min(start, end)...max(start, end)).contains(selectedOffset)
        }
    }

    private func repeatTargetTitle(for target: RoadmapObject) -> String {
        let name = target.type.isEnding ? target.resolvedEndingDisplayText : "Repeat"
        let measureIDs = chart.measures.map(\.id)
        guard let start = measureIDs.firstIndex(of: target.startMeasureID),
              let end = measureIDs.firstIndex(of: target.endMeasureID ?? target.startMeasureID) else { return name }
        let range = start == end ? "Measure \(start + 1)" : "Measures \(min(start, end) + 1)–\(max(start, end) + 1)"
        let title = "\(name) · \(range)"
        return target.type.isEnding ? "\(title) · \(target.resolvedEndingEndStyle.displayText)" : title
    }

    private var canInsertSystemBreakBeforeSelectedMeasure: Bool {
        guard let targetMeasureID = resolvedMeasureActionTargetID() else {
            return false
        }

        return chart.canInsertSystemBreak(before: targetMeasureID)
    }

    private var canRemoveCueTextAtSelectedMeasure: Bool {
        guard let targetMeasureID = selectedTextMeasureID else {
            return false
        }

        return !chart.cueTextIDs(attachedTo: targetMeasureID).isEmpty
    }

    private var selectedCueText: CueText? {
        selectedCueTextID.flatMap { chart.cueText(id: $0) }
    }

    private var showingCueTextEntry: Bool { cueTextEntryRequest != nil }

    private var selectedTextMeasureID: UUID? {
        selectedMeasureID.flatMap { chart.measure(id: $0)?.id }
    }

    private var cueTextPlacementPreview: EditorCueTextPlacementPreview? {
        if let request = cueTextEntryRequest, request.chartID == chart.id, request.cueTextID == nil {
            return request.placement
        }
        guard canvasMode == .textEdit, selectedCueText == nil, let measureID = selectedTextMeasureID else { return nil }
        if let cueTextPlacement, cueTextPlacement.measureID == measureID { return cueTextPlacement }
        return EditorCueTextPlacementPreview(measureID: measureID, position: nil, beatFraction: nil)
    }

    private var selectedRoadmapMarker: RoadmapObject? {
        selectedRoadmapMarkerID.flatMap { chart.roadmapObject(id: $0) }
    }

    private var selectedEndingSpan: RoadmapObject? {
        guard let id = selectedEndingSpanID, let ending = chart.roadmapObject(id: id), ending.type.isEnding else { return nil }
        return ending
    }

    private var selectedChord: ChordEvent? {
        selectedChordID.flatMap { chart.chordEvent(id: $0) }
    }

    private var canResetSelectedChordWidth: Bool {
        selectedChord.map { EditorChordWidthAdjustmentPolicy.canResetWidth(of: $0) } ?? false
    }

    private var canDeleteSelectedCommittedChordBarline: Bool {
        guard let selectedCommittedBarlineMeasureID else {
            return false
        }

        return chart.canDeleteCommittedChordBarline(after: selectedCommittedBarlineMeasureID)
    }

    private var sourceMeasureWidthsForStructuralEdit: [UUID: Double] {
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: latestEditorContentSize)
        return layout.systems.flatMap(\.measures).reduce(into: [:]) { widths, measure in
            guard let id = measure.sourceMeasureID else { return }
            let width = chart.layoutStyle == .simpleChordSheet ? measure.frame.width : measure.staffFrame.width
            if width.isFinite, width > 0 { widths[id] = Double(width) }
        }
    }

    private var canShrinkSelectedCueText: Bool {
        guard let selectedCueText else {
            return false
        }

        return selectedCueText.scale > CueText.minimumScale
    }

    private var canGrowSelectedCueText: Bool {
        guard let selectedCueText else {
            return false
        }

        return selectedCueText.scale < CueText.maximumScale
    }

    private var canShrinkSelectedRoadmapMarker: Bool {
        guard let selectedRoadmapMarker else {
            return false
        }

        return selectedRoadmapMarker.resolvedScale > RoadmapObject.minimumScale
    }

    private var canGrowSelectedRoadmapMarker: Bool {
        guard let selectedRoadmapMarker else {
            return false
        }

        return selectedRoadmapMarker.resolvedScale < RoadmapObject.maximumScale
    }

    private var canDeleteSelectedMeasure: Bool {
        guard let targetMeasureID = resolvedMeasureActionTargetID() else {
            return false
        }

        return chart.canDeleteMeasure(id: targetMeasureID)
    }

    private var canStartMeasureDeletionRange: Bool {
        guard let measureID = resolvedMeasureActionTargetID() else { return false }
        return chart.canDeleteMeasures(from: measureID, through: measureID)
    }

    private var measureDeletionSlotResetsBarline: Bool {
        guard let measureID = pendingDeleteStartMeasureID ?? resolvedMeasureActionTargetID() else { return false }
        return chart.deletingMeasureResetsBarline(id: measureID)
    }

    private var canDeleteThroughSelectedMeasure: Bool {
        guard let pendingDeleteStartMeasureID,
              let targetMeasureID = resolvedMeasureActionTargetID() else {
            return false
        }

        return chart.canDeleteMeasures(from: pendingDeleteStartMeasureID, through: targetMeasureID)
    }

    private var measureLayoutTargetID: UUID? {
        switch canvasMode {
        case .browse:
            guard !hasSelectedRenderedObject, let selectedMeasureID,
                  chart.measure(id: selectedMeasureID) != nil else { return nil }
            return selectedMeasureID
        case .measureEdit:
            return resolvedMeasureActionTargetID()
        default:
            return nil
        }
    }

    private var measureLayoutUnavailableReason: String? {
        if isPresentingEditorPanel {
            return "Close the editor panel to change the layout."
        }
        if isMeasureDeleteContinuationActive {
            return "Finish or cancel the deletion range first."
        }
        if canvasMode != .browse && canvasMode != .measureEdit {
            return "Switch to Select or Measures to change the layout."
        }
        return nil
    }

    private func measureLayoutActions(pageSize: CGSize, inLeftMargin: Bool) -> some View {
        let chartID = chart.id
        let measureID = measureLayoutTargetID
        let reason = measureLayoutUnavailableReason
        let layout = measureID.map { _ in canvasGeometryCache.pageLayout(for: chart, pageSize: pageSize) }
        let onlyMeasureInRow = chart.layoutStyle == .simpleChordSheet && layout?.systems.contains {
            $0.measures.count == 1 && $0.measures.first?.sourceMeasureID == measureID
        } == true

        let options = MeasureLayoutAction.allCases.map { action in
            let availability: MeasureLayoutActionAvailability
            if let reason {
                availability = .unavailable(reason)
            } else if let layout, let measureID {
                availability = MeasureLayoutActionGuidance.availability(for: action, chart: chart,
                    measureID: measureID, pageLayout: layout)
            } else {
                availability = .unavailable("Select a measure first.")
            }
            return MeasureLayoutActionOption(action: action, availability: availability,
                isOnlyMeasureInRow: onlyMeasureInRow)
        }

        return MeasureLayoutActionsView(options: options, inLeftMargin: inLeftMargin) { action in
            handleMeasureLayoutAction(action, chartID: chartID, measureID: measureID, pageSize: pageSize)
        } sidebarActions: {
            sidebarToolActions
        }
    }

    private var sidebarMeasureTargetID: UUID? {
        guard let selectedMeasureID, chart.measure(id: selectedMeasureID) != nil else { return nil }
        return selectedMeasureID
    }

    @ViewBuilder
    private var sidebarToolActions: some View {
        let isChoosingRepeatEnd = usesQuickActionsForRepeatEnd
        let shortcutsDisabled = isPresentingEditorPanel || isMeasureDeleteContinuationActive
        activeToolButton(
            title: isChoosingRepeatEnd ? "End Repeat" : "Start Repeat",
            systemImage: nil,
            isSelected: isChoosingRepeatEnd,
            isDisabled: shortcutsDisabled || pendingEndingType != nil
                || (pendingRepeatStart != nil && !isChoosingRepeatEnd) || resolvedMeasureActionTargetID() == nil,
            sizingLabel: (isChoosingRepeatEnd ? "Start Repeat" : "End Repeat", nil),
            fillsAvailableWidth: true,
            showsActionName: true
        ) {
            if isChoosingRepeatEnd {
                handleEndRepeatHere()
            } else {
                handleStartRepeatHere(fromQuickActions: true)
            }
        }
        .accessibilityHint(isChoosingRepeatEnd
            ? "Finish the repeat at the selected measure."
            : "Start a repeat at the selected measure.")
        .accessibilityIdentifier("editor-sidebar-repeat")

        ForEach(EditorCommandLayoutPolicy.sidebarDestinations(
            includesDedicatedRhythmTool: isDedicatedRhythmToolAvailable
        )) { destination in
            sidebarToolButton(for: destination, isDisabled: shortcutsDisabled)
        }
    }

    @ViewBuilder
    private func sidebarToolButton(for destination: EditorCommandDestination, isDisabled: Bool) -> some View {
        let isSelected = EditorCommandLayoutPolicy.sidebarDestination(for: canvasMode) == destination
        switch destination {
        case .text:
            activeToolButton(title: "Add Text", systemImage: nil, isSelected: isSelected,
                isTourHighlighted: isTextTourSectionActive, isDisabled: isDisabled,
                fillsAvailableWidth: true, action: handleTextToolTapped)
                .accessibilityIdentifier("editor-sidebar-text")
        case .formMarkers:
            activeToolButton(title: "Form Markers", systemImage: nil, isSelected: isSelected,
                isDisabled: isDisabled, fillsAvailableWidth: true, action: handleFormMarkerToolTapped)
                .accessibilityIdentifier("editor-sidebar-form-markers")
        case .timeSignature:
            activeToolButton(title: "Time Signature", systemImage: nil, isSelected: isSelected,
                isDisabled: isDisabled, fillsAvailableWidth: true, action: handleTimeSignatureTabTapped)
                .accessibilityIdentifier("editor-sidebar-time-signature")
        case .rhythm:
            activeToolButton(title: "Rhythm", systemImage: nil, isSelected: isSelected,
                isDisabled: isDisabled, fillsAvailableWidth: true, action: handleRhythmicNotationTabTapped)
                .accessibilityIdentifier("editor-sidebar-rhythm")
        default:
            EmptyView()
        }
    }

    private func handleMeasureLayoutAction(
        _ action: MeasureLayoutAction, chartID: UUID, measureID: UUID?, pageSize: CGSize
    ) {
        guard chart.hasCompletedInitialSetup, chartID == chart.id,
              measureLayoutUnavailableReason == nil,
              let measureID, measureID == measureLayoutTargetID else { return }
        let layout = canvasGeometryCache.pageLayout(for: chart, pageSize: pageSize)
        guard MeasureLayoutActionGuidance.availability(for: action, chart: chart,
            measureID: measureID, pageLayout: layout).isEnabled else { return }

        switch action {
        case .startNewRow:
            guard chart.insertSystemBreak(before: measureID) else { return }
            completeEditorGuidedTourStep(.shapeForm)
        case .joinRowAbove, .moveToRowBelow:
            let direction: LeadSheetRowMoveDirection = action == .joinRowAbove ? .above : .below
            guard let plan = try? LeadSheetAdjacentRowMovePolicy.plan(
                for: measureID, direction: direction, in: layout, chart: chart
            ).get(), plan.apply(to: &chart) else { return }
            completeEditorGuidedTourStep(.shapeForm)
        case .evenRowWidths:
            equalizeMeasureWidths(containing: measureID, pageLayout: layout)
        case .mergeWithNext:
            var updatedChart = chartPreservingVisibleSimpleArticulations()
            guard updatedChart.joinMeasure(after: measureID,
                sourceMeasureWidths: sourceMeasureWidthsForStructuralEdit) else { return }
            chart = updatedChart
            clearPendingMeasureStackState()
        }
        selectedMeasureID = measureID
    }

    @discardableResult
    private func enterMeasureEditMode() -> Bool {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return false
        }

        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        clearPendingRepeatState()
        if selectedMeasureID == nil {
            selectedMeasureID = chart.resolvedAuthoringMeasureID()
        }
        canvasMode = .measureEdit
        return true
    }

    private func handleMeasureEditRequested() {
        if canvasMode == .measureEdit {
            activateSelectTool()
            return
        }

        _ = enterMeasureEditMode()
    }

    private func equalizeMeasureWidths(containing measureID: UUID, pageLayout: LeadSheetPageLayout) {
        if chart.usesPaperMeasureLayout {
            _ = chart.equalizePaperRow(containing: measureID)
            return
        }
        if chart.measure(id: measureID)?.rhythmFittedRowID != nil,
           let row = rhythmRowLayout(containing: measureID),
           chart.fitRhythmMeasureRows([row.measureIDs], availableWidths: [row.availableWidth]) {
            return
        }

        guard let system = pageLayout.systems.first(where: { system in
            system.measures.contains { $0.sourceMeasureID == measureID }
        }) else { return }

        let widths: [UUID: CGFloat]
        switch chart.layoutStyle {
        case .simpleChordSheet:
            widths = LeadSheetSimpleChordRowEqualizationPolicy.manualLayoutWidths(
                for: system, in: pageLayout, chart: chart)
        case .rhythmSectionSheet:
            widths = LeadSheetRhythmSectionRowEqualizationPolicy.manualLayoutWidths(
                for: system, in: pageLayout, chart: chart)
        case .leadSheet:
            return
        }

        for (id, width) in widths {
            _ = chart.setMeasureManualLayoutWidth(width, for: id)
        }
    }

    @discardableResult
    private func enterRepeatEditMode() -> Bool {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return false
        }

        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        if selectedMeasureID == nil {
            selectedMeasureID = chart.resolvedAuthoringMeasureID()
        }
        canvasMode = .repeatEdit
        return true
    }

    private func handleRepeatToolTapped() {
        if canvasMode == .repeatEdit {
            activateSelectTool()
            return
        }

        _ = enterRepeatEditMode()
    }

    private func handleAddMeasureAtBeginning() {
        let firstRhythmRow = chart.measures.first.flatMap { rhythmRowLayout(containing: $0.id) }
        guard enterMeasureEditMode() else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        if let row = firstRhythmRow {
            selectedMeasureID = chart.insertMeasure(inRhythmRow: row.measureIDs, availableWidth: row.availableWidth)
        } else {
            selectedMeasureID = chart.insertMeasureAtBeginning()
        }
        completeEditorGuidedTourStep(.shapeForm)
    }

    private func rhythmRowLayout(containing measureID: UUID) -> (measureIDs: [UUID], availableWidth: CGFloat)? {
        guard chart.layoutStyle == .rhythmSectionSheet else { return nil }
        let pageLayout = canvasGeometryCache.pageLayout(for: chart, pageSize: latestEditorContentSize)
        guard let row = pageLayout.systems.first(where: { system in
            system.measures.contains { $0.sourceMeasureID == measureID }
        }) else { return nil }
        return (row.measures.compactMap(\.sourceMeasureID),
            LeadSheetPageLayoutEngine.rhythmSectionAvailableRowWidth(for: row, in: pageLayout))
    }

    private func handleAddMeasureAfterSelected() {
        handleAddMeasureAfterSelected(barlineAfter: .single)
    }

    private func handleAddMeasureStackAfterSelectedRequested() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard enterMeasureEditMode(),
              let targetMeasureID else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedMeasureID = targetMeasureID
        pendingMeasureStackInsertion = PendingMeasureStackInsertion(
            chartID: chart.id, anchorMeasureID: targetMeasureID,
            closingRepeatID: chart.closingRepeatSpans(at: targetMeasureID).first?.id)
    }

    private func handleMeasureStackInsertionAccepted(
        _ measureCount: Int,
        placement: MeasureStackPlacement,
        insertion: PendingMeasureStackInsertion
    ) {
        pendingMeasureStackInsertion = nil
        guard chart.id == insertion.chartID,
              chart.closingRepeatSpans(at: insertion.anchorMeasureID).first?.id == insertion.closingRepeatID,
              let insertedMeasureIDs = chart.insertMeasureStackAfterForEditing(
                insertion.anchorMeasureID, count: measureCount,
                extendingRepeat: placement == .insideRepeat ? insertion.closingRepeatID : nil
              ) else {
            return
        }

        selectedMeasureID = insertedMeasureIDs.last ?? insertion.anchorMeasureID
        completeEditorGuidedTourStep(.shapeForm)
    }

    private func handleAddDoubleBarlineMeasure() {
        handleAddMeasureAfterSelected(barlineAfter: .double)
    }

    private func handleAddMeasureAfterSelected(barlineAfter: BarlineType, extendingRepeat repeatID: UUID? = nil) {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard enterMeasureEditMode() else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        guard let targetMeasureID else {
            if repeatID == nil {
                selectedMeasureID = chart.appendMeasure(barlineAfter: barlineAfter)
            }
            return
        }

        guard let insertedMeasureID = chart.insertOneMeasureAfterForEditing(
            targetMeasureID, barlineAfter: barlineAfter, extendingRepeat: repeatID,
            rhythmRow: rhythmRowLayout(containing: targetMeasureID)
        ) else { return }
        selectedMeasureID = insertedMeasureID

        switch barlineAfter {
        case .single:
            completeEditorGuidedTourStep(.shapeForm)
        case .double:
            completeEditorGuidedTourStep(.shapeForm)
        case .final:
            break
        }
    }

    private func requestSingleMeasureDeletion() {
        guard canvasMode == .measureEdit, !isMeasureDeleteContinuationActive,
              let measureID = resolvedMeasureActionTargetID(),
              let index = chart.measures.firstIndex(where: { $0.id == measureID }),
              chart.canDeleteMeasure(id: measureID) else { return }
        pendingSingleMeasureDeletion = MeasureDeletionRequest(
            chartID: chart.id,
            measureID: measureID,
            measureNumber: index + 1,
            resetsBarline: chart.deletingMeasureResetsBarline(id: measureID)
        )
    }

    private func handleDeleteSelectedMeasure(_ request: MeasureDeletionRequest) {
        guard canvasMode == .measureEdit, chart.id == request.chartID,
              resolvedMeasureActionTargetID() == request.measureID,
              chart.deletingMeasureResetsBarline(id: request.measureID) == request.resetsBarline else { return }

        let nextSelectionID = request.resetsBarline
            ? request.measureID : neighboringSelectionAfterDeletingMeasure(request.measureID)
        var updatedChart = chartPreservingVisibleSimpleArticulations()
        guard updatedChart.deleteMeasure(id: request.measureID) else { return }
        chart = updatedChart

        clearPendingMeasureStackState()
        selectedMeasureID = nextSelectionID.flatMap { chart.measure(id: $0)?.id }
            ?? chart.resolvedAuthoringMeasureID()
        completeEditorGuidedTourStep(.shapeForm)
    }

    private func handleStartDeleteRangeHere() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard enterMeasureEditMode(),
              let targetMeasureID else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = targetMeasureID
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedMeasureID = targetMeasureID
    }

    private func handleDeleteThroughHere() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        let nextSelectionID = pendingDeleteStartMeasureID.flatMap { startID in
            targetMeasureID.flatMap { endID in
                neighboringSelectionAfterDeletingMeasureRange(startMeasureID: startID, endMeasureID: endID)
            }
        }
        var updatedChart = chartPreservingVisibleSimpleArticulations()
        guard enterMeasureEditMode(),
              let pendingDeleteStartMeasureID,
              let targetMeasureID,
              updatedChart.deleteMeasures(from: pendingDeleteStartMeasureID, through: targetMeasureID) else {
            return
        }
        chart = updatedChart

        clearPendingMeasureStackState()
        selectedMeasureID = nextSelectionID.flatMap { chart.measure(id: $0)?.id }
            ?? chart.resolvedAuthoringMeasureID()
        completeEditorGuidedTourStep(.shapeForm)
    }

    private func handleMeasureRangeDeleteTapped() {
        if pendingDeleteStartMeasureID == nil {
            guard canStartMeasureDeletionRange else { return }
            handleStartDeleteRangeHere()
        } else {
            handleDeleteThroughHere()
        }
    }

    private func clearPendingMeasureDeleteState() {
        pendingDeleteStartMeasureID = nil
    }

    private func handleRepeatSelectedMeasure() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard enterRepeatEditMode(),
              let targetMeasureID,
              chart.addRepeatSpan(startMeasureID: targetMeasureID, endMeasureID: targetMeasureID) != nil else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedMeasureID = targetMeasureID
    }

    private func handleStartRepeatHere(fromQuickActions: Bool) {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard enterRepeatEditMode(),
              let targetMeasureID else {
            return
        }

        pendingRepeatStart = PendingRepeatStart(measureID: targetMeasureID, fromQuickActions: fromQuickActions)
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedMeasureID = targetMeasureID
    }

    private func handleEndRepeatHere() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard enterRepeatEditMode(),
              let repeatStartMeasureID = pendingRepeatStart?.measureID,
              let targetMeasureID,
              let orderedBoundaryIDs = orderedRepeatBoundaryIDs(
                startMeasureID: repeatStartMeasureID,
                endMeasureID: targetMeasureID
              ),
              chart.addRepeatSpan(
                startMeasureID: orderedBoundaryIDs.start,
                endMeasureID: orderedBoundaryIDs.end
              ) != nil else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedMeasureID = targetMeasureID
    }

    private func requestRepeatTargetAction(_ operation: RepeatTargetOperation) {
        guard canvasMode == .repeatEdit, !isPlacingRepeatBoundary,
              let measureID = selectedMeasureID, chart.measure(id: measureID) != nil else { return }
        let targets = repeatTargets(for: operation)
        guard let first = targets.first else { return }
        let request = RepeatTargetChoice(operation: operation, chartID: chart.id, measureID: measureID, targets: targets)
        if targets.count == 1 {
            applyRepeatTargetAction(request, targetID: first.id)
        } else {
            repeatTargetChoice = request
        }
    }

    private func repeatTargets(for operation: RepeatTargetOperation) -> [RoadmapObject] {
        operation == .removeRepeat ? repeatSpansAtSelectedBoundary : endingSpansAtSelectedMeasure
    }

    private func applyRepeatTargetAction(
        _ request: RepeatTargetChoice,
        targetID: UUID,
        confirmedEndingRemoval: Bool = false
    ) {
        guard chart.id == request.chartID, selectedMeasureID == request.measureID,
              canvasMode == .repeatEdit, !isPlacingRepeatBoundary,
              let target = repeatTargets(for: request.operation).first(where: { $0.id == targetID }) else { return }

        switch request.operation {
        case .removeRepeat:
            _ = chart.deleteRoadmapObject(target.id)
        case .editEnding:
            endingEditorRequest = EndingEditorRequest(ending: target)
        case .removeEnding:
            if confirmedEndingRemoval {
                _ = chart.deleteRoadmapObject(target.id)
            } else {
                repeatEndingToRemove = target
            }
        }
    }

    private func handleRepeatActiveEndingTapped(_ type: RoadmapType) {
        if pendingEndingType == type {
            handleEndEndingHere()
        } else {
            handleStartEndingHere(type)
        }
    }

    private func clearPendingRepeatState() {
        pendingRepeatStart = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
    }

    private func handleEndingSelectedMeasure(_ type: RoadmapType) {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard type.isEnding,
              enterRepeatEditMode(),
              let targetMeasureID else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedMeasureID = targetMeasureID
        presentNewEndingEditor(type: type, startMeasureID: targetMeasureID, endMeasureID: targetMeasureID)
    }

    private func handleStartEndingHere(_ type: RoadmapType) {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard type.isEnding,
              enterRepeatEditMode(),
              let targetMeasureID else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = targetMeasureID
        pendingEndingType = type
        selectedMeasureID = targetMeasureID
    }

    private func handleEndEndingHere() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard enterRepeatEditMode(),
              let endingStartMeasureID = pendingEndingStartMeasureID,
              let pendingEndingType,
              let targetMeasureID,
              let orderedBoundaryIDs = orderedRepeatBoundaryIDs(
                startMeasureID: endingStartMeasureID,
                endMeasureID: targetMeasureID
              ) else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        self.pendingEndingType = nil
        selectedMeasureID = targetMeasureID
        presentNewEndingEditor(
            type: pendingEndingType,
            startMeasureID: orderedBoundaryIDs.start,
            endMeasureID: orderedBoundaryIDs.end
        )
    }

    private func openEndingPreset(_ type: RoadmapType) {
        guard let measureID = resolvedMeasureActionTargetID() else { return }
        presentNewEndingEditor(type: type, startMeasureID: measureID, endMeasureID: measureID)
    }

    private func handleCustomEndingTapped() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard chart.hasCompletedInitialSetup, let targetMeasureID else {
            if !chart.hasCompletedInitialSetup { showingSetupSheet = true }
            return
        }
        activateSelectTool()
        selectedMeasureID = targetMeasureID
        endingEditorRequest = EndingEditorRequest(startMeasureID: targetMeasureID)
    }

    private func presentEndingEditor(endingID: UUID) {
        guard chart.hasCompletedInitialSetup,
              let ending = chart.roadmapObject(id: endingID), ending.type.isEnding else {
            return
        }
        activateSelectTool()
        selectedMeasureID = ending.startMeasureID
        selectedEndingSpanID = endingID
        endingEditorRequest = EndingEditorRequest(ending: ending)
    }

    private func presentNewEndingEditor(type: RoadmapType, startMeasureID: UUID, endMeasureID: UUID) {
        guard chart.hasCompletedInitialSetup,
              type.isEnding,
              chart.measure(id: startMeasureID) != nil,
              chart.measure(id: endMeasureID) != nil else { return }
        activateSelectTool()
        selectedMeasureID = startMeasureID
        endingEditorRequest = EndingEditorRequest(preset: type, startMeasureID: startMeasureID, endMeasureID: endMeasureID)
    }

    private func handleEndingEditorDismissed() {
        let endingID = selectedEndingSpanID ?? endingEditorRequest?.endingID
        endingEditorRequest = nil
        if canvasMode == .repeatEdit {
            selectedEndingSpanID = nil
            return
        }
        activateSelectTool()
        if let endingID, let ending = chart.roadmapObject(id: endingID), ending.type.isEnding {
            selectedEndingSpanID = endingID
            selectedMeasureID = ending.startMeasureID
        }
    }

    private func handleAddPointRoadmapMarker(_ type: RoadmapType, at explicitMeasureID: UUID? = nil) {
        let targetMeasureID = explicitMeasureID ?? resolvedMeasureActionTargetID()
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return
        }
        guard type.isPointMarker,
              let targetMeasureID,
              chart.measure(id: targetMeasureID) != nil,
              let markerID = chart.addPointRoadmapMarker(type, anchorMeasureID: targetMeasureID) else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedCueTextID = nil
        selectedMeasureID = targetMeasureID
        selectedRoadmapMarkerID = markerID
        selectedEndingSpanID = nil
        canvasMode = .browse
    }

    private func handleAddCueText(position: CuePosition) {
        guard chart.hasCompletedInitialSetup,
              let targetMeasureID = selectedTextMeasureID else {
            if !chart.hasCompletedInitialSetup {
                showingSetupSheet = true
            }
            return
        }

        let placement = cueTextPlacement.flatMap { $0.measureID == targetMeasureID ? $0 : nil }
            ?? EditorCueTextPlacementPreview(measureID: targetMeasureID, position: nil, beatFraction: nil)
        guard let request = EditorCueTextEntryRequest.adding(in: chart, placement: placement,
            position: position, callerTool: canvasMode == .browse ? .select : .text) else { return }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        selectedMeasureID = targetMeasureID
        cueTextDraft = request.initialText
        cueTextDraftScale = request.initialScale
        cueTextDraftFormatting = request.initialFormatting
        cueTextEntryRequest = request
    }

    private func handleCueTextEntryAccepted() {
        guard let request = cueTextEntryRequest,
              let cueTextID = request.apply(text: cueTextDraft, scale: cueTextDraftScale,
                formatting: cueTextDraftFormatting, to: &chart),
              let cue = chart.cueText(id: cueTextID) else { return }
        selectedMeasureID = cue.anchorMeasureID
        selectedCueTextID = cueTextID
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        if request.cueTextID == nil { completeEditorGuidedTourStep(.addCue) }
        clearPendingCueTextEntry()
    }

    private func handleRemoveCueTextsAtSelectedMeasure() {
        let shouldStayInTextMode = canvasMode == .textEdit
        guard chart.hasCompletedInitialSetup,
              let targetMeasureID = selectedTextMeasureID,
              chart.deleteCueTexts(attachedTo: targetMeasureID) > 0 else {
            return
        }

        pendingDeleteStartMeasureID = nil
        selectedCueTextID = nil
        selectedMeasureID = targetMeasureID
        canvasMode = shouldStayInTextMode ? .textEdit : .browse
    }

    private func handleCueTextEditRequestedFromCanvas(_ cueTextID: UUID) {
        beginCueTextEdit(cueTextID)
    }

    private func handleEditSelectedCueText() {
        guard let selectedCueTextID else {
            return
        }

        beginCueTextEdit(selectedCueTextID)
    }

    private func beginCueTextEdit(_ cueTextID: UUID) {
        guard let request = EditorCueTextEntryRequest.editing(in: chart, cueTextID: cueTextID,
            callerTool: canvasMode == .browse ? .select : .text) else {
            return
        }

        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        pendingMeasureStackInsertion = nil
        selectedCueTextID = cueTextID
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        selectedMeasureID = request.placement.measureID
        selectedNoteSelection = nil
        cueTextDraft = request.initialText
        cueTextDraftScale = request.initialScale
        cueTextDraftFormatting = request.initialFormatting
        cueTextEntryRequest = request
    }

    private func resizeSelectedCueText(by scaleDelta: Double) {
        let shouldStayInBrowse = canvasMode == .browse
        guard let selectedCueTextID,
              chart.resizeCueText(selectedCueTextID, byScaleDelta: scaleDelta),
              let cueText = chart.cueText(id: selectedCueTextID) else {
            return
        }

        selectedMeasureID = cueText.anchorMeasureID
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        canvasMode = shouldStayInBrowse ? .browse : .textEdit
    }

    private func resizeSelectedRoadmapMarker(by scaleDelta: Double) {
        guard let selectedRoadmapMarkerID,
              chart.resizePointRoadmapMarker(selectedRoadmapMarkerID, byScaleDelta: scaleDelta),
              let marker = chart.roadmapObject(id: selectedRoadmapMarkerID) else {
            return
        }

        selectedMeasureID = marker.startMeasureID
        selectedCueTextID = nil
        canvasMode = .browse
    }

    private func deleteSelectedCueText() {
        guard let selectedCueTextID,
              let cueText = chart.cueText(id: selectedCueTextID),
              chart.deleteCueText(selectedCueTextID) else {
            return
        }

        selectedMeasureID = cueText.anchorMeasureID
        self.selectedCueTextID = nil
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        canvasMode = .browse
    }

    private func deleteSelectedRoadmapMarker() {
        guard let selectedRoadmapMarkerID,
              let marker = chart.roadmapObject(id: selectedRoadmapMarkerID),
              chart.deleteRoadmapObject(selectedRoadmapMarkerID) else {
            return
        }

        selectedMeasureID = marker.startMeasureID
        self.selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        selectedCueTextID = nil
        canvasMode = .browse
    }

    private func handleCorrectSelectedChord() {
        guard let selectedChordID else {
            return
        }

        handleChordCorrectionRequested(selectedChordID)
    }

    private func resetSelectedChordWidth() {
        guard let selectedChordID else { return }
        _ = EditorChordWidthAdjustmentPolicy.resetWidth(
            for: selectedChordID, in: &chart, pageSize: latestEditorContentSize
        )
    }

    private func deleteSelectedChord() {
        guard let selectedChordID else {
            return
        }

        let sourceMeasureID = chart.measureContainingChordEvent(id: selectedChordID)?.id
        var updatedChart = chartPreservingVisibleSimpleArticulations()
        guard updatedChart.deleteChordEvent(selectedChordID) else {
            return
        }
        chart = updatedChart

        self.selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedMeasureID = sourceMeasureID ?? selectedMeasureID
        canvasMode = .browse
    }

    private func deleteSelectedCommittedChordBarline() {
        var updatedChart = chartPreservingVisibleSimpleArticulations()
        guard let selectedCommittedBarlineMeasureID,
              updatedChart.deleteCommittedChordBarline(after: selectedCommittedBarlineMeasureID,
                sourceMeasureWidths: sourceMeasureWidthsForStructuralEdit) else {
            self.selectedCommittedBarlineMeasureID = nil
            return
        }
        chart = updatedChart

        selectedMeasureID = selectedCommittedBarlineMeasureID
        self.selectedCommittedBarlineMeasureID = nil
        selectedChordID = nil
        selectedCueTextID = nil
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        canvasMode = .browse
    }

    private func chartPreservingVisibleSimpleArticulations() -> Chart {
        guard chart.layoutStyle == .simpleChordSheet, !chart.freeInkArticulations.isEmpty else { return chart }
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: latestEditorContentSize)
        return FreeInkArticulationPlacement.preservingVisiblePagePoints(in: chart, pageLayout: layout)
    }

    private func clearPendingCueTextEntry() {
        let callerTool = cueTextEntryRequest?.callerTool
        cueTextDraft = ""
        cueTextEntryRequest = nil
        if let callerTool { canvasMode = callerTool == .select ? .browse : .textEdit }
    }

    private func clearPendingMeasureStackState() {
        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        pendingMeasureStackInsertion = nil
        cueTextEntryRequest = nil
        cueTextDraft = ""
        pendingTimeSignaturePlacement = nil
        selectedNoteSelection = nil
    }

    private func clearSelectedCanvasObjectIDs() {
        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedCueTextID = nil
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
    }

    private func handleTextToolTapped() {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return
        }

        if canvasMode == .textEdit {
            activateSelectTool()
            return
        }

        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        selectedNoteSelection = nil
        selectedMeasureID = selectedTextMeasureID
        clearSelectedCanvasObjectIDs()
        if cueTextPlacement?.measureID != selectedMeasureID { cueTextPlacement = nil }
        canvasMode = .textEdit
    }

    private func handleFormMarkerToolTapped() {
        let target = resolvedMeasureActionTargetID()
        let wasActive = canvasMode == .formMarkerEdit
        activateSelectTool()
        guard !wasActive else { return }

        selectedMeasureID = target
        canvasMode = .formMarkerEdit
    }

    private func handleTimeSignatureTabTapped() {
        let target = resolvedMeasureActionTargetID()
        let wasActive = canvasMode == .timeSignatureEdit
        activateSelectTool()
        guard !wasActive else { return }

        selectedMeasureID = target
        canvasMode = .timeSignatureEdit
    }

    private func handleRhythmicNotationTabTapped() {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return
        }
        guard isDedicatedRhythmToolAvailable else {
            activateFreeHandForRetiredRhythmTool()
            return
        }

        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        selectedNoteSelection = nil
        latestRhythmPreview = nil
        rhythmPreviewConfirmationRequestID = nil

        if canvasMode == .rhythmicNotationEdit {
            activateSelectTool()
            return
        }

        inkToolMode = .write
        selectedMeasureID = resolvedMeasureActionTargetID()
        canvasMode = .rhythmicNotationEdit
    }

    private func handleRhythmicNotationPreviewChanged(_ preview: LeadSheetRhythmicNotationPreviewState?) {
        latestRhythmPreview = preview
    }

    private func handleClearRenderedRhythmAtSelectedMeasure() {
        guard let measureID = selectedRhythmActionMeasureID else {
            noteEditErrorMessage = "Select a measure with rendered rhythm first."
            showingNoteEditError = true
            return
        }

        clearRenderedRhythm(in: measureID)
    }

    @discardableResult
    private func clearRenderedRhythm(in measureID: UUID) -> Bool {
        guard isDedicatedRhythmToolAvailable else {
            noteEditErrorMessage = "Use Free Ink for page-level handwritten rhythm notes in this version."
            showingNoteEditError = true
            return false
        }

        var updatedChart = chart
        guard updatedChart.clearMeasureRhythmicNotation(for: measureID, clearRhythmMap: true) else {
            noteEditErrorMessage = "There is no rendered rhythm to clear in that measure."
            showingNoteEditError = true
            return false
        }

        chart = updatedChart
        selectedMeasureID = measureID
        selectedNoteSelection = nil
        latestRhythmPreview = nil
        rhythmPreviewConfirmationRequestID = nil
        isNoteEditMenuPresented = false
        noteEditMenuStage = .actions
        inkToolMode = .write
        canvasMode = .rhythmicNotationEdit
        return true
    }

    private func activateFreeHandForRetiredRhythmTool() {
        selectedMeasureID = nil
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        latestRhythmPreview = nil
        rhythmPreviewConfirmationRequestID = nil
        clearPendingRepeatState()
        inkToolMode = .write
        retainFreeInkDocumentWidth()
        canvasMode = .freeHand
    }

    private func activateSelectTool(clearsMeasureSelection: Bool = false) {
        if clearsMeasureSelection {
            selectedMeasureID = nil
        }
        clearSelectedCanvasObjectIDs()
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        pendingMeasureStackInsertion = nil
        latestRhythmPreview = nil
        rhythmPreviewConfirmationRequestID = nil
        isNoteEditMenuPresented = false
        noteEditMenuStage = .actions
        canvasMode = .browse
    }

    private func handleMeasureSelectedFromCanvas(_ measureID: UUID) {
        guard chart.hasCompletedInitialSetup,
              chart.measure(id: measureID) != nil,
              canvasMode == .browse else {
            return
        }

        selectedMeasureID = measureID
        clearSelectedCanvasObjectIDs()
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        inkToolMode = .write
        canvasMode = .browse
    }

    private func handleCueTextPlacementRequested(_ measureID: UUID, _ fraction: Double) {
        guard chart.hasCompletedInitialSetup, canvasMode == .textEdit, !showingCueTextEntry,
              let placement = EditorCueTextPlacementPreview(measureID: measureID,
                  position: nil, beatFraction: fraction).snapped(in: chart) else { return }
        selectedMeasureID = measureID
        clearSelectedCanvasObjectIDs()
        selectedNoteSelection = nil
        cueTextPlacement = placement
    }

    private func handleChordSelectedFromCanvas(_ chordID: UUID) {
        guard chart.hasCompletedInitialSetup,
              chart.chordEvent(id: chordID) != nil,
              canvasMode == .browse else {
            return
        }

        selectedChordID = chordID
        selectedCommittedBarlineMeasureID = nil
        selectedCueTextID = nil
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        selectedMeasureID = nil
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        inkToolMode = .write
        canvasMode = .browse
    }

    private func handleCueTextSelectedFromCanvas(_ cueTextID: UUID) {
        guard chart.hasCompletedInitialSetup,
              let cueText = chart.cueText(id: cueTextID),
              canvasMode == .browse || canvasMode == .textEdit else {
            return
        }

        let shouldStayInBrowse = canvasMode == .browse
        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedCueTextID = cueTextID
        selectedRoadmapMarkerID = nil
        selectedEndingSpanID = nil
        selectedMeasureID = cueText.anchorMeasureID
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        canvasMode = shouldStayInBrowse ? .browse : .textEdit
    }

    private func handleRoadmapMarkerSelectedFromCanvas(_ roadmapMarkerID: UUID) {
        guard chart.hasCompletedInitialSetup,
              let marker = chart.roadmapObject(id: roadmapMarkerID),
              canvasMode == .browse else {
            return
        }

        selectedChordID = nil
        selectedCommittedBarlineMeasureID = nil
        selectedRoadmapMarkerID = roadmapMarkerID
        selectedEndingSpanID = nil
        selectedCueTextID = nil
        selectedMeasureID = marker.startMeasureID
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
    }

    private func handleRepeatSpanSelectedFromCanvas(_ roadmapObjectID: UUID) {
        guard chart.hasCompletedInitialSetup,
              let repeatSpan = chart.roadmapObject(id: roadmapObjectID),
              repeatSpan.type == .repeatSpan,
              canvasMode == .browse else {
            return
        }

        selectedMeasureID = repeatSpan.startMeasureID
        clearSelectedCanvasObjectIDs()
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        _ = enterRepeatEditMode()
    }

    private func handleEndingSpanSelectedFromCanvas(_ roadmapObjectID: UUID) {
        guard chart.hasCompletedInitialSetup,
              let endingSpan = chart.roadmapObject(id: roadmapObjectID),
              endingSpan.type.isEnding,
              canvasMode == .browse else {
            return
        }

        clearSelectedCanvasObjectIDs()
        selectedMeasureID = endingSpan.startMeasureID
        selectedNoteSelection = nil
        selectedEndingSpanID = endingSpan.id
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
    }

    private func handleEndingSpanEditRequested(_ roadmapObjectID: UUID) {
        guard canvasMode == .browse else { return }
        presentEndingEditor(endingID: roadmapObjectID)
    }

    private func handleTimeSignatureSelectedFromCanvas(_ measureID: UUID) {
        guard chart.hasCompletedInitialSetup,
              chart.measure(id: measureID) != nil,
              canvasMode == .browse else {
            return
        }

        selectedMeasureID = measureID
        clearSelectedCanvasObjectIDs()
        selectedNoteSelection = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        canvasMode = .timeSignatureEdit
        pendingTimeSignaturePlacement = nil
    }

    private func resolvedMeasureActionTargetID() -> UUID? {
        chart.resolvedAuthoringMeasureID(preferredMeasureID: selectedMeasureID)
    }

    private func neighboringSelectionAfterDeletingMeasure(_ measureID: UUID) -> UUID? {
        let measureIDs = chart.measures.map(\.id)
        guard let deletionIndex = measureIDs.firstIndex(of: measureID) else {
            return nil
        }

        if measureIDs.indices.contains(deletionIndex + 1) {
            return measureIDs[deletionIndex + 1]
        }

        if deletionIndex > 0 {
            return measureIDs[deletionIndex - 1]
        }

        return nil
    }

    private func neighboringSelectionAfterDeletingMeasureRange(
        startMeasureID: UUID,
        endMeasureID: UUID
    ) -> UUID? {
        let measureIDs = chart.measures.map(\.id)
        guard let startIndex = measureIDs.firstIndex(of: startMeasureID),
              let endIndex = measureIDs.firstIndex(of: endMeasureID) else {
            return nil
        }

        let lowerBound = min(startIndex, endIndex)
        let upperBound = max(startIndex, endIndex)
        if lowerBound > 0 {
            return measureIDs[lowerBound - 1]
        }

        if measureIDs.indices.contains(upperBound + 1) {
            return measureIDs[upperBound + 1]
        }

        return nil
    }

    private func orderedRepeatBoundaryIDs(
        startMeasureID: UUID,
        endMeasureID: UUID
    ) -> (start: UUID, end: UUID)? {
        let measureIDs = chart.measures.map(\.id)
        guard let startIndex = measureIDs.firstIndex(of: startMeasureID),
              let endIndex = measureIDs.firstIndex(of: endMeasureID) else {
            return nil
        }

        return startIndex <= endIndex
            ? (startMeasureID, endMeasureID)
            : (endMeasureID, startMeasureID)
    }

    private func toggleFreeHandMode() {
        if canvasMode == .freeHand {
            pendingTimeSignaturePlacement = nil
            activateSelectTool()
            return
        }

        guard chart.hasCompletedInitialSetup else {
            if !chart.hasCompletedInitialSetup {
                showingSetupSheet = true
            }
            return
        }
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()
        selectedNoteSelection = nil
        inkToolMode = .write
        retainFreeInkDocumentWidth()
        canvasMode = .freeHand
    }

    private func activateHeaderWritingTool() {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return
        }

        selectedMeasureID = nil
        selectedNoteSelection = nil
        clearSelectedCanvasObjectIDs()
        pendingTimeSignaturePlacement = nil
        pendingRepeatStart = nil
        pendingDeleteStartMeasureID = nil
        pendingEndingStartMeasureID = nil
        pendingEndingType = nil
        pendingMeasureStackInsertion = nil
        isNoteEditMenuPresented = false
        noteEditMenuStage = .actions
        chart.setHeaderInputMode(.handwritten)
        inkToolMode = .write
        canvasMode = .headerEntry
    }

    private func handleHeaderAuthoringRequestedFromCanvas() {
        activateHeaderWritingTool()
    }

    private func handleChordTabTapped() {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return
        }

        selectedMeasureID = nil
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()

        if canvasMode == .chordEntry {
            activateSelectTool()
        } else {
            inkToolMode = .write
            canvasMode = .chordEntry
        }
    }

    private func handleEditTabTapped() {
        guard chart.hasCompletedInitialSetup else {
            showingSetupSheet = true
            return
        }
        guard allowsUserFacingRhythmNoteEditing else {
            selectedNoteSelection = nil
            noteEditMenuStage = .actions
            isNoteEditMenuPresented = false
            return
        }

        selectedMeasureID = nil
        pendingTimeSignaturePlacement = nil
        pendingDeleteStartMeasureID = nil
        pendingMeasureStackInsertion = nil
        clearPendingRepeatState()

        if canvasMode == .noteEdit {
            selectedNoteSelection = nil
            canvasMode = .browse
        } else {
            inkToolMode = .write
            canvasMode = .noteEdit
        }
    }

    private func handleTimeSignatureTargetRequested(_ measureID: UUID) {
        guard canvasMode == .timeSignatureEdit,
              chart.measure(id: measureID) != nil else {
            return
        }

        selectedNoteSelection = nil
        selectedMeasureID = measureID
        pendingTimeSignaturePlacement = nil
    }

    private func requestTimeSignaturePlacement(meter: Meter?) {
        guard canvasMode == .timeSignatureEdit, let sourceMeasureID = sidebarMeasureTargetID else { return }
        pendingTimeSignaturePlacement = PendingTimeSignaturePlacement(
            chartID: chart.id, sourceMeasureID: sourceMeasureID,
            meter: meter ?? chart.measure(id: sourceMeasureID)?.resolvedMeter(defaultMeter: chart.defaultMeter)
                ?? chart.defaultMeter,
            startsWithCustomEntry: meter == nil
        )
    }

    private func applyTimeSignature(
        _ meter: Meter,
        placement: PendingTimeSignaturePlacement,
        scope: TimeSignatureApplicationScope
    ) {
        guard chart.id == placement.chartID, canvasMode == .timeSignatureEdit,
              chart.measure(id: placement.sourceMeasureID) != nil else { return }
        handleTimeSignatureSelection(meter, startingAt: placement.sourceMeasureID, scope: scope)
    }

    private func handleTimeSignatureSelection(
        _ meter: Meter,
        startingAt sourceMeasureID: UUID,
        scope: TimeSignatureApplicationScope
    ) {
        let appliedMeasureID = chart.applyMeterChange(meter, startingAt: sourceMeasureID, scope: scope)
        selectedMeasureID = appliedMeasureID ?? sourceMeasureID
        selectedNoteSelection = nil
        pendingTimeSignaturePlacement = nil

        if appliedMeasureID == nil {
            if chart.canApplyMeterToFreeInkArticulations(meter, startingAt: sourceMeasureID, scope: scope) {
                canvasMode = .browse
            } else {
                presentFreeInkArticulationMessage(
                    "The new time signature would remove a beat with a converted mark. Use Restore Ink in Free Ink first."
                )
            }
        }
    }

    private func handleKeyChangeSelection(_ key: DocumentKey) {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard chart.hasCompletedInitialSetup,
              let targetMeasureID,
              chart.setDisplayedKeyChange(key, atStartOf: targetMeasureID) else {
            if !chart.hasCompletedInitialSetup {
                showingSetupSheet = true
            }
            return
        }

        selectedMeasureID = targetMeasureID
        selectedNoteSelection = nil
        canvasMode = .browse
    }

    private func handleRemoveKeyChangeAtSelectedMeasure() {
        let targetMeasureID = resolvedMeasureActionTargetID()
        guard chart.hasCompletedInitialSetup,
              let targetMeasureID,
              chart.removeKeyChange(atStartOf: targetMeasureID) else {
            return
        }

        selectedMeasureID = targetMeasureID
        selectedNoteSelection = nil
        canvasMode = .browse
    }

    private var hasUnrenderedChordInkForEvaluation: Bool {
        guard let data = chart.pageHandwrittenChordData else { return false }
        // Invalid existing ink is not a safe blank evaluation chart either.
        guard let drawing = try? PKDrawing(data: data) else { return true }
        return !drawing.strokes.isEmpty
    }

    private var usesIncrementalChordDrafts: Bool {
        !manualRenderWithPreview && (!HandwritingPersonalizationProductPolicy.isAvailable
            || PersonalInkEvaluationStore.shared.context(chartID: chart.id) == nil)
    }

    private var allowsChordDraftPreviewUpdates: Bool {
        // Manual chord review owns its opening snapshot. Keep the writing
        // preview current behind it without changing the rows being edited.
        EditorChordDraftPreviewUpdatePolicy.allowsUpdate(
            mode: canvasMode,
            hasSingleReview: pendingChordInkConfirmation != nil,
            hasBatchReview: pendingChordInkBatchConfirmation != nil
                || (!manualRenderWithPreview && pendingChordDraftEndingReview != nil),
            hasCorrection: pendingChordCorrection != nil,
            isManualDraftReview: manualRenderWithPreview && pendingChordInkBatchConfirmation?.source == .draftPreview
        )
    }

    private func handleChordInkDraftPreviewChanged(_ payloads: [ChordInkRecognitionProposalPayload]) {
        let replacementStartedAt = ProcessInfo.processInfo.systemUptime
        guard allowsChordDraftPreviewUpdates else { return }
        guard payloads.isEmpty || chart.pageHandwrittenChordData != nil else {
            return
        }

        let previousDraftByAnchor = Dictionary(
            chordPreviewState.draftChords.map { ($0.anchor, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var reusedResolutionCount = 0
        let inputs = payloads.compactMap { payload -> ChordInkDraftInput? in
            guard let measure = chart.measure(id: payload.target.measureID) else {
                return nil
            }

            let incomingAnchor = ChordInkDraftAnchor(
                measureID: payload.target.measureID,
                laneLocation: payload.laneLocation,
                visualOrder: payload.visualOrder,
                fraction: payload.target.fraction
            )
            if !usesIncrementalChordDrafts,
               previousDraftByAnchor[incomingAnchor]?.recognitionResult?.personalizationRevision == payload.result.personalizationRevision,
               let reusedInput = ChordInkDraftPreviewResolutionReusePolicy.reusedInput(
                previousDraft: previousDraftByAnchor[incomingAnchor],
                measureID: payload.target.measureID,
                measureIndex: measure.index,
                targetFraction: payload.target.fraction,
                visualOrder: payload.visualOrder,
                laneLocation: payload.laneLocation,
                layoutPageSize: payload.layoutPageSize,
                drawingData: payload.drawingData,
                strokeCount: payload.timing.strokeCount,
                isRecognitionCacheHit: payload.timing.cacheHit,
                targetLifecycle: payload.targetLifecycle
            ) {
                reusedResolutionCount += 1
                return reusedInput
            }

            let resolution = ChordInkRenderResolutionPolicy.resolution(
                for: payload.result,
                drawingData: payload.drawingData,
                correctionMemory: chordInkUserCorrectionMemory
            )
            return ChordInkDraftInput(
                measureID: payload.target.measureID,
                measureIndex: measure.index,
                targetFraction: payload.target.fraction,
                visualOrder: payload.visualOrder,
                laneLocation: payload.laneLocation,
                layoutPageSize: payload.layoutPageSize,
                drawingData: payload.drawingData,
                candidateTexts: resolution.candidateTexts,
                bestCandidateText: resolution.bestCandidateText,
                confidence: payload.result.confidence,
                strokeCount: payload.timing.strokeCount,
                recognitionResult: payload.result,
                primaryDecision: resolution.primaryDecision,
                recognitionDecision: resolution.decision,
                targetLifecycle: payload.targetLifecycle,
                requiresManualReviewOnly: payload.requiresManualReviewOnly
            )
        }

        let previousPreviewState = chordPreviewState
        var updatedPreviewState = chordPreviewState
        if usesIncrementalChordDrafts {
            // The incremental census already retains unchanged target reads.
            // Changed/collecting claims must replace old frozen previews rather
            // than inheriting a supported prefix from the manual UI reducer.
            updatedPreviewState.draftChords = []
        }
        updatedPreviewState.replaceDraftChords(with: inputs)
        ChordDraftPreviewDeviceDiagnostics.recordPreviewReplacement(
            previousState: previousPreviewState,
            inputs: inputs,
            updatedState: updatedPreviewState,
            layoutStyle: chart.layoutStyle
        )
        chordPreviewState = updatedPreviewState
        if !manualRenderWithPreview {
            automaticChordFeedback = .init()
            automaticChordFeedbackNow = Date()
            scheduleAutomaticChordFeedbackClock()
        }

        IChartPerformanceTrace.record(
            "chord.preview.replace",
            durationMilliseconds: (ProcessInfo.processInfo.systemUptime - replacementStartedAt) * 1_000,
            metadata: [
                "targets": "\(payloads.count)",
                "drafts": "\(updatedPreviewState.draftChords.count)",
                "cache_hits": "\(payloads.filter { $0.timing.cacheHit }.count)",
                "reused_resolutions": "\(reusedResolutionCount)",

            ]
        )

        if !isReplayingAutomaticChordCensus { scheduleAutomaticChordRendering() }
    }

    private func handleChordInkDraftBarlinesChanged(_ barlines: [DraftBarline]) {
        guard allowsChordDraftPreviewUpdates else { return }

        let previousCount = chordPreviewState.draftBarlines.count
        var updatedPreviewState = chordPreviewState
        updatedPreviewState.replaceDraftBarlines(with: barlines)
        chordPreviewState = updatedPreviewState

        if barlines.count > previousCount {
        }
        if !isReplayingAutomaticChordCensus { scheduleAutomaticChordRendering() }
    }

    private var canAutomaticallyRenderChordInk: Bool {
        !manualRenderWithPreview && canvasMode == .chordEntry
            && !isPresentingEditorPanel && !isExporting
            && activeEditorOperationMessage == nil
            && !showingNoteEditError && !showingExportAlert
            && pendingChordDraftClearChartID == nil
    }

    private func handleAutomaticChordActivityChanged(_ activity: ChordInkAutomaticActivity) {
        guard activity.chartID == chart.id, canvasMode == .chordEntry, !manualRenderWithPreview else { return }
        let previous = automaticChordActivity
        let inputChanged = previous?.sourceRevision != activity.sourceRevision
            || previous?.inputAt != activity.inputAt || previous?.renderReadyAt != activity.renderReadyAt
        let becameReady = previous?.phase != activity.phase && activity.phase != .waiting
        if inputChanged {
            chordRenderStatus = nil
            automaticChordFeedback = .init()
            cancelAutomaticChordRendering()
        }
        automaticChordActivity = activity
        if activity.feedback != .init() { automaticChordFeedback = activity.feedback }
        automaticChordFeedbackNow = Date()
        scheduleAutomaticChordFeedbackClock()
        // A barline-only census has no later chord-reader callback to wake us.
        // Re-arm when its current source/pen-up clock or readiness changes.
        // Feedback-only publications from an attempt do not schedule a loop.
        if !isReplayingAutomaticChordCensus, inputChanged || becameReady {
            scheduleAutomaticChordRendering()
        }
    }

    private func resetAutomaticChordFeedback() {
        automaticChordFeedbackWorkItem?.cancel()
        automaticChordFeedbackWorkItem = nil
        automaticChordFeedbackClockID = nil
        automaticChordActivity = nil
        automaticChordFeedback = .init()
        automaticChordFeedbackNow = Date()
        automaticReviewFocusedDraftID = nil
    }

    private func scheduleAutomaticChordFeedbackClock() {
        automaticChordFeedbackWorkItem?.cancel()
        automaticChordFeedbackWorkItem = nil
        automaticChordFeedbackClockID = nil
        guard !manualRenderWithPreview, canvasMode == .chordEntry, hasAutomaticSourceInk,
              let inputAt = automaticChordActivity?.inputAt ?? automaticChordActivity?.renderReadyAt
                ?? chordDraftRenderCoordinator.automaticRenderReferenceAt else { return }
        let now = Date()
        let deadlines = [ChordInkAutomaticFeedbackPresentationPolicy.progressDelay,
            ChordInkAutomaticRenderPolicy.requiredIdleDelay(for: chordPreviewState), ChordInkAutomaticFeedbackPolicy.readingTimeout]
            .map { inputAt.addingTimeInterval($0) }.filter { $0.timeIntervalSince(now) > 0.01 }
        guard let deadline = deadlines.min() else { return }
        let clockID = UUID()
        let chartID = chart.id
        automaticChordFeedbackClockID = clockID
        let workItem = DispatchWorkItem {
            guard automaticChordFeedbackClockID == clockID, chart.id == chartID,
                  !manualRenderWithPreview, canvasMode == .chordEntry else { return }
            automaticChordFeedbackNow = Date()
            scheduleAutomaticChordFeedbackClock()
        }
        automaticChordFeedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + deadline.timeIntervalSince(now) + 0.01, execute: workItem)
    }

    private func cancelAutomaticChordRendering() {
        pendingAutomaticChordRenderWorkItem?.cancel()
        pendingAutomaticChordRenderWorkItem = nil
        automaticChordRenderRequestID = nil
    }

    private func scheduleAutomaticChordRendering() {
        cancelAutomaticChordRendering()
        guard canAutomaticallyRenderChordInk,
              !chordPreviewState.isEmpty,
              let inputAt = chordDraftRenderCoordinator.automaticRenderReferenceAt else { return }

        let requestID = UUID()
        let chartID = chart.id
        automaticChordRenderRequestID = requestID
        let workItem = DispatchWorkItem {
            attemptAutomaticChordRendering(requestID: requestID, chartID: chartID,
                inputAt: inputAt)
        }
        pendingAutomaticChordRenderWorkItem = workItem
        // Let the preview replacement and its chart persistence settle before
        // asking the canvas to validate and consume exact live source strokes.
        DispatchQueue.main.async(execute: workItem)
    }

    private func attemptAutomaticChordRendering(
        requestID: UUID, chartID: UUID, inputAt: Date
    ) {
        guard automaticChordRenderRequestID == requestID,
              chart.id == chartID,
              chordDraftRenderCoordinator.automaticRenderReferenceAt == inputAt,
              canAutomaticallyRenderChordInk else { return }
        pendingAutomaticChordRenderWorkItem = nil
        let now = Date()

        let renderStartedAt = ProcessInfo.processInfo.systemUptime
        let attempt = chordDraftRenderCoordinator.attemptAutomatically(
            chart: chart, state: chordPreviewState, now: now, lastInputAt: inputAt
        )
        automaticChordFeedback = attempt.feedback
        automaticChordFeedbackNow = now
        if let outcome = attempt.outcome {
            chordRenderStatus = nil
            chart = outcome.chart
            chordPreviewState = outcome.remainingState
            selectedMeasureID = nil
            selectedNoteSelection = nil
            clearSelectedCanvasObjectIDs()
            chordInkAutomaticRewriteFailures.reset()
            completeEditorGuidedTourStep(.writeChords)
            completeEditorGuidedTourStep(.renderChords)

            IChartTelemetry.record(
                "chord.preview_rendered",
                properties: [
                    "rendered_count": .int(outcome.result.renderedChordCount + outcome.result.renderedBarlineCount + outcome.result.renderedEndingCount),
                    "duration_ms": .double((ProcessInfo.processInfo.systemUptime - renderStartedAt) * 1_000)
                ]
            )
            if outcome.drawing.strokes.isEmpty {
                chordDraftRenderCoordinator.lastInputAt = nil
                chordDraftRenderCoordinator.renderSessionReadyAt = nil
                chordReviewEditCache.removeAll()
                cancelAutomaticChordRendering()
                resetAutomaticChordFeedback()
                return
            }
        }

        // Structural marks keep their own grace while later writing updates
        // the shared last-input clock. Schedule only a future deadline, so a
        // refused placement cannot spin and a partial commit can still finish
        // the last chord at its ordinary idle deadline.
        let deadlines = [inputAt.addingTimeInterval(ChordInkAutomaticRenderPolicy.requiredIdleDelay(for: chordPreviewState)),
            chordDraftRenderCoordinator.structuralMaturity.nextDeadline].compactMap { $0 }
        guard let deadline = deadlines.filter({ $0.timeIntervalSinceNow > 0 }).min() else {
            cancelAutomaticChordRendering()
            return
        }
        let workItem = DispatchWorkItem {
            attemptAutomaticChordRendering(requestID: requestID, chartID: chartID,
                inputAt: inputAt)
        }
        pendingAutomaticChordRenderWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline.timeIntervalSinceNow) + 0.01, execute: workItem)
    }

    private func handleChordInkDraftEndingsChanged(_ endings: [DraftEnding]) {
        guard allowsChordDraftPreviewUpdates else { return }
        var updated = chordPreviewState
        updated.replaceDraftEndings(with: endings)
        chordPreviewState = updated
        if !isReplayingAutomaticChordCensus { scheduleAutomaticChordRendering() }
    }

    private func handleChordInkDraftEndingSelected(_ endingID: UUID) {
        guard canvasMode == .chordEntry, !isPresentingEditorPanel else { return }
        pendingManualChordRender = nil
        draftEndingBlockerFocus = nil
        chordRenderStatus = nil
        resumeRenderAfterEndingReview = false
        pendingChordDraftEndingReview = ChordDraftEndingReviewPolicy.request(
            for: chart, state: chordPreviewState, endingID: endingID, continuesRendering: false
        )
    }

    private func handleChordDraftEndingReviewed(
        _ request: PendingChordDraftEndingReview, label: String, endStyle: EndingEndStyle,
        measureRange: ClosedRange<Int>
    ) {
        guard let reviewed = ChordDraftEndingReviewPolicy.reviewedState(
            for: request, chart: chart, currentState: chordPreviewState, label: label, endStyle: endStyle,
            measureRange: measureRange
        ) else {
            resumeRenderAfterEndingReview = false
            pendingChordDraftEndingReview = nil
            presentChordRenderError("The ending preview or chart changed during review. Review the current bracket again. Your ink has not been erased.")
            return
        }
        chordPreviewState = reviewed
        // Explicit label/range approval can complete automatic rendering even
        // though presenting the review invalidated the earlier pen deadline.
        resumeRenderAfterEndingReview = request.continuesRendering || !manualRenderWithPreview
        pendingChordDraftEndingReview = nil
    }

    private func handleChordDraftEndingReviewDismissed() {
        let shouldRender = resumeRenderAfterEndingReview
        resumeRenderAfterEndingReview = false
        if !manualRenderWithPreview {
            // Replay current ownership/results after the panel held its visible
            // snapshot. Replay alone never authorizes source consumption.
            isReplayingAutomaticChordCensus = true
            let replayed = chordDraftRenderCoordinator.replayCurrentAutomaticChordCensus()
            isReplayingAutomaticChordCensus = false
            if shouldRender, replayed {
                // The exact label/range snapshot was explicitly approved.
                // Arm readiness separately from actual pen time so ordinary
                // automatic selection/grace still handles other current reads.
                if chordDraftRenderCoordinator.automaticRenderReferenceAt == nil {
                    chordDraftRenderCoordinator.renderSessionReadyAt = Date()
                }
                scheduleAutomaticChordRendering()
                return
            }
        }
        guard shouldRender else { return }
        if manualRenderWithPreview, chordPreviewState.draftChords.isEmpty,
           chordPreviewState.draftBarlines.isEmpty, !chordPreviewState.draftEndings.isEmpty,
           ChordDraftEndingReviewPolicy.firstEndingNeedingReview(chart: chart, state: chordPreviewState) == nil {
            // An ending-only review already approved its exact ink and range.
            // The live render still checks both before consuming any strokes.
            _ = renderChordPreviewState(chordPreviewState, reviewResult: "trusted")
        } else {
            handleRenderChordDrafts()
        }
    }

    private func handleRenderChordDrafts(action: ChordDraftToolbarAction = .review) {
        cancelAutomaticChordRendering()
        guard prepareCurrentManualChordPreview(for: .toolbar(action)) else { return }
        renderCurrentChordDrafts(action: action)
    }

    private func renderCurrentChordDrafts(action: ChordDraftToolbarAction) {
        chordRenderStatus = nil
        guard canRenderChordDrafts else {
            if chordPreviewState.unresolvedChordCount > 0 {
                presentChordRenderError("One or more draft chords need a supported read before rendering.")
            }
            return
        }

        if action == .render, chordDraftNeedsReview {
            if hasIndependentlyRenderableNotation {
                _ = renderChordPreviewState(chordPreviewState, reviewResult: "trusted", independentOnly: true)
            } else {
                presentChordRenderError("Use Review & Render to check the current writing.")
            }
            return
        }

        if requiresChordDraftReview {
            guard let batch = ChordInkDraftReviewPolicy.batch(for: chordPreviewState) else {
                presentChordRenderError("One or more draft chords could not be prepared for review. Keep the ink and try again.")
                return
            }

            pendingChordInkBatchConfirmation = batch
            return
        }

        if ChordDraftEndingReviewPolicy.firstEndingNeedingReview(chart: chart, state: chordPreviewState) != nil {
            guard let request = ChordDraftEndingReviewPolicy.request(for: chart, state: chordPreviewState) else {
                presentChordRenderError("The ending could not be prepared for review. Finish the current stroke and try again. Your ink has not been erased.")
                return
            }
            pendingChordDraftEndingReview = request
            return
        }

        _ = renderChordPreviewState(chordPreviewState, reviewResult: "trusted")
    }

    @discardableResult
    private func renderChordPreviewState(
        _ state: ChordPreviewState,
        reviewResult _: String,
        independentOnly: Bool = false
    ) -> Bool {
        let renderStartedAt = ProcessInfo.processInfo.systemUptime
        let hasEndingToReview = ChordDraftEndingReviewPolicy.firstEndingNeedingReview(chart: chart, state: state) != nil
        // The independent toolbar action may commit safe structural marks
        // while an unrelated ending still needs review. Its live
        // coordinator validates that selected source and retains the rest.
        if !independentOnly, state.renderableDraftChords.isEmpty {
            if hasEndingToReview {
                presentChordRenderError("Review the ending bracket to choose its label and measures.")
                return false
            }
        }

        var committedState = state
        committedState.markRenderableDraftsCommitted()
        // The live canvas owns the destructive transaction. It validates the
        // actual PKDrawing and consumes it synchronously on the main actor;
        // a delayed SwiftUI update must never clear ink added after review.
        let preparedOutcome: ChordInkDraftRenderCoordinator.Outcome?
        if manualRenderWithPreview {
            if independentOnly || hasEndingToReview {
                preparedOutcome = chordDraftRenderCoordinator.renderIndependentChords(
                    chart: chart, state: committedState,
                    excludingChordIDs: independentOnly ? chordIDsWithPendingReviewEdits : []
                )
            } else {
                preparedOutcome = chordDraftRenderCoordinator.render(chart: chart, state: committedState)
            }
        } else {
            let attempt = chordDraftRenderCoordinator.attemptReviewedAutomatically(chart: chart, state: committedState)
            automaticChordFeedback = attempt.feedback
            automaticChordFeedbackNow = Date()
            guard let automaticOutcome = attempt.outcome else {
                let reason = attempt.feedback.globalReason
                    ?? state.draftChords.compactMap { attempt.feedback.reasonsByDraftID[$0.id] }.first
                    ?? .placementUnavailable
                let recovery = reason == .barlinePlacementUnavailable
                    ? " " + barlineRecoveryMessage
                    : " Your ink is still on the page. Use Rewrite This Chord, or return to writing and move it with more room."
                presentChordRenderError(reason.userMessage + recovery)
                return false
            }
            preparedOutcome = ChordInkDraftRenderCoordinator.explicitOutcome(automaticOutcome)
        }
        guard let outcome = preparedOutcome else {
            presentChordRenderError("The chord canvas is not ready to render. Finish the current stroke and try again. Your ink has not been erased.")
            return false
        }
        let renderResult = outcome.result
        let updatedChart = outcome.chart
        guard !renderResult.didRejectIncompleteSourceCoverage else {
            presentChordRenderError("Some current ink is missing from chord review or the preview is out of date. Nothing was rendered or erased. Review or rewrite that ink, then try again.")
            return false
        }
        guard renderResult.unresolvedDraftIDs.isEmpty else {
            let hasUnresolvedEnding = !Set(state.draftEndings.map(\.id)).isDisjoint(with: renderResult.unresolvedDraftIDs)
            let message = hasUnresolvedEnding
                ? "An ending could not be placed. Review its measure range and check whether that ending is already on the chart. Nothing was rendered or erased."
                : renderResult.hasUnplacedPlainBarline(in: state)
                ? ChordInkAutomaticRenderReason.barlinePlacementUnavailable.userMessage + " "
                    + barlineRecoveryMessage
                : "One or more reviewed chords could not be rendered. The draft ink is still available."
            presentChordRenderError(message)
            return false
        }
        guard renderResult.renderedChordCount > 0 || renderResult.renderedBarlineCount > 0 || renderResult.renderedEndingCount > 0 else {
            presentChordRenderError(independentOnly
                ? "No chord could render on its own. Use Review & Render to check the draft."
                : "No draft notation was ready to render yet.")
            return false
        }

        chart = updatedChart
        chordRenderStatus = nil
        selectedMeasureID = updatedChart.measures.last(where: { !$0.chordEvents.isEmpty })?.id ?? selectedMeasureID
        selectedNoteSelection = nil
        pendingChordInkConfirmation = nil
        pendingChordInkBatchConfirmation = nil
        pendingChordCorrection = nil
        if let retained = outcome.retainedDraft {
            chordPreviewState = retained.state
            let chords = renderResult.renderedChordCount
            let marks = renderResult.renderedBarlineCount + renderResult.renderedEndingCount
            var rendered = [String]()
            if chords > 0 { rendered.append(chords == 1 ? "1 chord" : "\(chords) chords") }
            if marks > 0 { rendered.append(marks == 1 ? "1 mark" : "\(marks) marks") }
            presentChordRenderError("Rendered " + rendered.joined(separator: " and ")
                + ". Keep writing or review the remaining ink.")
        } else {
            chordPreviewState.discard()
            chordReviewEditCache.removeAll()
        }
        chordInkAutomaticRewriteFailures.reset()
        completeEditorGuidedTourStep(.writeChords)
        completeEditorGuidedTourStep(.renderChords)

        IChartTelemetry.record(
            "chord.preview_rendered",
            properties: [
                "rendered_count": .int(renderResult.renderedChordCount + renderResult.renderedBarlineCount + renderResult.renderedEndingCount),
                "duration_ms": .double((ProcessInfo.processInfo.systemUptime - renderStartedAt) * 1_000)
            ]
        )
        chordDraftRenderCoordinator.lastInputAt = nil
        chordDraftRenderCoordinator.renderSessionReadyAt = nil
        resetAutomaticChordFeedback()
        return true
    }

    private func prepareCurrentManualChordPreview(for action: ManualChordRenderAction) -> Bool {
        guard manualRenderWithPreview else { return true }
        guard pendingManualChordRender == nil else { return false }
        if chordDraftRenderCoordinator.prepareManualPreviewForReview() { return true }
        guard let source = chordDraftRenderCoordinator.currentManualPreviewDrawing() else {
            presentChordRenderError("The writing canvas is still getting ready.")
            return false
        }
        pendingManualChordRender = PendingManualChordRender(chartID: chart.id, source: source, action: action)
        presentChordRenderError("Checking the latest ink…")
        return false
    }

    private func resumePendingManualChordRender() {
        guard let queued = pendingManualChordRender else { return }
        guard manualRenderWithPreview, canvasMode == .chordEntry, queued.chartID == chart.id else {
            pendingManualChordRender = nil
            return
        }
        guard let current = chordDraftRenderCoordinator.currentManualPreviewDrawing() else { return }
        pendingManualChordRender = nil
        chordRenderStatus = nil
        guard !queued.sourceChanged,
              ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: queued.source, current: current)
        else {
            if case .review(let batch, _) = queued.action,
               pendingChordInkBatchConfirmation?.id == batch.id {
                refreshPresentedChordReview()
            }
            return
        }
        switch queued.action {
        case .toolbar(let action):
            guard !isPresentingEditorPanel else { return }
            renderCurrentChordDrafts(action: action)
        case .review(let batch, let entries):
            guard pendingChordInkBatchConfirmation?.id == batch.id else { return }
            finishChordInkBatchAccepted(entries, batch: batch)
        }
    }

    private func cancelQueuedManualReviewIfEntriesChanged(
        _ edits: [UUID: String], batch: PendingChordInkBatchConfirmation
    ) {
        guard case .review(let queuedBatch, let queuedEntries)? = pendingManualChordRender?.action,
              queuedBatch.id == batch.id else { return }
        let visibleEntries = Dictionary(uniqueKeysWithValues: batch.confirmations.map { confirmation in
            (confirmation.id, edits[confirmation.id] ?? confirmation.bestCandidateText ?? "")
        })
        guard ChordInkDraftReviewPolicy.submissionTexts(for: batch, candidateTextByDraftID: visibleEntries)
            != queuedEntries else { return }
        pendingManualChordRender = nil
        chordRenderStatus = nil
    }

    private func refreshPresentedChordReview() {
        if let currentBatch = ChordInkDraftReviewPolicy.batch(for: chordPreviewState) {
            pendingChordInkBatchConfirmation = currentBatch
            presentChordRenderError("The preview updated. Check the current rows, then tap Render All.")
        } else {
            presentChordRenderError("The preview has no chord rows yet. Your ink stays on the page.")
        }
    }

    private func presentChordRenderError(_ message: String) {
        chordRenderStatusSourceData = chart.pageHandwrittenChordData
        chordRenderStatus = message
    }

    private var isChordDraftClearPresented: Binding<Bool> {
        Binding<Bool>(
            get: {
                guard let requestedChartID = pendingChordDraftClearChartID else { return false }
                return requestedChartID == chart.id
            },
            set: { isPresented in
                if !isPresented { pendingChordDraftClearChartID = nil }
            }
        )
    }

    private var hasPendingChordDraftInk: Bool {
        !chordPreviewState.isEmpty || chart.pageHandwrittenChordData != nil
    }

    private func requestClearChordDraftInk() {
        guard hasPendingChordDraftInk else { return }
        pendingChordDraftClearChartID = chart.id
    }

    private func handleDiscardChordDrafts() {
        pendingManualChordRender = nil
        chordRenderStatus = nil
        cancelAutomaticChordRendering()
        guard hasPendingChordDraftInk else {
            return
        }

        var updatedChart = chart
        _ = updatedChart.setPageHandwrittenChordDrawing(nil)
        chart = updatedChart
        pendingChordInkConfirmation = nil
        pendingChordInkBatchConfirmation = nil
        pendingChordCorrection = nil
        pendingChordDraftEndingReview = nil
        resumeRenderAfterEndingReview = false
        chordDraftRenderInvalidationRequestID = UUID()
        chordPreviewState.discard()

        chordReviewEditCache.removeAll()
        chordDraftRenderCoordinator.lastInputAt = nil
        chordDraftRenderCoordinator.renderSessionReadyAt = nil
        resetAutomaticChordFeedback()
    }

    private func handleChordInkRecognitionProposal(
        measureID: UUID,
        result: ChordInkRecognitionResult,
        drawingData: Data,
        targetFraction: Double?,
        timing: ChordInkRecognitionTiming,
        flow: ChordInkRecognitionFlow
    ) {
        #if DEBUG && targetEnvironment(simulator)
        let proposalReceivedAt = Date()
        #endif
        guard canvasMode == .chordEntry,
              pendingChordInkConfirmation == nil,
              pendingChordInkBatchConfirmation == nil,
              pendingChordCorrection == nil,
              let measure = chart.measure(id: measureID),
              flow.canRenderChord else {
            return
        }

        selectedMeasureID = nil
        selectedNoteSelection = nil
        let resolution = ChordInkRenderResolutionPolicy.resolution(
            for: result,
            drawingData: drawingData,
            correctionMemory: chordInkUserCorrectionMemory
        )
        #if DEBUG && targetEnvironment(simulator)
        let proposalDecisionMilliseconds = Date().timeIntervalSince(proposalReceivedAt) * 1_000
        #else
        let proposalDecisionMilliseconds: Double? = nil
        #endif
        let confirmation = PendingChordInkConfirmation(
            measureID: measureID,
            measureIndex: measure.index,
            result: result,
            drawingData: drawingData,
            targetFraction: targetFraction,
            recognitionTiming: timing,
            proposalDecisionMilliseconds: proposalDecisionMilliseconds,
            primaryDecision: resolution.primaryDecision,
            decision: resolution.decision,
            candidateTexts: resolution.candidateTexts
        )

        #if DEBUG && targetEnvironment(simulator)
        logChordInkProposalTiming(
            result: result,
            primaryDecision: resolution.primaryDecision,
            decision: resolution.decision,
            decisionMilliseconds: proposalDecisionMilliseconds
        )
        #endif

        handleTapConfirmedChordRecognition(confirmation)
    }

    private func handleChordInkBatchRecognitionProposal(
        payloads: [ChordInkRecognitionProposalPayload],
        flow: ChordInkRecognitionFlow
    ) {
        #if DEBUG && targetEnvironment(simulator)
        let proposalReceivedAt = Date()
        #endif
        guard canvasMode == .chordEntry,
              pendingChordInkConfirmation == nil,
              pendingChordInkBatchConfirmation == nil,
              pendingChordCorrection == nil,
              flow.canRenderChord,
              payloads.count > 1 else {
            return
        }

        selectedMeasureID = nil
        selectedNoteSelection = nil

        let confirmations = payloads.compactMap { payload -> PendingChordInkConfirmation? in
            guard let measure = chart.measure(id: payload.target.measureID) else {
                return nil
            }

            let resolution = ChordInkRenderResolutionPolicy.resolution(
                for: payload.result,
                drawingData: payload.drawingData,
                correctionMemory: chordInkUserCorrectionMemory
            )
            #if DEBUG && targetEnvironment(simulator)
            let proposalDecisionMilliseconds = Date().timeIntervalSince(proposalReceivedAt) * 1_000
            #else
            let proposalDecisionMilliseconds: Double? = nil
            #endif

            return PendingChordInkConfirmation(
                measureID: payload.target.measureID,
                measureIndex: measure.index,
                result: payload.result,
                drawingData: payload.drawingData,
                targetFraction: payload.target.fraction,
                recognitionTiming: payload.timing,
                proposalDecisionMilliseconds: proposalDecisionMilliseconds,
                primaryDecision: resolution.primaryDecision,
                decision: resolution.decision,
                candidateTexts: resolution.candidateTexts
            )
        }

        guard confirmations.count > 1 else {
            return
        }

        let batch = PendingChordInkBatchConfirmation(confirmations: confirmations)
        let isGuidedChordConfirmation = editorGuidedTourStep == .writeChords
            || editorGuidedTourStep == .renderChords
        let trustedTextsByID = Dictionary(
            uniqueKeysWithValues: confirmations.compactMap { confirmation -> (UUID, String)? in
                guard confirmation.decision.action == .trusted,
                      let acceptedText = confirmation.decision.acceptedText else {
                    return nil
                }

                return (confirmation.id, acceptedText)
            }
        )

        if !isGuidedChordConfirmation,
           trustedTextsByID.count == confirmations.count,
           commitChordInkBatchCandidates(
                trustedTextsByID,
                batch: batch,
                resolution: .autoRendered
           ) {
            return
        }

        pendingChordInkBatchConfirmation = batch
    }

    private func handleChordInkBatchAccepted(
        _ candidateTextByID: [UUID: String],
        batch: PendingChordInkBatchConfirmation
    ) {
        let trimmedCandidateTextByID = candidateTextByID.reduce(into: [UUID: String]()) { result, element in
            result[element.key] = element.value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if batch.source == .draftPreview,
           !prepareCurrentManualChordPreview(for: .review(batch, trimmedCandidateTextByID)) { return }
        chordRenderStatus = nil
        finishChordInkBatchAccepted(trimmedCandidateTextByID, batch: batch)
    }

    private func finishChordInkBatchAccepted(
        _ trimmedCandidateTextByID: [UUID: String], batch: PendingChordInkBatchConfirmation
    ) {
        let didCommit: Bool
        switch batch.source {
        case .recognitionProposal:
            didCommit = commitChordInkBatchCandidates(
                trimmedCandidateTextByID,
                batch: batch,
                resolution: .confirmedSuggestion
            )
        case .draftPreview:
            didCommit = commitReviewedChordDrafts(
                trimmedCandidateTextByID,
                batch: batch
            )
        }

        guard didCommit else {
            return
        }

        var didUpdateMemory = false
        let retainedDraftIDs = Set(chordPreviewState.draftChords.map(\.id))
        for confirmation in batch.confirmations where !retainedDraftIDs.contains(confirmation.id) {
            guard let acceptedText = trimmedCandidateTextByID[confirmation.id] else {
                continue
            }

            learnReviewedPersonalHandwriting(acceptedText, confirmation: confirmation)

            if HandwritingPersonalizationProductPolicy.isAvailable {
                if confirmation.visibleCandidateTexts.contains(acceptedText) {
                    didUpdateMemory = chordInkUserCorrectionMemory.recordConfirmedSuggestion(
                        acceptedText: acceptedText,
                        drawingData: confirmation.drawingData,
                        candidateTexts: confirmation.candidateTexts,
                        decision: confirmation.decision
                    ) || didUpdateMemory
                } else {
                    didUpdateMemory = chordInkUserCorrectionMemory.recordManualCorrection(
                        acceptedText: acceptedText,
                        drawingData: confirmation.drawingData,
                        candidateTexts: confirmation.candidateTexts
                    ) || didUpdateMemory
                }
            }
        }

        if didUpdateMemory {
            persistChordInkUserCorrectionMemory()
        }
    }

    private func commitReviewedChordDrafts(
        _ candidateTextByID: [UUID: String],
        batch: PendingChordInkBatchConfirmation
    ) -> Bool {
        let validation = ChordInkDraftReviewPolicy.validation(
            from: chordPreviewState, batch: batch, candidateTextByDraftID: candidateTextByID
        )
        let reviewedState: ChordPreviewState
        switch validation {
        case .success(let state):
            reviewedState = state
        case .failure(let reason):
            recordChordReviewRejection(reason, batch: batch, entryTexts: candidateTextByID)
            if manualRenderWithPreview,
               [.draftCountChanged, .draftsChanged, .barlinesChanged, .endingsChanged, .layoutChanged].contains(reason) {
                refreshPresentedChordReview()
            } else {
                presentChordRenderError(reason.recoveryMessage + " Nothing was rendered or erased.")
            }
            return false
        }

        return renderChordPreviewState(reviewedState, reviewResult: "confirmed")
    }

    private func recordChordReviewRejection(
        _ reason: ChordInkDraftReviewRejection,
        batch: PendingChordInkBatchConfirmation,
        entryTexts: [UUID: String]
    ) {
        let expected = batch.reviewedDraftState
        IChartPerformanceTrace.record("chord.review.rejected", metadata: [
            "reason": reason.rawValue,
            "current_drafts": "\(chordPreviewState.draftChords.count)",
            "reviewed_drafts": "\(expected?.draftChords.count ?? 0)",
            "current_barlines": "\(chordPreviewState.draftBarlines.count)",
            "reviewed_barlines": "\(expected?.draftBarlines.count ?? 0)",
            "submitted_entries": "\(entryTexts.count)",
            "confirmations": "\(batch.confirmations.count)",
            "drafts_equal": "\(expected.map { $0.draftChords == chordPreviewState.draftChords } ?? false)",
            "barlines_equal": "\(expected.map { $0.draftBarlines == chordPreviewState.draftBarlines } ?? false)",
            "layout_equal": "\(expected.map { $0.layoutPageSize == chordPreviewState.layoutPageSize } ?? false)",
            "entry_ids_equal": "\(Set(entryTexts.keys) == Set(chordPreviewState.draftChords.map(\.id)))",
            "labels_supported": "\(entryTexts.values.allSatisfy { ChordRecognitionCompendium.match($0) != nil })",
            "draft_ids_equal": "\(expected.map { $0.draftChords.map(\.id) == chordPreviewState.draftChords.map(\.id) } ?? false)",
            "draft_ink_equal": "\(expected.map { $0.draftChords.map(\.drawingData) == chordPreviewState.draftChords.map(\.drawingData) } ?? false)",
            "ownership_equal": "\(expected.map { $0.draftChords.map(\.targetLifecycle) == chordPreviewState.draftChords.map(\.targetLifecycle) } ?? false)",
            "candidates_equal": "\(expected.map { $0.draftChords.map(\.candidateTexts) == chordPreviewState.draftChords.map(\.candidateTexts) } ?? false)",
            "drafts_reflexive": "\(chordPreviewState.draftChords == chordPreviewState.draftChords)"
        ])
    }

    private func handleTapConfirmedChordRecognition(_ confirmation: PendingChordInkConfirmation) {
        let isGuidedChordConfirmation = editorGuidedTourStep == .writeChords
            || editorGuidedTourStep == .renderChords

        completeEditorGuidedTourStep(.writeChords)

        if !isGuidedChordConfirmation,
           confirmation.decision.action == .trusted,
           let acceptedText = confirmation.decision.acceptedText {
            _ = commitChordInkCandidate(
                acceptedText,
                confirmation: confirmation,
                resolution: .autoRendered
            )
            return
        }

        let isCompleteFailure = ChordInkUserCorrectionMemoryPolicy.isCompleteFailure(
            result: confirmation.result,
            decision: confirmation.decision,
            candidateTexts: confirmation.candidateTexts
        )

        if !isCompleteFailure {
            chordInkAutomaticRewriteFailures.reset()
        }

        if HandwritingPersonalizationProductPolicy.isAvailable,
           !isGuidedChordConfirmation,
           !isCompleteFailure,
           let preferredCandidate = chordInkUserCorrectionMemory.preferredCandidate(
               for: confirmation.candidateTexts,
               drawingData: confirmation.drawingData,
               decision: confirmation.decision
           ) {
            if commitChordInkCandidate(
                preferredCandidate,
                confirmation: confirmation,
                resolution: .userRuleApplied
            ) {
                chordInkUserCorrectionMemory.recordRuleApplication(
                    acceptedText: preferredCandidate,
                    candidateTexts: confirmation.candidateTexts
                )
                persistChordInkUserCorrectionMemory()
            }
            return
        }

        pendingChordInkConfirmation = confirmation
    }

    private func handleChordInkCandidateAccepted(
        _ candidateText: String,
        confirmation: PendingChordInkConfirmation
    ) {
        let trimmedCandidateText = candidateText.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolution: ChordEntryDiagnosticResolution = confirmation.visibleCandidateTexts.contains(trimmedCandidateText)
            ? .confirmedSuggestion
            : .manualCorrection

        let didCommit = commitChordInkCandidate(
            trimmedCandidateText,
            confirmation: confirmation,
            resolution: resolution
        )

        guard didCommit else {
            return
        }

        learnReviewedPersonalHandwriting(trimmedCandidateText, confirmation: confirmation)

        if HandwritingPersonalizationProductPolicy.isAvailable {
            switch resolution {
            case .confirmedSuggestion:
                if chordInkUserCorrectionMemory.recordConfirmedSuggestion(
                    acceptedText: trimmedCandidateText,
                    drawingData: confirmation.drawingData,
                    candidateTexts: confirmation.candidateTexts,
                    decision: confirmation.decision
                ) {
                    persistChordInkUserCorrectionMemory()
                }
            case .manualCorrection:
                if chordInkUserCorrectionMemory.recordManualCorrection(
                    acceptedText: trimmedCandidateText,
                    drawingData: confirmation.drawingData,
                    candidateTexts: confirmation.candidateTexts
                ) {
                    persistChordInkUserCorrectionMemory()
                }
            case .autoRendered, .userRuleApplied, .renderedChordCorrection, .reconciledRenderedChord:
                break
            }
        }
    }

    @discardableResult
    private func commitChordInkCandidate(
        _ candidateText: String,
        confirmation: PendingChordInkConfirmation,
        resolution: ChordEntryDiagnosticResolution
    ) -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        let commitStartedAt = Date()
        #endif
        guard let match = ChordRecognitionCompendium.match(candidateText) else {
            presentChordRenderError("That chord candidate is not supported yet. Try another candidate or edit the text.")
            IChartTelemetry.record(
                "chord.recognition_failed",
                properties: Self.chordTelemetryProperties(
                    confirmation: confirmation,
                    resolution: resolution,
                    errorCode: "unsupported_candidate"
                )
            )
            return false
        }

        var updatedChart = chart
        guard let chordEventID = updatedChart.commitRecognizedChordInk(
            match.symbol,
            rawInput: candidateText,
            to: confirmation.measureID,
            atFraction: confirmation.targetFraction,
            sourceInkData: confirmation.drawingData,
            sourceCandidateSignature: ChordInkUserCorrectionMemoryPolicy.candidateSignature(
                from: confirmation.candidateTexts
            ),
            sourceRecognitionPipelineVersion: confirmation.result.fallbackPipelineVersion(for: candidateText)
        ) else {
            presentChordRenderError("That measure is no longer available. Keep the ink and try again.")
            IChartTelemetry.record(
                "chord.recognition_failed",
                properties: Self.chordTelemetryProperties(
                    confirmation: confirmation,
                    resolution: resolution,
                    errorCode: "missing_measure"
                )
            )
            return false
        }

        chart = updatedChart
        chordInkAutomaticRewriteFailures.reset()

        #if DEBUG && targetEnvironment(simulator)
        let commitMutationMilliseconds = Date().timeIntervalSince(commitStartedAt) * 1_000
        let commitObservedAt = Date()
        recordChordEntryDiagnostic(
            acceptedText: candidateText,
            match: match,
            confirmation: confirmation,
            resolution: resolution,
            chordEventID: chordEventID,
            chartSnapshot: updatedChart,
            commitMutationMilliseconds: commitMutationMilliseconds,
            commitObservedAt: commitObservedAt
        )
        #endif

        selectedMeasureID = confirmation.measureID
        selectedNoteSelection = nil
        canvasMode = .chordEntry
        pendingChordInkConfirmation = nil
        completeEditorGuidedTourStep(.writeChords)
        completeEditorGuidedTourStep(.renderChords)

        #if DEBUG && targetEnvironment(simulator)
        logChordInkCommitTiming(
            acceptedText: candidateText,
            resolution: resolution,
            chordEventID: chordEventID,
            commitMilliseconds: commitMutationMilliseconds
        )
        #endif

        return true
    }

    @discardableResult
    private func commitChordInkBatchCandidates(
        _ candidateTextByID: [UUID: String],
        batch: PendingChordInkBatchConfirmation,
        resolution: ChordEntryDiagnosticResolution
    ) -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        let commitStartedAt = Date()
        #endif
        let acceptedCandidates = batch.confirmations.compactMap { confirmation -> (PendingChordInkConfirmation, String, ChordRecognitionMatch)? in
            guard let candidateText = candidateTextByID[confirmation.id]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !candidateText.isEmpty else {
                return nil
            }

            guard let match = ChordRecognitionCompendium.match(candidateText) else {
                return nil
            }

            return (confirmation, candidateText, match)
        }

        guard acceptedCandidates.count == batch.confirmations.count else {
            presentChordRenderError("One or more chord candidates are not supported yet. Edit the text and try again.")
            IChartTelemetry.record(
                "chord.recognition_failed",
                properties: [
                    "error_code": .string("unsupported_candidate")
                ]
            )
            return false
        }

        var updatedChart = chart
        var committedEvents = [(PendingChordInkConfirmation, String, ChordRecognitionMatch, UUID)]()
        for acceptedCandidate in acceptedCandidates {
            let confirmation = acceptedCandidate.0
            let candidateText = acceptedCandidate.1
            let match = acceptedCandidate.2
            guard let chordEventID = updatedChart.appendRecognizedChordEvent(
                match.symbol,
                rawInput: candidateText,
                to: confirmation.measureID,
                atFraction: confirmation.targetFraction,
                sourceInkData: confirmation.drawingData,
                sourceCandidateSignature: ChordInkUserCorrectionMemoryPolicy.candidateSignature(
                    from: confirmation.candidateTexts
                ),
                sourceRecognitionPipelineVersion: confirmation.result.fallbackPipelineVersion(for: candidateText)
            ) else {
                presentChordRenderError("One of those measures is no longer available. Keep the ink and try again.")
                IChartTelemetry.record(
                    "chord.recognition_failed",
                    properties: [
                        "error_code": .string("missing_measure")
                    ]
                )
                return false
            }

            committedEvents.append((confirmation, candidateText, match, chordEventID))
        }

        _ = updatedChart.setPageHandwrittenChordDrawing(nil)
        chart = updatedChart
        chordInkAutomaticRewriteFailures.reset()

        #if DEBUG && targetEnvironment(simulator)
        let commitMutationMilliseconds = Date().timeIntervalSince(commitStartedAt) * 1_000
        let commitObservedAt = Date()
        for committedEvent in committedEvents {
            recordChordEntryDiagnostic(
                acceptedText: committedEvent.1,
                match: committedEvent.2,
                confirmation: committedEvent.0,
                resolution: resolution,
                chordEventID: committedEvent.3,
                chartSnapshot: updatedChart,
                commitMutationMilliseconds: commitMutationMilliseconds,
                commitObservedAt: commitObservedAt
            )
            logChordInkCommitTiming(
                acceptedText: committedEvent.1,
                resolution: resolution,
                chordEventID: committedEvent.3,
                commitMilliseconds: commitMutationMilliseconds
            )
        }
        #endif

        selectedMeasureID = committedEvents.last?.0.measureID
        selectedNoteSelection = nil
        canvasMode = .chordEntry
        pendingChordInkConfirmation = nil
        pendingChordInkBatchConfirmation = nil
        completeEditorGuidedTourStep(.writeChords)
        completeEditorGuidedTourStep(.renderChords)

        return true
    }

    private func handleChordCorrectionRequested(_ chordEventID: UUID) {
        guard (canvasMode == .chordEntry || canvasMode == .browse),
              pendingChordInkConfirmation == nil,
              pendingChordInkBatchConfirmation == nil,
              pendingChordCorrection == nil,
              let chordEvent = chart.chordEvent(id: chordEventID),
              let measure = chart.measureContainingChordEvent(id: chordEventID) else {
            return
        }

        let pageLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: latestEditorContentSize)
        let sourceSystem = pageLayout.systems.first { system in
            system.measures.contains { $0.chordLayouts.contains { $0.id == chordEventID } }
        }
        let sourceMeasure = sourceSystem?.measures.first { $0.sourceMeasureID == measure.id }
        let sourceGlyph = sourceMeasure?.chordLayouts.first { $0.id == chordEventID }
        let sourceFraction: Double? = sourceMeasure.flatMap { layout in
            guard let sourceGlyph, layout.chordBandFrame.width > 0 else { return nil }
            return Double((sourceGlyph.frame.midX - layout.chordBandFrame.minX) / layout.chordBandFrame.width)
        }
        pendingChordCorrection = PendingChordCorrection(
            chordEventID: chordEventID,
            measureID: measure.id,
            measureIndex: measure.index,
            currentText: chart.displayedChordSymbol(for: chordEvent, in: measure.id).displayText,
            rawInput: chordEvent.rawInput,
            candidateTexts: chordEvent.sourceCandidateSignature,
            enharmonicChoiceTexts: chart.enharmonicChordSpellingTexts(for: chordEvent, in: measure.id),
            sourceInkData: chordEvent.sourceInkData,
            sourceRowNumber: sourceSystem.map { $0.index + 1 },
            sourcePositionFraction: sourceFraction
        )
    }

    private func handleChordCorrectionAccepted(
        _ candidateText: String,
        correction: PendingChordCorrection,
        teachesHandwriting: Bool = false
    ) {
        let shouldReturnToBrowse = canvasMode == .browse
        let trimmedCandidateText = candidateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = ChordRecognitionCompendium.match(trimmedCandidateText) else {
            presentChordRenderError("That chord candidate is not supported yet. Try another candidate or edit the text.")
            return
        }

        guard let originalChordEvent = chart.chordEvent(id: correction.chordEventID) else {
            presentChordRenderError("That chord is no longer available. Try writing it again.")
            return
        }

        var updatedChart = chart
        guard updatedChart.replaceDisplayedChordEvent(
            correction.chordEventID,
            with: match.symbol,
            rawInput: trimmedCandidateText
        ) else {
            presentChordRenderError("That chord is no longer available. Try writing it again.")
            return
        }

        chart = updatedChart

        if teachesHandwriting, let drawingData = originalChordEvent.sourceInkData {
            learnPersonalHandwriting(trimmedCandidateText, drawingData: drawingData, source: .explicitCorrection)
        }

        let previousRecognitionText = originalChordEvent.rawInput ?? originalChordEvent.symbol.displayText
        let didUpdateCorrectionMemory = HandwritingPersonalizationProductPolicy.isAvailable
            ? originalChordEvent.sourceInkData.map { sourceInkData in
                chordInkUserCorrectionMemory.recordRenderedChordCorrection(
                    previousText: previousRecognitionText,
                    displayedPreviousText: correction.currentText,
                    acceptedText: trimmedCandidateText,
                    drawingData: sourceInkData,
                    candidateTexts: originalChordEvent.sourceCandidateSignature
                )
            } ?? false
            : false
        if didUpdateCorrectionMemory {
            persistChordInkUserCorrectionMemory()
        }

        IChartTelemetry.record(
            "chord.rendered_correction_applied",
            properties: [
                "decision": .string(Self.renderedChordCorrectionFeedbackKind(
                    previousRecognitionText: previousRecognitionText,
                    previousRenderedText: correction.currentText,
                    acceptedText: trimmedCandidateText,
                    candidateTexts: originalChordEvent.sourceCandidateSignature
                ))
            ]
        )

        #if DEBUG && targetEnvironment(simulator)
        recordChordCorrectionDiagnostic(
            acceptedText: trimmedCandidateText,
            match: match,
            correction: correction,
            chartSnapshot: updatedChart
        )
        #endif

        selectedChordID = correction.chordEventID
        selectedMeasureID = shouldReturnToBrowse ? nil : correction.measureID
        selectedNoteSelection = nil
        pendingChordCorrection = nil
        canvasMode = shouldReturnToBrowse ? .browse : .chordEntry
    }

    #if DEBUG && targetEnvironment(simulator)
    private func logChordInkProposalTiming(
        result: ChordInkRecognitionResult,
        primaryDecision: ChordInkRecognitionDecision,
        decision: ChordInkRecognitionDecision,
        decisionMilliseconds: Double?
    ) {
        let confidenceGap = decision.confidenceGap ?? -1
        let bestRead = result.match?.displayText ?? "none"
        print(
            String(
                format: "iChart chord proposal: decisionMs=%.0f best=%@ confidence=%.2f primaryAction=%@ finalAction=%@ closeRace=%@ gap=%.2f reason=%@",
                decisionMilliseconds ?? -1,
                bestRead,
                result.confidence,
                primaryDecision.action.rawValue,
                decision.action.rawValue,
                decision.isCloseRace ? "yes" : "no",
                confidenceGap,
                decision.reason
            )
        )
    }

    private func logChordInkCommitTiming(
        acceptedText: String,
        resolution: ChordEntryDiagnosticResolution,
        chordEventID: UUID,
        commitMilliseconds: Double
    ) {
        print(
            String(
                format: "iChart chord commit: commitMs=%.0f accepted=%@ resolution=%@ event=%@",
                commitMilliseconds,
                acceptedText,
                resolution.rawValue,
                chordEventID.uuidString
            )
        )
    }

    private func recordChordEntryDiagnostic(
        acceptedText: String,
        match: ChordRecognitionMatch,
        confirmation: PendingChordInkConfirmation,
        resolution: ChordEntryDiagnosticResolution,
        chordEventID: UUID,
        chartSnapshot: Chart,
        commitMutationMilliseconds: Double?,
        commitObservedAt: Date
    ) {
        let timingEvidence = confirmation.recognitionTiming?.diagnosticEvidence(
            proposalDecisionMilliseconds: confirmation.proposalDecisionMilliseconds,
            commitMutationMilliseconds: commitMutationMilliseconds
        )
        let event = ChordEntryDiagnosticEvent(
            timestamp: .now,
            chartID: chartSnapshot.id,
            chartTitle: chartSnapshot.title,
            measureID: confirmation.measureID,
            measureIndex: confirmation.measureIndex,
            chordEventID: chordEventID,
            resolution: resolution,
            acceptedText: acceptedText,
            previousRenderedDisplayText: nil,
            renderedDisplayText: match.displayText,
            bestCandidateText: confirmation.bestCandidateText,
            suggestedCandidateTexts: confirmation.candidateTexts,
            rawCandidates: confirmation.result.rawCandidates,
            candidateScores: Array(confirmation.result.candidateScores.prefix(12)),
            reviewCandidateScores: Array(confirmation.result.reviewCandidateScores.prefix(4)),
            confidence: confirmation.result.confidence,
            recognitionReason: confirmation.decision.reason,
            wasCloseRace: confirmation.decision.isCloseRace,
            confidenceGap: confirmation.decision.confidenceGap,
            targetFraction: confirmation.targetFraction,
            primaryRecognitionAction: confirmation.primaryDecision.action,
            primaryAcceptedText: confirmation.primaryDecision.acceptedText,
            primaryRecognitionReason: confirmation.primaryDecision.reason,
            primaryWasCloseRace: confirmation.primaryDecision.isCloseRace,
            primaryConfidenceGap: confirmation.primaryDecision.confidenceGap,
            recognitionMetrics: confirmation.result.metrics,
            trustEvidence: confirmation.result.trustEvidence,
            symbolLedger: confirmation.result.symbolLedger,
            symbolLedgerAssessment: confirmation.result.symbolLedger?.assessment(
                primaryDisplayText: match.displayText
            ),
            primarySymbolLedgerAssessment: confirmation.result.symbolLedgerAssessment,
            placementEvidence: chartSnapshot.chordEvent(id: chordEventID)
                .map(ChordEntryPlacementEvidence.init(chordEvent:)),
            timingEvidence: timingEvidence
        )

        pendingChordRenderTimingEvidence[chordEventID] = PendingChordRenderTimingEvidence(
            event: event,
            committedAt: commitObservedAt
        )

        do {
            let recorder = ChordEntryDiagnosticsRecorder.live()
            try recorder.append(event)
            try recorder.reconcileRenderedChordEvents(for: chartSnapshot)
        } catch {
            print("iChart chord diagnostic error: \(error)")
        }
    }

    private func recordPendingChordRenderHandoff() {
        guard !pendingChordRenderTimingEvidence.isEmpty else {
            return
        }

        let pendingEvents = pendingChordRenderTimingEvidence
        pendingChordRenderTimingEvidence.removeAll()
        let observedAt = Date()

        do {
            let recorder = ChordEntryDiagnosticsRecorder.live()
            for (chordEventID, pending) in pendingEvents {
                var event = pending.event
                var timingEvidence = event.timingEvidence ?? ChordEntryTimingEvidence(
                    requestedDelayMilliseconds: nil,
                    idleMilliseconds: nil,
                    recognitionMilliseconds: nil,
                    recognitionTotalMilliseconds: nil,
                    proposalDecisionMilliseconds: nil,
                    commitMutationMilliseconds: nil,
                    renderHandoffMilliseconds: nil
                )
                let renderHandoffMilliseconds = observedAt.timeIntervalSince(pending.committedAt) * 1_000
                timingEvidence.renderHandoffMilliseconds = renderHandoffMilliseconds
                event.timestamp = observedAt
                event.timingEvidence = timingEvidence
                try recorder.replaceLatestMatchingEvent(with: event)
                print(
                    String(
                        format: "iChart chord render: renderHandoffMs=%.0f event=%@ accepted=%@",
                        renderHandoffMilliseconds,
                        chordEventID.uuidString,
                        event.acceptedText
                    )
                )
            }
        } catch {
            print("iChart chord render diagnostic error: \(error)")
        }
    }

    private func recordChordCorrectionDiagnostic(
        acceptedText: String,
        match: ChordRecognitionMatch,
        correction: PendingChordCorrection,
        chartSnapshot: Chart
    ) {
        let event = ChordEntryDiagnosticEvent(
            timestamp: .now,
            chartID: chartSnapshot.id,
            chartTitle: chartSnapshot.title,
            measureID: correction.measureID,
            measureIndex: correction.measureIndex,
            chordEventID: correction.chordEventID,
            resolution: .renderedChordCorrection,
            acceptedText: acceptedText,
            previousRenderedDisplayText: correction.currentText,
            renderedDisplayText: match.displayText,
            bestCandidateText: correction.currentText,
            suggestedCandidateTexts: correction.candidateTexts,
            rawCandidates: correction.candidateTexts,
            candidateScores: [],
            confidence: 0,
            recognitionReason: "Rendered chord correction.",
            wasCloseRace: false,
            confidenceGap: nil,
            targetFraction: nil,
            placementEvidence: chartSnapshot.chordEvent(id: correction.chordEventID)
                .map(ChordEntryPlacementEvidence.init(chordEvent:))
        )

        do {
            let recorder = ChordEntryDiagnosticsRecorder.live()
            try recorder.append(event)
            try recorder.reconcileRenderedChordEvents(for: chartSnapshot)
        } catch {
            print("iChart chord diagnostic error: \(error)")
        }
    }

    #endif

    private func learnPersonalHandwriting(_ text: String, drawingData: Data, source: PersonalInkExampleSource) {
        guard HandwritingPersonalizationProductPolicy.isAvailable else { return }
        PersonalInkLearning.record(text: text, drawingData: drawingData, source: source,
                                   captureContext: personalReviewIntakeContext,
                                   completion: handlePersonalLearningError)
    }

    private func learnReviewedPersonalHandwriting(_ text: String, confirmation: PendingChordInkConfirmation) {
        guard HandwritingPersonalizationProductPolicy.isAvailable else { return }
        PersonalInkLearning.recordReview(text: text, presentedText: confirmation.bestCandidateText,
                                         drawingData: confirmation.drawingData,
                                         captureContext: personalReviewIntakeContext,
                                         completion: handlePersonalLearningError)
    }

    private var personalReviewIntakeContext: PersonalInkCaptureContext {
        // Review can reuse stored chart ink; this is the review intake session,
        // not a claim that the strokes were first acquired at this moment.
        .init(sessionID: personalLearningSessionID, origin: .chartReview,
              chartStyle: PersonalInkCaptureContext.chartStyleToken(for: chart.layoutStyle.rawValue))
    }

    private func handlePersonalLearningError(_ error: String?) {
        if let error {
            presentChordRenderError("The chord was saved, but its handwriting example was not: \(error)")
        }
    }

    private func scheduleChordEntryDiagnosticReconciliation(for chartSnapshot: Chart) {
        #if DEBUG && targetEnvironment(simulator)
        let hasRenderedChordEvents = chartSnapshot.systems
            .flatMap(\.measures)
            .contains { !$0.chordEvents.isEmpty }
        guard hasRenderedChordEvents else {
            pendingChordDiagnosticReconciliationWorkItem?.cancel()
            pendingChordDiagnosticReconciliationWorkItem = nil
            return
        }

        pendingChordDiagnosticReconciliationWorkItem?.cancel()
        let workItem = DispatchWorkItem {
            do {
                _ = try ChordEntryDiagnosticsRecorder.live()
                    .reconcileRenderedChordEvents(for: chartSnapshot)
            } catch {
                print("iChart chord diagnostic reconciliation error: \(error)")
            }
        }
        pendingChordDiagnosticReconciliationWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private func handleChordInkFixtureCopyRequested(
        _ candidateText: String,
        confirmation: PendingChordInkConfirmation
    ) -> ChordInkFixtureCopyResult {
        let trimmedCandidate = candidateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = ChordRecognitionCompendium.match(trimmedCandidate) else {
            return .failed("Unsupported chord. Use a supported target like C, Bb, F#, C-, C-△7, C△7, C7alt, Db7(b9), or G/B.")
        }

        do {
            let fixtureJSON = try ChordInkFixtureExporter.fixtureJSONString(
                expectedDisplayText: trimmedCandidate,
                drawingData: confirmation.drawingData
            )

            #if canImport(UIKit)
            UIPasteboard.general.string = fixtureJSON
            return .copied(
                displayText: match.displayText,
                fixtureName: ChordInkFixtureExporter.fixtureName(for: trimmedCandidate)
            )
            #else
            return .copied(displayText: fixtureJSON, fixtureName: "clipboard")
            #endif
        } catch {
            return .failed("Could not copy this ink sample. Keep the ink and try again.")
        }
    }
    #endif

    private func handleChordInkRewriteRequested() {
        chordInkAutomaticRewriteFailures.reset()
        clearChordInkForRewrite()
    }

    private func handleBackToChordInk() {
        pendingManualChordRender = nil
        chordRenderStatus = nil
        pendingChordInkConfirmation = nil
        pendingChordInkBatchConfirmation = nil
        automaticReviewFocusedDraftID = nil
        canvasMode = .chordEntry
    }

    private func handleChordBatchReviewDismissed() {
        guard canvasMode == .chordEntry, pendingChordInkBatchConfirmation == nil else { return }
        automaticReviewFocusedDraftID = nil
        if manualRenderWithPreview {
            _ = chordDraftRenderCoordinator.prepareManualPreviewForReview()
            return
        }
        guard hasAutomaticSourceInk else { return }
        // A completed reader may have updated its current census while the
        // review panel held the visible snapshot. Replay only that verified
        // state; dismissing review never starts a reader or arms a render.
        isReplayingAutomaticChordCensus = true
        let replayed = chordDraftRenderCoordinator.replayCurrentAutomaticChordCensus()
        isReplayingAutomaticChordCensus = false
        if !replayed {
            automaticChordFeedback = .init(
                reasonsByDraftID: Dictionary(uniqueKeysWithValues: chordPreviewState.draftChords.map {
                    ($0.id, ChordInkAutomaticRenderReason.needsSourceRefresh)
                }), globalReason: .needsSourceRefresh)
            automaticChordFeedbackNow = Date()
        }
    }

    private func handleChordDraftRewriteRequested(_ confirmation: PendingChordInkConfirmation) {
        guard let draft = chordPreviewState.draftChords.first(where: { $0.id == confirmation.id }),
              draft.drawingData == confirmation.drawingData,
              let outcome = chordDraftRenderCoordinator.rewrite(chart: chart, state: chordPreviewState, draft: draft) else {
            presentChordRenderError("This chord's ink changed or shares a stroke with other ink. Nothing was erased. Return to ink and use the eraser on that chord.")
            return
        }
        chart = outcome.chart
        handleBackToChordInk()
        chordReviewEditCache.removeEdit(for: confirmation, chartID: chart.id)
        chordPreviewState.discard()
        resetAutomaticChordFeedback()
    }

    private func clearChordInkForRewrite() {
        var updatedChart = chart
        _ = updatedChart.setPageHandwrittenChordDrawing(nil)
        chart = updatedChart
        pendingChordInkConfirmation = nil
        pendingChordInkBatchConfirmation = nil
        chordDraftRenderInvalidationRequestID = UUID()
        chordPreviewState.discard()
        canvasMode = .chordEntry
        chordReviewEditCache.removeAll()
        chordDraftRenderCoordinator.lastInputAt = nil
        chordDraftRenderCoordinator.renderSessionReadyAt = nil
        resetAutomaticChordFeedback()
    }

    private func persistChordInkUserCorrectionMemory() {
        guard HandwritingPersonalizationProductPolicy.isAvailable else { return }
        do {
            try chordInkUserCorrectionMemoryStore.save(chordInkUserCorrectionMemory)
        } catch {
            #if DEBUG && targetEnvironment(simulator)
            print("iChart chord user correction memory error: \(error)")
            #endif
        }
    }

    private static func renderedChordCorrectionFeedbackKind(
        previousRecognitionText: String,
        previousRenderedText: String,
        acceptedText: String,
        candidateTexts: [String]
    ) -> String {
        let previousRecognitionDisplayText = ChordRecognitionCompendium
            .match(previousRecognitionText)?
            .displayText
        let previousRenderedDisplayText = ChordRecognitionCompendium
            .match(previousRenderedText)?
            .displayText
        let acceptedDisplayText = ChordRecognitionCompendium
            .match(acceptedText)?
            .displayText

        guard previousRecognitionDisplayText == previousRenderedDisplayText else {
            return "display_space_mismatch"
        }
        guard previousRecognitionDisplayText != acceptedDisplayText else {
            return "equivalent_spelling"
        }

        let signature = ChordInkUserCorrectionMemoryPolicy.candidateSignature(from: candidateTexts)
        return acceptedDisplayText.map(signature.contains) == true
            ? "candidate_replacement"
            : "outside_candidates"
    }

    private func handleNoteSelectionChanged(_ selection: LeadSheetNoteSelection?) {
        guard allowsUserFacingRhythmNoteEditing else {
            selectedNoteSelection = nil
            noteEditMenuStage = .actions
            isNoteEditMenuPresented = false
            return
        }

        selectedNoteSelection = selection
        if selection != nil {
            selectedMeasureID = nil
            noteEditMenuStage = .actions
            isNoteEditMenuPresented = true
        }
    }

    private var selectedRhythmValue: RhythmValue? {
        guard let selectedNoteSelection,
              let values = chart.measure(id: selectedNoteSelection.measureID)?.rhythmMap?.values,
              values.indices.contains(selectedNoteSelection.noteIndex) else {
            return nil
        }

        return values[selectedNoteSelection.noteIndex]
    }

    private func handleSelectedNoteRhythmReplacement(_ rhythmValue: RhythmValue) {
        guard let selectedNoteSelection else {
            noteEditErrorMessage = "Select a rhythm note first, then choose the replacement value."
            showingNoteEditError = true
            isNoteEditMenuPresented = false
            return
        }

        var updatedChart = chart
        let result = updatedChart.replaceMeasureRhythmValue(
            rhythmValue,
            at: selectedNoteSelection.noteIndex,
            in: selectedNoteSelection.measureID
        )

        guard result.didApply else {
            noteEditErrorMessage = noteEditFailureMessage(for: result)
            showingNoteEditError = true
            isNoteEditMenuPresented = false
            return
        }

        chart = updatedChart
        self.selectedNoteSelection = selectedNoteSelection
        noteEditMenuStage = .actions
        isNoteEditMenuPresented = false
    }

    private func noteEditFailureMessage(for result: MeasureRhythmReplacementResult) -> String {
        switch result {
        case .applied, .unchanged:
            return "That rhythm is already selected."
        case .missingMeasure:
            return "That measure is no longer available."
        case .missingRhythmMap:
            return "That note is not part of an editable rhythm sketch yet."
        case .invalidNoteIndex:
            return "That rhythm note is no longer available."
        case .unsupportedRhythmValue:
            return "Choose a single rhythm or rest value."
        case .invalidMeterFit(let status):
            return "That replacement would make the measure \(noteEditStatusDescription(status)). Choose a value with the same duration for now, or adjust the surrounding rhythms first."
        }
    }

    private func noteEditStatusDescription(_ status: MeasureRhythmMapStatus) -> String {
        switch status {
        case .empty:
            return "empty"
        case .exact:
            return "fit"
        case .underfilled(let beats):
            return "short by \(formattedBeatCount(beats)) beats"
        case .overflow(let beats):
            return "over by \(formattedBeatCount(beats)) beats"
        case .invalidSubdivision:
            return "off the measure grid"
        }
    }

    private func editorHorizontalPadding(for _: CGFloat) -> CGFloat {
        return 10
    }

    private func editorVerticalPadding(for height: CGFloat) -> CGFloat {
        height >= 900 ? 20 : 14
    }

    private func canvasHeight(for availableSize: CGSize) -> CGFloat {
        canvasGeometryCache.canvasHeight(for: chart, pageSize: availableSize)
    }

    private func chordTranspositionOptionTitle(_ semitones: Int) -> String {
        Chart.intervalDisplayText(forNormalizedSemitones: semitones)
    }

    private func formattedBeatCount(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.0001 {
            return String(Int(value.rounded()))
        }

        return String(format: "%.1f", value)
    }
}

private struct ToolGuideResumeSnapshot {
    let chartID: UUID
    let source: PKDrawing
    let lastInputAt: Date?
    let readyAt: Date?
}

private enum EditorSheet: Identifiable {
    case upgrade(EntitledFeature)
    case export(ExportedPDF)

    var id: String {
        switch self {
        case .upgrade(let feature):
            return "upgrade-\(feature.id)"
        case .export(let exportedPDF):
            return "export-\(exportedPDF.id.absoluteString)"
        }
    }
}

enum ChordDiagnosticPreviewScrollPolicy {
    #if canImport(UIKit)
    static var allowedTouchTypes: [NSNumber] {
        allowedTouchTypes()
    }

    static func allowedTouchTypes(
        environment: LeadSheetLiveInkInputPolicy.RuntimeEnvironment = .current
    ) -> [NSNumber] {
        switch environment {
        case .device:
            return [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        case .simulator:
            return [
                NSNumber(value: UITouch.TouchType.direct.rawValue),
                NSNumber(value: UITouch.TouchType.pencil.rawValue)
            ]
        }
    }
    #endif

    static func isScrollEnabled(itemCount: Int) -> Bool {
        itemCount > 0
    }
}

private struct ChordDiagnosticPreviewStrip: View {
    let items: [ChordDiagnosticPreviewItem]

    var body: some View {
        ChordDiagnosticPreviewPencilScrollView(
            isScrollEnabled: ChordDiagnosticPreviewScrollPolicy.isScrollEnabled(itemCount: items.count)
        ) {
            ChordDiagnosticPreviewStripContent(items: items)
        }
        .frame(
            width: ChordDiagnosticPreviewMetrics.stripWidth,
            height: ChordDiagnosticPreviewMetrics.stripHeight,
            alignment: .leading
        )
        .background(Color.primary.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .foregroundStyle(Color.primary)
    }
}

enum ChordDiagnosticBarlineSymbolGeometry {
    struct Geometry {
        let barSegments: [CGRect]
    }

    static func width(for kind: DraftBarlineKind) -> CGFloat {
        kind == .double ? 20 : 16
    }

    static func geometry(for kind: DraftBarlineKind, in bounds: CGRect) -> Geometry {
        let centerX = bounds.midX
        let top = bounds.minY + 5
        let height = max(1, bounds.height - 10)
        let bar = CGRect(x: centerX - 1, y: top, width: 2, height: height)
        if kind == .double {
            return Geometry(barSegments: [bar.offsetBy(dx: -3, dy: 0), bar.offsetBy(dx: 3, dy: 0)])
        }
        return Geometry(barSegments: [bar])
    }
}

struct ChordDiagnosticBarlineSymbol: View {
    let kind: DraftBarlineKind

    var body: some View {
        Canvas { context, size in
            let geometry = ChordDiagnosticBarlineSymbolGeometry.geometry(for: kind, in: CGRect(origin: .zero, size: size))
            for bar in geometry.barSegments { context.fill(Path(roundedRect: bar, cornerRadius: 0.5), with: .foreground) }
        }
        .frame(width: ChordDiagnosticBarlineSymbolGeometry.width(for: kind), height: 28)
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityLabel(kind.displayName)
    }
}

enum ChordDiagnosticPreviewOrderPolicy {
    static func visualOrder(for draft: ChordInkDraft) -> Double {
        draft.laneLocation?.visualOrder
            ?? draft.visualOrder
            ?? Double(draft.measureIndex) + (draft.targetFraction ?? 0)
    }
}

struct ChordDiagnosticPreviewStripContent: View {
    let items: [ChordDiagnosticPreviewItem]

    var body: some View {
        HStack(spacing: ChordDiagnosticPreviewMetrics.itemSpacing) {
            if items.isEmpty {
                Text("-")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: ChordDiagnosticPreviewMetrics.placeholderWidth)
            } else {
                ForEach(items) { item in
                    switch item.kind {
                    case .chord(let text):
                        Text(text)
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .padding(.horizontal, 7)
                            .frame(minWidth: ChordDiagnosticPreviewMetrics.chordMinWidth, minHeight: 28)
                            .background(Color.primary.opacity(0.055))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    case .barline(let kind):
                        ChordDiagnosticBarlineSymbol(kind: kind)
                    case .ending(let label):
                        Text(label)
                            .font(.caption.weight(.bold))
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 7)
                            .padding(.top, 5)
                            .frame(minHeight: 28)
                            .overlay(alignment: .top) {
                                GeometryReader { geometry in
                                    Path { path in
                                        path.move(to: CGPoint(x: 1, y: 6))
                                        path.addLine(to: CGPoint(x: 1, y: 1))
                                        path.addLine(to: CGPoint(x: max(1, geometry.size.width - 1), y: 1))
                                    }
                                    .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .square))
                                }
                                .frame(height: 6)
                            }
                            .accessibilityLabel("Ending \(label)")
                    }
                }
            }
        }
        .padding(.horizontal, ChordDiagnosticPreviewMetrics.horizontalInset)
        .frame(minWidth: ChordDiagnosticPreviewMetrics.stripWidth, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct ChordDiagnosticPreviewPencilScrollView<Content: View>: View {
    let isScrollEnabled: Bool
    private let content: Content

    init(isScrollEnabled: Bool, @ViewBuilder content: () -> Content) {
        self.isScrollEnabled = isScrollEnabled
        self.content = content()
    }

    var body: some View {
        #if canImport(UIKit)
        ChordDiagnosticPreviewUIKitScrollView(
            isScrollEnabled: isScrollEnabled,
            content: content
        )
        #else
        ScrollView(.horizontal, showsIndicators: false) {
            content
        }
        .scrollDisabled(!isScrollEnabled)
        #endif
    }
}

#if canImport(UIKit)
private struct ChordDiagnosticPreviewUIKitScrollView<Content: View>: UIViewRepresentable {
    let isScrollEnabled: Bool
    let content: Content

    func makeCoordinator() -> Coordinator {
        Coordinator(content: content)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.backgroundColor = .clear
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = isScrollEnabled
        scrollView.alwaysBounceVertical = false
        scrollView.bounces = true
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.panGestureRecognizer.allowedTouchTypes = ChordDiagnosticPreviewScrollPolicy.allowedTouchTypes

        let hostingView = context.coordinator.hostingController.view!
        hostingView.backgroundColor = .clear
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(hostingView)

        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            hostingView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.hostingController.rootView = content
        context.coordinator.hostingController.view.invalidateIntrinsicContentSize()
        scrollView.isScrollEnabled = isScrollEnabled
        scrollView.alwaysBounceHorizontal = isScrollEnabled
        scrollView.panGestureRecognizer.allowedTouchTypes = ChordDiagnosticPreviewScrollPolicy.allowedTouchTypes
    }

    final class Coordinator {
        let hostingController: UIHostingController<Content>

        init(content: Content) {
            hostingController = UIHostingController(rootView: content)
            hostingController.sizingOptions = .intrinsicContentSize
        }
    }
}
#endif

struct ChordDiagnosticPreviewItem: Identifiable {
    enum Kind {
        case chord(String)
        case barline(DraftBarlineKind)
        case ending(String)
    }

    let id: String
    let visualOrder: Double
    let kind: Kind
}

enum ChordDiagnosticPreviewMetrics {
    static let stripWidth: CGFloat = 216
    static let stripHeight: CGFloat = 42
    static let chordMinWidth: CGFloat = 32
    static let placeholderWidth: CGFloat = 32
    static let itemSpacing: CGFloat = 8
    static let horizontalInset: CGFloat = 7
    static let nonScrollingItemCount = 5
    static let statusWidth: CGFloat = 136
}

private struct RhythmDiagnosticPreviewStrip: View {
    let values: [RhythmValue]
    let meter: Meter
    let tieOutSlotIndices: Set<Int>

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                HStack(spacing: RhythmDiagnosticPreviewMetrics.glyphSpacing) {
                    if values.isEmpty {
                        RhythmDiagnosticPreviewStaffPlaceholder()
                    } else {
                        ForEach(Array(RhythmDiagnosticPreviewItem.items(for: values, meter: meter).enumerated()), id: \.offset) { _, item in
                            switch item {
                            case .single(let value):
                                RhythmDiagnosticPreviewGlyph(value: value)
                            case .beamedGroup(let values):
                                RhythmDiagnosticPreviewBeamedGroup(values: values)
                            }
                        }
                    }
                }
                .padding(.horizontal, RhythmDiagnosticPreviewMetrics.horizontalInset)

                RhythmDiagnosticTieOverlay(
                    values: values,
                    tieOutSlotIndices: tieOutSlotIndices
                )
            }
            .frame(minWidth: RhythmDiagnosticPreviewMetrics.stripWidth, alignment: .leading)
        }
        .scrollDisabled(values.count <= RhythmDiagnosticPreviewMetrics.nonScrollingGlyphCount)
        .frame(
            width: RhythmDiagnosticPreviewMetrics.stripWidth,
            height: RhythmDiagnosticPreviewMetrics.stripHeight,
            alignment: .leading
        )
        .background(Color.primary.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .foregroundStyle(Color.primary)
    }
}

private enum RhythmDiagnosticPreviewMetrics {
    static let stripWidth: CGFloat = 216
    static let stripHeight: CGFloat = 42
    static let glyphWidth: CGFloat = 30
    static let glyphHeight: CGFloat = 42
    static let glyphSpacing: CGFloat = 8
    static let horizontalInset: CGFloat = 7
    static let nonScrollingGlyphCount = 5
    static let statusWidth: CGFloat = 178
    static let notePointSize: CGFloat = 30
    static let wholeNotePointSize: CGFloat = 26
    static let restPointSize: CGFloat = 27
    static let restBlockPointSize: CGFloat = 23
    static let slashPointSize: CGFloat = 27
    static let dotSize: CGFloat = 5
    static let glyphVerticalOffset: CGFloat = -2
    static let noteVerticalOffset: CGFloat = -13
    static let wholeNoteVerticalOffset: CGFloat = -9
    static let beamedGlyphAdvance: CGFloat = 27
    static let beamedDottedTrailingAllowance: CGFloat = 10
    static let beamedDotRightPadding: CGFloat = 1.5
    static let beamedStemWidth: CGFloat = 1.5
    static let beamThickness: CGFloat = 4
    static let tieHeight: CGFloat = 6
    static let tieYOffset: CGFloat = -1
}

private enum RhythmDiagnosticPreviewItem {
    case single(RhythmValue)
    case beamedGroup([RhythmValue])

    static func items(for values: [RhythmValue], meter: Meter) -> [RhythmDiagnosticPreviewItem] {
        var items: [RhythmDiagnosticPreviewItem] = []
        var index = 0

        while index < values.count {
            let value = values[index]
            guard value.isDiagnosticPreviewBeamable else {
                items.append(.single(value))
                index += 1
                continue
            }

            var endIndex = index + 1
            while endIndex < values.count,
                  RhythmRecognitionContextRules.allowsBeamAcrossBoundary(
                    beforeValueAt: endIndex,
                    in: values,
                    meter: meter
                  ) {
                endIndex += 1
            }

            let groupValues = Array(values[index..<endIndex])
            if groupValues.count > 1 {
                items.append(.beamedGroup(groupValues))
            } else {
                items.append(.single(value))
            }
            index = endIndex
        }

        return items
    }
}

private extension RhythmValue {
    var isDiagnosticPreviewBeamable: Bool {
        switch self {
        case .eighth, .dottedEighth, .sixteenth:
            return true
        case .slash, .sixteenthRest, .eighthRest, .quarter, .quarterRest, .dottedQuarterRest, .dottedQuarter,
             .half, .halfRest, .dottedHalf, .whole, .wholeRest, .measureRepeat, .tiedContinuation:
            return false
        }
    }
}

private struct RhythmDiagnosticPreviewStaffPlaceholder: View {
    var body: some View {
        VStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { _ in
                Rectangle()
                    .fill(Color.primary.opacity(0.16))
                    .frame(height: 1)
            }
        }
        .frame(
            width: RhythmDiagnosticPreviewMetrics.stripWidth - RhythmDiagnosticPreviewMetrics.horizontalInset * 2,
            height: RhythmDiagnosticPreviewMetrics.stripHeight
        )
    }
}

private struct RhythmDiagnosticPreviewGlyph: View {
    let value: RhythmValue

    var body: some View {
        ZStack {
            switch value {
            case .wholeRest:
                RhythmRestBlockContextPreview(
                    value: .wholeRest,
                    width: glyphFrameWidth,
                    height: RhythmDiagnosticPreviewMetrics.glyphHeight,
                    staffLineWidth: 30,
                    blockWidth: 18,
                    blockHeight: 5,
                    staffLineOpacity: 0.32
                )
            case .halfRest:
                RhythmRestBlockContextPreview(
                    value: .halfRest,
                    width: glyphFrameWidth,
                    height: RhythmDiagnosticPreviewMetrics.glyphHeight,
                    staffLineWidth: 30,
                    blockWidth: 18,
                    blockHeight: 5,
                    staffLineOpacity: 0.32
                )
            case .quarterRest:
                symbol(.quarterRest, size: RhythmDiagnosticPreviewMetrics.restPointSize)
                    .offset(y: RhythmDiagnosticPreviewMetrics.glyphVerticalOffset)
            case .dottedQuarterRest:
                symbol(.quarterRest, size: RhythmDiagnosticPreviewMetrics.restPointSize)
                    .offset(y: RhythmDiagnosticPreviewMetrics.glyphVerticalOffset)
                dot
            case .eighthRest:
                symbol(.eighthRest, size: RhythmDiagnosticPreviewMetrics.restPointSize)
                    .offset(y: RhythmDiagnosticPreviewMetrics.glyphVerticalOffset + 1)
            case .sixteenthRest:
                symbol(.sixteenthRest, size: RhythmDiagnosticPreviewMetrics.restPointSize)
                    .offset(y: RhythmDiagnosticPreviewMetrics.glyphVerticalOffset - 4)
            case .whole:
                symbol(.noteWhole, size: RhythmDiagnosticPreviewMetrics.wholeNotePointSize)
                    .offset(y: RhythmDiagnosticPreviewMetrics.wholeNoteVerticalOffset)
            case .measureRepeat:
                Text(ChordSymbol.chordRepeatDisplayText)
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .offset(y: RhythmDiagnosticPreviewMetrics.glyphVerticalOffset + 2)
            case .half:
                noteSymbol(.noteHalfDown)
            case .dottedHalf:
                noteSymbol(.noteHalfDown)
                dot
            case .slash:
                symbol(.slashNotehead, size: RhythmDiagnosticPreviewMetrics.slashPointSize)
                    .offset(y: RhythmDiagnosticPreviewMetrics.glyphVerticalOffset)
            case .quarter:
                noteSymbol(.noteQuarterDown)
            case .dottedQuarter:
                noteSymbol(.noteQuarterDown)
                dot
            case .dottedEighth:
                noteSymbol(.note8thDown)
                dot
            case .eighth:
                noteSymbol(.note8thDown)
            case .sixteenth:
                noteSymbol(.note16thDown)
            case .tiedContinuation:
                RhythmDiagnosticTieShape()
                    .stroke(Color.primary, lineWidth: 1.4)
                    .frame(width: 24, height: 12)
                    .offset(y: -3)
            }
        }
        .frame(
            width: glyphFrameWidth,
            height: RhythmDiagnosticPreviewMetrics.glyphHeight
        )
        .clipped()
    }

    private func noteSymbol(_ symbol: NotationGlyphCatalog.Symbol) -> some View {
        self.symbol(symbol, size: RhythmDiagnosticPreviewMetrics.notePointSize)
            .offset(x: 1, y: RhythmDiagnosticPreviewMetrics.noteVerticalOffset)
    }

    private var dot: some View {
        Circle()
            .fill(Color.primary)
            .frame(
                width: RhythmDiagnosticPreviewMetrics.dotSize,
                height: RhythmDiagnosticPreviewMetrics.dotSize
            )
            .offset(x: 13, y: dotYOffset)
    }

    private func symbol(_ symbol: NotationGlyphCatalog.Symbol, size: CGFloat) -> Text {
        Text(NotationGlyphCatalog.glyph(for: symbol) ?? "")
            .font(NotationFontPreset.bravura.notationPreviewFont(size: size))
    }

    private var glyphFrameWidth: CGFloat {
        if value == .wholeRest || value == .halfRest {
            return RhythmDiagnosticPreviewMetrics.glyphWidth + 10
        }

        return value.isDottedReferenceValue
            ? RhythmDiagnosticPreviewMetrics.glyphWidth + 6
            : RhythmDiagnosticPreviewMetrics.glyphWidth
    }

    private var dotYOffset: CGFloat {
        switch value {
        case .dottedQuarter:
            return RhythmDiagnosticPreviewMetrics.noteVerticalOffset + 5
        case .dottedQuarterRest:
            return RhythmDiagnosticPreviewMetrics.glyphVerticalOffset + 5
        case .dottedEighth, .dottedHalf:
            return RhythmDiagnosticPreviewMetrics.noteVerticalOffset + 8
        case .slash, .sixteenth, .sixteenthRest, .eighth, .eighthRest, .quarter, .quarterRest,
             .half, .halfRest, .whole, .wholeRest, .measureRepeat, .tiedContinuation:
            return RhythmDiagnosticPreviewMetrics.glyphVerticalOffset + 8
        }
    }
}

private struct RhythmDiagnosticPreviewBeamedGroup: View {
    let values: [RhythmValue]

    var body: some View {
        RhythmDiagnosticPreviewBeamedShape(values: values)
            .fill(Color.primary)
            .accessibilityHidden(true)
            .frame(
                width: previewWidth,
                height: RhythmDiagnosticPreviewMetrics.glyphHeight
            )
            .clipped()
    }

    private var previewWidth: CGFloat {
        let baseWidth = CGFloat(max(2, values.count)) * RhythmDiagnosticPreviewMetrics.beamedGlyphAdvance
        guard values.last == .dottedEighth else {
            return baseWidth
        }
        return baseWidth + RhythmDiagnosticPreviewMetrics.beamedDottedTrailingAllowance
    }
}

private struct RhythmDiagnosticPreviewBeamedShape: Shape {
    let values: [RhythmValue]

    func path(in rect: CGRect) -> Path {
        let noteCount = max(2, values.count)
        let trailingDotAllowance = values.prefix(noteCount).last == .dottedEighth
            ? RhythmDiagnosticPreviewMetrics.beamedDottedTrailingAllowance
            : 0
        let contentRect = CGRect(
            x: rect.minX,
            y: rect.minY,
            width: max(1, rect.width - trailingDotAllowance),
            height: rect.height
        )
        let advance = contentRect.width / CGFloat(noteCount)
        let stemWidth = RhythmDiagnosticPreviewMetrics.beamedStemWidth
        let beamThickness = RhythmDiagnosticPreviewMetrics.beamThickness
        let beamY = contentRect.maxY - 25
        let headWidth = min(11, advance * 0.42)
        let headHeight = max(11, contentRect.height * 0.27)
        let headCenterY = contentRect.minY + contentRect.height * 0.05
        let stemAnchorRatio: CGFloat = 0.66
        let firstStemX = contentRect.minX + advance * stemAnchorRatio
        let lastStemX = contentRect.minX + CGFloat(noteCount - 1) * advance + advance * stemAnchorRatio

        var path = Path()
        path.addRect(CGRect(
            x: firstStemX,
            y: beamY,
            width: max(stemWidth, lastStemX - firstStemX + stemWidth),
            height: beamThickness
        ))
        path.addPath(secondaryBeamPath(
            in: contentRect,
            advance: advance,
            stemAnchorRatio: stemAnchorRatio,
            stemWidth: stemWidth,
            beamY: beamY - beamThickness - 3,
            beamThickness: max(beamThickness * 0.82, 2.5)
        ))

        for index in 0..<noteCount {
            let originX = contentRect.minX + CGFloat(index) * advance
            let stemX = originX + advance * stemAnchorRatio
            path.addRect(CGRect(
                x: stemX,
                y: headCenterY,
                width: stemWidth,
                height: max(1, beamY - headCenterY)
            ))
            path.addEllipse(in: CGRect(
                x: stemX - headWidth + stemWidth,
                y: headCenterY - headHeight / 2,
                width: headWidth,
                height: headHeight
            ))
            if values.indices.contains(index),
               values[index] == .dottedEighth {
                let dotSize = min(5, max(3.5, headWidth * 0.46))
                let dotX = min(
                    stemX + dotSize * 1.3,
                    rect.maxX - dotSize - RhythmDiagnosticPreviewMetrics.beamedDotRightPadding
                )
                path.addEllipse(in: CGRect(
                    x: dotX,
                    y: headCenterY - dotSize * 0.55,
                    width: dotSize,
                    height: dotSize
                ))
            }
        }

        return path
    }

    private func secondaryBeamPath(
        in rect: CGRect,
        advance: CGFloat,
        stemAnchorRatio: CGFloat,
        stemWidth: CGFloat,
        beamY: CGFloat,
        beamThickness: CGFloat
    ) -> Path {
        var path = Path()
        let noteCount = max(2, values.count)
        let normalizedValues = Array(values.prefix(noteCount))

        func stemX(at index: Int) -> CGFloat {
            rect.minX + CGFloat(index) * advance + advance * stemAnchorRatio
        }

        var index = 0
        while index < normalizedValues.count {
            guard normalizedValues[index] == .sixteenth else {
                index += 1
                continue
            }

            let runStart = index
            while index < normalizedValues.count,
                  normalizedValues[index] == .sixteenth {
                index += 1
            }
            let runEnd = index - 1

            if runEnd > runStart {
                let startX = stemX(at: runStart)
                let endX = stemX(at: runEnd)
                path.addRect(CGRect(
                    x: startX,
                    y: beamY,
                    width: max(stemWidth, endX - startX + stemWidth),
                    height: beamThickness
                ))
            } else {
                let anchorX = stemX(at: runStart)
                let pointsRight = runStart == 0 || runStart < normalizedValues.count - 1
                let width = min(advance * 0.72, 20)
                path.addRect(CGRect(
                    x: pointsRight ? anchorX : anchorX - width + stemWidth,
                    y: beamY,
                    width: width,
                    height: beamThickness
                ))
            }
        }

        return path
    }
}

private struct RhythmDiagnosticTieShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY)
        )
        return path
    }
}

private struct RhythmDiagnosticTieOverlay: View {
    let values: [RhythmValue]
    let tieOutSlotIndices: Set<Int>

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(validTieIndices, id: \.self) { index in
                RhythmDiagnosticTieShape()
                    .stroke(Color.primary, lineWidth: 1.35)
                    .frame(
                        width: tieWidth(from: index),
                        height: RhythmDiagnosticPreviewMetrics.tieHeight
                    )
                    .offset(
                        x: tieStartX(from: index),
                        y: RhythmDiagnosticPreviewMetrics.tieYOffset
                    )
                    .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }

    private var validTieIndices: [Int] {
        tieOutSlotIndices
            .filter { index in
                values.indices.contains(index)
                    && values.indices.contains(index + 1)
                    && values[index].supportsPitchedLeadSheetNote
                    && values[index + 1].supportsPitchedLeadSheetNote
            }
            .sorted()
    }

    private func tieStartX(from index: Int) -> CGFloat {
        glyphLeadingX(at: index) + glyphWidth(at: index) * 0.55
    }

    private func tieWidth(from index: Int) -> CGFloat {
        let startX = tieStartX(from: index)
        let endX = glyphLeadingX(at: index + 1) + glyphWidth(at: index + 1) * 0.45
        return max(CGFloat(18), endX - startX)
    }

    private func glyphLeadingX(at index: Int) -> CGFloat {
        let precedingWidths = values.prefix(index).reduce(CGFloat(0)) { partialResult, value in
            partialResult + glyphWidth(for: value)
        }
        let precedingSpacing = CGFloat(index) * RhythmDiagnosticPreviewMetrics.glyphSpacing
        return RhythmDiagnosticPreviewMetrics.horizontalInset + precedingWidths + precedingSpacing
    }

    private func glyphWidth(at index: Int) -> CGFloat {
        guard values.indices.contains(index) else {
            return RhythmDiagnosticPreviewMetrics.glyphWidth
        }
        return glyphWidth(for: values[index])
    }

    private func glyphWidth(for value: RhythmValue) -> CGFloat {
        value.isDottedReferenceValue
            ? RhythmDiagnosticPreviewMetrics.glyphWidth + 6
            : RhythmDiagnosticPreviewMetrics.glyphWidth
    }
}

private struct PendingRepeatStart {
    let measureID: UUID
    let fromQuickActions: Bool
}

private struct PendingTimeSignaturePlacement: Identifiable {
    let id = UUID()
    let chartID: UUID
    let sourceMeasureID: UUID
    let meter: Meter
    let startsWithCustomEntry: Bool
}

private enum NoteEditMenuStage: Hashable {
    case actions
    case rhythm
}

private struct NoteEditPopoverView: View {
    @Binding var stage: NoteEditMenuStage
    let notationFont: NotationFontPreset
    let selectedRhythmValue: RhythmValue?
    let onSelectRhythm: (RhythmValue) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch stage {
            case .actions:
                actionMenu
            case .rhythm:
                rhythmMenu
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private var actionMenu: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit Note")
                .font(.headline)

            Button {
                stage = .rhythm
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "music.note.list")
                        .frame(width: 24)
                    Text("Rhythm")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.iChartRaisedToolTapFeedback)
        }
    }

    private var rhythmMenu: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                stage = .actions
            } label: {
                Label("Edit Note", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.iChartRaisedToolTapFeedback)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(RhythmValue.singularEditPalette, id: \.self) { rhythmValue in
                        Button {
                            onSelectRhythm(rhythmValue)
                        } label: {
                            RhythmEditChoiceRow(
                                value: rhythmValue,
                                notationFont: notationFont,
                                isSelected: selectedRhythmValue == rhythmValue
                            )
                        }
                        .buttonStyle(.iChartRaisedToolTapFeedback)
                    }
                }
            }
            .frame(maxHeight: 390)
        }
    }
}

private struct RhythmEditChoiceRow: View {
    let value: RhythmValue
    let notationFont: NotationFontPreset
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            RhythmValueGlyphPreview(value: value, notationFont: notationFont)
                .frame(width: 48, height: 36)

            Text(value.referenceDisplayTitle)
                .font(.subheadline.weight(.semibold))

            Spacer()

            if isSelected {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.blue)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isSelected ? Color.blue.opacity(0.10) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }
}

enum CueTextEntryPanelGeometry {
    static let maximumWidth: CGFloat = 420
    static let horizontalMargin: CGFloat = 20
    static let headerHeight: CGFloat = 36
    static let minimumInputHeight: CGFloat = 44
    static let maximumInputHeight: CGFloat = 240
    static let verticalSpacing: CGFloat = 10
    static let verticalPadding: CGFloat = 14
    static let formattingHeight: CGFloat = 96

    static func inputHeight(forContentHeight contentHeight: CGFloat, availableHeight: CGFloat) -> CGFloat {
        let content = contentHeight.isFinite ? max(minimumInputHeight, ceil(contentHeight)) : minimumInputHeight
        let available = availableHeight.isFinite ? max(minimumInputHeight, floor(availableHeight)) : maximumInputHeight
        return min(content, min(maximumInputHeight, available))
    }

    static func panelHeight(forInputHeight inputHeight: CGFloat) -> CGFloat {
        headerHeight + formattingHeight + inputHeight + verticalSpacing * 2 + verticalPadding * 2
    }

    static func panelWidth(for availableWidth: CGFloat) -> CGFloat {
        min(maximumWidth, max(1, availableWidth - horizontalMargin * 2))
    }
}

private struct CueTextEntryPanelView: View {
    @Binding var text: String
    @Binding var scale: Double
    @Binding var formatting: CueTextFormatting?
    let chart: Chart
    let position: CuePosition
    let emphasis: CueEmphasis
    let actionTitle: String
    let destination: String
    var highlightsAction = false
    let onAdd: () -> Void
    let onCancel: () -> Void
    @State private var measuredInputHeight = CueTextEntryPanelGeometry.minimumInputHeight
    @State private var availableInputHeight: CGFloat?

    private var canAdd: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        GeometryReader { proxy in
            let available = availableInputHeight ?? (proxy.size.height
                - CueTextEntryPanelGeometry.panelHeight(forInputHeight: 0) - 24)
            let inputHeight = CueTextEntryPanelGeometry.inputHeight(
                forContentHeight: measuredInputHeight, availableHeight: available)
            ZStack(alignment: .top) {
                // An outside tap dismisses typing rather than reopening the
                // keyboard while the user navigates the chart.
                Color.clear
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        endTyping()
                    }

                VStack(alignment: .leading, spacing: CueTextEntryPanelGeometry.verticalSpacing) {
                    HStack {
                        PencilOnlyActionButton(title: "Cancel", style: .plain, acceptsDirectTouches: true) {
                            endTyping()
                            onCancel()
                        }

                        Spacer()

                        VStack(spacing: 2) {
                            Text("Text")
                                .font(.subheadline.weight(.semibold))
                            Text(destination)
                                .font(.caption)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .accessibilityIdentifier("editor-cue-text-destination")
                        }

                        Spacer()

                        PencilOnlyActionButton(
                            title: actionTitle,
                            style: .plain,
                            isEnabled: canAdd,
                            acceptsDirectTouches: true
                        ) {
                            endTyping()
                            onAdd()
                        }
                        .accessibilityIdentifier("editor-cue-text-commit")
                        .tourActionHighlight(
                            isActive: highlightsAction && canAdd,
                            cornerRadius: 8
                        )
                    }
                    // UIKit-backed buttons otherwise accept the full vertical
                    // proposal from this overlay and stretch the panel on iPad.
                    .frame(height: CueTextEntryPanelGeometry.headerHeight)

                    formattingControls
                        .frame(height: CueTextEntryPanelGeometry.formattingHeight)

                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(.secondarySystemBackground))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color(.separator).opacity(0.55), lineWidth: 1)
                            )

                        IChartTypedTextView(
                            text: $text,
                            placeholder: "Cue",
                            accessibilityIdentifier: "editor-cue-text-entry",
                            accessibilityLabel: "Cue text",
                            accessibilityHint: "Choose Keyboard to type. Choose Scribble, then tap the field with Apple Pencil before writing.",
                            usesEditorPictographs: true,
                            onContentHeightChange: { measuredInputHeight = $0 },
                            onAvailableHeightChange: { availableInputHeight = $0 }
                        )
                    }
                    .frame(height: inputHeight)
                }
                .padding(CueTextEntryPanelGeometry.verticalPadding)
                .frame(
                    width: CueTextEntryPanelGeometry.panelWidth(for: proxy.size.width),
                    height: CueTextEntryPanelGeometry.panelHeight(forInputHeight: inputHeight),
                    alignment: .top
                )
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color(.separator).opacity(0.35), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.18), radius: 22, y: 12)
                .padding(.top, 12)
            }
        }
    }

    private var formattingControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                formatButton("A−", label: "Smaller text", identifier: "editor-cue-format-size-smaller",
                    isEnabled: scale > CueText.minimumScale) {
                    scale = CueText.clampedScale(scale - CueText.scaleStep)
                }
                Text(scale.formatted(.percent.precision(.fractionLength(0...1))))
                    .font(.caption.monospacedDigit())
                    .frame(minWidth: 48)
                    .accessibilityIdentifier("editor-cue-format-size-value")
                formatButton("A+", label: "Larger text", identifier: "editor-cue-format-size-larger",
                    isEnabled: scale < CueText.maximumScale) {
                    scale = CueText.clampedScale(scale + CueText.scaleStep)
                }
                Spacer(minLength: 4)
                formatButton("B", label: "Bold", identifier: "editor-cue-format-bold",
                    isSelected: formatting?.isBold == true) {
                    var updated = formatting ?? CueTextFormatting()
                    updated.isBold.toggle()
                    formatting = updated
                }
                formatButton("I", label: "Italic", identifier: "editor-cue-format-italic",
                    isSelected: formatting?.isItalic == true) {
                    var updated = formatting ?? CueTextFormatting()
                    updated.isItalic.toggle()
                    formatting = updated
                }
            }
            HStack(spacing: 6) {
                ForEach(CueTextAlignment.allCases, id: \.self) { alignment in
                    alignmentButton(alignment)
                }
                Spacer(minLength: 4)
                CueTextFormattingPreview(chart: chart, text: text.isEmpty ? "Preview" : text,
                    position: position, emphasis: emphasis, scale: scale, formatting: formatting)
                    .frame(maxWidth: .infinity, maxHeight: 44)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityIdentifier("editor-cue-format-preview")
            }
        }
    }

    private func formatButton(_ title: String, label: String, identifier: String,
        isSelected: Bool = false, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        IChartTapFeedbackButton(isRaised: true, action: action) {
            Text(title)
                .font(title == "I" ? .body.italic() : .body.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? IChartInterfaceStyle.actionBlue : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
        }
        .disabled(!isEnabled)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func alignmentButton(_ alignment: CueTextAlignment) -> some View {
        let title: String
        let symbol: String
        switch alignment {
        case .left: title = "Align left"; symbol = "text.alignleft"
        case .center: title = "Align center"; symbol = "text.aligncenter"
        case .right: title = "Align right"; symbol = "text.alignright"
        }
        let selected = formatting?.alignment ?? (position == .trailingEdge ? .right : .left)
        return IChartTapFeedbackButton(isRaised: true) {
            var updated = formatting ?? CueTextFormatting()
            updated.alignment = alignment
            formatting = updated
        } label: {
            Image(systemName: symbol)
                .font(.body)
                .frame(width: 44, height: 44)
                .foregroundStyle(selected == alignment ? Color.white : Color.primary)
                .background(selected == alignment ? IChartInterfaceStyle.actionBlue : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected == alignment ? .isSelected : [])
        .accessibilityIdentifier("editor-cue-format-align-\(alignment.rawValue)")
    }

    private func endTyping() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

private struct CueTextFormattingPreview: UIViewRepresentable {
    let chart: Chart
    let text: String
    let position: CuePosition
    let emphasis: CueEmphasis
    let scale: Double
    let formatting: CueTextFormatting?

    func makeUIView(context: Context) -> CueTextPreviewUIView { CueTextPreviewUIView(frame: .zero) }

    func updateUIView(_ view: CueTextPreviewUIView, context: Context) {
        view.renderer = LeadSheetNotationRenderer(chart: chart)
        view.cue = CueText(id: view.cueID, text: text, anchorMeasureID: view.cueID,
            position: position, emphasis: emphasis, scale: scale, formatting: formatting)
        view.accessibilityLabel = "Preview: \(text)"
        view.setNeedsDisplay()
    }
}

private final class CueTextPreviewUIView: UIView {
    let cueID = UUID()
    var renderer: LeadSheetNotationRenderer?
    var cue: CueText?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        clipsToBounds = true
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { return nil }

    override func draw(_ rect: CGRect) {
        guard let renderer, let cue else { return }
        let measured = renderer.cueTextRenderMetrics(for: cue, maximumWidth: max(1, bounds.width - 8))
        var layout = LeadSheetCueTextLayout(id: cue.id, text: cue.text,
            frame: CGRect(x: 4, y: max(2, (bounds.height - measured.size.height) / 2),
                width: measured.size.width, height: measured.size.height), hitFrame: .zero,
            position: cue.position, emphasis: cue.emphasis, scale: CGFloat(cue.scale),
            beatFraction: nil, verticalOffset: 0)
        layout.formatting = cue.formatting
        renderer.drawCueText(layout)
    }
}

private struct MeasureStackInsertionSheetView: View {
    @Environment(\.dismiss) private var dismiss
    var highlightsAddAction = false
    let offersRepeatPlacement: Bool
    let onAdd: (Int, MeasureStackPlacement) -> Void
    let onCancel: () -> Void

    @State private var measureCount = 4
    @State private var placement = MeasureStackPlacement.afterRepeat

    var body: some View {
        NavigationStack {
            Form {
                if offersRepeatPlacement {
                    Section("Placement") {
                        Picker("Placement", selection: $placement) {
                            EditorPictographLabel(title: MeasureStackPlacement.afterRepeat.rawValue,
                                pictograph: .addAfterRepeat).tag(MeasureStackPlacement.afterRepeat)
                            EditorPictographLabel(title: MeasureStackPlacement.insideRepeat.rawValue,
                                pictograph: .addInsideRepeat).tag(MeasureStackPlacement.insideRepeat)
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Section("Measures") {
                    Stepper(value: $measureCount, in: 1...64) {
                        HStack {
                            Text("Measure Count")
                            Spacer()
                            Text("\(measureCount)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 10) {
                        ForEach([2, 4, 8, 16], id: \.self) { preset in
                            Button {
                                measureCount = preset
                            } label: {
                                Text("\(preset)")
                                    .frame(maxWidth: .infinity, minHeight: EditorCommandLayoutPolicy.minimumTapTarget)
                            }
                            .buttonStyle(.iChartRaisedToolTapFeedback)
                        }
                    }
                }
            }
            .navigationTitle("Measure Stack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onCancel()
                        dismiss()
                    } label: {
                        EditorPictographLabel(title: "Cancel", systemImage: "xmark")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Cancel")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onAdd(measureCount, placement)
                        dismiss()
                    } label: {
                        EditorPictographLabel(title: "Add", systemImage: "plus")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Add")
                    .tourActionHighlight(
                        isActive: highlightsAddAction,
                        cornerRadius: 8
                    )
                }
            }
        }
        .presentationDetents(offersRepeatPlacement ? [.medium, .large] : [.height(260), .medium])
    }
}

struct TimeSignatureScopeSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let meter: Meter
    var highlightsApplyActions = false
    let onApplyCount: (Int) -> Void
    let onApplyToEndOfPiece: () -> Void
    let onApplyToNextTimeSignature: () -> Void

    @State private var additionalMeasureCount = 0

    init(meter: Meter, highlightsApplyActions: Bool = false,
         onApplyCount: @escaping (Int) -> Void,
         onApplyToEndOfPiece: @escaping () -> Void,
         onApplyToNextTimeSignature: @escaping () -> Void) {
        self.meter = meter
        self.highlightsApplyActions = highlightsApplyActions
        self.onApplyCount = onApplyCount
        self.onApplyToEndOfPiece = onApplyToEndOfPiece
        self.onApplyToNextTimeSignature = onApplyToNextTimeSignature
    }

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("How far should this time signature apply?")
                        .font(.headline)
                    Text("The new \(meter.displayText) starts on the selected measure. Include following measures below; 0 changes only this measure. Missing measures are added if needed.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Stepper(value: $additionalMeasureCount, in: 0...32) {
                    HStack {
                        Text("Following measures")
                        Spacer()
                        Text("\(additionalMeasureCount)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    onApplyCount(additionalMeasureCount)
                    dismiss()
                } label: {
                    EditorPictographLabel(title: "Apply Measure Count", pictograph: .applyMeasureCount, showsCaption: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tourActionHighlight(
                    isActive: highlightsApplyActions,
                    cornerRadius: 10
                )

                Text("After a counted range, the earlier meter resumes unless another saved change starts there.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Or choose a span")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        bubbleButton(title: "To next time signature", pictograph: .applyToNextTimeSignature) {
                            onApplyToNextTimeSignature()
                            dismiss()
                        }

                        bubbleButton(title: "To end of piece", pictograph: .applyToEnd) {
                            onApplyToEndOfPiece()
                            dismiss()
                        }
                    }
                }

                Text("To Next Meter keeps the next saved change. To End replaces later time-signature changes.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            }
            .navigationTitle("Apply \(meter.displayText)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    IChartTapFeedbackButton(isRaised: true) { dismiss() } label: {
                        EditorPictographLabel(title: "Cancel", systemImage: "xmark")
                            .frame(minWidth: 52, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Cancel")
                }
            }
        }
        .presentationDetents([.height(380), .large])
    }

    @ViewBuilder
    private func bubbleButton(title: String, pictograph: EditorActionPictograph,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            EditorPictographLabel(title: title, pictograph: pictograph, showsCaption: true)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minWidth: 44, minHeight: 44)
                .background(Color(red: 0.90, green: 0.95, blue: 1.0))
                .foregroundStyle(Color(red: 0.11, green: 0.31, blue: 0.64))
                .clipShape(Capsule())
        }
        .buttonStyle(.iChartRaisedToolTapFeedback)
        .tourActionHighlight(
            isActive: highlightsApplyActions,
            cornerRadius: 18
        )
    }
}
