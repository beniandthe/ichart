#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class EditorModalPictographTests: XCTestCase {
    func testNativeCommandsUseArtworkWhileCandidateValuesAndActionsStayIntact() async throws {
        let model = ModalPictographModel()
        let window = try mount(NativeActionHarness(model: model))
        defer { window.isHidden = true }
        var buttons: [PencilOnlyUIButton] = []
        let mounted = await eventually {
            window.layoutIfNeeded()
            window.rootViewController?.view.layoutIfNeeded()
            buttons = self.descendants(window).compactMap { $0 as? PencilOnlyUIButton }
                .filter { $0.window === window && !$0.isHidden && !$0.bounds.isEmpty }
            return buttons.count == 3 && window.isKeyWindow
        }
        XCTAssertTrue(mounted, "All three real native buttons must finish mounting in the active scene")
        // The representable explicitly sets native accessibility labels.
        // SwiftUI identifiers may belong to its accessibility wrapper instead
        // of being copied onto the embedded UIButton.
        let save = try XCTUnwrap(buttons.first { $0.accessibilityLabel == "Save" })
        XCTAssertNil(save.configuration?.title)
        let image = try XCTUnwrap(save.configuration?.image)
        XCTAssertLessThanOrEqual(image.size.width, 40)
        XCTAssertLessThanOrEqual(image.size.height, 24)
        XCTAssertEqual(save.accessibilityLabel, "Save")
        XCTAssertTrue(save.acceptsDirectTouches)
        XCTAssertTrue(save.usesRaisedToolFace)
        XCTAssertGreaterThanOrEqual(save.bounds.height, 44)
        save.sendActions(for: .touchUpInside)
        XCTAssertEqual(model.saves, 1, "The visual label must keep its original action")

        let candidate = try XCTUnwrap(buttons.first { $0.accessibilityLabel == "C△7" })
        XCTAssertEqual(candidate.configuration?.title, "C△7")
        XCTAssertNil(candidate.configuration?.image)
        let collision = try XCTUnwrap(buttons.first { $0.accessibilityLabel == "Preserved Save value" })
        XCTAssertEqual(collision.configuration?.title, "Save",
            "An explicitly preserved value cannot be replaced by action-title matching")
        XCTAssertNil(collision.configuration?.image)
    }

    func testEditorFieldIconModesKeepFirstPencilTapAndSwitchingGeometryStable() async throws {
        let model = ModalPictographModel()
        let window = try mount(EditorFieldHarness(model: model))
        defer { window.isHidden = true }
        await nextMainTurn()
        window.layoutIfNeeded()
        let field = try XCTUnwrap(descendants(window).compactMap { $0 as? IChartTypedUITextField }.first)
        let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        let frames = modeFrames(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton, in: field)
        assertIconModes(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton,
            frames: frames, scribbleSelected: false)
        let fieldFrame = field.convert(field.bounds, to: window)
        let point = CGPoint(x: 16, y: field.bounds.midY)
        let probe = ModalInputSessionProbe(input: field)
        XCTAssertFalse(field.isFirstResponder)
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), false)

        field.scribbleModeButton.sendActions(for: .touchUpInside)
        XCTAssertFalse(field.isFirstResponder, "Choosing Scribble must wait for the initiating field tap")
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), false)
        let tap = try XCTUnwrap(field.gestureRecognizers?.first { $0 is UITapGestureRecognizer && $0.delegate === field })
        XCTAssertNotEqual(tap.delegate?.gestureRecognizer?(tap,
            shouldReceive: ModalPencilTouch(point: point, input: field)), false)
        field.prepareScribble(at: point)
        let focused = await eventually { field.isFirstResponder }
        XCTAssertTrue(focused)
        XCTAssertEqual(model.text, "", "The initiating Pencil tap must not insert a dot")
        XCTAssertNotNil(field.inputView, "Scribble keeps the software keyboard closed")
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), true)
        window.layoutIfNeeded()
        XCTAssertEqual(field.convert(field.bounds, to: window), fieldFrame)
        XCTAssertEqual(modeFrames(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton, in: field), frames)
        assertIconModes(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton,
            frames: frames, scribbleSelected: true)

        field.keyboardModeButton.sendActions(for: .touchUpInside)
        await nextMainTurn()
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertNil(field.inputView)
        XCTAssertEqual(model.text, "")
        XCTAssertEqual(probe.began, 1)
        XCTAssertEqual(probe.ended, 0, "Mode switching must preserve the same editing session")
        window.layoutIfNeeded()
        XCTAssertEqual(field.convert(field.bounds, to: window), fieldFrame)
        XCTAssertEqual(modeFrames(keyboard: field.keyboardModeButton, scribble: field.scribbleModeButton, in: field), frames)
        let toolbar = try XCTUnwrap(field.inputAccessoryView as? UIToolbar)
        let done = try XCTUnwrap(toolbar.items?.first { $0.accessibilityLabel == "Done typing" })
        XCTAssertNil(done.title)
        XCTAssertNotNil(done.image)
    }

    func testWrittenEditorInputModesKeepWordsAndTheSamePencilSession() async throws {
        let model = ModalPictographModel()
        let window = try mount(WrittenEditorInputHarness(model: model))
        defer { window.isHidden = true }
        await nextMainTurn()
        window.layoutIfNeeded()
        let field = try XCTUnwrap(descendants(window).compactMap { $0 as? IChartTypedUITextField }.first)
        let scribble = try XCTUnwrap(field.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        let buttons = [field.keyboardModeButton, field.scribbleModeButton]
        let frames = modeFrames(keyboard: buttons[0], scribble: buttons[1], in: field)
        XCTAssertEqual(buttons.map(\.currentTitle), ["Keyboard", "Scribble"])
        XCTAssertTrue(buttons.allSatisfy { $0.currentImage == nil })
        XCTAssertEqual(field.inputModeControls.intrinsicContentSize, CGSize(width: 140, height: 44))
        for frame in frames {
            XCTAssertEqual(frame.width, 70, accuracy: 1)
            XCTAssertEqual(frame.height, 44, accuracy: 1)
        }
        XCTAssertEqual(frames[0].maxX, frames[1].minX, accuracy: 1)
        let originalFrame = field.convert(field.bounds, to: window)
        let probe = ModalInputSessionProbe(input: field)
        let point = CGPoint(x: 16, y: field.bounds.midY)
        buttons[1].sendActions(for: .touchUpInside)
        XCTAssertFalse(field.isFirstResponder, "Choosing the written Scribble control still waits for a Pencil tap")
        XCTAssertEqual(scribble.delegate?.scribbleInteraction?(scribble, shouldBeginAt: point), false)
        let tap = try XCTUnwrap(field.gestureRecognizers?.first { $0 is UITapGestureRecognizer && $0.delegate === field })
        XCTAssertNotEqual(tap.delegate?.gestureRecognizer?(tap,
            shouldReceive: ModalPencilTouch(point: point, input: field)), false)
        field.prepareScribble(at: point)
        let focused = await eventually { field.isFirstResponder }
        XCTAssertTrue(focused)
        XCTAssertNotNil(field.inputView)
        XCTAssertEqual(model.text, "", "The initiating Pencil tap cannot insert a dot")
        XCTAssertTrue(buttons[1].accessibilityTraits.contains(.selected))
        XCTAssertFalse(buttons[0].accessibilityTraits.contains(.selected))
        buttons[0].sendActions(for: .touchUpInside)
        await nextMainTurn()
        window.layoutIfNeeded()
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertNil(field.inputView)
        XCTAssertEqual(probe.began, 1)
        XCTAssertEqual(probe.ended, 0)
        XCTAssertEqual(model.text, "")
        XCTAssertEqual(field.convert(field.bounds, to: window), originalFrame)
        XCTAssertEqual(modeFrames(keyboard: buttons[0], scribble: buttons[1], in: field), frames)
        XCTAssertEqual(buttons.map(\.currentTitle), ["Keyboard", "Scribble"])
        XCTAssertTrue(buttons[0].accessibilityTraits.contains(.selected))
        XCTAssertFalse(buttons[1].accessibilityTraits.contains(.selected))
    }

    func testEditorTextViewOptInLeavesLibraryStyleFieldsAndSizingUnchanged() async throws {
        let model = ModalPictographModel()
        let window = try mount(MixedInputHarness(model: model))
        defer { window.isHidden = true }
        await nextMainTurn()
        window.layoutIfNeeded()
        let field = try XCTUnwrap(descendants(window).compactMap { $0 as? IChartTypedUITextField }.first)
        XCTAssertEqual(field.keyboardModeButton.currentTitle, "Keyboard")
        XCTAssertEqual(field.scribbleModeButton.currentTitle, "Scribble")
        XCTAssertNil(field.keyboardModeButton.currentImage)
        XCTAssertEqual(field.inputModeControls.intrinsicContentSize, CGSize(width: 140, height: 44))

        let view = try XCTUnwrap(descendants(window).compactMap { $0 as? IChartTypedUITextView }.first)
        let frames = modeFrames(keyboard: view.keyboardModeButton, scribble: view.scribbleModeButton, in: view)
        assertIconModes(keyboard: view.keyboardModeButton, scribble: view.scribbleModeButton,
            frames: frames, scribbleSelected: false)
        XCTAssertEqual(view.inputModeControls.intrinsicContentSize, CGSize(width: 88, height: 44))
        XCTAssertEqual(view.textContainerInset.right, 93)
        let originalBounds = view.bounds
        view.scribbleModeButton.sendActions(for: .touchUpInside)
        view.prepareScribble(at: .init(x: 16, y: 20))
        let focused = await eventually { view.isFirstResponder }
        XCTAssertTrue(focused)
        view.keyboardModeButton.sendActions(for: .touchUpInside)
        await nextMainTurn()
        window.layoutIfNeeded()
        XCTAssertEqual(view.bounds, originalBounds)
        XCTAssertEqual(modeFrames(keyboard: view.keyboardModeButton, scribble: view.scribbleModeButton, in: view), frames)
        XCTAssertEqual(model.text, "")
        XCTAssertEqual(field.keyboardModeButton.currentTitle, "Keyboard")
    }

    func testKeyboardOnlyChordFieldDoesNotChangeNeighboringGenericScribbleInput() async throws {
        let model = ModalPictographModel()
        let window = try mount(ScopedKeyboardInputHarness(model: model))
        defer { window.isHidden = true }
        await nextMainTurn()
        window.layoutIfNeeded()
        let fields = descendants(window).compactMap { $0 as? IChartTypedUITextField }
        let chord = try XCTUnwrap(fields.first { $0.placeholder == "Chord correction" })
        let heading = try XCTUnwrap(fields.first { $0.placeholder == "Heading" })
        let chordScribble = try XCTUnwrap(chord.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        let headingScribble = try XCTUnwrap(heading.interactions.compactMap { $0 as? UIScribbleInteraction }.first)
        XCTAssertEqual(chord.inputPolicy, .keyboardOnly)
        XCTAssertEqual(heading.inputPolicy, .keyboardAndScribble)
        XCTAssertNil(chord.rightView)
        XCTAssertEqual(chord.rightViewMode, .never)
        XCTAssertFalse(chord.keyboardModeButton.isDescendant(of: chord))
        XCTAssertFalse(chord.scribbleModeButton.isDescendant(of: chord))
        XCTAssertEqual(chord.bounds.size, heading.bounds.size)
        XCTAssertGreaterThan(chord.editingRect(forBounds: chord.bounds).width,
            heading.editingRect(forBounds: heading.bounds).width + 80,
            "Keyboard-only input must recover the width previously used by its mode controls")
        let point = CGPoint(x: 16, y: chord.bounds.midY)
        chord.prepareScribble(at: point)
        XCTAssertFalse(chord.isFirstResponder)
        XCTAssertEqual(chordScribble.delegate?.scribbleInteraction?(chordScribble, shouldBeginAt: point), false)
        XCTAssertEqual(model.chordText, "C")
        chord.requestKeyboard()
        let focused = await eventually { chord.isFirstResponder }
        XCTAssertTrue(focused)
        XCTAssertNil(chord.inputView)
        chord.selectedTextRange = chord.textRange(from: chord.beginningOfDocument, to: chord.endOfDocument)
        chord.insertText("Bm(maj7)")
        chord.sendActions(for: .editingChanged)
        await nextMainTurn()
        XCTAssertEqual(chord.text, "Bm(maj7)")
        XCTAssertEqual(model.chordText, "Bm(maj7)", "Native input must update the representable binding")
        XCTAssertEqual(model.text, "")
        let toolbar = try XCTUnwrap(chord.inputAccessoryView as? UIToolbar)
        let done = try XCTUnwrap(toolbar.items?.first { $0.accessibilityLabel == "Done typing" })
        let action = try XCTUnwrap(done.action)
        XCTAssertTrue(UIApplication.shared.sendAction(action, to: done.target, from: done, for: nil))
        await nextMainTurn()
        XCTAssertFalse(chord.isFirstResponder)
        XCTAssertEqual(model.chordText, "Bm(maj7)")

        // The policy is scoped to the chord field. A generic Heading retains
        // the complete existing Keyboard/Scribble preparation path.
        let frames = modeFrames(keyboard: heading.keyboardModeButton, scribble: heading.scribbleModeButton, in: heading)
        assertIconModes(keyboard: heading.keyboardModeButton, scribble: heading.scribbleModeButton,
            frames: frames, scribbleSelected: false)
        heading.scribbleModeButton.sendActions(for: .touchUpInside)
        heading.prepareScribble(at: point)
        let handwritingFocused = await eventually { heading.isFirstResponder }
        XCTAssertTrue(handwritingFocused)
        XCTAssertNotNil(heading.inputView)
        XCTAssertEqual(headingScribble.delegate?.scribbleInteraction?(headingScribble, shouldBeginAt: point), true)
        XCTAssertEqual(chordScribble.delegate?.scribbleInteraction?(chordScribble, shouldBeginAt: point), false)
        XCTAssertFalse(chord.isScribblePrepared)
        XCTAssertEqual(model.chordText, "Bm(maj7)")
        XCTAssertEqual(model.text, "")
    }

    private func mount<Content: View>(_ content: Content) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: content)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKeyAndVisible()
        }
        return window
    }
    private func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
    private func modeFrames(keyboard: UIButton, scribble: UIButton, in input: UIView) -> [CGRect] {
        [keyboard, scribble].map { $0.convert($0.bounds, to: input) }
    }
    private func assertIconModes(keyboard: UIButton, scribble: UIButton, frames: [CGRect], scribbleSelected: Bool,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(keyboard.accessibilityLabel, "Keyboard", file: file, line: line)
        XCTAssertEqual(scribble.accessibilityLabel, "Scribble", file: file, line: line)
        XCTAssertNil(keyboard.currentTitle, file: file, line: line)
        XCTAssertNil(scribble.currentTitle, file: file, line: line)
        XCTAssertNotNil(keyboard.currentImage, file: file, line: line)
        XCTAssertNotNil(scribble.currentImage, file: file, line: line)
        XCTAssertEqual(keyboard.accessibilityTraits.contains(.selected), !scribbleSelected, file: file, line: line)
        XCTAssertEqual(scribble.accessibilityTraits.contains(.selected), scribbleSelected, file: file, line: line)
        for frame in frames {
            XCTAssertEqual(frame.width, 44, accuracy: 1, file: file, line: line)
            XCTAssertEqual(frame.height, 44, accuracy: 1, file: file, line: line)
        }
        XCTAssertEqual(frames[0].maxX, frames[1].minX, accuracy: 1, file: file, line: line)
    }
    private func nextMainTurn() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }
    private func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(2)
        repeat {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 25_000_000)
        } while Date() < deadline
        return condition()
    }
}

@MainActor
private final class ModalPictographModel: ObservableObject {
    @Published var text = ""
    @Published var chordText = "C"
    var saves = 0
}
private struct NativeActionHarness: View {
    @ObservedObject var model: ModalPictographModel
    var body: some View {
        VStack {
            PencilOnlyActionButton(title: "Save", acceptsDirectTouches: true) { model.saves += 1 }
                .frame(width: 120, height: 44).accessibilityIdentifier("modal-icon-save")
            PencilOnlyActionButton(title: "C△7", usesPictographs: false, acceptsDirectTouches: true) {}
                .frame(width: 120, height: 44).accessibilityIdentifier("modal-value-chord")
            PencilOnlyActionButton(title: "Save", accessibilityLabel: "Preserved Save value",
                usesPictographs: false, acceptsDirectTouches: true) {}
                .frame(width: 120, height: 44).accessibilityIdentifier("modal-value-save")
        }
    }
}
private struct EditorFieldHarness: View {
    @ObservedObject var model: ModalPictographModel
    var body: some View {
        VStack {
            IChartTypedTextField(placeholder: "Heading", text: $model.text, usesEditorPictographs: true)
                .frame(width: 520, height: 56)
            Spacer()
        }
        .padding(.top, 80)
    }
}
private struct WrittenEditorInputHarness: View {
    @ObservedObject var model: ModalPictographModel
    var body: some View {
        VStack {
            IChartTypedTextField(placeholder: "Heading", text: $model.text, usesEditorPictographs: false)
                .frame(width: 520, height: 56)
            Spacer()
        }
        .padding(.top, 80)
    }
}
private struct ScopedKeyboardInputHarness: View {
    @ObservedObject var model: ModalPictographModel
    var body: some View {
        VStack {
            IChartTypedTextField(placeholder: "Chord correction", text: $model.chordText,
                inputPolicy: .keyboardOnly, usesEditorPictographs: true)
                .frame(width: 520, height: 56)
            IChartTypedTextField(placeholder: "Heading", text: $model.text, usesEditorPictographs: true)
                .frame(width: 520, height: 56)
            Spacer()
        }
        .padding(.top, 80)
    }
}
private struct MixedInputHarness: View {
    @ObservedObject var model: ModalPictographModel
    var body: some View {
        VStack {
            IChartTypedTextField(placeholder: "Generic field", text: $model.text).frame(height: 52)
            IChartTypedTextView(text: $model.text, usesEditorPictographs: true).frame(height: 140)
        }
        .frame(width: 520)
    }
}
@MainActor
private final class ModalPencilTouch: UITouch {
    let point: CGPoint
    let input: UIView
    init(point: CGPoint, input: UIView) { self.point = point; self.input = input; super.init() }
    override var type: UITouch.TouchType { .pencil }
    override func location(in view: UIView?) -> CGPoint { input.convert(point, to: view) }
}
@MainActor
private final class ModalInputSessionProbe: NSObject {
    private(set) var began = 0
    private(set) var ended = 0
    init(input: UITextField) {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(didBegin),
            name: UITextField.textDidBeginEditingNotification, object: input)
        NotificationCenter.default.addObserver(self, selector: #selector(didEnd),
            name: UITextField.textDidEndEditingNotification, object: input)
    }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func didBegin() { began += 1 }
    @objc private func didEnd() { ended += 1 }
}
#endif
