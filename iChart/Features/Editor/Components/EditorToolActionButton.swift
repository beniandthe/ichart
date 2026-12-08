import SwiftUI

enum EditorToolAccent {
    static let semanticRead = Color(red: 0.16, green: 0.38, blue: 0.82)
    static let persistentInk = Color.orange
}

struct ActiveToolDoneButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.editorUniformToolCell) private var uniformCell

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 10)
            .frame(maxWidth: uniformCell ? .infinity : nil,
                minHeight: EditorCommandLayoutPolicy.minimumTapTarget,
                maxHeight: uniformCell ? .infinity : nil)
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

struct EditorActionLabel: View {
    let title: String
    let systemImage: String?
    var showsActionName = false
    var usesPictographs = true
    var displayTitle: String? = nil

    var body: some View {
        Group {
            if !usesPictographs {
                Text(displayTitle ?? title)
            } else if showsActionName {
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
                    showsCaption: EditorActionPictograph.resolve(title: title, systemImage: systemImage)?.hybridCaption != nil)
            }
        }
    }
}

/// Resolve both labels at the same real content width before reserving height.
/// The hidden alternate keeps state changes from resizing the action's face.
struct EditorToolLabelOverlayLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat
        if let proposed = proposal.width, proposed.isFinite {
            width = max(0, proposed)
        } else {
            width = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        }
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        return CGSize(width: max(width, sizes.map(\.width).max() ?? 0),
            height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                proposal: ProposedViewSize(width: bounds.width, height: size.height))
        }
    }
}

/// A concrete boundary keeps a button's nested style metadata out of the
/// editor toolbar's conditional generic types. Resolving the combined type
/// overflowed the physical iPad's stack when entering Write & Render.
struct EditorToolActionButton: View {
    @Environment(\.editorUniformToolCell) private var uniformCell
    let title: String
    let systemImage: String?
    let isSelected: Bool
    let isDestructive: Bool
    let isTourHighlighted: Bool
    let isDisabled: Bool
    var sizingLabel: (title: String, systemImage: String?)?
    var fillsAvailableWidth = false
    var showsActionName = false
    var usesPictographs = true
    var displayTitle: String? = nil
    let action: () -> Void

    var body: some View {
        let selectedBackgroundColor = isDestructive
            ? Color.red
            : Color(red: 0.16, green: 0.38, blue: 0.82)

        let hasCaption = usesPictographs && EditorActionPictograph.resolve(title: title, systemImage: systemImage)?.hybridCaption != nil
        let expandsActionLabel = fillsAvailableWidth || sizingLabel != nil || hasCaption || !usesPictographs
        return IChartTapFeedbackButton(isRaised: true, action: action) {
            EditorToolLabelOverlayLayout {
                if let sizingLabel {
                    EditorActionLabel(title: sizingLabel.title, systemImage: sizingLabel.systemImage, showsActionName: showsActionName, usesPictographs: usesPictographs)
                        .hidden()
                        .accessibilityHidden(true)
                }
                EditorActionLabel(title: title, systemImage: systemImage, showsActionName: showsActionName, usesPictographs: usesPictographs, displayTitle: displayTitle)
            }
            .font(.caption.weight(.semibold))
            .lineLimit(expandsActionLabel ? nil : 1)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .frame(
                minWidth: EditorCommandLayoutPolicy.minimumTapTarget,
                maxWidth: expandsActionLabel ? .infinity : nil,
                minHeight: hasCaption ? 62 : EditorCommandLayoutPolicy.minimumTapTarget,
                maxHeight: uniformCell ? .infinity : nil
            )
            .fixedSize(horizontal: false, vertical: expandsActionLabel && !uniformCell)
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

