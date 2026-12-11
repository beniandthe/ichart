# FIX-082 / FIX-083 — December 9 source verification

Owner: Codex / iChart Fix Docket. Release target: **2.1**.

Implementation checkout:
`/Users/benirossman/.codex/worktrees/fix082-083-editor-controls-20261209/iChart`
on `codex/fix082-083-editor-controls-20261209`, based on full HEAD
`ca36e029f8ae7ee06ec6c9769ba55c5a25a4fbd1` with the scoped uncommitted changes.
The original five docket documents remain preserved in the Build 249 source
checkout. The source-verification phase retained **2.1 (249)**. The later private
**2.1 (250)** install is recorded below; source remains uncommitted and unreleased.

**Current outcome:** Quick Actions was accepted in both styles on Build 250.
The user accepted repaired measure-number alignment in both styles on private
Build 251 and saved/reopened both charts. Fresh independent saved-data readbacks
verify On/every-four, complete layout/chords and all original ink exact. FIX-083
is closed for this scoped retest; source remains uncommitted and unreleased.
See the latest acceptance/readback section below.

## Quick Actions

All five layout buttons remain visible in fixed positions. Only explicit live
measure selections in Select or Measures enable eligible actions. A selected
chord or another object, an authoring fallback, unsupported mode, stale target,
pending deletion range or protected boundary cannot activate layout changes.
The short helper and How To explain the gray state.

The immediate Start Repeat / End Repeat shortcut requires an explicit live
measure in Select, Measures or Repeats, with pending-state guards rechecked on
dispatch. Text, Form Markers, Time Signature and applicable Rhythm shortcuts
remain placement-tool entry points: they can open before selection, while
adding/applying requires a valid placement. These tools no longer adopt an
unrelated authoring fallback on entry. Context labels report actual selections.
Pending completion and Cancel actions retain their existing routes.

## Measure-number intervals

Chart Settings → Measure Numbers opens a dedicated local draft with Show
Measure Numbers, Every measure, Every 4/5/6 measures and Custom. Only Apply
changes the chart; Cancel and opening the sheet leave it exact. Custom accepts
a positive whole integer, rejects zero, negatives, fractions and overflow, and
uses keyboard input. The preview remains safe even for `Int.max`.

Cadence starts at 1, so every four means **1, 5, 9…**, continuing across rows and
pages. An unused Off preference starts at four; enabled older charts without a
saved interval retain every-measure display. Off remembers explicit choices,
including one. A replacement chart cannot receive another chart's pending draft.

The optional saved interval filters decorative editor/PDF labels only. Logical
measure references remain complete. Crowded labels can be omitted without
shifting later labels. Preferences do not change measures, chords, staff
spacing, paper geometry or source ink. The cache reuses geometry only when the
two number preferences and timestamp are the sole differences; musical,
appearance, ink, page-size and timestamp-only changes retain invalidation.

## Executed interval and Quick Actions checks — before placement follow-up

Private execution root: `/private/tmp/ichart-fix082-083-20261209`.
Retained QA archive (outside temporary storage):
`/Users/benirossman/.local/share/ichart/qa/fix082-083-20261209`.

| Check | Current result |
| --- | --- |
| Portable number/model/reference and project-guidance checks | 55 passed, zero failures |
| Native focused component, routing, layout, cache, painting and source-ink checks | 95 passed, zero failures or skips |
| Final affected component/route recheck after label-width refinement | 10 passed, zero failures or skips |
| Ordinary-app regular-window Quick Actions, both chart styles | Passed |
| Ordinary-app narrow-window Quick Actions, both chart styles | Passed |
| Ordinary-app narrow-window repeat and placement-tool routes, both styles | Both named cases passed |
| Ordinary-app number-settings save/exit/reopen | Passed in both styles with real scrolling and keyboard input |

The initial failures remain in `native-initial.xcresult` and
`ui/initial.xcresult`. Three hosted component cases could not find the narrow
Cancel button; a normal-route native check passed at widths 420 and 900. The
actual-app near-edge tap then demonstrated a real tap-area problem. Cancel and
Apply now place their 44-point frame and rectangular hit area inside the
actionable label. The hosted lookup checks the owned window for the exact
navigation IDs while retaining real-button and full-visibility requirements.
Plain button styling prevents iOS from compressing those targets to 36 points;
intrinsic, single-line labels prevent Cancel from wrapping or truncating.
The final affected native set passed with the 44-point requirement intact.
Actual-app edge taps and saved every-four reopening passed before the test
reached a lazy Custom input below the visible Form. The UI test now uses bounded
scroll gestures in the exact settings Form before editing or inspecting its
input, validation and preview. It retains keyboard entry, invalid zero/overflow,
near-edge header taps and strict dismissal requirements. Its final complete
both-style result passed in 322.989 seconds, with no failures or skips.

Six distinct app UI methods passed across the retained runs: explicit layout
selection at regular and narrow widths, narrow repeat completion, narrow
placement-tool routes, and the final number-settings workflow. The first four
passes precede the final number-sheet-only label refinement; their action,
selection and canvas source is unchanged. The affected number settings component
and route were rechecked after that refinement (10 native passes), followed by
the complete actual-app number workflow. A final word-button visual refinement
uses written actions in the leading/trailing toolbar positions and scales
their minimum width from 64 points. Its affected native set passed again, then
a dedicated actual-app word-button check passed in both styles (93.724 seconds),
including the original near-edge taps. The retained final screenshot shows
Cancel and Apply fully painted.

Final technical receipt: `RESULT.json` SHA256
`b03a8c063c26e9698f1322f423560e7ec22a9d834cd968abfa9a936243429bde`.
Full interval-workflow input manifest: `verified-source-candidate.json` SHA256
`7adf13e8f30a3c5e1db5f156913eea6858eef186ce5dce60dd04cbb9d857aba9`.
Final toolbar source manifest: `toolbar-source-candidate.json` SHA256
`1576e731c319101c8aebcb961ba4484751dd759960d867fcec1a779c42bbae47`.
The seals verified all 807 source inputs remained unchanged within their
respective final workflows. Final summaries and named test trees prove the selected tests ran;
zero selected tests, skips or a failed result bundle are not accepted as a pass.

The other two native assertions wrongly required numbers 5 and 6 in a fixture
where a saved ending legitimately obstructed those labels. The test now checks
eligible ordinal sets, at least one later label, and distinct N4/N5 results.
All fresh-engine parity, source-ink, geometry and cache-counter checks remain;
the cache production code was unchanged by this test repair.

The app UI project is a temporary offline QA configuration with app-only
Debug/paid/local-QA conditions; its hosted configuration is empty. It is not a
distribution artifact. The fixture is synthetic and reseeds at cold launch, so
the UI check exercises save/exit/reopen, not cold-launch persistence. Model
encoding/decoding tests cover the latter contract separately.

## Limits and next action

The scoped interval/Quick Actions checks above were complete before the later
placement report; they do not close the new positioning work. Initial and intermediate failure receipts
remain preserved alongside the passing results. Simulator and synthetic source-preservation evidence do not
certify fresh physical Pencil input, VoiceOver usability or frame rate.
Existing Build 249 qualifications and unresolved limits in
[the source batch](2.1-source-batch-20261208.md) remain in force. FIX-081 ink
neatness remains a prototype outside the app. API recognition stays parked.

No device restart or installation occurred in that source-verification phase.
The subsequent authorized combined private iPad backup/install/preservation
phase is recorded below.

## Private combined Build 250 installed — December 9

The user authorized the combined 2.1 backup/install and supplied a fresh saved-work
confirmation after the first install guard caught the app running again. The
initial stopped backups and both aborted attempts remain preserved. The successful
run used a new independent stopped-app backup pair, then an immediate byte-exact
pre-install comparison. Two known resident iChart processes were closed only under
the fresh assurance; later reopen/lock barriers remained active.

Private **2.1 (250)** is installed and running normally without test arguments.
The compiled source is the verified dirty FIX-082/083 candidate at base
`ca36e029f8ae7ee06ec6c9769ba55c5a25a4fbd1`; only the project build number differs
from its 807-input test manifest. The signed build stayed unchanged and passed
actual compiler-input, paid-only condition, normal-resource, development-signature,
certificate/profile and parked API-factory checks. This is not release qualification.

Two prelaunch and two postlaunch stopped readbacks preserved all **22 charts,
565 ink archives (544 source archives), 42 PDFs, four setlists and one project**.
Chart/chord/layout/ink values, PDF files, setlists, project membership and saved
billing are exact. Whole containers differ in classified cache, startup ordering,
diagnostic queue/trace and verification-clock metadata; no unclassified changes
remain. The StoreKit check clock was separately verified finite, monotonic and
within the observed startup window. Existing missing PDF references were preserved
against a fresh baseline-derived exact-file/reference digest; no new missing
references are allowed.

Durable receipt: `/Users/benirossman/.local/share/ichart/qa/combined250-20261209/INSTALL-RESULT-250.json`.
Successful backups/readbacks: `/Users/benirossman/.local/share/ichart/device-backups/2026-12-09-before-combined250-retry2`.

The user subsequently accepted **Quick Actions in both chart styles** and
reported the number-settings flow working. Save/reopen readback verified
**On/every-four** in both tested charts; the Rhythm label-position report below
keeps number placement open. Saved-data readback is not a physical
Pencil/VoiceOver/FPS test or exhaustive physical interval-matrix acceptance.
No feature edits, commit/push, Apple submission, billing/backend changes or API
recognition activation occurred in this install phase.

## User acceptance and reopened saved-state readback

The private receipt SHA256
`7ffef20796e85013e5dfdc328e2146d90175fb2a52a84364f8aad6da1198f04a`
records both tested charts saved On/every-four and preservation of all
**22 charts, 516 measures, 542 chords and 565 ink archives**, with byte-exact ink.
Only aggregate evidence is recorded here; customer names, IDs, chord text and
ink remain private. The successful readback confirms saved preferences and
content retention, separately from label placement.

## Rhythm number placement — open source follow-up

The user reported that Rhythm numbers did not line up with their measures.
The private render reproduced ordinal 5 shifted down 12 points and floating
above the chord band. The old ownership baseline failed three of four cases;
the baseline-v2 launch failure is retained but is not valid execution evidence.

The source now fixes X at the owning leading staff edge plus 4 points and the
label bottom at staff.minY minus 3 points, using actual native font metrics
shared with rendering. Crowded numbers are omitted without searching sideways
or up/down. Geometry, model, cadence and ink remain independent of labels.
Settings guidance and How To match that policy.

The intermediate placement candidate executed 68 checks: 67 passed and one
failed, with no skips. The sole failure was a synthetic narrow-fixture
precondition: the real measured digit now fit. The fixture was narrowed, with
no production-policy change. Subsequent final ownership/private-render/component/
route checks and the additional real Simple render passed. The private four-lane source render showed zero X/Y anchor
deviation and no music overlaps. Source stayed unchanged during the native
candidate run. The parent owner will append the final distinct-method total,
manifests and durable receipts; the earlier 67/1 result remains intermediate.

Both real saved-chart editor/PDF label renders showed zero X/Y anchor deviation,
zero painted-music overlaps and unchanged model/source. The fixed position
intentionally omits crowded labels: 4 of 5 eligible Rhythm labels and 5 of 10
eligible Simple labels were visible in the private examples. Authored music/ink
can suppress a label; no all-label-display or fresh physical acceptance claim
is made.

See [the placement scope and retained evidence](fix-083-number-placement-20261209.md).
Private Build 250 remains installed; there is no Build 251 build/install,
source commit or release for this follow-up. Fresh physical acceptance of the
repaired positions remains pending. Final focused local checks passed; the
parent owner retains responsibility for the final manifest/hash/count record.

## Saved retest and number-position follow-up — December 9

The user accepted Quick Actions in both chart styles. Two independent read-only
saved-library captures, followed by a fresh pair identifying the Rhythm chart,
verified both tested charts at **On / every four measures**. Their 40/38 and
20/30 measure/chord counts and all original ink are retained. Across the library,
all 22 charts, 516 measures, 542 chord records and 565 ink archives were preserved.
The allowed number/appearance settings and cloud acknowledgment clocks were
classified separately. Source and customer chart contents remain private.

The user then identified a positioning defect, so FIX-083 remains open for fresh
physical acceptance of the repaired placement. The local correction passed
78 distinct native methods across retained runs and both actual saved-chart
editor/PDF replays. Fixed anchors omit crowded labels rather than move them.
No new build was signed or installed after 250. See the
[positioning follow-up](fix-083-number-placement-20261209.md) for exact evidence,
initial failures, omission limits and the later-device boundary.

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
