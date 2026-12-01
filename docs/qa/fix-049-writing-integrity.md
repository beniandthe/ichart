# Build 220 writing and settings follow-up

Scope: FIX-049 authored measure positions, FIX-050 real Pencil cadence/ink clearing, FIX-051 Free Ink watchdog, and FIX-052 chart-title settings feedback. Continue from verified Build219 source `5fb386d50fa9ee0c0864404d59c8a8066f771558` in the dedicated offline checkout. API research remains parked.

## Saved-chart evidence

Two read-only saved-library copies from the physical219 iPad match. The selected new Simple chart, *Bad On The Weekend*, has52 committed measures plus one open lane,52 rendered chords and52 distinct nonempty original chord-source archives. Its saved Free Ink is present and Write & Render draft is empty. Saved anchors and measure placements are valid, without internal gaps/overlaps. All33 older charts and749 old ink archives remain intact; five old charts differ only in cloud backup acknowledgements. This verifies saved values, not earlier intended geometry or physical screen clearing. No app restart was used for this inspection.

## Repairs and evidence boundaries

- **Authored placement:** Done previously packed every multi-measure row that had any pending fit flag. It now fits only a contiguous, newly written prefix starting in the first tenth of the writing lane. Fixed measures and real/repaired gaps stop fitting; later groups retain their fractions. A lone authored measure retains its position. Fixed splits retain their fitting intent. No new persisted field is introduced. Opening, deletion and shared-edge behavior from219 remains covered.
- **Real Pencil cadence:** The raw touches-began hook canceled all pending Automatic work before the drawing delegate could preserve it. It now preserves the incremental targets and immutable Automatic preparation under the existing mode policy. Manual invalidation and exact-source, coverage and geometry guards remain. Cadence workflows now call that actual input-began hook instead of testing only delegates.
- **Free Ink watchdog:** A physical219 crash log matches the signed executable UUID and reports a ten-second scene-update watchdog. Its stack enters SwiftUI responder resolution while the canvas is hidden/disabled during `updateUIView`. Canvas/host availability and responder changes are deferred; desired-state hit testing blocks input immediately. Existing end/cancel contacts can finish. Focused-descendant tests cover the path, panel suspension and rapid mode changes without changing ink.
- **Document menu:** The title and its settings use the existing app-drawn full-row feedback component. Header, keys, instrument, transposition, style, engraving and spacing keep their actions and availability. Navigation stays within the popover with Back; Major and Minor choices share one scrollable page. Shared menu defaults still dismiss ordinary leaf rows. How To and placement guidance are updated together.

Before repair, eight of eleven placement methods failed. A separate six-method native run failed the two Automatic Pencil cases and all three descendant/routing cases; the Manual control passed. The original reports are retained privately under `.build/fix049-writing-integrity-20261130`; executable logs/results are outside iCloud under `/private/tmp/ichart-fix049-20261130`.

The237 selected model methods pass after repair. Final native and signed-artifact receipts must be recorded against the final frozen commit before installation. The first focused follow-up exposed test fixtures assuming synchronous visibility, comparing rhythmic sources by array length despite a new empty tail, and reopening/tearing down hosted popovers before UIKit dismissal completed. Correct the fixtures without weakening the actual source, responder or action assertions; retain failed receipts separately.

The repeat clearing check uses captured repeat handwriting and the offline reader in both styles/modes. It checks immediate and later-turn PKDrawing/model clearance without another contact, exact archived source, untouched page/rhythmic ink, hidden authoring canvas in Select, measure move/backing redraw and reopen. This does not independently reproduce or certify physical GPU/compositor tiles. The root cause of the reported visible ghost is not conclusively assigned; do not claim the added test alone fixes it or destroy source ink to hide it.

## Physical retest after the actual installation

1. In both styles, draw a middle or right-side group, finish writing and reopen. Its boundaries stay where drawn. New near-left groups still fit.219 opening/deletion/resizing must keep working.
2. Write normal-paced mixed chords, short barlines and chord-repeat symbols. Completed earlier marks should finish between strokes. Confirm live ink clears without starting another chord; move a rendered measure and check that no source image remains behind. If a ghost persists, retain that example on the page for inspection.
3. Write several Free Ink words, switch tools and open/close a review/header panel. Check for stalls/crashes and confirm source survives save/reopen.
4. Open the chart-title menu and its choices at regular/narrow widths. Check blank space within each full row accepts taps and gives feedback; actions and selected choices remain correct.

The new220 preservation packet remains unarmed until the actual final source/tests/signature and a fresh saved-work reply exist. Older confirmation or read-only snapshots are not substitutes for fresh stopped-app backups.
