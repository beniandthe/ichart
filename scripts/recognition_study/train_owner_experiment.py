#!/usr/bin/env python3
"""Bounded owner-confirmed development fit, separate from the strict corpus.

This command never loads an existing checkpoint, evaluates accuracy, calibrates
acceptance, exports Core ML, or modifies a production model. It uses the same
full-chord feature/model contracts but records self-confirmed supervision.
"""
from __future__ import annotations

import argparse
from dataclasses import asdict
from datetime import datetime, timezone
import hashlib
import importlib
import io
import json
import math
import os
from pathlib import Path
import random
import struct
import subprocess
import sys

import fetch_capture_export as fetch
import review_capture_batch as review
import stage_capture_export as staging

SOURCE_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SOURCE_ROOT / "recognition_ml"))
from ichart_recognition_ml.models.output_contract import (  # noqa: E402
    OUTPUT_CONTRACT_VERSION, OUTPUT_HEADS, factorize_canonical_label,
)
from ichart_recognition_ml.schema import FEATURE_SCHEMA  # noqa: E402

RUN_VERSION = "owner-confirmed-study-development-fit-v1"
MAX_EPOCHS = 10
SEED = 17
LEARNING_RATE = 1e-3
DISABLED_HEADS = ("validity", "kind")
EXECUTION_VARIANT = "owner-confirmed-static-avgpool-v1"
STATE_TENSOR_HASH_CONTRACT = "owner-study-state-tensors-f32-little-endian-v1"
STATIC_POOL_GEOMETRY = {
    "trajectory": {"input_spatial": [64], "output_spatial": [8], "kernel": [8]},
    "raster": {"input_spatial": [12, 32], "output_spatial": [3, 8], "kernel": [4, 4]},
}


class FitError(ValueError):
    """Content-free error codes; no raw labels or private identities in errors."""


def need(condition, code):
    if not condition:
        raise FitError(code)


def json_bytes(value):
    """Fit metrics use finite JSON numbers; this is not the capture wire format."""
    return json.dumps(value, sort_keys=True, separators=(",", ":"),
                      ensure_ascii=False, allow_nan=False).encode("utf-8")


def target_contract(label):
    """Full notation targets; positive-only data cannot train acceptance/kind."""
    value = factorize_canonical_label(label)
    values = {key: [int(x) for x in item] if isinstance(item, tuple) else item
              for key, item in value.values.items()}
    active = dict(value.active)
    for name in DISABLED_HEADS:
        active[name] = False
    return values, active


def validate_fit_config(epochs, seed, device):
    need(type(epochs) is int and 1 <= epochs <= MAX_EPOCHS, "invalid_epoch_bound")
    need(type(seed) is int and 0 <= seed <= 2**31 - 1, "invalid_seed")
    need(device in ("cpu", "cuda"), "unsupported_fit_device")


def source_identity(expected_head):
    need(isinstance(expected_head, str) and len(expected_head) == 40
         and all(c in "0123456789abcdef" for c in expected_head), "invalid_source_head")
    try:
        current = subprocess.run(["git", "-C", str(SOURCE_ROOT), "rev-parse", "HEAD"],
            capture_output=True, text=True, timeout=10, check=True).stdout.strip()
        dirty = subprocess.run(["git", "-C", str(SOURCE_ROOT), "status", "--porcelain"],
            capture_output=True, text=True, timeout=10, check=True).stdout
    except (OSError, subprocess.SubprocessError):
        raise FitError("source_identity_unavailable") from None
    need(current == expected_head and not dirty, "source_not_exact_clean_pin")
    return current


def validate_training_rows(records, original_records, writer_review):
    need(1 <= len(records) <= 10 and len(records) == len(original_records), "fit_record_count_mismatch")
    original = {row["capture_id"]: row for row in original_records}
    by_binding = {card["review_id"]: card for card in writer_review["cards"]}
    expected_writer = writer_review["actor"]["id_hash"]
    seen = set()
    for row in records:
        capture = row["capture_id"]
        need(capture in original and capture not in seen, "fit_capture_set_mismatch")
        seen.add(capture)
        source = original[capture]
        review_id = staging.sha((capture + ":" + source["source_row_sha256"]).encode())
        card = by_binding[review_id]
        need(row["writer_id_hash"] == source["writer_id_hash"] == expected_writer,
             "fit_writer_binding_mismatch")
        need(row["split"] == "development", "fit_role_not_development")
        need(card["outcome"] == "canonical-notation" and card["own_handwriting"] is True
             and card["prompt_matches"] is True, "fit_writer_evidence_missing")
        need(row["canonical_label"] == card["canonical_label"] == source["prompted_intent"]["displayText"],
             "fit_label_binding_mismatch")
        values, active = target_contract(row["canonical_label"])
        need(row["factor_values"] == values and row["factor_active"] == active,
             "fit_target_or_mask_mismatch")
    return records


def reconcile_inputs(manifest, current_bindings):
    """The preparation snapshot and the fresh fit-use snapshot stay distinct."""
    previous = manifest["input_bindings"]
    immutable = {key: value for key, value in previous.items() if not key.startswith("fresh_")}
    fresh_immutable = {key: value for key, value in current_bindings.items() if not key.startswith("fresh_")}
    need(immutable == fresh_immutable, "fit_preparation_source_mismatch")
    need(current_bindings["fresh_consent_event_watermark"] >= previous["fresh_consent_event_watermark"],
         "fit_consent_watermark_regressed")
    need(staging.time_value(current_bindings["fresh_authorization_snapshot_at"]) >
         staging.time_value(previous["fresh_authorization_snapshot_at"]),
         "fit_requires_new_post_preparation_authorization_snapshot")
    need(current_bindings["fresh_export_sha256"] != previous["fresh_export_sha256"]
         and current_bindings["fresh_manifest_sha256"] != previous["fresh_manifest_sha256"],
         "fit_requires_new_authorization_export")


def _tensor_inputs(records, feature_bytes, torch, device):
    trajectories, rasters = [], []
    for row in records:
        trajectory = feature_bytes[row["trajectory"]["relative_path"]]
        raster = feature_bytes[row["raster"]["relative_path"]]
        need(len(trajectory) == FEATURE_SCHEMA.trajectory_byte_count
             and len(raster) == FEATURE_SCHEMA.raster_byte_count, "fit_feature_size_mismatch")
        floats = struct.unpack("<" + str(FEATURE_SCHEMA.trajectory_value_count) + "f", trajectory)
        need(all(math.isfinite(x) for x in floats), "fit_feature_nonfinite")
        trajectories.append(floats)
        rasters.append(tuple(raster))
    trajectory_tensor = torch.tensor(trajectories, dtype=torch.float32, device=device).reshape(
        len(records), *FEATURE_SCHEMA.trajectory_shape)
    raster_tensor = torch.tensor(rasters, dtype=torch.float32, device=device).reshape(
        len(records), FEATURE_SCHEMA.raster_height, FEATURE_SCHEMA.raster_width, 1) / 255.0
    return trajectory_tensor, raster_tensor


def _masked_loss(logits, records, torch):
    losses = []
    for head in OUTPUT_HEADS:
        if head.name in DISABLED_HEADS:
            continue
        indices = [i for i, row in enumerate(records) if row["factor_active"][head.name]]
        if not indices:
            continue
        selected = logits[head.name][indices]
        values = [records[i]["factor_values"][head.name] for i in indices]
        if head.is_independent_bernoulli:
            target = torch.tensor(values, dtype=selected.dtype, device=selected.device)
            losses.append(torch.nn.functional.binary_cross_entropy_with_logits(selected, target))
        else:
            target = torch.tensor(values, dtype=torch.long, device=selected.device)
            losses.append(torch.nn.functional.cross_entropy(selected, target))
    need(bool(losses), "fit_has_no_supervised_heads")
    return torch.stack(losses).mean()


def state_tensor_sha256(state, torch):
    """Hash sorted, typed, shaped tensor values, never a Torch ZIP/pickle file.

    The experiment's model state is dense float32. Restricting that domain makes
    the hash contract explicit rather than treating arbitrary tensor storage or
    serialization metadata as equivalent model values. CPU readback is only for
    hashing; it is not a CPU training fallback.
    """
    need(sys.byteorder == "little", "unsupported_state_hash_byte_order")
    need(isinstance(state, dict) and bool(state), "invalid_state_hash_mapping")
    digest = hashlib.sha256((STATE_TENSOR_HASH_CONTRACT + "\0").encode("ascii"))
    for name in sorted(state):
        need(isinstance(name, str), "invalid_state_tensor_name")
        tensor = state[name]
        need(isinstance(tensor, torch.Tensor) and tensor.layout == torch.strided
             and tensor.dtype == torch.float32, "unsupported_state_tensor_type")
        value = tensor.detach().to(device="cpu").contiguous()
        need(bool(torch.isfinite(value).all().item()), "nonfinite_state_tensor")
        metadata = json_bytes({"name": name, "dtype": "float32-le", "shape": list(value.shape)})
        raw = bytes(value.reshape(-1).view(torch.uint8).tolist())
        for field in (metadata, raw):
            digest.update(struct.pack("<Q", len(field)))
            digest.update(field)
    return digest.hexdigest()


def checked_static_pool(torch, input_spatial, output_spatial, channels):
    """Create one stateless pool with fixed pre- and post-condition checks."""
    input_spatial, output_spatial = tuple(input_spatial), tuple(output_spatial)
    need(len(input_spatial) in (1, 2) and len(input_spatial) == len(output_spatial)
         and type(channels) is int and channels > 0, "invalid_static_pool_contract")
    need(all(type(before) is int and type(after) is int and before > 0 and after > 0
             and before % after == 0 for before, after in zip(input_spatial, output_spatial)),
         "nondivisible_static_pool_contract")
    kernel = tuple(before // after for before, after in zip(input_spatial, output_spatial))
    pool = (torch.nn.AvgPool1d(kernel[0], stride=kernel[0]) if len(kernel) == 1
            else torch.nn.AvgPool2d(kernel, stride=kernel))

    class CheckedStaticPool(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.pool = pool

        def forward(self, value):
            need(value.ndim == len(input_spatial) + 2 and value.shape[0] > 0
                 and value.shape[1] == channels and tuple(value.shape[2:]) == input_spatial,
                 "experimental_pool_input_shape_changed")
            result = self.pool(value)
            need(tuple(result.shape) == (value.shape[0], channels, *output_spatial),
                 "experimental_pool_output_shape_changed")
            return result

    return CheckedStaticPool()


def install_experimental_static_pooling(model, torch):
    """Patch this experiment instance only; the shared model source stays intact.

    For the frozen, exactly divisible shapes these non-overlapping static
    averages implement the same mathematical map as the adaptive pools. The
    variant is recorded because floating-point execution is still a distinct
    implementation. Unexpected architecture/shape changes fail closed.
    """
    need(tuple(FEATURE_SCHEMA.trajectory_shape) == (1, 256, 10)
         and (FEATURE_SCHEMA.raster_height, FEATURE_SCHEMA.raster_width) == (96, 256),
         "experimental_static_pool_feature_schema_changed")
    need(getattr(model, "model_architecture_id", None) == "dual-view-v2-layout-preserving"
         and len(model.trajectory_encoder) == 7 and len(model.raster_encoder) == 7,
         "experimental_static_pool_architecture_changed")
    trajectory_pool, raster_pool = model.trajectory_encoder[-1], model.raster_encoder[-1]
    need(type(trajectory_pool) is torch.nn.AdaptiveAvgPool1d and trajectory_pool.output_size == 8
         and type(raster_pool) is torch.nn.AdaptiveAvgPool2d and raster_pool.output_size == (3, 8),
         "experimental_adaptive_pool_contract_changed")
    before = tuple((name, str(value.dtype), tuple(value.shape))
                   for name, value in model.state_dict().items())
    model.trajectory_encoder[-1] = checked_static_pool(torch, (64,), (8,), model.config.trajectory_channels * 2)
    model.raster_encoder[-1] = checked_static_pool(torch, (12, 32), (3, 8), model.config.raster_channels * 2)
    after = tuple((name, str(value.dtype), tuple(value.shape))
                  for name, value in model.state_dict().items())
    need(before == after, "experimental_pool_changed_state_signature")
    return model


def _require_compute_device(values, actual_device, code):
    need(bool(values) and all(value.device == actual_device for value in values), code)


def _determinism_environment(torch, requested, actual):
    cuda = None
    if requested == "cuda":
        properties = torch.cuda.get_device_properties(actual)
        cuda = {"index": int(actual.index), "name": str(properties.name),
                "compute_capability": [int(properties.major), int(properties.minor)],
                "total_memory_bytes": int(properties.total_memory),
                "multiprocessor_count": int(properties.multi_processor_count)}
    matmul = getattr(getattr(torch.backends, "cuda", None), "matmul", None)
    cudnn = getattr(torch.backends, "cudnn", None)
    return {"requested_device": requested, "actual_compute_device": str(actual),
            "cuda_device": cuda, "all_compute_on_requested_device_verified": True,
            "verified_compute_categories": ["trajectory", "raster", "model_parameters",
                                             "factor_logits", "loss", "gradients"],
            "deterministic_algorithms_enabled": bool(torch.are_deterministic_algorithms_enabled()),
            "deterministic_warn_only": bool(torch.is_deterministic_algorithms_warn_only_enabled()),
            "cublas_workspace_config": os.environ.get("CUBLAS_WORKSPACE_CONFIG"),
            "torch_allow_tf32_cublas_override": os.environ.get("TORCH_ALLOW_TF32_CUBLAS_OVERRIDE"),
            "nvidia_tf32_override": os.environ.get("NVIDIA_TF32_OVERRIDE"),
            "cudnn_enabled": bool(cudnn.enabled) if cudnn is not None else None,
            "cudnn_version": cudnn.version() if cudnn is not None else None,
            "cudnn_benchmark": bool(cudnn.benchmark) if cudnn is not None else None,
            "cudnn_deterministic": bool(cudnn.deterministic) if cudnn is not None else None,
            "cuda_matmul_allow_tf32": bool(matmul.allow_tf32) if matmul is not None and hasattr(matmul, "allow_tf32") else None,
            "cudnn_allow_tf32": bool(cudnn.allow_tf32) if cudnn is not None and hasattr(cudnn, "allow_tf32") else None,
            "float32_matmul_precision": torch.get_float32_matmul_precision()
                if hasattr(torch, "get_float32_matmul_precision") else None}


def fit_from_cached(records, feature_bytes, *, epochs=1, seed=SEED, device="cpu"):
    """Optional Torch fit on already verified memory; no checkpoint is loaded."""
    validate_fit_config(epochs, seed, device)
    # This process-level override can force TF32 despite the backend settings
    # below. Refuse it before importing Torch or initializing any compute device.
    need(os.environ.get("TORCH_ALLOW_TF32_CUBLAS_OVERRIDE") != "1",
         "conflicting_tf32_cublas_override")
    if device == "cuda":
        workspace = os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")
        need(workspace in (":4096:8", ":16:8"), "invalid_deterministic_cuda_workspace")
    try:
        torch = importlib.import_module("torch")
    except ImportError:
        raise FitError("torch_not_installed") from None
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
    need(torch.are_deterministic_algorithms_enabled()
         and not torch.is_deterministic_algorithms_warn_only_enabled(),
         "strict_determinism_not_enabled")
    config = DualViewModelConfig(dropout=0.0)
    model = install_experimental_static_pooling(DualViewChordModel(config), torch).to(device)
    for name in DISABLED_HEADS:
        for parameter in model.heads[name].parameters():
            parameter.requires_grad_(False)
    initial_parameters = {name: parameter.detach().clone() for name, parameter in model.named_parameters()}
    initial_state_sha256 = state_tensor_sha256(model.state_dict(), torch)
    trajectory, raster = _tensor_inputs(records, feature_bytes, torch, device)
    actual_device = trajectory.device
    need(actual_device.type == device, "requested_compute_device_not_used")
    _require_compute_device([trajectory, raster, *model.parameters()], actual_device,
                            "input_or_model_compute_device_mismatch")
    optimizer = torch.optim.AdamW((p for p in model.parameters() if p.requires_grad),
                                 lr=LEARNING_RATE, weight_decay=0.0)
    losses = []
    changed = False
    for _ in range(epochs):
        model.train()
        optimizer.zero_grad(set_to_none=True)
        logits = model(trajectory, raster)
        _require_compute_device(list(logits.values()), actual_device, "logit_compute_device_mismatch")
        loss = _masked_loss(logits, records, torch)
        _require_compute_device([loss], actual_device, "loss_compute_device_mismatch")
        need(bool(torch.isfinite(loss).item()), "fit_nonfinite_loss")
        loss.backward()
        gradients = [p.grad for p in model.parameters() if p.requires_grad and p.grad is not None]
        _require_compute_device(gradients, actual_device, "gradient_compute_device_mismatch")
        need(gradients and all(bool(torch.isfinite(g).all().item()) for g in gradients),
             "fit_nonfinite_or_missing_gradient")
        changed = changed or any(bool((g != 0).any().item()) for g in gradients)
        optimizer.step()
        need(all(bool(torch.isfinite(p).all().item()) for p in model.parameters()), "fit_nonfinite_weight")
        losses.append(float(loss.detach().cpu().item()))
    need(changed and any(not torch.equal(initial_parameters[name], parameter.detach())
        for name, parameter in model.named_parameters() if parameter.requires_grad),
        "fit_no_parameter_update")
    need(all(torch.equal(initial_parameters[name], parameter.detach())
        for name, parameter in model.named_parameters() if not parameter.requires_grad),
        "fit_disabled_head_changed")
    model.eval()
    final_state_sha256 = state_tensor_sha256(model.state_dict(), torch)
    need(initial_state_sha256 != final_state_sha256, "fit_normalized_state_did_not_change")
    weights = io.BytesIO()
    # Own newly initialized model tensors only; this command has no load API.
    torch.save({name: value.detach().cpu() for name, value in model.state_dict().items()}, weights)
    return weights.getvalue(), losses, {"torch_version": str(torch.__version__),
        "model_architecture_id": model.model_architecture_id, "model_config": asdict(config),
        "execution_variant": EXECUTION_VARIANT, "static_pool_geometry": STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": STATE_TENSOR_HASH_CONTRACT,
        "initial_state_tensor_sha256": initial_state_sha256,
        "final_state_tensor_sha256": final_state_sha256,
        "device_verification": _determinism_environment(torch, device, actual_device),
        "parameter_update_verified": True, "disabled_head_parameters_unchanged": True,
        "device": device, "cuda_version": str(torch.version.cuda) if torch.version.cuda else None}


def train(args, *, now=None):
    now = now or datetime.now(timezone.utc)
    need(args.acknowledge_owner_confirmed_development_only is True, "development_acknowledgement_required")
    validate_fit_config(args.epochs, args.seed, args.device)
    head = source_identity(args.expected_source_head)
    import prepare_owner_experiment as preparation
    manifest, records, cached = preparation.validate_prepared(args.prepared_dir,
        args.expected_manifest_sha256, now=now, windows_acl_reviewed=args.acknowledge_private_windows_acl)
    verified = preparation.verify_inputs(args.original_batch_dir, args.original_export,
        args.original_manifest_sha256, args.capture_set_sha256, args.writer_review_path,
        args.writer_review_sha256, args.fresh_batch_dir, args.fresh_export,
        args.fresh_manifest_sha256, expected_count=args.expected_count,
        acknowledge_owner_confirmed_development_only=True, now=now)
    originals, _, writer, _, _, current_bindings = verified
    reconcile_inputs(manifest, current_bindings)
    validate_training_rows(records, originals, writer)
    try:
        output = fetch.validate_destination(args.output_dir, SOURCE_ROOT, args.acknowledge_private_windows_acl)
    except fetch.FetchError as error:
        raise FitError(str(error)) from None
    for source in (args.prepared_dir, args.original_batch_dir, args.fresh_batch_dir,
                   args.original_export, args.writer_review_path, args.fresh_export):
        source = Path(os.path.abspath(Path(source).expanduser()))
        need(source != output and source not in output.parents and output not in source.parents,
             "fit_output_overlaps_source")
    protocol = {"schema_version": RUN_VERSION, "prepared_manifest_sha256": args.expected_manifest_sha256,
        "input_bindings": current_bindings, "source_head": head,
        "source_script_sha256": staging.sha(Path(__file__).read_bytes()),
        "seed": args.seed, "epochs": args.epochs, "learning_rate": LEARNING_RATE,
        "batching": "single-whole-owner-batch", "initialization": "fresh-random-no-checkpoint-load",
        "augmentation": None, "disabled_heads": list(DISABLED_HEADS),
        "execution_variant": EXECUTION_VARIANT, "static_pool_geometry": STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": STATE_TENSOR_HASH_CONTRACT,
        "requested_compute_device": args.device, "strict_deterministic_algorithms": True,
        "allow_tf32": False,
        "output_contract_version": OUTPUT_CONTRACT_VERSION, "feature_schema": FEATURE_SCHEMA.as_dict(),
        "label_source": "participant-confirmed-intent-with-self-assessed-match",
        "independent_human_reader_count": 0, "independent_ground_truth": False,
        "strict_corpus_eligible": False, "eligibility": dict(staging.ELIGIBILITY),
        "evaluation_performed": False, "calibrated": False, "shipping_eligible": False,
        "fit_preflight_at": now.isoformat(),
        "authorization_snapshot_at": current_bindings["fresh_authorization_snapshot_at"],
        "authorization_is_point_in_time": True, "reconcile_authorization_before_each_reuse": True}
    protocol_bytes = json_bytes(protocol) + b"\n"
    protocol_sha256 = staging.sha(protocol_bytes)  # Frozen before model construction/fit.
    weights, losses, environment = fit_from_cached(records, cached, epochs=args.epochs,
                                                  seed=args.seed, device=args.device)
    need(source_identity(args.expected_source_head) == head, "fit_source_changed_during_run")
    need(environment["execution_variant"] == EXECUTION_VARIANT
         and environment["state_tensor_hash_contract"] == STATE_TENSOR_HASH_CONTRACT,
         "fit_execution_variant_not_observed")
    receipt = {"schema_version": RUN_VERSION, "run_protocol_sha256": protocol_sha256,
        "source_head": head, "record_count": len(records), "writer_count": 1,
        "prepared_manifest_sha256": args.expected_manifest_sha256,
        "research_weights_sha256": staging.sha(weights), "epoch_training_losses": losses,
        "execution_variant": EXECUTION_VARIANT,
        "state_tensor_hash_contract": STATE_TENSOR_HASH_CONTRACT,
        "initial_state_tensor_sha256": environment["initial_state_tensor_sha256"],
        "final_state_tensor_sha256": environment["final_state_tensor_sha256"],
        "training_losses_are_not_accuracy": True, "environment": environment,
        "fit_completed": True, "independent_human_reader_count": 0,
        "independent_ground_truth": False, "strict_corpus_eligible": False,
        "evaluation_performed": False, "calibrated": False, "shipping_eligible": False,
        "eligibility": dict(staging.ELIGIBILITY)}
    review._publish(output, {"run-protocol.json": protocol_bytes, "research-weights.pt": weights,
        "fit-receipt.json": json_bytes(receipt) + b"\n", ".gitignore": b"*\n!.gitignore\n"},
        args.acknowledge_private_windows_acl)
    return receipt


def parser():
    result = argparse.ArgumentParser(description=__doc__)
    for name in ("prepared-dir", "expected-manifest-sha256", "expected-source-head",
                 "original-batch-dir", "original-export", "original-manifest-sha256",
                 "capture-set-sha256", "writer-review-path", "writer-review-sha256",
                 "fresh-batch-dir", "fresh-export", "fresh-manifest-sha256", "output-dir"):
        result.add_argument("--" + name, required=True)
    result.add_argument("--expected-count", type=int, default=10)
    result.add_argument("--epochs", type=int, default=1)
    result.add_argument("--seed", type=int, default=SEED)
    result.add_argument("--device", choices=("cpu", "cuda"), default="cpu")
    result.add_argument("--acknowledge-owner-confirmed-development-only", action="store_true")
    result.add_argument("--acknowledge-private-windows-acl", action="store_true")
    return result


def main(argv=None):
    try:
        args = parser().parse_args(argv)
        receipt = train(args)
        print(json_bytes(receipt).decode())
        return 0
    except (FitError, review.ReviewError, staging.StagingError, OSError, KeyError, TypeError, ValueError, RuntimeError):
        # Never print private inputs, labels, paths or a backend/library message.
        print("owner_development_fit_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
