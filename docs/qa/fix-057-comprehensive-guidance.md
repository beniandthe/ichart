# FIX-057 — Complete first-use guidance sweep

Owner: root. Source: `.build/offline-readiness-20261130/source`. Exact tested implementation: `1680c7253fb2d9057d5a5369ed9e58cb89a7110c`, branch `codex/fix057-comprehensive-help-20261130`, based on the accepted Build 225 commit `70054cae1e2c9c389336c995e59f5bf205b3d848`. Build 1.9.5 (226) is installed and preserved. The user accepted the Guides and How To on November 30, 2026 and requested the verified fixes join the December 1 official 2.0 release. The subsequent `codex/release-2.0-docket-handoff-20261130` change records acceptance and handoff only; it changes no application/test/configuration inputs and does not certify a new 2.0 artifact.

The audit follows the current normal entry points and callbacks, including layout, selection, render mode and access conditions. Historical docket descriptions are not the behavior oracle. The mixed original checkout, parked API/research, free-beta policy and backend remain intact.

## Navigation and first use

How To grows from 14 to 30 task articles. Local search matches article titles, introductions and instructions, with a clear no-results state and a reserved Clear Search target. A matching article opens automatically; opening an article exposes all its instructions without another group-disclosure step. Topic identity resets a search when moving to FAQ, policies or other topics. Search uses the existing stable Keyboard/Scribble field; Help enables its containing text-entry scroll support.

Quick Start now explicitly practices `C | F | G | C |`, so a blank page produces actual selectable measures before the measure-edit step. It explains the missing opening edge. The optional tour remains optional. Disabled practice-start text distinguishes access checking from chart capacity.

## Coverage matrix

| Reachable area | Current behavior and guidance checked together |
| --- | --- |
| New Chart / layouts | Layout preview, Back/Cancel, setup, Create Blank Page; both blank styles and visible Rhythm staff. |
| Charts | Open, live title search, sort, preview sizes, rename, independent duplicate, creation capacity. |
| Chart deletion | Confirmation, bulk search-result scope, hidden selections, Project/cloud links, retained PDFs. |
| Projects | Create/rename/delete, add existing/new charts, link removal, separate instrument variants, read-only groups after access ends. |
| Select / chords | Pencil versus finger, direct move, beat-one and left-barline positioning, selected width handles, overlapping chords, reset width, correction/deletion. |
| Written measures | Short/upward/downward single/double bars, inferred opening edge, exact middle/right placement, finish-row fitting, movable measures and attached ink, shared resize edges. |
| Measures / layout | Add after/stack/opening/double-bar measure, inside/after repeat, delete one/range, merge, row moves, equal widths, conditional availability. Legacy automatic-row fitting is distinguished from written-paper rows. |
| Repeats | Named Start/End shortcut, correct last-measure selection, Cancel, Repeat This Measure, remove repeat, overlapping target choice. |
| Endings | Roof/hooks/labels, Automatic/Manual review, first/last measures, open/closed edge, local movement/length/height arrows, second-tap editor, conditional reset and removal. |
| Write & Render | Automatic and Manual separately; rendering-mode pictures paired with names; suffix spacing, independent progress, paper-specific guides, retained unplaced ink. |
| Recovery / reviews | Guess versus user edit, missing/unclear writing, Fix Writing, selective rewrite, changed-source correction, reviewed endings, draft erasure versus retained source/Free Ink. |
| Free Ink | Staff/measure/chord attachment, raw reminders, recognized accents/fermatas, Rhythm marcato target limits, bare-staff attachment, floating/restore/delete. |
| Text / Scribble | Initiating Pencil tap, adjacent input choices, whole-cue size/Bold/Italic/alignment, multiline input, free cue dragging and measure leader. |
| Form Markers | Current palette; shared canonical meanings for each sign, placement, move/size/delete, fixed staff geometry. |
| Time Signature | Presets/custom bounds, Continue before mutation, selected-plus-following count, 0 case, missing-measure creation, next/end scopes and Cancel. All scope buttons have visible names. |
| Header | Typed/handwritten versions, clear handwriting, field-only Apply/Cancel semantics. |
| Key / transposition | Selection prerequisite and scope for measure changes, active-key spelling, instrument display, cumulative transpose and display-offset reset. |
| Appearance / export | Style versus musical layout, fonts/Customize/premium retention, engraving/readability, explicit system spacing, fixed annotation geometry. Saved PDFs are snapshots, requiring a new export after edits. |
| PDF library / import | Files/title/Import, local copy, source sections, search/sort, share and retained original. |
| Editable PDF conversion | Personal selectable-text PDFs, clear barlines, supported structure, 4/4/even spacing, source comparison, per-measure correction, parser limits, open-review retention and save/access recovery. |
| Converted source | Save opens editor; Charts row three-dot menu → View Original PDF is the actual return route. |
| Setlists | Create/add, Edit before reorder, song context actions, replacement import, remove versus source deletion, offline availability. |
| PDF load errors | Missing, corrupt, locked or empty documents show a nonblocking recovery message using the existing load; valid replacements clear it. |
| PDF reader | Scroll pages versus Previous/Next Song, Done, unavailable/empty/removed states and replacement actions. |
| Setlist cloud | Eligible online backup/restore, linked PDFs, automatic sync after enrollment, retained local lists after downgrade. |
| Forums | Search submission/paging, details/badges, actual publication routes, queue retry/withdraw, fixed publisher-view PDF, saved-copy use, voting/comment drafts/history. |
| Safety | Chart Safety versus comment flag; report reasons, block confirmation and outcomes. No unsupported profile or vote-removal promise. |
| Account | Sign-in/signup fields, email verification/replacement, password recovery, identity completion, offline reconnect, refresh, sign-out and account-deletion/billing distinction. |
| Plan | Free-beta, paid and checking presentations use the available membership/billing/retry labels; saved work remains usable. No policy or activation change. |
| Chart cloud | Explicit initial backup enrollment, later eligible updates, restore, failure retry and changed-local-library recovery. |
| App settings | Light/Dark versus PDF contents, global rendering preference versus chart-owned appearance. |
| Help / support / privacy | Guide entry and symbol legend, topic search, support route, optional diagnostic sharing versus user-shared local performance report. |
| Save / load failures | Retry Save, truthful library save errors, protected Retry Loading and retaining the installation on persistent failure. |

## Boundaries

No recognition model, write/render readiness, timing, content serialization, saved geometry, backend, paid rollout or public release is changed. Help does not teach parked My Handwriting, dedicated Rhythm recognition, Recognition Study or developer diagnostics as public features. Native large-text checks do not resume the canceled physical VoiceOver task.

Runtime checks and final source/artifact pins are recorded in the private `.build/fix057-comprehensive-help-20261130` evidence packet. The first preflight executed 49 cases: 44 passed, five failed. It compiled 708 unchanged app/unit-test Swift files. The retained failures identify three article-navigation failures and stale source/PDF wording expectations; their detailed diagnosis is part of the next run, not final validation. The corrected Help navigation/search/topic cases passed all nine checks at regular, 360-point and largest text sizes in preflight R3. Its remaining two failures concerned an undersized scope Cancel face and PDFKit initial-layout timing in a new fixture. R4 passed all 10 selected scope/PDF/cloud cases after the shared-size Cancel repair and correct fixture settling. R2 was a retained build failure in a synthetic PDF option-type expression and executed zero tests. These preflights do not replace the final combined head-specific gate.

The final reference also names the custom one-measure/remove-repeat, edit/remove-ending, start/end-ending and above/below text pictures. Reused rendering/review artwork is explained by context; whole-draft clearing is distinguished from stroke erasing. The first combined run is retained at `native-final-r1`: 476 pass, three failures, one optional-private-replay skip. Two failures were old expected Forum instructions. The menu check first timed out locating a lazy font row (captured in its screenshot), then reported a cleanup/deinit exception; its fixture now scrolls the real font list before looking up that row. The final selection omits the unsupplied optional private handwriting replay rather than treating its skip as validation.

## Final verification and acceptance

At the exact tested implementation head, the final combined native run passed **479 tests, zero failures and zero skips**, across 50 nonempty selected classes. All 710 app/unit-test Swift inputs and membership remained exact. Three additional checks passed using the Simulator's actual largest system text setting, which was then restored. The final signed build held 1,470 complete inputs unchanged; all 56 staged app members match. The native summary records one view-update publishing warning in unchanged canvas-host code, separately from passing tests.

After the user's fresh saved-work/unlocked-device reply, two independent stopped-app backups matched 113 files / 62,398,657 bytes each. The exact signed Build226 installed and passed five direct original-comparator checks: installed-stopped and two independent full readbacks after each of two controlled normal no-argument launches. All 35 charts, 856 ink archives, 41 PDFs, one project and three setlists retain complete musical/layout/chord/ink content. Startup/sync/cache metadata is classified separately with zero unclassified changes. No recovery/reinstall was required; device execution is disarmed.

Detailed final local evidence: `.build/fix057-comprehensive-help-20261130/VERIFICATION.md`; device completion: `.build/device-backups/2026-11-30-comprehensive-help-build226/root-installation-complete.json`. These private packets stay local and do not include a new 2.0 signed build or Apple outcome. User acceptance closes FIX-057; the release owner must verify the combined 2.0 source, version/build, paid-plan integration and distribution separately.
