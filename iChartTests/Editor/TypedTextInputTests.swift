#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class TypedTextInputTests: XCTestCase {
    func testKeyboardOnlyCompactFieldUsesNativeTextWidthAndAcceptsDirectKeyboardEditing() async throws {
        for width in [CGFloat(280), 820] {
            for textSize in [DynamicTypeSize.large, .accessibility3] {
                let model = TextFieldModel()
                model.inputPolicy = .keyboardOnly
                model.text = "Cmaj7"
                let host = UIHostingController(rootView: PolicyTextFieldHarness(model: model)
                    .environment(\.dynamicTypeSize, textSize).frame(width: width))
                let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 600))
                window.rootViewController = host
                window.makeKeyAndVisible()
                defer { window.endEditing(true); window.isHidden = true }
                var actual: IChartTypedUITextField?
                try await waitForInputUpdate {
                    host.view.layoutIfNeeded()
                    actual = self.descendants(host.view).compactMap { $0 as? IChartTypedUITextField }.first
                    return actual?.bounds.isEmpty == false
                }
                let field = try XCTUnwrap(actual)
                XCTAssertEqual(field.inputPolicy, .keyboardOnly)
                XCTAssertNil(field.rightView)
                XCTAssertEqual(field.rightViewMode, .never)
                XCTAssertFalse(field.inputModeControls.isDescendant(of: field))
                XCTAssertTrue(field.inputModeControls.isHidden)
                XCTAssertTrue(field.inputModeControls.accessibilityElementsHidden)
                XCTAssertEqual(field.bounds.width, width, accuracy: 1)
                XCTAssertGreaterThanOrEqual(field.bounds.height, 44)
                let font = try XCTUnwrap(field.font)
                XCTAssertLessThanOrEqual(field.bounds.height, max(44, ceil(font.lineHeight) + 17),
                    "Keyboard-only compact input keeps its single native line at larger text sizes")
                let native = UITextField(frame: field.bounds)
                native.font = field.font
                native.borderStyle = field.borderStyle
                native.clearButtonMode = .never
                XCTAssertEqual(field.editingRect(forBounds: field.bounds), native.editingRect(forBounds: native.bounds),
                    "Removing Scribble must reclaim the complete native editing rectangle")
                XCTAssertTrue(field.isEnabled)
                XCTAssertTrue(field.isUserInteractionEnabled)

                let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
                let point = CGPoint(x: field.bounds.maxX - 10, y: field.bounds.midY)
                field.scribbleModeButton.sendActions(for: .touchUpInside)
                field.prepareScribble(at: point)
                XCTAssertFalse(field.isFirstResponder, "A disallowed mode request must not open or arm input")
                XCTAssertFalse(field.isScribbleEnabled)
                XCTAssertFalse(field.isScribblePrepared)
                XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), false)
                try assertBodyTapEligible(in: field, at: point, touchType: .direct)
                try assertBodyTapEligible(in: field, at: point, touchType: .pencil)
                try dispatchDirectTap(to: field, at: point)
                try await waitForFocus(field)
                XCTAssertTrue(field.isFirstResponder)
                XCTAssertNil(field.inputView)
                XCTAssertEqual(model.keyboardRequests, 1)
                XCTAssertEqual(model.text, "Cmaj7", "The initiating tap cannot insert punctuation or replace the draft")
                try setSelection(1..<5, in: field)
                field.insertText("7")
                try await waitForInputUpdate { model.text == "C7" }
                XCTAssertEqual(field.text, "C7", "Native selection replacement remains available to keyboard input")
                XCTAssertEqual(field.returnKeyType, .search)
                XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), false)
                XCTAssertEqual(model.submitted, "C7")
                XCTAssertTrue(field.isFirstResponder, "The submit callback keeps its established focus behavior")
                XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), false)
            }
        }
    }

    func testFieldPolicyChangeDuringScribbleKeepsTheDraftSelectionAndEditingSession() async throws {
        let context = try XCTUnwrap(UITextInputContext.current())
        let priorExpectation = context.isPencilInputExpected
        let model = TextFieldModel()
        model.text = "Cmaj7 / E"
        let host = UIHostingController(rootView: PolicyTextFieldHarness(model: model).frame(width: 360))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.endEditing(true); window.isHidden = true; context.isPencilInputExpected = priorExpectation }
        var actual: IChartTypedUITextField?
        try await waitForInputUpdate {
            host.view.layoutIfNeeded()
            actual = self.descendants(host.view).compactMap { $0 as? IChartTypedUITextField }.first
            return actual?.bounds.isEmpty == false
        }
        let field = try XCTUnwrap(actual)
        XCTAssertEqual(field.inputPolicy, .keyboardAndScribble, "Existing Header/cue inputs retain their default policy")
        let typingAccessory = try XCTUnwrap(field.inputAccessoryView)
        let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        let point = CGPoint(x: 12, y: field.bounds.midY)
        field.scribbleModeButton.sendActions(for: .touchUpInside)
        field.prepareScribble(at: point)
        try await waitForFocus(field)
        XCTAssertTrue(field.isScribblePrepared)
        XCTAssertNotNil(field.inputView)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), true)
        try setSelection(1..<5, in: field)
        let session = TypedEditingSessionProbe(input: field)

        model.inputPolicy = .keyboardOnly
        try await waitForInputUpdate { field.inputPolicy == .keyboardOnly }
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertEqual(session.began, 0)
        XCTAssertEqual(session.ended, 0)
        XCTAssertEqual(field.text, "Cmaj7 / E")
        XCTAssertEqual(model.text, "Cmaj7 / E")
        try assertSelection(1..<5, in: field)
        XCTAssertNil(field.inputView)
        XCTAssertTrue(field.inputAccessoryView === typingAccessory)
        XCTAssertNil(field.rightView)
        XCTAssertFalse(field.inputModeControls.isDescendant(of: field))
        XCTAssertFalse(field.isScribbleEnabled)
        XCTAssertFalse(field.isScribblePrepared)
        XCTAssertFalse(context.isPencilInputExpected)
        scribble.delegate?.scribbleInteractionWillBeginWriting?(scribble)
        field.scribbleModeButton.sendActions(for: .touchUpInside)
        field.prepareScribble(at: point)
        XCTAssertFalse(context.isPencilInputExpected, "Rejected callbacks cannot restore handwriting intent")
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), false)
        try assertSelection(1..<5, in: field)

        model.inputPolicy = .keyboardAndScribble
        try await waitForInputUpdate { field.inputPolicy == .keyboardAndScribble && field.rightView != nil }
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertFalse(field.isScribbleEnabled, "Re-enabling the choice must keep Keyboard selected until requested")
        XCTAssertTrue(field.rightView === field.inputModeControls)
        XCTAssertFalse(field.inputModeControls.isHidden)
        XCTAssertFalse(field.inputModeControls.accessibilityElementsHidden)
        try assertSelection(1..<5, in: field)
        field.scribbleModeButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(field.isScribbleEnabled)
        XCTAssertNotNil(field.inputView)
        XCTAssertEqual(session.began, 0)
        XCTAssertEqual(session.ended, 0)
    }

    func testTextViewPolicyChangeDuringScribbleRestoresWidthAndKeepsNativeSelectionAndReturn() async throws {
        let context = try XCTUnwrap(UITextInputContext.current())
        let priorExpectation = context.isPencilInputExpected
        let model = TextViewModel()
        model.text = "Verse\nKeep this text"
        let host = UIHostingController(rootView: TextViewHarness(model: model).frame(width: 360))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.endEditing(true); window.isHidden = true; context.isPencilInputExpected = priorExpectation }
        var actual: IChartTypedUITextView?
        try await waitForInputUpdate {
            host.view.layoutIfNeeded()
            actual = self.descendants(host.view).compactMap { $0 as? IChartTypedUITextView }.first
            return actual?.bounds.isEmpty == false
        }
        let view = try XCTUnwrap(actual)
        XCTAssertEqual(view.inputPolicy, .keyboardAndScribble)
        let originalFrame = view.frame
        let typingAccessory = try XCTUnwrap(view.inputAccessoryView)
        let scribble = try XCTUnwrap(view.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        let point = CGPoint(x: 12, y: 12)
        view.scribbleModeButton.sendActions(for: .touchUpInside)
        view.prepareScribble(at: point)
        try await waitForInputUpdate { view.isFirstResponder }
        XCTAssertTrue(view.isScribblePrepared)
        try setSelection(0..<5, in: view)
        let session = TypedEditingSessionProbe(input: view)

        model.inputPolicy = .keyboardOnly
        try await waitForInputUpdate { view.inputPolicy == .keyboardOnly }
        view.layoutIfNeeded()
        XCTAssertEqual(view.frame, originalFrame)
        XCTAssertEqual(view.textContainerInset.right, 5)
        XCTAssertFalse(view.inputModeControls.isDescendant(of: view))
        XCTAssertTrue(view.inputModeControls.isHidden)
        XCTAssertNil(view.inputView)
        XCTAssertTrue(view.inputAccessoryView === typingAccessory)
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertTrue(view.isEditable)
        XCTAssertTrue(view.isSelectable)
        XCTAssertTrue(view.isUserInteractionEnabled)
        XCTAssertEqual(session.began, 0)
        XCTAssertEqual(session.ended, 0)
        XCTAssertEqual(model.text, "Verse\nKeep this text")
        try assertSelection(0..<5, in: view)
        view.prepareScribble(at: point)
        view.scribbleModeButton.sendActions(for: .touchUpInside)
        scribble.delegate?.scribbleInteractionWillBeginWriting?(scribble)
        XCTAssertFalse(view.isScribbleEnabled)
        XCTAssertFalse(context.isPencilInputExpected)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), false)
        view.insertText("Bridge")
        view.insertText("\n")
        try await waitForInputUpdate { model.text == "Bridge\n\nKeep this text" }
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertEqual(session.began, 0)
        XCTAssertEqual(session.ended, 0)

        model.inputPolicy = .keyboardAndScribble
        try await waitForInputUpdate { view.inputPolicy == .keyboardAndScribble }
        view.layoutIfNeeded()
        XCTAssertTrue(view.inputModeControls.isDescendant(of: view))
        XCTAssertEqual(view.textContainerInset.right, view.inputModeControls.intrinsicContentSize.width + 5)
        XCTAssertFalse(view.isScribbleEnabled)
        XCTAssertEqual(model.text, "Bridge\n\nKeep this text")

        model.inputPolicy = .keyboardOnly
        try await waitForInputUpdate { view.inputPolicy == .keyboardOnly }
        XCTAssertTrue(view.resignFirstResponder())
        let trailingPoint = CGPoint(x: view.bounds.maxX - 10, y: 12)
        try assertBodyTapEligible(in: view, at: trailingPoint, touchType: .direct)
        try assertBodyTapEligible(in: view, at: trailingPoint, touchType: .pencil)
        try dispatchDirectTap(to: view, at: trailingPoint)
        try await waitForInputUpdate { view.isFirstResponder }
        XCTAssertNil(view.inputView)
        XCTAssertFalse(view.isScribbleEnabled)
        XCTAssertEqual(view.text, "Bridge\n\nKeep this text")
    }

    func testKeyboardOnlyPolicyCannotArmOrFocusAnInactiveNativeInput() throws {
        let field = IChartTypedUITextField(frame: CGRect(x: 0, y: 0, width: 280, height: 44))
        let view = IChartTypedUITextView(frame: CGRect(x: 0, y: 0, width: 280, height: 100), textContainer: nil)
        field.text = "Keep field"
        view.text = "Keep view"
        field.scribbleModeButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(field.isScribbleEnabled)
        field.inputPolicy = .keyboardOnly
        view.inputPolicy = .keyboardOnly
        for input in [field as UIView, view as UIView] {
            XCTAssertFalse(input.isFirstResponder)
            XCTAssertTrue(input.isUserInteractionEnabled)
        }
        field.prepareScribble(at: CGPoint(x: 8, y: 8))
        view.prepareScribble(at: CGPoint(x: 8, y: 8))
        field.scribbleModeButton.sendActions(for: .touchUpInside)
        view.scribbleModeButton.sendActions(for: .touchUpInside)
        XCTAssertFalse(field.isScribbleEnabled)
        XCTAssertFalse(view.isScribbleEnabled)
        XCTAssertFalse(field.isFirstResponder)
        XCTAssertFalse(view.isFirstResponder)
        XCTAssertNil(field.inputView)
        XCTAssertNil(view.inputView)
        XCTAssertEqual(field.text, "Keep field")
        XCTAssertEqual(view.text, "Keep view")
    }

    func testDefaultDualModeFieldAcceptsFirstKeyboardActionAndKeepsFocusWhileSiblingChanges() async throws {
        let model = TextFieldModel()
        let host = UIHostingController(rootView: DualModeFieldHarness(model: model))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 1180))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()

        let field = try XCTUnwrap(descendants(host.view).compactMap { $0 as? IChartTypedUITextField }.first)
        let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        XCTAssertFalse(field.isFirstResponder)
        let writePoint = CGPoint(x: 10, y: 10)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), false)
        field.requestKeyboard()
        try await waitForFocus(field)
        XCTAssertTrue((field.text ?? "").isEmpty, "Focusing the generic dual-mode field must leave its text empty")
        field.insertText("Autumn.")
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertEqual(model.text, "Autumn.", "Intentional keyboard punctuation must reach the native text binding")
        XCTAssertEqual(field.returnKeyType, .search)
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), false)
        XCTAssertEqual(model.submitted, "Autumn.")
        XCTAssertTrue(field.isFirstResponder)

        XCTAssertTrue(field.resignFirstResponder())
        let originalSize = field.bounds.size
        field.scribbleModeButton.sendActions(for: .touchUpInside)
        try assertPencilTapIsEligible(in: field, at: writePoint)
        XCTAssertFalse(field.isFirstResponder)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), false)
        field.prepareScribble(at: writePoint)
        try await waitForFocus(field)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), true)
        XCTAssertNotNil(field.inputView, "Scribble must keep the software keyboard closed")
        XCTAssertEqual(model.text, "Autumn.", "The first Pencil tap prepares the field without editing its text")
        XCTAssertEqual(field.bounds.size, originalSize)

        field.keyboardModeButton.sendActions(for: .touchUpInside)
        try await waitForFocus(field)
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertNil(field.inputView)
        XCTAssertEqual(model.text, "Autumn.")
    }

    func testCompactDualModeFieldFitsOneLineInPortraitAndLandscapeAtDynamicTypeSizes() async throws {
        let draft = String(repeating: "A very long editable value ", count: 20)
        let portrait = CGSize(width: 260, height: 450)
        let landscape = CGSize(width: 450, height: 260)
        for viewport in [portrait, landscape] {
            let standard = try await compactFieldSize(viewport: viewport, textSize: .large, draft: draft)
            let accessibility = try await compactFieldSize(viewport: viewport, textSize: .accessibility5, draft: draft)
            XCTAssertEqual(standard.height, 44, accuracy: 1)
            XCTAssertGreaterThan(accessibility.height, standard.height, "The field must grow for larger accessibility text")
        }
    }

    private func compactFieldSize(viewport: CGSize, textSize: DynamicTypeSize, draft: String) async throws -> CGSize {
        let model = TextFieldModel()
        model.text = draft
        let host = UIHostingController(rootView: DualModeFieldHarness(model: model)
            .dynamicTypeSize(textSize)
            .frame(width: viewport.width, height: viewport.height, alignment: .top))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 1_180))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        var compactField: IChartTypedUITextField?
        for _ in 0..<20 {
            window.layoutIfNeeded()
            compactField = descendants(host.view).compactMap { $0 as? IChartTypedUITextField }.first
            if compactField?.bounds.isEmpty == false { break }
            try await Task.sleep(for: .milliseconds(25))
        }

        let field = try XCTUnwrap(compactField)
        field.layoutIfNeeded()
        let frame = field.convert(field.bounds, to: host.view)
        XCTAssertEqual(frame.width, viewport.width, accuracy: 1,
            "Long text must use the parent's width instead of expanding the field")
        XCTAssertEqual(field.text, draft)
        let font = try XCTUnwrap(field.font)
        XCTAssertLessThanOrEqual(frame.height, max(44, ceil(font.lineHeight) + 17),
            "The field's height must fit one editable line, not the parent height or the length of its text")
        assertModeButtons(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton,
            in: field, scribbleSelected: false)
        let editable = field.editingRect(forBounds: field.bounds)
        let controls = field.inputModeControls.convert(field.inputModeControls.bounds, to: field)
        XCTAssertGreaterThanOrEqual(editable.width, 70)
        XCTAssertLessThanOrEqual(editable.maxX, controls.minX + 1)
        XCTAssertTrue(field.bounds.insetBy(dx: -1, dy: -1).contains(controls))
        return frame.size
    }

    func testPencilScrollingStartsOutsideOwnedTextControls() throws {
        let scrollView = UIScrollView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        scrollView.contentSize = CGSize(width: 320, height: 1200)
        let content = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 1200))
        scrollView.addSubview(content)
        let field = IChartTypedUITextField(frame: CGRect(x: 40, y: 100, width: 240, height: 52))
        let textView = IChartTypedUITextView(frame: CGRect(x: 40, y: 300, width: 240, height: 120), textContainer: nil)
        content.addSubview(field)
        content.addSubview(textView)
        let marker = IChartTypedSheetScrollSupport.ScrollMarker()
        content.addSubview(marker)
        let originalTouchTypes = scrollView.panGestureRecognizer.allowedTouchTypes
        let originalDelegate = scrollView.panGestureRecognizer.delegate
        marker.configureScrollView()
        marker.configureScrollView()
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        XCTAssertFalse(scrollView.panGestureRecognizer.allowedTouchTypes.contains(pencil))
        XCTAssertEqual(scrollView.gestureRecognizers?.filter { $0 !== scrollView.panGestureRecognizer
            && $0.allowedTouchTypes == [pencil] }.count, 1, "Repeated updates cannot duplicate the Pencil scroll gesture")
        let scopedPencilPan = try XCTUnwrap(scrollView.gestureRecognizers?.first { $0 !== scrollView.panGestureRecognizer
            && $0.allowedTouchTypes == [pencil] })
        XCTAssertTrue(scrollView.panGestureRecognizer.delegate === originalDelegate,
                      "The built-in UIKit gesture delegate must remain untouched")
        XCTAssertFalse(IChartTypedSheetScrollSupport.ScrollMarker.allowsPencilScroll(at: CGPoint(x: 50, y: 110), in: scrollView))
        XCTAssertFalse(IChartTypedSheetScrollSupport.ScrollMarker.allowsPencilScroll(at: CGPoint(x: 50, y: 310), in: scrollView))
        XCTAssertTrue(IChartTypedSheetScrollSupport.ScrollMarker.allowsPencilScroll(at: CGPoint(x: 20, y: 110), in: scrollView))
        scrollView.contentOffset = CGPoint(x: 0, y: 240)
        XCTAssertFalse(IChartTypedSheetScrollSupport.ScrollMarker.allowsPencilScroll(at: CGPoint(x: 50, y: 310), in: scrollView),
                       "Field exclusion must follow the current scrolled coordinate space")
        XCTAssertTrue(IChartTypedSheetScrollSupport.ScrollMarker.allowsPencilScroll(at: CGPoint(x: 20, y: 310), in: scrollView))
        scrollView.isScrollEnabled = false
        marker.configureScrollView()
        XCTAssertFalse(scopedPencilPan.isEnabled, "Disabling scrolling must cancel the owned Pencil pan")
        XCTAssertFalse(IChartTypedSheetScrollSupport.ScrollMarker.allowsPencilScroll(at: CGPoint(x: 20, y: 310), in: scrollView))
        scrollView.isScrollEnabled = true
        marker.configureScrollView()
        XCTAssertTrue(scopedPencilPan.isEnabled)
        marker.detachScrollView()
        XCTAssertEqual(scrollView.panGestureRecognizer.allowedTouchTypes, originalTouchTypes)
        XCTAssertTrue(scrollView.panGestureRecognizer.delegate === originalDelegate)
    }

    func testRepeatedKeyboardRequestKeepsNativeDraftAndSelection() async throws {
        let context = try XCTUnwrap(UITextInputContext.current())
        let originalExpectation = context.isPencilInputExpected
        context.isPencilInputExpected = true
        let model = TextFieldModel()
        let host = UIHostingController(rootView: TextFieldHarness(model: model))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 1180))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            context.isPencilInputExpected = originalExpectation
        }
        host.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)
        let field = try XCTUnwrap(descendants(host.view).compactMap { $0 as? IChartTypedUITextField }.first)
        XCTAssertFalse(field.isFirstResponder)
        assertModeButtons(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton,
            in: field, scribbleSelected: false)
        field.requestKeyboard()
        try await waitForFocus(field)
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertFalse(context.isPencilInputExpected, "The action must convey keyboard intent, not only reissue focus")
        field.text = "Ebmaj7"
        field.sendActions(for: .editingChanged)
        let start = try XCTUnwrap(field.position(from: field.beginningOfDocument, offset: 2))
        field.selectedTextRange = field.textRange(from: start, to: start)
        let session = TypedEditingSessionProbe(input: field)
        field.requestKeyboard()
        try await waitForFocus(field)
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertEqual(session.ended, 0, "Reusing the keyboard action cannot dismiss and reopen the active editor")
        XCTAssertEqual(session.began, 0, "An active field must keep the same editing session")
        XCTAssertEqual(field.text, "Ebmaj7")
        let selection = try XCTUnwrap(field.selectedTextRange)
        XCTAssertEqual(field.offset(from: field.beginningOfDocument, to: selection.start), 2)
        let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: CGPoint(x: 10, y: 10)), false,
                       "A second Pencil tap in the text body must still be reserved for typing or moving the caret")
        XCTAssertFalse(context.isPencilInputExpected, "Checking for Scribble cannot change keyboard intent")
        field.scribbleModeButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(field.isScribbleEnabled)
        XCTAssertTrue(field.isFirstResponder, "Changing modes must keep the active input session")
        XCTAssertNotNil(field.inputView, "Scribble must suppress the native software keyboard")
        XCTAssertNil(field.inputAccessoryView)
        XCTAssertEqual(field.offset(from: field.beginningOfDocument,
            to: try XCTUnwrap(field.selectedTextRange).start), 2)
        field.keyboardModeButton.sendActions(for: .touchUpInside)
        try await waitForFocus(field)
        XCTAssertNil(field.inputView, "Keyboard mode must use UIKit's regular keyboard again")
        XCTAssertEqual(field.text, "Ebmaj7")
        XCTAssertEqual(field.offset(from: field.beginningOfDocument,
            to: try XCTUnwrap(field.selectedTextRange).start), 2)
        XCTAssertEqual(session.began, 0)
        XCTAssertEqual(session.ended, 0)
        let toolbar = try XCTUnwrap(field.inputAccessoryView as? UIToolbar)
        let done = try XCTUnwrap(toolbar.items?.first { $0.accessibilityLabel == "Done typing" })
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(done.action), to: done.target, from: done, for: nil))
        XCTAssertTrue(context.isPencilInputExpected, "Done restores the expectation that preceded typing")
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: CGPoint(x: 10, y: 10)), false)
    }

    func testKeyboardIntentOwnershipIgnoresSiblingResignAndUnrelatedInputs() throws {
        let context = try XCTUnwrap(UITextInputContext.current())
        let originalPencil = context.isPencilInputExpected
        let originalHardware = context.isHardwareKeyboardInputExpected
        let originalDictation = context.isDictationInputExpected
        let first = IChartTypedUITextField()
        let second = IChartTypedUITextField()
        let unrelated = UITextField()
        defer {
            IChartKeyboardInputContext.finish(for: second)
            context.isPencilInputExpected = originalPencil
        }
        context.isPencilInputExpected = true
        IChartKeyboardInputContext.begin(for: unrelated)
        XCTAssertTrue(context.isPencilInputExpected, "Unowned UIKit controls cannot change the shared input hint")
        IChartKeyboardInputContext.begin(for: first)
        XCTAssertFalse(context.isPencilInputExpected)
        IChartKeyboardInputContext.begin(for: second)
        IChartKeyboardInputContext.finish(for: first)
        XCTAssertFalse(context.isPencilInputExpected, "An old sibling's delayed resignation cannot undo the new keyboard owner")
        IChartKeyboardInputContext.finish(for: unrelated)
        XCTAssertFalse(context.isPencilInputExpected, "Unrelated controls do not own this input expectation")
        IChartKeyboardInputContext.handwritingBegan(in: unrelated)
        XCTAssertFalse(context.isPencilInputExpected)
        XCTAssertEqual(context.isHardwareKeyboardInputExpected, originalHardware)
        XCTAssertEqual(context.isDictationInputExpected, originalDictation)
        IChartKeyboardInputContext.finish(for: second)
        XCTAssertTrue(context.isPencilInputExpected)
    }

    func testScribbleIntentRestoresPriorExpectationAcrossFocusHandoffs() throws {
        let context = try XCTUnwrap(UITextInputContext.current())
        let originalExpectation = context.isPencilInputExpected
        let writing = IChartTypedUITextField()
        let typing = IChartTypedUITextView()
        defer {
            IChartKeyboardInputContext.finish(for: writing)
            IChartKeyboardInputContext.finish(for: typing)
            context.isPencilInputExpected = originalExpectation
        }

        context.isPencilInputExpected = false
        IChartKeyboardInputContext.handwritingBegan(in: writing)
        XCTAssertTrue(context.isPencilInputExpected)
        IChartKeyboardInputContext.finish(for: writing)
        XCTAssertFalse(context.isPencilInputExpected, "Ending Scribble must restore the prior input expectation")

        context.isPencilInputExpected = true
        IChartKeyboardInputContext.begin(for: typing)
        IChartKeyboardInputContext.handwritingBegan(in: writing)
        IChartKeyboardInputContext.finish(for: typing)
        XCTAssertTrue(context.isPencilInputExpected, "The old keyboard responder cannot mute Scribble")
        IChartKeyboardInputContext.begin(for: typing)
        IChartKeyboardInputContext.finish(for: writing)
        XCTAssertFalse(context.isPencilInputExpected, "The old Scribble responder cannot mute Keyboard")
        IChartKeyboardInputContext.finish(for: typing)
        XCTAssertTrue(context.isPencilInputExpected, "Handoff must retain the pre-edit input expectation")
    }

    func testNativeFocusAndDismissSynchronizePendingFocusRequests() async throws {
        let model = TextFieldModel()
        let host = UIHostingController(rootView: TextFieldHarness(model: model))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 1180))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        let field = try XCTUnwrap(descendants(host.view).compactMap { $0 as? IChartTypedUITextField }.first)
        // Tap/native focus can arrive before the initial SwiftUI update's queued
        // focus reconciliation. UIKit's delegate must invalidate stale intent.
        XCTAssertTrue(field.becomeFirstResponder())
        XCTAssertTrue(field.requestsFocus)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(field.isFirstResponder, "A stale unfocused update cannot undo a field tap")
        XCTAssertTrue(model.focused)

        model.text = "Keep the draft"
        host.view.layoutIfNeeded()
        XCTAssertTrue(field.resignFirstResponder())
        XCTAssertFalse(field.requestsFocus, "Native dismissal must immediately invalidate a queued focus request")
        model.text += "!"
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(field.isFirstResponder, "A binding update after dismissal cannot reopen typing")
        XCTAssertFalse(model.focused)
        XCTAssertEqual(field.text, "Keep the draft!")
    }

    func testHeaderTapsAndNextFocusTypedFieldsWithoutApplyingDraft() async throws {
        let keyboardTransition = HeaderKeyboardTransitionProbe()
        let context = try XCTUnwrap(UITextInputContext.current())
        let originalExpectation = context.isPencilInputExpected
        var chart = Chart.draft(title: "Original title")
        let root = HeaderPresentationHarness(chart: Binding(get: { chart }, set: { chart = $0 }))
        let host = UIHostingController(rootView: root)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previousKeyWindow = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        // A scene-owned input window must use its actual scene geometry.
        // Shrinking UIWindow's frame alone does not simulate a smaller scene:
        // UIKit still places its keyboard and adaptive sheet in that scene.
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
            previousKeyWindow?.makeKeyAndVisible()
            context.isPencilInputExpected = originalExpectation
        }
        var fields: [IChartTypedUITextField] = []
        for _ in 0..<40 {
            window.layoutIfNeeded()
            fields = descendants(window).compactMap { $0 as? IChartTypedUITextField }
            if fields.count == 3 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        // The harness presents its sheet asynchronously. Existing fields alone
        // do not establish settled window activation; finish this test-owned
        // window's focus setup once, without changing the app's input behavior.
        window.makeKeyAndVisible()
        for _ in 0..<20 {
            window.layoutIfNeeded()
            if window.isKeyWindow && host.presentedViewController?.view.window === window { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(window.isKeyWindow, "The header's owning scene window must be key for real input presentation")
        XCTAssertEqual(window.frame, scene.coordinateSpace.bounds,
            "The Header input window and native keyboard must share one scene coordinate space")
        XCTAssertEqual(window.bounds.size, scene.coordinateSpace.bounds.size,
            "Constrain Header content separately when testing a narrow viewport")
        let presented = try XCTUnwrap(host.presentedViewController,
            "Exercise Header in a sheet, matching its editor presentation")
        XCTAssertTrue(presented.view.window === window, "The header sheet must belong to its focused test window")
        func assertLargeDetent() {
            // Some presentation environments adapt the sheet without exposing
            // a UISheetPresentationController to the hosting controller.
            guard let sheet = presented.sheetPresentationController else { return }
            XCTAssertEqual(sheet.detents.count, 1)
            if let selectedDetent = sheet.selectedDetentIdentifier {
                XCTAssertEqual(selectedDetent, .large)
            }
        }
        assertLargeDetent()
        let title = try XCTUnwrap(fields.first { $0.placeholder == "Title" })
        let composer = try XCTUnwrap(fields.first { $0.placeholder == "Composer / Credit" })
        let style = try XCTUnwrap(fields.first { $0.placeholder == "Style Note" })
        XCTAssertEqual(fields.count, 3)
        XCTAssertTrue(fields.allSatisfy { !$0.isFirstResponder })
        for field in fields {
            let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
            XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: CGPoint(x: 10, y: 10)), false)
            XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: CGPoint(x: -1, y: 0)), false)
            XCTAssertTrue(field.rightView === field.inputModeControls)
            XCTAssertEqual(field.rightViewMode, .always)
            assertModeButtons(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton,
                in: field, scribbleSelected: false)
        }
        title.requestKeyboard()
        try await waitForFocus(title)
        XCTAssertTrue(title.isFirstResponder, "One field tap must focus the header")
        XCTAssertFalse(context.isPencilInputExpected)
        title.text = "Typed draft"
        title.sendActions(for: .editingChanged)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(title.isFirstResponder, "Editing the draft must keep focus on Title")
        assertLargeDetent()
        XCTAssertEqual(title.delegate?.textFieldShouldReturn?(title), false)
        try await waitForFocus(composer)
        XCTAssertTrue(composer.isFirstResponder)
        XCTAssertFalse(title.isFirstResponder)
        XCTAssertEqual(composer.delegate?.textFieldShouldReturn?(composer), false)
        try await waitForFocus(style)
        XCTAssertTrue(style.isFirstResponder)
        XCTAssertFalse(composer.isFirstResponder)
        assertLargeDetent()
        XCTAssertEqual(style.returnKeyType, .done)
        XCTAssertEqual(style.delegate?.textFieldShouldReturn?(style), false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(fields.allSatisfy { !$0.isFirstResponder })
        assertLargeDetent()
        XCTAssertEqual(title.text, "Typed draft")
        XCTAssertEqual(chart.title, "Original title", "Next and Done only navigate; Apply owns the chart transaction")
        XCTAssertNil(descendants(window).compactMap { $0 as? UIButton }
            .first { $0.accessibilityLabel == "Use keyboard for header text" },
            "There must not be a second conditional toolbar step")
        captureHeaderDiagnostics(window)
        let titleScribble = try XCTUnwrap(title.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        let composerScribble = try XCTUnwrap(composer.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        try await waitForHeaderGeometryToSettle(window, presented: presented, fields: fields, keyboard: keyboardTransition)
        captureHeaderGeometry(window, presented: presented, fields: fields, name: "Header settled baseline")
        let titleFrame = title.convert(title.bounds, to: window)
        let writePoint = CGPoint(x: 10, y: 10)
        try assertPencilTapIsEligible(in: title, at: writePoint)
        title.scribbleModeButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(title.isScribbleEnabled)
        XCTAssertFalse(title.isFirstResponder, "An unfocused field waits for the initial Pencil tap")
        XCTAssertFalse(title.isScribblePrepared)
        assertModeButtons(keyboard: title.keyboardModeButton, scribble: title.scribbleModeButton,
            in: title, scribbleSelected: true)
        try assertPencilTapIsEligible(in: title, at: writePoint)
        XCTAssertEqual(titleScribble.delegate?.scribbleInteraction?(titleScribble, shouldBeginAt: writePoint), false)
        XCTAssertEqual(title.text, "Typed draft", "The initiating touch must leave existing text intact")
        title.prepareScribble(at: writePoint)
        try await waitForFocus(title)
        XCTAssertTrue(title.isFirstResponder)
        XCTAssertTrue(title.isScribblePrepared)
        XCTAssertNotNil(title.inputView, "Scribble focus must suppress the software keyboard")
        XCTAssertNil(title.inputAccessoryView, "Scribble focus must also hide the typing toolbar")
        XCTAssertEqual(title.text, "Typed draft", "Preparation must not insert a stray mark")
        captureHeaderGeometry(window, presented: presented, fields: fields, name: "Header prepared Scribble")
        let preparedFrame = title.convert(title.bounds, to: window)
        XCTAssertEqual(preparedFrame, titleFrame, "Getting ready for Pencil writing must not move the header")
        XCTAssertEqual(titleScribble.delegate?.scribbleInteraction?(titleScribble, shouldBeginAt: writePoint), true)
        XCTAssertEqual(composerScribble.delegate?.scribbleInteraction?(composerScribble, shouldBeginAt: writePoint), false)
        for button in [title.keyboardModeButton, title.scribbleModeButton] {
            let buttonPoint = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: title)
            XCTAssertEqual(titleScribble.delegate?.scribbleInteraction?(titleScribble, shouldBeginAt: buttonPoint), false)
        }
        titleScribble.delegate?.scribbleInteractionWillBeginWriting?(titleScribble)
        XCTAssertTrue(context.isPencilInputExpected)
        titleScribble.delegate?.scribbleInteractionDidFinishWriting?(titleScribble)
        XCTAssertTrue(title.isScribbleEnabled, "Pausing between words must leave Scribble armed")
        XCTAssertEqual(title.convert(title.bounds, to: window), titleFrame, "Changing input mode must not move the field")
        title.keyboardModeButton.sendActions(for: .touchUpInside)
        try await waitForFocus(title)
        XCTAssertTrue(title.isFirstResponder)
        XCTAssertFalse(title.isScribbleEnabled)
        XCTAssertFalse(context.isPencilInputExpected)
        XCTAssertEqual(title.text, "Typed draft")
        XCTAssertEqual(title.delegate?.textFieldShouldReturn?(title), false)
        try await waitForFocus(composer)
        XCTAssertTrue(composer.isFirstResponder)
        for field in fields {
            let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
            XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), false,
                           "Moving focus to a sibling must leave ordinary field taps in typing mode")
        }
    }

    func testTextViewScribbleAndTypingKeepTextWithoutRestartingFocus() async throws {
        let context = try XCTUnwrap(UITextInputContext.current())
        let originalExpectation = context.isPencilInputExpected
        let model = TextViewModel()
        let host = UIHostingController(rootView: TextViewHarness(model: model))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 1180))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            context.isPencilInputExpected = originalExpectation
        }
        host.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)
        let view = try XCTUnwrap(descendants(host.view).compactMap { $0 as? IChartTypedUITextView }.first)
        XCTAssertFalse(view.isFirstResponder)
        let scribble = try XCTUnwrap(view.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        let writePoint = CGPoint(x: 10, y: 10)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), false)
        try assertPencilTapIsEligible(in: view, at: writePoint)
        assertModeButtons(keyboard: view.keyboardModeButton, scribble: view.scribbleModeButton,
            in: view, scribbleSelected: false)
        view.scribbleModeButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(view.isScribbleEnabled)
        XCTAssertFalse(view.isFirstResponder)
        try assertPencilTapIsEligible(in: view, at: writePoint)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), false)
        view.prepareScribble(at: writePoint)
        for _ in 0..<20 where !view.isFirstResponder { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertTrue(view.isScribblePrepared)
        XCTAssertNotNil(view.inputView)
        XCTAssertNil(view.inputAccessoryView)
        XCTAssertTrue(model.text.isEmpty, "An initiating Pencil tap must not insert text")
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), true)
        for button in [view.keyboardModeButton, view.scribbleModeButton] {
            let buttonPoint = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: view)
            XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: buttonPoint), false)
        }
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: CGPoint(x: -1, y: 0)), false)
        // UIKit recognition is device-owned. Deliver the recognized text to
        // its input receiver to check that the active Scribble mode still edits.
        scribble.delegate?.scribbleInteractionWillBeginWriting?(scribble)
        view.insertText("Verse")
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(model.text, "Verse")
        XCTAssertTrue(view.isScribblePrepared)
        scribble.delegate?.scribbleInteractionDidFinishWriting?(scribble)
        view.keyboardModeButton.sendActions(for: .touchUpInside)
        for _ in 0..<20 where !view.isFirstResponder { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertFalse(view.isScribbleEnabled)
        XCTAssertNil(view.inputView)
        XCTAssertFalse(context.isPencilInputExpected)
        XCTAssertEqual(view.text, "Verse", "Changing to Keyboard must keep Scribble's edit")
        view.text = "Verse\nKeep this exact text"
        view.delegate?.textViewDidChange?(view)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(model.text, "Verse\nKeep this exact text")
        let cursor = try XCTUnwrap(view.position(from: view.beginningOfDocument, offset: 3))
        view.selectedTextRange = view.textRange(from: cursor, to: cursor)
        let session = TypedEditingSessionProbe(input: view)
        view.requestKeyboard()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertEqual(session.ended, 0, "The shared text-view action must also keep its editing session")
        XCTAssertEqual(session.began, 0)
        XCTAssertEqual(view.text, "Verse\nKeep this exact text")
        XCTAssertEqual(view.offset(from: view.beginningOfDocument,
            to: try XCTUnwrap(view.selectedTextRange).start), 3)
        let toolbar = try XCTUnwrap(view.inputAccessoryView as? UIToolbar)
        let done = try XCTUnwrap(toolbar.items?.first { $0.accessibilityLabel == "Done typing" })
        XCTAssertTrue(UIApplication.shared.sendAction(try XCTUnwrap(done.action), to: done.target, from: done, for: nil))
        model.text += "!"
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(view.isFirstResponder, "A text update after Done cannot reopen the keyboard")
        XCTAssertEqual(view.text, "Verse\nKeep this exact text!")
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: writePoint), false)
    }

    private func assertPencilTapIsEligible(in input: UIView, at point: CGPoint) throws {
        try assertBodyTapEligible(in: input, at: point, touchType: .pencil)
    }

    private func assertBodyTapEligible(in input: UIView, at point: CGPoint, touchType: UITouch.TouchType) throws {
        let tap = try XCTUnwrap(input.gestureRecognizers?.first { $0 is UITapGestureRecognizer && $0.delegate === input })
        let inputType = NSNumber(value: touchType.rawValue)
        let touch = TextInputPencilTouch(point: point, input: input, touchType: touchType)
        let acceptsTap = tap.allowedTouchTypes.contains(inputType)
            && tap.delegate?.gestureRecognizer?(tap, shouldReceive: touch) != false
        XCTAssertTrue(acceptsTap, "The field body must accept \(touchType) taps in the selected input policy")
    }

    private func dispatchDirectTap(to input: UIView, at point: CGPoint) throws {
        let tap = TypedTextDirectTap(point: point, input: input)
        XCTAssertTrue(UIApplication.shared.sendAction(NSSelectorFromString("directTap:"), to: input, from: tap, for: nil),
            "Dispatch the native control's installed tap action without injecting text")
    }

    private func waitForInputUpdate(_ condition: () -> Bool) async throws {
        for _ in 0..<40 {
            await Task.yield()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("Native text input did not apply its policy update")
        throw InputPolicyFailure.didNotSettle
    }

    private func setSelection(_ range: Range<Int>, in input: any UITextInput) throws {
        let start = try XCTUnwrap(input.position(from: input.beginningOfDocument, offset: range.lowerBound))
        let end = try XCTUnwrap(input.position(from: input.beginningOfDocument, offset: range.upperBound))
        input.selectedTextRange = input.textRange(from: start, to: end)
    }

    private func assertSelection(_ range: Range<Int>, in input: any UITextInput,
        file: StaticString = #filePath, line: UInt = #line) throws {
        let selection = try XCTUnwrap(input.selectedTextRange, file: file, line: line)
        XCTAssertEqual(input.offset(from: input.beginningOfDocument, to: selection.start), range.lowerBound, file: file, line: line)
        XCTAssertEqual(input.offset(from: input.beginningOfDocument, to: selection.end), range.upperBound, file: file, line: line)
    }

    private enum InputPolicyFailure: Error { case didNotSettle }

    private func assertModeButtons(keyboard: UIButton, scribble: UIButton, in field: UIView,
        scribbleSelected: Bool, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(keyboard.accessibilityLabel, "Keyboard", file: file, line: line)
        XCTAssertEqual(scribble.accessibilityLabel, "Scribble", file: file, line: line)
        XCTAssertEqual(keyboard.accessibilityTraits.contains(.selected), !scribbleSelected, file: file, line: line)
        XCTAssertEqual(scribble.accessibilityTraits.contains(.selected), scribbleSelected, file: file, line: line)
        let keyboardFrame = keyboard.convert(keyboard.bounds, to: field)
        let scribbleFrame = scribble.convert(scribble.bounds, to: field)
        XCTAssertEqual(keyboardFrame.midY, scribbleFrame.midY, accuracy: 1, file: file, line: line)
        XCTAssertLessThanOrEqual(keyboardFrame.maxX, scribbleFrame.minX, file: file, line: line)
        for frame in [keyboardFrame, scribbleFrame] {
            XCTAssertGreaterThanOrEqual(frame.width, 44, file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.height, 44, file: file, line: line)
        }
    }

    private func waitForFocus(_ field: UITextField) async throws {
        for _ in 0..<20 where !field.isFirstResponder { try await Task.sleep(nanoseconds: 50_000_000) }
        try await Task.sleep(nanoseconds: 100_000_000)
    }
    private func headerGeometry(_ window: UIWindow, presented: UIViewController,
        fields: [IChartTypedUITextField]) -> HeaderGeometrySample {
        let scrolls = descendants(presented.view).compactMap { $0 as? UIScrollView }
        return HeaderGeometrySample(isKey: window.isKeyWindow,
            windowBounds: window.bounds,
            sceneBounds: window.windowScene?.coordinateSpace.bounds,
            sheetFrame: presented.view.convert(presented.view.bounds, to: window),
            fieldFrames: fields.map { $0.convert($0.bounds, to: window) },
            scrollInsets: scrolls.map(\.adjustedContentInset),
            scrollMetrics: scrolls.flatMap { scroll in
                [scroll.convert(scroll.bounds, to: window),
                 CGRect(origin: scroll.contentOffset, size: scroll.contentSize),
                 scroll.layer.presentation()?.bounds ?? scroll.bounds]
            }, keyboardFrame: window.keyboardLayoutGuide.layoutFrame)
    }
    private func waitForHeaderGeometryToSettle(_ window: UIWindow, presented: UIViewController,
        fields: [IChartTypedUITextField], keyboard: HeaderKeyboardTransitionProbe) async throws {
        var previous: HeaderGeometrySample?
        var stable = 0
        for _ in 0..<40 {
            window.layoutIfNeeded()
            let sample = headerGeometry(window, presented: presented, fields: fields)
            let ready = sample.isKey && !fields.contains(where: \.isFirstResponder)
                && !keyboard.transitionInFlight && !presented.isBeingPresented
                && !presented.isBeingDismissed && presented.transitionCoordinator == nil
            stable = ready && sample == previous ? stable + 1 : 0
            if stable >= 3 { return }
            previous = sample
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        captureHeaderGeometry(window, presented: presented, fields: fields, name: "Header unsettled baseline")
        XCTFail("Keyboard dismissal and sheet/Form geometry must settle before the Header baseline is recorded")
        throw InputPolicyFailure.didNotSettle
    }
    private func captureHeaderGeometry(_ window: UIWindow, presented: UIViewController,
        fields: [IChartTypedUITextField], name: String) {
        let policy = "pageSizing=\(String(describing: presented.sheetPresentationController?.prefersPageSizing)); preferredContentSize=\(presented.preferredContentSize)"
        let attachment = XCTAttachment(string: String(describing: headerGeometry(window, presented: presented, fields: fields))
            + "\n" + policy)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    private func captureHeaderDiagnostics(_ window: UIWindow) {
        let hierarchy = XCTAttachment(string: viewHierarchy(window))
        hierarchy.name = "Presented header public view hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        let screenshot = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        screenshot.name = "Presented header after native field focus"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
    private func viewHierarchy(_ view: UIView, depth: Int = 0) -> String {
        let prefix = String(repeating: "  ", count: depth)
        var details = "\(prefix)\(String(reflecting: type(of: view))) frame=\(view.frame) hidden=\(view.isHidden) alpha=\(view.alpha) label=\(view.accessibilityLabel ?? "")"
        if let field = view as? UITextField {
            details += " placeholder=\(field.placeholder ?? "") firstResponder=\(field.isFirstResponder)"
        }
        if let button = view as? UIButton { details += " title=\(button.configuration?.title ?? button.currentTitle ?? "")" }
        return ([details] + view.subviews.map { viewHierarchy($0, depth: depth + 1) }).joined(separator: "\n")
    }
    private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
}

private struct HeaderGeometrySample: Equatable {
    let isKey: Bool
    let windowBounds: CGRect
    let sceneBounds: CGRect?
    let sheetFrame: CGRect
    let fieldFrames: [CGRect]
    let scrollInsets: [UIEdgeInsets]
    let scrollMetrics: [CGRect]
    let keyboardFrame: CGRect
}

@MainActor
private final class HeaderKeyboardTransitionProbe: NSObject {
    private(set) var transitionInFlight = false

    override init() {
        super.init()
        for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillTransition), name: name, object: nil)
        }
        for name in [UIResponder.keyboardDidChangeFrameNotification, UIResponder.keyboardDidHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidTransition), name: name, object: nil)
        }
    }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func keyboardWillTransition() { transitionInFlight = true }
    @objc private func keyboardDidTransition() { transitionInFlight = false }
}

@MainActor
private final class TextInputPencilTouch: UITouch {
    let point: CGPoint
    let input: UIView
    let touchType: UITouch.TouchType

    init(point: CGPoint, input: UIView, touchType: UITouch.TouchType = .pencil) {
        self.point = point
        self.input = input
        self.touchType = touchType
        super.init()
    }

    override var type: UITouch.TouchType { touchType }
    override func location(in view: UIView?) -> CGPoint { input.convert(point, to: view) }
}

@MainActor
private final class TypedTextDirectTap: UITapGestureRecognizer {
    let point: CGPoint
    let input: UIView
    init(point: CGPoint, input: UIView) {
        self.point = point; self.input = input
        super.init(target: nil, action: nil)
    }
    override func location(in view: UIView?) -> CGPoint { input.convert(point, to: view) }
}

@MainActor
private final class TypedEditingSessionProbe: NSObject {
    private(set) var began = 0
    private(set) var ended = 0

    init(input: UIView) {
        super.init()
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(didBegin), name: name, object: input)
        }
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(didEnd), name: name, object: input)
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func didBegin() { began += 1 }
    @objc private func didEnd() { ended += 1 }
}

private struct HeaderPresentationHarness: View {
    @Binding var chart: Chart
    @State private var presentsHeader = false
    var body: some View {
        Color.clear
            .sheet(isPresented: $presentsHeader) { ChartHeaderSheetView(chart: $chart) }
            .onAppear { presentsHeader = true }
    }
}

@MainActor
private final class TextViewModel: ObservableObject {
    @Published var text = ""
    @Published var inputPolicy: IChartTextInputPolicy = .keyboardAndScribble
}

private struct TextViewHarness: View {
    @ObservedObject var model: TextViewModel
    var body: some View {
        IChartTypedTextView(text: $model.text, inputPolicy: model.inputPolicy).frame(height: 100)
    }
}

@MainActor
private final class TextFieldModel: ObservableObject {
    @Published var text = ""
    @Published var focused = false
    @Published var submitted = ""
    @Published var inputPolicy: IChartTextInputPolicy = .keyboardAndScribble
    var keyboardRequests = 0
}

private struct PolicyTextFieldHarness: View {
    @ObservedObject var model: TextFieldModel
    var body: some View {
        IChartTypedTextField(placeholder: "Search", text: $model.text, isFocused: $model.focused,
            returnKeyType: .search, inputPolicy: model.inputPolicy, compact: true,
            onKeyboardRequested: { model.keyboardRequests += 1 },
            onSubmit: { model.submitted = model.text })
    }
}

/// Reusable dual-mode input fixture; app search fields use keyboardOnly.
private struct DualModeFieldHarness: View {
    @ObservedObject var model: TextFieldModel
    var body: some View {
        VStack {
            IChartTypedTextField(placeholder: "Typed filter", text: $model.text,
                returnKeyType: .search, compact: true, onSubmit: { model.submitted = model.text })
            if !model.text.isEmpty { Text("Results for \(model.text)").lineLimit(1) }
        }
    }
}

private struct TextFieldHarness: View {
    @ObservedObject var model: TextFieldModel
    var body: some View {
        IChartTypedTextField(placeholder: "Typed field", text: $model.text, isFocused: $model.focused)
            .frame(height: 52)
    }
}
#endif
