# Chord ink recognition broker

Authenticated, inference-only OpenAI `gpt-6-luna` Responses API broker for a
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

A 2.5-second total handler budget covers auth, streamed request, reservation,
upstream and streamed response. There are no retries. Errors/refusal/incomplete
results return generic failure; the client falls back locally without a modal.
Incomplete body readers are cancelled on deadline. Missing key, configuration,
budget policy or database RPC fail closed rather than issuing unmetered calls.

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
