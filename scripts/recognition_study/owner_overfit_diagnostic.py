#!/usr/bin/env python3
"""Scoped fixed-200-update CUDA memorization diagnostic on the existing owner ten.

Diagnostic capacity check only: strict eligibility remains false, independent
human readers remain zero, and API recognition remains parked. Does not modify
or relax ``owner_learning_diagnostic.py`` (MAX_EPOCHS=10), shared normal model
or decoder code, or strict corpus gates.

Enforces:
- Current exact-batch consent/retention/deletion reconciliation and full input
  re-encoding integrity before any update.
- Fixed recipe anchored to original 10-epoch receipt: seed 17, AdamW lr=1e-3,
  weight_decay=0.0, dropout=0.0, static avgpool, strict determinism, no TF32.
- Full 64-hex initial state hash gate before step 1.
- Full 64-hex step-10 state hash AND exact step-10 post-update masked loss gate
  BEFORE step 11 (aborts without retry on mismatch).
- Hard stop at exactly 200 updates with frozen milestone evaluations at updates
  0, 1, 10, 25, 50, 100, 150, and 200. No success-based early stopping and no
  extension.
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
import sys
from typing import Any, Dict, List, Mapping, Sequence, Tuple

import fetch_capture_export as fetch
import owner_input_sensitivity_audit as sensitivity
import owner_learning_diagnostic as diag
import prepare_owner_experiment as preparation
import review_capture_batch as review
import stage_capture_export as staging
import train_owner_experiment as fit

SOURCE_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SOURCE_ROOT / "recognition_ml"))
from ichart_recognition_ml.models.output_contract import (  # noqa: E402
    OUTPUT_CONTRACT_VERSION,
    OUTPUT_HEADS,
)
from ichart_recognition_ml.schema import FEATURE_SCHEMA  # noqa: E402

OVERFIT_SCHEMA_VERSION = "owner-confirmed-study-overfit-diagnostic-v1"
OVERFIT_PROTOCOL_VERSION = "owner-confirmed-study-overfit-protocol-v1"

FIXED_UPDATES = 200
ANCHOR_STEP = 10
MILESTONE_UPDATES = (0, 1, 10, 25, 50, 100, 150, 200)
FIXED_SEED = fit.SEED
FIXED_LEARNING_RATE = fit.LEARNING_RATE
FIXED_WEIGHT_DECAY = 0.0
FIXED_DROPOUT = 0.0


class OverfitError(ValueError):
    """Fixed content-free error code; never contains private labels, IDs, or paths."""


def need(condition: bool, code: str) -> None:
    if not condition:
        raise OverfitError(code)


def _is_full_sha256(value: Any) -> bool:
    return (
        isinstance(value, str)
        and len(value) == 64
        and all(ch in "0123456789abcdef" for ch in value)
    )


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _evaluate_milestone_snapshot(
    model,
    trajectory,
    raster,
    records: Sequence[Mapping[str, Any]],
    *,
    step: int,
    torch,
    actual_device,
) -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Evaluate post-update masked loss, top-1/top-3 exactness, and conditional factors."""
    model.eval()
    with torch.no_grad():
        logits = model(trajectory, raster)
        fit._require_compute_device(
            list(logits.values()), actual_device, "overfit_eval_logit_device_mismatch"
        )
        loss = fit._masked_loss(logits, records, torch)
        fit._require_compute_device([loss], actual_device, "overfit_eval_loss_device_mismatch")
        masked_loss = float(loss.detach().cpu().item())
        need(math.isfinite(masked_loss), "overfit_eval_nonfinite_loss")
        cpu_logits = {
            name: logits[name].detach().to(device="cpu").tolist()
            for name in diag.ROOTED_SUPERVISED_HEADS
        }

    state_sha = fit.state_tensor_sha256(model.state_dict(), torch)
    factor_matched = {name: 0 for name in diag.ROOTED_SUPERVISED_HEADS}
    factor_active = {name: 0 for name in diag.ROOTED_SUPERVISED_HEADS}
    exact_matches = 0
    top3_matches = 0
    top1_counter: Counter[str] = Counter()
    private_cards: List[Dict[str, Any]] = []

    for index, row in enumerate(records):
        sample_logits = {name: cpu_logits[name][index] for name in diag.ROOTED_SUPERVISED_HEADS}
        candidates = diag.decode_rooted_chord_diagnostic_logits(
            sample_logits, maximum_candidate_count=3
        )
        top1_label = candidates[0].canonical_label
        top3_labels = [item.canonical_label for item in candidates]
        target_label = row["canonical_label"]
        exact_match = top1_label == target_label
        in_top3 = target_label in top3_labels
        if exact_match:
            exact_matches += 1
        if in_top3:
            top3_matches += 1
        top1_counter[top1_label] += 1

        card_factor_matches = {}
        for head in OUTPUT_HEADS:
            if head.name in fit.DISABLED_HEADS:
                continue
            if not row["factor_active"][head.name]:
                continue
            factor_active[head.name] += 1
            head_logits = sample_logits[head.name]
            target_value = row["factor_values"][head.name]
            if head.is_independent_bernoulli:
                predicted_bits = [1 if value > 0.0 else 0 for value in head_logits]
                matched = predicted_bits == [int(x) for x in target_value]
            else:
                predicted_index = max(
                    range(len(head_logits)), key=lambda i: (head_logits[i], -i)
                )
                matched = predicted_index == int(target_value)
            if matched:
                factor_matched[head.name] += 1
            card_factor_matches[head.name] = matched

        private_cards.append(
            {
                "update_step": step,
                "review_id": row["review_id"],
                "packet_sha256": row["source_bindings"]["canonical_packet_sha256"],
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
            }
        )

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
    n = len(records)
    aggregate = {
        "update_step": step,
        "state_tensor_sha256": state_sha,
        "post_update_masked_loss": masked_loss,
        "record_count": n,
        "exact_target_agreement_count": exact_matches,
        "exact_target_agreement_rate": exact_matches / n,
        "target_in_top3_count": top3_matches,
        "target_in_top3_rate": top3_matches / n,
        "distinct_top1_prediction_count": len(top1_counter),
        "modal_top1_prediction_count": max(top1_counter.values()) if top1_counter else 0,
        "conditional_factor_agreement": conditional_summary,
    }
    return aggregate, private_cards


def run_overfit_diagnostic_from_cached(
    records: Sequence[Mapping[str, Any]],
    cached_features: Mapping[str, bytes],
    *,
    expected_initial_state_sha256: str,
    expected_step10_state_sha256: str,
    expected_step10_post_update_loss: float,
    total_updates: int = FIXED_UPDATES,
    milestones: Sequence[int] = MILESTONE_UPDATES,
    seed: int = FIXED_SEED,
    device: str = "cuda",
) -> Tuple[bytes, Dict[str, Any], Dict[str, Any], Dict[str, Any]]:
    """Run fixed-recipe deterministic memorization diagnostic with step-0 and step-10 gates."""
    need(type(total_updates) is int and total_updates >= ANCHOR_STEP, "overfit_invalid_total_updates")
    need(type(seed) is int and seed == FIXED_SEED, "overfit_seed_must_be_17")
    need(device in ("cpu", "cuda"), "overfit_unsupported_device")
    need(_is_full_sha256(expected_initial_state_sha256), "overfit_invalid_initial_state_sha256")
    need(_is_full_sha256(expected_step10_state_sha256), "overfit_invalid_step10_state_sha256")
    need(
        isinstance(expected_step10_post_update_loss, (int, float))
        and math.isfinite(float(expected_step10_post_update_loss)),
        "overfit_invalid_step10_loss",
    )
    milestone_set = set(milestones)
    need(
        0 in milestone_set and ANCHOR_STEP in milestone_set and total_updates in milestone_set,
        "overfit_milestones_must_include_0_10_and_final",
    )
    need(
        all(type(m) is int and 0 <= m <= total_updates for m in milestone_set),
        "overfit_invalid_milestone_step",
    )
    need(
        os.environ.get("TORCH_ALLOW_TF32_CUBLAS_OVERRIDE") != "1",
        "conflicting_tf32_cublas_override",
    )
    if device == "cuda":
        workspace = os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")
        need(workspace in (":4096:8", ":16:8"), "invalid_deterministic_cuda_workspace")
    try:
        torch = importlib.import_module("torch")
    except ImportError:
        raise OverfitError("torch_not_installed") from None
    from ichart_recognition_ml.models.dual_view import DualViewChordModel, DualViewModelConfig

    need(device != "cuda" or torch.cuda.is_available(), "cuda_not_available")
    random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)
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

    config = DualViewModelConfig(dropout=FIXED_DROPOUT)
    model = fit.install_experimental_static_pooling(DualViewChordModel(config), torch).to(device)
    for name in fit.DISABLED_HEADS:
        for parameter in model.heads[name].parameters():
            parameter.requires_grad_(False)
    initial_parameters = {
        name: parameter.detach().clone() for name, parameter in model.named_parameters()
    }
    initial_state_sha256 = fit.state_tensor_sha256(model.state_dict(), torch)
    # GATE A: Full 64-hex initial state match BEFORE step 1.
    need(
        initial_state_sha256 == expected_initial_state_sha256,
        "overfit_initial_state_hash_mismatch",
    )

    trajectory, raster = fit._tensor_inputs(records, cached_features, torch, device)
    actual_device = trajectory.device
    need(actual_device.type == device, "requested_compute_device_not_used")
    fit._require_compute_device(
        [trajectory, raster, *model.parameters()],
        actual_device,
        "input_or_model_compute_device_mismatch",
    )

    milestones_summary: Dict[str, Dict[str, Any]] = {}
    private_milestones: Dict[str, List[Dict[str, Any]]] = {}

    snap0, cards0 = _evaluate_milestone_snapshot(
        model, trajectory, raster, records, step=0, torch=torch, actual_device=actual_device
    )
    milestones_summary["0"] = snap0
    private_milestones["0"] = cards0

    optimizer = torch.optim.AdamW(
        (p for p in model.parameters() if p.requires_grad),
        lr=FIXED_LEARNING_RATE,
        weight_decay=FIXED_WEIGHT_DECAY,
    )
    step_training_losses: List[float] = []
    step10_gate_verified = False
    changed = False

    for step in range(1, total_updates + 1):
        model.train()
        optimizer.zero_grad(set_to_none=True)
        logits = model(trajectory, raster)
        fit._require_compute_device(
            list(logits.values()), actual_device, "logit_compute_device_mismatch"
        )
        loss = fit._masked_loss(logits, records, torch)
        fit._require_compute_device([loss], actual_device, "loss_compute_device_mismatch")
        need(bool(torch.isfinite(loss).item()), "overfit_nonfinite_loss")
        loss.backward()
        gradients = [p.grad for p in model.parameters() if p.requires_grad and p.grad is not None]
        fit._require_compute_device(gradients, actual_device, "gradient_compute_device_mismatch")
        need(
            bool(gradients) and all(bool(torch.isfinite(g).all().item()) for g in gradients),
            "overfit_nonfinite_or_missing_gradient",
        )
        changed = changed or any(bool((g != 0).any().item()) for g in gradients)
        optimizer.step()
        need(
            all(bool(torch.isfinite(p).all().item()) for p in model.parameters()),
            "overfit_nonfinite_weight",
        )
        step_training_losses.append(float(loss.detach().cpu().item()))

        if step in milestone_set:
            snap, cards = _evaluate_milestone_snapshot(
                model,
                trajectory,
                raster,
                records,
                step=step,
                torch=torch,
                actual_device=actual_device,
            )
            milestones_summary[str(step)] = snap
            private_milestones[str(step)] = cards

            # GATE B: BEFORE step 11, require exact FULL 64-hex step-10 state hash
            # AND exact step-10 post-update masked loss from trusted original receipt.
            if step == ANCHOR_STEP:
                need(
                    snap["state_tensor_sha256"] == expected_step10_state_sha256,
                    "overfit_step10_state_hash_mismatch",
                )
                need(
                    snap["post_update_masked_loss"] == float(expected_step10_post_update_loss),
                    "overfit_step10_post_update_loss_mismatch",
                )
                step10_gate_verified = True

    need(step10_gate_verified, "overfit_step10_gate_not_verified")
    need(len(step_training_losses) == total_updates, "overfit_incomplete_update_count")
    need(
        changed
        and any(
            not torch.equal(initial_parameters[name], parameter.detach())
            for name, parameter in model.named_parameters()
            if parameter.requires_grad
        ),
        "overfit_no_parameter_update",
    )
    need(
        all(
            torch.equal(initial_parameters[name], parameter.detach())
            for name, parameter in model.named_parameters()
            if not parameter.requires_grad
        ),
        "overfit_disabled_head_changed",
    )

    final_state_sha256 = milestones_summary[str(total_updates)]["state_tensor_sha256"]
    need(initial_state_sha256 != final_state_sha256, "overfit_normalized_state_did_not_change")

    weights_buf = io.BytesIO()
    torch.save(
        {name: value.detach().cpu() for name, value in model.state_dict().items()},
        weights_buf,
    )

    environment = {
        "torch_version": str(torch.__version__),
        "model_architecture_id": model.model_architecture_id,
        "model_config": asdict(config),
        "execution_variant": fit.EXECUTION_VARIANT,
        "diagnostic_decoder_version": diag.DIAGNOSTIC_DECODER_VERSION,
        "static_pool_geometry": fit.STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "initial_state_tensor_sha256": initial_state_sha256,
        "step10_state_tensor_sha256": milestones_summary[str(ANCHOR_STEP)]["state_tensor_sha256"],
        "final_state_tensor_sha256": final_state_sha256,
        "initial_state_gate_verified": True,
        "step10_anchor_gate_verified": True,
        "parameter_update_verified": True,
        "disabled_head_parameters_unchanged": True,
        "device": device,
        "cuda_version": str(torch.version.cuda) if torch.version.cuda else None,
        "device_verification": fit._determinism_environment(torch, device, actual_device),
    }

    aggregate = {
        "total_updates": total_updates,
        "milestone_updates": sorted(milestone_set),
        "step_training_losses": step_training_losses,
        "milestones": milestones_summary,
    }
    private_report = {
        "schema_version": OVERFIT_SCHEMA_VERSION,
        "diagnostic_decoder_version": diag.DIAGNOSTIC_DECODER_VERSION,
        "memorization_diagnostic_only": True,
        "in_sample_diagnostic_only": True,
        "generalization_or_calibration_claim": False,
        "independent_ground_truth": False,
        "strict_corpus_eligible": False,
        "total_updates": total_updates,
        "step_training_losses": step_training_losses,
        "milestones_summary": milestones_summary,
        "milestone_cards": private_milestones,
    }
    return weights_buf.getvalue(), aggregate, private_report, environment


def overfit_diagnose(args, *, now=None) -> Dict[str, Any]:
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
    integrity_summary = sensitivity.audit_input_integrity(
        records, originals, packets, writer, cached
    )

    # Verify trusted original 10-epoch receipt for step-0 and step-10 anchor gates.
    prior_receipt_path = Path(os.path.abspath(Path(args.prior_receipt_path).expanduser()))
    prior_receipt_bytes = prior_receipt_path.read_bytes()
    need(
        _sha256_bytes(prior_receipt_bytes) == args.expected_prior_receipt_sha256,
        "overfit_prior_receipt_sha_mismatch",
    )
    prior_receipt = staging.parse_json(prior_receipt_bytes)
    need(
        prior_receipt.get("prepared_manifest_sha256") == args.expected_manifest_sha256,
        "overfit_prior_receipt_manifest_mismatch",
    )
    need(
        prior_receipt.get("execution_variant") == fit.EXECUTION_VARIANT
        and prior_receipt.get("state_tensor_hash_contract") == fit.STATE_TENSOR_HASH_CONTRACT
        and prior_receipt.get("diagnostic_decoder_version") == diag.DIAGNOSTIC_DECODER_VERSION,
        "overfit_prior_receipt_variant_mismatch",
    )
    prior_env = prior_receipt.get("environment") or {}
    need(
        prior_env.get("model_architecture_id") == "dual-view-v2-layout-preserving"
        and prior_env.get("static_pool_geometry") == fit.STATIC_POOL_GEOMETRY,
        "overfit_prior_receipt_architecture_mismatch",
    )
    expected_initial_state_sha = prior_receipt.get("initial_state_tensor_sha256")
    expected_step10_state_sha = prior_receipt.get("final_state_tensor_sha256")
    expected_step10_loss = prior_receipt.get("final_masked_loss")
    need(_is_full_sha256(expected_initial_state_sha), "overfit_prior_receipt_missing_initial_sha")
    need(_is_full_sha256(expected_step10_state_sha), "overfit_prior_receipt_missing_step10_sha")
    need(
        isinstance(expected_step10_loss, (int, float))
        and math.isfinite(float(expected_step10_loss)),
        "overfit_prior_receipt_missing_step10_loss",
    )

    try:
        output = fetch.validate_destination(
            args.output_dir, SOURCE_ROOT, args.acknowledge_private_windows_acl
        )
    except fetch.FetchError as error:
        raise OverfitError(str(error)) from None
    for source in (
        args.prepared_dir,
        args.original_batch_dir,
        args.fresh_batch_dir,
        args.original_export,
        args.writer_review_path,
        args.fresh_export,
        prior_receipt_path.parent,
    ):
        source_path = Path(os.path.abspath(Path(source).expanduser()))
        need(
            source_path != output
            and source_path not in output.parents
            and output not in source_path.parents,
            "overfit_output_overlaps_source_or_prior_run",
        )

    # Predeclare and freeze protocol BEFORE model construction or any gradient step.
    protocol = {
        "schema_version": OVERFIT_PROTOCOL_VERSION,
        "overfit_schema_version": OVERFIT_SCHEMA_VERSION,
        "prepared_manifest_sha256": args.expected_manifest_sha256,
        "prior_10ep_receipt_sha256": args.expected_prior_receipt_sha256,
        "expected_initial_state_tensor_sha256": expected_initial_state_sha,
        "expected_step10_state_tensor_sha256": expected_step10_state_sha,
        "expected_step10_post_update_masked_loss": float(expected_step10_loss),
        "input_bindings": current_bindings,
        "source_head": head,
        "overfit_script_sha256": staging.sha(Path(__file__).read_bytes()),
        "diagnostic_script_sha256": staging.sha(Path(diag.__file__).read_bytes()),
        "train_script_sha256": staging.sha(Path(fit.__file__).read_bytes()),
        "fixed_updates": FIXED_UPDATES,
        "anchor_step": ANCHOR_STEP,
        "milestone_updates": list(MILESTONE_UPDATES),
        "hard_stop_no_early_stop": True,
        "no_extension_if_unmemorized": True,
        "seed": FIXED_SEED,
        "learning_rate": FIXED_LEARNING_RATE,
        "weight_decay": FIXED_WEIGHT_DECAY,
        "dropout": FIXED_DROPOUT,
        "optimizer": "AdamW",
        "batching": "single-whole-owner-batch",
        "initialization": "fresh-random-no-checkpoint-load",
        "augmentation": None,
        "disabled_heads": list(fit.DISABLED_HEADS),
        "execution_variant": fit.EXECUTION_VARIANT,
        "static_pool_geometry": fit.STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "diagnostic_decoder_version": diag.DIAGNOSTIC_DECODER_VERSION,
        "requested_compute_device": args.device,
        "strict_deterministic_algorithms": True,
        "allow_tf32": False,
        "output_contract_version": OUTPUT_CONTRACT_VERSION,
        "feature_schema": FEATURE_SCHEMA.as_dict(),
        "label_source": "participant-confirmed-intent-with-self-assessed-match",
        "memorization_diagnostic_only": True,
        "in_sample_diagnostic_only": True,
        "generalization_or_calibration_claim": False,
        "independent_human_reader_count": 0,
        "independent_ground_truth": False,
        "strict_corpus_eligible": False,
        "eligibility": dict(staging.ELIGIBILITY),
        "evaluation_performed": False,
        "calibrated": False,
        "shipping_eligible": False,
        "preflight_at": now.isoformat(),
        "authorization_snapshot_at": current_bindings["fresh_authorization_snapshot_at"],
        "authorization_is_point_in_time": True,
        "reconcile_authorization_before_each_reuse": True,
    }
    protocol_bytes = fit.json_bytes(protocol) + b"\n"
    protocol_sha256 = staging.sha(protocol_bytes)

    weights, aggregate, private_report, environment = run_overfit_diagnostic_from_cached(
        records,
        cached,
        expected_initial_state_sha256=expected_initial_state_sha,
        expected_step10_state_sha256=expected_step10_state_sha,
        expected_step10_post_update_loss=float(expected_step10_loss),
        total_updates=FIXED_UPDATES,
        milestones=MILESTONE_UPDATES,
        seed=FIXED_SEED,
        device=args.device,
    )
    need(fit.source_identity(args.expected_source_head) == head, "overfit_source_changed_during_run")

    private_report["protocol_sha256"] = protocol_sha256
    private_bytes = fit.json_bytes(private_report) + b"\n"
    private_sha256 = staging.sha(private_bytes)
    weights_sha256 = staging.sha(weights)

    receipt = {
        "schema_version": OVERFIT_SCHEMA_VERSION,
        "protocol_sha256": protocol_sha256,
        "source_head": head,
        "record_count": len(records),
        "writer_count": 1,
        "prepared_manifest_sha256": args.expected_manifest_sha256,
        "prior_10ep_receipt_sha256": args.expected_prior_receipt_sha256,
        "input_bindings": current_bindings,
        "input_integrity": integrity_summary,
        "research_weights_sha256": weights_sha256,
        "private_report_sha256": private_sha256,
        "total_updates": FIXED_UPDATES,
        "milestone_updates": list(MILESTONE_UPDATES),
        "initial_state_tensor_sha256": environment["initial_state_tensor_sha256"],
        "step10_state_tensor_sha256": environment["step10_state_tensor_sha256"],
        "final_state_tensor_sha256": environment["final_state_tensor_sha256"],
        "initial_state_gate_verified": True,
        "step10_anchor_gate_verified": True,
        "milestones": aggregate["milestones"],
        "step_training_losses": aggregate["step_training_losses"],
        "execution_variant": fit.EXECUTION_VARIANT,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "diagnostic_decoder_version": diag.DIAGNOSTIC_DECODER_VERSION,
        "environment": environment,
        "fit_completed": True,
        "memorization_diagnostic_only": True,
        "in_sample_diagnostic_only": True,
        "training_losses_are_not_accuracy": True,
        "generalization_or_calibration_claim": False,
        "independent_human_reader_count": 0,
        "independent_ground_truth": False,
        "strict_corpus_eligible": False,
        "evaluation_performed": False,
        "calibrated": False,
        "shipping_eligible": False,
        "eligibility": dict(staging.ELIGIBILITY),
    }

    review._publish(
        output,
        {
            "overfit-protocol.json": protocol_bytes,
            "research-weights.pt": weights,
            "private-overfit-report.json": private_bytes,
            "overfit-receipt.json": fit.json_bytes(receipt) + b"\n",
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
        "output-dir",
    ):
        result.add_argument("--" + name, required=True)
    result.add_argument("--expected-count", type=int, default=10)
    result.add_argument("--device", choices=("cpu", "cuda"), default="cuda")
    result.add_argument("--acknowledge-owner-confirmed-development-only", action="store_true")
    result.add_argument("--acknowledge-private-windows-acl", action="store_true")
    return result


def main(argv=None) -> int:
    try:
        args = parser().parse_args(argv)
        receipt = overfit_diagnose(args)
        print(fit.json_bytes(receipt).decode())
        return 0
    except (
        OverfitError,
        sensitivity.AuditError,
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
        print("owner_overfit_diagnostic_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
