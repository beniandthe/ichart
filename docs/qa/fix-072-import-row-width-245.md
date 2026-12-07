# FIX-072 Build 245 imported-row width follow-up

Target: iChart 2.1, local Build 245. Base:
`6a63728dafec80c02d4af13d26ecb9822a56f242`.
Status: implementation and 18 focused native checks passed; final regression checks, signed build, device preservation and user retest pending.

## Build 244 context

Build 244 introduced import-only horizontal chord fitting. This follow-up
addresses unused width in short rows before per-chord fitting runs. The Build
244 source, artifacts and verification records remain retained; this record
does not revise their historical results. See
[the Build 244 record](fix-072-import-chord-fitting.md).

## Implemented contract

- A new PDF conversion uses the available row width before narrowing chords.
  A two-measure continuation row is the primary synthetic regression case.
- Store the row decision in optional `ChartSystem.usesImportedFullRowWidth`.
  New Build 245 conversions opt in with `true`; absent intent on older charts,
  including Build 244 conversions, retains their existing layout policy.
- Explicit manual measure widths and paper positioning take precedence. The
  automatic rule must not replace intentionally authored measure geometry.
- Row intent is independent of individual chord fitting markers. Correcting,
  moving or resizing a chord, inserting an unmarked chord, or clearing chord
  content must not silently remove that intent. Its interpretation must not
  depend on the continued presence of a source-PDF link.
- Within an opted-in measure containing only unmodified imported chords, first
  place full-size painted glyphs at the closest feasible positions to their
  original beat starts. Keep the fixed paint allowance and inter-chord gap. If
  natural sizes cannot be proved clear, retain the existing narrowing fallback.
  This changes only derived visual positions, never chord timing or saved fields.
- Manual chord-glyph width choices remain independent overrides. Reset Width
  resumes automatic chord fitting at the chosen position. Chord height, the
  existing fitting bounds and the 4/4 evenly spaced conversion timing remain
  unchanged.
- Preserve chord symbols, order, beats, durations, measure membership, original
  source archives and the saved source PDF. Review, editor and PDF export must
  use the same eligible row geometry and painted-glyph fitting policy.
- Add no button, blocking review/save gate or pause in Write & Render. Existing
  spacing warnings remain nonblocking for valid chord text.

## Initial RED evidence and limitations

The initial native RED run executed three methods: one passed and two failed.
Source was unchanged during that run. The failures include the true unused-row
width and natural-painted-glyph regression, plus a transient generated-layout
UUID comparison in the fixture. The bounded identity correction subsequently passed. Corrected unchanged-production
RED executed nine methods: three passed and six failed on row intent, geometry and
stability expectations. A later unequal-width RED on the row-expansion candidate
executed two methods: the diagnostic passed and the natural-size test failed in
both styles, despite independently measured padded space. This motivated the
visual placement pass. All failed receipts remain retained. The identity assertion is not evidence that the width behavior
passed, and the initial result does not establish a Build 245 pass.

Synthetic coverage should include two-measure first and continuation rows,
both chart styles, multiple source rows, natural glyph bounds measured without
clipping, chord corrections and glyph resizing, unmarked insertion and clearing,
explicit manual measure geometry, legacy nil intent and repository reopening.
Keep source music and archive comparisons separate from transient layout IDs.

## Pending verification

| Gate | Current state |
| --- | --- |
| Initial native RED | 3 methods: 1 passed, 2 failed; fixture limitation recorded above |
| Corrected frozen baseline | 9 executed: 3 passed, 6 expected failures; source unchanged |
| Codec, row intent and manual/legacy protection | Passed in the 18-test focused gate |
| Native row geometry and painted-glyph fitting | Passed in the 18-test focused gate, both styles |
| Review/editor/export and guidance checks | Pending |
| Exact-source signed Build 245 | Pending |
| Fresh device backup, install and pre/postlaunch preservation | Pending |
| User physical retest | Pending |

The root owner will replace pending rows with exact source identities, executed
counts and evidence after the corresponding gates finish. No Build 245 runtime,
installation or physical acceptance is certified by this staged record. A future
iPad restart requires fresh saved-work assurance and fresh stopped-app backups;
previous-build consent and case-specific metadata exceptions are not reused.
API recognition, backend, billing and release work remain outside this follow-up.

## Focused candidate evidence

The combined candidate executed 18 native methods with 18 passes, zero failures
and zero skips; source remained unchanged during the gate. This includes six
independent native sparse/unequal-row methods, four portable-compatible intent
and structural-edit methods, seven mathematical placement-policy methods, and
one explicitly enabled local PDF diagnostic. Natural-size feasibility uses
unclipped independent alpha measurements; diagnostic JSON separately identifies
its production-renderer paint bounds and does not claim an independent oracle.

The exact selected local source retains its bytes and aggregate musical counts
in both styles; its two-measure continuation rows span the available width and
retain natural chord width. Both rendered second pages were inspected locally.
These are Simulator and source-PDF observations, not physical iPad acceptance.
A compiler-only failed attempt executed zero tests; its receipt is retained.
The correction replaced one chained filter with explicitly typed loops while
preserving all authored-position/size predicates.

The natural placement pass is intentionally conservative around authored chords
that intrude across a barline. A proposed natural placement may be rejected even
if another placement could clear that obstacle. The existing fitter and spacing
warning remain the recovery; this patch does not solve a global obstacle-aware
placement problem or move an authored chord.

## Broader candidate and gesture-fixture correction

The first broad native candidate executed 582 methods: 580 passed and two
interaction methods stopped at their shared fixture premise. The two-label
Rhythm fixture now correctly fits naturally, so it could not supply the
genuinely compressed glyph required for the drag/resize/reset checks. The
fixture alone now uses four of the same long Rhythm labels; Simple retains
two. The viewport search, positive feasible post-move budget, scale floor,
exact preview/commit, saved left position, reset, musical data, source ink and
reopen assertions are unchanged. Both corrected interaction methods executed
and passed before the final full gate. Product code did not change.

The first portable candidate executed 308 methods with zero failures. The
first signed candidate built successfully from clean `e07e2317a2c587dad1084380800f365d21b357bd`. Final exact-revision native, portable and
signed receipts are separate from these preliminary candidate results and
remain pending in this source record. Device preservation and user acceptance
remain pending.
