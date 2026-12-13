import builtins
import json
import os
from pathlib import Path
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import unittest

from ui_test_utils import REPOSITORY, run_qml

sys.path.insert(0, str(REPOSITORY / "scripts/privacy"))
import firewall as fw  # noqa: E402


SAMPLE_UFW_CONF = """# /etc/ufw/ufw.conf
ENABLED=yes
LOGLEVEL=medium
"""

SAMPLE_DEFAULT_UFW = """IPV6=yes
DEFAULT_INPUT_POLICY="DROP"
DEFAULT_OUTPUT_POLICY="ACCEPT"
DEFAULT_FORWARD_POLICY="DROP"
"""

SAMPLE_USER_RULES = """*filter
### RULES ###

### tuple ### allow tcp 1714:1764 0.0.0.0/0 any 0.0.0.0/0 in
-A ufw-user-input -p tcp -m multiport --dports 1714:1764 -j ACCEPT

### tuple ### allow_log tcp 8443 0.0.0.0/0 any 192.168.0.0/24 in comment=4c616243617374
-A ufw-user-input -p tcp --dport 8443 -s 192.168.0.0/24 -j ACCEPT

### tuple ### deny any any 0.0.0.0/0 any 203.0.113.5 in_wlo1 comment=426c6f636b2070656572
-A ufw-user-input -i wlo1 -s 203.0.113.5 -j DROP

### tuple ### allow tcp 80 0.0.0.0/0 any 0.0.0.0/0 KDEConnect - in
-A ufw-user-input -p tcp --dport 80 -j ACCEPT

### tuple ### route:allow tcp 443 0.0.0.0/0 any 10.0.0.0/8 in_wlo1!out_eno1
-A ufw-user-forward -i wlo1 -o eno1 -p tcp --dport 443 -s 10.0.0.0/8 -j ACCEPT

### END RULES ###
"""

SAMPLE_USER6_RULES = """*filter
### RULES ###

### tuple ### limit tcp 22 ::/0 any ::/0 in
-A ufw6-user-input -p tcp --dport 22 -j ufw6-user-limit

### END RULES ###
"""

SAMPLE_UFW_SYSCTL = """# Network sysctls
net/ipv4/conf/default/rp_filter=1
net/ipv4/conf/all/rp_filter=1
#net/ipv4/ip_forward=1
net/ipv4/icmp_echo_ignore_all=0
"""

SAMPLE_SS_OUTPUT = """tcp LISTEN 0 4096 127.0.0.53%lo:53 0.0.0.0:*
tcp LISTEN 0 50 0.0.0.0:8443 0.0.0.0:* users:(("caddy",pid=412,fd=8))
tcp LISTEN 0 50 *:1716 *:* users:(("kdeconnectd",pid=983,fd=16))
udp UNCONN 0 0 0.0.0.0:5353 0.0.0.0:* users:(("kdeconnectd",pid=983,fd=17))
tcp LISTEN 0 511 [::ffff:127.0.0.1]:42135 *:* users:(("ABDownloadManag",pid=962,fd=180))
tcp ESTAB 0 0 10.243.231.72:60728 34.107.243.93:443 users:(("zen",pid=1711,fd=136))
"""

SAMPLE_IP_ADDR = json.dumps([
    {"ifname": "lo", "operstate": "UNKNOWN", "addr_info": [{"local": "127.0.0.1", "prefixlen": 8}]},
    {"ifname": "wlo1", "operstate": "UP", "addr_info": [
        {"local": "10.243.231.72", "prefixlen": 24},
        {"local": "fe80::1", "prefixlen": 64},
    ]},
])

SAMPLE_IP_ROUTE = json.dumps([
    {"dst": "default", "gateway": "10.243.231.164", "dev": "wlo1"},
])


class FirewallBackendTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="firewall-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

        self.etc_ufw = self.root / "etc/ufw"
        self.apps_dir = self.etc_ufw / "applications.d"
        self.apps_dir.mkdir(parents=True)
        self.default_ufw = self.root / "etc/default/ufw"
        self.default_ufw.parent.mkdir(parents=True)
        self.sysctl_dropin = self.root / "etc/sysctl.d/99-end4-firewall.conf"
        self.proc_sys = self.root / "proc/sys"
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir(parents=True)
        self.log_file = self.root / "mock_calls.log"

        (self.etc_ufw / "ufw.conf").write_text(SAMPLE_UFW_CONF)
        self.default_ufw.write_text(SAMPLE_DEFAULT_UFW)
        (self.etc_ufw / "user.rules").write_text(SAMPLE_USER_RULES)
        (self.etc_ufw / "user6.rules").write_text(SAMPLE_USER6_RULES)
        (self.etc_ufw / "sysctl.conf").write_text(SAMPLE_UFW_SYSCTL)
        (self.apps_dir / "kdeconnect").write_text(
            "[KDEConnect]\ntitle=KDE Connect\ndescription=Phone integration\nports=1714:1764/tcp|1714:1764/udp\n"
        )

        # Populate mock /proc/sys
        mock_sysctls = {
            "net/ipv4/icmp_echo_ignore_all": "0",
            "net/ipv4/tcp_syncookies": "1",
            "net/ipv4/conf/all/rp_filter": "0",
            "net/ipv4/conf/default/rp_filter": "0",
            "net/ipv4/conf/all/accept_redirects": "1",
            "net/ipv4/conf/default/accept_redirects": "1",
            "net/ipv6/conf/all/accept_redirects": "1",
            "net/ipv6/conf/default/accept_redirects": "1",
            "net/ipv4/icmp_echo_ignore_broadcasts": "1",
            "net/ipv4/conf/all/accept_source_route": "0",
            "net/ipv4/conf/default/accept_source_route": "0",
            "net/ipv6/conf/all/accept_source_route": "0",
            "net/ipv6/conf/default/accept_source_route": "0",
            "net/ipv4/ip_forward": "0",
            "net/ipv4/conf/all/log_martians": "0",
            "net/ipv4/conf/default/log_martians": "0",
            "kernel/dmesg_restrict": "1",
            "kernel/kptr_restrict": "2",
            "kernel/unprivileged_bpf_disabled": "2",
        }
        for rel, val in mock_sysctls.items():
            p = self.proc_sys / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(val + "\n")

        self._write_mock_binaries()
        self.paths = fw.FirewallPaths(
            etc_ufw=self.etc_ufw,
            default_ufw=self.default_ufw,
            sysctl_dropin=self.sysctl_dropin,
            proc_sys=self.proc_sys,
            ufw_bin=str(self.bin_dir / "ufw"),
            sysctl_bin=str(self.bin_dir / "sysctl"),
            ss_bin=str(self.bin_dir / "ss"),
            ip_bin=str(self.bin_dir / "ip"),
            systemctl_bin=str(self.bin_dir / "systemctl"),
            journalctl_bin=str(self.bin_dir / "journalctl"),
        )
        self.mgr = fw.FirewallManager(self.paths)

    def _write_mock_binaries(self):
        ufw_mock = self.bin_dir / "ufw"
        ufw_mock.write_text(f"""#!/usr/bin/env python3
import sys
from pathlib import Path

log_file = Path({json.dumps(str(self.log_file))})
with log_file.open("a") as f:
    f.write("UFW:" + " ".join(sys.argv[1:]) + "\\n")

ufw_conf = Path({json.dumps(str(self.etc_ufw / "ufw.conf"))})
args = sys.argv[1:]
if args == ["--force", "enable"]:
    text = ufw_conf.read_text().replace("ENABLED=no", "ENABLED=yes")
    ufw_conf.write_text(text)
    print("Firewall is active and enabled on system startup")
elif args == ["disable"]:
    text = ufw_conf.read_text().replace("ENABLED=yes", "ENABLED=no")
    ufw_conf.write_text(text)
    print("Firewall stopped and disabled on system startup")
else:
    print("OK:", " ".join(args))
""")
        ufw_mock.chmod(0o755)

        sysctl_mock = self.bin_dir / "sysctl"
        sysctl_mock.write_text(f"""#!/usr/bin/env python3
import sys
from pathlib import Path

log_file = Path({json.dumps(str(self.log_file))})
proc_sys = Path({json.dumps(str(self.proc_sys))})
with log_file.open("a") as f:
    f.write("SYSCTL:" + " ".join(sys.argv[1:]) + "\\n")

if len(sys.argv) == 3 and sys.argv[1] == "-w":
    k, v = sys.argv[2].split("=", 1)
    if k == "kernel.unprivileged_bpf_disabled" and v == "0":
        sys.stderr.write("sysctl: setting key \\"kernel.unprivileged_bpf_disabled\\": Invalid argument\\n")
        sys.exit(255)
    p = proc_sys / k.replace(".", "/")
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(v + "\\n")
""")
        sysctl_mock.chmod(0o755)

        ss_mock = self.bin_dir / "ss"
        ss_mock.write_text(f"#!/bin/sh\ncat <<'EOF'\n{SAMPLE_SS_OUTPUT}EOF\n")
        ss_mock.chmod(0o755)

        ip_mock = self.bin_dir / "ip"
        ip_mock.write_text(f"""#!/bin/sh
if [ "$3" = "addr" ]; then
    printf '%s\\n' {json.dumps(SAMPLE_IP_ADDR)}
else
    printf '%s\\n' {json.dumps(SAMPLE_IP_ROUTE)}
fi
""")
        ip_mock.chmod(0o755)

        systemctl_mock = self.bin_dir / "systemctl"
        systemctl_mock.write_text("#!/bin/sh\nif [ \"$1\" = \"is-active\" ]; then echo active; else echo enabled; fi\n")
        systemctl_mock.chmod(0o755)

        journal_lines = "\n".join([
            json.dumps({
                "__REALTIME_TIMESTAMP": "1765630000000000",
                "MESSAGE": "kernel: [UFW BLOCK] IN=wlo1 OUT= MAC=aa SRC=203.0.113.44 DST=10.243.231.72 LEN=44 PROTO=TCP SPT=51234 DPT=22 WINDOW=1024",
            }),
            json.dumps({
                "__REALTIME_TIMESTAMP": "1765630060000000",
                "MESSAGE": "kernel: [UFW ALLOW] IN=wlo1 OUT= SRC=10.243.231.20 DST=10.243.231.72 PROTO=TCP SPT=55111 DPT=1716",
            }),
        ])
        journal_mock = self.bin_dir / "journalctl"
        journal_mock.write_text(f"#!/bin/sh\ncat <<'EOF'\n{journal_lines}\nEOF\n")
        journal_mock.chmod(0o755)

    def _logged_calls(self):
        return self.log_file.read_text().splitlines() if self.log_file.is_file() else []

    def test_01_read_ufw_state_and_rule_tuples(self):
        state = self.mgr.read_ufw_state()
        self.assertTrue(state["enabled"])
        self.assertEqual(state["logLevel"], "medium")
        self.assertTrue(state["ipv6"])
        self.assertEqual(state["defaultIncoming"], "deny")
        self.assertEqual(state["defaultOutgoing"], "allow")
        self.assertEqual(state["defaultForward"], "deny")
        self.assertEqual(len(state["rules"]), 6)

        r1, r2, r3, r4, r5, r6 = state["rules"]
        self.assertEqual((r1["number"], r1["v6"], r1["dstPort"]), (1, False, "1714:1764"))
        self.assertEqual((r2["logMode"], r2["comment"], r2["srcAddr"], r2["isIpRule"]), ("log", "LabCast", "192.168.0.0/24", True))
        self.assertEqual((r3["action"], r3["inIface"], r3["comment"]), ("deny", "wlo1", "Block peer"))
        self.assertEqual(r4["dapp"], "KDEConnect")
        self.assertTrue(r5["route"])
        self.assertEqual((r5["inIface"], r5["outIface"], r5["direction"]), ("wlo1", "eno1", "route"))
        self.assertEqual((r6["number"], r6["v6"], r6["action"], r6["dstPort"]), (6, True, "limit", "22"))

    def test_02_read_app_profiles_and_interfaces(self):
        state = self.mgr.read_ufw_state()
        apps = self.mgr.read_app_profiles(state["rules"])
        self.assertEqual(len(apps), 1)
        self.assertEqual(apps[0]["name"], "KDEConnect")
        self.assertEqual(apps[0]["ports"], "1714:1764/tcp|1714:1764/udp")
        self.assertTrue(apps[0]["hasRule"])

        ifaces = self.mgr.read_interfaces()
        self.assertEqual(ifaces["defaultGateway"], "10.243.231.164")
        self.assertEqual(ifaces["defaultInterface"], "wlo1")
        wlo1 = next(i for i in ifaces["interfaces"] if i["name"] == "wlo1")
        self.assertEqual(wlo1["subnets"], ["10.243.231.0/24"])

    def test_03_port_watch_and_ufw_cross_reference(self):
        ports = self.mgr.read_ports()
        self.assertEqual(len(ports), 6)
        by_port = {(p["proto"], p["localPort"], p["localAddr"]): p for p in ports}

        p53 = by_port[("tcp", 53, "127.0.0.53")]
        self.assertEqual(p53["exposure"], "loopback")
        self.assertEqual(p53["ufwVerdict"], "loopback")

        p8443 = by_port[("tcp", 8443, "0.0.0.0")]
        self.assertEqual((p8443["exposure"], p8443["process"], p8443["pid"]), ("exposed", "caddy", 412))
        self.assertEqual((p8443["ufwVerdict"], p8443["ufwRuleNumber"]), ("allowed_scoped", 2))

        p1716 = by_port[("tcp", 1716, "*")]
        self.assertEqual((p1716["ufwVerdict"], p1716["ufwRuleNumber"]), ("allowed", 1))

        p5353 = by_port[("udp", 5353, "0.0.0.0")]
        self.assertEqual(p5353["ufwVerdict"], "default_deny")

        p42135 = by_port[("tcp", 42135, "::ffff:127.0.0.1")]
        self.assertEqual(p42135["exposure"], "loopback")

        p_estab = by_port[("tcp", 60728, "10.243.231.72")]
        self.assertFalse(p_estab["isListening"])
        self.assertEqual((p_estab["peerAddr"], p_estab["peerPort"]), ("34.107.243.93", 443))

    def test_04_security_read_and_logs(self):
        sec = {item["id"]: item for item in self.mgr.read_security()}
        self.assertFalse(sec["stealth_ping"]["enabled"])
        self.assertTrue(sec["syn_cookies"]["enabled"])
        self.assertTrue(sec["unprivileged_bpf_disabled"]["lockedUntilReboot"])

        logs = self.mgr.read_logs()
        self.assertTrue(logs["available"])
        self.assertEqual(len(logs["entries"]), 2)
        self.assertEqual(logs["entries"][0]["action"], "ALLOW")
        self.assertEqual(logs["entries"][1]["action"], "BLOCK")
        self.assertEqual((logs["entries"][1]["src"], logs["entries"][1]["dpt"]), ("203.0.113.44", "22"))

    def test_05_validation_and_ufw_parser_syntax(self):
        with self.assertRaises(ValueError):
            fw.validate_port_spec("0")
        with self.assertRaises(ValueError):
            fw.validate_port_spec("9000:8000")
        with self.assertRaises(ValueError):
            fw.validate_port_spec("22;rm -rf /")
        with self.assertRaises(ValueError):
            fw.validate_ip_or_any("999.999.1.1")
        with self.assertRaises(ValueError):
            fw.validate_interface("eth0;id")
        with self.assertRaises(ValueError):
            fw.build_ufw_rule_args({"action": "allow", "srcAddr": "10.0.0.1", "dstAddr": "::1"})

        self.assertEqual(fw.sanitize_comment("Don't block\nme"), "Dont blockme")

        try:
            import ufw.parser as ufw_parser
            builtins._ = lambda s: s
            for spec in [
                {"action": "allow", "direction": "in", "dstPort": "22", "proto": "tcp", "comment": "SSH"},
                {"action": "deny", "direction": "in", "srcAddr": "203.0.113.5", "inIface": "wlo1", "logMode": "log"},
                {"action": "allow", "direction": "in", "app": "KDEConnect", "inIface": "wlo1"},
                {"action": "allow", "direction": "route", "inIface": "wlo1", "outIface": "eno1", "dstPort": "443", "proto": "tcp"},
            ]:
                args = fw.build_ufw_rule_args(spec, prepend=True)
                if args[0] == "route":
                    ufw_parser.UFWCommandRouteRule("route").parse(list(args))
                else:
                    ufw_parser.UFWCommandRule("rule").parse(list(args))
        except ImportError:
            pass

    def test_06_apply_mutations_one_by_one(self):
        # 1) Enable / disable
        self.mgr.apply_batch({"actions": [{"op": "set_enabled", "enabled": False}]})
        self.assertFalse(self.mgr.read_ufw_state()["enabled"])
        self.mgr.apply_batch({"actions": [{"op": "set_enabled", "enabled": True}]})
        self.assertTrue(self.mgr.read_ufw_state()["enabled"])

        # 2) Defaults, logging, IPv6 in one batch
        self.mgr.apply_batch({"actions": [
            {"op": "set_defaults", "incoming": "reject", "outgoing": "allow", "routed": "deny"},
            {"op": "set_logging", "level": "high"},
            {"op": "set_ipv6", "enabled": False},
        ]})
        self.assertIn("IPV6=no", self.default_ufw.read_text())

        # Restore IPV6=yes for rule operations
        self.mgr.apply_batch({"actions": [{"op": "set_ipv6", "enabled": True}]})
        self.assertIn("IPV6=yes", self.default_ufw.read_text())

        # 3) Add rules (port, IP prepend, app, route)
        self.mgr.apply_batch({"actions": [
            {"op": "add_rule", "rule": {"action": "limit", "direction": "in", "dstPort": "22", "proto": "tcp", "comment": "SSH"}},
            {"op": "add_rule", "prepend": True, "rule": {"action": "deny", "direction": "in", "srcAddr": "198.51.100.7", "comment": "Drop"}},
            {"op": "add_rule", "rule": {"action": "allow", "direction": "in", "app": "KDEConnect"}},
            {"op": "add_rule", "rule": {"action": "allow", "direction": "route", "inIface": "wlo1", "outIface": "eno1", "dstPort": "443", "proto": "tcp"}},
        ]})

        # 4) Move rule up & down, reject cross-family move
        self.mgr.apply_batch({"actions": [{"op": "move_rule", "fromNumber": 3, "toNumber": 1}]})
        self.mgr.apply_batch({"actions": [{"op": "move_rule", "fromNumber": 1, "toNumber": 3}]})
        with self.assertRaises(ValueError):
            self.mgr.apply_batch({"actions": [{"op": "move_rule", "fromNumber": 1, "toNumber": 6}]})

        # 5) Delete rule & stale-tuple protection
        rules = self.mgr.read_ufw_state()["rules"]
        self.mgr.apply_batch({"actions": [{"op": "delete_rule", "number": 2, "expectedTuple": rules[1]["rawTuple"]}]})
        with self.assertRaises(ValueError):
            self.mgr.apply_batch({"actions": [{"op": "delete_rule", "number": 2, "expectedTuple": "### tuple ### stale"}]})

        # 6) Security hardening batch & reset
        self.mgr.apply_batch({"actions": [{"op": "apply_security", "toggles": {
            "stealth_ping": True,
            "rp_filter": True,
            "log_martians": True,
            "unprivileged_bpf_disabled": False,
        }}]})
        ufw_sysctl_text = (self.etc_ufw / "sysctl.conf").read_text()
        self.assertIn("net/ipv4/icmp_echo_ignore_all=1", ufw_sysctl_text)
        self.assertIn("net/ipv4/conf/all/log_martians=1", ufw_sysctl_text)
        self.assertIn("# Network sysctls", ufw_sysctl_text)
        self.assertTrue(self.sysctl_dropin.is_file())
        self.assertIn("net.ipv4.icmp_echo_ignore_all = 1", self.sysctl_dropin.read_text())

        self.mgr.apply_batch({"actions": [{"op": "reset_security"}]})
        self.assertFalse(self.sysctl_dropin.exists())

        # 7) Reset UFW
        self.mgr.apply_batch({"actions": [{"op": "reset_ufw"}]})

        # 8) Kill PID validation and real process signal
        with self.assertRaises(ValueError):
            self.mgr.apply_batch({"actions": [{"op": "kill_pid", "pid": 1}]})
        child = subprocess.Popen(["sleep", "30"])
        try:
            self.mgr.apply_batch({"actions": [{"op": "kill_pid", "pid": child.pid, "force": False}]})
            rc = child.wait(timeout=5)
            self.assertNotEqual(rc, 0)
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()

        calls = self._logged_calls()
        self.assertTrue(any(c.startswith("UFW:default reject incoming") for c in calls))
        self.assertTrue(any(c.startswith("UFW:logging high") for c in calls))
        self.assertTrue(any(c.startswith("UFW:prepend deny in from 198.51.100.7") for c in calls))
        self.assertTrue(any(c.startswith("UFW:route allow in on wlo1 out on eno1") for c in calls))
        self.assertTrue(any(c == "UFW:--force delete 2" for c in calls))
        self.assertTrue(any(c == "UFW:--force reset" for c in calls))
        self.assertTrue(any(c == "SYSCTL:-w net.ipv4.icmp_echo_ignore_all=1" for c in calls))

    def test_07_live_readonly_host_commands(self):
        for cmd in ("snapshot", "ports", "logs"):
            res = subprocess.run(
                ["python3", str(REPOSITORY / "scripts/privacy/firewall.py"), cmd],
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            payload = json.loads(res.stdout)
            if cmd == "snapshot":
                self.assertIn("ufw", payload)
                self.assertIn("ports", payload)
                self.assertIn("security", payload)
                self.assertIn("apps", payload)
                self.assertIn("interfaces", payload)
                self.assertIn("logs", payload)
            elif cmd == "ports":
                self.assertIn("ports", payload)
            elif cmd == "logs":
                self.assertIn("logs", payload)

    def test_08_live_port_watch_detects_real_socket(self):
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            srv.bind(("127.0.0.1", 0))
            srv.listen(1)
            port = srv.getsockname()[1]
            res = subprocess.run(
                ["python3", str(REPOSITORY / "scripts/privacy/firewall.py"), "ports"],
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            ports = json.loads(res.stdout)["ports"]
            match = [p for p in ports if p["proto"] == "tcp" and p["localPort"] == port and p["isListening"]]
            self.assertTrue(match, f"Live socket on port {port} not detected in Port Watch")
            self.assertEqual(match[0]["exposure"], "loopback")
        finally:
            srv.close()


@unittest.skipUnless(shutil.which("qs"), "Quickshell is required")
class FirewallQmlTests(unittest.TestCase):
    def test_01_wip_flag_and_navigation_registration(self):
        wip = (REPOSITORY / "services/WipRegistry.qml").read_text()
        self.assertIn('"firewall": false', wip)
        pages = (REPOSITORY / "modules/ii/settings/SettingsPages.qml").read_text()
        self.assertIn('key: "firewall"', pages)
        self.assertIn('privacy/FirewallConfig.qml', pages)

    def test_02_firewall_service_and_page_offscreen(self):
        with tempfile.TemporaryDirectory(prefix="firewall-qml-") as directory:
            root = Path(directory)
            for name in ("modules", "scripts", "translations", "assets", "GlobalStates.qml"):
                os.symlink(REPOSITORY / name, root / name)

            services = root / "services"
            services.mkdir()
            for svc in (REPOSITORY / "services").iterdir():
                if svc.name != "Idle.qml":
                    os.symlink(svc, services / svc.name)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")

            config_home = root / "config"
            (config_home / "qssettings").mkdir(parents=True)
            (config_home / "niri/qssettings").mkdir(parents=True)
            (config_home / "qssettings/config.json").write_text("{}\n")
            (root / "state/quickshell").mkdir(parents=True)
            (root / "state/quickshell/states.json").write_text("{}\n")

            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.settings.pages.privacy

ShellRoot {
    ApplicationWindow {
        id: win
        visible: true
        width: 980
        height: 720

        FirewallConfig {
            id: fwPage
            anchors.fill: parent
        }

        FirewallRuleDialog {
            id: dlg
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: true
        onTriggered: {
            if (!Firewall.ready) return
            stop()

            if (WipRegistry.isWip("firewall"))
                console.error("ASSERTION_FAILED firewall still marked WIP")
            if (Firewall.buildCliPreview({ action: "deny", direction: "in", srcAddr: "10.0.0.5", dstPort: "22", proto: "tcp", comment: "Test" }, 0, true)
                !== "ufw prepend deny in from 10.0.0.5 to any port 22 proto tcp comment 'Test'")
                console.error("ASSERTION_FAILED buildCliPreview mismatch")
            if (!Firewall.isValidPortSpec("1714:1764") || Firewall.isValidPortSpec("9000:8000"))
                console.error("ASSERTION_FAILED port validator failed")
            if (!Firewall.isValidIpOrCidr("192.168.1.0/24") || Firewall.isValidIpOrCidr("999.1.1.1"))
                console.error("ASSERTION_FAILED IP validator failed")

            if (!fwPage.hasStagedChanges) {
                fwPage.applySecurityPreset("strict")
                if (!fwPage.hasStagedChanges && (Firewall.security ?? []).some(s => s.available && !s.enabled && s.strict))
                    console.error("ASSERTION_FAILED applySecurityPreset did not stage changes")
                fwPage.syncStagedFromService()
            }

            // Exercise quick IP validation without triggering pkexec
            fwPage.quickIpAddr = "invalid-ip"
            fwPage.submitQuickIpRule()
            if (fwPage.quickIpError === "")
                console.error("ASSERTION_FAILED quickIpError not set on invalid IP")
            fwPage.quickIpAddr = ""
            fwPage.quickIpError = ""

            // Exercise dialog modes and validation without triggering pkexec
            for (const mode of ["port", "ip", "app", "advanced"]) {
                dlg.openNew({ mode: mode })
                if (dlg.mode !== mode)
                    console.error("ASSERTION_FAILED dialog failed to open mode", mode)
            }
            dlg.openNew({ mode: "port", dstPort: "badport" })
            dlg.validateAndSubmit()
            if (dlg.validationError === "")
                console.error("ASSERTION_FAILED dialog did not reject invalid port")
            dlg.close()

            // Exercise filters, verdicts, staging, and dialog pre-fills
            fwPage.ruleSearch = "1714"
            fwPage.ruleFilter = "allow"
            fwPage.ruleFilter = "all"
            fwPage.ruleSearch = ""

            fwPage.stagedIncoming = "reject"
            if (!fwPage.hasStagedChanges || !fwPage.policiesChanged)
                console.error("ASSERTION_FAILED stagedIncoming did not mark policiesChanged")
            fwPage.syncStagedFromService()
            if (fwPage.hasStagedChanges)
                console.error("ASSERTION_FAILED syncStagedFromService did not clear staged changes")

            fwPage.portViewMode = "connections"
            fwPage.portProtoFilter = "tcp"
            fwPage.portExposureFilter = "loopback"
            fwPage.portViewMode = "listening"
            fwPage.portProtoFilter = "all"
            fwPage.portExposureFilter = "all"

            fwPage.appSearch = "KDE"
            fwPage.appOnlyConfigured = true
            fwPage.appOnlyConfigured = false
            fwPage.appSearch = ""

            fwPage.logFilter = "block"
            fwPage.logFilter = "allow"
            fwPage.logFilter = "all"

            if (fwPage.verdictLabel("allowed_scoped", 2).indexOf("#2") < 0)
                console.error("ASSERTION_FAILED verdictLabel allowed_scoped formatting")

            fwPage.goTo("Port watch")
            fwPage.goTo("Security and hardening")

            // Exercise live user-owned process kill via Firewall.killProcess
            const targetPid = Number(Quickshell.env("END4_TEST_KILL_PID") || "0")
            if (targetPid > 1) {
                if (!Firewall.killProcess(targetPid, false)) {
                    console.error("ASSERTION_FAILED Firewall.killProcess returned false")
                    Qt.quit()
                } else {
                    quitDelay.start()
                }
            } else {
                console.log("FIREWALL_QML_DONE", "rules=" + (Firewall.ufw.rules ?? []).length, "ports=" + (Firewall.ports ?? []).length)
                Qt.quit()
            }
        }
    }

    Timer {
        id: quitDelay
        interval: 400
        onTriggered: {
            console.log("FIREWALL_QML_DONE", "rules=" + (Firewall.ufw.rules ?? []).length, "ports=" + (Firewall.ports ?? []).length)
            Qt.quit()
        }
    }

    Timer {
        interval: 8000
        running: true
        onTriggered: {
            console.error("ASSERTION_FAILED timeout waiting for Firewall.ready")
            Qt.quit()
        }
    }
}
''')

            child = subprocess.Popen(["sleep", "30"])
            try:
                env = dict(
                    os.environ,
                    QT_QPA_PLATFORM="offscreen",
                    QT_NO_XDG_DESKTOP_PORTAL="1",
                    XDG_CONFIG_HOME=str(config_home),
                    XDG_CACHE_HOME=str(root / "cache"),
                    XDG_STATE_HOME=str(root / "state"),
                    END4_TEST_KILL_PID=str(child.pid),
                )
                res = subprocess.run(["qs", "-p", str(root)], env=env, capture_output=True, text=True, timeout=15)
                output = res.stdout + res.stderr
                self.assertEqual(res.returncode, 0, output)
                self.assertIn("FIREWALL_QML_DONE", output, output)
                for err in ("ASSERTION_FAILED", "TypeError", "ReferenceError", "Error loading configuration", "Unable to assign"):
                    self.assertNotIn(err, output, output)
                rc = child.wait(timeout=5)
                self.assertNotEqual(rc, 0)
            finally:
                if child.poll() is None:
                    child.kill()
                    child.wait()

    def test_03_polkit_dialog_dynamic_height(self):
        with tempfile.TemporaryDirectory(prefix="polkit-qml-") as directory:
            root = Path(directory)
            for name in ("modules", "assets", "translations", "GlobalStates.qml"):
                os.symlink(REPOSITORY / name, root / name)

            services = root / "services"
            services.mkdir()
            for svc in (REPOSITORY / "services").iterdir():
                if svc.name not in ("Idle.qml", "PolkitService.qml"):
                    os.symlink(svc, services / svc.name)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")
            (services / "PolkitService.qml").write_text('''pragma Singleton
import QtQuick
import Quickshell
Singleton {
    property bool active: true
    property var flow: null
    property bool interactionAvailable: true
    property string cleanMessage: "Short message"
    property string cleanPrompt: "Password"
    function cancel() {}
    function submit(text) {}
}
''')

            config_home = root / "config"
            (config_home / "qssettings").mkdir(parents=True)
            (config_home / "niri/qssettings").mkdir(parents=True)
            (config_home / "qssettings/config.json").write_text("{}\n")
            (root / "state/quickshell").mkdir(parents=True)
            (root / "state/quickshell/states.json").write_text("{}\n")

            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.modules.ii.polkit

ShellRoot {
    ApplicationWindow {
        visible: true
        width: 1280
        height: 800
        PolkitContent {
            id: polkit
            anchors.fill: parent
        }
    }
    Timer {
        interval: 250
        running: true
        onTriggered: {
            PolkitService.cleanMessage = "Authentication is needed to run '/usr/bin/python3 /home/sabamdarif/.config/quickshell/end4-pC/scripts/privacy/firewall.py --apply-json {\\"actions\\":[{\\"op\\":\\"delete_rule\\",\\"number\\":2,\\"expectedTuple\\":\\"### tuple ### allow tcp 8443 0.0.0.0/0 any 192.168.0.0/24 in comment=4c616243617374204854545053\\"}]}' as the super user"
            checkTimer.start()
        }
    }
    Timer {
        id: checkTimer
        interval: 450
        onTriggered: {
            const dlg = polkit.children.find(c => c.backgroundWidth !== undefined)
            const bg = dlg.children.find(c => c.radius !== undefined && c.implicitWidth === 450)
            const col = bg.children.find(c => c.spacing === 16)
            if (col.implicitHeight + bg.radius * 2 > bg.height + 1) {
                console.error("ASSERTION_FAILED polkit dialog overflow", col.implicitHeight + bg.radius * 2, ">", bg.height)
            }
            console.log("POLKIT_HEIGHT_OK", bg.height, col.implicitHeight)
            Qt.quit()
        }
    }
}
''')
            env = dict(
                os.environ,
                QT_QPA_PLATFORM="offscreen",
                QT_NO_XDG_DESKTOP_PORTAL="1",
                XDG_CONFIG_HOME=str(config_home),
                XDG_CACHE_HOME=str(root / "cache"),
                XDG_STATE_HOME=str(root / "state"),
            )
            res = subprocess.run(["qs", "-p", str(root)], env=env, capture_output=True, text=True, timeout=15)
            output = res.stdout + res.stderr
            self.assertEqual(res.returncode, 0, output)
            self.assertIn("POLKIT_HEIGHT_OK", output, output)
            self.assertNotIn("ASSERTION_FAILED", output, output)

    def test_04_toolbar_textfield_clear_button(self):
        with tempfile.TemporaryDirectory(prefix="ttf-qml-") as directory:
            root = Path(directory)
            for name in ("modules", "assets", "translations", "GlobalStates.qml"):
                os.symlink(REPOSITORY / name, root / name)
            services = root / "services"
            services.mkdir()
            for svc in (REPOSITORY / "services").iterdir():
                if svc.name != "Idle.qml":
                    os.symlink(svc, services / svc.name)
            (services / "Idle.qml").write_text("pragma Singleton\nimport Quickshell\nSingleton {}\n")

            config_home = root / "config"
            (config_home / "qssettings").mkdir(parents=True)
            (config_home / "niri/qssettings").mkdir(parents=True)
            (config_home / "qssettings/config.json").write_text("{}\n")
            (root / "state/quickshell").mkdir(parents=True)
            (root / "state/quickshell/states.json").write_text("{}\n")

            (root / "shell.qml").write_text('''import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common.widgets

ShellRoot {
    ApplicationWindow {
        id: win
        visible: true
        width: 480
        height: 120
        property string query: "labcast"
        property bool clearedEmitted: false

        ToolbarTextField {
            id: field
            anchors.centerIn: parent
            width: 360
            height: 40
            leadingIcon: "search"
            clearable: true
            text: win.query
            onTextEdited: win.query = text
            onCleared: {
                win.query = ""
                win.clearedEmitted = true
            }
        }

        Timer {
            interval: 150
            running: true
            onTriggered: {
                const btn = field.children.find(c => c.objectName === "toolbarTextFieldClearButton")
                if (!btn) console.error("ASSERTION_FAILED clearButton must be direct child of ToolbarTextField above background")
                if (btn && btn.z < 2) console.error("ASSERTION_FAILED clearButton z must sit above TextField")
                if (btn && !btn.visible) console.error("ASSERTION_FAILED clearButton not visible when text non-empty")
                if (btn) btn.click()
                if (field.text !== "" || win.query !== "" || !win.clearedEmitted)
                    console.error("ASSERTION_FAILED clearButton click did not clear text/query")
                console.log("CLEAR_BUTTON_OK")
                Qt.quit()
            }
        }
    }
}
''')
            env = dict(
                os.environ,
                QT_QPA_PLATFORM="offscreen",
                QT_NO_XDG_DESKTOP_PORTAL="1",
                XDG_CONFIG_HOME=str(config_home),
                XDG_CACHE_HOME=str(root / "cache"),
                XDG_STATE_HOME=str(root / "state"),
            )
            res = subprocess.run(["qs", "-p", str(root)], env=env, capture_output=True, text=True, timeout=15)
            output = res.stdout + res.stderr
            self.assertEqual(res.returncode, 0, output)
            self.assertIn("CLEAR_BUTTON_OK", output, output)
            self.assertNotIn("ASSERTION_FAILED", output, output)


if __name__ == "__main__":
    unittest.main()
