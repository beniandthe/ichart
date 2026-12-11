#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Native edit-action coverage, independent of UI-driver Command-C dispatch
/// and edit-menu presentation. Clipboard payloads stay inside this test.
@MainActor
extension TypedTextInputTests {
    func testNativeSelectAllCopyPastePreservesOwnedTextBindingAndPolicy() async throws {
        try requireClipboardSimulator()
        for policy in [IChartTextInputPolicy.keyboardOnly, .keyboardAndScribble] {
            try await nativeClipboardRoundTrip(policy: policy)
        }
    }

    /// UIKit responder-chain dispatch after a sibling focus change. This is
    /// intentionally native routing evidence, not a UI-driver keyboard/menu test.
    func testResponderChainCopyAndPasteUsesTheCurrentFieldAndUpdatesItsBinding() async throws {
        try requireClipboardSimulator()
        let pasteboard = UIPasteboard.general
        var cleanupChange: Int?
        defer {
            if let cleanupChange, pasteboard.changeCount == cleanupChange { pasteboard.items = [] }
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previousWindow = scene.windows.first { $0.isKeyWindow }
        let model = ClipboardPairInputModel()
        let host = ClipboardTextInputHost(rootView: ClipboardPairInputHarness(model: model)
            .frame(width: min(420, max(200, scene.coordinateSpace.bounds.width - 40)), height: 120))
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKeyAndVisible()
        }
        var fields: [IChartTypedUITextField] = []
        let mounted = await clipboardCondition {
            window.layoutIfNeeded()
            fields = self.clipboardDescendants(host.view).compactMap { $0 as? IChartTypedUITextField }
            return host.hasAppeared && window.isKeyWindow && fields.count == 2
                && fields.allSatisfy { $0.window === window && !$0.bounds.isEmpty }
        }
        XCTAssertTrue(mounted, "Both bound controls must mount in the actual key window")
        guard mounted else { return }
        let source = try XCTUnwrap(fields.first { $0.accessibilityIdentifier == "native-clipboard-source" })
        let destination = try XCTUnwrap(fields.first { $0.accessibilityIdentifier == "native-clipboard-destination" })
        let sourceToken = "iChart-owned-source-" + UUID().uuidString
        let destinationToken = "iChart-owned-destination-" + UUID().uuidString
        let poisonToken = "iChart-owned-poison-" + UUID().uuidString
        source.requestKeyboard()
        let focusedSource = await clipboardCondition {
            source.isFirstResponder && !destination.isFirstResponder && model.sourceFocused
        }
        XCTAssertTrue(focusedSource)
        guard focusedSource else { return }
        source.insertText(sourceToken)
        let sourceBound = await clipboardCondition { source.text == sourceToken && model.source == sourceToken }
        XCTAssertTrue(sourceBound, "Source insertion must reach the representable binding without manual callbacks")
        guard sourceBound else { return }
        let beforePoison = pasteboard.changeCount
        pasteboard.setItems([["public.utf8-plain-text": poisonToken]], options: [
            .localOnly: true, .expirationDate: Date().addingTimeInterval(120)
        ])
        let beforeCopy = pasteboard.changeCount
        let poisoned = beforeCopy > beforePoison
        XCTAssertTrue(poisoned, "The test must write a fresh local-only owned sentinel before Copy")
        guard poisoned else { return }
        cleanupChange = beforeCopy
        XCTAssertTrue(UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.selectAll(_:)),
            to: nil, from: nil, for: nil), "Select All must route through the current UIKit responder")
        let selectedSource = await clipboardCondition { self.clipboardSelectionMatches(source, expected: sourceToken) }
        XCTAssertTrue(selectedSource)
        guard selectedSource else { return }
        XCTAssertTrue(UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.copy(_:)),
            to: nil, from: nil, for: nil), "Copy must route through the current UIKit responder")
        let copied = await clipboardCondition {
            UIPasteboard.general.changeCount > beforeCopy && UIPasteboard.general.string == sourceToken
        }
        XCTAssertTrue(copied, "Copy must replace the sentinel with this source token, not a previous clipboard token")
        guard copied else { return }
        let ownedCopyChange = pasteboard.changeCount
        cleanupChange = ownedCopyChange
        destination.requestKeyboard()
        let focusedDestination = await clipboardCondition {
            !source.isFirstResponder && destination.isFirstResponder && model.destinationFocused
        }
        XCTAssertTrue(focusedDestination, "The sibling focus transition must complete before editing the destination")
        guard focusedDestination else { return }
        destination.insertText(destinationToken)
        let destinationBound = await clipboardCondition {
            destination.text == destinationToken && model.destination == destinationToken && model.source == sourceToken
        }
        XCTAssertTrue(destinationBound, "Native input must update only the newly focused field and its binding")
        guard destinationBound else { return }
        XCTAssertTrue(UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.selectAll(_:)),
            to: nil, from: nil, for: nil))
        let selectedDestination = await clipboardCondition {
            self.clipboardSelectionMatches(destination, expected: destinationToken)
        }
        XCTAssertTrue(selectedDestination, "The active destination selection must not remain attached to its sibling")
        guard selectedDestination else { return }
        // Destination focus/input can publish further clipboard revisions.
        // Re-attest actual content identity after that preparation, retaining
        // the initial fresh Copy proof and never substituting a new token.
        let attestedChange = await attestNativeClipboard(pasteboard, expectedToken: sourceToken)
        XCTAssertNotNil(attestedChange,
            "The current clipboard must still contain the exact original source token at a stable revision")
        guard let attestedChange else { return }
        XCTAssertGreaterThanOrEqual(attestedChange, ownedCopyChange)
        guard attestedChange >= ownedCopyChange else { return }
        cleanupChange = attestedChange
        let clipboardStillOwned = pasteboard.changeCount == attestedChange
        XCTAssertTrue(clipboardStillOwned, "Never paste content changed after its exact owned-token attestation")
        guard clipboardStillOwned else { return }
        XCTAssertTrue(UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.paste(_:)),
            to: nil, from: nil, for: nil))
        let pasted = await clipboardCondition {
            destination.text == sourceToken && model.destination == sourceToken
                && source.text == sourceToken && model.source == sourceToken
        }
        XCTAssertTrue(pasted, "Responder-chain Paste must replace the selected destination and reach its SwiftUI binding")
        XCTAssertTrue(destination.isFirstResponder)
        XCTAssertFalse(source.isFirstResponder)
        XCTAssertTrue(window.isKeyWindow)
        XCTAssertEqual(source.inputPolicy, .keyboardAndScribble)
        XCTAssertEqual(destination.inputPolicy, .keyboardOnly)
    }

    private func nativeClipboardRoundTrip(policy: IChartTextInputPolicy) async throws {
        // The root-owned disposable Simulator is required. Never snapshot
        // unknown clipboard payloads, which can require cross-install consent.
        // Remove only our unchanged, proved-owned clipboard on completion.
        let pasteboard = UIPasteboard.general
        var cleanupChange: Int?
        defer {
            if let cleanupChange, pasteboard.changeCount == cleanupChange { pasteboard.items = [] }
        }

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previousWindow = scene.windows.first { $0.isKeyWindow }
        let model = ClipboardTextInputModel()
        let host = ClipboardTextInputHost(rootView: ClipboardTextInputHarness(model: model, policy: policy)
            .frame(width: min(420, max(200, scene.coordinateSpace.bounds.width - 40)), height: 52))
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKeyAndVisible()
        }

        var discovered: IChartTypedUITextField?
        let mounted = await clipboardCondition {
            window.layoutIfNeeded()
            discovered = self.clipboardDescendants(host.view).compactMap { $0 as? IChartTypedUITextField }.first
            return host.hasAppeared && window.isKeyWindow && discovered?.window === window
                && discovered?.bounds.isEmpty == false
        }
        XCTAssertTrue(mounted, "The native clipboard fixture must appear in its own key window")
        guard mounted else { return }
        let field = try XCTUnwrap(discovered)
        field.requestKeyboard()
        let focused = await clipboardCondition { field.isFirstResponder && window.isKeyWindow }
        XCTAssertTrue(focused, "Native edit actions require the actual first responder")
        guard focused else { return }
        let initialBounds = field.bounds
        let initialEditingRect = field.editingRect(forBounds: field.bounds)

        // A fresh nonce rules out a stale clipboard passing the Copy oracle.
        // Its value is never included in diagnostics or screenshots.
        let token = "iChart-native-copy-" + UUID().uuidString
        field.insertText(token)
        let inserted = await clipboardCondition { field.text == token && model.text == token }
        XCTAssertTrue(inserted, "Native insertion must reach both the field and its SwiftUI binding")
        guard inserted else { return }

        field.selectAll(nil)
        let selectedOwnedText = await clipboardCondition { self.clipboardSelectionMatches(field, expected: token) }
        XCTAssertTrue(selectedOwnedText, "Public Select All must select the complete test-owned token")
        guard selectedOwnedText else { return }
        let beforePoison = pasteboard.changeCount
        pasteboard.setItems([["public.utf8-plain-text": "iChart-owned-poison-" + UUID().uuidString]], options: [
            .localOnly: true, .expirationDate: Date().addingTimeInterval(120)
        ])
        let changeCountBeforeCopy = pasteboard.changeCount
        XCTAssertGreaterThan(changeCountBeforeCopy, beforePoison)
        guard changeCountBeforeCopy > beforePoison else { return }
        cleanupChange = changeCountBeforeCopy
        field.copy(nil)
        let copiedOwnedToken = await clipboardCondition {
            UIPasteboard.general.changeCount > changeCountBeforeCopy && UIPasteboard.general.string == token
        }
        XCTAssertTrue(copiedOwnedToken, "Public Copy must produce a fresh clipboard containing only the owned token")
        guard copiedOwnedToken else { return }
        let ownedCopyChange = pasteboard.changeCount
        cleanupChange = ownedCopyChange

        field.selectAll(nil)
        let selectedForReplacement = await clipboardCondition { self.clipboardSelectionMatches(field, expected: token) }
        XCTAssertTrue(selectedForReplacement, "Select All must still select the owned text before replacement")
        guard selectedForReplacement else { return }
        field.insertText("D7")
        let replaced = await clipboardCondition { field.text == "D7" && model.text == "D7" }
        XCTAssertTrue(replaced, "Native insertion must replace the selection in the field and binding")
        guard replaced else { return }

        field.selectAll(nil)
        let replacementSelected = await clipboardCondition { self.clipboardSelectionMatches(field, expected: "D7") }
        XCTAssertTrue(replacementSelected, "Select All must select the replacement before Paste")
        guard replacementSelected else { return }
        // Never paste if Copy failed or another producer replaced the owned
        // clipboard. Read only a Boolean, without exposing unknown contents.
        let clipboardStillOwned = copiedOwnedToken && pasteboard.changeCount == ownedCopyChange
        XCTAssertTrue(clipboardStillOwned, "Paste is permitted only while the clipboard still contains the test-owned token")
        guard clipboardStillOwned else { return }
        field.paste(nil)
        let pasted = await clipboardCondition { field.text == token && model.text == token }
        XCTAssertTrue(pasted, "Public Paste must restore the copied token in both the native field and binding")
        XCTAssertTrue(field.isFirstResponder, "Copy and Paste must preserve native editing focus")
        XCTAssertTrue(window.isKeyWindow)
        XCTAssertEqual(field.inputPolicy, policy)
        XCTAssertEqual(field.bounds, initialBounds)
        XCTAssertEqual(field.editingRect(forBounds: field.bounds), initialEditingRect)
        XCTAssertNil(field.inputView)
        XCTAssertFalse(field.isScribbleEnabled)
        if policy == .keyboardOnly {
            XCTAssertNil(field.rightView)
            XCTAssertEqual(field.rightViewMode, .never)
            XCTAssertFalse(field.inputModeControls.isDescendant(of: field))
        } else {
            XCTAssertTrue(field.rightView === field.inputModeControls,
                "The default dual-mode positive control keeps its existing input choices")
            XCTAssertEqual(field.rightViewMode, .always)
            XCTAssertFalse(field.inputModeControls.isHidden)
            XCTAssertTrue(field.keyboardModeButton.isSelected)
            XCTAssertFalse(field.scribbleModeButton.isSelected)
        }
    }

    private func attestNativeClipboard(_ pasteboard: UIPasteboard, expectedToken: String) async -> Int? {
        // UIPasteboard is NS_SWIFT_SENDABLE in the public SDK. A content read
        // may wait for OS consent, so it must not block the native test actor.
        // This test never authorizes an unknown producer or invokes a prompt.
        let deadline = Date().addingTimeInterval(2)
        var pendingRead: NativeClipboardAttestationRead?
        while Date() < deadline && !Task.isCancelled {
            if let result = pendingRead?.result {
                if result.matches, result.before == result.after,
                   pasteboard.changeCount == result.after {
                    return result.after
                }
                // Await the same exact content predicate as other native
                // binding/focus expectations. Do not rewrite or re-copy data
                // to make it true; asynchronous publication may still settle.
                pendingRead = nil
            }
            if pendingRead == nil {
                let read = NativeClipboardAttestationRead()
                pendingRead = read
                DispatchQueue.global(qos: .userInitiated).async {
                    let before = pasteboard.changeCount
                    let matches = pasteboard.string == expectedToken
                    let after = pasteboard.changeCount
                    read.complete(.init(before: before, after: after, matches: matches))
                }
            }
            // Exactly one worker may be in flight. A consent-blocked read is
            // never replaced with another worker or automatically authorized.
            try? await Task.sleep(for: .milliseconds(25))
        }
        // Synchronous OS reads cannot be cancelled. A late Boolean-only
        // completion has no callbacks or actions and can never trigger Paste.
        return nil
    }

    private func requireClipboardSimulator() throws {
        #if !targetEnvironment(simulator)
        XCTFail("Clipboard tests require the root-owned disposable Simulator before any clipboard access")
        throw NSError(domain: "TypedTextInputClipboardTests", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "A disposable Simulator is required"])
        #endif
    }

    private func clipboardSelectionMatches(_ field: UITextField, expected: String) -> Bool {
        guard let selection = field.selectedTextRange else { return false }
        return field.text(in: selection) == expected
    }

    private func clipboardCondition(_ predicate: () -> Bool) async -> Bool {
        for _ in 0..<40 {
            await Task.yield()
            if predicate() { return true }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return predicate()
    }

    private func clipboardDescendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + clipboardDescendants($0) }
    }
}

@MainActor
private final class ClipboardTextInputModel: ObservableObject {
    @Published var text = ""
    @Published var focused = false
}

private struct ClipboardTextInputHarness: View {
    @ObservedObject var model: ClipboardTextInputModel
    let policy: IChartTextInputPolicy
    var body: some View {
        IChartTypedTextField(placeholder: "Native clipboard fixture", text: $model.text,
            isFocused: $model.focused, inputPolicy: policy, compact: true)
    }
}

/// Only a Boolean and revision counts cross the worker boundary. No text
/// payload is retained in diagnostics or delivered back to the test actor.
private final class NativeClipboardAttestationRead: @unchecked Sendable {
    struct Result: Sendable {
        let before: Int
        let after: Int
        let matches: Bool
    }
    private let lock = NSLock()
    private var completed: Result?
    var result: Result? {
        lock.lock()
        defer { lock.unlock() }
        return completed
    }
    func complete(_ result: Result) {
        lock.lock()
        completed = result
        lock.unlock()
    }
}

@MainActor
private final class ClipboardPairInputModel: ObservableObject {
    @Published var source = ""
    @Published var destination = ""
    @Published var sourceFocused = false
    @Published var destinationFocused = false
}

private struct ClipboardPairInputHarness: View {
    @ObservedObject var model: ClipboardPairInputModel
    var body: some View {
        VStack {
            IChartTypedTextField(placeholder: "Source", text: $model.source,
                isFocused: $model.sourceFocused, accessibilityIdentifier: "native-clipboard-source",
                inputPolicy: .keyboardAndScribble, compact: true)
            IChartTypedTextField(placeholder: "Destination", text: $model.destination,
                isFocused: $model.destinationFocused, accessibilityIdentifier: "native-clipboard-destination",
                inputPolicy: .keyboardOnly, compact: true)
        }
    }
}

@MainActor
private final class ClipboardTextInputHost<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}
#endif
