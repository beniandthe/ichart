# FIX-048: paper measure integrity

This repair applies to Simple Chord Sheet and Rhythm Section Sheet using paper measure layout. API recognition remains parked; this candidate uses the on-device recognizer.

## Behavior

- Closing a chord-first measure supplies a missing single left boundary at that measure's existing start. An explicit double/final opening keeps its kind, and unused writing rows remain blank. Decode repairs a missing opening on an already committed measure without changing its music or geometry.
- Deleting paper measures removes their visible and selectable intervals. The remaining measures in the affected connected group share its original outer bounds, retaining relative widths and surviving IDs. Unrelated groups, rows and floating outer margins stay fixed. The final written measure can be removed; an inherited empty tail becomes a blank writing row. A separately authored opening is preserved.
- Resizing touching measures moves their common edge. Resize does not create another measure or reorder existing measures. Extreme overlap uses the original measure order. Genuine previously enclosed gaps still receive the existing selectable-gap repair.
- A layout change invalidates a resize captured against old geometry, even if the selected measure survives. Ink/timestamp-only updates leave the resize active. Preview and commit apply the same lightweight proposal once; Pencil samples do not rebuild the chart or decode source ink.

No new confirmation or recognition stop was added. Write & Render and Measures guidance, including How To, describe the new opening, deletion and shared-edge behavior together. Legacy non-paper first-divider reset and existing protected Rhythm articulation deletion behavior remain covered.

## Evidence and limits

Private receipts are retained under `.build/fix048-measure-integrity-20261130` in the original Documents checkout; executable logs and result bundles use `/private/tmp/ichart-fix048-20261130` to keep generated output outside iCloud.

Before repair, seven focused model methods failed on deletion/resize identity and boundary cases. A separate native run executed five stale-resize methods: neighbor deletion, row reorder, meter and notation-layout cases failed, while the ink/timestamp control passed. An earlier compiler failure in a new test fixture executed zero tests and is retained separately.

After the model repair, 24 new portable methods and 202 related model methods passed. The transition matrix covers first/middle/last/reversed-range deletion; single/double/final boundaries; blank and inherited tails; shared-edge shrink/grow/extreme resize; insertion, equalization, collision reorder, row split/join, invalid input and repeated JSON reopen. It checks stable surviving IDs, numbering, geometry, source archives and valid marker ownership.

Final native verification and the signed 1.9.5 (219) artifact must be recorded against the final immutable commit before installation. Native tests exercise the actual editor and canvas in both styles, Automatic and Manual chord-first rendering, visible opening lines, tap targets, backing rendering, resize preview/commit agreement, preserved source strokes, save/reopen and existing writing cadence. Simulator workflow evidence is distinct from fresh physical Pencil testing.

The normal Build 219 preservation packet requires a fresh saved-work reply, two independent stopped-app backups, the exact signed artifact and post-install normal-launch readbacks. The historical installed Build 218 and prior user confirmations do not certify Build 219 preservation or acceptance. No device install or physical acceptance is claimed by this source document.
