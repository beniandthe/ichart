import SwiftUI

struct InkToolModeTab: View {
    @Binding var mode: EditorInkToolMode
    var usesWords = false
    var onModeSelected: (EditorInkToolMode) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(EditorInkToolMode.allCases, id: \.self) { toolMode in
                IChartTapFeedbackButton(isRaised: true) {
                    mode = toolMode
                    onModeSelected(toolMode)
                } label: {
                    Group {
                        if usesWords {
                            Text(toolMode.accessibilityLabel)
                        } else {
                            Label(toolMode.accessibilityLabel, systemImage: toolMode.systemImageName)
                                .labelStyle(.iconOnly)
                        }
                    }
                        .font(.system(size: 17, weight: .semibold))
                        .frame(
                            minWidth: EditorCommandLayoutPolicy.minimumTapTarget,
                            minHeight: EditorCommandLayoutPolicy.minimumTapTarget
                        )
                        .foregroundStyle(mode == toolMode ? Color.white : Color.primary.opacity(0.74))
                        .background(buttonBackground(for: toolMode))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(toolMode.accessibilityLabel)
                .accessibilityAddTraits(mode == toolMode ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(Color(uiColor: .tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func buttonBackground(for toolMode: EditorInkToolMode) -> some View {
        if mode == toolMode {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(red: 0.12, green: 0.38, blue: 0.86))
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.04))
        }
    }
}
