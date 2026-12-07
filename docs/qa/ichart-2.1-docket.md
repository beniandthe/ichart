# iChart 2.1 fix docket

Recorded December 6, 2026. Owner: Codex / iChart Fix Docket.

This is the ordered scope for the user's twelve new requests. Status is tracked per ticket below. Source inspection and a supplied screenshot
are evidence for planning, not a runtime fix or physical acceptance. Version **2.1** is the
release target. This documentation patch does not change `project.yml`, allocate
a build number, publish source, install an app or alter paid access.

Reference source: `07d59ef81dab1ffcd29a1e5dbb2ab8de3ee0d58e`.
Planning branch: `codex/v2-1-docket-20261206`.
The Build 239/240 source, artifacts and backups are preserved separately.
Build 240's physical default/slider acceptance remains pending; moving on to
new tickets is not recorded as an explicit pass of that matrix.

## Order and status

| Order | Ticket | Scope | Status |
| --- | --- | --- | --- |
| 1 | FIX-070 | Reliable measure movement and resizing | Accepted on physical iPad in both styles, Build 241 |
| 2 | FIX-071 | Chord-box-attached resize handles and consistent selection | Attached Build 243 controls accepted; closed December 7, 2026 |
| 3 | FIX-072 | Fit imported chords within their actual measures | Build 245 reported row-width edge case accepted; closed December 7, 2026 |
| 4 | FIX-073 | Delete unused pages safely | Implementation candidate under verification; parent-owned Build 246 gates pending |
| 5 | FIX-074 | Keyboard-only chord editing and search | Shared input policy inventory complete |
| 6 | FIX-075 | Show measure Quick Actions only for a real selection | Selection and layout audit complete |
| 7 | FIX-076 | Increase Basic creation capacity from three to five | Rule and copy locations identified |
| 8 | FIX-077 | Give chart settings a named, discoverable space | UI design and entry-path audit |
| 9 | FIX-078 | Make engraving choices distinguishable or simplify them | Existing effects confirmed; comparison needed |
| 10 | FIX-079 | Optional measure numbers | New saved display setting |
| 11 | FIX-080 | Convert handwritten headers to editable typed text | Offline recognition and OS compatibility investigation |
| 12 | FIX-081 | Optional handwriting neatness while writing | Feasibility prototype; Notes parity unproved |

FIX-070 and FIX-071 address editing correctness before appearance changes.
The smaller keyboard, selection and Basic-capacity changes may be prepared
independently without changing this acceptance order. FIX-077/078 should share
one settings design so they do not create another layer of nested controls.

## FIX-070 — Measure movement and resizing

**Problem.** Backward movement can create another measure. Some systems refuse
resizing without making the constraint understandable. Track the two symptoms
as separate subtasks and reproduce them independently.

**Current evidence.** A frozen regression on unchanged production reproduced a
backward noncolliding move adding a measure in both chart styles (18 assertion
failures in one executed test). `repairEnclosedPaperMeasures` filled the gap
left by an intentional move; decode called the same recovery again. The repair
now records intentional leading gaps in paper layout and preserves them through
move/resize proposals, split, deletion, Done and reopen. Explicit writing can
still author a measure in that space, and unmarked legacy gaps still recover.

A separate native baseline reproduced a lost initial resize grip and a
shared-edge preview exceeding the stored maximum (three executed tests failed).
Resize admission now captures the contacted grip and Pencil origin before pan
recognition, validates cancellation and applies symmetric neighbor limits. Final evidence for clean implementation HEAD
`2015fea364b135251f7a0951973b8005b3117e78`: 2,394 portable tests passed
(96 optional skips), 416 native tests passed (two opt-in private replays
skipped), and both actual-app row-layout UI tests passed at regular and narrow
widths. Build 241 was signed and installed after fresh stopped-app backups;
prelaunch and postlaunch readbacks preserved saved charts, source ink, PDFs,
setlists and projects. Independent preservation audit passed 66 checks.

**Physical acceptance.** On December 6 the user reported that moving and
resizing measures work in both chart styles and requested the next ticket.
FIX-070 is closed on that acceptance. This report does not separately establish
physical save/reopen, export, or every geometry combination in the full matrix.
Exact-case replay of the photographed chart is not claimed. See
[the verification record](fix-070-measure-integrity.md).

**Required result.** A move or resize changes existing geometry without
creating measures. Musical order changes only through the intended move. Real
limits have clear feedback and do not look like a broken gesture. Preserve
intentionally floating measures and automatic system fitting.

**Acceptance.** Reverse/noncolliding moves, repeated back-and-forth movement,
move after reorder/delete, both resize edges, shared boundaries, first/middle/
last systems and later pages; compact/custom spacing, zoom and narrow windows.
Assert final IDs/count, preview/commit agreement, chords, repeats/endings,
source ink, attached Free Ink, undo/cancel, save/reopen and export. Keep
concurrent-edit rejection and historical decode recovery covered.

**Start here.** `iChart/Models/ChartPaperMeasureEditing.swift`,
`iChart/Features/Editor/Components/LeadSheetCanvasHostView.swift`,
`iChartTests/PaperEnclosedMeasureTests.swift`, and
`iChartTests/Editor/PaperMeasureGestureTests.swift`.

## FIX-071 — Chord resize handles and selection

**Visible evidence.** In the user's supplied screenshot, an outlined chord in
the third system has handles reaching into the first and fifth systems. The
C7 in the context toolbar is a generic chord pictograph, not the selected
chord's value; the screenshot does not prove a selection-ID mismatch. The
original image and chart content remain private and are not committed.

**Current evidence.** Build 242 was installed and its saved musical content
was preserved, but the user rejected the physical handle placement. The grips
must sit directly on the left and right edges of the selected chord box.
The actual selected-chord label and geometry-change cancellation remain valid.

**Build 243 contract.** Exact box-edge/midpoint anchors, slim grips, generous
invisible outward targets and no connector wires or neighbor-avoidance
placement. The current cached resize preview must remain attached too.
Body-center movement, neighboring body selection, delete separation, chord
ownership and original ink remain protected. Guidance identifies the handles
on the chord box.

Nine frozen native regressions failed against unchanged Build 242 production,
with zero skips and unchanged source during execution. They cover both styles,
compact systems, later pages, zoom, crowded and tiny boxes and preview frames.
**Closure.** Build 243 at tested application source
`45c605571ee5122c218026005b64975636b2cfd6` passed the final native, portable,
regular/narrow app smoke, signing and physical-install preservation gates.
The user then accepted the attached-handle refinement: "yeah thats better."
FIX-071 is closed. This feedback does not separately certify every style,
later-page gesture or a fresh save/reopen; automated evidence and protected-data
readbacks remain distinct. See `docs/qa/fix-071-chord-handles.md` and the private
exact-source QA receipts.

## FIX-072 — Automatic chord fitting for PDF conversions

**Problem.** Imported measures can contain visibly colliding chord symbols.
The supplied screenshot also shows this crowding.

**Original evidence, before Build 244.** `PDFEditableChartDraft.makeChart`
created ordinary chord events. Layout and renderer deliberately retain natural glyph size or an
explicit manual compression; existing tests prohibit general neighbor-driven
resizing. Restoring old collision-box trimming alone will not work because
resolved glyph widths replace those boxes later.

**Required result.** Add an explicit import fitting policy that makes crowded
bars readable in both styles. Measure actual painted glyph bounds, including
alterations and slash basses. Keep imported automatic fit distinct from an
explicit later manual size choice. A correction must recompute the affected
bar's fit. Review, saved editor and PDF export must agree.

**Acceptance.** Dense short/long symbols, accidentals, extensions, slash basses,
multiple chords and neighbor boundaries; both styles/fonts/spacing settings.
Preserve symbols, order, beats, measure membership and source PDF. Explicit
manual width overrides win and survive reopening. Define a readable minimum:
if shrinking cannot resolve a bar safely, offer a clear review/layout outcome
instead of silently making text illegible or changing bar boundaries.

**Build 245 closure — December 7, 2026.** Build 244's fitting and verification
history remains retained. New conversions use available row width before
narrowing chords, with optional row intent independent of chord edits; legacy
nil intent and explicit manual geometry retain their behavior. Final tested
application source `ef30a6beef7238f584152a95aec62b1c499d3210` passed
582 native and 308 portable checks, with strict signed-artifact verification.
The successful 245-r2 attempt passed all six preservation/install/normal-launch
phases, retaining 22 charts, 564 ink archives, 42 PDFs, four setlists and one
project. An independent current frozen-copy quality scan passed 21 checks.
The user accepted the reported two-measure imported-row edge case and asked to
continue. FIX-072 is closed. This does not separately certify a blanket
physical style/font/spacing matrix or a fresh physical save/reopen; automated
coverage and saved-data readbacks remain distinct. Initial failures and all
prior evidence remain retained. See `docs/qa/fix-072-import-row-width-245.md`.

**Start here.** `iChart/Services/PDFEditableChartDraft.swift`,
`PDFChartReviewPreview.swift`, `LeadSheetPageLayout.swift`,
`LeadSheetNotationRenderer.swift`, `LeadSheetPageLayoutTests.swift`,
`LeadSheetNotationRendererTests.swift` and the PDF import suites.

## FIX-073 — Delete unused pages

**Implementation in progress — December 7, 2026.** The page/content ownership
audit followed the user's FIX-072 acceptance. The candidate model policy is
implemented and the native page review/UI V4 with an explicit canvas barrier
is integrated in source. Native V1 found an unsafe invalid-source-geometry case;
V2 guards are applied and combined verification is pending. This is not a final
test pass, installation or acceptance.

**Current evidence and safety.** Pages are actual layout output, not stored
page entities or a hidden count. The candidate removes only one proven-unused
last page, retains the first usable page and at least one measure, and requires
the remaining pages and content to keep their geometry. Only a complete
trailing source-measure suffix can be trimmed; retained systems are not
normalized or rebuilt. An apparently blank page is not proof that it is unused.
Saved music, attached/floating objects, raw ink, chord draft ink and recoverable
source ink must remain protected. Unknown, malformed or unlocatable content
makes page deletion unavailable with a reason; clearing ink is not a workaround.

**Review, stale state and Undo.** Review must display the actual laid-out pages
and each page's eligibility. Removal rechecks the exact chart snapshot and
candidate before changing anything. Undo restores the exact prior content only
while the chart still matches the removal result; neither stale action may
overwrite intervening edits. The integrated native entry path flushes/preflights live ink and reattests it
before removal/Undo. Runtime verification is pending. These checks belong only
to the requested deletion action and must not halt ordinary writing, rendering
or saving. Finish/render a pending chord preview, then return to page review;
no ink is automatically cleared.

**Verification recorded so far.** The native baseline completed 475 tests:
473 passed, two existing PDF tests failed and zero were skipped. The failures
were `PDFChartExporterTests/testDenseSystemSpacingPDFUsesSamePaginationAndRowsAsEditorLayout()`
and `PDFChartExporterTests/testThirtyTwoMeasureRhythmExportUsesMultipleFixedPages()`.
The portable baseline passed 383 tests, and a separate focused run passed six
new portable checks; both recorded zero failures and unchanged source. These
are baseline/focused results, not a final Build 246 gate. Native V1 completed
ten methods: nine passed, one failed, zero skipped; source stayed unchanged.
`UnusedChartPageRemovalNativeTests/testCorruptOrUnprojectableNativeArchivesAndStaleInkReviewsFailClosed()`
exposed admission of invalid 0×0 source geometry in a method covering both
styles. V2 source/anchor guards, stroke identity and canvas-bounds checks are
applied; a combined passing rerun is still pending.

**Acceptance still required.** Add pages two/three, review and remove only
unused trailing pages, and exercise cancel/no-op, both styles, explicit page
breaks, paper-writing rows, page-indexed and pending ink, floating marks, hidden
Restore Ink source, earlier-page geometry, stale review, Undo and save/reopen/
export. Preview must show actual pages rather than hide paper or adjust a count.
The parent owns final native/UI, exact signed Build 246, fresh backup/install
preservation and physical acceptance gates. Interior-page removal and its
content remapping are deferred; automatic overflow collapse is not certified
by this implementation record.

**Evidence.** See `docs/qa/fix-073-delete-unused-pages.md`,
`UnusedChartPageRemovalPolicy`, `UnusedChartPageRemovalPolicyTests` and
`UnusedChartPageRemovalNativeTests`. The integrated native entry point, guidance, actual-page preview and lifecycle
barrier must be exercised on the finished candidate.

## FIX-074 — Keyboard-only chord editing and search

Add a per-field input policy to the shared typed input component. Chord edit,
Write & Render correction/review and PDF chord correction use keyboard input
only. Apply the same policy to Charts/Projects/PDFs, Forums/community, Help,
Setlists and Add-PDF-to-setlist search. Remove the Scribble toggle and native
Scribble interaction from those fields. Preserve Scribble on other text surfaces
such as Header and text cues unless separately changed.

**Acceptance.** Immediate keyboard focus without a dot or opening jump;
hardware keyboard, paste, selection, Return/Search, Next/Done and clear-query
behavior; draft retention through results/focus changes. Check narrow/large text
after removing the mode control. Update correction instructions, accessibility
and How To in the same patch.

**Start here.** `IChartTypedTextInput.swift`, `ChordInkSheetViews.swift`,
`PDFEditableChartReviewView.swift`, `LibraryView.swift`, `SetlistsView.swift`,
`AddPDFToSetlistSheet.swift` and `TypedTextInputTests.swift`.

## FIX-075 — Contextual measure Quick Actions

Hide the measure-layout actions until a real, valid measure is selected, rather
than displaying disabled buttons. Keep unrelated sidebar tools and repeat
completion/cancel reachable. In Measures mode, an authoring target can fall
back to an open/last measure without an explicit selection; that fallback must
not make the hidden actions appear.

**Acceptance.** Select/deselect, select another object, delete the selected
measure, switch tools/styles and reopen; both widths and larger text. Showing
or hiding the controls must not shift the paper, staff positions or active ink.
Keep genuinely unavailable actions understandable after a measure is selected.

**Start here.** `EditorView.measureLayoutTargetID`,
`MeasureLayoutActionGuidance.swift`, `ChartEditing.resolvedAuthoringMeasureID`,
`ToolMeasureSelectionUITests.swift`, Layout helper and How To.

## FIX-076 — Five Basic charts

Change the shared Basic creation capacity from three to five, including new
charts and duplication. Update all live account/library/upgrade/help copy and
boundary expectations; distinguish historical deployment notes from current
policy. Existing over-capacity libraries remain fully editable and exportable
after downgrade. Pro unlimited creation and all other feature gates stay as
they are; no cloud-recognition access decision is part of this ticket.

**Acceptance.** Basic can create the fourth and fifth chart, but a sixth new
chart/duplicate is declined with correct capacity text. Test deletion freeing
a slot, downgrade with more than five saved charts, relaunch, account/policy
states and paid/expired Pro. No saved chart, PDF, project or setlist is deleted.

**Start here.** `AppEntitlements.recommendedBasicChartLimit`,
`IChartSubscriptionEntitlement.swift`, `IChartBetaProControls.swift`,
`LibraryView.swift`, `LibraryOperationalHelp.swift`, upgrade/account surfaces and
entitlement/store creation tests. Audit actual admission callers rather than
changing marketing text alone.

## FIX-077 — A designated Chart Settings space

Replace the chart-title menu's deeply nested settings flow with a clearly named
Chart Settings surface. Give Header, Key/Transposition, Appearance and Pages
directly understandable entries and controls; do not merely wrap the same
nested menu in another button. Preserve a distinct title/header-edit action.
Choose the regular/narrow presentation together with FIX-078.

**Acceptance.** Inventory every existing command, selected value, feature gate,
draft and cancellation route before moving it. Keep full-row tapping and visual
feedback, all commands reachable at narrow widths/large text, stable Pencil
focus, and concise matching helpers/How To. Compare first-use task paths and
tap counts; removal or relocation must not strand a function.

## FIX-078 — Engraving clarity

Engraving is not currently a no-op. Compact/Balanced/Wide/Bold affect layout
metrics, notation glyph scale and/or stroke weight; System Spacing is a separate
vertical control. Compare the actual output in both chart styles and export
before deciding which choices to retain. Prefer plainly named, visibly distinct
controls with a useful preview; combine or remove redundant UI choices only
where equivalence is demonstrated.

**Acceptance.** Establish before/after examples and the effect of each retained
choice. Preserve old stored preset values and historical ink reconstruction
even if a choice leaves the interface. Changing styles/settings must keep ink
on its staff and preserve manual geometry. Update settings copy and How To.

**Start here.** `ChartAppearance.EngravingPreset`, `ChartLayoutProfile.swift`,
`LeadSheetPageLayout.swift`, `LeadSheetFreeInkStaffGeometryPolicy.swift`,
`EditorView` settings and engraving/ink export regression suites.

## FIX-079 — Measure Numbers

Add a per-chart Measure Numbers display toggle in Chart Settings, initially off
for existing charts. Number actual measures in logical chart order. Exclude
uncommitted writing placeholders and virtual continuation targets; layout alone
must not create numbers or alter the musical sequence.

**Acceptance.** Insert/delete/move/merge/repeat and pagination, both styles,
save/reopen, editor/PDF parity and readable placement around endings, cues,
form marks and key signatures. Treat numbering as a display layer: toggling it
must not move staff systems or ink. Use the existing measure index and shared
painting path, with backward-compatible decoding.

## FIX-080 — Handwritten Header to Text

Provide an explicit Convert to Text action while using a handwritten header.
Recognize a frozen header snapshot locally, then offer editable title/credit/
style assignments. Apply switches to Typed; Cancel/no-read leaves mode and
content unchanged. Retain original header ink and prior typed values, with an
explicit undo/restore contract. Do not overwrite typed fields from an
unreviewed positional guess or reuse the chord-domain reader as general OCR.

**Feasibility boundary.** Apple's public `PKStrokeRecognizer` is available on
iPadOS 27 and later; the installed SDK includes it, while iChart's deployment
target is 17. This supports an availability-gated prototype, not an all-device
commitment. Evaluate an on-device fallback separately for older supported OSes.
Apple documents asynchronous, on-device recognition in
[Recognizing handwriting and converting it to text](https://developer.apple.com/documentation/pencilkit/recognizing-handwriting-and-converting-to-text)
and [Read between the strokes with PencilKit](https://developer.apple.com/videos/play/wwdc2026/203/).

**Acceptance.** No-read, uncertain field assignment and stale results after new
writing/erase/undo/chart switch; Cancel/Apply, source preservation, persistence,
rotation/reflow/export and physical accuracy/latency in both chart styles.
Check actual OS/device support before advertising the command.

## FIX-081 — Optional ink neatness

Investigate optional cleanup that makes handwriting more readable as the user
writes. Distinguish conservative path smoothing from recognizing and redrawing
letters in the user's handwriting. Source inspection found no general
refinement engine, and the reviewed public Apple documentation did not identify
a Notes Smart Script refinement API. Transcription is not ink refinement.

Prototype a reversible, opt-in derivative after pen-up, off the input path.
Agree the supported surfaces before shipping; Free Ink/header text are a
bounded starting point. Keep exact original strokes/coordinate space and
recognition input intact. Avoid changing dots, accidentals, loops, sharp corners,
barlines, musical marks or active Pencil strokes. No cloud recognition or
parked API work is reopened by this request.

**Acceptance.** Measurable readability improvement on consented examples and
normal-paced physical writing; undo/restore, erasing, selection, source archives,
attachment, save/reopen, export and no new writing/render stalls. Do not claim
Notes-equivalent letter correction from a smoothing prototype. If the prototype
does not improve readability safely, return that evidence before expanding it.

## Shared completion gates

- Implement each behavior with its helper, accessibility hints, recovery copy
  and How To update in the same patch. Add settings to the new location once
  FIX-077 lands; do not teach retired entry paths.
- Cover Simple Chord Sheet and Rhythm Section Sheet, compact default and saved
  custom spacing, regular/narrow presentation and relevant larger text.
- Separate source review, executed tests, Simulator UI, signed artifact,
  physical Pencil acceptance and saved-data readback. No status in this document
  upgrades source inspection to a runtime pass.
- Keep writing/rendering uninterrupted, staff spacing under explicit user
  control, and original handwriting recoverable. Preserve manual size choices
  outside the explicit imported-auto-fit policy.
- Route the eventual accepted **2.1** candidate through the release owner.
  Existing Apple review, paid policy, Study and parked API ownership stay intact.

Current docket: FIX-070 and the Build 243 attached controls for FIX-071 are
accepted. Build 244 imported-chord fitting and its evidence remain retained.
FIX-072 is closed after Build 245 verification and acceptance of the reported
row-width edge case. FIX-073 has an implementation candidate under verification;
its parent-owned Build 246 gates remain pending. Other docket entries retain
their recorded status. See `docs/qa/fix-072-import-chord-fitting.md`,
`docs/qa/fix-072-import-row-width-245.md` and
`docs/qa/fix-073-delete-unused-pages.md`.
