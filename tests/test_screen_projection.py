import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


REPOSITORY = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("node"), "Node.js is required")
class ProjectionLogicTests(unittest.TestCase):
    def run_js(self, body):
        source = (REPOSITORY / "services/ScreenProjection.js").read_text().replace(".pragma library", "")
        result = subprocess.run(["node", "-e", source + '\nconst assert = require("node:assert/strict");\n' + body],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_four_profiles_and_enable_before_disable(self):
        self.run_js('''
const outputs = [{name: "eDP-1", enabled: true}, {name: "HDMI-A-1", enabled: false}, {name: "DP-1", enabled: true}];
for (const [mode, expected] of Object.entries({internal: [true, false, false], duplicate: [true, true, false],
    extend: [true, true, true], external: [false, true, false]})) {
    const desired = desiredOutputs(outputs, mode, "eDP-1", "HDMI-A-1");
    assert.deepEqual(desired.map(o => o.enabled), expected);
    const commands = outputCommands(outputs, desired);
    const firstOff = commands.findIndex(c => c[4] === "off");
    assert.equal(commands.some((c, i) => c[4] === "on" && firstOff >= 0 && i > firstOff), false);
}
assert.deepEqual(outputCommands(outputs, desiredOutputs(outputs, "external", "eDP-1", "HDMI-A-1")), [
    ["niri", "msg", "output", "HDMI-A-1", "on"], ["niri", "msg", "output", "eDP-1", "off"],
    ["niri", "msg", "output", "DP-1", "off"]]);
''')

    def test_invalid_modes_disconnected_targets_and_all_off_are_rejected(self):
        self.run_js('''
const outputs = [{name: "eDP-1", enabled: true}, {name: "HDMI-A-1", enabled: false}];
assert.throws(() => desiredOutputs(outputs, "unknown", "eDP-1", "HDMI-A-1"));
assert.throws(() => desiredOutputs(outputs, "duplicate", "eDP-1", "eDP-1"));
assert.throws(() => desiredOutputs(outputs, "external", "eDP-1", "DP-1"));
assert.throws(() => desiredOutputs(outputs, "internal", "missing", ""));
assert.throws(() => outputCommands(outputs, outputs.map(o => ({name: o.name, enabled: false}))));
assert.throws(() => outputCommands(outputs, [{name: "missing", enabled: true}]));
assert.deepEqual(desiredOutputs([outputs[0]], "internal", "eDP-1", ""), [outputs[0]]);
''')

    def test_output_parsing_defaults_and_unplugged_rollback(self):
        self.run_js('''
const raw = {"HDMI-A-1": {name: "HDMI-A-1", make: "Example", model: "TV", modes: [], current_mode: null, logical: null},
    "eDP-1": {name: "eDP-1", modes: [{}], current_mode: 0, logical: {}}};
const outputs = outputList(raw);
assert.equal(outputs[0].enabled, false);
assert.equal(outputs[1].enabled, true);
assert.equal(defaultSource(outputs, "HDMI-A-1"), "eDP-1");
assert.equal(defaultSource([outputs[0]], "HDMI-A-1"), "HDMI-A-1");
assert.equal(defaultSource([], ""), "");
for (const invalid of [null, [], {x: {}}, {x: {name: "x", modes: []}}, {x: {...raw["eDP-1"], name: "y"}}])
    assert.throws(() => outputList(invalid));
assert.deepEqual(outputCommands([outputs[1]], outputs), []);
''')


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class ProjectionServiceTests(unittest.TestCase):
    def run_service(self, body, fail_once=False, malformed=False):
        with tempfile.TemporaryDirectory(prefix="projection-") as directory:
            root = Path(directory)
            services = root / "services"
            services.mkdir()
            for name in ("ScreenProject.qml", "ScreenProjection.js"):
                shutil.copy(REPOSITORY / "services" / name, services)
            (services / "NiriData.qml").write_text('''pragma Singleton
import Quickshell
Singleton { property bool isNiri: true; property string currentOutput: "eDP-1"; signal rawEvent(string line) }
''')
            common = root / "modules/common"
            common.mkdir(parents=True)
            (common / "Translation.qml").write_text('pragma Singleton\nimport Quickshell\nSingleton { function tr(text) { return text; } }')
            binary = root / "bin"
            binary.mkdir()
            state = root / "state.json"
            state.write_text(json.dumps({"eDP-1": True, "HDMI-A-1": False}))
            log = root / "commands.jsonl"
            fake = binary / "niri"
            fake.write_text('''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
state_path = Path(os.environ["PROJECTION_STATE"])
state = json.loads(state_path.read_text())
args = sys.argv[1:]
if args == ["msg", "-j", "outputs"]:
    if os.environ.get("PROJECTION_MALFORMED") == "1":
        print("not json")
    else:
        print(json.dumps({name: {"name": name, "modes": [{}], "current_mode": 0 if enabled else None,
            "logical": {} if enabled else None} for name, enabled in state.items()}))
elif len(args) == 4 and args[:2] == ["msg", "output"]:
    with open(os.environ["PROJECTION_LOG"], "a") as stream:
        stream.write(json.dumps(args[2:]) + "\\n")
    marker = state_path.with_suffix(".failed")
    if os.environ.get("PROJECTION_FAIL") == "1" and args[2:] == ["eDP-1", "off"] and not marker.exists():
        marker.touch()
        print("Simulated output failure", file=sys.stderr)
        sys.exit(1)
    state[args[2]] = args[3] == "on"
    if not any(state.values()):
        print("All displays disabled", file=sys.stderr)
        sys.exit(2)
    state_path.write_text(json.dumps(state))
elif args == ["msg", "test-unplug"]:
    state.pop("HDMI-A-1", None)
    state_path.write_text(json.dumps(state))
else:
    sys.exit(3)
''')
            fake.chmod(0o755)
            (root / "shell.qml").write_text('''import QtQuick
import Quickshell
import Quickshell.Io
import "services"
ShellRoot {
    id: root
    property int stage: 0
    function check(condition, message) {
        if (!condition) { console.error("ASSERTION_FAILED", message); Qt.quit(); }
    }
    Component.onCompleted: ScreenProject.load()
    Process {
        id: unplug
        command: ["niri", "msg", "test-unplug"]
        onExited: { NiriData.rawEvent('{"OutputsChanged":{}}'); root.stage++; }
    }
    Timer {
        interval: 30; repeat: true; running: true
        onTriggered: {
            if (ScreenProject.busy || ScreenProject.refreshing) return;
''' + body + '''
        }
    }
    Timer { interval: 8000; running: true; onTriggered: { console.error("ASSERTION_FAILED", "Service stalled"); Qt.quit(); } }
}
''')
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", PATH=str(binary) + os.pathsep + os.environ["PATH"],
                       PROJECTION_STATE=str(state), PROJECTION_LOG=str(log), PROJECTION_FAIL=str(int(fail_once)),
                       PROJECTION_MALFORMED=str(int(malformed)))
            result = subprocess.run(["qs", "-p", str(root)], capture_output=True, text=True, timeout=12, env=env)
            output = result.stdout + result.stderr
            output += "\nCommands: " + (log.read_text() if log.exists() else "none") + "\nState: " + state.read_text()
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("PROJECTION_TEST_DONE", output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Error loading configuration"):
                self.assertNotIn(error, output)
            return [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []

    def test_profiles_keep_manual_revert_timeout_and_capture_failure(self):
        commands = self.run_service('''
            switch (root.stage) {
            case 0:
                root.check(ScreenProject.sourceName === "eDP-1", "Internal screen must be the default source");
                root.check(ScreenProject.targetName === "HDMI-A-1", "Disabled connected targets must be selectable");
                ScreenProject.apply("external"); root.stage++; break;
            case 1:
                root.check(ScreenProject.confirming && ScreenProject.mode === "external", "Confirm external mode: " + ScreenProject.error);
                ScreenProject.keep();
                root.check(!ScreenProject.savedOutputs.length, "Keep must discard rollback");
                ScreenProject.apply("internal"); root.stage++; break;
            case 2: ScreenProject.revert(); root.stage++; break;
            case 3:
                root.check(ScreenProject.mode === "external", "Revert must restore the previous profile");
                ScreenProject.apply("extend"); root.stage++; break;
            case 4: ScreenProject.secondsRemaining = 1; root.stage++; break;
            case 5:
                if (ScreenProject.confirming) return;
                root.check(ScreenProject.mode === "external", "Timer must restore the previous profile");
                ScreenProject.apply("duplicate"); root.stage++; break;
            case 6:
                root.check(ScreenProject.mode === "duplicate", "Duplicate profile must start");
                ScreenProject.mirrorFailed(); root.stage++; break;
            case 7:
                root.check(!ScreenProject.confirming && ScreenProject.mode === "", "Capture failure must stop duplication");
                root.check(ScreenProject.error.length > 0, "Capture failure must be visible");
                console.log("PROJECTION_TEST_DONE"); Qt.quit(); break;
            }
''')
        self.assertEqual(commands, [["HDMI-A-1", "on"], ["eDP-1", "off"],
                                    ["eDP-1", "on"], ["HDMI-A-1", "off"],
                                    ["HDMI-A-1", "on"], ["eDP-1", "off"],
                                    ["eDP-1", "on"], ["eDP-1", "off"],
                                    ["eDP-1", "on"], ["eDP-1", "off"]])

    def test_failed_change_restores_outputs_and_reports_error(self):
        commands = self.run_service('''
            if (root.stage === 0) { ScreenProject.apply("external"); root.stage++; return; }
            root.check(ScreenProject.error.includes("Simulated output failure"), "Command failure must be reported: " + ScreenProject.error);
            root.check(ScreenProject.outputs.find(o => o.name === "eDP-1").enabled, "Internal screen must remain on");
            root.check(!ScreenProject.outputs.find(o => o.name === "HDMI-A-1").enabled, "Target must be restored");
            root.check(!ScreenProject.confirming, "Failed profile must not await confirmation");
            console.log("PROJECTION_TEST_DONE"); Qt.quit();
''', fail_once=True)
        self.assertEqual(commands, [["HDMI-A-1", "on"], ["eDP-1", "off"], ["HDMI-A-1", "off"]])

    def test_malformed_output_response_never_changes_displays(self):
        commands = self.run_service('''
            root.check(ScreenProject.error.length > 0, "Invalid output data must be reported");
            root.check(ScreenProject.outputs.length === 0, "Invalid output data must not become selectable");
            console.log("PROJECTION_TEST_DONE"); Qt.quit();
''', malformed=True)
        self.assertEqual(commands, [])

    def test_unplugging_projector_recovers_the_remaining_display(self):
        commands = self.run_service('''
            switch (root.stage) {
            case 0: ScreenProject.apply("external"); root.stage++; break;
            case 1: ScreenProject.keep(); ScreenProject.apply("duplicate"); root.stage++; break;
            case 2: unplug.running = true; root.stage++; break;
            case 3: return;
            case 4:
                root.check(ScreenProject.mode === "" && !ScreenProject.confirming, "Unplug must stop duplication");
                root.check(ScreenProject.outputs.length === 1 && ScreenProject.outputs[0].enabled, "Remaining display must be enabled");
                root.check(ScreenProject.error.includes("disconnected"), "Unplug must be reported");
                console.log("PROJECTION_TEST_DONE"); Qt.quit(); break;
            }
''')
        self.assertEqual(commands, [["HDMI-A-1", "on"], ["eDP-1", "off"], ["eDP-1", "on"]])
