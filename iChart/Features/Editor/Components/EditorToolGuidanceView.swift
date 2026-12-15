import SwiftUI

/// Keeps the next action visible while longer tool rules live in a sheet.
/// Reserve the ordinary content during recognition feedback so the writing
/// canvas does not move when a recovery message appears or disappears.
struct EditorToolGuidanceView: View {
    let guidance: EditorToolGuidance
    var reservedGuidance: EditorToolGuidance? = nil
    var statusMessage: String? = nil
    var reservesContextSpace = false
    var onGuidePresentationChanged: (Bool) -> Void = { _ in }

    @State private var showingGuide = false
    @ScaledMetric(relativeTo: .caption) private var writingStepsHeight: CGFloat = 60

    var body: some View {
        VStack(alignment: .center, spacing: 3) {
            EditorToolGuidanceHeader(guidance: guidance, reservesContextSpace: reservesContextSpace) {
                showingGuide = true
            }

            if reservedGuidance != nil {
                // Fixed for this text size, independent of recognition state.
                // Keeping real content in the scroll view also exposes every
                // instruction to accessibility without a hidden overlay tree.
                ScrollView {
                    if let statusMessage {
                        statusText(statusMessage)
                    } else {
                        guidanceSteps(guidance.steps)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: writingStepsHeight)
            } else if let statusMessage {
                statusText(statusMessage)
            } else {
                guidanceSteps(guidance.steps)
            }

        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(IChartInterfaceStyle.guidanceBackground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor-active-tool-instruction")
        .sheet(isPresented: $showingGuide, onDismiss: { onGuidePresentationChanged(false) }) {
            EditorToolGuideSheet(guidance: guidance)
        }
        .onChange(of: showingGuide) { _, showing in
            if showing { onGuidePresentationChanged(true) }
        }
        .onDisappear {
            if showingGuide { onGuidePresentationChanged(false) }
        }
    }

    private func statusText(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(IChartInterfaceStyle.guidanceText)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityIdentifier("editor-guidance-status")
    }

    private func guidanceSteps(_ steps: [String]) -> some View {
        VStack(alignment: .center, spacing: 4) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                Text(steps.count > 1 ? "\(index + 1). \(step)" : step)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityLabel(step)
                    .accessibilityIdentifier("editor-guidance-step-\(index + 1)")
            }
        }
        .font(.caption)
        .foregroundStyle(IChartInterfaceStyle.guidanceSecondary)
    }
}

/// Keep the Guide naturally sized when text grows. The concrete boundary also
/// keeps its layout alternatives out of the editor toolbar's generic type.
struct EditorToolGuidanceHeader: View {
    let guidance: EditorToolGuidance
    var reservesContextSpace = false
    let onOpenGuide: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var guideWidth: CGFloat = 64

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 6) {
                purpose
                if !guidance.details.isEmpty {
                    guideButton(width: nil)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        } else {
            HStack(alignment: .center, spacing: 6) {
                // Match the Guide reservation on both sides so the purpose
                // remains centered within the whole helper.
                if !guidance.details.isEmpty {
                    Color.clear.frame(width: guideWidth, height: 1).accessibilityHidden(true)
                }
                purpose
                if !guidance.details.isEmpty {
                    guideButton(width: guideWidth)
                }
            }
        }
    }

    private var purpose: some View {
        VStack(alignment: .center, spacing: 2) {
            Text(guidance.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(IChartInterfaceStyle.guidanceTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("editor-guidance-purpose")

            ZStack {
                if reservesContextSpace {
                    // Measure selection must not push the paper down at large
                    // text sizes when its context line first appears.
                    Text("Measure 888888 selected")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .accessibilityHidden(true)
                }
                if let context = guidance.context {
                    Text(context)
                        .font(.caption)
                        .foregroundStyle(IChartInterfaceStyle.guidanceSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("editor-guidance-context")
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func guideButton(width: CGFloat?) -> some View {
        IChartTapFeedbackButton(isRaised: true, action: onOpenGuide) {
            EditorPictographLabel(title: "Guide", systemImage: "book")
                .font(.caption.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width)
                .frame(minWidth: 44, minHeight: 44)
                .foregroundStyle(.white)
                .background(IChartInterfaceStyle.actionBlue, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(guidance.detailsTitle)
        .accessibilityHint("Opens instructions and examples for this tool.")
        .accessibilityIdentifier("editor-tool-guide-button")
    }
}

/// A matching top instruction for sheets that stage or apply a short task.
struct EditorSheetInstruction: View {
    let title: String
    let steps: [String]

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            Capsule()
                .fill(IChartInterfaceStyle.sectionAccent)
                .frame(width: 32, height: 3)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                Text(steps.count > 1 ? "\(index + 1). \(step)" : step)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel(step)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

private struct EditorToolGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    let guidance: EditorToolGuidance

    var body: some View {
        NavigationStack {
            List {
                Section {
                    EditorSheetInstruction(title: guidance.title, steps: guidance.steps)
                    if let context = guidance.context {
                        Text(context)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }

                sections(guidance.details.filter(\.isOverview))
                Section("Tool symbols") {
                    EditorPictographLegend()
                }

                sections(guidance.details.filter { !$0.isOverview })
            }
            .listStyle(.plain)
            .navigationTitle(guidance.detailsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    IChartTapFeedbackButton(isRaised: true) { dismiss() } label: {
                        EditorPictographLabel(title: "Done", systemImage: "checkmark")
                            // A custom face avoids the system bar item's compact
                            // artwork target; keep 44 points after sheet scaling.
                            .frame(minWidth: 52, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                        .accessibilityLabel("Done")
                        .accessibilityIdentifier("editor-tool-guide-done")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sections(_ details: [EditorToolGuidanceSection]) -> some View {
        ForEach(Array(details.enumerated()), id: \.offset) { _, section in
            Section(section.title) {
                if let example = section.example {
                    Text(example)
                        .font(.title2)
                        .foregroundStyle(IChartInterfaceStyle.sectionAccent)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Example: \(example)")
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(section.bullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("•").accessibilityHidden(true)
                            Text(bullet)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}

/// The existing Guide teaches the same artwork used by working controls.
/// These rows are explanations, not an additional interaction step.
private struct EditorPictographLegend: View {
    private let entries: [(EditorActionPictograph, String)] = [
        (.select, "Select"), (.writeAndRender, "Write & Render"),
        (.freeInk, "Free Ink"), (.measures, "Measures"), (.repeats, "Repeats"),
        (.automaticRender, "Automatic — render as you write"),
        (.manualRender, "Manual mode — check previews before Render or Review & Render"),
        (.systemSymbol("keyboard"), "Keyboard — type in a field"),
        (.systemSymbol("pencil.and.scribble"), "Scribble — tap the field, then write"),
        (.startRepeat, "Start in Repeats / Start Repeat in Quick Actions"),
        (.endRepeat, "End Repeat — finish the range"),
        (.repeatMeasure, "1 bar — add repeat signs around one measure"),
        (.removeRepeat, "Delete in Repeats — remove the selected repeat range"),
        (.editEnding, "Edit Ending — change its label, measures or right edge"),
        (.removeEnding, "Delete Ending — remove the selected bracket"),
        (.startFirstEnding, "Start 1st Ending Here"), (.endFirstEnding, "End 1st Ending"),
        (.startSecondEnding, "Start 2nd Ending Here"), (.endSecondEnding, "End 2nd Ending"),
        (.addEnding, "Add Ending"), (.addText, "Add Text"),
        (.textAbove, "Above — place text above the measure"),
        (.textBelow, "Below — place text below the measure"),
        (.formMarkers, "Form Markers"),
        (.timeSignature(numerator: 4, denominator: 4), "Time Signature"),
        (.editText, "Aa — edit selected text"),
        (.larger, "Larger — selected form marker"), (.smaller, "Smaller — selected form marker"),
        (.systemSymbol("trash"), "Delete the selected item"),
        (.systemSymbol("text.badge.checkmark"), "Correct — edit a selected chord"),
        (.resetWidth, "Reset chord width"), (.resetPosition, "Reset annotation position"),
        (.systemSymbol("arrow.uturn.backward"), "Restore Ink — return a mark to handwriting"),
        (.manipulation(.moveHorizontal), "Move the ending range"),
        (.manipulation(.lengthen), "Change the ending length"),
        (.manipulation(.moveVertical), "Change annotation height")
    ]

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            HStack(spacing: 12) {
                Image(uiImage: entry.0.templateImage)
                    .renderingMode(.template)
                    .resizable().scaledToFit()
                    .frame(width: 52, height: 32)
                    .accessibilityHidden(true)
                Text(entry.1).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.1)
        }
    }
}
