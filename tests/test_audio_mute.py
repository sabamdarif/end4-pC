from pathlib import Path
import shutil
import unittest

from ui_test_utils import qml_block, run_qml


REPOSITORY = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class AudioMuteTests(unittest.TestCase):
    def test_microphone_devices_tracked_in_pw_object_tracker(self):
        source = (REPOSITORY / "services/Audio.qml").read_text()
        self.assertIn("...root.microphoneDevices", source)
        self.assertIn("PwObjectTracker", source)

    def test_toggle_mic_mute_handles_mixed_ready_and_unbound_nodes(self):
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

        body = (
            '''
            QtObject {
                id: mic1
                property string name: "alsa_input.mic1"
                property bool ready: true
                property var audio: QtObject {
                    property bool muted: true
                }
            }
            QtObject {
                id: mic2
                property string name: "alsa_input.mic2"
                property bool ready: true
                property var audio: QtObject {
                    property bool muted: false
                }
            }
            QtObject {
                id: unboundMic
                property string name: "alsa_input.unbound"
                property bool ready: false
                property var audio: QtObject {
                    property bool muted: false
                    onMutedChanged: root.check(false, "must not mutate unbound node")
                }
            }
            QtObject {
                id: monitorSource
                property string name: "alsa_output.speaker.monitor"
                property bool ready: true
                property var audio: QtObject {
                    property bool muted: false
                    onMutedChanged: root.check(false, "must not mutate monitor source")
                }
            }
            property var sink: QtObject {
                property bool ready: true
                property var audio: QtObject {
                    property bool muted: false
                }
            }
            property var inputDevices: [mic1, mic2, unboundMic, monitorSource]
            '''
            + devices_block
            + controls_block
            + '''
            Component.onCompleted: {
                root.check(root.microphoneDevices.length === 3, "excludes monitor sources");
                root.check(root.micUnmuted === true, "one ready mic is live");
                root.check(root.micMuted === false, "not all mics muted");

                root.toggleMicMute();
                root.check(root.inputDevices[0].audio.muted === true, "mic1 stays muted");
                root.check(root.inputDevices[1].audio.muted === true, "mic2 becomes muted");
                root.check(root.micUnmuted === false, "all ready mics are muted");
                root.check(root.micMuted === true, "micMuted becomes true");

                root.toggleMicMute();
                root.check(root.inputDevices[0].audio.muted === false, "mic1 becomes unmuted");
                root.check(root.inputDevices[1].audio.muted === false, "mic2 becomes unmuted");
                root.check(root.micUnmuted === true, "micUnmuted becomes true");
                root.check(root.micMuted === false, "micMuted becomes false");

                root.toggleMute();
                root.check(root.sink.audio.muted === true, "sink mutes");
                root.toggleMute();
                root.check(root.sink.audio.muted === false, "sink unmutes");

                console.log("UI_TEST_DONE");
                Qt.quit();
            }
            '''
        )
        run_qml(self, body)


if __name__ == "__main__":
    unittest.main()
