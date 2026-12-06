#if canImport(UIKit) && canImport(PDFKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Normal title-menu activation, separate from a directly hosted sheet.
@MainActor
final class CustomSystemSpacingNavigationTests: XCTestCase {
    func testTitleMenuCustomSpacingPreviewsWithoutMutationCancelsAndApplies() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width in [CGFloat(900), 420] {
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
                let original = try CustomSpacingNativeSupport.chart(style: style, rows: 2)
                let store = ChartLibraryStore(charts: [original], selectedChartID: original.id,
                    repository: FileChartRepository(url: directory.appendingPathComponent("library-state.json")))
                let binding = try XCTUnwrap(store.editorBinding(for: original.id))
                let root = NavigationStack {
                    EditorView(chart: binding,
                        chordInkUserCorrectionMemoryStore: .init(url: directory.appendingPathComponent("corrections.json")),
                        initialCanvasMode: .browse, recognizesChordInk: false)
                }
                .environmentObject(store)
                .environmentObject(IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("PDF Library")))
                let mounted = try await CustomSpacingNativeSupport.mount(root, width: width)
                addTeardownBlock { @MainActor in await mounted.close() }

                try await openCustom(in: mounted.window)
                XCTAssertEqual(binding.wrappedValue, original)
                try await CustomSpacingNativeSupport.adjustSlider(in: mounted.window)
                XCTAssertEqual(binding.wrappedValue, original, "A slider in the normal menu flow is still a draft")
                try CustomSpacingNativeSupport.activate(try await CustomSpacingNativeSupport.node("custom-spacing-cancel", in: mounted.window))
                try await CustomSpacingNativeSupport.wait(mounted.window) {
                    CustomSpacingNativeSupport.presented(mounted.host) == nil
                }
                XCTAssertEqual(binding.wrappedValue, original)

                try await openCustom(in: mounted.window)
                XCTAssertEqual(binding.wrappedValue, original, "Cancel cannot activate Custom or retain the discarded slider value")
                try await CustomSpacingNativeSupport.adjustSlider(in: mounted.window)
                XCTAssertEqual(binding.wrappedValue, original)
                try CustomSpacingNativeSupport.activate(try await CustomSpacingNativeSupport.node("custom-spacing-apply", in: mounted.window))
                try await CustomSpacingNativeSupport.wait(mounted.window) {
                    binding.wrappedValue.customSystemSpacingScale != nil
                        && CustomSpacingNativeSupport.presented(mounted.host) == nil
                        && !((try? NativeAccessibilityLookup.nodes(in: mounted.window).contains {
                            $0.element.accessibilityLabel == "Updating system spacing..."
                        }) ?? true)
                }
                let changed = binding.wrappedValue
                XCTAssertEqual(changed.staffSystemDensity, original.staffSystemDensity)
                XCTAssertEqual(changed.measures, original.measures)
                XCTAssertEqual(changed.pageHandwrittenNotationData, original.pageHandwrittenNotationData)
                XCTAssertEqual(changed.title, original.title)
                let image = XCTAttachment(image: CustomSpacingNativeSupport.windowImage(mounted.window))
                image.name = "Custom spacing applied through title menu \(style.rawValue) width\(Int(width))"
                image.lifetime = .keepAlways
                add(image)

                try CustomSpacingNativeSupport.activate(try await menuRow("editor-document-settings", in: mounted.window))
                try CustomSpacingNativeSupport.activate(try await menuRow("document-settings-spacing", in: mounted.window))
                let selected = try await menuRow("document-settings-spacing-custom", in: mounted.window)
                XCTAssertTrue(selected.element.accessibilityTraits.contains(.selected))
                await mounted.close()
            }
        }
    }

    private func openCustom(in window: UIWindow) async throws {
        try await CustomSpacingNativeSupport.wait(window) {
            CustomSpacingNativeSupport.presented(window.rootViewController) == nil
        }
        try CustomSpacingNativeSupport.activate(try await menuRow("editor-document-settings", in: window))
        try CustomSpacingNativeSupport.activate(try await menuRow("document-settings-spacing", in: window))
        try CustomSpacingNativeSupport.activate(try await menuRow("document-settings-spacing-custom", in: window))
        _ = try await CustomSpacingNativeSupport.node("custom-spacing-slider", in: window)
        _ = try await CustomSpacingNativeSupport.node("custom-spacing-cancel", in: window)
        _ = try await CustomSpacingNativeSupport.node("custom-spacing-apply", in: window)
    }

    private func menuRow(_ identifier: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        // SwiftUI's popover AX provider materializes only viewport rows. Move
        // the real presented menu before requiring its offscreen target node.
        for _ in 0..<16 {
            window.layoutIfNeeded()
            let exists = try NativeAccessibilityLookup.nodes(in: window).contains { $0.identifier == identifier }
            if exists { break }
            if let panel = CustomSpacingNativeSupport.presented(window.rootViewController)?.view {
                let scrolls = ([panel] + CustomSpacingNativeSupport.descendants(panel)).compactMap { $0 as? UIScrollView }
                    .filter { !$0.isHidden && $0.alpha > 0 && $0.bounds.height > 0
                        && $0.contentSize.height > $0.bounds.height + 1 }
                for scroll in scrolls {
                    let maximum = max(-scroll.adjustedContentInset.top,
                        scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
                    let next = min(maximum, scroll.contentOffset.y + max(60, scroll.bounds.height * 0.6))
                    if next > scroll.contentOffset.y + 0.5 {
                        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: next), animated: false)
                    }
                }
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let found = try await CustomSpacingNativeSupport.node(identifier, in: window)
        if let panel = CustomSpacingNativeSupport.presented(window.rootViewController)?.view {
            for scroll in CustomSpacingNativeSupport.descendants(panel).compactMap({ $0 as? UIScrollView })
                where scroll.contentSize.height > scroll.bounds.height {
                scroll.scrollRectToVisible(window.convert(found.frame(in: window), to: scroll).insetBy(dx: 0, dy: -4), animated: false)
            }
        }
        window.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 20_000_000)
        let visible = try await CustomSpacingNativeSupport.node(identifier, in: window)
        CustomSpacingNativeSupport.assertVisible(visible, in: window)
        XCTAssertGreaterThanOrEqual(visible.frame(in: window).height, 44)
        if let panel = CustomSpacingNativeSupport.presented(window.rootViewController)?.view {
            for scroll in ([panel] + CustomSpacingNativeSupport.descendants(panel)).compactMap({ $0 as? UIScrollView })
                where scroll.contentSize.height > scroll.bounds.height {
                let frame = window.convert(visible.frame(in: window), to: scroll)
                XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(frame),
                    "The exact target must be inside the actual menu viewport before activation")
            }
        }
        return visible
    }
}
#endif
