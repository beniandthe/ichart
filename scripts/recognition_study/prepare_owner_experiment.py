#!/usr/bin/env python3
"""Prepare a private owner-confirmed development experiment, never CorpusRecord.

This offline adapter binds real participant assertions to the original captures
and a separately trusted fresh export. It does not obtain live authority, train,
evaluate, calibrate, export a model, or qualify independent ground truth.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import json
import math
import os
from pathlib import Path
import struct
import sys

import review_capture_batch as review
import stage_capture_export as staging
from ichart_recognition_ml import features, study_import, chord_notation
from ichart_recognition_ml import contracts
from ichart_recognition_ml.models import output_contract
from ichart_recognition_ml.schema import FEATURE_SCHEMA

SCHEMA = "owner-confirmed-study-development-v1"
PROTOCOL = "owner-confirmed-study-development-protocol-v1"
MANIFEST_NAME = "owner-experiment-manifest.json"
MAX_FRESH_AGE = timedelta(minutes=15)
MAX_FUTURE_SKEW = timedelta(minutes=5)
LABEL_SOURCE = "participant-confirmed-intent-with-self-assessed-match"
LIMITS = dict(purpose="offline-single-writer-owner-confirmed-development-only",
              label_source=LABEL_SOURCE, independent_ground_truth=False,
              human_reader_count=0, strict_corpus_eligible=False,
              calibration_allowed=False, sealed_evaluation_allowed=False,
              independent_evaluation_allowed=False, shipping_allowed=False,
              promotion_allowed=False, ground_truth_frozen=False,
              eligibility=dict(staging.ELIGIBILITY),
              requires_separate_experimental_runner=True,
              reconcile_consent_before_each_use=True,
              authorization_is_point_in_time=True)


class ExperimentError(ValueError):
    """Fixed content-free error code; never a raw label, identity or path."""


def need(condition, code):
    if not condition:
        raise ExperimentError(code)


def exact(value, fields, code):
    need(isinstance(value, dict) and set(value) == set(fields.split()), code)


def canonical_equal(left, right):
    # Unlike Python equality this distinguishes 0 from false, among other types.
    return staging.json_bytes(left) == staging.json_bytes(right)


def source_bindings():
    modules = {"adapter": Path(__file__), "review_validator": Path(review.__file__),
               "staging_validator": Path(staging.__file__), "packet_decoder": Path(study_import.__file__),
               "feature_encoder": Path(features.__file__), "chord_parser": Path(chord_notation.__file__),
               "factor_contract": Path(output_contract.__file__)}
    return {name: staging.sha(path.read_bytes()) for name, path in modules.items()}


def factor_targets(label):
    targets = output_contract.factorize_canonical_label(label)
    values = {key: [int(item) for item in value] if isinstance(value, tuple) else value
              for key, value in targets.values.items()}
    active = dict(targets.active)
    # Ten positive owner assertions supply no no-read/acceptance supervision.
    active["validity"] = False
    active["kind"] = False
    need(any(active.values()), "no_conditional_identity_supervision")
    return values, active


def verify_inputs(original_batch_dir, original_export, original_manifest_sha256,
                  capture_set_sha256, writer_review_path, writer_review_sha256,
                  fresh_batch_dir, fresh_export, fresh_manifest_sha256, *,
                  expected_count=10, acknowledge_owner_confirmed_development_only=False,
                  now=None):
    """Read-only source and current-snapshot preflight for preparation or a fit.

    Caller must anchor both export manifests to its own trusted DB fetch receipts.
    This function performs no network call and cannot authenticate an arbitrary
    JSON file merely because its author supplies a matching hash.
    """
    now = now or datetime.now(timezone.utc)
    need(acknowledge_owner_confirmed_development_only is True, "owner_development_scope_acknowledgement_required")
    need(type(expected_count) is int and 1 <= expected_count <= 10, "invalid_expected_count")
    original, packets, old_manifest = review.verify_batch(
        original_batch_dir, original_export, original_manifest_sha256, capture_set_sha256)
    need(len(original) == expected_count and len({r["writer_id_hash"] for r in original}) == 1,
         "original_count_or_writer_mismatch")
    need(canonical_equal(old_manifest["eligibility"], staging.ELIGIBILITY), "strict_eligibility_must_stay_false")
    review_bytes = review.read_private(writer_review_path, review.MAX_REVIEW_BYTES)
    need(staging.sha(review_bytes) == review.digest(writer_review_sha256), "writer_review_hash_mismatch")
    job = review.job_bindings(original, original_manifest_sha256, capture_set_sha256)
    writer = review.validate_sidecar(review_bytes, job, original, now)
    need(writer["role"] == "writer", "actual_writer_review_required")
    need(all(writer["participant"][key] is not None for key in ("handedness", "pencil_experience")),
         "participant_facts_missing")
    by_review = {card["review_id"]: card for card in writer["cards"]}
    for binding, record in zip(job["cards"], original):
        card = by_review[binding["review_id"]]
        need(card["outcome"] == "canonical-notation" and card["own_handwriting"] is True
             and card["prompt_matches"] is True, "complete_owner_confirmations_required")
        need(card["canonical_label"] == record["prompted_intent"]["displayText"],
             "owner_label_must_match_signed_prompt")
        factor_targets(card["canonical_label"])
    fresh, _, fresh_manifest = review.verify_batch(
        fresh_batch_dir, fresh_export, fresh_manifest_sha256, capture_set_sha256)
    checked_at = staging.time_value(fresh_manifest["authorization_snapshot_at"])
    need(now - MAX_FRESH_AGE <= checked_at <= now + MAX_FUTURE_SKEW, "fresh_authorization_snapshot_stale_or_future")
    need(canonical_equal(fresh_manifest["eligibility"], staging.ELIGIBILITY), "strict_eligibility_must_stay_false")
    need(fresh_manifest["consent_event_watermark"] >= old_manifest["consent_event_watermark"],
         "consent_watermark_rollback")
    # Recheck received/active/withdrawal/deletion/retention and grant/policy
    # bindings at NOW, rather than only at the historical staging snapshot.
    fresh_bytes = review.read_private(fresh_export, staging.MAX_FILE)
    need(staging.sha(fresh_bytes) == fresh_manifest["input_export_sha256"], "fresh_export_changed_during_verification")
    validated_fresh = {}
    for line in fresh_bytes.splitlines():
        try:
            record, _ = staging.validate_row(staging.parse_json(line), now)
        except (staging.StagingError, KeyError, TypeError, ValueError):
            raise ExperimentError("fresh_current_authorization_invalid") from None
        need(record["capture_id"] not in validated_fresh, "duplicate_fresh_capture")
        validated_fresh[record["capture_id"]] = record
    original_by_id = {r["capture_id"]: r for r in original}
    need(set(validated_fresh) == set(original_by_id) and len(fresh) == expected_count,
         "fresh_capture_set_mismatch")
    immutable = ("capture_id", "canonical_packet_sha256", "envelope_sha256", "signed_grant_sha256",
                 "writer_id_hash", "consent_record_id", "consent_record_sha256", "policy_presentation_sha256")
    for capture_id, old in original_by_id.items():
        current = validated_fresh[capture_id]
        need(all(current[key] == old[key] for key in immutable), "fresh_identity_or_authority_binding_changed")
        need(current["consent_latest_event_epoch"] >= old["consent_latest_event_epoch"], "consent_epoch_rollback")
    bindings = dict(original_manifest_sha256=original_manifest_sha256,
                    original_export_sha256=old_manifest["input_export_sha256"],
                    writer_review_sha256=writer_review_sha256,
                    review_job_sha256=staging.sha(staging.json_bytes(job)),
                    capture_set_sha256=capture_set_sha256,
                    fresh_manifest_sha256=fresh_manifest_sha256,
                    fresh_export_sha256=fresh_manifest["input_export_sha256"],
                    original_consent_event_watermark=old_manifest["consent_event_watermark"],
                    original_authorization_snapshot_at=old_manifest["authorization_snapshot_at"],
                    fresh_consent_event_watermark=fresh_manifest["consent_event_watermark"],
                    fresh_authorization_snapshot_at=fresh_manifest["authorization_snapshot_at"])
    return original, packets, writer, old_manifest, fresh_manifest, bindings


def protocol_for(bindings):
    return dict(schema_version=PROTOCOL, experiment_schema_version=SCHEMA,
                limits=dict(LIMITS), input_bindings=bindings,
                feature_schema=FEATURE_SCHEMA.as_dict(),
                output_contract_version=output_contract.OUTPUT_CONTRACT_VERSION,
                factor_supervision_policy="conditional-identity-only-v1",
                fit_evidence_limit="in-sample-owner-assertion-research; no generalization or calibrated trust claim",
                writer_mapping_limit="single source writer forced development; external alias registry required before any corpus mixing",
                unknown_collection_fields=["device_performance_class", "recognition_pipeline_version", "leakage_check_version"])


def feature_reference(name, data, encoding):
    return dict(relative_path=name, sha256=staging.sha(data), byte_count=len(data), encoding=encoding)


def preparation_receipt(manifest, manifest_sha256):
    bindings = manifest["input_bindings"]
    return dict(schema_version=SCHEMA, owner_confirmed_development_prepared=True,
                record_count=manifest["record_count"], writer_count=1, human_reader_count=0,
                independent_ground_truth=False, strict_corpus_eligible=False,
                eligibility=dict(staging.ELIGIBILITY), training_job_performed=False,
                prepared_manifest_sha256=manifest_sha256,
                capture_set_sha256=bindings["capture_set_sha256"],
                writer_review_sha256=bindings["writer_review_sha256"],
                fresh_authorization_snapshot_at=bindings["fresh_authorization_snapshot_at"],
                authorization_is_point_in_time=True, reconcile_consent_before_each_use=True)


def _validate_feature_bytes(trajectory, raster):
    need(len(trajectory) == FEATURE_SCHEMA.trajectory_byte_count
         and len(raster) == FEATURE_SCHEMA.raster_byte_count, "experimental_feature_size_mismatch")
    need(all(math.isfinite(value[0]) for value in struct.iter_unpack("<f", trajectory)), "nonfinite_experimental_features")
    try:
        contracts._validate_trajectory_contract(trajectory, "experimental.trajectory")
        contracts._validate_raster_contract(raster, "experimental.raster")
    except contracts.ContractError:
        raise ExperimentError("experimental_feature_contract_invalid") from None


def _no_overlap(output_dir, input_paths):
    output = Path(os.path.abspath(Path(output_dir).expanduser()))
    for value in input_paths:
        path = Path(os.path.abspath(Path(value).expanduser()))
        need(output != path and output not in path.parents and path not in output.parents,
             "output_overlaps_private_source")


def prepare(original_batch_dir, original_export, original_manifest_sha256, capture_set_sha256,
            writer_review_path, writer_review_sha256, fresh_batch_dir, fresh_export,
            fresh_manifest_sha256, output_dir, *, expected_count=10,
            acknowledge_owner_confirmed_development_only=False,
            windows_acl_reviewed=False, now=None):
    now = now or datetime.now(timezone.utc)
    _no_overlap(output_dir, (original_batch_dir, original_export, writer_review_path, fresh_batch_dir, fresh_export))
    records, packets, writer, _, _, bindings = verify_inputs(
        original_batch_dir, original_export, original_manifest_sha256, capture_set_sha256,
        writer_review_path, writer_review_sha256, fresh_batch_dir, fresh_export, fresh_manifest_sha256,
        expected_count=expected_count,
        acknowledge_owner_confirmed_development_only=acknowledge_owner_confirmed_development_only, now=now)
    job = review.job_bindings(records, original_manifest_sha256, capture_set_sha256)
    owner_cards = {card["review_id"]: card for card in writer["cards"]}
    writer_source_bytes = review.read_private(writer_review_path, review.MAX_REVIEW_BYTES)
    need(staging.sha(writer_source_bytes) == writer_review_sha256, "writer_review_changed_during_preparation")
    files, rows = {".gitignore": b"*\n!.gitignore\n", "writer-review.json": writer_source_bytes}, []
    for record, binding in zip(records, job["cards"]):
        card = owner_cards[binding["review_id"]]
        strokes = study_import.decode_canonical_study_packet(packets[record["canonical_packet_file"]])
        trajectory, raster = features.encode_feature_artifacts(strokes)
        trajectory_bytes, raster_bytes = trajectory.to_bytes(), raster.to_bytes()
        _validate_feature_bytes(trajectory_bytes, raster_bytes)
        stem = binding["review_id"]
        trajectory_name, raster_name = stem + ".f32le", stem + ".u8"
        files[trajectory_name], files[raster_name] = trajectory_bytes, raster_bytes
        values, active = factor_targets(card["canonical_label"])
        rows.append(dict(schema_version=SCHEMA, capture_id=record["capture_id"], review_id=stem,
                         writer_id_hash=record["writer_id_hash"], split="development",
                         canonical_label=card["canonical_label"], label_source=LABEL_SOURCE,
                         factor_values=values, factor_active=active,
                         trajectory=feature_reference(trajectory_name, trajectory_bytes, "float32-le"),
                         raster=feature_reference(raster_name, raster_bytes, "uint8-gray"),
                         source_bindings={key: record[key] for key in (
                             "source_row_sha256", "canonical_packet_sha256", "envelope_sha256", "signed_grant_sha256",
                             "consent_record_id", "consent_record_sha256", "policy_presentation_sha256")},
                         writer_evidence=dict(actor=writer["actor"], participant=writer["participant"], card=card),
                         observed_provenance=dict(client_app_context=record["client_app_context"],
                             client_observed_surface=record["client_observed_surface"],
                             device_performance_class=None, recognition_pipeline_version=None,
                             leakage_check_version=None), limits=dict(LIMITS)))
    rows_bytes = b"".join(staging.json_bytes(row) + b"\n" for row in rows)
    files["experiment-records.jsonl"] = rows_bytes
    files["protocol.json"] = staging.json_bytes(protocol_for(bindings)) + b"\n"
    manifest = dict(schema_version=SCHEMA, prepared_at=now.isoformat(),
                    owner_confirmed_development_prepared=True, record_count=len(rows), writer_count=1,
                    input_bindings=bindings, limits=dict(LIMITS),
                    feature_schema=FEATURE_SCHEMA.as_dict(),
                    output_contract_version=output_contract.OUTPUT_CONTRACT_VERSION,
                    implementation_sha256=source_bindings(), records_sha256=staging.sha(rows_bytes),
                    files={name: feature_reference(name, data, "private-artifact")
                           for name, data in sorted(files.items())})
    manifest_bytes = staging.json_bytes(manifest) + b"\n"
    receipt = preparation_receipt(manifest, staging.sha(manifest_bytes))
    files[MANIFEST_NAME] = manifest_bytes
    files["preparation-receipt.json"] = staging.json_bytes(receipt) + b"\n"
    review._publish(output_dir, files, windows_acl_reviewed)
    return receipt


def validate_prepared(prepared_dir, expected_manifest_sha256, *, now=None, windows_acl_reviewed=False):
    """Return manifest, rows and cached features after integrity validation only.

    The experimental runner must separately call verify_inputs with a NEW fresh
    export before fitting/resuming. This readback never grants a consent lease.
    """
    root = Path(os.path.abspath(Path(prepared_dir).expanduser()))
    raw = review.read_private(root / MANIFEST_NAME, review.MAX_REVIEW_BYTES)
    need(staging.sha(raw) == review.digest(expected_manifest_sha256), "prepared_manifest_hash_mismatch")
    manifest = review._json(raw)
    exact(manifest, "schema_version prepared_at owner_confirmed_development_prepared record_count writer_count input_bindings limits feature_schema output_contract_version implementation_sha256 records_sha256 files", "invalid_experimental_manifest")
    need(manifest["schema_version"] == SCHEMA and manifest["owner_confirmed_development_prepared"] is True,
         "experimental_schema_or_scope_mismatch")
    need(type(manifest["record_count"]) is int and 1 <= manifest["record_count"] <= 10
         and type(manifest["writer_count"]) is int and manifest["writer_count"] == 1, "invalid_experimental_counts")
    need(canonical_equal(manifest["limits"], LIMITS), "experimental_limits_changed")
    need(canonical_equal(manifest["feature_schema"], FEATURE_SCHEMA.as_dict())
         and manifest["output_contract_version"] == output_contract.OUTPUT_CONTRACT_VERSION,
         "experimental_feature_or_output_version_mismatch")
    need(canonical_equal(manifest["implementation_sha256"], source_bindings()), "experimental_source_version_mismatch")
    review.timestamp(manifest["prepared_at"], now or datetime.now(timezone.utc))
    bindings = manifest["input_bindings"]
    exact(bindings, "original_manifest_sha256 original_export_sha256 writer_review_sha256 review_job_sha256 capture_set_sha256 fresh_manifest_sha256 fresh_export_sha256 original_consent_event_watermark original_authorization_snapshot_at fresh_consent_event_watermark fresh_authorization_snapshot_at", "invalid_experimental_input_bindings")
    for key, value in bindings.items():
        if key.endswith("sha256"):
            review.digest(value)
    need(type(bindings["original_consent_event_watermark"]) is int
         and type(bindings["fresh_consent_event_watermark"]) is int
         and 0 < bindings["original_consent_event_watermark"] <= bindings["fresh_consent_event_watermark"],
         "invalid_experimental_consent_watermarks")
    review.timestamp(bindings["fresh_authorization_snapshot_at"], now or datetime.now(timezone.utc))
    review.timestamp(bindings["original_authorization_snapshot_at"], now or datetime.now(timezone.utc))
    entries = manifest["files"]
    need(isinstance(entries, dict) and len(entries) == manifest["record_count"] * 2 + 4,
         "invalid_experimental_file_list")
    cached = {}
    for name, entry in entries.items():
        need(isinstance(name, str) and Path(name).name == name and name not in ("", ".", "..")
             and "/" not in name and "\\" not in name, "unsafe_experimental_artifact_path")
        exact(entry, "relative_path sha256 byte_count encoding", "invalid_experimental_file_binding")
        need(entry["relative_path"] == name and entry["encoding"] == "private-artifact"
             and type(entry["byte_count"]) is int and 0 <= entry["byte_count"] <= staging.MAX_FILE,
             "invalid_experimental_file_binding")
        payload = review.read_private(root / name, min(entry["byte_count"], staging.MAX_FILE))
        need(len(payload) == entry["byte_count"] and staging.sha(payload) == review.digest(entry["sha256"]),
             "experimental_file_hash_mismatch")
        cached[name] = payload
    actual = list(root.iterdir())
    need(all(path.is_file() and not path.is_symlink() for path in actual)
         and {path.name for path in actual} == set(entries) | {MANIFEST_NAME, "preparation-receipt.json"},
         "experimental_extra_or_missing_files")
    need(canonical_equal(review._json(cached["protocol.json"]), protocol_for(bindings)), "experimental_protocol_changed")
    rows_payload = cached["experiment-records.jsonl"]
    need(staging.sha(rows_payload) == manifest["records_sha256"], "experimental_records_hash_mismatch")
    rows = [review._json(line) for line in rows_payload.splitlines()]
    need(len(rows) == manifest["record_count"], "experimental_row_count_mismatch")
    writers, captures, review_ids, feature_names = set(), set(), set(), set()
    for row in rows:
        exact(row, "schema_version capture_id review_id writer_id_hash split canonical_label label_source factor_values factor_active trajectory raster source_bindings writer_evidence observed_provenance limits", "invalid_experimental_row")
        need(row["schema_version"] == SCHEMA and row["split"] == "development"
             and row["label_source"] == LABEL_SOURCE and canonical_equal(row["limits"], LIMITS), "experimental_row_scope_changed")
        staging.uuid(row["capture_id"])
        review.digest(row["review_id"])
        review.digest(row["writer_id_hash"])
        need(row["capture_id"] not in captures and row["review_id"] not in review_ids, "duplicate_experimental_record")
        captures.add(row["capture_id"])
        review_ids.add(row["review_id"])
        writers.add(row["writer_id_hash"])
        values, active = factor_targets(row["canonical_label"])
        need(canonical_equal(row["factor_values"], values) and canonical_equal(row["factor_active"], active),
             "experimental_targets_changed")
        exact(row["source_bindings"], "source_row_sha256 canonical_packet_sha256 envelope_sha256 signed_grant_sha256 consent_record_id consent_record_sha256 policy_presentation_sha256", "invalid_experimental_row_bindings")
        for key, value in row["source_bindings"].items():
            staging.uuid(value) if key == "consent_record_id" else review.digest(value)
        evidence = row["writer_evidence"]
        exact(evidence, "actor participant card", "invalid_experimental_writer_evidence")
        need(evidence["actor"]["id_hash"] == row["writer_id_hash"]
             and evidence["actor"]["is_human"] is True and evidence["actor"]["is_capture_writer"] is True,
             "experimental_writer_binding_changed")
        card = evidence["card"]
        need(card["review_id"] == row["review_id"] and card["source_row_sha256"] == row["source_bindings"]["source_row_sha256"]
             and card["packet_sha256"] == row["source_bindings"]["canonical_packet_sha256"]
             and card["canonical_label"] == row["canonical_label"] and card["outcome"] == "canonical-notation"
             and card["own_handwriting"] is True and card["prompt_matches"] is True,
             "experimental_writer_confirmation_changed")
        provenance = row["observed_provenance"]
        exact(provenance, "client_app_context client_observed_surface device_performance_class recognition_pipeline_version leakage_check_version", "invalid_experimental_provenance")
        need(all(provenance[key] is None for key in ("device_performance_class", "recognition_pipeline_version", "leakage_check_version")),
             "uncollected_experimental_provenance_invented")
        for kind, encoding, count in (("trajectory", "float32-le", FEATURE_SCHEMA.trajectory_byte_count),
                                      ("raster", "uint8-gray", FEATURE_SCHEMA.raster_byte_count)):
            reference = row[kind]
            exact(reference, "relative_path sha256 byte_count encoding", "invalid_experimental_feature_reference")
            name = row["review_id"] + (".f32le" if kind == "trajectory" else ".u8")
            need(reference["relative_path"] == name and name in cached and name not in feature_names
                 and reference["encoding"] == encoding and type(reference["byte_count"]) is int
                 and reference["byte_count"] == count and reference["sha256"] == staging.sha(cached[name]),
                 "experimental_feature_binding_changed")
            feature_names.add(name)
        _validate_feature_bytes(cached[row["trajectory"]["relative_path"]], cached[row["raster"]["relative_path"]])
    need(len(writers) == 1 and set(entries) == feature_names | {"experiment-records.jsonl", "protocol.json", "writer-review.json", ".gitignore"},
         "experimental_writer_or_file_scope_mismatch")
    # Bind the exact saved human-sidecar bytes, not a reserialized approximation.
    need(staging.sha(cached["writer-review.json"]) == bindings["writer_review_sha256"], "experimental_writer_source_hash_mismatch")
    originals = [dict(capture_id=row["capture_id"], source_row_sha256=row["source_bindings"]["source_row_sha256"],
                      canonical_packet_sha256=row["source_bindings"]["canonical_packet_sha256"],
                      writer_id_hash=row["writer_id_hash"], authorization_snapshot_at=bindings["original_authorization_snapshot_at"])
                 for row in rows]
    originals.sort(key=lambda row: row["capture_id"])
    job = review.job_bindings(originals, bindings["original_manifest_sha256"], bindings["capture_set_sha256"])
    need(staging.sha(staging.json_bytes(job)) == bindings["review_job_sha256"], "experimental_original_review_job_changed")
    actual_writer = review.validate_sidecar(cached["writer-review.json"], job, originals,
                                           now or datetime.now(timezone.utc))
    need(actual_writer["role"] == "writer", "experimental_actual_writer_review_required")
    actual_cards = {card["review_id"]: card for card in actual_writer["cards"]}
    for row in rows:
        actual_evidence = dict(actor=actual_writer["actor"], participant=actual_writer["participant"],
                               card=actual_cards[row["review_id"]])
        need(canonical_equal(row["writer_evidence"], actual_evidence), "experimental_writer_evidence_changed")
    receipt = review._json(review.read_private(root / "preparation-receipt.json", review.MAX_REVIEW_BYTES))
    need(canonical_equal(receipt, preparation_receipt(manifest, expected_manifest_sha256)),
         "experimental_receipt_scope_changed")
    return manifest, rows, {name: cached[name] for name in feature_names}


def parser():
    root = argparse.ArgumentParser(description=__doc__)
    actions = root.add_subparsers(dest="action", required=True)
    prepare_args = actions.add_parser("prepare")
    for name in ("original-batch-dir", "original-export", "writer-review-path", "fresh-batch-dir", "fresh-export", "output-dir"):
        prepare_args.add_argument("--" + name, required=True, type=Path)
    for name in ("original-manifest-sha256", "capture-set-sha256", "writer-review-sha256", "fresh-manifest-sha256"):
        prepare_args.add_argument("--" + name, required=True)
    prepare_args.add_argument("--expected-count", type=int, default=10)
    prepare_args.add_argument("--acknowledge-owner-confirmed-development-only", action="store_true")
    prepare_args.add_argument("--acknowledge-private-windows-acl", action="store_true")
    validate_args = actions.add_parser("validate")
    validate_args.add_argument("--prepared-dir", required=True, type=Path)
    validate_args.add_argument("--expected-manifest-sha256", required=True)
    return root


def main(argv=None):
    args = parser().parse_args(argv)
    try:
        if args.action == "prepare":
            result = prepare(args.original_batch_dir, args.original_export, args.original_manifest_sha256,
                             args.capture_set_sha256, args.writer_review_path, args.writer_review_sha256,
                             args.fresh_batch_dir, args.fresh_export, args.fresh_manifest_sha256, args.output_dir,
                             expected_count=args.expected_count,
                             acknowledge_owner_confirmed_development_only=args.acknowledge_owner_confirmed_development_only,
                             windows_acl_reviewed=args.acknowledge_private_windows_acl)
        else:
            manifest, rows, _ = validate_prepared(args.prepared_dir, args.expected_manifest_sha256)
            result = dict(ok=True, schema_version=SCHEMA, record_count=len(rows), writer_count=1,
                          prepared_manifest_sha256=args.expected_manifest_sha256,
                          owner_confirmed_development_prepared=True, strict_corpus_eligible=False,
                          integrity_only=True, reconcile_consent_before_each_use=True)
        print(json.dumps(result, sort_keys=True))
        return 0
    except (ExperimentError, review.ReviewError, staging.StagingError) as error:
        print(json.dumps({"ok": False, "error": str(error)}, sort_keys=True), file=sys.stderr)
        return 2
    except (OSError, UnicodeError, KeyError, TypeError, ValueError, contracts.ContractError):
        print('{"error":"owner_experiment_io_or_contract_error","ok":false}', file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
