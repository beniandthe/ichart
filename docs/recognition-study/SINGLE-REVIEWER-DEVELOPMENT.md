# Single-reviewer development and training

The project owner explicitly selected a single-reviewer process for new donor development data on December 5, 2026. One actual owner annotation is sufficient for this path. Two other reviewers are not required. The existing strict benchmark contract and historical artifacts remain intact; they do not govern admission to this separate development path.

`prepare_single_reviewer_development.py` prepares private, per-writer batches of 1–10 captures under schema `single-reviewer-study-development-v1`. Its labels are **single-human-review-with-recorded-exposure**, not independently established ground truth. Successful preparation records `reviewer_count=1`, `independent_human_reader_count=0`, `independent_ground_truth=false`, and `strict_eligibility=false`. These are distinct meanings: an actual owner review occurred, but no strict independent-reader qualification is claimed.

## Practical workflow

1. Each contributor uses their own account, explicitly accepts the applicable in-app raw-stroke study presentation, and has a separate protected writer identity. Interest relayed by the coordinator is not the participant's recorded acceptance. The owner/tooling-only policy must actually cover the intended use; do not infer third-party reader permission or silently activate the inactive broader-reader draft.
2. Before capture, privately reconcile the physical person's known aliases/accounts and reserve `development` using the private writer registry. A sealed-evaluation or calibration reservation cannot enter this preparation path. A different device or a new account does not establish a different physical writer.
3. Record the real session metadata and donor self-report privately. Unknown fields remain null. For this experimental path, missing strict-benchmark classification/admission fields are not fabricated and do not create a second-reader gate. Captures retain their signed actual app/context/surface metadata.
4. Fetch and stage one private batch under its own fresh consent/deletion/retention receipt. Keep the original export and exact staging manifest immutable. The separate donor writer-confirmation form records authorship, prompt-match confirmation and their own handedness/Pencil-experience answers; this is not an extra independent reviewer.
5. Prepare and use the **single-reviewer form** below. The real project owner reviews the visible handwriting and records full canonical chord notation. The form asks whether the owner has seen prompts or model predictions. Both yes and no are allowed; the tool never manufactures a blind-review declaration. A readable annotation can differ from the prompted intention, and it remains the owner's annotation rather than being silently replaced by the prompt. The form retains explicit uncertainty in the private export. Preparation refuses a batch containing uncertain or missing annotations; the coordinator must separately establish an explicitly bound readable-only batch before training. Do not guess, silently drop/rebind answers, or convert uncertainty into negative examples.
6. Obtain a new separately trusted fresh export and stage it. Run `prepare` with the immutable original bindings, actual writer/owner review bytes, private registry/session pins and the development acknowledgement. It revalidates received/active/withdrawal/deletion/retention status, unchanged capture/packet/envelope/grant/consent identities and non-regressing consent epochs.
7. Use the separately named `train_single_reviewer_development.py` runner for a later authorized bounded experiment. It must validate the prepared bundle and obtain another **new post-preparation** consent snapshot before fitting/resuming. The owner-confirmed and strict corpus runners must refuse this distinct schema. Preparing files does not start a fit, evaluate a model, calibrate acceptance, promote weights, enable an API, or authorize shipping.

## Commands and API

All paths below denote restricted local paths, outside Git, cloud-synced folders and ordinary Documents/Desktop locations. Configure the browser to ask where to save and select that protected private directory. On Windows, inspect real ACLs before asserting `--acknowledge-private-windows-acl`; the flag does not inspect or fix them. Private POSIX inputs require owner-only permissions. New outputs refuse overwrites and input overlap. Console errors contain a fixed refusal; successful output contains counts and artifact hashes rather than identities, labels or paths.

| Command | Inputs | Output |
| --- | --- | --- |
| `review-form` | `--batch-dir`, `--export-path`, `--manifest-sha256`, `--capture-set-sha256`, `--output-dir` | New private `single-review.html`, exact review-job bindings and a form receipt. No review is recorded by generating a form. |
| `prepare` | Original/fresh batch+export+manifest bindings, writer review+SHA, single reviewer review+SHA, reviewer ID hash, registry+SHA, session+SHA, output directory, `--expected-count`, `--acknowledge-single-reviewer-development-only` | Immutable private features, exact review/registry/session evidence, protocol, new manifest and preparation receipt. |
| `validate` | `--prepared-dir`, `--manifest-sha256` | Integrity readback receipt. No fresh server read, review or continuing consent authorization. |
| `train_single_reviewer_development.py` | Same 15 original/writer/reviewer/fresh/registry/session bindings as `verify_inputs`, plus `--reviewer-id-hash`, `--prepared-dir`, `--expected-manifest-sha256`, `--expected-source-head`, `--output-dir`, the development acknowledgement, and actual Windows ACL acknowledgement where applicable | Separately authorized bounded development fit. Defaults are 1 epoch, seed 17, CPU; `--epochs` is capped at 10, `--device` is `cpu` or `cuda`, and per-writer count is 1–10. Existing checkpoints are not loaded. |

Use `--help` on each command for exact flag names. A private coordinator associates the stable reviewer hash with the actual owner; do not invent reviewer identities or reuse a donor's writer hash as another person. The tool validates declared structure and exact bytes, not the underlying human identity or server authenticity.

Python APIs for the separately named runner:

```python
records, packets, writer, reviewer, bindings = verify_inputs(
    original_batch_dir, original_export, original_manifest_sha256,
    capture_set_sha256, writer_review_path, writer_review_sha256,
    reviewer_review_path, reviewer_review_sha256, fresh_batch_dir,
    fresh_export, fresh_manifest_sha256, registry_path, registry_sha256,
    session_path, session_sha256,
    reviewer_id_hash=private_reviewer_hash,
    expected_count=actual_batch_count,
    acknowledge_single_reviewer_development_only=True,
    windows_acl_reviewed=actual_windows_acl_review,
)
manifest, rows, feature_bytes = validate_prepared(
    prepared_dir, expected_manifest_sha256,
    windows_acl_reviewed=actual_windows_acl_review,
)
```

The `bindings` dictionary extends the existing original/fresh export bindings with `reviewer_review_sha256`, `reviewer_id_hash`, `registry_sha256` and `session_sha256`. Rows retain the standard capture/writer/development split, complete chord targets, active-head masks and trajectory/raster tensor references, with `reviewer_evidence` for the single annotation. Positive-only data does not supervise the acceptance/validity or kind heads.

The training command requires a **third authorization snapshot**, strictly newer than the preparation's fresh snapshot and strictly after `manifest.prepared_at`, with unchanged immutable capture/review/registry/session pins. It re-encodes the trusted original packets before computation, preserves disabled heads and records single-reviewer supervision. Preparing or publishing this source does not authorize a real-donor fit.

`validate_prepared` checks the supplied private bundle's internal bindings and integrity; it does not authenticate an arbitrary rebuilt manifest supplied by its author. Before any model computation, the runner must use `verify_inputs`' trusted original packets, re-encode the trajectory/raster features, and compare those exact bytes with the prepared cache. It must also match prepared source metadata and review labels to those freshly verified original inputs. The stored packet digest alone cannot establish that a replacement feature tensor was derived from that packet.

The pinned session sidecar is validated at its original `created_at` preflight time, before the original source snapshot. Its observation-age rule is not reinterpreted as a rolling expiry of old valid captures. Actual current authorization comes from the separate fresh trusted capture export. Unknown metadata stays unknown, and neither a matching JSON hash nor a complete sidecar authenticates operational claims.

The adapter enforces `writer.reserved_at <= session.created_at <= original export snapshot`. That proves consistency of the declared pre-export sequence, not independently observed pre-capture chronology. Actual reservation and session preparation before collecting a card remain operational checks against the trusted capture/grant timing; do not describe a backfilled sidecar as observed pre-capture evidence.

## Verification and limits

Run the synthetic preparer suite:

```sh
python3 -m unittest discover -s scripts/recognition_study -p 'test_prepare_single_reviewer_development.py'
```

It covers one-review sufficiency, explicit exposure, reviewer identity binding, writer confirmation, uncertain annotation refusal, exact review/source hashes, development-role isolation, registry/session/consent pins, current authorization, repacked tamper refusal, private paths/permissions/symlinks, local form privacy and content-free CLI behavior. Windows native execution remains separate evidence from a Mac pass.

This change does not itself record a real review, register a donor, accept consent, collect ink, deploy policy, create an account, install an app, fetch private data, run training, or revive parked API recognition. The current operational and device gates remain the Mac owner's responsibility. The original ten owner examples and their research receipts are not relabeled or overwritten by this workflow.
