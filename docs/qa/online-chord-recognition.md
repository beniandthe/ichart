# PARKED — November 30, 2026

The user stopped API recognition work. The active app-fix branch uses on-device recognition; the server recognition budget is disabled. The dated implementation and results below are historical. API work and source recovery are owned by the separate iChart API Recognition — Parked chat and branch `codex/park/api-recognition-20261130`. Do not resume this lane without explicit user instruction.

# Online chord recognition — November 29, 2026

## Build 215 repair and qualification candidate

The current repair follows the Build 214 audit. Recognition/cache identity uses a
target-relative clock while original source, archive chronology and publication
ownership remain unchanged. A validated successor census atomically replaces
transport resource leases during layout handoff; obsolete placement work still
cannot publish. The focused Simulator regressions passed in both chart styles
and Automatic/Manual, including one actual intercepted POST per surviving target.
These controlled-provider checks establish lifecycle behavior, not model accuracy.

The transport now admits four active sources and eight bounded FIFO waiters under
each source's original five-second total deadline. A measured 250 ms per-source
admission window coalesces rapid superseded crops without resetting a neighbor's
clock or blocking writing. Cache hits bypass this grace. In the local replay of
nine saved timelines, mock POST starts decreased from 49 to 40; this is not a
production-spend reduction claim. Observed path loss immediately hands current
and queued work to the native reader; restoration clears transient cooldowns
while preserving API budget/rate-limit cooldowns. The session deadline remains
six seconds. No new render dialog, confirmation or synchronous network wait exists.

Optional in-memory technical diagnostics are off by default, capped at 256 events
and report dropped events. They contain only stage/reason/timing/count information
and opaque attempt nonces. They do not join normal telemetry. The repaired server
forwards caller cancellation, distinguishes it from its deadline, and records a
fresh opaque server attempt nonce, provider-start flag and bounded usage fields.
Neither a started fetch nor an abort proves billing or a refund. The six-field
response, model, prompt, schema, request quotas and public access policy are unchanged.

The DEBUG-only `-iChartOnlineRecognitionBenchmark` entry validates an explicitly
authorized packet from its fixed private QA cache before sending 1–16 sequential
first attempts through normal app authentication. Expected labels are compared
only after recognition; no private fixture is embedded in app resources or Git.
The runner does not reference the chart repository. It records every failure,
nil and deadline once without retrying to a desired answer. Completion, correct
primary, trusted expected-policy match, actual rendering and saved-state proof
are separate gates. Hosted tests inject fake readers and never upload fixtures.

Combined native testing, signed-device preservation, actual inference quality,
and fresh paced physical writing remain separate qualification steps. Private
receipts are retained outside source in `.build/cloud-recognition-20261129/repair215`.
Public free beta stays enabled and paid activation stays disabled.

## Earlier implementation history

Earlier request-capacity and timing statements below describe their dated
candidates, not the Build 215 repair.

User-authorized online-default OpenAI integration based on current main `ac1ddd78964dffb97da841e9d1e2d6747e20be5f` in isolated branch `codex/cloud-chord-recognition`. Existing offline training remains paused. The December 1 paid-plan rollout and public free beta are unchanged.

Both chart styles and Automatic/Manual retain the existing prepared chord targets and local barline/ending ownership. Signed-in online users with the default-on preference use the server-selected OpenAI model through the authenticated broker. Offline, signed-out, disabled, timeout, unavailable key/service, quota or malformed/uncertain response uses the original local pipeline without another stop or confirmation. Exact source and request/work IDs govern publication, archive and consumption. One target publishes once. Edited-source review stays authoritative.

The five-second transport deadline includes auth, rasterization and HTTP; the session has a six-second defensive deadline. The broker has a four-second total deadline so authentication and the device network have margin. There are no retries or semaphores. Four current sources can be in flight. Per-consumer current-source guards release obsolete prefix requests before applying that limit; an unchanged chord or another editor window retains its own subscription. Manual source leases survive a batch-envelope replacement only for exact unchanged prepared input; publication still requires the newest operation ID. A bounded account-token/source memory cache avoids duplicate successful reads. Original source ink is preserved. Online offers have explicit provider provenance, not synthetic local glyph scores. Existing manual review retains supported offered alternatives and distinguishes arbitrary typed edits.

Settings, the visible helper, detailed guide and How To describe crop-only processing, opt-out and fallback. Hosted XCTest, UI-preview fixtures and frozen evaluation contexts bypass the live cloud reader. Privacy source copy was updated locally; the website was not published.

## Backend deployment scope

Only one new function `chord-ink-recognition`, JWT validation enabled, and one new migration `20261129141409_cloud_chord_recognition_budget.sql`. The server keeps OPENAI_API_KEY and fixes model, prompt and schema. Crops and provider answers/error bodies are not logged/stored by iChart's broker. OpenAI store:false is not a promise of zero provider retention. Private counters record only owner/request counts. Atomic service-only reservation enforces120 per owner/minute,2000 per owner/UTC day and10000 globally/UTC day. These are request caps, not exact currency caps. Existing paid/free-beta/retention settings, workers and automatic production deployment are unchanged.

## Evidence and remaining verification

- Historical initial native gate:99 passed/0 failed before final new test files and provenance refinements. It is not final combined-source certification.
- Portable response/policy gate:25 passed/0 failed.
- Node broker/deployment-wrapper gate:63 passed/0 failed/0 skipped.
- Isolated PostgreSQL budget, ACL and concurrency checks:23 passed/0 failed. Disposable local database is stopped.
- Exact Build 211 source `0b9593c3afae61c0eb23fd8aa0dd4a510d5c2ac4`: 133 native tests passed with zero failures/skips and unchanged 673-file Swift manifest.
- Build 211 was installed after two independent stopped-app backups. Seven prelaunch/postlaunch comparisons preserved all 28 existing charts, 647 ink archives, 39 PDFs, one Project and three setlists. Startup/cache/verification metadata changes were classified separately.
- The live Luna gate failed: the synthetic C-triangle-7 probe timed out once and returned no accepted chord on a warm retry. The user then wrote Cmaj7, which saved as native C-6/9. Scoped technical server events showed three uncertain responses and one timeout, zero recognized responses. The full original six-stroke source remained saved and its complete crop visibly reads Cmaj7. Earlier partial requests may differ from the final saved target.
- The next controlled candidate requests gpt-6.1-terra with the same prompt, strict schema and bounded deadline. The client accepts only the explicit Luna/Terra model allow-list and preserves actual broker model provenance. Unsupported optional suggestions no longer discard a valid primary chord. A DEBUG-only explicit chart-ID probe can replay the user-authorized saved target without changing the chart; no private handwriting fixture is embedded in source.
- Build 212 passed 136 native, 28 portable and 80 broker checks. Its exact saved-source reader replay returned Cmaj7 from Terra; musical content remained exact in six comparisons. A fresh Automatic Pencil attempt nevertheless failed to render despite four recognized server responses. Source review found two remaining Luna-only checks in trust and review policy: valid Terra results with deliberately zero native confidence were treated as native no-reads. The next revision uses the central supported-provider/model contract throughout, tests Terra in the actual editor and adds production render-policy acceptance to the live probe.
- Build 213 passed 143 native checks and its device probe accepted Cmaj7 under the production render policy. The user confirmed the retained draft rendered and cleared; readback records the new C-triangle-7 event with online Terra provenance. A newly written Cmaj7 still failed. A controlled harness using the actual six-stroke source reproduced four obsolete prefix requests occupying transport capacity and dropping the complete source before authentication. The next revision carries each session work guard into transport admission so stale consumers cannot crowd out the current source, while independent current consumers remain intact.
- Live completion requires both retained-draft recovery and newly written input, actual rendering and source consumption as well as a correct API response. No general accuracy gain is claimed from fixtures, model documentation, a successful HTTP status or the earlier reader-only replay.

Private QA root: `/private/tmp/ichart-cloud-recognition-20261129`. Keep credentials, raw private ink and user/session details out of public source/PRs. The initial server key's rotation details are in the private task checkpoint.
