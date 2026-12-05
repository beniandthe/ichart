# Second-Writer Consent, Writer-Identity, and Split Checklist

This checklist governs any handwriting samples from a second participant (non-owner donor). It contains no personal identifiers, credentials, or capture data.

## 1. Separate Explicit Study Consent (Required Before Collection)
- The owner's personal capture consent (`personal-capture-consent-v1.txt`) covers **only** the owner's own handwriting; it does **not** authorize collecting or processing another person's ink.
- Present a separate participant consent version to the second writer, capture their explicit signed consent in a **distinct consent record / grant** with its own `signed_grant_sha256`, `policy_presentation_sha256`, retention deadline, and withdrawal/deletion path.
- Never bundle the second writer's captures into the owner's grant (`24031caab5cefea8e2f639c3f17253512346578d149e7e86c6260d4fb86a5ed9`) or into `owner-first10-fetch-001`.

## 2. Distinct Protected Writer Identity
- Generate and bind a new protected `writer_id_hash` for the second writer; never reuse or alias any of the 12 reconciled owner aliases (`fb37a1fa...`) or any UJI writer hash.
- Register the new protected `writer_id_hash` in a private versioned writer/split registry (outside Git/mesh) with verified zero cross-split collisions.
- Collect truthful participant and device provenance directly from the donor (`handedness`, `pencil_experience`, `device_performance_class`) rather than copying owner metadata or guessing missing strata.

## 3. Declare Intended Split Before Any Training or Model Selection
- Assign the second writer's permanent split role **before** any training, tuning, or inspection:
  - **Recommended default:** Reserve as an **untouched independent `sealed-evaluation` candidate** (Windows currently has `0` non-owner natural iPad writers for an unseen-writer benchmark).
  - If reserved for `sealed-evaluation`, **never** train on, adapt to, select hyperparameters on, or inspect their samples during development.
  - If instead assigned to `calibration` or `development`, lock that single role permanently across all future corpora; never split one writer across roles.
- Keep all second-writer samples completely outside `owner-confirmed-study-development-v1` experiments.

## 4. Independent Human Review & Eligibility Gates
- Having a second handwriting donor does **not** by itself satisfy the strict `CorpusRecord` (`writer-independent-ground-truth-v2`) two-independent-human-reader gate.
- Before strict corpus admission or benchmark reporting, second-writer captures still require:
  1. Per-card writer confirmation (using whole-chord review tooling),
  2. Two distinct music-literate human reader transcriptions (plus a distinct adjudicator on disagreement),
  3. Fresh exact-batch consent/retention/deletion reconciliation at admission time,
  4. Duplicate/geometry leakage verification against all existing datasets, and
  5. A reviewed staging-to-`CorpusRecord` adapter leaving all eligibility flags `false` until every gate passes.
