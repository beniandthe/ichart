#!/usr/bin/env python3
"""Mock-only configuration/evidence guards; never invokes Xcode or Simulator."""
import copy
import json
from pathlib import Path
import plistlib
import sys
import tempfile
import types
import unittest
from unittest import mock

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
helper = types.ModuleType("pdf_keyboard_app_ui_under_test")
helper.__file__ = str(HERE / "run_pdf_keyboard_app_ui.py")
exec(compile(Path(helper.__file__).read_bytes(), helper.__file__, "exec"), helper.__dict__)
DEST = "platform=iOS Simulator,id=CF53D8CC-22AF-494A-823A-6BAC23B4D71B"


def original_spec():
    return {"settings": {"configs": {"Debug": {"SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG"}}},
            "targets": {"iChart": {"settings": {"base": {"SUPABASE_URL": "production", "SUPABASE_PUBLISHABLE_KEY": "published"}}, "sources": [{"path": "iChart"}], "info": {"path": "iChart/App/Info.plist"}}, "iChartClarityUI": {"settings": {"base": {"TEST_TARGET_NAME": "iChart"}}}, "RecognitionStudy": {"unrelated": True}},
            "schemes": {"iChartClarityUI": {"test": {"config": "Debug"}}, "iChart": {}}}


def results():
    return ({"result": "Passed", "passedTests": 2, "failedTests": 0, "skippedTests": 0, "totalTestCount": 2,
             "devicesAndConfigurations": [{"device": {"deviceId": helper.simulator_uuid(DEST)}, "passedTests": 2, "failedTests": 0, "skippedTests": 0}]},
            {"testNodes": [{"nodeType": "Test Case", "nodeIdentifier": method + "()", "result": "Passed"} for method in helper.METHODS]})


def compiler_log():
    prefix = "builtin-SwiftDriver -- /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc -Onone -module-name "
    return "\n".join([prefix + "iChart -DDEBUG -DICHART_PAID_SUBSCRIPTION -DICHART_LOCAL_PLAN_QA -Xcc -DDEBUG=1",
                      prefix + "iChartClarityUI -DDEBUG", prefix + "Crypto -DSWIFT_PACKAGE -DDEBUG -DCRYPTO_IN_SWIFTPM",
                      prefix + "Supabase -DSWIFT_PACKAGE -DDEBUG"])


class ConfigurationTests(unittest.TestCase):
    def test_only_app_debug_is_overridden_and_backend_is_empty(self):
        original = original_spec()
        original["settings"]["configs"]["Debug"]["SWIFT_OPTIMIZATION_LEVEL"] = "-O"
        original["targets"]["iChart"]["settings"]["configs"] = {"Release": {"SWIFT_OPTIMIZATION_LEVEL": "-O"}}
        original["packages"] = {"ExamplePackage": {"path": "Packages/ExamplePackage"}}
        before = copy.deepcopy(original)
        result = helper.make_spec(original, Path("/private/output"))
        self.assertEqual(original, before)
        self.assertEqual(result["settings"], original["settings"])
        self.assertEqual(result["packages"], original["packages"])
        self.assertEqual(set(result["targets"]), {"iChart", "iChartClarityUI"})
        self.assertEqual(result["targets"]["iChartClarityUI"], original["targets"]["iChartClarityUI"])
        self.assertEqual(result["targets"]["iChart"]["settings"]["configs"]["Debug"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"], "$(inherited) ICHART_PAID_SUBSCRIPTION ICHART_LOCAL_PLAN_QA")
        self.assertEqual(result["targets"]["iChart"]["settings"]["configs"]["Debug"]["SWIFT_OPTIMIZATION_LEVEL"], "-Onone")
        self.assertEqual(result["targets"]["iChart"]["settings"]["configs"]["Release"], original["targets"]["iChart"]["settings"]["configs"]["Release"])
        self.assertEqual(result["targets"]["iChart"]["info"]["path"], "/private/output/iChart-Info.plist")
        self.assertIn("App/Info.plist", result["targets"]["iChart"]["sources"][0]["excludes"])
        for key in ("SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "SUPABASE_ANON_KEY"):
            self.assertEqual(result["targets"]["iChart"]["settings"]["base"][key], "")

    def test_rejects_global_qa_driver_qa_or_non_debug_scheme(self):
        for category in ("global", "driver", "scheme"):
            with self.subTest(category=category):
                spec = original_spec()
                if category == "global": spec["settings"]["configs"]["Debug"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] += " ICHART_LOCAL_PLAN_QA"
                elif category == "driver": spec["targets"]["iChartClarityUI"]["settings"]["base"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "DEBUG ICHART_LOCAL_PLAN_QA"
                else: spec["schemes"]["iChartClarityUI"]["test"]["config"] = "Release"
                with self.assertRaises(ValueError): helper.make_spec(spec, Path("/private/output"))

    def test_allowlist_excludes_injection_credentials_and_simctl_environment(self):
        environment = {key: "injected" for key in ("XCODE_XCCONFIG_FILE", "SWIFT_ACTIVE_COMPILATION_CONDITIONS", "OTHER_SWIFT_FLAGS", "SUPABASE_URL", "SUPABASE_SERVICE_ROLE_KEY", "DYLD_INSERT_LIBRARIES", "SIMCTL_CHILD_ICHART", "GITHUB_TOKEN", "ICHART_PERSONAL_ML_ARTIFACT_DIR")}
        environment.update(PATH="/usr/bin", HOME="/private/home", DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer")
        self.assertEqual(helper.clean_environment(environment), {key: environment[key] for key in ("PATH", "HOME", "DEVELOPER_DIR")})

    def test_rejects_non_uuid_or_physical_destinations(self):
        for destination in ("platform=iOS,id=" + helper.simulator_uuid(DEST), "platform=iOS Simulator,name=iPad", "platform=iOS Simulator,id=bad", DEST + ",OS=latest"):
            with self.subTest(destination=destination), self.assertRaises(ValueError): helper.simulator_uuid(destination)

    def test_built_app_backend_must_really_be_empty(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory); p = root / "DerivedData/Build/Products/Debug-iphonesimulator/iChart.app/Info.plist"; p.parent.mkdir(parents=True)
            empty = {key: "" for key in ("SupabaseURL", "SupabasePublishableKey", "SupabaseAnonKey")}
            p.write_bytes(plistlib.dumps(empty)); self.assertTrue(helper.built_backend_empty(root)["hosted_configuration_empty"])
            for key in empty:
                wrong = dict(empty); wrong[key] = "hosted"; p.write_bytes(plistlib.dumps(wrong))
                with self.subTest(key=key), self.assertRaises(ValueError): helper.built_backend_empty(root)


class ActualEvidenceTests(unittest.TestCase):
    def test_accepts_only_the_exact_unique_method(self):
        summary, tree = results(); self.assertEqual(helper.validate_results(summary, tree, DEST)["passed"], 2)

    def test_rejects_zero_extra_failed_skipped_or_boolean_counts(self):
        for key, values in (("passedTests", [0, 1, 3, True]), ("failedTests", [1, False]), ("skippedTests", [1, False]), ("totalTestCount", [0, 1, 3, True])):
            for value in values:
                summary, tree = results(); summary[key] = value
                with self.subTest(key=key, value=value), self.assertRaises(ValueError): helper.validate_results(summary, tree, DEST)

    def test_rejects_missing_wrong_or_duplicate_device_execution(self):
        for category in ("missing", "wrong", "duplicate", "counts", "negative", "not-list"):
            summary, tree = results()
            if category == "missing": summary["devicesAndConfigurations"] = []
            elif category == "wrong": summary["devicesAndConfigurations"][0]["device"]["deviceId"] = "00000000-0000-0000-0000-000000000000"
            elif category == "duplicate": summary["devicesAndConfigurations"] *= 2
            elif category == "counts": summary["devicesAndConfigurations"][0]["passedTests"] = True
            elif category == "negative": summary["devicesAndConfigurations"].append({"passedTests": -1, "failedTests": 1, "skippedTests": 0})
            else: summary["devicesAndConfigurations"] = {}
            with self.subTest(category=category), self.assertRaises(ValueError): helper.validate_results(summary, tree, DEST)

    def test_rejects_missing_wrong_duplicate_or_failed_method(self):
        for category in ("missing", "wrong", "duplicate", "failed"):
            summary, tree = results()
            if category == "missing": tree["testNodes"] = []
            elif category == "wrong": tree["testNodes"][0]["nodeIdentifier"] = "Other/testAnything()"
            elif category == "duplicate": tree["testNodes"] *= 2
            else: tree["testNodes"][0]["result"] = "Skipped"
            with self.subTest(category=category), self.assertRaises(ValueError): helper.validate_results(summary, tree, DEST)

    def test_accepts_target_scoped_real_driver_shape(self):
        records = helper.compiler_conditions(compiler_log(), Path("/private/build"))
        self.assertEqual(set(records["iChart"][0]["conditions"]), helper.APP_FLAGS)
        self.assertIn("CRYPTO_IN_SWIFTPM", records["Crypto"][0]["conditions"])

    def test_rejects_qa_poisoning_in_every_non_app_module(self):
        for module in ("Crypto", "Supabase", "iChartClarityUI", "AnotherDependency"):
            log = compiler_log() + "\n" + compiler_log().splitlines()[0].replace("-module-name iChart ", "-module-name " + module + " ")
            with self.subTest(module=module), self.assertRaises(ValueError): helper.compiler_conditions(log, Path("/private/build"))

    def test_rejects_missing_package_condition_module_or_app_flag(self):
        for log in (compiler_log().replace("-DCRYPTO_IN_SWIFTPM", ""), "\n".join(compiler_log().splitlines()[:-1]), compiler_log().replace("-DICHART_LOCAL_PLAN_QA", ""), compiler_log().replace("-Onone", "-O")):
            with self.subTest(log=log[:50]), self.assertRaises(ValueError): helper.compiler_conditions(log, Path("/private/build"))

    def test_rejects_echo_and_external_response_files(self):
        for log in ("echo " + compiler_log(), compiler_log() + " @/etc/not-a-build-response"):
            with self.subTest(log=log[:30]), self.assertRaises(ValueError): helper.compiler_conditions(log, Path("/private/build"))

    def test_collect_never_forges_pass_when_setup_or_execution_is_missing(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory); output = root / "output"; source = root / "source"; source.mkdir()
            fake = {"head": "a" * 40, "tree": "b" * 40, "inputs": {"project.yml": "c" * 64}}
            with mock.patch.object(helper, "source_snapshot", return_value=fake): helper.collect(source, output)
            proof = json.loads((output / "proof.json").read_text()); self.assertFalse(proof["passed"]); self.assertEqual(proof["source"]["head"], fake["head"])
            proof.update(state="testing", passed=False); helper.save(output / "proof.json", proof); helper.collect(source, output)
            self.assertEqual(json.loads((output / "proof.json").read_text())["state"], "interrupted")


if __name__ == "__main__": unittest.main(verbosity=2)
