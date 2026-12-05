#!/usr/bin/env python3
"""Read-only input-integrity and frozen-weight sensitivity audit for the owner ten.

Performs ZERO optimizer steps, ZERO weight updates, and ZERO silent repairs.
Verifies current exact-batch consent/retention/deletion reconciliation, original
packet/review/prepared bindings, deterministic re-encoding of cached features,
safe tensor-only loading of the hash-verified saved final weights (and optional
hash-verified seed-17 initial baseline), and five frozen forward-only input
sensitivity conditions on deterministic eval/no_grad.

Per-card predictions/labels stay private in ``private-sensitivity-report.json``;
stdout and ``sensitivity-receipt.json`` emit only aggregate counts, sensitivity
statistics, and hashes.
"""
from __future__ import annotations

import argparse
from collections import Counter
from dataclasses import asdict
from datetime import datetime, timezone
import hashlib
import importlib
import io
import math
import os
from pathlib import Path
import random
import struct
import sys
from typing import Any, Dict, List, Mapping, Sequence, Tuple

import fetch_capture_export as fetch
import owner_learning_diagnostic as diag
import prepare_owner_experiment as preparation
import review_capture_batch as review
import stage_capture_export as staging
import train_owner_experiment as fit

SOURCE_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SOURCE_ROOT / "recognition_ml"))
from ichart_recognition_ml import features, study_import  # noqa: E402
from ichart_recognition_ml.models.output_contract import (  # noqa: E402
    OUTPUT_CONTRACT_VERSION,
    OUTPUT_HEADS,
)
from ichart_recognition_ml.schema import FEATURE_SCHEMA  # noqa: E402

AUDIT_SCHEMA_VERSION = "owner-confirmed-study-input-sensitivity-audit-v1"
AUDIT_PROTOCOL_VERSION = "owner-confirmed-study-input-sensitivity-protocol-v1"

# Frozen BEFORE reading any audit outcomes.
FROZEN_CONDITIONS = (
    "original_paired",
    "reverse_paired_permutation",
    "both_views_zeroed",
    "trajectory_view_zeroed",
    "raster_view_zeroed",
)
FROZEN_TOLERANCES = {
    "permutation_equivariance_max_abs_tol": 1e-5,
    "nontrivial_logit_variation_tol": 1e-6,
    "reencoding_exact_byte_match_required": True,
}


class AuditError(ValueError):
    """Fixed content-free error code; never includes private labels, IDs, or paths."""


def need(condition: bool, code: str) -> None:
    if not condition:
        raise AuditError(code)


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def audit_input_integrity(
    records: Sequence[Mapping[str, Any]],
    originals: Sequence[Mapping[str, Any]],
    packets: Mapping[str, bytes],
    writer: Mapping[str, Any],
    cached_features: Mapping[str, bytes],
) -> Dict[str, Any]:
    """Verify row order, capture-to-target bindings, re-encoding, finiteness, uniqueness, and degeneracy.

    Fails closed on any integrity mismatch; returns content-free aggregate counts only.
    """
    fit.validate_training_rows(records, originals, writer)
    need(len(records) == len(originals) and len(records) > 0, "audit_record_count_mismatch")

    by_review = {card["review_id"]: card for card in writer["cards"]}
    exact_row_order_matched = 0
    capture_to_target_matched = 0
    trajectory_reencode_matched = 0
    raster_reencode_matched = 0
    finite_trajectory_count = 0
    finite_raster_count = 0
    all_zero_trajectory_count = 0
    all_zero_raster_count = 0
    constant_trajectory_count = 0
    constant_raster_count = 0

    trajectory_digests: List[str] = []
    raster_digests: List[str] = []
    paired_digests: List[str] = []

    nonzero_raster_counts: List[int] = []
    traj_abs_maxes: List[float] = []
    traj_stds: List[float] = []
    raster_stds: List[float] = []

    for row, orig in zip(records, originals):
        # 1. Row-order & capture-to-target binding check (strict 1:1 order with originals).
        need(row["capture_id"] == orig["capture_id"], "audit_row_order_mismatch")
        exact_row_order_matched += 1

        expected_review_id = staging.sha(
            (orig["capture_id"] + ":" + orig["source_row_sha256"]).encode("utf-8")
        )
        need(row["review_id"] == expected_review_id, "audit_review_id_binding_mismatch")
        need(
            row["source_bindings"]["canonical_packet_sha256"] == orig["canonical_packet_sha256"],
            "audit_packet_sha_binding_mismatch",
        )
        card = by_review[expected_review_id]
        need(
            row["canonical_label"] == card["canonical_label"] == orig["prompted_intent"]["displayText"],
            "audit_capture_to_target_mismatch",
        )
        capture_to_target_matched += 1

        # 2. Deterministic re-encoding check against frozen feature implementation.
        packet_file = orig["canonical_packet_file"]
        need(packet_file in packets, "audit_missing_canonical_packet")
        strokes = study_import.decode_canonical_study_packet(packets[packet_file])
        re_traj, re_rast = features.encode_feature_artifacts(strokes)
        re_traj_bytes = re_traj.to_bytes()
        re_rast_bytes = re_rast.to_bytes()

        traj_path = row["trajectory"]["relative_path"]
        rast_path = row["raster"]["relative_path"]
        need(traj_path in cached_features and rast_path in cached_features, "audit_missing_cached_feature")
        cached_traj_bytes = cached_features[traj_path]
        cached_rast_bytes = cached_features[rast_path]

        need(cached_traj_bytes == re_traj_bytes, "audit_cached_trajectory_reencoding_mismatch")
        need(cached_rast_bytes == re_rast_bytes, "audit_cached_raster_reencoding_mismatch")
        need(
            _sha256_bytes(cached_traj_bytes) == row["trajectory"]["sha256"],
            "audit_cached_trajectory_manifest_sha_mismatch",
        )
        need(
            _sha256_bytes(cached_rast_bytes) == row["raster"]["sha256"],
            "audit_cached_raster_manifest_sha_mismatch",
        )
        trajectory_reencode_matched += 1
        raster_reencode_matched += 1

        # 3. Finite, uniqueness, and degeneracy statistics.
        need(
            len(cached_traj_bytes) == FEATURE_SCHEMA.trajectory_byte_count
            and len(cached_rast_bytes) == FEATURE_SCHEMA.raster_byte_count,
            "audit_feature_byte_size_mismatch",
        )
        floats = struct.unpack("<" + str(FEATURE_SCHEMA.trajectory_value_count) + "f", cached_traj_bytes)
        need(all(math.isfinite(x) for x in floats), "audit_nonfinite_trajectory_feature")
        finite_trajectory_count += 1

        raster_vals = tuple(cached_rast_bytes)
        need(all(0 <= x <= 255 for x in raster_vals), "audit_invalid_raster_byte")
        finite_raster_count += 1

        t_digest = _sha256_bytes(cached_traj_bytes)
        r_digest = _sha256_bytes(cached_rast_bytes)
        trajectory_digests.append(t_digest)
        raster_digests.append(r_digest)
        paired_digests.append(_sha256_bytes((t_digest + ":" + r_digest).encode("ascii")))

        if all(x == 0.0 for x in floats):
            all_zero_trajectory_count += 1
        if all(x == floats[0] for x in floats):
            constant_trajectory_count += 1

        nonzero_pixels = sum(1 for x in raster_vals if x != 0)
        nonzero_raster_counts.append(nonzero_pixels)
        if nonzero_pixels == 0:
            all_zero_raster_count += 1
        if all(x == raster_vals[0] for x in raster_vals):
            constant_raster_count += 1

        traj_abs_max = max(abs(x) for x in floats)
        traj_abs_maxes.append(traj_abs_max)
        t_mean = sum(floats) / len(floats)
        t_var = sum((x - t_mean) ** 2 for x in floats) / len(floats)
        traj_stds.append(math.sqrt(t_var))

        r_norm = [x / 255.0 for x in raster_vals]
        r_mean = sum(r_norm) / len(r_norm)
        r_var = sum((x - r_mean) ** 2 for x in r_norm) / len(r_norm)
        raster_stds.append(math.sqrt(r_var))

    n = len(records)
    unique_traj = len(set(trajectory_digests))
    unique_rast = len(set(raster_digests))
    unique_pair = len(set(paired_digests))

    return {
        "record_count": n,
        "exact_row_order_matched_count": exact_row_order_matched,
        "capture_to_target_matched_count": capture_to_target_matched,
        "trajectory_reencode_exact_match_count": trajectory_reencode_matched,
        "raster_reencode_exact_match_count": raster_reencode_matched,
        "all_finite_trajectory_count": finite_trajectory_count,
        "all_finite_raster_count": finite_raster_count,
        "unique_trajectory_digest_count": unique_traj,
        "unique_raster_digest_count": unique_rast,
        "unique_paired_digest_count": unique_pair,
        "duplicate_trajectory_count": n - unique_traj,
        "duplicate_raster_count": n - unique_rast,
        "duplicate_paired_count": n - unique_pair,
        "all_zero_trajectory_count": all_zero_trajectory_count,
        "all_zero_raster_count": all_zero_raster_count,
        "constant_trajectory_count": constant_trajectory_count,
        "constant_raster_count": constant_raster_count,
        "nonzero_raster_pixel_count": {
            "min": min(nonzero_raster_counts),
            "max": max(nonzero_raster_counts),
            "mean": sum(nonzero_raster_counts) / n,
        },
        "trajectory_abs_max": {
            "min": min(traj_abs_maxes),
            "max": max(traj_abs_maxes),
        },
        "trajectory_feature_std": {
            "min": min(traj_stds),
            "max": max(traj_stds),
        },
        "raster_feature_std": {
            "min": min(raster_stds),
            "max": max(raster_stds),
        },
    }


def _configure_deterministic_torch(device: str):
    fit.need(device in ("cpu", "cuda"), "unsupported_audit_device")
    fit.need(
        os.environ.get("TORCH_ALLOW_TF32_CUBLAS_OVERRIDE") != "1",
        "conflicting_tf32_cublas_override",
    )
    if device == "cuda":
        workspace = os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")
        fit.need(workspace in (":4096:8", ":16:8"), "invalid_deterministic_cuda_workspace")
    try:
        torch = importlib.import_module("torch")
    except ImportError:
        raise AuditError("torch_not_installed") from None
    need(device != "cuda" or torch.cuda.is_available(), "cuda_not_available")

    torch.use_deterministic_algorithms(True, warn_only=False)
    if hasattr(torch.backends, "cudnn"):
        torch.backends.cudnn.benchmark = False
        torch.backends.cudnn.deterministic = True
        if hasattr(torch.backends.cudnn, "allow_tf32"):
            torch.backends.cudnn.allow_tf32 = False
    matmul = getattr(getattr(torch.backends, "cuda", None), "matmul", None)
    if matmul is not None and hasattr(matmul, "allow_tf32"):
        matmul.allow_tf32 = False
    if hasattr(torch, "set_float32_matmul_precision"):
        torch.set_float32_matmul_precision("highest")
    need(
        torch.are_deterministic_algorithms_enabled()
        and not torch.is_deterministic_algorithms_warn_only_enabled(),
        "strict_determinism_not_enabled",
    )
    return torch


def _freeze_model_for_eval(model) -> None:
    model.eval()
    for parameter in model.parameters():
        parameter.requires_grad_(False)


def _safe_load_verified_model(
    weights_bytes: bytes,
    *,
    expected_weights_sha256: str,
    expected_state_tensor_sha256: str,
    expected_model_config: Mapping[str, Any],
    torch,
    device: str,
):
    """Safely load tensor-only weights and verify canonical state hash and architecture."""
    from ichart_recognition_ml.models.dual_view import DualViewChordModel, DualViewModelConfig

    need(_sha256_bytes(weights_bytes) == expected_weights_sha256, "audit_weights_file_sha_mismatch")
    config = DualViewModelConfig(dropout=0.0)
    need(asdict(config) == dict(expected_model_config), "audit_model_config_mismatch")

    model = fit.install_experimental_static_pooling(DualViewChordModel(config), torch)
    try:
        loaded_state = torch.load(io.BytesIO(weights_bytes), map_location="cpu", weights_only=True)
    except Exception:
        raise AuditError("audit_safe_tensor_load_failed") from None
    need(isinstance(loaded_state, dict) and bool(loaded_state), "audit_invalid_loaded_state_dict")
    for name, value in loaded_state.items():
        need(
            isinstance(name, str)
            and isinstance(value, torch.Tensor)
            and value.layout == torch.strided
            and value.dtype == torch.float32,
            "audit_loaded_state_non_float32_tensor",
        )
        need(bool(torch.isfinite(value).all().item()), "audit_loaded_state_nonfinite")

    try:
        model.load_state_dict(loaded_state, strict=True)
    except Exception:
        raise AuditError("audit_state_dict_strict_load_failed") from None

    model = model.to(device)
    _freeze_model_for_eval(model)
    actual_state_sha = fit.state_tensor_sha256(model.state_dict(), torch)
    need(actual_state_sha == expected_state_tensor_sha256, "audit_canonical_state_hash_mismatch")
    return model, config, actual_state_sha


def _try_reconstruct_verified_initial_model(
    *,
    seed: int,
    expected_initial_state_sha256: str,
    expected_model_config: Mapping[str, Any],
    torch,
    device: str,
):
    """Reconstruct seed-17 initial model ONLY if canonical state hash matches receipt."""
    from ichart_recognition_ml.models.dual_view import DualViewChordModel, DualViewModelConfig

    config = DualViewModelConfig(dropout=0.0)
    if asdict(config) != dict(expected_model_config):
        return None, None
    random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)
    model = fit.install_experimental_static_pooling(DualViewChordModel(config), torch).to(device)
    _freeze_model_for_eval(model)
    reconstructed_sha = fit.state_tensor_sha256(model.state_dict(), torch)
    if reconstructed_sha != expected_initial_state_sha256:
        return None, reconstructed_sha
    return model, reconstructed_sha


def _head_decision(head, sample_logits: Sequence[float]):
    if head.is_independent_bernoulli:
        return tuple(1 if value > 0.0 else 0 for value in sample_logits)
    return max(range(len(sample_logits)), key=lambda i: (sample_logits[i], -i))


def _evaluate_condition(
    model,
    trajectory,
    raster,
    records: Sequence[Mapping[str, Any]],
    *,
    row_order: Sequence[int],
    torch,
    actual_device,
    baseline_aligned_logits: Mapping[str, Sequence[Sequence[float]]] | None = None,
    baseline_aligned_cards: Sequence[Mapping[str, Any]] | None = None,
    baseline_aggregate: Mapping[str, Any] | None = None,
) -> Tuple[Dict[str, Any], Dict[str, List[List[float]]], List[Dict[str, Any]]]:
    """Run one frozen-weight eval/no_grad condition and compute aggregate sensitivity metrics."""
    n = len(records)
    need(len(row_order) == n and sorted(row_order) == list(range(n)), "audit_invalid_row_order")

    model.eval()
    with torch.no_grad():
        logits = model(trajectory, raster)
        fit._require_compute_device(
            list(logits.values()), actual_device, "audit_logit_compute_device_mismatch"
        )
        loss = fit._masked_loss(logits, records, torch)
        fit._require_compute_device([loss], actual_device, "audit_loss_compute_device_mismatch")
        masked_loss = float(loss.detach().cpu().item())
        need(math.isfinite(masked_loss), "audit_nonfinite_loss")
        cpu_logits: Dict[str, List[List[float]]] = {}
        for name in diag.ROOTED_SUPERVISED_HEADS:
            tensor = logits[name].detach().to(device="cpu")
            need(bool(torch.isfinite(tensor).all().item()), "audit_nonfinite_logits")
            cpu_logits[name] = tensor.tolist()

    # Align logits back to original row indexing (0..n-1) for apples-to-apples comparisons.
    aligned_logits: Dict[str, List[List[float]]] = {
        name: [None] * n for name in diag.ROOTED_SUPERVISED_HEADS  # type: ignore[list-item]
    }
    for cond_idx, orig_idx in enumerate(row_order):
        for name in diag.ROOTED_SUPERVISED_HEADS:
            aligned_logits[name][orig_idx] = cpu_logits[name][cond_idx]

    factor_matched = {name: 0 for name in diag.ROOTED_SUPERVISED_HEADS}
    factor_active = {name: 0 for name in diag.ROOTED_SUPERVISED_HEADS}
    exact_matches = 0
    top3_matches = 0
    top1_counter: Counter[str] = Counter()
    aligned_cards: List[Dict[str, Any]] = [None] * n  # type: ignore[list-item]

    for cond_idx, row in enumerate(records):
        orig_idx = row_order[cond_idx]
        sample_logits = {name: cpu_logits[name][cond_idx] for name in diag.ROOTED_SUPERVISED_HEADS}
        candidates = diag.decode_rooted_chord_diagnostic_logits(
            sample_logits, maximum_candidate_count=3
        )
        top1_label = candidates[0].canonical_label
        top3_labels = [c.canonical_label for c in candidates]
        target_label = row["canonical_label"]
        exact_match = top1_label == target_label
        in_top3 = target_label in top3_labels
        if exact_match:
            exact_matches += 1
        if in_top3:
            top3_matches += 1
        top1_counter[top1_label] += 1

        card_factor_matches = {}
        card_head_decisions = {}
        for head in OUTPUT_HEADS:
            if head.name in fit.DISABLED_HEADS:
                continue
            head_logits = sample_logits[head.name]
            decision = _head_decision(head, head_logits)
            card_head_decisions[head.name] = decision
            if not row["factor_active"][head.name]:
                continue
            factor_active[head.name] += 1
            target_value = row["factor_values"][head.name]
            if head.is_independent_bernoulli:
                matched = list(decision) == [int(x) for x in target_value]
            else:
                matched = decision == int(target_value)
            if matched:
                factor_matched[head.name] += 1
            card_factor_matches[head.name] = matched

        aligned_cards[orig_idx] = {
            "original_row_index": orig_idx,
            "condition_row_index": cond_idx,
            "review_id": row["review_id"],
            "target_canonical_label": target_label,
            "predicted_top1_canonical_label": top1_label,
            "predicted_top3": [
                {
                    "canonical_label": item.canonical_label,
                    "raw_rooted_log_score": item.raw_joint_log_score,
                }
                for item in candidates
            ],
            "exact_target_match": exact_match,
            "target_in_top3": in_top3,
            "conditional_factor_matches": card_factor_matches,
            "head_decisions": {
                k: list(v) if isinstance(v, tuple) else v for k, v in card_head_decisions.items()
            },
        }

    # Per-head logit variation across the batch AND delta vs original_paired (aligned).
    per_head_logit_stats: Dict[str, Dict[str, Any]] = {}
    max_abs_diff_all_heads = 0.0
    for head in OUTPUT_HEADS:
        if head.name in fit.DISABLED_HEADS:
            continue
        name = head.name
        rows_mat = aligned_logits[name]
        dim = len(rows_mat[0])
        col_stds = []
        col_ranges = []
        for c in range(dim):
            col = [rows_mat[r][c] for r in range(n)]
            mean_c = sum(col) / n
            var_c = sum((v - mean_c) ** 2 for v in col) / n
            col_stds.append(math.sqrt(var_c))
            col_ranges.append(max(col) - min(col))
        head_stat: Dict[str, Any] = {
            "row_std_mean": sum(col_stds) / dim,
            "row_std_max": max(col_stds),
            "row_range_mean": sum(col_ranges) / dim,
            "row_range_max": max(col_ranges),
            "has_nontrivial_row_variation": max(col_stds) > FROZEN_TOLERANCES["nontrivial_logit_variation_tol"],
        }
        if baseline_aligned_logits is not None and baseline_aligned_cards is not None:
            base_mat = baseline_aligned_logits[name]
            abs_diffs = [
                abs(rows_mat[r][c] - base_mat[r][c]) for r in range(n) for c in range(dim)
            ]
            max_diff = max(abs_diffs)
            mean_diff = sum(abs_diffs) / len(abs_diffs)
            max_abs_diff_all_heads = max(max_abs_diff_all_heads, max_diff)
            head_changes = sum(
                1
                for r in range(n)
                if aligned_cards[r]["head_decisions"][name]
                != baseline_aligned_cards[r]["head_decisions"][name]
            )
            head_stat["mean_abs_diff_vs_original"] = mean_diff
            head_stat["max_abs_diff_vs_original"] = max_diff
            head_stat["decision_changed_count_vs_original"] = head_changes
        per_head_logit_stats[name] = head_stat

    conditional_summary = {
        name: {
            "matched": factor_matched[name],
            "active": factor_active[name],
            "rate": (factor_matched[name] / factor_active[name])
            if factor_active[name] > 0
            else None,
        }
        for name in diag.ROOTED_SUPERVISED_HEADS
    }

    summary: Dict[str, Any] = {
        "record_count": n,
        "masked_loss": masked_loss,
        "exact_target_agreement_count": exact_matches,
        "target_in_top3_count": top3_matches,
        "distinct_top1_prediction_count": len(top1_counter),
        "modal_top1_prediction_count": max(top1_counter.values()) if top1_counter else 0,
        "conditional_factor_agreement": conditional_summary,
        "per_head_logit_stats": per_head_logit_stats,
    }

    if baseline_aligned_cards is not None and baseline_aggregate is not None:
        top1_changed = sum(
            1
            for r in range(n)
            if aligned_cards[r]["predicted_top1_canonical_label"]
            != baseline_aligned_cards[r]["predicted_top1_canonical_label"]
        )
        summary["vs_original_paired"] = {
            "top1_full_chord_changed_count": top1_changed,
            "top1_full_chord_unchanged_count": n - top1_changed,
            "max_abs_logit_diff_all_heads": max_abs_diff_all_heads,
            "masked_loss_delta": masked_loss - baseline_aggregate["masked_loss"],
            "exact_target_agreement_delta": exact_matches
            - baseline_aggregate["exact_target_agreement_count"],
            "target_in_top3_delta": top3_matches - baseline_aggregate["target_in_top3_count"],
        }

    return summary, aligned_logits, aligned_cards


def _run_five_conditions_on_frozen_model(
    model,
    trajectory,
    raster,
    records: Sequence[Mapping[str, Any]],
    *,
    expected_state_sha256: str,
    torch,
    actual_device,
) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    """Run all five frozen conditions on a single frozen model and verify state immutability."""
    n = len(records)
    pre_sha = fit.state_tensor_sha256(model.state_dict(), torch)
    need(pre_sha == expected_state_sha256, "audit_pre_forward_state_hash_mismatch")

    rev_indices = list(reversed(range(n)))
    rev_index_tensor = torch.tensor(rev_indices, dtype=torch.long, device=actual_device)
    rev_records = [records[i] for i in rev_indices]

    zero_traj = torch.zeros_like(trajectory)
    zero_rast = torch.zeros_like(raster)

    condition_inputs = {
        "original_paired": (trajectory, raster, records, list(range(n))),
        "reverse_paired_permutation": (
            trajectory.index_select(0, rev_index_tensor),
            raster.index_select(0, rev_index_tensor),
            rev_records,
            rev_indices,
        ),
        "both_views_zeroed": (zero_traj, zero_rast, records, list(range(n))),
        "trajectory_view_zeroed": (zero_traj, raster, records, list(range(n))),
        "raster_view_zeroed": (trajectory, zero_rast, records, list(range(n))),
    }

    summaries: Dict[str, Any] = {}
    private_by_condition: Dict[str, Any] = {}
    base_summary = None
    base_logits = None
    base_cards = None

    for name in FROZEN_CONDITIONS:
        cond_traj, cond_rast, cond_records, row_order = condition_inputs[name]
        summary, aligned_logits, aligned_cards = _evaluate_condition(
            model,
            cond_traj,
            cond_rast,
            cond_records,
            row_order=row_order,
            torch=torch,
            actual_device=actual_device,
            baseline_aligned_logits=None if name == "original_paired" else base_logits,
            baseline_aligned_cards=None if name == "original_paired" else base_cards,
            baseline_aggregate=None if name == "original_paired" else base_summary,
        )
        summaries[name] = summary
        private_by_condition[name] = aligned_cards
        if name == "original_paired":
            base_summary = summary
            base_logits = aligned_logits
            base_cards = aligned_cards

    post_sha = fit.state_tensor_sha256(model.state_dict(), torch)
    need(post_sha == expected_state_sha256, "audit_post_forward_state_hash_changed")

    perm_delta = summaries["reverse_paired_permutation"]["vs_original_paired"]
    equivariant = (
        perm_delta["max_abs_logit_diff_all_heads"]
        <= FROZEN_TOLERANCES["permutation_equivariance_max_abs_tol"]
        and perm_delta["top1_full_chord_changed_count"] == 0
    )

    result = {
        "state_tensor_sha256_before": pre_sha,
        "state_tensor_sha256_after": post_sha,
        "weights_unchanged_after_all_forward_passes": post_sha == pre_sha,
        "permutation_equivariance": {
            "max_abs_logit_diff": perm_delta["max_abs_logit_diff_all_heads"],
            "top1_full_chord_changed_count": perm_delta["top1_full_chord_changed_count"],
            "tolerance": FROZEN_TOLERANCES["permutation_equivariance_max_abs_tol"],
            "equivariant_within_tolerance": equivariant,
        },
        "conditions": summaries,
    }
    return result, private_by_condition


def run_frozen_sensitivity_from_cached(
    records: Sequence[Mapping[str, Any]],
    cached_features: Mapping[str, bytes],
    weights_bytes: bytes,
    *,
    expected_weights_sha256: str,
    expected_final_state_sha256: str,
    expected_initial_state_sha256: str | None,
    expected_model_config: Mapping[str, Any],
    seed: int = fit.SEED,
    device: str = "cuda",
) -> Tuple[Dict[str, Any], Dict[str, Any], Dict[str, Any]]:
    """Run read-only five-condition sensitivity audit on hash-verified frozen weights."""
    torch = _configure_deterministic_torch(device)
    trajectory, raster = fit._tensor_inputs(records, cached_features, torch, device)
    actual_device = trajectory.device
    need(actual_device.type == device, "audit_requested_compute_device_not_used")

    final_model, config, final_sha = _safe_load_verified_model(
        weights_bytes,
        expected_weights_sha256=expected_weights_sha256,
        expected_state_tensor_sha256=expected_final_state_sha256,
        expected_model_config=expected_model_config,
        torch=torch,
        device=device,
    )
    fit._require_compute_device(
        [trajectory, raster, *final_model.parameters()],
        actual_device,
        "audit_input_or_model_compute_device_mismatch",
    )

    final_result, final_private = _run_five_conditions_on_frozen_model(
        final_model,
        trajectory,
        raster,
        records,
        expected_state_sha256=final_sha,
        torch=torch,
        actual_device=actual_device,
    )

    initial_section: Dict[str, Any]
    initial_private: Dict[str, Any] | None = None
    if expected_initial_state_sha256 is not None:
        init_model, init_sha = _try_reconstruct_verified_initial_model(
            seed=seed,
            expected_initial_state_sha256=expected_initial_state_sha256,
            expected_model_config=expected_model_config,
            torch=torch,
            device=device,
        )
        if init_model is not None and init_sha == expected_initial_state_sha256:
            init_result, initial_private = _run_five_conditions_on_frozen_model(
                init_model,
                trajectory,
                raster,
                records,
                expected_state_sha256=init_sha,
                torch=torch,
                actual_device=actual_device,
            )
            initial_section = {
                "available": True,
                "status": "verified_exact_seed_hash_match",
                "seed": seed,
                **init_result,
            }
        else:
            initial_section = {
                "available": False,
                "status": "unavailable_hash_mismatch",
                "seed": seed,
                "expected_state_tensor_sha256": expected_initial_state_sha256,
                "observed_state_tensor_sha256": init_sha,
            }
    else:
        initial_section = {
            "available": False,
            "status": "unavailable_not_provided",
        }

    device_verification = dict(fit._determinism_environment(torch, device, actual_device))
    # Forward-only eval/no_grad audit executes zero backward passes and zero gradients.
    device_verification["verified_compute_categories"] = [
        "trajectory",
        "raster",
        "model_parameters",
        "factor_logits",
        "loss",
    ]
    environment = {
        "torch_version": str(torch.__version__),
        "model_architecture_id": final_model.model_architecture_id,
        "model_config": asdict(config),
        "execution_variant": fit.EXECUTION_VARIANT,
        "diagnostic_decoder_version": diag.DIAGNOSTIC_DECODER_VERSION,
        "static_pool_geometry": fit.STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "safe_tensor_only_load": True,
        "optimizer_created": False,
        "parameter_updates_performed": 0,
        "device": device,
        "cuda_version": str(torch.version.cuda) if torch.version.cuda else None,
        "device_verification": device_verification,
    }

    aggregate = {
        "final_model": final_result,
        "initial_model_baseline": initial_section,
    }
    private_payload = {
        "final_model_conditions": final_private,
        "initial_model_conditions": initial_private,
    }
    return aggregate, private_payload, environment


def audit(args, *, now=None) -> Dict[str, Any]:
    now = now or datetime.now(timezone.utc)
    need(
        args.acknowledge_owner_confirmed_development_only is True,
        "development_acknowledgement_required",
    )
    head = fit.source_identity(args.expected_source_head)

    manifest, records, cached = preparation.validate_prepared(
        args.prepared_dir,
        args.expected_manifest_sha256,
        now=now,
        windows_acl_reviewed=args.acknowledge_private_windows_acl,
    )
    verified = preparation.verify_inputs(
        args.original_batch_dir,
        args.original_export,
        args.original_manifest_sha256,
        args.capture_set_sha256,
        args.writer_review_path,
        args.writer_review_sha256,
        args.fresh_batch_dir,
        args.fresh_export,
        args.fresh_manifest_sha256,
        expected_count=args.expected_count,
        acknowledge_owner_confirmed_development_only=True,
        now=now,
    )
    originals, packets, writer, _, _, current_bindings = verified
    fit.reconcile_inputs(manifest, current_bindings)

    # Verify prior diagnostic receipt and weights file hashes before reading/loading.
    prior_receipt_path = Path(os.path.abspath(Path(args.prior_receipt_path).expanduser()))
    weights_path = Path(os.path.abspath(Path(args.weights_path).expanduser()))
    prior_receipt_bytes = prior_receipt_path.read_bytes()
    need(
        _sha256_bytes(prior_receipt_bytes) == args.expected_prior_receipt_sha256,
        "audit_prior_receipt_sha_mismatch",
    )
    prior_receipt = staging.parse_json(prior_receipt_bytes)
    need(
        prior_receipt.get("prepared_manifest_sha256") == args.expected_manifest_sha256,
        "audit_prior_receipt_manifest_mismatch",
    )
    need(
        prior_receipt.get("execution_variant") == fit.EXECUTION_VARIANT
        and prior_receipt.get("state_tensor_hash_contract") == fit.STATE_TENSOR_HASH_CONTRACT
        and prior_receipt.get("diagnostic_decoder_version") == diag.DIAGNOSTIC_DECODER_VERSION,
        "audit_prior_receipt_variant_mismatch",
    )
    prior_env = prior_receipt.get("environment") or {}
    need(
        prior_env.get("model_architecture_id") == "dual-view-v2-layout-preserving"
        and prior_env.get("static_pool_geometry") == fit.STATIC_POOL_GEOMETRY,
        "audit_prior_receipt_architecture_mismatch",
    )
    need(
        prior_receipt.get("research_weights_sha256") == args.expected_weights_sha256,
        "audit_prior_receipt_weights_sha_mismatch",
    )
    weights_bytes = weights_path.read_bytes()
    need(
        _sha256_bytes(weights_bytes) == args.expected_weights_sha256,
        "audit_weights_file_sha_mismatch",
    )

    try:
        output = fetch.validate_destination(
            args.output_dir, SOURCE_ROOT, args.acknowledge_private_windows_acl
        )
    except fetch.FetchError as error:
        raise AuditError(str(error)) from None
    for source in (
        args.prepared_dir,
        args.original_batch_dir,
        args.fresh_batch_dir,
        args.original_export,
        args.writer_review_path,
        args.fresh_export,
        prior_receipt_path.parent,
        weights_path.parent,
    ):
        source_path = Path(os.path.abspath(Path(source).expanduser()))
        need(
            source_path != output
            and source_path not in output.parents
            and output not in source_path.parents,
            "audit_output_overlaps_source_or_prior_run",
        )

    # Freeze protocol BEFORE running integrity or forward checks.
    protocol = {
        "schema_version": AUDIT_PROTOCOL_VERSION,
        "audit_schema_version": AUDIT_SCHEMA_VERSION,
        "prepared_manifest_sha256": args.expected_manifest_sha256,
        "prior_receipt_sha256": args.expected_prior_receipt_sha256,
        "research_weights_sha256": args.expected_weights_sha256,
        "expected_final_state_tensor_sha256": prior_receipt["final_state_tensor_sha256"],
        "expected_initial_state_tensor_sha256": prior_receipt.get("initial_state_tensor_sha256"),
        "input_bindings": current_bindings,
        "source_head": head,
        "audit_script_sha256": staging.sha(Path(__file__).read_bytes()),
        "diagnostic_script_sha256": staging.sha(Path(diag.__file__).read_bytes()),
        "train_script_sha256": staging.sha(Path(fit.__file__).read_bytes()),
        "frozen_conditions": list(FROZEN_CONDITIONS),
        "frozen_tolerances": dict(FROZEN_TOLERANCES),
        "seed_for_optional_initial_baseline": args.seed,
        "requested_compute_device": args.device,
        "strict_deterministic_algorithms": True,
        "allow_tf32": False,
        "safe_tensor_only_load": True,
        "optimizer_steps": 0,
        "execution_variant": fit.EXECUTION_VARIANT,
        "static_pool_geometry": fit.STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "diagnostic_decoder_version": diag.DIAGNOSTIC_DECODER_VERSION,
        "output_contract_version": OUTPUT_CONTRACT_VERSION,
        "feature_schema": FEATURE_SCHEMA.as_dict(),
        "in_sample_diagnostic_only": True,
        "input_sensitivity_controls_only": True,
        "zero_ablation_is_out_of_distribution_probe": True,
        "held_out_accuracy_or_calibration_claim": False,
        "independent_ground_truth": False,
        "strict_corpus_eligible": False,
        "shipping_eligible": False,
        "eligibility": dict(staging.ELIGIBILITY),
        "audit_preflight_at": now.isoformat(),
        "authorization_snapshot_at": current_bindings["fresh_authorization_snapshot_at"],
    }
    protocol_bytes = fit.json_bytes(protocol) + b"\n"
    protocol_sha256 = staging.sha(protocol_bytes)

    integrity_summary = audit_input_integrity(records, originals, packets, writer, cached)
    sensitivity_aggregate, private_payload, environment = run_frozen_sensitivity_from_cached(
        records,
        cached,
        weights_bytes,
        expected_weights_sha256=args.expected_weights_sha256,
        expected_final_state_sha256=prior_receipt["final_state_tensor_sha256"],
        expected_initial_state_sha256=prior_receipt.get("initial_state_tensor_sha256"),
        expected_model_config=prior_env["model_config"],
        seed=args.seed,
        device=args.device,
    )
    need(fit.source_identity(args.expected_source_head) == head, "audit_source_changed_during_run")

    private_report = {
        "schema_version": AUDIT_SCHEMA_VERSION,
        "protocol_sha256": protocol_sha256,
        "in_sample_diagnostic_only": True,
        "input_sensitivity_controls_only": True,
        "zero_ablation_is_out_of_distribution_probe": True,
        "held_out_accuracy_or_calibration_claim": False,
        "strict_corpus_eligible": False,
        "input_integrity": integrity_summary,
        "sensitivity_summary": sensitivity_aggregate,
        "private_conditions": private_payload,
    }
    private_bytes = fit.json_bytes(private_report) + b"\n"
    private_sha256 = staging.sha(private_bytes)

    receipt = {
        "schema_version": AUDIT_SCHEMA_VERSION,
        "protocol_sha256": protocol_sha256,
        "private_report_sha256": private_sha256,
        "source_head": head,
        "prepared_manifest_sha256": args.expected_manifest_sha256,
        "prior_receipt_sha256": args.expected_prior_receipt_sha256,
        "research_weights_sha256": args.expected_weights_sha256,
        "record_count": len(records),
        "writer_count": 1,
        "input_integrity": integrity_summary,
        "sensitivity": sensitivity_aggregate,
        "environment": environment,
        "in_sample_diagnostic_only": True,
        "input_sensitivity_controls_only": True,
        "zero_ablation_is_out_of_distribution_probe": True,
        "held_out_accuracy_or_calibration_claim": False,
        "independent_ground_truth": False,
        "independent_human_reader_count": 0,
        "strict_corpus_eligible": False,
        "evaluation_performed": False,
        "calibrated": False,
        "shipping_eligible": False,
        "eligibility": dict(staging.ELIGIBILITY),
    }

    review._publish(
        output,
        {
            "sensitivity-protocol.json": protocol_bytes,
            "private-sensitivity-report.json": private_bytes,
            "sensitivity-receipt.json": fit.json_bytes(receipt) + b"\n",
            ".gitignore": b"*\n!.gitignore\n",
        },
        args.acknowledge_private_windows_acl,
    )
    return receipt


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description=__doc__)
    for name in (
        "prepared-dir",
        "expected-manifest-sha256",
        "expected-source-head",
        "original-batch-dir",
        "original-export",
        "original-manifest-sha256",
        "capture-set-sha256",
        "writer-review-path",
        "writer-review-sha256",
        "fresh-batch-dir",
        "fresh-export",
        "fresh-manifest-sha256",
        "prior-receipt-path",
        "expected-prior-receipt-sha256",
        "weights-path",
        "expected-weights-sha256",
        "output-dir",
    ):
        result.add_argument("--" + name, required=True)
    result.add_argument("--expected-count", type=int, default=10)
    result.add_argument("--seed", type=int, default=fit.SEED)
    result.add_argument("--device", choices=("cpu", "cuda"), default="cuda")
    result.add_argument("--acknowledge-owner-confirmed-development-only", action="store_true")
    result.add_argument("--acknowledge-private-windows-acl", action="store_true")
    return result


def main(argv=None) -> int:
    try:
        args = parser().parse_args(argv)
        receipt = audit(args)
        print(fit.json_bytes(receipt).decode())
        return 0
    except (
        AuditError,
        fit.FitError,
        preparation.ExperimentError,
        review.ReviewError,
        staging.StagingError,
        OSError,
        KeyError,
        TypeError,
        ValueError,
        RuntimeError,
    ):
        # Never print private inputs, labels, predictions, paths or library text.
        print("owner_input_sensitivity_audit_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
