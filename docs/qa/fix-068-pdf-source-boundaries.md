# FIX-068 — Preserve printed PDF measures and barline kinds

## Accepted December 5, 2026

The user accepted the corrected rows in both chart styles. Fresh read-only
normal Build 237 device copies subsequently confirmed separate saved Simple
and Rhythm charts against the complete private source mapping: all 64 measures,
123 ordered canonical chord symbols, stored beats and placement attributes,
row boundaries and barline kinds match exactly. The original source link and
PDF bytes remain intact. No app restart or device write was used for this check.

Exact tested application: `618da6bcd263d94baf942617db5d5f6dc83e93d2`.
The native 187-test gate, separate one-test partial-source replay and Mac
110-test gate passed with no failures or skips. The 58-PDF compatibility replay
reported no unexpected regressions. Its counts are compatibility results, not
full musical fidelity for every PDF. The separate partial oracle asserts ten
chord cells in a 50-measure source; forty cells and source timing are unasserted.

FIX-068 is closed for these verified regressions and ready for release-owner
integration. One excluded hosted chord-correction interaction method remains
an explicit release-verification gap, independent of the accepted boundaries.
See [the handoff](pdf-import-build237-release-handoff.md). The investigation
notes below retain the failed candidates and earlier pending states as history.


Staff note stems could cross almost the full staff and still evade the old
whole-height glyph-body threshold. These became false measure dividers. A
separate layout default always drew an opening double, while conversion used
Chart.blank's final double and discarded printed boundary styles. These are
separate defects; reducing the cell count alone cannot prove a correct chart.

The detector checks localized notehead/flag contact without counting another
nearby vertical bar as glyph material. Physical bar strokes remain grouped as
one boundary with an observed single, double or thin/heavy final kind. Grid
rules retain their existing admission and geometry; typed iReal boundary
metadata remains independent of harmony and captions.

A positive stacked courtesy meter after a paired closing rule identifies a
short staff extension rather than an extra empty measure. Real empty cells,
ordinary staff tails and explicit closing boundaries remain separate cases.

Inflated music-font selection boxes also joined independent chord changes.
The reader separates an overjoined run only at an observed root gap and only
when every resulting piece is a complete chord. Tight slash labels and valid
qualities stay intact; a clearly spaced bass-only change stays a separate
change in the same source measure. Unknown material remains reviewable.
Compact, genuinely stroked rectangular rehearsal letters are excluded from
harmony; bare letters, open shapes and boxed multi-character chord symbols remain.

Import carries per-location source boundary metadata. Row openings can set a
neutral optional native leading override; shared interior boundaries use the
preceding measure's existing trailing style. Validation rejects impossible
locations, empty metadata and conflicting reports. Missing optional metadata
preserves historical chart behavior. Preview, chart canvas and PDF export use
the shared native layout; paper-layout adoption and splitting retain the
correct owning edge. No recognition or Write & Render path changes.

Independent private source expectations are kept outside Git, as are source
PDFs, renders, corpus reports and device backups. Verification must compare
printed row topology, exact chord AST/cell membership, each source boundary,
both styles and reopen. Reader success and chord validation alone do not prove
fidelity. Existing unsupported scans, source rhythmic notation, inferred form
and printed fermatas are outside this correction.

Status: candidate implementation; runtime and physical acceptance pending.

## December 5 follow-up: hollow notes on iOS

The unchanged production detector returns two extra empty cells on iOS for the
held two-page source, while macOS returns the correct topology. The private
real-document fixture had been macOS-only; native synthetic tests did not
certify that document on iOS. The shared opt-in fixture now runs on both
platforms, pins private input/oracle hashes when required, records the actual
pre-preview topology and verifies both style conversions and repository reopen.
Diagnostic rendering follows the production read so it cannot prewarm that path.

The candidate adds bounded vertical-continuity checks and weighted, connected
hollow-head contact within a staff-relative window. Wider bilateral context
protects sloping ties through genuine bars. A generic 256-case phase matrix
covers hollow heads, approaching ties, real crossed rules and detached heads.
No score-specific font or coordinate rule is embedded in production.

The import entry point, review actions and visible guidance remain accurate and
unchanged: inspect the populated chart against Original PDF before saving.
Status: Build 237 candidate; final native, Mac and physical retest pending.


The full saved-library replay rejected the first 237 candidate: its new gray
contact check also treated adjacent meter numerals as note material and removed
real rules. That signed candidate and all failed evidence are preserved privately
and must not be installed. Independent page/vector inspection additionally found
an older omitted opening divider; the printed topology, rather than the previous
reader count, defines the new partial oracle.

A narrow follow-up recognizes positively selectable stacked numeral pairs. Only
individual numeral regions wholly beside a candidate are excluded from its local
body-contact scan. Candidates running through a numeral keep the body checks.
Continuity, width, endpoint and boundary-merging rules stay intact. A portable
128-case phase matrix covers real meter-adjacent bars, nearby hollow stems and
single/misaligned-digit controls.

The separate opt-in boundary replay pins private PDF, oracle and manifest hashes,
checks full printed row topology and only explicitly enumerated chord cells, then
checks both chart styles and repository reopen. Its report identifies all other
cells and source timing as unasserted. It does not replace the complete main
source oracle. All new fixtures contain generic code only; private music remains
outside Git. Final exact-head native/Mac/corpus and physical gates remain pending.
