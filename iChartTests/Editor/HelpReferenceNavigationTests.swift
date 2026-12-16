#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Uses the shipping Help page and its real SwiftUI buttons/native query field.
/// Catalog strings supply navigation targets, not a second copy of the guide.
@MainActor
final class HelpReferenceNavigationTests: XCTestCase {
    func testProductionReferenceSectionsExpandCollapseAndRemainReachable() async throws {
        try await assertProductionNavigation(configuration: .regular)
    }

    func testProductionReferenceSectionsRemainReachableAt360Points() async throws {
        try await assertProductionNavigation(configuration: .narrow)
    }

    func testProductionReferenceSectionsRemainReachableAtLargestAccessibilityText() async throws {
        try await assertProductionNavigation(configuration: .largeText)
    }

    func testFirstSearchFiltersTitleBodyAndBulletsAndClearRestoresNavigation() async throws {
        try await assertSearch(configuration: .regular)
    }

    func testFirstSearchAndClearKeepTheSameInputAt360Points() async throws {
        try await assertSearch(configuration: .narrow)
    }

    func testFirstSearchAndClearRemainReachableAtLargestAccessibilityText() async throws {
        try await assertSearch(configuration: .largeText)
    }

    func testChangingHelpTopicsDoesNotCarryAHiddenSearchIntoAnotherArticle() async throws {
        try await assertTopicNavigation(configuration: .regular)
    }

    func testChangingHelpTopicsResetsTheRealDetailAt360Points() async throws {
        try await assertTopicNavigation(configuration: .narrow)
    }

    func testChangingHelpTopicsKeepsArticlesReachableAtLargestAccessibilityText() async throws {
        try await assertTopicNavigation(configuration: .largeText)
    }

    private func assertProductionNavigation(configuration: Configuration) async throws {
        let sections = IChartHelpArticleSection.sections(for: .howTo)
        XCTAssertFalse(sections.isEmpty)
        XCTAssertEqual(Set(sections.map(\.id)).count, sections.count,
            "Each article needs a unique navigation identity.")
        let mounted = try await mount(sections: sections, configuration: configuration)
        defer { mounted.close() }

        for section in sections {
            let identifier = "help-section-\(section.id)"
            let contentIdentifier = "help-section-content-\(section.id)"
            let header = try await reveal(identifier, in: mounted, button: true)
            XCTAssertTrue(header.isEnabled, section.id)
            assertContainedHorizontally(header.frame(in: mounted.window), in: mounted.viewport)
            // Determine the state from the reachable section button, not an
            // offscreen content node that SwiftUI may not materialize yet.
            if header.element.accessibilityHint == "Expand section" {
                try activate(header)
            } else {
                XCTAssertEqual(header.element.accessibilityHint, "Collapse section", section.id)
            }
            _ = try await reveal(contentIdentifier, in: mounted)
            if section.id == "editor-edit-checkpoint" {
                // Accessibility sees the new rows before the previous topic
                // has finished fading. Capture the settled reading layout.
                try await Task.sleep(nanoseconds: 350_000_000)
                let first = try XCTUnwrap(section.bullets.first)
                let row = try await reveal(label: first, in: mounted)
                assertContainedHorizontally(row.frame(in: mounted.window), in: mounted.viewport)
                attach(mounted, name: "How To expanded steps \(configuration.name)")
            }

            // The final instruction must be available after a single article
            // expansion, without discovering another nested disclosure group.
            if let lastInstruction = section.bullets.last {
                let instruction = try await reveal(label: lastInstruction, in: mounted)
                assertContainedHorizontally(instruction.frame(in: mounted.window), in: mounted.viewport)
            }

            try activate(await reveal(identifier, in: mounted, button: true))
            try await waitUntil(in: mounted) {
                try !self.hasNode(contentIdentifier, in: mounted)
            }
        }

        mounted.scroll.setContentOffset(.zero, animated: false)
        let search = try await queryField(in: mounted)
        XCTAssertEqual(search.text ?? "", "", "Reading articles must not seed a query.")
        attach(mounted, name: "Help article navigation \(configuration.name)")
    }

    private func assertTopicNavigation(configuration: Configuration) async throws {
        // This host changes only the selected topic. The production detail
        // must own its page identity/reset; the fixture supplies no .id or
        // query/expansion state and cannot repair the regression itself.
        let mounted = try await mount(content: AnyView(HelpTopicNavigationHarness()), configuration: configuration)
        defer { mounted.close() }
        _ = try await reveal("help-search", in: mounted)
        var field = try await queryField(in: mounted)
        field.requestKeyboard()
        try await waitUntil(in: mounted) { field.isFirstResponder }
        field.insertText("not-a-matching-help-topic")
        _ = try await reveal("help-search-empty", in: mounted)

        let diagnosticConsent = IChartStorageNamespace.defaults.string(forKey: IChartTelemetryConsentStore.preferenceKey)
        for topic in [IChartHelpTopic.faq, .legal, .userPolicy, .contactUs, .tutorial, .howTo] {
            let topicButton = try await fixedTopicButton(topic, in: mounted)
            try activate(topicButton)
            let sections = IChartHelpArticleSection.sections(for: topic)
            if topic == .tutorial {
                _ = try await reveal(label: "Start Quick Start", in: mounted)
                let start = try XCTUnwrap(NativeAccessibilityLookup.nodes(in: mounted.host.view).first {
                    $0.isButton && $0.element.accessibilityLabel == "Start Quick Start"
                })
                XCTAssertFalse(start.isEnabled, "An unavailable practice chart must not be created by reading Help")
                XCTAssertFalse(try hasNode("help-search-empty", in: mounted))
                continue
            }
            let first = try XCTUnwrap(sections.first)
            let header = try await reveal("help-section-\(first.id)", in: mounted, button: true)
            XCTAssertTrue(header.isEnabled)
            XCTAssertFalse(try hasNode("help-search-empty", in: mounted),
                "Switching to \(topic.title) must not retain another topic's filter.")
            _ = try await reveal("help-section-content-\(first.id)", in: mounted)
            if let finalInstruction = first.bullets.last {
                _ = try await reveal(label: finalInstruction, in: mounted)
            }

            if topic == .faq || topic == .howTo {
                _ = try await reveal("help-search", in: mounted)
                field = try await queryField(in: mounted)
                XCTAssertEqual(field.text ?? "", "", "Each newly selected searchable topic starts unfiltered.")
                if topic == .faq {
                    // Carry a second real query into a topic without a search
                    // field/Clear button, the original hidden-filter failure.
                    field.requestKeyboard()
                    try await waitUntil(in: mounted) { field.isFirstResponder }
                    field.insertText("another-unmatched-help-query")
                    _ = try await reveal("help-search-empty", in: mounted)
                }
            } else {
                XCTAssertFalse(descendants(mounted.host.view).contains {
                    ($0 as? IChartTypedUITextField)?.accessibilityIdentifier == "help-search"
                }, "Policy-only topics do not expose a stale search input.")
            }
        }
        XCTAssertEqual(IChartStorageNamespace.defaults.string(forKey: IChartTelemetryConsentStore.preferenceKey),
                       diagnosticConsent, "Reading all Help topics must not opt into diagnostic sharing")
        attach(mounted, name: "Help topic switching \(configuration.name)")
    }

    private func assertSearch(configuration: Configuration) async throws {
        // Distinct tokens distinguish title, introduction and instruction
        // matching. No production sentence is duplicated by this fixture.
        let sections = [
            IChartHelpArticleSection(id: "title-match", title: "Copper heading",
                systemImageName: "music.note", body: "A short introduction.",
                bullets: ["The first article's final instruction."]),
            IChartHelpArticleSection(id: "body-match", title: "Second article",
                systemImageName: "doc.text", body: "Saffron belongs in the introduction.",
                bullets: ["The second article's final instruction."]),
            IChartHelpArticleSection(id: "bullet-match", title: "Third article",
                systemImageName: "list.number", body: "A different introduction.",
                bullets: ["Find cobalt in this instruction."])
        ]
        let mounted = try await mount(sections: sections, configuration: configuration)
        defer { mounted.close() }
        _ = try await reveal("help-search", in: mounted)
        let field = try await queryField(in: mounted)
        let initialSize = field.bounds.size
        XCTAssertFalse(field.isFirstResponder)
        XCTAssertEqual(field.text ?? "", "")
        field.requestKeyboard()
        try await waitUntil(in: mounted) { field.isFirstResponder }
        XCTAssertEqual(field.text ?? "", "", "The first focus action must not add a dot or query.")
        field.insertText("COPPER")
        try await assertOnlyMatch("title-match", field: field, in: mounted)

        for (query, identifier) in [("saffron", "body-match"), ("cobalt", "bullet-match")] {
            replaceQuery(query, in: field)
            try await assertOnlyMatch(identifier, field: field, in: mounted)
            XCTAssertEqual(field.bounds.size.width, initialSize.width, accuracy: 0.5,
                "Filtering must not resize the query field.")
            XCTAssertEqual(field.bounds.size.height, initialSize.height, accuracy: 0.5)
        }

        replaceQuery("no-matching-help-topic", in: field)
        _ = try await reveal("help-search-empty", in: mounted)
        XCTAssertEqual(try sectionButtonIDs(in: mounted), [],
            "An empty search must not leave unrelated article buttons behind.")
        let inputAtNoResults = try await queryField(in: mounted)
        XCTAssertTrue(inputAtNoResults === field)
        XCTAssertTrue(field.isFirstResponder)

        try activate(await reveal("help-clear-search", in: mounted, button: true))
        try await waitUntil(in: mounted) {
            guard field.text == "" else { return false }
            return try !self.hasNode("help-search-empty", in: mounted)
        }
        let inputAfterClear = try await queryField(in: mounted)
        XCTAssertTrue(inputAfterClear === field,
            "Clearing a query keeps the original native input rather than replacing it.")
        _ = field.resignFirstResponder()
        for section in sections {
            _ = try await reveal("help-section-\(section.id)", in: mounted, button: true)
        }
        attach(mounted, name: "Help search and clear \(configuration.name)")
    }

    private func assertOnlyMatch(_ id: String, field: IChartTypedUITextField,
                                 in mounted: Mounted) async throws {
        try await waitUntil(in: mounted) {
            try self.sectionButtonIDs(in: mounted) == ["help-section-\(id)"]
        }
        let content = try await reveal("help-section-content-\(id)", in: mounted)
        assertContainedHorizontally(content.frame(in: mounted.window), in: mounted.viewport)
        let inputAfterFiltering = try await queryField(in: mounted)
        XCTAssertTrue(inputAfterFiltering === field,
            "Changing the result set keeps the focused UIKit input instance.")
        XCTAssertTrue(field.isFirstResponder)
    }

    private func replaceQuery(_ text: String, in field: IChartTypedUITextField) {
        field.text = text
        field.sendActions(for: .editingChanged)
    }

    private func sectionButtonIDs(in mounted: Mounted) throws -> Set<String> {
        Set(try NativeAccessibilityLookup.nodes(in: mounted.host.view)
            .filter { $0.isButton }
            .compactMap(\.identifier)
            .filter { $0.hasPrefix("help-section-") && !$0.hasPrefix("help-section-content-") })
    }

    private func queryField(in mounted: Mounted) async throws -> IChartTypedUITextField {
        for _ in 0..<40 {
            mounted.window.layoutIfNeeded()
            if let field = descendants(mounted.host.view).compactMap({ $0 as? IChartTypedUITextField })
                .first(where: { $0.accessibilityIdentifier == "help-search" }) { return field }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        XCTFail("The shipping Help search input must be mounted.")
        throw HelpFailure.missingElement
    }

    private func hasNode(_ identifier: String, in mounted: Mounted) throws -> Bool {
        try NativeAccessibilityLookup.nodes(in: mounted.host.view).contains { $0.identifier == identifier }
    }

    private func fixedTopicButton(_ topic: IChartHelpTopic,
                                  in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<40 {
            mounted.window.layoutIfNeeded()
            if let node = try NativeAccessibilityLookup.nodes(in: mounted.host.view).first(where: {
                $0.identifier == "help-test-topic-\(topic.id)" && $0.isButton
            }) {
                XCTAssertTrue(mounted.hostViewport.insetBy(dx: -1, dy: -1).contains(node.frame(in: mounted.window)))
                return node
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("The fixture's topic switch must remain outside the article scroll.")
        throw HelpFailure.missingElement
    }

    private func reveal(_ identifier: String, in mounted: Mounted,
                        button: Bool = false) async throws -> NativeAccessibilityLookup.Node {
        try await reveal(in: mounted, target: identifier) { $0.identifier == identifier && (!button || $0.isButton) }
    }

    private func reveal(label: String, in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        try await reveal(in: mounted, target: "instruction: \(label)") { $0.element.accessibilityLabel == label }
    }

    private func reveal(in mounted: Mounted, target: String,
                        matching predicate: (NativeAccessibilityLookup.Node) -> Bool) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<100 {
            mounted.window.layoutIfNeeded()
            let viewport = mounted.viewport
            if let node = try NativeAccessibilityLookup.nodes(in: mounted.host.view).first(where: predicate) {
                let frame = node.frame(in: mounted.window)
                let readableViewport = viewport.insetBy(dx: 0, dy: 8)
                // Scrolling can repair vertical position only. Test horizontal
                // containment separately so a wide control reports its actual
                // bounds instead of spinning as an unidentified missing target.
                let canReach = node.isButton && frame.height <= readableViewport.height
                    ? frame.minY >= readableViewport.minY && frame.maxY <= readableViewport.maxY
                    : !frame.intersection(readableViewport).isEmpty
                if !frame.isEmpty, canReach {
                    assertContainedHorizontally(frame, in: viewport)
                    return node
                }
                let displacement = frame.minY - viewport.minY - 12
                setOffset(mounted.scroll.contentOffset.y + displacement, in: mounted)
            } else {
                let previous = mounted.scroll.contentOffset.y
                setOffset(previous + max(60, viewport.height * 0.65), in: mounted)
                if abs(mounted.scroll.contentOffset.y - previous) < 0.5 {
                    setOffset(0, in: mounted)
                }
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        attach(mounted, name: "Missing Help target \(target.prefix(90))")
        let found = try NativeAccessibilityLookup.nodes(in: mounted.host.view).compactMap { node -> String? in
            guard let identifier = node.identifier, identifier.hasPrefix("help-") else { return nil }
            return "\(identifier): \(node.frame(in: mounted.window))"
        }
        let attachment = XCTAttachment(string: "Target: \(target)\nOffset: \(mounted.scroll.contentOffset)\nContent: \(mounted.scroll.contentSize)\nViewport: \(mounted.viewport)\n\(found.joined(separator: "\n"))")
        attachment.name = "Help reachability diagnostic"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTFail("Help target '\(target)' did not become reachable by scrolling (offset \(mounted.scroll.contentOffset)).")
        throw HelpFailure.missingElement
    }

    private func setOffset(_ y: CGFloat, in mounted: Mounted) {
        let minimum = -mounted.scroll.adjustedContentInset.top
        let maximum = max(minimum, mounted.scroll.contentSize.height - mounted.scroll.bounds.height
            + mounted.scroll.adjustedContentInset.bottom)
        mounted.scroll.setContentOffset(CGPoint(x: 0, y: min(maximum, max(minimum, y))), animated: false)
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
    }

    private func waitUntil(in mounted: Mounted, condition: () throws -> Bool) async throws {
        for _ in 0..<50 {
            mounted.window.layoutIfNeeded()
            if try condition() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(try condition())
    }

    private func mount(sections: [IChartHelpArticleSection], configuration: Configuration) async throws -> Mounted {
        let page = ScrollView {
            IChartHelpArticlePage(topic: .howTo, theme: IChartHomeTheme(mode: .light), sections: sections)
                .padding(12)
        }
        return try await mount(content: AnyView(page), configuration: configuration)
    }

    private func mount(content: AnyView, configuration: Configuration) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let container = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = container
        let page = content
        .environment(\.sizeCategory, configuration.category)
        .environment(\.accessibilityEnabled, true)
        let host = UIHostingController(rootView: AnyView(page))
        container.addChild(host)
        host.view.frame = CGRect(x: 18, y: 54,
            width: min(configuration.width, window.bounds.width - 36),
            height: min(configuration.height, window.bounds.height - 108))
        container.view.addSubview(host.view)
        host.didMove(toParent: container)
        window.makeKeyAndVisible()
        for _ in 0..<40 {
            window.layoutIfNeeded()
            if host.view.window === window, descendants(host.view).contains(where: { $0 is UIScrollView }) { break }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        let scroll = try XCTUnwrap(descendants(host.view).compactMap { $0 as? UIScrollView }
            .max { $0.bounds.height < $1.bounds.height })
        let mounted = Mounted(window: window, host: host, scroll: scroll, previousWindow: previous)
        addTeardownBlock { @MainActor in mounted.close() }
        try await Task.sleep(nanoseconds: 80_000_000)
        window.layoutIfNeeded()
        XCTAssertEqual(mounted.viewport.width, min(configuration.width, window.bounds.width - 36), accuracy: 0.5)
        return mounted
    }

    private func assertContainedHorizontally(_ frame: CGRect, in viewport: CGRect,
                                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(frame.origin.x.isFinite && frame.origin.y.isFinite && frame.width.isFinite && frame.height.isFinite,
            file: file, line: line)
        XCTAssertGreaterThan(frame.width, 0, file: file, line: line)
        XCTAssertGreaterThan(frame.height, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minX, viewport.minX - 1, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, viewport.maxX + 1, file: file, line: line)
    }

    private func descendants(_ root: UIView) -> [UIView] { [root] + root.subviews.flatMap(descendants) }

    private func attach(_ mounted: Mounted, name: String) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: mounted.window.bounds.size, format: format).image { _ in
            mounted.window.drawHierarchy(in: mounted.window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private struct Configuration {
        let name: String
        let width: CGFloat
        let height: CGFloat
        let category: ContentSizeCategory
        static let regular = Self(name: "regular", width: 820, height: 900, category: .large)
        static let narrow = Self(name: "360 points", width: 360, height: 620, category: .large)
        static let largeText = Self(name: "largest accessibility text", width: 360, height: 460,
            category: .accessibilityExtraExtraExtraLarge)
    }

    private enum HelpFailure: Error { case missingElement }

    private struct HelpTopicNavigationHarness: View {
        @State private var topic = IChartHelpTopic.howTo

        var body: some View {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(IChartHelpTopic.allCases) { choice in
                        Button(choice.title) { topic = choice }
                            // Fixed-size fixture controls leave the product
                            // detail itself at the requested Dynamic Type size.
                            .font(.system(size: 12))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .accessibilityIdentifier("help-test-topic-\(choice.id)")
                    }
                }
                ScrollView {
                    IChartHelpTopicDetail(topic: topic, theme: IChartHomeTheme(mode: .light),
                        canStartGuidedTour: false, onStartGuidedTour: {})
                        .padding(12)
                }
            }
        }
    }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let host: UIHostingController<AnyView>
        let scroll: UIScrollView
        let previousWindow: UIWindow?
        private var isClosed = false
        var hostViewport: CGRect { host.view.convert(host.view.bounds, to: window) }
        var viewport: CGRect { scroll.convert(scroll.bounds, to: window).intersection(hostViewport) }

        init(window: UIWindow, host: UIHostingController<AnyView>, scroll: UIScrollView, previousWindow: UIWindow?) {
            self.window = window
            self.host = host
            self.scroll = scroll
            self.previousWindow = previousWindow
        }

        func close() {
            guard !isClosed else { return }
            isClosed = true
            window.endEditing(true)
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKey()
        }
    }
}
#endif
