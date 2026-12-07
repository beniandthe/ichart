# FIX-071 chord-box-attached resize controls

Target: iChart 2.1, local Build 243. Task checkout:
`/Users/benirossman/.codex/worktrees/fix071-chord-handles-20261206/iChart`, branch
`codex/fix071-chord-handles-20261206`. This revision starts from the preserved
Build 242 source `c53a1aada63ec4b7de225fb5671e5abfc842d04c`, which includes the
accepted FIX-070 repair. Build 242 source, signed artifact, backups and all
passing and failed preservation records remain retained.

No backend, API recognition, paid-access or Apple submission changes belong to
this ticket. API recognition remains parked.

## Physical feedback and revised contract

The original screenshot showed resize controls displaced across systems. Its
C7 toolbar artwork was a generic pictograph, not proof of a selection-ID error.
Build 242 replaced that artwork with the actual displayed selected chord and
bounded the controls' placement search. The user rejected that physical retest:
the grips must be attached directly to the chord box, rather than floating near
it. FIX-071 remains open.

The revised controls have these requirements:

- Center the leading and trailing grips exactly on the selection box's left and
  right edges, at the box's vertical midpoint. Nearby chords, compact systems,
  zoom and later pages must not relocate them. An off-paper box retains its
  own edge anchors rather than acquiring disconnected controls elsewhere.
- Use slim eight-screen-point-wide, eighteen-point-high grips. Cap their width
  at one third of the box width so a very narrow chord still has a movable
  body center. No connector wires or obstacle-placement search remain.
- Keep an invisible outward touch target of at least forty-two screen points.
  Only a painted grip takes priority over a covered glyph; its halo yields to
  neighboring chord bodies. A delete halo cannot take a painted grip contact.
- Use the same attachment for drawing, hit routing and the current cached
  resize preview. Keep the existing preview and admission cancellation rules;
  geometry changes must not commit obsolete chord ownership or layout.
- Preserve chord pitch, timing, ownership, other chord anchors, original ink,
  the selected-chord label and all existing saved-data formats. Update Select,
  How To and accessibility guidance to identify handles on the chord box.

## Executed baseline evidence

Private Build 243 receipts: `/private/tmp/ichart-fix071-attached-20261207`.

The two frozen regression files were run against unchanged Build 242 production
at `c53a1aada63ec4b7de225fb5671e5abfc842d04c`. Nine native tests executed; all nine
failed, with zero skipped. Source and generated inputs were unchanged during
the run, and only those two test files differed from HEAD. The tests require
exact attachment in both chart styles, compact first/middle/last systems,
later pages, scales 0.5/1/2.5, crowded and tiny boxes, translated movement and
width-preview geometry. This is actual-layout and synthetic native evidence,
not a replay of private handwriting or physical Pencil input.

The earlier Build 242 baseline and final receipts remain in the previous QA
record. Its generic postlaunch comparison failed on a startup subscription
projection refresh; a separate source-backed field audit verified protected
musical content before normal handoff. That original failure remains failed.
It is not a blanket exception for Build 243 or a provider billing claim.

## Verification and acceptance boundaries

Freeze the complete candidate before running the native attachment, actual
canvas/gesture, overlapping-target, admission, source-ink persistence, cached
preview, measure-editing and guidance gates. Inspect native rendered canvas
images and regular/narrow actual-app paths. Record the exact tested source,
executed/skipped counts and signed artifact in the private QA handoff.

Before updating the physical iPad, obtain a new saved-work check, take fresh
stopped-app paired backups, derive the current reference policy and compare
all protected content before and after a normal launch. Never reuse Build
242's authorization, stop proof or case-specific subscription audit.
Physical acceptance must confirm attached controls in both styles, especially
crowded systems and later pages. Installation and saved-content preservation
alone do not close the ticket.
