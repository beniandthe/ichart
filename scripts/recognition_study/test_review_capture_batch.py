"""Synthetic whole-chord review protocol tests; never opens real handwriting."""
from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
from datetime import timedelta
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import fetch_capture_export as fetch
import review_capture_batch as review
import stage_capture_export as staging
from test_stage_capture_export import NOW, sample_row


class WholeChordReviewTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=Path(tempfile.gettempdir()).resolve())
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.export = self.root / "capture-export.jsonl"
        self.export.write_bytes(b"".join(staging.json_bytes(sample_row(i)) + b"\n" for i in range(2)))
        self.batch = self.root / "batch"
        self.manifest = staging.stage(self.export, self.batch, staging.sha(self.export.read_bytes()), now=NOW)
        self.manifest_sha = staging.sha((self.batch / "manifest.json").read_bytes())
        self.capture_sha = fetch.capture_set_sha256(self.batch / "records.jsonl")
        self.args = (self.batch, self.export, self.manifest_sha, self.capture_sha)
        self.records, _, _ = review.verify_batch(*self.args)
        self.job = review.job_bindings(self.records, self.manifest_sha, self.capture_sha)
        self.now = NOW + timedelta(minutes=30)

    def sidecar(self, role="writer", identity=None, outcome="canonical-notation", label="C7"):
        identity = identity or (self.records[0]["writer_id_hash"] if role == "writer" else "1" * 64)
        stamp = (NOW + timedelta(minutes=1)).isoformat()
        participant = dict(handedness="right", pencil_experience="experienced",
                           source="participant-self-report", recorded_at=stamp) if role == "writer" else None
        return dict(schema_version=review.REVIEW_VERSION, review_job_sha256=staging.sha(staging.json_bytes(self.job)),
                    role=role, actor=dict(id_hash=identity, is_human=True, music_literate=True,
                        blind=role != "writer", is_capture_writer=role == "writer",
                        source="local-person-entry", recorded_at=stamp), participant=participant,
                    cards=[dict(**binding, outcome=outcome,
                                canonical_label=label if outcome == "canonical-notation" else None,
                                own_handwriting=True if role == "writer" else None,
                                prompt_matches=True if role == "writer" else None, recorded_at=stamp)
                           for binding in self.job["cards"]])

    def write_review(self, value, name=None):
        path = self.root / (name or (value["role"] + "-" + value["actor"]["id_hash"][:6] + ".json"))
        path.write_bytes(staging.json_bytes(value) + b"\n")
        return path

    def validate(self, value):
        return review.validate_sidecar(staging.json_bytes(value), self.job, self.records, self.now)

    def merge(self, values, output=None):
        paths = [self.write_review(value, "input-" + str(i) + ".json") for i, value in enumerate(values)]
        return review.merge_reviews(*self.args, paths, output, now=self.now, windows_acl_reviewed=True)

    def rewrite_manifest(self, mutate=None):
        if mutate:
            mutate(self.manifest)
        path = self.batch / "manifest.json"
        path.write_bytes(staging.json_bytes(self.manifest) + b"\n")
        self.manifest_sha = staging.sha(path.read_bytes())
        self.args = (self.batch, self.export, self.manifest_sha, self.capture_sha)

    def test_historical_source_can_be_verified_without_claiming_current_consent(self):
        receipt = review.prepare(*self.args, self.root / "forms", windows_acl_reviewed=True)
        self.assertTrue(receipt["authorization_is_historical_snapshot"])
        self.assertEqual(receipt["record_count"], 2)
        self.assertEqual(receipt["eligibility"], staging.ELIGIBILITY)

    def test_blind_pages_omit_prompt_values_and_private_writer_facts(self):
        review.prepare(*self.args, self.root / "forms", windows_acl_reviewed=True)
        writer = (self.root / "forms/writer.html").read_text()
        reader = (self.root / "forms/reader-a.html").read_text()
        adjudicator = (self.root / "forms/adjudicator.html").read_text()
        for blind in (reader, adjudicator):
            self.assertNotIn('"display_text":"C7"', blind)
            self.assertNotIn('"C7"', blind)
            self.assertNotIn(self.records[0]["writer_id_hash"], blind)
            self.assertNotIn('id="handedness"', blind)
            self.assertNotIn('id="experience"', blind)
            self.assertIn("connect-src 'none'", blind)
            self.assertIn("default-src 'none'", blind)
        self.assertIn('"display_text":"C7"', writer)
        self.assertIn('type="hidden" id="actor"', writer)
        self.assertIn('id="actor" readonly', writer)
        self.assertIn('This form is bound to the writer of these captures.', writer)
        self.assertIn('value="">Not supplied', writer)
        self.assertIn('id="private-storage"', writer)
        self.assertIn("Downloads, Documents, Desktop or cloud folder is not assumed private", writer)

    def test_visible_notation_key_matches_the_strict_corpus_parser(self):
        _, packets, _ = review.verify_batch(*self.args)
        for role in ("writer", "reader"):
            page = review._page(role, self.job, self.records, packets).decode()
            for label, _ in review.NOTATION_KEY:
                review.require_canonical_chord_label(label)
                self.assertIn("<code>" + label + "</code>", page)
        for rejected in ("Cm7", "Cmaj7"):
            with self.assertRaises(review.CanonicalChordLabelError):
                review.require_canonical_chord_label(rejected)

    def test_prompt_script_injection_is_data_and_never_enters_reader_payload(self):
        records = deepcopy(self.records)
        records[0]["prompted_intent"]["displayText"] = '</script><img src=x onerror=alert(1)>'
        _, packets, _ = review.verify_batch(*self.args)
        writer = review._page("writer", self.job, records, packets).decode()
        reader = review._page("reader", self.job, records, packets).decode()
        self.assertNotIn('<img src=x', writer)
        self.assertIn('\\u003c/script\\u003e', writer)
        self.assertNotIn('onerror=alert', reader)

    def test_manifest_anchor_required(self):
        with self.assertRaisesRegex(review.ReviewError, "staging_manifest_hash_mismatch"):
            review.verify_batch(self.batch, self.export, "0" * 64, self.capture_sha)

    def test_source_export_anchor_and_immutable_file_hashes_required(self):
        self.export.write_bytes(self.export.read_bytes() + b" ")
        with self.assertRaisesRegex(review.ReviewError, "source_export_hash_mismatch"):
            review.verify_batch(*self.args)

    def test_packet_tamper_is_rejected(self):
        packet = self.batch / self.records[0]["canonical_packet_file"]
        packet.write_bytes(packet.read_bytes() + b" ")
        with self.assertRaisesRegex(review.ReviewError, "staging_file_hash_mismatch|private_file_missing_or_oversized"):
            review.verify_batch(*self.args)

    def test_rehashed_modified_record_cannot_override_original_export(self):
        path = self.batch / "records.jsonl"
        rows = [staging.parse_json(line) for line in path.read_bytes().splitlines()]
        rows[0]["source_row_sha256"] = "0" * 64
        value = b"".join(staging.json_bytes(row) + b"\n" for row in rows)
        path.write_bytes(value)
        self.manifest["files"]["records.jsonl"] = dict(sha256=staging.sha(value), byte_count=len(value))
        self.rewrite_manifest()
        with self.assertRaisesRegex(review.ReviewError, "staging_source_or_template_mismatch"):
            review.verify_batch(*self.args)

    def test_extra_source_file_and_traversal_refused(self):
        (self.batch / "extra.json").write_text("{}")
        with self.assertRaisesRegex(review.ReviewError, "staging_extra_or_missing_files"):
            review.verify_batch(*self.args)
        (self.batch / "extra.json").unlink()
        self.manifest["files"]["../outside.json"] = dict(sha256="0" * 64, byte_count=0)
        self.rewrite_manifest()
        with self.assertRaisesRegex(review.ReviewError, "unsafe_staging_path"):
            review.verify_batch(*self.args)

    def test_capture_set_mismatch_refused(self):
        with self.assertRaisesRegex(review.ReviewError, "capture_set_hash_mismatch"):
            review.verify_batch(self.batch, self.export, self.manifest_sha, "0" * 64)

    @unittest.skipUnless(hasattr(Path, "symlink_to"), "symlink support unavailable")
    def test_symlink_input_and_output_refused(self):
        link = self.root / "linked-batch"
        try:
            link.symlink_to(self.batch, target_is_directory=True)
        except OSError:
            self.skipTest("OS account cannot create symlinks")
        with self.assertRaisesRegex(review.ReviewError, "symlink_input_forbidden"):
            review.verify_batch(link, self.export, self.manifest_sha, self.capture_sha)
        parent = self.root / "linked-parent"
        parent.symlink_to(self.root, target_is_directory=True)
        with self.assertRaisesRegex(review.ReviewError, "symlink_path"):
            review.prepare(*self.args, parent / "forms", windows_acl_reviewed=True)

    def test_repository_cloud_and_overwrite_guards(self):
        repo = self.root / "repo"
        repo.mkdir()
        (repo / ".git").write_text("gitdir: private")
        cloud = self.root / "OneDrive"
        cloud.mkdir()
        for target, code in ((repo / "forms", "repository_output_forbidden"),
                             (cloud / "forms", "cloud_output_forbidden")):
            with self.assertRaisesRegex(review.ReviewError, code):
                review.prepare(*self.args, target, windows_acl_reviewed=True)
        out = self.root / "forms"
        review.prepare(*self.args, out, windows_acl_reviewed=True)
        before = (out / "writer.html").read_bytes()
        with self.assertRaisesRegex(review.ReviewError, "output_exists"):
            review.prepare(*self.args, out, windows_acl_reviewed=True)
        self.assertEqual((out / "writer.html").read_bytes(), before)

    def test_review_outputs_cannot_change_immutable_batch_tree(self):
        with self.assertRaisesRegex(review.ReviewError, "output_overlaps_immutable_batch"):
            review.prepare(*self.args, self.batch / "forms", windows_acl_reviewed=True)
        with self.assertRaisesRegex(review.ReviewError, "output_overlaps_immutable_batch"):
            self.merge([], self.batch / "merge")

    def test_windows_acl_attestation_required_through_actual_destination_guard(self):
        original = fetch.validate_destination
        def windows_guard(output, workdir, windows_acl_reviewed=False):
            return original(output, workdir, windows_acl_reviewed, platform_name="nt")
        with mock.patch.object(fetch, "validate_destination", side_effect=windows_guard):
            with self.assertRaisesRegex(review.ReviewError, "windows_private_acl_review_required"):
                review.prepare(*self.args, self.root / "blocked")
            review.prepare(*self.args, self.root / "allowed", windows_acl_reviewed=True)

    def test_empty_review_set_preserves_pending_evidence(self):
        receipt = self.merge([])
        self.assertEqual(receipt["pending_review_count"], 2)
        self.assertEqual(receipt["declared_complete_review_count"], 0)
        self.assertEqual(receipt["declared_writer_reviewed_count"], 0)
        self.assertEqual(receipt["declared_writer_prompt_confirmed_count"], 0)
        self.assertFalse(receipt["participant_facts_complete"])
        self.assertFalse(receipt["training_ready"])

    def test_writer_only_roundtrip_keeps_unresolved_and_original_immutable(self):
        before = (self.batch / "manifest.json").read_bytes()
        receipt = self.merge([self.sidecar()], self.root / "merged")
        rows = [json.loads(line) for line in (self.root / "merged/merged-evidence.jsonl").read_text().splitlines()]
        self.assertEqual(receipt["declared_complete_review_count"], 0)
        self.assertEqual(receipt["declared_writer_reviewed_count"], 2)
        self.assertEqual(receipt["declared_writer_prompt_confirmed_count"], 2)
        self.assertTrue(receipt["participant_facts_complete"])
        for row in rows:
            self.assertEqual(row["declared_resolution"], "pending")
            self.assertIsNone(row["declared_visible_result"])
            self.assertIn("two_reader_transcriptions_missing", row["review_blockers"])
            self.assertFalse(row["ground_truth_frozen"])
            self.assertEqual(row["eligibility"], staging.ELIGIBILITY)
        self.assertEqual((self.batch / "manifest.json").read_bytes(), before)

    def test_unreviewed_writer_cards_remain_valid_with_null_evidence(self):
        value = self.sidecar()
        card = value["cards"][0]
        card.update(outcome="not-collected", canonical_label=None, own_handwriting=None,
                    prompt_matches=None, recorded_at=None)
        self.validate(value)
        receipt = self.merge([value])
        self.assertEqual(receipt["pending_review_count"], 2)
        self.assertEqual(receipt["declared_writer_reviewed_count"], 1)
        self.assertEqual(receipt["declared_writer_prompt_confirmed_count"], 1)
        card["own_handwriting"] = False
        with self.assertRaisesRegex(review.ReviewError, "uncollected_card_claims_evidence"):
            self.validate(value)

    def test_writer_missing_participant_facts_are_pending_not_guessed(self):
        value = self.sidecar()
        value["participant"]["handedness"] = None
        receipt = self.merge([value])
        self.assertEqual(receipt["pending_review_count"], 2)

    def test_complete_declared_reviews_still_never_enable_training(self):
        values = [self.sidecar(), self.sidecar("reader", "1" * 64), self.sidecar("reader", "2" * 64)]
        receipt = self.merge(values, self.root / "merged")
        self.assertEqual(receipt["declared_complete_review_count"], 2)
        self.assertFalse(receipt["reviewer_attestations_independently_verified"])
        self.assertFalse(receipt["training_ready"])
        self.assertEqual(receipt["external_blockers"], review.EXTERNAL_GATES)
        self.assertEqual(receipt["eligibility"], staging.ELIGIBILITY)

    def test_missing_duplicate_and_extra_cards_fail(self):
        for mutate, code in ((lambda v: v["cards"].pop(), "missing_or_extra_review_cards"),
                             (lambda v: v["cards"].append(deepcopy(v["cards"][0])), "missing_or_extra_review_cards"),
                             (lambda v: v["cards"].__setitem__(1, deepcopy(v["cards"][0])), "duplicate_or_unknown_review_card")):
            value = self.sidecar()
            mutate(value)
            with self.assertRaisesRegex(review.ReviewError, code):
                self.validate(value)

    def test_wrong_batch_and_packet_or_source_row_binding_fail(self):
        for mutate, code in ((lambda v: v.update(review_job_sha256="0" * 64), "review_job_binding_mismatch"),
                             (lambda v: v["cards"][0].update(packet_sha256="0" * 64), "review_source_binding_mismatch"),
                             (lambda v: v["cards"][0].update(source_row_sha256="0" * 64), "review_source_binding_mismatch")):
            value = self.sidecar()
            mutate(value)
            with self.assertRaisesRegex(review.ReviewError, code):
                self.validate(value)

    def test_noncanonical_label_and_nonlabel_outcome_with_label_fail(self):
        for label in ("Cmaj7", "</script>", "", "A" * 65):
            value = self.sidecar(label=label)
            with self.assertRaisesRegex(review.ReviewError, "invalid_canonical_chord_label"):
                self.validate(value)
        value = self.sidecar(outcome="human-ambiguous")
        value["cards"][0]["canonical_label"] = "C7"
        with self.assertRaisesRegex(review.ReviewError, "noncanonical_outcome_has_label"):
            self.validate(value)

    def test_human_role_blind_and_music_attestations_required(self):
        for key, val in (("is_human", False), ("music_literate", False), ("blind", False),
                         ("is_capture_writer", True)):
            value = self.sidecar("reader")
            value["actor"][key] = val
            with self.assertRaises(review.ReviewError):
                self.validate(value)
        value = self.sidecar("reader", self.records[0]["writer_id_hash"])
        with self.assertRaisesRegex(review.ReviewError, "independent_reader_attestation_required"):
            self.validate(value)

    def test_reader_cannot_claim_participant_or_writer_evidence(self):
        value = self.sidecar("reader")
        value["participant"] = self.sidecar()["participant"]
        with self.assertRaisesRegex(review.ReviewError, "reader_must_not_carry_participant_facts"):
            self.validate(value)
        value = self.sidecar("reader")
        value["cards"][0]["own_handwriting"] = True
        with self.assertRaisesRegex(review.ReviewError, "reader_claims_writer_confirmation"):
            self.validate(value)

    def test_same_actor_cannot_supply_two_reviews_or_adjudication(self):
        with self.assertRaisesRegex(review.ReviewError, "review_actor_not_distinct"):
            self.merge([self.sidecar("reader", "1" * 64), self.sidecar("reader", "1" * 64)])
        with self.assertRaisesRegex(review.ReviewError, "review_actor_not_distinct"):
            self.merge([self.sidecar("reader", "1" * 64), self.sidecar("adjudicator", "1" * 64)])

    def test_disagreement_requires_distinct_adjudicator(self):
        values = [self.sidecar(), self.sidecar("reader", "1" * 64), self.sidecar("reader", "2" * 64, label="D7")]
        self.assertEqual(self.merge(values)["declared_complete_review_count"], 0)
        values.append(self.sidecar("adjudicator", "3" * 64))
        self.assertEqual(self.merge(values)["declared_complete_review_count"], 2)

    def test_ambiguous_no_read_and_technical_failure_are_not_notation_supervision(self):
        for outcome in ("human-ambiguous", "no-read", "technical-failure"):
            values = [self.sidecar(), self.sidecar("reader", "1" * 64, outcome=outcome),
                      self.sidecar("reader", "2" * 64, outcome=outcome)]
            self.assertEqual(self.merge(values)["declared_complete_review_count"], 0)

    def test_writer_prompt_mismatch_not_silently_accepted(self):
        value = self.sidecar()
        value["cards"][0]["prompt_matches"] = False
        self.assertEqual(self.merge([value, self.sidecar("reader", "1" * 64),
                                     self.sidecar("reader", "2" * 64)])["declared_complete_review_count"], 1)

    def test_timestamps_must_be_utc_not_future_and_ordered(self):
        for stamp in ("2026-12-03T05:00:00", (self.now + timedelta(days=1)).isoformat(), "not-a-time"):
            value = self.sidecar()
            value["actor"]["recorded_at"] = stamp
            with self.assertRaises(review.ReviewError):
                self.validate(value)
        value = self.sidecar()
        value["cards"][0]["recorded_at"] = (NOW + timedelta(minutes=2)).isoformat()
        with self.assertRaisesRegex(review.ReviewError, "invalid_card_timestamp_order"):
            self.validate(value)

    def test_extra_fields_and_fabricated_freeze_flags_refused(self):
        value = self.sidecar()
        value["ground_truth_frozen"] = True
        with self.assertRaisesRegex(review.ReviewError, "invalid_review_fields"):
            self.validate(value)
        value = self.sidecar()
        value["cards"][0]["training_eligible"] = True
        with self.assertRaisesRegex(review.ReviewError, "invalid_card_review_fields"):
            self.validate(value)

    def test_duplicate_json_keys_are_refused(self):
        with self.assertRaisesRegex(review.ReviewError, "invalid_review_json"):
            review.validate_sidecar(b'{"role":"writer","role":"reader"}', self.job, self.records, self.now)

    def test_input_digest_is_from_validated_bytes_not_second_read(self):
        path = self.write_review(self.sidecar())
        initial = path.read_bytes()
        original = review.validate_sidecar
        def mutate_after_validation(*args):
            result = original(*args)
            path.write_text('{"changed":"after-read"}')
            return result
        with mock.patch.object(review, "validate_sidecar", side_effect=mutate_after_validation):
            receipt = review.merge_reviews(*self.args, [path], self.root / "merged", now=self.now,
                                           windows_acl_reviewed=True)
        self.assertEqual(receipt["review_input_sha256"], [staging.sha(initial)])

    def test_cli_does_not_echo_raw_label_identity_or_io_path(self):
        value = self.sidecar(label="PRIVATE_UNREADABLE_TEXT")
        path = self.write_review(value)
        args = ["validate", "--batch-dir", str(self.batch), "--export-jsonl", str(self.export),
                "--expected-manifest-sha256", self.manifest_sha,
                "--expected-capture-set-sha256", self.capture_sha, "--review", str(path)]
        stdout, stderr = io.StringIO(), io.StringIO()
        with redirect_stdout(stdout), redirect_stderr(stderr):
            result = review.main(args)
        self.assertEqual(result, 2)
        output = stdout.getvalue() + stderr.getvalue()
        self.assertIn("invalid_canonical_chord_label", output)
        self.assertNotIn("PRIVATE_UNREADABLE_TEXT", output)
        self.assertNotIn(value["actor"]["id_hash"], output)
        self.assertNotIn(str(path), output)


if __name__ == "__main__":
    unittest.main()
