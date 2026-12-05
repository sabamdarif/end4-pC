#!/usr/bin/env python3
"""Open the XDG Desktop Portal file picker to choose an animated pet image."""

import os

TITLE = "Choose animated GIF"
EXTENSIONS = ("*.gif", "*.webp", "*.apng", "*.GIF", "*.WEBP", "*.APNG")


def pick_via_portal() -> tuple[bool, str]:
    try:
        import gi

        gi.require_version("Gio", "2.0")
        gi.require_version("GLib", "2.0")
        from gi.repository import Gio, GLib
    except Exception:
        return False, ""

    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        unique_name = bus.get_unique_name()
        if not unique_name:
            return False, ""
        sender = unique_name.lstrip(":").replace(".", "_")
        token = f"quickshell_pet_{os.getpid()}"
        expected_path = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"

        loop = GLib.MainLoop()
        result = {"handled": False, "uri": "", "request_path": expected_path}

        def on_response(_conn, _sender, object_path, _iface, _signal, params, *_args):
            if object_path != result["request_path"]:
                return
            code, payload = params.unpack()
            if code == 0:
                uris = payload.get("uris") or []
                if uris:
                    result["uri"] = uris[0]
            result["handled"] = True
            loop.quit()

        sub_id = bus.signal_subscribe(
            "org.freedesktop.portal.Desktop",
            "org.freedesktop.portal.Request",
            "Response",
            None,
            None,
            Gio.DBusSignalFlags.NONE,
            on_response,
        )

        try:
            options = {
                "handle_token": GLib.Variant("s", token),
                "modal": GLib.Variant("b", False),
                "filters": GLib.Variant(
                    "a(sa(us))",
                    [
                        ("Animated images", [(0, ext) for ext in EXTENSIONS]),
                        ("All files", [(0, "*")]),
                    ],
                ),
            }
            pictures_dir = os.path.expanduser("~/Pictures")
            if os.path.isdir(pictures_dir):
                options["current_folder"] = GLib.Variant("ay", pictures_dir.encode("utf-8") + b"\x00")

            reply = bus.call_sync(
                "org.freedesktop.portal.Desktop",
                "/org/freedesktop/portal/desktop",
                "org.freedesktop.portal.FileChooser",
                "OpenFile",
                GLib.Variant("(ssa{sv})", ("", TITLE, options)),
                GLib.VariantType.new("(o)"),
                Gio.DBusCallFlags.NONE,
                5000,
                None,
            )
            result["request_path"] = reply.unpack()[0]
            if not result["handled"]:
                loop.run()
        finally:
            bus.signal_unsubscribe(sub_id)

        if result["uri"]:
            path = Gio.File.new_for_uri(result["uri"]).get_path()
            return True, path or result["uri"]
        return True, ""
    except Exception:
        return False, ""


def main() -> int:
    portal_ok, chosen = pick_via_portal()
    if not portal_ok:
        return 2
    if chosen:
        print(chosen)
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
