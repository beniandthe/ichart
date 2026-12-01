# Fixed staff systems and nearby ending controls

Follow-up to the user’s Build 221 screenshot IMG_0360. Base 23f6173f2f1e9eeb4af1163a4bccbd1e8fbc7326 in the dedicated offline-readiness checkout, branch codex/fix055-fixed-system-artifacts-20261130. API recognition remains parked; no backend, billing or release activation is included.

## Behavior and guidance

- Move, Lengthen and Move Up or Down stay close to the selected ending. Essential controls use a bounded local search with independent 44-screen-point targets. A crowded nearby band can use the least-obstructive local position rather than sending the buttons and long leaders to empty paper at the page bottom. Shared geometry still drives display, drag routing, native adjustment handles and destination previews.
- Automatic system plans use authored rows/widths, explicit structural breaks and the chosen layout/density metrics. Rendered annotation bounds, endings, section/rehearsal labels and note/chord glyph extents cannot add row height or repaginate existing music. The prior musical-ending reserve exception is removed. Artifacts are placed visually on the existing paper; paper-edge clamps do not change staff geometry.
- Explicit measure/system/page layout and musical-context commands retain their structural behavior. Repeat signs retain local chord safety padding inside an existing measure and the existing beat-one/drag guide policy. Personal PDF exports retain their existing rendered-content/trailing-empty-row policy.
- The existing page-coordinate metadata retains canonical paper width when the last visible stroke or converted mark disappears. There are no dummy ink bytes or new required schema fields. Untouched legacy charts are not given inferred metadata on load; geometry is retained only at an actual edit or supplied explicitly. Original raw/source archives and source coordinates remain unchanged. Metadata height does not create empty trailing pages.
- Select, Repeats and How To guidance describe the nearby ending actions and fixed staff systems. System Spacing remains the explicit way to change spacing. An artifact can overlap other content when available room is exhausted; moving it does not create staff clearance automatically.

## Evidence lanes

The six new native geometry/canvas methods reproduced distant ending controls and vertical-adjustment staff movement on unchanged Build 221 production sources. The valid native RED executed 6 methods, all failed, 0 skips; all 697 app/unit-test Swift inputs remained unchanged. The initial attempt executed 0 methods because of two test-fixture compiler errors and is not behavioral evidence.

The portable baseline executed 16 methods: 14 failed and 2 passed with unchanged production/test guards. It covers both styles, paper/legacy, density/readability variations, artifact creation/edit/move/size/reset/delete/reopen, retained source data and explicit layout positive controls. Unsupported retired freehand-symbol scaffold persistence is excluded; supported converted Free Ink articulation persistence remains strict.

Final source-bound portable/native results, actual PDF/music-paint comparisons, signed build and stopped-backup/device readbacks are recorded separately under `.build/fix055-fixed-system-artifacts-20261130` and the Build 222 preservation packet. Physical Pencil acceptance remains a separate user retest.
