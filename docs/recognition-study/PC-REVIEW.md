# Private whole-chord review on the research PC

`scripts/recognition_study/review_capture_batch.py` collects whole-chord review evidence from the verified private first-ten batch. It runs with Python 3.10+ and the standard library. It has no network, model, training, database-write or promotion operation. Keep the original export and staging directory unchanged.

The existing `blind_ink_tool` pages collect stroke groups or isolated single symbols. Use the whole-chord pages below to record an actual chord transcription. A picture or an annotation plan alone is not a completed label review.

## Prepare the private pages

Use the isolated source commit supplied in the handoff. Run its synthetic tests before using it. The two expected digests below must come from the trusted fetch receipt, not from an arbitrary file supplied by a reviewer.

```powershell
$private = Join-Path $env:LOCALAPPDATA 'iChart\RecognitionStudy'
$intake = Join-Path $private 'PrivateIntake\owner-first10-fetch-001'
$forms = Join-Path $private 'PrivateReview\owner-first10-whole-chord-001'
# Ensure $forms does not exist. Its parent must already exist.
# Inspect the parent Windows ACL; access must be restricted to the research account
# and intended OS administrators. A checkbox or POSIX chmod does not set an ACL.
py -3 -B scripts/recognition_study/review_capture_batch.py prepare `
  --batch-dir (Join-Path $intake 'batch') `
  --export-jsonl (Join-Path $intake 'capture-export.jsonl') `
  --expected-manifest-sha256 '<trusted original staging manifest SHA256>' `
  --expected-capture-set-sha256 '<trusted immutable ten-capture set SHA256>' `
  --output-dir $forms `
  --acknowledge-private-windows-acl
```

The command checks the original manifest, every staged file and packet, and the source export. It regenerates the immutable record/blank-template bindings from that trusted original export at its **original authorization snapshot time**. This establishes historical integrity, not current consent. It refuses changed bytes, extra files, wrong capture-set bindings, symlinks, repository/cloud outputs and overwrites. Windows output requires an explicit acknowledgement that its private ACL was inspected.

The new directory contains `writer.html`, `reader-a.html`, `reader-b.html`, `adjudicator.html`, `review-job.json` and `prepare-receipt.json`. They are private artifacts. The receipt prints counts and opaque hashes; no handwriting, chord answers or writer IDs are printed. No web server or external package is needed. Actual browser execution must be verified on the receiving PC; Python serialization tests and JavaScript syntax checks alone are not browser evidence.

## Writer review can happen first

Open `writer.html` locally in the PC browser. Its visible **Confirm your handwriting** instructions describe the controls:

1. The form is already bound internally to the writer of the verified capture batch; no identifier needs typing or inspecting. Confirm that you wrote these cards and that you are a human entering your own review. The binding is not authentication.
2. Enter writing hand and Apple Pencil experience directly in this private form. Nothing is prefilled from the Mac attestation or a guessed profile. A missing fact stays missing.
3. Inspect each actual card. Enter the full canonical chord you intended, confirm whether it is your own handwriting and whether the ink matches the displayed instruction, then select **Save this card in review**. If you cannot inspect or read it confidently, record the corresponding uncertainty/failure. Do not turn an ambiguous prompted chord into an automatic training negative.
4. A changed card must be saved again. **Not reviewed yet** remains an explicit missing review. You can export a truthful partial review; do not manufacture answers to finish the page.
5. Before selecting **Export review file**, configure the browser to **ask where to save each file**. Choose the same ACL-protected private review folder. An ordinary Downloads, Desktop, Documents or cloud folder is not assumed private. If the browser cannot let you choose that protected location, cancel the download and fix that setting first. Keep exported answers out of Git, mesh, chat and public storage.

The page does not retain your answers after closing. Export the review file to keep them. Retain each export separately; browser-generated duplicate filename suffixes are not an instruction to overwrite an earlier review.

The visible notation key uses the spellings accepted by the corpus parser: `C7` (dominant seventh), `C-7` (minor seventh), `C△7` (major seventh), `Cø7` (half-diminished seventh), and `C7/G` (slash bass). Common shortcuts such as `Cm7` and `Cmaj7` are not accepted; enter the canonical equivalent of the chord actually read or intended, without changing the harmony to match an expected answer. Use uncertainty when the ink cannot support a confident reading.

Writer review alone is usable preparation. It remains unresolved for model supervision, with training, calibration and sealed-evaluation eligibility all false. The CLI accepts zero reader files and reports the actual missing-reader blockers.

## Independent reader review

Give only a reader page to each real authorized music-literate reader. Do not show that reader `writer.html`, the original prompt-bearing records, another person's answers or model/Gemini suggestions. The reader HTML embeds only display geometry and opaque packet/source bindings; it includes no prompted chord values, private writer identity or participant facts.

The coordinator supplies each actual reviewer a stable opaque 64-character lowercase hexadecimal ID. Do not invent two people or use different IDs for the same person. The writer cannot be one of the independent readers. The two reader pages have the same ink and controls; separate filenames do not establish independent people.

Each reader opens their page, enters their own ID and truthful human/music-literacy/independence declarations, reads the **complete visible chord**, saves each card, and privately exports their own file. The form deliberately offers ambiguity and technical failure. **No readable notation** is retained as an observation; this positive-prompt pilot cannot automatically become a supervised negative corpus.

If their transcriptions disagree, a distinct real adjudicator can independently inspect `adjudicator.html` and export a third review. The adjudicator must be distinct from the writer and both readers. No adjudicator is needed just because agreement exists. These declarations record claims; this local tool does not authenticate real people, music literacy or actual blindness/independence.

## Validate and merge the private evidence

You can validate a writer-only file immediately. Add each real reader/adjudicator file only after that review occurred. Every supplied file must contain every card entry; unfinished cards use `not-collected`, rather than being omitted. The tool rejects duplicate/extra cards, wrong source bindings, malformed/noncanonical labels, invalid timestamps, forged extra eligibility/freeze fields, reused actor IDs, and reader files that claim writer/participant evidence.

```powershell
py -3 -B scripts/recognition_study/review_capture_batch.py merge `
  --batch-dir (Join-Path $intake 'batch') `
  --export-jsonl (Join-Path $intake 'capture-export.jsonl') `
  --expected-manifest-sha256 '<trusted original staging manifest SHA256>' `
  --expected-capture-set-sha256 '<trusted immutable ten-capture set SHA256>' `
  --review (Join-Path $forms 'whole-chord-writer-review.json') `
  --output-dir (Join-Path $private 'PrivateReview\owner-first10-merged-001') `
  --acknowledge-private-windows-acl
```

Repeat `--review` for the two actual reader files and, where needed, adjudication. Use a **new** output directory for every merge. `validate` accepts the same source/review arguments and prints only the aggregate receipt without writing output; omit `--output-dir` for that action.

The sidecar version is `recognition-study-whole-chord-review-v1`. It binds the job hash, role, actor declaration/source/UTC timestamp and one entry per original review ID, packet digest and original source-row digest. Writer files additionally record participant-reported facts/source/time and per-card ownership/prompt-match answers. Reader/adjudicator files carry no writer facts. Canonical chord strings are checked with the existing corpus chord parser. Missing evidence remains missing; writer-only evidence never becomes final ground truth. The merge preserves all submitted evidence, derives declared reader agreement or distinct adjudication, and reports blockers; it never accepts a caller's `ground_truth_frozen` or eligibility flag.

`merged-evidence.jsonl` is a private review artifact, **not `CorpusRecord`**. `review-receipt.json` records input/evidence hashes, the numbers of cards the writer reviewed and declared prompt-matched, whether participant facts were supplied, aggregate complete/pending counts and external blockers. These writer progress counts stay separate from completed independent review. Even complete declared agreement leaves `ground_truth_frozen=false`, no assigned model role, `training_ready=false` and all eligibility false. Human declarations are not externally verified identity/independence proof, and a hash is not consent authority.

## Strict corpus admission and independent evaluation

The two-reader requirement belongs to the strict `CorpusRecord` ground-truth contract. The personal-study consent permits owner-managed offline research; it does not specify a reader count. When independent people are unavailable, the separate [owner-confirmed development experiment](OWNER-EXPERIMENT.md) preserves the writer's labels as provisional supervision. Its input is a different versioned format, never a qualified `CorpusRecord`, and cannot be used for calibration, sealed evaluation or model promotion. Codex or Gemini readings do not count as human reviews.

Before corpus admission or each resumed training use, reconcile current server consent, withdrawal/deletion and retention against the **same immutable capture set**. A fresh fetch changes snapshot-dependent source-row hashes: preserve the original review binding and reconcile through capture/packet/envelope/grant bindings instead of rewriting old annotations.

Verify the protected cross-dataset writer mapping and proposed development-only owner role. Preserve historical datasets/results and exclude all same-owner data from future independent-writer calibration/evaluation. Validate the complete combined corpus for lineage, features, exact/near geometry leakage and all three required roles; the candidate registry with zero sealed writers is not a complete validated corpus. Do not assign this owner a new identity or weaken a required role check.

A separately reviewed staging-to-corpus adapter must supply truthful device-performance and capture/recognition/leakage pipeline provenance, real annotation/identity evidence and deterministic features. It must run the existing corpus validators without relaxing them. Ambiguity, execution errors and technical failures remain properly classified, not relabeled to satisfy a validator. No command in this review tool supplies that adapter, changes consent, starts training, promotes a model, releases an app or resumes API recognition.

For actual independent review, two distinct authorized music-literate people use the separate blind reader pages, without seeing the prompts, writer answers or each other's answers. Disagreement requires a distinct adjudicator. The current consent's owner/tooling access provision does not itself authorize sending private ink to arbitrary outside reviewers; arrange an appropriate access and consent basis before any such transfer.
