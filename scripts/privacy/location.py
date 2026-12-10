#!/usr/bin/env python3
"""Location settings helper for GSettings, GeoClue availability, and XDG portal permissions."""

import json
import os
import sys

import gi
from gi.repository import Gio, GLib, GLibUnix


SCHEMA_ID = "org.gnome.system.location"
VALID_ACCURACY = ("country", "city", "neighborhood", "street", "exact")
PERMISSION_STORE_BUS = "org.freedesktop.impl.portal.PermissionStore"
PERMISSION_STORE_PATH = "/org/freedesktop/impl/portal/PermissionStore"
LOCATION_TABLE = "location"
LOCATION_ITEM = "location"


class LocationBackend:
    def __init__(self, session_bus=None, system_bus=None, schema_source=None):
        self.session_bus = session_bus if session_bus is not None else Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self.system_bus = system_bus
        if self.system_bus is None:
            try:
                self.system_bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
            except GLib.Error:
                self.system_bus = None
        self.schema_source = schema_source if schema_source is not None else Gio.SettingsSchemaSource.get_default()
        self.settings = None
        if self.schema_source is not None and self.schema_source.lookup(SCHEMA_ID, True) is not None:
            self.settings = Gio.Settings.new(SCHEMA_ID)
        self._store_version = None
        self._store_failure = None
        self._store_failed_at = 0

    def _call_store(self, method, signature, args, reply):
        return self.session_bus.call_sync(
            PERMISSION_STORE_BUS,
            PERMISSION_STORE_PATH,
            PERMISSION_STORE_BUS,
            method,
            GLib.Variant(signature, args),
            GLib.VariantType.new(reply),
            Gio.DBusCallFlags.NO_AUTO_START,
            1000,
            None,
        ).unpack()

    def _portal_supported(self):
        if self._store_version is not None:
            return self._store_version >= 2
        if self._store_failure is not None and GLib.get_monotonic_time() - self._store_failed_at < 30000000:
            raise self._store_failure
        try:
            self._store_version = self.session_bus.call_sync(
                PERMISSION_STORE_BUS,
                PERMISSION_STORE_PATH,
                "org.freedesktop.DBus.Properties",
                "Get",
                GLib.Variant("(ss)", (PERMISSION_STORE_BUS, "version")),
                GLib.VariantType.new("(v)"),
                Gio.DBusCallFlags.NONE,
                3000,
                None,
            ).unpack()[0]
        except GLib.Error as error:
            self._store_failure = error
            self._store_failed_at = GLib.get_monotonic_time()
            raise
        return self._store_version >= 2

    def _lookup_permissions(self):
        try:
            return self._call_store("Lookup", "(ss)", (LOCATION_TABLE, LOCATION_ITEM), "(a{sas}v)")[0]
        except GLib.Error as error:
            if "org.freedesktop.portal.Error.NotFound" in str(error):
                return {}
            raise

    def geoclue_available(self):
        if self.system_bus is None:
            return False
        for method in ("ListNames", "ListActivatableNames"):
            try:
                names = self.system_bus.call_sync(
                    "org.freedesktop.DBus",
                    "/org/freedesktop/DBus",
                    "org.freedesktop.DBus",
                    method,
                    None,
                    GLib.VariantType.new("(as)"),
                    Gio.DBusCallFlags.NO_AUTO_START,
                    1000,
                    None,
                ).unpack()[0]
                if "org.freedesktop.GeoClue2" in names:
                    return True
            except GLib.Error:
                continue
        return False

    def snapshot(self):
        gsettings_available = self.settings is not None
        system_enabled = bool(self.settings.get_boolean("enabled")) if gsettings_available else False
        max_accuracy = self.settings.get_string("max-accuracy-level") if gsettings_available else "exact"
        if max_accuracy not in VALID_ACCURACY:
            max_accuracy = "exact"

        portal_available = False
        portal_error = ""
        apps = []
        try:
            if self._portal_supported():
                portal_available = True
                raw = self._lookup_permissions()
                for app_id, access in sorted(raw.items()):
                    if not app_id:
                        continue
                    accuracy = access[0] if access else "NONE"
                    permission = "deny" if not access or accuracy == "NONE" else "allow"
                    apps.append({
                        "appId": app_id,
                        "permission": permission,
                        "accuracy": accuracy,
                    })
        except GLib.Error as error:
            portal_error = str(error)

        return {
            "gsettingsAvailable": gsettings_available,
            "systemEnabled": system_enabled,
            "maxAccuracy": max_accuracy,
            "geoclueAvailable": self.geoclue_available(),
            "portalAvailable": portal_available,
            "portalError": portal_error,
            "apps": apps,
        }

    def set_system_enabled(self, enabled):
        if self.settings is None:
            raise ValueError("org.gnome.system.location schema is not available")
        self.settings.set_boolean("enabled", bool(enabled))
        Gio.Settings.sync()

    def set_accuracy(self, accuracy):
        if self.settings is None:
            raise ValueError("org.gnome.system.location schema is not available")
        if accuracy not in VALID_ACCURACY:
            raise ValueError("Invalid accuracy level")
        self.settings.set_string("max-accuracy-level", accuracy)
        Gio.Settings.sync()

    def set_app_permission(self, app_id, decision):
        if not app_id or not isinstance(app_id, str):
            raise ValueError("Invalid application ID")
        if decision not in ("allow", "deny", "unset"):
            raise ValueError("Invalid permission decision")
        if not self._portal_supported():
            raise ValueError("Requires permission store version 2 or newer")
        if decision == "unset":
            permissions = self._lookup_permissions()
            if app_id in permissions:
                # Keep the table entry alive when deleting the last app permission.
                if len(permissions) == 1:
                    self._call_store("SetPermission", "(sbssas)", (LOCATION_TABLE, False, LOCATION_ITEM, "", []), "()")
                self._call_store("DeletePermission", "(sss)", (LOCATION_TABLE, LOCATION_ITEM, app_id), "()")
            return
        access = ["EXACT", "0"] if decision == "allow" else ["NONE", "0"]
        self._call_store("SetPermission", "(sbssas)", (LOCATION_TABLE, False, LOCATION_ITEM, app_id, access), "()")

    def handle(self, request):
        command = request.get("command")
        if command == "refresh":
            pass
        elif command == "set_system_enabled":
            self.set_system_enabled(bool(request.get("enabled", False)))
        elif command == "set_accuracy":
            self.set_accuracy(request.get("accuracy", ""))
        elif command == "set_app_permission":
            self.set_app_permission(request.get("appId", ""), request.get("permission", ""))
        else:
            raise ValueError("Unknown command")
        return self.snapshot()


def main():
    backend = LocationBackend()
    loop = GLib.MainLoop()
    pending = 0
    buffer = b""

    def send(payload):
        print(json.dumps(payload, ensure_ascii=False), flush=True)

    def emit_refresh():
        nonlocal pending
        pending = 0
        try:
            send({"state": backend.snapshot()})
        except Exception as error:
            send({"error": str(error)})
        return GLib.SOURCE_REMOVE

    def schedule_refresh(*args):
        nonlocal pending
        if pending:
            GLib.source_remove(pending)
        pending = GLib.timeout_add(150, emit_refresh)

    def portal_changed(connection, sender, object_path, interface, signal_name, parameters):
        table = parameters.unpack()[0] if parameters else ""
        if table == LOCATION_TABLE:
            schedule_refresh()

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
                send({"request": request.get("request"), "state": backend.handle(request)})
            except Exception as error:
                send({"request": request.get("request"), "error": str(error)})
        return GLib.SOURCE_CONTINUE

    if backend.settings is not None:
        backend.settings.connect("changed", schedule_refresh)

    backend.session_bus.signal_subscribe(
        PERMISSION_STORE_BUS,
        PERMISSION_STORE_BUS,
        "Changed",
        None,
        None,
        Gio.DBusSignalFlags.NONE,
        portal_changed,
    )

    GLibUnix.fd_add_full(GLib.PRIORITY_DEFAULT, sys.stdin.fileno(), GLib.IOCondition.IN | GLib.IOCondition.HUP, stdin_ready)
    send({"state": backend.snapshot()})
    loop.run()


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(json.dumps({"error": str(error)}), flush=True)
        sys.exit(1)
