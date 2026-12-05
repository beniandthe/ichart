# Single-reviewer development enrollment

Status: **concrete source and enrollment plan; no participant has been enrolled by this document.** The user chose owner review for practical development/training and removed the requirement for two reviewers on that route. Record one actual owner review honestly. Do not fabricate a second reviewer, claim independent ground truth, or relabel development performance as a held-writer benchmark.

## Reuse the existing owner/tooling consent scope

The primary route uses the existing personal-capture presentation. It already explicitly permits the project owner and authorized research tooling to label, prepare datasets, train and evaluate offline on the project's Mac and Windows research machines. Adding a donor or using one owner reviewer does not require broadening that stated access to external readers.

| Binding | Source contract |
| --- | --- |
| Presentation ID | `personal-capture-20261202-v1` |
| Presentation SHA-256 | `d01068013dd36981c0305f9c8f3961ce1f52426f9e645f03a53a4a5dd4d8d3a3` |
| Exact presentation bytes | [personal-capture-consent-v1.txt](personal-capture-consent-v1.txt), matched to the embedded collection configuration |
| Scope | `chord-recognition-research-v1` |
| Consent authority | Authenticated account; `server-authored-v1` consent and server-issued protected writer identity |
| Explicit app choice | Initially-off authorization checkbox, then `Accept & Enable Study` |
| Contact route | `support@useichart.com`, already used by `IChartLegalLinks` for deletion support |

Before actual enrollment, refresh the enabled server ID, text bytes and hash and compare them with the exact delivered app configuration. Source inspection is not a current production check. If the live contract differs, stop the enrollment attempt and resolve the exact mismatch. Do not enable a new policy merely to add a donor, weaken the hash comparison, or reuse the owner's prior consent for another person.

This metadata-only read can verify the enabled policy contract without reading accounts, participant records or captures. It is a query for the separately authorized operator, not an action executed by this document:

```sql
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT presentation_id,
       presentation_sha256,
       encode(extensions.digest(presentation_artifact, 'sha256'), 'hex')
           AS actual_artifact_sha256,
       consent_document_url,
       scope,
       consent_ledger_version,
       consent_text_version,
       privacy_notice_version,
       data_use_policy_version,
       retention_policy_version,
       raw_stroke_donation_required,
       enabled
FROM private.recognition_study_consent_policy_presentations
WHERE enabled;
COMMIT;
```

Compare exact presentation bytes privately as well as checking these digests. A valid hash checks binding; it does not prove participant acceptance or authorize broader access.

The earlier [blind-reader draft](BLIND-READER-TERMS-DRAFT.md) proposed external readers, curation and adjudication. Those additional access roles are not needed for this owner-only development route and remain parked. The optional [single-reviewer revision](single-reviewer-development-consent-v1.txt) is also parked; it is a possible future wording/retention revision, not the current presentation or an onboarding prerequisite.

## Consent and account binding

The existing acceptance request carries the exact presentation ID/hash and `explicitRawStrokeDonationAuthorization=true`. The server binds the acceptance to `auth.uid()`, hashes the acceptance/consent artifact, and creates or finds the protected writer identity. There is no separate human-review boolean in this version of the wire/SQL contract. The existing presentation already names owner labeling and training, so this route does not silently add another access category to the raw-stroke checkbox.

The current checkbox can retain its binding to the stated uses. A clearer helper may say: **"The project owner reviews and labels the cards you submit for offline development and training. Creating an account or signing in does not enable the study."** An equivalent explicit checkbox can name raw-stroke contribution, owner review and offline development; it must remain initially off. Preserve the exact policy comparison before accepting and do not automatically accept, request a pass or submit a sample after signup.

Each donor uses their own account and chooses whether to accept. The project owner's report that volunteers agreed establishes interest; it is not a server-authored consent event. A new account must be created by its participant through the reviewed signup/confirmation flow, not by sharing another person's credentials. If an iPad is shared, complete or explicitly preserve the current person's unsent ink before sign-out, and verify the next account before opening a writing pass. Saved pending uploads remain bound to their original account.

Build 56 adds **Create Account** to the standalone app. A successful request leaves the study signed out; the participant checks any confirmation email and explicitly signs in. Signup never enables the study. The separate **Delete iChart Account** flow is for deleting the entire shared iChart account, not just withdrawing from research. It requires a verified never-enrolled or withdrawn study state, an empty known queue, exact typed confirmation, current password and same-account verification. Study withdrawal remains a separate choice. No account creation, deletion or acceptance was performed by source validation.

## Before the first card

1. Verify the actual standalone bundle/version/build, donor device compatibility and the exact displayed consent presentation. The delivery route and installation remain separately verified operations; the main iChart app is not the standalone Study app.
2. The donor signs in with their own account and, after reading the enabled presentation, makes the initially-off authorization choice and taps `Accept & Enable Study`. The operator must not accept for the donor.
3. Obtain an authorized, metadata-only identity/consent projection before a capture. Verify its current active status, artifact hashes, policy binding and account/protected-writer binding. Do not collect a bootstrap card merely to discover identity.
4. Reconcile known physical-person aliases and accounts privately. Derive the writer hash from the established protected identity namespace and reserve **development** before capture or exposure. A distinct account or opaque UUID does not prove a distinct physical person. A person used for training/development cannot also become an untouched sealed-evaluation writer.
5. Record truthful observed device/app/pipeline facts and the donor's own handedness/Pencil-experience answers in private session provenance. Keep displayed instructions distinct from observations; leave unknown facts unresolved.
6. Verify the current account and a fresh signed pass, then conduct the separately authorized bounded capture session. Verify local persistence and server receipt using technical metadata. Keep raw cards and labels local and outside Git, chats and the mesh.

Neither signup success nor a consent/registry JSON digest alone is readiness. Actual participant acceptance and the authenticated metadata read remain external operational evidence. The registry/provenance tools retain false capture/strict-eligibility flags and do not issue operational authorization.

## One owner review is sufficient for this development route

Use a private review job bound to exact capture/packet/envelope/grant and current consent hashes. Keep the donor's own-writing/prompt-match confirmation separate from the owner's actual transcription and disposition. Prefer the tool's prompt/prediction-hidden review surface when transcribing and record the actual view and evidence used. Do not assert blinding that did not occur. Unreadable or unreviewed cards remain excluded from a labeled development batch; a prompt/transcription difference is retained explicitly as a reviewed development label.

The preparer must bind the real owner reviewer, exact review artifact and source captures; require the declared development reservation and fresh consent/deletion/retention reconciliation; and refuse a sealed-evaluation role. The owner's canonical transcription can differ from the displayed prompt; retain both the donor's confirmation and the actual review rather than replacing the review answer with the prompt. Unreadable or unreviewed cards are excluded. Training uses only the separately validated development format. Preserve `strict_eligibility=false`, truthful single-review provenance and no claim of independent benchmark accuracy. The existing strict `CorpusRecord` contract and historical results are preserved; their two-reader benchmark rule is not a gate on the new single-review development path.

No review has been performed by this document. Reviewer counts stay at zero until actual reviews are recorded. No model fit, sample fetch, reader access, account action, acceptance or capture is executed by these instructions. API recognition stays parked.

## Local source validation

The complete Study Simulator suite passed **178 tests with zero failures/skips**. The Python suite ran **212 tests: 193 passed, 19 optional Torch/CUDA checks skipped, zero failures/errors**. The unsigned Release archive for `RecognitionStudy` 1.2.2 (56) succeeded and contains the exact active consent digest, compiled Study assets and privacy manifest. See [native app validation](single-reviewer-app-local-validation.json) and [Python synthetic validation](single-reviewer-mac-synthetic-validation.json). These checks do not certify signing, TestFlight availability, email delivery, participant acceptance or physical capture. Native Windows execution of the new single-reviewer runner remains a receiving-machine check.

## Private retention operations

The current presentation requires the owner to reconcile downloaded copies separately from server purge. For this intake, use the stricter operating rule that raw-card copies and linked card-level labels/review data must be removed when no longer needed and no later than the original server capture's 12-month retention deadline; exporting a card does not reset that deadline. Record the source retention deadline, private-copy locations and deletion disposition in a private inventory. Reconcile that inventory on intake, before training use, on withdrawal and at expiry. Restrict retained audit metadata to the minimum needed to demonstrate consent, role and deletion history.

This rule is an operator obligation, not a claim that current sidecar validation or the server job deletes local files automatically. Verify the actual private-copy workflow before promising an automated local deletion service. Support/withdrawal requests go through the app or `support@useichart.com`; never request a password, card image or raw trajectory in a shared handoff.

## Optional future presentation revision — not required now

The parked text proposes `single-reviewer-development-20261205-v1`. Its exact byte hash is recorded in the source handoff after validation; any edit requires a new hash and review. No active plist, policy, consent record or migration is changed by this package.

If a later explicit task adopts that revision, the SQL contract requires exact `presentation_id`, unique `presentation_sha256`, byte-exact `presentation_artifact`, a verified HTTPS `consent_document_url`, fixed research `scope`, valid ledger/text/privacy/data-use/retention version identifiers, `raw_stroke_donation_required=true`, and an explicit enabled transition. Prepare that transition as a separately reviewed migration, not ad hoc account/consent writes. Keep the ledger version compatible; pin the other version meanings to actual reviewed documents and behavior, including any stricter local retention promise.

There is a unique partial index allowing only one globally enabled policy. A later transition must compare the expected old ID/hash and switch enabled rows atomically while preserving all historical policy bytes and consent artifacts. Existing active consent cannot simply be replaced by accepting another presentation: the accept function rejects a second active consent for the same account. Do not auto-withdraw existing participants, rewrite old consent as new acceptance, or make the current owner's session a migration test. Old binaries and pending uploads need their own compatibility/preservation plan before any such transition.
