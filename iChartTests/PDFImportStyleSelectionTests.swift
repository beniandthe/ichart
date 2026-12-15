#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Exercises the production selector in an isolated native host. This does not
/// substitute for whole-review body accessibility or physical Pencil testing.
@MainActor
final class PDFImportStyleSelectionTests: XCTestCase {
    func testNativeStyleControlsSwitchBothWaysWithoutChangingImportedContent() async throws {
        let state = StyleSelectionState(draft: fixtureDraft())
        let original = state.draft
        let mounted = try await mount(state: state, width: regularWidth, dynamicTypeSize: .large)
        defer { mounted.close() }

        let simple = try await button(.simpleChordSheet, in: mounted.window, selected: true)
        let rhythm = try await button(.rhythmSectionSheet, in: mounted.window, selected: false)
        assertReachable(simple, style: .simpleChordSheet, in: mounted.window)
        assertReachable(rhythm, style: .rhythmSectionSheet, in: mounted.window)
        XCTAssertEqual(simple.frame(in: mounted.window).minY, rhythm.frame(in: mounted.window).minY,
            accuracy: 1, "Full names should fit beside each other at regular width")
        attach(mounted.window, name: "Regular Simple selected")

        try activate(rhythm)
        _ = try await button(.rhythmSectionSheet, in: mounted.window, selected: true)
        _ = try await button(.simpleChordSheet, in: mounted.window, selected: false)
        XCTAssertEqual(state.draft.layoutStyle, .rhythmSectionSheet)
        assertImportedContent(state.draft, equals: original)
        attach(mounted.window, name: "Regular Rhythm selected")

        try activate(try await button(.simpleChordSheet, in: mounted.window, selected: false))
        _ = try await button(.simpleChordSheet, in: mounted.window, selected: true)
        _ = try await button(.rhythmSectionSheet, in: mounted.window, selected: false)
        XCTAssertEqual(state.draft.layoutStyle, .simpleChordSheet)
        assertImportedContent(state.draft, equals: original)
    }

    func testNarrowLargerTextControlsKeepFullNamesAndReachableFrames() async throws {
        let state = StyleSelectionState(draft: fixtureDraft())
        let original = state.draft
        let mounted = try await mount(state: state, width: 390, dynamicTypeSize: .xxxLarge)
        defer { mounted.close() }
        let simple = try await button(.simpleChordSheet, in: mounted.window, selected: true)
        let rhythm = try await button(.rhythmSectionSheet, in: mounted.window, selected: false)
        assertReachable(simple, style: .simpleChordSheet, in: mounted.window)
        assertReachable(rhythm, style: .rhythmSectionSheet, in: mounted.window)
        XCTAssertLessThanOrEqual(simple.frame(in: mounted.window).maxY,
            rhythm.frame(in: mounted.window).minY + 1,
            "At narrow width and larger text, full style names need the vertical fallback")
        attach(mounted.window, name: "Narrow larger text Simple selected")
        try activate(rhythm)
        let selectedRhythm = try await button(.rhythmSectionSheet, in: mounted.window, selected: true)
        assertReachable(selectedRhythm, style: .rhythmSectionSheet, in: mounted.window)
        XCTAssertEqual(state.draft.layoutStyle, .rhythmSectionSheet)
        assertImportedContent(state.draft, equals: original)
        attach(mounted.window, name: "Narrow larger text Rhythm selected")
    }

    func testDisabledStyleSelectorDoesNotChangeSelectionOrImportedContent() async throws {
        let state = StyleSelectionState(draft: fixtureDraft())
        let original = state.draft
        let mounted = try await mount(state: state, width: regularWidth,
            dynamicTypeSize: .large, isEnabled: false)
        defer { mounted.close() }
        let simple = try await button(.simpleChordSheet, in: mounted.window,
            selected: true, enabled: false)
        let rhythm = try await button(.rhythmSectionSheet, in: mounted.window,
            selected: false, enabled: false)
        assertReachable(simple, style: .simpleChordSheet, in: mounted.window)
        assertReachable(rhythm, style: .rhythmSectionSheet, in: mounted.window)
        // Native accessibility activation must respect the control's disabled
        // state; programmatic UIControl.sendActions would bypass that policy.
        _ = rhythm.element.accessibilityActivate()
        try await Task.sleep(nanoseconds: 100_000_000)
        mounted.window.layoutIfNeeded()
        _ = try await button(.simpleChordSheet, in: mounted.window, selected: true, enabled: false)
        _ = try await button(.rhythmSectionSheet, in: mounted.window, selected: false, enabled: false)
        XCTAssertEqual(state.draft.layoutStyle, original.layoutStyle)
        assertImportedContent(state.draft, equals: original)
        attach(mounted.window, name: "Disabled style choices")
    }

    func testImportDetailsFollowChosenStyleWithoutPromisingPDFNoteTranscription() {
        XCTAssertEqual(fixtureDraft().layoutStyle, .simpleChordSheet,
            "Existing imports should retain the Simple default until a user chooses another style")
        for style in ChartLayoutStyle.v1NewChartOptions {
            let paragraphs = PDFImportedCueReviewPresentation.importDetails(layoutStyle: style,
                hasCues: true, hasRepeatRanges: true)
            XCTAssertTrue(paragraphs.first?.contains(style.displayText) == true)
            XCTAssertTrue(paragraphs.contains { $0.contains("Measures and chords keep their order")
                && $0.contains("row wrapping") })
            XCTAssertTrue(paragraphs.contains { $0.contains("separate from the chord field") })
            XCTAssertTrue(paragraphs.contains { $0.contains("edit repeats with matching start and end signs") })
            let noteExplanation = paragraphs.first { $0.contains("Printed PDF notes and rhythms") }
            if style == .rhythmSectionSheet {
                XCTAssertTrue(noteExplanation?.contains("are not imported") == true)
                XCTAssertTrue(noteExplanation?.contains("staff for your own notes and rhythms") == true)
            } else {
                XCTAssertNil(noteExplanation)
            }
        }
    }

    private func fixtureDraft() -> PDFEditableChartDraft {
        PDFEditableChartDraft(title: "Corrected synthetic title",
            rows: [["Bbmaj7 Bm(maj7)", ""], ["Cadd9/G", "Em7"]],
            staffPageNumbers: [1, 2], pdfPageNumbers: [1, 2], drawnBarlineRows: [0, 1],
            importedCues: [.init(location: .init(rowIndex: 0, measureIndex: 0), text: "4x", atFraction: 0.8),
                .init(location: .init(rowIndex: 1, measureIndex: 0), text: "Bridge")],
            importedRepeatRanges: [.init(start: .init(rowIndex: 0, measureIndex: 0),
                end: .init(rowIndex: 1, measureIndex: 1))],
            importedMeasureEvidence: [.init(location: .init(rowIndex: 0, measureIndex: 0),
                sourceBarIdentifier: "1", originalDescription: "Synthetic description")])
    }

    private func assertImportedContent(_ actual: PDFEditableChartDraft, equals expected: PDFEditableChartDraft,
                                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.title, expected.title, file: file, line: line)
        XCTAssertEqual(actual.rows, expected.rows, file: file, line: line)
        XCTAssertEqual(actual.staffPageNumbers, expected.staffPageNumbers, file: file, line: line)
        XCTAssertEqual(actual.pdfPageNumbers, expected.pdfPageNumbers, file: file, line: line)
        XCTAssertEqual(actual.drawnBarlineRows, expected.drawnBarlineRows, file: file, line: line)
        XCTAssertEqual(actual.importedCues, expected.importedCues, file: file, line: line)
        XCTAssertEqual(actual.importedRepeatRanges, expected.importedRepeatRanges, file: file, line: line)
        XCTAssertEqual(actual.importedMeasureEvidence, expected.importedMeasureEvidence, file: file, line: line)
    }

    private func assertReachable(_ node: NativeAccessibilityLookup.Node, style: ChartLayoutStyle,
                                 in window: UIWindow, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(node.element.accessibilityLabel, style.displayText, file: file, line: line)
        XCTAssertTrue(node.isButton, file: file, line: line)
        let frame = node.frame(in: window)
        XCTAssertGreaterThanOrEqual(frame.width, 44 - 0.5, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.height, 44 - 0.5, file: file, line: line)
        XCTAssertTrue(window.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame),
            "The complete style choice must fit the viewport", file: file, line: line)
    }

    private func button(_ style: ChartLayoutStyle, in window: UIWindow, selected: Bool,
                        enabled: Bool = true) async throws -> NativeAccessibilityLookup.Node {
        let identifier = "pdf.editable-chart.style-\(style.rawValue)"
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if let match = try NativeAccessibilityLookup.nodes(in: window).first(where: {
                $0.identifier == identifier && $0.isButton && $0.isEnabled == enabled
                    && $0.element.accessibilityTraits.contains(.selected) == selected
                    && !$0.frame(in: window).isEmpty
                    && !$0.frame(in: window).intersection(window.bounds).isEmpty
            }) {
                XCTAssertEqual(match.element.accessibilityValue, selected ? "Selected" : "Not selected")
                return match
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Missing \(style.rawValue) selected=\(selected) enabled=\(enabled)")
        XCTFail("Missing rendered style button \(identifier), selected=\(selected), enabled=\(enabled)")
        throw StyleFailure.missingControl
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton {
            button.sendActions(for: .touchUpInside)
        } else {
            XCTAssertTrue(node.element.accessibilityActivate(), "The actual style button must activate")
        }
    }

    private var regularWidth: CGFloat {
        min(820, UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.coordinateSpace.bounds.width ?? 820)
    }

    private func mount(state: StyleSelectionState, width: CGFloat, dynamicTypeSize: DynamicTypeSize,
                       isEnabled: Bool = true) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let view = StyleSelectionHarness(state: state, isEnabled: isEnabled)
            .environment(\.accessibilityEnabled, true)
            .environment(\.dynamicTypeSize, dynamicTypeSize)
            .padding(16)
            .frame(width: width, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        let host = StyleSelectionHostingController(rootView: view)
        let window = UIWindow(windowScene: scene)
        let bounds = scene.coordinateSpace.bounds
        XCTAssertLessThanOrEqual(width, bounds.width)
        window.frame = CGRect(origin: bounds.origin,
            size: CGSize(width: width, height: min(700, bounds.height)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, previousWindow: previous)
        addTeardownBlock { @MainActor in mounted.close() }
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if host.hasAppeared && window.isKeyWindow && host.view.window === window {
                XCTAssertEqual(window.bounds.width, width, accuracy: 0.5)
                XCTAssertEqual(host.view.bounds.width, width, accuracy: 0.5)
                return mounted
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Style host did not appear")
        XCTFail("The direct-root style selector host did not appear in the key window")
        throw StyleFailure.hostDidNotAppear
    }

    private func attach(_ window: UIWindow, name: String) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let screenshot = XCTAttachment(image: image)
        screenshot.name = "PDF import style — \(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let nodes = (try? NativeAccessibilityLookup.nodes(in: window)) ?? []
        let listing = XCTAttachment(string: nodes.filter {
            $0.identifier?.hasPrefix("pdf.editable-chart.style-") == true
        }.map {
            "\($0.identifier ?? "-") | \($0.element.accessibilityLabel ?? "-") | enabled=\($0.isEnabled) selected=\($0.element.accessibilityTraits.contains(.selected)) | \($0.frame(in: window))"
        }.joined(separator: "\n"))
        listing.name = "PDF import style control frames — \(name)"
        listing.lifetime = .keepAlways
        add(listing)
    }

    private enum StyleFailure: Error { case missingControl, hostDidNotAppear }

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
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKeyAndVisible()
        }
    }
}

@MainActor
private final class StyleSelectionState: ObservableObject {
    @Published var draft: PDFEditableChartDraft
    init(draft: PDFEditableChartDraft) { self.draft = draft }
}

private struct StyleSelectionHarness: View {
    @ObservedObject var state: StyleSelectionState
    var isEnabled: Bool

    var body: some View {
        PDFImportChartStyleSelector(selection: Binding(
            get: { state.draft.layoutStyle },
            set: { state.draft.layoutStyle = $0 }), isEnabled: isEnabled)
    }
}

@MainActor
private final class StyleSelectionHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}
#endif
