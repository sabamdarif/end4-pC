pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

DialogSheet {
    id: root
    title: Translation.tr("Project")
    subtitle: Translation.tr("Share your screen over HDMI, DisplayPort or USB-C.")
    busy: ScreenProject.busy || ScreenProject.refreshing
    Component.onCompleted: ScreenProject.refresh()
    leadingActions: DialogButton {
        buttonText: ScreenProject.confirming ? Translation.tr("Revert") : Translation.tr("Refresh")
        enabled: !ScreenProject.busy
        onClicked: ScreenProject.confirming ? ScreenProject.revert() : ScreenProject.refresh()
    }
    trailingActions: DialogButton {
        visible: ScreenProject.confirming
        buttonText: Translation.tr("Keep changes")
        onClicked: ScreenProject.keep()
    }

    StyledFlickable {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentHeight: content.implicitHeight
        ColumnLayout {
            id: content
            width: parent.width
            spacing: 8

            StyledText { text: Translation.tr("PC screen"); color: Appearance.colors.colOnLayer1 }
            StyledComboBox {
                model: ScreenProject.outputs
                textRole: "label"
                currentIndex: ScreenProject.outputs.findIndex(o => o.name === ScreenProject.sourceName)
                enabled: !ScreenProject.busy && !ScreenProject.confirming && !ScreenProject.mirroring
                onActivated: index => ScreenProject.sourceName = ScreenProject.outputs[index].name
            }
            StyledText { text: Translation.tr("Second screen"); color: Appearance.colors.colOnLayer1 }
            StyledComboBox {
                model: ScreenProject.targets
                textRole: "label"
                currentIndex: ScreenProject.targets.findIndex(o => o.name === ScreenProject.targetName)
                enabled: !ScreenProject.busy && !ScreenProject.confirming && !ScreenProject.mirroring
                displayText: currentIndex < 0 ? Translation.tr("Connect an external display") : currentText
                onActivated: index => ScreenProject.targetName = ScreenProject.targets[index].name
            }

            Repeater {
                model: [
                    { key: "internal", icon: "laptop", title: Translation.tr("PC screen only"), detail: Translation.tr("Use only the selected PC screen.") },
                    { key: "duplicate", icon: "screen_share", title: Translation.tr("Duplicate"), detail: Translation.tr("Show the same screen, including the cursor and overview.") },
                    { key: "extend", icon: "desktop_windows", title: Translation.tr("Extend"), detail: Translation.tr("Use all connected displays as separate desktops.") },
                    { key: "external", icon: "tv", title: Translation.tr("Second screen only"), detail: Translation.tr("Use only the selected external display.") }
                ]
                delegate: DialogListItem {
                    id: choice
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: Math.max(72, contentItem.implicitHeight + verticalPadding * 2)
                    buttonRadius: Appearance.rounding.small
                    active: ScreenProject.mode === modelData.key
                    colBackground: active ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1
                    enabled: !ScreenProject.busy && !ScreenProject.refreshing && !ScreenProject.confirming
                        && ScreenProject.outputs.length > 0 && (modelData.key === "internal" || ScreenProject.targets.length > 0)
                    onClicked: ScreenProject.apply(modelData.key)
                    contentItem: RowLayout {
                        spacing: 12
                        MaterialSymbol {
                            text: choice.modelData.icon
                            color: choice.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                text: choice.modelData.title
                                color: choice.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: choice.modelData.detail
                                wrapMode: Text.WordWrap
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: choice.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                            }
                        }
                        MaterialSymbol {
                            text: choice.active ? "check_circle" : "chevron_right"
                            color: choice.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                        }
                    }
                }
            }
            StyledText {
                Layout.fillWidth: true
                visible: ScreenProject.error !== ""
                text: ScreenProject.error
                color: Appearance.colors.colError
                wrapMode: Text.WordWrap
            }
            StyledText {
                Layout.fillWidth: true
                visible: ScreenProject.confirming
                text: Translation.tr("Keep this display setup? Reverting in %1 seconds.").arg(ScreenProject.secondsRemaining)
                color: Appearance.colors.colOnLayer1
                wrapMode: Text.WordWrap
                font.features: { "tnum": 1 }
            }
        }
    }
}
