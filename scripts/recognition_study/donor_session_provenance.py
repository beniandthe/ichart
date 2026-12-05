#!/usr/bin/env python3
"""Offline private session metadata; never enrollment or corpus admission.

``template`` creates an immutable, explicitly incomplete sidecar. Fill a private
copy using observed metadata and the donor's own answers, then ``prepare`` it
into another immutable directory. ``validate`` checks exact hashes and schema.
No command contacts a server, reads ink, enrolls a writer, or clears collection.
Matching hashes establish binding, not the authenticity of supplied evidence.
Observation evidence must be no older than 24 hours for this current-preflight
validator. Historical corpus admission needs its own collection-time anchor;
this command does not replace that later adapter or rewrite old observations.
Keep every input/output outside repositories and synced folders. On Windows,
inspect the actual ACL before supplying --acknowledge-private-windows-acl.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import os
from pathlib import Path
import re
import stat
import sys
from uuid import UUID, uuid4

import donor_writer_registry as registry_tool
import fetch_capture_export as fetch
import review_capture_batch as review
import stage_capture_export as staging

SCHEMA = "recognition-study-private-session-provenance-v1"
RECEIPT_SCHEMA = "recognition-study-private-session-provenance-receipt-v1"
SOURCE_ROOT = Path(__file__).resolve().parents[2]
MAX_BYTES = 1024 * 1024
MAX_OBSERVATION_AGE = timedelta(hours=24)
VERSION = re.compile(r"[a-z0-9][a-z0-9._-]{0,127}\Z")
LIMITS = {"strict_eligibility": False, "independent_human_reader_count": 0,
          "capture_authorized": False, "authority_authenticated_by_tool": False}


class ProvenanceError(ValueError):
    """Content-free error code; safe for a local console or metadata record."""


def need(condition, code):
    if not condition:
        raise ProvenanceError(code)


def exact(value, keys, code):
    need(type(value) is dict and set(value) == set(keys.split()), code)


def digest(value):
    need(type(value) is str and re.fullmatch(r"[0-9a-f]{64}", value) is not None,
         "invalid_sha256")
    return value


def _uuid(value):
    try:
        need(type(value) is str and str(UUID(value)) == value, "invalid_uuid")
    except (ValueError, AttributeError):
        raise ProvenanceError("invalid_uuid") from None
    return value


def _time(value, now):
    try:
        need(type(value) is str and len(value) <= 64, "invalid_timestamp")
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        need(parsed.tzinfo is not None and parsed.utcoffset() == timedelta(0),
             "timestamp_requires_utc")
        need(parsed <= now + timedelta(minutes=5), "future_timestamp")
        return parsed
    except (ValueError, TypeError):
        raise ProvenanceError("invalid_timestamp") from None


def _nullable_version(value):
    need(value is None or (type(value) is str and VERSION.fullmatch(value) is not None),
         "invalid_version")


def _nullable_digest(value):
    if value is not None:
        digest(value)


def _nullable_choice(value, choices):
    need(value is None or (type(value) is str and value in choices), "invalid_choice")


def _writer(registry, writer_hash):
    try:
        registry_tool.validate_registry(registry)
        return registry_tool.writer_for(registry, digest(writer_hash))
    except registry_tool.RegistryError:
        raise ProvenanceError("invalid_writer_registry_or_writer") from None


def template(registry, registry_sha256, writer_id_hash, source_head, *, now=None):
    """Prepare only a draft. The real donor must not be enrolled by this tool."""
    now = now or datetime.now(timezone.utc)
    writer = _writer(registry, writer_id_hash)
    value = {
        "schema_version": SCHEMA, "session_id": str(uuid4()),
        "created_at": now.isoformat(), "source_head": source_head,
        "registry_sha256": digest(registry_sha256), "writer_id_hash": writer_id_hash,
        "split_role": writer["split_role"], "split_status": "candidate",
        "consent_binding": {key: writer[key] for key in (
            "consent_record_id", "consent_record_sha256", "policy_presentation_id",
            "policy_presentation_sha256")},
        "capture_grant_sha256": None,
        "observed": {
            "model_identifier": None,
            "app": {"bundle_identifier": None, "app_version": None, "build_number": None,
                    "os_major": None, "os_minor": None},
            "observation": {"source": None, "observed_at": None, "evidence_sha256": None},
            "device_classification": {"value": None, "rule_version": None,
                                      "rule_sha256": None, "evidence_sha256": None},
        },
        "participant_self_report": {"handedness": None, "pencil_experience": None,
                                    "recorded_at": None, "source": None},
        "presented_instructions": {"prompt_plan_version": None, "orientation": None,
            "chart_style": None, "pace": None, "size": None, "construction": None},
        "pipeline_evidence": {"capture_contract_version": None,
            "feature_schema_version": None, "recognition_pipeline_version": None,
            "evidence_sha256": None},
        "later_admission_evidence": {"leakage_check_version": None,
            "leakage_receipt_sha256": None, "provenance_registry_version": None,
            "provenance_registry_sha256": None},
        **LIMITS,
    }
    return validate_session(value, registry, registry_sha256, now=now)


def validate_session(value, registry, registry_sha256, *, now=None):
    """Validate bindings and asserted metadata, without authenticating evidence."""
    now = now or datetime.now(timezone.utc)
    exact(value, "schema_version session_id created_at source_head registry_sha256 writer_id_hash "
          "split_role split_status consent_binding capture_grant_sha256 observed "
          "participant_self_report presented_instructions pipeline_evidence "
          "later_admission_evidence strict_eligibility independent_human_reader_count "
          "capture_authorized authority_authenticated_by_tool", "invalid_session_fields")
    need(value["schema_version"] == SCHEMA, "invalid_session_schema")
    _uuid(value["session_id"])
    _time(value["created_at"], now)
    need(type(value["source_head"]) is str
         and re.fullmatch(r"[0-9a-f]{40}", value["source_head"]) is not None,
         "invalid_source_head")
    need(digest(value["registry_sha256"]) == digest(registry_sha256),
         "registry_hash_binding_mismatch")
    writer = _writer(registry, value["writer_id_hash"])
    need(value["split_role"] == writer["split_role"] and value["split_status"] == "candidate",
         "writer_role_binding_mismatch")
    expected_consent = {key: writer[key] for key in (
        "consent_record_id", "consent_record_sha256", "policy_presentation_id",
        "policy_presentation_sha256")}
    need(value["consent_binding"] == expected_consent, "consent_binding_mismatch")
    for key, expected in LIMITS.items():
        need(type(value[key]) is type(expected) and value[key] == expected,
             "authorization_or_eligibility_claim_forbidden")
    _nullable_digest(value["capture_grant_sha256"])

    observed = value["observed"]
    exact(observed, "model_identifier app observation device_classification", "invalid_observed_fields")
    model = observed["model_identifier"]
    need(model is None or (type(model) is str
         and re.fullmatch(r"iPad[0-9]{1,3},[0-9]{1,3}", model) is not None), "invalid_ipad_model")
    app = observed["app"]
    exact(app, "bundle_identifier app_version build_number os_major os_minor", "invalid_app_fields")
    _nullable_choice(app["bundle_identifier"], ("com.ichart.recognitionstudy",))
    _nullable_version(app["app_version"])
    build = app["build_number"]
    need(build is None or (type(build) is str and re.fullmatch(r"[1-9][0-9]{0,8}", build)
                         is not None and int(build) >= 51), "invalid_build_number")
    for key in ("os_major", "os_minor"):
        v = app[key]
        need(v is None or (type(v) is int and 0 <= v <= 65535), "invalid_os_version")
    need(app["os_major"] is None or app["os_major"] >= 17, "unsupported_ipados")
    observation = observed["observation"]
    exact(observation, "source observed_at evidence_sha256", "invalid_observation_fields")
    _nullable_choice(observation["source"], ("device-info-metadata", "app-export-protocol"))
    _nullable_digest(observation["evidence_sha256"])
    has_observed_facts = model is not None or any(v is not None for v in app.values())
    if has_observed_facts or any(v is not None for v in observation.values()):
        need(all(v is not None for v in observation.values()), "observation_evidence_required")
        at = _time(observation["observed_at"], now)
        need(now - at <= MAX_OBSERVATION_AGE, "stale_device_observation")
    classification = observed["device_classification"]
    exact(classification, "value rule_version rule_sha256 evidence_sha256",
          "invalid_classification_fields")
    _nullable_choice(classification["value"], ("oldest-supported", "current-reference"))
    _nullable_version(classification["rule_version"])
    _nullable_digest(classification["rule_sha256"])
    _nullable_digest(classification["evidence_sha256"])
    if any(v is not None for v in classification.values()):
        need(all(v is not None for v in classification.values()) and model is not None
             and observation["evidence_sha256"] is not None, "classification_evidence_required")

    participant = value["participant_self_report"]
    exact(participant, "handedness pencil_experience recorded_at source", "invalid_self_report_fields")
    _nullable_choice(participant["handedness"], ("left", "right"))
    _nullable_choice(participant["pencil_experience"], ("novice", "experienced"))
    _nullable_choice(participant["source"], ("donor-self-report",))
    if any(v is not None for v in participant.values()):
        need(participant["source"] == "donor-self-report" and participant["recorded_at"] is not None,
             "self_report_source_required")
        _time(participant["recorded_at"], now)

    instructions = value["presented_instructions"]
    exact(instructions, "prompt_plan_version orientation chart_style pace size construction",
          "invalid_presented_instruction_fields")
    _nullable_version(instructions["prompt_plan_version"])
    for field, choices in {
        "orientation": ("portrait", "landscape"),
        "chart_style": ("simple-chord-sheet", "rhythm-section-sheet"),
        "pace": ("natural", "fast", "careful"), "size": ("small", "normal", "large"),
        "construction": ("root-first", "modifier-first", "mixed-or-retraced"),
    }.items():
        _nullable_choice(instructions[field], choices)
    pipeline = value["pipeline_evidence"]
    exact(pipeline, "capture_contract_version feature_schema_version recognition_pipeline_version "
          "evidence_sha256", "invalid_pipeline_fields")
    _nullable_choice(pipeline["capture_contract_version"], ("recognition-study-authorized-capture-v1",))
    for key in ("feature_schema_version", "recognition_pipeline_version"):
        _nullable_version(pipeline[key])
    _nullable_digest(pipeline["evidence_sha256"])
    if any(v is not None for v in pipeline.values()):
        need(pipeline["evidence_sha256"] is not None, "pipeline_evidence_required")
    later = value["later_admission_evidence"]
    exact(later, "leakage_check_version leakage_receipt_sha256 provenance_registry_version "
          "provenance_registry_sha256", "invalid_later_admission_fields")
    for version, receipt in (("leakage_check_version", "leakage_receipt_sha256"),
                             ("provenance_registry_version", "provenance_registry_sha256")):
        _nullable_version(later[version])
        _nullable_digest(later[receipt])
        need((later[version] is None) == (later[receipt] is None), "later_evidence_pair_required")
    return value


def metadata_gaps(value):
    """Names only; no participant IDs, labels, paths, or clearance decision."""
    gaps = []
    for group, content in (("app", value["observed"]["app"]),
                            ("observation", value["observed"]["observation"]),
                            ("device_classification", value["observed"]["device_classification"]),
                            ("participant_self_report", value["participant_self_report"]),
                            ("presented_instructions", value["presented_instructions"]),
                            ("pipeline_evidence", value["pipeline_evidence"])):
        gaps.extend(group + "." + key for key, item in content.items() if item is None)
    if value["observed"]["model_identifier"] is None:
        gaps.append("observed.model_identifier")
    return sorted(gaps)


def _read_private_json(path, expected_sha, *, windows_acl_reviewed=False, platform_name=None):
    path = Path(os.path.abspath(Path(path).expanduser()))
    try:
        fetch._no_symlinks(path)
        need(not fetch._cloud_path(path), "private_input_in_synced_folder")
        need(not any((p / ".git").exists() or (p / ".git").is_symlink()
                     for p in (path.parent, *path.parent.parents)), "private_input_in_repository")
        if (platform_name or os.name) == "nt":
            need(windows_acl_reviewed, "windows_private_acl_review_required")
        else:
            need(stat.S_IMODE(path.stat().st_mode) & 0o077 == 0,
                 "private_input_permissions_required")
            need(stat.S_IMODE(path.parent.stat().st_mode) & 0o077 == 0,
                 "private_parent_permissions_required")
            need(path.stat().st_uid == os.geteuid() and path.parent.stat().st_uid == os.geteuid(),
                 "private_input_owner_mismatch")
        data = review.read_private(path, MAX_BYTES)
        need(staging.sha(data) == digest(expected_sha), "private_input_hash_mismatch")
        return staging.parse_json(data)
    except (fetch.FetchError, review.ReviewError, staging.StagingError, OSError):
        raise ProvenanceError("private_input_refused") from None


def _receipt(value, session_bytes=None, *, session_sha256=None):
    gaps = metadata_gaps(value)
    return {"schema_version": RECEIPT_SCHEMA,
            "session_sha256": digest(session_sha256) if session_sha256 else staging.sha(session_bytes),
            "registry_sha256": value["registry_sha256"], "metadata_complete": not gaps,
            "validation_scope": "current-preflight-metadata-only",
            "observation_freshness_hours": 24,
            "missing_session_fields": gaps, "later_admission_evidence_is_not_qualification": True,
            "requires_live_consent_identity_and_collection_review": True, **LIMITS}


def publish(value, output_dir, *, windows_acl_reviewed=False):
    for key, expected in LIMITS.items():
        need(type(value.get(key)) is type(expected) and value.get(key) == expected,
             "authorization_or_eligibility_claim_forbidden")
    data = staging.json_bytes(value) + b"\n"
    receipt = _receipt(value, data)
    try:
        review._publish(output_dir, {"session-provenance.json": data,
            "provenance-receipt.json": staging.json_bytes(receipt) + b"\n",
            ".gitignore": b"*\n!.gitignore\n"}, windows_acl_reviewed)
    except (fetch.FetchError, review.ReviewError, OSError):
        raise ProvenanceError("private_output_refused") from None
    return receipt


class _Parser(argparse.ArgumentParser):
    def error(self, message):
        raise ProvenanceError("invalid_cli_arguments")


def parser():
    result = _Parser(description=__doc__)
    sub = result.add_subparsers(dest="command", required=True)
    for command in ("template", "prepare", "validate"):
        p = sub.add_parser(command)
        p.add_argument("--registry", required=True)
        p.add_argument("--registry-sha256", required=True)
        p.add_argument("--acknowledge-private-windows-acl", action="store_true")
        if command == "template":
            p.add_argument("--writer-id-hash", required=True)
            p.add_argument("--source-head", required=True)
        else:
            p.add_argument("--session", required=True)
            p.add_argument("--session-sha256", required=True)
        if command != "validate":
            p.add_argument("--output-dir", required=True)
    return result


def main(argv=None):
    try:
        args = parser().parse_args(argv)
        registry = _read_private_json(args.registry, args.registry_sha256,
            windows_acl_reviewed=args.acknowledge_private_windows_acl)
        registry_tool.validate_registry(registry)
        if args.command == "template":
            value = template(registry, args.registry_sha256, args.writer_id_hash, args.source_head)
        else:
            value = _read_private_json(args.session, args.session_sha256,
                windows_acl_reviewed=args.acknowledge_private_windows_acl)
            validate_session(value, registry, args.registry_sha256)
        receipt = (_receipt(value, session_sha256=args.session_sha256) if args.command == "validate"
                   else publish(value, args.output_dir,
                                windows_acl_reviewed=args.acknowledge_private_windows_acl))
        print(staging.json_bytes(receipt).decode())
        return 0
    except (ProvenanceError, registry_tool.RegistryError, OSError, ValueError, TypeError, KeyError):
        print("donor_session_provenance_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
