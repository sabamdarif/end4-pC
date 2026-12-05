import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from ui_test_utils import qml_block


REPOSITORY = Path(__file__).resolve().parents[1]
LENS_SCRIPT = REPOSITORY / "scripts/images/lens-search.sh"


class LensSearchScriptTests(unittest.TestCase):
    def run_lens_script(self, args, xdg_open_exit=0):
        with tempfile.TemporaryDirectory(prefix="lens-test-") as directory:
            root = Path(directory)
            runtime_dir = root / "runtime"
            runtime_dir.mkdir()
            bin_dir = root / "bin"
            bin_dir.mkdir()
            opened_log = root / "opened.txt"
            captured_html = root / "captured.html"
            xdg_open = bin_dir / "xdg-open"
            xdg_open.write_text(f'''#!/usr/bin/env bash
printf '%s' "$1" > {json.dumps(str(opened_log))}
if [[ -f "$1" ]]; then
    cp "$1" {json.dumps(str(captured_html))}
fi
exit {xdg_open_exit}
''')
            xdg_open.chmod(0o755)
            env = dict(
                os.environ,
                XDG_RUNTIME_DIR=str(runtime_dir),
                PATH=f"{bin_dir}:{os.environ['PATH']}",
            )
            result = subprocess.run(
                ["bash", str(LENS_SCRIPT), *args],
                capture_output=True,
                text=True,
                timeout=5,
                env=env,
            )
            opened = opened_log.read_text() if opened_log.exists() else ""
            html = captured_html.read_text() if captured_html.exists() else ""
            remaining = list((runtime_dir / "ii-lens").glob("lens-*.html")) if (runtime_dir / "ii-lens").exists() else []
            return result, opened, html, remaining

    def test_missing_or_empty_image_fails_without_creating_html(self):
        with tempfile.TemporaryDirectory(prefix="lens-empty-") as directory:
            empty = Path(directory) / "empty.png"
            empty.write_bytes(b"")
            for target in (str(Path(directory) / "missing.png"), str(empty)):
                with self.subTest(target=target):
                    result, opened, _, remaining = self.run_lens_script([target])
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(opened, "")
                    self.assertEqual(remaining, [])

    def test_generates_inline_upload_page_and_opens_browser(self):
        payload = b"\x89PNG\r\n\x1a\nfake-png-bytes"
        with tempfile.TemporaryDirectory(prefix="lens-img-") as directory:
            image = Path(directory) / "crop.png"
            image.write_bytes(payload)
            result, opened, html, remaining = self.run_lens_script([str(image)])
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(opened.endswith(".html"))
            self.assertEqual(len(remaining), 1)
            self.assertIn("https://lens.google.com/v3/upload", html)
            self.assertIn('name="encoded_image"', html)
            self.assertIn(base64.b64encode(payload).decode("ascii"), html)
            self.assertIn('const mime = "image/png";', html)

    def test_xdg_open_failure_removes_generated_page(self):
        with tempfile.TemporaryDirectory(prefix="lens-fail-") as directory:
            image = Path(directory) / "crop.jpg"
            image.write_bytes(b"\xff\xd8\xff\xe0fake-jpg")
            result, opened, html, remaining = self.run_lens_script([str(image)], xdg_open_exit=1)
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(opened.endswith(".html"))
            self.assertIn('const mime = "image/jpeg";', html)
            self.assertEqual(remaining, [])


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class LensSearchQmlTests(unittest.TestCase):
    def test_screenshot_action_routes_lens_through_script_and_keeps_other_engines(self):
        with tempfile.TemporaryDirectory(prefix="lens-qml-") as directory:
            root = Path(directory)
            common = root / "modules/common"
            utils = common / "utils"
            functions = common / "functions"
            widgets = common / "widgets"
            services = root / "services"
            for path in (utils, functions, widgets, services):
                path.mkdir(parents=True)
            shutil.copy(REPOSITORY / "modules/common/utils/ScreenshotAction.qml", utils)
            (common / "Config.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    property var options: ({
        search: {
            imageSearch: {
                imageSearchEngineBaseUrl: "https://lens.google.com/uploadbyurl?url="
            }
        }
    })
}
''')
            (common / "Directories.qml").write_text(f'''pragma Singleton
import Quickshell
Singleton {{
    property string scriptPath: {json.dumps(str(REPOSITORY / "scripts"))}
}}
''')
            (functions / "FileUtils.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    function trimFileProtocol(path) { return path.replace(/^file:\\/\\//, ""); }
}
''')
            (functions / "StringUtils.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    function shellSingleQuoteEscape(str) { return String(str).replace(/'/g, "'\\\\''"); }
}
''')
            (widgets / "StubWidget.qml").write_text("import QtQuick\nItem {}\n")
            (services / "StubService.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")
            (root / "shell.qml").write_text('''import QtQuick
import Quickshell
import qs.modules.common.utils
ShellRoot {
    id: root
    function check(condition, message) {
        if (!condition) console.error("ASSERTION_FAILED", message);
    }
    Timer {
        interval: 100; running: true
        onTriggered: {
            const lensCmd = ScreenshotAction.getCommand(10, 20, 30, 40, "/tmp/shot.png", ScreenshotAction.Action.Search);
            check(Array.isArray(lensCmd) && lensCmd.length === 3, "lens command has bash -c shape");
            check(lensCmd[2].includes("lens-search.sh"), "lens uses lens-search.sh");
            check(!lensCmd[2].includes("uguu.se"), "lens does not call dead uguu.se");

            ScreenshotAction.imageSearchEngineBaseUrl = "https://example.invalid/search?url=";
            const otherCmd = ScreenshotAction.getCommand(10, 20, 30, 40, "/tmp/shot.png", ScreenshotAction.Action.Search);
            check(otherCmd[2].includes("https://example.invalid/search?url="), "non-lens engine keeps uploadbyurl");
            check(otherCmd[2].includes("https://uguu.se/upload"), "non-lens engine keeps upload endpoint");
            console.log("LENS_QML_TEST_DONE");
            Qt.quit();
        }
    }
}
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
            self.assertIn("LENS_QML_TEST_DONE", output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError"):
                self.assertNotIn(error, output)

    def test_island_lens_search_uses_script_and_reports_status(self):
        with tempfile.TemporaryDirectory(prefix="lens-island-") as directory:
            root = Path(directory)
            img = root / "sample.png"
            img.write_bytes(b"\x89PNG\r\n\x1a\nsample")
            bin_dir = root / "bin"
            bin_dir.mkdir()
            xdg_open = bin_dir / "xdg-open"
            xdg_open.write_text("#!/usr/bin/env bash\nexit 0\n")
            xdg_open.chmod(0o755)
            runtime_dir = root / "runtime"
            runtime_dir.mkdir()

            stubs = root / "stubs"
            stubs.mkdir()
            (stubs / "Directories.qml").write_text(f'''pragma Singleton
import Quickshell
Singleton {{
    property string scriptPath: {json.dumps(str(REPOSITORY / "scripts"))}
}}
''')
            (stubs / "FileUtils.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    function trimFileProtocol(path) { return path.replace(/^file:\\/\\//, ""); }
}
''')
            (stubs / "Translation.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    function tr(text) { return text; }
}
''')
            lens_block = qml_block(
                "services/IslandEvents.qml",
                "    readonly property string lensSearchScriptPath:",
                "    property real downloadRate:",
            )
            (root / "shell.qml").write_text(f'''import QtQuick
import Quickshell
import Quickshell.Io
import "stubs"
ShellRoot {{
    id: root
    property var activities: []
    function check(condition, message) {{
        if (!condition) console.error("ASSERTION_FAILED", message);
    }}
    function upsertActivity(id, title, detail, icon, progress, state) {{
        root.activities = [...root.activities, {{ id: id, detail: detail, state: state }}];
        if (state === "done" && !root.testedFailure) {{
            root.testedFailure = true;
            root.lensSearch({json.dumps(str(root / "missing.png"))});
        }} else if (state === "error" && root.testedFailure) {{
            check(root.activities.some(a => a.state === "done"), "success reported before error");
            console.log("LENS_ISLAND_TEST_DONE");
            Qt.quit();
        }}
    }}
    property bool testedFailure: false
''' + lens_block + f'''
    Timer {{
        interval: 100; running: true
        onTriggered: root.lensSearch({json.dumps(str(img))})
    }}
    Timer {{ interval: 4000; running: true; onTriggered: Qt.quit() }}
}}
''')
            result = subprocess.run(
                ["qs", "-p", str(root)],
                capture_output=True,
                text=True,
                timeout=8,
                env=dict(
                    os.environ,
                    QT_QPA_PLATFORM="offscreen",
                    XDG_RUNTIME_DIR=str(runtime_dir),
                    PATH=f"{bin_dir}:{os.environ['PATH']}",
                ),
            )
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("LENS_ISLAND_TEST_DONE", output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Process failed to start"):
                self.assertNotIn(error, output)


if __name__ == "__main__":
    unittest.main()
