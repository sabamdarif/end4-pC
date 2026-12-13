import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.background.widgets.ducky
import Quickshell
import "."

ContentPage {
    id: page

    ContentSection {
        icon: "widgets"
        shape: MaterialShape.Shape.Pill
        title: Translation.tr("Widgets")

        ContentSubsection {
            title: Translation.tr("Show widgets on")
            visible: Quickshell.screens.length > 1
            Layout.bottomMargin: 10

            WidgetsMonitorSelector {
                configEntry: Config.options.background
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 3
            rowSpacing: 8
            columnSpacing: 8
            Repeater {
                model: [
                    {
                        key: "weather",
                        icon: "weather_mix",
                        name: Translation.tr("Weather"),
                        enabled: Config.options.background.widgets.weather.enable
                    },
                    {
                        key: "images",
                        icon: "image",
                        name: Translation.tr("Image converter"),
                        enabled: Config.options.background.widgets.images.enable
                    },
                    {
                        key: "media",
                        icon: "music_note",
                        name: Translation.tr("Media Player"),
                        enabled: Config.options.background.widgets.media.enable
                    },
                    {
                        key: "resources",
                        icon: "memory",
                        name: Translation.tr("Resources"),
                        enabled: Config.options.background.widgets.resources.enable
                    },
                    {
                        key: "visualizer",
                        icon: "graphic_eq",
                        name: Translation.tr("Visualizer"),
                        enabled: Config.options.background.widgets.visualizer.enable
                    },
                    {
                        key: "calendar",
                        icon: "calendar_month",
                        name: Translation.tr("Calendar"),
                        enabled: Config.options.background.widgets.calendar.enable
                    },
                    {
                        key: "worldClock",
                        icon: "public",
                        name: Translation.tr("World Clock"),
                        enabled: Config.options.background.widgets.worldClock.enable
                    },
                    {
                        key: "userCard",
                        icon: "person",
                        name: Translation.tr("User Card"),
                        enabled: Config.options.background.widgets.userCard.enable
                    },
                    {
                        key: "notes",
                        icon: "note_stack_add",
                        name: Translation.tr("Notes"),
                        enabled: Config.options.background.widgets.notes.enable
                    },
                    {
                        key: "customText",
                        icon: "text_fields",
                        name: Translation.tr("Text"),
                        enabled: Config.options.background.widgets.customText.enable
                    },
                    {
                        key: "github",
                        icon: "code",
                        name: Translation.tr("GitHub Heatmap"),
                        enabled: Config.options.background.widgets.github.enable
                    },
                    {
                        key: "screentime",
                        icon: "schedule",
                        name: Translation.tr("Screen Time"),
                        enabled: Config.options.background.widgets.screentime.enable
                    },
                    {
                        key: "ducky",
                        icon: "pets",
                        name: Translation.tr("Desktop Pet"),
                        enabled: Config.options.background.widgets.ducky.enable
                    }
                ]
                delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 105
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer1
                    border.width: 1
                    border.color: Appearance.colors.colLayer0Border
                    ColumnLayout {
                        anchors {
                            top: parent.top
                            left: parent.left
                            right: parent.right
                            margins: 12
                        }
                        spacing: 0
                        RowLayout {
                            Layout.fillWidth: true
                            MaterialSymbol {
                                text: modelData.icon
                                iconSize: Appearance.font.pixelSize.normal + 5
                                color: Appearance.colors.colPrimary
                            }
                            Item { Layout.fillWidth: true }
                            ConfigSwitch {
                                Layout.fillWidth: false
                                checked: modelData.enabled
                                onCheckedChanged: {
                                    if (modelData.key && Config.options.background.widgets[modelData.key])
                                        Config.options.background.widgets[modelData.key].enable = checked
                                }
                            }
                        }
                        StyledText {
                            text: modelData.name
                            font.pixelSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            text: modelData.enabled ? Translation.tr("Enabled") : Translation.tr("Disabled")
                            animateChange: true
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: modelData.enabled ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                            Behavior on color {
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                            }
                        }
                    }
                }
            }
        }
        ContentSubsection {
            title: Translation.tr("Canvas")
            Layout.bottomMargin: 10

            GroupedList {
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "grid_4x4"
                    text: Translation.tr("Show alignment grid while dragging")
                    checked: Config.options.background.showGrid
                    onCheckedChanged: {
                        Config.options.background.showGrid = checked;
                    }
                }
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "align_horizontal_center"
                    text: Translation.tr("Show snap lines when dropping")
                    checked: Config.options.background.showSnapLines
                    onCheckedChanged: {
                        Config.options.background.showSnapLines = checked;
                    }
                }
            }
        }

        // From https://github.com/pctrade/end4-pC/pull/151 by @SDcold
        ContentSection {
            id: settingsVisualizer
            icon: "graphic_eq"
            shape: MaterialShape.Shape.Burst
            title: Translation.tr("Visualizer")
            visible: settingsVisualizer.entry.enable

            readonly property var entry: Config.options.background.widgets.visualizer
            readonly property bool bandStyle: ["mirror", "aurora", "dots", "wave"].includes(entry.style)

            ContentSubsection {
                title: Translation.tr("Style")

                ConfigSelectionArray {
                    currentValue: settingsVisualizer.entry.style
                    onSelected: newValue => {
                        settingsVisualizer.entry.style = newValue;
                    }
                    options: [
                        {
                            displayName: Translation.tr("Classic"),
                            icon: "bar_chart",
                            value: "bars"
                        },
                        {
                            displayName: Translation.tr("Mirror"),
                            icon: "equalizer",
                            value: "mirror"
                        },
                        {
                            displayName: Translation.tr("Aurora"),
                            icon: "waves",
                            value: "aurora"
                        },
                        {
                            displayName: Translation.tr("Ring"),
                            icon: "album",
                            value: "ring"
                        },
                        {
                            displayName: Translation.tr("Ring Wave"),
                            icon: "radio_button_checked",
                            value: "ringWave"
                        },
                        {
                            displayName: Translation.tr("Dots"),
                            icon: "grid_on",
                            value: "dots"
                        },
                        {
                            displayName: Translation.tr("Halo"),
                            icon: "brightness_empty",
                            value: "halo"
                        },
                        {
                            displayName: Translation.tr("Wave"),
                            icon: "graphic_eq",
                            value: "wave"
                        }
                    ]
                }
            }

            NoticeBox {
                Layout.fillWidth: true
                visible: settingsVisualizer.entry.style === "ring" || settingsVisualizer.entry.style === "ringWave"
                materialIcon: "touch_app"
                text: Translation.tr("Drag the ring on your desktop to move it, drag its corner to resize it")
            }

            ConfigSelectionArray {
                visible: settingsVisualizer.entry.style !== "bars"
                text: Translation.tr("Colors")
                icon: "palette"
                currentValue: settingsVisualizer.entry.colorSource
                onSelected: newValue => {
                    settingsVisualizer.entry.colorSource = newValue;
                }
                options: [
                    {
                        displayName: Translation.tr("Theme"),
                        icon: "palette",
                        value: "theme"
                    },
                    {
                        displayName: Translation.tr("Album cover"),
                        icon: "album",
                        value: "cover"
                    }
                ]
            }

            GroupedList {
                visible: settingsVisualizer.entry.style !== "bars"

                ConfigSlider {
                    text: Translation.tr("Sensitivity (%)")
                    buttonIcon: "tune"
                    usePercentTooltip: false
                    value: settingsVisualizer.entry.sensitivity * 100
                    from: 50
                    to: 300
                    stopIndicatorValues: [100]
                    onValueChanged: {
                        settingsVisualizer.entry.sensitivity = Math.round(value) / 100;
                    }
                }
                ConfigSlider {
                    visible: settingsVisualizer.bandStyle
                    text: Translation.tr("Height")
                    buttonIcon: "height"
                    usePercentTooltip: false
                    value: settingsVisualizer.entry.height
                    from: 120
                    to: 600
                    stopIndicatorValues: [260]
                    onValueChanged: {
                        settingsVisualizer.entry.height = Math.round(value);
                    }
                }
                ConfigSlider {
                    visible: settingsVisualizer.entry.style === "ring" || settingsVisualizer.entry.style === "ringWave"
                    text: Translation.tr("Size")
                    buttonIcon: "aspect_ratio"
                    usePercentTooltip: false
                    value: settingsVisualizer.entry.ringSize
                    from: 200
                    to: 900
                    stopIndicatorValues: [380]
                    onValueChanged: {
                        settingsVisualizer.entry.ringSize = Math.round(value);
                    }
                }
            }
        }

        // From https://github.com/pctrade/end4-pC/pull/147 by @SDcold
        ContentSection {
            id: settingsCustomText
            icon: "text_fields"
            shape: MaterialShape.Shape.Cookie4Sided
            title: Translation.tr("Text")
            visible: settingsCustomText.entry.enable

            readonly property var entry: Config.options.background.widgets.customText
            readonly property bool useCustomFont: entry.useCustomFont || !Fonts.handwritingFamilies.includes(entry.fontFamily)

            GroupedList {
                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "shadow"
                    text: Translation.tr("Shadow")
                    checked: settingsCustomText.entry.shadow
                    onCheckedChanged: {
                        settingsCustomText.entry.shadow = checked;
                    }
                }
            }

            NoticeBox {
                Layout.fillWidth: true
                materialIcon: "touch_app"
                text: Translation.tr("Double-click the text on your desktop to edit it, drag its corner to resize it")
            }

            GroupedList {
                ConfigTextArea {
                    id: customTextContentField
                    Layout.fillWidth: true
                    buttonIcon: "text_fields"
                    text: Translation.tr("Text")
                    placeholderText: Translation.tr("Text to display")
                    value: settingsCustomText.entry.content

                    Timer {
                        id: customTextContentDebounce
                        interval: 500
                        repeat: false
                        onTriggered: {
                            settingsCustomText.entry.content = customTextContentField.value
                        }
                    }

                    onValueChanged: {
                        if (textArea.activeFocus) customTextContentDebounce.restart()
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Font")

                ConfigSelectionArray {
                    currentValue: settingsCustomText.useCustomFont ? "" : settingsCustomText.entry.fontFamily
                    onSelected: newValue => {
                        settingsCustomText.entry.useCustomFont = newValue === "";
                        if (newValue !== "")
                            settingsCustomText.entry.fontFamily = newValue;
                    }
                    options: Fonts.handwritingFamilies.map(family => ({
                        displayName: family,
                        value: family
                    })).concat([{ displayName: Translation.tr("Custom"), value: "" }])
                }

                GroupedList {
                    visible: settingsCustomText.useCustomFont
                    Layout.topMargin: 6
                    ConfigComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "font_download"
                        text: Translation.tr("Other font")
                        searchable: true
                        previewFont: true
                        model: Fonts.fontModelFor(settingsCustomText.entry.fontFamily)
                        currentValue: settingsCustomText.entry.fontFamily
                        onSelected: newValue => {
                            settingsCustomText.entry.fontFamily = newValue;
                        }
                    }
                }
            }

            GroupedList {
                ConfigSlider {
                    text: Translation.tr("Font size")
                    value: settingsCustomText.entry.fontSize
                    usePercentTooltip: false
                    buttonIcon: "format_size"
                    from: 12
                    to: 400
                    stopIndicatorValues: [72]
                    onValueChanged: {
                        settingsCustomText.entry.fontSize = Math.round(value);
                    }
                }
            }

            ConfigSelectionArray {
                text: Translation.tr("Alignment")
                icon: "format_align_center"
                currentValue: settingsCustomText.entry.alignment
                onSelected: newValue => {
                    settingsCustomText.entry.alignment = newValue;
                }
                options: [
                    {
                        displayName: Translation.tr("Left"),
                        icon: "format_align_left",
                        value: "left"
                    },
                    {
                        displayName: Translation.tr("Center"),
                        icon: "format_align_center",
                        value: "center"
                    },
                    {
                        displayName: Translation.tr("Right"),
                        icon: "format_align_right",
                        value: "right"
                    }
                ]
            }

            GroupedList {
                ConfigSwitch {
                    id: customTextAutoColorSwitch
                    buttonIcon: "auto_awesome"
                    text: Translation.tr("Automatic colors")
                    checked: settingsCustomText.entry.color === ""
                    onClicked: {
                        settingsCustomText.entry.color = checked ? "" : "primary";
                    }
                }

                ColorSelectionArray {
                    visible: !customTextAutoColorSwitch.checked
                    icon: "palette"
                    text: Translation.tr("Color")
                    currentValue: settingsCustomText.entry.color
                    onSelected: newValue => {
                        settingsCustomText.entry.color = newValue
                    }
                }
            }
        }

        ContentSection {
            id: settingsPet
            icon: "pets"
            shape: MaterialShape.Shape.Puffy
            title: Translation.tr("Desktop Pet")
            visible: settingsPet.entry.enable

            readonly property var entry: Config.options.background.widgets.ducky

            PetCatalog {
                id: petCatalog
                onFallbackPickerRequested: petGifFallbackDialog.open()
            }

            FileDialog {
                id: petGifFallbackDialog
                title: Translation.tr("Choose animated GIF")
                nameFilters: [Translation.tr("Animated images (*.gif *.webp *.apng)")]
                onAccepted: petCatalog.importCustomGif(selectedFile)
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 8

                StyledText {
                    text: Translation.tr("Animation")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSecondaryContainer
                }

                Item { Layout.fillWidth: true }

                RippleButtonWithIcon {
                    mainText: Translation.tr("Add GIF")
                    materialIcon: "add_photo_alternate"
                    onClicked: petCatalog.pickCustomGif()
                }
            }

            NoticeBox {
                Layout.fillWidth: true
                visible: petCatalog.lastError !== ""
                materialIcon: "error"
                text: petCatalog.lastError
            }

            GridLayout {
                id: petPreviewGrid
                Layout.fillWidth: true
                columns: Math.max(2, Math.floor(width / 155))
                rowSpacing: 8
                columnSpacing: 8

                Repeater {
                    model: petCatalog.allPets
                    delegate: Item {
                        id: petCardWrapper
                        required property var modelData
                        readonly property bool selected: settingsPet.entry.pet === modelData.id

                        Layout.fillWidth: true
                        implicitHeight: 142

                        RippleButton {
                            anchors.fill: parent
                            toggled: petCardWrapper.selected
                            padding: 10
                            buttonRadius: Appearance.rounding.normal
                            buttonRadiusPressed: Appearance.rounding.small
                            border: true
                            borderWidth: petCardWrapper.selected ? 2 : 1
                            colBorder: petCardWrapper.selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer0Border
                            colBackground: Appearance.colors.colLayer1
                            colBackgroundHover: Appearance.colors.colLayer1Hover
                            colRipple: Appearance.colors.colLayer1Active
                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                            colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                            colRippleToggled: Appearance.colors.colSecondaryContainerActive
                            onClicked: settingsPet.entry.pet = petCardWrapper.modelData.id

                            contentItem: ColumnLayout {
                                spacing: 6

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Math.max(Appearance.rounding.unsharpen, Appearance.rounding.normal - 6)
                                    color: petCardWrapper.selected ? Appearance.colors.colLayer1 : Appearance.colors.colLayer2

                                    AnimatedImage {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        source: petCardWrapper.modelData.source
                                        cache: !petCardWrapper.modelData.isCustom
                                        playing: settingsPet.visible && page.visible
                                        asynchronous: true
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: petCardWrapper.modelData.name
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignHCenter
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: petCardWrapper.selected ? Font.DemiBold : Font.Normal
                                    color: petCardWrapper.selected
                                        ? Appearance.colors.colOnSecondaryContainer
                                        : Appearance.colors.colOnLayer1
                                }
                            }
                        }

                        RippleButton {
                            visible: Boolean(petCardWrapper.modelData.isCustom)
                            z: 2
                            anchors {
                                top: parent.top
                                right: parent.right
                                topMargin: 14
                                rightMargin: 14
                            }
                            padding: 0
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.small
                            colBackground: Appearance.colors.colLayer0
                            colBackgroundHover: Appearance.colors.colLayer0Hover
                            colRipple: Appearance.colors.colLayer0Active
                            onClicked: petCatalog.removeCustomGif(petCardWrapper.modelData.id)

                            contentItem: MaterialSymbol {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: "delete"
                                iconSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colError
                            }

                            StyledToolTip {
                                text: Translation.tr("Remove custom GIF")
                            }
                        }
                    }
                }
            }

            ConfigSelectionArray {
                text: Translation.tr("Layout")
                icon: "view_agenda"
                currentValue: settingsPet.entry.sizeMode
                onSelected: newValue => {
                    settingsPet.entry.sizeMode = newValue;
                }
                options: [
                    {
                        displayName: Translation.tr("Standard"),
                        icon: "crop_square",
                        value: "2x2"
                    },
                    {
                        displayName: Translation.tr("Wide"),
                        icon: "view_week",
                        value: "1x4"
                    }
                ]
            }

            GroupedList {
                ConfigSlider {
                    text: Translation.tr("Pet scale")
                    buttonIcon: "zoom_out_map"
                    usePercentTooltip: true
                    value: (settingsPet.entry.imageScale ?? 1.0) * 100
                    from: 60
                    to: 140
                    stopIndicatorValues: [100]
                    onValueChanged: {
                        settingsPet.entry.imageScale = Math.round(value) / 100;
                    }
                }

                ConfigSwitch {
                    Layout.fillWidth: true
                    buttonIcon: "chat_bubble"
                    text: Translation.tr("Show thought cloud")
                    checked: settingsPet.entry.showThoughtCloud
                    onCheckedChanged: {
                        settingsPet.entry.showThoughtCloud = checked;
                    }
                }

                ConfigTextArea {
                    id: petThoughtField
                    visible: settingsPet.entry.showThoughtCloud
                    Layout.fillWidth: true
                    buttonIcon: "edit_note"
                    text: Translation.tr("Thought cloud text")
                    placeholderText: Translation.tr("Leave empty for preset default (supports %ram%)")
                    value: settingsPet.entry.thoughtText || ""
                    onValueChanged: {
                        if (textArea.activeFocus) petThoughtDebounce.restart();
                    }

                    Timer {
                        id: petThoughtDebounce
                        interval: 500
                        repeat: false
                        onTriggered: {
                            settingsPet.entry.thoughtText = petThoughtField.value;
                        }
                    }
                }
            }
        }

        ContentSection {
            id: settingsGithub
            icon: "code"
            shape: MaterialShape.Shape.Cookie4Sided
            title: Translation.tr("GitHub Heatmap")
            visible: Config.options.background.widgets.github.enable

            GroupedList {
                ConfigTextArea {
                    id: githubUsernameField
                    Layout.fillWidth: true
                    buttonIcon: "account_circle"
                    text: Translation.tr("GitHub Username")
                    description: Translation.tr("Username for heatmaps and contribution stats")
                    placeholderText: Translation.tr("Username")
                    value: Config.options.background.widgets.github.username || ""
                    onValueChanged: {
                        if (textArea.activeFocus) githubDebounce.restart();
                    }

                    Timer {
                        id: githubDebounce
                        interval: 500
                        repeat: false
                        onTriggered: {
                            Config.options.background.widgets.github.username = githubUsernameField.value.trim();
                        }
                    }
                }
            }
        }
    }
}
