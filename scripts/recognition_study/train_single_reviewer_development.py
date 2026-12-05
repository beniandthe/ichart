#!/usr/bin/env python3
"""Bounded single-human-review development fit; never independent evaluation.

One actual reviewer is sufficient for this development lane. Prompt/model
exposure is retained honestly. Each use requires a new trusted consent export,
the private development reservation, and the exact prepared/review bindings.
The offline validator does not authenticate people or arbitrary supplied JSON.
No checkpoint loading, benchmark evaluation, calibration, shipping or API use.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import math
import os
from pathlib import Path
import sys

import fetch_capture_export as fetch
import prepare_single_reviewer_development as preparation
import review_capture_batch as review
import stage_capture_export as staging
import train_owner_experiment as fit

SOURCE_ROOT = Path(__file__).resolve().parents[2]
RUN_VERSION = "single-reviewer-study-development-fit-v1"
INPUT_NAMES = (
    "original_batch_dir", "original_export", "original_manifest_sha256", "capture_set_sha256",
    "writer_review_path", "writer_review_sha256", "reviewer_review_path", "reviewer_review_sha256",
    "fresh_batch_dir", "fresh_export", "fresh_manifest_sha256", "registry_path", "registry_sha256",
    "session_path", "session_sha256", "reviewer_id_hash",
)
PRIVATE_PATH_NAMES = (
    "prepared_dir", "original_batch_dir", "original_export", "writer_review_path", "reviewer_review_path",
    "fresh_batch_dir", "fresh_export", "registry_path", "session_path",
)
LIMITS = dict(reviewer_count=1, independent_human_reader_count=0,
              independent_ground_truth=False, strict_corpus_eligible=False, strict_eligibility=False,
              evaluation_performed=False, calibrated=False, shipping_eligible=False,
              eligibility=dict(staging.ELIGIBILITY))


class DevelopmentFitError(ValueError):
    """Fixed content-free error code; never interpolate private values."""


def need(condition, code):
    if not condition:
        raise DevelopmentFitError(code)


def canonical_equal(left, right):
    return staging.json_bytes(left) == staging.json_bytes(right)


def validate_training_rows(rows, originals, reviewer, expected_reviewer_hash):
    """Bind training labels to the actual single review, not the signed prompt."""
    need(type(rows) is list and type(originals) is list and 1 <= len(rows) <= 10
         and len(rows) == len(originals), "fit_record_count_mismatch")
    original_by_id = {record["capture_id"]: record for record in originals}
    need(len(original_by_id) == len(originals)
         and len({record["writer_id_hash"] for record in originals}) == 1,
         "fit_original_identity_mismatch")
    actor = reviewer["actor"]
    need(review.digest(actor["id_hash"]) == review.digest(expected_reviewer_hash)
         and actor["is_human"] is True and actor["music_literate"] is True
         and actor["is_capture_writer"] is False
         and actor["id_hash"] != originals[0]["writer_id_hash"], "fit_actual_reviewer_missing")
    need(type(actor["saw_prompt"]) is bool and type(actor["saw_model_predictions"]) is bool,
         "fit_exposure_declaration_missing")
    cards = reviewer["cards"]
    by_review = {card["review_id"]: card for card in cards}
    need(len(cards) == len(rows) and len(by_review) == len(cards), "fit_review_set_mismatch")
    seen = set()
    for row in rows:
        capture_id = row["capture_id"]
        need(capture_id in original_by_id and capture_id not in seen, "fit_capture_set_mismatch")
        seen.add(capture_id)
        original = original_by_id[capture_id]
        review_id = staging.sha((capture_id + ":" + original["source_row_sha256"]).encode())
        need(row["review_id"] == review_id and review_id in by_review, "fit_review_binding_mismatch")
        card = by_review[review_id]
        need(row["schema_version"] == preparation.SCHEMA
             and row["split"] == "development"
             and row["writer_id_hash"] == original["writer_id_hash"], "fit_writer_or_role_mismatch")
        need(row["label_source"] == preparation.LABEL_SOURCE
             and canonical_equal(row["limits"], preparation.LIMITS), "fit_label_scope_changed")
        need(card["outcome"] == "canonical-notation"
             and row["canonical_label"] == card["canonical_label"]
             and canonical_equal(row["reviewer_evidence"], dict(actor=actor, card=card)),
             "fit_single_review_label_mismatch")
        values, active = fit.target_contract(row["canonical_label"])
        need(canonical_equal(row["factor_values"], values)
             and canonical_equal(row["factor_active"], active), "fit_target_or_mask_mismatch")
    return rows


def _output_path(args):
    try:
        output = fetch.validate_destination(args.output_dir, SOURCE_ROOT,
                                            args.acknowledge_private_windows_acl)
    except fetch.FetchError:
        raise DevelopmentFitError("fit_private_output_refused") from None
    for name in PRIVATE_PATH_NAMES:
        source = Path(os.path.abspath(Path(getattr(args, name)).expanduser()))
        need(source != output and source not in output.parents and output not in source.parents,
             "fit_output_overlaps_source")
    return output


def validate_source_features(rows, originals, packets, cached, session_sha256):
    """Re-encode verified packets; a self-consistent repacked cache is not proof."""
    by_id = {record["capture_id"]: record for record in originals}
    expected_features = set()
    source_fields = ("source_row_sha256", "canonical_packet_sha256", "envelope_sha256",
                     "signed_grant_sha256", "consent_record_id", "consent_record_sha256",
                     "policy_presentation_sha256")
    for row in rows:
        original = by_id[row["capture_id"]]
        need(canonical_equal(row["source_bindings"], {key: original[key] for key in source_fields}),
             "fit_original_source_binding_mismatch")
        need(canonical_equal(row["observed_provenance"], dict(
            client_app_context=original["client_app_context"],
            client_observed_surface=original["client_observed_surface"], session_sha256=session_sha256)),
             "fit_original_provenance_mismatch")
        packet = packets[original["canonical_packet_file"]]
        need(staging.sha(packet) == original["canonical_packet_sha256"], "fit_packet_hash_mismatch")
        trajectory, raster = preparation.features.encode_feature_artifacts(
            preparation.study_import.decode_canonical_study_packet(packet))
        for kind, suffix, encoding, encoded in (
            ("trajectory", ".f32le", "float32-le", trajectory.to_bytes()),
            ("raster", ".u8", "uint8-gray", raster.to_bytes()),
        ):
            name = row["review_id"] + suffix
            need(name in cached and name not in expected_features
                 and cached[name] == encoded
                 and canonical_equal(row[kind], preparation.owner.feature_reference(name, encoded, encoding)),
                 "fit_verified_packet_feature_mismatch")
            expected_features.add(name)
    need(set(cached) == expected_features, "fit_feature_scope_mismatch")


def train(args, *, now=None):
    now = now or datetime.now(timezone.utc)
    need(args.acknowledge_single_reviewer_development_only is True,
         "single_reviewer_development_acknowledgement_required")
    fit.validate_fit_config(args.epochs, args.seed, args.device)
    head = fit.source_identity(args.expected_source_head)
    manifest, rows, cached = preparation.validate_prepared(
        args.prepared_dir, args.expected_manifest_sha256, now=now,
        windows_acl_reviewed=args.acknowledge_private_windows_acl)
    need(manifest["schema_version"] == preparation.SCHEMA
         and canonical_equal(manifest["limits"], preparation.LIMITS)
         and manifest["writer_count"] == 1 and manifest["record_count"] == len(rows),
         "fit_prepared_scope_mismatch")
    inputs = {name: getattr(args, name) for name in INPUT_NAMES}
    originals, packets, _, reviewer, current = preparation.verify_inputs(
        **inputs, expected_count=args.expected_count,
        acknowledge_single_reviewer_development_only=True,
        windows_acl_reviewed=args.acknowledge_private_windows_acl, now=now)
    # Includes reviewer, registry and session hashes among immutable inputs;
    # requires a distinct NEW post-preparation trusted authorization export.
    fit.reconcile_inputs(manifest, current)
    need(staging.time_value(current["fresh_authorization_snapshot_at"]) >
         staging.time_value(manifest["prepared_at"]),
         "fit_requires_authorization_after_preparation")
    validate_training_rows(rows, originals, reviewer, args.reviewer_id_hash)
    validate_source_features(rows, originals, packets, cached, current["session_sha256"])
    output = _output_path(args)
    protocol = dict(schema_version=RUN_VERSION, source_head=head,
        source_script_sha256=staging.sha(Path(__file__).read_bytes()),
        fit_core_sha256=staging.sha(Path(fit.__file__).read_bytes()),
        preparation_sha256=staging.sha(Path(preparation.__file__).read_bytes()),
        prepared_manifest_sha256=args.expected_manifest_sha256, input_bindings=current,
        label_source=preparation.LABEL_SOURCE,
        reviewer_exposure={key: reviewer["actor"][key] for key in ("saw_prompt", "saw_model_predictions")},
        seed=args.seed, epochs=args.epochs, learning_rate=fit.LEARNING_RATE,
        max_epochs=fit.MAX_EPOCHS, batching="single-whole-development-writer-batch",
        initialization="fresh-random-no-checkpoint-load", augmentation=None,
        disabled_heads=list(fit.DISABLED_HEADS), execution_variant=fit.EXECUTION_VARIANT,
        static_pool_geometry=fit.STATIC_POOL_GEOMETRY,
        state_tensor_hash_contract=fit.STATE_TENSOR_HASH_CONTRACT,
        requested_compute_device=args.device, strict_deterministic_algorithms=True, allow_tf32=False,
        output_contract_version=fit.OUTPUT_CONTRACT_VERSION, feature_schema=fit.FEATURE_SCHEMA.as_dict(),
        fit_preflight_at=now.isoformat(), authorization_snapshot_at=current["fresh_authorization_snapshot_at"],
        authorization_is_point_in_time=True, reconcile_authorization_before_each_reuse=True,
        fit_evidence_limit="single-reviewer-development; no independent accuracy or promotion claim",
        **LIMITS)
    protocol_bytes = fit.json_bytes(protocol) + b"\n"
    protocol_sha = staging.sha(protocol_bytes)  # Frozen before model construction.
    weights, losses, environment = fit.fit_from_cached(
        rows, cached, epochs=args.epochs, seed=args.seed, device=args.device)
    need(type(weights) is bytes and bool(weights) and type(losses) is list
         and len(losses) == args.epochs
         and all(type(value) in (int, float) and math.isfinite(value) for value in losses),
         "fit_result_invalid")
    need(fit.source_identity(args.expected_source_head) == head, "fit_source_changed_during_run")
    need(environment["execution_variant"] == fit.EXECUTION_VARIANT
         and environment["state_tensor_hash_contract"] == fit.STATE_TENSOR_HASH_CONTRACT
         and environment["device"] == args.device
         and environment["parameter_update_verified"] is True
         and environment["disabled_head_parameters_unchanged"] is True,
         "fit_execution_not_observed")
    observed = environment["device_verification"]
    need(observed["requested_device"] == args.device
         and observed["actual_compute_device"].split(":")[0] == args.device
         and observed["all_compute_on_requested_device_verified"] is True,
         "fit_compute_device_not_observed")
    receipt = dict(schema_version=RUN_VERSION, source_head=head,
        run_protocol_sha256=protocol_sha, prepared_manifest_sha256=args.expected_manifest_sha256,
        research_weights_sha256=staging.sha(weights), record_count=len(rows), writer_count=1,
        epoch_training_losses=losses, training_losses_are_not_accuracy=True,
        fit_completed=True, environment=environment, label_source=preparation.LABEL_SOURCE,
        reviewer_exposure=protocol["reviewer_exposure"], **LIMITS)
    review._publish(output, {"run-protocol.json": protocol_bytes, "research-weights.pt": weights,
        "fit-receipt.json": fit.json_bytes(receipt) + b"\n", ".gitignore": b"*\n!.gitignore\n"},
        args.acknowledge_private_windows_acl)
    return receipt


class _Parser(argparse.ArgumentParser):
    def error(self, message):
        raise DevelopmentFitError("invalid_cli_arguments")


def parser():
    root = _Parser(description=__doc__)
    for name in ("prepared_dir", "expected_manifest_sha256", "expected_source_head", *INPUT_NAMES, "output_dir"):
        root.add_argument("--" + name.replace("_", "-"), required=True)
    root.add_argument("--expected-count", type=int, default=10)
    root.add_argument("--epochs", type=int, default=1)
    root.add_argument("--seed", type=int, default=fit.SEED)
    root.add_argument("--device", choices=("cpu", "cuda"), default="cpu")
    root.add_argument("--acknowledge-single-reviewer-development-only", action="store_true")
    root.add_argument("--acknowledge-private-windows-acl", action="store_true")
    return root


def main(argv=None):
    try:
        receipt = train(parser().parse_args(argv))
        print(fit.json_bytes(receipt).decode())
        return 0
    except (DevelopmentFitError, preparation.DevelopmentError, fit.FitError, review.ReviewError,
            staging.StagingError, OSError, KeyError, TypeError, ValueError, RuntimeError):
        print("single_reviewer_development_fit_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
