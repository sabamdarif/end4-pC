#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Flatseal-derived permission catalog and portal behavior: assets/licenses/flatseal.txt.
"""Flatpak permission editor, with a line-delimited JSON protocol on stdin/stdout."""

import hashlib
import gzip
import io
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
import xml.etree.ElementTree as ET

import gi

gi.require_version("Flatpak", "1.0")
from gi.repository import Flatpak, Gio, GLib, GLibUnix


TOGGLES = {
    "shared": ("Share", "share", "unshare", [
        ("network", "Network", "0.4.0"), ("ipc", "Inter-process communications", "0.4.0")]),
    "sockets": ("Sockets", "socket", "nosocket", [
        ("x11", "X11 windowing system", "0.4.0"),
        ("wayland", "Wayland windowing system", "0.4.0"),
        ("fallback-x11", "Fallback to X11 windowing system", "0.11.1"),
        ("pulseaudio", "PulseAudio sound server", "0.4.0"),
        ("session-bus", "D-Bus session bus", "0.4.0"),
        ("system-bus", "D-Bus system bus", "0.4.0"),
        ("ssh-auth", "Secure Shell agent", "0.99.1"),
        ("pcsc", "Smart cards", "1.3.2"), ("cups", "Printing system", "1.5.2"),
        ("gpg-agent", "GPG-Agent directories", "1.14.0"),
        ("inherit-wayland-socket", "Inherit Wayland socket", "1.15.7")]),
    "devices": ("Devices", "device", "nodevice", [
        ("dri", "GPU acceleration", "0.4.0"), ("input", "Input devices", "1.15.6"),
        ("kvm", "Virtualization", "0.6.12"), ("shm", "Shared memory", "1.6.1"),
        ("usb", "USB devices", "1.15.11"), ("all", "All devices", "0.6.6")]),
    "features": ("Allow", "allow", "disallow", [
        ("devel", "Development syscalls", "0.6.10"),
        ("multiarch", "Programs from other architectures", "0.6.12"),
        ("bluetooth", "Bluetooth", "0.11.8"),
        ("canbus", "Controller Area Network bus", "1.0.3"),
        ("per-app-dev-shm", "Application shared memory", "1.11.1")]),
    "filesystems": ("Filesystem", "filesystem", "nofilesystem", [
        ("host", "All system files", "0.4.0"),
        ("host-os", "System libraries, executables and static data", "1.7.1"),
        ("host-etc", "System configurations", "1.7.1"),
        ("home", "All user files", "0.4.0")]),
}
LISTS = {
    "files": ("Filesystem", "Other files", "Context", "filesystems", "~/games:ro", "0.6.14"),
    "persistent": ("Persistent", "Files", "Context", "persistent", ".mozilla", "0.4.0"),
    "environment": ("Environment", "Variables", "Environment", None, "MOZ_ENABLE_WAYLAND=1", "0.4.0"),
    "session": ("Session bus", "Services", "Session Bus Policy", None, "org.freedesktop.Notifications", "0.4.0"),
    "system": ("System bus", "Services", "System Bus Policy", None, "org.freedesktop.Accounts", "0.4.0"),
    "usb": ("USB", "Allowed devices", "USB Devices", "enumerable-devices", "vnd:0123+dev:4567", "1.15.11"),
    "usb-hidden": ("USB", "Blocked devices", "USB Devices", "hidden-devices", "vnd:0123+dev:4567", "1.15.11"),
}
PORTALS = {
    "background": ("Background", "background", "background"),
    "notification": ("Notifications", "notifications", "notification"),
    "microphone": ("Microphone", "devices", "microphone"),
    "speakers": ("Speakers", "devices", "speakers"),
    "camera": ("Camera", "devices", "camera"),
    "location": ("Location", "location", "location"),
}


def keyfile(data=None):
    file = GLib.KeyFile()
    if data:
        text = data.decode("utf-8") if isinstance(data, bytes) else data
        file.load_from_data(text, len(text.encode()), GLib.KeyFileFlags.KEEP_COMMENTS)
    return file


def values(file, group, key):
    if not file.has_group(group) or key not in file.get_keys(group)[0]:
        return []
    return list(file.get_string_list(group, key))


def identity(value):
    return re.sub(r":(ro|rw|create|reset)$", "", value.lstrip("!"))


def read_bytes(path):
    try:
        return path.read_bytes()
    except FileNotFoundError:
        return None


def revision(data):
    return hashlib.sha256(data).hexdigest() if data is not None else "missing"


def publish(path, data, expected):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink():
        raise ValueError("Refusing to replace a symlink override")
    if revision(read_bytes(path)) != expected:
        raise ValueError("Permissions changed externally. Refresh before trying again")
    if data is None:
        path.unlink(missing_ok=True)
        return
    fd, temporary = tempfile.mkstemp(prefix=".permissions-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        if revision(read_bytes(path)) != expected:
            raise ValueError("Permissions changed externally. Refresh before trying again")
        os.replace(temporary, path)
    finally:
        Path(temporary).unlink(missing_ok=True)


def remove_entry(file, group, key, item=None):
    if not file.has_group(group) or key not in file.get_keys(group)[0]:
        return
    if item is None:
        file.remove_key(group, key)
    else:
        remaining = [value for value in values(file, group, key) if identity(value) != item]
        if remaining:
            file.set_string_list(group, key, remaining)
        else:
            file.remove_key(group, key)
    if not file.get_keys(group)[0]:
        file.remove_group(group)


class PermissionStore:
    BUS_NAME = "org.freedesktop.impl.portal.PermissionStore"

    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self._version = None
        self._failure = None
        self._failed_at = 0

    def call(self, method, signature, args, reply):
        return self.bus.call_sync(
            self.BUS_NAME, "/org/freedesktop/impl/portal/PermissionStore",
            self.BUS_NAME, method,
            GLib.Variant(signature, args), GLib.VariantType.new(reply),
            Gio.DBusCallFlags.NO_AUTO_START, 1000, None).unpack()

    def lookup(self, table, item):
        return self.call("Lookup", "(ss)", (table, item), "(a{sas}v)")[0]

    def supported(self):
        if self._version is not None:
            return self._version >= 2
        if self._failure is not None and GLib.get_monotonic_time() - self._failed_at < 30000000:
            raise self._failure
        try:
            # This call is what starts xdg-permission-store, so it needs a bound
            # rather than the default activation timeout.
            self._version = self.bus.call_sync(
                self.BUS_NAME, "/org/freedesktop/impl/portal/PermissionStore",
                "org.freedesktop.DBus.Properties", "Get",
                GLib.Variant("(ss)", (self.BUS_NAME, "version")),
                GLib.VariantType.new("(v)"), Gio.DBusCallFlags.NONE, 3000, None).unpack()[0]
        except GLib.Error as error:
            self._failure = error
            self._failed_at = GLib.get_monotonic_time()
            raise
        return self._version >= 2

    def set(self, table, item, app, access):
        self.call("SetPermission", "(sbssas)", (table, False, item, app, access), "()")

    def unset(self, table, item, app):
        permissions = self.lookup(table, item)
        if app not in permissions:
            return
        # Keep the table entry alive when deleting its last application permission.
        if len(permissions) == 1:
            self.set(table, item, "", [])
        self.call("DeletePermission", "(sss)", (table, item, app), "()")


def app_details(ref):
    details = {"author": "", "updated": ""}
    try:
        with gzip.GzipFile(fileobj=io.BytesIO(ref.load_appdata(None).get_data())) as stream:
            data = stream.read(2097153)
        if len(data) > 2097152:
            return details
        root = ET.fromstring(data)
        component = root if root.tag == "component" else root.find("component")
        if component is None:
            return details
        details["author"] = component.findtext("developer/name") or component.findtext("developer_name") or ""
        release = component.find("releases/release")
        if release is not None:
            details["updated"] = release.get("date", "")
            if not details["updated"] and release.get("timestamp"):
                details["updated"] = datetime.fromtimestamp(int(release.get("timestamp")), timezone.utc).date().isoformat()
    except (GLib.Error, AttributeError, OSError, ET.ParseError, ValueError, OverflowError):
        pass
    return details


class Editor:
    def __init__(self, installations=None, store=None):
        self.installations = installations if installations is not None else [
            Flatpak.Installation.new_user(None), *Flatpak.get_system_installations(None)]
        self.user_path = Path(self.installations[0].get_path().get_path())
        self.store_error = ""
        try:
            self.store = store if store is not None else PermissionStore()
        except GLib.Error as error:
            self.store = None
            self.store_error = str(error)
        result = subprocess.run(["flatpak", "--version"], capture_output=True, text=True, check=True)
        self.version = tuple(map(int, re.search(r"(\d+)\.(\d+)\.(\d+)", result.stdout).groups()))
        self.selected = "global"
        self.apps = {}
        self.undo = None
        self.details = {}
        self.discover()

    def supported(self, version):
        return self.version >= tuple(map(int, version.split(".")))

    def discover(self):
        apps = {}
        for installation in self.installations:
            for ref in installation.list_installed_refs(None):
                app = ref.get_name()
                if ref.get_kind() != Flatpak.RefKind.APP or app.endswith(".BaseApp") or app in apps:
                    continue
                apps[app] = (installation, ref)
        self.apps = apps
        self.details = {app: app_details(ref) for app, (_, ref) in apps.items()}
        if self.selected != "global" and self.selected not in apps:
            self.selected = "global"
            self.undo = None

    def path(self):
        return self.user_path / "overrides" / self.selected

    def software_available(self):
        if self.store is None:
            return False
        bus = self.store.bus if hasattr(self.store, "bus") else None
        if bus is None:
            return False
        for method in ("ListNames", "ListActivatableNames"):
            names = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                  method, None, GLib.VariantType.new("(as)"), Gio.DBusCallFlags.NO_AUTO_START, 1000, None).unpack()[0]
            if "org.gnome.Software" in names:
                return True
        return False

    def show_details(self):
        if self.selected == "global" or not self.software_available():
            raise ValueError("No software manager found")
        self.store.bus.call_sync("org.gnome.Software", "/org/gnome/Software", "org.gtk.Actions", "Activate",
                                 GLib.Variant("(sava{sv})", ("details", [GLib.Variant("(ss)", (self.selected, ""))], {})),
                                 GLib.VariantType.new("()"), Gio.DBusCallFlags.NONE, 3000, None)

    def layers(self):
        layers = []
        if self.selected != "global":
            installation, ref = self.apps[self.selected]
            layers.append(("Default", keyfile(ref.load_metadata(None).get_data())))
            if not installation.get_is_user():
                base = Path(installation.get_path().get_path()) / "overrides"
                layers.extend(("System override", keyfile(read_bytes(base / name)))
                              for name in ("global", self.selected))
            layers.append(("Global override", keyfile(read_bytes(self.user_path / "overrides/global"))))
        layers.append(("User override", keyfile(read_bytes(self.path()))))
        return layers

    def merged(self, group, key, layers):
        result = {}
        for source, file in layers:
            if key is None:
                if file.has_group(group):
                    for name in file.get_keys(group)[0]:
                        result[name] = {"key": name, "value": file.get_string(group, name), "source": source}
            else:
                for value in values(file, group, key):
                    if group == "Context" and key == "filesystems" and value == "!host:reset":
                        result.clear()
                    result[identity(value)] = {"key": identity(value), "value": value, "source": source}
            if group == "Environment":
                for name in values(file, "Context", "unset-environment"):
                    result[name] = {"key": name, "value": None, "source": source}
        return result

    def portal_rows(self):
        if self.selected == "global":
            return [{"id": "portal/" + name, "label": label, "type": "portal", "supported": False,
                     "value": "unset", "reason": "Portal permissions are per application"}
                    for name, (label, _, _) in PORTALS.items()]
        rows = []
        supported = False
        reason = self.store_error
        try:
            if self.store is None:
                reason = reason or "Portal data has not been set up yet"
            elif self.store.supported():
                supported = True
                reason = ""
            else:
                reason = "Requires permission store version 2 or newer"
        except GLib.Error as error:
            reason = str(error)
        for name, (label, table, item) in PORTALS.items():
            row = {"id": "portal/" + name, "label": label, "type": "portal", "supported": False,
                   "value": "unset", "reason": reason or "Portal data has not been set up yet"}
            try:
                if supported:
                    permissions = self.store.lookup(table, item)
                    access = permissions.get(self.selected)
                    row.update(supported=True, reason="", value=("unset" if access is None else
                               "allow" if access[0:1] in (["yes"], ["EXACT"]) else "deny"))
            except GLib.Error as error:
                if "NotFound" not in str(error):
                    row["reason"] = str(error)
            rows.append(row)
        return rows

    def snapshot(self):
        layers = self.layers()
        groups = []
        for key, (title, positive, negative, options) in TOGGLES.items():
            merged = self.merged("Context", key, layers)
            rows = []
            for option, label, minimum in options:
                entry = merged.get(option, {})
                value = entry.get("value", "!" + option)
                rows.append({"id": key + "/" + option, "type": "toggle", "label": label,
                             "value": not value.startswith("!"), "detail": value,
                             "source": entry.get("source", "Default"),
                             "overridden": any(identity(v) == option for v in values(layers[-1][1], "Context", key)),
                             "supported": self.supported(minimum), "minimum": minimum,
                             "hint": ("Fallback to X11 overrides the X11 setting" if option == "fallback-x11" else
                                      "All devices overrides individual device settings" if option == "all" else
                                      "Requires network access" if option == "canbus" else "")})
            groups.append({"title": title, "rows": rows})
        for name, (title, label, group, key, example, minimum) in LISTS.items():
            entries = list(self.merged(group, key, layers).values())
            if name == "files":
                entries = [e for e in entries if e["key"] not in [o[0] for o in TOGGLES["filesystems"][3]]
                           or e["value"].endswith(":reset")]
            for entry in entries:
                entry["overridden"] = entry["source"] == "User override"
                entry["editable"] = name not in ("persistent", "usb", "usb-hidden") or entry["overridden"]
            row = {"id": name, "type": "list", "label": label, "entries": entries, "example": example,
                   "supported": self.supported(minimum), "minimum": minimum}
            target = next((g for g in groups if g["title"] == title), None)
            if target is None:
                target = {"title": title, "rows": []}
                groups.append(target)
            target["rows"].append(row)
        portals = self.portal_rows()
        if portals:
            groups.append({"title": "Portals", "rows": portals})
        apps = [{"id": "global", "name": "All applications", "changed": (self.user_path / "overrides/global").exists()}]
        for app, (installation, ref) in self.apps.items():
            apps.append({"id": app, "name": ref.get_appdata_name() or app,
                         **self.details.get(app, {}),
                         "version": ref.get_appdata_version() or "", "runtime": keyfile(ref.load_metadata(None).get_data()).get_string("Application", "runtime"),
                         "installation": installation.get_id() or ("user" if installation.get_is_user() else "system"),
                         "changed": (self.user_path / "overrides" / app).exists()})
        apps[1:] = sorted(apps[1:], key=lambda a: a["name"].lower())
        raw = read_bytes(self.path())
        return {"apps": apps, "selected": self.selected, "groups": groups, "revision": revision(raw),
                "raw": (raw or b"").decode(), "canUndo": self.undo is not None,
                "overridePath": str(self.path()), "softwareAvailable": self.software_available(),
                "changed": raw is not None or any(r["value"] != "unset" and r["supported"] for r in portals),
                "version": ".".join(map(str, self.version))}

    def static_edit(self, request):
        field = request["field"]
        action = request.get("action", "set")
        if action not in ("set", "remove", "revert"):
            raise ValueError("Invalid permission action")
        raw = read_bytes(self.path())
        if revision(raw) != request.get("revision"):
            raise ValueError("Permissions changed externally. Refresh before trying again")
        file = keyfile(raw)
        flag = None
        environment = None
        if "/" in field:
            key, option = field.split("/", 1)
            if key not in TOGGLES or option not in [o[0] for o in TOGGLES[key][3]]:
                raise ValueError("Unknown permission")
            _, positive, negative, options = TOGGLES[key]
            minimum = next(o[2] for o in options if o[0] == option)
            group = "Context"
            item = option
            if action == "set":
                if not isinstance(request.get("value"), bool):
                    raise ValueError("Expected a boolean permission")
                flag = "--" + (positive if request["value"] else negative) + "=" + option
        else:
            if field not in LISTS:
                raise ValueError("Unknown permission")
            _, _, group, key, _, minimum = LISTS[field]
            value = request.get("value", "")
            item = request.get("key", identity(value))
            if not isinstance(value, str) or not isinstance(item, str) or any(c in value + item for c in "\n\r\0"):
                raise ValueError("Invalid permission value")
            if action == "set" and (not value or (field != "environment" and ";" in value)):
                raise ValueError("Enter one permission per row")
            if field == "environment":
                variable, separator, content = value.partition("=")
                variable = variable if action == "set" else item
                if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", variable) or (action == "set" and not separator):
                    raise ValueError("Use NAME=VALUE for environment variables")
                item = item if request.get("key") else variable
                remove_entry(file, "Context", "unset-environment", item)
                if action == "set":
                    environment = (variable, content)
                else:
                    flag = "--unset-env=" + item
            elif field in ("session", "system"):
                policy = request.get("policy", "talk")
                if policy not in ("talk", "own", "none"):
                    raise ValueError("Invalid D-Bus policy")
                flag = "--" + ("system-" if field == "system" else "") + ({"talk": "talk-name", "own": "own-name", "none": "no-talk-name"}[policy] if action == "set" else "no-talk-name") + "=" + (value if action == "set" else item)
            elif field == "files":
                if action == "set" and ":" in value and not re.search(r":(ro|rw|create|reset)$", value):
                    raise ValueError("Use :ro, :rw or :create for filesystem access modes")
                flag = "--" + ("nofilesystem=" + value[1:] if value.startswith("!") else "filesystem=" + value) if action == "set" else "--nofilesystem=" + item
            elif field == "persistent":
                if action == "set" and (value.startswith(("/", "~", "!")) or ".." in Path(value).parts or ":" in value):
                    raise ValueError("Persistent paths must be relative to your home directory")
                flag = "--persist=" + value
            else:
                flag = "--" + ("usb" if field == "usb" else "nousb") + "=" + value
            if field in ("persistent", "usb", "usb-hidden") and action != "set":
                inherited = self.merged(group, key, self.layers()[:-1])
                if item in inherited and action == "remove":
                    raise ValueError("Inherited entries cannot be removed from this application")
                flag = None
        if not self.supported(minimum):
            raise ValueError("Not supported by the installed version of Flatpak")
        remove_entry(file, group, key if key is not None else item, item if key is not None else None)
        if environment is not None:
            # Environment values may contain secrets, so never pass them in process arguments.
            file.set_string("Environment", *environment)
        if action == "revert":
            flag = None
        data = file.to_data()[0].encode()
        if flag:
            # Flatpak validates and serializes the edit in an isolated installation first.
            with tempfile.TemporaryDirectory(prefix="flatpak-permissions-") as directory:
                staged = Path(directory) / "overrides" / self.selected
                staged.parent.mkdir()
                staged.write_bytes(b"")
                command = ["flatpak", "override", "--user", flag]
                if self.selected != "global":
                    command.append(self.selected)
                result = subprocess.run(command, capture_output=True, text=True, timeout=10,
                                        env=dict(os.environ, FLATPAK_USER_DIR=directory, LC_ALL="C.UTF-8"))
                if result.returncode:
                    raise ValueError(result.stderr.strip() or "Flatpak rejected this permission")
                change = keyfile(staged.read_bytes())
                for changed_group in change.get_groups()[0]:
                    for changed_key in change.get_keys(changed_group)[0]:
                        if changed_group in ("Context", "USB Devices"):
                            file.set_string_list(changed_group, changed_key,
                                                 values(file, changed_group, changed_key) + values(change, changed_group, changed_key))
                        else:
                            file.set_string(changed_group, changed_key, change.get_string(changed_group, changed_key))
                data = file.to_data()[0].encode()
        parsed = keyfile(data)
        publish(self.path(), data if parsed.get_groups()[0] else None, request["revision"])
        self.undo = None

    def portal_edit(self, request):
        if self.selected == "global" or self.store is None:
            raise ValueError("Portal permissions are per application")
        if not self.store.supported():
            raise ValueError("Requires permission store version 2 or newer")
        name = request["field"].split("/", 1)[1]
        if name not in PORTALS or request.get("value") not in ("allow", "deny", "unset"):
            raise ValueError("Invalid portal permission")
        _, table, item = PORTALS[name]
        self.store.lookup(table, item)
        value = request["value"]
        if value == "unset":
            self.store.unset(table, item, self.selected)
        else:
            access = (["EXACT", "0"] if value == "allow" else ["NONE", "0"]) if name == "location" else ["yes" if value == "allow" else "no"]
            self.store.set(table, item, self.selected, access)
        self.undo = None

    def reset(self, request):
        raw = read_bytes(self.path())
        if revision(raw) != request.get("revision"):
            raise ValueError("Permissions changed externally. Refresh before trying again")
        saved = {}
        if self.selected != "global" and self.store:
            for name, row in zip(PORTALS, self.portal_rows()):
                if row["supported"]:
                    _, table, item = PORTALS[name]
                    saved[name] = self.store.lookup(table, item).get(self.selected)
        removed = []
        try:
            for name in saved:
                _, table, item = PORTALS[name]
                self.store.unset(table, item, self.selected)
                removed.append(name)
            publish(self.path(), None, request["revision"])
        except Exception:
            for name in removed:
                if saved[name] is not None:
                    _, table, item = PORTALS[name]
                    self.store.set(table, item, self.selected, saved[name])
            raise
        self.undo = (raw, saved)

    def undo_reset(self, request):
        if self.undo is None:
            raise ValueError("There is no reset to undo")
        raw, saved = self.undo
        if read_bytes(self.path()) is not None:
            raise ValueError("Permissions changed after reset. Undo would overwrite them")
        for name in saved:
            _, table, item = PORTALS[name]
            if self.store.lookup(table, item).get(self.selected) is not None:
                raise ValueError("Portal permissions changed after reset")
        restored = []
        try:
            for name, access in saved.items():
                if access is not None:
                    _, table, item = PORTALS[name]
                    self.store.set(table, item, self.selected, access)
                    restored.append(name)
            publish(self.path(), raw, "missing")
        except Exception:
            for name in restored:
                _, table, item = PORTALS[name]
                self.store.unset(table, item, self.selected)
            raise
        self.undo = None

    def handle(self, request):
        command = request.get("command")
        if command == "select":
            app = request.get("app")
            if app != "global" and app not in self.apps:
                raise ValueError("Application is not installed")
            if app != self.selected:
                self.undo = None
            self.selected = app
        elif command == "refresh":
            self.discover()
        elif command == "details":
            if request.get("app") != self.selected:
                raise ValueError("Application selection changed")
            self.show_details()
        elif command == "edit":
            if request.get("app") != self.selected:
                raise ValueError("Application selection changed")
            if request.get("field", "").startswith("portal/"):
                self.portal_edit(request)
            else:
                self.static_edit(request)
        elif command in ("reset", "undo"):
            if request.get("app") != self.selected:
                raise ValueError("Application selection changed")
            (self.reset if command == "reset" else self.undo_reset)(request)
        else:
            raise ValueError("Unknown command")
        return self.snapshot()


def main():
    editor = Editor()
    loop = GLib.MainLoop()
    monitors = []
    pending = 0
    buffer = b""

    def send(payload):
        print(json.dumps(payload, ensure_ascii=False), flush=True)

    def watch():
        for monitor in monitors:
            monitor.cancel()
        monitors.clear()
        paths = {editor.user_path / "overrides/global", editor.path()}
        for installation in editor.installations:
            base = Path(installation.get_path().get_path())
            paths.update((base / "app", base / "overrides/global", base / "overrides" / editor.selected))
        if editor.selected in editor.apps:
            paths.add(Path(editor.apps[editor.selected][1].get_deploy_dir()) / "metadata")
        for path in paths:
            file = Gio.File.new_for_path(str(path))
            monitor = (file.monitor_directory if path.is_dir() else file.monitor_file)(Gio.FileMonitorFlags.WATCH_MOVES, None)
            monitor.connect("changed", changed)
            monitors.append(monitor)

    def refresh():
        nonlocal pending
        pending = 0
        try:
            editor.discover()
            send({"state": editor.snapshot()})
            watch()
        except Exception as error:
            send({"error": str(error)})
        return GLib.SOURCE_REMOVE

    def changed(*args):
        nonlocal pending
        if pending:
            GLib.source_remove(pending)
        pending = GLib.timeout_add(250, refresh)

    def stdin_ready(fd, condition):
        nonlocal buffer
        chunk = os.read(fd, 65536)
        if not chunk:
            loop.quit()
            return GLib.SOURCE_REMOVE
        buffer += chunk
        if len(buffer) > 1048576:
            send({"error": "Request is too large"})
            loop.quit()
            return GLib.SOURCE_REMOVE
        while b"\n" in buffer:
            line, buffer = buffer.split(b"\n", 1)
            request = {}
            try:
                request = json.loads(line)
                if not isinstance(request, dict):
                    request = {}
                    raise ValueError("Expected a JSON object")
                send({"request": request.get("request"), "state": editor.handle(request)})
                watch()
            except Exception as error:
                send({"request": request.get("request"), "error": str(error)})
        return GLib.SOURCE_CONTINUE

    GLibUnix.fd_add_full(GLib.PRIORITY_DEFAULT, sys.stdin.fileno(), GLib.IOCondition.IN | GLib.IOCondition.HUP, stdin_ready)
    if editor.store:
        editor.store.bus.signal_subscribe("org.freedesktop.impl.portal.PermissionStore",
                                         "org.freedesktop.impl.portal.PermissionStore", "Changed", None, None,
                                         Gio.DBusSignalFlags.NONE, changed)
    send({"state": editor.snapshot()})
    watch()
    loop.run()


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(json.dumps({"error": str(error)}), flush=True)
        sys.exit(1)
