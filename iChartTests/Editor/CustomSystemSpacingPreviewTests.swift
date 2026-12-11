#if canImport(UIKit) && canImport(PDFKit) && canImport(PencilKit)
import PDFKit
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class CustomSystemSpacingPreviewTests: XCTestCase {
    func testOpeningPreservesStoredValuesUsesCompactDefaultAndApplyMergesOnlySpacingIntoTheSameChart() throws {
        let savedScales: [Double?] = [nil, 0.55, 0.83, 1.3]
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for density in StaffSystemDensity.allCases {
                for explicitScale in savedScales {
                    var original = try CustomSpacingNativeSupport.chart(style: style)
                    original.setStaffSystemDensity(density)
                    original.customSystemSpacingScale = explicitScale
                    var draft = CustomSystemSpacingDraft(chart: original)
                    XCTAssertEqual(draft.previewChart, original,
                        "Opening System Spacing must retain every stored value, including legacy density and a nil override")
                    XCTAssertEqual(draft.selectedScale, explicitScale ?? 0.55)
                    XCTAssertEqual(draft.previewChart.resolvedSystemSpacingScale, explicitScale ?? 0.55,
                        "Every legacy density now resolves to the compact default unless an explicit scale was saved")
                    var unchanged = original
                    XCTAssertFalse(draft.apply(to: &unchanged))
                    XCTAssertEqual(unchanged, original)

                    draft.updateScale(draft.selectedScale == 1.3 ? 0.83 : 1.3)
                    XCTAssertTrue(draft.hasAdjustedSpacing)
                    XCTAssertEqual(draft.originalChart, original)
                    var concurrent = original
                    concurrent.title = "Title edited while the preview was open"
                    concurrent.styleNote = "Keep this newer content"
                    concurrent.systems[0].measures[0].chordEvents[0].rawInput = "new human correction"
                    concurrent.pageHandwrittenNotationData = CustomSpacingNativeSupport.ink(color: .magenta)
                    var expected = concurrent
                    expected.customSystemSpacingScale = draft.selectedScale
                    XCTAssertTrue(draft.apply(to: &concurrent))
                    // The normal setting setter may advance the modification clock.
                    // Every authored value other than this clock must match exactly.
                    concurrent.updatedAt = expected.updatedAt
                    XCTAssertEqual(concurrent, expected)

                    var otherChart = original
                    otherChart.id = UUID()
                    let otherBefore = otherChart
                    XCTAssertFalse(draft.apply(to: &otherChart))
                    XCTAssertEqual(otherChart, otherBefore, "A stale sheet cannot apply to a different document")
                }
            }
        }
    }


    func testNativeControlsStayAbovePaperAndReachableAtNarrowAndAccessibilitySizes() async throws {
        let configurations: [(CGFloat, DynamicTypeSize)] = [(420, .large), (340, .large), (340, .accessibility5)]
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for (width, textSize) in configurations {
                let original = try CustomSpacingNativeSupport.chart(style: style)
                let probe = CustomSpacingApplyProbe(chart: original)
                let sheet = CustomSystemSpacingPreviewSheet(chart: original) { probe.apply($0) }
                let mounted = try await CustomSpacingNativeSupport.mount(sheet, width: width, textSize: textSize)
                addTeardownBlock { @MainActor in await mounted.close() }
                let cancel = try await CustomSpacingNativeSupport.node("custom-spacing-cancel", in: mounted.window, buttonsOnly: true)
                let apply = try await CustomSpacingNativeSupport.node("custom-spacing-apply", in: mounted.window, buttonsOnly: true)
                let helper = try await CustomSpacingNativeSupport.node("custom-spacing-guidance", in: mounted.window)
                let slider = try await CustomSpacingNativeSupport.node("custom-spacing-slider", in: mounted.window)
                let pageCount = try await CustomSpacingNativeSupport.node("custom-spacing-page-count", in: mounted.window)
                let page = try await CustomSpacingNativeSupport.node("custom-spacing-page-1", in: mounted.window)
                for control in [cancel, apply, helper, slider, pageCount] {
                    CustomSpacingNativeSupport.assertVisible(control, in: mounted.window)
                }
                XCTAssertTrue(slider.element.accessibilityTraits.contains(.adjustable))
                XCTAssertEqual(slider.element.accessibilityValue, "55 percent")
                XCTAssertLessThanOrEqual(helper.frame(in: mounted.window).maxY, slider.frame(in: mounted.window).minY + 1)
                XCTAssertLessThan(slider.frame(in: mounted.window).maxY, page.frame(in: mounted.window).minY)
                XCTAssertEqual(probe.chart, original)
                try await CustomSpacingNativeSupport.adjustSlider(in: mounted.window)
                XCTAssertEqual(probe.chart, original, "Previewing cannot write the live binding")
                try CustomSpacingNativeSupport.activate(cancel)
                XCTAssertEqual(probe.applyCount, 0)
                XCTAssertEqual(probe.chart, original, "Cancel must discard the entire spacing transaction")
                attach(CustomSpacingNativeSupport.windowImage(mounted.window), name: "System Spacing controls \(style.rawValue) width\(Int(width)) \(textSize)")
                await mounted.close()
            }
        }
    }


    private func attach(_ image: UIImage, name: String) {
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
private final class CustomSpacingApplyProbe {
    var chart: Chart
    var applyCount = 0
    init(chart: Chart) { self.chart = chart }
    func apply(_ draft: CustomSystemSpacingDraft) {
        applyCount += 1
        _ = draft.apply(to: &chart)
    }
}

/// Helpers for the native component tests; all content is synthetic.
@MainActor
enum CustomSpacingNativeSupport {
    static func chart(style: ChartLayoutStyle, rows: Int = 12) throws -> Chart {
        var chart = Chart.blank(title: "Custom Spacing Native Fixture", measureCount: rows, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        chart.engravingPreset = .compact
        chart.documentKey = .cMajor
        let symbol = try ChordSymbolParser.parse("C7")
        chart.systems = chart.measures.enumerated().map { index, source in
            var measure = source
            measure.authoringState = .committed
            measure.chordEvents = [ChordEvent(id: UUID(), symbol: symbol,
                spellingIntent: .explicit, startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
                duration: .whole, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
                rawInput: "C7", sourceInkData: ink(color: .black))]
            return ChartSystem(id: UUID(), index: index, spacingMode: .automatic,
                lineBreakRule: .forced, measures: [measure])
        }
        return chart
    }

    static func ink(color: UIColor, points: [CGPoint] = [CGPoint(x: 15, y: 15), CGPoint(x: 145, y: 40)]) -> Data {
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 5, height: 5),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 1))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: color), path: path,
            transform: .identity, mask: nil, randomSeed: 7)]).dataRepresentation()
    }


    static func mount<Content: View>(_ root: Content, width: CGFloat,
                                    textSize: DynamicTypeSize = .large) async throws -> CustomSpacingMounted {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let scene = try XCTUnwrap(scenes.first(where: { $0.windows.contains(where: \.isKeyWindow) }) ?? scenes.first)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let content = root.environment(\.dynamicTypeSize, textSize).environment(\.accessibilityEnabled, true)
            .frame(width: width).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        let host = CustomSpacingHostingController(rootView: content)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = CustomSpacingMounted(window: window, host: host, previousKey: previous)
        do {
            try await wait(window) { host.hasAppeared && window.isKeyWindow }
        } catch {
            await mounted.close()
            throw error
        }
        return mounted
    }

    static func node(_ id: String, in window: UIWindow,
                     buttonsOnly: Bool = false) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<80 {
            if !window.isKeyWindow { window.makeKeyAndVisible() }
            window.layoutIfNeeded()
            if let found = try NativeAccessibilityLookup.nodes(in: window).first(where: {
                $0.identifier == id && (!buttonsOnly || $0.isButton)
                    && !$0.frame(in: window).intersection(window.bounds).isEmpty
            }) { return found }
            // A SwiftUI AX proxy can omit a native slider from its virtual
            // children. Keep the exact shipped identifier as the boundary:
            // only a real UISlider in that identified view subtree qualifies.
            if !buttonsOnly, id == "custom-spacing-slider", let slider = identifiedNativeSlider(id, in: window) {
                return NativeAccessibilityLookup.Node(element: slider, owner: slider)
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        diagnostics(window, name: "Missing custom spacing control \(id)")
        throw CustomSpacingNativeError.missingControl(id)
    }

    private static func identifiedNativeSlider(_ id: String, in window: UIWindow) -> UISlider? {
        var matches = [ObjectIdentifier: UISlider]()
        for identified in [window] + descendants(window) where identified.accessibilityIdentifier == id {
            for candidate in [identified] + descendants(identified) {
                guard let slider = candidate as? UISlider, slider.window === window,
                      !slider.isHidden, slider.alpha > 0,
                      !slider.convert(slider.bounds, to: window).intersection(window.bounds).isEmpty else { continue }
                matches[ObjectIdentifier(slider)] = slider
            }
        }
        guard matches.count == 1 else { return nil }
        return matches.values.first
    }

    static func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isButton, "Activate requires the actual semantic button, not an identifier alias")
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
    }

    static func adjustSlider(in window: UIWindow) async throws {
        let slider = try await node("custom-spacing-slider", in: window)
        XCTAssertTrue(slider.element.accessibilityTraits.contains(.adjustable))
        let nativeBefore = (slider.element as? UISlider)?.value
        let before = try XCTUnwrap(slider.element.accessibilityValue)
        slider.element.accessibilityIncrement()
        try await wait(window) {
            if let native = slider.element as? UISlider, let nativeBefore {
                return native.value > nativeBefore
            }
            guard let current = try? NativeAccessibilityLookup.nodes(in: window).first(where: {
                $0.identifier == "custom-spacing-slider"
            }), let value = current.element.accessibilityValue else { return false }
            return value != before
        }
    }

    static func assertVisible(_ node: NativeAccessibilityLookup.Node, in window: UIWindow,
                              file: StaticString = #filePath, line: UInt = #line) {
        let frame = node.frame(in: window)
        XCTAssertFalse(frame.isEmpty, file: file, line: line)
        XCTAssertTrue(window.bounds.insetBy(dx: -1, dy: -1).contains(frame), file: file, line: line)
    }

    static func wait(_ window: UIWindow, until condition: () -> Bool) async throws {
        for _ in 0..<100 {
            window.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        diagnostics(window, name: "Custom spacing workflow did not settle")
        throw CustomSpacingNativeError.didNotSettle
    }

    private static func diagnostics(_ window: UIWindow, name: String) {
        let views = [window] + descendants(window)
        let viewLines = views.prefix(1_500).map { view in
            let scroll = (view as? UIScrollView).map { " offset=\($0.contentOffset) content=\($0.contentSize) viewport=\($0.bounds)" } ?? ""
            return "\(type(of: view)) id=\(view.accessibilityIdentifier ?? "-") label=\(view.accessibilityLabel ?? "-") value=\(view.accessibilityValue ?? "-") frame=\(view.convert(view.bounds, to: window)) hidden=\(view.isHidden) alpha=\(view.alpha) adjustable=\(view.accessibilityTraits.contains(.adjustable))\(scroll)"
        }
        let nodes = (try? NativeAccessibilityLookup.nodes(in: window)) ?? []
        let axLines = nodes.prefix(1_500).map { node in
            "\(type(of: node.element)) id=\(node.identifier ?? "-") label=\(node.element.accessibilityLabel ?? "-") value=\(node.element.accessibilityValue ?? "-") frame=\(node.frame(in: window)) adjustable=\(node.element.accessibilityTraits.contains(.adjustable)) enabled=\(node.isEnabled)"
        }
        var controllers = [String]()
        func describe(_ controller: UIViewController?, depth: Int = 0) {
            guard let controller, depth < 12 else { return }
            controllers.append("\(depth):\(type(of: controller)) presenting=\(controller.isBeingPresented) dismissing=\(controller.isBeingDismissed) transition=\(controller.transitionCoordinator != nil)")
            for child in controller.children { describe(child, depth: depth + 1) }
            describe(controller.presentedViewController, depth: depth + 1)
        }
        describe(window.rootViewController)
        let text = (["key=\(window.isKeyWindow) hidden=\(window.isHidden) bounds=\(window.bounds) scene=\(String(describing: window.windowScene?.activationState))", "CONTROLLERS"] + controllers
            + ["VIEWS"] + viewLines + ["ACCESSIBILITY"] + axLines).joined(separator: "\n")
        XCTContext.runActivity(named: name) { activity in
            let tree = XCTAttachment(string: text)
            tree.name = name + " view and accessibility tree"
            tree.lifetime = .keepAlways
            activity.add(tree)
            let screenshot = XCTAttachment(image: windowImage(window))
            screenshot.name = name + " visible window"
            screenshot.lifetime = .keepAlways
            activity.add(screenshot)
        }
    }

    static func windowImage(_ window: UIWindow) -> UIImage {
        UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    static func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }

    static func presented(_ controller: UIViewController?) -> UIViewController? {
        guard let controller else { return nil }
        if let next = controller.presentedViewController { return presented(next) ?? next }
        return controller.children.compactMap { presented($0) }.last
    }
}

@MainActor
final class CustomSpacingMounted {
    let window: UIWindow
    let host: UIViewController
    let previousKey: UIWindow?
    private var closed = false
    init(window: UIWindow, host: UIViewController, previousKey: UIWindow?) {
        self.window = window; self.host = host; self.previousKey = previousKey
    }
    func close() async {
        guard !closed else { return }; closed = true
        if host.presentedViewController != nil {
            await withCheckedContinuation { continuation in host.dismiss(animated: false) { continuation.resume() } }
        }
        window.endEditing(true)
        // Finish any presentation transition before dismantling this host.
        // Do not close or reset windows belonging to another test or the app.
        for _ in 0..<20 {
            if host.transitionCoordinator == nil && !host.isBeingPresented && !host.isBeingDismissed { break }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        window.isHidden = true
        await Task.yield()
        try? await Task.sleep(nanoseconds: 20_000_000)
        window.rootViewController = nil
        await Task.yield()
        if let previousKey, !previousKey.isHidden, previousKey.rootViewController != nil {
            previousKey.makeKeyAndVisible()
        }
    }
}

@MainActor
private final class CustomSpacingHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); hasAppeared = true }
}

enum CustomSpacingNativeError: Error { case missingControl(String), didNotSettle }
#endif
