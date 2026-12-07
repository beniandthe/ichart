# FIX-070 measure movement and resizing

Target: iChart 2.1, local Build 241. Implementation branch:
`codex/fix070-measure-integrity-20261206`, based on
`7e49b816103c3edf3ea4ba9491c649fae9503035` (the scoped 2.1 docket atop
accepted Build 240). This is not an App Store submission or device acceptance.

## Defects and scope

An intentional backward move leaves space between existing bars. The shared
missing-measure recovery treated that space as an enclosed missing bar and
inserted another measure. Decode used the same recovery, so omitting the call
only during a drag would not fix save/reopen. Optional paper-layout gap intent
now distinguishes edited empty space from historical missing-bar recovery.
Move and resize previews and commits share the same position proposals.
Split and deletion propagate the intent; explicitly writing a chord or redrawing
a boundary can still author a measure in the space. Historical unmarked gaps
retain deterministic recovery without a layout-version migration.

Resize recognition previously checked the current Pencil location after the
pan threshold, losing the original grip or accepting a grip crossed later.
The canvas now captures the measure, edge and Pencil origin at touch-down,
keeps pre-recognition movement and cancels stale admissions after relevant
selection, mode, geometry and lifecycle changes. Shared-edge bounds constrain
both neighbors; a blocked drag does not save an invisible normalization.
Older Simple/Rhythm rows no longer show an outer-left grip whose offset cannot
be stored by their width-only layout; paper-left and shared-left remain. A
committed oversized Rhythm terminal-right edit uses existing paper geometry,
adopting captured rows into the current chart only on effective release.
Stationary, blocked or cancelled contacts keep legacy data unchanged. The
unrepresentable oversized unfinished Rhythm grip is hidden consistently in the
renderer, target provider and admission path. The 900-point legacy model limit
and other notation layouts remain unchanged.

The Select helper, written-measure resize guide and How To describe the
handles, width/system limits and retained gaps together with the behavior.
No new workflow stop, recognition API change or backend change is included.

## Executed evidence so far

Private receipts are under `/private/tmp/ichart-fix070-20261206/` and remain
outside source control. These preliminary runs do not certify a final candidate.

| Run | Actual result | Meaning |
| --- | --- | --- |
| `red-move` | 1 test, 18 assertion failures, no skips | Original production reproduced extra bars in both styles. |
| `green-model-first` | 18 portable tests passed, no skips | New intent policy plus historical recovery controls. |
| `red-resize-native` | 3 tests failed, no skips | Original resize admission and maximum preview/save mismatch reproduced. |
| `green-resize-native` | 60 passed, 7 failed, no skips | All admission, bounds, existing gesture/workflow/performance and guidance checks passed; new native model fixtures failed normalization comparisons. |
| `green-model-native` | 8 passed, no failures or skips | Corrected fixture uses actual persistent ink setter; all whole-chart/measure and exact archive comparisons retained. |
| `red-legacy-parity` | 2 tests failed, 11 assertions, no skips | Isolated oversized terminal-right and fixed-margin leading-left preview/save disagreement. |

Each listed receipt records unchanged source during that run. The native
fixture correction canonicalizes ink before the baseline roundtrip: it does not
relax source preservation or change production normalization. The failed
receipt is retained.

## Remaining gates

- Execute the final supported wide-legacy preview/commit and cancellation regressions.
- Freeze and commit the complete candidate; run portable, relevant native and
  actual-app UI checks against that exact source and generated project.
- Verify normal paid Release signing and exact 2.1 (241) artifact identity.
- Obtain current saved-work confirmation, make fresh stopped-app paired backups,
  install and compare protected saved content before and after normal launch.
- Physical Apple Pencil retest in both styles: repeated backward/forward moves,
  shared and terminal edges, later pages, compact/custom spacing and narrow
  windows; save/reopen and export.

The screenshot supports a visible empty selected bar and crowded following row.
It does not establish the model, binary or a coordinate root cause. The affected
chart was not found in the current read-only library, so exact-case replay is
not claimed. Existing extra measures cannot safely be automatically removed:
legitimate written measures and previously generated gap measures share data.
Do not delete user content by inference.
