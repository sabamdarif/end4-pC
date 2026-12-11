#!/usr/bin/env bash
# Apply GTK widget theme. Usage: set-gtk-theme.sh <theme>
set -u

theme="$1"
[[ -z "$theme" ]] && { echo "usage: $0 <gtk-theme>" >&2; exit 1; }

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"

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

is_dark_mode() {
    local scheme
    scheme="$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")"
    [[ "$scheme" == "prefer-dark" ]]
}

remove_matugen_gtk_css() {
    local css
    for css in "$config_home/gtk-3.0/gtk.css" "$config_home/gtk-4.0/gtk.css" "$config_home/gtk-4.0/gtk-dark.css"; do
        if [[ -f "$css" ]] && grep -q "Generated with Matugen" "$css" 2>/dev/null; then
            rm -f "$css"
        fi
    done
}

prefer_dark=0
is_dark_mode && prefer_dark=1

effective_theme="$theme"
if [[ "$theme" == "default" ]]; then
    effective_theme="adw-gtk3"
    [[ "$prefer_dark" -eq 1 ]] && effective_theme="adw-gtk3-dark"
    if [[ ! -d "/usr/share/themes/$effective_theme" && ! -d "/usr/local/share/themes/$effective_theme" && ! -d "$data_home/themes/$effective_theme" && ! -d "$HOME/.themes/$effective_theme" ]]; then
        effective_theme="Adwaita"
    fi
else
    remove_matugen_gtk_css
fi

gsettings set org.gnome.desktop.interface gtk-theme "$effective_theme" 2>/dev/null || true

set_ini_key "$config_home/gtk-3.0/settings.ini" gtk-theme-name "$effective_theme"
set_ini_key "$config_home/gtk-4.0/settings.ini" gtk-theme-name "$effective_theme"
if [[ "$theme" == "default" || "$theme" == "Adwaita" ]]; then
    set_ini_key "$config_home/gtk-3.0/settings.ini" gtk-application-prefer-dark-theme "$prefer_dark"
    set_ini_key "$config_home/gtk-4.0/settings.ini" gtk-application-prefer-dark-theme "$prefer_dark"
fi

# GTK 2
GTK2_CONFIG="$HOME/.gtkrc-2.0"
if grep -q "^gtk-theme-name=" "$GTK2_CONFIG" 2>/dev/null; then
    sed -i "s|^gtk-theme-name=.*|gtk-theme-name=\"$effective_theme\"|" "$GTK2_CONFIG"
else
    echo "gtk-theme-name=\"$effective_theme\"" >>"$GTK2_CONFIG"
fi

exit 0
