# Chord ink recognition broker

Authenticated, inference-only OpenAI `gpt-6.1-terra` Responses API broker for a
single prepared handwritten-chord crop. It does not process whole charts or
change musical content, saved ink, existing billing/free-beta/retention policy.
No source crop, chord answer, prompt or provider error body is logged or stored.
`store:false` requests no Responses application-state storage; this is not an
account-level zero-retention guarantee.

The client sends exactly `{requestID, imagePNGBase64}` using its signed-in
Supabase user JWT. The function validates Auth's user response and rejects
anonymous identities. The project publishable key by itself is not user auth.
The OpenAI key is read only from the server's `OPENAI_API_KEY` secret.

Request PNGs are bounded to 256 KiB and 1536 pixels per edge. The handler checks
base64, PNG signature/chunk bounds/CRCs and IHDR dimensions before reservation
or inference. Upstream input/model/schema are fixed server-side. Responses
must be complete strict JSON with a supported status and bounded chord strings;
the client additionally validates the full iChart chord grammar. Literal
triangles, accidentals, suffixes and slash basses are preserved by instruction;
no accuracy guarantee is inferred from schema compliance.

A 4-second total handler budget (maximum configurable 4.5 seconds) covers Auth,
streamed request, reservation,
upstream and streamed response. There are no retries. Errors/refusal/incomplete
results return generic failure; the client falls back locally without a modal.
Incoming request cancellation is forwarded to Auth, quota and provider fetches;
already-cancelled requests do not authenticate, reserve budget or start inference.
Cancellation returns a generic 499 `recognition_cancelled` result, distinct from
504 `recognition_timeout`, without adding a user prompt. The first cause wins;
late completions cannot emit another result or technical event. Incomplete body
readers are cancelled on either event. Missing key, configuration,
budget policy or database RPC fail closed rather than issuing unmetered calls.

The hosted runtime must deliver a disconnect through `Request.signal` for this
cancellation forwarding to operate. Aborting a fetch does not establish that
OpenAI stopped already-accepted processing or refunded a charge. Reservations
remain conservative request counts; no token/dollar debit ledger or refund was
added. Local mock checks do not prove hosted disconnect or billing behavior.

Each terminal observer event includes the fixed model/request-schema version and
an independent server-generated random attempt UUID. This permits deduplicating
repeated log records without logging client request IDs, source hashes or account
IDs. The same opaque UUID is returned in `x-ichart-recognition-attempt` without
adding a DTO field. The header may never reach a disconnected client, so it is
not complete cancellation/cost reconciliation. Exactly one event is emitted per
handler invocation. The bounded `providerRequestStarted` boolean defaults to
false and becomes true immediately before the upstream fetch is attempted. It
distinguishes cancellation/timeouts during Auth or quota from work that reached
the provider-fetch call. It does not establish provider acceptance, completion,
token use, billing or a refund; total observer-record count is not a billable
request count. Numeric token usage
includes documented cached-input/cache-write counts and optional write-TTL split
when present and consistent. Missing or contradictory metrics remain unknown;
no cost is inferred from a timeout or from a request counter. The response DTO
and recognition schema are unchanged.

Usage-field reference: [OpenAI prompt caching](https://developers.openai.com/api/docs/guides/prompt-caching)
and [Responses usage](https://developers.openai.com/api/reference/resources/responses/methods/create).

## Isolated deployment scope

Prepare/review first; this directory is not a deployment receipt.

1. Apply only the reviewed migration
   `20261129141409_cloud_chord_recognition_budget.sql` through the normal
   recorded migration lane. Do not blanket-push other pending migrations.
2. Configure server secret `OPENAI_API_KEY` securely. Do not put it in app
   Info.plist, client defaults, the repository, command arguments or logs.
3. Deploy function **chord-ink-recognition**, `verify_jwt=true`, entrypoint
   `index.mjs` and relative module `../_shared/cloud_chord_recognition.mjs`.
   No third-party dependency or import map is needed.
4. Verify unauthorized request rejection, missing/malformed data rejection,
   authenticated synthetic positive recognition, quota accounting and
   local fallback. Preserve all existing worker/policy fingerprints.

The new service-only RPC is `public.reserve_cloud_chord_recognition(uuid,uuid)`.
It uses an explicit protected database-role check and a single transaction lock
so concurrent Edge instances cannot exceed the three count caps. It exposes no
private-schema usage/table rights to `service_role`, `anon` or `authenticated`.
The private policy defaults to 120 requests per owner/minute, 2,000 per owner/UTC
day and **10,000 globally per UTC day**. These are request caps, not a promise of
an exact currency budget. Failed upstream requests consume reservations;
duplicate attempts also count. The client coalesces exact-source reads.

The operator can set the new private policy's `enabled=false` as a kill switch;
clients quietly use local recognition. Existing free-beta/paid activation
settings and automatic production deployment remain unchanged.

## Verification

```sh
node --test supabase/functions/_shared/cloud_chord_recognition.test.mjs
```

The local SQL test `budget.local.test.py` targets **only 127.0.0.1:55491** using
user `cloudtest`. Run it against a fresh disposable PostgreSQL after creating
fixture roles `anon`, `authenticated`, `service_role`, restricted schema
`private`, and applying the migration. It mutates only that localhost fixture.
It verifies role ACLs, no blanket private access, RLS, minute/day/global limits,
missing-policy/kill-switch failures, window reset and 40 concurrent reservations.
Neither test suite spends API funds or accesses hosted production data.
