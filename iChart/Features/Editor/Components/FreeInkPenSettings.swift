#if canImport(UIKit)
import PencilKit

enum FreeInkPenStyle: String, CaseIterable {
    case chartPen
    case monoline
    case fountainPen

    var displayName: String {
        switch self {
        case .chartPen: return "Chart Pen"
        case .monoline: return "Monoline"
        case .fountainPen: return "Fountain Pen"
        }
    }

    var inkType: PKInkingTool.InkType {
        switch self {
        case .chartPen: return .pen
        case .monoline: return .monoline
        case .fountainPen: return .fountainPen
        }
    }
}

struct FreeInkPenSettings: Equatable {
    static let styleKey = "iChartFreeInkPenStyle"
    static let widthKey = "iChartFreeInkPenWidth"
    static let defaultWidth = 2.8
    // A shared range keeps every width selectable after switching pens.
    static let widthRange: ClosedRange<Double> = {
        let ranges = FreeInkPenStyle.allCases.map { $0.inkType.validWidthRange }
        let minimum = ranges.reduce(1.0) { max($0, Double($1.lowerBound)) }
        let maximum = ranges.reduce(5.0) { min($0, Double($1.upperBound)) }
        return minimum...maximum
    }()

    let style: FreeInkPenStyle
    let width: Double

    init(style: FreeInkPenStyle = .chartPen, width: Double = Self.defaultWidth) {
        self.style = style
        let range = Self.widthRange
        self.width = min(max(width.isFinite ? width : Self.defaultWidth, range.lowerBound), range.upperBound)
    }

    var tool: PKInkingTool {
        PKInkingTool(style.inkType, color: LeadSheetPersistentInkColorPolicy.inkColor, width: CGFloat(width))
    }
}
#endif
