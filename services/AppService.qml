pragma Singleton

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import Quickshell
import Quickshell.Io

/**
 * Manages desktop applications, provides launcher search, and resolves window icons.
 */
Singleton {
    id: root
    property bool sloppySearch: Config.options?.search.sloppy ?? false
    property real scoreThreshold: 0.2
    property var resolvedIcons: ({})
    property string _pendingTheme: ""
    property var _pendingNames: []
    property bool _refreshQueued: false
    property bool _retryUsed: false
    property var substitutions: ({
        "code-url-handler": "visual-studio-code",
        "Code": "visual-studio-code",
        "gnome-tweaks": "org.gnome.tweaks",
        "pavucontrol-qt": "pavucontrol",
        "wps": "wps-office2019-kprometheus",
        "wpsoffice": "wps-office2019-kprometheus",
        "footclient": "foot",
    })
    property var regexSubstitutions: [
        {
            "regex": /^steam_app_(\d+)$/,
            "replace": "steam_icon_$1"
        },
        {
            "regex": /Minecraft.*/,
            "replace": "minecraft"
        },
        {
            "regex": /.*polkit.*/,
            "replace": "system-lock-screen"
        },
        {
            "regex": /gcr.prompter/,
            "replace": "system-lock-screen"
        }
    ]

    // Deduped list of desktop entries
    readonly property list<DesktopEntry> list: Array.from(DesktopEntries.applications.values)
        .filter((app, index, self) => 
            index === self.findIndex((t) => (
                t.id === app.id
            ))
    )
    
    readonly property var preppedNames: list.map(a => ({
        name: Fuzzy.prepare(`${a.name} `),
        entry: a
    }))

    onListChanged: {
        root._retryUsed = false;
        iconRefreshTimer.restart();
    }

    Connections {
        target: SystemTheming
        function onCurrentIconThemeChanged() {
            root._retryUsed = false;
            root.refreshIcons();
        }
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (!GlobalStates.overviewOpen) return;
            const hasUnresolved = root.list.some(entry =>
                entry.icon && entry.icon.length > 0 && !root.resolvedIcons[entry.icon]
            );
            if (hasUnresolved)
                root.refreshIcons();
        }
    }

    Timer {
        id: iconRefreshTimer
        interval: 350
        repeat: false
        onTriggered: root.refreshIcons()
    }

    Timer {
        id: iconRetryTimer
        interval: 2000
        repeat: false
        onTriggered: root.refreshIcons()
    }

    function _collectIconNames() {
        const seen = ({});
        const names = [];
        function add(name) {
            if (!name || name.length === 0 || seen[name]) return;
            seen[name] = true;
            names.push(name);
        }
        for (const entry of root.list)
            add(entry.icon);
        add("application-x-executable");
        add("image-missing");
        add("user-desktop");
        for (const key in root.substitutions)
            add(root.substitutions[key]);
        for (const sub of (Config.options?.apps?.idSubstitutions ?? []))
            add(sub?.to ?? "");
        return names;
    }

    function refreshIcons() {
        if (resolveIconsProc.running) {
            root._refreshQueued = true;
            return;
        }
        const names = _collectIconNames();
        if (names.length === 0) return;
        root._pendingNames = names;
        root._pendingTheme = SystemTheming.currentIconTheme || "";
        resolveIconsProc.command = root._pendingTheme.length > 0
            ? ["python3", FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/apps/resolve-icons.py")), "--theme", root._pendingTheme]
            : ["python3", FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/apps/resolve-icons.py"))];
        resolveIconsProc.stdinEnabled = true;
        resolveIconsProc.running = true;
    }

    Process {
        id: resolveIconsProc
        onStarted: {
            write(JSON.stringify(root._pendingNames));
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text || "{}");
                    if (parsed && typeof parsed === "object")
                        root.resolvedIcons = parsed;
                } catch (e) {
                    console.warn("[AppService] Failed to parse resolved icons:", e);
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (root._refreshQueued) {
                root._refreshQueued = false;
                root.refreshIcons();
                return;
            }
            if (!root._retryUsed) {
                const hasUnresolved = root.list.some(entry =>
                    entry.icon && entry.icon.length > 0
                    && !root.resolvedIcons[entry.icon]
                    && Quickshell.iconPath(entry.icon, true).length === 0
                );
                if (hasUnresolved) {
                    root._retryUsed = true;
                    iconRetryTimer.restart();
                }
            }
        }
    }

    Component.onCompleted: iconRefreshTimer.restart()

    function fuzzyQuery(search: string): var {
        if (!search || search.length === 0) return [];
        if (root.sloppySearch) {
            const results = list.map(obj => ({
                entry: obj,
                score: Levendist.computeScore(obj.name.toLowerCase(), search.toLowerCase())
            })).filter(item => item.score > root.scoreThreshold)
                .sort((a, b) => b.score - a.score);
            return results.map(item => item.entry);
        }

        return Fuzzy.go(search, preppedNames, {
            all: true,
            key: "name"
        }).map(r => r.obj.entry);
    }

    function _preferResolved(iconName) {
        if (!iconName || iconName.length === 0) return "";
        return root.resolvedIcons[iconName] || iconName;
    }

    function _resolveSingleIcon(iconName) {
        if (!iconName || iconName.length === 0) return "";
        if (iconName.startsWith("image://") || iconName.startsWith("file://"))
            return iconName;
        if (iconName.startsWith("/"))
            return Quickshell.iconPath(iconName, true);
        const resolved = root.resolvedIcons[iconName];
        if (resolved)
            return Quickshell.iconPath(resolved, true);
        return Quickshell.iconPath(iconName, true);
    }

    function resolveIcon(iconName, fallbackName = "application-x-executable") {
        const primary = _resolveSingleIcon(iconName);
        if (primary.length > 0) return primary;
        if (fallbackName && fallbackName.length > 0 && fallbackName !== iconName) {
            const fallback = _resolveSingleIcon(fallbackName);
            if (fallback.length > 0) return fallback;
        }
        return "";
    }

    function iconExists(iconName) {
        if (!iconName || iconName.length === 0) return false;
        if (iconName.includes("image-missing")) return false;
        if (root.resolvedIcons[iconName]) return true;
        return (Quickshell.iconPath(iconName, true).length > 0);
    }

    function getReverseDomainNameAppName(str) {
        return str.split('.').slice(-1)[0];
    }

    function getKebabNormalizedAppName(str) {
        return str.toLowerCase().replace(/\s+/g, "-");
    }

    function getUndescoreToKebabAppName(str) {
        return str.toLowerCase().replace(/_/g, "-");
    }

    function guessIcon(str) {
        if (!str || str.length === 0) return _preferResolved("image-missing");

        // User-defined app ID substitutions take precedence
        const userSubs = Config.options?.apps?.idSubstitutions ?? [];
        for (const sub of userSubs) {
            if (!sub?.from) continue;
            if (sub.from === str || sub.from.toLowerCase() === str.toLowerCase()) {
                str = sub.to ?? "";
                break;
            }
        }
        if (!str || str.length === 0) return _preferResolved("image-missing");

        // Quickshell's desktop entry lookup
        const entry = DesktopEntries.byId(str);
        if (entry && entry.icon) return _preferResolved(entry.icon);

        // Normal substitutions
        if (substitutions[str]) return _preferResolved(substitutions[str]);
        if (substitutions[str.toLowerCase()]) return _preferResolved(substitutions[str.toLowerCase()]);

        // Regex substitutions
        for (let i = 0; i < regexSubstitutions.length; i++) {
            const substitution = regexSubstitutions[i];
            const replacedName = str.replace(
                substitution.regex,
                substitution.replace,
            );
            if (replacedName !== str) return _preferResolved(replacedName);
        }

        // Direct icon exists
        if (iconExists(str)) return _preferResolved(str);

        // Simple normalized guesses
        const lowercased = str.toLowerCase();
        if (iconExists(lowercased)) return _preferResolved(lowercased);

        const reverseDomainNameAppName = getReverseDomainNameAppName(str);
        if (iconExists(reverseDomainNameAppName)) return _preferResolved(reverseDomainNameAppName);

        const lowercasedDomainNameAppName = reverseDomainNameAppName.toLowerCase();
        if (iconExists(lowercasedDomainNameAppName)) return _preferResolved(lowercasedDomainNameAppName);

        const kebabNormalizedGuess = getKebabNormalizedAppName(str);
        if (iconExists(kebabNormalizedGuess)) return _preferResolved(kebabNormalizedGuess);

        const undescoreToKebabGuess = getUndescoreToKebabAppName(str);
        if (iconExists(undescoreToKebabGuess)) return _preferResolved(undescoreToKebabGuess);

        // Heuristic lookup
        const heuristicEntry = DesktopEntries.heuristicLookup(str);
        if (heuristicEntry && heuristicEntry.icon) return _preferResolved(heuristicEntry.icon);

        return _preferResolved("application-x-executable");
    }
}
