# FIX-073 — Delete unused trailing pages

Recorded December 7, 2026. Target: normal iChart 2.1 (246).

**Historical Build 246 status:** normal 2.1 (246) was signed, installed and
verified through fresh stopped backups and pre/post normal-launch preservation.
All 22 charts, 564 saved ink archives, 42 PDFs, four setlists and the project
remained protected. The user then rejected the trailing-unused-only interaction
and requested selectable pages with a Delete confirmation. This implementation
is superseded by [the Build 247 scope](fix-073-select-pages.md); FIX-073 is open.
The selected test evidence and retained failures below belong to Build 246,
not the new selectable implementation. Its immutable source/artifact and
private preservation receipts are retained separately.

## Source and evidence boundaries

The production implementation was frozen at
`4172a933bf077c4e0a98007db66767c603115c08`. The current clean verification source is
`944477f09434d446f4cb571da93713506f2c1f01`; its subsequent changes are tests and
documentation, with the product implementation unchanged. The earlier
regular-width app test used a pre-4172 candidate based on `ef30a6b` plus its
recorded candidate diff. A source-unchanged receipt binds a run to its actual
inputs; it does not turn a dirty candidate into a clean commit.

Counts below are executed test methods, not the number of chart styles or tool
combinations exercised inside a method. Simulator fixtures and native synthetic
ink tests are separate from physical Pencil input, private-chart testing and
saved-data readbacks on the user's iPad.

## Behavior and limits

Open the chart-title menu → **Delete Unused Pages…**, beside **Add Page**.
The review shows the actual page previews, page numbers and protection reasons,
starting at the final page. **Delete Page** removes one eligible final page per
tap; repeat to remove page three and then page two. The first usable page and
at least one measure remain. **Close** returns to the chart and preserves any
completed deletion. **Undo Delete Page** restores the latest deletion while its
expected chart still matches; restoration writes a fresh modification time.

Pages are layout output, not stored records whose count can be decremented.
Removal trims only the proven unused trailing source rows/boundary. It requires
a complete, unique trailing measure suffix, a reduction of exactly one actual
layout page and unchanged earlier-page geometry. It preserves surviving source
systems and fields without general measure-deletion reflow or ink detachment.
Blank structural staff lines and barlines alone do not make a page used.

Interior-page deletion is outside this build: no guessing of page-index or ink
remapping is permitted. This action does not hide paper, clear content to make
a page deletable, or expand ordinary automatic pagination/overflow-collapse
behavior. The review retains raw writing rows that a reading-only PDF may omit.
Its fixed-paper geometry and page painter are shared with production layout;
opening or scrolling the review creates no PDF files.

## Content and live-canvas safety

Music, text, meter/key changes, cues, sections, repeats/roadmap objects and their
sources/attachments protect the affected page. Floating marks' current and
original Restore Ink positions must remain safely located. Content crossing a
page boundary, unknown ownership, malformed/nonfinite archives or invalid
source geometry blocks removal rather than discarding content. Saved coordinate
capacity alone does not establish ink occupancy.

Native assessment decodes and projects page Free Ink, chord drafts, measure
rhythmic ink and converted-symbol source archives before and after the proposed
change. Full stroke identity, geometry, transforms, appearance and masks must
remain intact on retained paper. First-page header ink retains its header frame.
Portable model tests cannot establish real PencilKit archive placement; their
results are not substituted for native projection checks.

Opening the review explicitly prepares the resident canvas before capturing the
chart snapshot. **Delete Page** and **Undo Delete Page** reattest it immediately
before mutation, merging pending ink into the latest parent chart without
replacing newer edits. The provider is not invoked during SwiftUI model
initialization. A current stroke, queued analysis/recognition, pending geometry,
conflicting dirty parent ink or missing canvas preparation blocks mutation.
Pending recognition is not cancelled and source ink is not cleared.

A changed snapshot refreshes the review and refuses that stale action. Undo also
requires the exact expected post-deletion chart, so it cannot overwrite later
work. A blocked check explains the reason and offers **Check Again** inside page
review. For a pending manual preview, the visible instruction is **“Finish the
chord preview before deleting a page.”** Rendering/finishing that preview is the
recovery; clearing ink is not. No new global stop is added to writing, rendering
or saving. The resident canvas availability guard remains unchanged.

The review helper, page reasons, action accessibility labels and in-app How To
use the same control names. **Write & Render** and **Free Ink** retain their
active tool and guidance when document settings are opened and dismissed;
**Add Page**, **Delete Unused Pages…** and **Header** stay disabled until **Done**.

## Completed verification

| Receipt / source | Executed result | Scope and qualification |
| --- | --- | --- |
| `portable-final-r3`, clean `944477f` | 457 passed, 0 failed, 0 skipped; exit 0; source unchanged | Selected model, editing, layout and page-removal regression checks. |
| `native-scoped-final`, clean `944477f` | 96 passed, 0 failed, 0 skipped; exit 0; source unchanged | Nine classes covering page policy, native projection, review, live-canvas preparation, guidance, PDF export, System Spacing ink/default migration and command policy. |
| `actual-app-ui-regular-v1`, pre-4172 candidate | 1 passed, 0 failed, 0 skipped; exit 0; source unchanged | Both styles through real Add Page twice, Delete, Undo, Close/reopen, deletion to one page, normal save/exit/reopen and existing first-page music protection. This was not a clean-944 run. |
| `actual-app-ui-narrow-locks`, clean `944477f` | 2 passed, 0 failed, 0 skipped; exit 0; source unchanged | Narrow page workflow in both styles, plus real writing-lock checks for both styles and both writing tools. Page reasons and visible previews are asserted in the app-process UI lane. |
| `actual-app-ui-spacing`, clean `944477f` | 1 passed, 0 failed, 0 skipped; exit 0; source unchanged | Existing narrow System Spacing case exercises the scrolling title-menu entry, Cancel and Apply in both styles. |
| `native-final`, clean `4172a933` | 706 executed: 703 passed, 3 failed, 0 skipped; exit 65; source unchanged | Broad native selection, including all 12 passing native page-review methods. The three failures are retained and qualified below. |
| `cadence-host-r2`, 4172 production plus the test-host correction | 2 executed: 1 passed, 1 failed, 0 skipped; exit 65; source unchanged | The single/double-boundary replay passes; compact Rhythm half-height replay remains failed. This is not a passing cadence suite. |
| Isolated pre-FIX-073 `ef30a6b` control plus the same test-host correction | 1 executed: 0 passed, 1 failed, 0 skipped; exit 65 | Identical compact Rhythm Automatic/Manual failure sequence. Source, shared package workspace and built artifacts were unchanged. Confirms the failure predates FIX-073; the control remains failed. |

The app-process tests use normal menu entry and the resident canvas provider,
not test-only production overrides. Their successful deletion/Undo sequence
establishes availability behind the real full-screen review. Native review
coverage retains controls, top guidance, preview bounds, narrow/larger text,
Close, stale snapshot/Undo and transaction assertions. Actual user ink and
physical-device preservation are not inferred from these results.

## Failed and superseded lanes retained

- **Original baselines:** native `475 = 473 passed + 2 failed`, zero skips;
  portable `383 passed`. The two PDF failures were old fixtures expecting
  retired density presets to control pagination. Test-only corrections use
  explicit System Spacing, retain the page/row ownership assertions and add a
  compact-default control. Production pagination was not changed to fit the
  tests; corrected PDF methods pass in subsequent candidate/native runs.
- **Native V1 safety failure:** `10 = 9 passed + 1 failed`, zero skips. The
  invalid-source-geometry case incorrectly admitted nonempty ink with a 0×0
  source space. V2 added known source/anchor, complete stroke/mask and retained
  canvas-bound checks; subsequent native projection checks pass. The V1 receipt
  remains failed.
- **Hosted UI exploration:** `combined-native-v3` executed 55 methods: 45 passed,
  10 failed, zero skips. Retained images and AX dumps showed rendered controls
  whose hosted lookup missed either a NavigationStack group or scrolling
  SwiftUI descendants. Concrete control readiness and explicit test-host
  accessibility repaired the short-menu/component harness. An attempted shared
  menu container relocation did not fix scrolling discovery and was reverted.
  `scroll-menu-v1` remains `4 = 2 passed + 2 failed`, zero skips.
- **Result-import disk failure:** `ui-harness-v1` retains its reported
  `3 = 2 passed + 1 failed`, zero skips, and exit 73. Only enumerated disposable
  caches from completed checks were reclaimed; source, worktrees, signed device
  artifacts, QA evidence, private data and every iPad backup were preserved.
  Interrupted compile/import receipts are not presented as executed passes.

Only the two newly introduced hosted page-route/overflow cases were moved to
app-process coverage. All five original menu test bodies remain unchanged;
older hosted key/instrument/style scrolling cases are not certified by the page
workflow. The original hosted writing-lock method also remains. Its missing
Header lookup is retained as the third broad-native failure; the real app-process
writing-lock replacement now passes. Native command-policy coverage is selected
separately. The virtualized per-page reason-text assertion moved to XCUI; all
12 native review methods remain. No skip or silent handler call replaces a
failed interaction check.

The other two broad-native failures first could not discover the manual Render
action. An explicit accessibility environment in that test host exposed the real
replay outcomes: single/double boundaries pass, while compact Rhythm half-height
boundaries still fail drain/source assertions. The exact pre-FIX-073 `ef30a6b`
control, with the same accessibility-environment test change, reproduced the
same Rhythm Automatic and Manual failure sequence: one method, eight failed
assertions. Its source, shared package workspace and built artifacts remained
unchanged. Control receipt SHA-256:
`687ae6a168bdeb8a246f41b426cbcc64e2173a43d18494e96c085c77f17586d5`.

The compact half-height fixture produces a 20-point stroke below the existing
22-point vertical-rule floor. This is a known pre-existing compact short-barline
follow-up, independent of page deletion. Keep the failed fixture and recognition
implementation unchanged in FIX-073; the control is not a pass or a skip, and no
general handwriting-accuracy or source-loss claim is inferred from it.

## Pending parent-owned gates and handoff

- Retain the separately tracked compact Rhythm short-barline failure and its
  control evidence. The passing 96-method native selection does not certify
  that failed fixture or unselected hosted scrolling cases.
- The existing narrow System Spacing app-process case passed on clean `944477f`,
  with one executed method covering both styles. It is separate from the page
  workflows and does not certify every unselected hosted menu case.
- Bind the final clean source to the normal signed 2.1 (246) artifact and its
  compiler, version, bundle and profile verification. Signing is pending.
- Obtain fresh saved-work assurance before any iPad restart/install; take fresh
  stopped-app paired backups and compare protected chart/ink/PDF/setlist/project
  data before launch and after controlled relaunch. No Build 246 device action
  or preservation outcome is certified here.
- Record the user's physical acceptance separately. Interior-page support and
  physical Pencil/save/reopen/export coverage are not claimed by this record.

API recognition remains parked. The parent updates the pending items with actual
receipts; this consolidated record replaces stale append-only candidate status.
