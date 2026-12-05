import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from ui_test_utils import REPOSITORY


try:
    spec = importlib.util.spec_from_file_location("flatpak_permissions", REPOSITORY / "scripts/flatpak/permissions.py")
    PERMISSIONS = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(PERMISSIONS)
    AVAILABLE = bool(shutil.which("flatpak"))
except (ImportError, ValueError):
    AVAILABLE = False


class Store:
    def __init__(self):
        self.entries = {(table, item): {"org.test.Other": ["yes"]}
                        for _, table, item in PERMISSIONS.PORTALS.values()}
        self.failure = None
        self.available = True
        self.lookups = 0

    def supported(self):
        if not self.available:
            raise PERMISSIONS.GLib.Error("Permission store unavailable")
        return True

    def lookup(self, table, item):
        self.lookups += 1
        return dict(self.entries[table, item])

    def set(self, table, item, app, access):
        if self.failure == item:
            raise RuntimeError("Permission store failed")
        self.entries[table, item][app] = access

    def unset(self, table, item, app):
        if self.failure == item:
            raise RuntimeError("Permission store failed")
        self.entries[table, item].pop(app, None)


class Ref:
    def __init__(self, metadata, name="org.test.App"):
        self.metadata = metadata
        self.name = name

    def get_name(self):
        return self.name

    def get_kind(self):
        return PERMISSIONS.Flatpak.RefKind.APP

    def load_metadata(self, _):
        return PERMISSIONS.GLib.Bytes.new(self.metadata.encode())

    def get_appdata_name(self):
        return "Test app"

    def get_appdata_version(self):
        return "1.0"


class Installation:
    def __init__(self, path, refs, user=True, name="test"):
        self.path, self.refs, self.user, self.name = path, refs, user, name

    def get_path(self):
        return PERMISSIONS.Gio.File.new_for_path(str(self.path))

    def list_installed_refs(self, _):
        return self.refs

    def get_is_user(self):
        return self.user

    def get_id(self):
        return self.name


@unittest.skipUnless(AVAILABLE, "Flatpak and its Python GI bindings are required")
class FlatpakPermissionsTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="flatpak-tests-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.store = Store()
        self.ref = Ref("[Application]\nname=org.test.App\nruntime=org.test.Runtime/x86_64/1\n[Context]\nshared=network;\nfilesystems=home:ro;~/games:ro;\npersistent=.config/test;\n[Environment]\nINHERITED=original\n[Session Bus Policy]\norg.test.Service=talk\n[USB Devices]\nenumerable-devices=vnd:1234;\n")
        self.installation = Installation(self.root, [self.ref])
        self.editor = PERMISSIONS.Editor([self.installation], self.store)

    def request(self, command="edit", **extra):
        return self.editor.handle(dict(command=command, app=self.editor.selected,
                                       revision=PERMISSIONS.revision(PERMISSIONS.read_bytes(self.editor.path())), **extra))

    def row(self, field, state=None):
        return next(row for group in (state or self.editor.snapshot())["groups"] for row in group["rows"] if row["id"] == field)

    def show(self):
        result = subprocess.run(["flatpak", "override", "--user", "--show"] +
                                ([] if self.editor.selected == "global" else [self.editor.selected]),
                                env=dict(os.environ, FLATPAK_USER_DIR=str(self.root)), capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        return PERMISSIONS.keyfile(result.stdout)

    def test_every_switch_allow_deny_and_inherit_with_real_flatpak(self):
        for scope in ("global", "org.test.App"):
            self.editor.handle({"command": "select", "app": scope})
            for key, (_, _, _, options) in PERMISSIONS.TOGGLES.items():
                for option, _, minimum in options:
                    with self.subTest(scope=scope, permission=key + "/" + option):
                        if not self.editor.supported(minimum):
                            continue
                        field = key + "/" + option
                        for value in (True, False):
                            state = self.request(field=field, value=value)
                            self.assertEqual(self.row(field, state)["value"], value)
                            self.assertTrue(self.row(field, state)["overridden"])
                            actual = PERMISSIONS.values(self.show(), "Context", key)
                            self.assertIn(("" if value else "!") + option, actual)
                        self.request(field=field, value=False, action="revert")
                        self.assertFalse(self.row(field)["overridden"])
                        self.assertFalse(any(PERMISSIONS.identity(v) == option for v in PERMISSIONS.values(self.show(), "Context", key)))

    def test_filesystem_all_modes_block_edit_remove_and_revert(self):
        self.editor.selected = "org.test.App"
        for mode in ("ro", "rw", "create"):
            with self.subTest(mode=mode):
                self.request(field="files", value="~/games:" + mode, key="~/games")
                self.assertEqual(next(e for e in self.row("files")["entries"] if e["key"] == "~/games")["value"], "~/games" + (":" + mode if mode != "rw" else ""))
        self.request(field="files", value="", key="~/games", action="remove")
        self.assertIn("!~/games", PERMISSIONS.values(self.show(), "Context", "filesystems"))
        self.request(field="files", value="", key="~/games", action="revert")
        self.assertEqual(next(e for e in self.row("files")["entries"] if e["key"] == "~/games")["source"], "Default")
        for value in ("/opt/test:ro", "xdg-download:rw", "~/folder with spaces:ro", "!xdg-documents", "!host:reset"):
            with self.subTest(path=value):
                self.request(field="files", value=value)
                self.assertIn(value.removesuffix(":rw"), PERMISSIONS.values(self.show(), "Context", "filesystems"))

    def test_environment_empty_equals_semicolons_unicode_unset_and_revert(self):
        self.editor.selected = "org.test.App"
        for value in ("a=b", "hello world", "one;two", "", "café 日本語"):
            with self.subTest(value=value):
                self.request(field="environment", value="TEST=" + value, key="TEST")
                self.assertEqual(self.show().get_string("Environment", "TEST"), value)
        self.request(field="environment", value="", key="INHERITED", action="remove")
        self.assertIn("INHERITED", PERMISSIONS.values(self.show(), "Context", "unset-environment"))
        self.assertIsNone(next(e for e in self.row("environment")["entries"] if e["key"] == "INHERITED")["value"])
        self.request(field="environment", value="INHERITED=changed", key="INHERITED")
        self.assertNotIn("INHERITED", PERMISSIONS.values(self.show(), "Context", "unset-environment"))
        self.request(field="environment", value="", key="INHERITED", action="revert")
        self.assertEqual(next(e for e in self.row("environment")["entries"] if e["key"] == "INHERITED")["value"], "original")

    def test_all_bus_policies_wildcards_block_and_inherit(self):
        self.editor.selected = "org.test.App"
        for field, group in (("session", "Session Bus Policy"), ("system", "System Bus Policy")):
            for name in ("org.test.Service", "org.test.*"):
                for policy in ("talk", "own", "none"):
                    with self.subTest(bus=field, name=name, policy=policy):
                        self.request(field=field, value=name, key=name, policy=policy)
                        self.assertEqual(self.show().get_string(group, name), policy)
                self.request(field=field, value="", key=name, action="remove")
                self.assertEqual(self.show().get_string(group, name), "none")
                self.request(field=field, value="", key=name, action="revert")
                self.assertFalse(self.show().has_group(group))

    def test_persistent_add_edit_remove_and_inherited_rejection(self):
        self.editor.selected = "org.test.App"
        for value in (".mozilla", ".config/app", "folder with spaces"):
            with self.subTest(path=value):
                self.request(field="persistent", value=value)
                self.assertIn(value, PERMISSIONS.values(self.show(), "Context", "persistent"))
                self.request(field="persistent", value="", key=value, action="remove")
                self.assertNotIn(value, PERMISSIONS.values(self.show(), "Context", "persistent"))
        with self.assertRaisesRegex(ValueError, "Inherited"):
            self.request(field="persistent", value="", key=".config/test", action="remove")

    def test_all_usb_query_forms_allowed_blocked_and_remove(self):
        for field, key in (("usb", "enumerable-devices"), ("usb-hidden", "hidden-devices")):
            for query in ("all", "vnd:0123", "vnd:0123+dev:4567", "cls:03:*", "cls:03:01", "vnd:0123+cls:03:01"):
                with self.subTest(field=field, query=query):
                    self.request(field=field, value=query)
                    self.assertIn(query, PERMISSIONS.values(self.show(), "USB Devices", key))
                    self.request(field=field, value="", key=query, action="remove")
                    self.assertNotIn(query, PERMISSIONS.values(self.show(), "USB Devices", key))
        self.editor.selected = "org.test.App"
        with self.assertRaisesRegex(ValueError, "Inherited"):
            self.request(field="usb", value="", key="vnd:1234", action="remove")

    def test_every_portal_allow_deny_ask_and_other_apps_untouched(self):
        self.editor.selected = "org.test.App"
        for name, (_, table, item) in PERMISSIONS.PORTALS.items():
            for value in ("allow", "deny", "unset"):
                with self.subTest(portal=name, state=value):
                    self.request(field="portal/" + name, value=value)
                    self.assertEqual(self.row("portal/" + name)["value"], value)
                    actual = self.store.lookup(table, item)
                    self.assertEqual(actual["org.test.Other"], ["yes"])
                    if value == "unset":
                        self.assertNotIn("org.test.App", actual)
                    else:
                        expected = (["EXACT", "0"] if value == "allow" else ["NONE", "0"]) if name == "location" else ["yes" if value == "allow" else "no"]
                        self.assertEqual(actual["org.test.App"], expected)
        self.editor.selected = "global"
        self.assertTrue(all(not row["supported"] for group in self.editor.snapshot()["groups"] if group["title"] == "Portals" for row in group["rows"]))
        with self.assertRaises(ValueError):
            self.request(field="portal/camera", value="allow")

    def test_unavailable_store_marks_portals_unsupported_without_lookups(self):
        self.editor.selected = "org.test.App"
        self.store.available = False
        state = self.editor.snapshot()
        rows = [row for group in state["groups"] if group["title"] == "Portals" for row in group["rows"]]
        self.assertTrue(rows)
        self.assertTrue(all(not row["supported"] for row in rows))
        self.assertTrue(all("unavailable" in row["reason"] for row in rows))
        self.assertEqual(self.store.lookups, 0)
        self.assertFalse(state["changed"])

    def test_reset_and_undo_exact_bytes_and_portals(self):
        for scope in ("global", "org.test.App"):
            with self.subTest(scope=scope):
                self.editor.selected = scope
                self.request(field="shared/network", value=True)
                if scope != "global":
                    for name in PERMISSIONS.PORTALS:
                        self.request(field="portal/" + name, value="allow")
                before = self.editor.path().read_bytes()
                portals = {k: dict(v) for k, v in self.store.entries.items()}
                self.request("reset")
                self.assertFalse(self.editor.path().exists())
                self.assertTrue(self.editor.snapshot()["canUndo"])
                if scope != "global":
                    self.assertTrue(all(scope not in entries for entries in self.store.entries.values()))
                self.request("undo")
                self.assertEqual(self.editor.path().read_bytes(), before)
                self.assertEqual(self.store.entries, portals)
                self.assertFalse(self.editor.snapshot()["canUndo"])

    def test_reset_failure_rolls_back_and_undo_refuses_external_changes(self):
        self.editor.selected = "org.test.App"
        self.request(field="shared/network", value=True)
        for name in PERMISSIONS.PORTALS:
            self.request(field="portal/" + name, value="allow")
        before = self.editor.path().read_bytes()
        portals = {k: dict(v) for k, v in self.store.entries.items()}
        self.store.failure = "camera"
        with self.assertRaisesRegex(RuntimeError, "failed"):
            self.request("reset")
        self.assertEqual(self.editor.path().read_bytes(), before)
        self.assertEqual(self.store.entries, portals)
        self.store.failure = None
        self.request("reset")
        self.editor.path().write_text("[Environment]\nEXTERNAL=1\n")
        with self.assertRaisesRegex(ValueError, "overwrite"):
            self.request("undo")
        self.assertIn("EXTERNAL=1", self.editor.path().read_text())

    def test_layers_system_custom_user_global_and_app_precedence(self):
        system = self.root / "custom"
        (system / "overrides").mkdir(parents=True)
        (system / "overrides/global").write_text("[Context]\nshared=!network;ipc;\n")
        (system / "overrides/org.test.App").write_text("[Context]\nshared=network;\n")
        self.editor.installations.append(Installation(system, [self.ref], False, "custom"))
        self.installation.refs = []
        self.editor.discover()
        self.assertEqual(self.editor.snapshot()["apps"][1]["installation"], "custom")
        self.request(field="shared/network", value=False)
        self.editor.selected = "org.test.App"
        self.assertFalse(self.row("shared/network")["value"])
        self.assertEqual(self.row("shared/network")["source"], "Global override")
        self.assertEqual(self.row("shared/ipc")["source"], "System override")
        self.request(field="shared/network", value=True)
        self.assertTrue(self.row("shared/network")["value"])
        self.request(field="shared/network", value=False, action="revert")
        self.assertFalse(self.row("shared/network")["value"])
        self.assertEqual((system / "overrides/org.test.App").read_text(), "[Context]\nshared=network;\n")

    def test_unknown_keys_comments_and_conditionals_survive_every_group_edit(self):
        original = "# keep this comment\n[Context]\nshared=if:network:has-network;future-share;\nfuture-key=opaque;\n[Future Group]\nfuture-value=keep\n"
        self.editor.path().parent.mkdir()
        self.editor.path().write_text(original)
        edits = [("shared/network", True), ("sockets/wayland", True), ("devices/dri", True),
                 ("features/devel", True), ("files", "~/test:ro"), ("environment", "TEST=1"),
                 ("session", "org.test.Test"), ("system", "org.test.Test"), ("persistent", ".test"),
                 ("usb", "vnd:0123"), ("usb-hidden", "vnd:4567")]
        for field, value in edits:
            with self.subTest(field=field):
                self.request(field=field, value=value)
                text = self.editor.path().read_text()
                for preserved in ("# keep this comment", "if:network:has-network", "future-share", "future-key=opaque;", "future-value=keep"):
                    self.assertIn(preserved, text)

    def test_invalid_inputs_never_modify_saved_data(self):
        self.request(field="shared/network", value=True)
        before = self.editor.path().read_bytes()
        cases = [("shared/missing", True), ("shared/network", "true"), ("missing", "value"),
                 ("files", "~/test;~/other"), ("files", "relative/path"), ("files", "~/test:invalid"),
                 ("files", "~/test\n[Environment]"), ("environment", "BAD NAME=1"), ("environment", "NOT_A_VARIABLE"),
                 ("environment", "A=one\0two"), ("session", "not_a_bus_name"), ("system", "org..test"),
                 ("persistent", "../escape"), ("persistent", "/absolute"), ("persistent", "~/not-relative"),
                 ("usb", "dev:0123"), ("usb", "vnd:xyz"), ("usb-hidden", "cls:bad")]
        for field, value in cases:
            with self.subTest(field=field, value=value):
                with self.assertRaises(ValueError):
                    self.request(field=field, value=value)
                self.assertEqual(self.editor.path().read_bytes(), before)
        with self.assertRaises(ValueError):
            self.request(field="session", value="org.test.App", policy="execute")
        with self.assertRaises(ValueError):
            self.request(field="shared/network", value=True, action="invalid")

    def test_stale_revision_symlink_and_malformed_override_are_not_overwritten(self):
        self.request(field="shared/network", value=True)
        with self.assertRaisesRegex(ValueError, "externally"):
            self.editor.handle({"command": "edit", "app": "global", "field": "shared/network", "value": False, "revision": "stale"})
        target = self.root / "target"
        target.write_text("[Context]\nshared=network;\n")
        self.editor.path().unlink()
        self.editor.path().symlink_to(target)
        with self.assertRaisesRegex(ValueError, "symlink"):
            self.request(field="shared/network", value=False)
        self.assertEqual(target.read_text(), "[Context]\nshared=network;\n")
        self.editor.path().unlink()
        self.editor.path().write_text("not a valid override")
        with self.assertRaises(PERMISSIONS.GLib.Error):
            self.request(field="shared/network", value=False)
        self.assertEqual(self.editor.path().read_text(), "not a valid override")

    def test_version_gates_and_atomic_private_files(self):
        self.editor.version = (1, 14, 0)
        for field in ("devices/input", "devices/usb", "sockets/inherit-wayland-socket", "usb", "usb-hidden"):
            with self.subTest(field=field):
                self.assertFalse(self.row(field)["supported"])
                with self.assertRaisesRegex(ValueError, "Not supported"):
                    self.request(field=field, value=True if "/" in field else "all")
        self.request(field="environment", value="PRIVATE=secret")
        self.assertEqual(self.editor.path().stat().st_mode & 0o777, 0o600)
        self.assertEqual(list(self.editor.path().parent.glob(".permissions-*")), [])

    def test_search_discovery_priority_and_refresh_no_writes(self):
        self.installation.refs += [Ref(self.ref.metadata, "org.test.BaseApp")]
        self.editor.discover()
        self.assertEqual(len(self.editor.snapshot()["apps"]), 2)
        self.assertFalse((self.root / "overrides").exists())
        self.editor.selected = "org.test.App"
        self.installation.refs = []
        self.request("refresh")
        self.assertEqual(self.editor.selected, "global")
        with self.assertRaises(ValueError):
            self.editor.handle({"command": "select", "app": "../../escape"})

    def test_catalog_covers_attached_flatseal_switches_and_lists(self):
        upstream = REPOSITORY / "Flatseal/src/models"
        if not upstream.exists():
            self.skipTest("Attached Flatseal source is not present")
        for key, filename in (("shared", "shared"), ("sockets", "sockets"), ("devices", "devices"),
                              ("features", "features"), ("filesystems", "filesystems")):
            options = re.findall(r"option: '([^']+)'", (upstream / (filename + ".js")).read_text())
            self.assertEqual(set(options), {o[0] for o in PERMISSIONS.TOGGLES[key][3]})
        self.assertEqual(set(PERMISSIONS.LISTS), {"files", "persistent", "environment", "session", "system", "usb", "usb-hidden"})
        self.assertEqual(set(PERMISSIONS.PORTALS), {"background", "notification", "microphone", "speakers", "camera", "location"})


@unittest.skipUnless(AVAILABLE and shutil.which("dbus-run-session"), "Flatpak, GI and a private D-Bus session are required")
class FlatpakIntegrationTests(unittest.TestCase):
    def run_private(self, mode, marker):
        result = subprocess.run(["dbus-run-session", "--", sys.executable, __file__, mode],
                                capture_output=True, text=True, timeout=65)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertIn(marker, output)
        for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "is not a type", "Error loading configuration"):
            self.assertNotIn(error, output)

    def test_every_portal_on_real_private_dbus_and_reset_undo(self):
        self.run_private("dbus-check", "FLATPAK_DBUS_TEST_DONE")

    def test_every_page_control_through_real_helper_flatpak_and_dbus(self):
        if os.environ.get("QS_RUN_VISIBLE_TESTS") != "1":
            self.skipTest("Visible UI test is opt-in; set QS_RUN_VISIBLE_TESTS=1")
        if not (shutil.which("qs") and os.environ.get("WAYLAND_DISPLAY")
                and (Path(os.environ.get("XDG_RUNTIME_DIR", "")) / os.environ["WAYLAND_DISPLAY"]).is_socket()):
            self.skipTest("Quickshell and a running Wayland compositor are required")
        self.run_private("page-check", "FLATPAK_PAGE_TEST_DONE")


class FlatpakPageOptInTests(unittest.TestCase):
    def test_visible_page_does_not_launch_without_explicit_opt_in(self):
        case = FlatpakIntegrationTests("test_every_page_control_through_real_helper_flatpak_and_dbus")
        with patch.dict(os.environ, {}, clear=True), patch.object(case, "run_private") as run:
            for value in (None, "", "0", "true"):
                with self.subTest(value=value):
                    if value is not None:
                        os.environ["QS_RUN_VISIBLE_TESTS"] = value
                    with self.assertRaisesRegex(unittest.SkipTest, "QS_RUN_VISIBLE_TESTS=1"):
                        case.test_every_page_control_through_real_helper_flatpak_and_dbus()
            run.assert_not_called()

    def test_visible_page_runs_when_explicitly_enabled(self):
        case = FlatpakIntegrationTests("test_every_page_control_through_real_helper_flatpak_and_dbus")
        with patch.dict(os.environ, {"QS_RUN_VISIBLE_TESTS": "1", "WAYLAND_DISPLAY": "fixture"}), \
                patch.object(shutil, "which", return_value="qs"), \
                patch.object(Path, "is_socket", return_value=True), \
                patch.object(case, "run_private") as run:
            case.test_every_page_control_through_real_helper_flatpak_and_dbus()
            run.assert_called_once_with("page-check", "FLATPAK_PAGE_TEST_DONE")


def private_check(mode):
    from flatpak_fixture import APP, install

    with subprocess.Popen([sys.executable, str(REPOSITORY / "tests/flatpak_fixture.py")],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as server:
        assert server.stdout.readline().strip() == "READY"
        try:
            with tempfile.TemporaryDirectory(prefix="flatpak-integration-") as directory:
                root = Path(directory)
                env = install(root)
                if mode == "dbus-check":
                    store = PERMISSIONS.PermissionStore()
                    installation = Installation(root / "user", [Ref("[Application]\nruntime=org.test.Runtime/x86_64/1\n", APP)])
                    editor = PERMISSIONS.Editor([installation], store)
                    editor.selected = APP
                    for name, (_, table, item) in PERMISSIONS.PORTALS.items():
                        for value in ("allow", "deny", "unset"):
                            editor.handle({"command": "edit", "app": APP, "field": "portal/" + name, "value": value})
                            row = next(row for row in editor.portal_rows() if row["id"] == "portal/" + name)
                            assert row["supported"] and row["value"] == value, (name, value, row)
                            assert store.lookup(table, item)["org.test.Other"] == ["yes"]
                        editor.handle({"command": "edit", "app": APP, "field": "portal/" + name, "value": "allow"})
                    saved = {name: store.lookup(table, item)[APP] for name, (_, table, item) in PERMISSIONS.PORTALS.items()}
                    editor.handle({"command": "reset", "app": APP, "revision": "missing"})
                    assert all(APP not in store.lookup(table, item) for _, table, item in PERMISSIONS.PORTALS.values())
                    editor.handle({"command": "undo", "app": APP})
                    assert all(store.lookup(table, item)[APP] == saved[name] for name, (_, table, item) in PERMISSIONS.PORTALS.items())
                    for name, (_, table, item) in PERMISSIONS.PORTALS.items():
                        store.unset(table, item, "org.test.Other")
                        store.unset(table, item, APP)
                        assert APP not in store.lookup(table, item), "Deleting last app preserves portal table"
                    print("FLATPAK_DBUS_TEST_DONE")
                else:
                    for name in ("modules", "services", "scripts", "assets", "GlobalStates.qml"):
                        (root / name).symlink_to(REPOSITORY / name, target_is_directory=(REPOSITORY / name).is_dir())
                    (root / "config/niri/qssettings").mkdir(parents=True)
                    (root / "config/niri/config.kdl").write_text('binds { Mod+T { spawn "kitty"; }; }\n')
                    shutil.copy(REPOSITORY / "tests/flatpak_page.qml", root / "shell.qml")
                    result = subprocess.run(["qs", "-p", str(root)], env=dict(env, QT_QPA_PLATFORM="wayland", QT_NO_XDG_DESKTOP_PORTAL="1"),
                                            capture_output=True, text=True, timeout=150)
                    print(result.stdout + result.stderr)
                    assert result.returncode == 0
        finally:
            server.stdin.close()
            server.wait(timeout=5)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] in ("dbus-check", "page-check"):
        private_check(sys.argv[1])
    else:
        unittest.main()
