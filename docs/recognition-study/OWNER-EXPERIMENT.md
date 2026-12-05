# Owner-confirmed offline development experiment

This is a separately versioned research path for the owner's new study cards when independent readers are unavailable. It uses real per-card owner confirmations as **participant-confirmed intent with a self-assessed match**. It does not call those assertions independent ground truth or turn the cards into qualified `CorpusRecord` rows.

The existing independent-reader, corpus, calibration, sealed-evaluation and promotion validators are unchanged. Their normal model-role requirements still apply. The new schema is `owner-confirmed-study-development-v1`; its only assigned role is single-writer development. All original staging eligibility flags remain false. No independent writer or negative/no-read supervision is created.

The accepted [personal capture consent](personal-capture-consent-v1.txt) describes owner-local Mac/Windows labeling, dataset preparation and offline model research. This tool does not expand that consent to other people, old engineering captures, cloud recognition, production use or automatic model promotion. API recognition remains parked.

## Required private inputs

Preserve the original private fetch and [whole-chord writer review](PC-REVIEW.md). Every selected card must have an actual canonical owner-entered chord, ownership confirmation, self-assessed prompt match and review timestamp. The label must equal the original signed prompt. Participant facts must have been supplied locally. Missing reviews, ambiguities, technical failures, mismatches and unreadable/negative outcomes block this positive-card preparation; they are not silently dropped or relabeled.

Use exact expected hashes from trusted receipts for:

- the original staging manifest and immutable capture set;
- the actual writer review file;
- a **new, independently fetched staging manifest/export** of that same capture set using this PC's own authenticated CLI path.

The original batch/export anchors the writer sidecar. Fresh exports have different snapshot-dependent row hashes; never rewrite the original annotation binding to the new row hash. The adapter matches exact capture, packet, envelope, grant, writer, consent-record/digest and policy-presentation bindings, plus nondecreasing consent watermarks. A changed writer identity or replacement capture set is refused.

The fresh export must be no older than **15 minutes** at preparation or fitting, with at most five minutes of future clock skew. The adapter also rechecks every fresh raw-export row at the current time for active consent, received/undeleted data, grant/ticket validity, withdrawal and retention. This is a hash-bound **point-in-time snapshot**, not an ongoing consent lease. The offline adapter does not itself query the database or authenticate an arbitrary JSON file merely because its author supplied a hash. Obtain the export through the trusted private fetch procedure in [PC-INTAKE.md](PC-INTAKE.md).

## Prepare the ten-card input

Use the exact source commit supplied with the handoff in an isolated source checkout. Python 3.10+ and its standard library are sufficient for preparation and readback; PyTorch is not imported. The normal CLI expects ten cards. The bounded API accepts an explicitly scoped count from one to ten for synthetic tests or separately authorized subsets; the trusted capture-set hash still fixes the exact membership.

```powershell
$private = Join-Path $env:LOCALAPPDATA 'iChart\RecognitionStudy'
$original = Join-Path $private 'PrivateIntake\owner-first10-fetch-001'
$fresh = Join-Path $private 'PrivateIntake\owner-first10-fresh-before-prep-001'
$writerReview = Join-Path $private 'PrivateReview\owner-first10-whole-chord-001\whole-chord-writer-review.json'
$prepared = Join-Path $private 'OwnerExperiment\owner-first10-dev-001'
# Fetch $fresh immediately beforehand through this PC's own authenticated path.
# The output parent exists, has an inspected restricted Windows ACL, and
# $prepared does not exist. No reset, cleanup or training-checkout merge is needed.
py -3 -B scripts/recognition_study/prepare_owner_experiment.py prepare `
  --original-batch-dir (Join-Path $original 'batch') `
  --original-export (Join-Path $original 'capture-export.jsonl') `
  --original-manifest-sha256 '<trusted original staging manifest SHA256>' `
  --capture-set-sha256 '<trusted immutable ten-capture set SHA256>' `
  --writer-review-path $writerReview `
  --writer-review-sha256 '<actual private writer review SHA256>' `
  --fresh-batch-dir (Join-Path $fresh 'batch') `
  --fresh-export (Join-Path $fresh 'capture-export.jsonl') `
  --fresh-manifest-sha256 '<trusted new fresh staging manifest SHA256>' `
  --output-dir $prepared `
  --acknowledge-owner-confirmed-development-only `
  --acknowledge-private-windows-acl
```

The required development-only acknowledgement prevents accidental use as a normal qualified corpus import. The Windows acknowledgement records that the private parent ACL was inspected; the program cannot establish a Windows ACL through POSIX file modes. Source overlaps, repositories, cloud-synced output paths, symlinks and existing destinations are refused. Inputs are not changed, and failed/partial destinations are not silently overwritten or deleted.

The new private directory contains:

- `protocol.json`: the exact source bindings, schema, scope, target policy and limitations, fixed before any experiment use;
- `experiment-records.jsonl`: private full-chord owner targets, original immutable bindings, actual writer evidence, observed app/surface provenance and feature references;
- `writer-review.json`: the exact validated participant-sidecar bytes, retained without reserialization;
- deterministic trajectory `.f32le` and raster `.u8` files;
- `owner-experiment-manifest.json`: all file hashes/sizes, source-code commitments, original/fresh authorization bindings and fixed non-qualification limits;
- `preparation-receipt.json`: counts and opaque hashes suitable for the shared metadata handoff.

Do not put rows, reviews, features, identities or labels in Git, chat, mesh, public artifact storage or a cloud-synced folder. Only aggregate results and opaque hashes/references cross the coordination channel. The `.gitignore` guard is not OS access control.

Features reuse `chord-ink-features-v1` directly from the validated packet bytes: trajectory shape `(1,256,10)` encoded as 10,240 little-endian Float32 bytes, and a 256×96 binary raster encoded as 24,576 UInt8 bytes. The target is the complete canonical chord, including slash-bass and alterations; no character/glyph labels are inferred. Factor masks preserve conditional head activity while disabling validity and kind supervision, because these positive owner assertions cannot teach no-read acceptance.

Actual client app context and observed writing surface are preserved. Device-performance tier and uncollected recognition/leakage pipeline provenance stay explicitly null. The experimental schema permits that honest unknown status; it does not fill the stricter corpus's required strata with guesses.

## Verify the prepared files

```powershell
py -3 -B scripts/recognition_study/prepare_owner_experiment.py validate `
  --prepared-dir $prepared `
  --expected-manifest-sha256 '<prepared_manifest_sha256 from the preparation receipt>'
```

Readback checks the complete exact file set, hashes, typed source/evidence/protocol/target bindings, single-writer development scope, deterministic feature formats and fixed non-qualification flags. It returns only aggregate metadata. It does **not** repeat the current database check or grant permission to fit against a stale snapshot.

The Python API `validate_prepared(...)` returns the validated manifest, private records and the same cached feature bytes whose digests it checked. A separate consumer must use those cached bytes instead of validating and then reopening different files. The `verify_inputs(...)` preflight rechecks the original writer evidence and a new same-capture-set authorization snapshot; original bindings remain stable while legitimate newer fresh snapshot hashes/times may differ.

## Optional bounded proof of consumption

The separate `train_owner_experiment.py` research runner requires PyTorch in the PC's own environment. It does not load or upgrade the existing 4090 checkpoint. It creates a fresh model for a bounded fit, defaults to one epoch, disables validity/kind/no-read acceptance supervision, and saves a separately versioned experimental checkpoint/receipt. It never invokes normal strict-corpus training, calibration, evaluation, Core ML export or promotion.

Use **fresh export A** for preparation, then obtain **new fresh export B after preparation completes** for the fit. Do not reuse preparation's `$fresh` directory or its `--fresh-*` hash arguments, even if export A is still less than 15 minutes old. The fit requires export B's authoritative snapshot to be strictly later than preparation and requires both its manifest and export hashes to differ from A. Its immutable capture set must still be exactly the original ten. The 15-minute maximum age and current authorization checks also apply to B.

Fetch B through the PC's own authenticated, isolated linked workspace, using a new private output directory:

```powershell
$fitFresh = Join-Path $private 'PrivateIntake\owner-first10-fresh-before-fit-001'
# Run only after preparation completed. $fitFresh must not already exist.
py -3 -B scripts/recognition_study/fetch_capture_export.py `
  --supabase-workdir '<this PC isolated workspace linked to the fixed study project>' `
  --supabase-cli '<this PC authenticated Supabase CLI executable>' `
  --grant-artifact-sha256 '<same authorized grant artifact SHA256>' `
  --output-dir $fitFresh `
  --acknowledge-private-windows-acl
$fitFreshManifestSha = '<manifest_sha256 from this second fetch receipt>'
```

Verify B's receipt still has the trusted original capture-set hash. For every later fit attempt, fetch another new post-preparation export into a different private directory and preserve the earlier receipts. Integrity readback of A is not a new authorization snapshot.

Supply the same **original** source/review arguments as preparation, but B's directory and manifest hash for the fresh arguments:

```powershell
py -3 -B scripts/recognition_study/train_owner_experiment.py `
  --prepared-dir $prepared `
  --expected-manifest-sha256 '<prepared_manifest_sha256>' `
  --expected-source-head '<exact clean published source commit>' `
  --original-batch-dir (Join-Path $original 'batch') `
  --original-export (Join-Path $original 'capture-export.jsonl') `
  --original-manifest-sha256 '<trusted original staging manifest SHA256>' `
  --capture-set-sha256 '<trusted immutable ten-capture set SHA256>' `
  --writer-review-path $writerReview `
  --writer-review-sha256 '<actual private writer review SHA256>' `
  --fresh-batch-dir (Join-Path $fitFresh 'batch') `
  --fresh-export (Join-Path $fitFresh 'capture-export.jsonl') `
  --fresh-manifest-sha256 $fitFreshManifestSha `
  --output-dir (Join-Path $private 'OwnerExperiment\owner-first10-fit-001') `
  --epochs 1 --seed 17 --device cuda `
  --acknowledge-owner-confirmed-development-only `
  --acknowledge-private-windows-acl
```

Preparation completion and a successful fit receipt are separate results. Do not report a fit unless the actual PC ran it and published its artifact hashes. Test-only syntax/serialization checks or an unavailable Torch dependency are not GPU execution evidence.

## Deterministic GPU verification

The experimental runner uses the versioned `owner-confirmed-static-avgpool-v1` execution variant. For the fixed feature shapes, the trajectory encoder reaches length 64 and averages eight disjoint groups of eight values; the raster encoder reaches 12 by 32 and averages a 3 by 8 grid of disjoint 4 by 4 windows. These replace the instantiated experimental model's parameter-free adaptive pools. The runner checks the expected modules and shapes. The shared model and normal corpus pipeline retain their existing architecture contract.

Keep deterministic algorithms enabled with errors enforced, deterministic cuDNN enabled, cuDNN benchmarking disabled and the recorded precision settings. The runner refuses an inherited `TORCH_ALLOW_TF32_CUBLAS_OVERRIDE=1`, which conflicts with its no-TF32 protocol; remove that override in this process before retrying. It records the relevant precision environment and observed backend flags. Configure the cuBLAS workspace before starting the native test or fit process:

```powershell
$env:CUBLAS_WORKSPACE_CONFIG = ':4096:8'
py -3 -B -m unittest discover -s scripts/recognition_study -p 'test_*.py' -v
```

Use the PC's existing PyTorch environment. The CPU pool-equivalence and full-model gradient tests must execute. On the target GPU, the CUDA test must also execute and pass; a CUDA skip or CPU fallback does not verify this GPU path. Unexpected shapes, missing deterministic implementations and device mismatches remain failures.

For the actual ten-capture check, run two separate one-epoch fits with seed 17 and `--device cuda`, using the same exact source, prepared manifest and recipe. Before **each** fit, fetch a new authoritative same-capture-set export into a new private directory and supply its new hash bindings. Use separate fit output directories, such as `owner-first10-gpu-fit-001` and `owner-first10-gpu-fit-002`, preserving the CPU baseline and all previous attempts. A previously prepared pack can be reused only when its exact integrity and implementation checks still pass under this source.

Compare the two fit receipts: both must prove that parameters, inputs, losses and gradients used CUDA, record the actual GPU and determinism settings, and report finite losses, changed learned parameters and unchanged disabled-head parameters. Require identical loss sequences and identical canonical state-tensor SHA-256 values. This digest binds sorted tensor names, dtypes, shapes and raw tensor bytes; the separate serialized weights-file digest serves artifact integrity. Matching serialization digests alone are not the repeatability check.

The comparison establishes observed repeatability on the recorded hardware/software configuration. It does not promise bitwise CPU/GPU equality or reproducibility across future library, driver or hardware changes. The labels remain owner-confirmed development evidence with the same independent-review and production restrictions.

## Bounded ten-epoch learning diagnostic

`scripts/recognition_study/owner_learning_diagnostic.py` runs one bounded ten-epoch, seed-17 diagnostic from fresh random weights using the same preflight, fresh-authorization, static-pooling, and strict CUDA determinism checks as `train_owner_experiment.py`. Before epoch 1 and after the final parameter update, it computes masked loss, conditional factor agreement, and full canonical chord predictions using the separately named `research-rooted-chord-only-decoder-v1`, which excludes `repeat` before top-k and ignores the frozen `validity` and `kind` heads so arbitrary disabled-head logits cannot distort predictions. Target labels never constrain decoded identity.

Per-card targets, top-3 predictions, and factor matches stay private in `private-diagnostics.json`; `diagnostic-receipt.json` and stdout emit only content-free aggregate counts, losses, GPU/determinism proof, and SHA-256 hashes. All strict corpus eligibility, calibration, independent evaluation, and shipping flags remain `false`; in-sample agreement on ten single-owner captures is a learning-mechanics diagnostic, not generalization accuracy.

## Interpretation and independent review

This path permits an explicitly scoped owner-confirmed development experiment; it does not waive independent-reader requirements for the normal corpus. The owner remains one development writer across all aliases. The adapter does not certify the separate legacy alias registry, and these outputs must not be silently mixed into calibration, independent-writer evaluation or the normal full corpus. Preserve the older datasets and 325-sample same-owner descriptive evaluation byte for byte; they cannot establish independent-writer performance after owner training.

Any fit loss is in-sample performance against weak owner targets, useful for proving mechanics and researching adaptation. Ten samples from one person establish no general recognition gain, calibrated no-read reliability or unseen-writer accuracy. Later qualified corpus admission still needs real independent reader evidence, truthful full provenance, a protected writer/split registry, current consent reconciliation, leakage validation and the complete required roles. No new independent natural sealed writer is manufactured by this experiment.
