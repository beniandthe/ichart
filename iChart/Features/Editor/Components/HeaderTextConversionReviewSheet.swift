#if canImport(UIKit)
import SwiftUI

struct HeaderTextConversionReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding private var chart: Chart
    @StateObject private var model: HeaderTextConversionReviewModel
    @State private var focusedField: ChartHeaderTextInputField?
    private let onApplied: ((HeaderTextConversionUndo) -> Void)?

    init(chart: Binding<Chart>, snapshot: HeaderTextConversionSnapshot,
         onApplied: ((HeaderTextConversionUndo) -> Void)? = nil) {
        _chart = chart
        _model = StateObject(wrappedValue: HeaderTextConversionReviewModel(snapshot: snapshot))
        self.onApplied = onApplied
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EditorSheetInstruction(title: "Review the handwritten header", steps: [
                        "Use as assigns recognized text to Title, Composer / Credit or Style Note. It replaces only that field in this preview; you can edit it before applying.",
                        "Apply saves the assigned or edited fields and shows the typed header. Your original handwriting stays saved. Cancel keeps both versions unchanged."
                    ])
                    .accessibilityIdentifier("header-conversion-instruction")
                }
                status
                if model.phase == .review, let draft = model.draft {
                    Section("Recognized text") {
                        ForEach(draft.recognizedLines.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(draft.recognizedLines[index]).textSelection(.enabled)
                                    .accessibilityIdentifier("header-conversion-line-\(index)")
                                Menu("Use as…") {
                                    ForEach(HeaderTextConversionField.allCases) { field in
                                        Button(field.displayName) { model.assign(lineAt: index, to: field) }
                                    }
                                }
                                .frame(minHeight: 44)
                                .accessibilityLabel("Assign recognized text \(index + 1)")
                                .accessibilityHint("Choose which typed header field this text replaces in the preview.")
                                .accessibilityIdentifier("header-conversion-assign-\(index)")
                            }
                        }
                    }
                    Section {
                        VStack(spacing: 14) {
                            ForEach(HeaderTextConversionField.allCases) { field in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(field.displayName).font(.subheadline)
                                        Spacer()
                                        ZStack(alignment: .trailing) {
                                            Text("Keep current").hidden().accessibilityHidden(true)
                                            Text("Will update").hidden().accessibilityHidden(true)
                                            Text(draft.assignedFields.contains(field) ? "Will update" : "Keep current")
                                        }
                                        .font(.caption).foregroundStyle(.secondary)
                                    }
                                    fieldInput(field)
                                }
                            }
                        }
                        .background(IChartTypedSheetScrollSupport())
                    } header: { Text("Typed header preview") }
                    footer: {
                        Text("Only fields marked Will update change. Assigning a line replaces that preview field; type or use Scribble to combine lines. A title cannot be blank.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Convert Header to Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        focusedField = nil
                        model.cancel()
                        dismiss()
                    } label: { Text("Cancel").frame(minWidth: 44, minHeight: 44) }
                    .accessibilityIdentifier("header-conversion-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        focusedField = nil
                        guard let undo = model.apply(to: &chart) else { return }
                        onApplied?(undo)
                        dismiss()
                    } label: { Text("Apply").frame(minWidth: 44, minHeight: 44) }
                    .disabled(model.phase != .review || model.draft?.canApply != true)
                    .accessibilityHint("Save only assigned or edited fields and show the typed header. Original handwriting stays saved.")
                    .accessibilityIdentifier("header-conversion-apply")
                }
            }
        }
        .task { model.start() }
        .onChange(of: chart) { _, value in model.invalidate(ifChanged: value) }
        .onDisappear { model.cancel() }
        .presentationDetents([.large])
    }

    @ViewBuilder private var status: some View {
        switch model.phase {
        case .idle, .recognizing:
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Recognizing this header on your device…")
                }
                Text("You can cancel and return to writing at any time.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        case .noRead:
            Section {
                Text("No readable text was found. Your original handwriting and typed fields are unchanged. Cancel to keep writing, or choose Typed in Header to enter the text yourself.")
                Button("Try Again", action: model.retry).frame(minHeight: 44)
            }
        case .failed(let reason):
            Section {
                Text(reason)
                Button("Try Again", action: model.retry).frame(minHeight: 44)
            }
        case .stale:
            Section {
                Text("The chart or header changed after this preview opened. Cancel and choose Convert to Text again to review the current handwriting.")
                    .accessibilityIdentifier("header-conversion-stale")
            }
        case .review, .cancelled, .applied:
            EmptyView()
        }
    }

    private func fieldInput(_ field: HeaderTextConversionField) -> some View {
        let inputField: ChartHeaderTextInputField = {
            switch field {
            case .title: return .title
            case .composerCredit: return .composerCredit
            case .styleNote: return .styleNote
            }
        }()
        return IChartTypedTextField(placeholder: field.displayName,
            text: Binding(get: { model.draft?.text(for: field) ?? "" },
                          set: { model.updateText($0, for: field) }),
            isFocused: Binding(get: { focusedField == inputField }, set: { isFocused in
                if isFocused { focusedField = inputField }
                else if focusedField == inputField { focusedField = nil }
            }), autocapitalizationType: .words, autocorrectionType: .yes, borderStyle: .none,
            onNext: inputField.next.map { next in { focusedField = next } })
            .frame(minHeight: 52)
            .accessibilityLabel(field.displayName)
            .accessibilityIdentifier("header-conversion-field-\(field.rawValue)")
    }
}
#endif
