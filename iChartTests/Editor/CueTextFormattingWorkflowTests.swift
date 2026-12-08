#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Normal Select → cue Edit → Apply/Cancel with the resident native input.
/// Hosted routing and input-mode checks are distinct from physical Scribble.
@MainActor
final class CueTextFormattingWorkflowTests: XCTestCase {
    func testFormattedMultilineCueAppliesAndReopensInBothStyles() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let mounted = try await mount(style: style, width: 900)
            let original = mounted.binding.wrappedValue
            let originalCue = try XCTUnwrap(original.cueTexts.first)
            let field = try await openCueEditor(mounted)
            field.requestKeyboard()
            try await wait(mounted.window) { field.isFirstResponder }
            field.selectedRange = NSRange(location: 0, length: field.text.utf16.count)
            field.insertText("Horns\nenter softly")
            try await wait(mounted.window) { field.text == "Horns\nenter softly" }
            field.selectedRange = NSRange(location: 5, length: 0)
            let caret = field.selectedRange

            for identifier in ["editor-cue-format-bold", "editor-cue-format-italic",
                               "editor-cue-format-align-center"] {
                try activate(try await node(identifier, in: mounted.window))
                try await settle(mounted.window)
                let currentField = try await cueField(in: mounted)
                XCTAssertTrue(currentField === field,
                    "Formatting must update the current input rather than recreating it")
                XCTAssertEqual(field.text, "Horns\nenter softly")
                XCTAssertEqual(field.selectedRange, caret)
                XCTAssertTrue(field.isFirstResponder)
                XCTAssertEqual(mounted.binding.wrappedValue, original,
                    "Appearance controls edit the draft until Apply")
            }
            XCTAssertEqual(field.keyboardModeButton.title(for: .normal), "Keyboard")
            XCTAssertEqual(field.scribbleModeButton.title(for: .normal), "Scribble")
            XCTAssertNil(field.keyboardModeButton.image(for: .normal))
            XCTAssertNil(field.scribbleModeButton.image(for: .normal))
            assertRemovedPanelControls(in: mounted.window)
            let apply = try await button(label: "Apply", in: mounted.window)
            assertVisible(apply, in: mounted.window)
            try activate(apply)
            try await wait(mounted.window) {
                mounted.binding.wrappedValue.cueText(id: originalCue.id)?.text == "Horns\nenter softly"
                    && !self.hasInput(in: mounted)
            }
            let changed = try XCTUnwrap(mounted.binding.wrappedValue.cueText(id: originalCue.id))
            XCTAssertEqual(changed.formatting, CueTextFormatting(isBold: true, isItalic: true, alignment: .center))
            XCTAssertEqual(changed.scale, originalCue.scale, accuracy: 0.0001,
                "Formatting keeps the size controlled by the attached canvas handles")
            XCTAssertEqual(changed.anchorMeasureID, originalCue.anchorMeasureID)
            XCTAssertEqual(changed.position, originalCue.position)
            XCTAssertEqual(changed.emphasis, originalCue.emphasis)
            XCTAssertEqual(changed.beatFraction, originalCue.beatFraction)
            XCTAssertEqual(changed.horizontalPlacement, originalCue.horizontalPlacement)
            XCTAssertEqual(changed.verticalOffset, originalCue.verticalOffset)
            XCTAssertEqual(changed.manualVerticalOffset, originalCue.manualVerticalOffset)
            XCTAssertEqual(mounted.binding.wrappedValue.systems, original.systems)
            try await wait(mounted.window) {
                (try? mounted.repository.loadSnapshot()?.charts.first?.cueText(id: originalCue.id)) == changed
            }
            let reopened = try XCTUnwrap(mounted.repository.loadSnapshot()?.charts.first)
            XCTAssertEqual(reopened.cueText(id: originalCue.id), changed)
            XCTAssertEqual(reopened.systems, original.systems)
            await mounted.close()
        }
    }

    func testFormattingPreservesNativeScribbleModeAndCancelDiscardsTheWholeDraft() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let mounted = try await mount(style: style, width: 420)
            let original = mounted.binding.wrappedValue
            let field = try await openCueEditor(mounted)
            field.requestKeyboard()
            try await wait(mounted.window) { field.isFirstResponder }
            field.selectedRange = NSRange(location: field.text.utf16.count, length: 0)
            field.insertText("\nDraft only")
            field.selectedRange = NSRange(location: 4, length: 0)
            let caret = field.selectedRange
            field.scribbleModeButton.sendActions(for: .touchUpInside)
            try await wait(mounted.window) { field.isScribbleEnabled }
            let draft = field.text
            for identifier in ["editor-cue-format-bold", "editor-cue-format-align-right"] {
                let control = try await node(identifier, in: mounted.window)
                assertVisible(control, in: mounted.window)
                try activate(control)
                try await settle(mounted.window)
                let currentField = try await cueField(in: mounted)
                XCTAssertTrue(currentField === field)
                XCTAssertEqual(field.text, draft)
                XCTAssertEqual(field.selectedRange, caret)
                XCTAssertTrue(field.isScribbleEnabled)
                XCTAssertNotNil(field.inputView, "Formatting cannot reopen the software keyboard in Scribble mode")
                XCTAssertTrue(field.isFirstResponder)
            }
            field.keyboardModeButton.sendActions(for: .touchUpInside)
            try await wait(mounted.window) { !field.isScribbleEnabled && field.isFirstResponder }
            let keyboardField = try await cueField(in: mounted)
            XCTAssertTrue(keyboardField === field)
            XCTAssertEqual(field.text, draft)
            XCTAssertEqual(field.selectedRange, caret)
            XCTAssertNil(field.inputView)
            try activate(try await button(label: "Cancel", in: mounted.window))
            try await wait(mounted.window) { !self.hasInput(in: mounted) }
            XCTAssertEqual(mounted.binding.wrappedValue, original)
            let reopenedField = try await openCueEditor(mounted)
            XCTAssertEqual(reopenedField.text, original.cueTexts[0].text)
            let bold = try await node("editor-cue-format-bold", in: mounted.window)
            XCTAssertFalse(bold.element.accessibilityTraits.contains(.selected))
            try activate(try await button(label: "Cancel", in: mounted.window))
            try await wait(mounted.window) { !self.hasInput(in: mounted) }
            XCTAssertEqual(mounted.binding.wrappedValue, original)
            await mounted.close()
        }
    }

    private func openCueEditor(_ mounted: Mounted) async throws -> IChartTypedUITextView {
        let cueID = mounted.cueID
        let canvas = mounted.canvas
        let page = LeadSheetPageLayoutEngine.pageLayout(for: mounted.binding.wrappedValue, pageSize: canvas.bounds.size)
        let system = try XCTUnwrap(page.systems.first { $0.measures.flatMap(\.cueTextLayouts).contains { $0.id == cueID } })
        let cue = try XCTUnwrap(system.measures.flatMap(\.cueTextLayouts).first { $0.id == cueID })
        canvas.handleRenderedEditTapGesture(CueFormattingTap(point: CGPoint(x: cue.frame.midX, y: cue.frame.midY), view: canvas))
        try await wait(mounted.window) { canvas.selectedCueTextID == cueID }
        let edit = LeadSheetCueTextEditOverlayGeometry.controlFrames(for: cue, within: page.paperFrame(for: system)).edit
        canvas.handleRenderedEditTapGesture(CueFormattingTap(point: CGPoint(x: edit.midX, y: edit.midY), view: canvas))
        return try await cueField(in: mounted)
    }

    private func mount(style: ChartLayoutStyle, width: CGFloat) async throws -> Mounted {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var chart = Chart.blank(title: "Disposable cue formatting", measureCount: 3, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        let cueID = try XCTUnwrap(chart.addCueText("Original cue", anchorMeasureID: chart.measures[0].id,
            position: .below, emphasis: .strong, atFraction: 0.25))
        let repository = FileChartRepository(url: directory.appendingPathComponent("library-state.json"))
        let store = ChartLibraryStore(charts: [chart], selectedChartID: chart.id, repository: repository)
        try repository.saveSnapshot(store.snapshot)
        let binding = try XCTUnwrap(store.editorBinding(for: chart.id))
        let root = NavigationStack {
            EditorView(chart: binding,
                chordInkUserCorrectionMemoryStore: .init(url: directory.appendingPathComponent("corrections.json")),
                recognizesChordInk: false)
        }
        .environmentObject(store)
        .environmentObject(IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("PDF Library")))
        .environment(\.accessibilityEnabled, true)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previousKey = scene.windows.first(where: \.isKeyWindow)
        let host = CueFormattingHostingController(rootView: root.frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        try await wait(window) {
            if !window.isKeyWindow { window.makeKeyAndVisible() }
            return host.hasAppeared && window.isKeyWindow
        }
        let canvas = try XCTUnwrap(descendants(host.view).compactMap { $0 as? LeadSheetCanvasUIKitView }.first)
        let mounted = Mounted(window: window, host: host, previousKey: previousKey,
            canvas: canvas, binding: binding, cueID: cueID, repository: repository)
        addTeardownBlock { @MainActor in
            await mounted.close()
            try? FileManager.default.removeItem(at: directory)
        }
        return mounted
    }

    private func cueField(in mounted: Mounted) async throws -> IChartTypedUITextView {
        for _ in 0..<60 {
            mounted.window.layoutIfNeeded()
            if let field = descendants(mounted.host.view).compactMap({ $0 as? IChartTypedUITextView }).first(where: {
                $0.accessibilityIdentifier == "editor-cue-text-entry"
            }) { return field }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(mounted.window, name: "Missing native cue input")
        throw WorkflowFailure.missingControl("editor-cue-text-entry")
    }

    private func hasInput(in mounted: Mounted) -> Bool {
        descendants(mounted.host.view).contains { ($0 as? IChartTypedUITextView)?.accessibilityIdentifier == "editor-cue-text-entry" }
    }

    private func element(_ identifier: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if let found = try NativeAccessibilityLookup.nodes(in: window).first(where: { $0.identifier == identifier }) {
                return found
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Missing cue control \(identifier)")
        throw WorkflowFailure.missingControl(identifier)
    }

    private func node(_ identifier: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        let found = try await element(identifier, in: window)
        XCTAssertTrue(found.isButton)
        return found
    }

    private func assertRemovedPanelControls(in window: UIWindow,
        file: StaticString = #filePath, line: UInt = #line) {
        let identifiers = Set((try? NativeAccessibilityLookup.nodes(in: window))?.compactMap(\.identifier) ?? [])
        for identifier in ["editor-cue-format-preview", "editor-cue-format-size-smaller",
                           "editor-cue-format-size-larger", "editor-cue-format-size-value"] {
            XCTAssertFalse(identifiers.contains(identifier),
                "The panel must not duplicate attached sizing or the chart preview", file: file, line: line)
        }
    }

    private func button(label: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            if let found = try NativeAccessibilityLookup.matching(label, in: window, buttonsOnly: true).first { return found }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw WorkflowFailure.missingControl(label)
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
    }

    private func settle(_ window: UIWindow) async throws {
        for _ in 0..<3 {
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 25_000_000)
        }
    }

    private func wait(_ window: UIWindow, until condition: () -> Bool) async throws {
        for _ in 0..<80 {
            window.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Cue formatting workflow did not settle")
        XCTFail("Cue formatting workflow did not settle")
        throw WorkflowFailure.didNotSettle
    }

    private func assertVisible(_ node: NativeAccessibilityLookup.Node, in window: UIWindow,
                               file: StaticString = #filePath, line: UInt = #line) {
        let frame = node.frame(in: window)
        XCTAssertFalse(frame.isEmpty, file: file, line: line)
        XCTAssertTrue(window.bounds.insetBy(dx: -1, dy: -1).contains(frame), file: file, line: line)
    }

    private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }

    private func attach(_ window: UIWindow, name: String) {
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let host: UIViewController
        let previousKey: UIWindow?
        let canvas: LeadSheetCanvasUIKitView
        let binding: Binding<Chart>
        let cueID: UUID
        let repository: FileChartRepository
        private var isClosed = false
        init(window: UIWindow, host: UIViewController, previousKey: UIWindow?, canvas: LeadSheetCanvasUIKitView,
             binding: Binding<Chart>, cueID: UUID, repository: FileChartRepository) {
            self.window = window; self.host = host; self.previousKey = previousKey; self.canvas = canvas
            self.binding = binding; self.cueID = cueID; self.repository = repository
        }
        func close() async {
            guard !isClosed else { return }
            isClosed = true
            window.endEditing(true)
            if host.presentedViewController != nil {
                await withCheckedContinuation { continuation in host.dismiss(animated: false) { continuation.resume() } }
            }
            await Task.yield()
            window.isHidden = true
            window.rootViewController = nil
            previousKey?.makeKeyAndVisible()
        }
    }
    private enum WorkflowFailure: Error { case missingControl(String), didNotSettle }
}

@MainActor
private final class CueFormattingHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); hasAppeared = true }
}

@MainActor
private final class CueFormattingTap: UITapGestureRecognizer {
    let point: CGPoint
    let coordinateView: UIView
    init(point: CGPoint, view: UIView) { self.point = point; coordinateView = view; super.init(target: nil, action: nil) }
    override var state: UIGestureRecognizer.State { get { .ended } set {} }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}
#endif
