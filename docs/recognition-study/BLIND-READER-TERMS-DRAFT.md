# Blind-reader access terms — review package

> Parked external-reader proposal. Current owner-only review and development/training use the existing owner/tooling consent scope; see [SINGLE-REVIEWER-ENROLLMENT.md](SINGLE-REVIEWER-ENROLLMENT.md). Two independent readers and this broader draft are not prerequisites for that user-authorized route.

**DRAFT — NOT APPROVED, NOT DEPLOYED, NOT ACTIVE.** The participant-facing draft is [blind-reader-access-consent-DRAFT.txt](blind-reader-access-consent-DRAFT.txt). It is a review artifact, not a consent event, rollout request, invitation, reviewer authorization or collection clearance.

The existing presentation `personal-capture-20261202-v1` permits access by the project owner and authorized research tooling. It does not establish external human-reader permission. The new draft states the proposed additional human access explicitly. The active text, app plist, server policy, migrations and acceptance code are unchanged by this package.

## Proposed scope and decisions for review

| Item | Proposed rule |
| --- | --- |
| Participant eligibility | This draft path is limited to participants aged 18 or older who can make their own participation decision. Verify that the path applies; do not assume eligibility or use it for someone needing another person's authorization. Any other path needs separate review. |
| Participant choice | The approved presentation must explain raw-stroke contribution and restricted blind human review before an unchecked explicit authorization control is accepted. Declining leaves collection off. Installation and sign-in are separate actions. |
| Human access | A limited authorized set of music-literate readers, a blind curator, and an adjudicator may receive only the material needed for their assigned review roles. The participant must be told that readers may be people other than the project owner. |
| Blinding | Readers do not receive account identity, the prompt/intended label, model output, or other reader answers. The writer is excluded from their own independent-reader roles. Curator mapping access is restricted separately. |
| Sealed candidates | Reserve the permanent writer role privately before capture or exposure. Keep candidate handwriting and individual reader answers invisible to development agents and engineers; use an authorized blind-curation lane. A reservation remains a candidate until every admission gate passes. |
| Restricted use | No public release, cloud-vendor recognition, onward sharing, identification/contact of the writer, personal retained copies, exports, photographs or recordings of review material. Review only through the approved controlled private session. |
| Retention and withdrawal | Bind the final text to actual deployed retention. Track local research and managed review copies separately from Supabase; stop assignments and reconcile copies, transcriptions and derived datasets on withdrawal. State trained-model limits without promising automatic unlearning. |
| Historical material | This draft grants nothing for the original owner ten, earlier sessions, or any other existing capture. Any new human access requires a participant-specific, recorded consent basis covering that material; do not infer retrospective permission from a new document. |

The proposed 18-or-older restriction is a project scope choice for this draft, not a finding about any participant or a statement that this text meets every applicable requirement. The final scope must be reviewed before it is presented or activated.

## Reviewer conditions to establish before access

Each curator, reader and adjudicator needs a real, private role record that identifies the authorized person and the scope they may access. An invented reviewer identifier or a signed JSON field cannot establish a person's qualifications or independence.

Before granting access, the coordinator must record:

1. The participant-specific consent basis covering the assigned human review, bound to the exact reviewed presentation and relevant samples. Current owner/tooling consent is insufficient for arbitrary external readers.
2. The reviewer's actual music literacy, role and identity; writer exclusion; conflicts that could compromise independence; and acceptance of confidentiality, restricted use and deletion conditions.
3. A controlled private review route with role separation, minimum necessary material, no personal retained copies, and a way to end access and reconcile managed files. The current local HTML review tools alone do not prove these controls are operational.
4. Two distinct independent readers per capture, blind to prompts, model output and one another. Reader answers remain private until both submissions are complete. A disagreement requires a distinct authorized adjudicator, also independent of the writer.
5. Review-job and assignment hashes, timestamps and disposition in the private audit trail. Shared checkpoints carry only aggregate counts and opaque artifact references, never reviewer identity, individual labels or ink.

No reviewer is authorized or contacted by this package. Independent-reader count remains **0** until actual qualified, permitted reviews are completed.

## Activation checklist — separate future work

The checklist below is not permission to execute any operation. The current user scope keeps deployment, installation, account actions, acceptance and collection off.

- [ ] Review and approve the final participant text and reviewer conditions, including eligibility, intended uses, access roles, retention, withdrawal and the contact/support route presented in the final app flow.
- [ ] Decide the precise scope for any historical captures separately. Preserve old consent records and artifact hashes; do not rewrite them as accepting new terms.
- [ ] Freeze final UTF-8 presentation bytes, a final non-draft presentation ID/version and SHA-256. The current draft ID is not a production identifier and must not be enabled.
- [ ] Review the server/app acceptance contract. It must bind the participant's explicit raw-stroke **and stated human-review** authorization to the exact final presentation ID/hash, authenticated account and server-authored consent record. Update the visible checkbox/helper wording accordingly; the existing raw-stroke control must not silently gain a broader meaning.
- [ ] Prepare and review any separately authorized app/configuration and server-policy rollout. Verify exact displayed text/hash against the one enabled server presentation; preserve the existing active version until the approved transition is ready. No new policy is needed merely because a new participant exists; this draft concerns proposed broader access.
- [ ] Establish the actual controlled private reviewer route and role records. Validate writer exclusion, two-reader independence, prompt/model/answer blinding, adjudication and withdrawal/deletion handling with synthetic evidence before private ink is exposed.
- [ ] Verify donor delivery, own account, explicit acceptance, authoritative protected identity, private alias reconciliation, permanent split reservation and truthful provenance. Do not capture a bootstrap card merely to discover identity.
- [ ] Record an actual Mac readiness verdict before any bounded collection session or reader assignment. A passing local validator or approved text alone is not readiness.
- [ ] Keep strict `CorpusRecord` eligibility **false** until writer confirmation, two authorized independent reader annotations, adjudication where required, reviewed conversion, fresh consent/deletion/retention reconciliation and leakage/split gates all pass. Leave API recognition parked.

## What this package does not change

It creates no consent grant, reader role, writer reservation or corpus record. It does not deploy policy, modify the existing consent presentation, install an app, create an account, enable collection, expose a sealed candidate, train a model or operate the parked API lane.
