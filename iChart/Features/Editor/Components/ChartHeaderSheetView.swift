import SwiftUI

enum ChartHeaderTextInputField: CaseIterable, Hashable {
    case title
    case composerCredit
    case styleNote

    var next: ChartHeaderTextInputField? {
        switch self {
        case .title:
            return .composerCredit
        case .composerCredit:
            return .styleNote
        case .styleNote:
            return nil
        }
    }
}

struct ChartHeaderSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding private var chart: Chart

    @State private var draftTitle: String
    @State private var draftComposerCredit: String
    @State private var draftStyleNote: String
    @State private var focusedField: ChartHeaderTextInputField?

    init(chart: Binding<Chart>) {
        self._chart = chart
        _draftTitle = State(initialValue: chart.wrappedValue.title)
        _draftComposerCredit = State(initialValue: chart.wrappedValue.composerCredit ?? "")
        _draftStyleNote = State(initialValue: chart.wrappedValue.styleNote ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EditorSheetInstruction(title: "Set the chart’s heading", steps: [
                        "Choose Keyboard to type. Choose Scribble, then tap the field with Apple Pencil before writing.",
                        "Choose Apply to save these fields, or Cancel to discard this draft."
                    ])
                    .accessibilityIdentifier("header-sheet-instruction")
                    if chart.pageHandwrittenHeaderData != nil {
                        Text("Your handwritten header stays saved. Choose Handwritten in Header to show it again.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("header-sheet-saved-handwriting-note")
                    }
                }
                Section("Chart") {
                    VStack(spacing: 0) {
                        headerTextField(
                            title: "Title",
                            text: $draftTitle,
                            field: .title
                        )

                        Divider()

                        headerTextField(
                            title: "Composer / Credit",
                            text: $draftComposerCredit,
                            field: .composerCredit
                        )

                        Divider()

                        headerTextField(
                            title: "Style Note",
                            text: $draftStyleNote,
                            field: .styleNote
                        )
                    }
                    .background(IChartTypedSheetScrollSupport())
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Header")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        focusedField = nil
                        dismiss()
                    } label: {
                        Text("Cancel")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        applyChanges()
                    } label: {
                        Text("Apply")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
        }
        .modifier(HeaderSheetPageSizing())
    }

    private func headerTextField(
        title: String,
        text: Binding<String>,
        field: ChartHeaderTextInputField
    ) -> some View {
        IChartTypedTextField(
            placeholder: title,
            text: text,
            isFocused: Binding(
                get: { focusedField == field },
                set: { isFocused in
                    if isFocused { focusedField = field }
                    else if focusedField == field { focusedField = nil }
                }
            ),
            autocapitalizationType: .words,
            autocorrectionType: .yes,
            borderStyle: .none,
            onNext: field.next.map { next in
                { requestKeyboard(for: next) }
            }
        )
            .frame(minHeight: 52)
            .accessibilityLabel(title)
            .accessibilityHint("Choose Keyboard to type. Choose Scribble, then tap the field with Apple Pencil before writing.")
    }

    private func requestKeyboard(for field: ChartHeaderTextInputField) {
        focusedField = field
    }

    private func applyChanges() {
        focusedField = nil
        chart.title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Untitled Chart"
            : draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        chart.composerCredit = normalizedText(draftComposerCredit)
        chart.styleNote = normalizedText(draftStyleNote)
        chart.updatedAt = .now
        dismiss()
    }

    private func normalizedText(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Header inputs keep the page-sized presentation used on iOS 17. Automatic
/// sheet sizing changed to a floating form on newer systems, which can recenter
/// as the native Keyboard/Scribble input host changes its available area.
struct HeaderSheetPageSizing: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .presentationSizing(.page)
                .presentationDetents([.large])
        } else {
            content.presentationDetents([.large])
        }
    }
}
