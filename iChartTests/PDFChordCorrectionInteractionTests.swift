#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Uses the shipping review controls and native UITextInput insertion. This is
/// not an onscreen-key event test or evidence of physical Apple Pencil Scribble.
@MainActor
final class PDFChordCorrectionInteractionTests: XCTestCase {
    func testMinorMajorCorrectionThroughReviewControlsSavesTwoExactChordsAndReopens() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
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
        defer { mounted.close() }

        let measure = try await node("pdf.editable-chart.select-measure.1", in: mounted.window,
            buttonsOnly: true)
        try activate(measure)
        let input = try await measureField(in: mounted.window)
        XCTAssertEqual(input.text, "Bbmaj7 Bm")
        XCTAssertFalse(input.isFirstResponder,
            "Selecting a measure leaves the explicit input-mode choice available")
        XCTAssertTrue(input.keyboardModeButton.isEnabled)
        try await establishKeyboardWindow(for: input, in: mounted)
        XCTAssertFalse(input.isFirstResponder,
            "Establishing fixture window ownership must not start the typing session")
        input.keyboardModeButton.sendActions(for: .touchUpInside)
        do {
            try await waitUntil { input.isFirstResponder }
        } catch {
            attachKeyboardDiagnostics(input, mounted: mounted, stage: "Keyboard focus failed")
            throw error
        }
        XCTAssertNil(input.inputView, "Keyboard mode must use the ordinary native input route")

        let selection = try XCTUnwrap(input.textRange(from: input.beginningOfDocument,
            to: input.endOfDocument))
        input.selectedTextRange = selection
        input.insertText("Bbmaj7 Bm(maj7)")
        try await waitUntil { input.text == "Bbmaj7 Bm(maj7)" }
        let currentInput = try await measureField(in: mounted.window)
        XCTAssertTrue(currentInput === input, "Updating the draft must retain the active native field")
        XCTAssertTrue(input.isFirstResponder, "Validation must not end the typing session")
        XCTAssertEqual(input.text, "Bbmaj7 Bm(maj7)")

        let done = try await node("pdf.editable-chart.done-editing", in: mounted.window,
            buttonsOnly: true)
        try activate(done)
        try await waitUntil { !input.isFirstResponder }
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

    func testKeyboardFixtureRestoresTheActualFieldsKeyWindowBeforeOneKeyboardAction() async throws {
        let mounted = try await mount(IChartTypedTextField(placeholder: "Chord", text: .constant("C"),
            accessibilityIdentifier: "pdf.correction.fixture-field"))
        defer { mounted.close() }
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
        input.keyboardModeButton.sendActions(for: .touchUpInside)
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

    private func mount<Content: View>(_ view: Content) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let host = AppearingHostingController(rootView: view)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, previousWindow: previous)
        addTeardownBlock { @MainActor in mounted.close() }
        try await waitUntil {
            window.layoutIfNeeded()
            return host.hasAppeared && window.isKeyWindow && host.view.window === window
        }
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
               editingWindow.rootViewController?.viewIfLoaded?.window === editingWindow,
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
            + "attached=\(window != nil && window?.rootViewController?.viewIfLoaded?.window === window); "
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
        case missingControl(String), keyboardWindowNotReady, conditionNotMet
    }

    @MainActor
    private final class SaveCapture {
        var attempts = 0
        var savedChart: Chart?
    }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let previousWindow: UIWindow?
        private var isClosed = false

        init(window: UIWindow, previousWindow: UIWindow?) {
            self.window = window
            self.previousWindow = previousWindow
        }

        func close() {
            guard !isClosed else { return }
            isClosed = true
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKeyAndVisible()
        }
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
