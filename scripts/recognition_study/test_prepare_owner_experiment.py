"""Synthetic owner-development preparation tests; no production data or Torch."""
from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
from datetime import timedelta
import io
import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest import mock

import fetch_capture_export as fetch
import prepare_owner_experiment as experiment
import review_capture_batch as review
import stage_capture_export as staging
from test_stage_capture_export import NOW, sample_row


class OwnerExperimentPreparationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=Path(tempfile.gettempdir()).resolve())
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.now = NOW + timedelta(minutes=10)
        self.old_rows = [sample_row(i) for i in range(2)]
        self.old_export, self.old_batch, self.old_manifest_sha = self.stage("original", self.old_rows)
        self.capture_sha = fetch.capture_set_sha256(self.old_batch / "records.jsonl")
        self.old_records, _, _ = review.verify_batch(self.old_batch, self.old_export, self.old_manifest_sha, self.capture_sha)
        self.job = review.job_bindings(self.old_records, self.old_manifest_sha, self.capture_sha)
        stamp = (NOW + timedelta(minutes=2)).isoformat()
        self.writer = dict(schema_version=review.REVIEW_VERSION, review_job_sha256=staging.sha(staging.json_bytes(self.job)),
            role="writer", actor=dict(id_hash=self.old_records[0]["writer_id_hash"], is_human=True,
                music_literate=True, blind=False, is_capture_writer=True, source="local-person-entry", recorded_at=stamp),
            participant=dict(handedness="right", pencil_experience="experienced", source="participant-self-report", recorded_at=stamp),
            cards=[dict(**b, outcome="canonical-notation", canonical_label="C7", own_handwriting=True,
                        prompt_matches=True, recorded_at=stamp) for b in self.job["cards"]])
        self.writer_path = self.root / "actual-writer-review.json"
        self.write_writer()
        self.fresh_rows = deepcopy(self.old_rows)
        for row in self.fresh_rows:
            row["exported_at"] = (NOW + timedelta(minutes=5)).isoformat()
            row["consent_event_watermark"] = 5
        self.fresh_export, self.fresh_batch, self.fresh_manifest_sha = self.stage("fresh", self.fresh_rows)

    def stage(self, name, rows):
        export = self.root / (name + ".jsonl")
        export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in rows))
        batch = self.root / (name + "-batch")
        staging.stage(export, batch, staging.sha(export.read_bytes()), now=staging.time_value(rows[0]["exported_at"]))
        return export, batch, staging.sha((batch / "manifest.json").read_bytes())

    def write_writer(self):
        self.writer_path.write_bytes(staging.json_bytes(self.writer) + b"\n")
        self.writer_sha = staging.sha(self.writer_path.read_bytes())

    def args(self):
        return (self.old_batch, self.old_export, self.old_manifest_sha, self.capture_sha,
                self.writer_path, self.writer_sha, self.fresh_batch, self.fresh_export, self.fresh_manifest_sha)

    def prepare(self, output=None, **kwargs):
        kwargs.setdefault("expected_count", 2)
        kwargs.setdefault("acknowledge_owner_confirmed_development_only", True)
        kwargs.setdefault("windows_acl_reviewed", True)
        kwargs.setdefault("now", self.now)
        return experiment.prepare(*self.args(), output or self.root / "prepared", **kwargs)

    def restage_fresh(self):
        self.fresh_export, self.fresh_batch, self.fresh_manifest_sha = self.stage("fresh-again", self.fresh_rows)

    def prepared_mutation(self, mutate):
        receipt = self.prepare()
        root = self.root / "prepared"
        manifest = json.loads((root / experiment.MANIFEST_NAME).read_text())
        mutate(root, manifest)
        for name, binding in manifest["files"].items():
            value = (root / name).read_bytes()
            binding.update(sha256=staging.sha(value), byte_count=len(value))
        manifest["records_sha256"] = staging.sha((root / "experiment-records.jsonl").read_bytes())
        raw = staging.json_bytes(manifest) + b"\n"
        (root / experiment.MANIFEST_NAME).write_bytes(raw)
        receipt["prepared_manifest_sha256"] = staging.sha(raw)
        (root / "preparation-receipt.json").write_bytes(staging.json_bytes(receipt) + b"\n")
        return root, receipt["prepared_manifest_sha256"]

    def test_prepare_and_integrity_readback_leave_strict_gates_unchanged(self):
        old_bytes = (self.old_batch / "manifest.json").read_bytes()
        review_bytes = self.writer_path.read_bytes()
        receipt = self.prepare()
        self.assertTrue(receipt["owner_confirmed_development_prepared"])
        self.assertFalse(receipt["strict_corpus_eligible"])
        self.assertFalse(receipt["training_job_performed"])
        manifest, records, cached = experiment.validate_prepared(self.root / "prepared", receipt["prepared_manifest_sha256"], now=self.now)
        self.assertEqual(len(records), 2)
        self.assertEqual(len(cached), 4)
        self.assertEqual(manifest["limits"], experiment.LIMITS)
        self.assertEqual((self.old_batch / "manifest.json").read_bytes(), old_bytes)
        self.assertEqual(self.writer_path.read_bytes(), review_bytes)
        for row in records:
            self.assertEqual(row["split"], "development")
            self.assertEqual(row["limits"]["eligibility"], staging.ELIGIBILITY)
            self.assertFalse(row["limits"]["independent_ground_truth"])
            self.assertEqual(row["limits"]["human_reader_count"], 0)
            self.assertFalse(row["factor_active"]["validity"])
            self.assertFalse(row["factor_active"]["kind"])
            self.assertIsNone(row["observed_provenance"]["device_performance_class"])

    def test_explicit_development_acknowledgement_and_expected_count_required(self):
        with self.assertRaisesRegex(experiment.ExperimentError, "scope_acknowledgement_required"):
            self.prepare(acknowledge_owner_confirmed_development_only=False)
        with self.assertRaisesRegex(experiment.ExperimentError, "count_or_writer_mismatch"):
            self.prepare(expected_count=10)

    def test_actual_review_hash_cannot_be_substituted(self):
        self.writer_path.write_bytes(self.writer_path.read_bytes() + b" ")
        with self.assertRaisesRegex(experiment.ExperimentError, "writer_review_hash_mismatch"):
            self.prepare()

    def test_all_cards_need_actual_canonical_owner_and_match_confirmation(self):
        for outcome, own, match in (("not-collected", None, None), ("human-ambiguous", True, True),
                                    ("technical-failure", True, True), ("no-read", True, True),
                                    ("canonical-notation", False, True), ("canonical-notation", True, False)):
            with self.subTest(outcome=outcome, own=own, match=match):
                card = self.writer["cards"][0]
                card.update(outcome=outcome, own_handwriting=own, prompt_matches=match,
                            canonical_label="C7" if outcome == "canonical-notation" else None,
                            recorded_at=None if outcome == "not-collected" else (NOW + timedelta(minutes=2)).isoformat())
                self.write_writer()
                with self.assertRaisesRegex(experiment.ExperimentError, "complete_owner_confirmations_required"):
                    self.prepare()

    def test_owner_label_different_from_original_signed_prompt_is_not_autocorrected(self):
        self.writer["cards"][0]["canonical_label"] = "D7"
        self.write_writer()
        with self.assertRaisesRegex(experiment.ExperimentError, "owner_label_must_match_signed_prompt"):
            self.prepare()

    def test_missing_participant_facts_are_not_invented(self):
        self.writer["participant"]["handedness"] = None
        self.write_writer()
        with self.assertRaisesRegex(experiment.ExperimentError, "participant_facts_missing"):
            self.prepare()

    def test_reader_sidecar_cannot_be_used_as_writer_review(self):
        self.writer.update(role="reader", participant=None)
        self.writer["actor"].update(id_hash="1" * 64, blind=True, is_capture_writer=False)
        for card in self.writer["cards"]:
            card.update(own_handwriting=None, prompt_matches=None)
        self.write_writer()
        with self.assertRaisesRegex(experiment.ExperimentError, "actual_writer_review_required"):
            self.prepare()

    def test_stale_and_future_fresh_snapshots_refused(self):
        with self.assertRaisesRegex(experiment.ExperimentError, "fresh_authorization_snapshot_stale_or_future"):
            self.prepare(now=NOW + timedelta(minutes=21))
        with self.assertRaisesRegex(review.ReviewError, "future_review_timestamp|invalid_card_timestamp_order"):
            self.prepare(now=NOW - timedelta(hours=1))

    def test_fresh_capture_set_change_refused(self):
        self.fresh_rows = self.fresh_rows[:1]
        self.restage_fresh()
        with self.assertRaisesRegex(review.ReviewError, "capture_set_hash_mismatch"):
            self.prepare()

    def test_fresh_writer_change_refused_even_when_capture_hash_set_matches(self):
        for row in self.fresh_rows:
            row["protected_writer_id"] = "00000000-0000-4000-8000-000000000999"
        self.restage_fresh()
        with self.assertRaisesRegex(experiment.ExperimentError, "fresh_identity_or_authority_binding_changed"):
            self.prepare()

    def test_fresh_watermark_rollback_refused(self):
        for row in self.fresh_rows:
            row["consent_event_watermark"] = 3
            row["consent"]["latest_event_epoch"] = 3
        # A correct staging validator already refuses an event behind its consent epoch.
        with self.assertRaises(staging.StagingError):
            self.restage_fresh()

    def test_retention_is_rechecked_at_now_not_just_historical_snapshot(self):
        for row in self.fresh_rows:
            row["capture"]["retention_deadline"] = (NOW + timedelta(minutes=7)).isoformat()
        self.restage_fresh()
        with self.assertRaisesRegex(experiment.ExperimentError, "fresh_current_authorization_invalid"):
            self.prepare()

    def test_withdrawn_fresh_source_fails_before_output(self):
        self.fresh_rows[0]["consent"]["status"] = "withdrawn"
        self.fresh_export.write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in self.fresh_rows))
        with self.assertRaisesRegex(review.ReviewError, "source_export_hash_mismatch"):
            self.prepare()
        self.assertFalse((self.root / "prepared").exists())

    def test_snapshot_row_hash_changes_do_not_rebind_original_writer_review(self):
        fresh_records, _, _ = review.verify_batch(self.fresh_batch, self.fresh_export, self.fresh_manifest_sha, self.capture_sha)
        self.assertNotEqual(fresh_records[0]["source_row_sha256"], self.old_records[0]["source_row_sha256"])
        receipt = self.prepare()
        _, records, _ = experiment.validate_prepared(self.root / "prepared", receipt["prepared_manifest_sha256"], now=self.now)
        self.assertEqual(records[0]["source_bindings"]["source_row_sha256"], self.old_records[0]["source_row_sha256"])

    def test_feature_bytes_deterministic_and_standard_shape(self):
        first = self.prepare(self.root / "first")
        second = self.prepare(self.root / "second")
        _, a, cached_a = experiment.validate_prepared(self.root / "first", first["prepared_manifest_sha256"], now=self.now)
        _, b, cached_b = experiment.validate_prepared(self.root / "second", second["prepared_manifest_sha256"], now=self.now)
        self.assertEqual(a, b)
        self.assertEqual(cached_a, cached_b)
        self.assertEqual(len(cached_a[a[0]["trajectory"]["relative_path"]]), 10240)
        self.assertEqual(len(cached_a[a[0]["raster"]["relative_path"]]), 24576)

    def test_full_chord_targets_keep_slash_and_alterations_and_disable_acceptance(self):
        for label in ("C7/E", "F#7(b9)"):
            values, active = experiment.factor_targets(label)
            self.assertFalse(active["validity"])
            self.assertFalse(active["kind"])
            self.assertTrue(active["root_letter"])
            self.assertEqual(len(values["alteration_logits"]), 7)
        _, active = experiment.factor_targets("C7/E")
        self.assertTrue(active["slash_bass_letter"])
        values, _ = experiment.factor_targets("F#7(b9)")
        self.assertIn(1, values["alteration_logits"])

    def test_existing_and_immutable_source_outputs_are_not_overwritten(self):
        self.prepare()
        with self.assertRaisesRegex(review.ReviewError, "output_exists"):
            self.prepare()
        with self.assertRaisesRegex(experiment.ExperimentError, "output_overlaps_private_source"):
            self.prepare(self.old_batch / "child")
        with self.assertRaisesRegex(experiment.ExperimentError, "output_overlaps_private_source"):
            self.prepare(self.root / "outside" / ".." / self.old_batch.name / "child")

    def test_tilde_source_alias_does_not_bypass_overlap_guard(self):
        original_expanduser = Path.expanduser
        def expand(path):
            return self.old_batch if path.as_posix() == "~/original-batch" else original_expanduser(path)
        with mock.patch.object(Path, "expanduser", expand):
            with self.assertRaisesRegex(experiment.ExperimentError, "output_overlaps_private_source"):
                experiment._no_overlap(self.old_batch / "child", [Path("~/original-batch")])

    def test_output_cloud_repository_symlink_and_windows_acl_guards(self):
        cloud = self.root / "OneDrive"
        cloud.mkdir()
        repo = self.root / "repo"
        repo.mkdir()
        (repo / ".git").write_text("gitdir: protected")
        for path, error in ((cloud / "out", "cloud_output_forbidden"), (repo / "out", "repository_output_forbidden")):
            with self.assertRaisesRegex(review.ReviewError, error):
                self.prepare(path)
        original = fetch.validate_destination
        def windows_guard(path, workdir, reviewed=False):
            return original(path, workdir, reviewed, platform_name="nt")
        with mock.patch.object(fetch, "validate_destination", side_effect=windows_guard):
            with self.assertRaisesRegex(review.ReviewError, "windows_private_acl_review_required"):
                self.prepare(windows_acl_reviewed=False)

    def test_manifest_and_feature_tampering_fail_readback(self):
        receipt = self.prepare()
        root = self.root / "prepared"
        path = next(root.glob("*.f32le"))
        path.write_bytes(b"x" * 10240)
        with self.assertRaisesRegex(experiment.ExperimentError, "experimental_file_hash_mismatch"):
            experiment.validate_prepared(root, receipt["prepared_manifest_sha256"], now=self.now)

    def test_rehashed_forged_eligibility_still_fails(self):
        def change(root, manifest):
            manifest["limits"]["strict_corpus_eligible"] = True
        root, digest = self.prepared_mutation(change)
        with self.assertRaisesRegex(experiment.ExperimentError, "experimental_limits_changed"):
            experiment.validate_prepared(root, digest, now=self.now)

    def test_every_preparation_receipt_field_is_recomputed_and_bound(self):
        receipt = self.prepare()
        root = self.root / "prepared"
        path = root / "preparation-receipt.json"
        mutations = {"schema_version":"other-v1", "writer_count":2, "record_count":9,
                     "capture_set_sha256":"0"*64, "writer_review_sha256":"0"*64,
                     "fresh_authorization_snapshot_at":NOW.isoformat(),
                     "authorization_is_point_in_time":False,
                     "reconcile_consent_before_each_use":False,
                     "owner_confirmed_development_prepared":False,
                     "human_reader_count":2, "independent_ground_truth":True,
                     "strict_corpus_eligible":True, "training_job_performed":True,
                     "prepared_manifest_sha256":"0"*64, "extra_field":False}
        for key, value in mutations.items():
            with self.subTest(field=key):
                changed = deepcopy(receipt)
                changed[key] = value
                path.write_bytes(staging.json_bytes(changed)+b"\n")
                with self.assertRaisesRegex(experiment.ExperimentError, "experimental_receipt_scope_changed"):
                    experiment.validate_prepared(root, receipt["prepared_manifest_sha256"], now=self.now)

    def test_fresh_export_cannot_change_between_integrity_and_now_validation(self):
        original = review.verify_batch
        def swap_after_validation(*args):
            result = original(*args)
            if Path(args[0]) == self.fresh_batch:
                self.fresh_export.write_bytes(self.fresh_export.read_bytes()+b" ")
            return result
        with mock.patch.object(review, "verify_batch", side_effect=swap_after_validation):
            with self.assertRaisesRegex(experiment.ExperimentError, "fresh_export_changed_during_verification"):
                self.prepare()

    def test_rehashed_nonfinite_features_fail_semantic_validation(self):
        def change(root, manifest):
            path = next(root.glob("*.f32le"))
            data = bytearray(path.read_bytes())
            data[:4] = struct.pack("<f", float("nan"))
            path.write_bytes(data)
            records = [json.loads(line) for line in (root / "experiment-records.jsonl").read_text().splitlines()]
            for record in records:
                if record["trajectory"]["relative_path"] == path.name:
                    record["trajectory"]["sha256"] = staging.sha(data)
            (root / "experiment-records.jsonl").write_bytes(b"".join(staging.json_bytes(row) + b"\n" for row in records))
        root, digest = self.prepared_mutation(change)
        with self.assertRaisesRegex(experiment.ExperimentError, "nonfinite_experimental_features"):
            experiment.validate_prepared(root, digest, now=self.now)

    def test_prepared_integrity_does_not_become_a_continuing_consent_lease(self):
        receipt = self.prepare()
        manifest, _, _ = experiment.validate_prepared(self.root / "prepared", receipt["prepared_manifest_sha256"], now=self.now + timedelta(days=1))
        self.assertTrue(manifest["limits"]["reconcile_consent_before_each_use"])
        with self.assertRaisesRegex(experiment.ExperimentError, "fresh_authorization_snapshot_stale_or_future"):
            experiment.verify_inputs(*self.args(), expected_count=2,
                acknowledge_owner_confirmed_development_only=True, now=self.now + timedelta(days=1))

    def test_cli_errors_do_not_print_labels_or_writer_ids(self):
        self.writer["cards"][0]["canonical_label"] = "PRIVATE_CHORD_CONTENT"
        self.write_writer()
        args = ["prepare", "--original-batch-dir", str(self.old_batch), "--original-export", str(self.old_export),
                "--original-manifest-sha256", self.old_manifest_sha, "--capture-set-sha256", self.capture_sha,
                "--writer-review-path", str(self.writer_path), "--writer-review-sha256", self.writer_sha,
                "--fresh-batch-dir", str(self.fresh_batch), "--fresh-export", str(self.fresh_export),
                "--fresh-manifest-sha256", self.fresh_manifest_sha, "--output-dir", str(self.root / "out"),
                "--expected-count", "2", "--acknowledge-owner-confirmed-development-only"]
        output, errors = io.StringIO(), io.StringIO()
        with redirect_stdout(output), redirect_stderr(errors):
            result = experiment.main(args)
        self.assertEqual(result, 2)
        self.assertNotIn("PRIVATE_CHORD_CONTENT", errors.getvalue())
        self.assertNotIn(self.old_records[0]["writer_id_hash"], errors.getvalue())


if __name__ == "__main__":
    unittest.main()
