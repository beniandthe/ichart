# PDF import Build 237 — verified source handoff

Date: December 5, 2026. Sender: iChart Fix Docket.
Recipient: iChart — Apple Releases & Deployment.

## Source and integration boundary

- Checkout: local isolated PDF-import checkout; its exact location is retained
  in the private source receipt.
- Branch: `codex/pdf-import-device-test-20261204`.
- Exact tested application: `618da6bcd263d94baf942617db5d5f6dc83e93d2`.
- Original canonical base: `a352e26c21824c7b6caf833d8634b0123f22139e`.
- The acceptance/handoff commit is documentation only; determine its full ID
  from Git. It does not change the tested application or its Build 237 number.

The PDF implementation is already committed. This branch is not a replacement
for the shipped release source. Integration must preserve current main's
account-specific QA access change and all shipped viewport/accessibility fixes.
The reported public Build 230 source is
`9af794188fd12bc07fe32da09bdd17455790cc2f`; compare it with this candidate and
refresh main before integration. Do not reset or overwrite either side merely
to align branch names. The release owner selects and tests the integrated head,
then chooses the next version/build under the normal release process.

## Resulting behavior and guidance

PDF import handles additional positioned/embedded music text and staffless
bar grids, keeps caption/form metadata out of harmony where positively
identified, and supports valid minor-major correction aliases. Users can choose
Simple Chord Sheet or Rhythm Section Sheet before saving. Review engraves the
populated chart beside Original PDF, retains a narrow-window switch, marks
uncertain measures and leaves every measure editable. Invalid material stays
reviewable; saving still validates the complete draft.

Source-derived measure ownership and observed single/double/final barlines
survive conversion. Local notehead/stem guards prevent false dividers, and a
narrow stacked-meter guard protects real adjacent rules. Generic phase tests
cover hollow notes, ties and meter-adjacent rules. Stored optional boundary
metadata preserves existing chart defaults when absent.

On-screen review instructions, accessibility and How To describe style choice,
source comparison and correction consistently. The latest boundary follow-up
changes no controls or entry paths, so its existing guidance was reviewed and
remains accurate. Write & Render, its offline recognizer and parked API work
are outside this handoff.

## Verified evidence

Exact application head `618da6b`:

| Evidence | Result and scope |
| --- | --- |
| Native selected gate | 187 passed, zero failed/skipped; full held-source mapping in both styles |
| Separate native partial-source replay | 1 passed, zero failed/skipped; 50-measure topology and ten asserted chord cells |
| Mac selected gate | 110 passed, zero failed/skipped |
| Separate Mac controls | Earlier 22/36 and 24/30 sources plus the partial 50-measure source passed their own mapping checks |
| Saved-library compatibility | All 58 entries recorded; 32 drafts read, 19 accepted without review, 26 existing rejects, 13 review-blocked drafts; zero unexpected read/create regressions |
| Physical iPad review | User accepted corrected rows in both styles |
| Fresh saved-state readback | Two matching normal 2.0.1(237) copies contain distinct saved charts in both styles; each exactly 64 measures and 123 ordered chords with correct stored beats, placement, barlines, rows and source link |
| Original PDF preservation | All 58 file bytes and the manifest match the earlier preserved library |

The saved-state comparator was frozen before these reads and has 16 controlled
checks covering wrong symbols, order, beats, layout, empty cells, altered
references and substitution of old imports. Its native references are bound to
the preserved exact-head QA archive manifest. These checks verify the actual
saved device charts, not only reconstructed test models.

Private local evidence, excluded from Git:

- Exact-head QA archive: `pdf-boundaries-237-618da6b`.
- Both-style paired device readbacks and saved comparison:
  `pdf237-both-styles-saved-readback`.
- Both-style saved comparison report: `pdf237-both-styles-comparison`.

These nonidentifying receipt IDs resolve through the private release record,
which retains exact local archive locations and SHA256 digests. The original
handoff and source bundle remain recoverable there.

Earlier failed/unresolved attempts remain preserved and are not relabeled as
successful. No private PDFs, chart titles, chord progressions, raw ink, backups,
account details or credentials belong in the source handoff or public PR.

## Remaining release gates and limits

`PDFChordCorrectionInteractionTests/testMinorMajorCorrectionThroughReviewControlsSavesTwoExactChordsAndReopens`
remains explicitly excluded from the final selected native run because an
earlier hosted lookup failed before the interaction. The parser/model checks
pass, but that does not certify this UI method. Preserve its failure evidence
and resolve or explicitly assess it on the integrated candidate; do not describe
this branch as an all-tests-passed release candidate.

Unsupported image-only/scanned PDFs, unasserted parts of the partial oracle,
source rhythmic notation, inferred form/navigation and native reconstruction
of all printed endings/fermatas remain outside these acceptance claims.
Compatibility success is not equivalent to musical fidelity for all documents.

The release owner must acknowledge the exact delivery head, compare and
integrate with current main and shipped source, run the required final checks
on that combined head, and use the existing GitHub-to-Apple release process.
This handoff itself performs no public push, merge, Apple upload/submission,
backend deployment, plan-policy change or device installation. API recognition
remains parked and private evidence stays local.
