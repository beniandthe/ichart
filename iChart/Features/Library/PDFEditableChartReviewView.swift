import SwiftUI
import UIKit

/// Keeps the imported measures and the saved PDF together until review is complete.
struct PDFEditableChartReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let title: String
    let sourcePDFLibraryItemID: UUID
    var conversionUnavailableMessage: String? = nil
    let onSave: (Chart) async -> Bool

    @State private var draft: PDFEditableChartDraft?
    @State private var chartPreview: PDFChartReviewPreview?
    @State private var previewError: String?
    @State private var selectedMeasure: MeasureLocation?
    @State private var sourceMeasure: MeasureLocation?
    @State private var showingOriginalPDF = false
    @State private var isEditingTitle = false
    @State private var showingImportDetails = false
    @State private var isReading = false
    @State private var isSaving = false
    @State private var didSave = false
    @State private var errorMessage: String?
    @State private var canRetryReading = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                reviewStatus
                if let draft {
                    GeometryReader { geometry in
                        reviewWorkspace(draft, width: geometry.size.width,
                            availableHeight: geometry.size.height)
                    }
                } else if conversionUnavailableMessage != nil {
                    originalPDF()
                } else if let errorMessage {
                    readError(errorMessage)
                } else {
                    ProgressView("Reading PDF chords…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("pdf.editable-chart.reading")
                }
            }
            .navigationTitle("Review Chart")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                        .accessibilityIdentifier("pdf.editable-chart.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save as New Chart") {
                        Task { await saveDraft() }
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier("pdf.editable-chart.save")
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .onChange(of: showingOriginalPDF) { _, isShowingPDF in
            if isShowingPDF { endEditing() }
        }
        .onChange(of: conversionUnavailableMessage) { _, message in
            guard message == nil, draft == nil, !isReading else { return }
            Task { await readDraft() }
        }
        .task {
            guard draft == nil, !isReading else { return }
            await readDraft()
        }
    }

    @ViewBuilder
    private var reviewStatus: some View {
        if let conversionUnavailableMessage {
            statusBanner(draft == nil ? conversionUnavailableMessage
                : "\(conversionUnavailableMessage) Your review is kept here while this screen stays open.",
                systemImage: "lock", identifier: "pdf.editable-chart.access-guidance")
        }
        if isSaving {
            ProgressView("Saving chart…")
                .padding(8)
                .accessibilityIdentifier("pdf.editable-chart.saving")
        } else if didSave {
            statusBanner("Chart saved.", systemImage: "checkmark",
                         identifier: "pdf.editable-chart.saved")
        } else if draft != nil, let errorMessage {
            statusBanner(errorMessage, systemImage: "exclamationmark.circle",
                         identifier: "pdf.editable-chart.save-error")
        }
    }

    private func statusBanner(_ message: String, systemImage: String, identifier: String) -> some View {
        Label(message, systemImage: systemImage)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(uiColor: .secondarySystemBackground))
            .accessibilityLabel(message)
            .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func reviewWorkspace(_ current: PDFEditableChartDraft, width: CGFloat,
                                 availableHeight: CGFloat) -> some View {
        if width >= 740 {
            let chartWidth = (width - 1) * 0.56
            HStack(spacing: 0) {
                chartPane(current, width: chartWidth, availableHeight: availableHeight)
                    .frame(width: chartWidth)
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Original PDF")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if let sourceMeasure {
                            Text("Page \(sourceMeasure.page) · Measure \(sourceMeasure.number)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    Divider()
                    originalPDF(at: sourceMeasure)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 0) {
                Picker("Review view", selection: $showingOriginalPDF) {
                    Text("Chart").tag(false)
                    Text("Original PDF").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityIdentifier("pdf.editable-chart.source-toggle")
                Divider()
                ZStack {
                    chartPane(current, width: width, availableHeight: availableHeight)
                        .opacity(showingOriginalPDF ? 0 : 1)
                        .allowsHitTesting(!showingOriginalPDF)
                        .accessibilityHidden(showingOriginalPDF)
                    originalPDF(at: showingOriginalPDF ? sourceMeasure : nil)
                        .opacity(showingOriginalPDF ? 1 : 0)
                        .allowsHitTesting(showingOriginalPDF)
                        .accessibilityHidden(!showingOriginalPDF)
                }
            }
        }
    }

    private func originalPDF(at measure: MeasureLocation? = nil) -> some View {
        PDFDocumentView(url: url, pageRequest: measure.map {
            PDFDocumentView.PageRequest(number: $0.page, selectionID: $0.number)
        })
            .ichartDocumentDisplayAppearance()
            .accessibilityIdentifier("pdf.editable-chart.original")
    }

    private func chartPane(_ current: PDFEditableChartDraft, width: CGFloat,
                           availableHeight: CGFloat) -> some View {
        let rows = measureLocations(in: current)
        let cueTexts = PDFImportedCueReviewPresentation.textByLocation(current.importedCues)
        let issues = rows.flatMap { $0 }.filter { location in
            current.reviewIssue(forMeasure: current.rows[location.row][location.column],
                                rowIndex: location.row) != nil
                || chartPreview?.measure(at: .init(rowIndex: location.row,
                    measureIndex: location.column))?.issue != nil
        }

        return ScrollViewReader { scroll in
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        chartHeading(current, measureCount: rows.reduce(0) { $0 + $1.count },
                            availableHeight: availableHeight)
                        if let chartPreview {
                            PDFChartReviewCanvas(preview: chartPreview,
                                selectedLocation: selectedMeasure.map {
                                    PDFImportedMeasureLocation(rowIndex: $0.row, measureIndex: $0.column)
                                }, width: max(1, width - 24), isEnabled: !isSaving && !didSave) { location in
                                    guard rows.indices.contains(location.rowIndex),
                                          rows[location.rowIndex].indices.contains(location.measureIndex) else { return }
                                    selectMeasure(rows[location.rowIndex][location.measureIndex])
                                }
                        } else if let previewError {
                            Text(previewError)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("pdf.editable-chart.preview-error")
                        }
                    }
                    .padding(12)
                    .background(IChartTypedSheetScrollSupport())
                }
                .scrollDismissesKeyboard(.interactively)
                if let selectedMeasure, !isEditingTitle {
                    measureInspector(current, location: selectedMeasure, issues: issues, scroll: scroll,
                        cueText: cueTexts[.init(rowIndex: selectedMeasure.row,
                            measureIndex: selectedMeasure.column)])
                } else if !issues.isEmpty, !isEditingTitle {
                    nextIssueControl(issues, scroll: scroll)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(.regularMaterial)
                }
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }

    private func chartHeading(_ current: PDFEditableChartDraft, measureCount: Int,
                              availableHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if isEditingTitle {
                HStack(spacing: 8) {
                    IChartTypedTextField(placeholder: "Chart title", text: Binding(
                        get: { draft?.title ?? title },
                        set: { draft?.title = $0; refreshPreview() }
                    ), autocapitalizationType: .words, autocorrectionType: .yes,
                        accessibilityIdentifier: "pdf.editable-chart.title",
                        accessibilityLabel: "Chart title", accessibilityHint: titleInputHint,
                        compact: true, onSubmit: finishTitleEditing)
                        .disabled(isSaving || didSave)
                    Button("Done", action: finishTitleEditing)
                        .frame(minHeight: 44)
                }
            } else {
                HStack {
                    Text("\(measureCount) measures · 4/4")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        endEditing()
                        isEditingTitle = true
                    } label: {
                        Label("Edit title", systemImage: "pencil")
                            .font(.subheadline)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.iChartTapFeedback)
                    .disabled(isSaving || didSave)
                    .accessibilityHint("Edit chart title.")
                    .accessibilityIdentifier("pdf.editable-chart.rename")
                }
            }

            PDFImportChartStyleSelector(selection: chartStyleSelection,
                isEnabled: !isSaving && !didSave)

            HStack(alignment: .top, spacing: 8) {
                Text(isEditingTitle
                    ? "Enter a chart title, then tap Done to return to the chart."
                    : PDFImportedCueReviewPresentation.overview(hasCues: !current.importedCues.isEmpty))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pdf.editable-chart.guidance")
                Spacer(minLength: 0)
                Button {
                    showingImportDetails = true
                } label: {
                    Image(systemName: "info.circle")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("Import details")
                .popover(isPresented: $showingImportDetails) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Import details")
                                .font(.headline)
                            ForEach(PDFImportedCueReviewPresentation.importDetails(
                                layoutStyle: current.layoutStyle,
                                hasCues: !current.importedCues.isEmpty,
                                hasRepeatRanges: !current.importedRepeatRanges.isEmpty), id: \.self) { paragraph in
                                Text(paragraph)
                            }
                        }
                        .padding()
                    }
                    .frame(maxWidth: 320, maxHeight: max(1, availableHeight - 32), alignment: .topLeading)
                    .presentationCompactAdaptation(.popover)
                }
            }
        }
    }

    private func nextIssueControl(_ issues: [MeasureLocation], scroll: ScrollViewProxy) -> some View {
        Button {
            guard let next = issues.first(where: { $0.number > (selectedMeasure?.number ?? 0) })
                ?? issues.first else { return }
            selectMeasure(next)
            withAnimation(.easeOut(duration: 0.18)) {
                scroll.scrollTo("pdf-preview-measure-\(next.number)", anchor: .center)
            }
        } label: {
            if selectedMeasure == nil {
                Label(issues.count == 1 ? "1 measure to check" : "\(issues.count) measures to check",
                      systemImage: "exclamationmark.circle")
            } else {
                Text("Next Check")
            }
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 44)
        .disabled(isSaving || didSave)
        .accessibilityIdentifier("pdf.editable-chart.next-issue")
    }

    private func measureInspector(_ current: PDFEditableChartDraft, location: MeasureLocation,
                                  issues: [MeasureLocation], scroll: ScrollViewProxy,
                                  cueText: String?) -> some View {
        let raw = current.rows[location.row][location.column]
        let issue = current.reviewIssue(forMeasure: raw, rowIndex: location.row)
            ?? chartPreview?.measure(at: .init(rowIndex: location.row,
                measureIndex: location.column))?.issue
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Measure \(location.number)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if issues.contains(where: { $0 != location }) {
                    nextIssueControl(issues, scroll: scroll)
                }
                Button("Done") {
                    endEditing()
                    selectedMeasure = nil
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .accessibilityIdentifier("pdf.editable-chart.done-editing")
            }
            Text(current.usesDrawnBarlines(inRow: location.row)
                ? "Separate chord changes with spaces. Leave blank only for no chord change."
                : "Separate up to four chord changes with spaces.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("pdf.editable-chart.measure-guidance")
            if let cueText {
                Text("Retained text: \(cueText)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            IChartTypedTextField(placeholder: "Chords separated by spaces",
                text: measureText(location),
                accessibilityIdentifier: "pdf.editable-chart.measure.\(location.number)",
                accessibilityLabel: "Chords in measure \(location.number)",
                accessibilityHint: inputHint, inputPolicy: .keyboardOnly, compact: true)
                .disabled(isSaving || didSave)
            Label(issue ?? "Ready to save", systemImage: "exclamationmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 34, alignment: .topLeading)
                .opacity(issue == nil ? 0 : 1)
                .accessibilityHidden(issue == nil)
                .accessibilityIdentifier("pdf.editable-chart.measure-issue.\(location.number)")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .background(Color(uiColor: .systemBackground))
        .shadow(color: .black.opacity(0.08), radius: 8, y: -3)
    }

    private func readError(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            statusBanner(message, systemImage: "doc.text.magnifyingglass",
                         identifier: "pdf.editable-chart.read-error")
            Text(canRetryReading
                ? "Tap Try Again to reread this file, or Cancel to return to the PDF."
                : "Tap Cancel to return to the PDF. To try another file, import a text PDF with selectable chords and clear barlines.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityIdentifier("pdf.editable-chart.read-recovery")
            if canRetryReading {
                Button("Try Again") { Task { await readDraft() } }
                    .buttonStyle(.bordered)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("pdf.editable-chart.retry")
            }
            Divider()
            originalPDF()
        }
    }

    private var inputHint: String {
        "Tap the chord field to type with the keyboard. Separate chords with spaces."
    }

    private var titleInputHint: String {
        "Choose Keyboard to type. Choose Scribble, then tap the field with Apple Pencil before writing."
    }

    private var canSave: Bool {
        guard conversionUnavailableMessage == nil,
              let draft, let chartPreview, chartPreview.chart.layoutStyle == draft.layoutStyle,
              !isReading, !isSaving, !didSave,
              !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return !draft.rows.isEmpty && draft.rows.enumerated().allSatisfy { rowIndex, row in
            !row.isEmpty && row.allSatisfy { draft.reviewIssue(forMeasure: $0, rowIndex: rowIndex) == nil }
        }
    }

    private func measureLocations(in current: PDFEditableChartDraft) -> [[MeasureLocation]] {
        var number = 0
        return current.rows.enumerated().map { row, measures in
            let page = current.sourcePageNumber(forRow: row) ?? 1
            return measures.indices.map { column in
                number += 1
                return MeasureLocation(row: row, column: column, number: number, page: page)
            }
        }
    }

    private func measureText(_ location: MeasureLocation) -> Binding<String> {
        Binding(
            get: { draft?.rows[location.row][location.column] ?? "" },
            set: { draft?.rows[location.row][location.column] = $0; refreshPreview() }
        )
    }

    private var chartStyleSelection: Binding<ChartLayoutStyle> {
        Binding(
            get: { draft?.layoutStyle ?? .simpleChordSheet },
            set: { style in
                guard !isSaving, !didSave,
                      ChartLayoutStyle.v1NewChartOptions.contains(style) else { return }
                draft?.layoutStyle = style
                refreshPreview()
            }
        )
    }

    @MainActor
    private func selectMeasure(_ location: MeasureLocation) {
        guard selectedMeasure != location || isEditingTitle else { return }
        endEditing()
        isEditingTitle = false
        selectedMeasure = location
        sourceMeasure = location
    }

    @MainActor
    private func finishTitleEditing() {
        endEditing()
        if draft?.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            isEditingTitle = false
        }
    }

    @MainActor
    private func readDraft() async {
        guard !isReading, conversionUnavailableMessage == nil else { return }
        isReading = true
        errorMessage = nil
        canRetryReading = false
        defer { isReading = false }
        do {
            let recognized = try await PDFEditableChartReader.read(from: url, title: title)
            guard !Task.isCancelled else { return }
            draft = recognized
            refreshPreview()
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            canRetryReading = error as? PDFEditableChartReadError == .unavailable
        }
    }

    private func refreshPreview() {
        guard let draft else { return }
        do {
            chartPreview = try PDFChartReviewPreview.make(from: draft,
                sourcePDFLibraryItemID: sourcePDFLibraryItemID)
            previewError = nil
        } catch {
            chartPreview = nil
            if let maximum = draft.layoutStyle.profile.measureDefaults.maximumMeasuresPerSystem,
               draft.rows.contains(where: { $0.count > maximum }) {
                previewError = "This draft has more than \(maximum) measures in a row. Choose Rhythm Section Sheet to keep every measure."
            } else {
                previewError = "The chart preview couldn’t be prepared in this style. Your PDF and review edits are kept here. \(error.localizedDescription)"
            }
        }
    }

    @MainActor
    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    @MainActor
    private func saveDraft() async {
        guard !isSaving, !didSave else { return }
        endEditing()
        guard canSave, let draft else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let chart = try draft.makeChart(sourcePDFLibraryItemID: sourcePDFLibraryItemID)
            if await onSave(chart) {
                didSave = true
                // Finish this presentation before its parent PDF preview closes
                // and the library starts the new chart navigation.
                dismiss()
            } else {
                errorMessage = "The chart wasn’t saved. Your edits stay in this review while it is open. Try Save as New Chart again."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private struct MeasureLocation: Identifiable, Equatable {
        let row: Int
        let column: Int
        let number: Int
        let page: Int
        var id: Int { number }
    }
}

/// The two chart styles stay directly available without separate cards.
struct PDFImportChartStyleSelector: View {
    @Binding var selection: ChartLayoutStyle
    var isEnabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Chart style")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 3) {
                    ForEach(ChartLayoutStyle.v1NewChartOptions) { style in choice(style) }
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 3) {
                    ForEach(ChartLayoutStyle.v1NewChartOptions) { style in choice(style) }
                }
            }
            .padding(3)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 18))
        }
        .disabled(!isEnabled)
    }

    private func choice(_ style: ChartLayoutStyle) -> some View {
        let isSelected = selection == style
        return Button {
            guard isEnabled else { return }
            selection = style
        } label: {
            HStack(spacing: 7) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                }
                Text(style.displayText)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isSelected ? Color.accentColor : .clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.iChartTapFeedback)
        .accessibilityLabel(style.displayText)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("pdf.editable-chart.style-\(style.rawValue)")
    }
}

/// Presentation only: imported text remains separate from the editable chord
/// strings. Cue grouping depends on source location, never on recognition edits.
enum PDFImportedCueReviewPresentation {
    static func textByLocation(_ cues: [PDFImportedCue]) -> [PDFImportedMeasureLocation: String] {
        let nonempty = cues.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return Dictionary(grouping: nonempty, by: \.location).mapValues { cues in
            cues.map(\.text).joined(separator: " · ")
        }
    }

    static func overview(hasCues: Bool) -> String {
        "Tap any measure to edit. Orange marks flag chords to check or measures that need more room."
    }

    static func importDetails(layoutStyle: ChartLayoutStyle = .simpleChordSheet,
                              hasCues: Bool, hasRepeatRanges: Bool) -> [String] {
        var paragraphs = ["Saves a \(layoutStyle.displayText) in 4/4 with chord changes evenly spaced in time within each measure.",
            "Measures and chords keep their order. Spacing and row wrapping follow the chosen style.",
            "New PDF conversion rows use the available width before chords are narrowed. Chords use the available measure space, then narrow only if needed; their height stays unchanged. Manual chord width choices take priority; Reset Width restores automatic fitting at the chosen position."]
        if layoutStyle == .rhythmSectionSheet {
            paragraphs.append("Rhythm Section Sheet adds a staff for your own notes and rhythms. Printed PDF notes and rhythms are not imported.")
        }
        if hasRepeatRanges {
            paragraphs.append("Matched opening and closing repeats are retained as editable repeats.")
        }
        if hasCues {
            paragraphs.append("Imported instructions stay with their measure when saved. Repeat counts and form captions are kept as text, separate from the chord field.")
        }
        paragraphs.append("Compare measure boundaries, single and double barlines, and slash chords with Original PDF as well as chord names. A chord change inside a printed measure stays in that measure.")
        paragraphs.append("Orange marks identify unread or invalid chord text, or measures that need more room. Unread or invalid cells keep their original read in the correction field and stay empty in the preview until corrected. A spacing warning keeps valid chords and does not block saving. Unmarked chords still need comparing with the PDF.")
        paragraphs.append(PDFChartReviewPreview.importedFitNeedsMoreSpaceMessage)
        paragraphs.append("Compare navigation, chord timing, and any unread notation with Original PDF. Add missing notes, repeats, or endings in the new chart.")
        paragraphs.append("Save as New Chart opens a new editable chart. Cancel discards review edits and keeps the saved PDF unchanged.")
        return paragraphs
    }
}
