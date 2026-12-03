"""Private fetch tests use only synthetic captures and a local fake CLI."""
from contextlib import redirect_stderr, redirect_stdout
import base64
from datetime import timedelta
import hashlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest import mock

import fetch_capture_export as fetching
import stage_capture_export as staging
from test_stage_capture_export import NOW, replace_packet, sample_row


FAKE_CLI = r'''
import json, os, sys, time
from pathlib import Path
mode = os.environ.get('PRIVATE_FETCH_TEST_MODE', 'valid')
if '--file' not in sys.argv or len(sys.argv) != sys.argv.index('--file') + 2:
    raise SystemExit(92)
sql_path = Path(sys.argv[sys.argv.index('--file') + 1])
query = sql_path.read_text(encoding='utf-8')
if any('SELECT ' in arg or 'BEGIN TRANSACTION' in arg for arg in sys.argv):
    raise SystemExit(93)
if os.name != 'nt' and (sql_path.stat().st_mode & 0o777 != 0o600
                        or sql_path.parent.stat().st_mode & 0o777 != 0o700):
    raise SystemExit(94)
marker = os.environ.get('PRIVATE_FETCH_TEST_MARKER')
if marker:
    with Path(marker).open('a') as stream:
        stream.write('called\n')
if mode == 'failure':
    print('PRIVATE_DRAWING_AND_TOKEN_SENTINEL')
    print('PRIVATE_DRAWING_AND_TOKEN_SENTINEL', file=sys.stderr)
    raise SystemExit(7)
if mode == 'invalid_json':
    print('{"rows":')
    raise SystemExit(0)
if mode == 'oversized':
    sys.stdout.write('X' * 16384)
    raise SystemExit(0)
if mode == 'timeout':
    print('PRIVATE_DRAWING_AND_TOKEN_SENTINEL', flush=True)
    time.sleep(10)
    raise SystemExit(0)
if mode == 'wrong_wrapper':
    print(json.dumps({'rows': [], 'unexpected': 'PRIVATE_DRAWING_AND_TOKEN_SENTINEL'}))
    raise SystemExit(0)
fixture = json.loads(Path(os.environ['PRIVATE_FETCH_TEST_FIXTURE']).read_text())
if 'AS authorization_id' in query:
    row = {'authorization_id': fixture['grant']['authorization_id'],
           'signed_grant_sha256': fixture['grant']['signed_grant_sha256']}
    if mode == 'lookup_mismatch':
        row['signed_grant_sha256'] = '0' * 64
    rows = [row, row] if mode == 'ambiguous' else [row]
else:
    if mode == 'export_mismatch':
        fixture['grant']['signed_grant_sha256'] = '0' * 64
    if mode == 'withdrawn':
        fixture['consent']['status'] = 'withdrawn'
    rows = [{'private_capture_jsonl': json.dumps(fixture)}]
    if mode == 'wrong_alias':
        rows = [{'not_the_export': json.dumps(fixture)}]
print(json.dumps({'rows': rows, 'boundary': 'untrusted-test-boundary', 'warning': 'synthetic fixture only'}))
'''


class PrivateCaptureFetchTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.workdir = self.root / "linked-source"
        (self.workdir / "supabase/.temp").mkdir(parents=True)
        (self.workdir / ".git").mkdir()
        self.project_file = self.workdir / "supabase/.temp/project-ref"
        self.project_file.write_text(fetching.PROJECT_REF + "\n")
        self.output = self.root / "private-intake"
        self.row = sample_row()
        self.grant_hash = self.row["grant"]["signed_grant_sha256"]
        self.fixture = self.root / "synthetic-row.json"
        self.fixture.write_text(json.dumps(self.row))
        self.fake = self.root / "fake_supabase.py"
        self.fake.write_text(FAKE_CLI)
        self.marker = self.root / "cli-calls.txt"
        self.env = dict(PRIVATE_FETCH_TEST_FIXTURE=str(self.fixture),
                        PRIVATE_FETCH_TEST_MARKER=str(self.marker))

    def runner(self, **kwargs):
        return fetching.CLIQueryRunner(self.workdir, command_prefix=[sys.executable, str(self.fake)],
                                       sql_parent=self.root, **kwargs)

    def fetch(self, mode="valid", output=None, runner=None):
        with mock.patch.dict(os.environ, {**self.env, "PRIVATE_FETCH_TEST_MODE": mode}):
            return fetching.fetch_capture_export(self.workdir, self.grant_hash, output or self.output,
                                                 runner=runner or self.runner(), now=NOW,
                                                 windows_acl_reviewed=True)

    def reject(self, mode, code, **kwargs):
        with self.assertRaisesRegex(fetching.FetchError, "^" + code + "$"):
            self.fetch(mode, **kwargs)
        self.assertFalse(self.output.exists())
        self.assertFalse(any(self.root.glob(".recognition-study-fetch-*")))
        self.assertFalse(any(self.root.glob(".recognition-study-sql-*")))

    def test_fake_cli_roundtrip_preserves_packet_and_stays_ineligible(self):
        metadata = self.fetch()
        self.assertEqual(metadata["record_count"], 1)
        self.assertEqual(metadata["writer_count"], 1)
        self.assertEqual(metadata["eligibility"], staging.ELIGIBILITY)
        export = (self.output / "capture-export.jsonl").read_bytes()
        self.assertEqual(staging.sha(export), metadata["input_export_sha256"])
        self.assertEqual(staging.parse_json(export), self.row)
        manifest_path = self.output / "batch/manifest.json"
        self.assertEqual(staging.sha(manifest_path.read_bytes()), metadata["manifest_sha256"])
        record = staging.parse_json((self.output / "batch/records.jsonl").read_bytes())
        self.assertIsNone(record["observed_label"])
        self.assertFalse(record["ground_truth_frozen"])
        self.assertEqual(record["reader_annotations"], [])
        self.assertEqual((self.output / ".gitignore").read_bytes(), b"*\n!.gitignore\n")
        receipt = staging.parse_json((self.output / "fetch-receipt.json").read_bytes())
        self.assertEqual(receipt, metadata)
        self.assertEqual(metadata["capture_set_sha256"],
                         "d7a206fc38e1426d27800642f23669b7ded4aa3b0b591ef03fad185683aa69f5")
        expected_binding = [{"capture_id": self.row["capture"]["capture_authorization_id"],
                             "canonical_packet_sha256": self.row["capture"]["canonical_packet_sha256"],
                             "envelope_sha256": self.row["capture"]["envelope_sha256"],
                             "signed_grant_sha256": self.row["grant"]["signed_grant_sha256"]}]
        self.assertEqual(metadata["capture_set_sha256"], hashlib.sha256(
            json.dumps(expected_binding, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest())
        self.assertEqual(len(self.marker.read_text().splitlines()), 2)
        for excluded in (self.row["protected_writer_id"], self.row["grant"]["authorization_id"],
                         self.row["capture"]["capture_authorization_id"], "C7", "signatureBase64"):
            self.assertNotIn(excluded, json.dumps(metadata))
        if os.name != "nt":
            self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)
            for path in self.output.rglob("*"):
                if path.is_file():
                    self.assertEqual(path.stat().st_mode & 0o777, 0o600)

    def test_comment_leading_sql_uses_private_file_not_process_arguments(self):
        sql = "-- RESTRICTED RAW EXPORT\nBEGIN TRANSACTION READ ONLY; SELECT 1; COMMIT;"
        with mock.patch.dict(os.environ, {**self.env, "PRIVATE_FETCH_TEST_MODE": "valid"}):
            rows = self.runner()(sql)
        self.assertEqual(set(rows[0]), {"private_capture_jsonl"})
        self.assertFalse(any(self.root.glob(".recognition-study-sql-*")))

    def test_capture_set_digest_ignores_export_time_but_binds_changed_packet(self):
        first = self.fetch()
        self.row["exported_at"] = (NOW + timedelta(minutes=1)).isoformat()
        self.fixture.write_text(json.dumps(self.row))
        second = self.fetch(output=self.root / "later-private-intake")
        self.assertNotEqual(first["input_export_sha256"], second["input_export_sha256"])
        self.assertNotEqual(first["manifest_sha256"], second["manifest_sha256"])
        self.assertEqual(first["capture_set_sha256"], second["capture_set_sha256"])

        packet = staging.parse_json(base64.b64decode(self.row["capture"]["canonical_packet_base64"]))
        packet["strokes"][0]["points"][0]["x"] = "3ff8000000000000"
        packet["strokes"][0]["bounds"].update(minX="3ff8000000000000", maxX="3ff8000000000000")
        replace_packet(self.row, packet)
        self.fixture.write_text(json.dumps(self.row))
        third = self.fetch(output=self.root / "changed-private-intake")
        self.assertNotEqual(second["capture_set_sha256"], third["capture_set_sha256"])

    def test_capture_set_digest_sorts_capture_bindings(self):
        records = []
        for offset in (0, 10):
            row = sample_row(offset)
            records.append(dict(capture_id=row["capture"]["capture_authorization_id"],
                                canonical_packet_sha256=row["capture"]["canonical_packet_sha256"],
                                envelope_sha256=row["capture"]["envelope_sha256"],
                                signed_grant_sha256=row["grant"]["signed_grant_sha256"]))
        path = self.root / "synthetic-private-records.jsonl"
        path.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in records))
        first = fetching.capture_set_sha256(path)
        path.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in reversed(records)))
        self.assertEqual(fetching.capture_set_sha256(path), first)

    def test_project_mismatch_stops_before_any_cli_call(self):
        self.project_file.write_text("some-other-project\n")
        self.reject("valid", "linked_project_mismatch")
        self.assertFalse(self.marker.exists())

    def test_invalid_artifact_hash_stops_before_any_cli_call(self):
        self.grant_hash = "not-a-digest'; select anything;"
        self.reject("valid", "invalid_grant_artifact_hash")
        self.assertFalse(self.marker.exists())

    def test_lookup_mismatch_and_ambiguity_never_export(self):
        for mode, code in (("lookup_mismatch", "grant_artifact_mismatch"),
                           ("ambiguous", "exact_grant_not_found_or_ambiguous")):
            with self.subTest(mode=mode):
                self.marker.unlink(missing_ok=True)
                self.reject(mode, code)
                self.assertEqual(len(self.marker.read_text().splitlines()), 1)

    def test_export_is_bound_to_requested_artifact_and_exact_row_alias(self):
        for mode, code in (("export_mismatch", "export_grant_mismatch"),
                           ("wrong_alias", "invalid_export_row_shape")):
            with self.subTest(mode=mode):
                self.reject(mode, code)

    def test_withdrawn_export_is_rejected_by_real_staging_validation(self):
        self.reject("withdrawn", "export_validation_failed")

    def test_invalid_cli_json_and_shape_fail_without_output(self):
        self.reject("invalid_json", "invalid_cli_json")
        self.reject("wrong_wrapper", "invalid_cli_response_shape")

    def test_cli_failure_does_not_expose_stdout_or_stderr(self):
        stdout, stderr = io.StringIO(), io.StringIO()
        with mock.patch.dict(os.environ, {**self.env, "PRIVATE_FETCH_TEST_MODE": "failure"}), \
             mock.patch.object(fetching, "CLIQueryRunner", return_value=self.runner()), \
             redirect_stdout(stdout), redirect_stderr(stderr):
            status = fetching.main(["--supabase-workdir", str(self.workdir),
                                    "--grant-artifact-sha256", self.grant_hash,
                                    "--output-dir", str(self.output),
                                    "--acknowledge-private-windows-acl"])
        self.assertEqual(status, 2)
        self.assertEqual(stdout.getvalue(), "")
        self.assertEqual(stderr.getvalue(), "Private capture fetch failed: supabase_cli_failed\n")
        self.assertNotIn("SENTINEL", stdout.getvalue() + stderr.getvalue())
        self.assertFalse(self.output.exists())

    def test_cli_response_limit_and_timeout_are_bounded(self):
        self.reject("oversized", "supabase_cli_response_too_large",
                    runner=self.runner(maximum_response_bytes=1024))
        started = time.monotonic()
        self.reject("timeout", "supabase_cli_timeout", runner=self.runner(timeout_seconds=0.15))
        self.assertLess(time.monotonic() - started, 4)

    def test_existing_output_never_overwritten_or_queried(self):
        self.output.mkdir()
        sentinel = self.output / "existing-private-data"
        sentinel.write_bytes(b"keep exact bytes")
        with self.assertRaisesRegex(fetching.FetchError, "^output_exists$"):
            self.fetch()
        self.assertEqual(sentinel.read_bytes(), b"keep exact bytes")
        self.assertFalse(self.marker.exists())

    def test_repository_cloud_and_symlink_outputs_fail_before_query(self):
        cloud = self.root / "OneDrive - Private Account"
        cloud.mkdir()
        unsafe = [(self.workdir / "raw-captures", "repository_output_forbidden"),
                  (cloud / "raw-captures", "cloud_output_forbidden")]
        if os.name != "nt":
            link = self.root / "private-parent-link"
            link.symlink_to(self.root, target_is_directory=True)
            unsafe.append((link / "raw-captures", "symlink_path"))
        for destination, code in unsafe:
            with self.subTest(destination=destination.name):
                with self.assertRaisesRegex(fetching.FetchError, "^" + code + "$"):
                    self.fetch(output=destination)
                self.assertFalse(self.marker.exists())

    def test_windows_requires_explicit_private_acl_attestation(self):
        with self.assertRaisesRegex(fetching.FetchError, "^windows_private_acl_review_required$"):
            fetching.validate_destination(self.output, self.workdir, platform_name="nt")
        self.assertEqual(fetching.validate_destination(self.output, self.workdir,
                                                       windows_acl_reviewed=True, platform_name="nt"), self.output)

    def test_cli_acl_flag_reaches_real_windows_guard_and_allows_synthetic_roundtrip(self):
        # Exercise the public flag and real Windows ACL branch on any host.
        # Only the guard's platform is selected; os.name and pathlib remain
        # native so this never pretends to exercise Windows process handling.
        actual_guard = fetching.validate_destination
        actual_stage = staging.stage
        attestations = []

        def windows_guard(output, workdir, windows_acl_reviewed=False):
            attestations.append(windows_acl_reviewed)
            return actual_guard(output, workdir, windows_acl_reviewed, platform_name="nt")

        def stage_at_fixture_time(*args, **kwargs):
            kwargs["now"] = NOW
            return actual_stage(*args, **kwargs)

        argv = ["--supabase-workdir", str(self.workdir), "--grant-artifact-sha256", self.grant_hash,
                "--output-dir", str(self.output)]
        with mock.patch.dict(os.environ, {**self.env, "PRIVATE_FETCH_TEST_MODE": "valid"}), \
             mock.patch.object(fetching, "CLIQueryRunner", return_value=self.runner()), \
             mock.patch.object(fetching, "validate_destination", side_effect=windows_guard), \
             mock.patch.object(staging, "stage", side_effect=stage_at_fixture_time):
            stdout, stderr = io.StringIO(), io.StringIO()
            with redirect_stdout(stdout), redirect_stderr(stderr):
                status = fetching.main(argv)
            self.assertEqual(status, 2)
            self.assertEqual(stdout.getvalue(), "")
            self.assertEqual(stderr.getvalue(),
                             "Private capture fetch failed: windows_private_acl_review_required\n")
            self.assertFalse(self.marker.exists(), "Unreviewed Windows destinations must fail before any CLI call")

            stdout, stderr = io.StringIO(), io.StringIO()
            with redirect_stdout(stdout), redirect_stderr(stderr):
                status = fetching.main(argv + ["--acknowledge-private-windows-acl"])
            self.assertEqual(status, 0, stderr.getvalue())
            self.assertEqual(stderr.getvalue(), "")
            metadata = json.loads(stdout.getvalue())
            self.assertEqual(metadata["record_count"], 1)
            self.assertEqual(metadata["eligibility"], staging.ELIGIBILITY)
            self.assertEqual(len(self.marker.read_text().splitlines()), 2)
        self.assertEqual(attestations, [False, True])


if __name__ == "__main__":
    unittest.main()
