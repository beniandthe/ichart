#!/usr/bin/env python3
"""Private single-reviewer development data, never strict corpus ground truth.

One actual human review is sufficient for this explicitly limited development
lane. Exposure to prompts/model output is recorded, not concealed or forbidden.
Writer confirmation, fresh consent, permanent development reservation and exact
source bindings remain necessary. This offline tool cannot authenticate human
identity, server origin, permissions or physical-person alias reconciliation.
"""
from __future__ import annotations

import argparse
import base64
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import sys

import donor_session_provenance as provenance
import donor_writer_registry as registry_tool
import prepare_owner_experiment as owner
import review_capture_batch as review
import stage_capture_export as staging
from ichart_recognition_ml import features, study_import
from ichart_recognition_ml.models import output_contract
from ichart_recognition_ml.schema import FEATURE_SCHEMA

SCHEMA = "single-reviewer-study-development-v1"
REVIEW_SCHEMA = "single-reviewer-development-review-v1"
MANIFEST_NAME = "single-reviewer-development-manifest.json"
LABEL_SOURCE = "single-human-review-with-recorded-exposure"
LIMITS = dict(purpose="offline-single-reviewer-development-only", label_source=LABEL_SOURCE,
              reviewer_count=1, independent_human_reader_count=0,
              independent_ground_truth=False, strict_corpus_eligible=False,
              strict_eligibility=False, calibration_allowed=False,
              sealed_evaluation_allowed=False, independent_evaluation_allowed=False,
              shipping_allowed=False, promotion_allowed=False, ground_truth_frozen=False,
              eligibility=dict(staging.ELIGIBILITY), requires_separate_experimental_runner=True,
              reconcile_consent_before_each_use=True, authorization_is_point_in_time=True,
              reviewer_identity_authenticated_by_tool=False)


class DevelopmentError(ValueError):
    """Fixed content-free error code."""


def need(condition, code):
    if not condition:
        raise DevelopmentError(code)


def exact(value, fields):
    owner.exact(value, fields, "invalid_development_fields")


def _private(path, *, directory=False, windows_acl_reviewed=False):
    root = registry_tool._private_path(path, file=not directory,
                                      windows_acl_reviewed=windows_acl_reviewed)
    if directory:
        for item in root.rglob("*"):
            registry_tool._private_path(item, file=item.is_file(),
                                        windows_acl_reviewed=windows_acl_reviewed)
    return root


def _read(path, maximum, windows_acl_reviewed):
    return review.read_private(_private(path, windows_acl_reviewed=windows_acl_reviewed), maximum)


def _pinned(path, expected, windows_acl_reviewed):
    data = _read(path, staging.MAX_FILE, windows_acl_reviewed)
    need(staging.sha(data) == review.digest(expected), "private_input_hash_mismatch")
    return staging.parse_json(data), data


def source_bindings():
    modules = {"adapter": Path(__file__), "owner_source_reconciler": Path(owner.__file__),
               "review_validator": Path(review.__file__), "staging_validator": Path(staging.__file__),
               "registry_validator": Path(registry_tool.__file__),
               "provenance_validator": Path(provenance.__file__),
               "feature_encoder": Path(features.__file__), "packet_decoder": Path(study_import.__file__),
               "factor_contract": Path(output_contract.__file__)}
    return {key: staging.sha(path.read_bytes()) for key, path in modules.items()}


def validate_review(data, job, records, reviewer_id_hash, now):
    value = staging.parse_json(data)
    exact(value, "schema_version review_job_sha256 actor cards")
    need(value["schema_version"] == REVIEW_SCHEMA
         and value["review_job_sha256"] == staging.sha(staging.json_bytes(job)), "review_job_binding_mismatch")
    actor = value["actor"]
    exact(actor, "id_hash is_human music_literate is_capture_writer saw_prompt saw_model_predictions source recorded_at")
    need(review.digest(actor["id_hash"]) == review.digest(reviewer_id_hash)
         and actor["id_hash"] != records[0]["writer_id_hash"], "reviewer_binding_mismatch")
    need(actor["is_human"] is True and actor["music_literate"] is True
         and actor["is_capture_writer"] is False and actor["source"] == "local-person-entry",
         "actual_single_human_review_required")
    need(type(actor["saw_prompt"]) is bool and type(actor["saw_model_predictions"]) is bool,
         "actual_exposure_declarations_required")
    at = review.timestamp(actor["recorded_at"], now)
    snapshot = staging.time_value(records[0]["authorization_snapshot_at"])
    need(at >= snapshot, "review_predates_source")
    cards = value["cards"]
    need(type(cards) is list and len(cards) == len(job["cards"]), "missing_or_extra_review_cards")
    expected = {card["review_id"]: card for card in job["cards"]}
    seen = set()
    for card in cards:
        exact(card, "review_id source_row_sha256 packet_sha256 outcome canonical_label recorded_at")
        key = card["review_id"]
        need(type(key) is str and key in expected and key not in seen, "duplicate_or_unknown_review_card")
        seen.add(key)
        need(all(card[k] == expected[key][k] for k in ("source_row_sha256", "packet_sha256")),
             "review_source_binding_mismatch")
        need(card["outcome"] == "canonical-notation", "canonical_human_review_required")
        need(type(card["canonical_label"]) is str and 1 <= len(card["canonical_label"]) <= 64,
             "invalid_canonical_label")
        # Canonical parser validates the human answer; it is not replaced by
        # the displayed prompt and need not equal that prompt.
        owner.factor_targets(card["canonical_label"])
        need(snapshot <= review.timestamp(card["recorded_at"], now) <= at,
             "invalid_review_timestamp_order")
    return value


def _metadata(registry, session, registry_sha256, records, now):
    registry_tool.validate_registry(registry)
    writer = registry_tool.writer_for(registry, records[0]["writer_id_hash"])
    need(writer["split_role"] == "development", "writer_not_reserved_development")
    # This is historical preflight metadata, not a current-consent lease. Its
    # exact bytes were pinned; retain the original time anchor and unknowns.
    anchor = registry_tool.utc(session["created_at"])
    need(registry_tool.utc(writer["reserved_at"]) <= anchor, "session_precedes_writer_reservation")
    need(anchor <= now and anchor <= staging.time_value(records[0]["authorization_snapshot_at"]),
         "session_metadata_postdates_source")
    provenance.validate_session(session, registry, registry_sha256, now=anchor)
    need(session["writer_id_hash"] == writer["writer_id_hash"], "session_writer_mismatch")
    for record in records:
        need(record["writer_id_hash"] == writer["writer_id_hash"]
             and all(record[k] == writer[k] for k in ("consent_record_id", "consent_record_sha256"))
             and record["policy_presentation_sha256"] == writer["policy_presentation_sha256"],
             "registry_capture_authority_mismatch")
    return writer


def _validate_bindings(bindings, now):
    exact(bindings, "original_manifest_sha256 original_export_sha256 writer_review_sha256 review_job_sha256 capture_set_sha256 fresh_manifest_sha256 fresh_export_sha256 original_consent_event_watermark original_authorization_snapshot_at fresh_consent_event_watermark fresh_authorization_snapshot_at reviewer_review_sha256 reviewer_id_hash registry_sha256 session_sha256")
    for key, value in bindings.items():
        if key.endswith("sha256") or key == "reviewer_id_hash":
            review.digest(value)
    old, fresh = bindings["original_consent_event_watermark"], bindings["fresh_consent_event_watermark"]
    need(type(old) is int and type(fresh) is int and 0 < old <= fresh, "invalid_consent_watermarks")
    first = review.timestamp(bindings["original_authorization_snapshot_at"], now)
    last = review.timestamp(bindings["fresh_authorization_snapshot_at"], now)
    need(first <= last, "authorization_snapshot_rollback")


def verify_inputs(original_batch_dir, original_export, original_manifest_sha256,
                  capture_set_sha256, writer_review_path, writer_review_sha256,
                  reviewer_review_path, reviewer_review_sha256, fresh_batch_dir,
                  fresh_export, fresh_manifest_sha256, registry_path, registry_sha256,
                  session_path, session_sha256, *, reviewer_id_hash, expected_count=10,
                  acknowledge_single_reviewer_development_only=False,
                  windows_acl_reviewed=False, now=None):
    """Return records, packets, actual writer, actual reviewer and exact bindings.

    A trainer must call this with a NEW trusted fresh export before each use.
    This function does not execute a query or authenticate the supplied files.
    """
    now = now or datetime.now(timezone.utc)
    need(acknowledge_single_reviewer_development_only is True, "single_reviewer_scope_ack_required")
    for path in (original_batch_dir, fresh_batch_dir):
        _private(path, directory=True, windows_acl_reviewed=windows_acl_reviewed)
    for path in (original_export, writer_review_path, fresh_export):
        _private(path, windows_acl_reviewed=windows_acl_reviewed)
    records, packets, writer, _, _, bindings = owner.verify_inputs(
        original_batch_dir, original_export, original_manifest_sha256, capture_set_sha256,
        writer_review_path, writer_review_sha256, fresh_batch_dir, fresh_export,
        fresh_manifest_sha256, expected_count=expected_count,
        acknowledge_owner_confirmed_development_only=True, now=now)
    registry, _ = _pinned(registry_path, registry_sha256, windows_acl_reviewed)
    session, _ = _pinned(session_path, session_sha256, windows_acl_reviewed)
    _metadata(registry, session, registry_sha256, records, now)
    _, review_bytes = _pinned(reviewer_review_path, reviewer_review_sha256, windows_acl_reviewed)
    job = review.job_bindings(records, original_manifest_sha256, capture_set_sha256)
    reviewer = validate_review(review_bytes, job, records, reviewer_id_hash, now)
    bindings.update(reviewer_review_sha256=reviewer_review_sha256,
                    reviewer_id_hash=reviewer_id_hash, registry_sha256=registry_sha256,
                    session_sha256=session_sha256)
    _validate_bindings(bindings, now)
    return records, packets, writer, reviewer, bindings


def _protocol(bindings):
    return dict(schema_version=SCHEMA + "-protocol", limits=LIMITS,
                input_bindings=bindings, feature_schema=FEATURE_SCHEMA.as_dict(),
                output_contract_version=output_contract.OUTPUT_CONTRACT_VERSION,
                label_evidence="one human annotation with declared exposure; no independent ground truth",
                metadata_limit="historical pinned preflight sidecar; nulls are unresolved and hashes do not authenticate assertions",
                training_runner="separate single-reviewer runner required; owner-only and strict runners must refuse this schema")


def preparation_receipt(manifest, manifest_sha256):
    return dict(schema_version=SCHEMA, record_count=manifest["record_count"], writer_count=1,
                reviewer_count=1, independent_human_reader_count=0,
                strict_eligibility=False, strict_corpus_eligible=False,
                independent_ground_truth=False, training_job_performed=False,
                prepared_manifest_sha256=manifest_sha256,
                capture_set_sha256=manifest["input_bindings"]["capture_set_sha256"],
                reviewer_review_sha256=manifest["input_bindings"]["reviewer_review_sha256"],
                authorization_is_point_in_time=True, reconcile_consent_before_each_use=True)


def prepare(original_batch_dir, original_export, original_manifest_sha256, capture_set_sha256,
            writer_review_path, writer_review_sha256, reviewer_review_path, reviewer_review_sha256,
            fresh_batch_dir, fresh_export, fresh_manifest_sha256, registry_path, registry_sha256,
            session_path, session_sha256, output_dir, **kwargs):
    now = kwargs.get("now") or datetime.now(timezone.utc)
    acl = kwargs.get("windows_acl_reviewed", False)
    owner._no_overlap(output_dir, (original_batch_dir, original_export, writer_review_path,
        reviewer_review_path, fresh_batch_dir, fresh_export, registry_path, session_path))
    records, packets, writer, reviewer, bindings = verify_inputs(
        original_batch_dir, original_export, original_manifest_sha256, capture_set_sha256,
        writer_review_path, writer_review_sha256, reviewer_review_path, reviewer_review_sha256,
        fresh_batch_dir, fresh_export, fresh_manifest_sha256, registry_path, registry_sha256,
        session_path, session_sha256, **kwargs)
    files = {".gitignore": b"*\n!.gitignore\n"}
    for name, path, pin in (("writer-review.json", writer_review_path, writer_review_sha256),
        ("single-review.json", reviewer_review_path, reviewer_review_sha256),
        ("writer-registry.json", registry_path, registry_sha256),
        ("session-provenance.json", session_path, session_sha256)):
        _, files[name] = _pinned(path, pin, acl)
    files["original-records.jsonl"] = b"".join(staging.json_bytes(r) + b"\n" for r in records)
    job = review.job_bindings(records, original_manifest_sha256, capture_set_sha256)
    cards = {card["review_id"]: card for card in reviewer["cards"]}
    rows = []
    for record, binding in zip(records, job["cards"]):
        card = cards[binding["review_id"]]
        trajectory, raster = features.encode_feature_artifacts(
            study_import.decode_canonical_study_packet(packets[record["canonical_packet_file"]]))
        trajectory_bytes, raster_bytes = trajectory.to_bytes(), raster.to_bytes()
        owner._validate_feature_bytes(trajectory_bytes, raster_bytes)
        stem = binding["review_id"]
        files[stem + ".f32le"], files[stem + ".u8"] = trajectory_bytes, raster_bytes
        values, active = owner.factor_targets(card["canonical_label"])
        rows.append(dict(schema_version=SCHEMA, capture_id=record["capture_id"], review_id=stem,
            writer_id_hash=record["writer_id_hash"], split="development", canonical_label=card["canonical_label"],
            label_source=LABEL_SOURCE, factor_values=values, factor_active=active,
            trajectory=owner.feature_reference(stem + ".f32le", trajectory_bytes, "float32-le"),
            raster=owner.feature_reference(stem + ".u8", raster_bytes, "uint8-gray"),
            source_bindings={k: record[k] for k in ("source_row_sha256", "canonical_packet_sha256",
                "envelope_sha256", "signed_grant_sha256", "consent_record_id", "consent_record_sha256",
                "policy_presentation_sha256")}, reviewer_evidence=dict(actor=reviewer["actor"], card=card),
            observed_provenance=dict(client_app_context=record["client_app_context"],
                client_observed_surface=record["client_observed_surface"], session_sha256=session_sha256),
            limits=LIMITS))
    payload = b"".join(staging.json_bytes(r) + b"\n" for r in rows)
    files["development-records.jsonl"] = payload
    files["protocol.json"] = staging.json_bytes(_protocol(bindings)) + b"\n"
    manifest = dict(schema_version=SCHEMA, prepared_at=now.isoformat(), record_count=len(rows), writer_count=1,
        limits=LIMITS, input_bindings=bindings, implementation_sha256=source_bindings(),
        feature_schema=FEATURE_SCHEMA.as_dict(), output_contract_version=output_contract.OUTPUT_CONTRACT_VERSION,
        records_sha256=staging.sha(payload), files={name: owner.feature_reference(name, data, "private-artifact")
                                                 for name, data in sorted(files.items())})
    raw = staging.json_bytes(manifest) + b"\n"
    receipt = preparation_receipt(manifest, staging.sha(raw))
    files[MANIFEST_NAME] = raw
    files["preparation-receipt.json"] = staging.json_bytes(receipt) + b"\n"
    review._publish(output_dir, files, acl)
    return receipt


def validate_prepared(prepared_dir, expected_manifest_sha256, *, now=None, windows_acl_reviewed=False):
    """Integrity readback for a separate runner; never continuing authorization."""
    now = now or datetime.now(timezone.utc)
    root = _private(prepared_dir, directory=True, windows_acl_reviewed=windows_acl_reviewed)
    manifest, _ = _pinned(root / MANIFEST_NAME, expected_manifest_sha256, windows_acl_reviewed)
    exact(manifest, "schema_version prepared_at record_count writer_count limits input_bindings implementation_sha256 feature_schema output_contract_version records_sha256 files")
    need(manifest["schema_version"] == SCHEMA and type(manifest["record_count"]) is int
         and 1 <= manifest["record_count"] <= 10 and type(manifest["writer_count"]) is int
         and manifest["writer_count"] == 1, "invalid_development_manifest")
    need(owner.canonical_equal(manifest["limits"], LIMITS)
         and owner.canonical_equal(manifest["implementation_sha256"], source_bindings())
         and owner.canonical_equal(manifest["feature_schema"], FEATURE_SCHEMA.as_dict())
         and manifest["output_contract_version"] == output_contract.OUTPUT_CONTRACT_VERSION,
         "development_contract_changed")
    review.timestamp(manifest["prepared_at"], now)
    bindings = manifest["input_bindings"]
    _validate_bindings(bindings, now)
    entries, cached = manifest["files"], {}
    need(type(entries) is dict and len(entries) == manifest["record_count"] * 2 + 8, "invalid_development_file_count")
    for name, binding in entries.items():
        need(type(name) is str and Path(name).name == name and name not in ("", ".", "..")
             and "/" not in name and "\\" not in name, "unsafe_development_path")
        exact(binding, "relative_path sha256 byte_count encoding")
        need(binding["relative_path"] == name and binding["encoding"] == "private-artifact"
             and type(binding["byte_count"]) is int and 0 <= binding["byte_count"] <= staging.MAX_FILE,
             "invalid_development_file_binding")
        data = _read(root / name, binding["byte_count"], windows_acl_reviewed)
        need(len(data) == binding["byte_count"] and staging.sha(data) == review.digest(binding["sha256"]),
             "development_file_hash_mismatch")
        cached[name] = data
    need({p.name for p in root.iterdir()} == set(entries) | {MANIFEST_NAME, "preparation-receipt.json"},
         "development_extra_or_missing_files")
    need(owner.canonical_equal(staging.parse_json(cached["protocol.json"]), _protocol(bindings)),
         "development_protocol_changed")
    originals = [staging.parse_json(line) for line in cached["original-records.jsonl"].splitlines()]
    need(len(originals) == manifest["record_count"] and len({r["writer_id_hash"] for r in originals}) == 1,
         "development_source_count_mismatch")
    need(len({r["capture_id"] for r in originals}) == len(originals)
         and [r["capture_id"] for r in originals] == sorted(r["capture_id"] for r in originals)
         and all(r["authorization_snapshot_at"] == bindings["original_authorization_snapshot_at"]
                 and r["schema_version"] == staging.VERSION
                 and owner.canonical_equal(r["eligibility"], staging.ELIGIBILITY)
                 and r["split_assignment"] is None for r in originals), "development_original_scope_changed")
    immutable = ("capture_id", "canonical_packet_sha256", "envelope_sha256", "signed_grant_sha256")
    need(staging.sha(staging.json_bytes([{k: r[k] for k in immutable} for r in originals]))
         == bindings["capture_set_sha256"], "development_capture_set_changed")
    job = review.job_bindings(originals, bindings["original_manifest_sha256"], bindings["capture_set_sha256"])
    need(staging.sha(staging.json_bytes(job)) == bindings["review_job_sha256"], "development_job_changed")
    for name, key in (("writer-review.json", "writer_review_sha256"), ("single-review.json", "reviewer_review_sha256"),
                      ("writer-registry.json", "registry_sha256"), ("session-provenance.json", "session_sha256")):
        need(staging.sha(cached[name]) == review.digest(bindings[key]), "development_evidence_hash_mismatch")
    writer = review.validate_sidecar(cached["writer-review.json"], job, originals, now)
    need(writer["role"] == "writer", "writer_confirmation_missing")
    need(all(writer["participant"][key] is not None for key in ("handedness", "pencil_experience")),
         "participant_facts_missing")
    reviewer = validate_review(cached["single-review.json"], job, originals, bindings["reviewer_id_hash"], now)
    registry, session = (staging.parse_json(cached[name]) for name in ("writer-registry.json", "session-provenance.json"))
    _metadata(registry, session, bindings["registry_sha256"], originals, now)
    rows_raw = cached["development-records.jsonl"]
    need(staging.sha(rows_raw) == manifest["records_sha256"], "development_records_hash_mismatch")
    rows = [staging.parse_json(line) for line in rows_raw.splitlines()]
    need(len(rows) == len(originals), "development_row_count_mismatch")
    actual_cards = {card["review_id"]: card for card in reviewer["cards"]}
    writer_cards = {card["review_id"]: card for card in writer["cards"]}
    feature_names, seen = set(), set()
    for row, record, binding in zip(rows, originals, job["cards"]):
        exact(row, "schema_version capture_id review_id writer_id_hash split canonical_label label_source factor_values factor_active trajectory raster source_bindings reviewer_evidence observed_provenance limits")
        key = binding["review_id"]
        card, assertion = actual_cards[key], writer_cards[key]
        need(row["schema_version"] == SCHEMA and row["split"] == "development"
             and row["label_source"] == LABEL_SOURCE and owner.canonical_equal(row["limits"], LIMITS)
             and row["capture_id"] == record["capture_id"] and row["review_id"] == key
             and row["writer_id_hash"] == record["writer_id_hash"] and row["capture_id"] not in seen,
             "development_row_binding_changed")
        seen.add(row["capture_id"])
        need(assertion["own_handwriting"] is True and assertion["prompt_matches"] is True
             and assertion["outcome"] == "canonical-notation"
             and assertion["canonical_label"] == record["prompted_intent"]["displayText"],
             "writer_confirmation_changed")
        need(row["canonical_label"] == card["canonical_label"]
             and owner.canonical_equal(row["reviewer_evidence"], dict(actor=reviewer["actor"], card=card)),
             "single_reviewer_label_changed")
        values, active = owner.factor_targets(row["canonical_label"])
        need(owner.canonical_equal(row["factor_values"], values) and owner.canonical_equal(row["factor_active"], active),
             "development_targets_changed")
        need(row["source_bindings"] == {k: record[k] for k in ("source_row_sha256", "canonical_packet_sha256",
             "envelope_sha256", "signed_grant_sha256", "consent_record_id", "consent_record_sha256",
             "policy_presentation_sha256")}, "development_source_binding_changed")
        need(row["observed_provenance"] == dict(client_app_context=record["client_app_context"],
             client_observed_surface=record["client_observed_surface"], session_sha256=bindings["session_sha256"]),
             "development_provenance_changed")
        for kind, suffix, encoding in (("trajectory", ".f32le", "float32-le"), ("raster", ".u8", "uint8-gray")):
            name = key + suffix
            need(name in cached and name not in feature_names
                 and owner.canonical_equal(row[kind], owner.feature_reference(name, cached[name], encoding)),
                 "development_feature_binding_changed")
            feature_names.add(name)
        owner._validate_feature_bytes(cached[key + ".f32le"], cached[key + ".u8"])
    need(set(entries) == feature_names | {".gitignore", "writer-review.json", "single-review.json",
         "writer-registry.json", "session-provenance.json", "original-records.jsonl", "protocol.json",
         "development-records.jsonl"}, "development_file_scope_changed")
    receipt, _ = registry_tool.read_json_private(root / "preparation-receipt.json", windows_acl_reviewed=windows_acl_reviewed)
    need(owner.canonical_equal(receipt, preparation_receipt(manifest, expected_manifest_sha256)), "development_receipt_changed")
    return manifest, rows, {name: cached[name] for name in feature_names}


def prepare_review_form(batch_dir, export_path, manifest_sha256, capture_set_sha256, output_dir,
                        *, windows_acl_reviewed=False):
    """Ink-only local form; declarations record prior exposure honestly."""
    _private(batch_dir, directory=True, windows_acl_reviewed=windows_acl_reviewed)
    _private(export_path, windows_acl_reviewed=windows_acl_reviewed)
    owner._no_overlap(output_dir, (batch_dir, export_path))
    records, packets, _ = review.verify_batch(batch_dir, export_path, manifest_sha256, capture_set_sha256)
    job = review.job_bindings(records, manifest_sha256, capture_set_sha256)
    cards = [dict(binding, geometry=review._display_geometry(study_import.decode_canonical_study_packet(
        packets[record["canonical_packet_file"]]))) for binding, record in zip(job["cards"], records)]
    payload = json.dumps(dict(schema=REVIEW_SCHEMA, job=staging.sha(staging.json_bytes(job)), cards=cards),
                         separators=(",", ":")).replace("<", "\\u003c")
    script = _FORM_SCRIPT.replace("PAYLOAD", payload)
    script_hash = base64.b64encode(hashlib.sha256(script.encode()).digest()).decode()
    page = f'''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'sha256-{script_hash}'; style-src 'unsafe-inline'; connect-src 'none'; img-src 'none'; base-uri 'none'; form-action 'none'">
<title>Single-reviewer development annotations</title><style>body{{font:18px system-ui;max-width:900px;margin:auto;padding:24px}}label{{display:block;margin:16px 0}}input,select,button{{font:inherit;padding:10px}}svg{{width:100%;border:1px solid #bbb}}section{{margin:28px 0}}</style>
<h1>Review handwriting for development</h1><p>One actual human review is sufficient for this development path. Use canonical chord symbols, for example C△7 or Dø7. Record uncertainty instead of guessing. Save each card, then export privately. This is not independent benchmark ground truth.</p>
<label>Stable private reviewer ID <input id="actor" maxlength="64" autocomplete="off"></label>
<label><input id="human" type="checkbox"> I personally reviewed these cards and can read chord notation; I did not write them.</label>
<label>Have you seen the intended prompts? <select id="prompt"><option value="">Choose honestly</option><option value="yes">Yes</option><option value="no">No</option></select></label>
<label>Have you seen model predictions for these cards? <select id="model"><option value="">Choose honestly</option><option value="yes">Yes</option><option value="no">No</option></select></label>
<div id="cards"></div><p>Configure the browser to ask where to save and choose the protected private review directory. Do not use an unverified Downloads/cloud location.</p>
<label><input id="private" type="checkbox"> I can save this export in the protected private review directory.</label>
<button id="export">Export single review</button><p id="status" role="status"></p><script>{script}</script></html>'''
    files = {"single-review.html": page.encode(), "review-job.json": staging.json_bytes(job) + b"\n", ".gitignore": b"*\n!.gitignore\n"}
    receipt = dict(schema_version=REVIEW_SCHEMA, record_count=len(records), review_job_sha256=staging.sha(staging.json_bytes(job)),
                   review_performed=False, strict_eligibility=False, independent_human_reader_count=0,
                   files={name: staging.sha(data) for name, data in files.items()})
    files["review-form-receipt.json"] = staging.json_bytes(receipt) + b"\n"
    review._publish(output_dir, files, windows_acl_reviewed)
    return receipt


_FORM_SCRIPT = r"""'use strict';const p=PAYLOAD,$=id=>document.getElementById(id),answers=[];
const el=(tag,text)=>{const e=document.createElement(tag);e.textContent=text;return e;};
p.cards.forEach((c,i)=>{const s=el('section','');s.append(el('h2','Card '+(i+1)));const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 800 420');svg.setAttribute('aria-label','Captured ink for card '+(i+1));c.geometry.forEach(g=>{const x=document.createElementNS(svg.namespaceURI,'path');x.setAttribute('d',g.path);x.setAttribute('fill','none');x.setAttribute('stroke','#111');x.setAttribute('stroke-width','3');svg.append(x);});s.append(svg);
const label=el('input','');label.maxLength=64;label.placeholder='Canonical chord symbol';label.setAttribute('aria-label','Canonical chord for card '+(i+1));const outcome=el('select','');[['','Not reviewed'],['canonical-notation','Readable chord'],['uncertain','Uncertain / exclude from preparation']].forEach(([v,t])=>{const o=el('option',t);o.value=v;outcome.append(o);});const save=el('button','Save card'),status=el('p','Not saved');save.onclick=()=>{if(!outcome.value||(outcome.value==='canonical-notation'&&!label.value.trim())){answers[i]=null;status.textContent='Choose a review outcome and supply a label only for a readable chord.';return;}answers[i]={review_id:c.review_id,source_row_sha256:c.source_row_sha256,packet_sha256:c.packet_sha256,outcome:outcome.value==='uncertain'?'human-ambiguous':'canonical-notation',canonical_label:outcome.value==='canonical-notation'?label.value.trim():null,recorded_at:new Date().toISOString()};status.textContent=outcome.value==='uncertain'?'Uncertainty saved; this card cannot be prepared for training. Export to retain the review.':'Saved in this page; export to retain.';};[label,outcome].forEach(e=>e.oninput=()=>{answers[i]=null;status.textContent='Changed; save again.';});s.append(label,outcome,save,status);$('cards').append(s);});
$('export').onclick=()=>{if(!/^[0-9a-f]{64}$/.test($('actor').value.trim())||!$('human').checked||!$('private').checked||!$('prompt').value||!$('model').value){$('status').textContent='Complete the real reviewer/exposure and private-save declarations.';return;}if(answers.filter(Boolean).length!==p.cards.length){$('status').textContent='Some cards have not been reviewed. Save a readable or uncertain outcome for each card before exporting.';return;}const doc={schema_version:p.schema,review_job_sha256:p.job,actor:{id_hash:$('actor').value.trim(),is_human:true,music_literate:true,is_capture_writer:false,saw_prompt:$('prompt').value==='yes',saw_model_predictions:$('model').value==='yes',source:'local-person-entry',recorded_at:new Date().toISOString()},cards:answers};const u=URL.createObjectURL(new Blob([JSON.stringify(doc,null,2)+'\n'],{type:'application/json'}));const a=el('a','');a.href=u;a.download='single-reviewer-development-review.json';a.click();setTimeout(()=>URL.revokeObjectURL(u),1000);$('status').textContent='Choose the protected private directory. The coordinator validates this export; no training or eligibility is granted by this page.';};
window.addEventListener('beforeunload',e=>{e.preventDefault();e.returnValue='Export your review before leaving.';});"""


class _Parser(argparse.ArgumentParser):
    def error(self, message):
        raise DevelopmentError("invalid_cli_arguments")


def parser():
    root = _Parser(description=__doc__)
    actions = root.add_subparsers(dest="action", required=True)
    form = actions.add_parser("review-form")
    for name in ("batch-dir", "export-path", "manifest-sha256", "capture-set-sha256", "output-dir"):
        form.add_argument("--" + name, required=True)
    validate = actions.add_parser("validate")
    validate.add_argument("--prepared-dir", required=True)
    validate.add_argument("--manifest-sha256", required=True)
    prepare_args = actions.add_parser("prepare")
    for name in ("original-batch-dir", "original-export", "original-manifest-sha256", "capture-set-sha256",
        "writer-review-path", "writer-review-sha256", "reviewer-review-path", "reviewer-review-sha256",
        "fresh-batch-dir", "fresh-export", "fresh-manifest-sha256", "registry-path", "registry-sha256",
        "session-path", "session-sha256", "output-dir", "reviewer-id-hash"):
        prepare_args.add_argument("--" + name, required=True)
    prepare_args.add_argument("--expected-count", type=int, default=10)
    prepare_args.add_argument("--acknowledge-single-reviewer-development-only", action="store_true")
    for action in (form, validate, prepare_args):
        action.add_argument("--acknowledge-private-windows-acl", action="store_true")
    return root


def main(argv=None):
    try:
        args = vars(parser().parse_args(argv))
        action = args.pop("action")
        args["windows_acl_reviewed"] = args.pop("acknowledge_private_windows_acl")
        if action == "review-form":
            result = prepare_review_form(**args)
        elif action == "prepare":
            result = prepare(**args)
        else:
            manifest, _, _ = validate_prepared(args["prepared_dir"], args["manifest_sha256"],
                                               windows_acl_reviewed=args["windows_acl_reviewed"])
            result = preparation_receipt(manifest, args["manifest_sha256"])
        print(staging.json_bytes(result).decode())
        return 0
    except (DevelopmentError, owner.ExperimentError, review.ReviewError, staging.StagingError,
            registry_tool.RegistryError, provenance.ProvenanceError, OSError, ValueError, TypeError, KeyError):
        print("single_reviewer_development_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
