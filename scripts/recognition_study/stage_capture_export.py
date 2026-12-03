#!/usr/bin/env python3
"""Validate a trusted private DB export into an ineligible, review-only staging batch.

Stdlib only; no network, database, model, training or publication operations.
The SQL prints JSONL. Keep its output and this program's output outside Git/mesh.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import struct
import sys
import tempfile
from datetime import datetime, timezone, timedelta
from uuid import UUID

VERSION = "recognition-study-private-staging-v1"
WRITER_NAMESPACE = "recognition-study-protected-writer-v1:"
PILOT_PLAN = "coverage-pilot-v2"
SCOPE = "chord-recognition-research-v1"
PACKET_VERSION = "ink-trajectory-packet-v1"
COORDINATES = "transformed-prepared-drawing"
MAX_FILE = 96 * 1024 * 1024
MAX_LINE = 7 * 1024 * 1024
MAX_PACKET = 4 * 1024 * 1024
SHA = re.compile(r"[0-9a-f]{64}\Z")
HEX = re.compile(r"[0-9a-f]{16}\Z")
ELIGIBILITY = dict(training=False, calibration=False, sealed_evaluation=False)


class StagingError(ValueError):
    """A short non-content-bearing validation error safe to show in a console."""


def require(condition, code):
    if not condition:
        raise StagingError(code)


def exact(value, keys, code):
    require(isinstance(value, dict) and set(value) == set(keys.split()), code)


def integer(value, minimum=0, maximum=2**53 - 1):
    require(type(value) is int and minimum <= value <= maximum, "invalid_integer")
    return value


def uuid(value):
    require(isinstance(value, str), "invalid_uuid")
    try:
        require(str(UUID(value)) == value, "invalid_uuid")
    except (ValueError, AttributeError):
        raise StagingError("invalid_uuid") from None
    return value


def sha(data):
    return hashlib.sha256(data).hexdigest()


def json_bytes(value):
    """The wire contract uses integers and strings; never coerce floats to integers."""
    def check(item):
        if item is None or type(item) is bool:
            return
        if type(item) is int:
            integer(item, -(2**53 - 1))
        elif isinstance(item, str):
            require(not any(0xD800 <= ord(c) <= 0xDFFF for c in item), "invalid_unicode")
        elif isinstance(item, list):
            for child in item:
                check(child)
        elif isinstance(item, dict):
            require(all(isinstance(k, str) for k in item), "invalid_json_key")
            for key, child in item.items():
                check(key)
                check(child)
        else:
            raise StagingError("wire_json_requires_integer_numbers")
    check(value)
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False, allow_nan=False).encode("utf-8")


def parse_json(data):
    def pairs(items):
        result = {}
        for key, value in items:
            require(key not in result, "duplicate_json_key")
            result[key] = value
        return result
    try:
        return json.loads(data, object_pairs_hook=pairs,
                          parse_constant=lambda _: (_ for _ in ()).throw(StagingError("nonfinite_json")))
    except (ValueError, UnicodeError, RecursionError) as error:
        if isinstance(error, StagingError):
            raise
        raise StagingError("invalid_json") from None


def b64(value, maximum):
    require(isinstance(value, str) and len(value) <= (maximum + 2) // 3 * 4, "invalid_base64_size")
    try:
        result = base64.b64decode(value, validate=True)
    except (ValueError, TypeError):
        raise StagingError("invalid_base64") from None
    require(0 < len(result) <= maximum and base64.b64encode(result).decode() == value,
            "invalid_base64")
    return result


def digest_matches(data, expected, code):
    require(isinstance(expected, str) and SHA.fullmatch(expected) and sha(data) == expected, code)


def time_value(value):
    require(isinstance(value, str), "invalid_timestamp")
    try:
        # PostgreSQL omits trailing fractional zeros. Python 3.10 and earlier
        # accept only three or six fractional digits; preserve the exact
        # microseconds while accepting normal server values such as .11905.
        normalized = re.sub(
            r"\.(\d{1,5})(?=(?:Z|[+-]\d{2}:\d{2})$)",
            lambda match: "." + match.group(1).ljust(6, "0"), value
        )
        result = datetime.fromisoformat(normalized.replace("Z", "+00:00"))
        require(result.tzinfo is not None, "timestamp_requires_timezone")
        return result.astimezone(timezone.utc)
    except ValueError:
        raise StagingError("invalid_timestamp") from None


def float_bits(value, finite=True):
    require(isinstance(value, str) and HEX.fullmatch(value), "invalid_ieee754_hex")
    number = struct.unpack(">d", bytes.fromhex(value))[0]
    require(not finite or math.isfinite(number), "nonfinite_geometry")
    return number


def timing(value):
    require(isinstance(value, dict), "invalid_timing")
    if value.get("state") == "missing":
        exact(value, "state", "invalid_missing_timing")
    else:
        exact(value, "state bitPattern", "invalid_present_timing")
        number = float_bits(value["bitPattern"], finite=False)
        require(value["state"] in ("finite", "nonFinite")
                and math.isfinite(number) == (value["state"] == "finite"), "timing_state_mismatch")


def descriptor(packet, packet_bytes):
    exact(packet, "coordinateSpace formatVersion strokes", "invalid_packet_fields")
    require(packet["formatVersion"] == PACKET_VERSION and packet["coordinateSpace"] == COORDINATES,
            "invalid_packet_contract")
    strokes = packet["strokes"]
    require(isinstance(strokes, list) and len(strokes) <= 256, "invalid_stroke_count")
    creation, points = [], []
    empty = 0
    for stroke in strokes:
        exact(stroke, "bounds creationTimeOffset points", "invalid_stroke_fields")
        exact(stroke["bounds"], "minX minY maxX maxY", "invalid_bounds")
        for value in stroke["bounds"].values():
            float_bits(value)
        timing(stroke["creationTimeOffset"])
        creation.append(stroke["creationTimeOffset"])
        require(isinstance(stroke["points"], list) and len(stroke["points"]) <= 8192,
                "invalid_points")
        empty += not stroke["points"]
        for point in stroke["points"]:
            exact(point, "x y timeOffset", "invalid_point_fields")
            float_bits(point["x"])
            float_bits(point["y"])
            timing(point["timeOffset"])
            points.append(point["timeOffset"])
            require(len(points) <= 32768, "point_budget_exceeded")
    def coverage(values):
        available = sum(v["state"] != "missing" for v in values)
        return "unavailable" if not available else "complete" if available == len(values) else "partial"
    return dict(canonicalPacketByteCount=len(packet_bytes), canonicalPacketSHA256=sha(packet_bytes),
                containsNonFiniteTiming=any(v["state"] == "nonFinite" for v in creation + points),
                coordinateSpace=COORDINATES, creationTimingCoverage=coverage(creation),
                emptyStrokeCount=empty, overallTimingCoverage=coverage(creation + points),
                packetFormatVersion=PACKET_VERSION, pointCount=len(points),
                pointTimingCoverage=coverage(points),
                schemaVersion="recognition-study-trajectory-descriptor-v1", strokeCount=len(strokes))


def export_sql(authorization_id, limit=10):
    """No credentials/account identity; administrator must authorize and execute separately."""
    integer(limit, 1, 256)
    uuid(authorization_id)
    return r"""-- RESTRICTED RAW EXPORT: execute only with explicit export authorization.
-- psql: -X -q -A -t -v ON_ERROR_STOP=1 -f reviewed-export.sql > private-captures.jsonl
-- Output contains raw handwriting, signed grants and protected writer IDs.
-- Store outside repositories/cloud-synced folders/mesh; record SHA-256 separately.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT jsonb_build_object(
  'schema_version', 'recognition-study-private-staging-v1',
  'exported_at', transaction_timestamp(),
  'consent_event_watermark', (SELECT coalesce(max(event_epoch),0) FROM private.recognition_study_consent_events),
  'protected_writer_id', c.protected_writer_id,
  'capture', jsonb_build_object(
    'capture_authorization_id', rc.capture_authorization_id, 'authorization_id', rc.authorization_id,
    'receipt_id', rc.receipt_id, 'status', rc.status, 'deleted_at', rc.deleted_at,
    'received_at', rc.received_at, 'retention_deadline', rc.retention_deadline,
    'envelope', rc.envelope, 'envelope_sha256', rc.envelope_sha256,
    'canonical_packet_base64', replace(encode(rc.canonical_packet,'base64'), E'\n',''),
    'canonical_packet_sha256', rc.canonical_packet_sha256,
    'canonical_packet_byte_count', rc.canonical_packet_byte_count),
  'grant', jsonb_build_object(
    'authorization_id', g.authorization_id, 'service_session_id', g.service_session_id,
    'status', g.status, 'consent_withdrawn_at', g.consent_withdrawn_at, 'revoked_at', g.revoked_at,
    'dataset_version', g.dataset_version, 'prompt_plan_version', g.prompt_plan_version,
    'signed_grant', g.signed_grant, 'signed_grant_sha256', g.signed_grant_sha256),
  'ticket', jsonb_build_object(
    'capture_authorization_id', t.capture_authorization_id, 'authorization_id', t.authorization_id,
    'ordinal', t.ordinal, 'prompt_id', t.prompt_id, 'status', t.status,
    'consent_withdrawn_at', t.consent_withdrawn_at, 'revoked_at', t.revoked_at),
  'consent', jsonb_build_object(
    'consent_record_id', c.consent_record_id, 'authority_version', c.authority_version,
    'status', c.status, 'withdrawn_at', c.withdrawn_at, 'scope', c.scope,
    'raw_stroke_donation_authorized', c.raw_stroke_donation_authorized,
    'consent_record_sha256', c.consent_record_sha256,
    'consent_artifact_base64', replace(encode(c.consent_artifact,'base64'), E'\n',''),
    'consent_ledger_epoch', c.consent_ledger_epoch, 'latest_event_epoch', c.latest_event_epoch,
    'consent_ledger_version', c.consent_ledger_version, 'consent_text_version', c.consent_text_version,
    'privacy_notice_version', c.privacy_notice_version, 'data_use_policy_version', c.data_use_policy_version,
    'retention_policy_version', c.retention_policy_version,
    'presentation_id', c.presentation_id, 'presentation_sha256', c.presentation_sha256),
  'policy', jsonb_build_object(
    'presentation_id', p.presentation_id, 'presentation_sha256', p.presentation_sha256,
    'presentation_artifact_base64', replace(encode(p.presentation_artifact,'base64'), E'\n',''),
    'enabled', p.enabled, 'scope', p.scope, 'raw_stroke_donation_required', p.raw_stroke_donation_required,
    'consent_ledger_version', p.consent_ledger_version, 'consent_text_version', p.consent_text_version,
    'privacy_notice_version', p.privacy_notice_version, 'data_use_policy_version', p.data_use_policy_version,
    'retention_policy_version', p.retention_policy_version)
)::text
FROM private.recognition_study_raw_captures rc
JOIN private.recognition_study_capture_tickets t
  ON (t.capture_authorization_id,t.authorization_id)=(rc.capture_authorization_id,rc.authorization_id)
JOIN private.recognition_study_capture_grants g ON g.authorization_id=rc.authorization_id
JOIN private.recognition_study_consents c
  ON (c.owner_id,c.consent_record_id)=(g.owner_id,g.consent_record_id)
JOIN private.recognition_study_writer_registry w
  ON (w.owner_id,w.protected_writer_id)=(c.owner_id,c.protected_writer_id)
JOIN private.recognition_study_consent_policy_presentations p
  ON (p.presentation_id,p.presentation_sha256)=(c.presentation_id,c.presentation_sha256)
WHERE g.authorization_id='""" + authorization_id + r"""'::uuid
  AND g.prompt_plan_version='coverage-pilot-v2' AND t.ordinal BETWEEN 0 AND 9
  AND g.signed_grant->'payload'->'captureTickets'->(t.ordinal::integer)->>'promptKind'='isolated-chord'
  AND rc.status='received' AND rc.deleted_at IS NULL AND rc.canonical_packet IS NOT NULL
  AND rc.retention_deadline>transaction_timestamp()
  AND t.status='consumed' AND t.consent_withdrawn_at IS NULL AND t.revoked_at IS NULL
  AND g.status IN ('issued','completed') AND g.consent_withdrawn_at IS NULL AND g.revoked_at IS NULL
  AND c.authority_version='server-authored-v1' AND c.status='active' AND c.withdrawn_at IS NULL
  AND c.raw_stroke_donation_authorized AND c.consent_artifact IS NOT NULL
  AND p.enabled AND p.raw_stroke_donation_required
  AND c.scope=p.scope AND c.scope='chord-recognition-research-v1'
  AND c.consent_ledger_version=p.consent_ledger_version AND c.consent_text_version=p.consent_text_version
  AND c.privacy_notice_version=p.privacy_notice_version AND c.data_use_policy_version=p.data_use_policy_version
  AND c.retention_policy_version=p.retention_policy_version AND c.retention_policy_version='retention-12-months-v1'
ORDER BY rc.received_at,rc.capture_authorization_id
LIMIT """ + str(limit) + ";\nCOMMIT;\n"


def validate_row(row, now):
    exact(row, "schema_version exported_at consent_event_watermark protected_writer_id capture grant ticket consent policy",
          "invalid_export_fields")
    require(row["schema_version"] == VERSION, "invalid_export_version")
    exported = time_value(row["exported_at"])
    require(now - timedelta(hours=4) <= exported <= now + timedelta(minutes=5), "stale_or_future_export")
    watermark = integer(row["consent_event_watermark"], 1)
    writer = uuid(row["protected_writer_id"])
    capture, grant, ticket, consent, policy = (row[k] for k in ("capture", "grant", "ticket", "consent", "policy"))
    exact(capture, "capture_authorization_id authorization_id receipt_id status deleted_at received_at retention_deadline envelope envelope_sha256 canonical_packet_base64 canonical_packet_sha256 canonical_packet_byte_count", "invalid_capture_fields")
    exact(grant, "authorization_id service_session_id status consent_withdrawn_at revoked_at dataset_version prompt_plan_version signed_grant signed_grant_sha256", "invalid_grant_fields")
    exact(ticket, "capture_authorization_id authorization_id ordinal prompt_id status consent_withdrawn_at revoked_at", "invalid_ticket_fields")
    exact(consent, "consent_record_id authority_version status withdrawn_at scope raw_stroke_donation_authorized consent_record_sha256 consent_artifact_base64 consent_ledger_epoch latest_event_epoch consent_ledger_version consent_text_version privacy_notice_version data_use_policy_version retention_policy_version presentation_id presentation_sha256", "invalid_consent_fields")
    exact(policy, "presentation_id presentation_sha256 presentation_artifact_base64 enabled scope raw_stroke_donation_required consent_ledger_version consent_text_version privacy_notice_version data_use_policy_version retention_policy_version", "invalid_policy_fields")
    require(capture["status"] == "received" and capture["deleted_at"] is None, "capture_deleted_or_inactive")
    received, deadline = time_value(capture["received_at"]), time_value(capture["retention_deadline"])
    require(received <= exported and received < deadline and deadline > now, "capture_expired_or_invalid_time")
    require(grant["status"] in ("issued", "completed") and grant["consent_withdrawn_at"] is None
            and grant["revoked_at"] is None, "grant_revoked_or_withdrawn")
    require(ticket["status"] == "consumed" and ticket["consent_withdrawn_at"] is None
            and ticket["revoked_at"] is None, "ticket_inactive")
    require(consent["authority_version"] == "server-authored-v1" and consent["status"] == "active"
            and consent["withdrawn_at"] is None and consent["scope"] == SCOPE
            and consent["raw_stroke_donation_authorized"] is True, "consent_missing_or_withdrawn")
    integer(consent["consent_ledger_epoch"], 1)
    require(integer(consent["latest_event_epoch"], 1) >= consent["consent_ledger_epoch"]
            and watermark >= consent["latest_event_epoch"], "invalid_consent_epoch")
    require(policy["enabled"] is True and policy["scope"] == SCOPE
            and policy["raw_stroke_donation_required"] is True, "policy_inactive")
    for key in ("presentation_id", "presentation_sha256", "consent_ledger_version", "consent_text_version",
                "privacy_notice_version", "data_use_policy_version", "retention_policy_version"):
        require(isinstance(consent[key], str) and consent[key] and consent[key] == policy[key], "policy_binding_mismatch")
    require(consent["retention_policy_version"] == "retention-12-months-v1", "unsupported_retention_policy")
    policy_bytes = b64(policy["presentation_artifact_base64"], 1024 * 1024)
    digest_matches(policy_bytes, policy["presentation_sha256"], "policy_hash_mismatch")
    consent_bytes = b64(consent["consent_artifact_base64"], 1024 * 1024)
    digest_matches(consent_bytes, consent["consent_record_sha256"], "consent_hash_mismatch")
    document = parse_json(consent_bytes)
    exact(document, "acceptedAtUnixMilliseconds consentLedgerEpoch consentRecordID explicitRawStrokeDonationAuthorization presentationID presentationSHA256 schemaVersion scope", "invalid_consent_artifact")
    require(document["schemaVersion"] == "recognition-study-consent-record-v1"
            and document["explicitRawStrokeDonationAuthorization"] is True and document["scope"] == SCOPE
            and document["consentLedgerEpoch"] == consent["consent_ledger_epoch"]
            and document["consentRecordID"] == uuid(consent["consent_record_id"])
            and document["presentationID"] == consent["presentation_id"]
            and document["presentationSHA256"] == consent["presentation_sha256"], "consent_artifact_binding_mismatch")
    require(integer(document["acceptedAtUnixMilliseconds"]) <= int(received.timestamp() * 1000), "consent_after_capture")
    signed = grant["signed_grant"]
    exact(signed, "payload schemaVersion signatureBase64 signingKeyID", "invalid_signed_grant_fields")
    require(signed["schemaVersion"] == "recognition-study-signed-capture-grant-v1"
            and isinstance(signed["signingKeyID"], str) and signed["signingKeyID"], "invalid_signed_grant")
    require(len(b64(signed["signatureBase64"], 64)) == 64, "invalid_signature_length")
    digest_matches(json_bytes(signed), grant["signed_grant_sha256"], "signed_grant_hash_mismatch")
    payload = signed["payload"]
    exact(payload, "artifactKind authorizationEpoch authorizationID captureTickets clientRequirements collectionProtocolVersion consentBinding datasetVersion expectedCaptureCount expiresAtUnixSeconds issuedAtUnixSeconds notBeforeUnixSeconds promptPlanVersion schemaVersion serviceSessionID", "invalid_grant_payload")
    require(payload["schemaVersion"] == "recognition-study-capture-grant-v1"
            and payload["artifactKind"] == "externally-authorized-session-grant-v1"
            and payload["collectionProtocolVersion"] == "writer-independent-capture-v2", "invalid_grant_contract")
    integer(payload["authorizationEpoch"], 1)
    require(uuid(payload["authorizationID"]) == uuid(grant["authorization_id"]) == uuid(capture["authorization_id"]) == uuid(ticket["authorization_id"])
            and uuid(payload["serviceSessionID"]) == uuid(grant["service_session_id"]), "grant_identity_mismatch")
    require(payload["datasetVersion"] == grant["dataset_version"] and payload["promptPlanVersion"] == grant["prompt_plan_version"], "grant_plan_mismatch")
    require(payload["promptPlanVersion"] == PILOT_PLAN, "outside_authorized_pilot_plan")
    binding = payload["consentBinding"]
    expected_binding = dict(schemaVersion="recognition-study-consent-binding-v1", scope=SCOPE,
        rawStrokeDonationAuthorized=True, consentRecordID=consent["consent_record_id"],
        consentRecordSHA256=consent["consent_record_sha256"], consentLedgerEpoch=consent["consent_ledger_epoch"])
    for camel, snake in (("consentLedgerVersion", "consent_ledger_version"), ("consentTextVersion", "consent_text_version"),
                        ("privacyNoticeVersion", "privacy_notice_version"), ("dataUsePolicyVersion", "data_use_policy_version"),
                        ("retentionPolicyVersion", "retention_policy_version")):
        expected_binding[camel] = consent[snake]
    require(binding == expected_binding, "grant_consent_binding_mismatch")
    tickets = payload["captureTickets"]
    require(isinstance(tickets, list) and len(tickets) == integer(payload["expectedCaptureCount"], 1, 256), "invalid_ticket_count")
    ordinal = integer(ticket["ordinal"], 0, len(tickets) - 1)
    prompt = tickets[ordinal]
    exact(prompt, "captureAuthorizationID displayText ordinal presentedChartStyle presentedConstruction presentedPace presentedSize promptID promptKind requestedOrientation", "invalid_prompt_fields")
    capture_id = uuid(capture["capture_authorization_id"])
    require(uuid(prompt["captureAuthorizationID"]) == capture_id == uuid(ticket["capture_authorization_id"])
            and prompt["ordinal"] == ordinal and prompt["promptID"] == ticket["prompt_id"], "ticket_binding_mismatch")
    require(isinstance(prompt["displayText"], str) and 1 <= len(prompt["displayText"]) <= 512, "invalid_prompt")
    require(ordinal < 10 and prompt["promptKind"] == "isolated-chord", "outside_authorized_first10_isolated_pilot")
    envelope = capture["envelope"]
    exact(envelope, "artifactKind captureAuthorizationID clientAppContext clientCapturedAtUnixMilliseconds clientObservedSurface grantAuthorizationID schemaVersion serviceSessionID signedGrantSHA256 ticketOrdinal trajectoryDescriptor", "invalid_envelope_fields")
    envelope_bytes = json_bytes(envelope)
    require(len(envelope_bytes) <= 64 * 1024, "envelope_size_exceeded")
    digest_matches(envelope_bytes, capture["envelope_sha256"], "envelope_hash_mismatch")
    require(envelope["schemaVersion"] == "recognition-study-authorized-capture-envelope-v1"
            and envelope["artifactKind"] == "externally-authorized-trajectory-v1"
            and envelope["captureAuthorizationID"] == capture_id
            and envelope["grantAuthorizationID"] == grant["authorization_id"]
            and envelope["serviceSessionID"] == grant["service_session_id"]
            and envelope["signedGrantSHA256"] == grant["signed_grant_sha256"]
            and envelope["ticketOrdinal"] == ordinal, "envelope_grant_binding_mismatch")
    issued, start, end = (integer(payload[k]) for k in ("issuedAtUnixSeconds", "notBeforeUnixSeconds", "expiresAtUnixSeconds"))
    captured = integer(envelope["clientCapturedAtUnixMilliseconds"]) // 1000
    require(issued <= start <= captured < end and start <= int(received.timestamp()) < end, "capture_outside_grant_window")
    requirements, client = payload["clientRequirements"], envelope["clientAppContext"]
    exact(requirements, "captureContractVersion expectedBundleIdentifier minimumBuildNumber", "invalid_client_requirements")
    exact(client, "appVersion buildNumber bundleIdentifier operatingSystemMajorVersion operatingSystemMinorVersion", "invalid_client_context")
    require(requirements["captureContractVersion"] == "recognition-study-authorized-capture-v1"
            and client["bundleIdentifier"] == requirements["expectedBundleIdentifier"] == "com.ichart.recognitionstudy"
            and isinstance(client["buildNumber"], str) and re.fullmatch(r"0|[1-9][0-9]{0,31}", client["buildNumber"])
            and int(client["buildNumber"]) >= integer(requirements["minimumBuildNumber"]), "client_binding_mismatch")
    integer(client["operatingSystemMajorVersion"], 1, 65535)
    integer(client["operatingSystemMinorVersion"], 0, 65535)
    require(isinstance(client["appVersion"], str) and 1 <= len(client["appVersion"]) <= 32, "invalid_app_version")
    surface = envelope["clientObservedSurface"]
    exact(surface, "canvasHeight canvasWidth clientObservedOrientation presentedChartStyle presentedConstructionInstruction presentedPaceInstruction presentedSizeInstruction surfaceVersion", "invalid_surface")
    require(surface["surfaceVersion"] == "recognition-study-presented-surface-v1"
            and float_bits(surface["canvasHeight"]) > 0 and float_bits(surface["canvasWidth"]) > 0, "invalid_canvas")
    require(surface["clientObservedOrientation"] in ("portrait", "landscape")
            and prompt["requestedOrientation"] in ("portrait", "landscape"), "invalid_orientation")
    # Preserve the signed request and actual observation separately, while
    # enforcing the same equality required by the Swift and backend contracts.
    for observed, authoritative in (("clientObservedOrientation", "requestedOrientation"), ("presentedChartStyle", "presentedChartStyle"),
                                   ("presentedConstructionInstruction", "presentedConstruction"), ("presentedPaceInstruction", "presentedPace"),
                                   ("presentedSizeInstruction", "presentedSize")):
        require(surface[observed] == prompt[authoritative], "surface_prompt_mismatch")
    packet_bytes = b64(capture["canonical_packet_base64"], MAX_PACKET)
    digest_matches(packet_bytes, capture["canonical_packet_sha256"], "packet_hash_mismatch")
    require(len(packet_bytes) == integer(capture["canonical_packet_byte_count"], 1, MAX_PACKET), "packet_byte_count_mismatch")
    packet = parse_json(packet_bytes)
    require(json_bytes(packet) == packet_bytes, "packet_not_canonical")
    derived = descriptor(packet, packet_bytes)
    require(derived == envelope["trajectoryDescriptor"], "packet_descriptor_mismatch")
    uuid(capture["receipt_id"])
    writer_hash = sha((WRITER_NAMESPACE + writer).encode())
    record = dict(schema_version=VERSION, capture_id=capture_id, receipt_id=capture["receipt_id"],
                  writer_id_hash=writer_hash, split_assignment=None, eligibility=dict(ELIGIBILITY),
                  review_status="pending-human-review", prompted_intent=prompt,
                  observed_label=None, writer_confirmation=None, reader_annotations=[],
                  adjudication=None, ground_truth_frozen=False,
                  dataset_version=payload["datasetVersion"], prompt_plan_version=payload["promptPlanVersion"],
                  source_row_sha256=sha(json_bytes(row)), canonical_packet_sha256=sha(packet_bytes),
                  envelope_sha256=capture["envelope_sha256"], signed_grant_sha256=grant["signed_grant_sha256"],
                  consent_record_sha256=consent["consent_record_sha256"],
                  consent_record_id=consent["consent_record_id"], consent_event_watermark=watermark,
                  consent_latest_event_epoch=consent["latest_event_epoch"],
                  policy_presentation_sha256=policy["presentation_sha256"],
                  authorization_snapshot_at=row["exported_at"], retention_deadline=capture["retention_deadline"],
                  client_app_context=client, client_observed_surface=surface, trajectory_descriptor=derived,
                  canonical_packet_file="packets/" + capture_id + ".json")
    return record, packet_bytes


def stage(input_path, output_dir, expected_export_sha256, max_records=10, now=None):
    now = now or datetime.now(timezone.utc)
    integer(max_records, 1, 256)
    input_path, output_dir = Path(input_path).resolve(), Path(output_dir).resolve()
    require(input_path.is_file() and input_path.stat().st_size <= MAX_FILE, "input_missing_or_too_large")
    require(output_dir not in input_path.parents and output_dir != input_path, "output_overlaps_input")
    with input_path.open("rb") as source:
        data = source.read(MAX_FILE + 1)
    require(len(data) <= MAX_FILE, "input_too_large")
    digest_matches(data, expected_export_sha256, "export_hash_mismatch")
    records, packets, seen, snapshot = [], {}, {}, None
    for index, line in enumerate(data.splitlines(), 1):
        require(index <= max_records, "record_budget_exceeded")
        require(0 < len(line) <= MAX_LINE, "empty_or_oversized_jsonl_line")
        try:
            row = parse_json(line)
            record, packet = validate_row(row, now)
            current_snapshot = (row["exported_at"], row["consent_event_watermark"])
            require(snapshot is None or snapshot == current_snapshot, "mixed_export_snapshots")
            snapshot = current_snapshot
            key = record["capture_id"]
            if key in seen:
                require(seen[key] == record["source_row_sha256"], "duplicate_capture_id_mismatch")
                continue
            seen[key] = record["source_row_sha256"]
            records.append(record)
            packets[record["canonical_packet_file"]] = packet
        except (StagingError, KeyError, TypeError, OverflowError, RecursionError) as error:
            code = str(error) if isinstance(error, StagingError) else "invalid_contract_shape"
            raise StagingError("row_" + str(index) + ":" + code) from None
    require(bool(records), "empty_export")
    records.sort(key=lambda r: r["capture_id"])
    review = [dict(capture_id=r["capture_id"], source_row_sha256=r["source_row_sha256"],
                   writer_id_hash=r["writer_id_hash"], observed_label=None, writer_confirmation=None,
                   reader_annotations=[], adjudication=None, review_status="pending-human-review",
                   eligibility=dict(ELIGIBILITY)) for r in records]
    files = dict(packets)
    files["records.jsonl"] = b"".join(json_bytes(r) + b"\n" for r in records)
    files["review-template.jsonl"] = b"".join(json_bytes(r) + b"\n" for r in review)
    # Local guardrails follow the batch when accidentally copied into a checkout.
    files[".gitignore"] = b"*\n!.gitignore\n"
    manifest = dict(schema_version=VERSION, input_export_sha256=sha(data), record_count=len(records),
        input_row_count=index, writer_count=len({r["writer_id_hash"] for r in records}),
        authorization_snapshot_at=snapshot[0], consent_event_watermark=snapshot[1],
        eligibility=dict(ELIGIBILITY), split_manifest=None, ground_truth_frozen=False,
        provenance="trusted-private-database-export; hash-bindings-checked; signature-not-independently-verified",
        promotion_requirement="human annotation + stable writer split review + fresh consent/retention reconciliation",
        files={name: dict(sha256=sha(value), byte_count=len(value)) for name, value in sorted(files.items())})
    files["manifest.json"] = json_bytes(manifest) + b"\n"
    if output_dir.exists():
        require(output_dir.is_dir() and not output_dir.is_symlink(), "output_exists")
        existing = {p.relative_to(output_dir).as_posix(): p for p in output_dir.rglob("*") if p.is_file()}
        require(set(existing) == set(files), "output_exists_with_different_contents")
        for name, path in existing.items():
            require(not path.is_symlink() and path.stat().st_size == len(files[name]), "output_exists_with_different_contents")
            with path.open("rb") as existing_file:
                require(existing_file.read(len(files[name]) + 1) == files[name], "output_exists_with_different_contents")
        return manifest
    require(output_dir.parent.is_dir(), "output_parent_missing")
    temporary = Path(tempfile.mkdtemp(prefix=".recognition-study-stage-", dir=output_dir.parent))
    try:
        if os.name != "nt":
            temporary.chmod(0o700)
        for name, value in files.items():
            target = temporary / name
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open("xb") as stream:
                stream.write(value)
            if os.name != "nt":
                target.chmod(0o600)
        # mkdir is the exclusive reservation; never replace a pre-existing batch.
        output_dir.mkdir(mode=0o700)
        for child in sorted(temporary.iterdir(), key=lambda path: (path.name == "manifest.json", path.name)):
            child.rename(output_dir / child.name)
    finally:
        shutil.rmtree(temporary)
    return manifest


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--print-export-sql", action="store_true")
    parser.add_argument("--max-records", type=int, default=10)
    parser.add_argument("--authorization-id", help="Exact authorized grant UUID; required for SQL")
    parser.add_argument("--input-jsonl", type=Path)
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--expected-export-sha256")
    args = parser.parse_args(argv)
    try:
        if args.print_export_sql:
            require(bool(args.authorization_id), "exact_authorization_id_required")
            print(export_sql(args.authorization_id, args.max_records), end="")
            return 0
        require(all((args.input_jsonl, args.output_dir, args.expected_export_sha256)), "input_output_and_trusted_hash_required")
        manifest = stage(args.input_jsonl, args.output_dir, args.expected_export_sha256, args.max_records)
        # No sample IDs, writer IDs, labels, or raw content in console/mesh receipts.
        print(json.dumps(dict(ok=True, record_count=manifest["record_count"], writer_count=manifest["writer_count"],
                              eligibility=manifest["eligibility"], input_export_sha256=manifest["input_export_sha256"],
                              manifest_sha256=sha(json_bytes(manifest) + b"\n")), sort_keys=True))
        return 0
    except (StagingError, OSError) as error:
        print("Staging failed: " + (str(error) if isinstance(error, StagingError) else "filesystem_error"), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
