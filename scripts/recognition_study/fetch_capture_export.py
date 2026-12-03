#!/usr/bin/env python3
"""Fetch one authorized study grant through this machine's linked Supabase CLI.

Private export and staging files stay outside repositories and cloud folders.
The CLI owns authentication. This helper never reads, prints or transfers its
credentials. Console output is metadata only; staging remains review-only.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import threading

import stage_capture_export as staging

PROJECT_REF = "pausvvwoazbvmzyrebwl"
MAX_RECORDS = 10
MAX_CLI_RESPONSE = staging.MAX_FILE * 2 + 1024 * 1024
MAX_CLI_ERROR = 64 * 1024


class FetchError(ValueError):
    """Fixed, content-free failure bucket safe for console and checkpoints."""


def require(condition, code):
    if not condition:
        raise FetchError(code)


def _no_symlinks(path):
    for entry in (path, *path.parents):
        require(not entry.is_symlink(), "symlink_path")


def _cloud_path(path):
    names = [part.casefold() for part in path.parts]
    markers = {"dropbox", "icloud", "icloud drive", "mobile documents", "cloudstorage",
               "google drive", "googledrive", "my drive"}
    if any(part in markers or part.startswith("onedrive") for part in names):
        return True
    home = Path.home().resolve()
    return any(parent == home / name or home / name in parent.parents
               for name in ("Documents", "Desktop") for parent in (path,))


def validate_destination(output_dir, workdir, windows_acl_reviewed=False, platform_name=None):
    """Windows callers must inspect the private destination ACL before attesting.

    A POSIX chmod cannot establish a Windows ACL, so it is never represented as
    proof of Windows privacy. Repository/cloud paths and symlinks fail closed.
    """
    output = Path(os.path.abspath(Path(output_dir).expanduser()))
    _no_symlinks(output)
    require(output.parent.is_dir(), "output_parent_missing")
    require(not output.exists(), "output_exists")
    require(not _cloud_path(output), "cloud_output_forbidden")
    require(workdir not in output.parents and output != workdir, "repository_output_forbidden")
    require(not any((parent / ".git").exists() or (parent / ".git").is_symlink()
                    for parent in (output, *output.parents)), "repository_output_forbidden")
    if (platform_name or os.name) == "nt":
        require(windows_acl_reviewed, "windows_private_acl_review_required")
    return output


def validate_workdir(value):
    path = Path(os.path.abspath(Path(value).expanduser()))
    _no_symlinks(path)
    require(path.is_dir(), "linked_workspace_missing")
    project_file = path / "supabase" / ".temp" / "project-ref"
    _no_symlinks(project_file)
    require(project_file.is_file() and project_file.stat().st_size <= 128,
            "linked_project_missing")
    try:
        linked_ref = project_file.read_text(encoding="utf-8").strip()
    except (OSError, UnicodeError):
        raise FetchError("linked_project_unreadable") from None
    require(linked_ref == PROJECT_REF, "linked_project_mismatch")
    return path


def _terminate(process):
    try:
        if os.name == "nt":
            subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=5, check=False, shell=False)
        else:
            os.killpg(process.pid, signal.SIGKILL)
    except (OSError, subprocess.SubprocessError):
        pass
    try:
        process.kill()
    except OSError:
        pass


class CLIQueryRunner:
    """Capture bounded output without forwarding raw CLI diagnostics or rows."""

    def __init__(self, workdir, cli="supabase", timeout_seconds=60,
                 maximum_response_bytes=MAX_CLI_RESPONSE, command_prefix=None, sql_parent=None):
        self.workdir = workdir
        self.timeout = timeout_seconds
        self.maximum_response = maximum_response_bytes
        self.sql_parent = Path(sql_parent) if sql_parent is not None else Path(tempfile.gettempdir()).resolve()
        _no_symlinks(self.sql_parent)
        require(self.sql_parent.is_dir(), "sql_parent_missing")
        if command_prefix is None:
            executable = shutil.which(str(cli))
            require(executable is not None, "supabase_cli_unavailable")
            command_prefix = [executable]
        self.command_prefix = list(command_prefix)

    def __call__(self, query):
        # SQL can start with '--' comments, so a positional SQL argument can
        # be mistaken for a CLI flag. A private --file also keeps grant IDs
        # out of process arguments and ordinary command-history diagnostics.
        with tempfile.TemporaryDirectory(prefix=".recognition-study-sql-", dir=self.sql_parent) as name:
            directory = Path(name)
            if os.name != "nt":
                directory.chmod(0o700)
            query_path = directory / "reviewed-query.sql"
            _private_write(query_path, query.encode("utf-8"))
            return self._run(query_path)

    def _run(self, query_path):
        command = self.command_prefix + ["db", "query", "--linked", "--workdir", str(self.workdir),
                                         "--output", "json", "--file", str(query_path)]
        # Authentication remains with the local CLI. Disable inherited debug
        # controls rather than creating verbose SQL/HTTP diagnostic output.
        env = {key: value for key, value in os.environ.items()
               if key not in {"DEBUG", "SUPABASE_DEBUG", "SUPABASE_TRACE", "SUPABASE_LOG_LEVEL",
                              "PGOPTIONS", "NODE_OPTIONS", "PYTHONINSPECT", "PYTHONSTARTUP"}}
        env["NO_COLOR"] = "1"
        try:
            process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                       stderr=subprocess.PIPE, env=env, shell=False,
                                       start_new_session=os.name != "nt")
        except OSError:
            raise FetchError("supabase_cli_unavailable") from None
        exceeded = threading.Event()
        failed = threading.Event()
        output = []

        def drain(stream, maximum, collect):
            count = 0
            try:
                while True:
                    chunk = stream.read(64 * 1024)
                    if not chunk:
                        break
                    count += len(chunk)
                    if count > maximum:
                        exceeded.set()
                        _terminate(process)
                        break
                    if collect:
                        output.append(chunk)
            except (OSError, ValueError):
                failed.set()
            finally:
                stream.close()

        threads = [threading.Thread(target=drain, args=(process.stdout, self.maximum_response, True), daemon=True),
                   threading.Thread(target=drain, args=(process.stderr, MAX_CLI_ERROR, False), daemon=True)]
        for thread in threads:
            thread.start()
        timed_out = False
        try:
            process.wait(timeout=self.timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            _terminate(process)
            process.wait(timeout=5)
        finally:
            for thread in threads:
                thread.join(timeout=5)
            if any(thread.is_alive() for thread in threads):
                _terminate(process)
                for thread in threads:
                    thread.join(timeout=5)
        require(not timed_out, "supabase_cli_timeout")
        require(not exceeded.is_set(), "supabase_cli_response_too_large")
        require(not failed.is_set() and not any(thread.is_alive() for thread in threads),
                "supabase_cli_output_failed")
        require(process.returncode == 0, "supabase_cli_failed")
        try:
            value = staging.parse_json(b"".join(output))
        except staging.StagingError:
            raise FetchError("invalid_cli_json") from None
        require(isinstance(value, dict) and set(value) == {"rows", "boundary", "warning"}
                and isinstance(value["rows"], list), "invalid_cli_response_shape")
        return value["rows"]


def _private_write(path, data):
    with path.open("xb") as stream:
        stream.write(data)
    if os.name != "nt":
        path.chmod(0o600)


def capture_set_sha256(records_path):
    """Bind immutable captures independently of each fresh export timestamp.

    Only this digest leaves the private directory. The capture identifiers
    remain inside validated records and this in-process canonical hash input.
    """
    records = [staging.parse_json(line) for line in records_path.read_bytes().splitlines()]
    keys = ("capture_id", "canonical_packet_sha256", "envelope_sha256", "signed_grant_sha256")
    bindings = [{key: record[key] for key in keys} for record in records]
    bindings.sort(key=lambda item: item["capture_id"])
    return staging.sha(staging.json_bytes(bindings))


def fetch_capture_export(supabase_workdir, grant_artifact_sha256, output_dir, *, cli="supabase",
                         windows_acl_reviewed=False, runner=None, now=None):
    require(isinstance(grant_artifact_sha256, str)
            and staging.SHA.fullmatch(grant_artifact_sha256) is not None, "invalid_grant_artifact_hash")
    workdir = validate_workdir(supabase_workdir)
    output = validate_destination(output_dir, workdir, windows_acl_reviewed)
    runner = runner or CLIQueryRunner(workdir, cli=cli, sql_parent=output.parent)
    # Only an exact artifact digest supplied through a trusted handoff selects
    # a grant. No account, wildcard, most-recent or all-writers selection exists.
    lookup = ("BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY; "
              "SELECT authorization_id::text AS authorization_id, signed_grant_sha256 "
              "FROM private.recognition_study_capture_grants "
              "WHERE signed_grant_sha256='" + grant_artifact_sha256 + "' "
              "AND prompt_plan_version='coverage-pilot-v2' LIMIT 2; COMMIT;")
    rows = runner(lookup)
    require(isinstance(rows, list) and len(rows) == 1, "exact_grant_not_found_or_ambiguous")
    grant = rows[0]
    require(isinstance(grant, dict) and set(grant) == {"authorization_id", "signed_grant_sha256"}
            and grant["signed_grant_sha256"] == grant_artifact_sha256, "grant_artifact_mismatch")
    try:
        grant_id = staging.uuid(grant["authorization_id"])
    except staging.StagingError:
        raise FetchError("invalid_grant_identity") from None
    sql = staging.export_sql(grant_id, MAX_RECORDS)
    require(sql.count(")::text\nFROM private.recognition_study_raw_captures") == 1,
            "unsupported_export_query_shape")
    sql = sql.replace(")::text\nFROM private.recognition_study_raw_captures",
                      ")::text AS private_capture_jsonl\nFROM private.recognition_study_raw_captures")
    rows = runner(sql)
    require(isinstance(rows, list) and 0 < len(rows) <= MAX_RECORDS, "empty_or_oversized_capture_export")
    lines = []
    for item in rows:
        require(isinstance(item, dict) and set(item) == {"private_capture_jsonl"}
                and isinstance(item["private_capture_jsonl"], str), "invalid_export_row_shape")
        try:
            row = staging.parse_json(item["private_capture_jsonl"])
            require(isinstance(row, dict) and isinstance(row.get("grant"), dict)
                    and row["grant"].get("authorization_id") == grant_id
                    and row["grant"].get("signed_grant_sha256") == grant_artifact_sha256,
                    "export_grant_mismatch")
            line = staging.json_bytes(row) + b"\n"
        except staging.StagingError:
            raise FetchError("invalid_export_json") from None
        require(len(line) <= staging.MAX_LINE, "export_row_too_large")
        lines.append(line)
    data = b"".join(lines)
    require(len(data) <= staging.MAX_FILE, "export_too_large")
    temporary = Path(tempfile.mkdtemp(prefix=".recognition-study-fetch-", dir=output.parent))
    try:
        if os.name != "nt":
            temporary.chmod(0o700)
        export_path = temporary / "capture-export.jsonl"
        _private_write(temporary / ".gitignore", b"*\n!.gitignore\n")
        _private_write(export_path, data)
        try:
            manifest = staging.stage(export_path, temporary / "batch", staging.sha(data),
                                     max_records=MAX_RECORDS, now=now)
        except staging.StagingError:
            raise FetchError("export_validation_failed") from None
        metadata = dict(ok=True, project_ref=PROJECT_REF,
                        grant_artifact_sha256=grant_artifact_sha256,
                        record_count=manifest["record_count"], writer_count=manifest["writer_count"],
                        input_export_sha256=manifest["input_export_sha256"],
                        manifest_sha256=staging.sha((temporary / "batch" / "manifest.json").read_bytes()),
                        capture_set_sha256=capture_set_sha256(temporary / "batch" / "records.jsonl"),
                        eligibility=manifest["eligibility"])
        require(metadata["eligibility"] == staging.ELIGIBILITY, "unexpected_corpus_eligibility")
        _private_write(temporary / "fetch-receipt.json", staging.json_bytes(metadata) + b"\n")
        # Exclusive reservation prevents overwriting a previously staged batch.
        # Leave any interrupted partial destination for inspection; never purge it.
        output.mkdir(mode=0o700)
        for child in sorted(temporary.iterdir(), key=lambda item: item.name == "fetch-receipt.json"):
            child.rename(output / child.name)
        return metadata
    finally:
        shutil.rmtree(temporary)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--supabase-workdir", required=True, type=Path)
    parser.add_argument("--grant-artifact-sha256", required=True)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--supabase-cli", default="supabase", help="Existing local Supabase CLI executable")
    parser.add_argument("--acknowledge-private-windows-acl", action="store_true",
                        help="Attest the private destination ACL was inspected; required on Windows")
    args = parser.parse_args(argv)
    try:
        metadata = fetch_capture_export(args.supabase_workdir, args.grant_artifact_sha256,
                                        args.output_dir, cli=args.supabase_cli,
                                        windows_acl_reviewed=args.acknowledge_private_windows_acl)
        print(json.dumps(metadata, sort_keys=True))
        return 0
    except (FetchError, OSError, subprocess.SubprocessError) as error:
        print("Private capture fetch failed: " + (str(error) if isinstance(error, FetchError)
                                                  else "local_execution_failed"), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
