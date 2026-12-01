import { createCloudChordRecognitionHandler } from "../_shared/cloud_chord_recognition.mjs";

const env = Deno.env;
const backend = (env.get("SUPABASE_URL") ?? "").replace(/\/+$/, "");
function configuredKey(name, legacyName) {
  try {
    const keys = JSON.parse(env.get(name) ?? "{}");
    return keys.default ?? Object.values(keys)[0] ?? env.get(legacyName) ?? "";
  } catch { return ""; }
}
const secretKey = configuredKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
const publishableKey = configuredKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
const configured = /^https:\/\/[^/]+$/.test(backend) && secretKey.length > 0 && publishableKey.length > 0;
const handler = createCloudChordRecognitionHandler({
  apiKey: env.get("OPENAI_API_KEY") ?? "",
  // Technical-only inference diagnostic. The handler constructs an explicit
  // allow-list: outcome, numeric status/latency/usage and fixed generic codes.
  observe: (event) => console.info(JSON.stringify({ event: "cloud_chord_recognition", ...event })),
  authenticate: configured ? async (request, signal) => {
    const authorization = request.headers.get("authorization") ?? "";
    if (!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization)) return null;
    const result = await fetch(`${backend}/auth/v1/user`, {
      headers: { authorization, apikey: publishableKey, accept: "application/json" }, signal,
    });
    if (result.status === 401 || result.status === 403) return null;
    if (!result.ok) throw new Error("auth_unavailable");
    const user = await result.json();
    // Auth's verified user response is the identity authority, never JWT/user metadata.
    return user?.is_anonymous === true ? null : user?.id ?? null;
  } : undefined,
  reserve: configured ? async (userID, requestID, signal) => {
    const result = await fetch(`${backend}/rest/v1/rpc/reserve_cloud_chord_recognition`, {
      method: "POST", signal,
      headers: {
        apikey: secretKey, "content-type": "application/json", accept: "application/json",
        // New sb_secret keys are API keys, not user JWT bearer tokens.
        ...(/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(secretKey) ? { authorization: `Bearer ${secretKey}` } : {}),
      },
      body: JSON.stringify({ target_owner_id: userID, target_request_id: requestID }),
    });
    if (!result.ok) throw new Error("budget_unavailable");
    return (await result.json()) === true;
  } : undefined,
});
Deno.serve(handler);
