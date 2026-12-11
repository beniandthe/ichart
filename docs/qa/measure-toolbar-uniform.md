# Uniform measure and repeat controls — Build 248

Owner: Codex / iChart Fix Docket. Base: verified Build 247,
`0a4389ad4e5709c252127f11ee3f59bb9fcf212b`.
Implementation: `codex/measure-toolbar-uniform-20261207`.

## Report and cause

The user accepted selective page deletion, then reported that Delete Range and
Delete Measure were oversized and misaligned beside the compact add actions.
The wrapping Measures fallback proposed the full row width to deletion buttons,
whose alternate-label sizing also requested unlimited horizontal expansion.
Insertion controls had finite widths, while Done used its intrinsic size.
Repeats had the same mixed sizing and a nonwrapping compact ending-action row.
This audit establishes the current cause, not that Build 247 introduced it.

## Change and guidance

Measures and Repeats use one bounded, centered, wrapping layout. Each action,
menu trigger and Done receives the same width and a shared height measured from
real wrapped labels, including alternate state labels. Deletion remains red,
selected states remain blue, and all confirmation, cancellation, disabled-state
and action behavior is retained. Sidebar buttons keep their existing full-column
faces. Other editor tools retain their existing sizing semantics.

The same concrete action button remains a separate SwiftUI type to preserve the
existing compiler/runtime boundary. The extraction makes that shipped component
available to native layout checks. Existing top helpers, action labels,
accessibility hints and How To still describe the unchanged actions; no new
user step or guidance wording is required for this layout correction.

## Verification

The exact frozen product/test/config content is bound by the private
`UI-V4-CONTENT-MANIFEST.json` (1,555 files, SHA-256
`b6a9f60d201a6465c6ab94b8d50b6428b385b42e8e98ec4c94c86d53d910da52`).
Final committed product content must remain byte-identical to that observation.

- **Scoped native core:** 61 executed, 61 passed, no failures or skips. This
  includes all four new equal-face/caption/state tests at 340/800/1160-point
  hosted widths, Large and Accessibility 3, and the existing command-layout,
  action-symbol, modal-input and configuration suites. The 1160-point component
  surface is not claimed as physical reachability beyond its host scene.
- **Actual app:** two executed UI methods, two passed, no failures or skips.
  Each method loops both chart styles, giving four style/width combinations.
  They enter through real editor controls, create a repeat, check uniform
  Measures/Repeats cells, cancel a range, immediately insert inside the repeat
  before changing tools, cancel the single-delete confirmation, insert outside
  the repeat and use Done. The narrow toolbar itself is constrained to 340
  points. The passing settled screenshots were visually inspected.
- **Initial correction:** the first layout pass exposed a restored add-button
  hit-region problem after Delete Range → Cancel. Each insertion button now
  refreshes its transient identity as range selection starts/ends while the
  layout keeps its slot. The final actual-app test proves a real insertion
  immediately after cancellation. Earlier failed/stopped runs remain retained
  and are not used as passed gates.
- **Test repairs:** source checks follow the extracted press-feedback component;
  the gap oracle accounts for intentionally hidden reserved cells while still
  requiring 8-point gaps between actual adjacent slots; common native hosts
  explicitly enable accessibility, fixing the isolated value-label fixture.
  Existing assertions about actions, captions and geometry remain intact.

### Explicit wider-test limitation

The wider native run executed 70 tests: 66 passed, four failed, no skips. The
four failures are hosted accessibility lookups for document header, large-text
purpose, repeat sidebar and text Above controls. Their screenshots show those
controls painted, while native lookup omits the corresponding subtree.

All four were then actually executed without rebuilding against an exact clone
of the preserved Build 247 app and native test bundle. All four failed at the
same first control lookups. The old source remained clean at
`0a4389ad4e5709c252127f11ee3f59bb9fcf212b`; both original and cloned 822-file
product trees remained identical before/after. Current shared native hosts have
an added accessibility-enable setting, so this is a recorded harness difference,
not a claim that both harnesses are byte-identical. Paired fixture stage/width
and attachment checks qualify the comparison.

An additional diagnostic attempt aborted in the native XCTest concurrency
allocator. It supplies no passing evidence and does not identify a production
or accessibility-getter cause. Its extra getter diagnostics were removed.

This is **private iPad retest qualification**, not an all-tests-passed or release
qualification. The four pre-existing hosted lookup failures remain open as a
separate test-infrastructure follow-up. API recognition stays parked. No device
restart/install is included in these results; current saved-work status and
fresh stopped-app backups are required for that next action.

Private local receipts, failed evidence and comparison attachments:
`/private/tmp/ichart-measure-toolbar248-20261207`.


## Installation and acceptance — December 8, 2026

Normal iChart 2.1 (248) at committed source
`62efb0276640a2892746017f6cdd32a1b23cfb7f` was installed after fresh
independent stopped backups. Prelaunch and controlled normal postlaunch
comparisons preserved all saved charts, chords, layout, original/source ink,
PDFs, setlists and project data, with zero unclassified changes. Whole
containers legitimately differ by classified metadata; byte equality is
claimed only for the independent copies within each phase. Normal handoff
left the app running with no diagnostic arguments.

The user reported the controls were better and requested the next ticket.
This closes the bounded UI correction. The wider native accessibility failures
above remain separately tracked; acceptance does not relabel those tests as
passing or qualify an App Store release.
