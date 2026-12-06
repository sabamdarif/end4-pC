import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

ContentPage {
    id: page
    bottomContentPadding: 35

    readonly property bool useTwoColumns: width <= 0 || width >= 560
    property bool hasLoaded: false
    property int expectedGpuCount: 1
    property string cpu: ""
    property string cpuDetails: ""
    property var gpus: []
    property string gpu: ""
    property string memory: ""
    property string swap: ""
    property string disk: ""
    property string diskDetails: ""
    property string shell: ""
    property string shellVersion: ""
    property string compositorVersion: ""
    property string quickshellVersion: ""
    property string packages: ""
    property string installAge: ""
    property string installDate: ""
    property string kernelVersion: ""
    property string architecture: ""
    property string osBuildId: ""
    property string deviceVendor: ""
    property string deviceModel: ""
    property string deviceDisplayName: ""
    property string boardName: ""
    property string biosVersion: ""
    property string biosDate: ""
    readonly property bool refreshing: collectProc.running

    readonly property var gpuList: {
        if (page.hasLoaded) {
            if (page.gpus && page.gpus.length > 0)
                return page.gpus
            return [{
                name: page.gpu || Translation.tr("N/A"),
                vendor: "",
                driver: "",
                role: "",
                pciSlot: "",
                vram: "",
                primary: true
            }]
        }
        return Array.from({length: Math.max(1, page.expectedGpuCount)}, (_, i) => ({
            name: Translation.tr("Loading..."),
            vendor: "",
            driver: "",
            role: page.expectedGpuCount > 1 ? (i === 0 ? "Integrated" : "Discrete") : "",
            pciSlot: "",
            vram: "",
            primary: i === 0
        }))
    }
    readonly property string resolvedLogoPath: SystemInfo.logo ? Quickshell.iconPath(SystemInfo.logo, true) : ""
    readonly property string displaySummary: {
        if (Quickshell.screens.length === 0) return ""
        return Quickshell.screens.map(s => {
            const scale = s.devicePixelRatio && s.devicePixelRatio !== 1 ? ` (${s.devicePixelRatio}x)` : ""
            return `${s.name}: ${s.width}×${s.height}${scale}`
        }).join(" · ")
    }
    readonly property string batterySummary: {
        if (!Battery.available) return ""
        const pct = `${Math.round(Battery.percentage * 100)}%`
        const parts = [pct]
        if (Battery.health > 0) parts.push(Translation.tr("Health %1%").arg(Math.round(Battery.health)))
        if (Battery.chargeCycles > 0) parts.push(Translation.tr("%1 cycles").arg(Battery.chargeCycles))
        return parts.join(" · ")
    }

    property bool copied: false

    Timer {
        id: copiedResetTimer
        interval: 1800
        repeat: false
        onTriggered: page.copied = false
    }

    function copyValue(text) {
        if (!text || text === "") return
        Quickshell.clipboardText = text
        page.copied = true
        copiedResetTimer.restart()
    }

    function refreshInfo() {
        if (collectProc.running) return
        collectProc.running = true
    }

    function applyInfo(data) {
        page.deviceVendor = data.deviceVendor ?? ""
        page.deviceModel = data.deviceModel ?? ""
        page.deviceDisplayName = data.deviceDisplayName ?? ""
        page.boardName = data.boardName ?? ""
        page.biosVersion = data.biosVersion ?? ""
        page.biosDate = data.biosDate ?? ""
        page.cpu = data.cpu ?? ""
        page.cpuDetails = data.cpuDetails ?? ""
        page.gpus = Array.isArray(data.gpus) ? data.gpus : []
        page.gpu = data.gpu ?? ""
        page.memory = data.memory ?? ""
        page.swap = data.swap ?? ""
        page.disk = data.disk ?? ""
        page.diskDetails = data.diskDetails ?? ""
        page.shell = data.shell ?? ""
        page.shellVersion = data.shellVersion ?? ""
        page.compositorVersion = data.compositorVersion ?? ""
        page.quickshellVersion = data.quickshellVersion ?? ""
        page.packages = data.packages ?? ""
        page.installAge = data.installAge ?? ""
        page.installDate = data.installDate ?? ""
        page.kernelVersion = data.kernelVersion ?? ""
        page.architecture = data.architecture ?? ""
        page.osBuildId = data.osBuildId ?? ""
        page.hasLoaded = true
        if (page.gpus.length > 0) {
            page.expectedGpuCount = page.gpus.length
            layoutCacheFile.setText(JSON.stringify({ gpuCount: page.gpus.length }))
        }
    }

    function buildSummaryText() {
        const lines = []
        if (SystemInfo.distroName) lines.push(`OS: ${SystemInfo.distroName}${page.osBuildId ? " (" + page.osBuildId + ")" : ""}`)
        if (page.deviceDisplayName) lines.push(`Model: ${page.deviceDisplayName}`)
        if (page.kernelVersion) lines.push(`Kernel: ${page.kernelVersion}${page.architecture ? " (" + page.architecture + ")" : ""}`)
        if (SystemInfo.hostname) lines.push(`Host: ${SystemInfo.username}@${SystemInfo.hostname}`)
        if (page.compositorVersion || SystemInfo.desktopEnvironment) {
            const session = [page.compositorVersion || SystemInfo.desktopEnvironment, SystemInfo.windowingSystem].filter(Boolean).join(" / ")
            lines.push(`Session: ${session}`)
        }
        if (page.quickshellVersion) lines.push(`Quickshell: ${page.quickshellVersion}`)
        if (page.shellVersion || page.shell) lines.push(`Shell: ${page.shellVersion || page.shell}`)
        if (page.cpu) lines.push(`CPU: ${page.cpu}${page.cpuDetails ? " (" + page.cpuDetails + ")" : ""}`)
        if (page.gpus.length > 0) {
            for (let i = 0; i < page.gpus.length; i++) {
                const g = page.gpus[i]
                const label = g.role ? `GPU (${g.role})` : "GPU"
                const extras = [g.driver ? `driver: ${g.driver}` : "", g.vram ? `VRAM: ${g.vram}` : ""].filter(Boolean).join(", ")
                lines.push(`${label}: ${g.name}${extras ? " [" + extras + "]" : ""}`)
            }
        } else if (page.gpu) {
            lines.push(`GPU: ${page.gpu}`)
        }
        if (page.memory) lines.push(`Memory: ${page.memory}${page.swap ? " (Swap: " + page.swap + ")" : ""}`)
        if (page.disk) lines.push(`Disk: ${page.disk}${page.diskDetails ? " (" + page.diskDetails + ")" : ""}`)
        if (page.packages) lines.push(`Packages: ${page.packages}`)
        if (page.installAge) lines.push(`Install Age: ${page.installAge}${page.installDate ? " (" + page.installDate + ")" : ""}`)
        return lines.join("\n")
    }

    function runSystemUpdate() {
        Quickshell.execDetached([
            Config.options.apps.terminal, "-e",
            "fish", "-i", "-l", "-c",
            "yay -Syu --combinedupgrade=false; echo; read -P 'Press Enter to close '"
        ])
        Qt.callLater(() => GlobalStates.settingsOpen = false)
    }

    FileView {
        id: layoutCacheFile
        path: FileUtils.trimFileProtocol(`${Directories.cache}/about_layout.json`)
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: drmCard1Probe
        path: "/sys/class/drm/card1/device/vendor"
        blockLoading: true
        printErrors: false
    }

    Process {
        id: collectProc
        running: false
        command: ["python3", Quickshell.shellPath("scripts/system/system_info.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim()
                if (!raw) return
                try {
                    page.applyInfo(JSON.parse(raw))
                } catch (e) {
                    console.warn("[About] Failed to parse system_info.py output:", e)
                }
            }
        }
    }

    Component.onCompleted: {
        let cachedCount = 0
        try {
            const rawCache = layoutCacheFile.text().trim()
            if (rawCache) {
                const parsed = JSON.parse(rawCache)
                if (parsed && parsed.gpuCount >= 1)
                    cachedCount = parsed.gpuCount
            }
        } catch (_) {}
        if (cachedCount >= 1)
            page.expectedGpuCount = cachedCount
        else if (drmCard1Probe.text().trim() !== "")
            page.expectedGpuCount = 2
        page.refreshInfo()
    }

    component InfoRow: Item {
        id: row
        property string rowIcon: ""
        property string label: ""
        property string value: ""
        property string detail: ""

        Layout.fillWidth: true
        implicitHeight: Math.max(48, rowContent.implicitHeight + 8)

        RowLayout {
            id: rowContent
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 12

            OptionalMaterialSymbol {
                icon: row.rowIcon
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnSurfaceVariant
                Layout.alignment: Qt.AlignVCenter
            }

            StyledText {
                text: row.label
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.colors.colOnSurface
                Layout.minimumWidth: 100
                Layout.maximumWidth: 180
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: row.value
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }

                StyledText {
                    visible: row.detail !== ""
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: row.detail
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
            }
        }
    }

    // Top Hero Card: Distro logo, Distro name, Model name, and Kernel info
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 10
        implicitHeight: Math.max(156, heroRow.implicitHeight + 44)
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer1

        RowLayout {
            id: heroRow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: 22
            }
            spacing: 20

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 104
                implicitHeight: 104
                radius: Appearance.rounding.normal
                color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.9)

                IconImage {
                    visible: page.resolvedLogoPath !== ""
                    anchors.centerIn: parent
                    implicitWidth: 68
                    implicitHeight: 68
                    source: page.resolvedLogoPath
                }

                CustomIcon {
                    visible: page.resolvedLogoPath === ""
                    anchors.centerIn: parent
                    width: 68
                    height: 68
                    source: SystemInfo.distroIcon
                    colorize: true
                    color: Appearance.colors.colPrimary
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 4

                StyledText {
                    Layout.fillWidth: true
                    text: SystemInfo.distroName
                    font.pixelSize: Appearance.font.pixelSize.hugeass
                    font.weight: Font.ExtraBold
                    color: Appearance.colors.colOnSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    visible: !page.hasLoaded || (page.deviceDisplayName || SystemInfo.hostname) !== ""
                    Layout.fillWidth: true
                    text: page.deviceDisplayName || (page.hasLoaded ? SystemInfo.hostname : Translation.tr("Loading..."))
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurfaceVariant
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const k = page.kernelVersion || Translation.tr("Loading...")
                        const base = Translation.tr("Kernel %1").arg(k)
                        return page.architecture ? `${base} · ${page.architecture}` : base
                    }
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }

                Row {
                    id: colorRow
                    Layout.topMargin: 6
                    spacing: -6

                    Repeater {
                        model: [
                            Appearance.m3colors.m3primary,
                            Appearance.m3colors.m3secondary,
                            Appearance.m3colors.m3tertiary,
                            Appearance.m3colors.m3error,
                            Appearance.m3colors.m3primaryContainer,
                            Appearance.m3colors.m3secondaryContainer,
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: 26
                            height: 26
                            radius: width / 2
                            color: modelData
                            z: index
                            border.width: 2
                            border.color: Appearance.colors.colLayer1
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: 6

                IconToolbarButton {
                    text: page.copied ? "check" : "content_copy"
                    toggled: page.copied
                    onClicked: page.copyValue(page.buildSummaryText())

                    StyledToolTip {
                        text: page.copied ? Translation.tr("Copied") : Translation.tr("Copy system info")
                    }
                }

                IconToolbarButton {
                    text: "refresh"
                    enabled: !page.refreshing
                    onClicked: {
                        page.refreshInfo()
                        Updates.refresh()
                    }

                    StyledToolTip {
                        text: Translation.tr("Refresh")
                    }
                }
            }
        }
    }

    // Hardware Category
    ContentSection {
        icon: "memory"
        shape: MaterialShape.Shape.Pentagon
        title: Translation.tr("Hardware")

        GridLayout {
            columns: page.useTwoColumns ? 2 : 1
            Layout.fillWidth: true
            rowSpacing: 8
            columnSpacing: 8

            AboutCard {
                icon: "planner_review"
                iconShape: MaterialShape.Shape.Pentagon
                label: Translation.tr("CPU")
                value: page.cpu || Translation.tr("Loading...")
                subtitle: page.hasLoaded ? page.cpuDetails : Translation.tr("Loading...")
                reserveSubtitleSpace: true
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            AboutCard {
                icon: "memory"
                iconShape: MaterialShape.Shape.Clover4Leaf
                label: Translation.tr("Memory")
                value: page.memory || Translation.tr("Loading...")
                subtitle: page.hasLoaded
                    ? (page.swap ? Translation.tr("Swap: %1").arg(page.swap) : "")
                    : Translation.tr("Loading...")
                reserveSubtitleSpace: true
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            Repeater {
                model: page.gpuList.length
                delegate: AboutCard {
                    required property int index
                    readonly property var gpuData: page.gpuList[index] ?? ({})

                    icon: "monitor"
                    iconShape: index % 2 === 0 ? MaterialShape.Shape.ClamShell : MaterialShape.Shape.Cookie7Sided
                    label: {
                        if (page.gpuList.length <= 1 || !gpuData.role)
                            return Translation.tr("GPU")
                        return Translation.tr("GPU (%1)").arg(Translation.tr(gpuData.role))
                    }
                    value: gpuData.name || Translation.tr("N/A")
                    subtitle: {
                        if (!page.hasLoaded) return Translation.tr("Loading...")
                        const parts = []
                        if (gpuData.driver) parts.push(Translation.tr("Driver: %1").arg(gpuData.driver))
                        if (gpuData.vram) parts.push(Translation.tr("VRAM: %1").arg(gpuData.vram))
                        return parts.join(" · ")
                    }
                    reserveSubtitleSpace: true
                    tooltipText: gpuData.pciSlot ? Translation.tr("PCI %1").arg(gpuData.pciSlot) : ""
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
            }

            AboutCard {
                icon: "storage"
                iconShape: MaterialShape.Shape.Cookie6Sided
                label: Translation.tr("Storage")
                value: page.disk || Translation.tr("Loading...")
                subtitle: page.hasLoaded ? page.diskDetails : Translation.tr("Loading...")
                reserveSubtitleSpace: true
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.columnSpan: (page.useTwoColumns && page.gpuList.length % 2 === 0) ? 2 : 1
            }
        }

        GroupedList {
            Layout.topMargin: 4

            InfoRow {
                visible: !page.hasLoaded || page.deviceDisplayName !== ""
                rowIcon: "computer"
                label: Translation.tr("Device Model")
                value: page.hasLoaded ? page.deviceDisplayName : Translation.tr("Loading...")
                detail: page.boardName ? Translation.tr("Board: %1").arg(page.boardName) : ""
            }

            InfoRow {
                visible: !page.hasLoaded || page.biosVersion !== ""
                rowIcon: "developer_board"
                label: Translation.tr("Firmware / BIOS")
                value: page.hasLoaded ? page.biosVersion : Translation.tr("Loading...")
                detail: page.biosDate
            }

            InfoRow {
                visible: !page.hasLoaded || page.architecture !== ""
                rowIcon: "speed"
                label: Translation.tr("Architecture")
                value: page.hasLoaded ? page.architecture : Translation.tr("Loading...")
            }

            InfoRow {
                visible: page.displaySummary !== ""
                rowIcon: "desktop_windows"
                label: Translation.tr("Displays")
                value: page.displaySummary
            }

            InfoRow {
                visible: Battery.available
                rowIcon: "battery_android_frame_full"
                label: Translation.tr("Battery")
                value: page.batterySummary
            }
        }
    }

    // Software Category
    ContentSection {
        icon: "deployed_code"
        shape: MaterialShape.Shape.Gem
        title: Translation.tr("Software")

        GridLayout {
            columns: page.useTwoColumns ? 2 : 1
            Layout.fillWidth: true
            rowSpacing: 8
            columnSpacing: 8

            AboutCard {
                icon: "terminal"
                iconShape: MaterialShape.Shape.Gem
                label: Translation.tr("Shell")
                value: page.shellVersion || page.shell || Translation.tr("Loading...")
                reserveSubtitleSpace: true
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            AboutCard {
                icon: "package_2"
                iconShape: MaterialShape.Shape.Sunny
                label: Translation.tr("Packages")
                value: page.packages || Translation.tr("Loading...")
                reserveSubtitleSpace: true
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            AboutCard {
                icon: "update"
                iconShape: MaterialShape.Shape.Cookie9Sided
                label: Translation.tr("Updates")
                value: Updates.checking
                    ? Translation.tr("Checking...")
                    : (Updates.count === 0 ? Translation.tr("Up to date") : Translation.tr("%1 available").arg(Updates.count))
                subtitle: {
                    if (Updates.checking || Updates.count <= 0) return ""
                    const parts = []
                    if (Updates.pacmanCount > 0) parts.push(`${Updates.pacmanCount} pacman`)
                    if (Updates.aurCount > 0) parts.push(`${Updates.aurCount} AUR`)
                    if (Updates.flatpakCount > 0) parts.push(`${Updates.flatpakCount} flatpak`)
                    return parts.join(" · ")
                }
                reserveSubtitleSpace: true
                tooltipText: Translation.tr("Click to run system update")
                Layout.fillWidth: true
                Layout.fillHeight: true
                clickAction: () => page.runSystemUpdate()
            }

            AboutCard {
                icon: "timelapse"
                iconShape: MaterialShape.Shape.Cookie12Sided
                label: Translation.tr("Uptime")
                value: DateTime.uptime || Translation.tr("Loading...")
                reserveSubtitleSpace: true
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }

        GroupedList {
            Layout.topMargin: 4

            InfoRow {
                rowIcon: "deployed_code"
                label: Translation.tr("Operating System")
                value: SystemInfo.distroName
                detail: page.osBuildId ? Translation.tr("Build: %1").arg(page.osBuildId) : ""
            }

            InfoRow {
                rowIcon: "dns"
                label: Translation.tr("Kernel")
                value: page.kernelVersion || Translation.tr("Loading...")
            }

            InfoRow {
                visible: !page.hasLoaded || page.compositorVersion !== "" || SystemInfo.desktopEnvironment !== "" || SystemInfo.windowingSystem !== ""
                rowIcon: "select_window_2"
                label: Translation.tr("Compositor & Session")
                value: page.hasLoaded
                    ? ([page.compositorVersion || SystemInfo.desktopEnvironment, SystemInfo.windowingSystem].filter(Boolean).join(" · "))
                    : Translation.tr("Loading...")
            }

            InfoRow {
                visible: !page.hasLoaded || page.quickshellVersion !== ""
                rowIcon: "layers"
                label: Translation.tr("Shell Framework")
                value: page.hasLoaded ? page.quickshellVersion : Translation.tr("Loading...")
            }

            InfoRow {
                visible: !page.hasLoaded || SystemInfo.hostname !== ""
                rowIcon: "person"
                label: Translation.tr("User & Host")
                value: SystemInfo.hostname !== "" ? `${SystemInfo.username}@${SystemInfo.hostname}` : Translation.tr("Loading...")
            }

            InfoRow {
                visible: !page.hasLoaded || page.installAge !== ""
                rowIcon: "calendar_today"
                label: Translation.tr("OS Install Age")
                value: page.hasLoaded ? page.installAge : Translation.tr("Loading...")
                detail: page.installDate
            }
        }
    }
}
