#!/usr/bin/env python3
"""Resolve XDG icon names from disk across active/inherited themes and pixmaps.

Used by AppService when Qt's in-memory QIcon cache misses newly installed icons
or lags behind runtime icon theme changes.
"""

from __future__ import annotations

import argparse
import configparser
import json
import os
import subprocess
import sys
from pathlib import Path

ICON_EXTS = (".svg", ".png", ".xpm")
EXT_PRIORITY = {".svg": 3, ".png": 2, ".xpm": 1}

CONTEXT_SCORES = {
    "apps": 100,
    "mimetypes": 60,
    "categories": 50,
    "places": 40,
    "devices": 30,
    "status": 20,
    "actions": 10,
}

SIZE_SCORES = {
    "scalable": 90,
    "64x64": 85,
    "48x48": 80,
    "128x128": 75,
    "96x96": 70,
    "32x32": 60,
    "256x256": 55,
    "512x512": 50,
    "24x24": 40,
    "22x22": 35,
    "16x16": 20,
}


def xdg_icon_bases() -> tuple[list[Path], list[Path]]:
    data_home = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share"))
    raw_dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    data_dirs = [data_home] + [Path(p) for p in raw_dirs.split(":") if p]

    icon_bases: list[Path] = []
    pixmap_bases: list[Path] = []
    seen_icons: set[Path] = set()
    seen_pixmaps: set[Path] = set()

    candidates = [data_home / "icons", Path.home() / ".icons"] + [d / "icons" for d in data_dirs]
    for path in candidates:
        if path not in seen_icons and path.is_dir():
            seen_icons.add(path)
            icon_bases.append(path)

    for base in data_dirs:
        pixmap_dir = base / "pixmaps"
        if pixmap_dir not in seen_pixmaps and pixmap_dir.is_dir():
            seen_pixmaps.add(pixmap_dir)
            pixmap_bases.append(pixmap_dir)

    return icon_bases, pixmap_bases


def detect_icon_theme() -> str:
    config_home = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))
    qt6ct_conf = config_home / "qt6ct" / "qt6ct.conf"
    if qt6ct_conf.is_file():
        cp = configparser.ConfigParser(interpolation=None)
        cp.optionxform = str
        try:
            cp.read(qt6ct_conf, encoding="utf-8")
            theme = cp.get("Appearance", "icon_theme", fallback="").strip()
            if theme:
                return theme
        except configparser.Error:
            pass

    gtk3_ini = config_home / "gtk-3.0" / "settings.ini"
    if gtk3_ini.is_file():
        cp = configparser.ConfigParser(interpolation=None)
        try:
            cp.read(gtk3_ini, encoding="utf-8")
            theme = cp.get("Settings", "gtk-icon-theme-name", fallback="").strip()
            if theme:
                return theme
        except configparser.Error:
            pass

    try:
        out = subprocess.check_output(
            ["gsettings", "get", "org.gnome.desktop.interface", "icon-theme"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=1.0,
        ).strip().strip("'")
        if out:
            return out
    except (OSError, subprocess.SubprocessError):
        pass

    return "hicolor"


def read_index_theme(theme_dir: Path) -> tuple[list[str], list[str]]:
    index_file = theme_dir / "index.theme"
    if not index_file.is_file():
        return [], []
    cp = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        cp.read_string(index_file.read_text(encoding="utf-8", errors="replace"))
    except (configparser.Error, OSError):
        return [], []
    if not cp.has_section("Icon Theme"):
        return [], []
    inherits = [
        item.strip()
        for item in cp.get("Icon Theme", "Inherits", fallback="").split(",")
        if item.strip()
    ]
    dirs = [
        item.strip()
        for item in cp.get("Icon Theme", "Directories", fallback="").split(",")
        if item.strip()
    ]
    return inherits, dirs


def expand_themes(start_theme: str, icon_bases: list[Path]) -> list[str]:
    queue = [start_theme] if start_theme else []
    ordered: list[str] = []
    seen: set[str] = set()

    while queue:
        theme = queue.pop(0)
        if not theme or theme in seen:
            continue
        seen.add(theme)
        ordered.append(theme)
        for base in icon_bases:
            inherits, _ = read_index_theme(base / theme)
            for parent in inherits:
                if parent not in seen:
                    queue.append(parent)

    if "hicolor" not in seen:
        ordered.append("hicolor")
    return ordered


def score_subdir(rel_dir: str) -> int:
    parts = rel_dir.strip("/").split("/")
    score = 0
    if "symbolic" in rel_dir:
        score -= 500
    for part in parts:
        if part in CONTEXT_SCORES:
            score += CONTEXT_SCORES[part]
        base_size = part.split("@")[0]
        if base_size in SIZE_SCORES:
            score += SIZE_SCORES[base_size]
    if "animations" in parts or "panel" in parts:
        score -= 200
    return score


def collect_theme_dirs(theme: str, icon_bases: list[Path]) -> list[Path]:
    scored: list[tuple[int, int, Path]] = []
    for base_idx, base in enumerate(icon_bases):
        theme_dir = base / theme
        if not theme_dir.is_dir():
            continue
        _, index_dirs = read_index_theme(theme_dir)
        if index_dirs:
            for rel in index_dirs:
                if "@2x" in rel or "@2/" in rel:
                    continue
                full = theme_dir / rel
                if full.is_dir():
                    scored.append((base_idx, -score_subdir(rel), full))
        else:
            # Fallback for custom/minimal icon themes lacking index.theme
            try:
                for root_entry in os.scandir(theme_dir):
                    if not root_entry.is_dir():
                        continue
                    scored.append((base_idx, -score_subdir(root_entry.name), Path(root_entry.path)))
                    for sub_entry in os.scandir(root_entry.path):
                        if sub_entry.is_dir():
                            rel = f"{root_entry.name}/{sub_entry.name}"
                            scored.append((base_idx, -score_subdir(rel), Path(sub_entry.path)))
            except OSError:
                pass

    scored.sort(key=lambda item: (item[0], item[1]))
    return [item[2] for item in scored]


def resolve_icons(names: list[str], theme_override: str = "") -> dict[str, str]:
    resolved: dict[str, str] = {}
    pending_keys: set[str] = set()
    stem_to_requests: dict[str, list[str]] = {}

    for raw_name in names:
        name = raw_name.strip()
        if not name or name in resolved:
            continue
        if os.path.isabs(name):
            if os.path.isfile(name):
                resolved[name] = name
            continue
        pending_keys.add(name)
        lower_ext = os.path.splitext(name)[1].lower()
        stem = name[: -len(lower_ext)] if lower_ext in ICON_EXTS else name
        stem_to_requests.setdefault(stem, []).append(name)

    if not pending_keys:
        return resolved

    icon_bases, pixmap_bases = xdg_icon_bases()
    active_theme = theme_override.strip() or detect_icon_theme()
    themes = expand_themes(active_theme, icon_bases)

    scan_dirs: list[Path] = []
    for theme in themes:
        scan_dirs.extend(collect_theme_dirs(theme, icon_bases))
    scan_dirs.extend(pixmap_bases)

    for directory in scan_dirs:
        if not pending_keys:
            break
        best_in_dir: dict[str, tuple[int, str]] = {}
        try:
            with os.scandir(directory) as entries:
                for entry in entries:
                    fname = entry.name
                    stem, ext = os.path.splitext(fname)
                    ext_lower = ext.lower()
                    if ext_lower not in ICON_EXTS:
                        continue
                    if stem not in stem_to_requests and fname not in pending_keys:
                        continue
                    prio = EXT_PRIORITY[ext_lower]
                    prev = best_in_dir.get(stem)
                    if prev is None or prio > prev[0]:
                        best_in_dir[stem] = (prio, entry.path)
        except OSError:
            continue

        for stem, (_, path) in best_in_dir.items():
            for req in stem_to_requests.get(stem, ()):
                if req in pending_keys:
                    resolved[req] = path
                    pending_keys.discard(req)

    return resolved


def read_input_names() -> list[str]:
    raw = sys.stdin.read().strip()
    if not raw:
        return []
    if raw.startswith("["):
        try:
            data = json.loads(raw)
            if isinstance(data, list):
                return [str(x) for x in data if x]
        except json.JSONDecodeError:
            pass
    return [line.strip() for line in raw.splitlines() if line.strip()]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--theme", default="", help="Override active XDG icon theme")
    args = parser.parse_args()
    names = read_input_names()
    result = resolve_icons(names, theme_override=args.theme)
    sys.stdout.write(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
