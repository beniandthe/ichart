# FIX-070 measure movement and resizing

## Current resize correction — December 9, 2026

Remove special legacy fixed-first-left, terminal-only and unfinished/oversized
resize restrictions. Available edges use clear real page/neighbor boundaries,
not an arbitrary legacy cap. Preserve touched-edge capture, preview/commit
agreement, no-op/cancel behavior, musical content, identity and original ink.
Integration/results are pending under the [final checklist](2.1-final-verification-checklist-20261209.md).
Accepted Build 241 behavior and restrictions below are historical; they do not
certify this correction. No installation is authorized.

Target: iChart 2.1, local Build 241. Implementation branch:
`codex/fix070-measure-integrity-20261206`, based on
`7e49b816103c3edf3ea4ba9491c649fae9503035` (the scoped 2.1 docket atop
Build 240 source). Implementation HEAD: `2015fea364b135251f7a0951973b8005b3117e78`.
The user accepted moving and resizing in both chart styles on December 6.
No App Store submission is included.

## Build 241 defects and scope — historical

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

## Final verification and acceptance

The durable private receipt root is
`/Users/benirossman/.local/share/ichart/qa/fix070-241-20261206-2015fea`.
Earlier failed runs remain available; they are not counted as passes.

- Portable suite: 2,490 total, 2,394 passed, 96 optional skips, zero failures.
  After the UIKit-only type annotation, the scoped portable suite passed 109
  tests; final fixture-only native changes did not change portable inputs.
- Final exact-head native suite: 418 total, 416 passed, two opt-in private replay
  skips, zero failures.
- Actual-app UI: both row-layout tests passed, with four inspected regular/narrow
  screenshots spanning both chart styles. An earlier Simulator preflight failure
  is retained separately.
- Normal paid Release 2.1 (241) artifact passed signing and identity checks.
- Fresh paired stopped-app backups, installation, prelaunch and postlaunch
  protected-content checks passed. Saved content includes 22 charts, 565 ink
  archives, 42 PDFs, four setlists and one project. Seven preexisting unavailable
  PDF links were preserved unchanged under an exact baseline policy; the initial
  strict backup failure is retained and was not reclassified as a pass.
- Independent preservation audit: 66 checks passed. The separate normal-launch
  handoff audit passed ten checks. Startup/access-clock/cache metadata and one
  backup acknowledgment were classified separately from exact musical content
  and ink preservation.
- Physical iPad: the user reported that moving and resizing work in both chart
  styles and requested the next ticket. This closes FIX-070. A fresh physical
  save/reopen or export result and every matrix combination are not claimed by
  that short acceptance; automated roundtrip and geometry checks remain distinct.

The accepted implementation, signed artifact, private source archive and device
backups remain preserved. FIX-071 starts separately from this accepted source.

The screenshot supports a visible empty selected bar and crowded following row.
It does not establish the model, binary or a coordinate root cause. The affected
chart was not found in the current read-only library, so exact-case replay is
not claimed. Existing extra measures cannot safely be automatically removed:
legitimate written measures and previously generated gap measures share data.
Do not delete user content by inference.
