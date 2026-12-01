# Verified app fixes for the December 1 iChart 2.0 release

## Transfer record

Task / scope: Transfer the cumulative verified app-readiness fixes through accepted Build226 into the official December 1, 2026 version 2.0 release preparation.

State: handed-off; recipient must acknowledge the exact delivery head recorded in the accompanying private manifest before integration.

Owner / recipient: iChart Fix Docket → **iChart — Apple Releases & Deployment**, chat `01a14bc4-0073-7e33-847a-75da8c2f7807`.

Checkout / branch: `.build/offline-readiness-20261130/source`, `codex/release-2.0-docket-handoff-20261130`.

Application implementation and exact native-tested HEAD: `1680c7253fb2d9057d5a5369ed9e58cb89a7110c`. The delivery commit adds only documentation recording acceptance and this handoff. The private handoff manifest records its full HEAD, exact three-document delta and recoverable bundle hash. Do not substitute the delivery commit for the recorded native-tested HEAD when describing prior test execution.

User authorization: “ok the guides and How To look good. lets commit all the verified fixes and move them to our iChart release and deployment chat. This will join our December 1st build for the official 2.0 release.” This closes FIX-057 and requests source integration/release preparation; it does not establish a completed upload, review, public release or paid activation.

Owned paths in this final delivery commit: this file, `docs/qa/ichart-fix-docket.md`, and `docs/qa/fix-057-comprehensive-guidance.md`. Application, tests, configuration, backend, public-site and dependency inputs are unchanged from tested Build226.

## Cumulative app checkpoints

The branch contains the existing accepted features from earlier docket builds and the following sequential offline-readiness checkpoints. Import cumulative source by ancestry and reviewed differences; do not apply each checkpoint on top of the final head.

| Checkpoint | Full implementation head | Included behavior |
| --- | --- | --- |
| Offline parking | `738708e9c8de3246d7e09617feb192b4549eb7ff` | Both app configurations immediately use the on-device reader. Old opt-in/config/diagnostic state cannot reactivate cloud recognition. |
| 219 / FIX-048 | `5fb386d50fa9ee0c0864404d59c8a8066f771558` | Missing opening barline, deletion integrity and shared-edge resize behavior. Reported cases accepted in both styles and saved/reopened. |
| 220 / FIX-049–052 | `a0a3a94077c18c9f23f423b24e562ab51a6547a3` | Authored middle/right measure placement, actual Pencil input/cadence cancellation, Free Ink responder watchdog repair, chart-title settings hit areas and feedback. |
| 221 / FIX-050,053,054 | `23f6173f2f1e9eeb4af1163a4bccbd1e8fbc7326` | Exact consumed-source reconciliation, text/form geometry independence, multiline whole-cue size/Bold/Italic/alignment and live preview. |
| 222 / FIX-055 | `e4e52fbd9519e06cd16dba677ea2f92b9c456089` | Fixed staff systems for endings/artifacts; local, distinct ending grips and leaders. |
| 223 / FIX-056 | `8e025a071220c5ea558b8e7ad8c6a0974558c202` | Shared editor pictographs, retained musical values, native narrow/large-text controls. |
| 224 / FIX-056 refinement | `c6bfbc55ea732efdb63a9ba54a3e09877871f39b` | Hybrid pictures and useful tool names, open-bar measure artwork, written chart-title settings. |
| 225 / FIX-056 closeout | `70054cae1e2c9c389336c995e59f5bf205b3d848` | Named Start Repeat / End Repeat Quick Action, accepted by the user. |
| 226 / FIX-057 closeout | `1680c7253fb2d9057d5a5369ed9e58cb89a7110c` | Comprehensive helpers/Guides/Quick Start/30 searchable How To articles, current recovery/action names and actual route guidance; accepted by the user. |

Detailed source reports are in `docs/qa/fix-048-measure-integrity.md`, `fix-049-writing-integrity.md`, `fix-053-annotations-and-ink.md`, `fix-055-fixed-system-artifacts.md`, `fix-056-pictographic-editor.md`, `fix-056-hybrid-controls.md`, and `fix-057-comprehensive-guidance.md`.

The normal Build205 release commit `fefdcfe651772af66d6e9ee9124249abdf667d8a`, PR116 merge `6444832f233d49aa4c3d17341153f1c4a35f8904`, and paid-preparation PR114 merge `7ef6625577a47b5489a6d3e91919d8031bcbeaf7` are actual ancestors. The full Build205-to-226 delta spans 137 files; the 22 post-parking commits are only the latest subset. The recipient must refresh current GitHub ancestry and compare the full intended release delta before selecting integration commits.

## Exact verification and device proof

Build226's final combined native gate executed **479 passing tests, zero failures/skips**, across 50 nonempty classes at implementation HEAD `1680c7253fb2d9057d5a5369ed9e58cb89a7110c`. All 710 app/unit-test Swift inputs and membership stayed unchanged. Three additional actual-system-largest-text checks passed, with the prior Simulator setting restored. This is a guidance/editor/library/access/PDF/setlist/Forum regression gate, not an exhaustive rerun of every historical test or new handwriting-accuracy qualification.

The signed 1.9.5 (226) app is bound to 1,470 unchanged complete build inputs and 56 exact staged members. Its executable SHA-256 is `2b5151084aff1d1abf47397b7e4d7432789b1f306eb61ee02c1d140458ef42ab`. The device artifact remains a development-signed 1.9.5 build, not a 2.0 distribution artifact.

Two independent fresh stopped backups matched 113 files / 62,398,657 bytes each. Five direct preservation comparisons passed, before first launch and twice after each of two normal empty-argument launches: **35 charts / 856 ink archives / 41 PDFs / one project / three setlists** retain their complete musical content and links. Only classified startup/sync/cache metadata differs. The physical iPad was left open normally and execution is disarmed. The user accepted the Guides and How To afterward.

Private evidence locations (do not publish raw snapshots/logs/user content):

- `.build/fix057-comprehensive-help-20261130/VERIFICATION.md`
- `.build/device-backups/2026-11-30-comprehensive-help-build226/root-installation-complete.json`, SHA-256 `7d4089ad928b69f2cd8baae4e5df78497c4d18978b5b647284b71b6b67de8bb9`
- `/private/tmp/ichart-fix057-help-20261130/native-final-r2/native226-verification.json` and `native226.xcresult`
- `/private/tmp/ichart-fix057-help-20261130/system-large-text/verification.json`
- Earlier checkpoint reports and device backups under the original `.build`; preserve them.

## Qualifications that remain explicit

The user's acceptance of Guides/How To does not establish every historical physical Pencil claim. In particular FIX-050's broader late-ink/compositor behavior remains qualified in the docket: exact source reconciliation/native regressions pass, but no blanket claim that every historical ink ghost is eliminated is supported. The final native summary also records one view-update publishing warning in unchanged `LeadSheetCanvasHostView.swift`; it is not a failed test or a proven production crash. Carry these facts into release review rather than silently closing them.

Other records retain physical qualifications for FIX-049/051/052 authored placement, rapid-writing screen clearing, Free Ink/watchdog behavior and chart-title taps, and for FIX-053/054/055 cue/form staff invariance, formatting and ending-control interactions. These are missing independent physical acceptance evidence, not newly observed failures. Do not convert the guide acceptance into blanket ticket closures. FIX-048 and FIX-056 have explicit earlier user acceptance recorded in the docket.

The temporary complete 216–218 app checkout was not recovered. This candidate continues the recovered complete checkpoint and retained deltas; no absent source is represented as restored. API model trials and raw handwriting remain parked in their dedicated chat/branch and private evidence. Do not restore the provider as part of source reconciliation.

## Recipient's next action

Read this candidate and its evidence and acknowledge the exact delivery HEAD from the private manifest. Compare with the current GitHub-authoritative release source and separately prepared paid-plan changes; preserve both sets of intended changes without blanket merging old app trees. `project.yml` remains at tested **1.9.5 (226)** in this handoff. The release owner chooses the next valid build number, sets **2.0**, regenerates the Xcode project and verifies the combined release source/artifact, CI and required device/billing checks under the established release process.

The target is the **December 1 official 2.0 release**. Keep public free beta active until the separately coordinated cutover. Refresh Apple/CI/pricing/backend status in the release chat; this handoff is not a live-state check. Do not apply migrations or deploy parked API workers because their source exists in history. Keep automatic production deployment off and follow the existing paid activation/rollback procedure. GitHub integration, Apple upload/review/release, pricing and backend cutover are distinct milestones.

Unmerged/parked work: preserve the original mixed Documents checkout, the immutable Build226 branch, all checkpoint branches and private backups, and `iChart API Recognition — Parked` at frozen parking head `91daa34e27557ebc3ec82d9993e2e8fcad8f4851`. The source clone's local origin is a parked-source checkout, not GitHub; do not push there as if it were the release remote.

Acknowledged by / exact acknowledged HEAD: **iChart — Apple Releases & Deployment** acknowledged delivery `0c6afeef4614a053d23a35fe733f5908b78dfb6e` on November 30, 2026. The native-tested application head remains separately `1680c7253fb2d9057d5a5369ed9e58cb89a7110c`. Recipient readback verified the manifest, recovery bundle and all 1,470 build inputs. The isolated 2.0 (227) integration is tracked in PR #120; its new CI, paired native, artifact, Apple and cutover gates remain separate from this acknowledgement.
