#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Exercise the actual scope sheet, including its constrained presentation.
/// These hosted checks do not stand in for physical iPad gestures.
@MainActor
final class TimeSignatureScopeGuidanceTests: XCTestCase {
    func testZeroCountAndSpanChoicesCallOnlyTheSelectedAction() async throws {
        for choice in ScopeChoice.allCases {
            let mounted = try await mount(width: regularWidth, textSize: .large)
            XCTAssertTrue(mounted.probe.events.isEmpty, "Presenting scope must not change the chart")
            let actions = try await scopeActions(in: mounted)
            assertNoOverlap(actions, in: mounted.window)
            let action = try XCTUnwrap(actions[choice])
            let visible = try await reveal(action, label: choice.label, in: mounted)
            assertReachable(visible, in: mounted)
            XCTAssertTrue(mounted.probe.events.isEmpty, "Reading or scrolling cannot apply a meter")
            try activate(visible)
            try await wait(mounted) { mounted.probe.events.count == 1 }
            XCTAssertEqual(mounted.probe.events, [choice == .count ? .count(0) : choice.event],
                "The zero-count choice applies only the selected measure; span choices use their own callbacks")
            try await wait(mounted) { mounted.host.presentedViewController == nil }
            await mounted.close()
        }
    }

    func testNarrowLargestTextKeepsEveryScopeChoiceReachableAndCancelDoesNotApply() async throws {
        let mounted = try await mount(width: 360, textSize: .accessibility5)
        XCTAssertTrue(mounted.probe.events.isEmpty)
        let actions = try await scopeActions(in: mounted)
        assertNoOverlap(actions, in: mounted.window)
        let scope = try XCTUnwrap(mounted.host.presentedViewController?.view)
        let scrolling = descendants(scope).compactMap { $0 as? UIScrollView }
            .filter { $0.contentSize.height > $0.bounds.height + 1 }
        XCTAssertFalse(scrolling.isEmpty,
            "The largest text size in a narrow constrained sheet needs a scrollable viewport")
        for choice in ScopeChoice.allCases {
            let action = try XCTUnwrap(actions[choice])
            let visible = try await reveal(action, label: choice.label, in: mounted)
            assertReachable(visible, in: mounted)
            XCTAssertTrue(mounted.probe.events.isEmpty)
            attach(mounted.window, name: "Narrow largest-text scope — \(choice.label)")
        }
        let cancel = try await button(label: "Cancel", in: mounted)
        assertReachable(cancel, in: mounted, requiresScrollViewport: false)
        try activate(cancel)
        try await wait(mounted) { mounted.host.presentedViewController == nil }
        XCTAssertTrue(mounted.probe.events.isEmpty, "Cancel cannot invoke any application callback")
        XCTAssertFalse(mounted.probe.isPresented)
        await mounted.close()
    }

    private var regularWidth: CGFloat {
        min(900, UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.coordinateSpace.bounds.width ?? 900)
    }

    private func mount(width: CGFloat, textSize: DynamicTypeSize) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let probe = ScopeProbe()
        let root = ScopePresentationHarness(probe: probe)
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.accessibilityEnabled, true)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: scene.coordinateSpace.bounds.origin,
            size: CGSize(width: width, height: scene.coordinateSpace.bounds.height))
        window.backgroundColor = .systemBackground
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, host: host, previous: previous, probe: probe)
        addTeardownBlock { @MainActor in await mounted.close() }
        try await wait(mounted) { host.view.window === window && window.isKeyWindow }
        probe.isPresented = true
        try await wait(mounted) {
            host.presentedViewController?.view.window === window
                && host.presentedViewController?.isBeingPresented == false
        }
        await settle(mounted.window)
        XCTAssertEqual(window.bounds.width, width, accuracy: 0.5)
        XCTAssertTrue(probe.events.isEmpty)
        return mounted
    }

    private func scopeActions(in mounted: Mounted) async throws -> [ScopeChoice: NativeAccessibilityLookup.Node] {
        var actions: [ScopeChoice: NativeAccessibilityLookup.Node] = [:]
        for choice in ScopeChoice.allCases { actions[choice] = try await button(label: choice.label, in: mounted) }
        return actions
    }

    private func button(label: String, in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            mounted.window.layoutIfNeeded()
            let scope = mounted.host.presentedViewController?.view ?? mounted.host.view!
            if let result = try NativeAccessibilityLookup.nodes(in: scope).first(where: {
                $0.isButton && $0.element.accessibilityLabel == label
            }) { return result }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(mounted.window, name: "Missing scope action — \(label)")
        XCTFail("Missing actual scope button: \(label)")
        throw ScopeFailure.didNotSettle
    }

    private func reveal(_ action: NativeAccessibilityLookup.Node, label: String,
                        in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        let scope = try XCTUnwrap(mounted.host.presentedViewController?.view)
        let frame = action.frame(in: mounted.window)
        for scroll in descendants(scope).compactMap({ $0 as? UIScrollView })
            where scroll.contentSize.height > scroll.bounds.height + 1 {
            scroll.scrollRectToVisible(mounted.window.convert(frame, to: scroll)
                .insetBy(dx: -2, dy: -2), animated: false)
        }
        await settle(mounted.window)
        return try await button(label: label, in: mounted)
    }

    private func assertReachable(_ action: NativeAccessibilityLookup.Node, in mounted: Mounted,
                                 requiresScrollViewport: Bool = true,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let frame = action.frame(in: mounted.window)
        XCTAssertTrue(action.isEnabled, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.width, 43.9, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.height, 43.9, file: file, line: line)
        XCTAssertTrue(mounted.window.bounds.insetBy(dx: -1, dy: -1).contains(frame),
            "Scope action must be inside the actual window: \(frame)", file: file, line: line)
        if requiresScrollViewport, let scope = mounted.host.presentedViewController?.view {
            let viewports = descendants(scope).compactMap { $0 as? UIScrollView }
                .map { $0.convert($0.bounds, to: mounted.window) }
            XCTAssertTrue(viewports.contains { $0.insetBy(dx: -1, dy: -1).contains(frame) },
                "The whole scope action must be revealed inside its scroll viewport", file: file, line: line)
        }
        XCTAssertNotNil(mounted.window.hitTest(CGPoint(x: frame.midX, y: frame.midY), with: nil),
            file: file, line: line)
    }

    private func assertNoOverlap(_ actions: [ScopeChoice: NativeAccessibilityLookup.Node], in window: UIWindow,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let frames = ScopeChoice.allCases.compactMap { actions[$0]?.frame(in: window) }
        for first in frames.indices {
            for second in frames.indices where second > first {
                XCTAssertFalse(frames[first].insetBy(dx: 1, dy: 1).intersects(frames[second].insetBy(dx: 1, dy: 1)),
                    "Distinct scope actions cannot overlap", file: file, line: line)
            }
        }
    }

    private func activate(_ action: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(action.isButton)
        XCTAssertTrue(action.isEnabled)
        if let button = action.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(action.element.accessibilityActivate()) }
    }

    private func wait(_ mounted: Mounted, until condition: () -> Bool) async throws {
        for _ in 0..<80 {
            mounted.window.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(mounted.window, name: "Scope sheet did not settle")
        XCTFail("Scope sheet did not settle")
        throw ScopeFailure.didNotSettle
    }

    private func settle(_ window: UIWindow) async {
        await Task.yield()
        window.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 100_000_000)
        window.layoutIfNeeded()
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    private func attach(_ window: UIWindow, name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }

    private enum ScopeFailure: Error { case didNotSettle }
    private enum ScopeEvent: Equatable { case count(Int), next, end }
    private enum ScopeChoice: CaseIterable, Hashable {
        case count, next, end
        var label: String {
            switch self {
            case .count: "Apply Measure Count"
            case .next: "To next time signature"
            case .end: "To end of piece"
            }
        }
        var event: ScopeEvent {
            switch self {
            case .count: .count(0)
            case .next: .next
            case .end: .end
            }
        }
    }

    @MainActor
    private final class ScopeProbe: ObservableObject {
        @Published var isPresented = false
        var events: [ScopeEvent] = []
    }

    private struct ScopePresentationHarness: View {
        @ObservedObject var probe: ScopeProbe
        var body: some View {
            Color.clear.sheet(isPresented: $probe.isPresented) {
                TimeSignatureScopeSheetView(meter: Meter(numerator: 7, denominator: 8),
                    onApplyCount: { probe.events.append(.count($0)) },
                    onApplyToEndOfPiece: { probe.events.append(.end) },
                    onApplyToNextTimeSignature: { probe.events.append(.next) })
            }
        }
    }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let host: UIViewController
        let previous: UIWindow?
        let probe: ScopeProbe
        private var isClosed = false
        init(window: UIWindow, host: UIViewController, previous: UIWindow?, probe: ScopeProbe) {
            self.window = window; self.host = host; self.previous = previous; self.probe = probe
        }
        func close() async {
            guard !isClosed else { return }
            isClosed = true
            if host.presentedViewController != nil {
                await withCheckedContinuation { continuation in
                    host.dismiss(animated: false) { continuation.resume() }
                }
            }
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKeyAndVisible()
        }
    }
}
#endif
