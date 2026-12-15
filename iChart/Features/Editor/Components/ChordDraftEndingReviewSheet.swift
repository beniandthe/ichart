#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit

struct ChordDraftEndingReviewSheet: View {
    private let request: PendingChordDraftEndingReview
    private let continuesRendering: Bool
    private let onApply: (String, EndingEndStyle, ClosedRange<Int>) -> Void
    private let onBackToWriting: (DraftBarline?) -> Void
    @State private var label: String
    @State private var endStyle: EndingEndStyle
    @State private var startMeasure: Int?
    @State private var endMeasure: Int?
    @State private var isLabelFocused = false

    init(
        request: PendingChordDraftEndingReview,
        continuesRendering: Bool? = nil,
        onApply: @escaping (String, EndingEndStyle, ClosedRange<Int>) -> Void,
        onBackToWriting: @escaping (DraftBarline?) -> Void
    ) {
        self.request = request
        self.continuesRendering = continuesRendering ?? request.continuesRendering
        self.onApply = onApply
        self.onBackToWriting = onBackToWriting
        _label = State(initialValue: request.ending.label)
        _endStyle = State(initialValue: request.ending.endStyle)
        _startMeasure = State(initialValue: request.measureRange?.lowerBound)
        _endMeasure = State(initialValue: request.measureRange?.upperBound)
    }

    private var normalizedLabel: String {
        RoadmapObject.normalizedEndingDisplayText(label) ?? ""
    }

    private var selectedRange: ClosedRange<Int>? {
        guard let startMeasure, let endMeasure,
              startMeasure >= 1, startMeasure <= endMeasure,
              endMeasure <= request.availableMeasureCount else { return nil }
        return startMeasure...endMeasure
    }

    private var canUseEnding: Bool {
        !normalizedLabel.isEmpty && selectedRange != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EditorSheetInstruction(
                        title: "Check the handwritten ending",
                        steps: ["Check the measures and right edge. Type the label or tap Scribble to write it with Apple Pencil.", approvalMessage]
                    )
                    .accessibilityIdentifier("draft-ending-review-instruction")
                }

                Section {
                    if let range = selectedRange {
                        Label(measureRangeText(range), systemImage: "music.note.list")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("draft-ending-review-measures")
                        Text("Includes handwritten barlines.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    } else if !request.blockingBarlines.isEmpty {
                        Label("Fix the marks below to choose measures", systemImage: "exclamationmark.triangle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                    } else {
                        Label("Measure range needs review", systemImage: "exclamationmark.triangle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    if let image = sourceImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 170)
                            .padding(.vertical, 8)
                            .accessibilityLabel("Original handwritten ending bracket and label")
                    }
                    if request.availableMeasureCount > 0 {
                        Text("Choose the first and last measures below.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                } header: {
                    Text("Your ending")
                }
                .listRowBackground(Color.white)

                Section {
                    if request.availableMeasureCount > 0 {
                        Picker("Start measure", selection: $startMeasure) {
                            measureOptions
                        }
                        .accessibilityIdentifier("draft-ending-review-start-measure")
                        Picker("End measure", selection: $endMeasure) {
                            measureOptions
                        }
                        .accessibilityIdentifier("draft-ending-review-end-measure")
                        if let startMeasure, let endMeasure, startMeasure > endMeasure {
                            Text("Choose an end measure at or after the start measure.")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    } else if !request.blockingBarlines.isEmpty {
                        ForEach(request.blockingBarlines) { barline in
                            Button {
                                returnToWriting(focusing: barline)
                            } label: {
                                Label(blockerTitle(barline), systemImage: "location.viewfinder")
                            }
                            .accessibilityIdentifier("draft-ending-review-blocker-\(barline.id.uuidString)")
                            .accessibilityHint("Returns to writing and highlights this mark")
                        }
                    } else {
                        Text("Tap Back to Writing to check the bracket and barlines.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(request.blockingBarlines.isEmpty ? "Measures" : "Marks blocking the range")
                } footer: {
                    if !request.blockingBarlines.isEmpty {
                        Text("Tap a mark to find it on the chart.")
                    } else if request.availableMeasureCount > 0 {
                        Text(request.measureReferenceTitles == nil
                            ? "Measure numbers include your handwritten barlines."
                            : "A writing target is an unfinished part of the chart.")
                    }
                }

                if request.availableMeasureCount > 0 {
                    Section {
                        IChartTypedTextField(
                            placeholder: "Ending label",
                            text: $label,
                            isFocused: $isLabelFocused,
                            borderStyle: .none,
                            usesEditorPictographs: true
                        )
                        .frame(minHeight: 56)
                        .accessibilityLabel("Ending label")
                        .accessibilityIdentifier("draft-ending-review-label")
                        .accessibilityHint("Choose Keyboard to type. Choose Scribble, then tap the field with Apple Pencil before writing.")
                        .background(IChartTypedSheetScrollSupport())
                        HStack(spacing: 12) {
                            ForEach(["1.", "2.", "3."], id: \.self) { preset in
                                Button(preset) { label = preset }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Use ending label \(preset)")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    } header: {
                        Text("Ending label")
                    }

                    Section {
                        Picker("Right edge", selection: $endStyle) {
                            ForEach(EndingEndStyle.allCases) { style in
                                Text(style.displayText).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("draft-ending-review-right-edge")
                        .accessibilityHint("Closed adds a downward hook. Open leaves the bracket open.")
                    } header: {
                        Text("Right edge")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Review Ending")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    PencilOnlyActionButton(title: "Back to Writing", style: .plain, acceptsDirectTouches: true) {
                        returnToWriting(focusing: request.blockingBarlines.first)
                    }
                    .frame(width: 134, height: 44)
                    .accessibilityIdentifier("draft-ending-review-cancel")
                    .accessibilityHint(request.blockingBarlines.isEmpty
                        ? "Keep the ending ink and return to the chart"
                        : "Return to the chart and highlight the first blocking mark")
                }
                ToolbarItem(placement: .confirmationAction) {
                    PencilOnlyActionButton(
                        title: "Use Ending", style: .plain,
                        isEnabled: canUseEnding,
                        acceptsDirectTouches: true
                    ) {
                        isLabelFocused = false
                        guard canUseEnding, let range = selectedRange else { return }
                        onApply(normalizedLabel, endStyle, range)
                    }
                    .frame(width: 104, height: 44)
                    .disabled(!canUseEnding)
                    .accessibilityIdentifier("draft-ending-review-apply")
                    .accessibilityHint(approvalMessage)
                }
            }
        }
        .presentationDetents([.large])
    }

    private var approvalMessage: String {
        continuesRendering
            ? "Tap Use Ending to continue rendering. The ending bracket and label replace your handwriting."
            : "Tap Use Ending to confirm the ending. The bracket and label remain handwritten until you render."
    }

    private func returnToWriting(focusing barline: DraftBarline?) {
        isLabelFocused = false
        onBackToWriting(barline)
    }

    private func blockerTitle(_ barline: DraftBarline) -> String {
        if let reference = request.sourceMeasureReferences[barline.measureID] {
            return "\(barline.kind.displayName) near \(reference.lowercased())"
        }
        if let index = request.measureIDs.firstIndex(of: barline.measureID) {
            return "\(barline.kind.displayName) near measure \(index + 1)"
        }
        if let lane = barline.laneLocation {
            return "\(barline.kind.displayName) on row \(lane.systemIndex + 1)"
        }
        return barline.kind.displayName
    }

    private var sourceImage: UIImage? {
        guard let drawing = try? PKDrawing(data: request.sourceEndingDrawingData) else { return nil }
        let bounds = drawing.bounds.insetBy(dx: -8, dy: -8)
        guard !bounds.isNull, !bounds.isEmpty, bounds.width.isFinite, bounds.height.isFinite else { return nil }
        return drawing.image(from: bounds, scale: 2)
    }

    private func measureRangeText(_ range: ClosedRange<Int>) -> String {
        if let titles = request.measureReferenceTitles,
           titles.indices.contains(range.lowerBound - 1), titles.indices.contains(range.upperBound - 1) {
            let first = titles[range.lowerBound - 1], last = titles[range.upperBound - 1]
            return range.lowerBound == range.upperBound ? first : "\(first) – \(last)"
        }
        return range.lowerBound == range.upperBound
            ? "Measure \(range.lowerBound)"
            : "Measures \(range.lowerBound)–\(range.upperBound)"
    }

    private var measureOptions: some View {
        Group {
            Text("Choose").tag(nil as Int?)
            if request.availableMeasureCount > 0 {
                ForEach(1...request.availableMeasureCount, id: \.self) { index in
                    Text(request.measureReferenceTitles.flatMap { titles in
                        titles.indices.contains(index - 1) ? titles[index - 1] : nil
                    } ?? "Measure \(index)").tag(Optional(index))
                }
            }
        }
    }
}
#endif
