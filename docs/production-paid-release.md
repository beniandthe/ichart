# iChart 2.0 (227) — December 1 release preparation

> Historical preparation record. The coordinated rollout completed on December
> 3, 2026 with public **2.0.1 (230)**. Use the
> [2.0.1 closeout](release-2.0.1-2026-12-03.md) and
> [current project state](project-state.md) before starting new release work.


This is a preparation record, not production activation approval or a delivery
receipt. The target is **December 1, 2026 at 09:00 America/Los_Angeles (PST),
17:00 UTC**, selected by the owner on November 27. Keep public free Pro ON until
the final reviewed cutover. Reaching that time does not activate anything.

## Current source and selected package

The selected preparation identity is **2.0 (227)**. It supersedes the held
1.9.6 (210) distribution proposal and the earlier 1.9.4 production/QA candidate
pairs. Retain those artifacts and receipts as historical evidence; do not relabel
an old archive or use its test receipts to certify this candidate. Selecting 227
in source is not an Apple reservation or a completed upload.

The cumulative app-fix delivery is
`0c6afeef4614a053d23a35fe733f5908b78dfb6e`. Its exact native-tested application
head is separately `1680c7253fb2d9057d5a5369ed9e58cb89a7110c`; the final delivery
commit changes three QA documents only. At receipt, all 1,470 recorded delivery
build inputs matched the tested Build 226 input manifest. The generated Xcode
project is one of those file inputs; 1,469 inputs are also tracked at the tested Git head. The new
2.0 identity and any integration changes require new source and artifact pins.

This source includes the earlier Build 200–205 PDF, measure/layout, spelling and
mixed-writing fixes, followed by the cumulative app-readiness work through
Build 226. The full 205-to-226 delta spans 137 files; the latest 22 post-parking
commits are only a subset. Reconcile current GitHub ancestry and the held
paid-plan changes in the owned release checkout. Do not blanket-merge an old app
tree or apply every checkpoint again on top of the delivery head.
See [the verified docket handoff](qa/release-2.0-verified-docket-handoff-20261130.md)
for the exact checkpoint chain and evidence.

Build 226 remains a development-signed **1.9.5 (226)** device artifact, with
479 selected native tests and three additional actual-system-largest-text checks
passing. It is not a signed 2.0 distribution artifact. The user's latest
acceptance closes Guides/How To; preserve the older physical Pencil, rapid
writing, watchdog, annotation and ending-control qualifications, including the
qualified FIX-050 compositor/late-ink claim. The native summary records one
publishing-during-view-update warning in unchanged `LeadSheetCanvasHostView.swift`.
Neither that warning nor missing independent physical acceptance establishes a
new failed test. The combined 2.0 head still needs its own CI, paired paid/free
native validation, archive/export and distribution verification.

Both Debug and Release return no cloud reader. API recognition remains parked
at `91daa34e27557ebc3ec82d9993e2e8fcad8f4851`; the release must not restore its
provider or enable its budget or grants. The research workers remain hosted
ACTIVE, with their provider calls guarded by the disabled budget; parked does
not mean removed. Do not redeploy or invoke them for this release. Preserve the mixed Documents checkout,
checkpoint refs, private backups and original handwriting.

## Latest release-owner observations

These are dated readbacks, not continuing guarantees. Refresh the applicable
surface before the next release or cutover action.

| Surface | Latest recorded state | Remaining boundary |
| --- | --- | --- |
| Apple versions, November 30 at 21:17–21:18 PST / December 1 at 05:17–05:18 UTC | Owner-approved normal **1.9.5 (205)** is **Ready for Distribution**; a separate **2.0** version is **Prepare for Submission**, with manual release selected | 2.0 has no uploaded candidate or submitted new copy; its review and release remain held |
| Apple uploads at the same readback | 209, 207 and 205 Complete; no 210-or-higher upload visible | Recheck before uploading the selected 227 artifact |
| Production products at that readback | Monthly and annual Approved, both level 1 | Preserve equal Pro service levels and recheck fetched prices |
| Approved U.S. schedules | Monthly $7.99 → $6.99 and annual $64.99 → **exactly $60.00**, starting December 1; higher existing prices are not preserved | Decreases affect renewal pricing; other storefronts stay unchanged; Apple's date does not guarantee a 09:00 price switch |
| Billing Grace Period | UI offers Set Up Billing Grace Period | Keep it off; existing grace entitlements still require full-service handling |
| Production database | 47 migration-history rows: the reviewed 45-row compatibility history plus two subsequently parked API-research migrations; original free flag TRUE, paid policy FALSE, `free_beta` revision 1 | The old exact-45 history predicate is no longer a current pass; the other 27 old Stage05 checks passed. Review the actual history rather than deleting or reapplying rows |
| Parked API controls | App factory returns no cloud reader; API budget FALSE and grants 0 | Do not resume API recognition or deploy its workers |
| Production automation, December 1 at 05:21:34 UTC | Authenticated Mac dashboard: Deploy to production OFF, automatic branching OFF, limit0 and Save disabled | No setting changed; refresh before merge or cutover as needed |
| Completed isolated QA | Temporary QA branch deleted, QA Builds 207/209 expired and Sandbox notification routing restored, according to retained closure receipts | Do not revive the old endpoint or treat those billing results as new-candidate proof |

`project.yml` keeps the normal free-beta defaults. A separately generated and
verified production-paid Release project enables `ICHART_PAID_SUBSCRIPTION`
only for the iChart target. No staging or local-QA conditions, personal models,
private fixtures, credentials or debug payloads belong in the distribution app.
Keep the existing strict public-beta verifier intact; its normal 1.9.5 (205)
artifact lane is separate and does not certify this paid candidate. Use the
separate paid validation and packaging procedures for this artifact.

**Hold paid distribution pending coordinated validation.** The earlier static
paid candidate selected paid gates immediately and skipped beta reconciliation;
its retained signed archives are prior attempts, not final artifacts. The
coordinated production client uses the authenticated runtime phase described in
[the coordination procedure](paid-rollout-coordination.md). Its library gates,
Plan, Upgrade, How To and fresh checkout admission must agree on the phase.
Missing or unsupported status blocks checkout without deleting saved work.
Only same-head native evidence and the separately verified installed backend can
establish preactivation safety. Do not assign an unverified candidate to an
automatic TestFlight group, install or publish it. Artifact integrity and
delivery authorization remain separate.

## Historical readback on November 27

This table preserves the earlier baseline and decisions. The dated observations
above supersede it where stated; do not treat its absent migrations, unscheduled
prices, service levels or active QA branch as current.

| Surface | Observed state | Required before cutover |
| --- | --- | --- |
| Supabase free access | Free Pro enabled; deferred paid migrations absent | Preserve free access until final reviewed sequence |
| GitHub integration | Deploy to production OFF; automatic branching OFF | Keep both OFF; deploy reviewed backend changes explicitly |
| Temporary backend | Owner approved a new data-less QA branch and teardown; `yiuxduqhhbucsmooevxz` was created November 27 at 19:52 UTC | Verify its schema, disable inherited scheduled jobs, and use only synthetic QA data; restore any separately approved Sandbox routing before teardown |
| App Store products | Both production products Approved | Recheck availability, metadata and fetched prices |
| US monthly | $7.99; no upcoming change | Reviewed $6.99 schedule |
| US annual | $64.99; no upcoming change | Reviewed exactly $60.00 schedule; no $59.99 substitution |
| Production service levels | Monthly level 1; annual level 2 | Review putting both at the same Pro level before changing crossgrade behavior |
| Billing Grace Period | UI offers Set Up Billing Grace Period | Preserve unconfigured; inspect any existing grace entitlements |
| Agreements | Free and Paid Apps Agreements Active; payment/tax status Active | Recheck without changing legal or payment details |
| Notifications | Production and Sandbox URLs both point to production notification handler | Preserve routing; verify deployed code, permissions and Apple-verified processing |
| Advance pricing notice | Initially NULL; owner-approved notice `paid-plans-2026-12-01-v1` published November 27 and verified at 10:06 a.m. PST | Verify notice availability; do not claim every user has seen or acknowledged it |

Existing production grace entitlement counts were zero. The absence of current
grace does not authorize enabling grace with a partial-service policy. The beta
notice acknowledgement is stored locally per account/iPad; there is no server
acknowledgement count proving that every user has read a notice.

The approved 752-character notice distinguished future iChart 2.0/offline
recognition plans from the then-current 1.9.4 release preparation. The alert
publication preceded the later coordinated candidate and build-number allocation.
Its publication changed only the four notice fields. Live readback confirmed the exact body, free Pro
still enabled, paid policy still absent, and the beta RPC returning notice fields.
The ending timestamp remains informational. No prices, billing, build delivery or
paid activation changed. Installed clients append their existing fixed footer;
changing that footer in a draft does not change those installed clients.

The production product IDs remain `com.ichart.app.pro.monthly` and
`com.ichart.app.pro.annual`. Source targets are 699 and 6000 US cents. Product
labels use Apple's fetched localized prices. The source change does not
change Apple's catalog, existing customers' bills, or foreign storefronts.
Price decreases on existing subscriptions affect renewal pricing. The owner
subsequently approved and applied the U.S. schedules recorded above; refresh
their actual status rather than applying them again. See [Apple's subscription pricing guide](https://developer.apple.com/help/app-store-connect/manage-subscriptions/manage-pricing-for-auto-renewable-subscriptions).

A later November 27 read-only preview confirmed that **$60.00** is an available
US price point for the actual production annual product under **See Additional
Prices**. The preview was cancelled without choosing a price or date and without
saving a schedule. This proves availability of the exact target, not live pricing.

## Review-access clarification and isolated QA

The owner approved sending the exact prepared review-access question. Apple
Developer Support accepted it under **case 103026634749** on November 27 through
App Review → Other App Review questions. It explains that ordinary production
review access remains in the free phase, with purchase controls and PDF/setlist
cloud unavailable, and asks whether clearly labeled isolated evidence is
sufficient or direct access in the submitted binary is required. The last retained
case readback contains only the automatic acknowledgement; refresh the response
before claiming Apple's acceptance of that arrangement. Normal 1.9.5 (205) was
separately approved and publicly released, reaching Ready for Distribution. That approval does not
establish approval of a new paid 2.0 review arrangement. Do not create a hidden
reviewer override or activate customers to resolve this question.

The earlier isolated QA branch was authorized at $0.01344/hour plus normal
storage/usage charges and removed after verification. Its retained source,
artifact and billing receipts describe that exact QA environment. Builds 207/209
are expired and Sandbox routing was restored; no current staging environment is
established by those records. Do not revive the deleted endpoint. A new billable
branch, new app-wide temporary Sandbox route or purchase-history reset needs its
own concrete approval. The final 2.0 candidate still needs source-bound validation
and the required live access/billing evidence; historical QA is not a substitute.

## Access and saved-content requirements

Both chart styles and core writing/editing/export remain Free. Basic's
three-chart cap applies to new creation and duplication. It must not delete
existing charts, lock editing above the cap, or require selecting three charts
before saved content opens. Existing Projects remain visible and read-only;
their charts remain editable and exportable. Preserve original ink, applied
Pro fonts, converted charts, downloaded/original PDFs and local setlists after
downgrade, expiry, unavailable billing, restore, relaunch and reopening.

Phase caching and paid billing verification are separate. The coordinated client
retains the existing strict billing-unavailable policy: an ownerless paid value
from archived chart JSON is not current-account proof after restart. New Pro
creation/tools can require renewed owner-bound verification, while the saved-work
rights above remain intact. This preparation does not add an offline paid
billing-authority cache. Unknown phase uses a nonmodal checking state.

No billing change creates an iPad data migration. Do not re-enable the older
destructive retention/pruning workflow as part of this rollout. Keep the
historical retention worker paused while its obsolete locking/deletion behavior
is separately reviewed. Explicit account deletion is a separate user action.

The current grace policy pauses cloud and some Forum/PDF-setlist services.
Do not enable Apple's Billing Grace Period with this policy. Apple requires
continued service during enabled billing grace; if existing customers are
already in grace, resolve full-service handling before launch even when new
grace is disabled. See [Apple's billing grace guide](https://developer.apple.com/help/app-store-connect/manage-subscriptions/enable-billing-grace-period-for-auto-renewable-subscriptions).

## Required verification

1. Review the combined source and keep the cumulative 205–226 fixes and intended
   paid-plan changes represented, preserving the handoff's acceptance
   qualifications and excluding parked API work.
   Pass exact-head PR SwiftPM, Simulator, CodeQL analysis/upload, dependency
   review and backend contract checks. Do not count skipped or zero-selected
   test jobs as execution.
2. Run the dedicated production-paid Release tests with paid conditions on the
   app and test targets only. Exercise real paid `.current`, catalog, public
   namespace, backend routing, Basic/active/expired/unavailable behavior and
   existing chart/ink/Project/font/PDF/setlist persistence tests. Normal free CI
   must retain its strict free-beta assertions.
3. Archive/export the exact committed source using Apple Distribution and the
   current App Store profile. Verify optimized native compiler evidence, source
   and project pins, normal production backend/public auth namespace, no local
   QA/staging/Debug conditions, signatures, active entitlements, profile expiry,
   arm64/dSYM agreement, export changes and final IPA hash. Retain the held
   release-policy receipt; this is not a TestFlight processing receipt.
4. Compare the actual 47-row history and deployed workers with the approved
   compatibility deployment and subsequent parked-research records. The approved
   three-worker/five-migration deployment is complete; do not rerun it or
   blanket-push migrations. Verify owner isolation, verified Apple authority,
   notification idempotence, access and paused destructive retention using the
   current source and live readbacks. Any new backend change needs separate
   concrete approval; source integration does not authorize it.
5. Complete monthly and annual purchase, restore, renewal cancellation through
   paid-through, expiry and re-upgrade evidence for the final policy. Historical
   207/209 QA is separate evidence: preserve its exact observed cases and close
   any annual-expiry or new-candidate coverage gap rather than assuming coverage.
   Sandbox does not prove that a production customer has been billed correctly.
6. Verify the user-approved bounded legacy compatibility: strictly verified
   paid owners retain old local Pro gates without rewriting beta membership or
   billing; expired or unverified owners do not. New clients consume truthful
   phase status, and server service authority must never consume compatibility
   JSON. Older free builds retain **Pro — Free** labels and lack modern paid
   controls until updated. Include these limits and the update path in final
   approval; the bridge does not make old binaries complete paid clients.
7. Review the actual Apple price schedules, equal service levels, metadata,
   review notes and manual release controls before any Apple changes/submission.
   State explicitly which customers and renewals change. A desired date is not
   a guarantee of Apple's review or propagation time.

## Cutover review and rollback

Prepare a private packet containing the immutable source/CI receipts, separate
paid test and packaging receipts, live aggregate backend readbacks, exact
ordered migration/function changes and rollback SQL, Apple catalog changes and
renewal effects, reviewer instructions, and unresolved gates. Obtain final
production approval on that concrete packet. No automatic activation task is
created by this preparation.

Use the reviewed paid-feature policy control; do not infer that the legacy free
flag is the paid activation switch. Read its deployed definition and effective
access result before changing anything. Retention suppression and old clients
can depend on the legacy flag staying true. Verify the current production
policy, routing and access after each separately authorized change.

If access, billing or preservation checks fail, stop distribution and restore
the reviewed free-access policy. Leave source work recoverable, retain paid
transaction/notification records, and leave destructive retention paused. Do
not cancel customers' Apple subscriptions, refund, delete content, reverse
schema blindly, restore an old iPad writer or change live prices as an implicit
rollback. Each affected surface needs its own verified rollback action.

Coordinated rollback must advance the protected policy revision and return the
compatible client to the real beta policy, preserving voluntary Basic choices
and billing truth. Verify it in an existing Plan/Upgrade view and before a new
checkout; a database readback alone is not client proof. Disconnected clients
converge on their next successful refresh. Earlier static-paid binaries require
an update and remain outside the remote rollback guarantee. Restore, Manage and
accepted transaction verification continue through rollback; already opened
Apple sheets and completed charges cannot be undone by an access flag.

No new physical iPad install or restart is authorized here. The latest verified
device artifact is development **1.9.5 (226)** with newer saved data. A later
direct or automatic TestFlight update requires fresh saved-work confirmation, two stopped-app
backups, saved-format compatibility and post-install/relaunch preservation
checks. Do not complete the superseded Build 199 installation request.
