#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// In-process review-control binding and persistence contract. Native
/// UITextInput insertion is not an onscreen-key event. The separate real-app
/// PDF keyboard CI gate owns OS admission, validation focus and dismissal;
/// neither harness claims physical Apple Pencil Scribble evidence.
@MainActor
final class PDFChordCorrectionInteractionTests: XCTestCase {
    func testMinorMajorCorrectionThroughReviewControlsSavesTwoExactChordsAndReopens() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Registered first so XCTest's LIFO teardown removes the source only
        // after the later async fixture teardown has completed dismissal.
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Compound-quality correction.pdf")
        let original = fixturePDF()
        try original.write(to: source)
        let sourceID = UUID()
        let repository = FileChartRepository(url: root.appendingPathComponent("library-state.json"))
        let store = ChartLibraryStore(charts: [], repository: repository)
        let capture = SaveCapture()
        let review = PDFEditableChartReviewView(url: source, title: "Compound-quality correction",
            sourcePDFLibraryItemID: sourceID, onSave: { chart in
                capture.attempts += 1
                let didSave = await store.saveConvertedPDFChart(chart)
                if didSave { capture.savedChart = chart }
                return didSave
            })
            .environment(\.accessibilityEnabled, true)
        let mounted = try await mount(review)
        let measure = try await node("pdf.editable-chart.select-measure.1", in: mounted.window,
            buttonsOnly: true)
        try activate(measure)
        let input = try await measureField(in: mounted.window)
        XCTAssertEqual(input.text, "Bbmaj7 Bm")
        XCTAssertFalse(input.isFirstResponder,
            "Selecting a measure keeps its field available for the next direct keyboard tap")
        XCTAssertEqual(input.inputPolicy, .keyboardOnly)
        XCTAssertNil(input.rightView, "Chord correction must use the full field without input-mode chrome")
        XCTAssertNil(input.inputModeControls.superview)
        let scribble = try XCTUnwrap(input.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        input.prepareScribble(at: CGPoint(x: 10, y: 10))
        XCTAssertFalse(input.isScribbleEnabled)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble,
            shouldBeginAt: CGPoint(x: 10, y: 10)), false)
        XCTAssertFalse(input.isFirstResponder, "A disallowed Scribble request cannot take focus")
        // Correct this bound native input programmatically. Real keyboard
        // events and first-action focus are asserted in the actual-app gate.
        let selection = try XCTUnwrap(input.textRange(from: input.beginningOfDocument,
            to: input.endOfDocument))
        input.selectedTextRange = selection
        input.insertText("Bbmaj7 Bm(maj7)")
        try await waitUntil { input.text == "Bbmaj7 Bm(maj7)" }
        let currentInput = try await measureField(in: mounted.window)
        XCTAssertTrue(currentInput === input, "Updating the draft must retain the same native field")
        XCTAssertEqual(input.text, "Bbmaj7 Bm(maj7)")

        let done = try await node("pdf.editable-chart.done-editing", in: mounted.window,
            buttonsOnly: true)
        try activate(done)
        try await waitUntil {
            try NativeAccessibilityLookup.nodes(in: mounted.window).allSatisfy {
                $0.identifier != "pdf.editable-chart.measure.1"
            }
        }
        let expectedChordPreview = "Bb△7   B-△7"
        let expectedSourcePage = "PDF page 1"
        let correctedMeasure = try await node("pdf.editable-chart.select-measure.1", in: mounted.window,
            buttonsOnly: true, value: "\(expectedChordPreview). \(expectedSourcePage)")
        let previewComponents = try XCTUnwrap(correctedMeasure.element.accessibilityValue)
            .components(separatedBy: ". ")
        XCTAssertEqual(previewComponents.first, expectedChordPreview,
            "The visible review preview must retain both distinct chord qualities")
        XCTAssertEqual(Array(previewComponents.dropFirst()), [expectedSourcePage],
            "The review measure must separately retain its exact source-page context")
        let save = try await node("pdf.editable-chart.save", in: mounted.window,
            buttonsOnly: true, enabled: true)
        try activate(save)
        try await waitUntil { capture.savedChart != nil }
        XCTAssertEqual(capture.attempts, 1, "The real Save control must perform one chart transaction")
        let saved = try XCTUnwrap(capture.savedChart)
        let expected = try ["Bb△7", "B-△7"].map(ChordSymbolParser.parse)
        assertCorrection(in: saved, sourceID: sourceID, expected: expected)

        let snapshot = try XCTUnwrap(repository.loadSnapshot())
        XCTAssertEqual(snapshot.charts.count, 1)
        XCTAssertEqual(snapshot.selectedChartID, saved.id)
        let reopened = ChartLibraryStore(snapshot: snapshot, repository: repository)
        let binding = try XCTUnwrap(reopened.editorBinding(for: saved.id))
        assertCorrection(in: binding.wrappedValue, sourceID: sourceID, expected: expected)
        XCTAssertEqual(try Data(contentsOf: source), original,
            "Reviewing, correcting and saving a new chart must leave the original PDF unchanged")
    }

    func testKeyboardOnlyFixtureRestoresTheActualFieldsKeyWindowBeforeDirectFocus() async throws {
        let mounted = try await mount(IChartTypedTextField(placeholder: "Chord", text: .constant("C"),
            accessibilityIdentifier: "pdf.correction.fixture-field", inputPolicy: .keyboardOnly))
        let fieldNode = try await node("pdf.correction.fixture-field", in: mounted.window)
        let input = try XCTUnwrap(fieldNode.element as? IChartTypedUITextField)
        let scene = try XCTUnwrap(input.window?.windowScene)
        let competing = UIWindow(windowScene: scene)
        competing.rootViewController = UIViewController()
        competing.makeKeyAndVisible()
        defer {
            competing.endEditing(true)
            competing.isHidden = true
            competing.rootViewController = nil
        }
        XCTAssertTrue(competing.isKeyWindow)
        XCTAssertFalse(mounted.window.isKeyWindow,
            "The control must exercise genuinely displaced fixture key ownership")
        XCTAssertFalse(input.isFirstResponder)
        try await establishKeyboardWindow(for: input, in: mounted)
        XCTAssertFalse(input.isFirstResponder,
            "Establishing fixture window ownership must not start the typing session")
        XCTAssertTrue(input.window === mounted.window)
        XCTAssertTrue(mounted.window.isKeyWindow)
        XCTAssertEqual(input.inputPolicy, .keyboardOnly)
        XCTAssertNil(input.rightView)
        input.requestKeyboard()
        try await waitUntil { input.isFirstResponder }
        XCTAssertNil(input.inputView)
    }

    private func assertCorrection(in chart: Chart, sourceID: UUID, expected: [ChordSymbol],
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(chart.sourcePDFLibraryItemID, sourceID, file: file, line: line)
        XCTAssertEqual(chart.layoutStyle, .simpleChordSheet, file: file, line: line)
        XCTAssertEqual(chart.measures.count, 1, file: file, line: line)
        let events = chart.measures.flatMap(\.chordEvents)
        XCTAssertEqual(events.count, 2, file: file, line: line)
        XCTAssertEqual(events.map(\.symbol), expected, file: file, line: line)
        XCTAssertEqual(events.map(\.rawInput), ["Bbmaj7", "Bm(maj7)"], file: file, line: line)
        XCTAssertEqual(events.map { $0.startPosition.beat }, [1, 3], file: file, line: line)
        XCTAssertEqual(events.last?.symbol.quality, "-△", file: file, line: line)
        XCTAssertEqual(events.last?.symbol.extensions, ["7"], file: file, line: line)
        XCTAssertEqual(events.last?.symbol.alterations, [], file: file, line: line)
    }

    private func fixturePDF() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            for (index, text) in ["Compound-quality correction", "| Bbmaj7 Bm |"].enumerated() {
                NSString(string: text).draw(at: CGPoint(x: 40, y: CGFloat(40 + index * 40)),
                    withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 18, weight: .regular)])
            }
        }
    }

    /// A UIKit lifecycle fixture, not the app's SwiftUI sheet with page sizing.
    /// Keep the 820-point review wide enough to retain the native PDF source pane.
    private func mount<Content: View>(_ view: Content) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let presenter = AppearingPresenterViewController()
        let host = AppearingHostingController(rootView: view)
        host.modalPresentationStyle = .fullScreen
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 820, height: 1180)
        window.rootViewController = presenter
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, presenter: presenter, host: host,
            previousWindow: previous)
        addTeardownBlock { @MainActor in await mounted.close() }
        try await waitUntil {
            window.layoutIfNeeded()
            return presenter.hasAppeared && window.isKeyWindow
                && presenter.view.window === window && presenter.transitionCoordinator == nil
        }

        let presented = XCTestExpectation(description: "UIKit review presentation completed")
        presenter.present(host, animated: false) { presented.fulfill() }
        let presentationResult = await XCTWaiter.fulfillment(of: [presented], timeout: 4)
        guard presentationResult == .completed else {
            XCTFail("The fixture must complete its one UIKit presentation before interaction")
            throw InteractionFailure.fixturePresentationNotCompleted
        }
        try await waitUntil {
            window.layoutIfNeeded()
            return host.hasAppeared && window.isKeyWindow && host.view.window === window
                && presenter.presentedViewController === host
                && !host.isBeingPresented && !host.isBeingDismissed
                && host.transitionCoordinator == nil
        }
        XCTAssertEqual(window.bounds.width, 820, accuracy: 0.5)
        XCTAssertEqual(host.view.bounds.width, 820, accuracy: 0.5,
            "Do not remove the original wide-review/native-PDF-pane configuration")
        return mounted
    }

    private func establishKeyboardWindow(for input: IChartTypedUITextField,
                                         in mounted: Mounted) async throws {
        let editingWindow = try XCTUnwrap(input.window,
            "The current correction field must be attached before keyboard focus")
        var ready = false
        for _ in 0..<60 {
            editingWindow.layoutIfNeeded()
            let controller = editingWindow.rootViewController?.presentedViewController
                ?? editingWindow.rootViewController
            if input.window === editingWindow, !editingWindow.isHidden,
               editingWindow.windowScene?.activationState == .foregroundActive,
               controller?.viewIfLoaded?.window === editingWindow,
               controller?.isBeingPresented != true, controller?.isBeingDismissed != true,
               controller?.transitionCoordinator == nil {
                ready = true
                break
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard ready else {
            attachKeyboardDiagnostics(input, mounted: mounted, stage: "Window not ready")
            XCTFail("The actual correction field window must finish presentation before Keyboard")
            throw InteractionFailure.keyboardWindowNotReady
        }
        attachKeyboardDiagnostics(input, mounted: mounted, stage: "Before key ownership")
        editingWindow.makeKey()
        attachKeyboardDiagnostics(input, mounted: mounted, stage: "After key ownership")
        guard input.window === editingWindow, editingWindow.isKeyWindow else {
            XCTFail("The actual correction field window must own key status before Keyboard")
            throw InteractionFailure.keyboardWindowNotReady
        }
    }

    private func attachKeyboardDiagnostics(_ input: IChartTypedUITextField,
                                           mounted: Mounted, stage: String) {
        let window = input.window
        let controller = window?.rootViewController?.presentedViewController
            ?? window?.rootViewController
        let details = "stage=\(stage); fieldWindowIsMounted=\(window === mounted.window); "
            + "key=\(window?.isKeyWindow == true); hidden=\(window?.isHidden == true); "
            + "scene=\(String(describing: window?.windowScene?.activationState)); "
            + "attached=\(window != nil && controller?.viewIfLoaded?.window === window); "
            + "rootAttached=\(window != nil && window?.rootViewController?.viewIfLoaded?.window === window); "
            + "appearing=\(controller?.isBeingPresented == true); "
            + "dismissing=\(controller?.isBeingDismissed == true); "
            + "transitioning=\(controller?.transitionCoordinator != nil); "
            + "enabled=\(input.isEnabled); interactive=\(input.isUserInteractionEnabled); "
            + "canBecomeFirstResponder=\(input.canBecomeFirstResponder); firstResponder=\(input.isFirstResponder)"
        let attachment = XCTAttachment(string: details)
        attachment.name = "PDF correction keyboard window — \(stage)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func measureField(in window: UIWindow) async throws -> IChartTypedUITextField {
        let field = try await node("pdf.editable-chart.measure.1", in: window)
        return try XCTUnwrap(field.element as? IChartTypedUITextField)
    }

    private func node(_ identifier: String, in window: UIWindow, buttonsOnly: Bool = false,
                      enabled: Bool? = nil, value: String? = nil) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if let match = try NativeAccessibilityLookup.nodes(in: window).first(where: { node in
                node.identifier == identifier && (!buttonsOnly || node.isButton)
                    && (enabled == nil || node.isEnabled == enabled)
                    && (value == nil || node.element.accessibilityValue == value)
                    && !node.frame(in: window).isEmpty
                    && !node.frame(in: window).intersection(window.bounds).isEmpty
            }) {
                return match
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attachDiagnostics(window, missing: identifier)
        XCTFail("Missing rendered review control \(identifier), enabled=\(String(describing: enabled)), value=\(String(describing: value))")
        throw InteractionFailure.missingControl(identifier)
    }

    private func activate(_ node: NativeAccessibilityLookup.Node,
                          file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertTrue(node.isButton, file: file, line: line)
        XCTAssertTrue(node.isEnabled, file: file, line: line)
        if let button = node.element as? UIButton {
            button.sendActions(for: .touchUpInside)
        } else {
            XCTAssertTrue(node.element.accessibilityActivate(), file: file, line: line)
        }
    }

    private func waitUntil(_ condition: () throws -> Bool,
                           file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<80 {
            if try condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let satisfied = try condition()
        XCTAssertTrue(satisfied, file: file, line: line)
        if !satisfied { throw InteractionFailure.conditionNotMet }
    }

    private func attachDiagnostics(_ window: UIWindow, missing: String) {
        let nodes = (try? NativeAccessibilityLookup.nodes(in: window)) ?? []
        let listing = XCTAttachment(string: nodes.map {
            "\($0.identifier ?? "-") | \($0.element.accessibilityLabel ?? "-") | value=\($0.element.accessibilityValue ?? "-") | button=\($0.isButton) enabled=\($0.isEnabled) | \($0.frame(in: window))"
        }.joined(separator: "\n"))
        listing.name = "PDF correction missing \(missing)"
        listing.lifetime = .keepAlways
        add(listing)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let screenshot = XCTAttachment(image: image)
        screenshot.name = "PDF correction review \(missing)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private enum InteractionFailure: Error {
        case missingControl(String), keyboardWindowNotReady, conditionNotMet, fixturePresentationNotCompleted
    }

    @MainActor
    private final class SaveCapture {
        var attempts = 0
        var savedChart: Chart?
    }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let presenter: UIViewController
        let host: UIViewController
        let previousWindow: UIWindow?
        private var isClosed = false

        init(window: UIWindow, presenter: UIViewController, host: UIViewController,
             previousWindow: UIWindow?) {
            self.window = window
            self.presenter = presenter
            self.host = host
            self.previousWindow = previousWindow
        }

        func close() async {
            guard !isClosed else { return }
            isClosed = true
            window.endEditing(true)
            if presenter.presentedViewController != nil {
                let dismissed = XCTestExpectation(description: "UIKit fixture dismissal completed")
                presenter.dismiss(animated: false) { dismissed.fulfill() }
                let dismissalResult = await XCTWaiter.fulfillment(of: [dismissed], timeout: 4)
                XCTAssertEqual(dismissalResult, .completed,
                    "Async teardown must await dismissal before discarding its window")
            }
            XCTAssertNil(presenter.presentedViewController)
            XCTAssertNil(host.viewIfLoaded?.window,
                "The presented review must detach before its source file is removed")
            window.isHidden = true
            window.rootViewController = nil
            if let previousWindow, !previousWindow.isHidden,
               previousWindow.rootViewController != nil {
                previousWindow.makeKey()
            }
        }
    }
}

@MainActor
private final class AppearingPresenterViewController: UIViewController {
    private(set) var hasAppeared = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}

@MainActor
private final class AppearingHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}
#endif
