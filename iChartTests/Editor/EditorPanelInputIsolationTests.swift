#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Runtime ownership checks, not a claim about physical Pencil palm rejection
/// or iPadOS software-keyboard visibility.
@MainActor
final class EditorPanelInputIsolationTests: XCTestCase {
    func testReviewSuspendsDrawingWithoutClearingInkOrReclaimingTypedFocus() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = try makeHost(style: style)
            defer { host.window.isHidden = true }
            host.canvas.drawing = drawing()
            host.view.canvasViewDrawingDidChange(host.canvas)
            let sourceBytes = host.canvas.drawing.dataRepresentation()

            host.view.isInteractionSuspended = true
            XCTAssertFalse(host.view.point(inside: CGPoint(x: 20, y: 20), with: nil),
                "The panel blocks editor routing immediately, before deferred UIKit availability changes")
            await afterMainQueueUpdate()
            XCTAssertFalse(host.view.isUserInteractionEnabled)
            XCTAssertFalse(host.canvas.isFirstResponder)
            XCTAssertEqual(host.view.interactionMode, .chordEntry)
            XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)

            let field = IChartTypedUITextField(frame: CGRect(x: 20, y: 20, width: 300, height: 44))
            field.inputPolicy = .keyboardOnly
            field.text = "C"
            host.window.rootViewController?.view.addSubview(field)
            field.layoutIfNeeded()
            let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
            XCTAssertEqual(field.inputPolicy, .keyboardOnly)
            XCTAssertNil(field.rightView)
            XCTAssertEqual(field.rightViewMode, .never)
            XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: CGPoint(x: 20, y: 20)), false)
            field.prepareScribble(at: CGPoint(x: 20, y: 20))
            XCTAssertFalse(field.isFirstResponder, "Scribble cannot arm a keyboard-only review field")
            XCTAssertFalse(field.isScribblePrepared)
            XCTAssertEqual(field.text, "C")
            field.requestKeyboard()
            await afterMainQueueUpdate()
            XCTAssertTrue(field.isFirstResponder)
            XCTAssertNil(field.inputView)
            field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
            field.insertText("G7")
            XCTAssertEqual(field.text, "G7")
            field.prepareScribble(at: CGPoint(x: 20, y: 20))
            XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: CGPoint(x: 20, y: 20)), false,
                           "Active chord typing must not reactivate Scribble or chart drawing")
            var chart = host.view.chart
            chart.title = "Review is typing"
            host.view.chart = chart
            host.view.layoutIfNeeded()
            await Task.yield()

            XCTAssertTrue(field.isFirstResponder, "Canvas synchronization must not steal review focus")
            XCTAssertEqual(field.text, "G7")
            XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)
            host.view.isInteractionSuspended = false
            await afterMainQueueUpdate()
            XCTAssertTrue(host.view.isUserInteractionEnabled)
            XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)
        }
    }

    func testPanelSuspensionDoesNotChangeSavedInkOrCommittedChartObjects() async throws {
        let host = try makeHost(style: .rhythmSectionSheet)
        defer { host.window.isHidden = true }
        let originalChart = host.view.chart
        host.canvas.drawing = drawing()
        let sourceBytes = host.canvas.drawing.dataRepresentation()
        host.view.isInteractionSuspended = true
        host.view.inkToolMode = .erase
        host.view.layoutIfNeeded()
        XCTAssertFalse(host.view.point(inside: CGPoint(x: 20, y: 20), with: nil))
        await afterMainQueueUpdate()
        XCTAssertFalse(host.view.isUserInteractionEnabled)
        XCTAssertEqual(host.view.chart, originalChart)
        XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)
        host.view.isInteractionSuspended = false
        await afterMainQueueUpdate()
        XCTAssertTrue(host.view.isUserInteractionEnabled)
        XCTAssertEqual(host.view.chart, originalChart)
        XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)
    }

    func testQueuedInkFocusWaitsForTheEditorUpdateAndRespectsPanelSuspension() async throws {
        let host = try makeHost(style: .simpleChordSheet)
        defer { host.window.isHidden = true }
        XCTAssertFalse(host.canvas.isFirstResponder, "Focus must not reenter the canvas update")

        host.view.isInteractionSuspended = true
        await afterMainQueueUpdate()
        XCTAssertFalse(host.canvas.isFirstResponder, "A review panel cancels the queued focus")

        host.view.isInteractionSuspended = false
        await afterMainQueueUpdate()
        XCTAssertTrue(host.canvas.isFirstResponder, "Dismissing the review restores writing focus")

        host.view.isInteractionSuspended = true
        await afterMainQueueUpdate()
        XCTAssertFalse(host.canvas.isFirstResponder, "An open panel releases established ink focus")

        host.view.isInteractionSuspended = false
        XCTAssertFalse(host.canvas.canBecomeFirstResponder,
            "Re-enabling a suspended canvas must not synchronously admit first-responder promotion during layout")
        XCTAssertFalse(host.canvas.isFirstResponder,
            "Re-enabling a suspended canvas must wait for the deferred turn before promoting focus")
        await afterMainQueueUpdate()
        XCTAssertTrue(host.view.isUserInteractionEnabled)
        XCTAssertTrue(host.canvas.canBecomeFirstResponder)
        XCTAssertTrue(host.canvas.isFirstResponder)
        host.view.interactionMode = .browse
        await afterMainQueueUpdate()
        XCTAssertFalse(host.canvas.isFirstResponder, "Leaving Write & Render releases ink focus")
        XCTAssertTrue(host.canvas.isHidden)
    }

    private func afterMainQueueUpdate() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    func testSuspendedPanelPreventsFocusWhenAnInkToolIsActivated() async throws {
        let host = try makeHost(style: .simpleChordSheet)
        defer { host.window.isHidden = true }
        host.view.isInteractionSuspended = true
        host.view.interactionMode = .freeHand
        host.view.layoutIfNeeded()
        XCTAssertFalse(host.view.point(inside: CGPoint(x: 20, y: 20), with: nil))
        await afterMainQueueUpdate()
        XCTAssertFalse(host.view.isUserInteractionEnabled)
        XCTAssertFalse(host.canvas.isFirstResponder)
        host.view.interactionMode = .chordEntry
        host.view.layoutIfNeeded()
        await afterMainQueueUpdate()
        XCTAssertFalse(host.canvas.isFirstResponder)
        XCTAssertFalse(host.view.isUserInteractionEnabled)
    }

    func testPanelAvailabilityDoesNotResignFocusedCanvasDescendantInsideTheEditorUpdate() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = try makeHost(style: style)
            defer { host.window.isHidden = true }
            host.view.interactionMode = .freeHand
            await afterMainQueueUpdate()
            let field = try focusDescendant(in: host.canvas)
            let sourceBytes = host.canvas.drawing.dataRepresentation()
            var updatingEditor = true
            var resignedInsideEditorUpdate = false
            field.onResign = { resignedInsideEditorUpdate = resignedInsideEditorUpdate || updatingEditor }

            host.view.isInteractionSuspended = true

            XCTAssertFalse(host.view.point(inside: CGPoint(x: 20, y: 20), with: nil),
                "Suspension must block input immediately without mutating responder-affecting UIKit properties")
            XCTAssertTrue(host.view.isUserInteractionEnabled,
                "Disabling a host with a focused descendant must wait until the editor update has returned")
            XCTAssertTrue(host.canvas.isUserInteractionEnabled)
            XCTAssertFalse(resignedInsideEditorUpdate,
                "A PencilKit descendant may own focus even when the canvas itself is not first responder")
            updatingEditor = false
            await afterMainQueueUpdate()

            XCTAssertFalse(host.view.isUserInteractionEnabled)
            XCTAssertFalse(field.isFirstResponder)
            XCTAssertFalse(resignedInsideEditorUpdate)
            XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)
        }
    }

    func testLeavingFreeInkDefersCanvasHidingAndDisablingWithAFocusedDescendant() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = try makeHost(style: style)
            defer { host.window.isHidden = true }
            host.view.interactionMode = .freeHand
            await afterMainQueueUpdate()
            let field = try focusDescendant(in: host.canvas)
            var updatingEditor = true
            var resignedInsideEditorUpdate = false
            field.onResign = { resignedInsideEditorUpdate = resignedInsideEditorUpdate || updatingEditor }

            host.view.interactionMode = .browse

            XCTAssertFalse(host.canvas.isHidden,
                "Hiding the canvas can synchronously resign a descendant and must wait for the deferred turn")
            XCTAssertTrue(host.canvas.isUserInteractionEnabled)
            XCTAssertFalse(host.canvas.point(inside: CGPoint(x: 20, y: 20), with: nil),
                "The desired canvas state must reject new ink while UIKit visibility is deferred")
            XCTAssertFalse(resignedInsideEditorUpdate)
            updatingEditor = false
            await afterMainQueueUpdate()

            XCTAssertTrue(host.canvas.isHidden)
            XCTAssertFalse(host.canvas.isUserInteractionEnabled)
            XCTAssertFalse(field.isFirstResponder)
            XCTAssertFalse(resignedInsideEditorUpdate)
        }
    }

    func testRapidModeAndPanelChangesUseLatestAvailabilityWithoutDiscardingFreeInk() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let host = try makeHost(style: style)
            defer { host.window.isHidden = true }
            host.view.interactionMode = .freeHand
            await afterMainQueueUpdate()
            host.canvas.drawing = drawing()
            host.view.canvasViewDrawingDidChange(host.canvas)
            let sourceBytes = host.canvas.drawing.dataRepresentation()

            for _ in 0..<8 {
                host.view.isInteractionSuspended = true
                host.view.interactionMode = .browse
                host.view.isInteractionSuspended = false
                host.view.interactionMode = .freeHand
            }
            await afterMainQueueUpdate()

            XCTAssertTrue(host.view.isUserInteractionEnabled)
            XCTAssertFalse(host.canvas.isHidden)
            XCTAssertTrue(host.canvas.isUserInteractionEnabled)
            XCTAssertTrue(host.canvas.isFirstResponder,
                "A queued earlier hide or suspension must not override the latest writing state")
            XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)

            host.view.interactionMode = .browse
            host.view.interactionMode = .freeHand
            host.view.isInteractionSuspended = true
            XCTAssertFalse(host.view.point(inside: CGPoint(x: 20, y: 20), with: nil))
            XCTAssertFalse(host.canvas.point(inside: CGPoint(x: 20, y: 20), with: nil))
            await afterMainQueueUpdate()
            XCTAssertFalse(host.view.isUserInteractionEnabled)
            XCTAssertFalse(host.canvas.isFirstResponder)
            XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)

            host.view.isInteractionSuspended = false
            await afterMainQueueUpdate()
            XCTAssertTrue(host.canvas.isFirstResponder)
            XCTAssertEqual(host.canvas.drawing.dataRepresentation(), sourceBytes)
        }
    }

    private final class ResignationObservingTextField: UITextField {
        var onResign: (() -> Void)?

        override func resignFirstResponder() -> Bool {
            onResign?()
            return super.resignFirstResponder()
        }
    }

    private func focusDescendant(in canvas: PKCanvasView) throws -> ResignationObservingTextField {
        let field = ResignationObservingTextField(frame: CGRect(x: 12, y: 12, width: 220, height: 44))
        field.inputView = UIView(frame: .zero)
        canvas.addSubview(field)
        XCTAssertTrue(field.becomeFirstResponder())
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertFalse(canvas.isFirstResponder, "Exercise descendant focus that the old canvas-only check misses")
        return field
    }

    private func makeHost(style: ChartLayoutStyle) throws -> (window: UIWindow, view: LeadSheetCanvasUIKitView, canvas: PKCanvasView) {
        let size = CGSize(width: 900, height: 1_400)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: size))
        window.rootViewController?.view.addSubview(view)
        view.recognizesChordInk = false
        view.chart = Chart.blank(title: "Panel input isolation", measureCount: 8, layoutStyle: style)
        view.interactionMode = .chordEntry
        view.layoutIfNeeded()
        let canvas = try XCTUnwrap(view.subviews.compactMap { $0 as? PKCanvasView }.last)
        return (window, view, canvas)
    }

    private func drawing() -> PKDrawing {
        let points = [CGPoint(x: 24, y: 20), CGPoint(x: 46, y: 34)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                          size: CGSize(width: 2, height: 2), opacity: 1,
                          force: 0.8, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(
            ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 100)))])
    }
}
#endif
