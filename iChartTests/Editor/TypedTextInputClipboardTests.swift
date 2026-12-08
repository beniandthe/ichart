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
        for policy in [IChartTextInputPolicy.keyboardOnly, .keyboardAndScribble] {
            try await nativeClipboardRoundTrip(policy: policy)
        }
    }

    private func nativeClipboardRoundTrip(policy: IChartTextInputPolicy) async throws {
        // Preserve existing clipboard data privately. Never attach, print or
        // include it in an equality assertion's failure description.
        let previousClipboardItems = UIPasteboard.general.items
        defer { UIPasteboard.general.items = previousClipboardItems }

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
        let changeCountBeforeCopy = UIPasteboard.general.changeCount
        field.copy(nil)
        let copiedOwnedToken = await clipboardCondition {
            UIPasteboard.general.changeCount > changeCountBeforeCopy && UIPasteboard.general.string == token
        }
        XCTAssertTrue(copiedOwnedToken, "Public Copy must produce a fresh clipboard containing only the owned token")
        guard copiedOwnedToken else { return }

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
        let clipboardStillOwned = copiedOwnedToken && UIPasteboard.general.string == token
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

@MainActor
private final class ClipboardTextInputHost<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}
#endif
