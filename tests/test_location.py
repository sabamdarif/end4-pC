import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from ui_test_utils import REPOSITORY, qml_block, run_qml


try:
    spec = importlib.util.spec_from_file_location("privacy_location", REPOSITORY / "scripts/privacy/location.py")
    LOCATION = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(LOCATION)
    GI_AVAILABLE = True
except ImportError:
    GI_AVAILABLE = False


class FakeSessionBus:
    def __init__(self, initial=None, version=2, not_found=False):
        self.permissions = dict(initial or {})
        self.version = version
        self.not_found = not_found
        self.calls = []

    def call_sync(self, bus_name, path, interface, method, params, reply_type, flags, timeout, cancellable):
        args = params.unpack() if params is not None else ()
        self.calls.append((interface, method, args))
        if interface == "org.freedesktop.DBus.Properties" and method == "Get":
            return LOCATION.GLib.Variant("(v)", (LOCATION.GLib.Variant("u", self.version),))
        if method == "Lookup":
            if self.not_found:
                raise LOCATION.GLib.Error.new_literal(
                    LOCATION.Gio.dbus_error_quark(),
                    "GDBus.Error:org.freedesktop.portal.Error.NotFound: No entry for location",
                    0,
                )
            return LOCATION.GLib.Variant("(a{sas}v)", (self.permissions, LOCATION.GLib.Variant("s", "")))
        if method == "SetPermission":
            self.not_found = False
            self.permissions[args[3]] = list(args[4])
            return LOCATION.GLib.Variant("()", ())
        if method == "DeletePermission":
            self.permissions.pop(args[2], None)
            return LOCATION.GLib.Variant("()", ())
        raise AssertionError(f"Unexpected call: {interface}.{method}")


class FakeSystemBus:
    def __init__(self, activatable=()):
        self.activatable = list(activatable)

    def call_sync(self, bus_name, path, interface, method, params, reply_type, flags, timeout, cancellable):
        if method == "ListNames":
            return LOCATION.GLib.Variant("(as)", ([],))
        if method == "ListActivatableNames":
            return LOCATION.GLib.Variant("(as)", (self.activatable,))
        raise AssertionError(f"Unexpected system bus call: {method}")


class EmptySchemaSource:
    def lookup(self, schema_id, recursive):
        return None


@unittest.skipUnless(GI_AVAILABLE, "PyGObject is required")
class LocationBackendTests(unittest.TestCase):
    def test_missing_gsettings_schema_and_empty_permission_store(self):
        session = FakeSessionBus(not_found=True)
        system = FakeSystemBus()
        backend = LOCATION.LocationBackend(session_bus=session, system_bus=system, schema_source=EmptySchemaSource())

        state = backend.snapshot()
        self.assertFalse(state["gsettingsAvailable"])
        self.assertFalse(state["systemEnabled"])
        self.assertFalse(state["geoclueAvailable"])
        self.assertTrue(state["portalAvailable"])
        self.assertEqual(state["apps"], [])

        with self.assertRaises(ValueError):
            backend.handle({"command": "set_system_enabled", "enabled": True})
        with self.assertRaises(ValueError):
            backend.handle({"command": "set_accuracy", "accuracy": "city"})

    def test_geoclue_detection_and_portal_permissions(self):
        session = FakeSessionBus(initial={
            "": [],
            "org.example.Maps": ["EXACT", "0"],
            "org.example.Browser": ["NONE", "0"],
        })
        system = FakeSystemBus(activatable=["org.freedesktop.GeoClue2"])
        backend = LOCATION.LocationBackend(session_bus=session, system_bus=system, schema_source=EmptySchemaSource())

        state = backend.snapshot()
        self.assertTrue(state["geoclueAvailable"])
        self.assertEqual(state["apps"], [
            {"appId": "org.example.Browser", "permission": "deny", "accuracy": "NONE"},
            {"appId": "org.example.Maps", "permission": "allow", "accuracy": "EXACT"},
        ])

        state = backend.handle({"command": "set_app_permission", "appId": "org.example.Browser", "permission": "allow"})
        self.assertEqual(session.permissions["org.example.Browser"], ["EXACT", "0"])
        self.assertEqual(state["apps"][0]["permission"], "allow")

        backend.handle({"command": "set_app_permission", "appId": "org.example.Maps", "permission": "unset"})
        self.assertNotIn("org.example.Maps", session.permissions)

        with self.assertRaises(ValueError):
            backend.handle({"command": "set_app_permission", "appId": "org.example.Browser", "permission": "bogus"})

    def test_unset_last_permission_keeps_table_alive(self):
        session = FakeSessionBus(initial={"org.example.Only": ["EXACT", "0"]})
        backend = LOCATION.LocationBackend(session_bus=session, system_bus=FakeSystemBus(), schema_source=EmptySchemaSource())

        backend.handle({"command": "set_app_permission", "appId": "org.example.Only", "permission": "unset"})
        self.assertNotIn("org.example.Only", session.permissions)
        self.assertIn("", session.permissions)

    @unittest.skipUnless(shutil.which("glib-compile-schemas"), "glib-compile-schemas is required")
    def test_gsettings_read_and_write_in_memory(self):
        schema_xml = '''<?xml version="1.0" encoding="UTF-8"?>
<schemalist>
  <enum id="org.gnome.system.location.GClueAccuracyLevel">
    <value nick="country" value="1"/>
    <value nick="city" value="4"/>
    <value nick="neighborhood" value="5"/>
    <value nick="street" value="6"/>
    <value nick="exact" value="8"/>
  </enum>
  <schema id="org.gnome.system.location" path="/org/gnome/system/location/">
    <key name="enabled" type="b"><default>false</default></key>
    <key name="max-accuracy-level" enum="org.gnome.system.location.GClueAccuracyLevel"><default>'exact'</default></key>
  </schema>
</schemalist>'''
        prev_backend = os.environ.get("GSETTINGS_BACKEND")
        os.environ["GSETTINGS_BACKEND"] = "memory"
        try:
            with tempfile.TemporaryDirectory(prefix="location-schema-") as tmpdir:
                Path(tmpdir, "org.gnome.system.location.gschema.xml").write_text(schema_xml)
                subprocess.run(["glib-compile-schemas", tmpdir], check=True, capture_output=True)
                source = LOCATION.Gio.SettingsSchemaSource.new_from_directory(tmpdir, None, False)
                backend = LOCATION.LocationBackend(
                    session_bus=FakeSessionBus(not_found=True),
                    system_bus=FakeSystemBus(),
                    schema_source=source,
                )

                state = backend.snapshot()
                self.assertTrue(state["gsettingsAvailable"])
                self.assertFalse(state["systemEnabled"])
                self.assertEqual(state["maxAccuracy"], "exact")

                state = backend.handle({"command": "set_system_enabled", "enabled": True})
                self.assertTrue(state["systemEnabled"])

                state = backend.handle({"command": "set_accuracy", "accuracy": "city"})
                self.assertEqual(state["maxAccuracy"], "city")

                with self.assertRaises(ValueError):
                    backend.handle({"command": "set_accuracy", "accuracy": "planet"})
        finally:
            if prev_backend is None:
                os.environ.pop("GSETTINGS_BACKEND", None)
            else:
                os.environ["GSETTINGS_BACKEND"] = prev_backend

    @unittest.skipUnless(shutil.which("dbus-run-session"), "dbus-run-session is required")
    def test_private_dbus_worker_roundtrip(self):
        runner = '''
import json, subprocess, sys
fixture = subprocess.Popen([sys.executable, sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
assert fixture.stdout.readline().strip() == "READY"
worker = subprocess.Popen([sys.executable, sys.argv[2]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
initial = json.loads(worker.stdout.readline())
assert initial["state"]["portalAvailable"] is True
assert any(a["appId"] == "org.test.Other" for a in initial["state"]["apps"])
worker.stdin.write(json.dumps({"request": 1, "command": "set_app_permission", "appId": "org.test.Maps", "permission": "allow"}) + "\\n")
worker.stdin.flush()
reply = json.loads(worker.stdout.readline())
assert reply["request"] == 1
assert any(a["appId"] == "org.test.Maps" and a["permission"] == "allow" for a in reply["state"]["apps"])
worker.stdin.close()
worker.wait(timeout=5)
fixture.stdin.close()
fixture.wait(timeout=5)
'''
        env = dict(os.environ, GSETTINGS_BACKEND="memory")
        result = subprocess.run(
            [
                "dbus-run-session",
                "--",
                sys.executable,
                "-c",
                runner,
                str(REPOSITORY / "tests/flatpak_fixture.py"),
                str(REPOSITORY / "scripts/privacy/location.py"),
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class LocationQmlTests(unittest.TestCase):
    def test_wip_flag_is_disabled_for_location(self):
        wip = (REPOSITORY / "services/WipRegistry.qml").read_text()
        self.assertIn('"location": false', wip)

    def test_geocoding_parser_and_gating_logic(self):
        parser_block = qml_block(
            "services/Weather.qml",
            "    function parseGeocodingResults(rawText) {",
            "    function searchCities(query) {",
        ).replace("Translation.tr(", "root.tr(")
        ip_parser_block = qml_block(
            "services/Location.qml",
            "    function parseIpResponse(rawText) {",
            "    function startIpLookup() {",
        ).replace("Translation.tr(", "root.tr(")
        run_qml(self, '''
            function tr(text) { return text }
            property bool locationEnabled: false
            property bool weatherEnableGps: true
            property bool nightAuto: true
            property bool nightUseLocation: true
            property string source: "auto"
            property bool hasManualCoordinates: false
            property real manualLat: 0
            property real manualLon: 0
            readonly property bool gpsActive: root.locationEnabled && root.weatherEnableGps
            readonly property bool manualActive: root.locationEnabled && root.source === "manual" && root.hasManualCoordinates
            readonly property bool locationSolarActive: root.nightAuto && root.nightUseLocation && root.locationEnabled && root.manualActive
        ''' + parser_block + ip_parser_block + '''
            function setManualLocation(city, lat, lon) {
                const parsedLat = Number(lat);
                const parsedLon = Number(lon);
                if (!isFinite(parsedLat) || parsedLat < -90 || parsedLat > 90) return false;
                if (!isFinite(parsedLon) || parsedLon < -180 || parsedLon > 180) return false;
                root.source = "manual";
                root.manualLat = parsedLat;
                root.manualLon = parsedLon;
                root.hasManualCoordinates = true;
                return true;
            }
            Timer {
                interval: 50
                running: true
                onTriggered: {
                    const parsed = root.parseGeocodingResults(JSON.stringify([
                        { name: "Dhaka", state: "Dhaka Division", country: "BD", lat: 23.7644, lon: 90.3890 },
                        { name: "Dhaka", state: "Dhaka Division", country: "BD", lat: 23.7644, lon: 90.3890 },
                        { name: "London", country: "GB", lat: 51.5073, lon: -0.1276 }
                    ]));
                    root.check(parsed.length === 2, "deduplicates identical cities");
                    root.check(parsed[0].displayName === "Dhaka, Dhaka Division, BD", "formats state and country");
                    root.check(parsed[1].displayName === "London, GB", "formats city and country without state");

                    const ip1 = root.parseIpResponse(JSON.stringify({
                        success: true, city: "Kolkata", region: "West Bengal", country_code: "IN", latitude: 22.5626, longitude: 88.3630
                    }));
                    root.check(ip1.city === "Kolkata, West Bengal, IN" && Math.abs(ip1.lat - 22.5626) < 0.001, "parses ipwho.is response");

                    const ip2 = root.parseIpResponse(JSON.stringify({
                        status: "success", city: "Kolkata", regionName: "West Bengal", countryCode: "IN", lat: 22.5643, lon: 88.3693
                    }));
                    root.check(ip2.city === "Kolkata, West Bengal, IN" && Math.abs(ip2.lon - 88.3693) < 0.001, "parses ip-api.com response");

                    let ipThrew = false;
                    try { root.parseIpResponse(JSON.stringify({ success: false, message: "rate limited" })); }
                    catch (e) { ipThrew = true; }
                    root.check(ipThrew, "throws on IP lookup failure payload");

                    let threw = false;
                    try { root.parseGeocodingResults(JSON.stringify({ cod: 401, message: "Invalid API key" })); }
                    catch (e) { threw = true; }
                    root.check(threw, "throws on API error payload");

                    root.check(!root.gpsActive && !root.locationSolarActive, "location off gates weather and wlsunset");
                    root.check(!root.setManualLocation("Invalid", 95, 10), "rejects out-of-range latitude");
                    root.check(!root.setManualLocation("Invalid", 10, -185), "rejects out-of-range longitude");
                    root.check(root.setManualLocation("Dhaka, BD", 23.7644, 90.3890), "accepts valid coordinates");
                    root.locationEnabled = true;
                    root.check(root.gpsActive && root.manualActive && root.locationSolarActive, "location on activates weather and solar schedule");
                    console.log("UI_TEST_DONE");
                }
            }
        ''')

    def test_real_services_and_worldmap_offscreen(self):
        with tempfile.TemporaryDirectory(prefix="location-services-") as directory:
            root = Path(directory)
            services = root / "services"
            services.mkdir()
            for svc in ("Location.qml", "Weather.qml", "Wlsunset.qml", "WipRegistry.qml"):
                shutil.copy(REPOSITORY / "services" / svc, services / svc)
            (services / "Translation.qml").write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton { function tr(text) { return text } }\n')
            (services / "DateTime.qml").write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton { property var clock: QtObject { property int hours: 12; property int minutes: 0; property date date: new Date() }; property string time: "12:00"; property string date: "2026-12-10" }\n')
            (services / "SystemInfo.qml").write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton { property string username: "test" }\n')
            (services / "KeyringStorage.qml").write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton { property var keyringData: ({}) }\n')

            common = root / "modules/common"
            widgets = common / "widgets"
            widgets.mkdir(parents=True)
            shutil.copy(REPOSITORY / "modules/common/Config.qml", common / "Config.qml")
            shutil.copy(REPOSITORY / "modules/common/Persistent.qml", common / "Persistent.qml")
            (common / "Appearance.qml").write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {\n    property var colors: ({ colLayer0Border: "#444", colPrimary: "#fff" })\n    property var font: ({ pixelSize: { smallest: 10 }, family: { main: "sans-serif" }, variableAxes: { main: ({}) } })\n}\n')
            shutil.copy(REPOSITORY / "modules/common/Directories.qml", common / "Directories.qml")
            shutil.copytree(REPOSITORY / "modules/common/functions", common / "functions")
            (widgets / "StyledText.qml").write_text('import QtQuick\nText { property bool animateChange: false }\n')
            for w in ("WorldMap.qml", "WorldMapDots.js", "WorldCities.js"):
                shutil.copy(REPOSITORY / "modules/common/widgets" / w, widgets / w)

            scripts_dir = root / "scripts/privacy"
            scripts_dir.mkdir(parents=True)
            shutil.copy(REPOSITORY / "scripts/privacy/location.py", scripts_dir / "location.py")

            config_home = root / "config"
            (config_home / "qssettings").mkdir(parents=True)
            (config_home / "qssettings/config.json").write_text("{}\n")
            (root / "state/quickshell").mkdir(parents=True)
            (root / "state/quickshell/states.json").write_text("{}\n")
            (root / "GlobalStates.qml").write_text('pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton { property bool screenLocked: false }\n')
            (root / "shell.qml").write_text('''import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services

ShellRoot {
    Item {
        width: 600
        height: 300
        WorldMap {
            id: map
            anchors.fill: parent
        }
    }
    Timer {
        interval: 400
        running: true
        onTriggered: {
            if (WipRegistry.isWip("location")) console.error("ASSERTION_FAILED location still wip");
            if (Location.enabled !== false) console.error("ASSERTION_FAILED default enabled should be false");
            if (Weather.gpsActive !== false) console.error("ASSERTION_FAILED weather gpsActive should be gated off");
            if (Wlsunset.locationSolarActive !== false) console.error("ASSERTION_FAILED wlsunset solar should be gated off");

            if (!Weather.selectManualCity("Tokyo, JP", 35.6762, 139.6503)) console.error("ASSERTION_FAILED selectManualCity failed");
            if (!Config.options.bar.weather.hasCityCoordinates || Config.options.bar.weather.city !== "Tokyo, JP")
                console.error("ASSERTION_FAILED manual city not saved");
            if (!map.hasMarker || map.gpsFixValid)
                console.error("ASSERTION_FAILED map should show weather fallback without gpsFixValid");

            if (!Location.setManualLocation("Dhaka, BD", 23.8103, 90.4125)) console.error("ASSERTION_FAILED setManualLocation failed");
            Location.setEnabled(true);
            if (!Location.enabled || !Location.hasCoordinates || !Weather.gpsActive || !map.gpsFixValid)
                console.error("ASSERTION_FAILED enabling location did not activate coordinates");
            Config.options.light.night.automatic = true;
            Config.options.light.night.useLocation = true;
            if (!Wlsunset.locationSolarActive)
                console.error("ASSERTION_FAILED wlsunset locationSolarActive did not activate");

            Location.setEnabled(false);
            if (Location.enabled || Weather.gpsActive || Wlsunset.locationSolarActive)
                console.error("ASSERTION_FAILED disabling location did not gate features");
            console.log("LOCATION_SERVICES_DONE");
            Qt.quit();
        }
    }
    Timer {
        interval: 4000
        running: true
        onTriggered: { console.error("ASSERTION_FAILED timeout"); Qt.quit(); }
    }
}
''')
            env = dict(
                os.environ,
                QT_QPA_PLATFORM="offscreen",
                QT_NO_XDG_DESKTOP_PORTAL="1",
                GSETTINGS_BACKEND="memory",
                XDG_CONFIG_HOME=str(config_home),
                XDG_CACHE_HOME=str(root / "cache"),
                XDG_STATE_HOME=str(root / "state"),
            )
            result = subprocess.run(["qs", "-p", str(root)], env=env, capture_output=True, text=True, timeout=15)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("LOCATION_SERVICES_DONE", output, output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Error loading configuration"):
                self.assertNotIn(error, output, output)

    @unittest.skipUnless(os.environ.get("QS_RUN_VISIBLE_TESTS") == "1", "Set QS_RUN_VISIBLE_TESTS=1 to run visible Wayland page tests")
    def test_location_and_weather_pages_visible(self):
        with tempfile.TemporaryDirectory(prefix="location-pages-") as directory:
            root = Path(directory)
            for name in ("modules", "services", "scripts", "assets", "GlobalStates.qml"):
                (root / name).symlink_to(REPOSITORY / name, target_is_directory=(REPOSITORY / name).is_dir())
            config_home = root / "config"
            (config_home / "qssettings").mkdir(parents=True)
            (config_home / "qssettings/config.json").write_text("{}\n")
            (root / "state/quickshell").mkdir(parents=True)
            (root / "state/quickshell/states.json").write_text("{}\n")
            (root / "shell.qml").write_text('''import QtQuick
import Quickshell
import qs.modules.ii.settings.pages.privacy
import qs.modules.ii.settings.pages.system

ShellRoot {
    Item {
        width: 900
        height: 700
        LocationConfig { width: 800; height: 700 }
        WeatherConfig { width: 800; height: 700 }
    }
    Timer {
        interval: 500
        running: true
        onTriggered: { console.log("LOCATION_PAGES_DONE"); Qt.quit(); }
    }
}
''')
            env = dict(
                os.environ,
                QT_QPA_PLATFORM="wayland",
                QT_NO_XDG_DESKTOP_PORTAL="1",
                GSETTINGS_BACKEND="memory",
                XDG_CONFIG_HOME=str(config_home),
                XDG_CACHE_HOME=str(root / "cache"),
                XDG_STATE_HOME=str(root / "state"),
            )
            result = subprocess.run(["qs", "-p", str(root)], env=env, capture_output=True, text=True, timeout=15)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("LOCATION_PAGES_DONE", output, output)
            for error in ("TypeError", "ReferenceError", "Error loading configuration"):
                self.assertNotIn(error, output, output)


if __name__ == "__main__":
    unittest.main()
