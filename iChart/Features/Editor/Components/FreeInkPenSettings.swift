#if canImport(UIKit)
import PencilKit
import SwiftUI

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

    var writingHint: String {
        switch self {
        case .chartPen: return "A round line that gets finer as you write faster."
        case .monoline: return "An even line at every speed and pressure."
        case .fountainPen: return "Broad vertical strokes and thin cross strokes. Try a plus sign."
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

/// Starting points for path correction. Derive the name from the sliders so a
/// manual adjustment never leaves a misleading preset selected.
enum PenLinePreset: String, CaseIterable {
    case natural = "Natural"
    case smallWriting = "Small writing"
    case longLines = "Long lines"

    var stabilization: Double { self == .longLines ? 0.65 : 0 }
    var streamLine: Double { self == .smallWriting ? 0.35 : 0 }

    var explanation: String {
        switch self {
        case .natural: return "Turn off line correction"
        case .smallWriting: return "Steady letters with 35% StreamLine"
        case .longLines: return "Steady long strokes with 65% Stabilization"
        }
    }
}

struct FreeInkPenSettings: Hashable {
    static let styleKey = "iChartFreeInkPenStyle"
    static let widthKey = "iChartFreeInkPenWidth"
    static let stabilizationKey = "iChartFreeInkLiveStabilization"
    // Keep Build 255’s saved amount when moving Smoothing into the live stroke.
    static let smoothingKey = "iChartFreeInkStabilization"
    static let streamLineKey = "iChartFreeInkStreamLine"
    static let motionFilteringKey = "iChartFreeInkMotionFiltering"
    static let expressionKey = "iChartFreeInkExpression"
    static let pressureSmoothingKey = "iChartFreeInkPressureSmoothing"
    static let pressureSensitivityKey = "iChartFreeInkPressureSensitivity"
    static let taperKey = "iChartFreeInkTaper"
    static let endTaperKey = "iChartFreeInkEndTaper"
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
    let stabilization: Double
    let smoothing: Double
    let streamLine: Double
    let motionFiltering: Double
    let expression: Double
    let pressureSmoothing: Double
    let taper: Double
    let endTaper: Double
    let pressureSensitivity: Double

    var adjustsPath: Bool { stabilization > 0 || streamLine > 0 || motionFiltering > 0 || smoothing > 0 }

    var linePreset: PenLinePreset? {
        guard motionFiltering == 0, smoothing == 0 else { return nil }
        return PenLinePreset.allCases.first {
            stabilization == $0.stabilization && streamLine == $0.streamLine
        }
    }

    init(
        style: FreeInkPenStyle = .chartPen,
        width: Double = Self.defaultWidth,
        stabilization: Double = 0,
        smoothing: Double = 0,
        streamLine: Double = 0,
        motionFiltering: Double = 0,
        expression: Double = 0,
        pressureSmoothing: Double = 0,
        taper: Double = 0,
        endTaper: Double? = nil,
        pressureSensitivity: Double = 0
    ) {
        self.style = style
        let range = Self.widthRange
        self.width = min(max(width.isFinite ? width : Self.defaultWidth, range.lowerBound), range.upperBound)
        self.stabilization = Self.strength(stabilization)
        self.smoothing = Self.strength(smoothing)
        self.streamLine = Self.strength(streamLine)
        self.motionFiltering = Self.strength(motionFiltering)
        self.expression = Self.strength(expression)
        self.pressureSmoothing = Self.strength(pressureSmoothing)
        self.taper = Self.strength(taper)
        // Before independent tips, the single stored amount applied to both ends.
        self.endTaper = Self.strength(endTaper ?? taper)
        self.pressureSensitivity = Self.strength(pressureSensitivity)
    }

    private static func strength(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    // Resolve at use time. A plan change must never overwrite the saved preference
    // or restyle strokes that are already part of a drawing.
    func forNewStrokes(using access: AppEntitlements, at now: Date = Date()) -> Self {
        access.includes(.penSettings, at: now) ? self : Self()
    }

    var tool: PKInkingTool {
        PKInkingTool(style.inkType, color: LeadSheetPersistentInkColorPolicy.inkColor, width: CGFloat(width))
    }
}

/// Both entry points observe the same existing preferences. The settings
/// sheet edits a local copy and writes the result only when Done is tapped.
struct PenSettingsPreferences: DynamicProperty {
    @AppStorage(FreeInkPenSettings.styleKey, store: IChartStorageNamespace.defaults)
    private var style: FreeInkPenStyle = .chartPen
    @AppStorage(FreeInkPenSettings.widthKey, store: IChartStorageNamespace.defaults)
    private var width = FreeInkPenSettings.defaultWidth
    @AppStorage(FreeInkPenSettings.stabilizationKey, store: IChartStorageNamespace.defaults)
    private var stabilization = 0.0
    @AppStorage(FreeInkPenSettings.smoothingKey, store: IChartStorageNamespace.defaults)
    private var smoothing = 0.0
    @AppStorage(FreeInkPenSettings.streamLineKey, store: IChartStorageNamespace.defaults)
    private var streamLine = 0.0
    @AppStorage(FreeInkPenSettings.motionFilteringKey, store: IChartStorageNamespace.defaults)
    private var motionFiltering = 0.0
    @AppStorage(FreeInkPenSettings.expressionKey, store: IChartStorageNamespace.defaults)
    private var expression = 0.0
    @AppStorage(FreeInkPenSettings.pressureSmoothingKey, store: IChartStorageNamespace.defaults)
    private var pressureSmoothing = 0.0
    @AppStorage(FreeInkPenSettings.pressureSensitivityKey, store: IChartStorageNamespace.defaults)
    private var pressureSensitivity = 0.0
    @AppStorage(FreeInkPenSettings.taperKey, store: IChartStorageNamespace.defaults)
    private var taper = 0.0
    @AppStorage(FreeInkPenSettings.endTaperKey, store: IChartStorageNamespace.defaults)
    private var endTaper: Double?

    var value: FreeInkPenSettings {
        get {
            FreeInkPenSettings(
                style: style, width: width, stabilization: stabilization, smoothing: smoothing,
                streamLine: streamLine, motionFiltering: motionFiltering, expression: expression,
                pressureSmoothing: pressureSmoothing, taper: taper, endTaper: endTaper,
                pressureSensitivity: pressureSensitivity
            )
        }
        nonmutating set {
            style = newValue.style
            width = newValue.width
            stabilization = newValue.stabilization
            smoothing = newValue.smoothing
            streamLine = newValue.streamLine
            motionFiltering = newValue.motionFiltering
            expression = newValue.expression
            pressureSmoothing = newValue.pressureSmoothing
            pressureSensitivity = newValue.pressureSensitivity
            taper = newValue.taper
            endTaper = newValue.endTaper
        }
    }
}
#endif
