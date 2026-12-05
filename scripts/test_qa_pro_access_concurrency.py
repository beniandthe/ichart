#!/usr/bin/env python3
"""Real PostgreSQL sessions for the account-specific QA access migration.

This creates only a new, private synthetic cluster with a Unix socket and no
TCP listener. It ignores inherited libpq settings and never accepts a database
URL. Auth and Storage service prerequisites are modeled; actual PostgreSQL
transaction locks and the tracked migrations are exercised unchanged.
"""
from __future__ import annotations

import argparse
import concurrent.futures
from contextlib import contextmanager
from collections import deque
from datetime import datetime, timezone
import getpass
import hashlib
import json
import os
from pathlib import Path
import random
import selectors
import shutil
import subprocess
import tempfile
import threading
import time
import uuid


ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "supabase/migrations"
QA_MIGRATION = "20261205152335_qa_pro_access_grants.sql"
TAIL = [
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
    QA_MIGRATION,
]

FIXTURE_SCRIPT = ROOT / "scripts/test_qa_pro_access_grants.mjs"


def now():
    return datetime.now(timezone.utc).isoformat()


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def literal(value):
    return "'" + str(value).replace("'", "''") + "'"


def json_sql(value):
    return literal(json.dumps(value, separators=(",", ":"))) + "::jsonb"


def service(sql):
    return "set local role service_role; " + sql


def owner_sql(owner, sql):
    return ("set local role authenticated; set local request.jwt.claim.sub="
            + literal(owner) + "; " + sql)


def rejected(expression, code):
    # Unexpected success and any different error still fail ON_ERROR_STOP.
    return ("do $$ begin perform " + expression
            + "; raise exception 'Expected SQLSTATE " + code + "'; "
            + "exception when sqlstate '" + code + "' then null; end $$; "
            + "select 'denied-" + code + "';")


def grant_expression(owner, revision=0):
    return ("public.grant_qa_pro_access(" + literal(owner) + "::uuid,"
            + str(revision) + "::bigint,'Synthetic concurrency QA','synthetic-concurrency-admin')")


def revoke_expression(owner, revision=1):
    return ("public.revoke_qa_pro_access(" + literal(owner) + "::uuid,"
            + str(revision) + "::bigint,'Synthetic QA completed','synthetic-concurrency-admin')")


def authority_expression(patch, owner=None):
    return ("public.apply_storekit_subscription_authority(" + json_sql(patch) + ","
            + (literal(owner) + "::uuid" if owner else "null::uuid") + ")")


def authority(owner, original=None, expired=False, transaction="100000000000101"):
    stamp = datetime.now(timezone.utc)
    from datetime import timedelta
    ends = stamp + timedelta(days=-3 if expired else 1)
    return {
        "provider": "storekit", "plan": "studioSubscription", "status": "inactive" if expired else "active",
        "storekit_product_id": "com.ichart.app.pro.annual",
        "storekit_original_transaction_id": original or str(random.SystemRandom().randrange(10**15, 10**16)),
        "storekit_app_account_token": owner, "storekit_environment": "production",
        "app_store_status": "expired" if expired else "active", "app_store_auto_renew_status": not expired,
        "app_store_notification_type": "EXPIRED" if expired else "SUBSCRIBED",
        "app_store_last_transaction_id": transaction,
        "app_store_signed_at": (stamp - timedelta(seconds=1 if expired else 60)).isoformat(),
        "current_period_end": ends.isoformat(), "entitlement_expires_at": ends.isoformat(),
        "grace_period_expires_at": None, "revoked_at": None,
        "cloud_retention_deadline": (stamp - timedelta(days=1)).isoformat() if expired else None,
        "cloud_retention_deleted_at": None, "expiration_warning_sent_at": None,
        "last_verified_at": stamp.isoformat(),
    }


class Session:
    def __init__(self, cluster, name):
        self.cluster = cluster
        self.name = name
        self.buffer = b""
        self.errors = deque(maxlen=100)
        self.lock = threading.Lock()
        self.pool = concurrent.futures.ThreadPoolExecutor(max_workers=1)
        self.proc = subprocess.Popen(
            cluster.psql_args(), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, env=cluster.env | {"PGAPPNAME": "ichart-qa-" + name},
        )
        self.err_thread = threading.Thread(target=self._stderr, daemon=True)
        self.err_thread.start()
        self.pid = int(self.command("select pg_backend_pid();"))
        cluster.sessions.append(self)

    def _stderr(self):
        for line in iter(self.proc.stderr.readline, b""):
            self.errors.append(line.decode("utf-8", "replace").rstrip())

    def command(self, sql, timeout=20):
        with self.lock:
            marker = "ICHART_QA_DONE_" + uuid.uuid4().hex
            self.proc.stdin.write((sql + "\n\\echo " + marker + "\n").encode())
            self.proc.stdin.flush()
            lines = []
            end = time.monotonic() + timeout
            selector = selectors.DefaultSelector()
            selector.register(self.proc.stdout, selectors.EVENT_READ)
            try:
                while True:
                    while b"\n" in self.buffer:
                        line, self.buffer = self.buffer.split(b"\n", 1)
                        text = line.decode("utf-8", "replace").rstrip("\r")
                        if text == marker:
                            return "\n".join(x for x in lines if x)
                        lines.append(text)
                    remaining = end - time.monotonic()
                    if remaining <= 0:
                        raise AssertionError(self.name + ": SQL command exceeded its bound")
                    if not selector.select(min(remaining, 0.1)):
                        if self.proc.poll() is not None:
                            time.sleep(0.02)
                            raise AssertionError(self.name + ": psql exited: " + "\n".join(self.errors))
                        continue
                    chunk = os.read(self.proc.stdout.fileno(), 65536)
                    if not chunk:
                        time.sleep(0.02)
                        raise AssertionError(self.name + ": SQL session closed: " + "\n".join(self.errors))
                    self.buffer += chunk
            finally:
                selector.close()

    def start(self, sql):
        return self.pool.submit(self.command, sql)

    def close(self):
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=2)
        self.pool.shutdown(wait=True, cancel_futures=True)


class Cluster:
    def __init__(self, binary_dir, output):
        self.bin = Path(binary_dir).resolve()
        self.out = Path(output).resolve()
        self.out.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix="run-", dir=self.out))
        self.root.chmod(0o700)
        self.data = self.root / "data"
        # Keep the socket path short even when the platform's temporary output
        # directory has a long prefix (as on macOS). mkdtemp is owner-only.
        self.socket = Path(tempfile.mkdtemp(prefix="iqa-")).resolve()
        if len(str(self.socket)) > 86:
            raise AssertionError("Private socket path exceeds safe platform length")
        self.log = self.root / "postgres.log"
        self.port = str(random.SystemRandom().randrange(20000, 60000))
        self.user = getpass.getuser()
        self.sessions = []
        password_file = self.root / "empty.pgpass"
        password_file.write_text("")
        password_file.chmod(0o600)
        # No inherited database endpoint, password, service file or psql rc.
        self.env = {"PATH": os.defpath, "LC_ALL": "C", "TZ": "UTC",
                    "PGCONNECT_TIMEOUT": "5", "PGPASSFILE": str(password_file)}
        self.started = False
        self.stopped = False
        self.events = []

    def run(self, program, args, timeout=30, input_text=None, check=True):
        result = subprocess.run([str(self.bin / program), *args], env=self.env,
                                input=input_text, text=True, capture_output=True, timeout=timeout)
        if check and result.returncode:
            raise AssertionError(program + " failed: " + result.stderr[-4000:])
        return result

    def start(self):
        self.version = self.run("psql", ["--version"]).stdout.strip()
        self.run("initdb", ["-D", str(self.data), "--auth-local=trust", "--auth-host=reject",
                            "--no-locale", "-E", "UTF8", "--no-instructions"], timeout=45)
        with (self.data / "postgresql.conf").open("a") as f:
            f.write("\nlisten_addresses = ''\nport = " + self.port
                    + "\nunix_socket_directories = " + literal(self.socket)
                    + "\nunix_socket_permissions = 0700\nshared_buffers = '16MB'\nmax_connections = 16\n")
        self.run("pg_ctl", ["-D", str(self.data), "-l", str(self.log), "-w", "-t", "15", "start"], timeout=20)
        self.started = True
        assert self.query("show listen_addresses;") == ""
        assert self.query("show unix_socket_directories;") == str(self.socket)
        self.events.append({"event": "private_cluster_started", "at": now(),
                            "socket": str(self.socket), "listen_addresses": "", "version": self.version})

    def psql_args(self):
        return [str(self.bin / "psql"), "-X", "-qAt", "-v", "ON_ERROR_STOP=1",
                "-h", str(self.socket), "-p", self.port, "-U", self.user, "-d", "postgres"]

    def query(self, sql, timeout=20):
        result = subprocess.run(self.psql_args() + ["-c", sql], env=self.env,
                                text=True, capture_output=True, timeout=timeout)
        if result.returncode:
            raise AssertionError("Synthetic SQL failed: " + result.stderr[-4000:])
        return result.stdout.strip()

    def execute_script(self, sql_bytes, timeout):
        # Linux limits each argv item independently of total ARG_MAX. Stream
        # large fixtures byte-exactly to psql instead of putting SQL in argv.
        assert isinstance(sql_bytes, bytes)
        result = subprocess.run(self.psql_args() + ["--single-transaction", "--file", "-"],
                                env=self.env, input=sql_bytes, capture_output=True, timeout=timeout)
        if result.returncode:
            raise AssertionError("Synthetic SQL script failed: "
                                 + result.stderr[-4000:].decode("utf-8", "replace"))
        self.events.append({"event": "script_loaded", "at": now(), "transport": "stdin",
                            "byteCount": len(sql_bytes),
                            "sha256": hashlib.sha256(sql_bytes).hexdigest(),
                            "singleTransaction": True, "onErrorStop": True,
                            "timeoutSeconds": timeout})

    def session(self, name):
        return Session(self, name)

    def blocked_by(self, waiting, holder):
        assert waiting.pid != holder.pid
        end = time.monotonic() + 8
        while time.monotonic() < end:
            observed = self.query("select case when exists(select 1 from pg_stat_activity where pid="
                                  + str(waiting.pid) + " and wait_event_type='Lock' and "
                                  + str(holder.pid) + "=any(pg_blocking_pids(pid))) then 'blocked' else 'not-blocked' end;")
            if observed == "blocked":
                self.events.append({"event": "actual_lock_wait", "at": now(),
                                    "waiting_pid": waiting.pid, "blocking_pid": holder.pid,
                                    "waiting_session": waiting.name, "blocking_session": holder.name})
                return
            time.sleep(0.025)
        raise AssertionError(f"Backend {waiting.pid} did not wait on backend {holder.pid}")

    def stop(self):
        for session in self.sessions:
            session.close()
        if self.started:
            self.run("pg_ctl", ["-D", str(self.data), "-m", "fast", "-w", "-t", "15", "stop"], timeout=20)
            status = self.run("pg_ctl", ["-D", str(self.data), "status"], check=False)
            assert status.returncode == 3 and not (self.data / "postmaster.pid").exists()
        self.stopped = True
        self.events.append({"event": "private_cluster_stopped", "at": now(), "verified_not_running": True})


@contextmanager
def sessions(db, *names):
    opened = [db.session(name) for name in names]
    try:
        yield opened
    finally:
        for session in reversed(opened):
            session.close()


def query_json(db, sql):
    output = db.query(sql)
    return json.loads(output) if output else None


def transaction_json(db, sql):
    return query_json(db, "begin; " + sql + " commit;")


def seed_owner(db):
    owner = str(uuid.uuid4())
    db.query("insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data) values ("
             + literal(owner) + "::uuid," + literal(owner + "@example.test")
             + ",now(),'{\"first_name\":\"Synthetic\",\"last_name\":\"Concurrency\"}');")
    return owner


def subscription(db, owner):
    return query_json(db, "select to_jsonb(s) from public.subscriptions s where owner_id=" + literal(owner) + "::uuid;")


def grant_row(db, owner):
    return query_json(db, "select to_jsonb(g) from private.qa_pro_access_grants g where owner_id=" + literal(owner) + "::uuid;")


def access(db, owner):
    return transaction_json(db, owner_sql(owner,
        "select jsonb_build_object('pro',public.current_user_has_active_pro(),"
        "'pdf',public.current_user_has_paid_setlist_cloud());"))


def grant(db, owner, revision=0):
    return transaction_json(db, service("select " + grant_expression(owner, revision) + ";"))


def apply_authority(db, patch, owner=None):
    return transaction_json(db, service("select " + authority_expression(patch, owner) + ";"))


def manual_projection(row):
    assert [row["provider"], row["plan"], row["status"]] == ["manual", "studioSubscription", "active"], row


def retention_is_future(db, owner):
    # Check the promised fresh protection interval and that a later Apple input
    # cannot erase it; merely being a few seconds in the future is insufficient.
    assert db.query("select s.cloud_retention_deadline >= g.retention_protected_until "
                    "and g.retention_protected_until >= now() + interval '29 days' "
                    "from public.subscriptions s join private.qa_pro_access_grants g using(owner_id) "
                    "where s.owner_id=" + literal(owner) + "::uuid;") == "t", \
        "Revocation and later Apple input must preserve the fresh 30-day content-retention protection"


def pending_post(db, owner):
    song, post = str(uuid.uuid4()), str(uuid.uuid4())
    title = "Synthetic concurrency song " + song
    db.query("insert into public.forum_songs(id,song_title,artist_name,normalized_song_title,normalized_artist_name,created_by) values ("
             + literal(song) + "::uuid," + literal(title) + ",'Synthetic artist',"
             + literal(title.lower()) + ",'synthetic artist'," + literal(owner) + "::uuid);"
             + "insert into public.forum_chart_posts(id,song_id,owner_id,chart_title,arranger_credit,creator_display_name,layout_style,pdf_storage_path,status) values ("
             + ",".join([literal(post) + "::uuid", literal(song) + "::uuid", literal(owner) + "::uuid",
                          "'Synthetic chart'", "'Synthetic arranger'", "'Synthetic tester'", "'simpleChordSheet'",
                          literal(owner + "/" + post + ".pdf"), "'pending'"]) + ");"
             + "insert into storage.objects(bucket_id,name,owner,owner_id,metadata) values ('forum_chart_pdfs',"
             + literal(owner + "/" + post + ".pdf") + "," + literal(owner) + "::uuid," + literal(owner)
             + ",'{\"size\":128,\"mimetype\":\"application/pdf\"}');")
    return post


def publish_expression(owner, post):
    return ("public.publish_forum_chart_post(" + literal(post) + "::uuid," + literal(owner)
            + "::uuid,128,'" + "a" * 64 + "')")


def post_state(db, post):
    return query_json(db, "select jsonb_build_object('status',p.status,'proofs',"
                      "(select count(*) from private.forum_chart_pdf_provenance where post_id=p.id)) "
                      "from public.forum_chart_posts p where p.id=" + literal(post) + "::uuid;")


def pdf_lock(owner):
    return "pg_advisory_xact_lock(hashtextextended('pdf-setlist:' || " + literal(owner) + ",0))"


def empty_backup_expression(owner):
    return ("public.commit_pdf_setlist_backup(" + literal(owner)
            + "::uuid,0,'{\"schema_version\":1,\"pdfs\":[],\"setlists\":[]}'::jsonb)")


def run_scenarios(db):
    results = []

    def scenario(name, body):
        started = now()
        before = len(db.events)
        try:
            body()
            results.append({"name": name, "startedUTC": started, "completedUTC": now(),
                            "passed": True, "observedLockWaits": len(db.events) - before})
            print(json.dumps({"scenario": name, "result": "PASS"}), flush=True)
        except Exception as error:
            results.append({"name": name, "startedUTC": started, "completedUTC": now(),
                            "passed": False, "error": str(error), "observedLockWaits": len(db.events) - before})
            print(json.dumps({"scenario": name, "result": "FAIL", "error": str(error)}), flush=True)

    def same_revision():
        owner = seed_owner(db)
        with sessions(db, "cas-first", "cas-second") as (first, second):
            first.command("begin; " + service("select " + grant_expression(owner) + ";"))
            pending = second.start("begin; " + service(rejected(grant_expression(owner), "40001")) + " commit;")
            db.blocked_by(second, first)
            first.command("commit;")
            assert pending.result(timeout=10) == "denied-40001"
        assert grant_row(db, owner)["revision"] == 1
        assert db.query("select count(*) from private.qa_pro_access_audit where owner_id=" + literal(owner) + "::uuid;") == "1"
    scenario("same-revision competing grants have one winner and one explicit conflict", same_revision)

    def grant_before_claim():
        owner, control = seed_owner(db), seed_owner(db)
        original_control = subscription(db, control)
        patch = authority(owner)
        with sessions(db, "grant-before-claim", "claim-after-grant") as (admin, writer):
            admin.command("begin; " + service("select " + grant_expression(owner) + ";"))
            pending = writer.start("begin; " + service("select " + authority_expression(patch, owner) + ";") + " commit;")
            db.blocked_by(writer, admin)
            admin.command("commit;")
            result = json.loads(pending.result(timeout=10))
            assert result["stored"] is True
            manual_projection(result["subscription"])
        row, granted = subscription(db, owner), grant_row(db, owner)
        manual_projection(row)
        assert row["storekit_original_transaction_id"] == patch["storekit_original_transaction_id"]
        assert row["app_store_last_transaction_id"] == patch["app_store_last_transaction_id"]
        assert granted["underlying_provider"] == "storekit" and granted["underlying_status"] == "active"
        assert subscription(db, control) == original_control
        assert access(db, owner) == {"pro": True, "pdf": True}
        assert access(db, control) == {"pro": False, "pdf": False}
    scenario("grant commits before a waiting genuine claim without losing QA or Apple authority", grant_before_claim)

    def storekit_before_revoke():
        owner = seed_owner(db)
        grant(db, owner)
        active = authority(owner)
        apply_authority(db, active, owner)
        expired = authority(owner, active["storekit_original_transaction_id"], True, "100000000000102")
        expired["app_store_notification_uuid"] = str(uuid.uuid4())
        with sessions(db, "expiry-before-revoke", "revoke-after-expiry") as (writer, admin):
            result = json.loads(writer.command("begin; " + service("select " + authority_expression(expired) + ";")))
            manual_projection(result["subscription"])
            pending = admin.start("begin; " + service("select " + revoke_expression(owner) + ";") + " commit;")
            db.blocked_by(admin, writer)
            writer.command("commit;")
            pending.result(timeout=10)
        row = subscription(db, owner)
        assert row["provider"] == "storekit" and row["status"] == "inactive"
        assert row["app_store_status"] == "expired" and row["app_store_last_transaction_id"] == "100000000000102"
        assert access(db, owner) == {"pro": False, "pdf": False}
        retention_is_future(db, owner)
    scenario("revocation waiting behind Apple expiry restores latest underlying state and safe retention", storekit_before_revoke)

    def revoke_before_expiry():
        owner = seed_owner(db)
        grant(db, owner)
        active = authority(owner)
        apply_authority(db, active, owner)
        expired = authority(owner, active["storekit_original_transaction_id"], True, "100000000000102")
        expired["app_store_notification_uuid"] = str(uuid.uuid4())
        with sessions(db, "revoke-before-expiry", "expiry-after-revoke") as (admin, writer):
            admin.command("begin; " + service("select " + revoke_expression(owner) + ";"))
            pending = writer.start("begin; " + service("select " + authority_expression(expired) + ";") + " commit;")
            db.blocked_by(writer, admin)
            admin.command("commit;")
            result = json.loads(pending.result(timeout=10))
            assert result["stored"] is True and result["subscription"]["provider"] == "storekit"
        assert subscription(db, owner)["app_store_status"] == "expired"
        assert access(db, owner) == {"pro": False, "pdf": False}
        retention_is_future(db, owner)
    scenario("late Apple expiry after revocation cannot restore QA or a past deletion deadline", revoke_before_expiry)

    def publication_before_revoke():
        owner = seed_owner(db)
        grant(db, owner)
        post = pending_post(db, owner)
        with sessions(db, "publication-before-revoke", "revoke-after-publication") as (publisher, admin):
            result = json.loads(publisher.command("begin; " + service("select " + publish_expression(owner, post) + ";")))
            assert result["status"] == "published"
            pending = admin.start("begin; " + service("select " + revoke_expression(owner) + ";") + " commit;")
            db.blocked_by(admin, publisher)
            assert post_state(db, post) == {"status": "pending", "proofs": 0}
            publisher.command("commit;")
            pending.result(timeout=10)
        assert post_state(db, post) == {"status": "published", "proofs": 1}
        assert access(db, owner)["pro"] is False
    scenario("in-flight authorized publication commits before QA revocation", publication_before_revoke)

    def revoke_before_publication():
        owner = seed_owner(db)
        grant(db, owner)
        post = pending_post(db, owner)
        with sessions(db, "revoke-before-publication", "publication-after-revoke") as (admin, publisher):
            admin.command("begin; " + service("select " + revoke_expression(owner) + ";"))
            pending = publisher.start("begin; " + service(rejected(publish_expression(owner, post), "42501")) + " commit;")
            db.blocked_by(publisher, admin)
            admin.command("commit;")
            assert pending.result(timeout=10) == "denied-42501"
        assert post_state(db, post) == {"status": "pending", "proofs": 0}
    scenario("publication waiting behind revocation rechecks authority and remains pending", revoke_before_publication)

    def pdf_before_revoke():
        owner = seed_owner(db)
        grant(db, owner)
        with sessions(db, "pdf-before-revoke", "revoke-after-pdf") as (storage, admin):
            assert storage.command("begin; " + owner_sql(owner, "select public.authorize_pdf_setlist_storage();")) == "t"
            pending = admin.start("begin; " + service("select " + revoke_expression(owner) + ";") + " commit;")
            db.blocked_by(admin, storage)
            storage.command("commit;")
            pending.result(timeout=10)
        assert access(db, owner)["pdf"] is False
    scenario("QA revocation waits for an authorized PDF storage transaction", pdf_before_revoke)

    def revoke_before_pdf():
        owner = seed_owner(db)
        grant(db, owner)
        with sessions(db, "revoke-before-pdf", "pdf-after-revoke") as (admin, storage):
            admin.command("begin; " + service("select " + revoke_expression(owner) + ";"))
            pending = storage.start("begin; " + owner_sql(owner, "select public.authorize_pdf_setlist_storage();") + " commit;")
            db.blocked_by(storage, admin)
            admin.command("commit;")
            assert pending.result(timeout=10) == "f"
    scenario("PDF admission waiting behind revocation returns false after the lock", revoke_before_pdf)

    def fence_before_grant():
        owner = seed_owner(db)
        with sessions(db, "fence-pdf-prefix", "grant-after-fence-prefix") as (deleter, admin):
            # Force the genuine deletion function's PDF-before-FK interleaving.
            deleter.command("begin; " + service("select " + pdf_lock(owner) + ";"))
            pending = admin.start("begin; " + service(rejected(grant_expression(owner), "42501")) + " commit;")
            db.blocked_by(admin, deleter)
            # FOR NO KEY UPDATE must allow this real auth.users FK KEY SHARE.
            deleter.command(service("select public.begin_pdf_setlist_account_deletion(" + literal(owner) + "::uuid);"))
            deleter.command("commit;")
            assert pending.result(timeout=10) == "denied-42501"
        assert access(db, owner) == {"pro": False, "pdf": False}
        assert grant_row(db, owner) is None
    scenario("deletion fence wins the PDF/FK race without a grant deadlock or stale admission", fence_before_grant)

    def grant_before_fence():
        owner = seed_owner(db)
        with sessions(db, "grant-before-fence", "fence-after-grant") as (admin, deleter):
            admin.command("begin; " + service("select " + grant_expression(owner) + ";"))
            pending = deleter.start("begin; " + service("select public.begin_pdf_setlist_account_deletion(" + literal(owner) + "::uuid);") + " commit;")
            db.blocked_by(deleter, admin)
            admin.command("commit;")
            pending.result(timeout=10)
        assert access(db, owner) == {"pro": False, "pdf": False}
    scenario("deletion fence following a grant prevents the grant from bypassing account closure", grant_before_fence)

    def first_backup_before_revoke():
        owner = seed_owner(db)
        grant(db, owner)
        with sessions(db, "first-backup-pdf-prefix", "revoke-after-first-backup") as (backup, admin):
            backup.command("begin; " + owner_sql(owner, "select " + pdf_lock(owner) + ";"))
            pending = admin.start("begin; " + service("select " + revoke_expression(owner) + ";") + " commit;")
            db.blocked_by(admin, backup)
            result = json.loads(backup.command("select " + empty_backup_expression(owner) + ";"))
            assert result["version"] == 1
            backup.command("commit;")
            pending.result(timeout=10)
        assert db.query("select version from private.pdf_setlist_backups where owner_id=" + literal(owner) + "::uuid;") == "1"
        assert access(db, owner)["pdf"] is False
        retention_is_future(db, owner)
    scenario("first backup FK commit completes across a waiting revocation and its data survives", first_backup_before_revoke)

    def revoke_before_first_backup():
        owner = seed_owner(db)
        grant(db, owner)
        with sessions(db, "revoke-before-first-backup", "first-backup-after-revoke") as (admin, backup):
            admin.command("begin; " + service("select " + revoke_expression(owner) + ";"))
            pending = backup.start("begin; " + owner_sql(owner, rejected(empty_backup_expression(owner), "42501")) + " commit;")
            db.blocked_by(backup, admin)
            admin.command("commit;")
            assert pending.result(timeout=10) == "denied-42501"
        assert db.query("select count(*) from private.pdf_setlist_backups where owner_id=" + literal(owner) + "::uuid;") == "0"
    scenario("first backup waiting behind revocation rechecks access before inserting", revoke_before_first_backup)

    def other_owner_independent():
        owner, control = seed_owner(db), seed_owner(db)
        patch = authority(control)
        with sessions(db, "held-owner-A-grant", "independent-owner-B-claim") as (admin, writer):
            admin.command("begin; " + service("select " + grant_expression(owner) + ";"))
            pending = writer.start("begin; " + service("select " + authority_expression(patch, control) + ";") + " commit;")
            result = json.loads(pending.result(timeout=5))
            assert result["stored"] is True and result["subscription"]["owner_id"] == control
            assert result["subscription"]["provider"] == "storekit"
            assert grant_row(db, control) is None
            admin.command("commit;")
        manual_projection(subscription(db, owner))
        assert subscription(db, control)["provider"] == "storekit"
    scenario("another owner's genuine claim proceeds while a QA grant transaction stays open", other_owner_independent)

    def deletion_waits_for_grant():
        owner = seed_owner(db)
        with sessions(db, "grant-before-account-delete", "account-delete-after-grant") as (admin, deleter):
            admin.command("begin; " + service("select " + grant_expression(owner) + ";"))
            pending = deleter.start("begin; delete from auth.users where id=" + literal(owner) + "::uuid; commit;")
            db.blocked_by(deleter, admin)
            admin.command("commit;")
            pending.result(timeout=10)
        assert grant_row(db, owner) is None and subscription(db, owner) is None
        assert db.query("select count(*) from auth.users where id=" + literal(owner) + "::uuid;") == "0"
    scenario("actual account deletion serializes with a grant and cascades its authority", deletion_waits_for_grant)

    def effective_role_guard():
        owner = seed_owner(db)
        with sessions(db, "downgraded-service-session") as (session,):
            # Reach the actual independent SECURITY DEFINER guard rather than
            # stopping at the public wrapper's ACL. These temporary fixture-only
            # privileges and membership roll back in this one disposable session.
            output = session.command(
                "begin; grant authenticated to service_role; "
                "grant usage on schema private to authenticated; "
                "grant execute on function private.qa_pro_access_status(uuid) to authenticated; "
                "set session authorization service_role; set role authenticated; "
                "select session_user || '/' || current_user; "
                + rejected("private.qa_pro_access_status(" + literal(owner) + "::uuid)", "42501")
                + " reset role; reset session authorization; rollback;")
            assert output == "service_role/authenticated\ndenied-42501", output
        assert grant_row(db, owner) is None
        assert access(db, owner) == {"pro": False, "pdf": False}
    scenario("a downgraded service session cannot bypass the independent effective-role guard", effective_role_guard)

    def public_service_acl_bridge():
        owner = seed_owner(db)
        assert db.query("begin; " + service("select has_schema_privilege(current_user,'private','USAGE');") + " commit;") == "f"
        assert grant(db, owner)["active"] is True
        status = transaction_json(db, service("select public.qa_pro_access_status(" + literal(owner) + "::uuid);"))
        assert status["active"] is True and status["revision"] == 1
        patch = authority(owner)
        result = apply_authority(db, patch, owner)
        assert result["stored"] is True
        manual_projection(result["subscription"])
        removed = transaction_json(db, service("select " + revoke_expression(owner) + ";"))
        assert removed["active"] is False and removed["subscription_provider"] == "storekit"
        for role in ("anon", "authenticated"):
            for expression in (grant_expression(owner, 2), revoke_expression(owner, 2),
                               "public.qa_pro_access_status(" + literal(owner) + "::uuid)",
                               authority_expression(patch, owner)):
                assert db.query("begin; set local role " + role + "; "
                                + rejected(expression, "42501") + " commit;") == "denied-42501"
        assert grant_row(db, owner)["revision"] == 2
        assert subscription(db, owner)["provider"] == "storekit"
    scenario("public service wrappers cross the deployed no-private-USAGE ACL while client roles stay denied", public_service_acl_bridge)

    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--postgres-bin", default=os.environ.get("ICHART_POSTGRES_BIN"),
                        help="PostgreSQL binary directory; defaults to ICHART_POSTGRES_BIN")
    parser.add_argument("--output-dir", help="Receipt directory; defaults to a new platform temporary directory")
    parser.add_argument("--node-bin", default=shutil.which("node"))
    args = parser.parse_args()
    if not args.postgres_bin:
        parser.error("Set ICHART_POSTGRES_BIN or pass --postgres-bin with the installed PostgreSQL binary directory.")
    postgres_bin = Path(args.postgres_bin).resolve()
    required_tools = ("initdb", "pg_ctl", "psql")
    if not all((postgres_bin / name).is_file() and os.access(postgres_bin / name, os.X_OK)
               for name in required_tools):
        parser.error("The PostgreSQL directory must contain executable initdb, pg_ctl and psql: " + str(postgres_bin))
    assert __debug__, "Do not disable test assertions with Python optimization"
    assert (MIGRATIONS / QA_MIGRATION).stat().st_size > 0, "QA migration is not ready; no tests executed"
    assert args.node_bin and Path(args.node_bin).is_absolute(), "An absolute installed Node executable is required"
    prerequisites = sorted(x for x in MIGRATIONS.glob("20260[67]*.sql")) + [MIGRATIONS / x for x in TAIL]
    input_files = [Path(__file__).resolve(), FIXTURE_SCRIPT, *prerequisites]
    hashes = {str(p.relative_to(ROOT)): digest(p) for p in input_files}
    output = (Path(args.output_dir).resolve() if args.output_dir else
              Path(tempfile.mkdtemp(prefix="ichart-qa-pro-concurrency-")).resolve())
    output.mkdir(mode=0o700, parents=True, exist_ok=True)
    bootstrap = output / "bootstrap.sql"
    fixture_env = {"PATH": os.defpath, "LC_ALL": "C", "TZ": "UTC",
                   "ICHART_PGLITE_MODULE_PATH": str(ROOT / "scripts/free-pro-test-dependencies/node_modules/@electric-sql/pglite/dist/index.js"),
                   "ICHART_QA_PRO_FIXTURE_SQL": str(bootstrap)}
    fixture = subprocess.run([args.node_bin, str(FIXTURE_SCRIPT)], cwd=ROOT, env=fixture_env,
                             text=True, capture_output=True, timeout=20)
    assert fixture.returncode == 0, "Synthetic fixture export failed: " + fixture.stderr[-3000:]
    fixture_proof = json.loads(fixture.stdout.strip())
    assert fixture_proof["fixtureOnly"] is True and fixture_proof["sha256"] == digest(bootstrap)
    db = Cluster(postgres_bin, output)
    receipt = {"schema": 1, "startedUTC": now(), "sourceHEAD": subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(), "inputSHA256": hashes,
        "bootstrapSHA256": digest(bootstrap), "fixturePrerequisites": fixture_proof["prerequisites"],
        "scenarios": [], "limitations": ["Synthetic local Auth and Storage prerequisites, not hosted services",
        "Trusted StoreKit authority RPC inputs are synthetic; this does not verify Apple signatures or live purchases",
        "No deployed account grant, client UI, offline entitlement, production, device or provider result is claimed"]}
    error = None
    try:
        db.start()
        db.query("create schema extensions; create extension pgcrypto with schema extensions;")
        db.execute_script(bootstrap.read_bytes(), timeout=45)
        db.execute_script((MIGRATIONS / QA_MIGRATION).read_bytes(), timeout=30)
        # Match the deployed September ACL rather than retaining the earlier
        # prerequisite's service-role USAGE grant. Every race runs this way.
        db.query("revoke usage on schema private from service_role;")
        assert db.query("select has_schema_privilege('service_role','private','USAGE');") == "f"
        receipt["serviceRoleHasNoPrivateSchemaUsage"] = True
        before_policy = db.query("select to_jsonb(p) from private.ichart_paid_feature_policy p where singleton;")
        before_content = db.query("select jsonb_build_object('charts',(select jsonb_agg(c order by id) from public.chart_documents c),"
                                  "'snapshots',(select jsonb_agg(s order by id) from public.chart_snapshots s));")
        receipt["scenarios"] = run_scenarios(db)
        assert db.query("select to_jsonb(p) from private.ichart_paid_feature_policy p where singleton;") == before_policy
        assert db.query("select jsonb_build_object('charts',(select jsonb_agg(c order by id) from public.chart_documents c),"
                        "'snapshots',(select jsonb_agg(s order by id) from public.chart_snapshots s));") == before_content
        receipt["globalPolicyAndOriginalSyntheticChartsUnchanged"] = True
    except Exception as exc:
        error = str(exc)
    finally:
        try:
            db.stop()
        except Exception as exc:
            error = (error + "; " if error else "") + "Cluster shutdown: " + str(exc)
        unchanged = all(digest(ROOT / name) == value for name, value in hashes.items())
        receipt.update({"completedUTC": now(), "postgresVersion": getattr(db, "version", None),
                        "clusterRoot": str(db.root), "clusterStopped": db.stopped,
                        "events": db.events, "inputsUnchanged": unchanged,
                        "passed": sum(x["passed"] for x in receipt["scenarios"]),
                        "failed": sum(not x["passed"] for x in receipt["scenarios"]), "error": error})
        receipt["success"] = error is None and unchanged and db.stopped and receipt["failed"] == 0 and receipt["passed"] == 16
        # Preserve every attempt, including failures; the top-level copy is only
        # the most recent receipt, never the sole record of an earlier result.
        path = db.root / "concurrency-verification.json"
        payload = json.dumps(receipt, indent=2) + "\n"
        path.write_text(payload)
        path.chmod(0o600)
        latest = output / "concurrency-verification.json"
        latest.write_text(payload)
        latest.chmod(0o600)
        print(json.dumps({"success": receipt["success"], "passed": receipt["passed"], "failed": receipt["failed"],
                          "error": error, "clusterStopped": db.stopped, "receipt": str(path)}), flush=True)
    if not receipt["success"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
