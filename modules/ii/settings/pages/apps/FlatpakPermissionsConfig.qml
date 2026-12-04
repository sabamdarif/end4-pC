pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "." as FlatpakComponents

ContentPage {
    id: root
    readonly property var permissions: FlatpakPermissions
    property bool confirmReset: false
    readonly property var appOptions: FlatpakPermissions.state.apps
        .map(app => ({ displayName: (app.id === "global" ? Translation.tr(app.name) : app.name) + (app.changed ? " •" : ""), value: app.id }))

    Component.onCompleted: FlatpakPermissions.start()

    function formatUpdatedDate(value) {
        if (!value) return Translation.tr("Unknown")
        const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value)
        if (!match) return value
        return Qt.formatDate(new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3])), "MMMM d, yyyy")
    }

    ContentSection {
        icon: "admin_panel_settings"
        title: Translation.tr("Flatpak permissions")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Changes apply immediately to user overrides. Restart running apps to apply static permissions. Broad filesystem, device and bus access weakens the sandbox.")
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
        GroupedList {
            ConfigComboBox {
                objectName: "flatpakAppSelector"
                Layout.fillWidth: true
                text: Translation.tr("Application")
                searchable: true
                fieldWidth: Math.min(320, root.width * 0.45)
                model: root.appOptions
                currentValue: FlatpakPermissions.state.selected
                enabled: FlatpakPermissions.ready && !FlatpakPermissions.busy && model.length > 0
                onSelected: value => {
                    root.confirmReset = false
                    if (comboBox && comboBox.popup.visible) comboBox.popup.close()
                    // Replacing the model while the searchable popup is still closing
                    // can wedge the combo, so switch apps after the current event loop.
                    Qt.callLater(() => FlatpakPermissions.send("select", { app: value }))
                }
            }
        }
        StyledText {
            Layout.fillWidth: true
            visible: FlatpakPermissions.state.selected === "global"
            text: Translation.tr("Global overrides affect all applications, including future installs. App-specific overrides take precedence. Portals are managed per application.")
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        Rectangle {
            objectName: "flatpakAppInfoCard"
            visible: FlatpakPermissions.state.selected !== "global"
            Layout.fillWidth: true
            implicitHeight: appInfoRow.implicitHeight + 32
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1

            RowLayout {
                id: appInfoRow
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: 16
                }
                spacing: 20

                IconImage {
                    objectName: "flatpakAppIcon"
                    Layout.alignment: Qt.AlignVCenter
                    implicitSize: 64
                    source: FlatpakPermissions.state.selected !== "global"
                        ? Quickshell.iconPath(AppService.guessIcon(FlatpakPermissions.selectedApp.id ?? ""), "application-x-executable")
                        : ""
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            text: FlatpakPermissions.selectedApp.name || FlatpakPermissions.selectedApp.id || ""
                            font.pixelSize: Appearance.font.pixelSize.huge
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnSurface
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: Boolean(FlatpakPermissions.selectedApp.author)
                            text: FlatpakPermissions.selectedApp.author ?? ""
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                            wrapMode: Text.Wrap
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 24
                        rowSpacing: 3

                        Repeater {
                            model: [
                                { text: Translation.tr("Version"), isLabel: true },
                                { text: FlatpakPermissions.selectedApp.version || Translation.tr("Unknown"), isLabel: false },
                                { text: Translation.tr("Last updated"), isLabel: true },
                                { text: root.formatUpdatedDate(FlatpakPermissions.selectedApp.updated), isLabel: false },
                                { text: Translation.tr("Runtime"), isLabel: true },
                                { text: FlatpakPermissions.selectedApp.runtime || Translation.tr("Unknown"), isLabel: false }
                            ]
                            delegate: StyledText {
                                required property var modelData
                                Layout.fillWidth: !modelData.isLabel
                                Layout.alignment: Qt.AlignTop
                                text: modelData.text
                                color: modelData.isLabel ? Appearance.colors.colSubtext : Appearance.colors.colOnSurface
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                wrapMode: modelData.isLabel ? Text.NoWrap : Text.WrapAnywhere
                            }
                        }
                    }
                }
            }
        }
        StyledText {
            Layout.fillWidth: true
            visible: FlatpakPermissions.ready && FlatpakPermissions.state.apps.length === 1
            text: Translation.tr("No Flatpak applications are installed. Global permissions are still available.")
            wrapMode: Text.Wrap
        }
        RowLayout {
            Layout.fillWidth: true
            DialogButton {
                objectName: "flatpakRefresh"
                buttonText: Translation.tr("Refresh")
                enabled: !FlatpakPermissions.busy
                onClicked: FlatpakPermissions.ready ? FlatpakPermissions.send("refresh") : FlatpakPermissions.start()
            }
            DialogButton {
                objectName: "flatpakResetRequest"
                buttonText: Translation.tr("Reset permissions")
                enabled: FlatpakPermissions.ready && !FlatpakPermissions.busy && FlatpakPermissions.state.changed
                onClicked: root.confirmReset = !root.confirmReset
            }
            DialogButton {
                objectName: "flatpakUndoReset"
                buttonText: Translation.tr("Undo reset")
                enabled: !FlatpakPermissions.busy && FlatpakPermissions.state.canUndo
                onClicked: FlatpakPermissions.send("undo")
            }
            DialogButton {
                objectName: "flatpakShowDetails"
                buttonText: Translation.tr("Show details")
                enabled: FlatpakPermissions.ready && !FlatpakPermissions.busy && FlatpakPermissions.state.selected !== "global"
                    && FlatpakPermissions.state.softwareAvailable
                onClicked: FlatpakPermissions.send("details")
                StyledToolTip {
                    text: FlatpakPermissions.state.softwareAvailable ? Translation.tr("Show application in a software manager") : Translation.tr("No software manager found")
                    visible: parent.hovered
                }
            }
        }
        ColumnLayout {
            visible: root.confirmReset
            Layout.fillWidth: true
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Reset removes this selection's user overrides and supported portal decisions. Default, system and inherited global permissions remain.")
                wrapMode: Text.Wrap
            }
            RowLayout {
                DialogButton {
                    objectName: "flatpakConfirmReset"
                    buttonText: Translation.tr("Confirm reset")
                    colEnabled: Appearance.colors.colError
                    enabled: !FlatpakPermissions.busy
                    onClicked: { root.confirmReset = false; FlatpakPermissions.send("reset") }
                }
                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: root.confirmReset = false
                }
            }
        }
        MaterialLoadingIndicator {
            visible: loadingDelay.running === false && FlatpakPermissions.busy
            Layout.alignment: Qt.AlignHCenter
        }
        Timer { id: loadingDelay; interval: 200; running: FlatpakPermissions.busy }
        StyledText {
            Layout.fillWidth: true
            visible: FlatpakPermissions.lastError !== ""
            text: Translation.tr("Could not update Flatpak permissions") + ": " + Translation.tr(FlatpakPermissions.lastError)
            color: Appearance.colors.colError
            wrapMode: Text.WrapAnywhere
        }
    }

    Repeater {
        model: FlatpakPermissions.schema
        delegate: ContentSection {
            id: section
            required property var modelData
            readonly property var permissionGroup: FlatpakPermissions.state.groups.find(group => group.title === modelData.title) ?? modelData
            visible: modelData.title !== "Portals" || FlatpakPermissions.state.selected !== "global"
            title: Translation.tr(modelData.title)
            icon: modelData.title === "Portals" ? "privacy_tip" : "security"
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12
                Repeater {
                    model: section.modelData.rows
                    delegate: Loader {
                        id: rowLoader
                        required property var modelData
                        readonly property var permission: section.permissionGroup.rows.find(row => row.id === modelData.id) ?? modelData
                        Layout.fillWidth: true
                        sourceComponent: permission.type === "toggle" ? toggleRow : permission.type === "portal" ? portalRow : listRow
                        Component {
                            id: toggleRow
                            ConfigSwitch {
                                objectName: "flatpakToggle_" + rowLoader.permission.id
                                Layout.fillWidth: true
                                text: Translation.tr(rowLoader.permission.label)
                                description: Translation.tr(rowLoader.permission.source)
                                    + (rowLoader.permission.detail.includes(":") ? " • " + rowLoader.permission.detail : "")
                                    + (rowLoader.permission.hint ? "\n" + Translation.tr(rowLoader.permission.hint) : "")
                                    + (!rowLoader.permission.supported ? "\n" + Translation.tr("Requires Flatpak %1 or newer").arg(rowLoader.permission.minimum) : "")
                                checked: rowLoader.permission.value
                                enabled: rowLoader.permission.supported && !FlatpakPermissions.busy
                                onClicked: FlatpakPermissions.edit(rowLoader.permission.id, !rowLoader.permission.value)
                            }
                        }
                        Component {
                            id: portalRow
                            ConfigComboBox {
                                objectName: "flatpakPortal_" + rowLoader.permission.id
                                Layout.fillWidth: true
                                text: Translation.tr(rowLoader.permission.label)
                                description: rowLoader.permission.supported ? Translation.tr("Ask clears the stored decision") : Translation.tr(rowLoader.permission.reason)
                                currentValue: rowLoader.permission.value
                                enabled: rowLoader.permission.supported && !FlatpakPermissions.busy
                                fieldWidth: Math.min(220, root.width * 0.35)
                                model: [
                                    { displayName: Translation.tr("Ask"), value: "unset" },
                                    { displayName: Translation.tr("Allow"), value: "allow" },
                                    { displayName: Translation.tr("Deny"), value: "deny" }
                                ]
                                onSelected: value => FlatpakPermissions.edit(rowLoader.permission.id, value)
                            }
                        }
                        Component {
                            id: listRow
                            FlatpakComponents.FlatpakPermissionList { permission: rowLoader.permission }
                        }
                    }
                }
            }
        }
    }

    ContentSection {
        visible: FlatpakPermissions.ready
        icon: "description"
        title: Translation.tr("Current user overrides")
        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Flatpak version") + ": " + (FlatpakPermissions.state.version ?? "")
                + "\n" + Translation.tr("Changes path") + ": " + (FlatpakPermissions.state.overridePath ?? "")
            color: Appearance.colors.colSubtext
            wrapMode: Text.WrapAnywhere
        }
        StyledText {
            Layout.fillWidth: true
            text: FlatpakPermissions.state.raw || Translation.tr("No user overrides")
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.WrapAnywhere
        }
        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Unknown permissions and conditional rules are preserved. Conditional permissions cannot be represented by these switches.")
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
    }
}
