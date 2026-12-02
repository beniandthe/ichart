#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Attached native panel screenshots and control geometry. These do not claim
/// physical Scribble behavior or capture PencilKit's separate GPU ink surface.
@MainActor
final class AnnotationFormattingVisualTests: XCTestCase {
    func testCueFormattingPanelIsReadableAndStableInBothStylesAtRegularAndNarrowWidths() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width in [CGFloat(900), CGFloat(420)] {
                let mounted = try await mount(style: style, width: width)
                let field = try await openCueEditor(mounted)
                try await settle(mounted.window)
                XCTAssertEqual(field.text, "Strings\nenter softly\nhold until cue")
                XCTAssertFalse(field.isFirstResponder, "Opening appearance controls must leave typing optional")
                let originalChart = mounted.binding.wrappedValue
                let inputFrame = field.convert(field.bounds, to: mounted.window)
                let identifiers = ["editor-cue-format-bold", "editor-cue-format-italic", "editor-cue-format-align-left",
                    "editor-cue-format-align-center", "editor-cue-format-align-right"]
                var frames: [CGRect] = []
                for identifier in identifiers {
                    let control = try await node(identifier, in: mounted.window)
                    XCTAssertTrue(control.isButton)
                    XCTAssertTrue(control.isEnabled)
                    let frame = control.frame(in: mounted.window)
                    assertVisible(frame, in: mounted, label: identifier)
                    XCTAssertGreaterThanOrEqual(frame.width, 43, identifier)
                    XCTAssertGreaterThanOrEqual(frame.height, 43, identifier)
                    XCTAssertTrue(frame.intersection(inputFrame).isEmpty,
                        "Formatting controls must not cover the native input: \(identifier)")
                    for previous in frames {
                        XCTAssertTrue(previous.insetBy(dx: 1, dy: 1).intersection(frame.insetBy(dx: 1, dy: 1)).isEmpty,
                            "Formatting touch targets must not overlap")
                    }
                    frames.append(frame)
                }
                let panelNodes = try NativeAccessibilityLookup.nodes(in: mounted.window)
                for removed in ["editor-cue-format-preview", "editor-cue-format-size-smaller",
                                "editor-cue-format-size-larger", "editor-cue-format-size-value"] {
                    XCTAssertFalse(panelNodes.contains { $0.identifier == removed })
                }
                XCTAssertEqual(field.keyboardModeButton.title(for: .normal), "Keyboard")
                XCTAssertEqual(field.scribbleModeButton.title(for: .normal), "Scribble")
                let apply = try await node("editor-cue-text-commit", in: mounted.window)
                assertVisible(apply.frame(in: mounted.window), in: mounted, label: "Apply")
                let cancel = try XCTUnwrap(try NativeAccessibilityLookup.matching("Cancel", in: mounted.window,
                    buttonsOnly: true).first)
                assertVisible(cancel.frame(in: mounted.window), in: mounted, label: "Cancel")

                let name = "cue-format-\(style.rawValue)-\(Int(width))"
                _ = try capture(mounted.window, name: name + "-before")
                field.selectedRange = NSRange(location: 7, length: 0)
                let selection = field.selectedRange
                for identifier in ["editor-cue-format-bold", "editor-cue-format-italic",
                                   "editor-cue-format-align-center"] {
                    try activate(try await node(identifier, in: mounted.window))
                    try await settle(mounted.window)
                    let sameField = try await cueField(in: mounted)
                    XCTAssertTrue(sameField === field)
                    XCTAssertEqual(field.selectedRange, selection)
                    XCTAssertFalse(field.isFirstResponder, "Formatting must not start a keyboard or Scribble session")
                    assertEqual(field.convert(field.bounds, to: mounted.window), inputFrame,
                        "Changing appearance must not move or resize the resident input")
                    XCTAssertEqual(mounted.binding.wrappedValue, originalChart,
                        "The visual appearance controls remain a draft until Apply")
                }
                _ = try capture(mounted.window, name: name + "-formatted")
                try activate(try await node("editor-cue-text-commit", in: mounted.window))
                try await wait(mounted.window) {
                    !self.descendants(mounted.host.view).contains {
                        ($0 as? IChartTypedUITextView)?.accessibilityIdentifier == "editor-cue-text-entry"
                    }
                }
                let changed = try XCTUnwrap(mounted.binding.wrappedValue.cueText(id: mounted.cueID))
                let originalCue = try XCTUnwrap(originalChart.cueText(id: mounted.cueID))
                XCTAssertEqual(changed.formatting, CueTextFormatting(isBold: true, isItalic: true, alignment: .center))
                XCTAssertEqual(changed.scale, originalCue.scale)
                XCTAssertEqual(changed.anchorMeasureID, originalCue.anchorMeasureID)
                XCTAssertEqual(changed.position, originalCue.position)
                XCTAssertEqual(changed.beatFraction, originalCue.beatFraction)
                XCTAssertEqual(mounted.binding.wrappedValue.systems, originalChart.systems)
                try await wait(mounted.window) {
                    (try? mounted.repository.loadSnapshot()?.charts.first?.cueText(id: mounted.cueID)) == changed
                }
                let page = LeadSheetPageLayoutEngine.pageLayout(for: mounted.binding.wrappedValue,
                    pageSize: mounted.canvas.bounds.size)
                let renderedCue = try XCTUnwrap(page.systems.flatMap(\.measures).flatMap(\.cueTextLayouts)
                    .first { $0.id == mounted.cueID })
                let renderedFrame = mounted.canvas.convert(renderedCue.frame, to: mounted.window)
                assertVisible(renderedFrame, in: mounted, label: "Applied chart text")
                let applied = try capture(mounted.window, name: name + "-applied-to-chart")
                try assertContainsDarkPaint(applied, frame: renderedFrame)
                await mounted.close()
            }
        }
    }

    private func openCueEditor(_ mounted: Mounted) async throws -> IChartTypedUITextView {
        let page = LeadSheetPageLayoutEngine.pageLayout(for: mounted.binding.wrappedValue,
            pageSize: mounted.canvas.bounds.size)
        let system = try XCTUnwrap(page.systems.first {
            $0.measures.flatMap(\.cueTextLayouts).contains { $0.id == mounted.cueID }
        })
        let cue = try XCTUnwrap(system.measures.flatMap(\.cueTextLayouts).first { $0.id == mounted.cueID })
        mounted.canvas.handleRenderedEditTapGesture(FormattingVisualTap(
            point: CGPoint(x: cue.frame.midX, y: cue.frame.midY), view: mounted.canvas))
        try await wait(mounted.window) { mounted.canvas.selectedCueTextID == mounted.cueID }
        let edit = LeadSheetCueTextEditOverlayGeometry.controlFrames(for: cue,
            within: page.paperFrame(for: system)).edit
        mounted.canvas.handleRenderedEditTapGesture(FormattingVisualTap(
            point: CGPoint(x: edit.midX, y: edit.midY), view: mounted.canvas))
        return try await cueField(in: mounted)
    }

    private func mount(style: ChartLayoutStyle, width: CGFloat) async throws -> Mounted {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var chart = Chart.blank(title: "Disposable appearance walkthrough", measureCount: 3, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        let cueID = try XCTUnwrap(chart.addCueText("Strings\nenter softly\nhold until cue",
            anchorMeasureID: chart.measures[0].id, position: .below, emphasis: .strong, atFraction: 0.25))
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
        // Hosted XCTest can start while its existing app scene is still
        // foregroundInactive. Attach only after that real scene is ready;
        // appearance and control-reachability deadlines below stay unchanged.
        var activeScene: UIWindowScene?
        for _ in 0..<40 {
            activeScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            if activeScene != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let scene = try XCTUnwrap(activeScene,
            "The hosted app must have an active scene before mounting annotation formatting")
        let previousKey = scene.windows.first(where: \.isKeyWindow)
        let host = FormattingVisualHostingController(rootView: root.frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        try await wait(window) {
            if !window.isKeyWindow { window.makeKeyAndVisible() }
            return host.hasAppeared && window.isKeyWindow
        }
        let canvas = try XCTUnwrap(descendants(host.view).compactMap { $0 as? LeadSheetCanvasUIKitView }.first)
        let mounted = Mounted(window: window, host: host, previousKey: previousKey, canvas: canvas,
            binding: binding, cueID: cueID, contentWidth: width, repository: repository)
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
        _ = try? capture(mounted.window, name: "missing-cue-format-input")
        throw Failure.missingControl("editor-cue-text-entry")
    }

    private func node(_ identifier: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if let found = try NativeAccessibilityLookup.nodes(in: window).first(where: { $0.identifier == identifier }) {
                return found
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        _ = try? capture(window, name: "missing-\(identifier)")
        throw Failure.missingControl(identifier)
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
    }

    private func wait(_ window: UIWindow, until condition: () -> Bool) async throws {
        for _ in 0..<80 {
            window.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        _ = try? capture(window, name: "cue-format-view-did-not-settle")
        throw Failure.didNotSettle
    }

    private func settle(_ window: UIWindow) async throws {
        for _ in 0..<4 {
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 30_000_000)
        }
    }

    private func assertVisible(_ frame: CGRect, in mounted: Mounted, label: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(frame.isEmpty, label, file: file, line: line)
        XCTAssertTrue(frame.minX.isFinite && frame.minY.isFinite, label, file: file, line: line)
        let content = CGRect(x: 0, y: 0, width: mounted.contentWidth, height: mounted.window.bounds.height)
        XCTAssertTrue(content.insetBy(dx: -1, dy: -1).contains(frame),
            "\(label) must stay reachable inside the \(Int(mounted.contentWidth))-point content column: \(frame)",
            file: file, line: line)
    }

    private func assertEqual(_ actual: CGRect, _ expected: CGRect, _ message: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1, message, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1, message, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 1, message, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 1, message, file: file, line: line)
    }

    private func capture(_ window: UIWindow, name: String) throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var didDraw = false
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            didDraw = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        XCTAssertTrue(didDraw, "The attached native panel must rasterize")
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let values = ProcessInfo.processInfo.environment
        if let output = values["ICHART_ANNOTATION_FORMAT_QA_OUTPUT"] ?? values["TEST_RUNNER_ICHART_ANNOTATION_FORMAT_QA_OUTPUT"] {
            let directory = URL(fileURLWithPath: output, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try XCTUnwrap(image.pngData()).write(to: directory.appendingPathComponent(name + ".png"))
        }
        return image
    }

    private func assertContainsDarkPaint(_ image: UIImage, frame: CGRect) throws {
        let crop = try XCTUnwrap(image.cgImage?.cropping(to: frame.integral))
        var rgba = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(crop.width), height: CGFloat(crop.height)))
        }
        var count: Int = 0
        for offset in stride(from: 0, to: rgba.count, by: 4) {
            let red: UInt8 = rgba[offset]
            let green: UInt8 = rgba[offset + 1]
            let blue: UInt8 = rgba[offset + 2]
            let alpha: UInt8 = rgba[offset + 3]
            if red < 130 && green < 130 && blue < 130 && alpha > 200 {
                count += 1
            }
        }
        XCTAssertGreaterThan(count, 6, "The applied chart cue must contain actual rendered text")
    }

    private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let host: UIViewController
        let previousKey: UIWindow?
        let canvas: LeadSheetCanvasUIKitView
        let binding: Binding<Chart>
        let cueID: UUID
        let contentWidth: CGFloat
        let repository: FileChartRepository
        private var isClosed = false
        init(window: UIWindow, host: UIViewController, previousKey: UIWindow?, canvas: LeadSheetCanvasUIKitView,
             binding: Binding<Chart>, cueID: UUID, contentWidth: CGFloat, repository: FileChartRepository) {
            self.window = window; self.host = host; self.previousKey = previousKey; self.canvas = canvas
            self.binding = binding; self.cueID = cueID; self.contentWidth = contentWidth
            self.repository = repository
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
    private enum Failure: Error { case missingControl(String), didNotSettle }
}

@MainActor
private final class FormattingVisualHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); hasAppeared = true }
}

@MainActor
private final class FormattingVisualTap: UITapGestureRecognizer {
    let point: CGPoint
    let coordinateView: UIView
    init(point: CGPoint, view: UIView) { self.point = point; coordinateView = view; super.init(target: nil, action: nil) }
    override var state: UIGestureRecognizer.State { get { .ended } set {} }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}
#endif
