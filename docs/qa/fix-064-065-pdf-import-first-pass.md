# FIX-064 / FIX-065 — PDF conversion and valid chord corrections

Date: December 3, 2026. Owner: iChart Fix Docket.

## Scope and source

The user reported an unconvertible, somewhat untidy iReal Pro PDF and a valid
`Bm(maj7)` correction rejected beside `Bbmaj7`. The failed PDF's filename/file
has been requested but is not yet identified. No actual-file acceptance is
claimed from the synthetic fixtures below.

Work is isolated on `codex/pdf-import-robustness-20261203`, based on canonical
main `a352e26c21824c7b6caf833d8634b0123f22139e`, in
the private isolated task checkout recorded in the release packet. Fixture commit:
`6c2f03a50326c307b35c893297f8868cf8a441ad`. Tested implementation:
`13ade7df188ae6a2a0cd2ea222e0c5591ea6fb51`. A subsequent documentation-only
commit records these results; it does not change the tested application.

The released app, backend, billing and device library were not changed. API
recognition remains parked. No public push, PR, release or iPad installation
was performed.

## Implemented behavior

- Shared chord parsing accepts conventional named major modifiers after an
  explicit minor quality: `Bm(maj7)`, `Bm(Maj7)`, `Bm(MAJ7)`, `Bm(major7)`,
  `Bm(M7)`, `BmMaj7`, `BmM7` and `B-(maj7)`, with existing extension validation
  and slash-bass handling. The result uses the existing minor-major quality;
  no saved-model migration is required. Strict canonical AST grammar is
  unchanged, as are unsupported/malformed-input rejection controls.
- PDF review's invalid-measure message identifies the first unrecognized chord
  by ordinal and asks about spelling, quality, extension or parentheses. It no
  longer assumes every parse error is missing spaces. How To documents the
  minor-major correction and adjacent two-chord example.
- The positioned PDF reader separates nearby valid rooted chord labels when
  a known divider lies wholly in their physical gap. It preserves labels or
  slash chords overhanging a divider rather than splitting indiscriminately.
- Conservative association retains smaller raised chord suffixes when there is
  one valid nearby root and the combined chord parses. The original root's
  frame determines measure ownership; a suffix cannot move the chord across
  a divider. Ambiguous raised glyphs already readable as independent roots
  are not guessed into another chord.
- iReal branding is recognized across the document, including branding found
  only on a later page. Each page still needs valid positioned measure
  descriptions; arbitrary unbranded `Bar N` prose is not accepted as a chart.

No Write & Render scheduling, gating, prompt or ink-consumption path changed.

## Executed verification

All runs used a dedicated iOS 26.5 iPad Pro Simulator
`59D7DAE3-9134-44DF-AA1E-89E4690C8703`, Debug, explicit Xcode project and
isolated Derived Data/package caches outside iCloud. The runner captures exact
HEAD, clean status and tracked diff before and after each run, command, PID,
timestamps, log hash and xcresult summary. All run sources remained unchanged.

| Run | Exact application source | Passed | Failed | Skipped | Outcome |
| --- | --- | ---: | ---: | ---: | --- |
| Red regression gate | `6c2f03a` | 65 | 6 | 0 | Reproduced parser, correction and three importer defects |
| Green parser/import gate | `13ade7d` | 72 | 0 | 0 | Passed all selected cases |
| Initial UI follow-up | `13ade7d` | 0 | runner error | 0 | Simulator launch denied Busy; no UI methods executed |
| UI retry | `13ade7d` | 0 | 11 | 0 | Expected hosted UI nodes were not found; not passed |

The green gate executes `ChordSymbolParserTests`, `PDFEditableChartDraftTests`,
`PDFStaffImportTests` and `PDFEditableChartWorkflowTests`. Coverage includes:

- Exact `Bbmaj7 Bm(maj7)` and slash-bass variants remain two chord events,
  with their intended qualities, beats, raw inputs and source identity.
- Codable save/reopen preserves those events with both Simple Chord Sheet and
  Rhythm Section Sheet settings. This is model persistence evidence, not a
  physical Pencil or Scribble interaction check.
- Named aliases, triangle aliases, uppercase/lowercase quality distinctions,
  added tones, malformed/nested/missing parentheses and unsupported suffixes.
- Drawn-divider ownership, raised suffix retention, multipage branding,
  existing overprint controls, multipage staff/text-grid controls, original
  PDF byte/source-link preservation and unsupported-layout rejection.

### UI follow-up remains unresolved

The retry actually executed all nine existing `HelpReferenceNavigationTests`
and both `PDFConversionAccessUITests`, with eleven failing methods. The first
Help capture visibly shows the typed search and correct **No matching help**
state, while its hosted accessibility lookup omits that visible static text.
Other missing nodes include Help sections, PDF Share and a PDF review measure
selector. PDF review diagnostics find Cancel and enabled Save, but do not
prove the correction interaction completed.

This source diff does not change the UI harness, Help implementation, PDF
review controls, app launch or project configuration; LibraryView's sole
change is a How To data bullet. The captures suggest a hosted-window/lookup
materialization issue, but no matched baseline/configuration run establishes
its cause. Do not attribute it to Debug, weaken assertions or redesign
production UI on that inference. The UI checks remain failed and independent
of the passed core gate.

## Retained evidence

Private local evidence is retained outside iCloud in the
`FIX-064-065-first-pass` verification packet. Exact archive coordinates and
manifest digests are retained in the private release record.
All 4,566 manifest entries were read back and verified without mismatch
(162,750,685 bytes). The packet retains red/green/UI xcresults and logs,
execution receipts, runner, patch artifacts and UI diagnosis captures. It
contains no user PDF, charts, raw ink, account credentials or backups.

Green execution receipt: `green/EXECUTION.json`.
The green log digest is retained with that execution receipt in the private
release record.
UI retry receipt: `ui-r2/EXECUTION.json`.
The dedicated Simulator was shut down after the runs; its data is retained.

## Remaining work and acceptance boundary

1. Identify and replay the user's failed iReal PDF. Record whether it has
   selectable text, music-font mappings, valid measure positions or raster
   content before choosing the next importer change. Compare all visible
   measures/chords with conversion and save/reopen, preserving the source PDF.
2. Resolve the narrowly scoped hosted UI lookup problem or obtain an equally
   explicit interaction check. Verify the exact two-chord correction through
   Keyboard and Scribble, stable focus, preview and saving. No physical iPad
   acceptance or installation is claimed by this pass.
3. Expand formats from real fixtures rather than treating broad recognition as
   complete. Scanned/image-only OCR, arbitrary staffless drawn grids,
   rotated/multicolumn music and very short final staff fragments are not
   established. The text-grid route's heading/footer restrictions remain.
4. Conversion currently creates a Simple Chord Sheet in 4/4 with changes
   evenly spaced inside each measure. It does not reconstruct original
   meter/rhythm or repeat/ending semantics. Viewing preserved chords in the
   Rhythm style does not certify reconstruction of the PDF's rhythm.

FIX-064 remains open. FIX-065 has a passing local grammar/persistence repair;
its UI and physical acceptance remain open. Neither is closed as a general
PDF-conversion acceptance.
