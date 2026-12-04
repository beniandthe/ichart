# RecognitionStudy: private staging on the PC

Use `scripts/recognition_study/fetch_capture_export.py` to retrieve **one explicitly authorized standalone RecognitionStudy grant** through this machine’s own linked Supabase CLI, or `stage_capture_export.py` to validate an authorized private export supplied separately. It replaces the direct raw-capture intake in the published Windows `ml-scripts/ingest_study_captures.py`. That older script assumes nonexistent ticket label columns, plain numeric coordinates, session-derived writer identities, and annotation evidence the raw transport does not provide. Do not run it against new production captures.

This path collects evidence for review. It does not make a training corpus, run training, change a model, deploy a function, or alter consent. Existing training on independently eligible, annotated data can continue separately.

After the writer has saved an actual review, [owner-confirmed development experiments](OWNER-EXPERIMENT.md) provide a separate, explicitly provisional input for isolated offline research. That format preserves the strict corpus eligibility flags as false and requires fresh consent reconciliation. It does not replace independent reviews or qualify calibration, sealed evaluation or a shipping model.

## Scope and provenance

The initial resumed batch is the owner's explicitly consented **first ten isolated-chord tickets from `coverage-pilot-v2`**, in the standalone `com.ichart.recognitionstudy` app. An export operator must confirm the exact grant UUID belongs to this authorized batch before executing SQL. Do not include another writer, another grant, or realistic-row tickets merely to reach ten records. Both SQL and staging restrict this pilot to ordinals 0–9 and isolated-chord prompts in that plan. The SQL restricts one exact grant and defaults to ten received captures; it can export fewer when fewer have arrived. It does not authorize collection or export by itself. A broader intake needs a deliberate scope change and review.

The exporter joins the actual private raw-capture, ticket, grant, server-authored consent, protected writer registry and reviewed policy tables. It selects received, undeleted captures with unexpired retention, consumed tickets, unrevoked grants, active consent and the enabled matching policy. An already completed or historically expired session is acceptable for a previously received capture when its receipt and capture times were within the signed grant window. An expired session does not permit a new upload.

The private export contains raw handwriting, signed grants and `protected_writer_id`, but excludes account IDs and email addresses. Keep it, the packet files, review files and staged records **outside Git, mesh, chat, cloud-synced project folders and public artifact storage**. Use a private local directory protected by the OS account. The script creates a local `.gitignore` guard; that is not access control. On Windows, confirm the destination ACL and disk protection before transferring authorized raw data. Only aggregate counts and opaque integrity hashes belong in shared checkpoints.

## Obtain and verify the tools

Fetch the source commit supplied by the Mac checkpoint into an isolated or clean source checkout. Preserve the active training checkout, jobs and datasets; no reset, clean or job restart is needed. Verify the commit before running the local source. Python 3.10 or later and its standard library are sufficient on Mac and Windows.

Run the synthetic tests from that source checkout:

```powershell
py -3 -m unittest discover -s scripts/recognition_study -p test_stage_capture_export.py -v
```

The fixtures use the actual `ink-trajectory-packet-v1` layout: IEEE-754 hexadecimal coordinate bit patterns, tagged missing/finite/nonfinite timings, nested app/surface metadata, original consent artifact bytes and immutable hash bindings. A fixed 417-byte fixture digest and descriptor were cross-checked against the backend JavaScript implementation. No real handwriting is needed for these tests.

## Retrieve privately with this machine's Supabase sign-in

The fetch helper uses the existing local Supabase CLI authentication. It does not copy the Mac's OAuth session, database password, service key or signing key to Windows. The live implementation was verified with Supabase CLI **2.109.0**, including its `db query --linked --workdir ... --output json` response format. On another installed version, inspect `supabase db query --help` before use; do not substitute unsupported flags or switch projects to bypass a failure.

First fetch the exact source commit from the Mac handoff into an isolated checkout. Preserve the current training tree, running jobs and datasets. Run both synthetic suites from that source:

```powershell
py -3 -m unittest discover -s scripts/recognition_study -p 'test_*capture_export.py' -v
```

If the Windows CLI is missing, use the matching versioned ZIP from the [official v2.109.0 release](https://github.com/supabase/cli/releases/tag/v2.109.0), verify its SHA-256 against the [published checksums](https://github.com/supabase/cli/releases/download/v2.109.0/checksums.txt), and extract into a fresh user-local directory such as `%LOCALAPPDATA%\iChart\Tools\Supabase\2.109.0`. AMD64 ZIP `supabase_2.109.0_windows_amd64.zip` has SHA-256 `d2b687ec3427fe7847cf7a8f603413fa8d4331f6fdbbc825eea6aa34a64d686b`; ARM64 ZIP `supabase_2.109.0_windows_arm64.zip` has SHA-256 `cc2ca0ff16a0a24b2906940929a90953d9bfab379aaf109c2366a9f8f5b02047`. Confirm the PC architecture first. Invoke the installed executable by its full path and verify its version and `db query --help`; pass that full path to the fetch helper's `--supabase-cli` option. This portable installation requires no global PATH or execution-policy change.

Use a local workspace linked to project `pausvvwoazbvmzyrebwl`. A fresh isolated workspace may be initialized and linked separately from the active training checkout; the hosted read-only queries do not require starting a local Supabase stack. If this PC is not signed in to the CLI, open a **real interactive PowerShell/terminal window** and run the installed executable's `login` command there. The pinned login flow rejects automatic login from non-TTY agent command pipes without a token; `--no-browser` still requires interactive input. Have the user complete the displayed browser/code flow locally. Do not extract the MCP OAuth credential or pass a token in command arguments. The CLI's own sign-in is separate from the already authenticated Supabase MCP connection.

If the isolated workspace is not linked, use `supabase link --project-ref pausvvwoazbvmzyrebwl --workdir <local-isolated-workspace>` and complete any provider-required authentication locally. Preserve existing workspace configuration and inspect the CLI's actual prompts. Keep credentials and login codes on the PC; never paste them into chat or mesh. A Mac login or the presence of Supabase MCP tools does not prove this CLI's access.

Obtain the exact **signed grant artifact SHA-256** from the trusted Mac handoff. The helper resolves that single digest to one grant privately, then applies the existing one-grant export scope. There is no latest-grant, all-writers or account-wide export mode. The digest in a message selects scope; it is not a credential or an instruction to collect more data.

Create a private parent directory outside Git and cloud-synced folders. On Windows, inspect its ACL and disk protection before retrieval. The destination must be accessible only to the owner and trusted local system administrators. Fix a broad ACL or choose another private directory before supplying the acknowledgement flag. That flag records the caller's inspection; the program does not claim that POSIX file modes verify a Windows ACL.

```powershell
$linkedWorkspace = 'C:\Users\rossm\ichart'
$privateRoot = Join-Path $env:LOCALAPPDATA 'iChart\RecognitionStudy\PrivateIntake'
New-Item -ItemType Directory -Force -Path $privateRoot | Out-Null
Get-Acl $privateRoot | Format-List
$grantArtifactHash = '<64 lowercase hexadecimal SHA-256 from the Mac handoff>'
$batchPath = Join-Path $privateRoot 'owner-first10-fetch-001'
py -3 scripts/recognition_study/fetch_capture_export.py `
  --supabase-workdir $linkedWorkspace `
  --grant-artifact-sha256 $grantArtifactHash `
  --output-dir $batchPath `
  --acknowledge-private-windows-acl
if ($LASTEXITCODE -ne 0) { throw 'Private capture retrieval failed; preserve the error code and existing files' }
```

The source checkout running this script and the local linked workspace can be different. The helper verifies the linked project ID before querying. Output must be a **fresh** directory; existing output is never removed or replaced. It rejects repositories, common cloud-sync paths and symbolic-link destinations. On POSIX it creates private directory/file modes. Supabase stdout and stderr are captured with bounded limits and a timeout, and errors expose fixed categories only.

The helper runs read-only SQL, rechecks current consent/withdrawal/retention through the export joins, validates all existing packet/envelope/authority bindings, and writes:

- `capture-export.jsonl`: the private current database snapshot.
- `batch/`: validated original packet files, staged records, blank review template and manifest.
- `fetch-receipt.json`: metadata-only counts, grant digest, export/manifest hashes, a stable capture-set hash, and eligibility flags.

Only counts and integrity hashes are printed. A fresh query has a fresh export timestamp, so its complete export/manifest digests can differ from an earlier Mac export. `capture_set_sha256` instead binds the sorted capture IDs, packet digests, envelope digests and signed-grant digest; compare this opaque hash with the trusted Mac result to establish the same immutable captures without publishing those IDs. Matching captures do not establish continuing consent: each fetch still needs a fresh authoritative snapshot.

Publish a **PC-authored** receipt with exact source, CLI/test result, record/writer counts, capture-set/export/manifest hashes and current eligibility. A Mac-authored handoff, a successful metadata push, or Antigravity being open cannot stand in for this receipt. New captures still need the review and consent reconciliation described below before training use. The helper does not run training or modify a corpus.

## Export only the authorized grant

Ask the authorized database operator for the exact grant UUID and keep raw transfer separate from the metadata sync. Generate SQL for that one grant, then have the operator review its scope and execute it through an approved private database session. The offline staging script never connects to Supabase. The fetch helper above uses the local CLI’s own authentication; neither script asks for a database password, service key or signing key.

```powershell
$repo = "C:\Users\rossm\ichart"
$script = Join-Path $repo "scripts\recognition_study\stage_capture_export.py"
$privateRoot = Join-Path $env:LOCALAPPDATA "iChart\RecognitionStudy\PrivateIntake"
New-Item -ItemType Directory -Force -Path $privateRoot | Out-Null
$grantID = "<exact authorized owner grant UUID>"
$sqlPath = Join-Path $privateRoot "reviewed-export.sql"
$sqlText = (py -3 $script --print-export-sql --authorization-id $grantID --max-records 10) -join "`n"
if ($LASTEXITCODE -ne 0) { throw "SQL generation failed" }
[IO.File]::WriteAllText($sqlPath, $sqlText + "`n", [Text.UTF8Encoding]::new($false))
```

The generated SQL uses a read-only repeatable snapshot and a bounded limit. The operator can use `psql -X -q -A -t -v ON_ERROR_STOP=1 -f reviewed-export.sql` with private connection configuration and write **UTF-8 JSONL without a BOM** to a private file. Do not redirect using Windows PowerShell's default UTF-16 file encoding. Do not place credentials in commands, source or a shared handoff. Do not paste the resulting JSONL into a chat or database tool response.

Record the finished private export's SHA-256 at its trusted source, then verify it after an explicitly authorized private transfer. The expected digest must come from that trusted source; computing a new digest of an unexplained download is not an authenticity check. Stage within four hours of the export snapshot. A stale export requires a fresh snapshot so newly withdrawn/deleted/expired captures cannot enter unnoticed.

The SQL references real columns rather than inferring labels from a ticket table. Prompt text is available only in the signed grant's `captureTickets`; it is **prompted intent**, not a transcription of the actual handwriting.

The signed prompt's `requestedOrientation` and the envelope's actual `clientObservedOrientation` remain separate recorded facts, but they must match. Staging enforces the same orientation, chart style, pace, size and construction bindings as the current Swift and backend upload contracts. For the initial portrait prompts, capture in portrait; a mismatched rotation is rejected rather than silently relabeled.

## Stage into a fresh private directory

After the authorized private JSONL file and separately recorded digest are on the PC:

```powershell
$inputPath = Join-Path $privateRoot "owner-first10-export.jsonl"
$batchPath = Join-Path $privateRoot "owner-first10-batch-001"
$trustedExportHash = "<64 lowercase hexadecimal SHA-256 from the trusted export operator>"
py -3 $script --input-jsonl $inputPath --output-dir $batchPath --expected-export-sha256 $trustedExportHash --max-records 10
if ($LASTEXITCODE -ne 0) { throw "Private staging failed; do not train on this batch" }
```

The validator fails the entire batch before output creation when a row is deleted, withdrawn, expired, missing server-authored consent, malformed, misbound, oversized, or inconsistent. It checks original consent/policy artifact digests, signed grant digest, consent/grant/ticket identities, envelope digest, client/surface binding, canonical packet bytes/digest/count and a freshly derived trajectory descriptor. The expected export digest anchors these checks to the trusted database snapshot. This stdlib tool does **not** independently verify the grant's Ed25519 signature; the manifest explicitly records that limit. An arbitrary JSONL file and a hash calculated by its author are not trusted server authority.

The output contains:

- `packets/<capture-id>.json`: the exact canonical trajectory bytes, preserved without resampling or relabeling.
- `records.jsonl`: prompt intent, observed metadata, stable writer hash, artifact hashes, consent snapshot/retention references and no inferred ground truth.
- `review-template.jsonl`: a private, initially blank annotation template keyed by capture and immutable source-row digest.
- `manifest.json`: input digest, file digests/counts, consent snapshot watermark and all eligibility flags set to `false`.

The same protected writer hashes to the same `recognition-study-protected-writer-v1` identity across grants and batches. No grant/session ID becomes a writer identity. No split is assigned automatically. Keep this writer mapping stable when a future corpus adapter reconciles existing data; an owner already present in development data must not become a supposedly unseen evaluation writer.

An exact repeat is idempotent. A duplicate capture ID with changed bytes/metadata fails; an identical duplicate deduplicates. Existing output is never removed or overwritten. If any output differs, use a new batch directory and preserve the earlier batch for review. The manifest is published last as a completion marker. An interrupted partial output is not complete evidence; check all manifest hashes and stage to a new directory. The program does not merge or purge an existing corpus.

The console prints only counts, eligibility flags and integrity hashes suitable for a metadata checkpoint. Do not share `records.jsonl`, packet files, review files, capture IDs, protected writer IDs or prompt contents through mesh.

## Review before any training use

Use the [private whole-chord review workflow](PC-REVIEW.md) to collect separate writer confirmations and blind reader transcriptions into hash-bound review files. The older blind-ink ownership and single-symbol pages are viewing aids for their respective engineering protocols; their downloads are not whole-chord transcriptions. Review collection and validation do not change corpus eligibility or establish continuing consent.

Copy the review template to a separate private annotation file so the immutable staged batch remains verifiable. Inspect the captured strokes. Record the actual observed chord label or a clear unreadable/negative outcome, who confirmed it and when, and the source-row digest. The owner can confirm what they actually wrote; a prompted `C7` is not proof that the capture contains a readable `C7`. A single owner's confirmation is not two independent reader transcriptions. Leave reader and adjudication evidence absent unless those reviews really occurred.

Fresh captures remain **ineligible for training, calibration and sealed evaluation** until a separately reviewed corpus conversion validates real annotation evidence, the study's current eligibility contract and a stable writer split registry. Do not toggle the staging manifest's eligibility flags, invent reader IDs or set `ground_truth_frozen=true` to satisfy a validator. The staging schema deliberately differs from `CorpusRecord` and does not provide a direct training command. A later private adapter must preserve explicit weak/self-confirmed provenance where allowed and must not treat an existing owner as a new independent writer.

Before each corpus promotion or resumed training run using this batch, obtain a fresh authoritative consent/deletion/retention reconciliation. Match the batch's consent IDs and writer identity against withdrawal/account-deletion events and live authorized capture IDs. Remove affected raw packets, staged/derived features, queued batches and future corpus manifests according to the reviewed policy; regenerate hashes and exclude expired or revoked samples. A four-hour-old export is only a historical snapshot, never an ongoing authorization lease. This program cannot monitor withdrawal or prove removal from old corpora or trained model weights. It must not be used as the revocation mechanism.

For the first ten captures, report only the source commit, test result, record/writer counts, export/manifest hashes, authorization snapshot and `review pending; all eligibility false`. Confirm a PC-authored metadata acknowledgement on the shared mesh separately. Code sync, raw transfer, annotation and model training are distinct evidence lanes.
