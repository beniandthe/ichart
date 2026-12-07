#if canImport(UIKit)
import UIKit
import XCTest
@testable import iChart

final class MeasureResizeBoundsTests: XCTestCase {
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
