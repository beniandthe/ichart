"""Tests for the read-only input-integrity and frozen-weight sensitivity audit."""
from __future__ import annotations

from datetime import timedelta
import json
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import owner_input_sensitivity_audit as sensitivity  # noqa: E402
import owner_learning_diagnostic as diag  # noqa: E402
import prepare_owner_experiment as experiment  # noqa: E402
import stage_capture_export as staging  # noqa: E402
import train_owner_experiment as fit  # noqa: E402

try:
    import torch as _TORCH
except ImportError:
    _TORCH = None


class OwnerInputSensitivityAuditTests(unittest.TestCase):
    def setUp(self):
        from test_review_capture_batch import WholeChordReviewTests
        from test_stage_capture_export import NOW

        self.fixture = WholeChordReviewTests()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.now = NOW + timedelta(hours=2)
        self.review_path = self.fixture.write_review(self.fixture.sidecar())
        self.writer_sha = staging.sha(self.review_path.read_bytes())

        rows = [staging.parse_json(line) for line in self.fixture.export.read_bytes().splitlines()]
        self.preparation_export = self.fixture.root / "prep-fresh-export.jsonl"
        for row in rows:
            row["exported_at"] = self.now.isoformat()
        self.preparation_export.write_bytes(
            b"".join(staging.json_bytes(row) + b"\n" for row in rows)
        )
        self.preparation_batch = self.fixture.root / "prep-fresh-batch"
        staging.stage(
            self.preparation_export,
            self.preparation_batch,
            staging.sha(self.preparation_export.read_bytes()),
            now=self.now,
        )
        self.preparation_manifest_sha = staging.sha(
            (self.preparation_batch / "manifest.json").read_bytes()
        )
        self.prepared_dir = self.fixture.root / "prepared"
        self.prep_receipt = experiment.prepare(
            self.fixture.batch,
            self.fixture.export,
            self.fixture.manifest_sha,
            self.fixture.capture_sha,
            self.review_path,
            self.writer_sha,
            self.preparation_batch,
            self.preparation_export,
            self.preparation_manifest_sha,
            self.prepared_dir,
            expected_count=2,
            acknowledge_owner_confirmed_development_only=True,
            windows_acl_reviewed=True,
            now=self.now,
        )

        self.fit_now = self.now + timedelta(minutes=2)
        self.fit_export = self.fixture.root / "fit-fresh-export.jsonl"
        for row in rows:
            row["exported_at"] = self.fit_now.isoformat()
        self.fit_export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        self.fit_batch = self.fixture.root / "fit-fresh-batch"
        staging.stage(
            self.fit_export,
            self.fit_batch,
            staging.sha(self.fit_export.read_bytes()),
            now=self.fit_now,
        )
        self.fit_manifest_sha = staging.sha((self.fit_batch / "manifest.json").read_bytes())

        self.audit_now = self.fit_now + timedelta(minutes=2)
        self.audit_export = self.fixture.root / "audit-fresh-export.jsonl"
        for row in rows:
            row["exported_at"] = self.audit_now.isoformat()
        self.audit_export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        self.audit_batch = self.fixture.root / "audit-fresh-batch"
        staging.stage(
            self.audit_export,
            self.audit_batch,
            staging.sha(self.audit_export.read_bytes()),
            now=self.audit_now,
        )
        self.audit_manifest_sha = staging.sha((self.audit_batch / "manifest.json").read_bytes())

    def _loaded_inputs(self):
        _, records, cached = experiment.validate_prepared(
            self.prepared_dir,
            self.prep_receipt["prepared_manifest_sha256"],
            now=self.audit_now,
            windows_acl_reviewed=True,
        )
        originals, packets, writer, _, _, _ = experiment.verify_inputs(
            self.fixture.batch,
            self.fixture.export,
            self.fixture.manifest_sha,
            self.fixture.capture_sha,
            self.review_path,
            self.writer_sha,
            self.audit_batch,
            self.audit_export,
            self.audit_manifest_sha,
            expected_count=2,
            acknowledge_owner_confirmed_development_only=True,
            now=self.audit_now,
        )
        return records, originals, packets, writer, cached

    def test_input_integrity_passes_and_reports_aggregate_counts(self):
        records, originals, packets, writer, cached = self._loaded_inputs()
        summary = sensitivity.audit_input_integrity(records, originals, packets, writer, cached)
        self.assertEqual(summary["record_count"], 2)
        self.assertEqual(summary["exact_row_order_matched_count"], 2)
        self.assertEqual(summary["capture_to_target_matched_count"], 2)
        self.assertEqual(summary["trajectory_reencode_exact_match_count"], 2)
        self.assertEqual(summary["raster_reencode_exact_match_count"], 2)
        self.assertEqual(summary["all_finite_trajectory_count"], 2)
        self.assertEqual(summary["all_finite_raster_count"], 2)
        self.assertEqual(summary["all_zero_trajectory_count"], 0)
        self.assertEqual(summary["all_zero_raster_count"], 0)

    def test_input_integrity_fails_closed_on_cached_feature_tampering_or_row_swap(self):
        records, originals, packets, writer, cached = self._loaded_inputs()

        bad_traj = dict(cached)
        first_traj = records[0]["trajectory"]["relative_path"]
        flipped = bytearray(bad_traj[first_traj])
        flipped[0] ^= 0x01
        bad_traj[first_traj] = bytes(flipped)
        with self.assertRaisesRegex(
            sensitivity.AuditError, "audit_cached_trajectory_reencoding_mismatch"
        ):
            sensitivity.audit_input_integrity(records, originals, packets, writer, bad_traj)

        bad_rast = dict(cached)
        first_rast = records[0]["raster"]["relative_path"]
        rflipped = bytearray(bad_rast[first_rast])
        rflipped[0] ^= 0x01
        bad_rast[first_rast] = bytes(rflipped)
        with self.assertRaisesRegex(
            sensitivity.AuditError, "audit_cached_raster_reencoding_mismatch"
        ):
            sensitivity.audit_input_integrity(records, originals, packets, writer, bad_rast)

        with self.assertRaisesRegex(sensitivity.AuditError, "audit_row_order_mismatch"):
            sensitivity.audit_input_integrity(
                list(reversed(records)), originals, packets, writer, cached
            )

    @unittest.skipIf(_TORCH is None, "PyTorch is not installed")
    def test_native_cpu_frozen_weight_audit_equivariance_and_privacy(self):
        source_head = "a" * 40
        prior_out = self.fixture.root / "prior-diag-out"
        diag_args = SimpleNamespace(
            prepared_dir=str(self.prepared_dir),
            expected_manifest_sha256=self.prep_receipt["prepared_manifest_sha256"],
            expected_source_head=source_head,
            original_batch_dir=str(self.fixture.batch),
            original_export=str(self.fixture.export),
            original_manifest_sha256=self.fixture.manifest_sha,
            capture_set_sha256=self.fixture.capture_sha,
            writer_review_path=str(self.review_path),
            writer_review_sha256=self.writer_sha,
            fresh_batch_dir=str(self.fit_batch),
            fresh_export=str(self.fit_export),
            fresh_manifest_sha256=self.fit_manifest_sha,
            output_dir=str(prior_out),
            expected_count=2,
            epochs=1,
            seed=fit.SEED,
            device="cpu",
            acknowledge_owner_confirmed_development_only=True,
            acknowledge_private_windows_acl=True,
        )
        with mock.patch.object(fit, "source_identity", return_value=source_head):
            prior_receipt = diag.diagnose(diag_args, now=self.fit_now)

        prior_receipt_path = prior_out / "diagnostic-receipt.json"
        weights_path = prior_out / "research-weights.pt"
        prior_receipt_sha = staging.sha(prior_receipt_path.read_bytes())
        weights_sha = prior_receipt["research_weights_sha256"]

        audit_out = self.fixture.root / "sensitivity-audit-out"
        audit_args = SimpleNamespace(
            prepared_dir=str(self.prepared_dir),
            expected_manifest_sha256=self.prep_receipt["prepared_manifest_sha256"],
            expected_source_head=source_head,
            original_batch_dir=str(self.fixture.batch),
            original_export=str(self.fixture.export),
            original_manifest_sha256=self.fixture.manifest_sha,
            capture_set_sha256=self.fixture.capture_sha,
            writer_review_path=str(self.review_path),
            writer_review_sha256=self.writer_sha,
            fresh_batch_dir=str(self.audit_batch),
            fresh_export=str(self.audit_export),
            fresh_manifest_sha256=self.audit_manifest_sha,
            prior_receipt_path=str(prior_receipt_path),
            expected_prior_receipt_sha256=prior_receipt_sha,
            weights_path=str(weights_path),
            expected_weights_sha256=weights_sha,
            output_dir=str(audit_out),
            expected_count=2,
            seed=fit.SEED,
            device="cpu",
            acknowledge_owner_confirmed_development_only=True,
            acknowledge_private_windows_acl=True,
        )
        with mock.patch.object(fit, "source_identity", return_value=source_head):
            receipt = sensitivity.audit(audit_args, now=self.audit_now)

        # Frozen-weight immutability and permutation equivariance
        final_sec = receipt["sensitivity"]["final_model"]
        self.assertTrue(final_sec["weights_unchanged_after_all_forward_passes"])
        self.assertEqual(
            final_sec["state_tensor_sha256_before"], prior_receipt["final_state_tensor_sha256"]
        )
        self.assertEqual(
            final_sec["state_tensor_sha256_after"], prior_receipt["final_state_tensor_sha256"]
        )
        self.assertTrue(final_sec["permutation_equivariance"]["equivariant_within_tolerance"])
        self.assertEqual(final_sec["permutation_equivariance"]["top1_full_chord_changed_count"], 0)
        self.assertEqual(set(final_sec["conditions"]), set(sensitivity.FROZEN_CONDITIONS))
        self.assertAlmostEqual(
            final_sec["conditions"]["original_paired"]["masked_loss"],
            prior_receipt["final_masked_loss"],
            places=5,
        )

        # Seed-17 initial baseline verified via exact canonical state hash
        init_sec = receipt["sensitivity"]["initial_model_baseline"]
        self.assertTrue(init_sec["available"])
        self.assertEqual(init_sec["status"], "verified_exact_seed_hash_match")
        self.assertTrue(init_sec["weights_unchanged_after_all_forward_passes"])
        self.assertTrue(init_sec["permutation_equivariance"]["equivariant_within_tolerance"])

        # Privacy check: public receipt must not leak capture/review/writer IDs or labels
        public_text = (audit_out / "sensitivity-receipt.json").read_text(encoding="utf-8")
        records, originals, _, _, _ = self._loaded_inputs()
        for row, orig in zip(records, originals):
            self.assertNotIn(row["capture_id"], public_text)
            self.assertNotIn(row["review_id"], public_text)
            self.assertNotIn(row["writer_id_hash"], public_text)
            self.assertNotIn(orig["prompted_intent"]["displayText"], public_text)

        # Initial baseline hash mismatch must mark unavailable without substituting
        _, _, _, _, cached = self._loaded_inputs()
        agg_mismatch, _, _ = sensitivity.run_frozen_sensitivity_from_cached(
            records,
            cached,
            weights_path.read_bytes(),
            expected_weights_sha256=weights_sha,
            expected_final_state_sha256=prior_receipt["final_state_tensor_sha256"],
            expected_initial_state_sha256="0" * 64,
            expected_model_config=prior_receipt["environment"]["model_config"],
            seed=fit.SEED,
            device="cpu",
        )
        self.assertFalse(agg_mismatch["initial_model_baseline"]["available"])
        self.assertEqual(
            agg_mismatch["initial_model_baseline"]["status"], "unavailable_hash_mismatch"
        )

        # Fail closed on weights file hash mismatch and canonical state hash mismatch
        with self.assertRaisesRegex(sensitivity.AuditError, "audit_weights_file_sha_mismatch"):
            sensitivity.run_frozen_sensitivity_from_cached(
                records,
                cached,
                weights_path.read_bytes(),
                expected_weights_sha256="f" * 64,
                expected_final_state_sha256=prior_receipt["final_state_tensor_sha256"],
                expected_initial_state_sha256=None,
                expected_model_config=prior_receipt["environment"]["model_config"],
                seed=fit.SEED,
                device="cpu",
            )
        with self.assertRaisesRegex(sensitivity.AuditError, "audit_canonical_state_hash_mismatch"):
            sensitivity.run_frozen_sensitivity_from_cached(
                records,
                cached,
                weights_path.read_bytes(),
                expected_weights_sha256=weights_sha,
                expected_final_state_sha256="f" * 64,
                expected_initial_state_sha256=None,
                expected_model_config=prior_receipt["environment"]["model_config"],
                seed=fit.SEED,
                device="cpu",
            )

    @unittest.skipIf(_TORCH is None or not _TORCH.cuda.is_available(), "CUDA is not available")
    def test_native_cuda_frozen_weight_audit_equivariance_and_immutability(self):
        records, _, _, _, cached = self._loaded_inputs()
        weights_bytes, _, _, env = diag.run_diagnostic_from_cached(
            records, cached, epochs=1, seed=fit.SEED, device="cuda"
        )
        weights_sha = staging.sha(weights_bytes)
        agg, _, audit_env = sensitivity.run_frozen_sensitivity_from_cached(
            records,
            cached,
            weights_bytes,
            expected_weights_sha256=weights_sha,
            expected_final_state_sha256=env["final_state_tensor_sha256"],
            expected_initial_state_sha256=env["initial_state_tensor_sha256"],
            expected_model_config=env["model_config"],
            seed=fit.SEED,
            device="cuda",
        )
        self.assertEqual(audit_env["device"], "cuda")
        self.assertTrue(agg["final_model"]["weights_unchanged_after_all_forward_passes"])
        self.assertTrue(
            agg["final_model"]["permutation_equivariance"]["equivariant_within_tolerance"]
        )
        self.assertTrue(agg["initial_model_baseline"]["available"])
        self.assertTrue(
            agg["initial_model_baseline"]["weights_unchanged_after_all_forward_passes"]
        )


if __name__ == "__main__":
    unittest.main()
