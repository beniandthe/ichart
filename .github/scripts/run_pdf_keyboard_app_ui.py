#!/usr/bin/env python3
"""Two disposable offline PDF UI controls; never a replacement for the full native gate."""
import argparse
import copy
import datetime
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shlex
import shutil
import subprocess
import sys

sys.dont_write_bytecode = True
METHOD = "PDFConversionStyleChoiceUITests/testFirstKeyboardTapReceivesTypingBeforeAndAfterMeasureHandoffInBothChartStyles"
CORRECTION_METHOD = "PDFConversionStyleChoiceUITests/testExactMajorAndMinorMajorKeyboardCorrectionSavesInBothChartStyles"
METHODS = (METHOD, CORRECTION_METHOD)
SELECTIONS = tuple("iChartClarityUI/" + method for method in METHODS)
APP_FLAGS = {"DEBUG", "ICHART_PAID_SUBSCRIPTION", "ICHART_LOCAL_PLAN_QA"}
QA_FLAGS = {"ICHART_PAID_SUBSCRIPTION", "ICHART_LOCAL_PLAN_QA", "ICHART_LOCAL_QA_PLAN_PREVIEW", "ICHART_STAGING_STOREKIT_PRODUCTS", "ICHART_COORDINATED_STAGING_QA"}
ENV_ALLOWLIST = {"HOME", "LANG", "LC_ALL", "LC_CTYPE", "LOGNAME", "PATH", "TERM", "TMPDIR", "USER", "__CF_USER_TEXT_ENCODING", "DEVELOPER_DIR"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def clean_environment(environment=None):
    return {key: value for key, value in (os.environ if environment is None else environment).items()
            if key in ENV_ALLOWLIST}


def simulator_uuid(destination):
    match = re.fullmatch(r"platform=iOS Simulator,id=([0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12})", destination)
    require(match is not None, "Require an exact Simulator UUID, never a device/name destination.")
    return match.group(1).upper()


def source_snapshot(source, environment):
    def git(*args):
        return subprocess.check_output(["git", "--no-optional-locks", "-C", str(source), *args], env=environment)
    status = git("status", "--porcelain=v1", "--untracked-files=all").decode()
    require(not status, "Actual-app CI source must be committed and clean.")
    names = [name.decode() for name in git("ls-files", "-z").split(b"\0") if name]
    names = [name for name in names if name.startswith(("iChart/", "iChartUITests/", "ThirdParty/", "StoreKit/", "scripts/", ".github/")) or name in {"project.yml", "Package.swift", "Package.resolved", "iChart.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"}]
    require(names, "Source manifest must not be empty.")
    for name in names:
        path = source / name
        require(path.is_file() and not path.is_symlink(), "Source input missing or symlinked.")
    return {"head": git("rev-parse", "HEAD").decode().strip(),
            "tree": git("rev-parse", "HEAD^{tree}").decode().strip(),
            "inputs": {name: sha(source / name) for name in sorted(names)}}


def make_spec(original, output):
    spec = copy.deepcopy(original)
    require(spec.get("settings", {}).get("configs", {}).get("Debug", {}).get("SWIFT_ACTIVE_COMPILATION_CONDITIONS") == "DEBUG", "Ordinary project Debug must stay DEBUG.")
    require(not QA_FLAGS.intersection(re.findall(r"ICHART_[A-Z0-9_]+", json.dumps(spec.get("settings", {})))), "Do not inject QA conditions into project/global settings.")
    spec["targets"] = {name: spec["targets"][name] for name in ("iChart", "iChartClarityUI")}
    spec["schemes"] = {"iChartClarityUI": spec["schemes"]["iChartClarityUI"]}
    require(spec["schemes"]["iChartClarityUI"]["test"]["config"] == "Debug", "Clarity UI must use disposable Debug.")
    app = spec["targets"]["iChart"]
    require(not QA_FLAGS.intersection(re.findall(r"ICHART_[A-Z0-9_]+", json.dumps(spec["targets"]["iChartClarityUI"]))), "UI driver must not carry app QA flags.")
    app.setdefault("settings", {}).setdefault("configs", {}).setdefault("Debug", {})["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "$(inherited) ICHART_PAID_SUBSCRIPTION ICHART_LOCAL_PLAN_QA"
    app["settings"]["configs"]["Debug"]["SWIFT_OPTIMIZATION_LEVEL"] = "-Onone"
    for key in ("SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "SUPABASE_ANON_KEY"):
        app["settings"].setdefault("base", {})[key] = ""
    app["settings"]["base"]["ICHART_INCLUDE_PERSONAL_ML_COMPARISON"] = "NO"
    original_info = PurePosixPath(app["info"]["path"])
    for entry in app.get("sources", []):
        if isinstance(entry, dict):
            try:
                relative = original_info.relative_to(PurePosixPath(entry["path"]))
            except ValueError:
                continue
            if str(relative) not in entry.setdefault("excludes", []):
                entry["excludes"].append(str(relative))
    app["info"]["path"] = str(output / "iChart-Info.plist")
    return spec


def validate_results(summary, tree, destination):
    expected = simulator_uuid(destination)
    for key, value in (("passedTests", 2), ("failedTests", 0), ("skippedTests", 0), ("totalTestCount", 2)):
        require(type(summary.get(key)) is int and summary[key] == value, "Expected exact two passing UI controls, no failure/skip: " + key)
    require(summary.get("result") == "Passed", "UI result must be Passed.")
    rows = summary.get("devicesAndConfigurations", [])
    require(isinstance(rows, list) and rows and all(isinstance(row, dict) and all(type(row.get(key)) is int and row[key] >= 0 for key in ("passedTests", "failedTests", "skippedTests")) for row in rows), "Missing or invalid device execution counts.")
    executed = [row for row in rows if row["passedTests"] + row["failedTests"] + row["skippedTests"]]
    require(len(executed) == 1 and executed[0]["passedTests"] == 2 and executed[0]["failedTests"] == executed[0]["skippedTests"] == 0 and executed[0].get("device", {}).get("deviceId", "").upper() == expected, "UI execution must be only on the selected UUID.")
    cases = []
    def visit(value):
        if isinstance(value, dict):
            if value.get("nodeType") == "Test Case":
                cases.append(value)
            for child in value.values():
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)
    visit(tree)
    require(len(cases) == 2 and {case.get("nodeIdentifier", "").removesuffix("()") for case in cases} == set(METHODS) and all(case.get("result") == "Passed" for case in cases), "Exactly both named UI controls must execute once.")
    return {"passed": 2, "failed": 0, "skipped": 0, "methods": list(METHODS), "simulator_uuid": expected}


def compiler_conditions(log, derived):
    records = {}
    def expand(tokens, depth=0):
        require(depth < 6, "Compiler response depth exceeded.")
        result = []
        for token in tokens:
            if token.startswith("@"):
                path = Path(token[1:]).resolve()
                require(derived.resolve() in path.parents and path.is_file() and path.stat().st_size <= 8 * 1024 * 1024, "Compiler response outside this private build.")
                result.extend(expand(shlex.split(path.read_text()), depth + 1))
            else:
                result.append(token)
        return result
    for line in log.splitlines():
        if "swiftc" not in line or "-module-name" not in line:
            continue
        tokens = shlex.split(line)
        start = 2 if tokens[:1] in (["builtin-SwiftDriver"], ["builtin-Swift-Compilation"], ["builtin-Swift-Compilation-Requirements"]) and tokens[1:2] == ["--"] else 0
        require(len(tokens) > start and Path(tokens[start]).is_absolute() and Path(tokens[start]).name == "swiftc" and "/Contents/Developer/Toolchains/" in tokens[start], "Compiler evidence cannot be echoed command text.")
        tokens = expand(tokens[start:])
        module = tokens[tokens.index("-module-name") + 1]
        flags = set()
        index = 0
        while index < len(tokens):
            token = tokens[index]
            if token == "-Xcc":
                index += 2
                continue
            if token == "-D":
                index += 1
                require(index < len(tokens), "Incomplete compiler condition.")
                flags.add(tokens[index])
            elif token.startswith("-D"):
                flags.add(token[2:])
            index += 1
        if module == "iChart":
            require(flags == APP_FLAGS and "-Onone" in tokens, "App must be Debug with only paid/local-QA app conditions.")
        else:
            require(not flags.intersection(QA_FLAGS), "App QA conditions leaked to package or UI driver: " + module)
        if module == "Crypto":
            require("CRYPTO_IN_SWIFTPM" in flags, "Crypto must retain its own package condition.")
        if module == "iChartClarityUI":
            require(flags == {"DEBUG"}, "UI driver must keep ordinary Debug conditions.")
        records.setdefault(module, []).append({"conditions": sorted(flags), "command_sha256": hashlib.sha256(line.encode()).hexdigest()})
    require({"iChart", "iChartClarityUI", "Crypto", "Supabase"} <= set(records), "Missing actual compiler evidence for app/UI/packages.")
    return records


def built_backend_empty(output):
    info = output / "DerivedData/Build/Products/Debug-iphonesimulator/iChart.app/Info.plist"
    value = plistlib.loads(info.read_bytes())
    require(all(value.get(key) == "" for key in ("SupabaseURL", "SupabasePublishableKey", "SupabaseAnonKey")), "Actual UI app must have empty hosted configuration.")
    return {"info_sha256": sha(info), "hosted_configuration_empty": True}


def save(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def execute(source, output, destination):
    environment = clean_environment()
    require(not output.exists() and output != source and source not in output.parents, "Use a new output outside source.")
    output.mkdir(parents=True)
    proof = {"schema": 1, "role": "offline_actual_app_pdf_keyboard_controls", "started_at_utc": now(), "passed": False, "state": "preparing", "selections": list(SELECTIONS), "destination": destination, "commands": [], "inherited_environment_names": sorted(environment)}
    def run(command, name, capture=False, allow_failure=False):
        log = output / (name + ".log")
        step = {"command": command, "started_at_utc": now(), "log": log.name}
        proof["commands"].append(step)
        save(output / "proof.json", proof)
        with log.open("w") as stream:
            code = subprocess.call(command, cwd=source, env=environment, stdout=stream, stderr=subprocess.STDOUT)
        step.update(exit_code=code, completed_at_utc=now(), log_sha256=sha(log))
        if not allow_failure:
            require(code == 0, "Command failed; see retained " + log.name)
        return log.read_text() if capture else code
    before = None
    exit_code = 1
    try:
        simulator_uuid(destination)
        before = source_snapshot(source, environment)
        proof["source"] = {key: before[key] for key in ("head", "tree")}
        save(output / "source-manifest.json", before)
        proof["source_manifest_sha256"] = sha(output / "source-manifest.json")
        run(["xcodebuild", "-version"], "xcode-version")
        run(["swift", "--version"], "swift-version")
        original = json.loads(run(["xcodegen", "dump", "--no-env", "--type", "json", "--spec", str(source / "project.yml")], "xcodegen-dump", True))
        spec_path = output / "clarity-project.json"
        save(spec_path, make_spec(original, output))
        run(["xcodegen", "generate", "--no-env", "--spec", str(spec_path), "--project-root", str(source), "--project", str(output)], "xcodegen")
        project = output / "iChart.xcodeproj"
        locked = source / "iChart.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        generated_lock = project / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        generated_lock.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(locked, generated_lock)
        proof["generated_inputs"] = {str(path.relative_to(output)): sha(path) for path in (spec_path, project / "project.pbxproj", output / "iChart-Info.plist", generated_lock)}
        proof["state"] = "testing"
        test_exit = run(["bash", str(source / ".github/scripts/with-simulator-accessibility.sh"), destination, "--xcui-managed-accessibility", "--", "xcodebuild", "test", "-project", str(project), "-scheme", "iChartClarityUI", "-configuration", "Debug", "-destination", destination, "-parallel-testing-enabled", "NO", *["-only-testing:" + selection for selection in SELECTIONS], "-derivedDataPath", str(output / "DerivedData"), "-clonedSourcePackagesDirPath", str(output / "SourcePackages"), "-resultBundlePath", str(output / "iChart.xcresult"), "-onlyUsePackageVersionsFromResolvedFile", "CODE_SIGNING_ALLOWED=NO"], "xcodebuild", allow_failure=True)
        summary = json.loads(run(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(output / "iChart.xcresult")], "summary", True))
        tree = json.loads(run(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(output / "iChart.xcresult")], "tests", True))
        save(output / "summary.json", summary)
        save(output / "tests.json", tree)
        require(test_exit == 0, "Actual-app xcodebuild failed; retained summary/tree do not clear that exit status.")
        proof["execution"] = validate_results(summary, tree, destination)
        proof["compiler"] = compiler_conditions((output / "xcodebuild.log").read_text(), output / "DerivedData")
        proof["backend"] = built_backend_empty(output)
        require(source_snapshot(source, environment) == before, "Source changed during actual-app test.")
        require(all(sha(output / path) == digest for path, digest in proof["generated_inputs"].items()), "Generated project or package lock changed during test.")
        proof.update(passed=True, state="passed", source_unchanged=True)
        exit_code = 0
    except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError) as error:
        proof.update(state="failed", error_type=type(error).__name__, error=str(error)[:300])
        exit_code = 1
    finally:
        proof["completed_at_utc"] = now()
        if before is not None:
            try:
                proof["source_unchanged"] = source_snapshot(source, environment) == before
            except (ValueError, OSError, subprocess.SubprocessError):
                proof["source_unchanged"] = False
            if not proof["source_unchanged"]:
                proof.update(passed=False, state="failed")
                exit_code = 1
        save(output / "proof.json", proof)
    return exit_code


def collect(source, output):
    """Always retain source-bound setup failure evidence; never manufacture success."""
    require(output != source and source not in output.parents, "Evidence must stay outside source.")
    output.mkdir(parents=True, exist_ok=True)
    path = output / "proof.json"
    if path.exists():
        proof = json.loads(path.read_text())
        if proof.get("state") in {"preparing", "testing"}:
            proof.update(passed=False, state="interrupted")
    else:
        proof = {"schema": 1, "role": "offline_actual_app_pdf_keyboard_controls", "selections": list(SELECTIONS), "passed": False, "state": "setup_not_reached"}
        try:
            snapshot = source_snapshot(source, clean_environment())
            save(output / "source-manifest.json", snapshot)
            proof["source"] = {key: snapshot[key] for key in ("head", "tree")}
            proof["source_manifest_sha256"] = sha(output / "source-manifest.json")
        except (ValueError, OSError, subprocess.SubprocessError) as error:
            proof["source_evidence_error"] = type(error).__name__
    proof["collected_at_utc"] = now()
    bundle = output / "iChart.xcresult"
    if bundle.is_dir():
        for kind in ("summary", "tests"):
            if (output / (kind + ".json")).exists():
                continue
            query = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", kind, "--path", str(bundle)], cwd=source, env=clean_environment(), capture_output=True, text=True)
            if query.returncode == 0:
                try:
                    save(output / (kind + ".json"), json.loads(query.stdout))
                except ValueError:
                    proof[kind + "_collection_error"] = "invalid JSON"
            else:
                proof[kind + "_collection_error"] = "xcresulttool exit " + str(query.returncode)
    save(path, proof)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("run", "collect"))
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--destination", default="")
    args = parser.parse_args(argv)
    source, output = args.source.resolve(), args.output.resolve()
    if args.mode == "collect":
        collect(source, output)
        return 0
    return execute(source, output, args.destination)


if __name__ == "__main__":
    sys.exit(main())
