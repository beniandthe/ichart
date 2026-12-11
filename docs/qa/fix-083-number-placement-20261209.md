# FIX-083 — Measure-number positioning follow-up, December 9

## Superseding contract — December 9, 2026

Keep the owning leading-barline anchor and shared editor/PDF painting, but
remove crowded-label omission and extra chart/page/obstacle/ink-budget rules.
Draw interval multiples (N=4: 4, 8, 12…), never 0/1, through displayed ordinal
1000. The numeric interval field accepts 1–1000 with no preset buttons. Music,
staff geometry and original ink do not move. Integration/results are pending in
the [final checklist](2.1-final-verification-checklist-20261209.md). All Build 251 candidate,
omission and acceptance statements below are historical, not current proof.

Owner: Codex / iChart Fix Docket. Release target: **2.1**.
Status: **Accepted in both styles on private Build 251; post-retest saved-data verification passed**.

## Accepted behavior and saved-state evidence

The user accepted Quick Actions in both chart styles on private **2.1 (250)**.
The measure-number settings flow was reported working. After save/reopen, both
tested charts stored numbering **On, every 4 measures**. This confirms those
saved preferences, rather than the positioning of every drawn number.

The private saved-data comparison verified all **22 charts, 516 measures,
542 chords and 565 ink archives** with byte-exact ink retention. Private receipt
SHA256: `7ffef20796e85013e5dfdc328e2146d90175fb2a52a84364f8aad6da1198f04a`.
The receipt and customer charts stay private; no chart names, IDs, chord text or
ink content are reproduced here. This readback is separate from physical
placement acceptance.

## Report and retained reproduction

The user reported that Rhythm numbers did not line up with their measures.
The private saved-chart render reproduced ordinal 5 displaced downward by
12 points and labels floating above the chord band. The old collision search
could also shift a label sideways or across its next barline.

The original ownership baseline failed three of four cases. Those red results
remain evidence of the old placement problem, not passing candidate evidence.
The separate baseline-v2 launch failed before valid execution; it is not a
valid test result. The final qualified results are recorded below.

## Build 251 source candidate — historical

- Keep one predictable position: the owning measure's leading staff edge plus
  **4 points** in X; the label's bottom is **3 points above staff.minY**.
- Use the native font measurement shared with rendering for the full label
  bounds. Do not substitute an estimated text width or height.
- Omit a number when its anchored bounds cannot fit or would cover protected
  content. Do not search left/right or up/down for another position. Omission
  does not change the interval cadence or subsequent measure ordinals.
- Preserve the shared editor/PDF path. Do not move staff systems, repack pages,
  change measure/chord records or mutate source/attached ink to make room.
- Align the settings helper and How To with fixed placement and omission.

The intermediate candidate executed 68 focused checks: 67 passed, one failed,
no skips. The only failure was a synthetic narrow-measure precondition: the
actual measured digit now fit. The fixture was narrowed without changing
production policy. The private four-lane render showed zero X/Y anchor
deviation and no music overlaps; production source remained unchanged during
the candidate run. Subsequent final ownership/private-render/component/route
checks passed, and an additional real saved Simple chart render passed. Earlier
interval/cache/UI passes remain separate from these placement checks. The
parent owner will record the final distinct-method count and exact receipts in
the verification record.

The two real saved-chart editor/PDF renders had zero X/Y anchor deviation,
zero painted-music overlaps and unchanged model/source. Crowding still omits
labels: the Rhythm example displayed 4 of 5 eligible labels and the Simple
example 5 of 10 because of authored music/ink. This is an intentional limit,
not a promise that all eligible numbers appear. No fresh physical placement
acceptance is claimed.

## Final local verification and remaining acceptance

All **78 distinct native test methods** have passing receipts across the retained
runs. The first candidate passed 67 of 68; only its narrow-fixture precondition
failed. After that fixture was made genuinely narrower than the measured digit,
all 14 selected ownership, saved-replay, settings-component and routing checks
passed. An additional replay of the actual saved Simple chart passed. Production
source stayed exact; the sole candidate-to-final change was the fixture file.
The final test inputs stayed exact through the actual Simple replay.

The saved Rhythm chart and actual Simple chart were rendered through both editor
and PDF geometry. Every visible number had zero X/Y anchor deviation and no
painted-music overlap; raw private sources and chart models stayed unchanged.
Root inspected both saved-chart editor PNGs. These are local/native replay checks,
not fresh physical iPad acceptance, a complete font matrix or a frame-rate study.

Durable local result: `/Users/benirossman/.local/share/ichart/qa/fix083-number-alignment-20261209/RESULT.json`.
SHA256: `f449283b2380aced18a8323674d8a67872a51433d9eee2f01077f036e6b9c2e3`.
The 3,911-file initial archive was read back by size and SHA256; the final archive
also retains the completed docket documents and normal generated configuration.
All earlier failures remain preserved.

Fresh physical acceptance of the repaired positioning remains pending a later
combined iPad build. Crowding omissions documented above remain an explicit limit.

Final executed results belong in the
[December 9 verification record](fix-082-083-verification-20261209.md).

## Artifact boundary

The source-verification phase ended with private **2.1 (250)** installed.
The subsequent authorized private **2.1 (251)** install is recorded below;
there is no source commit/push or release in this follow-up. No backend/billing or parked API recognition work is authorized by
these source and documentation changes. Existing validation limits remain.

## Private Build 251 installed — December 9

The user authorized a fresh saved/closed/unlocked backup and installation. The
verified alignment source was built as **2.1 (251)** with only the build-number
change. All 1,522 tested inputs were checked against the final alignment receipt;
the signed build stayed unchanged. Actual 311-source compiler membership,
paid-only flags, normal resources, parked API factory, development signing and
device/profile/certificate checks passed. This is a private retest artifact.

A fresh independent stopped-app backup pair matched byte for byte, followed by
an immediate pre-install match. Two prelaunch and two postlaunch independent
readbacks preserved all **22 charts, 565 ink archives (544 source archives),
42 PDFs, four setlists and one project**. Both tested chart styles retained
numbering On/every four. Chart layout/chords/ink and saved billing are exact;
only classified startup ordering, clocks, caches and diagnostics differ. No
unclassified changes remain. iChart was returned to a normal empty-argument
launch. No restore, uninstall, release, backend or billing action occurred.

Durable receipt: `/Users/benirossman/.local/share/ichart/qa/alignment251-20261209/INSTALL-RESULT-251.json`.
Backups: `/Users/benirossman/.local/share/ichart/device-backups/2026-12-09-before-alignment251-retry1`.

**Fresh physical acceptance of alignment and crowded-label omission remains
pending in both styles.** Existing local-check limitations remain; API recognition
stays parked and source remains uncommitted.

## Build 251 physical acceptance and saved-data verification — December 9

The user reported that measure numbers now line up in both chart styles and
that both charts were saved and reopened. Two fresh independent read-only
app-container copies were byte-exact for the saved library, without closing,
restarting or modifying iChart. Against the Build 251 postlaunch baseline, all
**22 complete chart objects** remained exact, including numbering settings,
system/measure geometry, chord symbols and placements, appearance and ink.
Both identified test charts retain **On / every four measures**. The Simple
chart has 40 measures and 38 chord records; Rhythm has 20 and 30. Across the
library, all 516 measures, 542 chord records and **565 ink archives** remain
exact, including all **544 original source archives** (1,444,740 decoded ink
bytes across all archive kinds). An independent child audit agrees.

Only two non-chart sync clocks and the order of an unchanged deletion-record
multiset differ. No unexpected chart/content changes were found. Physical
alignment acceptance is the user's report; the saved-data comparison is a
separate readback result. This closes the scoped FIX-083 retest and persistence
check. Crowded-label omission remains the documented rendering policy; no
additional physical omission or font-matrix claim is made.

Private receipt: `/Users/benirossman/.local/share/ichart/device-readbacks/2026-12-09-build251-alignment-retest/SAVED-DATA-BOTH-STYLES-VERIFICATION.json`.
SHA256: `eb405d7cc62f22ad2481b6acf3460315d93d49e28f4d4f9a762bec9034933a5b`.
No feature source changes, build, install, commit, push, release or billing
action occurred during this check. Source remains uncommitted; API recognition
stays parked. Earlier pending statements below/above describe prior phases.
