"""Private permission store and offline Flatpak application for integration tests."""

import os
from pathlib import Path
import subprocess
import sys

import gi
from gi.repository import Gio, GLib, GLibUnix


APP = "org.test.PermissionFixture"
PORTALS = [("background", "background"), ("notifications", "notification"),
           ("devices", "microphone"), ("devices", "speakers"), ("devices", "camera"), ("location", "location")]
INTERFACE = """<node><interface name="org.freedesktop.impl.portal.PermissionStore">
<method name="Lookup"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="a{sas}" direction="out"/><arg type="v" direction="out"/></method>
<method name="SetPermission"><arg type="s" direction="in"/><arg type="b" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/></method>
<method name="DeletePermission"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/></method>
<property name="version" type="u" access="read"/>
<signal name="Changed"><arg type="s"/><arg type="s"/><arg type="b"/><arg type="v"/><arg type="a{sas}"/></signal>
</interface></node>"""


def serve():
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    entries = {key: {"org.test.Other": ["yes"]} for key in PORTALS}
    loop = GLib.MainLoop()
    path = "/org/freedesktop/impl/portal/PermissionStore"
    name = "org.freedesktop.impl.portal.PermissionStore"

    def handle(connection, sender, object_path, interface, method, parameters, invocation):
        args = parameters.unpack()
        table, item = args[:2] if method != "SetPermission" else (args[0], args[2])
        if (table, item) not in entries:
            invocation.return_dbus_error("org.freedesktop.portal.Error.NotFound", "Missing table")
            return
        permissions = entries[table, item]
        if method == "Lookup":
            invocation.return_value(GLib.Variant("(a{sas}v)", (permissions, GLib.Variant("s", "test data"))))
            return
        if method == "SetPermission":
            permissions[args[3]] = args[4]
        elif method == "DeletePermission":
            permissions.pop(args[2], None)
        invocation.return_value(GLib.Variant("()", ()))
        connection.emit_signal(None, path, name, "Changed", GLib.Variant("(ssbva{sas})", (table, item, False, GLib.Variant("s", "test data"), permissions)))

    bus.register_object(path, Gio.DBusNodeInfo.new_for_xml(INTERFACE).interfaces[0], handle,
                        lambda *args: GLib.Variant("u", 2), None)
    Gio.bus_own_name_on_connection(bus, name, Gio.BusNameOwnerFlags.NONE,
                                   lambda *args: print("READY", flush=True), None)

    def stop(fd, condition):
        os.read(fd, 4096)
        loop.quit()
        return GLib.SOURCE_REMOVE

    GLibUnix.fd_add_full(GLib.PRIORITY_DEFAULT, sys.stdin.fileno(), GLib.IOCondition.IN | GLib.IOCondition.HUP, stop)
    loop.run()


def environment(root):
    return dict(os.environ, FLATPAK_USER_DIR=str(root / "user"), FLATPAK_SYSTEM_DIR=str(root / "system"),
                FLATPAK_CONFIG_DIR=str(root / "flatpak-config"), XDG_CONFIG_HOME=str(root / "config"),
                XDG_CACHE_HOME=str(root / "cache"), XDG_STATE_HOME=str(root / "state"))


def install(root):
    build = root / "build"
    (build / "files/bin").mkdir(parents=True)
    (build / "files/bin/test").write_text("#!/bin/sh\nexit 0\n")
    (build / "files/bin/test").chmod(0o755)
    (build / "metadata").write_text("[Application]\nname=" + APP + "\nruntime=org.test.Runtime/x86_64/1\ncommand=test\n")
    env = environment(root)
    for command in (["flatpak", "build-finish", str(build)],
                    ["flatpak", "build-export", "--disable-sandbox", str(root / "repo"), str(build)],
                    ["flatpak", "remote-add", "--user", "--no-gpg-verify", "fixture", str(root / "repo")],
                    ["flatpak", "install", "--user", "--noninteractive", "--no-deps", "fixture", APP]):
        subprocess.run(command, env=env, capture_output=True, text=True, timeout=15, check=True)
    return env


if __name__ == "__main__":
    serve()
