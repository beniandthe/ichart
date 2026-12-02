#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Real panel geometry and native controls, independent of physical Pencil input.
@MainActor
final class CueTextEntryPanelPresentationTests: XCTestCase {
    func testWordControlsRemainReachableAtNarrowAndLargestTextInBothStyles() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for (typeSize, scheme) in [(DynamicTypeSize.large, ColorScheme.light), (.accessibility5, .dark)] {
                let fixture = PanelFixture(style: style)
                let mounted = try await mount(fixture, typeSize: typeSize, scheme: scheme)
                defer { mounted.close() }
                let field = try XCTUnwrap(descendants(mounted.host.view).compactMap { $0 as? IChartTypedUITextView }
                    .first { $0.accessibilityIdentifier == "editor-cue-text-entry" })
                let inputFrame = field.convert(field.bounds, to: mounted.window)
                XCTAssertGreaterThanOrEqual(inputFrame.height, 44)
                XCTAssertFalse(field.isFirstResponder)
                XCTAssertEqual(field.keyboardModeButton.title(for: .normal), "Keyboard")
                XCTAssertEqual(field.scribbleModeButton.title(for: .normal), "Scribble")
                XCTAssertNil(field.keyboardModeButton.image(for: .normal))
                XCTAssertNil(field.scribbleModeButton.image(for: .normal))

                let labels = ["editor-cue-format-bold": "Bold", "editor-cue-format-italic": "Italic",
                    "editor-cue-format-align-left": "Left", "editor-cue-format-align-center": "Center",
                    "editor-cue-format-align-right": "Right", "editor-cue-text-commit": "Add"]
                let nodes = try NativeAccessibilityLookup.nodes(in: mounted.window)
                var frames: [CGRect] = []
                for (identifier, label) in labels {
                    let node = try XCTUnwrap(nodes.first { $0.identifier == identifier }, identifier)
                    XCTAssertTrue(node.isButton)
                    XCTAssertEqual(node.element.accessibilityLabel, label)
                    let frame = node.frame(in: mounted.window)
                    XCTAssertGreaterThanOrEqual(frame.width, 43)
                    XCTAssertGreaterThanOrEqual(frame.height, 43)
                    XCTAssertTrue(mounted.contentFrame.insetBy(dx: -1, dy: -1).contains(frame),
                        "The written \(label) control must fit the actual narrow content column: \(frame)")
                    XCTAssertFalse(frame.intersects(inputFrame), "Controls cannot cover handwriting input")
                    for previous in frames {
                        XCTAssertFalse(previous.insetBy(dx: 1, dy: 1).intersects(frame.insetBy(dx: 1, dy: 1)))
                    }
                    frames.append(frame)
                    if let button = node.element as? UIButton {
                        XCTAssertEqual(button.configuration?.title, label)
                        XCTAssertNil(button.configuration?.image)
                    }
                }
                let cancel = try XCTUnwrap(nodes.first { $0.isButton && $0.element.accessibilityLabel == "Cancel" })
                let cancelButton = try XCTUnwrap(cancel.element as? UIButton)
                XCTAssertEqual(cancelButton.configuration?.title, "Cancel")
                XCTAssertNil(cancelButton.configuration?.image)
                XCTAssertTrue(mounted.contentFrame.contains(cancel.frame(in: mounted.window)))
                XCTAssertFalse(nodes.contains { $0.identifier == "editor-cue-format-preview" })
                XCTAssertFalse(nodes.contains { $0.identifier?.hasPrefix("editor-cue-format-size-") == true })

                let inputIdentity = ObjectIdentifier(field)
                let originalFrame = inputFrame
                for identifier in ["editor-cue-format-bold", "editor-cue-format-align-center"] {
                    let node = try XCTUnwrap(try NativeAccessibilityLookup.nodes(in: mounted.window)
                        .first { $0.identifier == identifier })
                    XCTAssertTrue(node.element.accessibilityActivate())
                    try await settle(mounted.window)
                    let currentField = try XCTUnwrap(descendants(mounted.host.view).compactMap { $0 as? IChartTypedUITextView }
                        .first { $0.accessibilityIdentifier == "editor-cue-text-entry" })
                    XCTAssertEqual(ObjectIdentifier(currentField), inputIdentity)
                    XCTAssertTrue(currentField.window === mounted.window)
                    XCTAssertFalse(currentField.isFirstResponder)
                    let frame = currentField.convert(currentField.bounds, to: mounted.window)
                    XCTAssertEqual(frame.minY, originalFrame.minY, accuracy: 1)
                    XCTAssertEqual(frame.width, originalFrame.width, accuracy: 1)
                    XCTAssertEqual(frame.height, originalFrame.height, accuracy: 1)
                    XCTAssertEqual(fixture.scale, 1.25)
                    XCTAssertEqual(fixture.commitCount, 0)
                    XCTAssertEqual(fixture.cancelCount, 0)
                }
                let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: mounted.window.bounds).image { _ in
                    mounted.window.drawHierarchy(in: mounted.window.bounds, afterScreenUpdates: true)
                })
                attachment.name = "Word-only text panel \(style.rawValue) \(typeSize) \(scheme)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    func testAddStaysDisabledForBlankTextAndUsesExistingCallbackOnce() async throws {
        let fixture = PanelFixture(style: .simpleChordSheet)
        fixture.text = " \n "
        let mounted = try await mount(fixture, typeSize: .large, scheme: .light)
        defer { mounted.close() }
        let field = try XCTUnwrap(descendants(mounted.host.view).compactMap { $0 as? IChartTypedUITextView }
            .first { $0.accessibilityIdentifier == "editor-cue-text-entry" })
        XCTAssertEqual(field.text, fixture.text, "The mounted native field must contain the actual whitespace draft")
        XCTAssertTrue(field.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        // A disabled representable can vend a SwiftUI wrapper with the same
        // identifier. Inspect the native control that actually dispatches Add.
        let commit = try nativeAddButton(in: mounted)
        XCTAssertFalse(commit.isEnabled)
        XCTAssertFalse(commit.accessibilityActivate(), "Blank Add cannot dispatch through accessibility")
        commit.sendActions(for: .touchUpInside)
        XCTAssertEqual(fixture.commitCount, 0, "Blank Add cannot dispatch its existing action")
        fixture.text = "New cue"
        try await settle(mounted.window)
        XCTAssertEqual(field.text, "New cue")
        XCTAssertTrue(try nativeAddButton(in: mounted) === commit,
            "Admitting text must enable the resident native Add control")
        XCTAssertTrue(commit.isEnabled)
        commit.sendActions(for: .touchUpInside)
        XCTAssertEqual(fixture.commitCount, 1)
        XCTAssertEqual(fixture.cancelCount, 0)
        XCTAssertEqual(fixture.scale, 1.25)
    }

    private func nativeAddButton(in mounted: Mounted) throws -> PencilOnlyUIButton {
        let buttons = descendants(mounted.host.view).compactMap { $0 as? PencilOnlyUIButton }
            .filter { $0.accessibilityLabel == "Add" && $0.configuration?.title == "Add" }
        XCTAssertEqual(buttons.count, 1, "The isolated panel must have exactly one native Add action")
        return try XCTUnwrap(buttons.first)
    }

    private func mount(_ fixture: PanelFixture, typeSize: DynamicTypeSize, scheme: ColorScheme) async throws -> Mounted {
        var activeScene: UIWindowScene?
        for _ in 0..<60 {
            activeScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            if activeScene != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let scene = try XCTUnwrap(activeScene)
        let previousKey = scene.windows.first(where: \.isKeyWindow)
        let root = PanelContent(fixture: fixture)
            .dynamicTypeSize(typeSize)
            .environment(\.colorScheme, scheme)
            .frame(width: 360)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        for _ in 0..<60 {
            if !window.isKeyWindow { window.makeKeyAndVisible() }
            window.layoutIfNeeded()
            if descendants(host.view).contains(where: { $0 is IChartTypedUITextView }) { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        try await settle(window)
        return Mounted(window: window, host: host, previousKey: previousKey,
            contentFrame: CGRect(x: 0, y: 0, width: 360, height: window.bounds.height))
    }

    private func settle(_ window: UIWindow) async throws {
        for _ in 0..<8 {
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 30_000_000)
        }
    }

    private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let host: UIViewController
        let previousKey: UIWindow?
        let contentFrame: CGRect
        init(window: UIWindow, host: UIViewController, previousKey: UIWindow?, contentFrame: CGRect) {
            self.window = window; self.host = host; self.previousKey = previousKey; self.contentFrame = contentFrame
        }
        func close() {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previousKey?.makeKeyAndVisible()
        }
    }

    private final class PanelFixture: ObservableObject {
        @Published var text = "Strings\nenter softly"
        @Published var scale = 1.25
        @Published var formatting: CueTextFormatting? = nil
        let chart: Chart
        var commitCount = 0
        var cancelCount = 0
        init(style: ChartLayoutStyle) {
            chart = Chart.blank(title: "Disposable text panel", measureCount: 3, layoutStyle: style)
        }
    }

    private struct PanelContent: View {
        @ObservedObject var fixture: PanelFixture
        var body: some View {
            CueTextEntryPanelView(text: $fixture.text, scale: $fixture.scale, formatting: $fixture.formatting,
                chart: fixture.chart, position: .below, emphasis: .normal, actionTitle: "Add",
                destination: "Below · measure 2 · beat 1", onAdd: { fixture.commitCount += 1 },
                onCancel: { fixture.cancelCount += 1 })
        }
    }
}
#endif
