#if canImport(UIKit)
import SwiftUI
import UIKit

/// Deletion and Undo are exact-snapshot transactions, never assignments of a
/// chart captured when the sheet opened. A stale review only refreshes.
@MainActor
final class UnusedPagesReviewModel: ObservableObject {
    @Published private(set) var review: UnusedChartPageRemovalReview
    @Published private(set) var undo: UnusedChartPageRemovalUndo?
    @Published private(set) var deletionBlockReason: String?
    @Published private(set) var canvasBlockReason: String?
    private let canvasCoordinator: UnusedPageCanvasCoordinator
    @Published private(set) var statusMessage: String?
    private(set) var previewID = UUID()
    private(set) var renderer: ChartPDFRenderer

    init(chart: Chart, canvasCoordinator: UnusedPageCanvasCoordinator,
        deletionBlockReason: String? = nil) {
        self.canvasCoordinator = canvasCoordinator
        // The native provider can publish pending ink back into the parent
        // binding. Never invoke it during StateObject/view initialization.
        canvasBlockReason = "Checking the latest canvas handwriting…"
        review = UnusedChartPageRemovalPolicy.review(for: chart,
            pageSize: Self.pageSize(for: chart))
        renderer = ChartPDFRenderer(chart: chart, exportContext: .standard)
        self.deletionBlockReason = deletionBlockReason
    }

    /// The editor calls this before capturing the review, so the newest native
    /// ink merges into the current parent value before page classification.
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
        deletionBlockReason == nil && canvasBlockReason == nil && review.removablePageIndex != nil
    }

    var canUndo: Bool {
        deletionBlockReason == nil && canvasBlockReason == nil
            && (undo.map { $0.expectedAfter == review.chartSnapshot } ?? false)
    }

    var summary: String {
        if let index = review.removablePageIndex {
            return "Page \(index + 1) is unused."
        }
        return "No unused final page."
    }

    func updateDeletionBlockReason(_ reason: String?) {
        guard deletionBlockReason != reason else { return }
        deletionBlockReason = reason
    }

    func refresh(for chart: Chart) {
        guard chart != review.chartSnapshot else { return }
        if undo?.expectedAfter != chart { undo = nil }
        replaceReview(for: chart)
        statusMessage = "The chart changed. Check the current pages before deleting."
    }

    /// Explicit recovery inside this sheet only; it never clears handwriting.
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
        let reviewedChart = review.chartSnapshot
        guard checkCanvas(in: &chart) else { return false }
        guard chart == reviewedChart else {
            statusMessage = "The chart changed. Check the refreshed pages before trying again."
            return false
        }
        return true
    }

    @discardableResult
    func deletePage(from chart: inout Chart) -> Bool {
        guard deletionBlockReason == nil, reattestReview(in: &chart) else { return false }
        let reviewedChart = review.chartSnapshot
        let pageIndex = review.removablePageIndex
        guard let removal = UnusedChartPageRemovalPolicy.removeTrailingPage(from: &chart, review: review) else {
            refresh(for: chart)
            if chart == reviewedChart {
                statusMessage = "The last page is protected. Check its reason below."
            }
            return false
        }
        undo = removal
        replaceReview(for: chart)
        statusMessage = pageIndex.map { "Page \($0 + 1) deleted." }
        return true
    }

    @discardableResult
    func undoDelete(in chart: inout Chart) -> Bool {
        guard deletionBlockReason == nil, undo != nil,
              reattestReview(in: &chart), let removal = undo else { return false }
        guard UnusedChartPageRemovalPolicy.undoRemoval(in: &chart, undo: removal) else {
            undo = nil
            refresh(for: chart)
            statusMessage = "The chart changed. This deletion can no longer be undone."
            return false
        }
        undo = nil
        replaceReview(for: chart)
        statusMessage = "Page restored."
        return true
    }

    private func replaceReview(for chart: Chart) {
        // Raw chart rows remain in this review, including the unused writing
        // rows that a reading-only PDF may omit. Only the paper size is shared.
        renderer = ChartPDFRenderer(chart: chart, exportContext: .standard)
        previewID = UUID()
        review = UnusedChartPageRemovalPolicy.review(for: chart,
            pageSize: Self.pageSize(for: chart))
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
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(spacing: 20) {
                                ForEach(model.review.pages, id: \.index) { state in
                                    pageCard(state, width: pageWidth)
                                        .id(state.index)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity)
                        }
                        .accessibilityIdentifier("unused-pages-list")
                        .onAppear {
                            if let index = model.review.pages.last?.index {
                                reader.scrollTo(index, anchor: .top)
                            }
                        }
                        .onChange(of: model.previewID) { _, _ in
                            if let index = model.review.pages.last?.index {
                                reader.scrollTo(index, anchor: .top)
                            }
                        }
                    }
                }
                .background(Color(uiColor: .secondarySystemBackground))
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { reviewActions }
            .navigationTitle("Delete Unused Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityHint("Return to the chart without another change.")
                        .accessibilityIdentifier("unused-pages-cancel")
                }
            }
        }
        .accessibilityIdentifier("unused-pages-review")
        .onAppear { _ = model.checkCanvas(in: &chart) }
        .onChange(of: chart) { _, current in model.refresh(for: current) }
        .onChange(of: deletionBlockReason) { _, reason in model.updateDeletionBlockReason(reason) }
    }

    private var reviewInstructions: some View {
        VStack(spacing: 6) {
            Text("Review the last page, then Delete Page if it is unused. Repeat to remove another. Music and handwriting stay protected.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("unused-pages-guidance")
            Text(model.summary)
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("unused-pages-summary")
            if let reason = model.deletionBlockReason {
                Text(reason)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("unused-pages-deletion-block-reason")
            }
            if let reason = model.canvasBlockReason {
                Text(reason)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("unused-pages-canvas-block-reason")
                Button("Check Again") { _ = model.checkCanvas(in: &chart) }
                    .frame(minHeight: 44)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Check the latest canvas handwriting without deleting a page.")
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

    private var reviewActions: some View {
        VStack(spacing: 8) {
            if model.canUndo {
                Button("Undo Delete Page") {
                    if model.undoDelete(in: &chart) { onChartChanged() }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .buttonStyle(.bordered)
                .accessibilityHint("Restore the most recently deleted page while the chart is unchanged.")
                .accessibilityIdentifier("unused-pages-undo")
            }
            Button(role: .destructive) {
                if model.deletePage(from: &chart) { onChartChanged() }
            } label: {
                Text("Delete Page")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canDelete)
            .accessibilityHint(model.deletionBlockReason ?? model.canvasBlockReason
                ?? "Delete only the unused final page shown in this review.")
            .accessibilityIdentifier("unused-pages-delete")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private func pageCard(_ state: UnusedChartPageState, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Page \(state.index + 1)")
                .font(.headline)
            Text(state.reasonText ?? (state.canDelete ? "Unused final page" : "Kept"))
                .font(.subheadline)
                .foregroundStyle(state.canDelete ? .primary : .secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("unused-pages-reason-\(state.index + 1)")
            if let page = model.review.pageLayout.pages.first(where: { $0.index == state.index }) {
                UnusedPagesReviewPageView(renderer: model.renderer, layout: model.review.pageLayout,
                    page: page, revision: model.previewID)
                    .frame(width: width, height: width * page.frame.height / max(1, page.frame.width))
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            }
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("unused-pages-page-\(state.index + 1)")
    }
}

private struct UnusedPagesReviewPageView: UIViewRepresentable {
    let renderer: ChartPDFRenderer
    let layout: LeadSheetPageLayout
    let page: LeadSheetPaperPageLayout
    let revision: UUID

    func makeUIView(context: Context) -> UnusedPagesReviewPageDrawingView {
        UnusedPagesReviewPageDrawingView()
    }

    func updateUIView(_ view: UnusedPagesReviewPageDrawingView, context: Context) {
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Preview of page \(page.index + 1)"
        view.accessibilityIdentifier = "unused-pages-preview-\(page.index + 1)"
        view.accessibilityTraits = [.image]
        view.apply(renderer: renderer, layout: layout, page: page, revision: revision)
    }
}

private final class UnusedPagesReviewPageDrawingView: UIView {
    private var renderer: ChartPDFRenderer?
    private var layout: LeadSheetPageLayout?
    private var page: LeadSheetPaperPageLayout?
    private var revision: UUID?

    init() {
        super.init(frame: .zero)
        isOpaque = true
        backgroundColor = .white
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func apply(renderer: ChartPDFRenderer, layout: LeadSheetPageLayout,
        page: LeadSheetPaperPageLayout, revision: UUID) {
        guard self.revision != revision || self.page != page else { return }
        self.renderer = renderer
        self.layout = layout
        self.page = page
        self.revision = revision
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let renderer, let layout, let page, page.frame.width > 0, page.frame.height > 0,
              let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let scale = min(bounds.width / page.frame.width, bounds.height / page.frame.height)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -page.frame.minX, y: -page.frame.minY)
        context.clip(to: page.frame)
        renderer.drawLeadSheetPage(layout, paperPage: page, drawsPaper: true, in: context)
    }
}
#endif
