#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Uses the ordinary chart-title entry and dedicated settings screens. Hosted
/// activation checks actions and hit-box geometry, not physical Pencil taps.
@MainActor
final class DocumentSettingsMenuWorkflowTests: XCTestCase {
    func testMeasureNumbersRowOpensDedicatedDraftAndCancelDoesNotToggleChart() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width in [CGFloat(900), 420] {
                let mounted = try await mountEditor(style: style, width: width)
                let original = mounted.binding.wrappedValue
                try activate(try await node("editor-document-settings", in: mounted.window))
                try activate(try await settingsControl("document-settings-measure-numbers", in: mounted.window))
                _ = try await settingsControl("chart-measure-numbers-instruction", in: mounted.window, buttonsOnly: false)
                let interval = try await settingsControl("chart-measure-numbers-custom-input", in: mounted.window,
                    buttonsOnly: false)
                let input = try XCTUnwrap(interval.element as? UITextField)
                XCTAssertEqual(input.text, "4")
                XCTAssertEqual(input.keyboardType, .numbersAndPunctuation)
                XCTAssertEqual(mounted.binding.wrappedValue, original,
                    "The old immediate toggle must be replaced by a nonmutating draft screen")
                input.text = "6"
                input.sendActions(for: .editingChanged)
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                try activate(try await node("chart-measure-numbers-cancel", in: mounted.window))
                try await waitForMenuDismissal(in: mounted.window)
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                await mounted.close()
            }
        }
    }

    func testTitleSettingsKeepsFullRowsAndClosesWithoutChangingTheChart() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width in [CGFloat(900), 420] {
                let mounted = try await mountEditor(style: style, width: width)
                let original = mounted.binding.wrappedValue
                let trigger = try await node("editor-document-settings", in: mounted.window)
                assertVisible(trigger, in: mounted.window)
                XCTAssertEqual(trigger.frame(in: mounted.window).width,
                    EditorCommandLayoutPolicy.navigationColumnWidth(for: width - 40), accuracy: 1)
                XCTAssertGreaterThanOrEqual(trigger.frame(in: mounted.window).height, 44)
                try activate(trigger)
                let typedHeader = try await settingsControl("document-settings-header-typed", in: mounted.window)
                XCTAssertGreaterThan(typedHeader.frame(in: mounted.window).width, 250,
                    "The whole settings row includes the space beside its readable label")
                XCTAssertTrue((typedHeader.element.accessibilityLabel ?? "").contains("Typed"))
                _ = try await settingsControl("document-settings-header-handwritten", in: mounted.window)
                _ = try await settingsControl("document-settings-key", in: mounted.window)
                XCTAssertEqual(mounted.binding.wrappedValue, original,
                    "Opening Chart Settings and reading its values must not change any chart content")
                try activate(try await node("chart-settings-close", in: mounted.window))
                try await waitForMenuDismissal(in: mounted.window)
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                try activate(try await node("editor-document-settings", in: mounted.window))
                _ = try await settingsControl("document-settings-header-typed", in: mounted.window)
                XCTAssertFalse(contains("document-settings-back", in: mounted.window),
                    "The named settings screen must not reopen an old nested-menu page")
                try activate(try await node("chart-settings-close", in: mounted.window))
                await mounted.close()
            }
        }
    }

    func testDedicatedPitchAndPageStyleRowsRetainRealActionsAndSourceData() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width in [CGFloat(900), 420] {
                let mounted = try await mountEditor(style: style, width: width)
                let original = mounted.binding.wrappedValue
                try activate(try await node("editor-document-settings", in: mounted.window))
                try activate(try await settingsControl("document-settings-key", in: mounted.window))
                let key = try await settingsControl("chart-pitch-chart-key", in: mounted.window)
                XCTAssertTrue(key.isButton, "The identifier must belong to the native menu picker, not a static label")
                XCTAssertEqual(key.element.accessibilityValue, original.displayedDocumentKey.titleDisplayText)
                let instrument = try await settingsControl("chart-pitch-instrument", in: mounted.window, buttonsOnly: false)
                XCTAssertTrue((instrument.element.accessibilityValue ?? "").contains(original.defaultTranspositionView.displayText))
                XCTAssertEqual(mounted.binding.wrappedValue, original,
                    "Entering the dedicated pitch Form cannot change a selected value")
                try activate(try await settingsControl("chart-pitch-transpose-up", in: mounted.window))
                try await wait(mounted.window) {
                    mounted.binding.wrappedValue.measures[0].chordEvents[0].symbol != original.measures[0].chordEvents[0].symbol
                }
                try activate(try await settingsControl("chart-pitch-transpose-down", in: mounted.window))
                try await wait(mounted.window) {
                    mounted.binding.wrappedValue.measures[0].chordEvents[0].symbol == original.measures[0].chordEvents[0].symbol
                }
                XCTAssertEqual(mounted.binding.wrappedValue.documentKey, original.documentKey)
                XCTAssertEqual(mounted.binding.wrappedValue.measures[0].chordEvents[0].id, original.measures[0].chordEvents[0].id)
                XCTAssertEqual(mounted.binding.wrappedValue.measures[0].chordEvents[0].sourceInkData,
                    original.measures[0].chordEvents[0].sourceInkData)
                try activate(try await node("chart-pitch-close", in: mounted.window))
                try await waitForMenuDismissal(in: mounted.window)

                // Exercise an available page change even when this fixture runs on Basic.
                let preset: StylePreset = style == .simpleChordSheet ? .plainWhite : .rehearsalDraft
                XCTAssertNotEqual(preset, mounted.binding.wrappedValue.stylePreset)
                try activate(try await node("editor-document-settings", in: mounted.window))
                try activate(try await settingsControl("document-settings-style", in: mounted.window))
                let currentStyle = try await settingsControl("appearance-style-\(mounted.binding.wrappedValue.stylePreset.rawValue)", in: mounted.window)
                XCTAssertTrue(currentStyle.element.accessibilityTraits.contains(.selected))
                try activate(try await settingsControl("appearance-style-\(preset.rawValue)", in: mounted.window))
                try await wait(mounted.window) {
                    mounted.binding.wrappedValue.stylePreset == preset
                        && !self.containsLabel("Updating page style...", in: mounted.window)
                }
                XCTAssertEqual(mounted.binding.wrappedValue.measures[0].chordEvents[0].symbol,
                    original.measures[0].chordEvents[0].symbol)
                XCTAssertEqual(mounted.binding.wrappedValue.measures[0].chordEvents[0].sourceInkData,
                    original.measures[0].chordEvents[0].sourceInkData)
                await mounted.close()
            }
        }
    }

    func testWritingKeepsDocumentActionsDisabledWithoutChangingInkOrMode() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let mounted = try await mountEditor(style: style, width: 420, mode: .chordEntry)
            let original = mounted.binding.wrappedValue
            try activate(try await node("editor-document-settings", in: mounted.window))
            for identifier in ["document-settings-header-typed", "document-settings-header-handwritten", "document-settings-key", "document-settings-style"] {
                let row = try await settingsControl(identifier, in: mounted.window)
                XCTAssertFalse(row.isEnabled)
                _ = row.element.accessibilityActivate()
            }
            _ = try await node(label: "Choose Done before changing other document settings.", in: mounted.window,
                buttonsOnly: false)
            XCTAssertEqual(mounted.binding.wrappedValue, original)
            XCTAssertEqual(mounted.canvas?.interactionMode, .chordEntry)
            await mounted.close()
        }
    }

    func testSharedMenuDefaultRowsDismissAndNavigationRowsStayInSamePopover() async throws {
        let probe = DocumentMenuProbe()
        let mounted = try await mount(MenuDismissalHarness(probe: probe), width: 420)
        try await waitForMenuDismissal(in: mounted.window)
        try activate(try await node("fixture-menu-trigger", in: mounted.window))
        XCTAssertEqual(probe.openCount, 1)
        try activate(try await menuRow("fixture-menu-default", in: mounted.window))
        try await wait(mounted.window) { probe.actionCount == 1 && !self.contains("fixture-menu-popover", in: mounted.window) }
        try await waitForMenuDismissal(in: mounted.window)
        try activate(try await node("fixture-menu-trigger", in: mounted.window))
        XCTAssertEqual(probe.openCount, 2)
        try activate(try await menuRow("fixture-menu-navigation", in: mounted.window))
        _ = try await menuRow("fixture-menu-child", in: mounted.window)
        XCTAssertTrue(contains("fixture-menu-popover", in: mounted.window))
        XCTAssertEqual(probe.actionCount, 1, "Navigating cannot run a leaf action")
        try activate(try await menuRow("fixture-menu-child", in: mounted.window))
        try await wait(mounted.window) { probe.actionCount == 2 && !self.contains("fixture-menu-popover", in: mounted.window) }
        try await waitForMenuDismissal(in: mounted.window)
        try activate(try await node("fixture-menu-trigger", in: mounted.window))
        _ = try await menuRow("fixture-menu-default", in: mounted.window)
        XCTAssertEqual(probe.openCount, 3)
        XCTAssertFalse(contains("fixture-menu-child", in: mounted.window))
        await mounted.close()
    }

    func testSharedMenuOriginalDefaultsReopenAfterLeafDismissal() async throws {
        let probe = DocumentMenuProbe()
        let mounted = try await mount(OriginalMenuHarness(probe: probe), width: 420)
        for count in 1...3 {
            try await waitForMenuDismissal(in: mounted.window)
            try activate(try await node("fixture-original-trigger", in: mounted.window))
            try activate(try await menuRow("fixture-original-action", in: mounted.window))
            try await wait(mounted.window) { probe.actionCount == count }
            try await waitForMenuDismissal(in: mounted.window)
        }
        await mounted.close()
    }

    private func mountEditor(style: ChartLayoutStyle, width: CGFloat,
                             mode: EditorCanvasMode = .browse) async throws -> Mounted {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        var chart = Chart.blank(title: "Disposable menu", measureCount: 2, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        chart.documentKey = .cMajor
        chart.systems[0].measures[0].authoringState = .committed
        chart.systems[0].measures[0].chordEvents = [ChordEvent(id: UUID(),
            symbol: try ChordSymbolParser.parse("C7"), spellingIntent: .explicit,
            startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
            duration: .whole, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
            rawInput: "C7", sourceInkData: sourceInk())]
        let store = ChartLibraryStore(charts: [chart], selectedChartID: chart.id,
            repository: FileChartRepository(url: directory.appendingPathComponent("library-state.json")))
        let binding = try XCTUnwrap(store.editorBinding(for: chart.id))
        let root = NavigationStack {
            EditorView(chart: binding,
                chordInkUserCorrectionMemoryStore: .init(url: directory.appendingPathComponent("corrections.json")),
                initialCanvasMode: mode, recognizesChordInk: false)
        }
        .environmentObject(store)
        .environmentObject(IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("PDF Library")))
        .environment(\.accessibilityEnabled, true)
        let mounted = try await mount(root, width: width)
        mounted.binding = binding
        mounted.canvas = descendants(mounted.host.view).compactMap { $0 as? LeadSheetCanvasUIKitView }.first
        return mounted
    }

    private func mount<Content: View>(_ root: Content, width: CGFloat) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previousKey = scene.windows.first(where: \.isKeyWindow)
        let host = DocumentMenuHostingController(rootView: root
            .environment(\.accessibilityEnabled, true)
            .frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, host: host, previousKey: previousKey)
        addTeardownBlock { @MainActor in await mounted.close() }
        try await wait(window) {
            if !window.isKeyWindow { window.makeKeyAndVisible() }
            return host.hasAppeared && window.isKeyWindow
        }
        return mounted
    }

    private func sourceInk() -> Data {
        let points = [CGPoint(x: 12, y: 14), CGPoint(x: 22, y: 26)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 1))
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: path,
            transform: .identity, mask: nil, randomSeed: 7)
        return PKDrawing(strokes: [stroke]).dataRepresentation()
    }

    // iPadOS can wrap a visible popover in a zero-sized, non-clipping
    // container. Query the presented content directly for those fixture rows.
    private func menuNodes(_ identifier: String, in window: UIWindow) throws -> [NativeAccessibilityLookup.Node] {
        if identifier.hasPrefix("fixture-"), !identifier.hasSuffix("-trigger"),
           let content = presentedController(in: window.rootViewController)?.viewIfLoaded,
           content.window === window {
            return try NativeAccessibilityLookup.nodes(in: content)
        }
        return try NativeAccessibilityLookup.nodes(in: window)
    }

    private func node(_ identifier: String, in window: UIWindow,
                      buttonsOnly: Bool = true) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if let found = try menuNodes(identifier, in: window).first(where: {
                $0.identifier == identifier && (!buttonsOnly || $0.isButton)
                    && (buttonsOnly || !$0.frame(in: window).intersection(window.bounds).isEmpty)
            }) { return found }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Missing native menu control \(identifier); see the retained view/accessibility tree")
        attach(window, name: "Missing menu control \(identifier)")
        throw MenuFailure.missingControl(identifier)
    }

    private func node(label: String, in window: UIWindow, buttonsOnly: Bool) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            if let found = try NativeAccessibilityLookup.matching(label, in: window, buttonsOnly: buttonsOnly).first {
                return found
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw MenuFailure.missingControl(label)
    }

    /// Search and scroll only the presented settings Form/List. Keep the shared
    /// popover helper below unchanged for its independent regression fixtures.
    private func settingsControl(_ identifier: String, in window: UIWindow,
        buttonsOnly: Bool = true) async throws -> NativeAccessibilityLookup.Node {
        var resetScrolls = Set<ObjectIdentifier>()
        for _ in 0..<60 {
            window.layoutIfNeeded()
            // Resolve the current Form after presentation, rather than
            // resetting a previous panel before the new lazy rows exist.
            let panel = presentedController(in: window.rootViewController)?.viewIfLoaded
            let scrolls = panel.map { descendants($0).compactMap { $0 as? UIScrollView } }
                .map { $0.filter { $0.window === window && !$0.bounds.isEmpty } } ?? []
            var resetThisTurn = Set<ObjectIdentifier>()
            for scroll in scrolls where !resetScrolls.contains(ObjectIdentifier(scroll)) {
                let key = ObjectIdentifier(scroll)
                resetScrolls.insert(key)
                resetThisTurn.insert(key)
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: -scroll.adjustedContentInset.top), animated: false)
            }
            window.layoutIfNeeded()
            if let found = try NativeAccessibilityLookup.nodes(in: window).first(where: {
                $0.identifier == identifier && (!buttonsOnly || $0.isButton)
                    && window.bounds.insetBy(dx: -1, dy: -1).contains($0.frame(in: window))
                    && !$0.frame(in: window).isEmpty
            }) {
                assertVisible(found, in: window)
                if found.isButton { XCTAssertGreaterThanOrEqual(found.frame(in: window).height, 44) }
                return found
            }
            // Give each newly reset Form one polling turn at its top before
            // advancing, so its first lazy rows can materialize.
            for scroll in scrolls where !resetThisTurn.contains(ObjectIdentifier(scroll))
                && scroll.contentSize.height > scroll.bounds.height + 1 {
                let maximum = max(-scroll.adjustedContentInset.top,
                    scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x,
                    y: min(maximum, scroll.contentOffset.y + max(44, scroll.bounds.height * 0.3))), animated: false)
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Missing settings control \(identifier)")
        XCTFail("Missing reachable settings control \(identifier)")
        throw MenuFailure.missingControl(identifier)
    }

    private func menuRow(_ identifier: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        let found = try await node(identifier, in: window)
        if let panel = presentedController(in: window.rootViewController)?.view {
            for scroll in descendants(panel).compactMap({ $0 as? UIScrollView })
                where scroll.contentSize.height > scroll.bounds.height {
                let rect = window.convert(found.frame(in: window), to: scroll)
                scroll.scrollRectToVisible(rect.insetBy(dx: 0, dy: -4), animated: false)
            }
        }
        window.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 20_000_000)
        let visible = try await node(identifier, in: window)
        assertVisible(visible, in: window)
        XCTAssertGreaterThanOrEqual(visible.frame(in: window).height, 44)
        XCTAssertGreaterThan(visible.frame(in: window).width, 250)
        return visible
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
    }

    private func waitForMenuDismissal(in window: UIWindow) async throws {
        // A disappearing accessibility group precedes the end of UIKit's
        // dismissal transition. Real taps cannot reach the presenter then.
        try await wait(window) {
            self.presentedController(in: window.rootViewController) == nil
        }
    }

    private func contains(_ identifier: String, in window: UIWindow) -> Bool {
        (try? menuNodes(identifier, in: window).contains { $0.identifier == identifier }) ?? false
    }

    private func containsLabel(_ label: String, in window: UIWindow) -> Bool {
        (try? NativeAccessibilityLookup.nodes(in: window).contains {
            $0.element.accessibilityLabel == label
        }) ?? false
    }

    private func wait(_ window: UIWindow, until condition: () -> Bool) async throws {
        for _ in 0..<80 {
            window.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Menu workflow did not settle")
        XCTFail("Menu workflow did not settle")
        throw MenuFailure.didNotSettle
    }

    private func assertVisible(_ node: NativeAccessibilityLookup.Node, in window: UIWindow,
                               file: StaticString = #filePath, line: UInt = #line) {
        let frame = node.frame(in: window)
        XCTAssertFalse(frame.isEmpty, file: file, line: line)
        XCTAssertTrue(window.bounds.insetBy(dx: -1, dy: -1).contains(frame), file: file, line: line)
    }

    private func presentedController(in controller: UIViewController?) -> UIViewController? {
        guard let controller else { return nil }
        if let presented = controller.presentedViewController { return presentedController(in: presented) ?? presented }
        return controller.children.compactMap { presentedController(in: $0) }.last
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    private func attach(_ window: UIWindow, name: String) {
        var viewLines = [String]()
        func describeView(_ view: UIView, depth: Int = 0) {
            guard viewLines.count < 1_000, depth < 32 else { return }
            let scroll = (view as? UIScrollView).map {
                " offset=\($0.contentOffset) content=\($0.contentSize) viewport=\($0.bounds)"
            } ?? ""
            let dynamicCount = view.accessibilityElementCount()
            let staticCount = view.accessibilityElements?.count
            let automationCount = dynamicCount >= 0 && dynamicCount <= 4_096
                ? view.automationElements?.count : nil
            viewLines.append("\(depth):\(type(of: view)) id=\(view.accessibilityIdentifier ?? "-") label=\(view.accessibilityLabel ?? "-") frame=\(view.convert(view.bounds, to: window)) hidden=\(view.isHidden) alpha=\(view.alpha) axElement=\(view.isAccessibilityElement) axHidden=\(view.accessibilityElementsHidden) dynamicCount=\(dynamicCount) staticCount=\(String(describing: staticCount)) automationCount=\(String(describing: automationCount))\(scroll)")
            for child in view.subviews { describeView(child, depth: depth + 1) }
        }
        describeView(window)
        var axLines = [String]()
        do {
            axLines = try NativeAccessibilityLookup.nodes(in: window).prefix(1_000).map { node in
                "\(type(of: node.element)) id=\(node.identifier ?? "-") label=\(node.element.accessibilityLabel ?? "-") frame=\(node.frame(in: window)) button=\(node.isButton) enabled=\(node.isEnabled) owner=\(type(of: node.owner))"
            }
        } catch {
            axLines = ["Accessibility traversal failed: \(error)"]
        }
        var controllerLines = [String]()
        func describeController(_ controller: UIViewController?, depth: Int = 0) {
            guard let controller, depth < 12 else { return }
            controllerLines.append("\(depth):\(type(of: controller)) presenting=\(controller.isBeingPresented) dismissing=\(controller.isBeingDismissed) transition=\(controller.transitionCoordinator != nil)")
            for child in controller.children { describeController(child, depth: depth + 1) }
            describeController(controller.presentedViewController, depth: depth + 1)
        }
        describeController(window.rootViewController)
        let windows = window.windowScene?.windows.map {
            "\(type(of: $0)) key=\($0.isKeyWindow) hidden=\($0.isHidden) frame=\($0.frame) root=\(String(describing: $0.rootViewController.map { type(of: $0) }))"
        } ?? []
        let diagnostic = (["key=\(window.isKeyWindow) hidden=\(window.isHidden) bounds=\(window.bounds)", "WINDOWS"]
            + windows + ["CONTROLLERS"] + controllerLines + ["VIEWS"] + viewLines
            + ["ACCESSIBILITY"] + axLines).joined(separator: "\n")
        let tree = XCTAttachment(string: diagnostic)
        tree.name = name + " view and accessibility tree"
        tree.lifetime = .keepAlways
        add(tree)

        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let host: UIViewController
        let previousKey: UIWindow?
        var binding: Binding<Chart> = .constant(.draft(title: "Unused"))
        var canvas: LeadSheetCanvasUIKitView?
        private var isClosed = false

        init(window: UIWindow, host: UIViewController, previousKey: UIWindow?) {
            self.window = window
            self.host = host
            self.previousKey = previousKey
        }

        func close() async {
            guard !isClosed else { return }
            isClosed = true
            if host.presentedViewController != nil {
                await withCheckedContinuation { continuation in
                    host.dismiss(animated: false) { continuation.resume() }
                }
            }
            window.endEditing(true)
            // Keep the presenter alive through SwiftUI's dismissal write-back.
            await Task.yield()
            window.isHidden = true
            window.rootViewController = nil
            previousKey?.makeKeyAndVisible()
        }
    }

    private enum MenuFailure: Error { case missingControl(String), didNotSettle }
}

@MainActor
private final class DocumentMenuHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}

@MainActor
private final class DocumentMenuProbe: ObservableObject {
    @Published var isChild = false
    @Published var openCount = 0
    @Published var actionCount = 0
}

@MainActor
private struct OriginalMenuHarness: View {
    @ObservedObject var probe: DocumentMenuProbe
    var body: some View {
        EditorToolActionMenu(menuIdentifier: "fixture-original-popover") {
            EditorToolMenuRow("Original Action", identifier: "fixture-original-action") { probe.actionCount += 1 }
        } label: {
            Text("Original Menu").frame(width: 280, height: 44)
        }
        .accessibilityIdentifier("fixture-original-trigger")
        .padding(30)
    }
}

@MainActor
private struct MenuDismissalHarness: View {
    @ObservedObject var probe: DocumentMenuProbe
    var body: some View {
        EditorToolActionMenu(menuIdentifier: "fixture-menu-popover", onPresent: {
            probe.openCount += 1
            probe.isChild = false
        }) {
            if probe.isChild {
                EditorToolMenuRow("Child Action", identifier: "fixture-menu-child") { probe.actionCount += 1 }
            } else {
                EditorToolMenuRow("Default Action", identifier: "fixture-menu-default") { probe.actionCount += 1 }
                EditorToolMenuRow("Navigate", identifier: "fixture-menu-navigation", dismissesMenu: false,
                    showsDisclosureIndicator: true) { probe.isChild = true }
            }
        } label: {
            Text("Open Menu").frame(width: 280, height: 44)
        }
        .accessibilityIdentifier("fixture-menu-trigger")
        .padding(30)
    }
}
#endif
