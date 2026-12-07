# FIX-071 local chord resize controls

Target: iChart 2.1, local Build 242. Task checkout:
`/Users/benirossman/.codex/worktrees/fix071-chord-handles-20261206/iChart`, branch
`codex/fix071-chord-handles-20261206`, based on accepted FIX-070 closeout
`0bcbf0e6d24f0e14632d499ec005e965ca6abc5c` (implementation `2015fea`).
Build 241 source, signed artifact and preservation evidence remain retained.
No backend, API recognition, paid-access or Apple submission changes belong to
this ticket.

## Reproduced defects

The old handle solver holds X fixed and searches vertical alternatives across
all systems and document page bounds. Native regressions on unchanged
production reproduced multi-row displacement and later-page targets escaping
the owning paper. This is a deterministic actual-layout/synthetic stress test,
not an exact replay of the user's private chart.

A separate canvas regression admitted a resize through the installed Pencil
recognizer's delegate, then changed geometry while the chord ID survived. The
old pending/active resize could finish from its obsolete owner/layout snapshot.
The new geometry-change cancellation preserves the incoming chart exactly and
rejects the obsolete write. Ink/timestamp-only persistence echoes remain valid.
Source-archive changes treated as layout inputs by the existing policy cancel
conservatively; incoming data is retained.

The screenshot's toolbar C7 was generic artwork. It did not establish that the
wrong chord ID was selected. Showing the actual displayed selected chord makes
this relationship clear, including local key and instrument display context.

## Repair and guidance

- Keep accessible width grips near their selected chord on its own paper.
  Search nearby horizontal as well as vertical alternatives; prefer clear
  targets and retain a local reachable grip under unavoidable crowding.
- Drawing and hit routing use the same placement. Only the painted grip can
  take priority where an unavoidable neighboring glyph covers it; the enlarged
  touch halo does not capture that neighbor's unpainted body.
- Cancel captured resize geometry after layout/owner changes, retaining the
  current chart. Width-only edits preserve timing, ownership, other chords and
  original ink. Existing cached drag previews remain in use.
- The selected tray identifies the actual displayed chord. Select, How To and
  accessibility guidance describe horizontal handle movement as changing width.
  The existing concise Select quick step remains unchanged.

## Executed evidence

Private receipts: `/private/tmp/ichart-fix071-20261206`.

| Gate | Actual result | Scope |
| --- | --- | --- |
| `red-native` | Seven tests; one passed, six failed, zero skipped; 81 assertion failures | Unchanged production plus frozen locality/admission regressions. Source, generated project and test inputs unchanged during execution. |

The initial red build compiled the full native host. It is an expected failed
regression gate and remains retained. No final candidate pass, signed artifact,
installation or physical acceptance is claimed by that receipt.

## Remaining verification

Freeze the complete candidate, then execute the locality/crowding/admission,
existing overlapping-grip, width-persistence, routing, cached-preview, measure
regression and guidance checks. Inspect rendered native screenshots and regular/
narrow actual-app entry paths. Verify portable configuration/help policy inputs
and normal paid Release signing against the exact source. Before installation,
obtain a fresh saved-work check, take fresh stopped-app backups and compare all
protected content before and after normal launch. Physical Pencil acceptance
must cover crowded chords and later systems/pages in both styles.
