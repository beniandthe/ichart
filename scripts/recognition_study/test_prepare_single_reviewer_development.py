"""Synthetic single-review development adapter tests; no participants or Torch."""
from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
from datetime import timedelta
import io
import json
import os
from pathlib import Path
import tempfile
import unittest

import donor_session_provenance as provenance
import donor_writer_registry as registry_tool
import prepare_owner_experiment as owner
import prepare_single_reviewer_development as development
import review_capture_batch as review
import stage_capture_export as staging
import test_prepare_owner_experiment as owner_fixtures
from test_stage_capture_export import NOW, uid


class SingleReviewerDevelopmentTests(unittest.TestCase):
    stage = owner_fixtures.OwnerExperimentPreparationTests.stage
    write_writer = owner_fixtures.OwnerExperimentPreparationTests.write_writer

    def setUp(self):
        # Reuse the existing synthetic, genuine-wire-format source fixtures;
        # no old owner adapter behavior or receipt is changed.
        owner_fixtures.OwnerExperimentPreparationTests.setUp(self)
        self.registry = dict(schema_version=registry_tool.REGISTRY_VERSION, revision=1,
            previous_registry_sha256=None, created_at=(NOW-timedelta(minutes=30)).isoformat(),
            strict_eligibility=False, independent_human_reader_count=0,
            capture_authorized=False, authority_authenticated_by_tool=False,
            writers=[dict(physical_person_id=uid(700), owner_account_id=uid(701),
                protected_writer_id=self.old_rows[0]["protected_writer_id"],
                writer_id_hash=self.old_records[0]["writer_id_hash"], split_role="development",
                split_status="candidate", reserved_at=(NOW-timedelta(minutes=30)).isoformat(),
                identity_snapshot_sha256="a"*64,
                consent_record_id=self.old_records[0]["consent_record_id"],
                consent_record_sha256=self.old_records[0]["consent_record_sha256"],
                policy_presentation_id=self.old_rows[0]["policy"]["presentation_id"],
                policy_presentation_sha256=self.old_records[0]["policy_presentation_sha256"])])
        self.registry_path, self.registry_sha = self.private_json("registry.json", self.registry)
        self.session = provenance.template(self.registry, self.registry_sha,
            self.old_records[0]["writer_id_hash"], "a"*40, now=NOW-timedelta(minutes=20))
        self.session_path, self.session_sha = self.private_json("session.json", self.session)
        self.reviewer_id = "1"*64
        stamp = (NOW+timedelta(minutes=3)).isoformat()
        self.single = dict(schema_version=development.REVIEW_SCHEMA,
            review_job_sha256=staging.sha(staging.json_bytes(self.job)),
            actor=dict(id_hash=self.reviewer_id, is_human=True, music_literate=True,
                is_capture_writer=False, saw_prompt=True, saw_model_predictions=False,
                source="local-person-entry", recorded_at=stamp),
            cards=[dict(**binding, outcome="canonical-notation", canonical_label="D7",
                        recorded_at=stamp) for binding in self.job["cards"]])
        self.single_path, self.single_sha = self.private_json("single-review.json", self.single)
        if os.name != "nt":
            self.root.chmod(0o700)
            for item in self.root.rglob("*"):
                item.chmod(0o700 if item.is_dir() else 0o600)

    def private_json(self, name, value):
        path = self.root/name
        path.write_bytes(staging.json_bytes(value)+b"\n")
        if os.name != "nt":
            path.chmod(0o600)
        return path, staging.sha(path.read_bytes())

    def rewrite_single(self):
        self.single_path, self.single_sha = self.private_json("single-review.json", self.single)

    def args(self):
        return (self.old_batch, self.old_export, self.old_manifest_sha, self.capture_sha,
                self.writer_path, self.writer_sha, self.single_path, self.single_sha,
                self.fresh_batch, self.fresh_export, self.fresh_manifest_sha,
                self.registry_path, self.registry_sha, self.session_path, self.session_sha)

    def kwargs(self):
        return dict(expected_count=2, acknowledge_single_reviewer_development_only=True,
                    reviewer_id_hash=self.reviewer_id, windows_acl_reviewed=True, now=self.now)

    def prepare(self, output=None, **overrides):
        kwargs = self.kwargs(); kwargs.update(overrides)
        return development.prepare(*self.args(), output or self.root/"prepared", **kwargs)

    def readback(self, receipt, root=None):
        return development.validate_prepared(root or self.root/"prepared",
            receipt["prepared_manifest_sha256"], now=self.now, windows_acl_reviewed=True)

    def mutate_prepared(self, mutate):
        receipt = self.prepare()
        root = self.root/"prepared"
        manifest = json.loads((root/development.MANIFEST_NAME).read_text())
        mutate(root, manifest)
        for name, binding in manifest["files"].items():
            data = (root/name).read_bytes()
            binding.update(sha256=staging.sha(data), byte_count=len(data))
        manifest["records_sha256"] = staging.sha((root/"development-records.jsonl").read_bytes())
        raw = staging.json_bytes(manifest)+b"\n"
        (root/development.MANIFEST_NAME).write_bytes(raw)
        receipt["prepared_manifest_sha256"] = staging.sha(raw)
        (root/"preparation-receipt.json").write_bytes(staging.json_bytes(receipt)+b"\n")
        return receipt

    def test_one_review_is_sufficient_for_development_and_unknowns_stay_unknown(self):
        before = self.writer_path.read_bytes(), (self.old_batch/"manifest.json").read_bytes()
        receipt = self.prepare()
        manifest, rows, cached = self.readback(receipt)
        self.assertEqual(receipt["reviewer_count"], 1)
        self.assertEqual(receipt["independent_human_reader_count"], 0)
        self.assertFalse(receipt["strict_eligibility"])
        self.assertFalse(receipt["independent_ground_truth"])
        self.assertFalse(receipt["training_job_performed"])
        self.assertEqual(len(rows), 2)
        self.assertEqual(len(cached), 4)
        self.assertEqual(len(manifest["files"]), 12)
        self.assertEqual({r["canonical_label"] for r in rows}, {"D7"})
        self.assertEqual({r["split"] for r in rows}, {"development"})
        self.assertTrue(rows[0]["reviewer_evidence"]["actor"]["saw_prompt"])
        self.assertIsNone(self.session["observed"]["model_identifier"])
        self.assertEqual(before, (self.writer_path.read_bytes(), (self.old_batch/"manifest.json").read_bytes()))

    def test_exposure_is_recorded_and_never_a_blinding_gate(self):
        for index, flags in enumerate(((False, False), (True, False), (True, True))):
            self.single["actor"].update(saw_prompt=flags[0], saw_model_predictions=flags[1])
            self.rewrite_single()
            receipt = self.prepare(self.root/str(index))
            _, rows, _ = self.readback(receipt, self.root/str(index))
            actor = rows[0]["reviewer_evidence"]["actor"]
            self.assertEqual((actor["saw_prompt"], actor["saw_model_predictions"]), flags)

    def test_missing_scope_ack_and_wrong_reviewer_are_refused(self):
        for override in ({"acknowledge_single_reviewer_development_only": False},
                         {"reviewer_id_hash": "2"*64}):
            with self.assertRaises(development.DevelopmentError):
                self.prepare(**override)
        self.assertFalse((self.root/"prepared").exists())

    def test_real_actor_and_boolean_exposure_are_required_without_inventing_independence(self):
        for change in ({"is_human": False}, {"music_literate": False},
                       {"is_capture_writer": True}, {"saw_prompt": None},
                       {"saw_model_predictions": 0},
                       {"id_hash": self.old_records[0]["writer_id_hash"]}):
            actor = deepcopy(self.single["actor"])
            self.single["actor"].update(change); self.rewrite_single()
            with self.assertRaises(development.DevelopmentError): self.prepare()
            self.single["actor"] = actor

    def test_uncertain_or_missing_reviews_are_not_training_negatives(self):
        self.single["cards"][0].update(outcome="uncertain", canonical_label=None)
        self.rewrite_single()
        with self.assertRaisesRegex(development.DevelopmentError, "canonical_human_review_required"):
            self.prepare()
        self.single["cards"].pop(); self.rewrite_single()
        with self.assertRaisesRegex(development.DevelopmentError, "missing_or_extra_review_cards"):
            self.prepare()

    def test_original_job_and_review_hash_are_bound(self):
        self.single_path.write_bytes(self.single_path.read_bytes()+b" ")
        with self.assertRaisesRegex(development.DevelopmentError, "private_input_hash_mismatch"):
            self.prepare()
        self.single["review_job_sha256"] = "f"*64; self.rewrite_single()
        with self.assertRaisesRegex(development.DevelopmentError, "review_job_binding_mismatch"):
            self.prepare()

    def test_annotation_text_is_bounded_and_canonical(self):
        for value in (None, "", "D"*65, "D major seven"):
            self.single["cards"][0]["canonical_label"] = value; self.rewrite_single()
            with self.assertRaises(ValueError): self.prepare()

    def test_writer_confirmation_is_not_replaced_by_reviewer_confidence(self):
        self.writer["cards"][0]["prompt_matches"] = False; self.write_writer()
        if os.name != "nt": self.writer_path.chmod(0o600)
        with self.assertRaisesRegex(owner.ExperimentError, "complete_owner_confirmations_required"):
            self.prepare()

    def test_sealed_and_calibration_roles_are_refused_before_preparation(self):
        for role in ("sealed-evaluation", "calibration"):
            self.registry["writers"][0]["split_role"] = role
            self.registry_path, self.registry_sha = self.private_json("registry.json", self.registry)
            with self.assertRaisesRegex(development.DevelopmentError, "writer_not_reserved_development"):
                self.prepare()

    def test_registry_consent_and_session_pins_are_required(self):
        self.registry["writers"][0]["consent_record_sha256"] = "f"*64
        self.registry_path, self.registry_sha = self.private_json("registry.json", self.registry)
        with self.assertRaises((development.DevelopmentError, provenance.ProvenanceError)):
            self.prepare()

    def test_session_cannot_be_authored_after_source_snapshot(self):
        self.session["created_at"] = (NOW+timedelta(minutes=1)).isoformat()
        self.session_path, self.session_sha = self.private_json("session.json", self.session)
        with self.assertRaisesRegex(development.DevelopmentError, "session_metadata_postdates_source"):
            self.prepare()

    def test_session_cannot_claim_preflight_before_writer_reservation(self):
        self.registry["created_at"] = (NOW-timedelta(minutes=5)).isoformat()
        self.registry["writers"][0]["reserved_at"] = (NOW-timedelta(minutes=5)).isoformat()
        self.registry_path, self.registry_sha = self.private_json("registry.json", self.registry)
        self.session["registry_sha256"] = self.registry_sha
        self.session_path, self.session_sha = self.private_json("session.json", self.session)
        with self.assertRaisesRegex(development.DevelopmentError, "session_precedes_writer_reservation"):
            self.prepare()

    def test_fresh_authority_and_retention_rechecked(self):
        with self.assertRaisesRegex(owner.ExperimentError, "fresh_authorization_snapshot_stale_or_future"):
            self.prepare(now=NOW+timedelta(minutes=21))
        self.fresh_rows[0]["consent"]["status"] = "withdrawn"
        self.fresh_export.write_bytes(b"".join(staging.json_bytes(r)+b"\n" for r in self.fresh_rows))
        with self.assertRaises(review.ReviewError): self.prepare()

    def test_prepared_label_tamper_refused_even_when_outer_hashes_rebuilt(self):
        def mutate(root, manifest):
            path = root/"development-records.jsonl"
            rows = [json.loads(line) for line in path.read_text().splitlines()]
            rows[0]["canonical_label"] = "E7"
            path.write_bytes(b"".join(staging.json_bytes(r)+b"\n" for r in rows))
        receipt = self.mutate_prepared(mutate)
        with self.assertRaisesRegex(development.DevelopmentError, "single_reviewer_label_changed"):
            self.readback(receipt)

    def test_prepared_strict_claims_or_binding_extensions_are_refused(self):
        receipt = self.mutate_prepared(lambda root, m: m["limits"].update(strict_eligibility=True))
        with self.assertRaisesRegex(development.DevelopmentError, "development_contract_changed"):
            self.readback(receipt)

    def test_prepared_capture_binding_tamper_refused_with_rebuilt_outer_hashes(self):
        def mutate(root, manifest):
            path = root/"original-records.jsonl"
            rows = [json.loads(line) for line in path.read_text().splitlines()]
            rows[0]["envelope_sha256"] = "f"*64
            path.write_bytes(b"".join(staging.json_bytes(r)+b"\n" for r in rows))
        receipt = self.mutate_prepared(mutate)
        with self.assertRaisesRegex(development.DevelopmentError, "development_capture_set_changed"):
            self.readback(receipt)

    def test_repository_and_cloud_inputs_are_refused(self):
        (self.root/".git").mkdir()
        with self.assertRaisesRegex(registry_tool.RegistryError, "repository_private_path_forbidden"):
            self.prepare()
        (self.root/".git").rmdir()
        cloud = self.root/"OneDrive-Synthetic"; cloud.mkdir()
        target = cloud/"review.json"; target.write_bytes(self.single_path.read_bytes())
        if os.name != "nt": target.chmod(0o600)
        with self.assertRaisesRegex(registry_tool.RegistryError, "cloud_private_path_forbidden"):
            development._read(target, review.MAX_REVIEW_BYTES, True)

    def test_symlink_input_refused_where_supported(self):
        target = self.root/"linked.json"
        try: target.symlink_to(self.single_path)
        except (OSError, NotImplementedError): self.skipTest("unprivileged symlinks unavailable")
        with self.assertRaises(registry_tool.RegistryError):
            development._read(target, review.MAX_REVIEW_BYTES, True)

    @unittest.skipIf(os.name == "nt", "POSIX permissions only")
    def test_world_readable_input_is_refused(self):
        self.single_path.chmod(0o644)
        with self.assertRaisesRegex(registry_tool.RegistryError, "private_permissions_required"):
            self.prepare()

    def test_form_has_no_prompt_or_model_answers_and_explicit_exposure_choices(self):
        out = self.root/"form"
        receipt = development.prepare_review_form(self.old_batch, self.old_export,
            self.old_manifest_sha, self.capture_sha, out, windows_acl_reviewed=True)
        page = (out/"single-review.html").read_text()
        self.assertNotIn('"display_text"', page)
        self.assertNotIn('"C7"', page)
        self.assertIn("saw_prompt", page)
        self.assertIn("saw_model_predictions", page)
        self.assertIn("connect-src 'none'", page)
        self.assertFalse(receipt["review_performed"])
        with self.assertRaises(review.ReviewError):
            development.prepare_review_form(self.old_batch, self.old_export,
                self.old_manifest_sha, self.capture_sha, out, windows_acl_reviewed=True)

    def test_existing_owner_validator_does_not_admit_new_schema(self):
        receipt = self.prepare()
        with self.assertRaises(review.ReviewError):
            owner.validate_prepared(self.root/"prepared", receipt["prepared_manifest_sha256"], now=self.now)

    def test_cli_is_content_free_and_reports_only_metadata(self):
        output, error = io.StringIO(), io.StringIO()
        with redirect_stdout(output), redirect_stderr(error):
            result = development.main(["private-sentinel"])
        self.assertEqual(result, 2)
        self.assertEqual(output.getvalue(), "")
        self.assertEqual(error.getvalue(), "single_reviewer_development_refused\n")
        receipt = self.prepare()
        with redirect_stdout(output), redirect_stderr(error):
            result = development.main(["validate", "--prepared-dir", str(self.root/"prepared"),
                "--manifest-sha256", receipt["prepared_manifest_sha256"], "--acknowledge-private-windows-acl"])
        self.assertEqual(result, 0)
        self.assertNotIn(self.reviewer_id, output.getvalue())
        self.assertNotIn('"D7"', output.getvalue())


if __name__ == "__main__":
    unittest.main()
