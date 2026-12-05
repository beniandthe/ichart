// Real PostgreSQL/RLS regression using pinned PGlite 0.5.8 and synthetic owners.
// External Auth/Storage prerequisites are modeled; the relevant migrations run
// unchanged. This one-session engine does not establish cross-session locking,
// an Apple signature-verification result, a deployed grant or client UI behavior.
import assert from "node:assert/strict";
import { mkdir, readFile, readdir, writeFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { isAbsolute } from "node:path";
import { pathToFileURL } from "node:url";
import test from "node:test";

const modulePath = process.env.ICHART_PGLITE_MODULE_PATH;
assert.ok(modulePath && isAbsolute(modulePath), "Set absolute ICHART_PGLITE_MODULE_PATH for pinned PGlite 0.5.8.");
assert.equal(JSON.parse(await readFile(new URL("../package.json", pathToFileURL(modulePath)), "utf8")).version, "0.5.8");
const { PGlite } = await import(pathToFileURL(modulePath).href);
const { pgcrypto } = await import(new URL("./contrib/pgcrypto.js", pathToFileURL(modulePath)).href);
const directory = new URL("../supabase/migrations/", import.meta.url);
const candidate = "20261205152335_qa_pro_access_grants.sql";
const laterPrerequisites = [
  "20261015203728_free_pro_access.sql",
  "20261015232153_voluntary_free_pro_beta.sql",
  "20261016022548_atomic_forum_publication.sql",
  "20261104151103_repair_forum_publication_gateway_boundary.sql",
  "20261106045008_atomic_storekit_subscription_authority.sql",
  "20261121051720_owner_private_pdf_setlist_backups.sql",
  "20261121051725_verified_free_forum_browse_and_paid_feature_rollout.sql",
  "20261121065253_pdf_setlist_nonretryable_conflict.sql",
  "20261122163736_grant_service_role_notification_ledger_access.sql",
  "20261127184805_coordinated_paid_activation_compat.sql",
];
const owners = {
  qa: "91000000-0000-4000-8000-000000000001",
  control: "91000000-0000-4000-8000-000000000002",
  unverified: "91000000-0000-4000-8000-000000000003",
  banned: "91000000-0000-4000-8000-000000000004",
  anonymous: "91000000-0000-4000-8000-000000000005",
};
const chartID = "92000000-0000-4000-8000-000000000001";
const snapshotID = "93000000-0000-4000-8000-000000000001";
const songID = "94000000-0000-4000-8000-000000000001";
const postID = "95000000-0000-4000-8000-000000000001";
const pdfID = "96000000-0000-4000-8000-000000000001";
const setlistID = "97000000-0000-4000-8000-000000000001";
const originalID = "100000000000001";
const digest = "a".repeat(64);
const actor = "synthetic-qa-administrator";
const reason = "Synthetic ongoing QA coverage";

const bootstrapSQL = String.raw`
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create table auth.users(id uuid primary key, email text, phone text,
  raw_user_meta_data jsonb default '{}', email_confirmed_at timestamptz,
  phone_confirmed_at timestamptz, deleted_at timestamptz,
  banned_until timestamptz, is_anonymous boolean default false);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid; $$;
grant usage on schema auth to authenticated,anon,service_role;
create schema storage;
create table storage.buckets(id text primary key,name text,public boolean,
  file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id),name text,owner uuid,owner_id text,
  metadata jsonb default '{}',created_at timestamptz default now());
alter table storage.objects enable row level security;
grant usage on schema storage to authenticated,service_role;
grant select,insert,update,delete on storage.objects to authenticated,service_role;
create function storage.foldername(path text) returns text[] language sql immutable
  as $$ select string_to_array(regexp_replace(path,'/[^/]*$',''),'/'); $$;
create function storage.extension(path text) returns text language sql immutable
  as $$ select regexp_replace(path,'^.*\.',''); $$;
`;
const seedSQL = `
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,is_anonymous,banned_until)
values
  ('${owners.qa}','qa@example.test',now(),'{"first_name":"QA","last_name":"Owner"}',false,null),
  ('${owners.control}','control@example.test',now(),'{"first_name":"Control","last_name":"Owner"}',false,null),
  ('${owners.unverified}','unverified@example.test',null,'{"first_name":"Unverified","last_name":"Owner"}',false,null),
  ('${owners.banned}','banned@example.test',now(),'{"first_name":"Banned","last_name":"Owner"}',false,now()+interval '1 day'),
  ('${owners.anonymous}','anonymous@example.test',now(),'{"first_name":"Anonymous","last_name":"Owner"}',true,null);
insert into public.chart_documents(id,owner_id,title,layout_style)
values ('${chartID}','${owners.qa}','Preserve synthetic chart','simpleChordSheet');
insert into public.chart_snapshots(id,chart_id,owner_id,version,chart_json)
values ('${snapshotID}','${chartID}','${owners.qa}',1,
  '{"chords":["synthetic-C7"],"sourceInkData":"synthetic-archive","layout":"unchanged"}');
select private.set_product_access_phase(1,true);
`;
const names = [...(await readdir(directory)).filter(name => /^20260[67].*\.sql$/.test(name)).sort(), ...laterPrerequisites];
const inputs = await Promise.all(names.map(async name => ({ name, sql: await readFile(new URL(name, directory), "utf8") })));
const baseFixtureSQL = [bootstrapSQL, ...inputs.map(({ name, sql }) => `\n-- Real prerequisite: ${name}\n${sql}`), seedSQL].join("\n");

// The native, multi-session harness can reuse these exact synthetic prerequisites.
// It applies the candidate itself and supplies its own pgcrypto installation.
if (process.env.ICHART_QA_PRO_FIXTURE_SQL) {
  assert.ok(isAbsolute(process.env.ICHART_QA_PRO_FIXTURE_SQL));
  await writeFile(process.env.ICHART_QA_PRO_FIXTURE_SQL, baseFixtureSQL, { mode: 0o600 });
  console.log(JSON.stringify({ fixtureOnly: true, path: process.env.ICHART_QA_PRO_FIXTURE_SQL,
    sha256: createHash("sha256").update(baseFixtureSQL).digest("hex"), prerequisites: names }));
} else {
  test("account-specific QA grants use real owner-bound PostgreSQL authority", async t => {
    const candidateSQL = await readFile(new URL(candidate, directory), "utf8");
    assert.ok(candidateSQL.trim().length > 1000, "The candidate migration must exist before execution.");
    const db = await PGlite.create({ extensions: { pgcrypto } });
    t.after(() => db.close());
    const clientCases = [];
    let failedScenarios = 0;
    let scenariosCompleted = false;
    t.after(async () => {
      const output = process.env.ICHART_QA_PRO_CLIENT_FIXTURES;
      if (!output || failedScenarios !== 0 || !scenariosCompleted) return;
      assert.ok(isAbsolute(output));
      await mkdir(new URL(".", pathToFileURL(output)), { recursive: true, mode: 0o700 });
      await writeFile(output, JSON.stringify({ schema: 1,
        sourceMigrationSHA256: createHash("sha256").update(candidateSQL).digest("hex"),
        baseFixtureSHA256: createHash("sha256").update(baseFixtureSQL).digest("hex"),
        cases: clientCases }, null, 2) + "\n", { mode: 0o600 });
    });
    try { await db.exec(baseFixtureSQL); }
    catch (error) { throw new Error(`Synthetic prerequisite fixture failed: ${error.message}`, { cause: error }); }
    await db.exec(candidateSQL);
    async function scenario(name, body) {
      await t.test(name, async () => {
        await db.exec("begin");
        try { await body(); }
        catch (error) { failedScenarios += 1; throw error; }
        finally { await db.exec("rollback"); }
      });
    }
    async function scalar(sql, params = []) { return Object.values((await db.query(sql, params)).rows[0])[0]; }
    async function role(name, ownerID = "") {
      assert.ok(["anon", "authenticated", "service_role"].includes(name));
      await db.exec(`set local role ${name}`);
      await db.query("select set_config('request.jwt.claim.sub',$1,true)", [ownerID]);
    }
    async function admin() {
      await db.exec("reset role");
      await db.query("select set_config('request.jwt.claim.sub','',true)");
    }
    async function denied(sql, params = [], expectedCode = "42501") {
      await db.exec("savepoint expected_denial");
      try { await assert.rejects(db.query(sql, params), error => error.code === expectedCode); }
      finally { await db.exec("rollback to savepoint expected_denial; release savepoint expected_denial"); }
    }
    async function grant(ownerID = owners.qa, revision = 0) {
      await role("service_role");
      return scalar("select public.grant_qa_pro_access($1::uuid,$2::bigint,$3,$4)", [ownerID, revision, reason, actor]);
    }
    async function revoke(ownerID = owners.qa, revision = 1) {
      await role("service_role");
      return scalar("select public.revoke_qa_pro_access($1::uuid,$2::bigint,$3,$4)", [ownerID, revision, "Synthetic QA completion", actor]);
    }
    async function subscription(ownerID = owners.qa) {
      await admin();
      return scalar("select to_jsonb(s) from public.subscriptions s where owner_id=$1", [ownerID]);
    }
    async function grantRow(ownerID = owners.qa) {
      await admin();
      return scalar("select to_jsonb(g) from private.qa_pro_access_grants g where owner_id=$1", [ownerID]);
    }
    async function access(ownerID = owners.qa) {
      await role("authenticated", ownerID);
      return { pro: await scalar("select public.current_user_has_active_pro()"),
        pdf: await scalar("select public.current_user_has_paid_setlist_cloud()") };
    }
    function authority(overrides = {}) {
      const now = Date.now();
      return { provider: "storekit", plan: "studioSubscription", status: "active",
        storekit_product_id: "com.ichart.app.pro.annual", storekit_original_transaction_id: originalID,
        storekit_app_account_token: owners.qa, storekit_environment: "production",
        app_store_status: "active", app_store_auto_renew_status: true,
        app_store_notification_type: "SUBSCRIBED", app_store_last_transaction_id: "100000000000101",
        app_store_signed_at: new Date(now - 60000).toISOString(),
        current_period_end: new Date(now + 86400000).toISOString(),
        entitlement_expires_at: new Date(now + 86400000).toISOString(),
        grace_period_expires_at: null, cloud_retention_deadline: null,
        cloud_retention_deleted_at: null, expiration_warning_sent_at: null,
        revoked_at: null, last_verified_at: new Date(now).toISOString(), ...overrides };
    }
    async function apply(patch, claimOwner = owners.qa) {
      await role("service_role");
      return scalar("select public.apply_storekit_subscription_authority($1::jsonb,$2::uuid)", [JSON.stringify(patch), claimOwner]);
    }
    function appleFields(row) {
      return Object.fromEntries(Object.entries(row).filter(([key]) => key.startsWith("storekit_") || key.startsWith("app_store_")
        || ["entitlement_expires_at", "grace_period_expires_at", "current_period_end", "revoked_at", "last_verified_at"].includes(key)));
    }
    async function content() {
      await admin();
      return { charts: (await db.query("select * from public.chart_documents order by id")).rows,
        snapshots: (await db.query("select * from public.chart_snapshots order by id")).rows,
        backups: (await db.query("select * from private.pdf_setlist_backups order by owner_id")).rows,
        objects: (await db.query("select * from storage.objects order by id")).rows };
    }
    async function pendingPost(ownerID = owners.qa) {
      await admin();
      await db.query(`insert into public.forum_songs(id,song_title,artist_name,normalized_song_title,normalized_artist_name,created_by)
        values ($1,'Synthetic song','Synthetic artist','synthetic song','synthetic artist',$2)`, [songID, ownerID]);
      await db.query(`insert into public.forum_chart_posts(id,song_id,owner_id,chart_title,arranger_credit,creator_display_name,layout_style,pdf_storage_path)
        values ($1,$2,$3,'Synthetic chart','Synthetic arranger','Synthetic tester','simpleChordSheet',$4)`,
      [postID, songID, ownerID, `${ownerID}/${postID}.pdf`]);
      await db.query("insert into storage.objects(bucket_id,name,owner_id) values ('forum_chart_pdfs',$1,$2)", [`${ownerID}/${postID}.pdf`, ownerID]);
    }
    async function publish(ownerID = owners.qa) {
      await role("service_role");
      return scalar("select public.publish_forum_chart_post($1::uuid,$2::uuid,32000,$3)", [postID, ownerID, digest]);
    }
    const manifest = { schema_version: 1,
      pdfs: [{ id: pdfID, content_sha256: digest, file_size_bytes: 256, item: { id: pdfID, title: "Synthetic PDF" } }],
      setlists: [{ id: setlistID, entries: [{ pdfItemID: pdfID }] }] };
    async function savePDFSetlist() {
      await role("authenticated", owners.qa);
      await db.query(`insert into storage.objects(bucket_id,name,owner_id,metadata)
        values ('setlist-pdfs',$1,$2,'{"mimetype":"application/pdf","size":256}')`, [`${owners.qa}/${digest}.pdf`, owners.qa]);
      return scalar("select public.commit_pdf_setlist_backup($1::uuid,0,$2::jsonb)", [owners.qa, JSON.stringify(manifest)]);
    }

    await scenario("ordinary and manual control accounts stay Basic while verified StoreKit retains Pro", async () => {
      assert.deepEqual(await access(), { pro: false, pdf: false });
      await admin();
      await db.query("update public.subscriptions set provider='manual',plan='studioSubscription',status='active' where owner_id=$1", [owners.control]);
      assert.deepEqual(await access(owners.control), { pro: false, pdf: false }, "A manual row alone must not become server QA authority");
      assert.equal((await apply(authority())).stored, true);
      assert.deepEqual(await access(), { pro: true, pdf: true }, "Existing paid admission must remain valid");
    });

    await scenario("only service administrators can grant, revoke or inspect grants", async () => {
      for (const identity of ["anon", "authenticated"]) {
        await role(identity, identity === "authenticated" ? owners.qa : "");
        await denied("select public.grant_qa_pro_access($1::uuid,0,$2,$3)", [owners.qa, reason, actor]);
        await denied("select public.revoke_qa_pro_access($1::uuid,0,$2,$3)", [owners.qa, reason, actor]);
        await denied("select public.qa_pro_access_status($1::uuid)", [owners.qa]);
        await denied("select * from private.qa_pro_access_grants");
        await denied("insert into private.qa_pro_access_grants(owner_id) values ($1::uuid)", [owners.qa]);
      }
      await grant();
      await role("service_role");
      assert.ok(await scalar("select public.qa_pro_access_status($1::uuid)", [owners.qa]));
    });

    await scenario("the independent service guard rejects a downgraded service session even under simulated ACL drift", async () => {
      // Deliberately loosen only this rolled-back synthetic transaction to
      // exercise the guard itself, separately from the real EXECUTE boundary.
      // A separate disposable database also contains session-authorization
      // changes, independently of the main fixture's RLS identities.
      const guardDB = await PGlite.create({ extensions: { pgcrypto } });
      try {
        await guardDB.exec(baseFixtureSQL);
        await guardDB.exec(candidateSQL);
        await guardDB.exec("begin; grant usage on schema private to authenticated, service_role");
        await guardDB.exec("grant execute on function private.qa_pro_access_status(uuid) to authenticated");
        await guardDB.exec("grant authenticated to service_role");
        await guardDB.exec("set local session authorization service_role");
        const serviceStatus = (await guardDB.query("select private.qa_pro_access_status($1::uuid) as status", [owners.qa])).rows[0].status;
        assert.equal(serviceStatus.revision, 0, "An actual direct service session is valid when no role override is active");
        await guardDB.exec("set local role authenticated; savepoint downgraded_role");
        await assert.rejects(guardDB.query("select private.qa_pro_access_status($1::uuid)", [owners.qa]),
          error => error.code === "42501" && error.message === "Service role required.");
      } finally {
        try { await guardDB.exec("rollback"); } finally { await guardDB.close(); }
      }
    });

    await scenario("public service wrappers work without private-schema USAGE while other roles remain denied", async () => {
      // Deployed September ACLs revoke the July private-schema USAGE grant.
      // Exercise that exact boundary without granting access to private names.
      await admin();
      await db.exec("revoke usage on schema private from service_role");
      await role("service_role");
      assert.equal(await scalar("select has_schema_privilege(current_user,'private','USAGE')"), false);
      const created = await grant();
      assert.equal(created.active, true);
      assert.equal((await scalar("select public.qa_pro_access_status($1::uuid)", [owners.qa])).revision, 1);
      const accepted = await apply(authority());
      assert.equal(accepted.stored, true);
      assert.equal(accepted.subscription.provider, "manual");
      const removed = await revoke();
      assert.equal(removed.active, false);
      assert.equal(removed.subscription_provider, "storekit");
      for (const identity of ["anon", "authenticated"]) {
        await role(identity, identity === "authenticated" ? owners.qa : "");
        await denied("select public.grant_qa_pro_access($1::uuid,2,$2,$3)", [owners.qa, reason, actor]);
        await denied("select public.revoke_qa_pro_access($1::uuid,2,$2,$3)", [owners.qa, reason, actor]);
        await denied("select public.qa_pro_access_status($1::uuid)", [owners.qa]);
        await denied("select public.apply_storekit_subscription_authority($1::jsonb,$2::uuid)", [JSON.stringify(authority()), owners.qa]);
      }
    });

    await scenario("a grant is owner-specific, leaves Apple fields and global policy unchanged, and is audited", async () => {
      const original = await subscription();
      const control = await subscription(owners.control);
      const globalPolicy = await scalar("select to_jsonb(p) from private.ichart_paid_feature_policy p where singleton");
      const savedContent = await content();
      await grant();
      const projected = await subscription();
      assert.deepEqual([projected.provider, projected.plan, projected.status], ["manual", "studioSubscription", "active"]);
      clientCases.push({ name: "fresh manual QA grant", record: projected, expectedStatus: "proActive" });
      assert.deepEqual(appleFields(projected), appleFields(original), "A QA grant must not invent Apple evidence");
      assert.deepEqual(await subscription(owners.control), control);
      const g = await grantRow();
      assert.equal(g.revision, 1);
      assert.equal(g.revoked_at, null);
      assert.deepEqual([g.underlying_provider, g.underlying_plan, g.underlying_status], [original.provider, original.plan, original.status]);
      assert.equal(await scalar("select count(*)::int from private.qa_pro_access_audit where owner_id=$1", [owners.qa]), 1);
      assert.deepEqual(await scalar("select to_jsonb(p) from private.ichart_paid_feature_policy p where singleton"), globalPolicy);
      assert.deepEqual(await content(), savedContent);
      assert.deepEqual(await access(), { pro: true, pdf: true });
      assert.deepEqual(await access(owners.control), { pro: false, pdf: false });
    });

    await scenario("invalid or ineligible owners cannot acquire a QA grant", async () => {
      for (const id of [owners.unverified, owners.banned, owners.anonymous]) {
        await role("service_role");
        await denied("select public.grant_qa_pro_access($1::uuid,0,$2,$3)", [id, reason, actor]);
      }
      await role("service_role");
      await denied("select public.grant_qa_pro_access($1::uuid,0,$2,$3)", ["91000000-0000-4000-8000-000000000099", reason, actor], "22023");
      await admin();
      assert.equal(await scalar("select count(*)::int from private.qa_pro_access_grants"), 0);
    });

    await scenario("malformed administration cannot create a grant or audit event", async () => {
      await role("service_role");
      for (const args of [[null, 0, reason, actor], [owners.qa, -1, reason, actor],
        [owners.qa, 0, "", actor], [owners.qa, 0, reason, ""],
        [owners.qa, 0, "x".repeat(501), actor], [owners.qa, 0, reason, "x".repeat(121)]]) {
        await denied("select public.grant_qa_pro_access($1::uuid,$2::bigint,$3,$4)", args, "22023");
      }
      await admin();
      assert.equal(await scalar("select count(*)::int from private.qa_pro_access_grants"), 0);
      assert.equal(await scalar("select count(*)::int from private.qa_pro_access_audit"), 0);
    });

    await scenario("grant revisions reject stale administration without changing access or audit", async () => {
      await grant();
      const before = await grantRow();
      const projected = await subscription();
      const count = await scalar("select count(*)::int from private.qa_pro_access_audit");
      await role("service_role");
      await denied("select public.grant_qa_pro_access($1::uuid,0,$2,$3)", [owners.qa, reason, actor], "40001");
      await denied("select public.revoke_qa_pro_access($1::uuid,0,$2,$3)", [owners.qa, reason, actor], "40001");
      assert.deepEqual(await grantRow(), before);
      assert.deepEqual(await subscription(), projected);
      assert.equal(await scalar("select count(*)::int from private.qa_pro_access_audit"), count);
    });

    await scenario("same-state administration is idempotent at the current revision", async () => {
      const empty = await revoke(owners.qa, 0);
      assert.equal(empty.revision, 0);
      assert.equal(empty.active, false);
      const created = await grant();
      assert.equal(created.revision, 1);
      const before = await grantRow();
      assert.deepEqual(await grant(owners.qa, 1), created);
      assert.deepEqual(await grantRow(), before);
      const removed = await revoke();
      assert.equal(removed.revision, 2);
      const after = await grantRow();
      assert.deepEqual(await revoke(owners.qa, 2), removed);
      assert.deepEqual(await grantRow(), after);
      assert.equal(await scalar("select count(*)::int from private.qa_pro_access_audit"), 2);
    });

    await scenario("phone verification also admits an otherwise eligible QA owner", async () => {
      await admin();
      await db.query("update auth.users set phone='+15555550199',phone_confirmed_at=now() where id=$1", [owners.unverified]);
      const granted = await grant(owners.unverified);
      assert.equal(granted.active, true);
      assert.deepEqual(await access(owners.unverified), { pro: true, pdf: true });
      assert.deepEqual(await access(owners.control), { pro: false, pdf: false });
    });

    await scenario("QA can publish a pending Forum PDF while a Basic owner remains denied", async () => {
      await pendingPost();
      await role("service_role");
      await denied("select public.publish_forum_chart_post($1::uuid,$2::uuid,32000,$3)", [postID, owners.qa, digest]);
      await grant();
      const published = await publish();
      assert.equal(published.status, "published");
      assert.equal(published.owner_id, owners.qa);
      await admin();
      assert.equal(await scalar("select count(*)::int from private.forum_chart_pdf_provenance where post_id=$1", [postID]), 1);
    });

    await scenario("QA Forum access still requires the correct owner and valid stored PDF provenance", async () => {
      await pendingPost();
      await grant();
      await grant(owners.control);
      await role("service_role");
      await denied("select public.publish_forum_chart_post($1::uuid,$2::uuid,32000,$3)", [postID, owners.control, digest]);
      await denied("select public.publish_forum_chart_post($1::uuid,$2::uuid,10485761,$3)", [postID, owners.qa, digest], "22023");
      await admin();
      await db.query("delete from storage.objects where bucket_id='forum_chart_pdfs' and name=$1", [`${owners.qa}/${postID}.pdf`]);
      await role("service_role");
      await denied("select public.publish_forum_chart_post($1::uuid,$2::uuid,32000,$3)", [postID, owners.qa, digest], "22023");
      await admin();
      assert.equal(await scalar("select status from public.forum_chart_posts where id=$1", [postID]), "pending");
      assert.equal(await scalar("select count(*)::int from private.forum_chart_pdf_provenance where post_id=$1", [postID]), 0);
    });

    await scenario("QA cloud/PDF/setlist access stays owner-bound and content-addressed", async () => {
      await grant();
      const backup = await savePDFSetlist();
      assert.equal(backup.version, 1);
      assert.deepEqual(backup.manifest, manifest);
      await role("authenticated", owners.qa);
      assert.deepEqual((await scalar("select public.get_pdf_setlist_backup($1::uuid)", [owners.qa])).manifest, manifest);
      await denied("select public.get_pdf_setlist_backup($1::uuid)", [owners.control]);
      await role("authenticated", owners.control);
      await denied("select public.get_pdf_setlist_backup($1::uuid)", [owners.qa]);
      await denied("select public.commit_pdf_setlist_backup($1::uuid,0,$2::jsonb)", [owners.control, JSON.stringify(manifest)]);
      assert.equal(await scalar("select count(*)::int from storage.objects where bucket_id='setlist-pdfs'"), 0);
      await denied("insert into storage.objects(bucket_id,name,owner_id) values ('setlist-pdfs',$1,$2)", [`${owners.qa}/${"b".repeat(64)}.pdf`, owners.control]);
      await role("authenticated", owners.qa);
      const before = await scalar("select name from storage.objects where bucket_id='setlist-pdfs'");
      const update = await db.query("update storage.objects set name=$1 where bucket_id='setlist-pdfs'", [`${owners.qa}/${"b".repeat(64)}.pdf`]);
      assert.equal(update.affectedRows, 0, "Immutable PDF RLS may hide the update target rather than raise");
      assert.equal(await scalar("select name from storage.objects where bucket_id='setlist-pdfs'"), before);
    });

    await scenario("QA can sync its own charts and source snapshots without exposing another owner", async () => {
      await grant();
      const nextChart = "92000000-0000-4000-8000-000000000002";
      const nextSnapshot = "93000000-0000-4000-8000-000000000002";
      await role("authenticated", owners.qa);
      assert.equal(await scalar("select count(*)::int from public.subscriptions where owner_id=$1 and provider='manual' and plan='studioSubscription' and status='active'", [owners.qa]), 1);
      assert.equal(await scalar("select count(*)::int from public.chart_documents"), 1);
      await db.query("insert into public.chart_documents(id,owner_id,title,layout_style) values ($1,$2,'Synthetic cloud chart','rhythmSectionSheet')", [nextChart, owners.qa]);
      await db.query("insert into public.chart_snapshots(id,chart_id,owner_id,version,chart_json) values ($1,$2,$3,1,$4::jsonb)",
        [nextSnapshot, nextChart, owners.qa, JSON.stringify({ sourceInkData: "synthetic-cloud-archive", chords: ["synthetic-G7"] })]);
      await db.query("update public.chart_documents set latest_snapshot_id=$1 where id=$2", [nextSnapshot, nextChart]);
      assert.equal(await scalar("select chart_json->>'sourceInkData' from public.chart_snapshots where id=$1", [nextSnapshot]), "synthetic-cloud-archive");
      await denied("insert into public.chart_documents(owner_id,title,layout_style) values ($1,'Foreign owner','simpleChordSheet')", [owners.control]);
      await role("authenticated", owners.control);
      assert.equal(await scalar("select count(*)::int from public.chart_documents"), 0);
      assert.equal(await scalar("select count(*)::int from public.chart_snapshots"), 0);
      assert.equal(await scalar("select count(*)::int from public.subscriptions where owner_id=$1", [owners.qa]), 0);
      await denied("insert into public.chart_documents(owner_id,title,layout_style) values ($1,'Basic cloud write','simpleChordSheet')", [owners.control]);
    });

    await scenario("StoreKit claims retain truthful Apple fields while persisting and returning the QA projection", async () => {
      const patch = authority();
      await grant();
      const response = await apply(patch);
      assert.equal(response.stored, true);
      assert.equal(response.mapping_status, "claimed");
      assert.deepEqual([response.subscription.provider, response.subscription.plan, response.subscription.status], ["manual", "studioSubscription", "active"]);
      const stored = await subscription();
      clientCases.push({ name: "accepted genuine StoreKit claim with independent QA", record: response.subscription, expectedStatus: "proActive" });
      assert.deepEqual(response.subscription, stored);
      assert.equal(stored.storekit_product_id, patch.storekit_product_id);
      assert.equal(stored.storekit_original_transaction_id, patch.storekit_original_transaction_id);
      assert.equal(stored.app_store_status, "active");
      assert.equal(stored.app_store_last_transaction_id, patch.app_store_last_transaction_id);
      assert.equal(new Date(stored.entitlement_expires_at).toISOString(), patch.entitlement_expires_at);
      const g = await grantRow();
      assert.deepEqual([g.underlying_provider, g.underlying_plan, g.underlying_status], ["storekit", "studioSubscription", "active"]);
      assert.deepEqual(await access(), { pro: true, pdf: true });
    });

    await scenario("genuine cancellation, expiry and refund update billing truth without removing independent QA", async () => {
      await grant();
      const first = authority();
      await apply(first);
      const cancellation = authority({ app_store_auto_renew_status: false, app_store_notification_type: "DID_CHANGE_RENEWAL_STATUS",
        app_store_notification_uuid: "98000000-0000-4000-8000-000000000001", app_store_signed_at: new Date(Date.now() - 30000).toISOString() });
      assert.equal((await apply(cancellation, null)).stored, true);
      assert.deepEqual(await access(), { pro: true, pdf: true });
      const expired = authority({ status: "expired", app_store_status: "expired", app_store_auto_renew_status: false,
        app_store_notification_type: "EXPIRED", app_store_notification_uuid: "98000000-0000-4000-8000-000000000002",
        app_store_signed_at: new Date(Date.now() - 20000).toISOString(),
        entitlement_expires_at: new Date(Date.now() - 86400000).toISOString(), cloud_retention_deadline: new Date(Date.now() - 3600000).toISOString() });
      assert.equal((await apply(expired, null)).stored, true);
      assert.equal((await subscription()).app_store_status, "expired");
      clientCases.push({ name: "genuine Apple expiry while QA stays active", record: await subscription(), expectedStatus: "proActive" });
      assert.equal((await grantRow()).underlying_status, "expired");
      assert.deepEqual(await access(), { pro: true, pdf: true });
      const refund = { ...expired, app_store_status: "refunded", app_store_notification_type: "REFUND",
        app_store_notification_uuid: "98000000-0000-4000-8000-000000000003", app_store_signed_at: new Date(Date.now() - 10000).toISOString(),
        revoked_at: new Date(Date.now() - 5000).toISOString() };
      assert.equal((await apply(refund, null)).stored, true);
      assert.equal((await subscription()).app_store_status, "refunded");
      clientCases.push({ name: "genuine Apple refund while QA stays active", record: await subscription(), expectedStatus: "proActive" });
      assert.equal((await grantRow()).underlying_status, "expired");
      assert.deepEqual(await access(), { pro: true, pdf: true });
    });

    await scenario("sparse StoreKit updates retain the actual underlying authority instead of the QA projection", async () => {
      await apply(authority());
      await grant();
      const renewal = { storekit_original_transaction_id: originalID,
        app_store_signed_at: new Date(Date.now() - 20000).toISOString(),
        app_store_notification_uuid: "98000000-0000-4000-8000-000000000005",
        app_store_auto_renew_status: false };
      const response = await apply(renewal, null);
      assert.equal(response.stored, true);
      assert.deepEqual([response.subscription.provider, response.subscription.plan, response.subscription.status],
        ["manual", "studioSubscription", "active"]);
      let underlying = await grantRow();
      assert.deepEqual([underlying.underlying_provider, underlying.underlying_plan, underlying.underlying_status],
        ["storekit", "studioSubscription", "active"]);
      assert.equal((await subscription()).app_store_auto_renew_status, false);
      const expiry = { storekit_original_transaction_id: originalID,
        app_store_signed_at: new Date(Date.now() - 10000).toISOString(),
        app_store_notification_uuid: "98000000-0000-4000-8000-000000000006",
        status: "expired", app_store_status: "expired", entitlement_expires_at: new Date(Date.now() - 1000).toISOString() };
      assert.equal((await apply(expiry, null)).stored, true);
      underlying = await grantRow();
      assert.deepEqual([underlying.underlying_provider, underlying.underlying_plan, underlying.underlying_status],
        ["storekit", "studioSubscription", "expired"]);
      assert.deepEqual(await access(), { pro: true, pdf: true });
      await revoke();
      const restored = await subscription();
      assert.deepEqual([restored.provider, restored.plan, restored.status], ["storekit", "studioSubscription", "expired"]);
      assert.deepEqual(await access(), { pro: false, pdf: false });
    });

    await scenario("explicit null StoreKit authority still fails atomically instead of becoming a sparse omission", async () => {
      await grant();
      await apply(authority());
      const beforeSubscription = await subscription();
      const beforeGrant = await grantRow();
      for (const [index, field] of ["provider", "plan", "status"].entries()) {
        const uuid = `98000000-0000-4000-8000-00000000001${index}`;
        const invalid = authority({ [field]: null, app_store_notification_uuid: uuid,
          app_store_signed_at: new Date(Date.now() - 10000).toISOString() });
        await role("service_role");
        await denied("select public.apply_storekit_subscription_authority($1::jsonb,null::uuid)", [JSON.stringify(invalid)], "23502");
        assert.deepEqual(await subscription(), beforeSubscription);
        assert.deepEqual(await grantRow(), beforeGrant);
        assert.equal(await scalar("select count(*)::int from public.app_store_notification_events where notification_uuid=$1", [uuid]), 0,
          "Rejected authority cannot consume a genuine notification UUID or update the retained tuple");
      }
    });

    await scenario("duplicate, stale and foreign-owner StoreKit updates cannot corrupt QA or replay ownership", async () => {
      await grant();
      const first = authority();
      await apply(first);
      const notification = authority({ app_store_notification_uuid: "98000000-0000-4000-8000-000000000004",
        app_store_signed_at: new Date(Date.now() - 10000).toISOString() });
      assert.equal((await apply(notification, null)).stored, true);
      const before = await subscription();
      const beforeGrant = await grantRow();
      const duplicate = await apply(notification, null);
      assert.equal(duplicate.stored, false);
      assert.equal(duplicate.mapping_status, "duplicate_notification");
      const stale = await apply(authority({ status: "expired", app_store_status: "expired", app_store_signed_at: new Date(Date.now() - 120000).toISOString() }));
      assert.equal(stale.stored, false);
      assert.equal(stale.mapping_status, "stale_transaction_claim");
      const foreign = await apply(authority({ storekit_app_account_token: owners.control }), owners.control);
      assert.equal(foreign.stored, false);
      assert.equal(foreign.mapping_status, "original_transaction_owner_conflict");
      assert.deepEqual(await subscription(), before);
      assert.deepEqual(await grantRow(), beforeGrant);
      assert.equal((await subscription(owners.control)).provider, "none");
    });

    await scenario("revocation restores the latest actual expired state and gives QA-era content a retention floor", async () => {
      await grant();
      await savePDFSetlist();
      await apply(authority());
      const expired = authority({ status: "expired", app_store_status: "expired", app_store_signed_at: new Date(Date.now() - 1000).toISOString(),
        entitlement_expires_at: new Date(Date.now() - 86400000).toISOString(), cloud_retention_deadline: new Date(Date.now() - 3600000).toISOString() });
      await apply(expired);
      const preserved = await content();
      const beforeTime = await scalar("select extract(epoch from now()) * 1000");
      await revoke();
      const restored = await subscription();
      assert.deepEqual([restored.provider, restored.plan, restored.status], ["storekit", "studioSubscription", "expired"]);
      assert.equal(restored.app_store_status, "expired");
      clientCases.push({ name: "QA revoked with latest genuine expired authority", record: restored, expectedStatus: "proExpired" });
      assert.ok(Date.parse(restored.cloud_retention_deadline) >= Number(beforeTime) + 30 * 86400000 - 1);
      assert.ok((await grantRow()).revoked_at);
      assert.equal((await grantRow()).revision, 2);
      assert.deepEqual(await content(), preserved, "Revocation must not delete QA-era charts, ink, PDFs or setlists");
      assert.deepEqual(await access(), { pro: false, pdf: false });
      await role("authenticated", owners.qa);
      await denied("select public.get_pdf_setlist_backup($1::uuid)", [owners.qa]);
      await apply({ ...expired, app_store_signed_at: new Date(Date.now()).toISOString(), app_store_last_transaction_id: "100000000000102" });
      const updated = await subscription();
      assert.ok(Date.parse(updated.cloud_retention_deadline) >= Number(beforeTime) + 30 * 86400000 - 1,
        "A later truthful Apple refresh must not remove the QA preservation interval");
      await role("service_role");
      const retention = await scalar("select public.run_subscription_retention_jobs(now()+interval '365 days')");
      assert.equal(retention.retention_status, "paused_free_access", "QA grants must not reactivate parked destructive retention");
      assert.equal((await db.query("select * from public.claim_subscription_retention_events(25)")).rows.length, 0);
      assert.deepEqual(await content(), preserved, "The guarded retention entry points must leave all content intact");
    });

    await scenario("revocation restores a still-active genuine purchase, and regrant retains that authority", async () => {
      await apply(authority());
      await grant();
      await revoke();
      assert.deepEqual(await access(), { pro: true, pdf: true });
      assert.equal((await subscription()).provider, "storekit");
      clientCases.push({ name: "QA revoked with still-active genuine paid authority", record: await subscription(), expectedStatus: "proActive" });
      await grant(owners.qa, 2);
      const g = await grantRow();
      assert.equal(g.revision, 3);
      assert.equal(g.revoked_at, null);
      assert.equal(g.underlying_provider, "storekit");
      assert.deepEqual(await access(), { pro: true, pdf: true });
    });

    await scenario("revocation without a purchase returns the account to its original Basic authority", async () => {
      const before = await subscription();
      await grant();
      await revoke();
      const restored = await subscription();
      assert.deepEqual([restored.provider, restored.plan, restored.status], [before.provider, before.plan, before.status]);
      assert.deepEqual(appleFields(restored), appleFields(before));
      assert.deepEqual(await access(), { pro: false, pdf: false });
      clientCases.push({ name: "QA revoked without an underlying purchase", record: restored, expectedStatus: "basic" });
    });

    await scenario("account bans, verification loss and PDF deletion fences still override QA admission", async () => {
      await grant();
      for (const update of ["banned_until=now()+interval '1 day'", "email_confirmed_at=null", "is_anonymous=true", "deleted_at=now()"]) {
        await admin();
        await db.exec("savepoint account_boundary");
        await db.query(`update auth.users set ${update} where id=$1`, [owners.qa]);
        assert.deepEqual(await access(), { pro: false, pdf: false });
        assert.equal(await scalar("select count(*)::int from public.subscriptions where owner_id=$1", [owners.qa]), 0,
          "An ineligible QA owner must not receive a fresh manual projection");
        await db.exec("rollback to savepoint account_boundary; release savepoint account_boundary");
      }
      await admin();
      await db.query("insert into private.pdf_setlist_deletion_fences(owner_id) values ($1)", [owners.qa]);
      const result = await access();
      assert.deepEqual(result, { pro: false, pdf: false });
      await role("authenticated", owners.qa);
      await denied("select public.get_pdf_setlist_backup($1::uuid)", [owners.qa]);
    });

    await scenario("restored account eligibility can explicitly recover its QA projection without losing Apple truth", async () => {
      await apply(authority());
      await grant();
      const control = await subscription(owners.control);
      const preserved = await content();
      await admin();
      await db.query("update auth.users set banned_until=now()+interval '1 day' where id=$1", [owners.qa]);
      const expired = authority({ status: "expired", app_store_status: "expired",
        app_store_notification_uuid: "98000000-0000-4000-8000-000000000020",
        app_store_signed_at: new Date(Date.now() - 10000).toISOString(),
        entitlement_expires_at: new Date(Date.now() - 86400000).toISOString(),
        cloud_retention_deadline: new Date(Date.now() - 3600000).toISOString() });
      assert.equal((await apply(expired, null)).stored, true);
      assert.deepEqual(await access(), { pro: false, pdf: false });
      const unprojected = await subscription();
      assert.deepEqual([unprojected.provider, unprojected.plan, unprojected.status], ["storekit", "studioSubscription", "expired"]);
      await admin();
      await db.query("update auth.users set banned_until=null where id=$1", [owners.qa]);
      assert.deepEqual(await access(), { pro: true, pdf: true });
      assert.deepEqual(await subscription(), unprojected, "Eligibility restoration alone does not rewrite the saved client projection");
      clientCases.push({ name: "eligibility restored before explicit QA projection recovery", record: unprojected, expectedStatus: "proExpired" });
      const truth = appleFields(unprojected);
      const beforeTime = Number(await scalar("select extract(epoch from clock_timestamp()) * 1000"));
      assert.equal((await revoke(owners.qa, 1)).revision, 2);
      const regranted = await grant(owners.qa, 2);
      assert.equal(regranted.revision, 3);
      const recovered = await subscription();
      assert.deepEqual([recovered.provider, recovered.plan, recovered.status], ["manual", "studioSubscription", "active"]);
      assert.deepEqual(appleFields(recovered), truth);
      assert.ok(Date.parse(recovered.cloud_retention_deadline) >= beforeTime + 30 * 86400000 - 1);
      const latest = await grantRow();
      assert.deepEqual([latest.underlying_provider, latest.underlying_plan, latest.underlying_status], ["storekit", "studioSubscription", "expired"]);
      assert.deepEqual(await subscription(owners.control), control);
      assert.deepEqual(await access(owners.control), { pro: false, pdf: false });
      assert.deepEqual(await content(), preserved);
      clientCases.push({ name: "explicit QA recovery retains latest expired Apple evidence", record: recovered, expectedStatus: "proActive" });
    });

    await scenario("account deletion cascades private grant data without affecting another owner", async () => {
      await grant();
      const control = await subscription(owners.control);
      await admin();
      await db.query("delete from auth.users where id=$1", [owners.qa]);
      assert.equal(await scalar("select count(*)::int from private.qa_pro_access_grants where owner_id=$1", [owners.qa]), 0);
      assert.deepEqual(await subscription(owners.control), control);
    });
    scenariosCompleted = true;
  });
}
