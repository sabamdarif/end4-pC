import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Quickshell

ContentPage {
    id: page

    property int lastSlideshowInterval: Config.options.wallpaperSelector.changeInterval > 0
        ? Config.options.wallpaperSelector.changeInterval
        : 300000

    function displayPathFor(path) {
        return /\.(mp4|webm|mkv|avi|mov)$/i.test(path)
            ? Config.options.background.thumbnailPath
            : path
    }

    ContentSection {
        icon: "panorama"
        title: Translation.tr("Wallpaper")
        shape: MaterialShape.Shape.Clover4Leaf

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: wrapperCol.implicitHeight + 16
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colLayer1

            ColumnLayout {
                id: wrapperCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                Carousel {
                    Layout.fillWidth: true
                    implicitHeight: 280
                    largeItemWidthRatio: 0.5
                    mediumItemWidthRatio: 0.485
                    itemSpacing: 8
                    model: [
                        page.displayPathFor(Config.options.background.wallpaperPath),
                        page.displayPathFor(
                            Config.options.background.lockWall !== ""
                                ? Config.options.background.lockWall
                                : Config.options.background.wallpaperPath
                        )
                    ]
                    wheelEnabled: false
                    dragEnabled: false
                    clickAction: (index, modelData) => {
                        GlobalStates.wallpaperSelectorTarget = index === 1 ? "lockWall" : "wallpaper"
                        GlobalStates.wallpaperSelectorOpen = true
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        implicitHeight: 24
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        MaterialSymbol {
                            text: "desktop_windows"
                            iconSize: Appearance.font.pixelSize.larger
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: Translation.tr("Desktop")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer1
                        }
                        Item { Layout.fillWidth: true }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        implicitHeight: 24
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        MaterialSymbol {
                            text: "lock"
                            iconSize: Appearance.font.pixelSize.larger
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: Translation.tr("Lockscreen")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer1
                        }
                        Item { Layout.fillWidth: true }
                    }
                }
            }
        }

        GroupedList {

            ConfigSwitch {
                id: syncWallpaperSwitch
                buttonIcon: "sync"
                text: Translation.tr("Use same wallpaper for both")
                checked: Config.options.background.lockWall === ""
                onCheckedChanged: {
                    if (checked) {
                        Config.options.background.lockWall = "";
                    }
                }
            }

            ConfigSwitch {
                buttonIcon: "preview"
                text: Translation.tr("Preview wallpaper")
                checked: Config.options.background.enableWallpaperPreview
                onCheckedChanged: {
                    Config.options.background.enableWallpaperPreview = checked;
                }
            }

            ConfigComboBox {
                Layout.fillWidth: true
                buttonIcon: "texture"
                text: Translation.tr("Transitions")
                model: [
                    { displayName: Translation.tr("None"), icon: "block", value: "" },
                    { displayName: Translation.tr("Circle"), icon: "circle", value: "circleSelect" },
                    { displayName: Translation.tr("Circle Pit"), icon: "blur_circular", value: "circlePit" },
                    { displayName: Translation.tr("Magic"), icon: "auto_awesome", value: "magic" },
                    { displayName: Translation.tr("Doom"), icon: "whatshot", value: "Doom" },
                    { displayName: Translation.tr("Peel"), icon: "layers", value: "Peel" },
                    { displayName: Translation.tr("Fade"), icon: "gradient", value: "transition" },
                    { displayName: Translation.tr("Pixelate"), icon: "grain", value: "pixelate" },
                    { displayName: Translation.tr("Stripes"), icon: "texture_minus", value: "stripes" },
                    { displayName: Translation.tr("CRT"), icon: "tv", value: "crt" },
                    { displayName: Translation.tr("Dissolve"), icon: "blur_on", value: "dissolve" },
                    { displayName: Translation.tr("Glitch"), icon: "bug_report", value: "glitch" },
                    { displayName: Translation.tr("Ripple"), icon: "water", value: "ripple" },
                    { displayName: Translation.tr("Shatter"), icon: "broken_image", value: "shatter" },
                    { displayName: Translation.tr("Ink"), icon: "brush", value: "inirInk" },
                    { displayName: Translation.tr("Melt"), icon: "opacity", value: "inirMelt" },
                    { displayName: Translation.tr("Prism"), icon: "view_column", value: "inirPrism" },
                    { displayName: Translation.tr("Voronoi Shatter"), icon: "hexagon", value: "voronoi-shatter" },
                    { displayName: Translation.tr("Liquid Ripple"), icon: "waves", value: "liquid-ripple" },
                    { displayName: Translation.tr("Bounce"), icon: "keyboard_double_arrow_down", value: "bounce" },
                    { displayName: Translation.tr("Chromatic Bloom"), icon: "flare", value: "chromatic-bloom" },
                    { displayName: Translation.tr("Ink Splash"), icon: "format_color_fill", value: "ink-splash" },
                    { displayName: Translation.tr("Smoke"), icon: "cloud", value: "smoke" },
                    { displayName: Translation.tr("Flyeye"), icon: "grid_view", value: "flyeye" },
                    { displayName: Translation.tr("Puzzle"), icon: "extension", value: "puzzle-right" },
                    { displayName: Translation.tr("Plasma Flow"), icon: "air", value: "plasma-flow" },
                    { displayName: Translation.tr("Crosswarp"), icon: "compare_arrows", value: "crosswarp" },
                    { displayName: Translation.tr("Random"), icon: "shuffle", value: "random" },
                ]
                currentValue: Config.options.background.wallpaperAnimation
                onSelected: newValue => {
                    Config.options.background.wallpaperAnimation = newValue;
                }
            }
        }

        Connections {
            target: Config.options.background
            function onLockWallChanged() {
                syncWallpaperSwitch.checked = Qt.binding(() => Config.options.background.lockWall === "")
            }
        }

        ContentSubsection {
            title: Translation.tr("Wallpaper folders")
            Layout.fillWidth: true

            GroupedList {
                ConfigTextArea {
                    id: userPathField
                    Layout.fillWidth: true
                    buttonIcon: "wallpaper"
                    text: Translation.tr("Wallpaper path")
                    placeholderText: Translation.tr("e.g., /home/user/Pictures/wallpapers")
                    fieldWidth: 300
                    value: Config.options.wallpaperSelector.userPath ?? ""
                    confirmButtonVisible: true
                    confirmButtonIcon: "folder_open"
                    onConfirmClicked: Wallpapers.pickFolder("userPath")
                    onValueChanged: userPathDebounceTimer.restart()
                    Timer {
                        id: userPathDebounceTimer
                        interval: 1000
                        onTriggered: Config.options.wallpaperSelector.userPath = userPathField.value
                    }
                }
                ConfigTextArea {
                    id: liveWallpapersPathField
                    Layout.fillWidth: true
                    buttonIcon: "wallpaper_slideshow"
                    text: Translation.tr("Live wallpaper path")
                    placeholderText: Translation.tr("e.g., /home/user/Videos/Wallpapers")
                    fieldWidth: 300
                    value: Config.options.wallpaperSelector.liveWallpapersPath ?? ""
                    confirmButtonVisible: true
                    confirmButtonIcon: "folder_open"
                    onConfirmClicked: Wallpapers.pickFolder("liveWallpapersPath")
                    onValueChanged: liveWallpapersPathDebounceTimer.restart()
                    Timer {
                        id: liveWallpapersPathDebounceTimer
                        interval: 1000
                        onTriggered: Config.options.wallpaperSelector.liveWallpapersPath = liveWallpapersPathField.value
                    }
                }
            }

            // Refresh the fields when the folder picker writes the config
            Connections {
                target: Config.options.wallpaperSelector
                function onUserPathChanged() {
                    userPathField.value = Config.options.wallpaperSelector.userPath
                }
                function onLiveWallpapersPathChanged() {
                    liveWallpapersPathField.value = Config.options.wallpaperSelector.liveWallpapersPath
                }
                function onChangeIntervalChanged() {
                    slideshowSwitch.checked = Qt.binding(() => Config.options.wallpaperSelector.changeInterval > 0)
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Live wallpaper")
            Layout.fillWidth: true

            GroupedList {
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "battery_saver"
                    text: Translation.tr("Pause on battery")
                    checked: Config.options.background.liveWallpaper.pauseOnBattery
                    onCheckedChanged: {
                        Config.options.background.liveWallpaper.pauseOnBattery = checked;
                    }
                }
                ConfigSpinBox {
                    Layout.fillWidth: true
                    icon: "battery_android_alert"
                    text: Translation.tr("Pause below charge (%, 0 to ignore)")
                    value: Config.options.background.liveWallpaper.pauseBelowPercent
                    from: 0
                    to: 100
                    stepSize: 5
                    onValueModified: {
                        Config.options.background.liveWallpaper.pauseBelowPercent = value;
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Centered wallpaper")
            Layout.fillWidth: true

            GroupedList {
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "check"
                    text: Translation.tr("Enable")
                    checked: Config.options.background.centeredWallpaper
                    onCheckedChanged: {
                        Config.options.background.centeredWallpaper = checked;
                    }
                }
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "lock"
                    text: Translation.tr("Show only when locked")
                    checked: Config.options.background.centeredWallpaperOnlyWhenLocked
                    onCheckedChanged: {
                        Config.options.background.centeredWallpaperOnlyWhenLocked = checked;
                    }
                    enabled: Config.options.background.centeredWallpaper
                }
            }

            GroupedList {
                Layout.topMargin: 0
                visible: Config.options.background.centeredWallpaper
                ConfigSelectionShapeArray {
                    currentValue: Config.options.background.centeredWallpaperShape
                    shapeColor: Appearance.colors.colPrimary
                    backgroundColor: Appearance.colors.colPrimaryContainer
                    options: [
                        "Circle", "Square", "Slanted", "Arch", "Arrow", "SemiCircle", "Oval", "Pill",
                        "Triangle", "Diamond", "ClamShell", "Pentagon", "Gem", "Sunny", "VerySunny",
                        "Cookie4Sided", "Cookie6Sided", "Cookie7Sided", "Cookie9Sided", "Cookie12Sided",
                        "Ghostish", "Clover4Leaf", "Clover8Leaf", "Burst", "SoftBurst", "Flower",
                        "Puffy", "PuffyDiamond", "PixelCircle", "Bun", "Heart"
                    ]
                    onSelected: newValue => {
                        Config.options.background.centeredWallpaperShape = newValue
                    }
                }
                ColorSelectionArray {
                    visible: Config.options.background.centeredWallpaper
                    icon: "palette"
                    text: Translation.tr("Background Color")
                    currentValue: Config.options.background.centeredWallpaperColor
                    onSelected: newValue => {
                        Config.options.background.centeredWallpaperColor = newValue
                    }
                }
                ConfigSlider {
                    visible: Config.options.background.centeredWallpaper
                    text: Translation.tr("Size")
                    value: Config.options.background.centeredWallpaperSize
                    usePercentTooltip: false
                    buttonIcon: "aspect_ratio"
                    from: 400
                    to: 800
                    stopIndicatorValues: [400]
                    onValueChanged: {
                        Config.options.background.centeredWallpaperSize = value;
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Slideshow")
            Layout.fillWidth: true

            GroupedList {
                ConfigSwitch {
                    id: slideshowSwitch
                    Layout.fillWidth: true
                    buttonIcon: "timer"
                    text: Translation.tr("Change wallpaper automatically")
                    checked: Config.options.wallpaperSelector.changeInterval > 0
                    onCheckedChanged: {
                        if (checked) {
                            if (Config.options.wallpaperSelector.changeInterval <= 0) {
                                Config.options.wallpaperSelector.changeInterval = page.lastSlideshowInterval;
                            }
                        } else {
                            if (Config.options.wallpaperSelector.changeInterval > 0) {
                                Config.options.wallpaperSelector.changeInterval = 0;
                            }
                        }
                    }
                }

                ConfigSpinBox {
                    enabled: slideshowSwitch.checked
                    Layout.fillWidth: true
                    icon: "timelapse"
                    text: Translation.tr("Change interval (min)")
                    value: Math.max(1, Math.round((Config.options.wallpaperSelector.changeInterval > 0 ? Config.options.wallpaperSelector.changeInterval : page.lastSlideshowInterval) / 60000))
                    from: 1
                    to: 1440
                    stepSize: 5
                    onValueModified: {
                        if (slideshowSwitch.checked) {
                            const newInterval = value * 60000;
                            page.lastSlideshowInterval = newInterval;
                            Config.options.wallpaperSelector.changeInterval = newInterval;
                        }
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Selector behavior")
            Layout.fillWidth: true

            GroupedList {
                ConfigSpinBox {
                    Layout.fillWidth: true
                    icon: "grid_on"
                    text: Translation.tr("Columns in grid view")
                    value: Config.options.wallpaperSelector.columns
                    from: 3
                    to: 10
                    stepSize: 1
                    onValueModified: {
                        Config.options.wallpaperSelector.columns = value;
                    }
                }
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "blur_on"
                    text: Translation.tr("Show blur background")
                    checked: Config.options.wallpaperSelector.showBlurBackground
                    onCheckedChanged: {
                        Config.options.wallpaperSelector.showBlurBackground = checked;
                    }
                }
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "done"
                    text: Translation.tr("Close after selection")
                    checked: Config.options.wallpaperSelector.closeAfterSelection
                    onCheckedChanged: {
                        Config.options.wallpaperSelector.closeAfterSelection = checked;
                    }
                }
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "ad"
                    text: Translation.tr("Use system file picker")
                    checked: Config.options.wallpaperSelector.useSystemFileDialog
                    onCheckedChanged: {
                        Config.options.wallpaperSelector.useSystemFileDialog = checked;
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Wallhaven online search")
            Layout.fillWidth: true

            GroupedList {
                ConfigTextArea {
                    id: wallhavenApiKeyField
                    Layout.fillWidth: true
                    buttonIcon: "key"
                    text: Translation.tr("Wallhaven API key")
                    placeholderText: Translation.tr("Optional, required for NSFW")
                    value: OnlineWallpapers.wallhavenApiKey
                    onValueChanged: wallhavenApiKeyTimer.restart()
                    Timer {
                        id: wallhavenApiKeyTimer
                        interval: 1000
                        onTriggered: {
                            const trimmed = wallhavenApiKeyField.value.trim()
                            KeyringStorage.setNestedField(["apiKeys", "wallhaven"], trimmed)
                            Config.options.wallpaperSelector.wallhavenApiKey = trimmed
                        }
                    }
                }

                ConfigComboBox {
                    buttonIcon: "sort"
                    text: Translation.tr("Sort by")
                    model: [
                        { displayName: Translation.tr("Relevance"), value: "relevance" },
                        { displayName: Translation.tr("Date Added"), value: "date_added" },
                        { displayName: Translation.tr("Top List"), value: "toplist" },
                        { displayName: Translation.tr("Hot"), value: "hot" },
                        { displayName: Translation.tr("Views"), value: "views" },
                        { displayName: Translation.tr("Favorites"), value: "favorites" },
                        { displayName: Translation.tr("Random"), value: "random" }
                    ]
                    currentValue: OnlineWallpapers.wallhavenSorting
                    onSelected: newValue => {
                        OnlineWallpapers.wallhavenSorting = newValue
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }

                ConfigComboBox {
                    buttonIcon: "swap_vert"
                    text: Translation.tr("Order")
                    model: [
                        { displayName: Translation.tr("Descending"), value: "desc" },
                        { displayName: Translation.tr("Ascending"), value: "asc" }
                    ]
                    currentValue: OnlineWallpapers.wallhavenOrder
                    onSelected: newValue => {
                        OnlineWallpapers.wallhavenOrder = newValue
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }

                ConfigSwitch {
                    buttonIcon: "image"
                    text: Translation.tr("General category")
                    checked: OnlineWallpapers.wallhavenCategories.charAt(0) === "1"
                    onCheckedChanged: {
                        const c = OnlineWallpapers.wallhavenCategories
                        const next = (checked ? "1" : "0") + c.substring(1)
                        OnlineWallpapers.wallhavenCategories = next
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }

                ConfigSwitch {
                    buttonIcon: "animation"
                    text: Translation.tr("Anime category")
                    checked: OnlineWallpapers.wallhavenCategories.charAt(1) === "1"
                    onCheckedChanged: {
                        const c = OnlineWallpapers.wallhavenCategories
                        const next = c.charAt(0) + (checked ? "1" : "0") + c.charAt(2)
                        OnlineWallpapers.wallhavenCategories = next
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }

                ConfigSwitch {
                    buttonIcon: "person"
                    text: Translation.tr("People category")
                    checked: OnlineWallpapers.wallhavenCategories.charAt(2) === "1"
                    onCheckedChanged: {
                        const c = OnlineWallpapers.wallhavenCategories
                        const next = c.substring(0, 2) + (checked ? "1" : "0")
                        OnlineWallpapers.wallhavenCategories = next
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }

                ConfigSwitch {
                    buttonIcon: "shield"
                    text: Translation.tr("SFW (Safe for work)")
                    checked: OnlineWallpapers.wallhavenPurity.charAt(0) === "1"
                    onCheckedChanged: {
                        const p = OnlineWallpapers.wallhavenPurity
                        const next = (checked ? "1" : "0") + p.substring(1)
                        OnlineWallpapers.wallhavenPurity = next
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }

                ConfigSwitch {
                    buttonIcon: "warning"
                    text: Translation.tr("Sketchy content")
                    checked: OnlineWallpapers.wallhavenPurity.charAt(1) === "1"
                    onCheckedChanged: {
                        const p = OnlineWallpapers.wallhavenPurity
                        const next = p.charAt(0) + (checked ? "1" : "0") + p.charAt(2)
                        OnlineWallpapers.wallhavenPurity = next
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }

                ConfigSwitch {
                    buttonIcon: "no_adult_content"
                    text: Translation.tr("NSFW content")
                    description: Translation.tr("Requires a valid Wallhaven API key")
                    checked: OnlineWallpapers.wallhavenPurity.charAt(2) === "1"
                    onCheckedChanged: {
                        const p = OnlineWallpapers.wallhavenPurity
                        const next = p.substring(0, 2) + (checked ? "1" : "0")
                        OnlineWallpapers.wallhavenPurity = next
                        OnlineWallpapers.saveWallhavenConfig()
                    }
                }
            }
        }
    }
}
