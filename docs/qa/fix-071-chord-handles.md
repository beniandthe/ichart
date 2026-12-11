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
it. Build 243 implements that attached-box design.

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
Physical feedback and its reported scope are recorded below. Installation and
saved-content preservation alone do not establish physical acceptance.

## Build 243 result and ticket closure

Status: accepted and closed on December 7, 2026. After the installed Build 243
retest, the user replied, "yeah thats better." This accepts the requested
attached-handle refinement. The reply does not separately report every chart
style, crowded/later-page scenario or a new save/reopen exercise.

The tested application source is
`45c605571ee5122c218026005b64975636b2cfd6`. All final gates recorded unchanged,
clean source: 594 native passes with two optional saved-device replay skips;
2,394 portable passes with 96 platform skips; and two actual-app row-move smoke
tests at regular/narrow widths in both styles. None failed. Native rendered
fixtures verified attached controls on first, middle and later papers in both
styles, including the current resize preview. These fixtures and smoke tests
are distinct from the user's physical acceptance.

Normal iChart 2.1 (243) was signed and installed after a fresh saved-work check,
independent stopped-app backups and a newly derived reference policy. Protected
charts, original ink, PDFs, projects, setlists and saved access passed before
and after normal launch. The app was left open normally; no new device action
was needed to record this acceptance.

Private exact-source completion record:
`~/.local/share/ichart/qa/fix071-attached-243-20261207-45c6055/DEVICE-INSTALL-COMPLETION.json`,
SHA-256 `a8f18a8a9fcd4177534c678ddc56a092ea31b3bba115912c42ab846c1101ef4a`.
It retains the independent audit qualifications and separate root signature
verification. This closure updates documentation only; the installed
application and its tested source remain unchanged. FIX-072 imported-chord
fitting is next in the docket.
