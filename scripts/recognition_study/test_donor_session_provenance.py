"""Synthetic metadata only; no donor, device, server, handwriting or model access."""
from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import hashlib
import io
import json
import os
from pathlib import Path
import stat
import sys
import tempfile
import unittest
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import donor_session_provenance as provenance
import donor_writer_registry as registry_tool
import stage_capture_export as staging

NOW = datetime(2026, 12, 5, 12, 0, tzinfo=timezone.utc)


def synthetic_registry():
    protected = "33333333-3333-4333-8333-333333333333"
    writer = {
        "physical_person_id": "11111111-1111-4111-8111-111111111111",
        "owner_account_id": "22222222-2222-4222-8222-222222222222",
        "protected_writer_id": protected,
        "writer_id_hash": staging.sha((staging.WRITER_NAMESPACE + protected).encode()),
        "split_role": "sealed-evaluation", "split_status": "candidate",
        "reserved_at": NOW.isoformat(), "identity_snapshot_sha256": "1" * 64,
        "consent_record_id": "44444444-4444-4444-8444-444444444444",
        "consent_record_sha256": "2" * 64,
        "policy_presentation_id": "synthetic-reviewed-policy-v1",
        "policy_presentation_sha256": "3" * 64,
    }
    return {"schema_version": "recognition-study-private-writer-registry-v1",
            "revision": 1, "previous_registry_sha256": None, "created_at": NOW.isoformat(),
            "writers": [writer], **provenance.LIMITS}


class DonorSessionProvenanceTests(unittest.TestCase):
    def setUp(self):
        self.registry = synthetic_registry()
        self.registry_bytes = staging.json_bytes(self.registry) + b"\n"
        self.registry_sha = staging.sha(self.registry_bytes)
        self.writer_hash = self.registry["writers"][0]["writer_id_hash"]
        self.session = provenance.template(self.registry, self.registry_sha, self.writer_hash,
                                           "a" * 40, now=NOW)
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        if os.name != "nt":
            self.root.chmod(0o700)

    def private_file(self, name, data):
        path = self.root / name
        path.write_bytes(data)
        if os.name != "nt":
            path.chmod(0o600)
        return path

    def complete_metadata(self):
        session = deepcopy(self.session)
        session["observed"] = {
            "model_identifier": "iPad13,2",
            "app": {"bundle_identifier": "com.ichart.recognitionstudy", "app_version": "1.2.2",
                    "build_number": "55", "os_major": 26, "os_minor": 0},
            "observation": {"source": "device-info-metadata", "observed_at": NOW.isoformat(),
                            "evidence_sha256": "4" * 64},
            "device_classification": {"value": "oldest-supported",
                "rule_version": "synthetic-device-rule-v1", "rule_sha256": "5" * 64,
                "evidence_sha256": "6" * 64},
        }
        session["participant_self_report"] = {"handedness": "right", "pencil_experience": "experienced",
            "recorded_at": NOW.isoformat(), "source": "donor-self-report"}
        session["presented_instructions"] = {"prompt_plan_version": "synthetic-prompt-plan-v1",
            "orientation": "portrait", "chart_style": "simple-chord-sheet", "pace": "natural",
            "size": "normal", "construction": "root-first"}
        session["pipeline_evidence"] = {"capture_contract_version": "recognition-study-authorized-capture-v1",
            "feature_schema_version": "synthetic-feature-v1", "recognition_pipeline_version": "synthetic-pipeline-v1",
            "evidence_sha256": "7" * 64}
        return session

    def validate(self, value, registry=None, registry_sha=None):
        return provenance.validate_session(value, registry or self.registry,
            registry_sha or self.registry_sha, now=NOW)

    def test_template_preserves_unknowns_and_never_clears_collection(self):
        self.assertIsNone(self.session["observed"]["model_identifier"])
        self.assertTrue(all(v is None for v in self.session["observed"]["app"].values()))
        self.assertIsNone(self.session["participant_self_report"]["handedness"])
        self.assertGreater(len(provenance.metadata_gaps(self.session)), 10)
        self.assertIn("observation.evidence_sha256", provenance.metadata_gaps(self.session))
        for name, value in provenance.LIMITS.items():
            self.assertEqual(self.session[name], value)

    def test_complete_metadata_is_still_candidate_and_not_authorization(self):
        value = self.complete_metadata()
        self.validate(value)
        self.assertEqual(provenance.metadata_gaps(value), [])
        receipt = provenance.publish(value, self.root / "complete", windows_acl_reviewed=True)
        self.assertTrue(receipt["metadata_complete"])
        self.assertFalse(receipt["capture_authorized"])
        self.assertFalse(receipt["strict_eligibility"])
        self.assertFalse(receipt["authority_authenticated_by_tool"])
        self.assertEqual(receipt["independent_human_reader_count"], 0)
        self.assertIsNone(value["later_admission_evidence"]["leakage_check_version"])

    def test_registry_revision_change_cannot_silently_rebind_session(self):
        changed = deepcopy(self.registry)
        changed["revision"] = 2
        changed["previous_registry_sha256"] = self.registry_sha
        changed_sha = staging.sha(staging.json_bytes(changed) + b"\n")
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(self.session, changed, changed_sha)

    def test_split_and_consent_must_match_exact_registry_entry(self):
        for edit in (lambda v: v.update(split_role="development"),
                     lambda v: v["consent_binding"].update(policy_presentation_sha256="f" * 64),
                     lambda v: v.update(writer_id_hash="0" * 64)):
            value = deepcopy(self.session)
            edit(value)
            with self.subTest(value=value):
                with self.assertRaises(provenance.ProvenanceError):
                    self.validate(value)

    def test_registry_hash_and_protected_writer_integrity_fail_closed(self):
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(self.session, registry_sha="f" * 64)
        bad_registry = deepcopy(self.registry)
        bad_registry["writers"][0]["protected_writer_id"] = "99999999-9999-4999-8999-999999999999"
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(self.session, bad_registry)

    def test_unknown_private_content_fields_are_refused_at_every_layer(self):
        for key, location in (("ink", ()), ("chord_label", ("presented_instructions",)),
                              ("full_name", ("participant_self_report",)),
                              ("serial_number", ("observed",))):
            value = deepcopy(self.session)
            target = value
            for part in location:
                target = target[part]
            target[key] = "PRIVATE-SENTINEL"
            with self.subTest(key=key):
                with self.assertRaises(provenance.ProvenanceError) as error:
                    self.validate(value)
                self.assertNotIn("PRIVATE-SENTINEL", str(error.exception))

    def test_boolean_and_reader_count_cannot_be_forged_or_type_coerced(self):
        for key, invalid in (("capture_authorized", True), ("strict_eligibility", True),
                             ("authority_authenticated_by_tool", True),
                             ("independent_human_reader_count", False),
                             ("independent_human_reader_count", 2)):
            value = deepcopy(self.session)
            value[key] = invalid
            with self.subTest(key=key, invalid=invalid):
                with self.assertRaises(provenance.ProvenanceError):
                    self.validate(value)

    def test_observed_facts_need_fresh_metadata_evidence(self):
        value = self.complete_metadata()
        value["observed"]["observation"]["observed_at"] = (NOW - timedelta(hours=25)).isoformat()
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(value)
        value = self.complete_metadata()
        value["observed"]["observation"]["evidence_sha256"] = None
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(value)

    def test_device_classification_is_not_guessed_from_os_version(self):
        value = self.complete_metadata()
        value["observed"]["device_classification"]["rule_sha256"] = None
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(value)
        value["observed"]["device_classification"]["rule_sha256"] = "5" * 64
        value["observed"]["model_identifier"] = None
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(value)

    def test_self_report_and_presented_instructions_cannot_be_observed_behavior(self):
        value = self.complete_metadata()
        value["participant_self_report"]["source"] = "device-info-metadata"
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(value)
        value = self.complete_metadata()
        value["presented_instructions"]["actual_writing_pace"] = "fast"
        with self.assertRaises(provenance.ProvenanceError):
            self.validate(value)

    def test_nullable_fields_require_explicit_types_and_evidence_pairs(self):
        for edit in (lambda v: v["observed"]["app"].update(os_major=True),
                     lambda v: v["observed"]["app"].update(build_number=55),
                     lambda v: v["pipeline_evidence"].update(recognition_pipeline_version="invented-v1"),
                     lambda v: v["later_admission_evidence"].update(leakage_check_version="scanner-v1")):
            value = deepcopy(self.session)
            edit(value)
            with self.assertRaises(provenance.ProvenanceError):
                self.validate(value)

    def test_protocol_identifiers_match_lowercase_corpus_version_contract(self):
        for group, field in (("pipeline_evidence", "recognition_pipeline_version"),
                             ("pipeline_evidence", "feature_schema_version"),
                             ("presented_instructions", "prompt_plan_version"),
                             ("later_admission_evidence", "leakage_check_version")):
            value = self.complete_metadata()
            value[group][field] = "UPPERCASE-V1"
            with self.subTest(group=group, field=field):
                with self.assertRaises(provenance.ProvenanceError):
                    self.validate(value)

    def test_private_publication_is_immutable_and_permissions_restricted(self):
        output = self.root / "published"
        receipt = provenance.publish(self.session, output, windows_acl_reviewed=True)
        data = (output / "session-provenance.json").read_bytes()
        self.assertEqual(receipt["session_sha256"], staging.sha(data))
        if os.name != "nt":
            self.assertEqual(stat.S_IMODE(output.stat().st_mode), 0o700)
            self.assertTrue(all(stat.S_IMODE(p.stat().st_mode) == 0o600 for p in output.iterdir()))
        with self.assertRaises(provenance.ProvenanceError):
            provenance.publish(self.session, output, windows_acl_reviewed=True)
        self.assertEqual((output / "session-provenance.json").read_bytes(), data)

    def test_private_input_pins_actual_bytes_and_windows_acl_attestation(self):
        path = self.private_file("registry.json", self.registry_bytes)
        self.assertEqual(provenance._read_private_json(path, self.registry_sha,
                            windows_acl_reviewed=(os.name == "nt")), self.registry)
        with self.assertRaisesRegex(provenance.ProvenanceError, "^private_input_hash_mismatch$"):
            provenance._read_private_json(path, "f" * 64,
                                         windows_acl_reviewed=(os.name == "nt"))
        with self.assertRaisesRegex(provenance.ProvenanceError, "^windows_private_acl_review_required$"):
            provenance._read_private_json(path, self.registry_sha, platform_name="nt")
        self.assertEqual(provenance._read_private_json(path, self.registry_sha, platform_name="nt",
                            windows_acl_reviewed=True), self.registry)

    @unittest.skipIf(os.name == "nt", "POSIX permission semantics only")
    def test_private_input_rejects_world_readable_permissions(self):
        path = self.private_file("registry.json", self.registry_bytes)
        path.chmod(0o644)
        with self.assertRaisesRegex(provenance.ProvenanceError, "^private_input_permissions_required$"):
            provenance._read_private_json(path, self.registry_sha)

    def test_private_input_rejects_repository_paths_on_every_platform(self):
        path = self.private_file("registry.json", self.registry_bytes)
        (self.root / ".git").mkdir()
        with self.assertRaisesRegex(provenance.ProvenanceError, "^private_input_in_repository$"):
            provenance._read_private_json(path, self.registry_sha, windows_acl_reviewed=True)

    def test_cloud_destinations_are_refused_without_writing_on_every_platform(self):
        cloud = self.root / "OneDrive-Synthetic"
        cloud.mkdir()
        with self.assertRaises(provenance.ProvenanceError):
            provenance.publish(self.session, cloud / "output", windows_acl_reviewed=True)
        self.assertFalse((cloud / "output").exists())

    def test_symlink_destinations_are_refused_without_writing_where_supported(self):
        target = self.root / "real"
        target.mkdir()
        link = self.root / "link"
        try:
            link.symlink_to(target, target_is_directory=True)
        except OSError:
            self.skipTest("Symlink capability unavailable")
        with self.assertRaises(provenance.ProvenanceError):
            provenance.publish(self.session, link / "output", windows_acl_reviewed=True)
        self.assertFalse((target / "output").exists())

    def test_cli_reports_only_aggregate_metadata_and_content_free_errors(self):
        registry = self.private_file("registry.json", self.registry_bytes)
        session_data = json.dumps(self.session, indent=3).encode()
        session = self.private_file("session.json", session_data)
        stdout, stderr = io.StringIO(), io.StringIO()
        with redirect_stdout(stdout), redirect_stderr(stderr):
            code = provenance.main(["validate", "--registry", str(registry),
                "--registry-sha256", self.registry_sha, "--session", str(session),
                "--session-sha256", staging.sha(session_data), "--acknowledge-private-windows-acl"])
        self.assertEqual(code, 0)
        report = json.loads(stdout.getvalue())
        self.assertEqual(report["session_sha256"], staging.sha(session_data))
        for private in (self.writer_hash, self.registry["writers"][0]["consent_record_id"],
                        self.registry["writers"][0]["owner_account_id"], str(self.root)):
            self.assertNotIn(private, stdout.getvalue())
        session_data = b'{"PRIVATE-SENTINEL": "untrusted"}'
        session.write_bytes(session_data)
        stdout, stderr = io.StringIO(), io.StringIO()
        with redirect_stdout(stdout), redirect_stderr(stderr):
            code = provenance.main(["validate", "--registry", str(registry),
                "--registry-sha256", self.registry_sha, "--session", str(session),
                "--session-sha256", staging.sha(session_data), "--acknowledge-private-windows-acl"])
        self.assertEqual(code, 2)
        self.assertEqual(stderr.getvalue(), "donor_session_provenance_refused\n")
        self.assertEqual(stdout.getvalue(), "")

    def test_cli_argument_errors_do_not_echo_private_values(self):
        stdout, stderr = io.StringIO(), io.StringIO()
        with redirect_stdout(stdout), redirect_stderr(stderr):
            code = provenance.main(["PRIVATE-SENTINEL"])
        self.assertEqual(code, 2)
        self.assertEqual(stdout.getvalue(), "")
        self.assertEqual(stderr.getvalue(), "donor_session_provenance_refused\n")

    def test_cli_template_prepare_validate_round_trip_uses_new_immutable_outputs(self):
        registry = self.private_file("registry.json", self.registry_bytes)
        common = ["--registry", str(registry), "--registry-sha256", self.registry_sha,
                  "--acknowledge-private-windows-acl"]
        draft_out, prepared_out = self.root / "draft", self.root / "prepared"
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            code = provenance.main(["template", *common, "--writer-id-hash", self.writer_hash,
                "--source-head", "a" * 40, "--output-dir", str(draft_out)])
        self.assertEqual(code, 0)
        original_draft = (draft_out / "session-provenance.json").read_bytes()
        draft = staging.parse_json(original_draft)
        draft["participant_self_report"] = {"handedness": "left", "pencil_experience": "novice",
            "recorded_at": NOW.isoformat(), "source": "donor-self-report"}
        edited_bytes = json.dumps(draft, indent=2).encode()
        edited = self.private_file("edited-private-copy.json", edited_bytes)
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            code = provenance.main(["prepare", *common, "--session", str(edited),
                "--session-sha256", staging.sha(edited_bytes), "--output-dir", str(prepared_out)])
        self.assertEqual(code, 0)
        prepared = prepared_out / "session-provenance.json"
        stdout = io.StringIO()
        with redirect_stdout(stdout), redirect_stderr(io.StringIO()):
            code = provenance.main(["validate", *common, "--session", str(prepared),
                "--session-sha256", staging.sha(prepared.read_bytes())])
        self.assertEqual(code, 0)
        self.assertFalse(json.loads(stdout.getvalue())["metadata_complete"])
        self.assertEqual((draft_out / "session-provenance.json").read_bytes(), original_draft)

    def test_duplicate_json_keys_and_nonfinite_values_are_refused(self):
        for data in (b'{"private":1,"private":2}', b'{"value":NaN}'):
            path = self.private_file("malformed.json", data)
            with self.assertRaisesRegex(provenance.ProvenanceError, "^private_input_refused$"):
                provenance._read_private_json(path, staging.sha(data), windows_acl_reviewed=True)


if __name__ == "__main__":
    unittest.main()
