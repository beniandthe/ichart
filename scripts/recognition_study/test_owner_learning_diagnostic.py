"""Tests for the bounded owner-confirmed learning diagnostic runner."""
from __future__ import annotations

import contextlib
from datetime import timedelta
import io
import json
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import owner_learning_diagnostic as diag  # noqa: E402
import prepare_owner_experiment as experiment  # noqa: E402
import stage_capture_export as staging  # noqa: E402
import train_owner_experiment as fit  # noqa: E402

try:
    import torch as _TORCH
except ImportError:
    _TORCH = None


def _base_rooted_logits():
    return {
        "validity": [0.0, 0.0],
        "kind": [0.0, 0.0],
        "root_letter": [0.0, 0.0, 5.0, 0.0, 0.0, 0.0, 0.0],  # C
        "root_accidental": [4.0, 0.0, 0.0],  # natural
        "quality": [5.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],  # plain
        "extension": [0.0, 0.0, 0.0, 0.0, 5.0, 0.0, 0.0, 0.0, 0.0],  # 7
        "alteration_logits": [-5.0, -5.0, -5.0, 5.0, -5.0, -5.0, -5.0],  # b9
        "slash_presence": [-5.0, 5.0],  # present
        "slash_bass_letter": [0.0, 0.0, 0.0, 0.0, 5.0, 0.0, 0.0],  # E
        "slash_bass_accidental": [4.0, 0.0, 0.0],  # natural
    }


class RootedDiagnosticDecoderTests(unittest.TestCase):
    def test_rooted_decoder_ignores_arbitrary_validity_and_kind_logits(self):
        baseline = diag.decode_rooted_chord_diagnostic_logits(_base_rooted_logits())
        self.assertEqual(baseline[0].canonical_label, "C7(b9)/E")
        self.assertTrue(all(item.canonical_label != "%" for item in baseline))

        perturbations = [
            {"validity": [1e6, -1e6], "kind": [-1e6, 1e6]},
            {"validity": [-1e6, 1e6], "kind": [1e6, -1e6]},
            {"validity": [float("nan"), float("inf")], "kind": [float("-inf"), float("nan")]},
            {},  # omitted completely
        ]
        for extra in perturbations:
            sample = dict(_base_rooted_logits())
            sample.pop("validity")
            sample.pop("kind")
            sample.update(extra)
            decoded = diag.decode_rooted_chord_diagnostic_logits(sample)
            self.assertEqual(decoded, baseline)

    def test_rooted_decoder_excludes_repeat_and_rejects_nonfinite_rooted_logits(self):
        sample = _base_rooted_logits()
        sample["kind"] = [-1e9, 1e9]  # would force '%' in normal decoder
        decoded = diag.decode_rooted_chord_diagnostic_logits(sample, maximum_candidate_count=3)
        self.assertEqual(len(decoded), 3)
        self.assertNotIn("%", [item.canonical_label for item in decoded])

        bad = _base_rooted_logits()
        bad["root_letter"] = [float("nan")] * 7
        with self.assertRaisesRegex(fit.FitError, "nonfinite_diagnostic_logit"):
            diag.decode_rooted_chord_diagnostic_logits(bad)


class OwnerLearningDiagnosticTests(unittest.TestCase):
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
        self.prep_manifest_sha = self.prep_receipt["prepared_manifest_sha256"]

        # Distinct strictly newer post-preparation export for the diagnostic fit
        self.now += timedelta(minutes=1)
        self.fresh_b_export = self.fixture.root / "diag-fresh-export.jsonl"
        for row in rows:
            row["exported_at"] = self.now.isoformat()
        self.fresh_b_export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        self.fresh_b_batch = self.fixture.root / "diag-fresh-batch"
        staging.stage(
            self.fresh_b_export,
            self.fresh_b_batch,
            staging.sha(self.fresh_b_export.read_bytes()),
            now=self.now,
        )
        self.fresh_b_manifest_sha = staging.sha(
            (self.fresh_b_batch / "manifest.json").read_bytes()
        )
        self.args = SimpleNamespace(
            acknowledge_owner_confirmed_development_only=True,
            acknowledge_private_windows_acl=True,
            epochs=2,
            seed=17,
            device="cpu",
            expected_source_head="a" * 40,
            prepared_dir=self.prepared_dir,
            expected_manifest_sha256=self.prep_manifest_sha,
            original_batch_dir=self.fixture.batch,
            original_export=self.fixture.export,
            original_manifest_sha256=self.fixture.manifest_sha,
            capture_set_sha256=self.fixture.capture_sha,
            writer_review_path=self.review_path,
            writer_review_sha256=self.writer_sha,
            fresh_batch_dir=self.fresh_b_batch,
            fresh_export=self.fresh_b_export,
            fresh_manifest_sha256=self.fresh_b_manifest_sha,
            expected_count=2,
            output_dir=self.fixture.root / "diag-output",
        )

    @unittest.skipIf(_TORCH is None, "PyTorch not installed")
    def test_native_cpu_diagnostic_computes_before_after_and_keeps_receipt_content_free(self):
        out_dir = Path(self.args.output_dir)
        with mock.patch.object(fit, "source_identity", return_value="a" * 40):
            receipt = diag.diagnose(self.args, now=self.now)

        self.assertTrue(receipt["fit_completed"])
        self.assertTrue(receipt["in_sample_diagnostic_only"])
        self.assertTrue(receipt["training_losses_are_not_accuracy"])
        self.assertFalse(receipt["strict_corpus_eligible"])
        self.assertFalse(receipt["independent_ground_truth"])
        self.assertEqual(receipt["independent_human_reader_count"], 0)
        self.assertEqual(len(receipt["epoch_training_losses"]), 2)
        self.assertTrue(all(isinstance(x, float) and x > 0 for x in receipt["epoch_training_losses"]))
        self.assertTrue(isinstance(receipt["initial_masked_loss"], float))
        self.assertTrue(isinstance(receipt["final_masked_loss"], float))
        self.assertTrue(receipt["environment"]["disabled_head_parameters_unchanged"])
        self.assertTrue(receipt["environment"]["parameter_update_verified"])
        self.assertNotEqual(
            receipt["initial_state_tensor_sha256"], receipt["final_state_tensor_sha256"]
        )

        # Receipt must never contain raw chord labels or writer hashes
        receipt_text = (out_dir / "diagnostic-receipt.json").read_text(encoding="utf-8")
        sidecar = json.loads(self.review_path.read_text(encoding="utf-8"))
        self.assertNotIn(sidecar["actor"]["id_hash"], receipt_text)
        for card in sidecar["cards"]:
            self.assertNotIn(f'"{card["canonical_label"]}"', receipt_text)

        # Private diagnostics file exists, matches receipt hash, and has per-card before/after
        private_bytes = (out_dir / "private-diagnostics.json").read_bytes()
        self.assertEqual(staging.sha(private_bytes), receipt["private_diagnostics_sha256"])
        private_data = json.loads(private_bytes.decode("utf-8"))
        self.assertEqual(len(private_data["initial_cards"]), 2)
        self.assertEqual(len(private_data["final_cards"]), 2)

    @unittest.skipIf(_TORCH is None or not _TORCH.cuda.is_available(), "CUDA not available")
    def test_native_cuda_diagnostic_is_bitwise_deterministic_on_gpu(self):
        _, records, cached = experiment.validate_prepared(
            self.prepared_dir,
            self.prep_manifest_sha,
            now=self.now,
            windows_acl_reviewed=True,
        )
        w1, d1, p1, e1 = diag.run_diagnostic_from_cached(
            records, cached, epochs=2, seed=17, device="cuda"
        )
        w2, d2, p2, e2 = diag.run_diagnostic_from_cached(
            records, cached, epochs=2, seed=17, device="cuda"
        )
        self.assertEqual(e1["device_verification"]["actual_compute_device"], "cuda:0")
        self.assertTrue(e1["device_verification"]["all_compute_on_requested_device_verified"])
        self.assertTrue(e1["device_verification"]["deterministic_algorithms_enabled"])
        self.assertFalse(e1["device_verification"]["deterministic_warn_only"])
        self.assertEqual(d1, d2)
        self.assertEqual(p1, p2)
        self.assertEqual(e1["initial_state_tensor_sha256"], e2["initial_state_tensor_sha256"])
        self.assertEqual(e1["final_state_tensor_sha256"], e2["final_state_tensor_sha256"])
        self.assertNotEqual(e1["initial_state_tensor_sha256"], e1["final_state_tensor_sha256"])
        self.assertEqual(len(d1["epoch_training_losses"]), 2)
        self.assertTrue(bool(w1) and bool(w2))

    def test_preflight_refuses_reused_snapshot_and_cli_errors_are_content_free(self):
        self.args.fresh_batch_dir = self.preparation_batch
        self.args.fresh_export = self.preparation_export
        self.args.fresh_manifest_sha256 = self.preparation_manifest_sha
        with mock.patch.object(fit, "source_identity", return_value="a" * 40):
            with self.assertRaisesRegex(
                fit.FitError, "fit_requires_new_post_preparation_authorization_snapshot"
            ):
                diag.diagnose(self.args, now=self.now)

        stderr = io.StringIO()
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             contextlib.redirect_stderr(stderr):
            code = diag.main(
                [
                    "--prepared-dir", str(self.prepared_dir),
                    "--expected-manifest-sha256", self.prep_manifest_sha,
                    "--expected-source-head", "a" * 40,
                    "--original-batch-dir", str(self.fixture.batch),
                    "--original-export", str(self.fixture.export),
                    "--original-manifest-sha256", self.fixture.manifest_sha,
                    "--capture-set-sha256", self.fixture.capture_sha,
                    "--writer-review-path", str(self.review_path),
                    "--writer-review-sha256", self.writer_sha,
                    "--fresh-batch-dir", str(self.preparation_batch),
                    "--fresh-export", str(self.preparation_export),
                    "--fresh-manifest-sha256", self.preparation_manifest_sha,
                    "--output-dir", str(self.fixture.root / "diag-refused"),
                    "--expected-count", "2",
                    "--epochs", "2",
                    "--seed", "17",
                    "--device", "cpu",
                    "--acknowledge-owner-confirmed-development-only",
                    "--acknowledge-private-windows-acl",
                ]
            )
        self.assertEqual(code, 2)
        self.assertEqual(stderr.getvalue().strip(), "owner_learning_diagnostic_refused")


class KnownLogitMetricOracleTests(unittest.TestCase):
    @staticmethod
    def _peaked_logits_for(label, *, flip_alteration_bit=None, corrupt_slash_bass=False):
        from ichart_recognition_ml.models.output_contract import OUTPUT_HEADS, factorize_canonical_label

        factorized = factorize_canonical_label(label)
        logits = {"validity": [1e6, -1e6], "kind": [-1e6, 1e6]}
        for head in OUTPUT_HEADS:
            if head.name in ("validity", "kind"):
                continue
            n = len(head.labels)
            if head.is_independent_bernoulli:
                vec = [10.0 if float(v) > 0.5 else -10.0 for v in factorized.values[head.name]]
                if flip_alteration_bit is not None:
                    vec[flip_alteration_bit] = -vec[flip_alteration_bit]
                logits[head.name] = vec
            else:
                idx = int(factorized.values[head.name])
                if corrupt_slash_bass and head.name in ("slash_bass_letter", "slash_bass_accidental"):
                    idx = (idx + 1) % n
                logits[head.name] = [10.0 if i == idx else -10.0 for i in range(n)]
        return logits

    @staticmethod
    def _make_record(idx, label):
        values, active = fit.target_contract(label)
        return {
            "review_id": f"{idx:064x}",
            "source_bindings": {"canonical_packet_sha256": f"{idx + 100:064x}"},
            "canonical_label": label,
            "factor_values": values,
            "factor_active": active,
        }

    @unittest.skipIf(_TORCH is None, "PyTorch not installed")
    def test_known_logit_exact_conditional_denominators_and_alteration_vector_equality(self):
        torch = _TORCH
        # Card 0: slash chord with exact peaked logits (all 8 active heads match, exact match)
        # Card 1: non-slash chord with 1 flipped alteration bit & corrupted inactive slash_bass logits
        #   -> root/quality/extension/slash_presence match, alteration_logits misses (6/7 != 7/7),
        #      inactive slash_bass_* must NOT enter denominator (active=1, matched=1 from Card 0 only!)
        records = [
            self._make_record(1, "C7(b9)/E"),
            self._make_record(2, "F#-7"),
        ]
        per_sample = [
            self._peaked_logits_for("C7(b9)/E"),
            self._peaked_logits_for("F#-7", flip_alteration_bit=0, corrupt_slash_bass=True),
        ]

        class _StubModel(torch.nn.Module):
            def forward(self, trajectory, raster):
                return {
                    head: torch.tensor([s[head] for s in per_sample], dtype=torch.float32)
                    for head in per_sample[0]
                }

        dummy_traj = torch.zeros((2, 1, 256, 10), dtype=torch.float32)
        dummy_rast = torch.zeros((2, 96, 256, 1), dtype=torch.float32)
        aggregate, private_cards = diag._evaluate_snapshot(
            _StubModel(), dummy_traj, dummy_rast, records, torch, dummy_traj.device
        )

        # Exact counts: 1/2
        self.assertEqual(aggregate["record_count"], 2)
        self.assertEqual(aggregate["exact_target_agreement_count"], 1)
        self.assertAlmostEqual(aggregate["exact_target_agreement_rate"], 0.5)
        self.assertTrue(private_cards[0]["exact_target_match"])
        self.assertFalse(private_cards[1]["exact_target_match"])

        # Disabled heads must not appear in conditional_factor_agreement
        cfa = aggregate["conditional_factor_agreement"]
        self.assertNotIn("validity", cfa)
        self.assertNotIn("kind", cfa)

        # Whole 7-bit alteration vector equality: Card 0 matches, Card 1 misses (1 bit flipped)
        self.assertEqual(cfa["alteration_logits"], {"matched": 1, "active": 2, "rate": 0.5})

        # Conditional slash_bass denominators: active=1 (Card 0 only), matched=1 (Card 1's corrupted inactive logits ignored)
        self.assertEqual(cfa["slash_bass_letter"], {"matched": 1, "active": 1, "rate": 1.0})
        self.assertEqual(cfa["slash_bass_accidental"], {"matched": 1, "active": 1, "rate": 1.0})
        self.assertNotIn("slash_bass_letter", private_cards[1]["conditional_factor_matches"])
        self.assertNotIn("slash_bass_accidental", private_cards[1]["conditional_factor_matches"])

        # All other always-active heads match 2/2
        for head in ("root_letter", "root_accidental", "quality", "extension", "slash_presence"):
            self.assertEqual(cfa[head], {"matched": 2, "active": 2, "rate": 1.0})

    @unittest.skipIf(_TORCH is None, "PyTorch not installed")
    def test_zero_active_conditional_heads_report_active_zero_and_rate_none(self):
        torch = _TORCH
        records = [self._make_record(1, "C7"), self._make_record(2, "F#-7")]
        per_sample = [
            self._peaked_logits_for("C7", corrupt_slash_bass=True),
            self._peaked_logits_for("F#-7", corrupt_slash_bass=True),
        ]

        class _StubModel(torch.nn.Module):
            def forward(self, trajectory, raster):
                return {
                    head: torch.tensor([s[head] for s in per_sample], dtype=torch.float32)
                    for head in per_sample[0]
                }

        dummy_traj = torch.zeros((2, 1, 256, 10), dtype=torch.float32)
        dummy_rast = torch.zeros((2, 96, 256, 1), dtype=torch.float32)
        aggregate, _ = diag._evaluate_snapshot(
            _StubModel(), dummy_traj, dummy_rast, records, torch, dummy_traj.device
        )
        self.assertEqual(aggregate["exact_target_agreement_count"], 2)
        cfa = aggregate["conditional_factor_agreement"]
        self.assertEqual(cfa["slash_bass_letter"], {"matched": 0, "active": 0, "rate": None})
        self.assertEqual(cfa["slash_bass_accidental"], {"matched": 0, "active": 0, "rate": None})


if __name__ == "__main__":
    unittest.main()
