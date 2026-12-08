# FIX-074 — Keyboard-only chord editing and search

## Scope

Build 249 continues from accepted normal 2.1 (248), source
`62efb0276640a2892746017f6cdd32a1b23cfb7f`, in the isolated
`codex/fix074-keyboard-input-20261208` branch.

Chord entry, correction and Write & Render review, PDF chord correction and
app searches use keyboard input directly. The redundant Keyboard/Scribble
mode control and its reserved space leave those fields. Apple Pencil taps
focus the native keyboard and can position the caret; native Scribble
recognition is refused for these fields. Hardware keyboards, selection,
paste, submit/Next/Done, search clear and in-progress text must still work.

Header, text cues, names, titles, ending labels and other non-search prose
retain their existing Keyboard/Scribble choice. Write & Render continues to
recognize chart ink through the on-device pipeline. This changes input for
text correction fields, not the recognizer, musical contents or timing.

## Field inventory

The policy is explicit at four chord field definitions: batch review,
single-chord manual entry, saved-chord correction and PDF measure correction.
Five shared search definitions cover Charts, Projects, PDFs, Forums, How To,
FAQ, Setlists, the Add PDFs picker and Add to Setlist destination filtering.
Forum search retains explicit Search submission; local filtering retains its
existing live updates and clear actions. PDF title editing keeps its separate
Keyboard/Scribble hint and default input policy.

## Guidance

Chord review instructions and accessibility hints say to tap a chord field
and type with the keyboard. PDF chord correction explains space-separated
chords. Search instructions must agree with their keyboard-only controls.
Header and cue guidance continues to explain both input choices.

## Verification contract and evidence

The implementation is ready for private iPad retesting after its exact-commit
native, actual-app and signed-artifact checks qualify. Runtime receipts are
kept outside the checkout at
`/private/tmp/ichart-fix074-keyboard249-20261208`; the final source and artifact
identity are recorded in `FINAL-ARTIFACT-VERIFICATION.json`. This document is
the verification contract, not an App Store or physical-device certificate.

The final focused native selection includes nine whole suites and thirteen
individual TypedTextInputTests methods (104 cases), with no skip filter. It
includes every new input-policy test and the mounted native clipboard round
trip. The seven actual-app cases cover keyboard-only PDF correction and saved
chord editing in both styles at regular and narrow widths; invalid drafts,
Cancel, Done typing, Save and reopen; reachable local searches; and retained
Header/text-cue input choices. The existing two CI PDF methods remain intact.
Fourteen Python checks cover the isolated UI test-project configuration and
its evidence validation. Final receipts, not these expected counts, establish
what executed and passed.

The app-process tests type their own raw invalid draft and require disabled
Save, then correct it and follow the normal save/reopen path. They use the
actual editor viewport and restore Select before targeting a saved chord, so
the nearby editable meter cannot silently change tools. Done typing precedes
Save in the saved-chord case; Save reachability with the keyboard visible is
not certified by that case. The viewport's added accessibility identifier
changes no scrolling, sizing, layout or input routing.

Native clipboard coverage mounts the real representable in a key window and
uses public Select All, Copy and Paste. A fresh owned token must reach both the
native field and SwiftUI binding without manual change callbacks, for both
input policies. Prior clipboard contents stay private and are restored. This
is native edit-action compatibility evidence, not a hardware-keyboard claim.

### Retained limitations

The original 104-case run remains red with a Header geometry failure. A fresh
preserved Build 248 binary reproduces the same whole-sheet movement from
573 to 355 points (218 points); local field positions and the main Form's
scroll offset stay fixed. The precise excluded method is
`TypedTextInputTests/testHeaderTapsAndNextFocusTypedFieldsWithoutApplyingDraft`.
The new 104-case whitelist adds the clipboard case while excluding only that
Header case. It does not relabel the earlier failed run as passing. Actual
Header/cue mode checks do not verify first Pencil-preparation geometry. Neither
harmlessness nor a harness-only cause nor a physical reproduction is established.

The attempted app-level Command-C/V and touch edit-menu probes remain failed
or interrupted evidence. The shortcut probe restored a stale token; its cause
is unresolved. Native edit-action coverage does not certify that dispatch.
Physical hardware shortcuts, edit-menu behavior and fresh Apple Pencil input
remain separate acceptance work. Authenticated Forum search is source-audited
but is absent from the offline UI fixture; its submission behavior is retained.

The UI runner now explicitly sets only its disposable app Debug optimization
to `-Onone`, with app-only paid/local-QA flags and an empty hosted backend.
Ordinary project settings, packages, UI-driver flags and normal signed Release
remain unchanged. Its strict compiler guard was retained. Earlier optimized
UI attempts and all red receipts are preserved rather than reused as passes.

This is private local retest scope: `privateRetestOnly=true`,
`allTestsPassed=false`, `releaseQualified=false`. Full release CI, the retained
Header failure, shortcut/menu acceptance and physical iPad preservation are
separate gates. Build 248's accepted toolbar evidence remains in
`measure-toolbar-uniform.md`.

Any iPad installation requires a fresh saved-work check, stopped backup pair
and before/after normal-launch preservation comparisons. API recognition
remains parked; no backend, subscription, push or release action is part of
this ticket.
