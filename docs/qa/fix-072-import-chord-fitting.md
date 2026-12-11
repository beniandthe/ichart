# FIX-072 imported chord fitting

## Confirmed overflow contract — December 9, 2026

After available-space fitting, every valid imported chord still renders and
can be saved even when overlap remains. Any warning stays nonblocking; the user
can resize measures afterward. Preserve source PDF, chord semantics, manual
choices and original ink. The [final checklist](2.1-final-verification-checklist-20261209.md)
requires integrated evidence; no new passing result or install is claimed here.

Target: iChart 2.1, local Build 244. Base:
`c8f7fd529f5555fb254f3b913989a5731df8be22`, including the accepted Build 243
chord controls and their documentation closure. Actual task checkout:
`/Users/benirossman/.codex/worktrees/fix072-import-chord-fitting-20261207/iChart`,
branch `codex/fix072-import-chord-fitting-20261207`.

## Behavior

New PDF conversions mark their chord events with optional persisted import
fitting intent. The layout derives the current horizontal fit from the complete
painted chord, including suffixes, accidentals, vector symbols and slash basses.
Chord height and configured font size stay fixed; compression keeps the existing
35-percent lower bound. Symbols, beats, duration, measure membership, original
ink, source PDF and staff/page geometry are not changed by fitting.

Manual width choices win. A manual visual left position remains exact while
unoverridden import width can still fit the available space. Reset Width clears
manual sizing and returns a marked chord to automatic fitting at its chosen
position. Ordinary and unmarked legacy events retain their existing sizing;
old imports are not silently opted into a new layout policy.

Review, saved editing and PDF export use the shared production layout and
renderer. Review retains the computed layout so changing selection does not
pack the document again. Correcting chord text or changing layout recalculates
the fit. A spacing warning keeps every valid chord, appears as an orange review
mark and does not block saving. Its instruction is to save, then widen the
measure or move it to a new row. The selected chord can also show Needs more
room in the editor. Grammar errors remain separate and still require correction.

## Verification boundaries

The first frozen tests run against unchanged production to establish the
baseline; actual test receipts, counts and any fixture limitations belong in
this record after execution. Native alpha measurements must use unclipped
natural-size tiles so a clipped glyph cannot masquerade as a successful fit.

Verify both styles with feasible crowded cells, a deliberately impossible cell,
manual sizing and placement, Reset Width, correction, save/reopen, original ink,
source PDF and export. Retain the existing general no-auto-resize and chord
handle regressions. Include selected font and system-spacing changes and inspect
rendered output. A Simulator/fixture result is not physical iPad acceptance.

Before an iPad update, obtain a new saved-work check and fresh stopped-app paired
backups, independently derive the current reference policy and verify protected
content before and after normal launch. Do not reuse Build 243 authorization,
stop proofs or any older metadata exception. No device action is included in
source verification. API recognition, backend, billing and release work remain
outside this ticket.
