#if canImport(UIKit)
import SwiftUI
import UIKit

/// Selection is local to this review. A prepared plan is destructive only after
/// confirmation and a second live-canvas/snapshot check.
@MainActor
final class UnusedPagesReviewModel: ObservableObject {
    @Published private(set) var review: ChartPageDeletionReview
    @Published private(set) var selectedPageIndices = Set<Int>()
    @Published private(set) var pendingConfirmation: ChartPageDeletionPlan?
    @Published private(set) var confirmationID: UUID?
    @Published private(set) var undo: ChartPageDeletionUndo?
    @Published private(set) var deletionBlockReason: String?
    @Published private(set) var canvasBlockReason: String?
    @Published private(set) var statusMessage: String?
    @Published private var assessment: ChartPageDeletionAssessment?
    private let canvasCoordinator: UnusedPageCanvasCoordinator
    private(set) var previewID = UUID()
    private(set) var renderer: ChartPDFRenderer

    init(chart: Chart, canvasCoordinator: UnusedPageCanvasCoordinator,
        deletionBlockReason: String? = nil) {
        self.canvasCoordinator = canvasCoordinator
        // A provider can publish pending ink. Never call it during SwiftUI
        // StateObject initialization; the lifecycle explicitly checks it.
        canvasBlockReason = "Checking the latest canvas handwriting…"
        review = ChartPageDeletionPolicy.review(for: chart, pageSize: Self.pageSize(for: chart))
        renderer = ChartPDFRenderer(chart: chart, exportContext: .standard)
        self.deletionBlockReason = deletionBlockReason
    }

    static func prepareForReview(chart: inout Chart,
        coordinator: UnusedPageCanvasCoordinator) -> String? {
        switch coordinator.prepare(latestChart: chart) {
        case .ready(let prepared):
            guard prepared.id == chart.id else {
                return UnusedPageCanvasCoordinator.BlockReason.unavailable.userMessage
            }
            if prepared != chart { chart = prepared }
            return nil
        case .blocked(let reason):
            return reason.userMessage
        }
    }

    var canDelete: Bool {
        deletionBlockReason == nil && canvasBlockReason == nil && assessment?.plan != nil
    }

    var canUndo: Bool {
        deletionBlockReason == nil && canvasBlockReason == nil && pendingConfirmation == nil
            && (undo.map { $0.expectedAfter == review.chartSnapshot } ?? false)
    }

    var summary: String {
        switch selectedPageIndices.count {
        case 0: "No pages selected."
        case 1: "1 page selected."
        default: "\(selectedPageIndices.count) pages selected."
        }
    }

    var pageCountText: String {
        review.pages.count == 1 ? "1 page" : "\(review.pages.count) pages"
    }

    var selectionReason: String? { assessment?.reasonText }

    func togglePageSelection(_ index: Int) {
        guard let page = review.pages.first(where: { $0.index == index }), page.canSelect else { return }
        cancelDeletionConfirmation()
        if selectedPageIndices.contains(index) { selectedPageIndices.remove(index) }
        else { selectedPageIndices.insert(index) }
        statusMessage = nil
        assessSelection()
    }

    func updateDeletionBlockReason(_ reason: String?) {
        guard deletionBlockReason != reason else { return }
        deletionBlockReason = reason
        if reason != nil { cancelDeletionConfirmation() }
    }

    func refresh(for chart: Chart) {
        guard chart != review.chartSnapshot else { return }
        if undo?.expectedAfter != chart { undo = nil }
        clearSelection()
        replaceReview(for: chart)
        statusMessage = "The chart changed. Select the pages again before deleting."
    }

    @discardableResult
    func checkCanvas(in chart: inout Chart) -> Bool {
        if let reason = Self.prepareForReview(chart: &chart, coordinator: canvasCoordinator) {
            canvasBlockReason = reason
            return false
        }
        canvasBlockReason = nil
        refresh(for: chart)
        return true
    }

    private func reattestReview(in chart: inout Chart) -> Bool {
        let snapshot = review.chartSnapshot
        guard checkCanvas(in: &chart) else { return false }
        guard chart == snapshot else {
            statusMessage = "The chart changed. Check the refreshed pages and select them again."
            return false
        }
        return true
    }

    /// This prepares an explicit confirmation; it never deletes a page.
    @discardableResult
    func requestDeletionConfirmation(from chart: inout Chart) -> Bool {
        cancelDeletionConfirmation()
        guard deletionBlockReason == nil, !selectedPageIndices.isEmpty,
              reattestReview(in: &chart) else { return false }
        assessSelection()
        guard let plan = assessment?.plan else { return false }
        pendingConfirmation = plan
        confirmationID = UUID()
        return true
    }

    func cancelDeletionConfirmation() {
        pendingConfirmation = nil
        confirmationID = nil
    }

    @discardableResult
    func confirmDeletion(in chart: inout Chart) -> Bool {
        guard let plan = pendingConfirmation else { return false }
        // Consume this confirmation even if a busy canvas prevents applying it;
        // checking again must never perform a deferred destructive operation.
        cancelDeletionConfirmation()
        guard deletionBlockReason == nil,
              plan.selectedPageIndices == selectedPageIndices,
              plan.chartSnapshot == review.chartSnapshot,
              reattestReview(in: &chart),
              plan.chartSnapshot == chart,
              plan.selectedPageIndices == selectedPageIndices else { return false }
        guard let removal = ChartPageDeletionPolicy.execute(in: &chart, plan: plan) else {
            refresh(for: chart)
            assessSelection()
            statusMessage = "The selected pages could not be deleted safely. Review the current selection."
            return false
        }
        undo = removal
        let count = plan.selectedPageIndices.count
        clearSelection()
        replaceReview(for: chart)
        statusMessage = count == 1 ? "1 page deleted." : "\(count) pages deleted."
        return true
    }

    @discardableResult
    func undoDelete(in chart: inout Chart) -> Bool {
        guard deletionBlockReason == nil, pendingConfirmation == nil, undo != nil,
              reattestReview(in: &chart), let removal = undo else { return false }
        guard ChartPageDeletionPolicy.undo(in: &chart, undo: removal) else {
            undo = nil
            refresh(for: chart)
            statusMessage = "The chart changed. This deletion can no longer be undone."
            return false
        }
        undo = nil
        clearSelection()
        replaceReview(for: chart)
        statusMessage = "Pages restored."
        return true
    }

    private func assessSelection() {
        assessment = selectedPageIndices.isEmpty ? nil : ChartPageDeletionPolicy.plan(
            for: review.chartSnapshot, review: review, selectedPageIndices: selectedPageIndices)
    }

    private func clearSelection() {
        selectedPageIndices.removeAll()
        assessment = nil
        cancelDeletionConfirmation()
    }

    private func replaceReview(for chart: Chart) {
        renderer = ChartPDFRenderer(chart: chart, exportContext: .standard)
        previewID = UUID()
        review = ChartPageDeletionPolicy.review(for: chart, pageSize: Self.pageSize(for: chart))
    }

    private static func pageSize(for chart: Chart) -> CGSize {
        CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: chart)
            ?? LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth, height: 1_100)
    }
}

@MainActor
struct UnusedPagesReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding private var chart: Chart
    @StateObject private var model: UnusedPagesReviewModel
    @State private var showsDeletionConfirmation = false
    private let deletionBlockReason: String?
    private let onChartChanged: () -> Void

    init(chart: Binding<Chart>, canvasCoordinator: UnusedPageCanvasCoordinator,
        deletionBlockReason: String? = nil, onChartChanged: @escaping () -> Void = {}) {
        _chart = chart
        _model = StateObject(wrappedValue: UnusedPagesReviewModel(chart: chart.wrappedValue,
            canvasCoordinator: canvasCoordinator, deletionBlockReason: deletionBlockReason))
        self.deletionBlockReason = deletionBlockReason
        self.onChartChanged = onChartChanged
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                reviewInstructions
                Divider()
                GeometryReader { proxy in
                    let pageWidth = max(1, min(700, proxy.size.width - 40))
                    ScrollView {
                        LazyVStack(spacing: 20) {
                            ForEach(model.review.pages, id: \.index) { page in
                                pageCard(page, width: pageWidth)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("unused-pages-list")
                }
                .background(Color(uiColor: .secondarySystemBackground))
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { reviewActions }
            .navigationTitle("Delete Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityHint("Return to the chart. Pages are removed only after confirming Delete.")
                        .accessibilityIdentifier("unused-pages-cancel")
                }
            }
        }
        .accessibilityIdentifier("unused-pages-review")
        .onAppear { _ = model.checkCanvas(in: &chart) }
        .onChange(of: chart) { _, current in model.refresh(for: current) }
        .onChange(of: deletionBlockReason) { _, reason in model.updateDeletionBlockReason(reason) }
        .onChange(of: model.confirmationID) { _, identifier in
            if identifier == nil { showsDeletionConfirmation = false }
        }
        .alert("Delete Pages?", isPresented: $showsDeletionConfirmation,
            presenting: model.pendingConfirmation) { _ in
            Button("Cancel", role: .cancel) { model.cancelDeletionConfirmation() }
                .accessibilityIdentifier("unused-pages-confirm-cancel")
            Button("Delete", role: .destructive) {
                if model.confirmDeletion(in: &chart) { onChartChanged() }
            }
            .accessibilityIdentifier("unused-pages-confirm-delete")
        } message: { plan in
            Text([plan.confirmationText, plan.layoutNoteText].compactMap { $0 }.joined(separator: "\n\n"))
        }
    }

    private var reviewInstructions: some View {
        VStack(spacing: 6) {
            Text("Tap page previews to select them, then tap Delete and confirm. Keep at least one page.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("unused-pages-guidance")
            Text(model.summary)
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("unused-pages-summary")
            Text(model.pageCountText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("unused-pages-page-count")
            if let reason = model.review.reasonText {
                reviewReason(reason, identifier: "unused-pages-review-reason")
            }
            if let reason = model.selectionReason {
                reviewReason(reason, identifier: "unused-pages-selection-reason")
            }
            if let reason = model.deletionBlockReason {
                reviewReason(reason, identifier: "unused-pages-deletion-block-reason")
            }
            if let reason = model.canvasBlockReason {
                reviewReason(reason, identifier: "unused-pages-canvas-block-reason")
                Button("Check Again") { _ = model.checkCanvas(in: &chart) }
                    .frame(minHeight: 44)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Check the latest canvas handwriting without deleting pages.")
                    .accessibilityIdentifier("unused-pages-check-again")
            }
            if let message = model.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("unused-pages-status")
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func reviewReason(_ text: String, identifier: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }

    private var reviewActions: some View {
        VStack(spacing: 8) {
            if model.canUndo {
                Button("Undo Delete Pages") {
                    if model.undoDelete(in: &chart) { onChartChanged() }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .buttonStyle(.bordered)
                .accessibilityHint("Restore the whole most recent page deletion while the chart is unchanged.")
                .accessibilityIdentifier("unused-pages-undo")
            }
            Button(role: .destructive) {
                if model.requestDeletionConfirmation(from: &chart) { showsDeletionConfirmation = true }
            } label: {
                Text("Delete")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canDelete)
            .accessibilityHint(model.deletionBlockReason ?? model.canvasBlockReason
                ?? model.selectionReason ?? "Review the selected page numbers and confirm their deletion.")
            .accessibilityIdentifier("unused-pages-delete")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private func pageCard(_ page: ChartPageDeletionPage, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Page \(page.index + 1)")
                .font(.headline)
                .foregroundStyle(model.selectedPageIndices.contains(page.index) ? Color.accentColor : Color.primary)
                .accessibilityHidden(true)
            if let reason = page.reasonText {
                reviewReason(reason, identifier: "unused-pages-reason-\(page.index + 1)")
            }
            if let paper = model.review.pageLayout.pages.first(where: { $0.index == page.index }) {
                UnusedPagesReviewPageView(renderer: model.renderer, layout: model.review.pageLayout,
                    page: paper, revision: model.previewID,
                    isSelected: model.selectedPageIndices.contains(page.index), canSelect: page.canSelect,
                    reasonText: page.reasonText) { model.togglePageSelection(page.index) }
                    .frame(width: width, height: width * paper.frame.height / max(1, paper.frame.width))
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

private struct UnusedPagesReviewPageView: UIViewRepresentable {
    let renderer: ChartPDFRenderer
    let layout: LeadSheetPageLayout
    let page: LeadSheetPaperPageLayout
    let revision: UUID
    let isSelected: Bool
    let canSelect: Bool
    let reasonText: String?
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    func makeUIView(context: Context) -> UnusedPagesReviewPageDrawingView {
        let view = UnusedPagesReviewPageDrawingView()
        view.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return view
    }

    func updateUIView(_ view: UnusedPagesReviewPageDrawingView, context: Context) {
        context.coordinator.onTap = onTap
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Page \(page.index + 1)"
        view.accessibilityIdentifier = "unused-pages-page-\(page.index + 1)"
        view.accessibilityValue = isSelected ? "Selected" : "Not selected"
        view.accessibilityHint = reasonText ?? (isSelected ? "Deselect this page." : "Select this page for deletion.")
        var traits: UIAccessibilityTraits = [.button]
        if isSelected { traits.insert(.selected) }
        if !canSelect { traits.insert(.notEnabled) }
        view.accessibilityTraits = traits
        view.apply(renderer: renderer, layout: layout, page: page, revision: revision,
            selected: isSelected, enabled: canSelect)
    }

    final class Coordinator: NSObject {
        var onTap: () -> Void
        init(onTap: @escaping () -> Void) { self.onTap = onTap }
        @objc func tapped() { onTap() }
    }
}

/// The painted paper itself is the real button for touch and accessibility.
/// Selection adornments never change the saved chart or exported rendering.
private final class UnusedPagesReviewPageDrawingView: UIButton {
    private var renderer: ChartPDFRenderer?
    private var layout: LeadSheetPageLayout?
    private var page: LeadSheetPaperPageLayout?
    private var revision: UUID?

    init() {
        super.init(frame: .zero)
        isOpaque = true
        backgroundColor = .white
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override var isHighlighted: Bool { didSet { setNeedsDisplay() } }

    func apply(renderer: ChartPDFRenderer, layout: LeadSheetPageLayout,
        page: LeadSheetPaperPageLayout, revision: UUID, selected: Bool, enabled: Bool) {
        let changed = self.revision != revision || self.page != page
            || isSelected != selected || isEnabled != enabled
        self.renderer = renderer
        self.layout = layout
        self.page = page
        self.revision = revision
        isSelected = selected
        isEnabled = enabled
        if changed { setNeedsDisplay() }
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        sendActions(for: .touchUpInside)
        return true
    }

    override func draw(_ rect: CGRect) {
        guard let renderer, let layout, let page, page.frame.width > 0, page.frame.height > 0,
              let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        let scale = min(bounds.width / page.frame.width, bounds.height / page.frame.height)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -page.frame.minX, y: -page.frame.minY)
        context.clip(to: page.frame)
        renderer.drawLeadSheetPage(layout, paperPage: page, drawsPaper: true, in: context)
        context.restoreGState()

        if isHighlighted {
            UIColor.systemBlue.withAlphaComponent(0.12).setFill()
            UIBezierPath(rect: bounds).fill()
        }
        if isSelected {
            UIColor.systemBlue.setStroke()
            let border = UIBezierPath(rect: bounds.insetBy(dx: 2, dy: 2))
            border.lineWidth = 4
            border.stroke()
            let badge = CGRect(x: bounds.maxX - 34, y: 10, width: 24, height: 24)
            UIColor.systemBlue.setFill()
            UIBezierPath(ovalIn: badge).fill()
            UIImage(systemName: "checkmark")?.withTintColor(.white, renderingMode: .alwaysOriginal)
                .draw(in: badge.insetBy(dx: 5, dy: 5))
        }
    }
}
#endif
