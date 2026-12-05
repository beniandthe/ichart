#!/usr/bin/env python3
"""Bounded owner-confirmed learning diagnostic, separate from the strict corpus.

Measures pre-fit and post-fit masked loss, full canonical rooted-chord
predictions (via a research-only rooted-chord decoder that ignores frozen
validity/kind heads and excludes repeat before top-k), per-epoch training
losses, and in-sample training-target agreement. Per-card labels/predictions
stay strictly private in ``private-diagnostics.json``; stdout and
``diagnostic-receipt.json`` emit only content-free aggregates and hashes.
"""
from __future__ import annotations

import argparse
from dataclasses import asdict
from datetime import datetime, timezone
import importlib
import io
import math
import os
from pathlib import Path
import random
import sys
from typing import Dict, List, Mapping, Sequence, Tuple

import fetch_capture_export as fetch
import review_capture_batch as review
import stage_capture_export as staging
import train_owner_experiment as fit

SOURCE_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SOURCE_ROOT / "recognition_ml"))
from ichart_recognition_ml.chord_notation import (  # noqa: E402
    CanonicalChordLabel,
    CanonicalChordLabelError,
    Pitch,
    parse_canonical_chord_label,
)
from ichart_recognition_ml.decode import (  # noqa: E402
    DecodedCandidate,
    _Ranked,
    _Suffix,
    _log_softmax,
    _retain,
    _top_root_choices,
    _top_slash_choices,
    _top_suffix_choices,
)
from ichart_recognition_ml.models.output_contract import (  # noqa: E402
    HEAD_BY_NAME,
    OUTPUT_CONTRACT_VERSION,
    OUTPUT_HEADS,
)
from ichart_recognition_ml.schema import FEATURE_SCHEMA  # noqa: E402

DIAGNOSTIC_RUN_VERSION = "owner-confirmed-study-learning-diagnostic-v1"
DIAGNOSTIC_DECODER_VERSION = "research-rooted-chord-only-decoder-v1"
ROOTED_CATEGORICAL_HEADS = (
    "root_letter",
    "root_accidental",
    "quality",
    "extension",
    "slash_presence",
    "slash_bass_letter",
    "slash_bass_accidental",
)
ROOTED_SUPERVISED_HEADS = (
    "root_letter",
    "root_accidental",
    "quality",
    "extension",
    "alteration_logits",
    "slash_presence",
    "slash_bass_letter",
    "slash_bass_accidental",
)


def decode_rooted_chord_diagnostic_logits(
    logits_by_head: Mapping[str, Sequence[float]],
    *,
    maximum_candidate_count: int = 3,
) -> Tuple[DecodedCandidate, ...]:
    """Research-only rooted-chord decoder ignoring validity/kind and excluding repeat.

    Disabled heads (``validity`` and ``kind``) are never read or scored, so
    arbitrary values in those heads cannot alter predictions or scores. Target
    labels are never accepted or used to constrain decoded identity.
    """
    fit.need(
        type(maximum_candidate_count) is int and 1 <= maximum_candidate_count <= 3,
        "invalid_diagnostic_candidate_count",
    )
    fit.need(isinstance(logits_by_head, Mapping), "invalid_diagnostic_logits_mapping")

    validated: Dict[str, Tuple[float, ...]] = {}
    for name in ROOTED_SUPERVISED_HEADS:
        fit.need(name in logits_by_head, "missing_diagnostic_rooted_head")
        raw = logits_by_head[name]
        fit.need(not isinstance(raw, (str, bytes)), "invalid_diagnostic_head_logits")
        try:
            values = tuple(float(item) for item in raw)
        except (TypeError, ValueError):
            raise fit.FitError("invalid_diagnostic_head_logits") from None
        expected_len = len(HEAD_BY_NAME[name].labels)
        fit.need(len(values) == expected_len, "diagnostic_head_shape_mismatch")
        fit.need(all(math.isfinite(item) for item in values), "nonfinite_diagnostic_logit")
        validated[name] = values

    categorical_scores = {
        name: _log_softmax(validated[name]) for name in ROOTED_CATEGORICAL_HEADS
    }
    roots = _top_root_choices(categorical_scores)
    suffixes = _top_suffix_choices(categorical_scores, validated["alteration_logits"])
    slash_choices = _top_slash_choices(categorical_scores)

    ranked: List[_Ranked] = []
    for root in roots:
        for suffix in suffixes:
            suffix_value = suffix.value
            fit.need(isinstance(suffix_value, _Suffix), "invalid_diagnostic_suffix")
            for slash in slash_choices:
                slash_value = slash.value
                fit.need(
                    slash_value is None or isinstance(slash_value, Pitch),
                    "invalid_diagnostic_slash",
                )
                notation = CanonicalChordLabel(
                    is_repeat=False,
                    root=root.value,
                    form=suffix_value.form,
                    extension=suffix_value.extension,
                    alterations=suffix_value.alterations,
                    slash_bass=slash_value,
                )
                try:
                    canonical = notation.canonical_display
                    parsed = parse_canonical_chord_label(canonical)
                except CanonicalChordLabelError:
                    continue
                if parsed != notation:
                    continue
                _retain(
                    _Ranked(
                        canonical,
                        root.score + suffix.score + slash.score,
                        canonical,
                    ),
                    ranked,
                    maximum_candidate_count,
                )
    fit.need(bool(ranked), "diagnostic_decoder_produced_no_candidate")
    return tuple(
        DecodedCandidate(
            canonical_label=str(candidate.value),
            raw_joint_log_score=float(candidate.score),
        )
        for candidate in ranked
    )


def _evaluate_snapshot(model, trajectory, raster, records, torch, actual_device):
    """Evaluate masked loss, rooted-chord predictions, and conditional factor agreement."""
    model.eval()
    with torch.no_grad():
        logits = model(trajectory, raster)
        fit._require_compute_device(
            list(logits.values()), actual_device, "diagnostic_logit_compute_device_mismatch"
        )
        loss = fit._masked_loss(logits, records, torch)
        fit._require_compute_device(
            [loss], actual_device, "diagnostic_loss_compute_device_mismatch"
        )
        masked_loss = float(loss.detach().cpu().item())
        fit.need(math.isfinite(masked_loss), "diagnostic_nonfinite_loss")
        cpu_logits = {
            name: logits[name].detach().to(device="cpu").tolist()
            for name in ROOTED_SUPERVISED_HEADS
        }

    factor_matched = {name: 0 for name in ROOTED_SUPERVISED_HEADS}
    factor_active = {name: 0 for name in ROOTED_SUPERVISED_HEADS}
    exact_matches = 0
    private_cards = []

    for index, row in enumerate(records):
        sample_logits = {name: cpu_logits[name][index] for name in ROOTED_SUPERVISED_HEADS}
        candidates = decode_rooted_chord_diagnostic_logits(
            sample_logits, maximum_candidate_count=3
        )
        top1_label = candidates[0].canonical_label
        target_label = row["canonical_label"]
        exact_match = top1_label == target_label
        if exact_match:
            exact_matches += 1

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
        for name in ROOTED_SUPERVISED_HEADS
    }
    aggregate = {
        "masked_loss": masked_loss,
        "exact_target_agreement_count": exact_matches,
        "record_count": len(records),
        "exact_target_agreement_rate": exact_matches / len(records),
        "conditional_factor_agreement": conditional_summary,
    }
    return aggregate, private_cards


def run_diagnostic_from_cached(records, feature_bytes, *, epochs=10, seed=fit.SEED, device="cuda"):
    """Fresh-weight deterministic diagnostic fit with before/after evaluation."""
    fit.validate_fit_config(epochs, seed, device)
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
        raise fit.FitError("torch_not_installed") from None
    from ichart_recognition_ml.models.dual_view import DualViewChordModel, DualViewModelConfig

    fit.need(device != "cuda" or torch.cuda.is_available(), "cuda_not_available")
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
    fit.need(
        torch.are_deterministic_algorithms_enabled()
        and not torch.is_deterministic_algorithms_warn_only_enabled(),
        "strict_determinism_not_enabled",
    )

    config = DualViewModelConfig(dropout=0.0)
    model = fit.install_experimental_static_pooling(DualViewChordModel(config), torch).to(device)
    for name in fit.DISABLED_HEADS:
        for parameter in model.heads[name].parameters():
            parameter.requires_grad_(False)
    initial_parameters = {
        name: parameter.detach().clone() for name, parameter in model.named_parameters()
    }
    initial_state_sha256 = fit.state_tensor_sha256(model.state_dict(), torch)
    trajectory, raster = fit._tensor_inputs(records, feature_bytes, torch, device)
    actual_device = trajectory.device
    fit.need(actual_device.type == device, "requested_compute_device_not_used")
    fit._require_compute_device(
        [trajectory, raster, *model.parameters()],
        actual_device,
        "input_or_model_compute_device_mismatch",
    )

    initial_aggregate, initial_private_cards = _evaluate_snapshot(
        model, trajectory, raster, records, torch, actual_device
    )

    optimizer = torch.optim.AdamW(
        (p for p in model.parameters() if p.requires_grad),
        lr=fit.LEARNING_RATE,
        weight_decay=0.0,
    )
    epoch_losses = []
    changed = False
    for _ in range(epochs):
        model.train()
        optimizer.zero_grad(set_to_none=True)
        logits = model(trajectory, raster)
        fit._require_compute_device(
            list(logits.values()), actual_device, "logit_compute_device_mismatch"
        )
        loss = fit._masked_loss(logits, records, torch)
        fit._require_compute_device([loss], actual_device, "loss_compute_device_mismatch")
        fit.need(bool(torch.isfinite(loss).item()), "fit_nonfinite_loss")
        loss.backward()
        gradients = [p.grad for p in model.parameters() if p.requires_grad and p.grad is not None]
        fit._require_compute_device(gradients, actual_device, "gradient_compute_device_mismatch")
        fit.need(
            gradients and all(bool(torch.isfinite(g).all().item()) for g in gradients),
            "fit_nonfinite_or_missing_gradient",
        )
        changed = changed or any(bool((g != 0).any().item()) for g in gradients)
        optimizer.step()
        fit.need(
            all(bool(torch.isfinite(p).all().item()) for p in model.parameters()),
            "fit_nonfinite_weight",
        )
        epoch_losses.append(float(loss.detach().cpu().item()))

    fit.need(
        changed
        and any(
            not torch.equal(initial_parameters[name], parameter.detach())
            for name, parameter in model.named_parameters()
            if parameter.requires_grad
        ),
        "fit_no_parameter_update",
    )
    fit.need(
        all(
            torch.equal(initial_parameters[name], parameter.detach())
            for name, parameter in model.named_parameters()
            if not parameter.requires_grad
        ),
        "fit_disabled_head_changed",
    )

    final_aggregate, final_private_cards = _evaluate_snapshot(
        model, trajectory, raster, records, torch, actual_device
    )
    final_state_sha256 = fit.state_tensor_sha256(model.state_dict(), torch)
    fit.need(initial_state_sha256 != final_state_sha256, "fit_normalized_state_did_not_change")

    weights = io.BytesIO()
    torch.save({name: value.detach().cpu() for name, value in model.state_dict().items()}, weights)
    environment = {
        "torch_version": str(torch.__version__),
        "model_architecture_id": model.model_architecture_id,
        "model_config": asdict(config),
        "execution_variant": fit.EXECUTION_VARIANT,
        "diagnostic_decoder_version": DIAGNOSTIC_DECODER_VERSION,
        "static_pool_geometry": fit.STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "initial_state_tensor_sha256": initial_state_sha256,
        "final_state_tensor_sha256": final_state_sha256,
        "device_verification": fit._determinism_environment(torch, device, actual_device),
        "parameter_update_verified": True,
        "disabled_head_parameters_unchanged": True,
        "device": device,
        "cuda_version": str(torch.version.cuda) if torch.version.cuda else None,
    }
    diagnostics = {
        "initial": initial_aggregate,
        "epoch_training_losses": epoch_losses,
        "final": final_aggregate,
    }
    private_report = {
        "schema_version": DIAGNOSTIC_RUN_VERSION,
        "diagnostic_decoder_version": DIAGNOSTIC_DECODER_VERSION,
        "in_sample_diagnostic_only": True,
        "independent_ground_truth": False,
        "strict_corpus_eligible": False,
        "initial_summary": initial_aggregate,
        "epoch_training_losses": epoch_losses,
        "final_summary": final_aggregate,
        "initial_cards": initial_private_cards,
        "final_cards": final_private_cards,
    }
    return weights.getvalue(), diagnostics, private_report, environment


def diagnose(args, *, now=None):
    now = now or datetime.now(timezone.utc)
    fit.need(
        args.acknowledge_owner_confirmed_development_only is True,
        "development_acknowledgement_required",
    )
    fit.validate_fit_config(args.epochs, args.seed, args.device)
    head = fit.source_identity(args.expected_source_head)
    import prepare_owner_experiment as preparation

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
    originals, _, writer, _, _, current_bindings = verified
    fit.reconcile_inputs(manifest, current_bindings)
    fit.validate_training_rows(records, originals, writer)
    try:
        output = fetch.validate_destination(
            args.output_dir, SOURCE_ROOT, args.acknowledge_private_windows_acl
        )
    except fetch.FetchError as error:
        raise fit.FitError(str(error)) from None
    for source in (
        args.prepared_dir,
        args.original_batch_dir,
        args.fresh_batch_dir,
        args.original_export,
        args.writer_review_path,
        args.fresh_export,
    ):
        source_path = Path(os.path.abspath(Path(source).expanduser()))
        fit.need(
            source_path != output
            and source_path not in output.parents
            and output not in source_path.parents,
            "fit_output_overlaps_source",
        )

    protocol = {
        "schema_version": DIAGNOSTIC_RUN_VERSION,
        "diagnostic_decoder_version": DIAGNOSTIC_DECODER_VERSION,
        "prepared_manifest_sha256": args.expected_manifest_sha256,
        "input_bindings": current_bindings,
        "source_head": head,
        "source_script_sha256": staging.sha(Path(__file__).read_bytes()),
        "train_script_sha256": staging.sha(Path(fit.__file__).read_bytes()),
        "seed": args.seed,
        "epochs": args.epochs,
        "learning_rate": fit.LEARNING_RATE,
        "batching": "single-whole-owner-batch",
        "initialization": "fresh-random-no-checkpoint-load",
        "augmentation": None,
        "disabled_heads": list(fit.DISABLED_HEADS),
        "execution_variant": fit.EXECUTION_VARIANT,
        "static_pool_geometry": fit.STATIC_POOL_GEOMETRY,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "requested_compute_device": args.device,
        "strict_deterministic_algorithms": True,
        "allow_tf32": False,
        "output_contract_version": OUTPUT_CONTRACT_VERSION,
        "feature_schema": FEATURE_SCHEMA.as_dict(),
        "label_source": "participant-confirmed-intent-with-self-assessed-match",
        "in_sample_diagnostic_only": True,
        "independent_human_reader_count": 0,
        "independent_ground_truth": False,
        "strict_corpus_eligible": False,
        "eligibility": dict(staging.ELIGIBILITY),
        "evaluation_performed": False,
        "calibrated": False,
        "shipping_eligible": False,
        "fit_preflight_at": now.isoformat(),
        "authorization_snapshot_at": current_bindings["fresh_authorization_snapshot_at"],
        "authorization_is_point_in_time": True,
        "reconcile_authorization_before_each_reuse": True,
    }
    protocol_bytes = fit.json_bytes(protocol) + b"\n"
    protocol_sha256 = staging.sha(protocol_bytes)  # Frozen before model construction/fit.

    weights, diagnostics, private_report, environment = run_diagnostic_from_cached(
        records, cached, epochs=args.epochs, seed=args.seed, device=args.device
    )
    fit.need(fit.source_identity(args.expected_source_head) == head, "fit_source_changed_during_run")
    fit.need(
        environment["execution_variant"] == fit.EXECUTION_VARIANT
        and environment["state_tensor_hash_contract"] == fit.STATE_TENSOR_HASH_CONTRACT
        and environment["diagnostic_decoder_version"] == DIAGNOSTIC_DECODER_VERSION,
        "fit_execution_variant_not_observed",
    )

    private_bytes = fit.json_bytes(private_report) + b"\n"
    private_sha256 = staging.sha(private_bytes)
    receipt = {
        "schema_version": DIAGNOSTIC_RUN_VERSION,
        "diagnostic_decoder_version": DIAGNOSTIC_DECODER_VERSION,
        "run_protocol_sha256": protocol_sha256,
        "source_head": head,
        "record_count": len(records),
        "writer_count": 1,
        "prepared_manifest_sha256": args.expected_manifest_sha256,
        "research_weights_sha256": staging.sha(weights),
        "private_diagnostics_sha256": private_sha256,
        "initial_masked_loss": diagnostics["initial"]["masked_loss"],
        "epoch_training_losses": diagnostics["epoch_training_losses"],
        "final_masked_loss": diagnostics["final"]["masked_loss"],
        "initial_target_agreement_count": diagnostics["initial"]["exact_target_agreement_count"],
        "final_target_agreement_count": diagnostics["final"]["exact_target_agreement_count"],
        "initial_conditional_factor_agreement": diagnostics["initial"][
            "conditional_factor_agreement"
        ],
        "final_conditional_factor_agreement": diagnostics["final"]["conditional_factor_agreement"],
        "execution_variant": fit.EXECUTION_VARIANT,
        "state_tensor_hash_contract": fit.STATE_TENSOR_HASH_CONTRACT,
        "initial_state_tensor_sha256": environment["initial_state_tensor_sha256"],
        "final_state_tensor_sha256": environment["final_state_tensor_sha256"],
        "in_sample_diagnostic_only": True,
        "training_losses_are_not_accuracy": True,
        "environment": environment,
        "fit_completed": True,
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
            "run-protocol.json": protocol_bytes,
            "research-weights.pt": weights,
            "private-diagnostics.json": private_bytes,
            "diagnostic-receipt.json": fit.json_bytes(receipt) + b"\n",
            ".gitignore": b"*\n!.gitignore\n",
        },
        args.acknowledge_private_windows_acl,
    )
    return receipt


def parser():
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
        "output-dir",
    ):
        result.add_argument("--" + name, required=True)
    result.add_argument("--expected-count", type=int, default=10)
    result.add_argument("--epochs", type=int, default=10)
    result.add_argument("--seed", type=int, default=fit.SEED)
    result.add_argument("--device", choices=("cpu", "cuda"), default="cuda")
    result.add_argument("--acknowledge-owner-confirmed-development-only", action="store_true")
    result.add_argument("--acknowledge-private-windows-acl", action="store_true")
    return result


def main(argv=None):
    try:
        args = parser().parse_args(argv)
        receipt = diagnose(args)
        print(fit.json_bytes(receipt).decode())
        return 0
    except (
        fit.FitError,
        review.ReviewError,
        staging.StagingError,
        OSError,
        KeyError,
        TypeError,
        ValueError,
        RuntimeError,
    ):
        # Never print private inputs, labels, predictions, paths or library text.
        print("owner_learning_diagnostic_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
