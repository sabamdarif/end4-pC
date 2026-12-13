#!/usr/bin/env python3
"""UFW, IP/subnet, Port Watch, security sysctl, app profile, and log helper."""

from __future__ import annotations

import argparse
import configparser
import dataclasses
import datetime as dt
import ipaddress
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any


VALID_ACTIONS = ("allow", "deny", "reject", "limit")
VALID_DIRECTIONS = ("in", "out", "route")
VALID_PROTOCOLS = ("any", "tcp", "udp")
VALID_LOG_MODES = ("", "log", "log-all")
VALID_POLICIES = ("allow", "deny", "reject")
VALID_LOG_LEVELS = ("off", "low", "medium", "high", "full")
IFACE_RE = re.compile(r"^[a-zA-Z0-9_.:-]{1,15}$")
PORT_RE = re.compile(r"^\d{1,5}(:\d{1,5})?$")
APP_NAME_RE = re.compile(r"^[a-zA-Z0-9 ._+:-]{1,64}$")
SS_USERS_RE = re.compile(r'users:\(\("([^"]+)",pid=(\d+)')
UFW_ACTION_TAG_RE = re.compile(r"\[UFW ([^\]]+)\]")
UFW_KV_RE = re.compile(r"\b(IN|OUT|SRC|DST|PROTO|SPT|DPT)=([^\s]*)")

MANAGED_SYSCTL_HEADER = "# Managed by end4-pC Firewall settings\n"


@dataclasses.dataclass(frozen=True)
class SecurityControl:
    id: str
    title: str
    description: str
    category: str
    keys: tuple[str, ...]
    on_value: str
    off_value: str
    recommended: bool
    strict: bool
    ufw_sysctl: bool
    enabled_check: str = "equal_on"
    warning: str = ""


SECURITY_CONTROLS: tuple[SecurityControl, ...] = (
    SecurityControl(
        id="stealth_ping",
        title="Stealth mode (ignore ICMP ping)",
        description="Ignore incoming ICMP echo requests so the host does not reply to ping probes",
        category="network",
        keys=("net.ipv4.icmp_echo_ignore_all",),
        on_value="1",
        off_value="0",
        recommended=False,
        strict=True,
        ufw_sysctl=True,
    ),
    SecurityControl(
        id="syn_cookies",
        title="SYN flood protection",
        description="Enable TCP SYN cookies to protect against SYN flood exhaustion",
        category="network",
        keys=("net.ipv4.tcp_syncookies",),
        on_value="1",
        off_value="0",
        recommended=True,
        strict=True,
        ufw_sysctl=True,
    ),
    SecurityControl(
        id="rp_filter",
        title="Anti-spoofing reverse path filter",
        description="Verify source packet routes to block spoofed IP addresses",
        category="network",
        keys=("net.ipv4.conf.all.rp_filter", "net.ipv4.conf.default.rp_filter"),
        on_value="1",
        off_value="0",
        recommended=True,
        strict=True,
        ufw_sysctl=True,
    ),
    SecurityControl(
        id="block_icmp_redirects",
        title="Block ICMP redirects",
        description="Reject ICMP redirect messages to mitigate route-poisoning MITM attacks",
        category="network",
        keys=(
            "net.ipv4.conf.all.accept_redirects",
            "net.ipv4.conf.default.accept_redirects",
            "net.ipv6.conf.all.accept_redirects",
            "net.ipv6.conf.default.accept_redirects",
        ),
        on_value="0",
        off_value="1",
        recommended=True,
        strict=True,
        ufw_sysctl=True,
    ),
    SecurityControl(
        id="ignore_broadcast_pings",
        title="Ignore broadcast pings",
        description="Drop ICMP echo broadcasts to prevent Smurf amplification attacks",
        category="network",
        keys=("net.ipv4.icmp_echo_ignore_broadcasts",),
        on_value="1",
        off_value="0",
        recommended=True,
        strict=True,
        ufw_sysctl=True,
    ),
    SecurityControl(
        id="disable_source_route",
        title="Disable IP source routing",
        description="Reject source-routed packets that can bypass normal routing controls",
        category="network",
        keys=(
            "net.ipv4.conf.all.accept_source_route",
            "net.ipv4.conf.default.accept_source_route",
            "net.ipv6.conf.all.accept_source_route",
            "net.ipv6.conf.default.accept_source_route",
        ),
        on_value="0",
        off_value="1",
        recommended=True,
        strict=True,
        ufw_sysctl=True,
    ),
    SecurityControl(
        id="disable_ip_forward",
        title="Disable IP forwarding",
        description="Prevent forwarding packets across interfaces when not acting as a router",
        category="network",
        keys=("net.ipv4.ip_forward",),
        on_value="0",
        off_value="1",
        recommended=True,
        strict=True,
        ufw_sysctl=True,
        warning="Containers (Docker/Podman), VPN exit nodes, and VMs with NAT may require IP forwarding enabled.",
    ),
    SecurityControl(
        id="log_martians",
        title="Log martian packets",
        description="Log packets arriving with impossible or spoofed source addresses",
        category="network",
        keys=("net.ipv4.conf.all.log_martians", "net.ipv4.conf.default.log_martians"),
        on_value="1",
        off_value="0",
        recommended=False,
        strict=True,
        ufw_sysctl=True,
    ),
    SecurityControl(
        id="dmesg_restrict",
        title="Restrict kernel log access (dmesg)",
        description="Require privileges to read kernel ring buffer messages",
        category="kernel",
        keys=("kernel.dmesg_restrict",),
        on_value="1",
        off_value="0",
        recommended=True,
        strict=True,
        ufw_sysctl=False,
    ),
    SecurityControl(
        id="kptr_restrict",
        title="Hide kernel pointers",
        description="Mask kernel memory addresses exposed through /proc interfaces",
        category="kernel",
        keys=("kernel.kptr_restrict",),
        on_value="2",
        off_value="0",
        recommended=True,
        strict=True,
        ufw_sysctl=False,
        enabled_check="nonzero",
    ),
    SecurityControl(
        id="unprivileged_bpf_disabled",
        title="Restrict unprivileged eBPF",
        description="Prevent unprivileged users from loading eBPF programs",
        category="kernel",
        keys=("kernel.unprivileged_bpf_disabled",),
        on_value="1",
        off_value="0",
        recommended=True,
        strict=True,
        ufw_sysctl=False,
        enabled_check="nonzero",
        warning="If the kernel value is 2, disabling it only takes effect after reboot.",
    ),
)

SECURITY_BY_ID = {c.id: c for c in SECURITY_CONTROLS}


@dataclasses.dataclass
class FirewallPaths:
    etc_ufw: Path = dataclasses.field(default_factory=lambda: Path(os.environ.get("END4_UFW_DIR", "/etc/ufw")))
    default_ufw: Path = dataclasses.field(default_factory=lambda: Path(os.environ.get("END4_DEFAULT_UFW", "/etc/default/ufw")))
    sysctl_dropin: Path = dataclasses.field(
        default_factory=lambda: Path(os.environ.get("END4_SYSCTL_DROPIN", "/etc/sysctl.d/99-end4-firewall.conf"))
    )
    proc_sys: Path = dataclasses.field(default_factory=lambda: Path(os.environ.get("END4_PROC_SYS", "/proc/sys")))
    ufw_bin: str = dataclasses.field(default_factory=lambda: os.environ.get("END4_UFW_BIN", "ufw"))
    sysctl_bin: str = dataclasses.field(default_factory=lambda: os.environ.get("END4_SYSCTL_BIN", "sysctl"))
    ss_bin: str = dataclasses.field(default_factory=lambda: os.environ.get("END4_SS_BIN", "ss"))
    ip_bin: str = dataclasses.field(default_factory=lambda: os.environ.get("END4_IP_BIN", "ip"))
    systemctl_bin: str = dataclasses.field(default_factory=lambda: os.environ.get("END4_SYSTEMCTL_BIN", "systemctl"))
    journalctl_bin: str = dataclasses.field(default_factory=lambda: os.environ.get("END4_JOURNALCTL_BIN", "journalctl"))


def atomic_write(path: Path, content: str, mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def sanitize_comment(raw: Any) -> str:
    text = str(raw or "").strip()
    text = "".join(ch for ch in text if ch >= " " and ch != "\x7f" and ch != "'")
    return text[:120]


def validate_port_spec(port: Any) -> str:
    text = str(port or "").strip().lower()
    if text in ("", "any"):
        return ""
    if not PORT_RE.match(text):
        raise ValueError(f"Invalid port or range: {port}")
    if ":" in text:
        start_s, end_s = text.split(":", 1)
        start, end = int(start_s), int(end_s)
        if start < 1 or end > 65535 or start >= end:
            raise ValueError(f"Invalid port range (must be 1..65535 with start < end): {port}")
        return f"{start}:{end}"
    num = int(text)
    if num < 1 or num > 65535:
        raise ValueError(f"Port must be between 1 and 65535: {port}")
    return str(num)


def validate_ip_or_any(addr: Any) -> tuple[str, int | None]:
    text = str(addr or "").strip()
    if text == "" or text.lower() == "any":
        return "any", None
    net = ipaddress.ip_network(text, strict=False)
    if "/" in text:
        return str(net), net.version
    return str(net.network_address), net.version


def validate_interface(iface: Any) -> str:
    text = str(iface or "").strip()
    if text == "" or text.lower() == "any":
        return ""
    if not IFACE_RE.match(text):
        raise ValueError(f"Invalid interface name: {iface}")
    return text


def validate_app_name(app: Any) -> str:
    text = str(app or "").strip()
    if not text or not APP_NAME_RE.match(text):
        raise ValueError(f"Invalid application profile name: {app}")
    return text


def normalize_ufw_policy(value: str) -> str:
    val = value.strip().strip('"').strip("'").lower()
    mapping = {
        "accept": "allow",
        "allow": "allow",
        "drop": "deny",
        "deny": "deny",
        "reject": "reject",
    }
    return mapping.get(val, "deny")


def decode_ufw_comment(hex_str: str) -> str:
    text = hex_str.strip()
    if not text:
        return ""
    try:
        return bytes.fromhex(text).decode("utf-8", errors="replace")
    except ValueError:
        return text


def parse_kv_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.is_file():
        return values
    for raw_line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        values[key.strip()] = val.strip().strip('"').strip("'")
    return values


def format_rule_summary(rule: dict[str, Any]) -> str:
    action = rule["action"].upper()
    if rule["route"]:
        action = f"ROUTE {action}"
    target = rule["dapp"] or (
        "Any" if rule["dstPort"] == "any" else f"{rule['dstPort']}/{rule['proto'].upper()}" if rule["proto"] != "any" else rule["dstPort"]
    )
    parts = [action, target]
    if rule["srcAddr"] not in ("any", "0.0.0.0/0", "::/0"):
        parts.append(f"from {rule['srcAddr']}")
    if rule["dstAddr"] not in ("any", "0.0.0.0/0", "::/0"):
        parts.append(f"to {rule['dstAddr']}")
    if rule["inIface"]:
        parts.append(f"on {rule['inIface']}")
    if rule["outIface"]:
        parts.append(f"out {rule['outIface']}")
    return " ".join(parts)


def parse_tuple_line(line: str, v6: bool, number: int) -> dict[str, Any] | None:
    raw_line = line.strip()
    if not raw_line.startswith("### tuple ###"):
        return None
    comment = ""
    body = raw_line
    if " comment=" in raw_line:
        body, comment_hex = raw_line.split(" comment=", 1)
        comment = decode_ufw_comment(comment_hex)

    tupl = re.sub(r"^### tuple ###\s*", "", body).strip()
    tokens = re.split(r"\s+", tupl)
    if len(tokens) < 6 or len(tokens) > 9:
        return None

    action_token = tokens[0]
    route = False
    if ":" in action_token:
        prefix, action_token = action_token.split(":", 1)
        route = prefix == "route"

    log_mode = ""
    if action_token.endswith("_log-all"):
        log_mode = "log-all"
        action = action_token[: -len("_log-all")]
    elif action_token.endswith("_log"):
        log_mode = "log"
        action = action_token[: -len("_log")]
    else:
        action = action_token

    proto = tokens[1]
    dst_port = tokens[2]
    dst_addr = tokens[3]
    src_port = tokens[4]
    src_addr = tokens[5]
    dapp = ""
    sapp = ""
    if len(tokens) >= 8:
        if tokens[6] != "-":
            dapp = tokens[6].replace("%20", " ")
        if tokens[7] != "-":
            sapp = tokens[7].replace("%20", " ")

    direction = "in"
    in_iface = ""
    out_iface = ""
    if len(tokens) in (7, 9):
        tail = tokens[-1]
        direction = tail.split("_", 1)[0]
        if "_" in tail:
            if "!" in tail:
                left, right = tail.split("!", 1)
                if left.startswith("in_"):
                    in_iface = left.split("_", 1)[1]
                if right.startswith("out_"):
                    out_iface = right.split("_", 1)[1]
            elif tail.startswith("in_"):
                in_iface = tail.split("_", 1)[1]
            elif tail.startswith("out_"):
                out_iface = tail.split("_", 1)[1]

    if route:
        direction = "route"

    any_addrs = {"any", "0.0.0.0/0", "::/0"}
    is_ip_rule = (src_addr not in any_addrs) or (dst_addr not in any_addrs)

    parsed = {
        "number": number,
        "rawTuple": raw_line,
        "v6": v6,
        "action": action,
        "route": route,
        "logMode": log_mode,
        "direction": direction,
        "proto": proto,
        "dstPort": dst_port,
        "dstAddr": dst_addr,
        "srcPort": src_port,
        "srcAddr": src_addr,
        "dapp": dapp,
        "sapp": sapp,
        "inIface": in_iface,
        "outIface": out_iface,
        "comment": comment,
        "isIpRule": is_ip_rule,
    }
    parsed["summary"] = format_rule_summary(parsed)
    return parsed


def build_ufw_rule_args(spec: dict[str, Any], insert_pos: int | None = None, prepend: bool = False) -> list[str]:
    action = str(spec.get("action", "allow")).strip().lower()
    if action not in VALID_ACTIONS:
        raise ValueError(f"Unsupported rule action: {action}")

    direction = str(spec.get("direction", "in")).strip().lower()
    if direction not in VALID_DIRECTIONS:
        raise ValueError(f"Unsupported direction: {direction}")

    log_mode = str(spec.get("logMode", "")).strip().lower()
    if log_mode not in VALID_LOG_MODES:
        raise ValueError(f"Unsupported log mode: {log_mode}")

    in_iface = validate_interface(spec.get("inIface", ""))
    out_iface = validate_interface(spec.get("outIface", ""))
    src_addr, src_ver = validate_ip_or_any(spec.get("srcAddr", "any"))
    dst_addr, dst_ver = validate_ip_or_any(spec.get("dstAddr", "any"))
    if src_ver and dst_ver and src_ver != dst_ver:
        raise ValueError("Source and destination addresses must use the same IP family")

    comment = sanitize_comment(spec.get("comment", ""))
    app = str(spec.get("app", "")).strip()

    args: list[str] = []
    if direction == "route":
        args.append("route")
        if insert_pos is not None:
            if insert_pos < 1:
                raise ValueError("Insert position must be >= 1")
            args.extend(["insert", str(insert_pos)])
        elif prepend:
            args.append("prepend")
        args.append(action)
        if in_iface:
            args.extend(["in", "on", in_iface])
        if out_iface:
            args.extend(["out", "on", out_iface])
    else:
        if prepend:
            args.append("prepend")
        elif insert_pos is not None:
            if insert_pos < 1:
                raise ValueError("Insert position must be >= 1")
            args.extend(["insert", str(insert_pos)])
        args.append(action)
        args.append(direction)
        iface = in_iface if direction == "in" else out_iface or in_iface
        if iface:
            args.extend(["on", iface])

    if log_mode:
        args.append(log_mode)

    if app:
        app_name = validate_app_name(app)
        has_iface = bool(in_iface or out_iface)
        if src_addr == "any" and dst_addr == "any" and not has_iface:
            args.append(app_name)
        else:
            args.extend(["from", src_addr, "to", dst_addr, "app", app_name])
    else:
        proto = str(spec.get("proto", "any")).strip().lower()
        if proto not in VALID_PROTOCOLS:
            raise ValueError(f"Unsupported protocol: {proto}")
        dst_port = validate_port_spec(spec.get("dstPort", ""))
        src_port = validate_port_spec(spec.get("srcPort", ""))
        has_iface = bool(in_iface or out_iface)

        if src_addr == "any" and dst_addr == "any" and not src_port and not has_iface and dst_port:
            args.append(f"{dst_port}/{proto}" if proto != "any" else dst_port)
        else:
            args.extend(["from", src_addr])
            if src_port:
                args.extend(["port", src_port])
            args.extend(["to", dst_addr])
            if dst_port:
                args.extend(["port", dst_port])
            if proto != "any":
                args.extend(["proto", proto])
            elif (dst_port or src_port) and (":" in dst_port or ":" in src_port):
                raise ValueError("Port ranges require TCP or UDP protocol")

    if comment:
        args.extend(["comment", comment])
    return args


def split_host_port(endpoint: str) -> tuple[str, str, int, str]:
    text = endpoint.strip()
    if text.startswith("["):
        end_bracket = text.find("]")
        if end_bracket != -1:
            addr_part = text[1:end_bracket]
            rest = text[end_bracket + 1 :]
            port_part = rest[1:] if rest.startswith(":") else "*"
        else:
            addr_part, port_part = text, "*"
    else:
        idx = text.rfind(":")
        if idx != -1:
            addr_part, port_part = text[:idx], text[idx + 1 :]
        else:
            addr_part, port_part = text, "*"

    iface = ""
    if "%" in addr_part:
        addr_part, iface = addr_part.split("%", 1)

    port_num = int(port_part) if port_part.isdigit() else 0
    family = "ipv6" if (":" in addr_part or addr_part == "*") else "ipv4"
    return addr_part, iface, port_num, family


def classify_exposure(addr: str) -> str:
    low = addr.lower()
    if low in ("0.0.0.0", "*", "::"):
        return "exposed"
    if low.startswith("127.") or low == "::1" or low.startswith("::ffff:127."):
        return "loopback"
    return "interface"


def port_in_spec(port: int, spec: str) -> bool:
    if spec == "any":
        return True
    for chunk in spec.split(","):
        chunk = chunk.strip()
        if ":" in chunk:
            lo_s, hi_s = chunk.split(":", 1)
            if lo_s.isdigit() and hi_s.isdigit() and int(lo_s) <= port <= int(hi_s):
                return True
        elif chunk.isdigit() and int(chunk) == port:
            return True
    return False


def match_socket_ufw(
    proto: str,
    port: int,
    exposure: str,
    family: str,
    ufw_enabled: bool,
    default_incoming: str,
    rules: list[dict[str, Any]],
) -> tuple[str, int]:
    if not ufw_enabled:
        return "inactive", 0
    if exposure == "loopback":
        return "loopback", 0
    if port <= 0:
        return f"default_{default_incoming}", 0

    for rule in rules:
        if rule["route"] or rule["direction"] != "in":
            continue
        # Dual-stack wildcard sockets (*) can match v4 or v6 rules, otherwise match family when clear.
        if family == "ipv4" and rule["v6"]:
            continue
        if rule["proto"] not in ("any", proto):
            continue
        if not port_in_spec(port, rule["dstPort"]):
            continue
        is_any_src = rule["srcAddr"] in ("any", "0.0.0.0/0", "::/0")
        if rule["action"] in ("deny", "reject") and not is_any_src:
            continue
        action_map = {
            "allow": "allowed_scoped" if not is_any_src else "allowed",
            "limit": "limited",
            "deny": "denied",
            "reject": "rejected",
        }
        return action_map.get(rule["action"], rule["action"]), rule["number"]

    return f"default_{default_incoming}", 0


class FirewallManager:
    def __init__(self, paths: FirewallPaths | None = None):
        self.paths = paths or FirewallPaths()

    def _which(self, binary: str) -> bool:
        return bool(shutil.which(binary)) or Path(binary).is_file()

    def _run(self, cmd: list[str], timeout: int = 10) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            env=dict(os.environ, LANG="C", LC_ALL="C"),
        )

    def read_tools(self) -> dict[str, bool]:
        return {
            "ufw": self._which(self.paths.ufw_bin),
            "ss": self._which(self.paths.ss_bin),
            "ip": self._which(self.paths.ip_bin),
            "sysctl": self._which(self.paths.sysctl_bin),
            "systemctl": self._which(self.paths.systemctl_bin),
            "journalctl": self._which(self.paths.journalctl_bin),
        }

    def read_ufw_state(self) -> dict[str, Any]:
        conf = parse_kv_file(self.paths.etc_ufw / "ufw.conf")
        defaults = parse_kv_file(self.paths.default_ufw)

        enabled = conf.get("ENABLED", "no").lower() == "yes"
        log_level = conf.get("LOGLEVEL", "low").lower()
        if log_level not in VALID_LOG_LEVELS:
            log_level = "low"
        ipv6 = defaults.get("IPV6", "yes").lower() == "yes"
        default_in = normalize_ufw_policy(defaults.get("DEFAULT_INPUT_POLICY", "DROP"))
        default_out = normalize_ufw_policy(defaults.get("DEFAULT_OUTPUT_POLICY", "ACCEPT"))
        default_fwd = normalize_ufw_policy(defaults.get("DEFAULT_FORWARD_POLICY", "DROP"))

        service_active = False
        service_enabled = False
        if self._which(self.paths.systemctl_bin):
            res_active = self._run([self.paths.systemctl_bin, "is-active", "ufw"])
            service_active = res_active.stdout.strip() == "active"
            res_enabled = self._run([self.paths.systemctl_bin, "is-enabled", "ufw"])
            service_enabled = res_enabled.stdout.strip() in ("enabled", "static")

        rules: list[dict[str, Any]] = []
        rule_number = 1
        rule_files = [(self.paths.etc_ufw / "user.rules", False)]
        if ipv6:
            rule_files.append((self.paths.etc_ufw / "user6.rules", True))

        for path, is_v6 in rule_files:
            if not path.is_file():
                continue
            for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
                parsed = parse_tuple_line(line, is_v6, rule_number)
                if parsed is not None:
                    rules.append(parsed)
                    rule_number += 1

        return {
            "installed": self._which(self.paths.ufw_bin),
            "enabled": enabled,
            "serviceActive": service_active,
            "serviceEnabled": service_enabled,
            "logLevel": log_level,
            "ipv6": ipv6,
            "defaultIncoming": default_in,
            "defaultOutgoing": default_out,
            "defaultForward": default_fwd,
            "rules": rules,
        }

    def read_app_profiles(self, active_rules: list[dict[str, Any]] | None = None) -> list[dict[str, Any]]:
        apps_dir = self.paths.etc_ufw / "applications.d"
        if not apps_dir.is_dir():
            return []
        active_dapps = {r["dapp"] for r in (active_rules or []) if r.get("dapp")}
        profiles: list[dict[str, Any]] = []
        for entry in sorted(apps_dir.iterdir()):
            if not entry.is_file():
                continue
            parser = configparser.ConfigParser(interpolation=None)
            try:
                parser.read(entry, encoding="utf-8")
            except configparser.Error:
                continue
            for section in parser.sections():
                title = parser.get(section, "title", fallback=section).strip()
                desc = parser.get(section, "description", fallback="").strip()
                ports = parser.get(section, "ports", fallback="").strip()
                profiles.append({
                    "name": section,
                    "title": title,
                    "description": desc,
                    "ports": ports,
                    "file": entry.name,
                    "hasRule": section in active_dapps,
                })
        profiles.sort(key=lambda item: item["name"].lower())
        return profiles

    def read_interfaces(self) -> dict[str, Any]:
        interfaces: list[dict[str, Any]] = []
        default_gateway = ""
        default_iface = ""
        if not self._which(self.paths.ip_bin):
            return {"interfaces": interfaces, "defaultGateway": default_gateway, "defaultInterface": default_iface}

        res_addr = self._run([self.paths.ip_bin, "-j", "-br", "addr"])
        if res_addr.returncode == 0 and res_addr.stdout.strip():
            try:
                raw_ifaces = json.loads(res_addr.stdout)
            except json.JSONDecodeError:
                raw_ifaces = []
            for item in raw_ifaces:
                name = str(item.get("ifname", ""))
                state = str(item.get("operstate", ""))
                ipv4: list[str] = []
                ipv6: list[str] = []
                subnets: list[str] = []
                for addr in item.get("addr_info", []):
                    local = addr.get("local", "")
                    prefix = addr.get("prefixlen")
                    if not local or prefix is None:
                        continue
                    try:
                        iface_ip = ipaddress.ip_interface(f"{local}/{prefix}")
                    except ValueError:
                        continue
                    if iface_ip.version == 4:
                        ipv4.append(f"{local}/{prefix}")
                        if name != "lo":
                            subnet = str(iface_ip.network)
                            if subnet not in subnets:
                                subnets.append(subnet)
                    else:
                        ipv6.append(f"{local}/{prefix}")
                interfaces.append({
                    "name": name,
                    "state": state,
                    "ipv4": ipv4,
                    "ipv6": ipv6,
                    "subnets": subnets,
                })

        res_route = self._run([self.paths.ip_bin, "-j", "route"])
        if res_route.returncode == 0 and res_route.stdout.strip():
            try:
                routes = json.loads(res_route.stdout)
            except json.JSONDecodeError:
                routes = []
            for route in routes:
                if route.get("dst") == "default":
                    default_gateway = str(route.get("gateway", ""))
                    default_iface = str(route.get("dev", ""))
                    break

        return {
            "interfaces": interfaces,
            "defaultGateway": default_gateway,
            "defaultInterface": default_iface,
        }

    def read_ports(self, ufw_state: dict[str, Any] | None = None) -> list[dict[str, Any]]:
        if ufw_state is None:
            ufw_state = self.read_ufw_state()
        if not self._which(self.paths.ss_bin):
            return []
        res = self._run([self.paths.ss_bin, "-tunapH"])
        if res.returncode != 0:
            return []

        sockets: list[dict[str, Any]] = []
        for raw_line in res.stdout.splitlines():
            line = raw_line.strip()
            if not line:
                continue
            parts = line.split(None, 6)
            if len(parts) < 6:
                continue
            proto = parts[0].lower()
            state = parts[1].upper()
            local_ep = parts[4]
            peer_ep = parts[5]
            extra = parts[6] if len(parts) > 6 else ""

            local_addr, local_iface, local_port, family = split_host_port(local_ep)
            peer_addr, _, peer_port, _ = split_host_port(peer_ep)
            exposure = classify_exposure(local_addr)

            is_listening = (proto.startswith("tcp") and state == "LISTEN") or (
                proto.startswith("udp") and state == "UNCONN" and peer_addr in ("*", "0.0.0.0", "::") and peer_port == 0
            )

            process = ""
            pid = 0
            match = SS_USERS_RE.search(extra)
            if match:
                process = match.group(1)
                pid = int(match.group(2))

            verdict, rule_num = (
                match_socket_ufw(
                    "tcp" if proto.startswith("tcp") else "udp",
                    local_port,
                    exposure,
                    family,
                    ufw_state["enabled"],
                    ufw_state["defaultIncoming"],
                    ufw_state["rules"],
                )
                if is_listening
                else ("established", 0)
            )

            sockets.append({
                "proto": "tcp" if proto.startswith("tcp") else "udp",
                "state": state,
                "isListening": is_listening,
                "localAddr": local_addr,
                "localPort": local_port,
                "localEndpoint": local_ep,
                "iface": local_iface,
                "peerAddr": peer_addr,
                "peerPort": peer_port,
                "peerEndpoint": peer_ep,
                "family": family,
                "exposure": exposure,
                "process": process,
                "pid": pid,
                "ufwVerdict": verdict,
                "ufwRuleNumber": rule_num,
            })

        sockets.sort(key=lambda s: (0 if s["isListening"] else 1, s["localPort"], s["proto"], s["localAddr"]))
        return sockets

    def _read_sysctl_key(self, key: str) -> str | None:
        proc_path = self.paths.proc_sys / key.replace(".", "/")
        if proc_path.is_file():
            try:
                return proc_path.read_text(encoding="utf-8", errors="replace").strip()
            except OSError:
                pass
        if self._which(self.paths.sysctl_bin):
            res = self._run([self.paths.sysctl_bin, "-n", key])
            if res.returncode == 0:
                return res.stdout.strip()
        return None

    def read_security(self) -> list[dict[str, Any]]:
        items: list[dict[str, Any]] = []
        for ctrl in SECURITY_CONTROLS:
            raw_val = self._read_sysctl_key(ctrl.keys[0])
            available = raw_val is not None
            if not available:
                enabled = False
            elif ctrl.enabled_check == "nonzero":
                enabled = raw_val != "0"
            else:
                enabled = raw_val == ctrl.on_value
            items.append({
                "id": ctrl.id,
                "title": ctrl.title,
                "description": ctrl.description,
                "category": ctrl.category,
                "sysctlKey": ctrl.keys[0],
                "available": available,
                "rawValue": raw_val or "",
                "enabled": enabled,
                "recommended": ctrl.recommended,
                "strict": ctrl.strict,
                "lockedUntilReboot": ctrl.id == "unprivileged_bpf_disabled" and raw_val == "2",
                "warning": ctrl.warning,
            })
        return items

    def read_logs(self, limit: int = 80) -> dict[str, Any]:
        if not self._which(self.paths.journalctl_bin):
            return {"available": False, "error": "journalctl is not installed", "entries": []}
        res = self._run([self.paths.journalctl_bin, "-k", "-g", r"\[UFW ", "-n", str(limit), "-o", "json", "--no-pager"])
        if res.returncode != 0:
            err = res.stderr.strip() or res.stdout.strip()
            if "No journal files were opened" in err or "permission" in err.lower():
                return {"available": False, "error": err or "Permission denied reading kernel journal", "entries": []}
            # journalctl exits 1 on some versions when filter matches 0 lines
            if not err:
                return {"available": True, "error": "", "entries": []}
            return {"available": True, "error": err, "entries": []}

        entries: list[dict[str, Any]] = []
        for raw_line in res.stdout.splitlines():
            line = raw_line.strip()
            if not line or not line.startswith("{"):
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            msg = str(obj.get("MESSAGE", ""))
            tag_match = UFW_ACTION_TAG_RE.search(msg)
            if not tag_match:
                continue
            action_tag = tag_match.group(1).strip()
            fields = {m.group(1): m.group(2) for m in UFW_KV_RE.finditer(msg)}

            ts_us = obj.get("__REALTIME_TIMESTAMP")
            time_label = ""
            if ts_us and str(ts_us).isdigit():
                stamp = dt.datetime.fromtimestamp(int(ts_us) / 1_000_000)
                time_label = stamp.strftime("%Y-%m-%d %H:%M:%S")

            entries.append({
                "timeLabel": time_label,
                "action": action_tag,
                "inIface": fields.get("IN", ""),
                "outIface": fields.get("OUT", ""),
                "src": fields.get("SRC", ""),
                "dst": fields.get("DST", ""),
                "proto": fields.get("PROTO", ""),
                "spt": fields.get("SPT", ""),
                "dpt": fields.get("DPT", ""),
                "message": msg,
            })

        entries.reverse()
        return {"available": True, "error": "", "entries": entries}

    def snapshot(self) -> dict[str, Any]:
        ufw_state = self.read_ufw_state()
        return {
            "tools": self.read_tools(),
            "ufw": ufw_state,
            "interfaces": self.read_interfaces(),
            "apps": self.read_app_profiles(ufw_state["rules"]),
            "security": self.read_security(),
            "ports": self.read_ports(ufw_state),
            "logs": self.read_logs(),
        }

    # ── Privileged apply actions ───────────────────────────────────────────

    def _run_ufw(self, args: list[str]) -> str:
        res = self._run([self.paths.ufw_bin] + args, timeout=20)
        combined = "\n".join(part for part in (res.stdout.strip(), res.stderr.strip()) if part)
        if res.returncode != 0:
            raise RuntimeError(combined or f"ufw {' '.join(args)} failed (exit {res.returncode})")
        return combined

    def _update_kv_config(self, path: Path, updates: dict[str, str], quote_values: bool = False) -> None:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines() if path.is_file() else []
        remaining = dict(updates)
        out: list[str] = []
        for line in lines:
            stripped = line.strip()
            matched_key = None
            if stripped and not stripped.startswith("#") and "=" in stripped:
                key = stripped.split("=", 1)[0].strip()
                if key in remaining:
                    matched_key = key
            if matched_key is not None:
                val = remaining.pop(matched_key)
                out.append(f'{matched_key}="{val}"' if quote_values else f"{matched_key}={val}")
            else:
                out.append(line)
        for key, val in remaining.items():
            out.append(f'{key}="{val}"' if quote_values else f"{key}={val}")
        atomic_write(path, "\n".join(out) + "\n")

    def _update_ufw_sysctl(self, slash_updates: dict[str, str]) -> None:
        ufw_sysctl = self.paths.etc_ufw / "sysctl.conf"
        lines = ufw_sysctl.read_text(encoding="utf-8", errors="replace").splitlines() if ufw_sysctl.is_file() else []
        remaining = dict(slash_updates)
        out: list[str] = []
        for line in lines:
            stripped = line.strip()
            candidate = stripped[1:].strip() if stripped.startswith("#") else stripped
            matched_key = None
            if "=" in candidate:
                key_part = candidate.split("=", 1)[0].strip()
                if key_part in remaining:
                    matched_key = key_part
            if matched_key is not None:
                out.append(f"{matched_key}={remaining.pop(matched_key)}")
            else:
                out.append(line)
        for key, val in remaining.items():
            out.append(f"{key}={val}")
        atomic_write(ufw_sysctl, "\n".join(out) + "\n")

    def _update_sysctl_dropin(self, dot_updates: dict[str, str]) -> None:
        existing: dict[str, str] = {}
        if self.paths.sysctl_dropin.is_file():
            for line in self.paths.sysctl_dropin.read_text(encoding="utf-8", errors="replace").splitlines():
                s = line.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, v = s.split("=", 1)
                existing[k.strip()] = v.strip()
        existing.update(dot_updates)
        lines = [MANAGED_SYSCTL_HEADER.rstrip()]
        for key in sorted(existing):
            lines.append(f"{key} = {existing[key]}")
        atomic_write(self.paths.sysctl_dropin, "\n".join(lines) + "\n")

    def _apply_security_values(self, toggles: dict[str, bool]) -> list[str]:
        notes: list[str] = []
        dot_updates: dict[str, str] = {}
        ufw_slash_updates: dict[str, str] = {}

        for ctrl_id, enable in toggles.items():
            ctrl = SECURITY_BY_ID.get(ctrl_id)
            if ctrl is None:
                raise ValueError(f"Unknown security control: {ctrl_id}")
            target_val = ctrl.on_value if bool(enable) else ctrl.off_value
            for key in ctrl.keys:
                dot_updates[key] = target_val
                if ctrl.ufw_sysctl:
                    ufw_slash_updates[key.replace(".", "/")] = target_val

        if ufw_slash_updates:
            self._update_ufw_sysctl(ufw_slash_updates)
        if dot_updates:
            self._update_sysctl_dropin(dot_updates)
            for key, val in dot_updates.items():
                if self._which(self.paths.sysctl_bin):
                    res = self._run([self.paths.sysctl_bin, "-w", f"{key}={val}"])
                    if res.returncode != 0:
                        if key == "kernel.unprivileged_bpf_disabled" and val == "0":
                            notes.append("kernel.unprivileged_bpf_disabled is locked until reboot; saved for next boot.")
                        else:
                            raise RuntimeError(res.stderr.strip() or res.stdout.strip() or f"sysctl -w {key}={val} failed")
                else:
                    proc_file = self.paths.proc_sys / key.replace(".", "/")
                    if proc_file.exists():
                        proc_file.write_text(val + "\n", encoding="utf-8")
        return notes

    def _rule_to_spec(self, rule: dict[str, Any]) -> dict[str, Any]:
        return {
            "action": rule["action"],
            "direction": rule["direction"],
            "logMode": rule["logMode"],
            "inIface": rule["inIface"],
            "outIface": rule["outIface"],
            "srcAddr": "any" if rule["srcAddr"] in ("0.0.0.0/0", "::/0") else rule["srcAddr"],
            "srcPort": "" if rule["srcPort"] == "any" else rule["srcPort"],
            "dstAddr": "any" if rule["dstAddr"] in ("0.0.0.0/0", "::/0") else rule["dstAddr"],
            "dstPort": "" if rule["dstPort"] == "any" else rule["dstPort"],
            "proto": rule["proto"],
            "app": rule["dapp"] or "",
            "comment": rule["comment"],
        }

    def apply_action(self, action_obj: dict[str, Any]) -> list[str]:
        op = str(action_obj.get("op", "")).strip()
        messages: list[str] = []

        if op == "set_enabled":
            enabled = bool(action_obj.get("enabled"))
            out = self._run_ufw(["--force", "enable"] if enabled else ["disable"])
            messages.append(out or ("Firewall enabled" if enabled else "Firewall disabled"))

        elif op == "set_defaults":
            incoming = str(action_obj.get("incoming", "")).strip().lower()
            outgoing = str(action_obj.get("outgoing", "")).strip().lower()
            routed = str(action_obj.get("routed", "")).strip().lower()
            for pol in (incoming, outgoing, routed):
                if pol and pol not in VALID_POLICIES:
                    raise ValueError(f"Invalid default policy: {pol}")
            if incoming:
                messages.append(self._run_ufw(["default", incoming, "incoming"]))
            if outgoing:
                messages.append(self._run_ufw(["default", outgoing, "outgoing"]))
            if routed:
                messages.append(self._run_ufw(["default", routed, "routed"]))

        elif op == "set_logging":
            level = str(action_obj.get("level", "")).strip().lower()
            if level not in VALID_LOG_LEVELS:
                raise ValueError(f"Invalid log level: {level}")
            messages.append(self._run_ufw(["logging", level]))

        elif op == "set_ipv6":
            ipv6 = bool(action_obj.get("enabled"))
            self._update_kv_config(self.paths.default_ufw, {"IPV6": "yes" if ipv6 else "no"}, quote_values=False)
            state = self.read_ufw_state()
            if state["enabled"]:
                messages.append(self._run_ufw(["reload"]))
            else:
                messages.append(f"IPv6 support set to {'yes' if ipv6 else 'no'}")

        elif op == "add_rule":
            spec = action_obj.get("rule") or {}
            insert_pos = action_obj.get("insertPos")
            prepend = bool(action_obj.get("prepend", False))
            if insert_pos is not None:
                insert_pos = int(insert_pos)
            args = build_ufw_rule_args(spec, insert_pos=insert_pos, prepend=prepend)
            messages.append(self._run_ufw(args))

        elif op == "delete_rule":
            number = int(action_obj.get("number", 0))
            expected_tuple = str(action_obj.get("expectedTuple", "")).strip()
            if number < 1:
                raise ValueError("Rule number must be >= 1")
            state = self.read_ufw_state()
            match = next((r for r in state["rules"] if r["number"] == number), None)
            if match is None:
                raise ValueError(f"Rule #{number} no longer exists; refresh rules first")
            if expected_tuple and match["rawTuple"] != expected_tuple:
                raise ValueError(f"Rule #{number} changed externally; refresh rules before deleting")
            messages.append(self._run_ufw(["--force", "delete", str(number)]))

        elif op == "move_rule":
            from_num = int(action_obj.get("fromNumber", 0))
            to_num = int(action_obj.get("toNumber", 0))
            state = self.read_ufw_state()
            rules = state["rules"]
            src_rule = next((r for r in rules if r["number"] == from_num), None)
            dst_rule = next((r for r in rules if r["number"] == to_num), None)
            if src_rule is None or dst_rule is None:
                raise ValueError("Source or target rule index not found; refresh rules first")
            if src_rule["v6"] != dst_rule["v6"]:
                raise ValueError("Cannot move an IPv4 rule across IPv6 rules or vice versa")
            if from_num == to_num:
                return messages

            spec = self._rule_to_spec(src_rule)
            if to_num < from_num:
                # Inserting at to_num shifts from_num to from_num + 1.
                args = build_ufw_rule_args(spec, insert_pos=to_num)
                messages.append(self._run_ufw(args))
                messages.append(self._run_ufw(["--force", "delete", str(from_num + 1)]))
            else:
                same_family = [r for r in rules if r["v6"] == src_rule["v6"]]
                max_family_num = max(r["number"] for r in same_family)
                if to_num >= max_family_num:
                    args = build_ufw_rule_args(spec)
                else:
                    args = build_ufw_rule_args(spec, insert_pos=to_num + 1)
                messages.append(self._run_ufw(args))
                messages.append(self._run_ufw(["--force", "delete", str(from_num)]))

        elif op == "apply_security":
            toggles = action_obj.get("toggles") or {}
            messages.extend(self._apply_security_values({str(k): bool(v) for k, v in toggles.items()}))

        elif op == "reset_security":
            defaults = {ctrl.id: (ctrl.off_value == ctrl.on_value) for ctrl in SECURITY_CONTROLS}
            # Restore sensible stock Linux defaults for keys originally on by default.
            defaults.update({
                "syn_cookies": True,
                "ignore_broadcast_pings": True,
                "disable_source_route": True,
                "dmesg_restrict": True,
                "kptr_restrict": True,
                "unprivileged_bpf_disabled": True,
            })
            messages.extend(self._apply_security_values(defaults))
            if self.paths.sysctl_dropin.exists():
                self.paths.sysctl_dropin.unlink()

        elif op == "reset_ufw":
            messages.append(self._run_ufw(["--force", "reset"]))

        elif op == "kill_pid":
            pid = int(action_obj.get("pid", 0))
            force = bool(action_obj.get("force", False))
            if pid <= 1:
                raise ValueError(f"Refusing to signal protected PID {pid}")
            sig = signal.SIGKILL if force else signal.SIGTERM
            os.kill(pid, sig)
            messages.append(f"Sent {'SIGKILL' if force else 'SIGTERM'} to PID {pid}")

        else:
            raise ValueError(f"Unsupported operation: {op}")

        return [m for m in messages if m]

    def apply_batch(self, payload: dict[str, Any]) -> dict[str, Any]:
        actions = payload.get("actions")
        if not isinstance(actions, list) or not actions:
            raise ValueError("Batch payload must contain a non-empty 'actions' list")
        all_messages: list[str] = []
        for item in actions:
            if not isinstance(item, dict):
                raise ValueError("Each action must be an object")
            all_messages.extend(self.apply_action(item))
        return {
            "ok": True,
            "messages": all_messages,
            "snapshot": self.snapshot(),
        }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Firewall and Port Watch helper")
    parser.add_argument("command", nargs="?", default="snapshot", choices=("snapshot", "ports", "logs", "apply"))
    parser.add_argument("--apply-json", dest="apply_json", default="", help="JSON batch payload for privileged apply")
    args = parser.parse_args(argv)

    mgr = FirewallManager()
    try:
        if args.apply_json or args.command == "apply":
            raw_json = args.apply_json or sys.stdin.read()
            payload = json.loads(raw_json)
            result = mgr.apply_batch(payload)
        elif args.command == "ports":
            result = {"ports": mgr.read_ports()}
        elif args.command == "logs":
            result = {"logs": mgr.read_logs()}
        else:
            result = mgr.snapshot()
        print(json.dumps(result))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
