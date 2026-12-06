# FIX-064 — Saved PDF library audit and grid foundation

December 3, 2026. Owner: iChart Fix Docket.

## Corrected scope

The user clarified that the majority of saved iPad PDFs were affected. Work no
longer waits for a single named sample. A verified normal-app postlaunch
readback contains 41 saved PDF entries: nine personal imports and 32 chart
exports, with 40 distinct file hashes and 56 pages. The original readback is
read-only; private titles, extracted chords and page renders stay outside Git
and shared context.

A fresh read-only copy of only the physical iPad PDF directory was attempted
once. CoreDevice returned usage-assertion error 4016 before copying; no app
stop, restart or write occurred. The user was asked to connect/unlock the
iPad. These results therefore cover the verified local snapshot, not a newly
confirmed current device library.

Source branch: `codex/pdf-import-robustness-20261203` in the private isolated
task checkout, based on canonical main
`a352e26c21824c7b6caf833d8634b0123f22139e`. Final tested application source:
`8dc68c4114af8ea0687e8b8b9efd0edcdee4a673`. Final verification source is
`793e2ad04bdecf286522ba6b2ac8b59b569fab09`; its application/project diff from
the replayed application is empty and its extra change adds a suffix guard
test. Later documentation-only commits
do not certify another application implementation. No push, release, device
installation, backend or billing change occurred; API recognition stays parked.

## Executed full-library comparison

The opt-in Mac `PDFLibraryReplayTests` calls the production reader sequentially
for every manifest entry and tries chart creation in memory. It never starts
the app, library store or cloud reader, and never saves charts or PDFs. It
retains full private rows/errors, page metadata, durations and before/after
SHA-256 hashes. Per-file refusal is an inventory outcome, not an automatic
failure of the read-only runner. Passing that runner means the inventory and
preservation assertions completed; it does not mean the extracted music is
correct.

| Source category | Entries | Baseline drafts | Current drafts | Baseline issue-free | Current issue-free |
| --- | ---: | ---: | ---: | ---: | ---: |
| Personal imports | 9 | 8 | 8 | 7 | 7 |
| Saved chart exports | 32 | 2 | 15 | 1 | 1 |
| Total | 41 | 10 | 23 | 8 | 8 |

Baseline application: `c6199e02f66c57c2e54b3ba48c77772e0fb1a87c`.
Current application: `8dc68c4114af8ea0687e8b8b9efd0edcdee4a673`.
Every original PDF and the library manifest remained byte-identical in each
completed replay.

The current UI offers editable conversion for personal imports. The 13 newly
returned drafts are all saved exports; this is foundational reader coverage,
not a demonstrated improvement in the currently eligible personal-import UI.
Neither returned drafts nor issue-free parser results establish correct
measure counts, chord ownership or completeness against the visible pages.

Median production-reader time was about 305 ms before the grid work and
423 ms afterward; the current maximum was about 1,032 ms. These are Mac
snapshot replay timings, not iPad interaction or performance claims.

## Reproduced structural failures and implemented foundation

The previous fallback requires five equally spaced staff lines. A staffless
drawn chord grid has no general route unless it has literal text barlines or
supported iReal accessibility descriptions.

The new independent closed-grid route runs only after the existing staff
detector safely returns no systems. It does not bypass an unsupported-staff
error. It renders the PDF, finds narrow vertical rules with matching top and
bottom endpoints, retains printed outside boundaries and variable row lengths,
and consolidates nearby parallel bar styles within a fixed total span. It
keeps blank divided cells and wholly empty rows. Missing-edge chord content
must not disappear into an apparently complete prefix.

Text extraction uses the region inside grid rules; the existing staff route
keeps its prior above-staff region. Residual visible ink that cannot be
accounted for by selectable glyphs or verified paired repeat dots marks its
cell for source comparison. This is deliberately not a guess that a root plus
selectable 7 is dominant seventh when the visible major triangle was painted
as vector paths. PDF review explains the question-mark recovery, and How To
describes the closed-grid boundary and source-comparison behavior.

Actual saved-file diagnostics found four-point parallel rules. The initial
three-point grouping rejected them as tiny extra measures. A dedicated
regression failed on that admission rule; the bounded 4.25-point grouping
repair passes without transitive merging. The 13 additional drafts appeared
only after this measured change. The earlier new-grid candidate passed its
synthetic tests but produced no full-library improvement; that failed
real-corpus outcome remains retained.

No Write & Render scheduler, prompt, review gate or ink-consumption code changed.

A further regression reproduced visible chord labels disappearing when their
font selection bounds crossed a row endpoint. Grid membership now uses the
label's vertical midpoint; the existing staff text band is unchanged. Unknown
text anchored inside a grid cell also remains in review instead of silently
becoming a blank measure. Both cases have explicit regression coverage.

## Native and Mac verification

- Final native iPad Simulator gate: **81 passed, zero failed, zero skipped**
  at exact clean `793e2ad`. It runs the chord parser, PDF draft, staff import,
  workflow and grid classes. Original source, commands and results are bound
  before and after execution.
- Final Mac grid suite: **nine passed, zero failed**, covering exact rooted
  chords, internal/terminal blanks and empty rows, parallel rules, page border,
  form box/ending hook/text-stem rejection, missing outside edge refusal and
  vector-quality uncertainty, font bounds crossing row endpoints and retained
  unparsed cell text. A later source review proposed a raised suffix just
  outside the row as another possible silent-loss case. Its targeted fixture
  already passes the complete-chord-or-explicit-review requirement at
  `793e2ad`; no speculative production repair was applied. This proves that
  fixture, not all possible out-of-band typography. The private run directory
  is named `grid-suffix-red` but the actual execution result is nine passed;
  its name is not evidence of failure.
- Earlier red grid source `ce18020` had one passed and three failed methods:
  two explicit unsupported-grid failures and a first-construction PDFKit/ICC
  decoding diagnostic inside `XCTUnwrap`. Evaluating framework construction
  before the assertion retained all non-null/text/byte checks and allowed that
  first case to reach the reader. No error suppression or expected-failure
  workaround was added. The exact framework initialization cause is not proved.
- Four-point parallel-rule red at `4d4e0a7`: five passed, one failed. Final
  width green at `0d99c02`: six passed. Font-boundary red at `39e4fdd`: six
  passed, one failed; final text-retention green at `8dc68c4`: eight passed.
- The earlier 11 hosted Help/PDF interaction failures remain unresolved. This
  native/core verification does not supersede them or certify Keyboard/Scribble
  or physical PDF-review acceptance.

The dedicated Simulator is shut down and its data retained. No physical iPad
test, installation or saved-library mutation was performed.

## Open accuracy work

1. Verify the complete visible measure/chord sequence, not just draft admission.
   The iReal sample contains printed cells absent from its numbered embedded
   descriptions, plus a form instruction mixed into chord text. The current
   metadata route remains unqualified for these cases.
2. Audit staff-system opening/clef gutters. A representative repeat-opening row
   contains eight visible musical measures but the reader returns nine fields.
   This needs an independent geometry regression before a safe repair; do not
   simply delete narrow or empty leading measures.
3. Separate closely printed roots within one measure without merging genuine
   quality, alteration or slash-bass runs. Some real drafts still contain
   concatenated chord strings.
4. Confirm every newly detected grid row and cell against rendered pages.
   Missing outside boundaries, mixed rule endpoints and normal-size invisible
   text can still defeat the conservative grid admission. Residual ink flags
   require refinement and visible correctness checks, not a larger suppression
   threshold merely to increase the issue-free count.
5. Image-only pages remain unsupported. Some PDFs have blank/image pages after
   otherwise readable music. Define and test how to distinguish a genuinely
   blank page from lost raster music before ignoring any page or adding OCR.
6. Conversion still creates Simple Chord Sheet in 4/4 with evenly spaced chord
   changes. It does not reconstruct original meter/rhythm, repeat loops,
   ending brackets, staff notation or Free Ink. Both chart-style settings
   preserving saved chord values is not proof of reconstructing source rhythm.
7. Refresh the live library when the iPad is available, then run actual review,
   correction and save/reopen checks without modifying originals.

FIX-064 remains open. This candidate is not a general PDF-conversion completion
or a release-ready claim.

## Private evidence retention

Final guard packet: `FIX-064-suffix-guard`. Its exact archive coordinates and
manifest digest remain in the private release record.
All 200 retained files were verified without mismatch. It links the retained
replay packet below; it contains no new copy of private source PDFs.

Replay packet: `FIX-064-final-grid-replay`. Its exact archive coordinates and
manifest digest remain in the private release record.
All 205 retained files were read back and verified without mismatch. The packet
references the retained 420-file `FIX-064-baseline-grid-audit` packet, also
verified without mismatch. Its location and manifest digest are recorded privately. Reports
include private text and rendered pages; keep the packet local. No original
PDFs, serialized chart libraries, original ink archives, complete device backups
or credentials were copied into these packets or repository.

The previous 72-case parser-fix packet and first-pass report remain preserved.
