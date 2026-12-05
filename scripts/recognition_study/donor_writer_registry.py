#!/usr/bin/env python3
"""Offline private writer/split reservation, never enrollment or corpus admission.

``identity-sql`` only writes a reviewed read-only projection; it never executes
SQL. An operator must separately authorize and execute that query. The pinned
JSON digest and acknowledgement below record that operator's assertion. They
do NOT authenticate a database response, establish actual consent, prove that
two opaque aliases denote different people, or authorize capture/human access.

Stores contain immutable snapshot directories and one atomically replaced
CURRENT metadata pointer. Append compares the expected pointer under an
exclusive directory lock. Interrupted locks are never stolen automatically.
All outputs remain private, ineligible, candidate-only, and outside Git/cloud.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
from uuid import UUID

import fetch_capture_export as fetch
import review_capture_batch as review
import stage_capture_export as staging

SOURCE_ROOT = Path(__file__).resolve().parents[2]
REGISTRY_VERSION = "recognition-study-private-writer-registry-v1"
IDENTITY_VERSION = "recognition-study-private-identity-projection-v1"
CURRENT_VERSION = "recognition-study-private-writer-current-v1"
RECEIPT_VERSION = "recognition-study-writer-registration-receipt-v1"
MAX_PRIVATE_BYTES = 1024 * 1024
ROLES = ("development", "calibration", "sealed-evaluation")
VERSION = re.compile(r"[a-z0-9][a-z0-9._-]{0,127}\Z")


class RegistryError(ValueError):
    """Fixed content-free error code; never interpolate a private value."""


def need(condition, code):
    if not condition:
        raise RegistryError(code)


def exact(value, fields, code):
    need(type(value) is dict and set(value) == set(fields.split()), code)


def digest(value):
    need(type(value) is str and staging.SHA.fullmatch(value) is not None, "invalid_sha256")
    return value


def canonical_uuid(value):
    need(type(value) is str, "invalid_uuid")
    try:
        need(str(UUID(value)) == value, "invalid_uuid")
    except (ValueError, AttributeError):
        raise RegistryError("invalid_uuid") from None
    return value


def utc(value):
    need(type(value) is str and len(value) <= 64, "invalid_utc_timestamp")
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        raise RegistryError("invalid_utc_timestamp") from None
    need(result.tzinfo is not None and result.utcoffset() == timedelta(0), "timestamp_requires_utc")
    return result


def writer_hash(protected_writer_id):
    return staging.sha((staging.WRITER_NAMESPACE + canonical_uuid(protected_writer_id)).encode())


def _json_bytes(value):
    return staging.json_bytes(value) + b"\n"


def _parse(data):
    try:
        return staging.parse_json(data)
    except (staging.StagingError, UnicodeError, ValueError):
        raise RegistryError("invalid_private_json") from None


def _private_path(value, *, windows_acl_reviewed=False, file=False):
    path = Path(os.path.abspath(Path(value).expanduser()))
    try:
        fetch._no_symlinks(path)
        need(not fetch._cloud_path(path), "cloud_private_path_forbidden")
        need(not any((p / ".git").exists() or (p / ".git").is_symlink()
                     for p in (path, *path.parents)), "repository_private_path_forbidden")
        need(path.is_file() if file else path.is_dir(), "private_path_missing")
        if os.name == "nt":
            need(windows_acl_reviewed, "windows_private_acl_review_required")
        else:
            need(path.stat().st_mode & 0o077 == 0, "private_permissions_required")
            need(path.stat().st_uid == os.geteuid(), "private_owner_mismatch")
    except fetch.FetchError:
        raise RegistryError("symlink_private_path_forbidden") from None
    return path


def read_json_private(path, *, windows_acl_reviewed=False):
    path = _private_path(path, windows_acl_reviewed=windows_acl_reviewed, file=True)
    try:
        data = review.read_private(path, MAX_PRIVATE_BYTES)
    except review.ReviewError:
        raise RegistryError("private_input_unreadable") from None
    return _parse(data), data


def identity_projection_sql(consent_record_id):
    """Generate a single-participant, no-ink read-only projection; execute separately."""
    consent = canonical_uuid(consent_record_id)
    return f"""-- PRIVATE IDENTITY METADATA: separate operator authorization required.
-- This file does not enroll, accept consent, request a grant, or select ink.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT jsonb_build_object(
  'schema_version', '{IDENTITY_VERSION}',
  'project_ref', '{fetch.PROJECT_REF}',
  'snapshot_at', to_char(transaction_timestamp() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
  'consent_record_id', c.consent_record_id,
  'owner_account_id', c.owner_id,
  'protected_writer_id', c.protected_writer_id,
  'writer_id_hash', encode(extensions.digest(convert_to('{staging.WRITER_NAMESPACE}' || c.protected_writer_id::text,'UTF8'),'sha256'),'hex'),
  'authority_version', c.authority_version,
  'consent_status', c.status,
  'withdrawn_at', c.withdrawn_at,
  'consent_scope', c.scope,
  'raw_stroke_donation_authorized', c.raw_stroke_donation_authorized,
  'consent_record_sha256', c.consent_record_sha256,
  'policy_presentation_id', c.presentation_id,
  'policy_presentation_sha256', c.presentation_sha256,
  'policy_enabled', p.enabled,
  'consent_artifact_matches', encode(extensions.digest(c.consent_artifact,'sha256'),'hex') = c.consent_record_sha256,
  'policy_artifact_matches', encode(extensions.digest(p.presentation_artifact,'sha256'),'hex') = c.presentation_sha256,
  'account_writer_binding_matches', w.owner_id = c.owner_id AND w.protected_writer_id = c.protected_writer_id)
FROM private.recognition_study_consents c
JOIN private.recognition_study_writer_registry w
  ON (w.owner_id,w.protected_writer_id)=(c.owner_id,c.protected_writer_id)
JOIN private.recognition_study_consent_policy_presentations p
  ON (p.presentation_id,p.presentation_sha256)=(c.presentation_id,c.presentation_sha256)
WHERE c.consent_record_id = '{consent}'::uuid;
COMMIT;
"""


def validate_identity(value, *, now=None):
    now = now or datetime.now(timezone.utc)
    exact(value, "schema_version project_ref snapshot_at consent_record_id owner_account_id protected_writer_id writer_id_hash authority_version consent_status withdrawn_at consent_scope raw_stroke_donation_authorized consent_record_sha256 policy_presentation_id policy_presentation_sha256 policy_enabled consent_artifact_matches policy_artifact_matches account_writer_binding_matches", "invalid_identity_fields")
    need(value["schema_version"] == IDENTITY_VERSION and value["project_ref"] == fetch.PROJECT_REF,
         "identity_contract_mismatch")
    for key in ("consent_record_id", "owner_account_id", "protected_writer_id"):
        canonical_uuid(value[key])
    digest(value["writer_id_hash"])
    need(value["writer_id_hash"] == writer_hash(value["protected_writer_id"]), "writer_hash_mismatch")
    need(value["authority_version"] == "server-authored-v1"
         and value["consent_scope"] == staging.SCOPE, "identity_authority_mismatch")
    need(value["consent_status"] == "active" and value["withdrawn_at"] is None,
         "consent_not_active")
    for key in ("raw_stroke_donation_authorized", "policy_enabled", "consent_artifact_matches",
                "policy_artifact_matches", "account_writer_binding_matches"):
        need(value[key] is True, "identity_authorization_binding_invalid")
    for key in ("consent_record_sha256", "policy_presentation_sha256"):
        digest(value[key])
    need(type(value["policy_presentation_id"]) is str
         and VERSION.fullmatch(value["policy_presentation_id"]) is not None, "invalid_policy_id")
    snapshot = utc(value["snapshot_at"])
    need(now - timedelta(minutes=15) <= snapshot <= now + timedelta(minutes=5), "stale_identity_snapshot")
    return value


ENTRY_FIELDS = "physical_person_id owner_account_id protected_writer_id writer_id_hash split_role split_status reserved_at identity_snapshot_sha256 consent_record_id consent_record_sha256 policy_presentation_id policy_presentation_sha256"


def validate_registry(document):
    exact(document, "schema_version revision previous_registry_sha256 created_at writers strict_eligibility independent_human_reader_count capture_authorized authority_authenticated_by_tool", "invalid_registry_fields")
    need(document["schema_version"] == REGISTRY_VERSION, "registry_contract_mismatch")
    revision = document["revision"]
    need(type(revision) is int and 1 <= revision <= 1000000, "invalid_registry_revision")
    previous = document["previous_registry_sha256"]
    need((revision == 1 and previous is None) or (revision > 1 and type(previous) is str),
         "invalid_registry_history")
    if previous is not None:
        digest(previous)
    created = utc(document["created_at"])
    need(document["strict_eligibility"] is False and document["capture_authorized"] is False
         and document["authority_authenticated_by_tool"] is False
         and type(document["independent_human_reader_count"]) is int
         and document["independent_human_reader_count"] == 0, "registry_eligibility_claim_forbidden")
    writers = document["writers"]
    need(type(writers) is list and 1 <= len(writers) <= 1024, "invalid_writer_count")
    people, accounts, protected, hashes, consents = {}, set(), set(), set(), set()
    for entry in writers:
        exact(entry, ENTRY_FIELDS, "invalid_writer_entry_fields")
        for key in ("physical_person_id", "owner_account_id", "protected_writer_id", "consent_record_id"):
            canonical_uuid(entry[key])
        for key in ("writer_id_hash", "identity_snapshot_sha256", "consent_record_sha256", "policy_presentation_sha256"):
            digest(entry[key])
        need(entry["writer_id_hash"] == writer_hash(entry["protected_writer_id"]), "writer_hash_mismatch")
        need(entry["split_role"] in ROLES and entry["split_status"] == "candidate", "invalid_writer_role")
        need(type(entry["policy_presentation_id"]) is str
             and VERSION.fullmatch(entry["policy_presentation_id"]) is not None, "invalid_policy_id")
        need(utc(entry["reserved_at"]) <= created, "registry_timestamp_order_invalid")
        person = entry["physical_person_id"]
        need(person not in people or people[person] == entry["split_role"], "physical_person_cross_split_collision")
        people[person] = entry["split_role"]
        for value, seen in ((entry["owner_account_id"], accounts), (entry["protected_writer_id"], protected),
                            (entry["writer_id_hash"], hashes), (entry["consent_record_id"], consents)):
            need(value not in seen, "duplicate_writer_identity")
            seen.add(value)
    return document


def writer_for(registry, writer_id_hash):
    validate_registry(registry)
    digest(writer_id_hash)
    found = [entry for entry in registry["writers"] if entry["writer_id_hash"] == writer_id_hash]
    need(len(found) == 1, "writer_not_registered")
    return found[0]


def reserve_identity(previous, identity, physical_person_id, *, split_role="sealed-evaluation",
                     identity_snapshot_sha256, previous_registry_sha256=None, now=None):
    """Pure snapshot construction; the file store supplies serialized CAS publication."""
    now = now or datetime.now(timezone.utc)
    validate_identity(identity, now=now)
    canonical_uuid(physical_person_id)
    digest(identity_snapshot_sha256)
    need(split_role in ROLES, "invalid_writer_role")
    if previous is None:
        need(previous_registry_sha256 is None, "unexpected_previous_registry")
        writers, revision = [], 1
    else:
        validate_registry(previous)
        need(digest(previous_registry_sha256) == staging.sha(_json_bytes(previous)), "previous_registry_hash_mismatch")
        writers, revision = list(previous["writers"]), previous["revision"] + 1
        need(utc(previous["created_at"]) <= now, "registry_timestamp_order_invalid")
        for entry in writers:
            need(entry["physical_person_id"] != physical_person_id or entry["split_role"] == split_role,
                 "physical_person_cross_split_collision")
            need(entry["owner_account_id"] != identity["owner_account_id"]
                 and entry["protected_writer_id"] != identity["protected_writer_id"]
                 and entry["writer_id_hash"] != identity["writer_id_hash"], "writer_already_registered")
    writers.append(dict(physical_person_id=physical_person_id,
                        **{key: identity[key] for key in ("owner_account_id", "protected_writer_id", "writer_id_hash",
                           "consent_record_id", "consent_record_sha256", "policy_presentation_id", "policy_presentation_sha256")},
                        split_role=split_role, split_status="candidate", reserved_at=now.isoformat(),
                        identity_snapshot_sha256=identity_snapshot_sha256))
    result = dict(schema_version=REGISTRY_VERSION, revision=revision,
                  previous_registry_sha256=previous_registry_sha256, created_at=now.isoformat(), writers=writers,
                  strict_eligibility=False, independent_human_reader_count=0, capture_authorized=False,
                  authority_authenticated_by_tool=False)
    return validate_registry(result)


def _snapshot_path(store, revision, sha):
    return store / "snapshots" / f"{revision:06d}-{digest(sha)}" / "registry.json"


def load_current(store, *, windows_acl_reviewed=False):
    store = _private_path(store, windows_acl_reviewed=windows_acl_reviewed)
    current, _ = read_json_private(store / "CURRENT", windows_acl_reviewed=windows_acl_reviewed)
    exact(current, "schema_version revision registry_sha256", "invalid_current_fields")
    need(current["schema_version"] == CURRENT_VERSION
         and type(current["revision"]) is int and 1 <= current["revision"] <= 1000000, "invalid_current_contract")
    sha = digest(current["registry_sha256"])
    registry, data = read_json_private(_snapshot_path(store, current["revision"], sha),
                                       windows_acl_reviewed=windows_acl_reviewed)
    need(staging.sha(data) == sha, "current_snapshot_hash_mismatch")
    validate_registry(registry)
    need(registry["revision"] == current["revision"], "current_snapshot_revision_mismatch")
    return registry, sha


def _fsync_directory(path):
    if os.name != "nt":
        descriptor = os.open(path, os.O_RDONLY)
        try:
            os.fsync(descriptor)
        finally:
            os.close(descriptor)


def _write_current(store, registry, sha):
    current = dict(schema_version=CURRENT_VERSION, revision=registry["revision"], registry_sha256=sha)
    descriptor, temporary = tempfile.mkstemp(prefix=".CURRENT-", dir=store)
    try:
        with os.fdopen(descriptor, "wb") as handle:
            handle.write(_json_bytes(current))
            handle.flush()
            os.fsync(handle.fileno())
        if os.name != "nt":
            Path(temporary).chmod(0o600)
        os.replace(temporary, store / "CURRENT")
        _fsync_directory(store)
    finally:
        if Path(temporary).exists():
            Path(temporary).unlink()


def register(store_dir, identity_path, expected_identity_sha256, physical_person_id, *,
             create=False, expected_previous_sha256=None, split_role="sealed-evaluation",
             acknowledge_authorized_identity_read=False, windows_acl_reviewed=False, now=None):
    """Serialize one reservation. Never authenticates identity or clears collection."""
    now = now or datetime.now(timezone.utc)
    need(acknowledge_authorized_identity_read is True, "authorized_identity_read_ack_required")
    identity, identity_bytes = read_json_private(identity_path, windows_acl_reviewed=windows_acl_reviewed)
    need(staging.sha(identity_bytes) == digest(expected_identity_sha256), "identity_input_hash_mismatch")
    validate_identity(identity, now=now)
    if create:
        need(expected_previous_sha256 is None, "unexpected_previous_registry")
        try:
            store = fetch.validate_destination(store_dir, SOURCE_ROOT, windows_acl_reviewed)
        except fetch.FetchError as error:
            raise RegistryError(str(error)) from None
        store.mkdir(mode=0o700)
        (store / "snapshots").mkdir(mode=0o700)
    else:
        digest(expected_previous_sha256)
        store = _private_path(store_dir, windows_acl_reviewed=windows_acl_reviewed)
        _private_path(store / "snapshots", windows_acl_reviewed=windows_acl_reviewed)
    lock = store / ".lock"
    try:
        lock.mkdir(mode=0o700)
    except FileExistsError:
        raise RegistryError("registry_locked_no_automatic_takeover") from None
    try:
        if create:
            need(not (store / "CURRENT").exists(), "registry_already_initialized")
            previous, previous_sha = None, None
        else:
            previous, previous_sha = load_current(store, windows_acl_reviewed=windows_acl_reviewed)
            need(previous_sha == expected_previous_sha256, "stale_registry_head")
        registry = reserve_identity(previous, identity, physical_person_id, split_role=split_role,
                                    identity_snapshot_sha256=expected_identity_sha256,
                                    previous_registry_sha256=previous_sha, now=now)
        data = _json_bytes(registry)
        sha = staging.sha(data)
        receipt = dict(schema_version=RECEIPT_VERSION, registry_sha256=sha,
                       previous_registry_sha256=previous_sha, revision=registry["revision"],
                       writer_count=len(registry["writers"]), strict_eligibility=False,
                       independent_human_reader_count=0, capture_authorized=False,
                       authority_authenticated_by_tool=False, operator_authorized_identity_read_attested=True)
        snapshot_dir = _snapshot_path(store, registry["revision"], sha).parent
        try:
            review._publish(snapshot_dir, {"registry.json": data,
                            "registration-receipt.json": _json_bytes(receipt)}, windows_acl_reviewed)
        except review.ReviewError as error:
            raise RegistryError(str(error)) from None
        for path in snapshot_dir.iterdir():
            # Windows requires a writable descriptor for FlushFileBuffers.
            # r+b preserves the published bytes without truncation or rewrite.
            with path.open("r+b") as handle:
                os.fsync(handle.fileno())
        _fsync_directory(snapshot_dir)
        _fsync_directory(store / "snapshots")
        _write_current(store, registry, sha)
        return receipt
    finally:
        # Only remove the lock acquired by this invocation; abandoned locks are
        # never aged out or stolen by another invocation.
        lock.rmdir()


def prepare_identity_sql(request_path, expected_request_sha256, output_dir, *, windows_acl_reviewed=False):
    request, data = read_json_private(request_path, windows_acl_reviewed=windows_acl_reviewed)
    need(staging.sha(data) == digest(expected_request_sha256), "identity_request_hash_mismatch")
    exact(request, "consent_record_id", "invalid_identity_request_fields")
    query = identity_projection_sql(request["consent_record_id"]).encode()
    receipt = dict(schema_version="recognition-study-identity-query-receipt-v1",
                   query_sha256=staging.sha(query), query_executed=False, strict_eligibility=False,
                   independent_human_reader_count=0, capture_authorized=False)
    try:
        review._publish(output_dir, {"identity-projection.sql": query,
                        "identity-query-receipt.json": _json_bytes(receipt)}, windows_acl_reviewed)
    except review.ReviewError as error:
        raise RegistryError(str(error)) from None
    return receipt


class PrivateArgumentParser(argparse.ArgumentParser):
    """Argument errors must never echo private paths, IDs, or malformed values."""

    def error(self, message):
        raise RegistryError("invalid_cli_arguments")


def parser():
    result = PrivateArgumentParser(description=__doc__)
    commands = result.add_subparsers(dest="command", required=True)
    sql = commands.add_parser("identity-sql", help="write private read-only SQL; never execute it")
    sql.add_argument("--request-json", required=True)
    sql.add_argument("--expected-request-sha256", required=True)
    sql.add_argument("--output-dir", required=True)
    for name in ("create", "append"):
        command = commands.add_parser(name, help="publish an ineligible private registry snapshot")
        command.add_argument("--store-dir", required=True)
        command.add_argument("--identity-json", required=True)
        command.add_argument("--expected-identity-sha256", required=True)
        command.add_argument("--physical-person-id", required=True,
                             help="private opaque UUID; never a person's name")
        command.add_argument("--split-role", choices=ROLES, default="sealed-evaluation")
        command.add_argument("--acknowledge-authorized-identity-read", action="store_true")
        if name == "append":
            command.add_argument("--expected-previous-sha256", required=True)
    for command in (sql, *[commands.choices[name] for name in ("create", "append")]):
        command.add_argument("--acknowledge-private-windows-acl", action="store_true")
    return result


def main(argv=None):
    try:
        args = parser().parse_args(argv)
        if args.command == "identity-sql":
            receipt = prepare_identity_sql(args.request_json, args.expected_request_sha256,
                                           args.output_dir, windows_acl_reviewed=args.acknowledge_private_windows_acl)
        else:
            receipt = register(args.store_dir, args.identity_json, args.expected_identity_sha256,
                               args.physical_person_id, create=args.command == "create",
                               expected_previous_sha256=getattr(args, "expected_previous_sha256", None),
                               split_role=args.split_role,
                               acknowledge_authorized_identity_read=args.acknowledge_authorized_identity_read,
                               windows_acl_reviewed=args.acknowledge_private_windows_acl)
        print(staging.json_bytes(receipt).decode())
        return 0
    except (RegistryError, staging.StagingError, review.ReviewError, fetch.FetchError,
            OSError, UnicodeError, KeyError, TypeError, ValueError):
        print("donor_registry_refused", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
