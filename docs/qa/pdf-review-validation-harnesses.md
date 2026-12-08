# PDF review validation contracts

The in-process native and actual-app UI checks establish different contracts. A passing model/control test is not proof that iPadOS admitted keyboard input. Both gates must pass on the release candidate.

## Native review controls and persistence

`PDFChordCorrectionInteractionTests/testMinorMajorCorrectionThroughReviewControlsSavesTwoExactChordsAndReopens` mounts the shipping review and uses its Select, Done and Save controls. Native `UITextInput.insertText` verifies the draft binding; it is not an operating-system key event. Assertions retain the same field instance, exact two chord ASTs, raw input, beats, chart style, one Save transaction, repository reopen, source-PDF link and unchanged original PDF bytes. Done must remove the inspector.

The fixture awaits a complete UIKit presentation and its owned async dismissal before deleting the disposable source file. This controlled full-screen container preserves the wide source-PDF pane; it is not the app's SwiftUI page sheet.

The full serial native scheme still executes every original test, including `TypedTextInputTests` and the four-second displaced-key-window Keyboard control. No native selection or skip filter is added to CI.

## Actual-app keyboard admission and lifetime

The independent **PDF keyboard actual-app controls** CI job must execute exactly these two methods with zero failures or skips on the selected Simulator UUID:

- `PDFConversionStyleChoiceUITests/testFirstKeyboardTapReceivesTypingBeforeAndAfterMeasureHandoffInBothChartStyles`
- `PDFConversionStyleChoiceUITests/testExactMajorAndMinorMajorKeyboardCorrectionSavesInBothChartStyles`

The first control covers both chart styles and fresh/reselected measures. It starts without a keyboard, taps the chord field once, requires keyboard appearance within four seconds, and sends app-wide keystrokes without a direct focus call or retry. Chord fields are keyboard-only and have no Keyboard/Scribble mode buttons. Invalid input must reach the exact field, disable Save and display its issue. A second keystroke, without reactivation, restores the exact prior text and enables Save. Review Done itself must dismiss the active keyboard and inspector within four seconds and preserve the preview. Measure reselection is not a process/repository reopen claim.

The second control verifies adjacent major/minor-major correction, style changes, Save, process reopen and the linked original PDF in both styles. Its caret-positioning tap is not first-action admission evidence; that guarantee belongs to the first control. Its typing uses app-wide events and observes the partial and final drafts, without reactivation between chunks.

The UI build is disposable Debug with app-only paid/local-QA conditions and empty hosted configuration. Package and test-driver compilation conditions remain ordinary. It is never a distribution artifact or billing certificate. CI retains exact source and generated-input hashes, real compiler conditions, executed method/device counts, logs and xcresult on success or failure. Accessibility setup failures are failed evidence, never application passes.

The actual-app runner passes `--xcui-managed-accessibility` before the wrapper's `--` separator. In this mode XCUITest owns accessibility startup: the wrapper snapshots the selected Simulator's `ApplicationAccessibilityEnabled` value and restores its original boolean/integer type or absence on exit, including changes made by the test driver, but never forces it enabled before execution. The default native-test invocation continues to enable the guest service required by its mounted accessibility lookup. Both modes retain exact-UUID/serial execution, software-keyboard configuration, typed preference restoration and cancellation/reaping guards.

With the native-test preference forced, the repaired candidate's actual-app tests failed while setting orientation, before launching iChart. A bounded same-byte local comparison without that enable write reached the real PDF review. This records the observed startup comparison without proving sole causation; reaching review is not a passing Keyboard or target-size certificate.

## Release boundaries

Require the full native scheme, SwiftPM, CodeQL, dependency review and actual-app UI gates on the reviewed source before merge/release. The isolated UI gate adds coverage; it does not replace the full native job. Historical suite-order-sensitive native keyboard diagnostics remain separate from a claim that the product's focus behavior was repaired.

Automated checks do not establish physical Pencil/Scribble behavior or universal PDF musical fidelity. Preserve the existing acceptance and compatibility qualifications. Production paid policy, administrative QA access, automatic deployment and physical-device preservation remain separate operational checks.

The disposable app Debug target explicitly uses `SWIFT_OPTIMIZATION_LEVEL=-Onone`. This leaves project/package/UI-driver/Release settings intact and makes the generated build match the existing strict compiler guard.
