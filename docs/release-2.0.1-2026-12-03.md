# iChart 2.0.1 (230) release closeout

Recorded December 3, 2026. This records completed milestones; it does not
authorize a future release, backend deployment, data cleanup or device update.

## Released source

| Item | Identity |
| --- | --- |
| Customer app | 2.0.1 (230) |
| Reviewed candidate | `9af794188fd12bc07fe32da09bdd17455790cc2f` |
| Protected squash merge, PR #121 | `fb54feab4dcaa82b0ddb3e581fbd73f4636ef720` |
| Shared candidate/merge tree | `f5581cfb6bde0ebcc8687ba83735b72daa0bfe20` |
| Delivered IPA SHA256 | `283f4413617e2878524c19e8c3cefdea3d123a064f47c524026527deb95cc1f8` |

The candidate's full hosted native suite passed **4,117 tests**, with zero
failures and 131 skips. SwiftPM passed **2,267 tests**, with zero
failures and 93 skips. Telemetry contracts, dependency review and
CodeQL completed successfully. Main's post-merge CI and CodeQL also passed.
The [UI handoff](qa/release-2.0.1-ui-handoff.md) retains the earlier failed runs,
corrections and qualifications; its pending steps are historical.

## Completed rollout

Apple approved the submitted customer build, its manual public release was
performed, and the public U.S. listing was verified at 2.0.1. The coordinated
paid-Pro switch committed on **December 3 at 9:27 a.m. Pacific**, followed by
an independent production read and the normal client's paid-plan observation.
The U.S. monthly product is **$6.99** and the annual product is **exactly $60.00**;
both approved products provide the same Pro service level.

Annual Sandbox purchase, same-owner restore, cancellation through paid-through
and expiration with the Plan screen resident were verified. The release
record preserves the provenance of unchanged historical authenticated HTTP
checks; it does not claim a new real production purchase. The accepted bounded
cache window for previously authorized copies of a user's own PDFs remains
qualified in the policy and technical records.

The temporary billing QA environment was removed after Sandbox routing returned
to the production-backed notification handler. Production auto-deployment stays
off, destructive retention remains paused and the guarded rollback is retained.
Rollback does not cancel Apple subscriptions or reverse Apple's prices.
Normal customer Build 230 and internal billing QA Build 231 are separate artifacts.
Private signing material, credentials, billing receipts, charts, handwriting,
device containers and recovery backups remain outside Git.

## Starting the next build

1. Fetch GitHub and fast-forward a clean `main`; create a new `codex/` task branch.
2. Read `AGENTS.md`, current shared project context and the relevant owner's
   checkpoint. Preserve active PRs and parked work rather than copying old trees.
3. Keep `project.yml` authoritative and retain the dependency lock. Choose the
   next version/build only after checking Apple; do not reuse a delivered number.
4. Use the existing complete CI and release gates. Ordinary builds do not enable
   API recognition or the separate RecognitionStudy research workflow.
5. Bind archive/export to the exact tested source. Git integration, signing,
   Apple delivery/review/publication, backend changes and any device update
   remain separate verified milestones.

The abandoned held 1.9.6 (210) candidate is superseded by this release, not a
pending merge. Its deadline-registration test correction is byte-identical on
released main; its old version metadata must not be merged over 2.0.1. Its
original head is retained by the release archive tag when retiring that branch.
