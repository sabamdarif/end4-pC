#!/usr/bin/env bash
# Apply icon theme system-wide. Usage: set-icon-theme.sh <theme>
# Ported from the rofi settings-menu script (gsettings + gtk2/3/4 + qt5ct/qt6ct + xsettingsd + rofi).
set -u

theme="$1"
[[ -z "$theme" ]] && { echo "usage: $0 <icon-theme>" >&2; exit 1; }

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"

set_ini_key() { # file key value
    local file="$1" key="$2" value="$3"
    mkdir -p "$(dirname "$file")"
    if grep -q "^${key}=" "$file" 2>/dev/null; then
        sed -i "s|^${key}=.*|${key}=${value}|" "$file"
    else
        [[ -f "$file" ]] || echo "[Settings]" >"$file"
        echo "${key}=${value}" >>"$file"
    fi
}

# Rofi
mkdir -p "$config_home/rofi/themes"
cat >"$config_home/rofi/themes/icons.rasi" <<EOF
* {
  icon-theme: "$theme";
}
EOF

gsettings set org.gnome.desktop.interface icon-theme "$theme" 2>/dev/null || true

set_ini_key "$config_home/gtk-3.0/settings.ini" gtk-icon-theme-name "$theme"
set_ini_key "$config_home/gtk-4.0/settings.ini" gtk-icon-theme-name "$theme"

# GTK 2
GTK2_CONFIG="$HOME/.gtkrc-2.0"
if grep -q "^gtk-icon-theme-name=" "$GTK2_CONFIG" 2>/dev/null; then
    sed -i "s|^gtk-icon-theme-name=.*|gtk-icon-theme-name=\"$theme\"|" "$GTK2_CONFIG"
else
    echo "gtk-icon-theme-name=\"$theme\"" >>"$GTK2_CONFIG"
fi

# Qt 5 / Qt 6 (qt5ct / qt6ct): icon_theme must live under [Appearance]
python3 - "$config_home" "$theme" <<'PY'
import configparser
import os
import sys
import tempfile
from io import StringIO
from pathlib import Path

config_home = Path(sys.argv[1])
theme = sys.argv[2]

for name in ("qt5ct", "qt6ct"):
    path = config_home / name / f"{name}.conf"
    path.parent.mkdir(parents=True, exist_ok=True)
    cp = configparser.ConfigParser(interpolation=None)
    cp.optionxform = str
    if path.exists():
        cp.read_string(path.read_text(encoding="utf-8", errors="replace"))
    if not cp.has_section("Appearance"):
        cp.add_section("Appearance")
    cp.set("Appearance", "icon_theme", theme)
    buf = StringIO()
    cp.write(buf, space_around_delimiters=False)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(buf.getvalue())
        os.replace(tmp_name, path)
    except Exception:
        os.unlink(tmp_name)
        raise
PY

# xsettingsd for X11/XWayland apps
XSETTINGSD_CONFIG="$config_home/xsettingsd/xsettingsd.conf"
mkdir -p "$(dirname "$XSETTINGSD_CONFIG")"
if grep -q "^Net/IconThemeName" "$XSETTINGSD_CONFIG" 2>/dev/null; then
    sed -i "s|^Net/IconThemeName.*|Net/IconThemeName \"$theme\"|" "$XSETTINGSD_CONFIG"
else
    echo "Net/IconThemeName \"$theme\"" >>"$XSETTINGSD_CONFIG"
fi
pkill -HUP xsettingsd 2>/dev/null || true

exit 0
