#if canImport(UIKit)
import SwiftUI
import UIKit

enum CueTextEntryPanelGeometry {
    static let maximumWidth: CGFloat = 420
    static let horizontalMargin: CGFloat = 20
    static let headerHeight: CGFloat = 44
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

struct CueTextEntryPanelView: View {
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
                        PencilOnlyActionButton(title: "Cancel", style: .plain,
                            usesPictographs: false, acceptsDirectTouches: true) {
                            endTyping()
                            onCancel()
                        }
                        .frame(width: 76, height: CueTextEntryPanelGeometry.headerHeight)

                        Spacer()

                        VStack(spacing: 2) {
                            Text("Text")
                                .font(.subheadline.weight(.semibold))
                            Text(destination)
                                .font(.caption)
                                .lineLimit(2)
                                .accessibilityIdentifier("editor-cue-text-destination")
                        }

                        Spacer()

                        PencilOnlyActionButton(
                            title: actionTitle,
                            style: .plain,
                            isEnabled: canAdd,
                            usesPictographs: false,
                            acceptsDirectTouches: true
                        ) {
                            endTyping()
                            onAdd()
                        }
                        .frame(width: 76, height: CueTextEntryPanelGeometry.headerHeight)
                        .accessibilityIdentifier("editor-cue-text-commit")
                        .tourActionHighlight(
                            isActive: highlightsAction && canAdd,
                            cornerRadius: 8
                        )
                    }
                    // Fix only the native action targets. The destination may
                    // wrap at larger text sizes without moving the input on focus.
                    .fixedSize(horizontal: false, vertical: true)

                    formattingControls
                        .fixedSize(horizontal: false, vertical: true)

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
                            usesEditorPictographs: false,
                            onContentHeightChange: { measuredInputHeight = $0 },
                            onAvailableHeightChange: { availableInputHeight = $0 }
                        )
                    }
                    .frame(height: inputHeight)
                }
                .padding(CueTextEntryPanelGeometry.verticalPadding)
                // Natural chrome height lets written labels wrap without
                // clipping. Only the resident input grows with its native text.
                .frame(width: CueTextEntryPanelGeometry.panelWidth(for: proxy.size.width), alignment: .top)
                .background(Color(uiColor: .systemBackground),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color(.separator).opacity(0.7), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.2), radius: 12, y: 5)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("editor-cue-text-panel")
                .padding(.top, 12)
            }
        }
    }

    private var formattingControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                formatButton("Bold", identifier: "editor-cue-format-bold",
                    isSelected: formatting?.isBold == true) {
                    var updated = formatting ?? CueTextFormatting()
                    updated.isBold.toggle()
                    formatting = updated
                }
                formatButton("Italic", identifier: "editor-cue-format-italic",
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
            }
        }
    }

    private func formatButton(_ title: String, identifier: String,
        isSelected: Bool = false, action: @escaping () -> Void) -> some View {
        IChartTapFeedbackButton(isRaised: true, action: action) {
            Text(title)
                .font(title == "Italic" ? .subheadline.italic() : .subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? IChartInterfaceStyle.actionBlue : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func alignmentButton(_ alignment: CueTextAlignment) -> some View {
        let title: String
        switch alignment {
        case .left: title = "Left"
        case .center: title = "Center"
        case .right: title = "Right"
        }
        let selected = formatting?.alignment ?? (position == .trailingEdge ? .right : .left)
        return formatButton(title, identifier: "editor-cue-format-align-\(alignment.rawValue)",
            isSelected: selected == alignment) {
            var updated = formatting ?? CueTextFormatting()
            updated.alignment = alignment
            formatting = updated
        }
    }

    private func endTyping() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

#endif
