import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#endif

struct LeadSheetMeasureNumberLayout: Hashable, Identifiable {
    var measureID: UUID
    var number: Int
    var frame: CGRect

    var id: UUID { measureID }
    var text: String { String(number) }
}

/// Display-only labels in existing paper space. This policy never reserves
/// room, changes a staff/measure frame, or transforms saved handwriting.
enum LeadSheetMeasureNumberLayoutPolicy {
    static func fontSize(for chart: Chart) -> CGFloat {
        9 * chart.notationReadability.navigationScale
    }

    #if canImport(UIKit)
    /// Use the same selected metadata face for measurement and final paint.
    static func font(for chart: Chart) -> UIFont {
        let size = fontSize(for: chart)
        let weight: UIFont.Weight = chart.layoutStyle == .simpleChordSheet ? .regular : .semibold
        return ChartTypographyResolver(chart: chart).headerUIFont(size: size, weight: weight,
            fallback: UIFont.systemFont(ofSize: size, weight: weight))
    }
    #endif

    private static func labelSize(for text: String, chart: Chart) -> CGSize {
        #if canImport(UIKit)
        let font = font(for: chart)
        let measured = (text as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(measured.width) + 2,
            height: ceil(max(measured.height, font.lineHeight)))
        #else
        let size = fontSize(for: chart)
        return CGSize(width: ceil(CGFloat(text.count) * size * 0.8) + 2,
            height: ceil(size * 1.5))
        #endif
    }

    static func layouts(
        for system: LeadSheetSystemLayout,
        chart: Chart,
        extraOccupiedFrames _: [CGRect] = [],
        numberMap: [UUID: Int]? = nil,
        includesSystemObstacles _: Bool = true
    ) -> [LeadSheetMeasureNumberLayout] {
        guard chart.showsMeasureNumbers else { return [] }
        let numbers = numberMap ?? ChartMeasureNumberDisplay.numbers(in: chart)
        var seen = Set<UUID>()
        return system.measures.compactMap { measure in
            guard let id = measure.sourceMeasureID,
                  let number = numbers[id],
                  ChartMeasureNumberDisplay.isLabelEligible(ordinal: number,
                    interval: chart.resolvedMeasureNumberInterval),
                  usable(measure.staffFrame), seen.insert(id).inserted else { return nil }
            let size = labelSize(for: String(number), chart: chart)
            guard size.width.isFinite, size.height.isFinite,
                  size.width > 0, size.height > 0 else { return nil }
            // Every eligible label stays at its own opening barline. Music,
            // handwriting, narrow widths and page density do not suppress it.
            let frame = CGRect(x: measure.leadingBarlineX + 4,
                y: measure.staffFrame.minY - size.height - 3,
                width: size.width, height: size.height)
            return LeadSheetMeasureNumberLayout(measureID: id, number: number, frame: frame)
        }
    }

    /// Decoration is independent of content and ink budgets. Logical ordinals
    /// remain complete, while the shared eligibility rule caps labels at 1000.
    static func preparing(_ pageLayout: LeadSheetPageLayout, chart: Chart) -> LeadSheetPageLayout {
        guard chart.showsMeasureNumbers else { return pageLayout }
        var result = pageLayout
        let numbers = ChartMeasureNumberDisplay.numbers(in: chart)
        var paintedMeasureIDs = Set<UUID>()
        for index in result.systems.indices {
            let labels = layouts(for: result.systems[index], chart: chart, numberMap: numbers)
                .filter { paintedMeasureIDs.insert($0.measureID).inserted }
            result.systems[index].measureNumberLabels = labels
        }
        return result
    }

    private static func usable(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isInfinite
            && frame.minX.isFinite && frame.minY.isFinite
            && frame.maxX.isFinite && frame.maxY.isFinite
            && frame.width > 0 && frame.height > 0
    }
}
