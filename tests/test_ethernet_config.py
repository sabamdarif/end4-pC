import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from ui_test_utils import REPOSITORY, run_qml


class EthernetConfigTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
    def test_ethernet_profile_editor_manual_ipv4_and_dhcp_switching(self):
        with tempfile.TemporaryDirectory(prefix="eth-editor-") as directory:
            root = Path(directory)
            for name in ("modules", "scripts", "assets", "translations", "GlobalStates.qml"):
                (root / name).symlink_to(REPOSITORY / name)
            services = root / "services"
            services.mkdir()
            for service in (REPOSITORY / "services").iterdir():
                if service.name not in ("Idle.qml", "WifiProfile.qml", "NetworkExtras.qml"):
                    (services / service.name).symlink_to(service)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")
            (services / "NetworkExtras.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    property list<var> connections: [{ name: "Wired connection 1", type: "802-3-ethernet", active: true, autoconnect: true, device: "eno1", uuid: "test-uuid" }]
    property list<var> vpnConnections: []
    property list<var> ethernetConnections: connections
    property list<var> ethernetDevices: [{ iface: "eno1", type: "ethernet", state: "connected", mac: "B4:E2:5B:78:95:D0", connection: "Wired connection 1", connectionUuid: "test-uuid", carrier: true, linkSpeed: 1000, ip4: ["10.0.8.10/8"], ip4Gateway: "10.0.0.2", ip4Dns: ["8.8.8.8"], ip6: [], ip6Gateway: "", ip6Dns: [] }]
    property string lastActionOutput: ""
    function refresh() {}
}
''')
            (services / "WifiProfile.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    property string uuid: "test-uuid"
    property bool ready: true
    property bool applying: false
    property string lastError: ""
    property var lastCall: null
    property var props: ({
        "connection.id": "Wired connection 1",
        "connection.autoconnect": "yes",
        "connection.autoconnect-priority": "0",
        "connection.permissions": "",
        "connection.metered": "unknown",
        "connection.secondaries": "",
        "connection.interface-name": "eno1",
        "802-3-ethernet.mac-address": "",
        "802-3-ethernet.cloned-mac-address": "",
        "802-3-ethernet.mtu": "auto",
        "802-3-ethernet.auto-negotiate": "no",
        "802-3-ethernet.speed": "0",
        "802-3-ethernet.duplex": "",
        "802-3-ethernet.wake-on-lan": "default",
        "proxy.method": "none",
        "ipv4.method": "auto",
        "ipv4.addresses": "",
        "ipv4.gateway": "",
        "ipv4.dns": "",
        "ipv4.dns-search": "",
        "ipv4.dhcp-client-id": "",
        "ipv4.routes": "",
        "ipv4.route-metric": "-1",
        "ipv4.ignore-auto-dns": "no",
        "ipv4.ignore-auto-routes": "no",
        "ipv4.never-default": "no",
        "ipv4.may-fail": "yes",
        "ipv6.method": "auto",
        "ipv6.addresses": "",
        "ipv6.gateway": "",
        "ipv6.dns": "",
        "ipv6.dns-search": "",
        "ipv6.routes": "",
        "ipv6.ignore-auto-dns": "no",
        "ipv6.ignore-auto-routes": "no",
        "ipv6.ip6-privacy": "-1",
        "ipv6.addr-gen-mode": "default",
        "ipv6.never-default": "no",
        "ipv6.may-fail": "yes",
        "802-1x.eap": ""
    })
    signal applied(bool ok)
    function get(key, fallback = "") {
        const v = props[key];
        return v === undefined ? fallback : v;
    }
    function applyChanges(changes, resetSecurity, reactivate, removeSettings) {
        lastCall = { changes: changes, reactivate: reactivate, removeSettings: removeSettings || [] };
    }
}
''')
            config = root / "config"
            (config / "qssettings").mkdir(parents=True)
            (config / "qssettings/config.json").write_text("{}")
            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Window
import Quickshell
import qs.services
ShellRoot {
    Window {
        id: win
        visible: true
        width: 900
        height: 800
        function check(cond, msg) { if (!cond) console.error("ASSERTION_FAILED", msg); }
        function findTextInput(node, placeholder) {
            if (!node) return null;
            if ("placeholderText" in node && node.placeholderText === placeholder && "textEdited" in node)
                return node;
            for (const c of node.children || []) {
                const found = findTextInput(c, placeholder);
                if (found) return found;
            }
            return null;
        }
        Loader {
            id: editorLoader
            anchors.fill: parent
            source: "modules/ii/settings/pages/network/EthernetProfileEditor.qml"
            onLoaded: {
                item.uuid = "test-uuid";
                item.initialTab = 2;
            }
        }
        Timer {
            interval: 150
            running: true
            onTriggered: {
                const ed = editorLoader.item;
                win.check(!!ed, "editor loaded");
                ed.ipv4Method = "manual";
                Qt.callLater(() => {
                    const addrField = win.findTextInput(ed, "10.0.8.220");
                    const maskField = win.findTextInput(ed, "255.0.0.0");
                    const gwField = win.findTextInput(ed, "10.0.0.2");
                    win.check(!!addrField && !!maskField && !!gwField, "manual IPv4 table fields created");
                    addrField.text = "10.0.8.220";
                    addrField.textEdited("10.0.8.220");
                    maskField.text = "255.0.0.0";
                    maskField.textEdited("255.0.0.0");
                    gwField.text = "10.0.0.2";
                    gwField.textEdited("10.0.0.2");
                    ed.ipv4AutoDns = false;
                    ed.ipv4DnsText = "8.8.8.8, 1.1.1.1";
                    ed.save();
                    win.check(ed.errorText === "", "valid manual config produces no error: " + ed.errorText);
                    win.check(!!WifiProfile.lastCall, "applyChanges called");
                    const c = WifiProfile.lastCall.changes;
                    win.check(c["ipv4.method"] === "manual", "sets ipv4.method manual");
                    win.check(c["ipv4.addresses"] === "10.0.8.220/8", "converts netmask to CIDR: " + c["ipv4.addresses"]);
                    win.check(c["ipv4.gateway"] === "10.0.0.2", "sets gateway");
                    win.check(c["ipv4.dns"] === "8.8.8.8,1.1.1.1", "sets comma-separated DNS");
                    win.check(c["ipv4.ignore-auto-dns"] === "yes", "disables auto DNS");
                    win.check(WifiProfile.lastCall.reactivate === true, "reactivates active connection");
                    console.log("UI_TEST_DONE");
                });
            }
        }
        Timer { interval: 1000; running: true; onTriggered: Qt.quit() }
    }
}
''')
            result = subprocess.run(
                ["qs", "-p", str(root)],
                capture_output=True,
                text=True,
                timeout=10,
                env=dict(
                    os.environ,
                    QT_QPA_PLATFORM="offscreen",
                    XDG_CONFIG_HOME=str(config),
                    XDG_CACHE_HOME=str(root / "cache"),
                    XDG_STATE_HOME=str(root / "state"),
                    NIRI_SOCKET="",
                ),
            )
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("UI_TEST_DONE", output, output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Cannot assign"):
                self.assertNotIn(error, output, output)

    @unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
    def test_ipv4_ipv6_netmask_and_route_helpers(self):
        js_url = json.dumps((REPOSITORY / "modules/ii/settings/pages/network/EthernetConfigUtils.js").as_uri())
        run_qml(self, f'''
        Timer {{
            interval: 50
            running: true
            onTriggered: {{
                const holder = Qt.createQmlObject(
                    'import QtQuick\\nimport ' + JSON.stringify({js_url}) + ' as EthUtils\\nQtObject {{'
                    + 'function isValidIpv4(s) {{ return EthUtils.isValidIpv4(s); }}'
                    + 'function prefixToNetmask(p) {{ return EthUtils.prefixToNetmask(p); }}'
                    + 'function netmaskToPrefix(m) {{ return EthUtils.netmaskToPrefix(m); }}'
                    + 'function isValidIpv6(s) {{ return EthUtils.isValidIpv6(s); }}'
                    + 'function parseIpv4Addresses(r, g) {{ return EthUtils.parseIpv4Addresses(r, g); }}'
                    + 'function formatIpv4Addresses(rows) {{ return EthUtils.formatIpv4Addresses(rows); }}'
                    + 'function parseIpv6Addresses(r, g) {{ return EthUtils.parseIpv6Addresses(r, g); }}'
                    + 'function formatIpv6Addresses(rows) {{ return EthUtils.formatIpv6Addresses(rows); }}'
                    + 'function parseRoutes(r, v6) {{ return EthUtils.parseRoutes(r, v6); }}'
                    + 'function formatRoutes(rows, v6) {{ return EthUtils.formatRoutes(rows, v6); }}'
                    + 'function parseDnsList(r) {{ return EthUtils.parseDnsList(r); }}'
                    + 'function formatDnsList(r, v6) {{ return EthUtils.formatDnsList(r, v6); }}'
                    + '}}',
                    root, "ethUtilsHolder");

                root.check(holder.isValidIpv4("10.0.8.220"), "valid IPv4 accepted");
                root.check(!holder.isValidIpv4("256.0.0.1"), "out-of-range octet rejected");
                root.check(!holder.isValidIpv4("10.01.0.1"), "leading zero rejected");
                root.check(!holder.isValidIpv4("10.0.8"), "short IPv4 rejected");

                root.check(holder.prefixToNetmask(8) === "255.0.0.0", "prefix 8 -> 255.0.0.0");
                root.check(holder.prefixToNetmask(24) === "255.255.255.0", "prefix 24 -> 255.255.255.0");
                root.check(holder.netmaskToPrefix("255.0.0.0") === 8, "netmask 255.0.0.0 -> 8");
                root.check(holder.netmaskToPrefix("255.255.254.0") === 23, "netmask 255.255.254.0 -> 23");
                root.check(holder.netmaskToPrefix("/24") === 24, "slash prefix accepted");
                root.check(holder.netmaskToPrefix("24") === 24, "numeric prefix accepted");
                root.check(holder.netmaskToPrefix("255.0.255.0") === -1, "non-contiguous netmask rejected");

                const parsedV4 = holder.parseIpv4Addresses("10.0.8.220/8, 192.168.1.10/24", "10.0.0.2");
                root.check(parsedV4.length === 2, "parses two IPv4 addresses");
                root.check(parsedV4[0].address === "10.0.8.220" && parsedV4[0].netmask === "255.0.0.0" && parsedV4[0].gateway === "10.0.0.2", "first row gets netmask and gateway");
                root.check(parsedV4[1].address === "192.168.1.10" && parsedV4[1].netmask === "255.255.255.0" && parsedV4[1].gateway === "", "second row gets netmask only");

                const formattedV4 = holder.formatIpv4Addresses([
                    {{ address: "10.0.8.220", netmask: "255.0.0.0", gateway: "10.0.0.2" }},
                    {{ address: "192.168.1.10/24", netmask: "", gateway: "" }}
                ]);
                root.check(formattedV4.ok && formattedV4.addresses === "10.0.8.220/8,192.168.1.10/24" && formattedV4.gateway === "10.0.0.2", "formats manual IPv4 addresses and gateway");

                const badV4 = holder.formatIpv4Addresses([{{ address: "10.0.8.220", netmask: "255.0.1.0", gateway: "" }}]);
                root.check(!badV4.ok && badV4.invalidRow === 0 && badV4.invalidField === "netmask", "reports invalid netmask field");

                root.check(holder.isValidIpv6("fd00::5"), "compressed IPv6 accepted");
                root.check(holder.isValidIpv6("2001:4860:4860::8888"), "Google IPv6 accepted");
                root.check(!holder.isValidIpv6("fd00:::5"), "triple colon rejected");
                root.check(!holder.isValidIpv6("fd00::gggg"), "non-hex group rejected");

                const formattedV6 = holder.formatIpv6Addresses([{{ address: "fd00::5", prefix: "64", gateway: "fd00::1" }}]);
                root.check(formattedV6.ok && formattedV6.addresses === "fd00::5/64" && formattedV6.gateway === "fd00::1", "formats IPv6 manual entry");

                const parsedRoutes = holder.parseRoutes("{{ ip = 192.168.2.0/24, nh = 10.0.0.1, mt = 100 }}; {{ ip = 172.16.0.0/16, nh = 10.0.0.1 }}", false);
                root.check(parsedRoutes.length === 2, "parses nmcli brace route format");
                root.check(parsedRoutes[0].address === "192.168.2.0" && parsedRoutes[0].netmask === "255.255.255.0" && parsedRoutes[0].gateway === "10.0.0.1" && parsedRoutes[0].metric === "100", "parses first route fields");

                const formattedRoutes = holder.formatRoutes([
                    {{ address: "192.168.2.0", netmask: "255.255.255.0", gateway: "10.0.0.1", metric: "100" }},
                    {{ address: "10.10.0.0", netmask: "16", gateway: "", metric: "200" }}
                ], false);
                root.check(formattedRoutes.ok && formattedRoutes.routes === "192.168.2.0/24 10.0.0.1 100,10.10.0.0/16 0.0.0.0 200", "formats IPv4 routes for nmcli");

                const dnsOk = holder.formatDnsList("8.8.8.8, 1.1.1.1", false);
                root.check(dnsOk.ok && dnsOk.value === "8.8.8.8,1.1.1.1", "formats IPv4 DNS list");
                const dnsBad = holder.formatDnsList("8.8.8.8, not-an-ip", false);
                root.check(!dnsBad.ok, "rejects invalid DNS server");

                console.log("UI_TEST_DONE");
            }}
        }}
''')

    @unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
    def test_ethernet_tab_renders_link_speed_without_quickshell_networking(self):
        for rel in (
            "modules/ii/settings/pages/network/EthernetConfig.qml",
            "modules/ii/settings/pages/network/EthernetProfileEditor.qml",
        ):
            self.assertNotIn("Quickshell.Networking", (REPOSITORY / rel).read_text())

        with tempfile.TemporaryDirectory(prefix="eth-tab-") as directory:
            root = Path(directory)
            for name in ("modules", "scripts", "assets", "translations", "GlobalStates.qml"):
                (root / name).symlink_to(REPOSITORY / name)
            services = root / "services"
            services.mkdir()
            for service in (REPOSITORY / "services").iterdir():
                if service.name not in ("Idle.qml", "NetworkExtras.qml"):
                    (services / service.name).symlink_to(service)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")
            (services / "NetworkExtras.qml").write_text('''pragma Singleton
import Quickshell
Singleton {
    property list<var> connections: [{ name: "Wired connection 1", type: "802-3-ethernet", active: true, autoconnect: true, device: "eno1", uuid: "test-uuid" }]
    property list<var> vpnConnections: []
    property list<var> wifiConnections: []
    property list<var> ethernetConnections: connections
    property list<var> dnsCapableConnections: connections
    property string activeConnectionName: "Wired connection 1"
    property list<var> ethernetDevices: [
        { iface: "eno1", type: "ethernet", state: "connected", mac: "B4:E2:5B:78:95:D0", connection: "Wired connection 1", connectionUuid: "test-uuid", carrier: true, linkSpeed: 1000, ip4: ["10.0.8.10/8"], ip4Gateway: "10.0.0.2", ip4Dns: ["8.8.8.8"], ip6: [], ip6Gateway: "", ip6Dns: [] },
        { iface: "enp2s0", type: "ethernet", state: "unavailable", mac: "AA:BB:CC:DD:EE:FF", connection: "", connectionUuid: "", carrier: false, linkSpeed: 0, ip4: [], ip4Gateway: "", ip4Dns: [], ip6: [], ip6Gateway: "", ip6Dns: [] }
    ]
    property bool blockyPresent: false
    property bool blockyActive: false
    property string lastActionOutput: ""
    signal ethernetConnectionCreated(string uuid)
    function refresh() {}
}
''')
            config = root / "config"
            (config / "qssettings").mkdir(parents=True)
            (config / "qssettings/config.json").write_text("{}")
            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Window
import Quickshell
import qs
import qs.modules.ii.settings
ShellRoot {
    Window {
        id: win
        visible: true
        width: 980
        height: 665
        function check(cond, msg) { if (!cond) console.error("ASSERTION_FAILED", msg); }
        function hasText(node, target) {
            if (!node) return false;
            if ("text" in node && node.text === target && node.visible)
                return true;
            for (const c of node.children || []) {
                if (hasText(c, target)) return true;
            }
            return false;
        }
        SettingsContent {
            id: sc
            anchors.fill: parent
        }
        Timer {
            interval: 150
            running: true
            onTriggered: sc.selectLeaf("ethernet")
        }
        Timer {
            interval: 450
            running: true
            onTriggered: {
                const page = GlobalStates.currentPageInstance;
                win.check(!!page, "ethernet page loaded");
                win.check(win.hasText(page, "Link speed: 1000 Mb/s"), "renders sysfs link speed");
                win.check(win.hasText(page, "Cable unplugged"), "renders unplugged state");
                console.log("UI_TEST_DONE");
                Qt.quit();
            }
        }
        Timer { interval: 2000; running: true; onTriggered: Qt.quit() }
    }
}
''')
            result = subprocess.run(
                ["qs", "-p", str(root)],
                capture_output=True,
                text=True,
                timeout=8,
                env=dict(
                    os.environ,
                    QT_QPA_PLATFORM="offscreen",
                    XDG_CONFIG_HOME=str(config),
                    XDG_CACHE_HOME=str(root / "cache"),
                    XDG_STATE_HOME=str(root / "state"),
                    NIRI_SOCKET="",
                ),
            )
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("UI_TEST_DONE", output, output)
            for error in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Cannot assign"):
                self.assertNotIn(error, output, output)


if __name__ == "__main__":
    unittest.main()
