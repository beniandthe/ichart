# FIX-056 — pictographic chart editor

The user chose the whole chart editor for this first pass: toolbar, Quick Actions, selected-object controls and editor actions. Build 223 continues the installed Build 222 checkpoint on `codex/fix056-pictographic-editor-20261130`.

Command controls use shared template artwork. Measure layout actions depict measures and systems; repeat actions depict repeat bars; ending actions depict numbered brackets; meter choices show their actual stacked numerator and denominator. Musical values, chord candidates, instrument/font/style names, custom labels, entered text, status/help copy and native destructive confirmations remain readable.

Ending Move uses two separate opposing horizontal arrows, Lengthen one connected double-ended arrow, and height opposing vertical arrows. Native and SwiftUI controls retain full-box targets of at least 44 points, raised tap feedback, selected/disabled state, semantic labels and their existing actions. The ending controls retain the nearby placement and fixed staff geometry from Build 222.

Keyboard and Scribble become adjacent picture controls in editor fields only. Shared fields elsewhere keep their existing presentation. The input initiator, first responder policy, keyboard suppression during Scribble, callbacks and field dimensions keep their existing behavior. The existing Guide contains a symbol legend, and the quick helpers and How To describe the changed artwork alongside the original actions.

No new prompt, menu, confirmation, hold gesture or recognition gate is introduced. Library/account/billing screens, saved chart schemas and the parked API recognizer are outside this UI change.

## Evidence boundaries

An app-only Simulator compile passed before the final native test freeze. It executed no tests and is not the native verification gate. Final evidence is recorded privately under `.build/fix056-pictographic-editor-20261130`; generated results and build caches remain outside iCloud under `/private/tmp/ichart-fix056-20261130`.

The native selection covers actual glyph paint and distinction, 44-point hit routing, regular/narrow editor surfaces in both styles, repeat and measure insertion, ending movement/length/height, text/time/form entry, input switching and source/save-reopen invariants. The final run must bind the complete source membership and hashes to a clean source commit. Native action dispatch and screenshots are not fresh physical Pencil acceptance.

A signed app must be bound to that verified source, followed by a fresh saved-work confirmation, two independent stopped-app backups and direct saved-content comparisons before and after installation and normal relaunch. Physical acceptance of the pictographs in both chart styles and narrow windows remains a separate retest.
