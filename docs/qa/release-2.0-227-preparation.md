# iChart 2.0 (227) release preparation

State: source integration and new distribution-candidate preparation. This document is not a CI, archive, Apple delivery or paid-activation receipt.

## Ownership and source

Release owner: iChart — Apple Releases & Deployment. Isolated branch: `codex/release-2.0-227` in a distinct repository beneath the release owner's local workspace; the mixed Documents checkout and the clean delivery checkout remain preserved.

The recipient explicitly acknowledges cumulative delivery `0c6afeef4614a053d23a35fe733f5908b78dfb6e`. Its application implementation was native-tested at `1680c7253fb2d9057d5a5369ed9e58cb89a7110c`; the final delivery changes exactly three QA documents. Independent readback rehashed all 1,470 build inputs, including 710 Swift inputs, against the Build226 manifest. The ignored generated Xcode project is included in that private manifest, not represented as a tracked Git file.

Fresh GitHub main `ac1ddd78964dffb97da841e9d1e2d6747e20be5f` is an actual ancestor of the delivery. All 48 later commits are represented cumulatively. The normal205-to-native226 delta is137 files, while normal205-to-delivery is138; the additional delivery file is the tracked handoff. Main-to-delivery is137 files. Do not replay the22 most recent commits onto this already cumulative source.

Held PR118 at `e97321d48799e950f5a49bda208301f52ec7d2cf` has no unique app/backend runtime to import. Its deadline fixture is already byte-identical here. Preserve its source/artifact and refresh its paid packaging safeguards, rather than merging the obsolete1.9.6(210) identity. PR118 remains a separate held artifact until the new combined gates establish its replacement.

Owned changes: authoritative `project.yml` identity2.0(227), matching `ProjectConfigurationTests` assertions, the two production-paid release/packaging documents, and this preparation record. Application behavior and accepted guidance remain the delivered Build226 implementation. New commit-specific verification is required for this versioned source.

## Evidence carried, without upgrading its scope

Build226 executed479 passing native tests across50 nonempty classes, with zero failures/skips; three additional actual-system-largest-text checks passed and restored the previous setting. The actual signed development app has56 matching members and executable SHA256 `2b5151084aff1d1abf47397b7e4d7432789b1f306eb61ee02c1d140458ef42ab`. That1.9.5(226) artifact is not a2.0 distribution package.

The existing physical installation receipt independently preserves35 charts,856 ink archives,41 PDFs, one Project and three setlists through five direct stopped/readback comparisons. Startup/sync metadata is explicitly classified; broad chart-JSON equality is not claimed where backup acknowledgement timestamps changed. No new iPad install, stop or restart is part of this source integration.

The current user acceptance closes Guides/How To (FIX057), alongside earlier explicit FIX048/056 acceptance. It does not close the older physical Pencil, rapid-writing, watchdog, cue-format or ending-control qualifications. The recorded publishing-during-view-update warning in unchanged `LeadSheetCanvasHostView.swift` remains a warning with no failed test or established production crash. No missing216–218 source is represented as recovered.

## Current release boundaries

The source always selects the offline reader in both configurations. API recognition remains parked at `91daa34e27557ebc3ec82d9993e2e8fcad8f4851`. Dormant tracked API source is not an instruction to deploy or resume it. Keep private readbacks, handwriting, credentials and research results out of the public branch.

A production read-only refresh on November30 local / December1 UTC found original free Pro TRUE and paid feature policy FALSE, revision1. All27 non-history checks in the retained November28 Stage05 guard still pass, including the unchanged preservation hash. That historical guard's exact45-row history check correctly fails against47 current rows; do not call it a passing current guard. The two added, separately authorized research migrations are budget `20261129141409` and private evaluation `20261130031050`. Their hosted SQL and protected state are reviewed separately: budget disabled, zero active evaluation grants. No new backend deployment, rollback or cleanup is authorized here. Refresh the future CAS preparation against the exact47 reviewed rows before activation.

Supabase Deploy to production remains OFF. The authenticated Mac dashboard readback on December1 at05:21:34UTC also verified automatic branching OFF, limit0 and Save disabled, with no setting changed. Refresh this guard before merge or cutover as needed.

After the owner explicitly approved its public release, normal1.9.5(205) reached Ready for Distribution on December1 at05:17:40UTC (November30 at21:17PST). The separate2.0 App Store version was created as Prepare for Submission with manual release selected; no new2.0 copy or build was submitted. The descending upload list shows205/209/207 Complete and no210-or-higher upload. Build227 is selected after the accepted local226 checkpoint; this source selection is not an Apple reservation.

Both public Pro products are Approved at service level1. The approved U.S. schedules remain December1: monthly$7.99→$6.99 and annual$64.99→exactly$60.00, with existing higher prices not preserved and one storefront changed for each. Apple schedules a date, not a guaranteed09:00 switch. Billing Grace Period still offers Set Up; do not enable it under a partial-service policy.

## Remaining milestones

The first full integration gates exposed test/package issues outside the selected Build226 native gate. The reviewed follow-up excludes three UIKit-only Library Help extensions from the SwiftPM core target, assembles a synthetic worker-test credential without changing scanner rules, and decomposes the pictograph and annotation pixel-mask fixtures for the hosted compiler. The geometry tests now enforce the accepted FIX053/055 fixed-paper contract: exact staff/page ownership and unchanged musical geometry replace obsolete automatic clearance expansion, while local cue/note and ending/chord checks remain. The focused four-class geometry gate passed40 tests with no failures or skips; mocked worker tests passed113 and scanner tests passed15. The intermediate7c hosted SwiftPM gate passed2,267 tests with93 optional skips and no failures; its native job stopped at the annotation fixture compilation before executing tests. These results do not replace the new exact-head hosted gates.

The first paid Release gate executed155 tests and failed eight mounted Plan accessibility assertions. Its model and saved-content checks passed, and diagnostic images showed the expected visible controls. The controlled cold-versus-initialized comparison identified missing Simulator accessibility-service setup. After the official Apple Accessibility Inspector initialized only the owned test Simulator, the unchanged settings test passed, followed by the full155-test production-paid gate at7c with no failures, skips or runtime warnings. Both Plan test files remained unchanged, including their original lookup deadlines. Hosted CI already has its documented accessibility setup wrapper. Fresh paired exact-head validation is still required after the subsequent annotation-fixture compiler repair; the intermediate pass is retained as diagnosis evidence, not relabeled as a later source result.

1. Publish a reviewed isolated integration PR and pass its exact-head hosted gates. Runner acquisition failures are infrastructure results, not successful test execution. Keep protected checks unchanged.
2. Generate the2.0 project, run new paired production-paid/public-free native validation and archive/export the exact committed source with the separate paid verifier. Keep the normal free-beta verifier strict. The app paid condition is `ICHART_PAID_SUBSCRIPTION`, with no QA/staging/API/personal-model condition.
3. Review the new2.0 Apple copy and public-policy wording, reviewer-access arrangement, distribution scope and current App Store version controls. Existing1.9.5 approval does not approve2.0. No upload or potentially automatic TestFlight delivery before its authorization and fresh stopped-app backup gate.
4. Prepare the refreshed coordinated cutover/rollback packet for December1,2026 09:00Pacific /17:00UTC. Free Pro stays ON until an explicitly approved, verified cutover. There is no activation timer. The original free flag remains TRUE even after a separately approved coordinated paid-policy transition.

Source integration, signed artifact, Apple processing/review/release, device preservation and paid activation require separate recorded outcomes. Preserve the complete Build226 recovery bundle and all older parked refs/artifacts.
