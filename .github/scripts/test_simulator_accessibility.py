"""Run the Bash wrapper against fake CLIs; never contact a live Simulator."""
import json
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import textwrap
import time
import unittest


SIMULATOR_ID = "12345678-1234-1234-1234-123456789ABC"
DESTINATION = "platform=iOS Simulator,id=" + SIMULATOR_ID
WRAPPER = Path(__file__).with_name("with-simulator-accessibility.sh")
# The wrapper allows a two-second TERM grace before KILL/reap. Restoration
# then starts 18 mock/parser processes, so it needs a separate bounded budget.
CHILD_REAP_TIMEOUT = 5
CANCELLATION_COMPLETION_TIMEOUT = 15
FIXTURE_CLEANUP_TIMEOUT = 5

MOCK_CLI = r'''#!/usr/bin/env python3
import json
import os
from pathlib import Path
import plistlib
import signal
import sys
import time

state_path = Path(os.environ["ICHART_SIMULATOR_TEST_STATE"])
log_path = Path(os.environ["ICHART_SIMULATOR_TEST_LOG"])
state = json.loads(state_path.read_text())

def record(name, args):
    with log_path.open("a") as output:
        output.write(json.dumps([name, args]) + "\n")

def save():
    state_path.write_text(json.dumps(state))

def fail(flag, code):
    if state.get(flag):
        sys.exit(code)

def assert_child_reaped_before_restoration():
    if not state.get("assert_child_reaped_before_restoration"):
        return
    child_pid = int(Path(os.environ["ICHART_SIMULATOR_TEST_STARTED"]).read_text())
    try:
        os.kill(child_pid, 0)
    except ProcessLookupError:
        record("restoration_child_reaped", [child_pid])
        return
    raise AssertionError("Preference restoration ran before the owned test child was reaped")

name = Path(sys.argv[0]).name
args = sys.argv[1:]
record(name, args)
if ((name == "defaults" and state.get("keyboard_restoration_called"))
        or (name == "xcrun" and state.get("restoration_called"))):
    time.sleep(state.get("post_restore_verification_delay", 0))
if name == "xcodebuild":
    def cancelled(received, frame):
        record("test_signal", [received])
        if state.get("ignore_cancellation"):
            return
        sys.exit(128 + received)
    signal.signal(signal.SIGINT, cancelled)
    signal.signal(signal.SIGTERM, cancelled)
    assert state["keyboard_preference"] is False, "Tests require the real software keyboard"
    record("command_keyboard", [state["keyboard_preference"]])
    record("observed_command_preference", [state["preference"]])
    if "command_preference" in state:
        state["preference"] = state["command_preference"]
        state["domain_present"] = True
        save()
    if "command_keyboard_preference" in state:
        state["keyboard_preference"] = state["command_keyboard_preference"]
        save()
    Path(os.environ["ICHART_SIMULATOR_TEST_STARTED"]).write_text(str(os.getpid()))
    if state.get("command_wait"):
        while True:
            time.sleep(0.05)
    sys.exit(state.get("command_exit", 0))

if name == "defaults":
    operation = args[0]
    if operation == "domains":
        fail("keyboard_domains_failure", 43)
        if state.get("keyboard_restoration_called"):
            fail("keyboard_restore_read_failure", 44)
        print("com.example.HostUnrelated" + (", com.apple.iphonesimulator" if state.get("keyboard_domain_present", True) else ""))
        sys.exit(0)
    assert args[1] == "com.apple.iphonesimulator", args
    if operation == "export":
        assert args[2] == "-", args
        fail("keyboard_export_failure", 45)
        if state.get("keyboard_malformed_export"):
            print("not a plist")
        else:
            preferences = {"UnrelatedHostPreference": "keep"}
            if state["keyboard_preference"] is not None:
                preferences["ConnectHardwareKeyboard"] = state["keyboard_preference"]
            sys.stdout.buffer.write(plistlib.dumps(preferences))
        sys.exit(0)
    assert args[2] == "ConnectHardwareKeyboard", args
    if operation == "write":
        disabling = args[3:] == ["-bool", "NO"] and not state.get("keyboard_disabled")
        if disabling:
            state["keyboard_disabled"] = True
            state["keyboard_domain_present"] = True
            if not state.get("keyboard_disable_verification_failure"):
                state["keyboard_preference"] = False
            save()
            fail("keyboard_disable_failure", 46)
        else:
            assert_child_reaped_before_restoration()
            state["keyboard_restoration_called"] = True
            save()
            fail("keyboard_restore_failure", 47)
            if not state.get("keyboard_restore_verification_failure"):
                if args[3] == "-bool":
                    assert args[4] in ("YES", "NO"), args
                    state["keyboard_preference"] = args[4] == "YES"
                else:
                    assert args[3] == "-int", args
                    state["keyboard_preference"] = int(args[4])
            save()
        sys.exit(0)
    if operation == "delete":
        assert_child_reaped_before_restoration()
        state["keyboard_restoration_called"] = True
        save()
        fail("keyboard_restore_failure", 47)
        state["keyboard_preference"] = None
        save()
        sys.exit(0)
    raise AssertionError(args)

assert name == "xcrun" and args[0] == "simctl", args
if args[1:5] == ["list", "devices", "available", "-j"]:
    fail("list_failure", 30)
    print(json.dumps({"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-26-4-1": [
        {"udid": "12345678-1234-1234-1234-123456789ABC", "name": "iPad Air",
         "isAvailable": True, "state": state.get("boot_state", "Booted")}
    ]}}))
    sys.exit(0)

assert args[2] == "12345678-1234-1234-1234-123456789ABC", args
if args[1] == "boot":
    fail("boot_failure", 31)
    state["boot_state"] = "Booted"
    save()
    sys.exit(0)
if args[1] == "bootstatus":
    assert args[3:] == ["-b"], args
    fail("bootstatus_failure", 32)
    sys.exit(0)

assert args[1] == "spawn" and args[3] == "defaults", args
operation = args[4]
if operation == "domains":
    fail("domains_failure", 33)
    if state.get("restoration_called"):
        fail("restore_read_failure", 34)
    print("com.example.Unrelated" + (", com.apple.Accessibility" if state.get("domain_present", True) else ""))
    sys.exit(0)
assert args[5] == "com.apple.Accessibility", args
if operation == "export":
    assert args[6] == "-", args
    fail("export_failure", 35)
    if state.get("malformed_export"):
        print("not a plist")
    else:
        preferences = {"Unrelated": "keep"}
        if state["preference"] is not None:
            preferences["ApplicationAccessibilityEnabled"] = state["preference"]
        sys.stdout.buffer.write(plistlib.dumps(preferences))
    sys.exit(0)
assert args[6] == "ApplicationAccessibilityEnabled", args
if operation == "write":
    enabling = (args[7:] == ["-bool", "YES"] and not state.get("enabled")
                and not state.get("xcui_managed"))
    if enabling:
        state["enabled"] = True
        state["domain_present"] = True
        if not state.get("enable_verification_failure"):
            state["preference"] = True
        save()
        fail("enable_failure", 36)
    else:
        assert_child_reaped_before_restoration()
        state["restoration_called"] = True
        save()
        fail("restore_failure", 37)
        if not state.get("restore_verification_failure"):
            if args[7] == "-bool":
                assert args[8] in ("YES", "NO"), args
                state["preference"] = args[8] == "YES"
            else:
                assert args[7] == "-int", args
                state["preference"] = int(args[8])
        save()
    sys.exit(0)
if operation == "delete":
    assert_child_reaped_before_restoration()
    state["restoration_called"] = True
    save()
    fail("restore_failure", 37)
    state["preference"] = None
    save()
    sys.exit(0)
raise AssertionError(args)
'''


class SimulatorAccessibilityWrapperTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="ichart-ax-wrapper-")
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)
        for name in ("xcrun", "xcodebuild", "defaults"):
            executable = self.directory / name
            executable.write_text(MOCK_CLI)
            executable.chmod(0o755)
        self.state_path = self.directory / "state.json"
        self.log_path = self.directory / "calls.jsonl"
        self.started_path = self.directory / "started"
        self.environment = dict(os.environ,
                                PATH=str(self.directory) + os.pathsep + os.environ["PATH"],
                                ICHART_SIMULATOR_TEST_STATE=str(self.state_path),
                                ICHART_SIMULATOR_TEST_LOG=str(self.log_path),
                                ICHART_SIMULATOR_TEST_STARTED=str(self.started_path))

    def arguments(self, destination=DESTINATION, command_destination=DESTINATION, xcui_managed=False):
        return ["bash", str(WRAPPER), destination,
                *(["--xcui-managed-accessibility"] if xcui_managed else []), "--", "xcodebuild", "test",
                "-destination", command_destination, "-parallel-testing-enabled", "NO"]

    def configure(self, preference=False, **flags):
        state = dict(preference=preference, domain_present=True,
                     keyboard_preference=True, keyboard_domain_present=True)
        state.update(flags)
        self.state_path.write_text(json.dumps(state))

    def calls(self):
        return [json.loads(line) for line in self.log_path.read_text().splitlines()] if self.log_path.exists() else []

    def run_wrapper(self, preference=False, expected_status=0, xcui_managed=False, **flags):
        self.configure(preference, xcui_managed=xcui_managed, **flags)
        result = subprocess.run(self.arguments(xcui_managed=xcui_managed), env=self.environment,
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, expected_status, result.stderr)
        return result

    def assert_preference(self, expected):
        value = json.loads(self.state_path.read_text())["preference"]
        self.assertIs(type(value), type(expected))
        self.assertEqual(value, expected)

    def assert_keyboard_preference(self, expected):
        value = json.loads(self.state_path.read_text())["keyboard_preference"]
        self.assertIs(type(value), type(expected))
        self.assertEqual(value, expected)

    def test_restores_prior_boolean_integer_and_absent_states(self):
        for value in (False, True, 0, 1, None):
            with self.subTest(prior=value, value_type=type(value)):
                result = self.run_wrapper(value)
                self.assert_preference(value)
                self.assertIn("restored and verified", result.stderr)
        self.assertTrue(all(call[1][2] == SIMULATOR_ID for call in self.calls()
                            if call[0] == "xcrun" and call[1][1] != "list"))

    def test_real_software_keyboard_is_configured_and_prior_host_type_is_restored(self):
        for value in (False, True, 0, 1, None):
            with self.subTest(prior=value, value_type=type(value)):
                self.log_path.unlink(missing_ok=True)
                result = self.run_wrapper(keyboard_preference=value)
                self.assert_keyboard_preference(value)
                self.assertIn(["command_keyboard", [False]], self.calls())
                self.assertIn("restored and verified host ConnectHardwareKeyboard", result.stderr)
                self.assertTrue(all(call[1][1] == "com.apple.iphonesimulator"
                                    for call in self.calls() if call[0] == "defaults" and call[1][0] != "domains"))

    def assert_command_guest_preference(self, expected):
        observations = [call[1][0] for call in self.calls() if call[0] == "observed_command_preference"]
        self.assertEqual(len(observations), 1)
        self.assertIs(type(observations[0]), type(expected))
        self.assertEqual(observations[0], expected)

    def assert_no_guest_mutation_before_command(self):
        calls = self.calls()
        command_index = next(index for index, call in enumerate(calls) if call[0] == "xcodebuild")
        self.assertFalse(any(call[0] == "xcrun" and "spawn" in call[1]
                             and any(operation in call[1] for operation in ("write", "delete"))
                             for call in calls[:command_index]))

    def test_default_native_mode_still_enables_guest_accessibility(self):
        self.run_wrapper(False)
        self.assert_command_guest_preference(True)
        self.assert_preference(False)

    def test_xcui_managed_mode_preserves_guest_type_during_execution_and_keyboard_restoration(self):
        for value in (False, True, 0, 1, None):
            with self.subTest(prior=value, value_type=type(value)):
                self.log_path.unlink(missing_ok=True)
                result = self.run_wrapper(value, xcui_managed=True, keyboard_preference=value)
                self.assert_command_guest_preference(value)
                self.assert_preference(value)
                self.assert_keyboard_preference(value)
                self.assertIn(["command_keyboard", [False]], self.calls())
                self.assert_no_guest_mutation_before_command()
                self.assertFalse(any(call[0] == "xcrun" and "spawn" in call[1]
                                     and any(operation in call[1] for operation in ("write", "delete"))
                                     for call in self.calls()))
                self.assertIn("XCUITest owns accessibility initialization", result.stderr)

    def test_xcui_managed_mode_preserves_absent_guest_domain(self):
        self.run_wrapper(None, xcui_managed=True, domain_present=False)
        self.assert_command_guest_preference(None)
        self.assert_preference(None)
        self.assert_no_guest_mutation_before_command()

    def test_xcui_managed_mode_restores_driver_guest_changes_including_absent_domain(self):
        cases = ((False, True, True), (True, False, True), (0, 1, True),
                 (1, 0, True), (None, True, True), (None, True, False))
        for prior, changed, domain_present in cases:
            with self.subTest(prior=prior, value_type=type(prior), domain_present=domain_present):
                self.log_path.unlink(missing_ok=True)
                self.run_wrapper(prior, xcui_managed=True, command_preference=changed,
                                 domain_present=domain_present,
                                 assert_child_reaped_before_restoration=True)
                self.assert_command_guest_preference(prior)
                self.assert_no_guest_mutation_before_command()
                self.assert_preference(prior)
                self.assert_keyboard_preference(True)

    def test_xcui_managed_mode_restores_changed_preferences_after_failed_command(self):
        self.run_wrapper(0, xcui_managed=True, command_preference=True,
                         command_keyboard_preference=False, keyboard_preference=1,
                         command_exit=55, expected_status=55,
                         assert_child_reaped_before_restoration=True)
        self.assert_command_guest_preference(0)
        self.assert_no_guest_mutation_before_command()
        self.assert_preference(0)
        self.assert_keyboard_preference(1)

    def test_xcui_managed_restoration_failure_is_not_a_success(self):
        for flag in ("restore_failure", "restore_verification_failure", "restore_read_failure"):
            with self.subTest(flag=flag):
                result = self.run_wrapper(False, xcui_managed=True, command_preference=True,
                                          expected_status=70, **{flag: True})
                self.assertIn("ERROR: restoration could not be verified", result.stderr)

    def test_xcui_managed_snapshot_failures_prevent_execution_or_mutation(self):
        for flag, status in (("domains_failure", 33), ("export_failure", 35),
                             ("keyboard_export_failure", 45)):
            with self.subTest(flag=flag):
                self.log_path.unlink(missing_ok=True)
                self.run_wrapper(xcui_managed=True, expected_status=status, **{flag: True})
                self.assertFalse(any(call[0] == "xcodebuild" or "write" in call[1]
                                     for call in self.calls()))

    def test_xcui_managed_mode_retains_destination_and_serial_execution_guards(self):
        invalid = [self.arguments(command_destination="platform=iOS Simulator,id=booted",
                                  xcui_managed=True),
                   self.arguments(xcui_managed=True)[:-1] + ["YES"],
                   self.arguments(xcui_managed=True) + ["-destination", DESTINATION]]
        for arguments in invalid:
            with self.subTest(arguments=arguments):
                self.configure(xcui_managed=True)
                self.log_path.unlink(missing_ok=True)
                result = subprocess.run(arguments, env=self.environment, capture_output=True,
                                        text=True, timeout=10)
                self.assertEqual(result.returncode, 64, result.stderr)
                self.assertEqual(self.calls(), [])

    def test_xcui_mode_flag_must_appear_once_before_separator(self):
        invalid = [self.arguments()[:3] + ["--xcui-managed-accessibility"] * 2 + self.arguments()[3:],
                   self.arguments()[:4] + ["--xcui-managed-accessibility"] + self.arguments()[4:],
                   self.arguments()[:3] + ["--unknown-mode"] + self.arguments()[3:]]
        for arguments in invalid:
            with self.subTest(arguments=arguments):
                self.configure()
                self.log_path.unlink(missing_ok=True)
                result = subprocess.run(arguments, env=self.environment, capture_output=True,
                                        text=True, timeout=10)
                self.assertEqual(result.returncode, 64, result.stderr)
                self.assertEqual(self.calls(), [])

    def test_absent_host_domain_restores_only_the_keyboard_key_to_absent(self):
        self.run_wrapper(keyboard_preference=None, keyboard_domain_present=False)
        self.assert_keyboard_preference(None)

    def test_host_keyboard_snapshot_failure_prevents_all_preference_mutations(self):
        for flag, status in (("keyboard_domains_failure", 43), ("keyboard_export_failure", 45),
                             ("keyboard_malformed_export", 65)):
            with self.subTest(flag=flag):
                self.log_path.unlink(missing_ok=True)
                self.run_wrapper(expected_status=status, **{flag: True})
                self.assert_preference(False)
                self.assert_keyboard_preference(True)
                self.assertFalse(any(call[0] == "xcodebuild" or "write" in call[1] for call in self.calls()))

    def test_unsupported_host_keyboard_type_is_rejected_before_mutation(self):
        self.run_wrapper(expected_status=65, keyboard_preference="unexpected")
        self.assert_preference(False)
        self.assert_keyboard_preference("unexpected")
        self.assertFalse(any(call[0] == "xcodebuild" or "write" in call[1] for call in self.calls()))

    def test_partial_host_keyboard_disable_failure_restores_both_preferences(self):
        self.run_wrapper(expected_status=46, keyboard_disable_failure=True)
        self.assert_keyboard_preference(True)
        self.assert_preference(False)
        self.assertFalse(any(call[0] == "xcodebuild" for call in self.calls()))

    def test_host_keyboard_disable_verification_failure_stops_before_tests(self):
        self.run_wrapper(expected_status=65, keyboard_disable_verification_failure=True)
        self.assert_keyboard_preference(True)
        self.assert_preference(False)
        self.assertFalse(any(call[0] == "xcodebuild" for call in self.calls()))

    def test_host_keyboard_restoration_failure_still_restores_accessibility(self):
        for flag in ("keyboard_restore_failure", "keyboard_restore_verification_failure", "keyboard_restore_read_failure"):
            with self.subTest(flag=flag):
                result = self.run_wrapper(expected_status=70, **{flag: True})
                self.assertIn("ERROR: host keyboard restoration could not be verified", result.stderr)
                self.assert_preference(False)

    def test_host_keyboard_restoration_failure_overrides_failed_test_exit(self):
        self.run_wrapper(expected_status=70, command_exit=55, keyboard_restore_failure=True)
        self.assert_preference(False)

    def test_host_keyboard_is_restored_when_test_changes_it(self):
        self.run_wrapper(keyboard_preference=1, command_keyboard_preference=False)
        self.assert_keyboard_preference(1)

    def test_absent_domain_is_restored_to_absent_key(self):
        self.run_wrapper(None, domain_present=False)
        self.assert_preference(None)

    def test_restores_prior_true_when_test_changes_preference(self):
        self.run_wrapper(True, command_preference=False)
        self.assert_preference(True)

    def test_unsupported_preference_type_fails_before_mutation(self):
        self.run_wrapper("unexpected", expected_status=65)
        self.assert_preference("unexpected")
        self.assertFalse(any(call[0] == "xcodebuild" or (call[0] == "xcrun" and "write" in call[1])
                             for call in self.calls()))

    def test_boots_only_selected_shutdown_device(self):
        self.run_wrapper(boot_state="Shutdown")
        self.assertIn(["xcrun", ["simctl", "boot", SIMULATOR_ID]], self.calls())

    def test_preserves_failed_test_exit_and_restores_preference(self):
        self.run_wrapper(expected_status=55, command_exit=55)
        self.assert_preference(False)
        self.assert_keyboard_preference(True)

    def test_preparation_failures_do_not_run_xcodebuild(self):
        for flag, status in (("list_failure", 1), ("boot_failure", 31), ("bootstatus_failure", 32),
                             ("domains_failure", 33), ("export_failure", 35), ("malformed_export", 65)):
            with self.subTest(flag=flag):
                self.log_path.unlink(missing_ok=True)
                flags = {flag: True}
                if flag == "boot_failure":
                    flags["boot_state"] = "Shutdown"
                self.run_wrapper(expected_status=status, **flags)
                self.assert_preference(False)
                self.assertFalse(any(call[0] == "xcodebuild" for call in self.calls()))

    def test_partial_enable_failure_restores_preference(self):
        self.run_wrapper(expected_status=36, enable_failure=True)
        self.assert_preference(False)
        self.assertFalse(any(call[0] == "xcodebuild" for call in self.calls()))

    def test_failed_enable_verification_stops_before_tests(self):
        self.run_wrapper(expected_status=65, enable_verification_failure=True)
        self.assert_preference(False)
        self.assertFalse(any(call[0] == "xcodebuild" for call in self.calls()))

    def test_failed_restoration_or_verification_fails_successful_run(self):
        for flag in ("restore_failure", "restore_verification_failure", "restore_read_failure"):
            with self.subTest(flag=flag):
                result = self.run_wrapper(expected_status=70, **{flag: True})
                self.assertIn("ERROR: restoration could not be verified", result.stderr)

    def test_restoration_failure_overrides_test_failure_with_explicit_error(self):
        self.run_wrapper(expected_status=70, command_exit=55, restore_failure=True)

    def test_invalid_or_mismatched_destination_is_rejected_before_simulator_calls(self):
        for destination, command_destination in (("platform=iOS Simulator,id=booted", DESTINATION),
                                                  (DESTINATION, "platform=iOS Simulator,id=booted"),
                                                  ("platform=iOS,id=" + SIMULATOR_ID, DESTINATION)):
            with self.subTest(destination=destination, command_destination=command_destination):
                self.log_path.unlink(missing_ok=True)
                self.configure()
                result = subprocess.run(self.arguments(destination, command_destination), env=self.environment,
                                        capture_output=True, text=True, timeout=10)
                self.assertEqual(result.returncode, 64, result.stderr)
                self.assertEqual(self.calls(), [])

    def test_unknown_uuid_does_not_boot_or_mutate(self):
        other = "platform=iOS Simulator,id=99999999-1234-1234-1234-123456789ABC"
        self.configure()
        result = subprocess.run(self.arguments(other, other), env=self.environment,
                                capture_output=True, text=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(self.calls()), 1)
        self.assert_preference(False)

    def test_cancellation_reaps_child_before_restoring(self):
        cases = ((signal.SIGINT, False, False), (signal.SIGTERM, False, False),
                 (signal.SIGTERM, True, False), (signal.SIGTERM, False, True))
        for received, ignore_cancellation, signal_before_pid in cases:
            with self.subTest(signal=received, ignore=ignore_cancellation, before_pid=signal_before_pid):
                self.assert_cancellation_reaps(received, ignore_cancellation, signal_before_pid)

    def test_cancellation_reaps_before_slow_preference_verification(self):
        # Four post-write CLI calls deliberately add 3.2s after the child is
        # gone. Correct KILL/reap + restoration can exceed the old shared 5s.
        self.assert_cancellation_reaps(signal.SIGTERM, True, False, verification_delay=0.8)

    def test_xcui_managed_cancellation_reaps_before_restoring_driver_changes(self):
        cases = ((signal.SIGINT, False, False), (signal.SIGTERM, False, False),
                 (signal.SIGTERM, True, False), (signal.SIGTERM, False, True))
        for received, ignore_cancellation, signal_before_pid in cases:
            with self.subTest(signal=received, ignore=ignore_cancellation, before_pid=signal_before_pid):
                self.assert_cancellation_reaps(received, ignore_cancellation, signal_before_pid,
                                               xcui_managed=True)

    def test_failed_fixture_cleanup_kills_pipe_holding_child_before_draining(self):
        self.configure(command_wait=True, ignore_cancellation=True)
        process = subprocess.Popen(self.arguments(), env=self.environment, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, text=True, start_new_session=True)
        try:
            child_pid = self.wait_for_mock_child(process)
            # Reproduce a failed fixture's wrapper being killed while its
            # SIGTERM-ignoring child still owns stdout/stderr pipe handles.
            process.kill()
            process.wait(timeout=FIXTURE_CLEANUP_TIMEOUT)
            os.kill(child_pid, 0)
            self.cleanup_mock_processes(process)
            # Pipe EOF can precede the OS reaping this now-orphaned fake.
            self.assert_mock_child_reaped(child_pid)
            with self.assertRaises(ProcessLookupError):
                os.kill(child_pid, 0)
        finally:
            self.cleanup_mock_processes(process)

    def assert_cancellation_reaps(self, received, ignore_cancellation, signal_before_pid,
                                 verification_delay=0, xcui_managed=False):
        self.log_path.unlink(missing_ok=True)
        self.started_path.unlink(missing_ok=True)
        flags = {"command_preference": True} if xcui_managed else {}
        self.configure(command_wait=True, ignore_cancellation=ignore_cancellation,
                       assert_child_reaped_before_restoration=True,
                       post_restore_verification_delay=verification_delay,
                       xcui_managed=xcui_managed, **flags)
        environment = dict(self.environment)
        if signal_before_pid:
            # Inject only in the test shell, exactly before the wrapper
            # records its asynchronous child PID. No production hook.
            bash_environment = self.directory / "signal-before-pid.sh"
            bash_environment.write_text(r'''trap 'if [[ "$BASH_COMMAND" == "command_pid=\"\$!\"" ]]; then
  trap - DEBUG
  for ((attempt = 0; attempt < 250; attempt++)); do
    [[ -f "$ICHART_SIMULATOR_TEST_STARTED" ]] && break
    sleep 0.02
  done
  kill -TERM "$$"
fi' DEBUG
''')
            environment["BASH_ENV"] = str(bash_environment)
        process = subprocess.Popen(self.arguments(xcui_managed=xcui_managed), env=environment, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, text=True, start_new_session=True)
        try:
            child_pid = self.wait_for_mock_child(process)
            if not signal_before_pid:
                process.send_signal(received)
            self.assert_mock_child_reaped(child_pid)
            stdout, stderr = process.communicate(timeout=CANCELLATION_COMPLETION_TIMEOUT)
            self.assertEqual(process.returncode, 128 + received, stdout + stderr)
            self.assert_preference(False)
            self.assert_keyboard_preference(True)
            calls = self.calls()
            child_signal_index = next(index for index, call in enumerate(calls) if call[0] == "test_signal")
            restore_index = next(index for index, call in enumerate(calls)
                                 if call == ["xcrun", ["simctl", "spawn", SIMULATOR_ID, "defaults", "write",
                                                      "com.apple.Accessibility", "ApplicationAccessibilityEnabled", "-bool", "NO"]])
            self.assertLess(child_signal_index, restore_index)
            keyboard_restore_index = next(index for index, call in enumerate(calls)
                                          if call == ["defaults", ["write", "com.apple.iphonesimulator",
                                                                   "ConnectHardwareKeyboard", "-bool", "YES"]])
            self.assertLess(child_signal_index, keyboard_restore_index)
            self.assertEqual(sum(call[0] == "restoration_child_reaped" for call in calls), 2,
                             "Both restoration writes must observe the child already reaped")
            with self.assertRaises(ProcessLookupError):
                os.kill(child_pid, 0)
        finally:
            self.cleanup_mock_processes(process)

    def wait_for_mock_child(self, process):
        deadline = time.monotonic() + 5
        while True:
            try:
                child_pid = int(self.started_path.read_text())
            except (FileNotFoundError, ValueError):
                pass
            else:
                self.assertGreater(child_pid, 0)
                return child_pid
            # The pre-PID signal fixture may finish while this parent is
            # descheduled. Its valid start marker still counts after exit.
            if process.poll() is not None or time.monotonic() >= deadline:
                break
            time.sleep(0.02)
        self.fail("Fake xcodebuild did not start")

    def assert_mock_child_reaped(self, child_pid):
        deadline = time.monotonic() + CHILD_REAP_TIMEOUT
        while time.monotonic() < deadline:
            try:
                os.kill(child_pid, 0)
            except ProcessLookupError:
                return
            time.sleep(0.02)
        self.fail("The owned fake xcodebuild child was not reaped within its cancellation budget")

    def cleanup_mock_processes(self, process):
        # A live owned child can keep the captured pipes open even after Bash
        # exits. Kill that group first, then bound the wrapper's reap/drain.
        try:
            child_pid = int(self.started_path.read_text())
        except (FileNotFoundError, ValueError):
            child_pid = None
        if child_pid is not None:
            try:
                os.killpg(child_pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        if process.poll() is None:
            process.kill()
        process.communicate(timeout=FIXTURE_CLEANUP_TIMEOUT)

    def test_ci_summary_verifier_requires_executed_selected_device(self):
        workflow = WRAPPER.parent.parent / "workflows" / "ci.yml"
        marker = 'python3 - "$RUNNER_TEMP/iChart-summary.json" "$SIMULATOR_DESTINATION" <<\'PY\'\n'
        source = textwrap.dedent(workflow.read_text().split(marker, 1)[1].split("          PY", 1)[0])
        valid_row = dict(passedTests=3, failedTests=0, skippedTests=0, device=dict(deviceId=SIMULATOR_ID))
        cases = (([valid_row], True), ([], False), (None, False),
                 ([dict(valid_row, device=dict(deviceId="CLONE-UUID"))], False),
                 ([dict(valid_row, device={})], False),
                 ([dict(valid_row, passedTests=0, skippedTests=3)], False),
                 ([valid_row, dict(valid_row, device=dict(deviceId="CLONE-UUID"))], False))
        for rows, should_pass in cases:
            with self.subTest(rows=rows):
                summary = dict(result="Passed", passedTests=3, failedTests=0, skippedTests=0,
                               devicesAndConfigurations=rows)
                summary_path = self.directory / "summary.json"
                summary_path.write_text(json.dumps(summary))
                result = subprocess.run(["python3", "-c", source, str(summary_path), DESTINATION],
                                        capture_output=True, text=True, timeout=5)
                self.assertEqual(result.returncode == 0, should_pass, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
