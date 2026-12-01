import SwiftUI

struct EditorMenuTabLabel: View {
    let title: String
    let systemImage: String
    var isSelected: Bool = false
    var selectedColor = Color(red: 0.16, green: 0.38, blue: 0.82)
    var isTourHighlighted = false
    var usesCompactLabel = false

    var body: some View {
        Group {
            if usesCompactLabel {
                VStack(spacing: 2) {
                    picture
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(title == "Write & Render" ? 2 : 1)
                        .minimumScaleFactor(0.8)
                        .allowsTightening(true)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 4)
                .frame(minHeight: 64)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        picture
                        Text(title).font(.caption.weight(.semibold)).lineLimit(1)
                    }
                    VStack(spacing: 2) {
                        picture
                        Text(title).font(.caption.weight(.semibold))
                            .lineLimit(2).multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 6)
                .frame(minHeight: EditorCommandLayoutPolicy.minimumTapTarget)
            }
        }
            .frame(maxWidth: .infinity)
            .foregroundStyle(isSelected ? Color.white : (isTourHighlighted ? IChartTourStyle.navy : Color.primary))
            .background(
                isSelected
                ? selectedColor
                : (isTourHighlighted ? IChartTourStyle.orangeSoft : Color.clear)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .accessibilityLabel(title)
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            .tourActionHighlight(
                isActive: isTourHighlighted,
                cornerRadius: 12,
                tint: IChartTourStyle.orange
            )
    }

    private var picture: some View {
        EditorPictographLabel(title: title, systemImage: systemImage)
            .scaleEffect(0.65)
            .frame(width: 34, height: 24)
            .accessibilityHidden(true)
    }

}
