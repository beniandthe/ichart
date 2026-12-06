#if DEBUG && targetEnvironment(simulator)
import Foundation
import UIKit

/// Disposable local content for the real out-of-process PDF conversion route.
/// It never reads, resets, or writes the ordinary chart/PDF repositories.
enum IChartPDFConversionUITestFixture {
    struct Stores {
        let charts: ChartLibraryStore
        let pdfs: IChartPDFLibraryStore
    }

    static let title = "PDF Style Choice UI Fixture"

    private static var isRequested: Bool {
        IChartSimulatorPreviewLaunch.showsEditorUIFixture
            && ProcessInfo.processInfo.arguments.contains("-iChartPDFConversionUIPreview")
    }

    static var reviewWidthLimit: CGFloat? {
        isRequested && ProcessInfo.processInfo.arguments.contains("-iChartPDFConversionUINarrow") ? 390 : nil
    }

    static var delaysChartOpeningWarmup: Bool {
        isRequested && ProcessInfo.processInfo.arguments.contains("-iChartPDFConversionUIDelayOpenWarmup")
    }

    static func delayChartOpeningWarmup() async {
        guard delaysChartOpeningWarmup else { return }
        // Longer than the unchanged actual-app 20-second editor admission
        // bound. The visible fixture marker proves this branch is running.
        try? await Task.sleep(nanoseconds: 60_000_000_000)
    }

    static func storesIfRequested() -> Stores? {
        guard isRequested else { return nil }
        guard let value = ProcessInfo.processInfo.environment["ICHART_PDF_CONVERSION_UI_RUN_ID"],
              let runID = UUID(uuidString: value) else {
            preconditionFailure("The disposable PDF conversion fixture requires its own UUID run ID.")
        }
        do {
            let fileManager = FileManager.default
            let support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true)
            let root = support.appendingPathComponent("iChart UI Test Fixtures", isDirectory: true)
                .appendingPathComponent("PDF Conversion Style Choice", isDirectory: true)
                .appendingPathComponent(runID.uuidString, isDirectory: true)
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)

            let repository = FileChartRepository(url: root.appendingPathComponent("library-state.json"))
            let charts: ChartLibraryStore
            if let snapshot = try repository.loadSnapshot() {
                charts = ChartLibraryStore(snapshot: snapshot, repository: repository)
            } else {
                charts = ChartLibraryStore(charts: [], repository: repository)
            }
            // This fixed local fixture is run with explicit Simulator QA flags.
            // It exercises conversion interaction, never billing or server access.
            charts.applyAccessPolicy(.freeAllFeatures)

            let pdfs = IChartPDFLibraryStore(baseDirectory: root.appendingPathComponent("PDF Library", isDirectory: true))
            guard pdfs.recoveryErrorMessage == nil else {
                preconditionFailure("The disposable PDF conversion fixture could not load its PDF library.")
            }
            if !pdfs.items.contains(where: { $0.source == .personalImport && $0.displayTitle == title }) {
                let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
                    context.beginPage()
                    let arguments = ProcessInfo.processInfo.arguments
                    let chordPair = arguments.contains("-iChartPDFConversionUIChordPair")
                    let unresolved = arguments.contains("-iChartPDFConversionUIUnresolved")
                    precondition(!(chordPair && unresolved), "Choose one isolated PDF fixture variant.")
                    let chordRow = unresolved ? "| Bbmaj7 Bm? | D7 |"
                        : chordPair ? "| Bbmaj7 Bm | D7 |" : "| Cmaj7 | D7 |"
                    for (index, line) in [title, "4/4", chordRow].enumerated() {
                        NSString(string: line).draw(at: CGPoint(x: 40, y: CGFloat(40 + index * 40)),
                            withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 18, weight: .regular)])
                    }
                }
                let source = root.appendingPathComponent("PDF Style Choice UI Fixture.pdf")
                try data.write(to: source, options: .atomic)
                let pdf = ExportedPDF(url: source, chartTitle: title, layoutStyle: nil,
                    transpositionView: nil, chordTranspositionSemitones: nil,
                    pageCount: 1, fileSizeBytes: data.count, exportedAt: .now)
                _ = try pdfs.save(pdf, source: .personalImport)
            }
            return Stores(charts: charts, pdfs: pdfs)
        } catch {
            preconditionFailure("The disposable PDF conversion fixture could not be prepared: \(type(of: error)).")
        }
    }
}
#endif
