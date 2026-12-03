"""Synthetic, real-wire-format fixtures; never reads production capture data."""
import base64
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import tempfile
import unittest

import stage_capture_export as staging

NOW = datetime(2026, 12, 3, 4, 0, 0, tzinfo=timezone.utc)


def uid(number):
    return "00000000-0000-4000-8000-" + f"{number:012d}"


def encoded(data):
    return base64.b64encode(data).decode()


def stamp(value):
    return value.isoformat()


def sample_row(offset=0):
    """Packet matches recognition_study_capture_upload.test.mjs samplePacket.

    The signature is an explicitly synthetic 64-byte placeholder: staging verifies
    trusted DB provenance and hash binding, never claims Ed25519 verification.
    """
    packet = dict(coordinateSpace=staging.COORDINATES, formatVersion=staging.PACKET_VERSION,
                  strokes=[dict(bounds=dict(maxX="3ff0000000000000", maxY="4000000000000000",
                                            minX="3ff0000000000000", minY="4000000000000000"),
                                creationTimeOffset=dict(bitPattern="0000000000000000", state="finite"),
                                points=[dict(x="3ff0000000000000", y="4000000000000000",
                                             timeOffset=dict(bitPattern="3fd0000000000000", state="finite"))])])
    packet_bytes = staging.json_bytes(packet)
    versions = dict(consent_ledger_version="consent-ledger-v1", consent_text_version="consent-text-v1",
                    privacy_notice_version="privacy-notice-v1", data_use_policy_version="raw-stroke-research-v1",
                    retention_policy_version="retention-12-months-v1")
    policy_bytes = b"Reviewed explicit raw handwriting research consent fixture."
    policy = dict(presentation_id="reviewed-owner-pilot-v1", presentation_sha256=staging.sha(policy_bytes),
                  presentation_artifact_base64=encoded(policy_bytes), enabled=True, scope=staging.SCOPE,
                  raw_stroke_donation_required=True, **versions)
    consent_document = dict(acceptedAtUnixMilliseconds=int((NOW - timedelta(minutes=30)).timestamp() * 1000),
        consentLedgerEpoch=4, consentRecordID=uid(301), explicitRawStrokeDonationAuthorization=True,
        presentationID=policy["presentation_id"], presentationSHA256=policy["presentation_sha256"],
        schemaVersion="recognition-study-consent-record-v1", scope=staging.SCOPE)
    # PostgreSQL consent bytea is its original spaced JSON, not JS canonical JSON.
    consent_bytes = json.dumps(consent_document, sort_keys=True).encode()
    consent = dict(consent_record_id=uid(301), authority_version="server-authored-v1", status="active",
                   withdrawn_at=None, scope=staging.SCOPE, raw_stroke_donation_authorized=True,
                   consent_record_sha256=staging.sha(consent_bytes), consent_artifact_base64=encoded(consent_bytes),
                   consent_ledger_epoch=4, latest_event_epoch=4, presentation_id=policy["presentation_id"],
                   presentation_sha256=policy["presentation_sha256"], **versions)
    ticket = dict(capture_authorization_id=uid(201 + offset), authorization_id=uid(101 + offset), ordinal=0,
                  prompt_id="isolated-c-seven", status="consumed", consent_withdrawn_at=None, revoked_at=None)
    prompt = dict(captureAuthorizationID=ticket["capture_authorization_id"], displayText="C7", ordinal=0,
                  presentedChartStyle="simple-chord-sheet", presentedConstruction="root-first",
                  presentedPace="natural", presentedSize="normal", promptID=ticket["prompt_id"],
                  promptKind="isolated-chord", requestedOrientation="portrait")
    binding = dict(consentLedgerEpoch=4, consentLedgerVersion=versions["consent_ledger_version"],
                   consentRecordID=consent["consent_record_id"], consentRecordSHA256=consent["consent_record_sha256"],
                   consentTextVersion=versions["consent_text_version"], dataUsePolicyVersion=versions["data_use_policy_version"],
                   privacyNoticeVersion=versions["privacy_notice_version"], rawStrokeDonationAuthorized=True,
                   retentionPolicyVersion=versions["retention_policy_version"],
                   schemaVersion="recognition-study-consent-binding-v1", scope=staging.SCOPE)
    payload = dict(artifactKind="externally-authorized-session-grant-v1", authorizationEpoch=7 + offset,
                   authorizationID=ticket["authorization_id"], captureTickets=[prompt],
                   clientRequirements=dict(captureContractVersion="recognition-study-authorized-capture-v1",
                       expectedBundleIdentifier="com.ichart.recognitionstudy", minimumBuildNumber=51),
                   collectionProtocolVersion="writer-independent-capture-v2", consentBinding=binding,
                   datasetVersion="capture-pilot-v1", expectedCaptureCount=1,
                   expiresAtUnixSeconds=int((NOW - timedelta(minutes=5)).timestamp()),
                   issuedAtUnixSeconds=int((NOW - timedelta(minutes=20)).timestamp()),
                   notBeforeUnixSeconds=int((NOW - timedelta(minutes=19)).timestamp()),
                   promptPlanVersion="coverage-pilot-v2", schemaVersion="recognition-study-capture-grant-v1",
                   serviceSessionID=uid(102 + offset))
    signed = dict(payload=payload, schemaVersion="recognition-study-signed-capture-grant-v1",
                  signatureBase64=encoded(bytes(64)), signingKeyID="study-authority-synthetic-test-v1")
    grant_hash = staging.sha(staging.json_bytes(signed))
    grant = dict(authorization_id=payload["authorizationID"], service_session_id=payload["serviceSessionID"],
                 status="completed", consent_withdrawn_at=None, revoked_at=None,
                 dataset_version=payload["datasetVersion"], prompt_plan_version=payload["promptPlanVersion"],
                 signed_grant=signed, signed_grant_sha256=grant_hash)
    envelope = dict(artifactKind="externally-authorized-trajectory-v1",
                    captureAuthorizationID=ticket["capture_authorization_id"],
                    clientAppContext=dict(appVersion="1.0", buildNumber="51", bundleIdentifier="com.ichart.recognitionstudy",
                                          operatingSystemMajorVersion=26, operatingSystemMinorVersion=5),
                    clientCapturedAtUnixMilliseconds=int((NOW - timedelta(minutes=10)).timestamp() * 1000),
                    clientObservedSurface=dict(canvasHeight="4090000000000000", canvasWidth="4088000000000000",
                        clientObservedOrientation="portrait", presentedChartStyle="simple-chord-sheet",
                        presentedConstructionInstruction="root-first", presentedPaceInstruction="natural",
                        presentedSizeInstruction="normal", surfaceVersion="recognition-study-presented-surface-v1"),
                    grantAuthorizationID=payload["authorizationID"], schemaVersion="recognition-study-authorized-capture-envelope-v1",
                    serviceSessionID=payload["serviceSessionID"], signedGrantSHA256=grant_hash, ticketOrdinal=0,
                    trajectoryDescriptor=staging.descriptor(packet, packet_bytes))
    capture = dict(capture_authorization_id=ticket["capture_authorization_id"], authorization_id=payload["authorizationID"],
                   receipt_id=uid(401 + offset), status="received", deleted_at=None,
                   received_at=stamp(NOW - timedelta(minutes=9)), retention_deadline=stamp(NOW + timedelta(days=364)),
                   envelope=envelope, envelope_sha256=staging.sha(staging.json_bytes(envelope)),
                   canonical_packet_base64=encoded(packet_bytes), canonical_packet_sha256=staging.sha(packet_bytes),
                   canonical_packet_byte_count=len(packet_bytes))
    return dict(schema_version=staging.VERSION, exported_at=stamp(NOW), consent_event_watermark=4,
                protected_writer_id=uid(501), capture=capture, grant=grant, ticket=ticket, consent=consent, policy=policy)


def replace_packet(row, packet):
    packet_bytes = staging.json_bytes(packet)
    capture = row["capture"]
    capture["canonical_packet_base64"] = encoded(packet_bytes)
    capture["canonical_packet_sha256"] = staging.sha(packet_bytes)
    capture["canonical_packet_byte_count"] = len(packet_bytes)
    capture["envelope"]["trajectoryDescriptor"] = staging.descriptor(packet, packet_bytes)
    capture["envelope_sha256"] = staging.sha(staging.json_bytes(capture["envelope"]))


class SafeStagingTests(unittest.TestCase):
    def test_postgres_variable_fractional_timestamps_keep_exact_microseconds(self):
        for fraction, micros in [("1", 100000), ("12", 120000), ("123", 123000),
                                 ("1234", 123400), ("11905", 119050), ("123456", 123456)]:
            for zone in ["Z", "+00:00"]:
                with self.subTest(fraction=fraction, zone=zone):
                    parsed = staging.time_value("2026-12-03T17:03:22." + fraction + zone)
                    self.assertEqual(parsed.microsecond, micros)
                    self.assertEqual(parsed.tzinfo, timezone.utc)
        parsed = staging.time_value("2026-12-03T09:03:22.11905-08:00")
        self.assertEqual(parsed, datetime(2026, 12, 3, 17, 3, 22, 119050, tzinfo=timezone.utc))
        with self.assertRaises(staging.StagingError):
            staging.time_value("2026-99-03T17:03:22.11905+00:00")
        with self.assertRaises(staging.StagingError):
            staging.time_value("2026-12-03T17:03:22.119050")

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def stage_rows(self, rows, output="batch", expected_hash=None, **kwargs):
        data = b"".join(staging.json_bytes(row) + b"\n" for row in rows)
        source = self.root / "export.jsonl"
        source.write_bytes(data)
        return staging.stage(source, self.root / output, expected_hash or staging.sha(data), now=NOW, **kwargs)

    def assert_rejected(self, row, code):
        with self.assertRaisesRegex(staging.StagingError, code):
            self.stage_rows([row])
        self.assertFalse((self.root / "batch").exists())

    def test_real_hex_packet_and_nested_client_metadata_stay_review_only(self):
        row = sample_row()
        manifest = self.stage_rows([row])
        record = staging.parse_json((self.root / "batch/records.jsonl").read_bytes())
        self.assertEqual(staging.float_bits("3ff0000000000000"), 1.0)
        self.assertEqual(staging.float_bits("4000000000000000"), 2.0)
        self.assertEqual(manifest["record_count"], 1)
        self.assertEqual(manifest["eligibility"], staging.ELIGIBILITY)
        self.assertIsNone(manifest["split_manifest"])
        self.assertFalse(record["ground_truth_frozen"])
        self.assertIsNone(record["observed_label"])
        self.assertEqual(record["reader_annotations"], [])
        self.assertEqual(record["prompted_intent"]["displayText"], "C7")
        self.assertEqual(record["client_app_context"]["buildNumber"], "51")
        self.assertNotIn(row["protected_writer_id"], (self.root / "batch/records.jsonl").read_text())
        # Independently computed by canonicalJSONBytes/sha256Hex/deriveTrajectoryDescriptor
        # in the existing backend JS implementation, not by this Python decoder.
        self.assertEqual(record["trajectory_descriptor"], dict(
            canonicalPacketByteCount=417,
            canonicalPacketSHA256="433c63592b99dc7517a711740f29178f89000b391f1588a77a429733df49ca66",
            containsNonFiniteTiming=False, coordinateSpace="transformed-prepared-drawing",
            creationTimingCoverage="complete", emptyStrokeCount=0, overallTimingCoverage="complete",
            packetFormatVersion="ink-trajectory-packet-v1", pointCount=1, pointTimingCoverage="complete",
            schemaVersion="recognition-study-trajectory-descriptor-v1", strokeCount=1))

    def test_missing_and_nonfinite_timing_are_honest_and_preserved(self):
        row = sample_row()
        packet = staging.parse_json(base64.b64decode(row["capture"]["canonical_packet_base64"]))
        packet["strokes"][0]["creationTimeOffset"] = dict(state="missing")
        packet["strokes"][0]["points"][0]["timeOffset"] = dict(state="nonFinite", bitPattern="7ff8000000000000")
        replace_packet(row, packet)
        self.stage_rows([row])
        record = staging.parse_json((self.root / "batch/records.jsonl").read_bytes())
        self.assertTrue(record["trajectory_descriptor"]["containsNonFiniteTiming"])
        self.assertEqual(record["trajectory_descriptor"]["overallTimingCoverage"], "partial")
        self.assertFalse(any(record["eligibility"].values()))

    def test_writer_stable_across_grants_without_auto_split(self):
        self.stage_rows([sample_row(), sample_row(10)])
        records = [staging.parse_json(line) for line in (self.root / "batch/records.jsonl").read_bytes().splitlines()]
        self.assertEqual(records[0]["writer_id_hash"], records[1]["writer_id_hash"])
        self.assertTrue(all(r["split_assignment"] is None for r in records))

    def test_actual_rotation_must_match_signed_requested_orientation(self):
        row = sample_row()
        envelope = row["capture"]["envelope"]
        envelope["clientObservedSurface"]["clientObservedOrientation"] = "landscape"
        row["capture"]["envelope_sha256"] = staging.sha(staging.json_bytes(envelope))
        self.assert_rejected(row, "surface_prompt_mismatch")

    def test_actual_orientation_still_requires_known_enum(self):
        row = sample_row()
        envelope = row["capture"]["envelope"]
        envelope["clientObservedSurface"]["clientObservedOrientation"] = "sideways"
        row["capture"]["envelope_sha256"] = staging.sha(staging.json_bytes(envelope))
        self.assert_rejected(row, "invalid_orientation")

    def test_deleted_withdrawn_legacy_missing_consent_and_expired_fail_closed(self):
        mutations = [
            (lambda r: r["capture"].update(status="deleted", deleted_at=stamp(NOW)), "capture_deleted"),
            (lambda r: r["consent"].update(status="withdrawn", withdrawn_at=stamp(NOW)), "consent_missing_or_withdrawn"),
            (lambda r: r["grant"].update(consent_withdrawn_at=stamp(NOW)), "grant_revoked_or_withdrawn"),
            (lambda r: r["ticket"].update(revoked_at=stamp(NOW)), "ticket_inactive"),
            (lambda r: r["consent"].update(authority_version="legacy-untrusted-v0"), "consent_missing_or_withdrawn"),
            (lambda r: r["consent"].update(consent_artifact_base64=None), "invalid_base64_size"),
            (lambda r: r.update(consent=None), "invalid_consent_fields"),
            (lambda r: r["capture"].update(retention_deadline=stamp(NOW)), "capture_expired"),
        ]
        for mutate, code in mutations:
            with self.subTest(code=code):
                row = sample_row()
                mutate(row)
                self.assert_rejected(row, code)

    def test_prompt_relabel_tamper_without_grant_hash_rejected(self):
        row = sample_row()
        row["grant"]["signed_grant"]["payload"]["captureTickets"][0]["displayText"] = "F#7"
        self.assert_rejected(row, "signed_grant_hash_mismatch")

    def test_realistic_rows_and_other_prompt_plans_rejected(self):
        for field, value, code in (("promptPlanVersion", "other-plan-v1", "outside_authorized_pilot_plan"),
                                   ("promptKind", "realistic-row", "outside_authorized_first10_isolated_pilot")):
            with self.subTest(field=field):
                row = sample_row()
                payload = row["grant"]["signed_grant"]["payload"]
                if field == "promptKind":
                    payload["captureTickets"][0][field] = value
                else:
                    payload[field] = value
                    row["grant"]["prompt_plan_version"] = value
                row["grant"]["signed_grant_sha256"] = staging.sha(staging.json_bytes(row["grant"]["signed_grant"]))
                self.assert_rejected(row, code)

    def test_packet_envelope_consent_policy_and_export_digest_required(self):
        targets = [("capture", "canonical_packet_sha256", "packet_hash_mismatch"),
                   ("capture", "envelope_sha256", "envelope_hash_mismatch"),
                   ("consent", "consent_record_sha256", "consent_hash_mismatch")]
        for object_name, field, code in targets:
            with self.subTest(code=code):
                row = sample_row()
                row[object_name][field] = "ab" * 32
                self.assert_rejected(row, code)
        row = sample_row()
        row["policy"]["presentation_artifact_base64"] = encoded(b"Unreviewed policy")
        self.assert_rejected(row, "policy_hash_mismatch")
        with self.assertRaisesRegex(staging.StagingError, "export_hash_mismatch"):
            self.stage_rows([sample_row()], expected_hash="00" * 32)

    def test_descriptor_and_grant_binding_tamper_rejected_even_with_new_envelope_hash(self):
        for field, value, code in (("signedGrantSHA256", "ab" * 32, "envelope_grant_binding_mismatch"),
                                   ("trajectoryDescriptor", {}, "packet_descriptor_mismatch")):
            with self.subTest(field=field):
                row = sample_row()
                row["capture"]["envelope"][field] = value
                row["capture"]["envelope_sha256"] = staging.sha(staging.json_bytes(row["capture"]["envelope"]))
                self.assert_rejected(row, code)

    def test_duplicate_ids_same_bytes_deduplicate_conflicts_reject(self):
        row = sample_row()
        manifest = self.stage_rows([row, row])
        self.assertEqual(manifest["record_count"], 1)
        other = deepcopy(row)
        other["capture"]["receipt_id"] = uid(999)
        with self.assertRaisesRegex(staging.StagingError, "duplicate_capture_id_mismatch"):
            self.stage_rows([row, other], output="conflict")
        self.assertFalse((self.root / "conflict").exists())

    def test_idempotence_and_preexisting_output_are_non_destructive(self):
        row = sample_row()
        first = self.stage_rows([row])
        self.assertEqual(first, self.stage_rows([row]))
        sentinel = self.root / "batch/do-not-delete.txt"
        sentinel.write_text("Preserve prior corpus")
        with self.assertRaisesRegex(staging.StagingError, "output_exists_with_different_contents"):
            self.stage_rows([row])
        self.assertEqual(sentinel.read_text(), "Preserve prior corpus")
        with self.assertRaisesRegex(staging.StagingError, "output_overlaps_input"):
            staging.stage(self.root / "export.jsonl", self.root, "00" * 32, now=NOW)

    def test_bounds_canonical_json_and_size_budgets(self):
        row = sample_row()
        packet = staging.parse_json(base64.b64decode(row["capture"]["canonical_packet_base64"]))
        packet["strokes"][0]["points"][0]["x"] = "7ff0000000000000"
        with self.assertRaisesRegex(staging.StagingError, "nonfinite_geometry"):
            staging.descriptor(packet, staging.json_bytes(packet))
        with self.assertRaisesRegex(staging.StagingError, "timing_state_mismatch"):
            staging.timing(dict(state="finite", bitPattern="7ff8000000000000"))
        with self.assertRaisesRegex(staging.StagingError, "record_budget_exceeded"):
            self.stage_rows([sample_row(), sample_row(10)], max_records=1)
        self.assertFalse((self.root / "batch").exists())

    def test_stale_or_mixed_snapshot_unknown_fields_and_duplicate_keys_rejected(self):
        row = sample_row()
        row["exported_at"] = stamp(NOW - timedelta(hours=5))
        self.assert_rejected(row, "stale_or_future_export")
        row = sample_row()
        row["owner_email"] = "synthetic@example.invalid"
        self.assert_rejected(row, "invalid_export_fields")
        with self.assertRaisesRegex(staging.StagingError, "duplicate_json_key"):
            staging.parse_json(b'{"a":1,"a":2}')
        a, b = sample_row(), sample_row(10)
        b["consent_event_watermark"] = 5
        with self.assertRaisesRegex(staging.StagingError, "mixed_export_snapshots"):
            self.stage_rows([a, b])

    def test_sql_uses_actual_schema_and_explicit_grant_scope(self):
        sql = staging.export_sql(uid(101))
        self.assertIn("g.authorization_id='" + uid(101) + "'::uuid", sql)
        self.assertIn("c.protected_writer_id", sql)
        self.assertIn("c.authority_version='server-authored-v1'", sql)
        self.assertIn("rc.retention_deadline>transaction_timestamp()", sql)
        self.assertIn("REPEATABLE READ READ ONLY", sql)
        self.assertIn("t.ordinal BETWEEN 0 AND 9", sql)
        self.assertIn("->>'promptKind'='isolated-chord'", sql)
        self.assertNotIn("prompt_chord_text", sql)
        self.assertNotIn("ground_truth_outcome", sql)
        self.assertNotIn("'owner_id'", sql)
        with self.assertRaisesRegex(staging.StagingError, "invalid_uuid"):
            staging.export_sql("'; drop schema private; --")


if __name__ == "__main__":
    unittest.main()
