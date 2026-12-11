# FIX-083 — Configurable measure-number intervals

Owner: Codex / iChart Fix Docket. Target: **2.1**.
Status: **Latest December 9 contract agreed; integration/final results pending.**

## Current contract

Use Off/On, one **Show every [N] measures** field accepting whole integers
**1–1000**, and per-chart Cancel/Apply. Use the iPad on-screen number input;
there are no interval preset/Custom buttons. Empty, zero, negative, fractional,
malformed or >1000 values cannot apply. Preserve saved Off/On and interval
preferences through reopen and chart switching; Cancel leaves them unchanged.

Use logical measure ordinal multiples: N=4 shows **4, 8, 12…** across rows/pages.
Never label 0/1; N=1 starts at 2. Display requested ordinals through **1000**
without capping chart length/creation/import or changing music/order/references.
Open writing placeholders and virtual continuations do not consume ordinals.

Remove crowded-label omission and chart/page/obstacle/ink-budget suppression.
The former 2048-chart-measure, 96-page-measure, 512-obstacle, 2 MB/2048-stroke
thresholds cannot replace the agreed displayed-ordinal ceiling. Keep labels at
the owning-bar anchor; shared editor/PDF rules must not move staff geometry,
chords, music or original/attached ink. Integration and evidence are pending in
the [final combined checklist](2.1-final-verification-checklist-20261209.md).

## Historical evidence boundary

Build 251 alignment and complete chart/source-ink save/reopen were accepted in
both styles. The old 1/5/9 cadence, preset buttons, unrestricted Custom interval
and crowded-label omission are superseded. Old passes certify only that source.
Build 251 remains the installed historical app; no new installation is authorized.

## Build 250/251 interaction and defaults — historical

- **Chart Settings → Measure Numbers** opens a dedicated draft settings sheet.
  **Show Measure Numbers** controls Off/On; the interval choices are **Every
  measure**, **Every 4 measures**, **Every 5 measures**, **Every 6 measures** and
  **Custom**. Apply saves both fields for this chart; Cancel leaves them unchanged.
- Keep the existing Off choice. Remember the interval per chart through
  save/reopen and chart switching. Changing one chart must not change others.
- Preserve existing saved on/off behavior. When an enabled older chart has no
  stored interval, resolve it to one so existing display does not silently
  change. Off stays off. Do not alter charts just by opening the control.
- An unused interval preference starts at **4**. An older enabled chart with no
  stored interval keeps **1**. Off remembers every positive explicit choice,
  including **Every measure** (1), through Apply and save/reopen.
- Custom uses a keyboard-only positive-integer field. Zero, negative,
  fractional, malformed and nonrepresentable values cannot apply. There is no
  arbitrary product maximum; values must fit the persisted integer type.
- The cadence is anchored at **measure 1**: every four means **1, 5, 9…**,
  continuing across rows and pages. The sheet explains/previews this choice;
  no separate start-number or offset feature is added.

## Build 251 numbering/rendering contract — historical

Use the existing logical display ordinal for real committed measures. The
interval controls which labels are drawn, not the stored measure indexes or
the musical sequence. Keep the cadence continuous across row and page breaks;
exclude open writing placeholders and virtual continuation targets as FIX-079
already does. Insertion, deletion, movement and merging recompute eligible
labels from the current logical sequence, not stale layout positions.

Editor and PDF export must use the same label eligibility rule in both chart
styles. The placement follow-up uses a fixed anchor at the owning measure's
leading staff edge plus 4 points, with the label bottom 3 points above its staff.
Shared native font measurement supplies the actual rendered bounds. A crowded
label is omitted rather than searched sideways or up/down. Number
labels must not move staff systems, shrink chords, change spacing, add measures
or alter original or attached ink. A label omitted for a collision must not
shift all subsequent interval positions.

Selection, correction/review, repeat/ending and layout prompts continue to
refer to the actual logical measure number, even when that measure's label is
hidden by the interval. Do not turn the fourth displayed label into measure 4
or confuse display frequency with measure renumbering.

## Build 251 implementation notes — historical

The source adds a backward-compatible optional per-chart interval alongside
`showsMeasureNumbers`, a shared label-eligibility rule, the draft settings sheet
and matching How To. Editor and PDF labels use the same rule. Number-preference
changes reuse cached score geometry and reapply label decoration; they do not
repack the score or alter historical source-ink reconstruction.

Settings explanations, accessibility labels/values/hints, validation and
preview copy, and How To accompany the implementation. The wording distinguishes **show every N
measures** from total chart length or the number of bars per system.

Scoped interval/settings checks and the private Build 250 preservation chain
passed. The user reported the settings flow working; save/reopen readback
verified On/every-four for both tested charts. The user then reported Rhythm
numbers not lining up with their measures. The fixed-anchor source candidate
passed focused local checks; fresh physical acceptance remains pending.
Earlier interval checks are kept separate from that candidate. See the
[December 9 verification record](fix-082-083-verification-20261209.md) for exact
source, executed gates, saved-data proof and remaining limits, and the
[number-positioning follow-up](fix-083-number-placement-20261209.md).

## Earlier acceptance plan — historical

1. Check Off, every measure, four, five, six and custom values in both chart
   styles. Confirm the chosen anchor/example and a chart shorter than N behave
   predictably. Invalid values leave the saved chart unchanged.
2. Save/reopen, switch charts and decode older charts with missing interval
   data. Preserve explicit on/off choices and per-chart independence.
3. Check inserts, deletes, backward moves, resizes, merges, repeats/endings,
   explicit system/page breaks and subsequent pages. The label cadence follows
   logical measures and does not reset at layout boundaries.
4. Compare editor and actual PDF output, including compact/custom spacing,
   dense chords, endings, text, form marks and ink. All geometry and source
   archives remain unchanged by this display setting.
5. Verify that selection, correction and action references retain their real
   measure numbers when some labels are hidden. Open/virtual writing targets
   never consume an interval position.
6. Check normal/narrow windows, large text, keyboard entry and VoiceOver. Make
   the selected interval and validation feedback understandable and reachable.
7. On a long chart, verify that interval changes do not add recognition work,
   writing/rendering pauses or unnecessary full-layout rebuilds. Keep source,
   automated, Simulator and physical evidence separate.

## Earlier build boundary — superseded by Build 251 receipt below

Historical private Build 249 includes only FIX-079's on/off numbering. Private
Build 250 contains the interval UI and remains installed. User feedback and
saved On/every-four persistence are recorded, while the Rhythm placement report
keeps FIX-083 open until fresh retesting. Focused local placement checks passed;
crowded labels remain intentionally omitted, and not every eligible label is
guaranteed to display.
No Build 251, further installation, source commit or release has occurred in
this follow-up. Billing/backend actions remain separate; API recognition is parked.

December 9 device follow-up: the alignment repair is now installed as private
**2.1 (251)** with passing fresh backup and pre/post-launch preservation checks.
Fresh physical placement/omission acceptance remains pending in both styles.
See [the exact install record](fix-083-number-placement-20261209.md#private-build-251-installed--december-9).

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
