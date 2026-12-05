"""Tests for the scoped fixed-200-update CUDA memorization diagnostic runner."""
from __future__ import annotations

from datetime import timedelta
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import owner_learning_diagnostic as diag  # noqa: E402
import owner_overfit_diagnostic as overfit  # noqa: E402
import prepare_owner_experiment as experiment  # noqa: E402
import stage_capture_export as staging  # noqa: E402
import train_owner_experiment as fit  # noqa: E402

try:
    import torch as _TORCH
except ImportError:
    _TORCH = None


class OwnerOverfitDiagnosticTests(unittest.TestCase):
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

        self.overfit_now = self.fit_now + timedelta(minutes=2)
        self.overfit_export = self.fixture.root / "overfit-fresh-export.jsonl"
        for row in rows:
            row["exported_at"] = self.overfit_now.isoformat()
        self.overfit_export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        self.overfit_batch = self.fixture.root / "overfit-fresh-batch"
        staging.stage(
            self.overfit_export,
            self.overfit_batch,
            staging.sha(self.overfit_export.read_bytes()),
            now=self.overfit_now,
        )
        self.overfit_manifest_sha = staging.sha(
            (self.overfit_batch / "manifest.json").read_bytes()
        )

    def _loaded_records_and_cache(self):
        _, records, cached = experiment.validate_prepared(
            self.prepared_dir,
            self.prep_receipt["prepared_manifest_sha256"],
            now=self.overfit_now,
            windows_acl_reviewed=True,
        )
        return records, cached

    def test_fixed_recipe_constants_and_prior_runner_bounds_preserved(self):
        self.assertEqual(overfit.FIXED_UPDATES, 200)
        self.assertEqual(overfit.ANCHOR_STEP, 10)
        self.assertEqual(overfit.MILESTONE_UPDATES, (0, 1, 10, 25, 50, 100, 150, 200))
        self.assertEqual(overfit.FIXED_SEED, 17)
        self.assertEqual(overfit.FIXED_LEARNING_RATE, 1e-3)
        self.assertEqual(overfit.FIXED_WEIGHT_DECAY, 0.0)
        self.assertEqual(overfit.FIXED_DROPOUT, 0.0)
        # Ensure original MAX_EPOCHS=10 bound is never relaxed.
        self.assertEqual(fit.MAX_EPOCHS, 10)
        # Ensure CLI has no epoch/update/lr/seed override flags.
        cli_actions = {action.dest for action in overfit.parser()._actions}
        for forbidden in ("epochs", "updates", "seed", "lr", "learning_rate"):
            self.assertNotIn(forbidden, cli_actions)

    @unittest.skipIf(_TORCH is None, "PyTorch is not installed")
    def test_native_cpu_step0_and_step10_anchor_gates_and_privacy(self):
        records, cached = self._loaded_records_and_cache()
        _, diag_res, _, diag_env = diag.run_diagnostic_from_cached(
            records, cached, epochs=10, seed=fit.SEED, device="cpu"
        )
        init_sha = diag_env["initial_state_tensor_sha256"]
        step10_sha = diag_env["final_state_tensor_sha256"]
        step10_loss = diag_res["final"]["masked_loss"]

        # 1. Prefix-only hash is rejected before any training.
        with self.assertRaisesRegex(overfit.OverfitError, "overfit_invalid_step10_state_sha256"):
            overfit.run_overfit_diagnostic_from_cached(
                records,
                cached,
                expected_initial_state_sha256=init_sha,
                expected_step10_state_sha256=step10_sha[:16],
                expected_step10_post_update_loss=step10_loss,
                total_updates=12,
                milestones=(0, 1, 10, 12),
                device="cpu",
            )

        # 2. Wrong full initial state hash aborts before step 1.
        bad_init = init_sha[:-1] + ("0" if init_sha[-1] != "0" else "1")
        with self.assertRaisesRegex(overfit.OverfitError, "overfit_initial_state_hash_mismatch"):
            overfit.run_overfit_diagnostic_from_cached(
                records,
                cached,
                expected_initial_state_sha256=bad_init,
                expected_step10_state_sha256=step10_sha,
                expected_step10_post_update_loss=step10_loss,
                total_updates=12,
                milestones=(0, 1, 10, 12),
                device="cpu",
            )

        # 3. 1-char suffix mutation in step-10 hash aborts BEFORE step 11 (no prefix comparison).
        bad_step10 = step10_sha[:-1] + ("0" if step10_sha[-1] != "0" else "1")
        with self.assertRaisesRegex(overfit.OverfitError, "overfit_step10_state_hash_mismatch"):
            overfit.run_overfit_diagnostic_from_cached(
                records,
                cached,
                expected_initial_state_sha256=init_sha,
                expected_step10_state_sha256=bad_step10,
                expected_step10_post_update_loss=step10_loss,
                total_updates=12,
                milestones=(0, 1, 10, 12),
                device="cpu",
            )

        # 4. Step-10 post-update loss mismatch aborts BEFORE step 11.
        with self.assertRaisesRegex(
            overfit.OverfitError, "overfit_step10_post_update_loss_mismatch"
        ):
            overfit.run_overfit_diagnostic_from_cached(
                records,
                cached,
                expected_initial_state_sha256=init_sha,
                expected_step10_state_sha256=step10_sha,
                expected_step10_post_update_loss=step10_loss + 1e-4,
                total_updates=12,
                milestones=(0, 1, 10, 12),
                device="cpu",
            )

        # 5. Exact step-0 & step-10 anchor passes and completes all requested updates.
        weights, agg, private_report, env = overfit.run_overfit_diagnostic_from_cached(
            records,
            cached,
            expected_initial_state_sha256=init_sha,
            expected_step10_state_sha256=step10_sha,
            expected_step10_post_update_loss=step10_loss,
            total_updates=12,
            milestones=(0, 1, 10, 12),
            device="cpu",
        )
        self.assertTrue(len(weights) > 0)
        self.assertEqual(len(agg["step_training_losses"]), 12)
        self.assertEqual(set(agg["milestones"]), {"0", "1", "10", "12"})
        self.assertEqual(agg["milestones"]["0"]["state_tensor_sha256"], init_sha)
        self.assertEqual(agg["milestones"]["10"]["state_tensor_sha256"], step10_sha)
        self.assertEqual(agg["milestones"]["10"]["post_update_masked_loss"], step10_loss)
        self.assertNotEqual(agg["milestones"]["12"]["state_tensor_sha256"], step10_sha)
        self.assertTrue(env["initial_state_gate_verified"])
        self.assertTrue(env["step10_anchor_gate_verified"])
        self.assertTrue(env["disabled_head_parameters_unchanged"])
        self.assertEqual(set(private_report["milestone_cards"]), {"0", "1", "10", "12"})

    @unittest.skipIf(_TORCH is None, "PyTorch is not installed")
    def test_native_cpu_end_to_end_publication_and_privacy(self):
        source_head = "b" * 40
        prior_out = self.fixture.root / "prior-10ep-out"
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
            epochs=10,
            seed=fit.SEED,
            device="cpu",
            acknowledge_owner_confirmed_development_only=True,
            acknowledge_private_windows_acl=True,
        )
        with mock.patch.object(fit, "source_identity", return_value=source_head):
            diag.diagnose(diag_args, now=self.fit_now)

        prior_receipt_path = prior_out / "diagnostic-receipt.json"
        prior_receipt_sha = staging.sha(prior_receipt_path.read_bytes())

        overfit_out = self.fixture.root / "overfit-out"
        overfit_args = SimpleNamespace(
            prepared_dir=str(self.prepared_dir),
            expected_manifest_sha256=self.prep_receipt["prepared_manifest_sha256"],
            expected_source_head=source_head,
            original_batch_dir=str(self.fixture.batch),
            original_export=str(self.fixture.export),
            original_manifest_sha256=self.fixture.manifest_sha,
            capture_set_sha256=self.fixture.capture_sha,
            writer_review_path=str(self.review_path),
            writer_review_sha256=self.writer_sha,
            fresh_batch_dir=str(self.overfit_batch),
            fresh_export=str(self.overfit_export),
            fresh_manifest_sha256=self.overfit_manifest_sha,
            prior_receipt_path=str(prior_receipt_path),
            expected_prior_receipt_sha256=prior_receipt_sha,
            output_dir=str(overfit_out),
            expected_count=2,
            device="cpu",
            acknowledge_owner_confirmed_development_only=True,
            acknowledge_private_windows_acl=True,
        )
        with mock.patch.object(fit, "source_identity", return_value=source_head), mock.patch.object(
            overfit, "FIXED_UPDATES", 12
        ), mock.patch.object(overfit, "MILESTONE_UPDATES", (0, 1, 10, 12)):
            receipt = overfit.overfit_diagnose(overfit_args, now=self.overfit_now)

        self.assertTrue(receipt["initial_state_gate_verified"])
        self.assertTrue(receipt["step10_anchor_gate_verified"])
        self.assertFalse(receipt["strict_corpus_eligible"])
        self.assertEqual(receipt["independent_human_reader_count"], 0)
        self.assertTrue(receipt["memorization_diagnostic_only"])

        public_text = (overfit_out / "overfit-receipt.json").read_text(encoding="utf-8")
        records, _ = self._loaded_records_and_cache()
        for row in records:
            self.assertNotIn(row["capture_id"], public_text)
            self.assertNotIn(row["review_id"], public_text)
            self.assertNotIn(row["writer_id_hash"], public_text)
            self.assertNotIn(row["canonical_label"], public_text)

    @unittest.skipIf(_TORCH is None or not _TORCH.cuda.is_available(), "CUDA is not available")
    def test_native_cuda_step10_anchor_matches_and_advances(self):
        records, cached = self._loaded_records_and_cache()
        _, diag_res, _, diag_env = diag.run_diagnostic_from_cached(
            records, cached, epochs=10, seed=fit.SEED, device="cuda"
        )
        _, agg, _, env = overfit.run_overfit_diagnostic_from_cached(
            records,
            cached,
            expected_initial_state_sha256=diag_env["initial_state_tensor_sha256"],
            expected_step10_state_sha256=diag_env["final_state_tensor_sha256"],
            expected_step10_post_update_loss=diag_res["final"]["masked_loss"],
            total_updates=12,
            milestones=(0, 1, 10, 12),
            device="cuda",
        )
        self.assertEqual(env["device"], "cuda")
        self.assertTrue(env["initial_state_gate_verified"])
        self.assertTrue(env["step10_anchor_gate_verified"])
        self.assertEqual(
            agg["milestones"]["10"]["state_tensor_sha256"],
            diag_env["final_state_tensor_sha256"],
        )


if __name__ == "__main__":
    unittest.main()
