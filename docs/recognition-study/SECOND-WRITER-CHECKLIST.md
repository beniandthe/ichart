# Second-Writer Consent, Writer-Identity, and Split Checklist

This checklist preserves the strict benchmark and earlier sealed-candidate plan for a non-owner donor. It contains no personal identifiers, credentials, or capture data. For current owner-reviewed development/training, use [SINGLE-REVIEWER-ENROLLMENT.md](SINGLE-REVIEWER-ENROLLMENT.md): the user authorized one owner review for that route, so the two-reader benchmark rule below is not its enrollment or training gate. Account, participant consent, protected identity, private development reservation and truthful provenance remain necessary.

> **Readiness status:** Actual donor account setup, server-authored consent/grant issuance, and private writer-registry onboarding remain **unverified**. This checklist does **not** clear collection; separate Mac onboarding verification is required before any second-writer capture session begins.

## 1. Server-Issued Identity & Applicable Study Consent (Required Before Collection)
- The owner's personal capture consent covers **only** the owner's own handwriting; it does **not** authorize collecting or processing another person's ink.
- The donor must **both** sign in with their **own authenticated account** **and** complete explicit study consent acceptance so the backend issues a **server-authored consent record and server-issued protected writer identity**, from which the trusted export derives the donor's `writer_id_hash`.
  - Never invent a local writer hash.
  - Never borrow the owner's account or bundle a second writer's captures into the owner's grant or `owner-first10-fetch-001`.
- Present the **applicable server-enabled study consent presentation** to the donor and capture their explicit acceptance in a **distinct consent record / grant** with its own `signed_grant_sha256`, `policy_presentation_sha256`, retention deadline, and withdrawal/deletion path.
  - Obtaining a distinct participant acceptance/grant does **not** automatically require a new policy version; any new policy rollout is separately scoped and authorized.

## 2. Distinct Protected Writer Identity & Observed Technical Provenance
- Bind the donor's **trusted-export-derived `writer_id_hash`** (anchored to their server-issued protected writer identity) in a private versioned writer/split registry (outside Git/mesh) with verified zero cross-split collisions.
- Privately reconcile physical-person aliases in that private registry so one physical person is never split across roles under multiple accounts or aliases.
- Separate self-reported participant facts from observed technical provenance:
  - **Donor self-report:** Collect participant facts such as `handedness` and Apple Pencil use (`pencil_experience`) directly from the donor rather than copying owner metadata.
  - **Observed protocol evidence:** Populate technical provenance (`device_performance_class`, app build / `client_app_context`, `recognition_pipeline_version`, `leakage_check_version`) only from observed capture/app protocol evidence—never from donor guesses or copied owner defaults; leave unobserved technical fields explicitly `null` until captured by protocol.

## 3. Declare Intended Split Candidate Before Any Training or Model Selection
- Assign and lock the second writer's permanent split role **privately before** any exposure, training, tuning, or inspection:
  - **Recommended default:** Reserve privately as an **untouched independent `sealed-evaluation` candidate** (Windows currently has `0` non-owner natural iPad writers for an unseen-writer benchmark).
  - Reserving a writer as a `sealed-evaluation` **candidate** is **not** qualified benchmark admission; full corpus/reader/consent/leakage qualification is still required before any benchmark claim.
  - While reserved as a `sealed-evaluation` candidate, **never** expose the samples to development engineers, and **never** train on, adapt to, select hyperparameters on, or inspect them during development.
  - If instead assigned to `calibration` or `development`, lock that single role permanently across all future corpora; never split one physical writer across roles.
- Keep all second-writer samples completely outside `owner-confirmed-study-development-v1` experiments.

## 4. Authorized Blind Curation & Eligibility Gates
- Having a second handwriting donor does **not** by itself satisfy the strict `CorpusRecord` (`writer-independent-ground-truth-v2`) two-independent-human-reader gate.
- Authorized blind curation is permitted for `sealed-evaluation` candidates **only** while keeping development engineers blind to the candidate samples.
- Current owner/tooling consent does **not** authorize arbitrary external readers. Any human reader access must:
  1. Have an explicit consent basis covering reader review,
  2. Exclude the writer themselves from independent-reader roles, and
  3. Present ink without prompted-intent text, without model hints, and without other readers' answers.
- Before strict corpus admission or qualified benchmark reporting, second-writer captures still require:
  1. Per-card writer confirmation (using whole-chord review tooling),
  2. Two distinct authorized blind music-literate human reader transcriptions (plus a distinct adjudicator on disagreement),
  3. Fresh exact-batch consent/retention/deletion reconciliation at admission time,
  4. Duplicate/geometry leakage verification against all existing datasets, and
  5. A reviewed staging-to-`CorpusRecord` adapter leaving all eligibility flags `false` until every gate passes.
