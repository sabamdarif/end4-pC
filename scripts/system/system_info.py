#!/usr/bin/env python3
"""Collect structured hardware and software info for SystemInfo.qml."""

from datetime import datetime
import glob
import json
import os
import platform
import re
import shutil
import subprocess


OEM_PLACEHOLDERS = {
    "",
    "to be filled by o.e.m.",
    "to be filled by oem",
    "system product name",
    "system manufacturer",
    "system version",
    "default string",
    "not specified",
    "none",
    "n/a",
    "unknown",
    "oem",
    "invalid",
    "chassis manufacturer",
    "sku",
    "standard",
}


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            return handle.read().strip()
    except OSError:
        return ""


def run_cmd(args, timeout=2.0):
    try:
        result = subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            env={**os.environ, "LC_ALL": "C", "LANG": "C"},
        )
        if result.returncode == 0:
            return result.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    return ""


def clean_dmi_value(value):
    cleaned = re.sub(r"\s+", " ", (value or "").strip())
    if cleaned.lower() in OEM_PLACEHOLDERS:
        return ""
    return cleaned


def collect_dmi(dmi_dir="/sys/class/dmi/id"):
    vendor = clean_dmi_value(read_text(os.path.join(dmi_dir, "sys_vendor")))
    model = clean_dmi_value(read_text(os.path.join(dmi_dir, "product_name")))
    version = clean_dmi_value(read_text(os.path.join(dmi_dir, "product_version")))
    board = clean_dmi_value(read_text(os.path.join(dmi_dir, "board_name")))
    bios_version = clean_dmi_value(read_text(os.path.join(dmi_dir, "bios_version")))
    bios_date = clean_dmi_value(read_text(os.path.join(dmi_dir, "bios_date")))

    if not model and version:
        model = version

    display_name = ""
    if vendor and model:
        vendor_tokens = re.findall(r"[a-z0-9]+", vendor.lower())
        model_tokens = re.findall(r"[a-z0-9]+", model.lower())
        if vendor.lower() in model.lower() or (
            len(vendor_tokens) == 1 and vendor_tokens[0] in model_tokens
        ):
            display_name = model
        else:
            display_name = f"{vendor} {model}"
    else:
        display_name = model or vendor or board

    return {
        "deviceVendor": vendor,
        "deviceModel": model,
        "deviceDisplayName": display_name,
        "boardName": board,
        "biosVersion": bios_version,
        "biosDate": bios_date,
    }


def clean_cpu_name(name):
    cleaned = (name or "").strip()
    cleaned = cleaned.replace("(R)", "®").replace("(TM)", "™")
    cleaned = re.sub(r"\bCPU\b", "", cleaned)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    cleaned = re.sub(r"\s*@\s*", " @", cleaned)
    return cleaned


def parse_cpu(cpuinfo_text, lscpu_text="", max_freq_khz=None, fallback_threads=None):
    raw_name = ""
    for line in (cpuinfo_text or "").splitlines():
        if line.lower().startswith("model name"):
            parts = line.split(":", 1)
            if len(parts) == 2 and parts[1].strip():
                raw_name = parts[1].strip()
                break

    lscpu_map = {}
    for line in (lscpu_text or "").splitlines():
        if ":" in line:
            key, val = line.split(":", 1)
            lscpu_map[key.strip().lower()] = val.strip()

    if not raw_name:
        raw_name = lscpu_map.get("model name", "")

    cpu_name = clean_cpu_name(raw_name)

    threads = 0
    if "cpu(s)" in lscpu_map:
        try:
            threads = int(lscpu_map["cpu(s)"])
        except ValueError:
            threads = 0
    if not threads and cpuinfo_text:
        threads = len(re.findall(r"^processor\s*:", cpuinfo_text, re.MULTILINE))
    if not threads and fallback_threads:
        threads = int(fallback_threads)

    cores = 0
    if "core(s) per socket" in lscpu_map and "socket(s)" in lscpu_map:
        try:
            cores = int(lscpu_map["core(s) per socket"]) * int(lscpu_map["socket(s)"])
        except ValueError:
            cores = 0
    if not cores and cpuinfo_text:
        core_pairs = set()
        phys_id = "0"
        for line in cpuinfo_text.splitlines():
            if line.lower().startswith("physical id"):
                phys_id = line.split(":", 1)[1].strip()
            elif line.lower().startswith("core id"):
                core_id = line.split(":", 1)[1].strip()
                core_pairs.add((phys_id, core_id))
        if core_pairs:
            cores = len(core_pairs)
        else:
            match = re.search(r"^cpu cores\s*:\s*(\d+)", cpuinfo_text, re.MULTILINE)
            if match:
                cores = int(match.group(1))

    max_mhz = 0.0
    if "cpu max mhz" in lscpu_map:
        try:
            max_mhz = float(lscpu_map["cpu max mhz"])
        except ValueError:
            max_mhz = 0.0
    if not max_mhz and max_freq_khz:
        try:
            max_mhz = float(max_freq_khz) / 1000.0
        except (TypeError, ValueError):
            max_mhz = 0.0

    details = []
    if cores > 0:
        details.append(f"{cores} cores" if cores != 1 else "1 core")
    if threads > 0:
        details.append(f"{threads} threads" if threads != 1 else "1 thread")
    if max_mhz >= 1000:
        details.append(f"up to {max_mhz / 1000.0:.2f} GHz")
    elif max_mhz > 0:
        details.append(f"up to {int(round(max_mhz))} MHz")

    return {
        "cpu": cpu_name,
        "cpuDetails": " · ".join(details),
    }


def format_bytes_binary(num_bytes, allow_zero=False):
    if num_bytes is None or num_bytes < 0:
        return ""
    if num_bytes == 0:
        return "0 B" if allow_zero else ""
    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    val = float(num_bytes)
    idx = 0
    while val >= 1024.0 and idx < len(units) - 1:
        val /= 1024.0
        idx += 1
    if idx >= 3:
        return f"{val:.1f} {units[idx]}"
    return f"{int(round(val))} {units[idx]}"


def lookup_pci_ids(targets, pci_ids_paths=None):
    if not targets:
        return {}
    paths = pci_ids_paths or [
        "/usr/share/hwdata/pci.ids",
        "/usr/share/misc/pci.ids",
        "/usr/share/pci.ids",
    ]
    found = {}
    remaining = {(v.lower(), d.lower()) for v, d in targets if v and d}
    if not remaining:
        return found

    for path in paths:
        if not os.path.exists(path):
            continue
        cur_vendor = None
        cur_vname = ""
        try:
            with open(path, encoding="utf-8", errors="replace") as handle:
                for line in handle:
                    if not line or line[0] == "#":
                        continue
                    if not line.startswith("\t"):
                        parts = line.strip().split(None, 1)
                        if len(parts) == 2 and len(parts[0]) == 4:
                            cur_vendor = parts[0].lower()
                            cur_vname = parts[1]
                    elif line.startswith("\t") and not line.startswith("\t\t") and cur_vendor:
                        parts = line.strip().split(None, 1)
                        if len(parts) == 2:
                            key = (cur_vendor, parts[0].lower())
                            if key in remaining:
                                found[key] = (cur_vname, parts[1])
                                remaining.discard(key)
                                if not remaining:
                                    return found
        except OSError:
            continue
        break
    return found


def collect_drm_cards(drm_root="/sys/class/drm", pci_ids_paths=None):
    cards = {}
    targets = set()
    for card_path in sorted(glob.glob(os.path.join(drm_root, "card[0-9]*"))):
        base = os.path.basename(card_path)
        if "-" in base:
            continue
        device_link = os.path.join(card_path, "device")
        if not os.path.exists(device_link):
            continue
        pci_slot = os.path.basename(os.path.realpath(device_link))
        boot_vga = read_text(os.path.join(device_link, "boot_vga"))
        vendor_hex = read_text(os.path.join(device_link, "vendor")).lower()
        device_hex = read_text(os.path.join(device_link, "device")).lower()
        uevent = read_text(os.path.join(device_link, "uevent"))
        driver_match = re.search(r"^DRIVER=(.+)$", uevent, re.MULTILINE)
        pci_id_match = re.search(r"^PCI_ID=([0-9a-fA-F]{4}):([0-9a-fA-F]{4})$", uevent, re.MULTILINE)
        pci_class_match = re.search(r"^PCI_CLASS=([0-9a-fA-F]+)$", uevent, re.MULTILINE)
        vram_raw = read_text(os.path.join(device_link, "mem_info_vram_total"))
        vram_bytes = int(vram_raw) if vram_raw.isdigit() else 0

        v_id = pci_id_match.group(1).lower() if pci_id_match else vendor_hex.replace("0x", "")
        d_id = pci_id_match.group(2).lower() if pci_id_match else device_hex.replace("0x", "")
        if v_id and d_id:
            targets.add((v_id, d_id))

        pci_class_val = pci_class_match.group(1).lower() if pci_class_match else ""
        if pci_class_val.startswith("302"):
            pci_class = "3D controller"
        elif pci_class_val.startswith("380"):
            pci_class = "Display controller"
        else:
            pci_class = "VGA compatible controller"

        cards[pci_slot] = {
            "card": base,
            "pciSlot": pci_slot,
            "bootVga": boot_vga == "1",
            "vendorHex": f"0x{v_id}" if v_id else vendor_hex,
            "deviceId": d_id,
            "vendorId": v_id,
            "pciClass": pci_class,
            "driver": driver_match.group(1).strip() if driver_match else "",
            "vram": format_bytes_binary(vram_bytes),
            "rawDesc": "",
        }

    pci_names = lookup_pci_ids(targets, pci_ids_paths=pci_ids_paths)
    for info in cards.values():
        key = (info.get("vendorId", ""), info.get("deviceId", ""))
        if key in pci_names:
            vname, dname = pci_names[key]
            info["rawDesc"] = f"{vname} {dname}".strip()
    return cards


def detect_gpu_vendor(desc, vendor_hex=""):
    hex_map = {
        "0x8086": "Intel",
        "0x10de": "NVIDIA",
        "0x1002": "AMD",
        "0x1022": "AMD",
        "0x1a03": "ASPEED",
        "0x15ad": "VMware",
        "0x1af4": "Virtio",
    }
    if vendor_hex.lower() in hex_map:
        return hex_map[vendor_hex.lower()]
    lower = (desc or "").lower()
    if "intel" in lower:
        return "Intel"
    if "nvidia" in lower:
        return "NVIDIA"
    if "amd" in lower or "ati" in lower or "radeon" in lower:
        return "AMD"
    if "virtio" in lower:
        return "Virtio"
    if "vmware" in lower:
        return "VMware"
    if "qxl" in lower or "red hat" in lower:
        return "Red Hat"
    return ""


def clean_gpu_name(raw_desc, vendor_hex=""):
    desc = re.sub(r"\s*\(rev [0-9a-fA-F]+\)\s*$", "", (raw_desc or "").strip())
    desc = re.sub(r"\s*\[[0-9a-fA-F]{4}:[0-9a-fA-F]{4}\]\s*$", "", desc).strip()
    vendor = detect_gpu_vendor(desc, vendor_hex)

    for prefix in (
        r"^Intel Corporation\s*",
        r"^NVIDIA Corporation\s*",
        r"^Advanced Micro Devices, Inc\.\s*\[AMD/ATI\]\s*",
        r"^Advanced Micro Devices, Inc\.\s*",
        r"^Red Hat, Inc\.\s*",
        r"^VMware\s*",
    ):
        desc = re.sub(prefix, "", desc, flags=re.IGNORECASE).strip()

    brackets = re.findall(r"\[([^\]]+)\]", desc)
    outside = re.sub(r"\s*\[[^\]]+\]\s*", " ", desc).strip()

    if brackets:
        marketing = brackets[-1].strip()
        if vendor == "Intel" and outside and outside.lower() not in marketing.lower():
            base = f"{marketing} ({outside})"
        else:
            base = marketing
    else:
        base = desc

    if vendor and not base.lower().startswith(vendor.lower()):
        return f"{vendor} {base}".strip()
    return base.strip()


def parse_gpus(lspci_text, drm_cards=None):
    drm_cards = drm_cards or {}
    gpus = []
    current = None

    header_re = re.compile(
        r"^([0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-9a-fA-F]|"
        r"[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-9a-fA-F])\s+"
        r"(VGA compatible controller|3D controller|Display controller)"
        r"(?:\s*\[[0-9a-fA-F]{4}\])?:\s*(.+)$",
        re.IGNORECASE,
    )

    for line in (lspci_text or "").splitlines():
        match = header_re.match(line)
        if match:
            if current:
                gpus.append(current)
            slot = match.group(1)
            if len(slot.split(":")) == 2:
                slot = "0000:" + slot
            pci_class = match.group(2)
            raw_desc = match.group(3)
            pci_id_match = re.search(r"\[([0-9a-fA-F]{4}):[0-9a-fA-F]{4}\]\s*(?:\(rev [^)]+\))?$", raw_desc)
            vendor_hex = f"0x{pci_id_match.group(1).lower()}" if pci_id_match else ""
            drm_info = drm_cards.get(slot, {})
            if not vendor_hex and drm_info.get("vendorHex"):
                vendor_hex = drm_info["vendorHex"]
            vendor = detect_gpu_vendor(raw_desc, vendor_hex)
            current = {
                "pciSlot": slot,
                "pciClass": pci_class,
                "vendor": vendor,
                "name": clean_gpu_name(raw_desc, vendor_hex),
                "driver": drm_info.get("driver", ""),
                "vram": drm_info.get("vram", ""),
                "bootVga": bool(drm_info.get("bootVga", False)),
                "deviceName": "",
            }
            continue

        if current is None:
            continue

        if not line.startswith(("\t", " ")):
            gpus.append(current)
            current = None
            continue

        stripped = line.strip()
        if stripped.startswith("Kernel driver in use:"):
            current["driver"] = stripped.split(":", 1)[1].strip()
        elif stripped.startswith("DeviceName:"):
            current["deviceName"] = stripped.split(":", 1)[1].strip()

    if current:
        gpus.append(current)

    if not gpus and drm_cards:
        for slot, info in sorted(drm_cards.items()):
            vendor = detect_gpu_vendor(info.get("rawDesc", ""), info.get("vendorHex", ""))
            raw_desc = info.get("rawDesc", "")
            name = clean_gpu_name(raw_desc, info.get("vendorHex", "")) if raw_desc else f"{vendor} GPU".strip()
            gpus.append({
                "pciSlot": slot,
                "pciClass": info.get("pciClass", "Display controller"),
                "vendor": vendor,
                "name": name,
                "driver": info.get("driver", ""),
                "vram": info.get("vram", ""),
                "bootVga": bool(info.get("bootVga", False)),
                "deviceName": "",
            })

    if len(gpus) > 1:
        has_boot_vga = any(g["bootVga"] for g in gpus)
        for gpu in gpus:
            slot_parts = gpu["pciSlot"].split(":")
            bus = slot_parts[1].lower() if len(slot_parts) >= 3 else ""
            is_3d = "3d controller" in gpu["pciClass"].lower()
            is_onboard = "onboard" in gpu["deviceName"].lower() or "igd" in gpu["deviceName"].lower()
            is_integrated_bus = bus == "00" and not is_3d and gpu["vendor"] in ("Intel", "AMD")

            if is_3d or (gpu["vendor"] == "NVIDIA" and len(gpus) > 1) or (bus not in ("", "00") and has_boot_vga and not gpu["bootVga"]):
                gpu["role"] = "Discrete"
            elif gpu["bootVga"] or is_onboard or is_integrated_bus:
                gpu["role"] = "Integrated"
            else:
                gpu["role"] = ""

        roles = [g["role"] for g in gpus]
        if roles.count("Integrated") == 0 or roles.count("Discrete") == 0:
            for idx, gpu in enumerate(gpus):
                if not gpu["role"]:
                    gpu["role"] = "Primary" if gpu["bootVga"] or idx == 0 else "Secondary"

        gpus.sort(key=lambda g: (0 if g["role"] in ("Integrated", "Primary") or g["bootVga"] else 1, g["pciSlot"]))
    elif len(gpus) == 1:
        gpus[0]["role"] = ""

    result = []
    for idx, gpu in enumerate(gpus):
        result.append({
            "name": gpu["name"],
            "vendor": gpu["vendor"],
            "driver": gpu["driver"],
            "role": gpu["role"],
            "pciSlot": gpu["pciSlot"],
            "vram": gpu["vram"],
            "primary": gpu["bootVga"] or idx == 0,
        })
    return result


def parse_meminfo(meminfo_text):
    values = {}
    for line in (meminfo_text or "").splitlines():
        match = re.match(r"^(\w+):\s+(\d+)\s+kB", line)
        if match:
            values[match.group(1)] = int(match.group(2)) * 1024

    mem_total = values.get("MemTotal", 0)
    mem_avail = values.get("MemAvailable")
    if mem_avail is None:
        mem_avail = values.get("MemFree", 0) + values.get("Buffers", 0) + values.get("Cached", 0)
    mem_used = max(0, mem_total - mem_avail)

    swap_total = values.get("SwapTotal", 0)
    swap_free = values.get("SwapFree", 0)
    swap_used = max(0, swap_total - swap_free)

    memory_str = ""
    if mem_total > 0:
        memory_str = f"{format_bytes_binary(mem_used)} / {format_bytes_binary(mem_total)}"

    swap_str = ""
    if swap_total > 0:
        swap_str = f"{format_bytes_binary(swap_used, allow_zero=True)} / {format_bytes_binary(swap_total)}"

    return {"memory": memory_str, "swap": swap_str}


def parse_df_root(df_text):
    lines = [line for line in (df_text or "").splitlines() if line.strip()]
    if len(lines) < 2:
        return {"disk": "", "diskDetails": ""}
    parts = lines[1].split()
    if len(parts) < 6:
        return {"disk": "", "diskDetails": ""}
    device, fstype = parts[0], parts[1]
    try:
        total_bytes = int(parts[2]) * 1024
        used_bytes = int(parts[3]) * 1024
    except ValueError:
        return {"disk": "", "diskDetails": ""}
    use_pct = parts[5]
    disk_str = f"{format_bytes_binary(used_bytes)} / {format_bytes_binary(total_bytes)}"
    details = " · ".join(item for item in (fstype, device, f"{use_pct} used" if use_pct else "") if item)
    return {"disk": disk_str, "diskDetails": details}


def parse_os_build_id(os_release_text):
    match = re.search(r'^BUILD_ID="?([^"\n]+)"?$', os_release_text or "", re.MULTILINE)
    return match.group(1).strip() if match else ""


def collect_packages():
    parts = []
    if shutil.which("pacman"):
        pacman_out = run_cmd(["pacman", "-Q"])
        count = len(pacman_out.splitlines()) if pacman_out else 0
        parts.append(f"{count} pacman")
    elif shutil.which("dpkg-query"):
        dpkg_out = run_cmd(["dpkg-query", "-f", ".\n", "-W"])
        count = len(dpkg_out.splitlines()) if dpkg_out else 0
        parts.append(f"{count} dpkg")
    elif shutil.which("rpm"):
        rpm_out = run_cmd(["rpm", "-qa"])
        count = len(rpm_out.splitlines()) if rpm_out else 0
        parts.append(f"{count} rpm")

    if shutil.which("flatpak"):
        fp_out = run_cmd(["flatpak", "list"])
        fp_count = len(fp_out.splitlines()) if fp_out else 0
        if fp_count > 0:
            parts.append(f"{fp_count} fp")

    return ", ".join(parts)


def collect_install_info(root_path="/"):
    try:
        st = os.stat(root_path)
        birth = getattr(st, "st_birthtime", 0) or st.st_ctime
        if birth <= 0:
            birth = st.st_ctime
        now = datetime.now().timestamp()
        days = max(0, int((now - birth) // 86400))
        install_date = datetime.fromtimestamp(birth).strftime("%Y-%m-%d")
        return {"installAge": f"{days} days", "installDate": install_date}
    except OSError:
        return {"installAge": "", "installDate": ""}


def collect_shell_info():
    shell_path = os.environ.get("SHELL", "")
    shell_name = os.path.basename(shell_path) if shell_path else ""
    shell_version = ""
    if shell_path and os.path.exists(shell_path):
        out = run_cmd([shell_path, "--version"])
        if out:
            first_line = out.splitlines()[0].strip()
            first_line = re.sub(r"\s*\([^)]*\)\s*$", "", first_line).strip()
            shell_version = first_line
    return {"shell": shell_name, "shellVersion": shell_version or shell_name}


def collect_compositor_and_qs():
    niri_out = run_cmd(["niri", "--version"]) if shutil.which("niri") else ""
    qs_out = run_cmd(["qs", "--version"]) if shutil.which("qs") else ""
    if qs_out:
        qs_out = re.sub(r"\s*\([^)]*\)\s*$", "", qs_out.splitlines()[0]).strip()
    return {
        "compositorVersion": niri_out.splitlines()[0].strip() if niri_out else "",
        "quickshellVersion": qs_out,
    }


def collect_all():
    dmi = collect_dmi()
    cpuinfo_text = read_text("/proc/cpuinfo")
    lscpu_text = run_cmd(["lscpu"]) if shutil.which("lscpu") else ""
    max_freq_khz = read_text("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq")
    cpu_info = parse_cpu(cpuinfo_text, lscpu_text, max_freq_khz=max_freq_khz, fallback_threads=os.cpu_count())

    drm_cards = collect_drm_cards()
    needs_lspci = not drm_cards or any(not c.get("rawDesc") for c in drm_cards.values())
    lspci_text = run_cmd(["lspci", "-Dnnk"], timeout=4.0) if needs_lspci and shutil.which("lspci") else ""
    gpus = parse_gpus(lspci_text, drm_cards=drm_cards)

    mem_info = parse_meminfo(read_text("/proc/meminfo"))
    disk_info = parse_df_root(run_cmd(["df", "-k", "-T", "/"]))
    shell_info = collect_shell_info()
    comp_qs = collect_compositor_and_qs()
    install_info = collect_install_info("/")

    return {
        **dmi,
        **cpu_info,
        "gpus": gpus,
        "gpu": gpus[0]["name"] if gpus else "",
        **mem_info,
        **disk_info,
        **shell_info,
        **comp_qs,
        "packages": collect_packages(),
        **install_info,
        "kernelVersion": platform.release(),
        "architecture": platform.machine(),
        "osBuildId": parse_os_build_id(read_text("/etc/os-release")),
    }


if __name__ == "__main__":
    print(json.dumps(collect_all()))
