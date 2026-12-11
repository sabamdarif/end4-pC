pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    readonly property string scriptDir: FileUtils.trimFileProtocol(`${Directories.scriptPath}/theming`)

    property list<string> iconThemes: []
    property list<string> gtkThemes: []
    property list<string> cursorThemes: []
    property string currentIconTheme: ""
    property string currentGtkTheme: ""
    property string currentCursorTheme: ""
    property int currentCursorSize: 24

    property list<var> matugenTemplates: []
    property bool templateRefreshPending: false
    property bool scanPending: false

    function load() {}

    function refreshTemplates() {
        root.templateRefreshPending = true
        templateRefresh.restart()
    }

    function templateEnabled(name) {
        if (name === "quickshell" || name === "quickshell-seed") return true
        return !Config.options.appearance.matugenDisabled.includes(name)
    }

    function setTemplateEnabled(name, on) {
        if (name === "quickshell" || name === "quickshell-seed") return
        const disabled = Config.options.appearance.matugenDisabled
        if (on === !disabled.includes(name)) return
        Config.options.appearance.matugenDisabled = on
            ? disabled.filter(n => n !== name)
            : disabled.concat([name])
    }

    function refresh() {
        if (scanProc.running) root.scanPending = true
        else scanProc.running = true
        root.refreshTemplates()
    }

    function applyIconTheme(theme) {
        root.currentIconTheme = theme
        Quickshell.execDetached(["bash", `${root.scriptDir}/set-icon-theme.sh`, theme])
    }

    function applyGtkTheme(theme) {
        const target = theme || "default"
        root.currentGtkTheme = target
        if (Config.options.appearance && "gtkTheme" in Config.options.appearance)
            Config.options.appearance.gtkTheme = target
        Quickshell.execDetached(["bash", `${root.scriptDir}/set-gtk-theme.sh`, target])
        if (target === "default")
            gtkMatugenApplyTimer.restart()
    }

    Timer {
        id: gtkMatugenApplyTimer
        interval: (Config.readWriteDelay ?? 50) + 30
        repeat: false
        onTriggered: {
            if (Directories.wallpaperSwitchScriptPath)
                Quickshell.execDetached(["bash", Directories.wallpaperSwitchScriptPath, "--noswitch"])
        }
    }

    // Writes every cursor sink: gsettings + ~/.icons/default + niri (qssettings/shell.kdl)
    function applyCursorTheme(theme, size) {
        root.currentCursorTheme = theme
        root.currentCursorSize = size
        NiriConfig.options.cursor.theme = theme
        NiriConfig.options.cursor.size = size
        if (theme !== "")
            Quickshell.execDetached(["bash", `${root.scriptDir}/set-cursor-theme.sh`, theme, String(size)])
    }

    function regenerateColors() {
        Quickshell.execDetached(["bash", Directories.wallpaperSwitchScriptPath, "--noswitch"])
    }

    Process {
        id: matugenSetupProc
        running: Config.ready
        command: ["python3", FileUtils.trimFileProtocol(`${Directories.scriptPath}/colors/matugen.py`), "--install"]
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                console.warn("[SystemTheming] Matugen setup failed:", exitCode)
            root.refreshTemplates()
        }
    }

    Timer {
        id: templateRefresh
        interval: 100
        onTriggered: {
            if (matugenSourceProc.running || matugenSetupProc.running) return
            root.templateRefreshPending = false
            matugenSourceProc.running = true
        }
    }

    FileView {
        id: matugenConfigFile
        path: Qt.resolvedUrl(`${Directories.config}/matugen/config.toml`)
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload()
            root.refreshTemplates()
        }
    }

    Process {
        id: matugenSourceProc
        command: ["python3", FileUtils.trimFileProtocol(`${Directories.scriptPath}/colors/matugen.py`), "--list"]
        onExited: if (root.templateRefreshPending) root.refreshTemplates()
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.matugenTemplates = JSON.parse(text).filter(t => t.name !== "quickshell-seed")
                } catch (error) {
                    console.warn("[SystemTheming] Could not read Matugen templates:", error)
                }
            }
        }
    }

    Process {
        id: scanProc
        running: true
        onExited: {
            if (root.scanPending) {
                root.scanPending = false
                scanProc.running = true
            }
        }
        command: ["bash", "-c", `
            data_home="\${XDG_DATA_HOME:-\$HOME/.local/share}"
            icon_dirs=()
            theme_dirs=()
            declare -A seen_icon=() seen_theme=()
            IFS=: read -ra xdg_data <<< "\${XDG_DATA_DIRS:-}"
            add_dir() {
                local d="\$1" kind="\$2" real
                [[ -d "\$d" ]] || return 0
                real="\$(readlink -f "\$d" 2>/dev/null || printf '%s' "\$d")"
                if [[ "\$kind" == "icon" ]]; then
                    [[ -n "\${seen_icon[\$real]+x}" ]] && return 0
                    seen_icon["\$real"]=1
                    icon_dirs+=("\$real")
                else
                    [[ -n "\${seen_theme[\$real]+x}" ]] && return 0
                    seen_theme["\$real"]=1
                    theme_dirs+=("\$real")
                fi
            }
            for base in /usr/share /usr/local/share "\${xdg_data[@]}" "\$data_home"; do
                [[ -n "\$base" ]] || continue
                add_dir "\$base/icons" icon
                add_dir "\$base/themes" theme
            done
            add_dir "\$HOME/.icons" icon
            add_dir "\$HOME/.local/share/icons" icon
            add_dir "\$HOME/.themes" theme
            add_dir "\$HOME/.local/share/themes" theme
            echo :::ICON
            if (( \${#icon_dirs[@]} )); then
                while IFS= read -r d; do
                    name="\${d##*/}"
                    [[ "\$name" == "hicolor" || "\$name" == "default" ]] && continue
                    [[ -f "\$d/index.theme" ]] && grep -qE '^[[:space:]]*Directories[[:space:]]*=.+' "\$d/index.theme" 2>/dev/null && printf '%s\\n' "\$name"
                done < <(find -L "\${icon_dirs[@]}" -mindepth 1 -maxdepth 1 -type d 2>/dev/null) | sort -u
            fi
            echo :::GTK
            if (( \${#theme_dirs[@]} )); then
                while IFS= read -r d; do
                    name="\${d##*/}"
                    [[ "\$name" == "default" || "\$name" == "Default" || "\$name" == "Adwaita" || "\$name" == "Adwaita-dark" ]] && continue
                    if [[ -f "\$d/gtk-3.0/gtk.css" || -f "\$d/gtk-3.20/gtk.css" || -f "\$d/gtk-4.0/gtk.css" || -f "\$d/gtk-2.0/gtkrc" ]]; then
                        printf '%s\\n' "\$name"
                    fi
                done < <(find -L "\${theme_dirs[@]}" -mindepth 1 -maxdepth 1 -type d 2>/dev/null) | sort -u
            fi
            echo :::CURSOR
            if (( \${#icon_dirs[@]} )); then
                find -L "\${icon_dirs[@]}" -mindepth 2 -maxdepth 2 -type d -name cursors 2>/dev/null | awk -F/ '{print \$(NF-1)}' | grep -Evx 'default' | sort -u
            fi
            echo :::CURRENT
            (gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null || echo) | tr -d "'"
            (gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || echo) | tr -d "'"
            (gsettings get org.gnome.desktop.interface cursor-theme 2>/dev/null || echo) | tr -d "'"
            gsettings get org.gnome.desktop.interface cursor-size 2>/dev/null || echo 24
            cfg="\${XDG_CONFIG_HOME:-\$HOME/.config}"
            if grep -qs "Generated with Matugen" "\$cfg/gtk-3.0/gtk.css" "\$cfg/gtk-4.0/gtk.css" 2>/dev/null; then
                echo 1
            else
                echo 0
            fi
            echo :::QT_ICON
            cfg="\${XDG_CONFIG_HOME:-\$HOME/.config}"
            (grep -m1 '^icon_theme=' "\$cfg/qt6ct/qt6ct.conf" 2>/dev/null | cut -d= -f2-) || true
            (grep -m1 '^icon_theme=' "\$cfg/qt5ct/qt5ct.conf" 2>/dev/null | cut -d= -f2-) || true
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                const data = { ICON: [], GTK: [], CURSOR: [], CURRENT: [], QT_ICON: [] }
                let bucket = ""
                for (const rawLine of text.split("\n")) {
                    const line = rawLine.trim()
                    if (line.startsWith(":::")) {
                        bucket = line.slice(3)
                        continue
                    }
                    if (bucket && bucket in data) data[bucket].push(line)
                }
                const nextIcons = data.ICON.filter(l => l !== "")
                const nextGtk = data.GTK.filter(l => l !== "")
                const nextCursors = data.CURSOR.filter(l => l !== "")
                if (JSON.stringify(nextIcons) !== JSON.stringify(Array.from(root.iconThemes)))
                    root.iconThemes = nextIcons
                if (JSON.stringify(nextGtk) !== JSON.stringify(Array.from(root.gtkThemes)))
                    root.gtkThemes = nextGtk
                if (JSON.stringify(nextCursors) !== JSON.stringify(Array.from(root.cursorThemes)))
                    root.cursorThemes = nextCursors
                root.currentIconTheme = data.CURRENT[0] ?? ""
                const rawGtk = data.CURRENT[1] ?? ""
                const gtkMatugen = data.CURRENT[4] === "1"
                const configuredGtk = Config.options.appearance?.gtkTheme ?? "default"
                if (rawGtk === "" || rawGtk === "Default" || rawGtk === "Emacs") {
                    root.currentGtkTheme = "default"
                } else if (rawGtk === "adw-gtk3" || rawGtk === "adw-gtk3-dark") {
                    root.currentGtkTheme = gtkMatugen ? "default" : rawGtk
                } else if (rawGtk === "Adwaita" || rawGtk === "Adwaita-dark") {
                    root.currentGtkTheme = (gtkMatugen && configuredGtk !== "Adwaita") ? "default" : "Adwaita"
                } else {
                    root.currentGtkTheme = rawGtk
                }
                root.currentCursorTheme = data.CURRENT[2] ?? ""
                root.currentCursorSize = parseInt(data.CURRENT[3]) || 24
                const qt6Icon = data.QT_ICON[0] ?? ""
                const qt5Icon = data.QT_ICON[1] ?? ""
                if (root.currentIconTheme !== "" && (qt6Icon === "" || qt5Icon === "")) {
                    Quickshell.execDetached(["bash", `${root.scriptDir}/set-icon-theme.sh`, root.currentIconTheme])
                }
            }
        }
    }
}
