"""Synthetic single-review runner gates; no participant data or real research fit."""
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import importlib.util
import io
import json
import os
from pathlib import Path
import struct
from types import SimpleNamespace
import tempfile
import unittest
from unittest import mock

import train_single_reviewer_development as runner
import train_owner_experiment as fit
import prepare_single_reviewer_development as preparation
import stage_capture_export as staging
import test_train_owner_experiment as owner_tests


class SingleReviewerFitTests(unittest.TestCase):
    def setUp(self):
        original = owner_tests.OwnerExperimentFitTests()
        original.setUp()
        self.originals = deepcopy(original.original)
        self.rows = deepcopy(original.rows)
        self.features = original.features
        self.reviewer_hash = "b" * 64
        self.actor = dict(id_hash=self.reviewer_hash, is_human=True, music_literate=True,
                          is_capture_writer=False, saw_prompt=True, saw_model_predictions=False,
                          source="local-person-entry", recorded_at="2026-12-05T12:00:00+00:00")
        self.reviewer = dict(actor=self.actor, cards=[])
        for row, source in zip(self.rows, self.originals):
            review_id = staging.sha((source["capture_id"] + ":" + source["source_row_sha256"]).encode())
            card = dict(review_id=review_id, outcome="canonical-notation",
                        canonical_label=row["canonical_label"])
            self.reviewer["cards"].append(card)
            row.update(schema_version=preparation.SCHEMA, review_id=review_id,
                       label_source=preparation.LABEL_SOURCE, limits=deepcopy(preparation.LIMITS),
                       reviewer_evidence=dict(actor=deepcopy(self.actor), card=deepcopy(card)))
        self.temp = tempfile.TemporaryDirectory(prefix="study-single-reviewer-runner-synthetic-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.root.chmod(0o700)
        self.args = SimpleNamespace(
            prepared_dir=str(self.root / "prepared"), expected_manifest_sha256="1" * 64,
            expected_source_head="a" * 40, output_dir=str(self.root / "fit"), expected_count=2,
            epochs=1, seed=17, device="cpu", acknowledge_single_reviewer_development_only=True,
            acknowledge_private_windows_acl=True)
        for name in runner.INPUT_NAMES:
            setattr(self.args, name, str(self.root / name) if name in runner.PRIVATE_PATH_NAMES else "c" * 64)
        self.args.reviewer_id_hash = self.reviewer_hash
        self.bindings = dict(capture_set_sha256="c" * 64, writer_review_sha256="d" * 64,
            reviewer_review_sha256="e" * 64, reviewer_id_hash=self.reviewer_hash,
            registry_sha256="2" * 64, session_sha256="3" * 64,
            fresh_manifest_sha256="4" * 64, fresh_export_sha256="5" * 64,
            fresh_consent_event_watermark=4, fresh_authorization_snapshot_at="2026-12-05T12:00:00+00:00")
        self.current = dict(self.bindings, fresh_manifest_sha256="6" * 64,
            fresh_export_sha256="7" * 64, fresh_authorization_snapshot_at="2026-12-05T12:01:00+00:00")
        self.manifest = dict(schema_version=preparation.SCHEMA, record_count=2, writer_count=1,
                             prepared_at="2026-12-05T12:00:30+00:00",
                             limits=deepcopy(preparation.LIMITS), input_bindings=self.bindings)
        self.environment = dict(execution_variant=fit.EXECUTION_VARIANT,
            state_tensor_hash_contract=fit.STATE_TENSOR_HASH_CONTRACT, device="cpu",
            parameter_update_verified=True, disabled_head_parameters_unchanged=True,
            device_verification=dict(requested_device="cpu", actual_compute_device="cpu",
                                     all_compute_on_requested_device_verified=True))

    def run_train(self, *, core_side_effect=None, core_result=None):
        with mock.patch.object(fit, "source_identity", return_value=self.args.expected_source_head), \
             mock.patch.object(preparation, "validate_prepared", return_value=(self.manifest, self.rows, self.features)), \
             mock.patch.object(preparation, "verify_inputs", return_value=(self.originals, {}, {}, self.reviewer, self.current)), \
             mock.patch.object(runner, "validate_source_features"), \
             mock.patch.object(fit, "fit_from_cached", side_effect=core_side_effect,
                               return_value=core_result or (b"synthetic-model-bytes", [1.25], self.environment)) as core:
            value = runner.train(self.args, now=datetime(2026, 12, 5, 12, 2, tzinfo=timezone.utc))
        return value, core

    def test_single_review_label_is_used_even_when_it_differs_from_prompt(self):
        row, card = self.rows[0], self.reviewer["cards"][0]
        row["canonical_label"] = card["canonical_label"] = "D7"
        row["reviewer_evidence"]["card"] = deepcopy(card)
        row["factor_values"], row["factor_active"] = fit.target_contract("D7")
        self.assertNotEqual(row["canonical_label"], self.originals[0]["prompted_intent"]["displayText"])
        self.assertEqual(runner.validate_training_rows(self.rows, self.originals, self.reviewer,
                                                      self.reviewer_hash), self.rows)

    def test_exposure_is_recorded_and_not_a_forced_blind_attestation(self):
        for seen_prompt, seen_model in ((True, True), (True, False), (False, False)):
            self.reviewer["actor"].update(saw_prompt=seen_prompt, saw_model_predictions=seen_model)
            for row in self.rows:
                row["reviewer_evidence"]["actor"] = deepcopy(self.reviewer["actor"])
            runner.validate_training_rows(self.rows, self.originals, self.reviewer, self.reviewer_hash)
        self.reviewer["actor"]["saw_prompt"] = "yes"
        with self.assertRaisesRegex(runner.DevelopmentFitError, "fit_exposure_declaration_missing"):
            runner.validate_training_rows(self.rows, self.originals, self.reviewer, self.reviewer_hash)

    def test_missing_acknowledgement_refuses_before_prepared_or_compute(self):
        self.args.acknowledge_single_reviewer_development_only = False
        with mock.patch.object(preparation, "validate_prepared") as validator, \
             mock.patch.object(fit, "fit_from_cached") as core:
            with self.assertRaisesRegex(runner.DevelopmentFitError, "acknowledgement_required"):
                runner.train(self.args)
            validator.assert_not_called()
            core.assert_not_called()

    def test_role_label_targets_and_actual_reviewer_tamper_are_refused(self):
        for mutation in ("role", "label", "mask", "reviewer", "count", "strict"):
            rows, reviewer = deepcopy(self.rows), deepcopy(self.reviewer)
            if mutation == "role": rows[0]["split"] = "sealed-evaluation"
            if mutation == "label": rows[0]["canonical_label"] = "D7"
            if mutation == "mask": rows[0]["factor_active"]["kind"] = True
            if mutation == "reviewer": reviewer["actor"]["id_hash"] = self.originals[0]["writer_id_hash"]
            if mutation == "count": reviewer["cards"] = reviewer["cards"][:1]
            if mutation == "strict": rows[0]["limits"]["strict_eligibility"] = True
            with self.subTest(mutation=mutation), self.assertRaises((runner.DevelopmentFitError, fit.FitError)):
                runner.validate_training_rows(rows, self.originals, reviewer, self.reviewer_hash)

    def test_manifest_scope_cannot_claim_owner_or_strict_format(self):
        for key, value in (("schema_version", "owner-confirmed-study-development-v1"), ("writer_count", 2)):
            original = self.manifest[key]
            self.manifest[key] = value
            with self.assertRaisesRegex(runner.DevelopmentFitError, "fit_prepared_scope_mismatch"):
                self.run_train()
            self.manifest[key] = original

    def test_old_unchanged_snapshot_and_changed_registry_or_review_refused_before_fit(self):
        for key in ("fresh_authorization_snapshot_at", "fresh_export_sha256", "fresh_manifest_sha256"):
            current = dict(self.current)
            self.current[key] = self.bindings[key]
            with self.subTest(key=key), self.assertRaises(fit.FitError):
                self.run_train()
            self.current = current
        for key in ("reviewer_review_sha256", "reviewer_id_hash", "registry_sha256", "session_sha256"):
            current = dict(self.current)
            self.current[key] = "f" * 64
            with self.subTest(key=key), self.assertRaisesRegex(fit.FitError, "source_mismatch"):
                self.run_train()
            self.current = current

    def test_new_preflight_validator_rejection_cannot_reach_compute(self):
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(preparation, "validate_prepared", side_effect=preparation.DevelopmentError("private_input_hash_mismatch")), \
             mock.patch.object(fit, "fit_from_cached") as core:
            with self.assertRaises(preparation.DevelopmentError):
                runner.train(self.args)
            core.assert_not_called()

    def test_newer_export_that_still_predates_preparation_is_refused(self):
        self.current["fresh_authorization_snapshot_at"] = "2026-12-05T12:00:20+00:00"
        with self.assertRaisesRegex(runner.DevelopmentFitError, "fit_requires_authorization_after_preparation"):
            self.run_train()

    def test_protocol_is_frozen_before_compute_and_receipt_keeps_true_limits(self):
        frozen = {}
        real_json_bytes = fit.json_bytes
        def capture_protocol(value):
            data = real_json_bytes(value)
            if value.get("schema_version") == runner.RUN_VERSION and "fit_preflight_at" in value:
                frozen["bytes"] = data + b"\n"
            return data
        def synthetic_fit(*args, **kwargs):
            self.assertIn("bytes", frozen)
            return b"synthetic-model-bytes", [1.25], self.environment
        with mock.patch.object(fit, "json_bytes", side_effect=capture_protocol):
            receipt, core = self.run_train(core_side_effect=synthetic_fit)
        core.assert_called_once()
        output = Path(self.args.output_dir)
        self.assertEqual((output / "run-protocol.json").read_bytes(), frozen["bytes"])
        self.assertEqual(receipt["run_protocol_sha256"], staging.sha(frozen["bytes"]))
        self.assertEqual(receipt["reviewer_count"], 1)
        self.assertEqual(receipt["independent_human_reader_count"], 0)
        for name in ("strict_eligibility", "strict_corpus_eligible", "independent_ground_truth", "evaluation_performed", "calibrated", "shipping_eligible"):
            self.assertIs(receipt[name], False)
        self.assertEqual(receipt["reviewer_exposure"], dict(saw_prompt=True, saw_model_predictions=False))
        public = fit.json_bytes(receipt).decode()
        self.assertNotIn(self.reviewer_hash, public)
        self.assertNotIn(str(self.root), public)
        self.assertNotIn(self.rows[0]["canonical_label"], public)

    def test_output_inside_source_or_repository_is_refused(self):
        self.args.output_dir = str(Path(self.args.prepared_dir) / "fit")
        with self.assertRaisesRegex(runner.DevelopmentFitError, "overlaps_source|private_output"):
            self.run_train()

    def test_wrong_device_or_nonfinite_result_is_not_published(self):
        self.environment["device_verification"]["actual_compute_device"] = "cuda:0"
        with self.assertRaisesRegex(runner.DevelopmentFitError, "fit_compute_device_not_observed"):
            self.run_train()
        self.assertFalse(Path(self.args.output_dir).exists())
        self.environment["device_verification"]["actual_compute_device"] = "cpu"
        with self.assertRaisesRegex(runner.DevelopmentFitError, "fit_result_invalid"):
            self.run_train(core_result=(b"synthetic", [float("nan")], self.environment))
        self.assertFalse(Path(self.args.output_dir).exists())

    def test_changed_source_after_compute_cannot_publish(self):
        with mock.patch.object(fit, "source_identity", side_effect=["a" * 40, "c" * 40]), \
             mock.patch.object(preparation, "validate_prepared", return_value=(self.manifest, self.rows, self.features)), \
             mock.patch.object(preparation, "verify_inputs", return_value=(self.originals, {}, {}, self.reviewer, self.current)), \
             mock.patch.object(runner, "validate_source_features"), \
             mock.patch.object(fit, "fit_from_cached", return_value=(b"synthetic", [1.0], self.environment)):
            with self.assertRaisesRegex(runner.DevelopmentFitError, "fit_source_changed_during_run"):
                runner.train(self.args)
        self.assertFalse(Path(self.args.output_dir).exists())

    def test_cli_malformed_arguments_never_echo_private_values(self):
        for args in ([], ["--private-path-SENSITIVE_SENTINEL"], ["--device", "SENSITIVE_SENTINEL"]):
            output, errors = io.StringIO(), io.StringIO()
            with mock.patch("sys.stdout", output), mock.patch("sys.stderr", errors):
                self.assertEqual(runner.main(args), 2)
            self.assertEqual(output.getvalue(), "")
            self.assertEqual(errors.getvalue(), "single_reviewer_development_fit_refused\n")

    def real_prepared_args(self):
        import test_prepare_single_reviewer_development as fixtures
        fixture = fixtures.SingleReviewerDevelopmentTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        prepared_receipt = fixture.prepare()
        rows = deepcopy(fixture.fresh_rows)
        for row in rows:
            row["exported_at"] = (fixtures.NOW + timedelta(minutes=12)).isoformat()
            row["consent_event_watermark"] = 6
        export, batch, manifest_sha = fixture.stage("fit-fresh", rows)
        if os.name != "nt":
            export.chmod(0o600)
            for item in batch.rglob("*"):
                item.chmod(0o700 if item.is_dir() else 0o600)
        args = SimpleNamespace(**dict(zip(runner.INPUT_NAMES, (*fixture.args(), fixture.reviewer_id))),
            prepared_dir=str(fixture.root / "prepared"),
            expected_manifest_sha256=prepared_receipt["prepared_manifest_sha256"],
            expected_source_head="a" * 40, output_dir=str(fixture.root / "synthetic-fit"),
            expected_count=2, epochs=1, seed=17, device="cpu",
            acknowledge_single_reviewer_development_only=True,
            acknowledge_private_windows_acl=True)
        args.fresh_export, args.fresh_batch_dir, args.fresh_manifest_sha256 = export, batch, manifest_sha
        return fixture, args

    def test_actual_prepared_review_registry_and_new_snapshot_reach_only_synthetic_compute(self):
        fixture, args = self.real_prepared_args()
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(fit, "fit_from_cached", return_value=(b"synthetic-only", [1.0], self.environment)) as core:
            result = runner.train(args, now=fixture.now + timedelta(minutes=3))
        self.assertEqual(result["record_count"], 2)
        self.assertEqual(result["reviewer_count"], 1)
        self.assertEqual({row["canonical_label"] for row in core.call_args[0][0]}, {"D7"})
        self.assertFalse(result["independent_ground_truth"])
        args.fresh_export, args.fresh_batch_dir, args.fresh_manifest_sha256 = (
            fixture.fresh_export, fixture.fresh_batch, fixture.fresh_manifest_sha)
        args.output_dir = str(fixture.root / "refused-old-snapshot-fit")
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(fit, "fit_from_cached") as core:
            with self.assertRaisesRegex(fit.FitError, "fit_requires_new_post_preparation_authorization_snapshot"):
                runner.train(args, now=fixture.now + timedelta(minutes=3))
            core.assert_not_called()
        self.assertFalse(Path(args.output_dir).exists())

    def repack_prepared(self, args):
        root = Path(args.prepared_dir)
        manifest = json.loads((root / preparation.MANIFEST_NAME).read_text())
        for name, binding in manifest["files"].items():
            data = (root / name).read_bytes()
            binding.update(sha256=staging.sha(data), byte_count=len(data))
        manifest["records_sha256"] = staging.sha((root / "development-records.jsonl").read_bytes())
        raw = staging.json_bytes(manifest) + b"\n"
        args.expected_manifest_sha256 = staging.sha(raw)
        (root / preparation.MANIFEST_NAME).write_bytes(raw)
        receipt = preparation.preparation_receipt(manifest, args.expected_manifest_sha256)
        (root / "preparation-receipt.json").write_bytes(staging.json_bytes(receipt) + b"\n")

    def test_repacked_finite_feature_tamper_is_refused_before_compute(self):
        fixture, args = self.real_prepared_args()
        root = Path(args.prepared_dir)
        rows = [json.loads(line) for line in (root / "development-records.jsonl").read_bytes().splitlines()]
        name = rows[0]["trajectory"]["relative_path"]
        raw = (root / name).read_bytes()
        altered = struct.pack("<f", struct.unpack("<f", raw[:4])[0] + 0.25) + raw[4:]
        (root / name).write_bytes(altered)
        rows[0]["trajectory"]["sha256"] = staging.sha(altered)
        (root / "development-records.jsonl").write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        self.repack_prepared(args)
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(fit, "fit_from_cached") as core:
            with self.assertRaisesRegex(runner.DevelopmentFitError, "fit_verified_packet_feature_mismatch"):
                runner.train(args, now=fixture.now + timedelta(minutes=3))
            core.assert_not_called()
        self.assertFalse(Path(args.output_dir).exists())

    def test_repacked_source_and_observation_tamper_are_refused_against_trusted_export(self):
        for altered_kind in ("source", "observed"):
            with self.subTest(kind=altered_kind):
                fixture, args = self.real_prepared_args()
                root = Path(args.prepared_dir)
                originals = [json.loads(line) for line in (root / "original-records.jsonl").read_bytes().splitlines()]
                rows = [json.loads(line) for line in (root / "development-records.jsonl").read_bytes().splitlines()]
                if altered_kind == "source":
                    originals[0]["envelope_sha256"] = "f" * 64
                    rows[0]["source_bindings"]["envelope_sha256"] = "f" * 64
                    expected = "development_capture_set_changed|fit_original_source_binding_mismatch"
                else:
                    originals[0]["client_app_context"] = dict(originals[0]["client_app_context"], extraSyntheticFact="invented")
                    rows[0]["observed_provenance"]["client_app_context"] = originals[0]["client_app_context"]
                    expected = "fit_original_provenance_mismatch"
                for name, values in (("original-records.jsonl", originals), ("development-records.jsonl", rows)):
                    (root / name).write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in values))
                self.repack_prepared(args)
                with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
                     mock.patch.object(fit, "fit_from_cached") as core:
                    with self.assertRaisesRegex((runner.DevelopmentFitError, preparation.DevelopmentError), expected):
                        runner.train(args, now=fixture.now + timedelta(minutes=3))
                    core.assert_not_called()
                self.assertFalse(Path(args.output_dir).exists())

    @unittest.skipUnless(importlib.util.find_spec("torch") is not None, "native Torch unavailable; run synthetic check on PC")
    def test_native_cpu_core_accepts_single_reviewer_tensor_rows(self):
        weights, losses, environment = fit.fit_from_cached(self.rows, self.features, epochs=1, device="cpu")
        self.assertTrue(weights)
        self.assertEqual(len(losses), 1)
        self.assertEqual(environment["device"], "cpu")
        self.assertTrue(environment["parameter_update_verified"])

    @unittest.skipUnless(importlib.util.find_spec("torch") is not None, "native Torch unavailable; run synthetic check on PC")
    def test_native_cuda_core_accepts_single_reviewer_tensor_rows(self):
        torch = fit.importlib.import_module("torch")
        if not torch.cuda.is_available():
            self.skipTest("native CUDA unavailable; verify on PC")
        weights, losses, environment = fit.fit_from_cached(self.rows, self.features, epochs=1, device="cuda")
        self.assertTrue(weights)
        self.assertEqual(len(losses), 1)
        self.assertEqual(environment["device"], "cuda")
        self.assertTrue(environment["device_verification"]["all_compute_on_requested_device_verified"])


if __name__ == "__main__":
    unittest.main()
