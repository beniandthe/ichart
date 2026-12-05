"""Synthetic-only registry tests; no participant, database, device or model access."""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import io
import json
import os
from pathlib import Path
import stat
import sys
import tempfile
import threading
import unittest
from unittest import mock
from uuid import UUID

sys.path.insert(0, str(Path(__file__).resolve().parent))
import donor_writer_registry as registry
import stage_capture_export as staging

NOW = datetime(2026, 12, 5, 18, 0, tzinfo=timezone.utc)


def synthetic_uuid(number):
    return str(UUID(int=number))


def identity(number=1, now=NOW):
    return dict(schema_version=registry.IDENTITY_VERSION, project_ref="pausvvwoazbvmzyrebwl",
                snapshot_at=now.isoformat(), consent_record_id=synthetic_uuid(1000 + number),
                owner_account_id=synthetic_uuid(2000 + number), protected_writer_id=synthetic_uuid(3000 + number),
                writer_id_hash=registry.writer_hash(synthetic_uuid(3000 + number)),
                authority_version="server-authored-v1", consent_status="active", withdrawn_at=None,
                consent_scope="chord-recognition-research-v1", raw_stroke_donation_authorized=True,
                consent_record_sha256="a" * 64, policy_presentation_id="synthetic-policy-v1",
                policy_presentation_sha256="b" * 64, policy_enabled=True,
                consent_artifact_matches=True, policy_artifact_matches=True,
                account_writer_binding_matches=True)


class DonorWriterRegistryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="study-registry-synthetic-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        if os.name != "nt":
            self.root.chmod(0o700)
        self.store = self.root / "registry-store"

    def write_private(self, name, value):
        path = self.root / name
        path.write_bytes(staging.json_bytes(value) + b"\n")
        if os.name != "nt":
            path.chmod(0o600)
        return path, staging.sha(path.read_bytes())

    def register(self, number=1, *, create=True, previous=None, person=None,
                 role="sealed-evaluation", now=NOW):
        path, sha = self.write_private(f"identity-{number}.json", identity(number, now))
        return registry.register(self.store, path, sha, person or synthetic_uuid(4000 + number),
                                 create=create, expected_previous_sha256=previous, split_role=role,
                                 acknowledge_authorized_identity_read=True,
                                 windows_acl_reviewed=True, now=now)

    def test_identity_projection_is_private_read_only_and_not_a_capture_query(self):
        query = registry.identity_projection_sql(synthetic_uuid(1001))
        self.assertIn("REPEATABLE READ READ ONLY", query)
        self.assertIn("private.recognition_study_writer_registry", query)
        self.assertIn("private.recognition_study_consent_policy_presentations", query)
        self.assertNotIn("raw_captures", query)
        self.assertNotIn("auth.users", query)
        for forbidden in ("INSERT ", "UPDATE ", "DELETE ", "CREATE ", "COPY "):
            self.assertNotIn(forbidden, query.upper())
        with self.assertRaises(registry.RegistryError):
            registry.identity_projection_sql("x'; DELETE FROM anything;--")

    def test_query_preparation_never_executes_or_prints_private_identifiers(self):
        request, sha = self.write_private("request.json", {"consent_record_id": synthetic_uuid(1001)})
        output = self.root / "query"
        stdout = io.StringIO()
        with mock.patch("sys.stdout", stdout):
            result = registry.main(["identity-sql", "--request-json", str(request),
                                    "--expected-request-sha256", sha, "--output-dir", str(output),
                                    "--acknowledge-private-windows-acl"])
        self.assertEqual(result, 0)
        self.assertNotIn(synthetic_uuid(1001), stdout.getvalue())
        self.assertNotIn(str(request), stdout.getvalue())
        receipt = json.loads(stdout.getvalue())
        self.assertFalse(receipt["query_executed"])
        self.assertEqual(receipt["query_sha256"], staging.sha((output / "identity-projection.sql").read_bytes()))
        with self.assertRaises(registry.RegistryError):
            registry.prepare_identity_sql(request, "c" * 64, self.root / "bad-query",
                                          windows_acl_reviewed=True)

    def test_identity_refuses_stale_withdrawn_false_and_unknown_claims(self):
        self.assertEqual(registry.validate_identity(identity(), now=NOW), identity())
        changes = [
            {"snapshot_at": (NOW - timedelta(minutes=16)).isoformat()},
            {"snapshot_at": (NOW + timedelta(minutes=6)).isoformat()},
            {"snapshot_at": NOW.replace(tzinfo=None).isoformat()},
            {"consent_status": "withdrawn"}, {"withdrawn_at": NOW.isoformat()},
            {"raw_stroke_donation_authorized": False}, {"policy_enabled": False},
            {"consent_artifact_matches": False}, {"policy_artifact_matches": False},
            {"account_writer_binding_matches": False}, {"project_ref": "another-project"},
            {"authority_version": "legacy-untrusted-v0"}, {"consent_scope": "other"},
            {"writer_id_hash": "f" * 64}, {"participant_name": "Synthetic Person"},
        ]
        for change in changes:
            with self.subTest(change=list(change)), self.assertRaises(registry.RegistryError):
                registry.validate_identity(dict(identity(), **change), now=NOW)

    def test_canonical_namespace_matches_existing_export_contract(self):
        protected = synthetic_uuid(3001)
        self.assertEqual(registry.writer_hash(protected),
                         staging.sha((staging.WRITER_NAMESPACE + protected).encode()))
        with self.assertRaises(registry.RegistryError):
            registry.writer_hash("NOT-A-PROTECTED-UUID")

    def test_first_snapshot_is_candidate_only_and_private(self):
        receipt = self.register()
        current, sha = registry.load_current(self.store, windows_acl_reviewed=True)
        self.assertEqual(sha, receipt["registry_sha256"])
        self.assertEqual(current["revision"], 1)
        self.assertIsNone(current["previous_registry_sha256"])
        writer = registry.writer_for(current, identity()["writer_id_hash"])
        self.assertEqual(writer["split_role"], "sealed-evaluation")
        self.assertEqual(writer["split_status"], "candidate")
        self.assertFalse(current["strict_eligibility"])
        self.assertFalse(current["capture_authorized"])
        self.assertFalse(current["authority_authenticated_by_tool"])
        self.assertEqual(current["independent_human_reader_count"], 0)
        public = json.dumps(receipt)
        for key in ("physical_person_id", "owner_account_id", "protected_writer_id", "writer_id_hash", "consent_record_id"):
            self.assertNotIn(key, public)
        if os.name != "nt":
            for path in (self.store, self.store / "snapshots"):
                self.assertEqual(path.stat().st_mode & 0o777, 0o700)
            for path in self.store.rglob("*"):
                if path.is_file():
                    self.assertEqual(path.stat().st_mode & 0o777, 0o600)

    def test_append_preserves_prior_bytes_and_refuses_stale_head(self):
        first = self.register()
        before = {str(p.relative_to(self.store)): p.read_bytes()
                  for p in (self.store / "snapshots").rglob("*") if p.is_file()}
        second = self.register(2, create=False, previous=first["registry_sha256"])
        self.assertEqual(second["revision"], 2)
        self.assertEqual(second["previous_registry_sha256"], first["registry_sha256"])
        for name, data in before.items():
            self.assertEqual((self.store / name).read_bytes(), data)
        current_bytes = (self.store / "CURRENT").read_bytes()
        with self.assertRaisesRegex(registry.RegistryError, "stale_registry_head"):
            self.register(3, create=False, previous=first["registry_sha256"])
        self.assertEqual((self.store / "CURRENT").read_bytes(), current_bytes)
        with self.assertRaises(registry.RegistryError):
            self.register(3, create=True)

    def test_same_person_across_accounts_must_keep_one_permanent_role(self):
        first = self.register(person=synthetic_uuid(4001), role="development")
        with self.assertRaisesRegex(registry.RegistryError, "physical_person_cross_split_collision"):
            self.register(2, create=False, previous=first["registry_sha256"],
                          person=synthetic_uuid(4001), role="sealed-evaluation")
        second = self.register(2, create=False, previous=first["registry_sha256"],
                               person=synthetic_uuid(4001), role="development")
        self.assertEqual(second["writer_count"], 2)

    def test_existing_account_or_protected_writer_cannot_be_reassigned(self):
        first = self.register()
        current, sha = registry.load_current(self.store, windows_acl_reviewed=True)
        for change in ({"owner_account_id": identity()["owner_account_id"]},
                       {"protected_writer_id": identity()["protected_writer_id"],
                        "writer_id_hash": identity()["writer_id_hash"]}):
            with self.subTest(change=list(change)), self.assertRaises(registry.RegistryError):
                registry.reserve_identity(current, dict(identity(2), **change), synthetic_uuid(4999),
                                          identity_snapshot_sha256="c" * 64,
                                          previous_registry_sha256=sha, now=NOW)
        self.assertEqual(first["registry_sha256"], sha)

    def test_validate_registry_rejects_duplicates_and_eligibility_claims(self):
        self.register()
        document, _ = registry.load_current(self.store, windows_acl_reviewed=True)
        mutations = []
        duplicate = deepcopy(document); duplicate["writers"].append(deepcopy(duplicate["writers"][0])); mutations.append(duplicate)
        for key, value in (("strict_eligibility", True), ("capture_authorized", True),
                           ("authority_authenticated_by_tool", True), ("independent_human_reader_count", 2)):
            item = deepcopy(document); item[key] = value; mutations.append(item)
        item = deepcopy(document); item["writers"][0]["name"] = "Unknown field"; mutations.append(item)
        item = deepcopy(document); item["writers"][0]["split_status"] = "qualified"; mutations.append(item)
        for item in mutations:
            with self.assertRaises(registry.RegistryError):
                registry.validate_registry(item)

    def test_current_corruption_and_snapshot_tamper_are_refused(self):
        self.register()
        document, sha = registry.load_current(self.store, windows_acl_reviewed=True)
        snapshot = registry._snapshot_path(self.store, document["revision"], sha)
        snapshot.write_bytes(snapshot.read_bytes() + b" ")
        with self.assertRaisesRegex(registry.RegistryError, "current_snapshot_hash_mismatch"):
            registry.load_current(self.store, windows_acl_reviewed=True)

    def test_abandoned_lock_is_not_stolen_or_removed(self):
        first = self.register()
        lock = self.store / ".lock"; lock.mkdir(mode=0o700)
        with self.assertRaisesRegex(registry.RegistryError, "registry_locked_no_automatic_takeover"):
            self.register(2, create=False, previous=first["registry_sha256"])
        self.assertTrue(lock.is_dir())
        lock.rmdir()

    def test_concurrent_append_is_serialized_and_loser_cannot_overwrite(self):
        first = self.register()
        started, release = threading.Event(), threading.Event()
        real_write = registry._write_current
        def held_write(*args):
            started.set()
            if not release.wait(timeout=10):
                raise RuntimeError("synthetic test synchronization timed out")
            return real_write(*args)
        with ThreadPoolExecutor(max_workers=1) as executor, mock.patch.object(registry, "_write_current", side_effect=held_write):
            future = executor.submit(self.register, 2, create=False, previous=first["registry_sha256"])
            try:
                self.assertTrue(started.wait(timeout=10))
                with self.assertRaisesRegex(registry.RegistryError, "registry_locked_no_automatic_takeover"):
                    self.register(3, create=False, previous=first["registry_sha256"])
            finally:
                release.set()
            second = future.result(timeout=10)
        document, sha = registry.load_current(self.store, windows_acl_reviewed=True)
        self.assertEqual(sha, second["registry_sha256"])
        self.assertEqual(len(document["writers"]), 2)

    def test_pointer_failure_leaves_previous_head_and_immutable_orphan(self):
        first = self.register()
        before = (self.store / "CURRENT").read_bytes()
        with mock.patch.object(registry, "_write_current", side_effect=OSError("synthetic failure")):
            with self.assertRaises(OSError):
                self.register(2, create=False, previous=first["registry_sha256"])
        self.assertEqual((self.store / "CURRENT").read_bytes(), before)
        self.assertEqual(len(list((self.store / "snapshots").iterdir())), 2)
        self.assertFalse((self.store / ".lock").exists())

    def test_snapshot_fsync_uses_writable_handles_before_current_publication(self):
        real_fsync = os.fsync
        synced_files = []

        def require_writable_file_descriptor(descriptor):
            if stat.S_ISREG(os.fstat(descriptor).st_mode):
                # A zero-byte write checks descriptor access without changing
                # artifact bytes. This models Windows' writable-handle flush
                # requirement even when this regression runs on POSIX.
                os.write(descriptor, b"")
                synced_files.append(descriptor)
            real_fsync(descriptor)

        with mock.patch.object(registry.os, "fsync", side_effect=require_writable_file_descriptor):
            receipt = self.register()
        self.assertGreaterEqual(len(synced_files), 3)  # Snapshot pair and CURRENT.
        document, sha = registry.load_current(self.store, windows_acl_reviewed=True)
        self.assertEqual(sha, receipt["registry_sha256"])
        self.assertEqual(document["revision"], 1)
        self.assertEqual(staging.sha(registry._snapshot_path(self.store, 1, sha).read_bytes()), sha)

    def test_wrong_pinned_input_and_missing_acknowledgement_are_refused(self):
        path, sha = self.write_private("identity.json", identity())
        for supplied, ack in (("c" * 64, True), (sha, False)):
            with self.assertRaises(registry.RegistryError):
                registry.register(self.store, path, supplied, synthetic_uuid(4001), create=True,
                                  acknowledge_authorized_identity_read=ack,
                                  windows_acl_reviewed=True, now=NOW)
        self.assertFalse(self.store.exists())

    def test_private_paths_refuse_repository_cloud_and_broad_permissions(self):
        path, _ = self.write_private("identity.json", identity())
        repo = self.root / "repo"; repo.mkdir(mode=0o700); (repo / ".git").mkdir()
        private = repo / "value.json"; private.write_bytes(path.read_bytes())
        if os.name != "nt": private.chmod(0o600)
        with self.assertRaisesRegex(registry.RegistryError, "repository_private_path_forbidden"):
            registry.read_json_private(private, windows_acl_reviewed=True)
        cloud = self.root / "OneDrive"; cloud.mkdir(mode=0o700)
        private = cloud / "value.json"; private.write_bytes(path.read_bytes())
        if os.name != "nt": private.chmod(0o600)
        with self.assertRaisesRegex(registry.RegistryError, "cloud_private_path_forbidden"):
            registry.read_json_private(private, windows_acl_reviewed=True)
        if os.name != "nt":
            path.chmod(0o644)
            with self.assertRaisesRegex(registry.RegistryError, "private_permissions_required"):
                registry.read_json_private(path)

    def test_symlink_input_refused_where_supported(self):
        path, _ = self.write_private("identity.json", identity())
        link = self.root / "linked.json"
        try:
            link.symlink_to(path)
        except (OSError, NotImplementedError):
            self.skipTest("symlink capability unavailable")
        with self.assertRaises(registry.RegistryError):
            registry.read_json_private(link, windows_acl_reviewed=True)

    def test_cli_failure_is_content_free(self):
        path, sha = self.write_private("identity.json", dict(identity(), private_name="SENSITIVE_SENTINEL"))
        output, error = io.StringIO(), io.StringIO()
        with mock.patch("sys.stdout", output), mock.patch("sys.stderr", error):
            result = registry.main(["create", "--store-dir", str(self.store), "--identity-json", str(path),
                                    "--expected-identity-sha256", sha, "--physical-person-id", synthetic_uuid(4001),
                                    "--acknowledge-authorized-identity-read", "--acknowledge-private-windows-acl"])
        self.assertEqual(result, 2)
        self.assertEqual(output.getvalue(), "")
        self.assertEqual(error.getvalue(), "donor_registry_refused\n")

    def test_malformed_cli_arguments_never_echo_private_values(self):
        sentinel = "SENSITIVE_SENTINEL"
        cases = [
            [],
            ["create", "--split-role", sentinel],
            ["create", "--unknown-argument", "/private/" + sentinel + "/identity.json"],
            [sentinel],
        ]
        for args in cases:
            output, error = io.StringIO(), io.StringIO()
            with self.subTest(args=args), mock.patch("sys.stdout", output), mock.patch("sys.stderr", error):
                result = registry.main(args)
            self.assertEqual(result, 2)
            self.assertEqual(output.getvalue(), "")
            self.assertEqual(error.getvalue(), "donor_registry_refused\n")
            self.assertNotIn(sentinel, output.getvalue() + error.getvalue())


if __name__ == "__main__":
    unittest.main()
