"""Synthetic input/role/mask checks; optional native Torch fit is separately gated."""
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import importlib.util
from pathlib import Path
from types import SimpleNamespace
import subprocess
import unittest
from unittest import mock

import train_owner_experiment as fit
import stage_capture_export as staging
from ichart_recognition_ml.features import InkPoint, InkStroke, encode_feature_artifacts

TORCH_AVAILABLE = importlib.util.find_spec("torch") is not None


def _cuda_available():
    return TORCH_AVAILABLE and fit.importlib.import_module("torch").cuda.is_available()


class OwnerExperimentFitTests(unittest.TestCase):
    def setUp(self):
        writer = "a" * 64
        self.original = [{"capture_id": "capture-" + str(i), "source_row_sha256": str(i) * 64,
            "writer_id_hash": writer, "prompted_intent": {"displayText": label}}
            for i, label in enumerate(("C7/G", "Db△9"))]
        self.review = {"actor": {"id_hash": writer}, "cards": []}
        self.rows = []
        self.features = {}
        trajectory, raster = encode_feature_artifacts((InkStroke((InkPoint(0, 0), InkPoint(5, 6), InkPoint(9, 1))),))
        for source in self.original:
            review_id = staging.sha((source["capture_id"] + ":" + source["source_row_sha256"]).encode())
            label = source["prompted_intent"]["displayText"]
            self.review["cards"].append({"review_id": review_id, "outcome": "canonical-notation",
                "canonical_label": label, "own_handwriting": True, "prompt_matches": True})
            values, active = fit.target_contract(label)
            stem = source["capture_id"]
            self.rows.append({"capture_id": stem, "writer_id_hash": writer, "split": "development",
                "canonical_label": label, "factor_values": values, "factor_active": active,
                "trajectory": {"relative_path": stem + ".f32"}, "raster": {"relative_path": stem + ".u8"}})
            self.features[stem + ".f32"] = trajectory.to_bytes()
            self.features[stem + ".u8"] = raster.to_bytes()

    def test_full_chord_targets_preserve_slash_and_alterations_and_disable_acceptance(self):
        values, active = fit.target_contract("D-7(b5)/Ab")
        self.assertFalse(active["validity"])
        self.assertFalse(active["kind"])
        self.assertTrue(active["slash_bass_letter"])
        self.assertTrue(active["slash_bass_accidental"])
        self.assertEqual(values["alteration_logits"], [0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
        _, plain_active = fit.target_contract("C7")
        self.assertFalse(plain_active["slash_bass_letter"])
        self.assertFalse(plain_active["slash_bass_accidental"])

    def test_rows_must_match_actual_original_review_and_single_owner(self):
        self.assertEqual(fit.validate_training_rows(self.rows, self.original, self.review), self.rows)
        mutations = (
            ("canonical_label", "D7", "fit_label_binding_mismatch"),
            ("writer_id_hash", "b" * 64, "fit_writer_binding_mismatch"),
            ("split", "sealed-evaluation", "fit_role_not_development"),
        )
        for field, value, error in mutations:
            with self.subTest(field=field):
                changed = deepcopy(self.rows)
                changed[0][field] = value
                with self.assertRaisesRegex(fit.FitError, error):
                    fit.validate_training_rows(changed, self.original, self.review)
        changed = deepcopy(self.review)
        changed["cards"][0]["prompt_matches"] = False
        with self.assertRaisesRegex(fit.FitError, "fit_writer_evidence_missing"):
            fit.validate_training_rows(self.rows, self.original, changed)

    def test_missing_duplicate_or_extra_capture_is_refused(self):
        for rows in (self.rows[:1], [self.rows[0], self.rows[0]], self.rows + self.rows):
            with self.assertRaises(fit.FitError):
                fit.validate_training_rows(rows, self.original, self.review)

    def test_target_or_conditional_mask_tampering_is_refused(self):
        for field in ("factor_values", "factor_active"):
            rows = deepcopy(self.rows)
            rows[0][field]["validity"] = 1 if field == "factor_values" else True
            if field == "factor_values":
                rows[0][field]["root_letter"] = 6
            with self.assertRaisesRegex(fit.FitError, "fit_target_or_mask_mismatch"):
                fit.validate_training_rows(rows, self.original, self.review)

    def test_refreshed_snapshot_can_change_but_immutable_review_binding_cannot(self):
        prepared = {"input_bindings": {"capture_set_sha256": "a" * 64, "writer_review_sha256": "b" * 64,
            "fresh_manifest_sha256": "c" * 64, "fresh_export_sha256": "f" * 64,
            "fresh_consent_event_watermark": 3,
            "fresh_authorization_snapshot_at": "2026-12-03T06:00:00+00:00"}}
        current = dict(prepared["input_bindings"], fresh_manifest_sha256="d" * 64,
                       fresh_export_sha256="e" * 64, fresh_consent_event_watermark=4,
                       fresh_authorization_snapshot_at="2026-12-03T06:01:00+00:00")
        fit.reconcile_inputs(prepared, current)
        current["writer_review_sha256"] = "e" * 64
        with self.assertRaisesRegex(fit.FitError, "fit_preparation_source_mismatch"):
            fit.reconcile_inputs(prepared, current)
        current = dict(prepared["input_bindings"], fresh_consent_event_watermark=2)
        with self.assertRaisesRegex(fit.FitError, "fit_consent_watermark_regressed"):
            fit.reconcile_inputs(prepared, current)

    def test_fit_refuses_same_older_or_unchanged_post_preparation_exports(self):
        previous = {"capture_set_sha256": "a" * 64, "writer_review_sha256": "b" * 64,
            "fresh_manifest_sha256": "c" * 64, "fresh_export_sha256": "d" * 64,
            "fresh_consent_event_watermark": 3,
            "fresh_authorization_snapshot_at": "2026-12-03T06:00:00+00:00"}
        for timestamp in ("2026-12-03T06:00:00+00:00", "2026-12-03T05:59:00+00:00"):
            current = dict(previous, fresh_manifest_sha256="e" * 64, fresh_export_sha256="f" * 64,
                           fresh_authorization_snapshot_at=timestamp)
            with self.assertRaisesRegex(fit.FitError, "fit_requires_new_post_preparation_authorization_snapshot"):
                fit.reconcile_inputs({"input_bindings": previous}, current)
        for changed in ("fresh_manifest_sha256", "fresh_export_sha256"):
            current = dict(previous, fresh_authorization_snapshot_at="2026-12-03T06:01:00+00:00")
            current[changed] = "e" * 64
            with self.assertRaisesRegex(fit.FitError, "fit_requires_new_authorization_export"):
                fit.reconcile_inputs({"input_bindings": previous}, current)

    def test_fit_bounds_refuse_unbounded_or_wrong_device_runs(self):
        for epochs, seed, device in ((0, 17, "cpu"), (11, 17, "cpu"), (True, 17, "cpu"),
                                    (1, -1, "cpu"), (1, 17, "mps")):
            with self.assertRaises(fit.FitError):
                fit.validate_fit_config(epochs, seed, device)
        fit.validate_fit_config(1, 17, "cpu")

    def test_source_pin_rejects_dirty_or_wrong_source(self):
        completed = lambda stdout: subprocess.CompletedProcess([], 0, stdout=stdout)
        with mock.patch.object(fit.subprocess, "run", side_effect=[completed("a" * 40), completed("?? changed.py")]):
            with self.assertRaisesRegex(fit.FitError, "source_not_exact_clean_pin"):
                fit.source_identity("a" * 40)
        with mock.patch.object(fit.subprocess, "run", side_effect=[completed("b" * 40), completed("")]):
            with self.assertRaisesRegex(fit.FitError, "source_not_exact_clean_pin"):
                fit.source_identity("a" * 40)

    def test_optional_dependency_missing_fails_before_any_fit(self):
        with mock.patch.object(fit.importlib, "import_module", side_effect=ModuleNotFoundError):
            with self.assertRaisesRegex(fit.FitError, "torch_not_installed"):
                fit.fit_from_cached(self.rows, self.features)

    def test_conflicting_tf32_override_refuses_before_torch_import_on_any_device(self):
        for device in ("cpu", "cuda"):
            with self.subTest(device=device), \
                 mock.patch.dict(fit.os.environ, {"TORCH_ALLOW_TF32_CUBLAS_OVERRIDE": "1"}), \
                 mock.patch.object(fit.importlib, "import_module") as importer:
                with self.assertRaisesRegex(fit.FitError, "conflicting_tf32_cublas_override"):
                    fit.fit_from_cached(self.rows, self.features, device=device)
                importer.assert_not_called()

    def test_execution_variant_is_separate_from_shared_model_identity(self):
        self.assertEqual(fit.EXECUTION_VARIANT, "owner-confirmed-static-avgpool-v1")
        self.assertEqual(fit.STATIC_POOL_GEOMETRY["trajectory"]["kernel"], [8])
        self.assertEqual(fit.STATIC_POOL_GEOMETRY["raster"]["kernel"], [4, 4])

    @unittest.skipUnless(TORCH_AVAILABLE, "native Torch unavailable; run on PC")
    def test_native_static_pool_forward_and_backward_match_adaptive_float32_and_float64(self):
        torch = fit.importlib.import_module("torch")
        generator = torch.Generator().manual_seed(83)
        for dtype in (torch.float64, torch.float32):
            tolerance = 1e-12 if dtype == torch.float64 else 1e-6
            for spatial, target in (((64,), (8,)), ((12, 32), (3, 8))):
                with self.subTest(spatial=spatial, dtype=dtype):
                    original = torch.randn((2, 3, *spatial), dtype=dtype,
                                           generator=generator, requires_grad=True)
                    replacement = original.detach().clone().requires_grad_(True)
                    adaptive = (torch.nn.AdaptiveAvgPool1d(target[0]) if len(spatial) == 1
                                else torch.nn.AdaptiveAvgPool2d(target))
                    checked = fit.checked_static_pool(torch, spatial, target, 3)
                    expected, actual = adaptive(original), checked(replacement)
                    torch.testing.assert_close(actual, expected, rtol=tolerance, atol=tolerance)
                    upstream = torch.randn(expected.shape, dtype=dtype, generator=generator)
                    (expected * upstream).sum().backward()
                    (actual * upstream).sum().backward()
                    torch.testing.assert_close(replacement.grad, original.grad,
                                               rtol=tolerance, atol=tolerance)
                    self.assertFalse(list(checked.parameters()))

    @unittest.skipUnless(TORCH_AVAILABLE, "native Torch unavailable; run on PC")
    def test_native_cloned_model_outputs_gradients_and_state_signature_match(self):
        torch = fit.importlib.import_module("torch")
        from ichart_recognition_ml.models.dual_view import DualViewChordModel, DualViewModelConfig
        torch.manual_seed(29)
        config = DualViewModelConfig(trajectory_channels=4, raster_channels=4, fused_width=16, dropout=0.0)
        adaptive = DualViewChordModel(config)
        static = deepcopy(adaptive)
        state_before = {name: tensor.clone() for name, tensor in static.state_dict().items()}
        fit.install_experimental_static_pooling(static, torch)
        self.assertEqual(list(state_before), list(static.state_dict()))
        for name, tensor in static.state_dict().items():
            self.assertEqual(tensor.shape, state_before[name].shape)
            self.assertTrue(torch.equal(tensor, state_before[name]))
        trajectory = torch.randn((2, 1, 256, 10))
        raster = torch.rand((2, 96, 256, 1))
        expected, actual = adaptive(trajectory, raster), static(trajectory, raster)
        for name in expected:
            torch.testing.assert_close(actual[name], expected[name], rtol=1e-5, atol=1e-6)
        fit._masked_loss(expected, self.rows, torch).backward()
        fit._masked_loss(actual, self.rows, torch).backward()
        error_squared, reference_squared = 0.0, 0.0
        for (name, old), (new_name, new) in zip(adaptive.named_parameters(), static.named_parameters()):
            self.assertEqual(name, new_name)
            if old.grad is None:
                self.assertIsNone(new.grad)
            else:
                torch.testing.assert_close(new.grad, old.grad, rtol=5e-4, atol=2e-6)
                error_squared += float(((new.grad - old.grad).double() ** 2).sum().item())
                reference_squared += float((old.grad.double() ** 2).sum().item())
        self.assertLessEqual(error_squared ** 0.5, 1e-4 * max(reference_squared ** 0.5, 1e-12))

    @unittest.skipUnless(TORCH_AVAILABLE, "native Torch unavailable; run on PC")
    def test_native_static_pool_rejects_wrong_shape_and_architecture_contract(self):
        torch = fit.importlib.import_module("torch")
        from ichart_recognition_ml.models.dual_view import DualViewChordModel, DualViewModelConfig
        checked = fit.checked_static_pool(torch, (64,), (8,), 3)
        for shape in ((2, 3, 63), (2, 4, 64), (2, 3, 8, 8)):
            with self.assertRaisesRegex(fit.FitError, "experimental_pool_input_shape_changed"):
                checked(torch.zeros(shape))
        with self.assertRaisesRegex(fit.FitError, "nondivisible_static_pool_contract"):
            fit.checked_static_pool(torch, (63,), (8,), 3)
        model = DualViewChordModel(DualViewModelConfig(dropout=0.0))
        model.raster_encoder[-1] = torch.nn.AdaptiveAvgPool2d((3, 7))
        with self.assertRaisesRegex(fit.FitError, "experimental_adaptive_pool_contract_changed"):
            fit.install_experimental_static_pooling(model, torch)
        model.raster_encoder[-1] = torch.nn.AvgPool2d(4)
        with self.assertRaisesRegex(fit.FitError, "experimental_adaptive_pool_contract_changed"):
            fit.install_experimental_static_pooling(model, torch)

    @unittest.skipUnless(TORCH_AVAILABLE, "native Torch unavailable; run on PC")
    def test_native_state_tensor_hash_ignores_mapping_storage_and_pickle_container(self):
        torch = fit.importlib.import_module("torch")
        values = torch.tensor([1.0, 2.0, 3.0, 4.0])
        state = {"b": values[1:3], "a": values.reshape(2, 2)}
        rearranged = {"a": values.reshape(2, 2).clone(), "b": torch.tensor([2.0, 3.0])}
        digest = fit.state_tensor_sha256(state, torch)
        self.assertEqual(digest, fit.state_tensor_sha256(rearranged, torch))
        self.assertNotEqual(digest, fit.state_tensor_sha256({"a": values, "b": state["b"]}, torch))
        self.assertNotEqual(digest, fit.state_tensor_sha256({"a": state["a"], "b": torch.tensor([2.0, 4.0])}, torch))
        with self.assertRaisesRegex(fit.FitError, "unsupported_state_tensor_type"):
            fit.state_tensor_sha256({"a": values.double()}, torch)
        with self.assertRaisesRegex(fit.FitError, "nonfinite_state_tensor"):
            fit.state_tensor_sha256({"a": torch.tensor([float("nan")])}, torch)

    @unittest.skipUnless(importlib.util.find_spec("torch"), "native Torch unavailable; run on PC")
    def test_native_cpu_synthetic_fit_updates_weights_with_finite_loss(self):
        weights, losses, environment = fit.fit_from_cached(self.rows, self.features, epochs=1)
        self.assertTrue(weights)
        self.assertEqual(len(losses), 1)
        self.assertTrue(environment["parameter_update_verified"])
        self.assertTrue(environment["disabled_head_parameters_unchanged"])
        self.assertTrue(all(fit.math.isfinite(item) for item in losses))
        self.assertEqual(environment["execution_variant"], fit.EXECUTION_VARIANT)
        self.assertNotEqual(environment["initial_state_tensor_sha256"], environment["final_state_tensor_sha256"])
        proof = environment["device_verification"]
        self.assertEqual(proof["requested_device"], "cpu")
        self.assertEqual(proof["actual_compute_device"], "cpu")
        self.assertTrue(proof["deterministic_algorithms_enabled"])
        self.assertFalse(proof["deterministic_warn_only"])

    @unittest.skipUnless(_cuda_available(), "native CUDA unavailable; GPU proof requires PC CUDA")
    def test_native_cuda_repeat_fit_is_bitwise_deterministic_on_requested_device(self):
        results = [fit.fit_from_cached(self.rows, self.features, epochs=1, seed=17, device="cuda")
                   for _ in range(2)]
        self.assertEqual(results[0][1], results[1][1])
        first, second = results[0][2], results[1][2]
        self.assertEqual(first["initial_state_tensor_sha256"], second["initial_state_tensor_sha256"])
        self.assertEqual(first["final_state_tensor_sha256"], second["final_state_tensor_sha256"])
        self.assertNotEqual(first["initial_state_tensor_sha256"], first["final_state_tensor_sha256"])
        for environment in (first, second):
            proof = environment["device_verification"]
            self.assertEqual(proof["requested_device"], "cuda")
            self.assertTrue(proof["actual_compute_device"].startswith("cuda:"))
            self.assertIsNotNone(proof["cuda_device"])
            self.assertTrue(proof["all_compute_on_requested_device_verified"])
            self.assertTrue(proof["deterministic_algorithms_enabled"])
            self.assertFalse(proof["deterministic_warn_only"])
            self.assertFalse(proof["cudnn_benchmark"])
            self.assertTrue(proof["cudnn_deterministic"])
            self.assertFalse(proof["cuda_matmul_allow_tf32"])
            self.assertFalse(proof["cudnn_allow_tf32"])
            self.assertIn(proof["cublas_workspace_config"], (":4096:8", ":16:8"))

    @unittest.skipUnless(importlib.util.find_spec("torch"), "native Torch unavailable; run on PC")
    def test_native_masked_loss_does_not_backpropagate_disabled_or_missing_heads(self):
        torch = fit.importlib.import_module("torch")
        rows = deepcopy(self.rows)
        # Neither example now has slash-bass supervision.
        for row in rows:
            row["factor_values"], row["factor_active"] = fit.target_contract("C7")
        logits = {head.name: torch.zeros((len(rows), len(head.labels)), requires_grad=True)
                  for head in fit.OUTPUT_HEADS}
        fit._masked_loss(logits, rows, torch).backward()
        self.assertIsNone(logits["validity"].grad)
        self.assertIsNone(logits["kind"].grad)
        self.assertIsNone(logits["slash_bass_letter"].grad)
        self.assertIsNotNone(logits["root_letter"].grad)


class OwnerExperimentPreflightIntegrationTests(unittest.TestCase):
    def setUp(self):
        # Reuse real synthetic source-wire fixture; no real captures are opened.
        from test_review_capture_batch import WholeChordReviewTests
        from test_stage_capture_export import NOW
        import prepare_owner_experiment as preparation
        self.preparation = preparation
        self.fixture = WholeChordReviewTests()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.now = NOW + timedelta(hours=2)
        self.review_path = self.fixture.write_review(self.fixture.sidecar())
        self.fresh_export = self.fixture.root / "fresh-export.jsonl"
        rows = [staging.parse_json(line) for line in self.fixture.export.read_bytes().splitlines()]
        for row in rows:
            row["exported_at"] = self.now.isoformat()
        self.fresh_export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        self.fresh_batch = self.fixture.root / "fresh-batch"
        staging.stage(self.fresh_export, self.fresh_batch, staging.sha(self.fresh_export.read_bytes()), now=self.now)
        self.fresh_manifest_sha = staging.sha((self.fresh_batch / "manifest.json").read_bytes())
        self.prepared = self.fixture.root / "prepared"
        receipt = preparation.prepare(self.fixture.batch, self.fixture.export, self.fixture.manifest_sha,
            self.fixture.capture_sha, self.review_path, staging.sha(self.review_path.read_bytes()),
            self.fresh_batch, self.fresh_export, self.fresh_manifest_sha, self.prepared,
            expected_count=2, acknowledge_owner_confirmed_development_only=True,
            windows_acl_reviewed=True, now=self.now)
        self.preparation_export, self.preparation_batch = self.fresh_export, self.fresh_batch
        self.preparation_manifest_sha = self.fresh_manifest_sha
        # The fit must use an independently fetched snapshot AFTER preparation.
        self.now += timedelta(minutes=1)
        self.fresh_export = self.fixture.root / "fresh-use-export.jsonl"
        for row in rows:
            row["exported_at"] = self.now.isoformat()
        self.fresh_export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        self.fresh_batch = self.fixture.root / "fresh-use-batch"
        staging.stage(self.fresh_export, self.fresh_batch, staging.sha(self.fresh_export.read_bytes()), now=self.now)
        self.fresh_manifest_sha = staging.sha((self.fresh_batch / "manifest.json").read_bytes())
        self.args = SimpleNamespace(acknowledge_owner_confirmed_development_only=True,
            acknowledge_private_windows_acl=True, epochs=1, seed=17, device="cpu",
            expected_source_head="a" * 40, prepared_dir=self.prepared,
            expected_manifest_sha256=receipt["prepared_manifest_sha256"],
            original_batch_dir=self.fixture.batch, original_export=self.fixture.export,
            original_manifest_sha256=self.fixture.manifest_sha, capture_set_sha256=self.fixture.capture_sha,
            writer_review_path=self.review_path, writer_review_sha256=staging.sha(self.review_path.read_bytes()),
            fresh_batch_dir=self.fresh_batch, fresh_export=self.fresh_export,
            fresh_manifest_sha256=self.fresh_manifest_sha, expected_count=2,
            output_dir=self.fixture.root / "fit-output")

    def test_complete_source_preflight_publishes_only_separate_research_artifacts(self):
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(fit, "fit_from_cached", return_value=(b"synthetic-fit-test-not-model", [1.0], {
                 "test": True, "execution_variant": fit.EXECUTION_VARIANT,
                 "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
                 "initial_state_tensor_sha256": "1" * 64,
                 "final_state_tensor_sha256": "2" * 64})) as actual_fit:
            receipt = fit.train(self.args, now=self.now)
        actual_fit.assert_called_once()
        self.assertTrue(receipt["fit_completed"])
        self.assertFalse(receipt["strict_corpus_eligible"])
        self.assertFalse(receipt["independent_ground_truth"])
        self.assertFalse(receipt["evaluation_performed"])
        self.assertFalse(receipt["shipping_eligible"])
        self.assertEqual(receipt["eligibility"], staging.ELIGIBILITY)
        self.assertEqual(set(path.name for path in self.args.output_dir.iterdir()),
                         {"run-protocol.json", "research-weights.pt", "fit-receipt.json", ".gitignore"})
        protocol = staging.parse_json((self.args.output_dir / "run-protocol.json").read_bytes())
        self.assertEqual(protocol["disabled_heads"], ["validity", "kind"])
        self.assertEqual(protocol["authorization_snapshot_at"], self.now.isoformat())
        self.assertEqual(protocol["initialization"], "fresh-random-no-checkpoint-load")
        self.assertEqual(protocol["execution_variant"], fit.EXECUTION_VARIANT)
        self.assertEqual(receipt["execution_variant"], fit.EXECUTION_VARIANT)
        self.assertEqual(receipt["state_tensor_hash_contract"], fit.STATE_TENSOR_HASH_CONTRACT)
        self.assertEqual(receipt["final_state_tensor_sha256"], "2" * 64)
        self.assertEqual(receipt["run_protocol_sha256"],
                         staging.sha((self.args.output_dir / "run-protocol.json").read_bytes()))

    def test_stale_consent_and_tampered_features_are_refused_before_fit(self):
        for stale in (True, False):
            with self.subTest(stale=stale):
                if not stale:
                    feature = next(self.prepared.glob("*.f32le"))
                    feature.write_bytes(feature.read_bytes()[:-1] + b"x")
                with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
                     mock.patch.object(fit, "fit_from_cached") as actual_fit:
                    with self.assertRaises((self.preparation.ExperimentError, fit.review.ReviewError)):
                        fit.train(self.args, now=self.now + timedelta(minutes=16) if stale else self.now)
                    actual_fit.assert_not_called()
                self.assertFalse(self.args.output_dir.exists())

    def test_preparation_snapshot_reuse_is_refused_before_fit(self):
        self.args.fresh_export = self.preparation_export
        self.args.fresh_batch_dir = self.preparation_batch
        self.args.fresh_manifest_sha256 = self.preparation_manifest_sha
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(fit, "fit_from_cached") as actual_fit:
            with self.assertRaisesRegex(fit.FitError, "fit_requires_new_post_preparation_authorization_snapshot"):
                fit.train(self.args, now=self.now)
            actual_fit.assert_not_called()
        self.assertFalse(self.args.output_dir.exists())

    def test_tilde_source_alias_cannot_hide_nested_output(self):
        self.args.original_batch_dir = "~/original-batch"
        self.args.output_dir = self.fixture.batch / "nested-fit"
        original_expanduser = Path.expanduser
        actual_batch = self.fixture.batch
        def expand(path):
            return actual_batch if path.as_posix() == "~/original-batch" else original_expanduser(path)
        with mock.patch.object(Path, "expanduser", autospec=True, side_effect=expand), \
             mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(fit, "fit_from_cached") as actual_fit:
            with self.assertRaisesRegex(fit.FitError, "fit_output_overlaps_source"):
                fit.train(self.args, now=self.now)
            actual_fit.assert_not_called()
        self.assertFalse(self.args.output_dir.exists())

    def test_source_change_during_fit_prevents_output_publication(self):
        with mock.patch.object(fit, "source_identity", side_effect=["a" * 40, "b" * 40]), \
             mock.patch.object(fit, "fit_from_cached", return_value=(b"synthetic-fit-not-model", [1.0], {})):
            with self.assertRaisesRegex(fit.FitError, "fit_source_changed_during_run"):
                fit.train(self.args, now=self.now)
        self.assertFalse(self.args.output_dir.exists())

    def test_existing_output_and_missing_scope_acknowledgement_are_refused(self):
        self.args.output_dir.mkdir()
        with mock.patch.object(fit, "source_identity", return_value="a" * 40), \
             mock.patch.object(fit, "fit_from_cached") as actual_fit:
            with self.assertRaisesRegex(fit.FitError, "output_exists"):
                fit.train(self.args, now=self.now)
            actual_fit.assert_not_called()
        self.args.acknowledge_owner_confirmed_development_only = False
        with self.assertRaisesRegex(fit.FitError, "development_acknowledgement_required"):
            fit.train(self.args, now=self.now)


if __name__ == "__main__":
    unittest.main()
