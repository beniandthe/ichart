#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class FreeInkPenRoutingTests: XCTestCase {
    func testLinePresetNameReflectsTheCurrentPathControlsAcrossPens() {
        for style in FreeInkPenStyle.allCases {
            for preset in PenLinePreset.allCases {
                let settings = FreeInkPenSettings(style: style, width: 4.1,
                    stabilization: preset.stabilization, streamLine: preset.streamLine,
                    pressureSmoothing: 0.7, taper: 0.8, endTaper: 0.6, pressureSensitivity: 0.3)
                XCTAssertEqual(settings.linePreset, preset)
            }
        }
        XCTAssertEqual(FreeInkPenSettings().linePreset, .natural)
        XCTAssertNil(FreeInkPenSettings(stabilization: 0.42).linePreset)
        XCTAssertNil(FreeInkPenSettings(motionFiltering: 0.4).linePreset)
        XCTAssertNil(FreeInkPenSettings(smoothing: 0.4).linePreset)
    }

    func testWidthDefaultsAndLimitsAreUsableForEveryPreset() {
        let range = FreeInkPenSettings.widthRange
        XCTAssertEqual(FreeInkPenSettings().style, .chartPen)
        XCTAssertEqual(FreeInkPenSettings().width, 2.8)
        XCTAssertEqual(FreeInkPenSettings(width: .nan).width, 2.8)
        XCTAssertEqual(FreeInkPenSettings(width: -10).width, range.lowerBound)
        XCTAssertEqual(FreeInkPenSettings(width: 100).width, range.upperBound)
        for style in FreeInkPenStyle.allCases {
            for width in [range.lowerBound, range.upperBound] {
                let tool = FreeInkPenSettings(style: style, width: width).tool
                XCTAssertEqual(tool.width, CGFloat(width), accuracy: 0.001)
                XCTAssertTrue(style.inkType.validWidthRange.contains(tool.width))
                XCTAssertTrue(LeadSheetPersistentInkColorPolicy.matchesPersistentInkColor(tool.color))
            }
        }
    }

    func testLiveCanvasUsesFreeInkPenOnChangeAndOnReturnFromOtherTools() throws {
        for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 932, height: 1_200))
            var chart = Chart.blank(title: "Pen test", measureCount: 4, layoutStyle: layout)
            chart.headerInputMode = .handwritten
            host.chart = chart
            host.layoutIfNeeded()
            let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
            func assertTool(_ type: PKInkingTool.InkType, _ width: Double,
                            file: StaticString = #filePath, line: UInt = #line) throws {
                let tool = try XCTUnwrap(canvas.tool as? PKInkingTool, file: file, line: line)
                XCTAssertEqual(tool.inkType, type, file: file, line: line)
                XCTAssertEqual(tool.width, CGFloat(width), accuracy: 0.001, file: file, line: line)
            }

            host.interactionMode = .freeHand
            try assertTool(.pen, 2.8)
            host.freeInkPenSettings = .init(style: .monoline, width: 3.5)
            try assertTool(.monoline, 3.5)
            host.freeInkPenSettings = .init(style: .monoline, width: 4.0)
            try assertTool(.monoline, 4)
            host.inkToolMode = .erase
            host.freeInkPenSettings = .init(style: .fountainPen, width: 3)
            XCTAssertTrue(canvas.tool is PKEraserTool)
            host.inkToolMode = .write
            try assertTool(.fountainPen, 3)
            host.interactionMode = .headerEntry
            try assertTool(.pen, 2.8)
            host.freeInkPenSettings = .init(style: .monoline, width: 4, streamLine: 0.5)
            try assertTool(.pen, 2.8)
            host.inkToolMode = .erase
            host.freeInkPenSettings = .init(style: .fountainPen, width: 4)
            XCTAssertTrue(canvas.tool is PKEraserTool)
            host.inkToolMode = .write
            try assertTool(.pen, 2.8)
            host.interactionMode = .freeHand
            try assertTool(.fountainPen, 4)
        }
    }

    func testChordModesUseOnlyNativePenAcrossFreeInkPreferenceChanges() throws {
        for layout in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = LeadSheetCanvasUIKitView(frame: CGRect(x: 0, y: 0, width: 932, height: 1_200))
            host.chart = Chart.blank(title: "Chord preview", measureCount: 4, layoutStyle: layout)
            host.interactionMode = .chordEntry
            host.layoutIfNeeded()
            let canvas = try XCTUnwrap(host.subviews.compactMap { $0 as? LeadSheetScopedInkCanvasView }.last)
            func guides() -> [FreeInkLiveGuide] { canvas.gestureRecognizers?.compactMap { $0 as? FreeInkLiveGuide } ?? [] }
            for manual in [false, true] {
                host.manualRenderWithPreview = manual
                for settings in [FreeInkPenSettings(width: 4), .init(style: .monoline, width: 2.5),
                                 .init(width: 2.5, stabilization: 1)] {
                    host.freeInkPenSettings = settings
                    let tool = try XCTUnwrap(canvas.tool as? PKInkingTool)
                    XCTAssertEqual(tool.inkType, .pen)
                    XCTAssertEqual(tool.width, 2.5, accuracy: 0.001)
                    XCTAssertTrue(guides().isEmpty)
                    XCTAssertNil(canvas.layer.mask)
                    host.inkToolMode = .erase
                    XCTAssertTrue(canvas.tool is PKEraserTool)
                    XCTAssertTrue(guides().isEmpty)
                    XCTAssertNil(canvas.layer.mask)
                    XCTAssertTrue(canvas.drawing.strokes.isEmpty)
                    host.inkToolMode = .write
                    XCTAssertTrue(guides().isEmpty)
                }
            }
            host.interactionMode = .browse
            XCTAssertTrue(guides().isEmpty)
        }
    }
}
#endif
