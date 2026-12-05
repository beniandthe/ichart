# Donor onboarding package — review before operations

> Current owner-reviewed development enrollment is described in [SINGLE-REVIEWER-ENROLLMENT.md](SINGLE-REVIEWER-ENROLLMENT.md) and [SINGLE-REVIEWER-DEVELOPMENT.md](SINGLE-REVIEWER-DEVELOPMENT.md). The user authorized one owner review for that route on December 5. The earlier external-reader proposal and sealed-candidate preference below are preserved package history; they do not impose a two-reader gate on the current development/training route. Actual participant account, consent, identity and delivery checks still apply.

Status: **source and draft review only. No deployment, installation, account action, consent acceptance, reader access or collection is enabled.**

The prospective donor will use their own iPad and reports that Recognition Study is not installed. The owner's existing iPad session is outside this package and must remain untouched. Personal names, account details, device identifiers, identity projections, alias mappings and session files belong only in restricted private storage, never this repository, chats or the agent mesh.

The package is based on the isolated RecognitionStudy research source at `1a9349a92e890554ef1b8ea30066e94516e3beba`. It adds documentation and offline preparation tools. It does not change the app, enabled policy, Edge Functions, database, model, decoder, training runner or the original ten captures. `strict_eligibility=false`, independent readers **0**, and API recognition **parked** remain mandatory.

## Reviewable parts

| Part | Artifact | What is ready / what remains open |
| --- | --- | --- |
| Own-iPad delivery | [DONOR-DELIVERY.md](DONOR-DELIVERY.md), [Apple read receipt](onboarding-package/delivery-read-receipt.json) | Private external TestFlight is the planned route. Exact Apple lookups found no visible standalone app or explicit bundle-ID record. Registration, signing, assets, archive, upload, processing, review, invitation and installation have not occurred. |
| Explicit restricted human access | [Review guide](BLIND-READER-TERMS-DRAFT.md), [participant text](blind-reader-access-consent-DRAFT.txt) | Draft explicitly covers authorized readers, curation and adjudication with blinding and withdrawal limits. It is not an enabled policy, a consent event or retrospective permission for the owner ten. |
| Private writer/split reservation | `scripts/recognition_study/donor_writer_registry.py` | Offline identity projection and private immutable registry preparation. Actual participant identity, acceptance, alias reconciliation and authorized operator evidence remain external checks. No real donor is registered. |
| Truthful session provenance | `scripts/recognition_study/donor_session_provenance.py` | Offline draft sidecar and schema/hash validation, with missing facts left null. Actual device observation, donor self-report, reviewed classification rule, build/pipeline evidence and later admission remain unverified. No real session is prepared. |

## Order after this package is reviewed

These are future review gates, not instructions to execute now.

1. Approve the participant-facing scope and actual controlled reader process. Freeze final text/version/hash and separately review the app/server acceptance path. The existing owner/tooling policy cannot silently acquire external human-reader permission. The proposed adult-only scope also needs an explicit project decision; no donor fact is assumed.
2. The release owner prepares the exact standalone TestFlight delivery route under a separate operational authorization. Bind source, signature, bundle/version/build and displayed consent configuration to the final artifact. Verify the actual donor iPad's compatibility and installed identity later. Leave the owner's iPad alone.
3. Establish the donor's own account route privately. The reviewed Study app contains email/password sign-in, not an account-creation flow. Do not borrow the owner's account, create one now or ask for credentials in chat. The donor later signs in and makes their own explicit choice under the exact approved presentation.
4. After actual acceptance, verify server-authored consent and protected writer identity using a separately authorized metadata-only read. This identity can exist before a capture. Do not collect a bootstrap card to discover it. Bind its namespaced writer hash and consent/policy hashes to the private registry, reconcile all known accounts/aliases for the same physical person, and reserve one permanent role before any capture or exposure.
5. Default the prospective donor to an **unexposed sealed-evaluation candidate**, subject to the private alias/split audit. Candidate status grants neither benchmark admission nor permission for development agents to inspect the ink or individual reader answers. Do not use this person for training or model selection while preserving that role.
6. Observe actual device/app facts and obtain the donor's own handedness/Pencil-experience answers. Keep those separate from displayed writing instructions. Record a reviewed versioned device-classification rule and capture/pipeline evidence. A null value is an unresolved gap, not a value to invent or copy from the owner.
7. Establish participant-specific human-review permission, real authorized music-literate reader identities, writer exclusion, two-reader independence, controlled private review, and a distinct adjudicator for disagreements. Current readers remain zero. A local HTML form alone does not prove access control or independence.
8. The Mac owner issues a fresh readiness verdict before a bounded collection session. Later strict admission still needs the reviewed `CorpusRecord` adapter, truthful provenance, writer confirmation, two independent annotations, adjudication where required, current consent/deletion/retention reconciliation, and leakage/duplicate/split checks. These preparation tools do not supply that adapter or clear those gates.

## Private evidence and truth boundaries

Use one canonical private registry store, backed up privately, across the research operation. Snapshot hashes and a compare-and-replace current pointer prevent stale appends inside that store; a copied or separately created store is not a global authority. Reconcile historical writer aliases and existing role assignments before reserving a person. An opaque local person UUID is a private mapping key, not proof that two accounts belong to different people.

The identity SQL generator writes a single-consent read-only query; it never executes SQL or authenticates a result. A pinned JSON digest proves byte binding only. The operator acknowledgement records an assertion that an authorized read was performed; the offline validator cannot turn a hand-written JSON document into server-authored evidence. Preserve the actual private operational receipt separately and verify it before using the registry.

All registry and sidecar outputs retain `capture_authorized=false`, `authority_authenticated_by_tool=false`, `strict_eligibility=false` and zero independent readers even when metadata is structurally complete. Recheck consent/deletion/retention at later use. The registry stores a historical reservation, not perpetual permission.

## Offline tool reference

This describes future private operation after the review gates; do not supply real participant inputs during the current package review. The tools contain no network client and never execute the generated SQL. The synthetic fixtures in `test_donor_writer_registry.py` and `test_donor_session_provenance.py` show the exact schemas without creating a real participant record.

| Command | Required private bindings | Output / refusal behavior |
| --- | --- | --- |
| `donor_writer_registry.py identity-sql` | `--request-json` containing only `consent_record_id`, `--expected-request-sha256`, `--output-dir` | New private directory with `identity-projection.sql` and query receipt. `query_executed=false`; execution needs separate operator authorization. |
| `donor_writer_registry.py create` | `--store-dir`, `--identity-json`, `--expected-identity-sha256`, opaque `--physical-person-id`, `--acknowledge-authorized-identity-read`; optional `--split-role` defaults to `sealed-evaluation` | New private store containing immutable snapshot plus registration receipt and `CURRENT` pointer. A fresh active identity projection is required, but its provenance still needs external verification. |
| `donor_writer_registry.py append` | Same bindings plus `--expected-previous-sha256` | Appends under an exclusive store lock; refuses stale heads, role collisions and already registered identity. Previous snapshots remain intact. No automatic abandoned-lock takeover. |
| `donor_session_provenance.py template` | `--registry`, exact `--registry-sha256`, `--writer-id-hash`, `--source-head`, `--output-dir` | New private `session-provenance.json` and receipt. All unobserved fields start null; copy privately before filling evidence. |
| `donor_session_provenance.py prepare` | `--registry`, `--registry-sha256`, `--session`, exact `--session-sha256`, `--output-dir` | Validates bindings and writes another new immutable sidecar/receipt. Refuses an existing output directory. |
| `donor_session_provenance.py validate` | Same pinned registry/session inputs, without output directory | Aggregate receipt only; no modification of the source sidecar. |

Keep private inputs and outputs outside Git, synced folders and cloud-backed Documents/Desktop locations. Inputs require owner-only POSIX permissions; outputs use private directories/files. On Windows, inspect actual local ACLs before supplying `--acknowledge-private-windows-acl`; that flag records an operator assertion and does not inspect or repair ACLs. Error output is content-free, and success output contains receipt metadata rather than identity values or individual content. Console history, private source projections and local operational receipts still require private handling.

Identity snapshots must be recent (15-minute age bound, with 5-minute future-clock tolerance). Device observations use a 24-hour preflight age bound. These bounds concern a current preparation check. A future historical-admission adapter needs independently preserved collection-time evidence and the correct time anchor; it must not reinterpret an old capture using today's preflight clock.

`metadata_complete` describes the sidecar's app/device, classification, self-report, instructions and pipeline fields. It excludes capture-grant and later-admission evidence, which remain separate. It does not prove that an asserted evidence hash came from an authenticated observation or reviewed classification rule, and never changes the false authorization/eligibility flags. No device-classification rule, strict adapter, reviewer-access system or global cross-machine private registry synchronization is implemented here.

## Synthetic validation and handoff

Run the dedicated synthetic unit tests from the repository root; they use generated identifiers and temporary private directories, not participant records:

```sh
python3 -m unittest discover -s scripts/recognition_study -p 'test_donor_*.py'
```

Then run the existing RecognitionStudy Python suite. Keep platform-dependent skips and unavailable Torch/CUDA evidence explicit; passing on the Mac is not Windows execution or GPU evidence. No donor download, fit, probe, account action or deployment belongs in this validation.

The original package's Mac run executed **169 tests: 152 passed, 17 skipped, zero failures/errors**. All **38 new registry/provenance tests passed**. Existing Torch/CUDA tests were skipped because those runtimes are unavailable in this interpreter. The preserved [original synthetic validation receipt](onboarding-package/synthetic-validation-mac.json) pins the original four source/test file hashes and enumerates skips. It is historical Mac test evidence only, not Windows acceptance or operational readiness. Independent source review found and verified corrections for private argument echoing and corpus-incompatible uppercase version identifiers.

### Windows audit and correction

Windows checkpoint `814cb4733db04ece8327d3e58a9fc3ef` (revision 2) audited original package commit `535cb136d0237151eb2dbfdf50aa1e6966233b87` and reported **169 tests: 155 passed, 10 errors, 4 skipped, zero failures**, including all 17 native Torch/CUDA checks passing. The package was not accepted for Windows: file flushes used read-only snapshot descriptors, and a provenance test omitted the required Windows ACL attestation. These are Windows-authored observations; Mac did not execute the Windows run.

The correction opens snapshot files with non-truncating `r+b` before `fsync`, preserving bytes and the existing flush-before-`CURRENT` ordering. A regression first reproduced `EBADF` on the old code by checking writable file descriptors before real flushes, then passed after the fix. Provenance tests now provide the required test attestation, assert the exact intended refusal, and run repository/cloud-path checks independently of POSIX permissions or symlink capability. Private ACL enforcement remains intact.

The corrected Mac suite ran **172 tests: 155 passed, 17 skipped, zero failures/errors**; all **41 donor-tool tests passed**. The separate [correction validation receipt](onboarding-package/synthetic-validation-mac-windows-fix.json) pins the corrected source/test hashes. The original receipt remains unchanged. A fresh native Windows run of this corrected source is still required before Windows acceptance. No old orphan snapshots are deleted or silently repaired; failed publication and recovery boundaries remain explicit.

Windows Gemini's next permitted work is read-only source review and native execution of synthetic tests at the exact published package commit. It should publish only aggregate counts, platform limitations and source/artifact hashes, then return findings to the Mac. It must not instantiate a real registry, fetch donor ink, run predictions or train. Only a fresh recipient-authored acknowledgement proves the handoff was read; syncing a queued message does not start an idle chat.
