# FIX-082 — Visible disabled Quick Actions

Recorded December 8, 2026; source implementation updated December 9.
Owner: Codex / iChart Fix Docket. Release target: **2.1**.
Status: **Accepted by the user in both chart styles on private Build 250 — December 9**.

## User decision and scope

Keep all Quick Actions buttons visible in predictable positions. Actions that
need a selection remain gray and inactive until the user selects a valid
measure or object for that action. A valid selection enables only the actions
whose mode and structural requirements are satisfied.

The goal is discoverability and a stable interface. The user reconsidered
FIX-075's hiding behavior after trying private Build 249. This ticket supersedes
that visibility direction, while retaining the corrected selection and
eligibility logic. The December 9 implementation was installed in private
Build 250 and accepted in both styles; historical Build 249 did not contain it. No new Add
menu or wholesale replacement of the common palette by the last selected
object is requested.

## Interaction contract

- Preserve the common Quick Actions palette and its ordering. Keep selected
  chord, text, marker or articulation editing controls separate from it.
- All five measure-layout actions stay visible and gray without a real eligible
  measure selected in **Select** or **Measures**. An insertion fallback or
  selected chord, text or other object is not an explicit measure selection.
- Once a measure is selected, activate only valid actions. A first-row measure
  still cannot join a row above it; protected boundaries and incompatible
  content still prevent an unsafe merge. Gray state needs an understandable
  prerequisite or reason, including an accessibility explanation.
- Immediate **Start Repeat** and **End Repeat** require an explicit eligible
  measure in Select, Measures or Repeats. They never use the authoring fallback
  or a selected object's measure. Conflicting pending work keeps them disabled.
- **Add Text**, **Form Markers**, **Time Signature** and applicable **Rhythm**
  shortcuts remain reachable without preselection because they enter placement
  tools. Adding or applying still needs a valid target. Form, meter and rhythm
  tools do not silently select an initial fallback measure on entry.
- Preserve a reachable route to placing the first item in a blank chart.
  Where a tool needs a measure, guide the user to select the eligible target;
  creation tools that already enter a placement mode must not acquire an
  impossible selection prerequisite.
- During repeat, ending or deletion-range selection, retain the appropriate
  completion and cancellation controls. Conflicting starts stay disabled and
  pending work survives endpoint changes. Cancel must not require a musical
  target just to leave the workflow.
- Preserve tool-specific availability while writing. Showing disabled shortcuts
  must not add prompts, pauses or extra steps to Automatic Write & Render or
  Manual Render with Preview.

## December 9 source implementation

The existing palette is retained. Its five layout actions are Start New Row,
Join Row Above, Move to Row Below, Even System Measures (Fill Row for an
eligible lone Simple measure), and Merge with Next Measure. Their visible
disabled state does not bypass first-row, page/key boundary, content, stale
target or pending-range protections. Cancel and valid repeat/ending completion
remain reachable while endpoints change.

The mode helper, state-specific prompts, disabled-state/accessibility wording
and How To were updated with the routing changes. No replacement Add palette
or chart/ink geometry change is part of this implementation.

Scoped local checks and the private Build 250 backup/install/preservation chain
passed, and the user subsequently accepted Quick Actions in both chart styles.
The later Rhythm measure-number positioning report belongs to FIX-083; it does
not reopen this accepted visibility/selection behavior. See the
[December 9 verification record](fix-082-083-verification-20261209.md) for exact
source, executed gates, saved-data proof and remaining limits.

## Implementation paths

The implementation retains the explicit target and availability policies. The
affected paths include:

- `EditorView.measureLayoutActions`, `measureLayoutTargetID`,
  `measureLayoutUnavailableReason`, `sidebarToolActions` and selected-object
  action trays.
- `MeasureLayoutActionsView` in `MeasureLayoutActionGuidance.swift`: visible
  disabled actions replace hidden noninteractive label placeholders, preserving
  target validation and action-specific eligibility.
- `MeasureLayoutSelectionPolicy` and `MeasureLayoutActionGuidance`. Retain real
  selection checks, supported modes, structural protections and stale-target
  rejection. Add Bar's separate authoring fallback is not a selection signal.
- The mode helper and state-specific guidance in `EditorCanvasMode.swift` and
  `EditorView.swift`, plus accessibility hints, the guided tour and How To.

Keep sidebar width, button positions and the paper viewport stable. Use the
existing geometry cache; an availability change must not mutate the chart,
recreate the ink canvas, trigger recognition or rebuild document geometry
unnecessarily. Visibility is not itself a performance optimization. Actual
responsiveness must be checked before making a speed claim.

## Acceptance and verification notes

1. In both chart styles, inspect no selection, real measure selection,
   deselection, selection of another object, a deleted or stale target, tool
   switching and reopen. Buttons remain visible and only appropriate actions
   become enabled. Hidden buttons or invisible touch targets are not a pass.
2. Check first/interior/last systems and later pages, compact/default and saved
   custom spacing. Unavailable row moves and merges retain their safeguards
   and expose a useful explanation.
3. Exercise ordinary creation paths for text, form marks, time signatures and
   applicable Rhythm tools, including the first item on a blank chart. No
   function is stranded behind a selection that cannot yet be made.
4. Complete and cancel repeats, endings and deletion ranges while changing
   endpoint selections. Retain the **End Repeat** label and pending-state
   protections; disabled controls must not trap the user.
5. Check regular/narrow windows, large text and VoiceOver. Disabled controls
   must be identifiable as disabled, preserve useful labels/hints and never
   dispatch a mutation. Enabled actions retain normal tap feedback.
6. Compare the paper viewport, staff positions and active ink coordinates
   before and after selection changes. Switching availability must not jump
   the chart, change system spacing, disturb typing focus or clear ink.
7. On a long chart in each style, check rapid selection changes and normal
   writing/rendering cadence. Use layout-build counters or profiling to detect
   unnecessary recomputation; do not infer a frame-rate improvement from the
   number of visible buttons.
8. Update the existing hidden-control native/UI expectations to assert visible
   disabled controls and the correct enabled state. Exercise actual ordinary
   entry points, not only a view fixture. Preserve old red receipts and keep
   source review, native tests, Simulator UI and fresh physical iPad feedback
   separate.

## Build and preservation boundaries

This ticket is an additional 2.1 docket item, not a retroactive claim about
private Build 249. That historical application source was
`ca36e029f8ae7ee06ec6c9769ba55c5a25a4fbd1`. Its scoped verification and saved-content
proof do not certify the December 9 visibility change. Existing whole-state
subscription metadata differences and other private validation limitations
remain recorded; no new billing, release or API work is implied.

Private Build 250 remains installed. User acceptance covers Quick Actions in
both styles; saved-data readback is recorded separately from that acceptance.
The open FIX-083 placement candidate has not produced a Build 251 or another
install. Source remains uncommitted and unreleased; no billing/backend or API
recognition change is implied. Build 249 receipts remain historical evidence
for their exact source only. Leave unrelated ink-neatness work under FIX-081.
