pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions

Singleton {
    id: root
    property string filePath: Directories.shellConfigPath
    property alias options: configOptionsJsonAdapter
    property bool ready: false
    property int readWriteDelay: 50 // milliseconds
    property bool blockWrites: false
    property bool _writing: false
    property bool _dirtyWhileWriting: false
    property bool _ignoreSelfChange: false

    function setNestedValue(nestedKey, value) {
        let keys = nestedKey.split(".");
        let obj = root.options;
        let parents = [obj];

        // Traverse and collect parent objects
        for (let i = 0; i < keys.length - 1; ++i) {
            if (!obj[keys[i]] || typeof obj[keys[i]] !== "object") {
                obj[keys[i]] = {};
            }
            obj = obj[keys[i]];
            parents.push(obj);
        }

        // Convert value to correct type using JSON.parse when safe
        let convertedValue = value;
        if (typeof value === "string") {
            let trimmed = value.trim();
            if (trimmed === "true" || trimmed === "false" || !isNaN(Number(trimmed))) {
                try {
                    convertedValue = JSON.parse(trimmed);
                } catch (e) {
                    convertedValue = value;
                }
            }
        }

        obj[keys[keys.length - 1]] = convertedValue;
    }

    Timer {
        id: selfChangeResetTimer
        interval: 150
        repeat: false
        onTriggered: root._ignoreSelfChange = false
    }

    Timer {
        id: fileReloadTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: {
            configFileView.reload()
        }
    }

    Timer {
        id: fileWriteTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: {
            if (root._writing) {
                root._dirtyWhileWriting = true
                return
            }
            root._writing = true
            root._ignoreSelfChange = true
            selfChangeResetTimer.restart()
            fileReloadTimer.stop()
            configFileView.writeAdapter()
        }
    }

    FileView {
        id: configFileView
        path: root.filePath
        watchChanges: true
        blockWrites: root.blockWrites
        onFileChanged: {
            if (fileWriteTimer.running || root._writing || root._dirtyWhileWriting) return
            if (root._ignoreSelfChange) {
                root._ignoreSelfChange = false
                selfChangeResetTimer.stop()
                return
            }
            fileReloadTimer.restart()
        }
        onAdapterUpdated: {
            if (!root.ready) return
            fileWriteTimer.restart()
        }
        onSaved: {
            root._writing = false
            selfChangeResetTimer.restart()
            if (root._dirtyWhileWriting) {
                root._dirtyWhileWriting = false
                fileWriteTimer.restart()
            }
        }
        onSaveFailed: error => {
            root._writing = false
            root._dirtyWhileWriting = false
            root._ignoreSelfChange = false
            selfChangeResetTimer.stop()
        }
        onLoaded: {
            const migratedFluid = configOptionsJsonAdapter.background.widgets.visualizer.style === "fluid"
            if (migratedFluid)
                configOptionsJsonAdapter.background.widgets.visualizer.style = "wave"
            root.ready = true
            if (migratedFluid)
                fileWriteTimer.restart()
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                writeAdapter();
            }
        }

        JsonAdapter {
            id: configOptionsJsonAdapter

            property string panelFamily: "ii" // "ii", "waffle"

            property JsonObject policies: JsonObject {
                property int weeb: 1 // 0: No | 1: Open | 2: Closet
            }

            property JsonObject appearance: JsonObject {
                property bool extraBackgroundTint: true
                property int fakeScreenRounding: 0 // 0: None | 1: Always | 2: When not fullscreen
                property JsonObject fonts: JsonObject {
                    property string main: "Google Sans Flex"
                    property string numbers: "Google Sans Flex"
                    property string title: "Google Sans Flex"
                    property string iconNerd: "JetBrains Mono NF"
                    property string monospace: "JetBrains Mono NF"
                    property string reading: "Readex Pro"
                    property string expressive: "Space Grotesk"
                }
                property JsonObject transparency: JsonObject {
                    property bool enable: false
                    property bool automatic: true
                    property real backgroundTransparency: 0.11
                    property real contentTransparency: 0.57
                    property real blurOpacity: 0.85 // Panel alpha while niri blur is enabled
                }
                property JsonObject wallpaperTheming: JsonObject {
                    property bool enableAppsAndShell: true
                    property bool enableQtApps: true
                    property bool enableTerminal: true
                    property JsonObject terminalGenerationProps: JsonObject {
                        property bool forceDarkMode: false
                    }
                }
                // User template names excluded from the Matugen invocation.
                property list<string> matugenDisabled: ["waybar", "swaync", "swayosd", "swaylock"]
                property string gtkTheme: "default"
                property JsonObject palette: JsonObject {
                    property string type: "scheme-neutral" // Auto uses Matugen's scheme-smart.
                    property string accentColor: ""
                }
            }

            property JsonObject audio: JsonObject {
                // Values in %
                property bool overamplify: true
                property JsonObject protection: JsonObject {
                    // Prevent sudden bangs
                    property bool enable: false
                    property real maxAllowedIncrease: 10
                    property real maxAllowed: 99
                }
            }

            property JsonObject profile: JsonObject {
                property string avatarPath: ""
                property string avatarPicture: ""
                property string descriptionText: "::distro::"
                property string displayName: ""

            }

            property JsonObject apps: JsonObject {
                property string bluetooth: "kcmshell6 kcm_bluetooth"
                property string network: "kcmshell6 kcm_networkmanagement"
                property string manageUser: "kcmshell6 kcm_users"
                property string networkEthernet: "kcmshell6 kcm_networkmanagement"
                property string taskManager: "plasma-systemmonitor --page-name Processes"
                property string terminal: "ghostty" // This is only for shell actions
                property string volumeMixer: "if command -v pavucontrol-qt >/dev/null 2>&1; then exec pavucontrol-qt; else exec pavucontrol; fi"
                // [{from, to}] — window app IDs remapped before bar/dock icon lookup
                property list<var> idSubstitutions: [{ "from": "", "to": "" }]
            }

            property JsonObject cliphist: JsonObject {
                // Enforced by services/Cliphist.qml on every refresh; also applied
                // via `cliphist -max-items N store` when the watcher is in autostart.
                property int maxEntries: 700
            }

            property JsonObject clipboard: JsonObject {
                property bool showIndexNumbers: true
                property int imagePreviewHeight: 68
                property bool closeOnCopy: true
            }

            property JsonObject wellbeing: JsonObject {
                property bool enable: configOptionsJsonAdapter.background.widgets.screentime.enable
                property int dailyLimit: 0
                property var appLimits: ({})
            }

            property JsonObject background: JsonObject {
                property string lockWall: ""
                property bool widgetsLocked: false
                property bool showGrid: true
                property bool showSnapLines: true
                property JsonObject widgets: JsonObject {
                    property JsonObject glass: JsonObject {
                        property bool enable: false
                    }
                    property JsonObject clock: JsonObject {
                        property bool enable: true
                        property bool disableOnLock: false
                        property real x: 60
                        property real y: 144
                        property string style: "cookie"        // "cookie", "digital", "pixel", "cardinal", "bubble", "orbit"
                        property string color: ""
                        property string styleLocked: "pixel"   // "cookie", "digital", "pixel", "cardinal", "bubble", "orbit"
                        property JsonObject cookie: JsonObject {
                            property int sides: 14
                            property string dialNumberStyle: "numbers" // Options: "dots" , "numbers", "full" , "none"
                            property string hourHandStyle: "fill"     // Options: "classic", "fill", "hollow", "hide"
                            property string minuteHandStyle: "medium" // Options "classic", "thin", "medium", "bold", "hide"
                            property string secondHandStyle: "dot"    // Options: "dot", "line", "classic", "hide"
                            property string dateStyle: "bubble"       // Options: "border", "rect", "bubble" , "hide"
                            property bool timeIndicators: false
                            property bool hourMarks: false
                            property bool dateInClock: true
                            property bool constantlyRotate: false
                            property bool useSineCookie: false
                        }
                        property JsonObject digital: JsonObject {
                            property bool adaptiveAlignment: true
                            property bool showDate: true
                            property bool animateChange: true
                            property bool vertical: false
                            property JsonObject font: JsonObject {
                                property string family: "Google Sans Flex"
                                property real weight: 350
                                property real width: 100
                                property real size: 90
                                property real roundness: 0
                            }
                        }
                        property JsonObject pixel: JsonObject {
                            property string orientation: "vertical"
                        }
                        property JsonObject quote: JsonObject {
                            property bool enable: false
                            property string text: ""
                            property bool followClock: false
                        }
                    }
                    property JsonObject weather: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                        property string sizeMode: "1x3"
                    }

                    property JsonObject calendar: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                        property string sizeMode: "2x2"
                    }
                    property JsonObject worldClock: JsonObject {
                        property bool enable: false
                        property list<string> timezones: ["Australia/Sydney", "Asia/Tokyo", "Europe/London", "America/New_York"]
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property string sizeMode: "2x2" 
                    }

                    property JsonObject notes: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                    }

                    property JsonObject userCard: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                    }

                    property JsonObject images: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                    }

                    property JsonObject visualizer: JsonObject {
                        property bool enable: true
                        property string placementStrategy: "free"
                        property real x: 0
                        property real y: 840
                        property string style: "bars" // "bars", "mirror", "aurora", "ring", "ringWave", "dots", "halo", "wave"
                        property string colorSource: "theme" // "theme", "cover"
                        property real sensitivity: 1
                        property int height: 260 // mirror, aurora, dots and wave
                        property int ringSize: 380
                    }

                    property JsonObject resources: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 48
                        property real y: 804
                        property bool vertical: false
                    }

                    property JsonObject media: JsonObject {
                        property bool enable: true
                        property bool showControls: true
                        property bool showLyrics: false
                        property bool showTitles: true
                        property string backgroundShape: "Cookie4Sided"
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 1464
                        property real y: 804
                    }

                    property JsonObject customText: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 648
                        property real y: 312
                        property real z: 0
                        property string content: "Hello world"
                        property string fontFamily: "Caveat"
                        property bool useCustomFont: false
                        property int fontSize: 72
                        property string color: "" // "" = automatic, otherwise an Appearance color name
                        property string alignment: "center" // "left", "center", "right"
                        property bool shadow: true
                    }

                    property JsonObject github: JsonObject {
                        property bool enable: false
                        property string username: "sabamdarif"
                        property string placementStrategy: "free"
                        property real x: 864
                        property real y: 156
                        property real z: 0
                    }

                    property JsonObject screentime: JsonObject {
                        property bool enable: true
                        property string sizeMode: "2x2"
                        property string placementStrategy: "free"
                        property real x: 1584
                        property real y: 132
                        property real z: 0
                    }

                    property JsonObject ducky: JsonObject {
                        property bool enable: false
                        property string sizeMode: "2x2"
                        property string placementStrategy: "free"
                        property real x: 48
                        property real y: 444
                        property real z: 0
                        property string pet: "psyduck"
                        property bool showThoughtCloud: true
                        property string thoughtText: ""
                        property real imageScale: 1.0
                    }
                }
                property list<string> screenList: [] 
                property string wallpaperPath: ""
                property list<string> recentWallpapers: [] // Currently applied wallpaper first, then the 4 previous ones
                property bool centeredWallpaper: false
                property string centeredWallpaperShape: "Cookie12Sided"
                property int centeredWallpaperSize: 553
                property string centeredWallpaperColor: "tertiary"
                property bool centeredWallpaperOnlyWhenLocked: false
                property string wallpaperAnimation: "Doom"
                property bool enableWallpaperPreview: false
                property string thumbnailPath: ""
                property bool hideWhenFullscreen: true
                property JsonObject liveWallpaper: JsonObject {
                    property bool pauseOnBattery: false
                    property real pauseBelowPercent: 0
                }
                property JsonObject parallax: JsonObject {
                    property bool vertical: false
                    property bool autoVertical: false
                    property bool enableWorkspace: true
                    property real workspaceZoom: 1.0 // Relative to wallpaper size
                    property bool enableSidebar: true
                    property real widgetsFactor: 1.2
                }
            }

            property JsonObject bar: JsonObject {
                property JsonObject autoHide: JsonObject {
                    property bool enable: false
                    property int hoverRegionWidth: 2
                    property bool pushWindows: false
                }
                property bool bottom: false // Instead of top
                property int cornerStyle: 4 // 0: Hug | 1: Float | 2: Dynamic Island | 3: M3 | 4: M3 Hug
                property bool floatStyleShadow: true // Show shadow behind bar when cornerStyle == 1 (Float)
                property string borderless: "pills"
                property string topLeftIcon: "spark" // Options: "distro" or any icon name in ~/.config/quickshell/ii/assets/icons
                property bool showBackground: true
                property bool verbose: true
                property bool vertical: false
                property JsonObject dynamicIsland: JsonObject {
                    property string visualizerStyle: "dots" // "dots", "wave", "none"
                    property bool showMediaControls: false
                    property bool expandOnHover: true
                    property int hoverExpandDelay: 250
                    property bool autoExpand: true
                    property int autoExpandDuration: 4500
                    property bool splitMode: false
                    property bool secondIsland: true
                    property list<string> secondIslandKinds: ["call", "recording", "timer", "download", "media"]
                    property list<string> pinned: ["weather"]
                    property bool lyrics: true
                    property bool lyricsPill: true
                    property bool lyricsCard: true
                    property bool albumTint: true
                    property bool uniformHeight: false
                    property bool albumColors: true
                    property bool privacyIndicators: true
                    property bool privacyIndicatorAnimated: false
                    property bool displayActivity: true
                    property list<string> privacyIgnoredApps: ["easyeffects", "quickshell", "cava"]
                    property bool clipboard: true
                    property bool screenshots: true
                    property bool bluetooth: true
                    property bool audioOutput: true
                    property bool weatherAlerts: true
                    property bool systemLoad: true
                    property int systemLoadThreshold: 90
                    property bool updatesIndicator: true
                    property bool liveActivities: true
                    property bool network: true
                    property bool anchor: true
                    property bool anchorDate: true
                    property string anchorFont: "expressive" // expressive | numbers | monospace | main
                    property bool anchorAlwaysTime: false
                    property bool watchRatings: false
                    property bool callActivity: true
                    property string callLeaveShortcut: ""
                    property int memoryThreshold: 90
                    property int gpuThreshold: 90
                    property real volumeMax: 1.5
                    property bool hoverExpandsMessages: true
                    property bool fullscreenPeek: true
                    property bool fullscreenFeedback: true
                    property bool fullscreenCatchUp: true
                    property bool fullscreenMessages: true
                    property int fullscreenHoverDelay: 350 // ms
                    property list<string> fullscreenGameClasses: ["steam_app_", "gamescope", "minecraft", "retroarch"]
                    property bool fullscreenGameQuiet: true
                    property string downloadDetection: "files"
                    property int shelfExpireHours: 2
                    property bool shelfClearOnBoot: true
                    property string linkDownloadDir: ""
                    property list<string> mutedConversations: []
                    property list<string> mutedConversationsUntil: []
                    property list<string> priorityNotificationApps: ["whatsapp", "telegram", "discord"]
                    property list<string> caseArtDevices: []
                    property bool pauseOnHeadphonesDisconnect: true
                    property bool followHeadphones: true
                    property bool hardware: true
                    property int slowChargerWatts: 25
                    property int hotTemperature: 90
                    property string leftWidget: "none"
                    property string rightWidget: "none"
                    property string leftPin: "auto"
                    property string middlePin: "auto"
                    property string rightPin: "auto"
                }
                property JsonObject resources: JsonObject {
                    property string style: "filled"
                    property bool showValue: false
                    property bool alwaysShowSwap: false
                    property bool alwaysShowCpu: true
                    property bool alwaysShowCpuTemp: true
                    property bool alwaysShowDisk: true
                    property bool alwaysShowRam: true
                    property int memoryWarningThreshold: 95
                    property int swapWarningThreshold: 85
                    property int cpuWarningThreshold: 90
                }
                property JsonObject divider: JsonObject {
                    property string style: "dot" // rect - dot - space
                    property int spacing: 20
                }

                property JsonObject layouts: JsonObject {
                    property list<string> leftLayout: ["workspaces", "networkSpeed", "resources"]
                    property list<string> middleLayout: ["updatesCount", "clockWidget", "privacyIndicator"]
                    property list<string> rightLayout: ["removableDrive", "sysTray", "batteryIndicator", "systemIcons"]
                }
                property JsonObject removableDrive: JsonObject {
                    property bool alwaysShow: false
                }
                
                property list<string> screenList: [] // List of names, like "eDP-1", find out with 'niri msg outputs' command
                property JsonObject utilButtons: JsonObject {
                    property bool showScreenSnip: true
                    property bool showColorPicker: true
                    property bool showMicToggle: false
                    property bool showWallpaperToggle: false
                    property bool showDarkModeToggle: true
                    property bool showPerformanceProfileToggle: false
                }

                property JsonObject workspaces: JsonObject {
                    property int shown: 10
                    property string indicatorStyle: "dot" // "dot", "number", "han", "roman"
                    property int showNumberDelay: 300 // milliseconds
                    property bool useNerdFont: false
                }
                property JsonObject weather: JsonObject {
                    property bool enable: false
                    property bool enableGPS: true // Use system Location Services when enabled
                    property string city: "" // Fallback or selected city name
                    property real latitude: 0 // Selected city latitude when using manual city
                    property real longitude: 0 // Selected city longitude when using manual city
                    property bool hasCityCoordinates: false
                    property bool useUSCS: false // Instead of metric (SI) units
                    property int fetchInterval: 10 // minutes
                }
                property JsonObject indicators: JsonObject {
                    property JsonObject notifications: JsonObject {
                        property bool showUnreadCount: false
                    }
                }
                property JsonObject privacy: JsonObject {
                    property bool showCamera: true
                    property bool showMicrophone: true
                    property bool showScreenShare: true
                }
                property JsonObject tooltips: JsonObject {
                    property bool clickToShow: false
                }
                property JsonObject media: JsonObject {
                    property string preferredPlayer: ""
                    property bool alwaysVisible: false
                    property bool onlyTitle: false
                    property int maxWidth: 280
                    property int minWidth: 100
                }
            }

            property JsonObject battery: JsonObject {
                property int low: 20
                property int critical: 5
                property int full: 100
                property bool automaticSuspend: true
                property int suspend: 3
            }

            property JsonObject conflictKiller: JsonObject {
                property bool autoKillNotificationDaemons: false
                property bool autoKillTrays: false
            }

            property JsonObject dock: JsonObject {
                property bool enable: false
                property bool showBackground: true
                property bool showPinButton: true
                property bool showAppsButton: true
                property bool showMedia: true
                property bool monochromeIcons: true
                property real height: 60
                property real hoverRegionHeight: 2
                property bool pinnedOnStartup: false
                property bool hoverToReveal: true // When false, only reveals on empty workspace
                property list<string> pinnedApps: [ // IDs of pinned entries
                    "app.zen_browser.zen", "com.mitchellh.ghostty", "org.gnome.nautilus"
                ]
                property list<string> ignoredAppRegexes: []
            }

            property JsonObject interactions: JsonObject {
                property JsonObject scrolling: JsonObject {
                    property bool fasterTouchpadScroll: false // Enable faster scrolling with touchpad
                    property int mouseScrollDeltaThreshold: 120 // delta >= this then it gets detected as mouse scroll rather than touchpad
                    property int mouseScrollFactor: 120
                    property int touchpadScrollFactor: 300
                }
                // Some compositors leave out 1 pixel on the right for interactions
                property JsonObject deadPixelWorkaround: JsonObject {
                    property bool enable: false
                }
            }

            property JsonObject language: JsonObject {
                property string ui: "auto"
            }

            property JsonObject light: JsonObject {
                property JsonObject night: JsonObject {
                    property bool automatic: false
                    property bool useLocation: false
                    property string from: "19:00" // Format: "HH:mm", 24-hour time
                    property string to: "06:30"   // Format: "HH:mm", 24-hour time
                    property int colorTemperature: 3883
                }
            }

            property JsonObject location: JsonObject {
                property bool enable: false
                property string source: "auto" // "auto" (GeoClue2), "manual" (city or coordinates)
                property string city: ""
                property real latitude: 0
                property real longitude: 0
                property bool hasManualCoordinates: false
            }

            property JsonObject lock: JsonObject {
                property bool launchOnStartup: false
                property string idleTimeout: "5 minutes"
                property bool showWidgets: true
                property bool showMedia: true
                property bool showToolbars: true
                // Put the machine to sleep a short while after the screen locks
                property bool suspendOnLock: true
                property int suspendDelaySec: 60
                property JsonObject blur: JsonObject {
                    property bool enable: true
                    property real radius: 100
                    property real extraZoom: 1.1
                    property int size: 20
                }
                property JsonObject security: JsonObject {
                    property bool unlockKeyring: true
                    property bool requirePasswordToPower: false
                }
                property bool materialShapeChars: true
            }

            property JsonObject media: JsonObject {
                // Attempt to remove dupes (the aggregator playerctl one and browsers' native ones when there's plasma browser integration)
                property bool filterDuplicatePlayers: true
            }

            property JsonObject networking: JsonObject {
                property string userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
            }

            property JsonObject notifications: JsonObject {
                property int timeout: 1000
                property string position: "top_right"
                property JsonObject github: JsonObject {
                    property bool enable: false
                    property string authSource: "auto" // "auto", "keyring", "gh"
                    property int pollIntervalSec: 60
                    property bool participatingOnly: false
                    property bool notifyExistingOnStartup: false
                    property bool markReadOnOpen: true
                    property bool autoDismissRead: true
                }
            }

            property JsonObject osd: JsonObject {
                property int timeout: 1000
                property bool enableVolume: true
                property bool enableBrightness: true
                property bool enableCapsLock: true
                property bool enableNumLock: true
                property bool enableMicMute: true
            }

            // Only read by modules/ii/overview, whose loader is currently
            // active: false — there is no settings UI for these any more.
            property JsonObject regionSelector: JsonObject {
                property JsonObject targetRegions: JsonObject {
                    property bool content: true
                    property bool showLabel: false
                    property real contentRegionOpacity: 0.8
                    property int selectionPadding: 5
                }
                property JsonObject rect: JsonObject {
                    property bool showAimLines: true
                }
                property JsonObject circle: JsonObject {
                    property int strokeWidth: 6
                    property int padding: 10
                }
            }

            property JsonObject resources: JsonObject {
                property int updateInterval: 3000
                property int historyLength: 60
            }

            property JsonObject tray: JsonObject {
                property bool monochromeIcons: true
                property bool showItemId: false
                property bool invertPinnedItems: true // Makes the below a whitelist for the tray and blacklist for the pinned area
                property list<var> pinnedItems: [ "Fcitx" ]
                property bool filterPassive: true
            }

            property JsonObject search: JsonObject {
                property int nonAppResultDelay: 30 // This prevents lagging when typing
                property string engineBaseUrl: "https://www.google.com/search?q="
                property list<string> excludedSites: ["quora.com", "facebook.com"]
                property bool sloppy: true // Uses levenshtein distance based scoring instead of fuzzy sort. Very weird.
                property JsonObject providers: JsonObject {
                    property bool files: true
                    property bool calculator: true
                    property bool settings: true
                }
                property list<string> searchLocations: ["~", "~/Documents", "~/Downloads", "~/Pictures", "~/Videos", "~/Projects"]
                property JsonObject imageSearch: JsonObject {
                    property string imageSearchEngineBaseUrl: "https://lens.google.com/uploadbyurl?url="
                    property bool useCircleSelection: false
                }
            }

            property JsonObject sidebar: JsonObject {
                property bool banner: false
                property bool mediaPlayer: false
                property bool calendar: true
                property string bannerImage: ""
                property bool keepRightSidebarLoaded: true
                property JsonObject cornerOpen: JsonObject {
                    property bool enable: true
                    property bool bottom: false
                    property bool valueScroll: true
                    property bool clickless: false
                    property int cornerRegionWidth: 250
                    property int cornerRegionHeight: 5
                    property bool visualize: false
                    property bool clicklessCornerEnd: true
                    property int clicklessCornerVerticalOffset: 1
                }

                property JsonObject quickToggles: JsonObject {
                    property string style: "android" // Options: classic, android
                    property JsonObject android: JsonObject {
                        property int columns: 5
                        property list<var> toggles: [
                            { "size": 2, "type": "network" },
                            { "size": 2, "type": "bluetooth" },
                            { "size": 1, "type": "nightLight" },
                            { "size": 1, "type": "audio" },
                            { "size": 1, "type": "idleInhibitor" },
                            { "size": 1, "type": "colorPicker" },
                            { "size": 2, "type": "darkMode" },
                            { "size": 1, "type": "screenProject" }
                        ]
                    }
                }

                property JsonObject quickSliders: JsonObject {
                    property bool enable: false
                    property bool showMic: true
                    property bool showVolume: true
                    property bool showBrightness: true
                }
            }

            property JsonObject custom: JsonObject {
                property string distroIcon: ""
                property bool colorizeIcon: true
            }

            property JsonObject sounds: JsonObject {
                property bool battery: true
                property bool pomodoro: false
                property bool notification: true
                property bool volumeChanged: false
                property string theme: "freedesktop"
                property string batteryOverride: ""
                property string pomodoroOverride: ""
                property string notificationOverride: ""
                property string volumeChangedOverride: ""
            }

            property JsonObject time: JsonObject {
                // https://doc.qt.io/qt-6/qtime.html#toString
                property string format: "h:mm ap"
                property string shortDateFormat: "dd/MM"
                property string dateWithYearFormat: "dd/MM/yyyy"
                property string dateFormat: "ddd, dd/MM"
                property JsonObject pomodoro: JsonObject {
                    property int breakTime: 300
                    property int cyclesBeforeLongBreak: 4
                    property int focus: 1800
                    property int longBreak: 900
                }
                property bool secondPrecision: false
            }

            property JsonObject updates: JsonObject {
                property bool enableCheck: true
                property int checkInterval: 120 // minutes
                property int adviseUpdateThreshold: 75 // packages
                property int stronglyAdviseUpdateThreshold: 200 // packages
            }
            
            property JsonObject wallpaperSelector: JsonObject {
                property bool useSystemFileDialog: false
                property bool showBlurBackground: false
                property string userPath: "/home/sabamdarif/Pictures/wallpapers" // Wallpaper folder, set from the desktop right-click menu
                property string liveWallpapersPath: "/home/sabamdarif/Pictures/Live_Wallpaper" // Live wallpaper folder, set from the desktop right-click menu
                property int columns: 4
                property bool closeAfterSelection: true
                property int changeInterval: 0
                property string wallhavenApiKey: "" // fallback; keyring ("/wallhaven <key>") takes precedence
                property string wallhavenCategories: "000"
                property string wallhavenPurity: "000"
                property string wallhavenSorting: "toplist"
                property string wallhavenOrder: "asc"
                property string wallhavenRatios: "16x9"
                property string wallhavenColors: ""
                property string wallhavenTopRange: "1y"
            }

            property JsonObject windows: JsonObject {
                property bool showTitlebar: true // Client-side decoration for shell apps
                property bool centerTitle: true
            }

            property JsonObject firewall: JsonObject {
                property bool portWatchAutoRefresh: false
                property int portWatchIntervalMs: 5000
                property bool lockdownActive: false
                property string lockdownSavedIncoming: "deny"
                property string lockdownSavedOutgoing: "allow"
                property string lockdownSavedRouted: "deny"
            }

            property JsonObject hacks: JsonObject {
                property int arbitraryRaceConditionDelay: 20 // milliseconds
            }

            property JsonObject workSafety: JsonObject {
                property JsonObject enable: JsonObject {
                    property bool wallpaper: false
                    property bool clipboard: false
                }
                property JsonObject triggerCondition: JsonObject {
                    property list<string> networkNameKeywords: ["airport", "cafe", "college", "company", "eduroam", "free", "guest", "public", "school", "university"]
                    property list<string> fileKeywords: ["anime", "booru", "ecchi", "hentai", "yande.re", "konachan", "breast", "nipples", "pussy", "nsfw", "spoiler", "girl"]
                    property list<string> linkKeywords: ["hentai", "porn", "sukebei", "hitomi.la", "rule34", "gelbooru", "fanbox", "dlsite"]
                }
            }
        }
    }
}
