import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from ui_test_utils import qml_block


REPOSITORY = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class AudioMuteTests(unittest.TestCase):
    def run_audio_case(self, initial_state, extra_qml):
        devices_block = qml_block(
            "services/Audio.qml",
            "readonly property list<var> microphoneDevices:",
            "// Signals",
        )
        controls_block = qml_block(
            "services/Audio.qml",
            "function toggleMute()",
            "function incrementVolume()",
        )
        watchers_block = qml_block(
            "services/Audio.qml",
            "Instantiator {",
            "Connections { // Protection",
        )

        with tempfile.TemporaryDirectory(prefix="audio-mute-", dir=os.environ.get("TMPDIR")) as directory:
            root = Path(directory)
            common = root / "modules/common"
            common.mkdir(parents=True)
            (root / "states.json").write_text(json.dumps(initial_state))
            shutil.copy(REPOSITORY / "modules/common/Persistent.qml", common)
            (common / "Directories.qml").write_text(f'''pragma Singleton
import Quickshell
Singleton {{ readonly property string state: {json.dumps(str(root))} }}
''')
            (root / "shell.qml").write_text(f'''import QtQuick
import Quickshell
import "modules/common"
ShellRoot {{
    Item {{
        id: root
        function check(condition, message) {{
            if (!condition) console.error("ASSERTION_FAILED", message);
        }}
        QtObject {{
            id: mic1
            property string name: "alsa_input.mic1"
            property bool ready: true
            property var audio: QtObject {{
                property bool muted: true
            }}
        }}
        QtObject {{
            id: mic2
            property string name: "alsa_input.mic2"
            property bool ready: true
            property var audio: QtObject {{
                property bool muted: false
            }}
        }}
        QtObject {{
            id: unboundMic
            property string name: "alsa_input.unbound"
            property bool ready: false
            property var audio: QtObject {{
                property bool muted: false
                onMutedChanged: root.check(false, "must not mutate unbound node")
            }}
        }}
        QtObject {{
            id: monitorSource
            property string name: "alsa_output.speaker.monitor"
            property bool ready: true
            property var audio: QtObject {{
                property bool muted: false
                onMutedChanged: root.check(false, "must not mutate monitor source")
            }}
        }}
        property var sink: QtObject {{
            property bool ready: true
            property var audio: QtObject {{
                property bool muted: false
            }}
        }}
        property var inputDevices: [mic1, mic2, unboundMic, monitorSource]
        {devices_block}
        {controls_block}
        {watchers_block}
        {extra_qml}
    }}
    Timer {{ interval: 2000; running: true; onTriggered: Qt.quit() }}
}}
''')
            result = subprocess.run(
                ["qs", "-p", str(root)],
                capture_output=True,
                text=True,
                timeout=8,
                env=dict(os.environ, QT_QPA_PLATFORM="offscreen"),
            )
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("UI_TEST_DONE", output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Error loading configuration"):
                self.assertNotIn(error, output)
            return json.loads((root / "states.json").read_text())

    def test_microphone_devices_tracked_in_pw_object_tracker(self):
        source = (REPOSITORY / "services/Audio.qml").read_text()
        self.assertIn("...root.microphoneDevices", source)
        self.assertIn("PwObjectTracker", source)

    def test_toggle_mic_mute_handles_mixed_ready_and_unbound_nodes(self):
        state = self.run_audio_case({}, '''
            Timer {
                interval: 250
                running: true
                onTriggered: {
                    root.check(root.micMutePersistenceReady === true, "persistent ready");
                    root.check(root.microphoneDevices.length === 3, "excludes monitor sources");
                    root.check(root.micUnmuted === true, "one ready mic is live");
                    root.check(root.micMuted === false, "not all mics muted");

                    root.toggleMicMute();
                    root.check(mic1.audio.muted === true, "mic1 stays muted");
                    root.check(mic2.audio.muted === true, "mic2 becomes muted");
                    root.check(root.micUnmuted === false, "all ready mics are muted");
                    root.check(root.micMuted === true, "micMuted becomes true");
                    root.check(Persistent.states.audio.micMuted === true, "persists micMuted true");

                    root.toggleMicMute();
                    root.check(mic1.audio.muted === false, "mic1 becomes unmuted");
                    root.check(mic2.audio.muted === false, "mic2 becomes unmuted");
                    root.check(root.micUnmuted === true, "micUnmuted becomes true");
                    root.check(root.micMuted === false, "micMuted becomes false");
                    root.check(Persistent.states.audio.micMuted === false, "persists micMuted false");

                    root.toggleMute();
                    root.check(root.sink.audio.muted === true, "sink mutes");
                    root.toggleMute();
                    root.check(root.sink.audio.muted === false, "sink unmutes");
                }
            }
            Timer {
                interval: 500
                running: true
                onTriggered: {
                    console.log("UI_TEST_DONE");
                    Qt.quit();
                }
            }
        ''')
        self.assertFalse(state["audio"]["micMuted"])

    def test_persisted_mic_mute_restores_across_restart_and_late_ready_nodes(self):
        state = self.run_audio_case({"audio": {"micMuted": True}}, '''
            QtObject {
                id: lateMic
                property string name: "bluez_input.late"
                property bool ready: false
                property var audio: QtObject {
                    property bool muted: false
                }
            }
            Timer {
                interval: 250
                running: true
                onTriggered: {
                    root.check(root.micMutePersistenceReady === true, "persistent ready");
                    root.check(mic1.audio.muted === true, "mic1 remains muted");
                    root.check(mic2.audio.muted === true, "unpersisted mic2 muted on startup");
                    root.check(root.micMuted === true, "all ready mics muted");
                    root.check(Persistent.states.audio.micMuted === true, "persisted flag intact");

                    root.inputDevices = [mic1, mic2, lateMic, monitorSource];
                    lateMic.ready = true;
                    root.check(lateMic.audio.muted === true, "late-ready mic muted automatically");
                    root.check(Persistent.states.audio.micMuted === true, "persisted flag stays true");

                    mic1.audio.muted = false;
                    root.check(Persistent.states.audio.micMuted === false, "external unmute clears persisted flag");
                }
            }
            Timer {
                interval: 500
                running: true
                onTriggered: {
                    console.log("UI_TEST_DONE");
                    Qt.quit();
                }
            }
        ''')
        self.assertFalse(state["audio"]["micMuted"])

    def test_persisted_mic_unmuted_leaves_devices_unchanged_on_restart(self):
        state = self.run_audio_case({"audio": {"micMuted": False}}, '''
            Timer {
                interval: 250
                running: true
                onTriggered: {
                    root.check(root.micMutePersistenceReady === true, "persistent ready");
                    root.check(mic1.audio.muted === true, "mic1 keeps pipewire state");
                    root.check(mic2.audio.muted === false, "mic2 stays unmuted");
                    root.check(root.micMuted === false, "micMuted stays false");
                    console.log("UI_TEST_DONE");
                    Qt.quit();
                }
            }
        ''')
        self.assertFalse(state["audio"]["micMuted"])


if __name__ == "__main__":
    unittest.main()
