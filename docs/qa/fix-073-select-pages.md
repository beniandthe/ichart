# FIX-073 — Select pages, delete and confirm

## Confirmed populated-page contract — December 9, 2026

Pages remain selectable/deletable regardless of ink, symbols, endings or other
artifacts. Population does not disqualify a selected page. Every deletion needs
confirmation; selection/Cancel/Close changes nothing. Preserve surviving source
and existing at-least-one-page/stale-plan protections. Remove obsolete unused-
trailing-only deletion code and population-refusal leftovers. Do not silently
drop unrelated retained ink. Latest cleanup/results are pending under the
[final checklist](2.1-final-verification-checklist-20261209.md). Build 247 selective deletion
and Build 248 controls were accepted historically; no new install is authorized.

Recorded December 7, 2026. Target normal iChart 2.1 (247). The selected-page
source and focused automated checks passed; selective deletion was later
accepted on Build 247. Those are historical receipts, not the latest gate.

The user rejected Build 246's trailing-unused-only interaction. The requested
flow is **Delete Pages → tap pages to select → Delete → confirm**. The installed
246 app, its clean source, signed artifact and preservation packet remain
separate and unchanged.

## Requested behavior

The chart-title menu opens Delete Pages. Actual page previews are interactive:
tap to select or deselect, show a clear selected state and the selected count,
and enable Delete for a valid selection. First, middle, last and multiple pages
can be selected, including pages with music or handwriting. Keep at least one
page in the chart. Selection, opening confirmation, Cancel and Close do not
delete content. The confirmation identifies the selected pages and explains
that their music, text and handwriting will be removed.

Confirm applies the exact reviewed batch. Undo Delete Pages restores that batch
while the chart remains unchanged. Refreshing or changing the selection after
a confirmation was prepared invalidates it. New parent edits, native ink or
pending recognition cannot be overwritten by an older plan or Undo snapshot.

## Retained content and layout

Delete source measures belonging to the selected actual layout pages, clean
references to removed music and annotations, and preserve surviving source
identity/order and manual row/width intent. Remaining music retains its previous
effective key and meter; deleting an earlier modulation cannot reinterpret it.
Do not transpose retained chord/note pitches or reset spelling/sizing intent.

Title, credit, style, header mode and handwritten-header data belong to the
chart and remain. The new first page uses the normal chart header, so remaining
content can repaginate. Do not alter spacing or hide paper to force arithmetic
page-count subtraction. Actual resulting layout is the source of truth.

Page Free Ink, chord draft archives, measure ink, converted marks and Restore
Ink sources need explicit ownership and remapping. Remove only selected-page
content; keep retained ink and its recoverable sources aligned with their
surviving measures/chords/pages. The former refusal policy for unknown or
boundary-crossing selected-page contents is superseded: population must not
block confirmed deletion. Preserve surviving handwriting/source under the
reviewed batch instead of silently dropping unrelated retained content.

Use the existing explicit live-canvas preparation only for page management.
Do not add a new stop to ordinary Write & Render, Free Ink or saving. The menu,
visible page helper, confirmation, accessibility and How To must teach the same
actions and recovery path.

## Verification scope

- Model/native: first/interior/last/noncontiguous and batch selection, populated
  pages, at-least-one retention, empty/invalid selection, reference cleanup,
  effective key/meter, source-ID uniqueness, stale plan/Undo and save/reopen.
- Native ink: retained and removed page/measure/chord/source handwriting,
  floating/attached converted marks, first-page header and legacy coordinates;
  concrete rejection for malformed or ambiguous archives without mutation.
- Real app UI: both supported styles at regular and narrow widths, selection
  highlight/count, confirmation Cancel and confirm, batch Undo, Close, normal
  save/exit/reopen and writing-tool document-action locks. The existing
  populated Turnaround Study fixture is legacy Lead Sheet; it must not be
  mislabeled as populated Simple/Rhythm coverage. Native tests cover those
  populated styles separately. No new production QA hooks are required.
- Final: exact clean source, relevant executed checks, normal signed 2.1 (247)
  artifact and strict local verification. Only then request fresh saved-work
  information before stopped paired backups, install and preservation checks.

The known compact Rhythm half-height synthetic replay failure remains a
separate pre-existing issue, reproduced on exact pre-246 source. This ticket
does not resume recognition API work or weaken that fixture's assertions.
API recognition remains parked; no backend, billing or release action is part
of this change.

## Executed checks and limits

- `portable-focused-v2`: 467 tests passed, zero failures, including deletion,
  reference cleanup, key/meter, row ownership, repository and import regressions.
- `native-focused-v2`: 131 tests passed, zero failures or skips. Executed classes
  include 10 new core methods, five native ink-remap methods and 14 review methods.
- `app-ui-v2`: all four methods passed with zero failures or skips. Actual app
  controls exercised both styles from normal and narrowed editor contexts:
  first/interior/noncontiguous selection, exact counts and selected state,
  confirmation Cancel/confirm, Close with abandoned selection, batch Undo and
  normal same-process save/exit/reopen. The populated demo case is legacy Lead
  Sheet; populated Simple/Rhythm source preservation is native/model coverage.
- The full-screen review retains the Simulator window width even when launched
  from the narrowed editor fixture. Separate native hosted-sheet checks constrain
  the real sheet to 420 points and 340 points at Accessibility 3. They verify
  wrapped guidance, visible controls, selection/deselection and non-destructive
  Close in both styles. Root inspected settled selected-page captures. These are
  Simulator observations, not physical Split View or Apple Pencil acceptance.

Initial failure evidence is retained. The first portable attempt assumed a large
cue offset would leave its paper, but existing layout clamps it. The repaired
fixture proves that existing behavior and separately proves refusal for a
rendered annotation taller than its paper. No production safety check was weakened.
The first app UI attempt accepted a page's barely visible edge and used ambiguous
nested alert-button labels. The corrected harness requires a stable 44-point
interior target and exact alert identifiers, retaining every behavior assertion.
The first native captures were mid-presentation; final mount readiness waits for
the cover and nested navigation transitions to end before assertions/capture.

All passing receipts record unchanged source during each run. They execute on
frozen dirty snapshots based on `93869df53c5c8370de31a721695ab2d5df60d837`,
not on a subsequently created commit. The private final-source qualification
binds complete protected file membership/hashes, exact receipts and source states
to the clean signing commit. After the actual app UI pass, only its uncompiled
native-test mount helper changed; app and app-UI compiled inputs stayed identical.
Normal signed 247 verification, fresh stopped-app backups/install/readback, and
user acceptance are separate gates. No Build 247 physical result is claimed here.
