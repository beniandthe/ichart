import SwiftUI

/// Header presentation choices share one clearly selected, full-box control.
/// Existing Typed/Handwritten actions retain their behavior. Conversion is an
/// explicit callback into a separate review and never changes the mode here.
struct HeaderToolControls<Done: View>: View {
    @Binding var inkToolMode: EditorInkToolMode
    let selectedMode: ChartHeaderInputMode
    let onTyped: () -> Void
    let onHandwritten: () -> Void
    var onConvertToText: (() -> Void)? = nil
    var canConvertToText = false
    var conversionMessage: String? = nil
    @ViewBuilder var done: () -> Done

    var body: some View {
        VStack(spacing: 6) {
            Text("Header")
                .font(.system(.subheadline, design: .default, weight: .semibold))
                .foregroundStyle(Color.primary)
                .accessibilityIdentifier("editor-header-control-title")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    InkToolModeTab(mode: $inkToolMode).fixedSize()
                    modeSelector
                    done()
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        InkToolModeTab(mode: $inkToolMode).fixedSize()
                        done()
                    }
                    modeSelector
                }
            }
            if selectedMode == .handwritten, let onConvertToText {
                IChartTapFeedbackButton(action: onConvertToText) {
                    Label("Convert to Text", systemImage: "text.viewfinder")
                        .font(.system(.body, design: .default, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.horizontal, 12)
                        .contentShape(Rectangle())
                }
                .disabled(!canConvertToText)
                .accessibilityLabel("Convert to Text")
                .accessibilityHint(canConvertToText
                    ? "Read the saved handwriting on this device, then assign and edit the text before applying. Original handwriting stays saved."
                    : "Write a header first, then convert its saved handwriting to text.")
                .accessibilityIdentifier("editor-header-convert-to-text")
                if let conversionMessage {
                    Text(conversionMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("editor-header-conversion-message")
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        }
    }

    private var modeSelector: some View {
        HStack(spacing: 0) {
            modeButton(.typed, action: onTyped)
            Rectangle()
                .fill(Color.primary.opacity(0.18))
                .frame(width: 1, height: 28)
                .accessibilityHidden(true)
            modeButton(.handwritten, action: onHandwritten)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(uiColor: .tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.17), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.12), radius: 1.5, x: 0, y: 2)
    }

    private func modeButton(_ mode: ChartHeaderInputMode, action: @escaping () -> Void) -> some View {
        let isSelected = selectedMode == mode
        return IChartTapFeedbackButton {
            action()
        } label: {
            Text(mode.displayText)
                .font(.system(.body, design: .default, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 120)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(minHeight: EditorCommandLayoutPolicy.minimumTapTarget, maxHeight: .infinity)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? Color(red: 0.16, green: 0.38, blue: 0.82) : Color.clear)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(mode.displayText)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(mode == .typed ? "Edit the typed title, credit and style note."
            : "Write or erase directly in the page header.")
        .accessibilityIdentifier("editor-header-mode-\(mode.rawValue)")
    }
}
