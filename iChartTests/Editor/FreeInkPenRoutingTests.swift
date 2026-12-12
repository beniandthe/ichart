#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class FreeInkPenRoutingTests: XCTestCase {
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
            host.chart = Chart.blank(title: "Pen test", measureCount: 4, layoutStyle: layout)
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
            host.interactionMode = .chordEntry
            try assertTool(.pen, 2.5)
            host.freeInkPenSettings = .init(style: .fountainPen, width: 4)
            try assertTool(.pen, 2.5)
            host.interactionMode = .headerEntry
            try assertTool(.pen, 2.8)
            host.interactionMode = .freeHand
            try assertTool(.fountainPen, 4)
        }
    }
}
#endif
