from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
import unittest


REPOSITORY = Path(__file__).resolve().parents[1]
SCRIPT = REPOSITORY / "scripts/notifications/github_notifications.py"


class MockGitHubState:
    def __init__(self):
        self.lock = threading.Lock()
        self.requests = []
        self.last_modified = "Sun, 06 Dec 2026 09:00:00 GMT"
        self.poll_interval = "90"
        self.threads = []
        self.force_status = None
        self.force_headers = {}
        self.expected_token = "ghp_test_token_123"
        self.user_login = "octocat"
        self.comment_html_url = "https://github.com/octocat/repo/issues/7#issuecomment-55"
        self.avatar_bytes = b"\x89PNG\r\n\x1a\nfake-png-data"


def make_handler(state: MockGitHubState):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            return

        def check_auth(self):
            auth = self.headers.get("Authorization", "")
            return auth == f"Bearer {state.expected_token}"

        def send_json(self, status: int, body_obj, headers: dict | None = None):
            payload = json.dumps(body_obj).encode("utf-8") if body_obj is not None else b""
            self.send_response(status)
            if payload:
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
            for k, v in (headers or {}).items():
                self.send_header(k, v)
            self.end_headers()
            if payload:
                self.wfile.write(payload)

        def do_GET(self):
            with state.lock:
                state.requests.append(("GET", self.path, dict(self.headers)))
                if state.force_status is not None:
                    self.send_json(state.force_status, {"message": "forced error"}, state.force_headers)
                    return
                if self.path == "/avatar.png":
                    self.send_response(200)
                    self.send_header("Content-Type", "image/png")
                    self.send_header("Content-Length", str(len(state.avatar_bytes)))
                    self.end_headers()
                    self.wfile.write(state.avatar_bytes)
                    return
                if not self.check_auth():
                    self.send_json(401, {"message": "Bad credentials"})
                    return
                if self.path == "/user":
                    self.send_json(200, {"login": state.user_login})
                    return
                if self.path == "/repos/octocat/repo/issues/comments/55":
                    self.send_json(200, {"html_url": state.comment_html_url})
                    return
                if self.path == "/repos/octocat/repo/actions/runs?check_suite_id=777":
                    self.send_json(200, {
                        "workflow_runs": [
                            {
                                "id": 47637763246,
                                "name": "Build Packages",
                                "head_branch": "pr-branch",
                                "conclusion": "failure",
                                "updated_at": "2026-12-06T09:00:05Z",
                                "html_url": "https://github.com/octocat/repo/actions/runs/47637763246",
                            }
                        ]
                    })
                    return
                if self.path == "/repos/octocat/repo/actions/runs?per_page=30":
                    self.send_json(200, {
                        "workflow_runs": [
                            {
                                "id": 47637763000,
                                "name": "Lint",
                                "head_branch": "main",
                                "conclusion": "success",
                                "updated_at": "2026-12-06T09:00:00Z",
                                "html_url": "https://github.com/octocat/repo/actions/runs/47637763000",
                            },
                            {
                                "id": 47637763246,
                                "name": "Build Packages",
                                "head_branch": "pr-branch",
                                "conclusion": "failure",
                                "updated_at": "2026-12-06T09:00:05Z",
                                "html_url": "https://github.com/octocat/repo/actions/runs/47637763246",
                            },
                        ]
                    })
                    return
                if self.path.startswith("/notifications"):
                    ims = self.headers.get("If-Modified-Since", "")
                    if ims and ims == state.last_modified:
                        self.send_response(304)
                        self.send_header("X-Poll-Interval", state.poll_interval)
                        self.send_header("X-RateLimit-Remaining", "4999")
                        self.end_headers()
                        return
                    self.send_json(
                        200,
                        state.threads,
                        {
                            "Last-Modified": state.last_modified,
                            "X-Poll-Interval": state.poll_interval,
                            "X-RateLimit-Remaining": "4998",
                            "X-OAuth-Scopes": "notifications, repo",
                        },
                    )
                    return
            self.send_json(404, {"message": "Not Found"})

        def do_PATCH(self):
            with state.lock:
                state.requests.append(("PATCH", self.path, dict(self.headers)))
                if not self.check_auth():
                    self.send_json(401, {"message": "Bad credentials"})
                    return
                if self.path.startswith("/notifications/threads/"):
                    tid = self.path.split("/")[-1]
                    state.threads = [t for t in state.threads if str(t.get("id")) != tid]
                    self.send_json(205, None)
                    return
            self.send_json(404, {"message": "Not Found"})

        def do_DELETE(self):
            with state.lock:
                state.requests.append(("DELETE", self.path, dict(self.headers)))
                if not self.check_auth():
                    self.send_json(401, {"message": "Bad credentials"})
                    return
                if self.path.startswith("/notifications/threads/"):
                    tid = self.path.split("/")[-1]
                    state.threads = [t for t in state.threads if str(t.get("id")) != tid]
                    self.send_json(204, None)
                    return
            self.send_json(404, {"message": "Not Found"})

    return Handler


def sample_thread(thread_id: str, title: str, subject_type: str, subject_url: str, base_url: str, updated_at: str = "2026-12-06T09:00:00Z", reason: str = "mention"):
    return {
        "id": thread_id,
        "unread": True,
        "reason": reason,
        "updated_at": updated_at,
        "subject": {
            "title": title,
            "url": subject_url,
            "latest_comment_url": "",
            "type": subject_type,
        },
        "repository": {
            "full_name": "octocat/repo",
            "private": False,
            "html_url": "https://github.com/octocat/repo",
            "owner": {
                "login": "octocat",
                "avatar_url": f"{base_url}/avatar.png",
            },
        },
    }


class GitHubNotificationsHelperTests(unittest.TestCase):
    def setUp(self):
        self.state = MockGitHubState()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(self.state))
        self.port = self.server.server_port
        self.base_url = f"http://127.0.0.1:{self.port}"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def run_helper(self, action: str, payload: dict, env: dict | None = None):
        proc = subprocess.run(
            ["python3", str(SCRIPT), "--action", action, "--api-base", self.base_url],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            timeout=10,
            env=env,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        return json.loads(proc.stdout)

    def test_poll_conditional_mapping_and_avatar_cache(self):
        with tempfile.TemporaryDirectory(prefix="gh-notif-cache-", dir=os.environ.get("TMPDIR")) as cache_dir:
            self.state.threads = [
                sample_thread("101", "Fix race condition", "PullRequest", f"{self.base_url}/repos/octocat/repo/pulls/42", self.base_url),
                sample_thread("102", "Memory leak", "Issue", f"{self.base_url}/repos/octocat/repo/issues/7", self.base_url, reason="author"),
                sample_thread("103", "Build failed", "CheckSuite", "", self.base_url, reason="ci_activity"),
            ]
            res = self.run_helper("poll", {
                "token": self.state.expected_token,
                "authSource": "keyring",
                "participating": True,
                "cacheDir": cache_dir,
            })
            self.assertTrue(res["ok"], res)
            self.assertFalse(res["notModified"])
            self.assertEqual(res["pollInterval"], 90)
            self.assertEqual(res["resolvedAuthSource"], "keyring")
            self.assertEqual(len(res["threads"]), 3)
            self.assertEqual(res["threads"][0]["htmlUrl"], "https://github.com/octocat/repo/pull/42")
            self.assertEqual(res["threads"][1]["htmlUrl"], "https://github.com/octocat/repo/issues/7")
            self.assertEqual(res["threads"][2]["htmlUrl"], "https://github.com/octocat/repo/actions")

            avatar_uri = res["threads"][0]["avatarPath"]
            self.assertTrue(avatar_uri.startswith("file://"))
            avatar_file = Path(avatar_uri[len("file://"):])
            self.assertTrue(avatar_file.exists())
            self.assertEqual(avatar_file.read_bytes(), self.state.avatar_bytes)

            self.assertTrue(any("participating=true" in path for _m, path, _h in self.state.requests))

            not_mod = self.run_helper("poll", {
                "token": self.state.expected_token,
                "authSource": "keyring",
                "ifModifiedSince": res["lastModified"],
            })
            self.assertTrue(not_mod["ok"])
            self.assertTrue(not_mod["notModified"])
            self.assertEqual(not_mod["pollInterval"], 90)

    def test_mutations_resolve_url_and_verify(self):
        self.state.threads = [
            sample_thread("201", "Issue 7", "Issue", f"{self.base_url}/repos/octocat/repo/issues/7", self.base_url),
            sample_thread("202", "Issue 8", "Issue", f"{self.base_url}/repos/octocat/repo/issues/8", self.base_url),
        ]

        verify = self.run_helper("verify", {"token": self.state.expected_token, "authSource": "keyring"})
        self.assertTrue(verify["ok"])
        self.assertEqual(verify["username"], "octocat")
        self.assertIn("notifications", verify["scopes"])

        resolved = self.run_helper("resolve-url", {
            "token": self.state.expected_token,
            "latestCommentUrl": f"{self.base_url}/repos/octocat/repo/issues/comments/55",
            "fallbackUrl": "https://github.com/octocat/repo/issues/7",
        })
        self.assertTrue(resolved["ok"])
        self.assertEqual(resolved["url"], self.state.comment_html_url)

        suite_by_id = self.run_helper("resolve-url", {
            "token": self.state.expected_token,
            "subjectType": "CheckSuite",
            "subjectUrl": f"{self.base_url}/repos/octocat/repo/check-suites/777",
            "repoFullName": "octocat/repo",
            "fallbackUrl": "https://github.com/octocat/repo/actions",
        })
        self.assertTrue(suite_by_id["ok"])
        self.assertEqual(suite_by_id["url"], "https://github.com/octocat/repo/actions/runs/47637763246")

        suite_without_url = self.run_helper("resolve-url", {
            "token": self.state.expected_token,
            "subjectType": "CheckSuite",
            "subjectUrl": "",
            "repoFullName": "octocat/repo",
            "subjectTitle": "Build Packages workflow run, attempt #1 failed for pr-branch",
            "updatedAt": "2026-12-06T09:00:10Z",
            "fallbackUrl": "https://github.com/octocat/repo/actions",
        })
        self.assertTrue(suite_without_url["ok"])
        self.assertEqual(suite_without_url["url"], "https://github.com/octocat/repo/actions/runs/47637763246")

        read_res = self.run_helper("mark-read", {"token": self.state.expected_token, "threadId": "201"})
        self.assertTrue(read_res["ok"])
        self.assertEqual(len(self.state.threads), 1)

        done_res = self.run_helper("mark-done", {"token": self.state.expected_token, "threadId": "202"})
        self.assertTrue(done_res["ok"])
        self.assertEqual(len(self.state.threads), 0)

        bad_id = self.run_helper("mark-read", {"token": self.state.expected_token, "threadId": "../evil"})
        self.assertFalse(bad_id["ok"])
        self.assertEqual(bad_id["errorCode"], "invalid_input")

    def test_errors_and_gh_cli_fallback(self):
        no_tok = self.run_helper("poll", {"token": "", "authSource": "keyring"})
        self.assertFalse(no_tok["ok"])
        self.assertEqual(no_tok["errorCode"], "no_token")

        bad_tok = self.run_helper("poll", {"token": "wrong", "authSource": "keyring"})
        self.assertFalse(bad_tok["ok"])
        self.assertEqual(bad_tok["errorCode"], "unauthorized")

        self.state.force_status = 429
        self.state.force_headers = {"Retry-After": "180"}
        rate_res = self.run_helper("poll", {"token": self.state.expected_token, "authSource": "keyring"})
        self.assertFalse(rate_res["ok"])
        self.assertEqual(rate_res["errorCode"], "rate_limited")
        self.assertEqual(rate_res["retryAfterSec"], 180)
        self.state.force_status = None
        self.state.force_headers = {}

        with tempfile.TemporaryDirectory(prefix="gh-mock-", dir=os.environ.get("TMPDIR")) as bindir:
            gh_path = Path(bindir) / "gh"
            gh_path.write_text(f'#!/usr/bin/env bash\necho "{self.state.expected_token}"\n')
            gh_path.chmod(0o755)
            env = dict(os.environ, PATH=f"{bindir}:{os.environ.get('PATH', '')}")
            res = self.run_helper("poll", {"token": "", "authSource": "auto"}, env=env)
            self.assertTrue(res["ok"], res)
            self.assertEqual(res["resolvedAuthSource"], "gh")


@unittest.skipUnless(shutil.which("qs") and shutil.which("dbus-run-session"), "Quickshell and D-Bus are required")
class GitHubNotificationsQmlTests(unittest.TestCase):
    def setUp(self):
        self.state = MockGitHubState()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(self.state))
        self.base_url = f"http://127.0.0.1:{self.server.server_port}"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def test_seed_realtime_actions_and_autodismiss(self):
        self.state.threads = [
            sample_thread("301", "Initial unread", "Issue", f"{self.base_url}/repos/octocat/repo/issues/1", self.base_url, updated_at="2026-12-06T08:00:00Z"),
        ]
        with tempfile.TemporaryDirectory(prefix="gh-qml-", dir=os.environ.get("TMPDIR")) as directory:
            root = Path(directory)
            common = root / "modules/common"
            functions = common / "functions"
            functions.mkdir(parents=True)
            services = root / "services"
            services.mkdir()
            scripts_dir = root / "scripts/notifications"
            scripts_dir.mkdir(parents=True)
            cache_dir = root / "cache/github"
            cache_dir.mkdir(parents=True)

            shutil.copy(REPOSITORY / "services/Notifications.qml", services)
            shutil.copy(REPOSITORY / "services/GitHubNotifications.qml", services)
            shutil.copy(REPOSITORY / "scripts/notifications/github_notifications.py", scripts_dir)
            shutil.copy(REPOSITORY / "modules/common/functions/FileUtils.qml", functions)

            notif_json = root / "notifications.json"
            state_json = root / "github_notifications.json"

            (common / "Directories.qml").write_text(f'''pragma Singleton
import Quickshell
Singleton {{
    readonly property string notificationsPath: {json.dumps(str(notif_json))}
    readonly property string githubNotificationsStatePath: {json.dumps(str(state_json))}
    readonly property string githubCachePath: {json.dumps(str(cache_dir))}
}}
''')
            (common / "Translation.qml").write_text('pragma Singleton\nimport Quickshell\nSingleton { function tr(text) { return text; } }')
            (common / "Config.qml").write_text('''pragma Singleton
import QtQuick
import Quickshell
Singleton {
    property bool ready: true
    property var options: ({
        notifications: {
            timeout: 7000,
            github: {
                enable: true,
                authSource: "keyring",
                pollIntervalSec: 60,
                participatingOnly: false,
                notifyExistingOnStartup: false,
                markReadOnOpen: true,
                autoDismissRead: true
            }
        },
        sounds: { notification: false }
    })
}
''')
            (root / "GlobalStates.qml").write_text('pragma Singleton\nimport Quickshell\nSingleton { property bool sidebarRightOpen: false }')
            (services / "KeyringStorage.qml").write_text(f'''pragma Singleton
import QtQuick
import Quickshell
Singleton {{
    signal dataChanged()
    property bool loaded: true
    property var keyringData: ({{ apiKeys: {{ github: {json.dumps(self.state.expected_token)} }} }})
    function fetchKeyringData() {{ loaded = true; }}
    function setNestedField() {{}}
}}
''')
            (services / "Audio.qml").write_text('pragma Singleton\nimport Quickshell\nSingleton { function playSystemSound() {} }')

            (root / "shell.qml").write_text(f'''import QtQuick
import Quickshell
import "services"
ShellRoot {{
    id: root
    function check(condition, message) {{
        if (!condition) console.error("ASSERTION_FAILED", message);
    }}
    Component.onCompleted: {{
        GitHubNotifications.apiBase = {json.dumps(self.base_url)};
        GitHubNotifications.load();
    }}
    Timer {{
        interval: 400
        running: true
        onTriggered: {{
            root.check(GitHubNotifications.status === "ok", "initial poll succeeded");
            root.check(GitHubNotifications.unreadCount === 1, "initial unread count is 1");
            root.check(Notifications.list.length === 0, "initial seed did not popup existing unread");
            console.log("PHASE_1_DONE");
        }}
    }}
    Timer {{
        interval: 1200
        running: true
        onTriggered: {{
            GitHubNotifications.refreshNow();
        }}
    }}
    Timer {{
        interval: 1700
        running: true
        onTriggered: {{
            root.check(GitHubNotifications.unreadCount === 2, "second poll sees new thread");
            const ghNotifs = Notifications.list.filter(n => n.sourcePlugin === "github");
            root.check(ghNotifs.length === 1, "new thread posted real-time notification");
            root.check(ghNotifs[0].summary === "New PR review", "notification summary matches");
            root.check(ghNotifs[0].actions.length === 3, "open, mark_read, done actions present");
            Notifications.attemptInvokeAction(ghNotifs[0].notificationId, "mark_read");
        }}
    }}
    Timer {{
        interval: 2200
        running: true
        onTriggered: {{
            root.check(Notifications.list.length === 0, "notification dismissed after action");
            root.check(GitHubNotifications.unreadCount === 1, "mark_read removed thread locally");
            console.log("GITHUB_QML_TEST_DONE");
            Qt.quit();
        }}
    }}
    Timer {{ interval: 4000; running: true; onTriggered: Qt.quit() }}
}}
''')

            def add_second_thread():
                with self.state.lock:
                    self.state.last_modified = "Sun, 06 Dec 2026 09:05:00 GMT"
                    self.state.threads = [
                        sample_thread("301", "Initial unread", "Issue", f"{self.base_url}/repos/octocat/repo/issues/1", self.base_url, updated_at="2026-12-06T08:00:00Z"),
                        sample_thread("302", "New PR review", "PullRequest", f"{self.base_url}/repos/octocat/repo/pulls/99", self.base_url, updated_at="2026-12-06T09:05:00Z", reason="review_requested"),
                    ]

            timer = threading.Timer(0.8, add_second_thread)
            timer.start()
            try:
                result = subprocess.run(
                    ["dbus-run-session", "--", "qs", "-p", str(root)],
                    capture_output=True,
                    text=True,
                    timeout=10,
                    env=dict(os.environ, QT_QPA_PLATFORM="offscreen"),
                )
            finally:
                timer.cancel()

            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("PHASE_1_DONE", output)
            self.assertIn("GITHUB_QML_TEST_DONE", output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError"):
                self.assertNotIn(error, output)
            self.assertTrue(any(m == "PATCH" and p == "/notifications/threads/302" for m, p, _h in self.state.requests))

    def test_notifications_settings_page_loads_and_navigates(self):
        with tempfile.TemporaryDirectory(prefix="gh-settings-qml-", dir=os.environ.get("TMPDIR")) as directory:
            root = Path(directory)
            for name in ("modules", "scripts", "assets", "translations", "GlobalStates.qml"):
                (root / name).symlink_to(REPOSITORY / name)
            services = root / "services"
            services.mkdir()
            for service in (REPOSITORY / "services").iterdir():
                if service.name not in ("Idle.qml", "KeyringStorage.qml"):
                    (services / service.name).symlink_to(service)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")
            (services / "KeyringStorage.qml").write_text('''pragma Singleton
import QtQuick
import Quickshell
Singleton {
    signal dataChanged()
    property bool loaded: true
    property var keyringData: ({ apiKeys: {} })
    function fetchKeyringData() { loaded = true; }
    function setNestedField() {}
}
''')
            config = root / "config"
            (config / "qssettings").mkdir(parents=True)
            (config / "niri/qssettings").mkdir(parents=True)
            (config / "qssettings/config.json").write_text(json.dumps({
                "notifications": {
                    "github": {
                        "enable": True,
                        "authSource": "keyring",
                        "pollIntervalSec": 60
                    }
                }
            }))

            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Window
import Quickshell
ShellRoot {
    Window {
        visible: true
        width: 900
        height: 700
        Loader {
            id: pageLoader
            anchors.fill: parent
            source: "modules/ii/settings/pages/notifications/NotificationsOsdConfig.qml"
            onLoaded: {
                if (!item) {
                    console.error("ASSERTION_FAILED", "settings page failed to load");
                    return;
                }
                checkTimer.start();
            }
        }
    }
    Timer {
        id: checkTimer
        interval: 150
        running: false
        onTriggered: {
            pageLoader.item.goTo("GitHub");
            verifyTimer.start();
        }
    }
    Timer {
        id: verifyTimer
        interval: 350
        running: false
        onTriggered: {
            if (pageLoader.item.contentY <= 0) {
                console.error("ASSERTION_FAILED", "goTo GitHub did not scroll to section");
            }
            console.log("SETTINGS_PAGE_LOADED");
            Qt.quit();
        }
    }
    Timer { interval: 4000; running: true; onTriggered: Qt.quit() }
}
''')
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", XDG_CONFIG_HOME=str(config), XDG_STATE_HOME=str(root / "state"), XDG_CACHE_HOME=str(root / "cache"))
            result = subprocess.run(
                ["dbus-run-session", "--", "qs", "-p", str(root)],
                capture_output=True,
                text=True,
                timeout=10,
                env=env,
            )
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("SETTINGS_PAGE_LOADED", output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Component is not ready"):
                self.assertNotIn(error, output)


if __name__ == "__main__":
    unittest.main()
