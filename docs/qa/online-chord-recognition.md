# Online chord recognition — November 29, 2026

User-authorized online-default OpenAI integration based on current main `ac1ddd78964dffb97da841e9d1e2d6747e20be5f` in isolated branch `codex/cloud-chord-recognition`. Existing offline training remains paused. The December 1 paid-plan rollout and public free beta are unchanged.

Both chart styles and Automatic/Manual retain the existing prepared chord targets and local barline/ending ownership. Signed-in online users with the default-on preference use the server-selected OpenAI model through the authenticated broker. Offline, signed-out, disabled, timeout, unavailable key/service, quota or malformed/uncertain response uses the original local pipeline without another stop or confirmation. Exact source and request/work IDs govern publication, archive and consumption. One target publishes once. Edited-source review stays authoritative.

The three-second transport deadline includes auth, rasterization and HTTP; the session has a four-second defensive deadline. There are no retries or semaphores. Four sources can be in flight; a bounded account-token/source memory cache avoids duplicate successful reads. Original source ink is preserved. Online offers have explicit provider provenance, not synthetic local glyph scores. Existing manual review retains supported offered alternatives and distinguishes arbitrary typed edits.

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
- Live completion requires actual editor rendering and source consumption as well as a correct API response. No general accuracy gain is claimed from fixtures, model documentation, a successful HTTP status or the earlier reader-only replay.

Private QA root: `/private/tmp/ichart-cloud-recognition-20261129`. Keep credentials, raw private ink and user/session details out of public source/PRs. The initial server key's rotation details are in the private task checkpoint.
