import Foundation

/// A settings-only transaction. Opening the preview preserves the exact preset
/// layout; a preset's slider approximation becomes Custom only after a change.
struct CustomSystemSpacingDraft {
    let originalChart: Chart
    private(set) var selectedScale: Double
    private(set) var hasAdjustedSpacing = false

    init(chart: Chart) {
        originalChart = chart
        selectedScale = ChartCustomSystemSpacing.normalizedScale(chart.customSystemSpacingScale)
            ?? ChartCustomSystemSpacing.initialScale(for: chart.staffSystemDensity)
    }

    var previewChart: Chart {
        guard hasAdjustedSpacing else { return originalChart }
        var preview = originalChart
        preview.customSystemSpacingScale = selectedScale
        return preview
    }

    mutating func updateScale(_ value: Double) {
        guard value.isFinite else { return }
        let scale = ChartCustomSystemSpacing.clamp(value)
        guard scale != selectedScale else { return }
        selectedScale = scale
        hasAdjustedSpacing = true
    }

    /// Retain edits made since presentation, and never apply to another chart.
    @discardableResult
    func apply(to chart: inout Chart) -> Bool {
        guard chart.id == originalChart.id, hasAdjustedSpacing,
              chart.customSystemSpacingScale != selectedScale else { return false }
        chart.setCustomSystemSpacingScale(selectedScale)
        return true
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit

/// One production layout per preview value; page painting stays lazy and uses
/// the same renderer and paper geometry as PDF export, without creating a PDF.
struct CustomSystemSpacingPreviewPlan {
    let id = UUID()
    let renderer: ChartPDFRenderer
    let layout: LeadSheetPageLayout

    init(chart: Chart) {
        renderer = ChartPDFRenderer(chart: PDFChartExporter.chartForPDF(chart), exportContext: .standard)
        layout = renderer.layout()
    }
}

@MainActor
final class CustomSystemSpacingPreviewModel: ObservableObject {
    private(set) var draft: CustomSystemSpacingDraft
    @Published private(set) var selectedScale: Double
    @Published private(set) var plan: CustomSystemSpacingPreviewPlan
    private var pendingPreview: Task<Void, Never>?
    private var displayedScale: Double?

    init(chart: Chart) {
        let draft = CustomSystemSpacingDraft(chart: chart)
        self.draft = draft
        selectedScale = draft.selectedScale
        displayedScale = chart.customSystemSpacingScale
        plan = CustomSystemSpacingPreviewPlan(chart: chart)
    }

    func updateScale(_ value: Double) {
        draft.updateScale(value)
        guard selectedScale != draft.selectedScale else { return }
        selectedScale = draft.selectedScale
        // Keep one pending update, rather than restarting a debounce on every
        // sample (which would postpone the preview until the user stops).
        guard pendingPreview == nil else { return }
        pendingPreview = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 33_000_000) }
            catch { return }
            guard let self else { return }
            self.pendingPreview = nil
            self.refreshPreviewIfNeeded()
        }
    }

    func finishAdjusting() {
        pendingPreview?.cancel()
        pendingPreview = nil
        refreshPreviewIfNeeded()
    }

    func stopPreviewUpdates() {
        pendingPreview?.cancel()
        pendingPreview = nil
    }

    private func refreshPreviewIfNeeded() {
        guard draft.hasAdjustedSpacing, displayedScale != draft.selectedScale else { return }
        plan = CustomSystemSpacingPreviewPlan(chart: draft.previewChart)
        displayedScale = draft.selectedScale
    }
}

@MainActor
struct CustomSystemSpacingPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var model: CustomSystemSpacingPreviewModel
    let onApply: (CustomSystemSpacingDraft) -> Void

    init(chart: Chart, onApply: @escaping (CustomSystemSpacingDraft) -> Void) {
        _model = StateObject(wrappedValue: CustomSystemSpacingPreviewModel(chart: chart))
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                spacingControls
                Divider()
                GeometryReader { proxy in
                    let width = max(1, min(1_000, proxy.size.width - 32))
                    ScrollView {
                        LazyVStack(spacing: 20) {
                            ForEach(model.plan.layout.pages) { page in
                                CustomSystemSpacingPageView(plan: model.plan, page: page)
                                    .frame(width: width, height: width * page.frame.height / max(1, page.frame.width))
                                    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                            }
                        }
                        .padding(.vertical, 20)
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("custom-spacing-pages")
                }
                .background(Color(uiColor: .secondarySystemBackground))
            }
            .navigationTitle("Custom System Spacing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("custom-spacing-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        model.finishAdjusting()
                        onApply(model.draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("custom-spacing-apply")
                }
            }
        }
        .accessibilityIdentifier("custom-spacing-preview")
        .onDisappear { model.stopPreviewUpdates() }
    }

    private var spacingControls: some View {
        VStack(spacing: 8) {
            Text("Preview spacing, then Apply.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("custom-spacing-guidance")
            if dynamicTypeSize.isAccessibilitySize {
                HStack {
                    Text("Compact")
                    Spacer()
                    Text("Spacious")
                }
                spacingSlider
            } else {
                HStack(spacing: 12) {
                    Text("Compact")
                    spacingSlider
                    Text("Spacious")
                }
            }
            Text(model.plan.layout.pages.count == 1 ? "1 page" : "\(model.plan.layout.pages.count) pages")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("custom-spacing-page-count")
        }
        .font(.subheadline)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private var spacingSlider: some View {
        CustomSystemSpacingNativeSlider(
            value: Binding(get: { model.selectedScale }, set: { model.updateScale($0) }),
            range: ChartCustomSystemSpacing.scaleRange,
            onEditingFinished: model.finishAdjusting)
            .frame(minHeight: 44)
    }
}

/// Set identity and adjustable actions on the real UIKit control. Wrapping the
/// system slider with SwiftUI accessibility modifiers can hide its native node.
@MainActor
struct CustomSystemSpacingNativeSlider: UIViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let onEditingFinished: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> CustomSystemSpacingAccessibleSlider {
        let slider = CustomSystemSpacingAccessibleSlider()
        slider.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.finished(_:)),
            for: [.touchUpInside, .touchUpOutside, .touchCancel, .editingDidEnd])
        return slider
    }

    func updateUIView(_ slider: CustomSystemSpacingAccessibleSlider, context: Context) {
        context.coordinator.parent = self
        slider.minimumValue = Float(range.lowerBound)
        slider.maximumValue = Float(range.upperBound)
        let scale = value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : range.lowerBound
        slider.setValue(Float(scale), animated: false)
        context.coordinator.lastNativeValue = slider.value
        slider.isEnabled = context.environment.isEnabled
        slider.isAccessibilityElement = true
        slider.accessibilityIdentifier = "custom-spacing-slider"
        slider.accessibilityLabel = "System spacing"
        slider.accessibilityValue = "\(Int((scale * 100).rounded())) percent"
        slider.accessibilityHint = "Move toward Compact for shorter measures and closer systems, or Spacious for more space. Apply saves the change; Cancel keeps your current spacing."
        slider.accessibilityTraits = slider.isEnabled ? [.adjustable] : [.adjustable, .notEnabled]
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: CustomSystemSpacingNativeSlider
        var lastNativeValue: Float?

        init(parent: CustomSystemSpacingNativeSlider) { self.parent = parent }

        @objc func valueChanged(_ slider: UISlider) {
            guard slider.value.isFinite, slider.value != lastNativeValue else { return }
            lastNativeValue = slider.value
            // UISlider uses Float. Preserve exact authored Double endpoints,
            // and do not turn an unchanged thumb tap into a custom setting.
            let scale: Double
            if slider.value <= slider.minimumValue { scale = parent.range.lowerBound }
            else if slider.value >= slider.maximumValue { scale = parent.range.upperBound }
            else { scale = min(parent.range.upperBound, max(parent.range.lowerBound, Double(slider.value))) }
            slider.accessibilityValue = "\(Int((scale * 100).rounded())) percent"
            parent.value = scale
        }

        @objc func finished(_ slider: UISlider) {
            valueChanged(slider)
            parent.onEditingFinished()
        }
    }
}

final class CustomSystemSpacingAccessibleSlider: UISlider {
    override func accessibilityIncrement() { adjustAccessibilityValue(direction: 1) }
    override func accessibilityDecrement() { adjustAccessibilityValue(direction: -1) }

    private func adjustAccessibilityValue(direction: Float) {
        guard isEnabled else { return }
        let step = (maximumValue - minimumValue) / 20
        let next = min(maximumValue, max(minimumValue, value + direction * step))
        guard next != value else { return }
        setValue(next, animated: false)
        sendActions(for: .valueChanged)
        sendActions(for: .editingDidEnd)
    }
}

struct CustomSystemSpacingPageView: UIViewRepresentable {
    let plan: CustomSystemSpacingPreviewPlan
    let page: LeadSheetPaperPageLayout

    func makeUIView(context: Context) -> CustomSystemSpacingPageDrawingView {
        CustomSystemSpacingPageDrawingView()
    }

    func updateUIView(_ view: CustomSystemSpacingPageDrawingView, context: Context) {
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Page \(page.index + 1)"
        view.accessibilityIdentifier = "custom-spacing-page-\(page.index + 1)"
        view.accessibilityTraits = [.image]
        view.apply(plan: plan, page: page)
    }
}

final class CustomSystemSpacingPageDrawingView: UIView {
    private var plan: CustomSystemSpacingPreviewPlan?
    private var page: LeadSheetPaperPageLayout?

    init() {
        super.init(frame: .zero)
        isOpaque = true
        backgroundColor = .white
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func apply(plan: CustomSystemSpacingPreviewPlan, page: LeadSheetPaperPageLayout) {
        guard self.plan?.id != plan.id || self.page != page else { return }
        self.plan = plan
        self.page = page
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let plan, let page, page.frame.width > 0, page.frame.height > 0,
              let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let scale = min(bounds.width / page.frame.width, bounds.height / page.frame.height)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -page.frame.minX, y: -page.frame.minY)
        context.clip(to: page.frame)
        plan.renderer.drawLeadSheetPage(plan.layout, paperPage: page, drawsPaper: true, in: context)
    }
}
#endif
