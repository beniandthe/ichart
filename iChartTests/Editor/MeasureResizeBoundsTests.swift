#if canImport(UIKit)
import UIKit
import XCTest
@testable import iChart

final class MeasureResizeBoundsTests: XCTestCase {
    func testSharedEdgesRetainBothMeasuresAndStopAtTheirRealMinimumWidths() throws {
        for scale: CGFloat in [1, 2] {
            for edge in [ActiveMeasureResizeDrag.Edge.left, .right] {
                for shrinkingSelected in [false, true] {
                    let firstID = UUID(), secondID = UUID()
                    let first = CGRect(x: 100, y: 40, width: 180 / scale, height: 80)
                    let second = CGRect(x: first.maxX, y: 40, width: 180 / scale, height: 80)
                    let selectedID = edge == .right ? firstID : secondID
                    let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
                        selectedMeasureID: selectedID, edge: edge, rowMeasures: [
                            .init(measureID: firstID, frame: first), .init(measureID: secondID, frame: second)
                        ], displayedToManualWidthScale: scale))
                    let growingDelta: CGFloat = edge == .right ? 10_000 : -10_000
                    let preview = transaction.preview(for: shrinkingSelected ? -growingDelta : growingDelta)
                    let resizedFirst = try XCTUnwrap(preview.frame(for: firstID))
                    let resizedSecond = try XCTUnwrap(preview.frame(for: secondID))
                    XCTAssertEqual(Set(preview.measureFrames.keys), Set([firstID, secondID]))
                    XCTAssertEqual(resizedFirst.minX, first.minX, accuracy: 0.000_001)
                    XCTAssertEqual(resizedSecond.maxX, second.maxX, accuracy: 0.000_001)
                    XCTAssertEqual(resizedFirst.maxX, resizedSecond.minX, accuracy: 0.000_001)
                    for (id, frame) in [(firstID, resizedFirst), (secondID, resizedSecond)] {
                        XCTAssertGreaterThanOrEqual(frame.width * scale, Measure.minimumManualLayoutWidth)
                        XCTAssertEqual(try XCTUnwrap(preview.committedManualWidths[id]), frame.width * scale,
                            accuracy: 0.000_001)
                    }
                    let shrinkingID = shrinkingSelected ? selectedID : (selectedID == firstID ? secondID : firstID)
                    XCTAssertEqual(try XCTUnwrap(preview.frame(for: shrinkingID)).width * scale,
                        Measure.minimumManualLayoutWidth, accuracy: 0.000_001)
                }
            }
        }
    }

    func testOversizedOuterEdgesCanShrinkAndStillRespectMinimumModelWidth() throws {
        for scale: CGFloat in [1, 2] {
            for edge in [ActiveMeasureResizeDrag.Edge.left, .right] {
                let id = UUID()
                let frame = CGRect(x: 100, y: 40,
                    width: (Measure.maximumManualLayoutWidth + 50) / scale, height: 80)
                let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(selectedMeasureID: id,
                    edge: edge, rowMeasures: [.init(measureID: id, frame: frame)],
                    displayedToManualWidthScale: scale))
                let inward: CGFloat = edge == .left ? 100 / scale : -100 / scale
                let preview = transaction.preview(for: inward)
                let resized = try XCTUnwrap(preview.frame(for: id))
                XCTAssertEqual(resized.width * scale, Measure.maximumManualLayoutWidth - 50, accuracy: 0.000_001)
                XCTAssertEqual(try XCTUnwrap(preview.committedManualWidths[id]), resized.width * scale,
                    accuracy: 0.000_001)
                XCTAssertEqual(edge == .left ? resized.maxX : resized.minX,
                    edge == .left ? frame.maxX : frame.minX, accuracy: 0.000_001)
                let minimum = transaction.preview(for: edge == .left ? 10_000 : -10_000)
                XCTAssertEqual(try XCTUnwrap(minimum.frame(for: id)).width * scale,
                    Measure.minimumManualLayoutWidth, accuracy: 0.000_001)
                XCTAssertEqual(Set(minimum.measureFrames.keys), Set([id]))
            }
        }
    }

    func testSharedEdgeStopsBeforeEitherMeasureExceedsMaximumModelWidth() throws {
        for scale: CGFloat in [1, 2] {
            for edge in [ActiveMeasureResizeDrag.Edge.left, .right] {
                for growingSelected in [false, true] {
                    let firstID = UUID()
                    let secondID = UUID()
                    let selectedID = edge == .right ? firstID : secondID
                    let selectedWidth = growingSelected ? Measure.maximumManualLayoutWidth : 180
                    let neighborWidth = growingSelected ? 180 : Measure.maximumManualLayoutWidth
                    let firstWidth = (edge == .right ? selectedWidth : neighborWidth) / scale
                    let secondWidth = (edge == .right ? neighborWidth : selectedWidth) / scale
                    let frames = [
                        LeadSheetMeasureResizeMeasureSnapshot(measureID: firstID,
                            frame: CGRect(x: 100, y: 40, width: firstWidth, height: 80)),
                        LeadSheetMeasureResizeMeasureSnapshot(measureID: secondID,
                            frame: CGRect(x: 100 + firstWidth, y: 40, width: secondWidth, height: 80))
                    ]
                    let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
                        selectedMeasureID: selectedID, edge: edge, rowMeasures: frames,
                        displayedToManualWidthScale: scale))
                    let outward: CGFloat = edge == .right ? 40 : -40
                    let preview = transaction.preview(for: growingSelected ? outward : -outward)

                    for snapshot in frames {
                        let frame = try XCTUnwrap(preview.frame(for: snapshot.measureID))
                        let committed = try XCTUnwrap(preview.committedManualWidths[snapshot.measureID])
                        XCTAssertLessThanOrEqual(frame.width * scale, Measure.maximumManualLayoutWidth,
                            "A grip must stop at the same model maximum used by the commit")
                        XCTAssertEqual(committed, frame.width * scale, accuracy: 0.000_001,
                            "The displayed width must match the width that will be saved")
                        XCTAssertEqual(frame, snapshot.frame,
                            "The shared edge cannot move when the growing measure is already at its maximum")
                    }
                    let total = try XCTUnwrap(preview.frame(for: firstID)).width
                        + XCTUnwrap(preview.frame(for: secondID)).width
                    XCTAssertEqual(total, firstWidth + secondWidth, accuracy: 0.000_001)
                }
            }
        }
    }
    func testExistingOversizedDisplayDoesNotJumpAtContactOrGrowFurther() throws {
        for scale: CGFloat in [1, 2] {
            for edge in [ActiveMeasureResizeDrag.Edge.left, .right] {
                for growingSelected in [false, true] {
                    let firstID = UUID()
                    let secondID = UUID()
                    let selectedID = edge == .right ? firstID : secondID
                    let oversizedWidth = Measure.maximumManualLayoutWidth + 50
                    let selectedWidth = growingSelected ? oversizedWidth : 180
                    let neighborWidth = growingSelected ? 180 : oversizedWidth
                    let firstWidth = (edge == .right ? selectedWidth : neighborWidth) / scale
                    let secondWidth = (edge == .right ? neighborWidth : selectedWidth) / scale
                    let snapshots = [
                        LeadSheetMeasureResizeMeasureSnapshot(measureID: firstID,
                            frame: CGRect(x: 100, y: 40, width: firstWidth, height: 80)),
                        LeadSheetMeasureResizeMeasureSnapshot(measureID: secondID,
                            frame: CGRect(x: 100 + firstWidth, y: 40, width: secondWidth, height: 80))
                    ]
                    let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
                        selectedMeasureID: selectedID, edge: edge, rowMeasures: snapshots,
                        displayedToManualWidthScale: scale))
                    let outward: CGFloat = edge == .right ? 40 : -40
                    for delta: CGFloat in [0, growingSelected ? outward : -outward] {
                        let preview = transaction.preview(for: delta)
                        for snapshot in snapshots {
                            XCTAssertEqual(preview.frame(for: snapshot.measureID), snapshot.frame,
                                "Existing display geometry above the stored maximum must stay stable at contact")
                        }
                        XCTAssertEqual(try XCTUnwrap(preview.frame(for: firstID)).minX, 100,
                            accuracy: 0.000_001)
                        XCTAssertEqual(try XCTUnwrap(preview.frame(for: secondID)).maxX,
                            100 + firstWidth + secondWidth, accuracy: 0.000_001)
                    }
                }
            }
        }
    }

    func testExistingOversizedTerminalKeepsItsBaselineAtZeroAndOutwardDeltas() throws {
        for scale: CGFloat in [1, 2] {
            for edge in [ActiveMeasureResizeDrag.Edge.left, .right] {
                let id = UUID()
                let frame = CGRect(x: 100, y: 40,
                    width: (Measure.maximumManualLayoutWidth + 50) / scale, height: 80)
                let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
                    selectedMeasureID: id, edge: edge,
                    rowMeasures: [LeadSheetMeasureResizeMeasureSnapshot(measureID: id, frame: frame)],
                    displayedToManualWidthScale: scale))
                for delta: CGFloat in [0, edge == .left ? -40 : 40] {
                    let preview = transaction.preview(for: delta)
                    XCTAssertEqual(preview.frame(for: id), frame,
                        "An existing oversized terminal must not jump when a grip is touched or blocked")
                    XCTAssertEqual(preview.rowFrame, frame)
                }
            }
        }
    }

}
#endif
