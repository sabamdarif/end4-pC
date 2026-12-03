import QtQuick
import QtQuick.Layouts
import Quickshell
// Aliased: Quickshell.Networking also exports a type called `Network`, which
// would shadow the nmcli service singleton of the same name from qs.services
import Quickshell.Networking as QsNetworking
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root

    property string editingUuid: ""
    property int editorInitialTab: 0
    property bool awaitingCreatedProfile: false
    readonly property bool editing: root.editingUuid !== ""

    function openEditor(uuid, tabIndex) {
        if (!uuid || uuid === "")
            return;
        root.editorInitialTab = tabIndex ?? 0;
        WifiProfile.load(uuid);
        root.editingUuid = uuid;
    }

    function profileForDevice(iface) {
        const active = NetworkExtras.ethernetConnections.find(c => c.active && c.device === iface);
        if (active)
            return active;
        return NetworkExtras.ethernetConnections.find(c => c.device === iface)
            ?? NetworkExtras.ethernetConnections[0]
            ?? null;
    }

    Component.onCompleted: NetworkExtras.refresh()

    Connections {
        target: NetworkExtras
        function onEthernetConnectionCreated(uuid) {
            if (!root.awaitingCreatedProfile)
                return;
            root.awaitingCreatedProfile = false;
            newProfileNameField.value = "";
            root.openEditor(uuid, 2);
        }
    }

    ContentSection {
        visible: !root.editing
        icon: "lan"
        shape: MaterialShape.Shape.Arch
        title: Translation.tr("Ethernet")

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Rectangle {
                visible: NetworkExtras.ethernetDevices.length === 0
                Layout.fillWidth: true
                implicitHeight: 64
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                StyledText {
                    anchors {
                        left: parent.left
                        leftMargin: 16
                        verticalCenter: parent.verticalCenter
                    }
                    text: Translation.tr("No wired network devices")
                    color: Appearance.colors.colSubtext
                }
            }

            Repeater {
                model: NetworkExtras.ethernetDevices
                delegate: Rectangle {
                    id: ethCard
                    required property var modelData
                    required property int index
                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === NetworkExtras.ethernetDevices.length - 1
                    readonly property bool isConnected: ethCard.modelData.state.startsWith("connected")
                    // Read-only native state (Quickshell.Networking),
                    // matched to the nmcli device by interface name
                    readonly property var nativeDev: QsNetworking.Networking.devices.values.find(d => d.name === ethCard.modelData.iface) ?? null
                    readonly property string activeUuid: ethCard.modelData.connectionUuid || (root.profileForDevice(ethCard.modelData.iface)?.uuid ?? "")

                    Layout.fillWidth: true
                    implicitHeight: ethRow.implicitHeight + 28
                    color: Appearance.colors.colLayer1
                    topLeftRadius: isFirst ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                    bottomRightRadius: bottomLeftRadius

                    ColumnLayout {
                        id: ethRow
                        anchors { fill: parent; margins: 14 }
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            MaterialSymbol {
                                text: "settings_ethernet"
                                iconSize: Appearance.font.pixelSize.huge
                                color: ethCard.isConnected ? Appearance.colors.colPrimary : Appearance.colors.colOnSecondaryContainer
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    StyledText {
                                        text: ethCard.modelData.iface
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnSecondaryContainer
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: ethCard.modelData.connection !== ""
                                            ? "• " + ethCard.modelData.connection
                                            : ""
                                        elide: Text.ElideRight
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: ethCard.modelData.state
                                    animateChange: true
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: ethCard.isConnected ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }
                            }

                            RippleButtonWithIcon {
                                visible: ethCard.activeUuid !== ""
                                materialIcon: ethCard.isConnected ? "link_off" : "link"
                                mainText: ethCard.isConnected ? Translation.tr("Disconnect") : Translation.tr("Connect")
                                onClicked: {
                                    if (ethCard.isConnected)
                                        NetworkExtras.connectionDown(ethCard.activeUuid);
                                    else
                                        NetworkExtras.connectionUp(ethCard.activeUuid);
                                }
                            }
                            RippleButtonWithIcon {
                                visible: ethCard.activeUuid !== ""
                                materialIcon: "tune"
                                mainText: Translation.tr("Configure")
                                onClicked: root.openEditor(ethCard.activeUuid, 0)
                            }
                            RippleButtonWithIcon {
                                visible: ethCard.activeUuid === ""
                                materialIcon: "add"
                                mainText: Translation.tr("Create profile")
                                onClicked: {
                                    root.awaitingCreatedProfile = true;
                                    NetworkExtras.createEthernetConnection("", ethCard.modelData.iface);
                                }
                            }
                        }

                        StyledText {
                            Layout.leftMargin: 34
                            Layout.fillWidth: true
                            visible: ethCard.modelData.ip4.length > 0
                            text: Translation.tr("IPv4: %1").arg(ethCard.modelData.ip4.join(", "))
                                + (ethCard.modelData.ip4Gateway !== "" ? "  •  " + Translation.tr("Gateway: %1").arg(ethCard.modelData.ip4Gateway) : "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            tabularNums: true
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.Wrap
                        }
                        StyledText {
                            Layout.leftMargin: 34
                            Layout.fillWidth: true
                            visible: ethCard.modelData.ip4Dns.length > 0
                            text: Translation.tr("DNS: %1").arg(ethCard.modelData.ip4Dns.join(", "))
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            tabularNums: true
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.Wrap
                        }
                        StyledText {
                            Layout.leftMargin: 34
                            visible: ethCard.modelData.ip6.length > 0
                            text: Translation.tr("IPv6: %1").arg(ethCard.modelData.ip6.join(", "))
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            tabularNums: true
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        StyledText {
                            Layout.leftMargin: 34
                            visible: ethCard.modelData.mac !== ""
                            text: Translation.tr("MAC: %1").arg(ethCard.modelData.mac)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            tabularNums: true
                            color: Appearance.colors.colSubtext
                        }
                        StyledText {
                            Layout.leftMargin: 34
                            visible: (ethCard.nativeDev !== null && ethCard.nativeDev.linkSpeed > 0) || !ethCard.modelData.carrier
                            text: (ethCard.nativeDev !== null && ethCard.nativeDev.linkSpeed > 0)
                                ? Translation.tr("Link speed: %1 Mb/s").arg(ethCard.nativeDev.linkSpeed)
                                : Translation.tr("Cable unplugged")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            tabularNums: true
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
    }

    ContentSection {
        visible: !root.editing
        icon: "tune"
        shape: MaterialShape.Shape.Cookie4Sided
        title: Translation.tr("Wired profiles")

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.max(64, profileListCol.implicitHeight + 20)
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1

            ColumnLayout {
                id: profileListCol
                anchors { fill: parent; margins: 10 }
                spacing: 2

                StyledText {
                    visible: NetworkExtras.ethernetConnections.length === 0
                    Layout.leftMargin: 8
                    Layout.fillHeight: NetworkExtras.ethernetConnections.length === 0
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("No saved wired profiles")
                    color: Appearance.colors.colSubtext
                }

                Repeater {
                    model: NetworkExtras.ethernetConnections
                    delegate: RowLayout {
                        id: profileRow
                        required property var modelData
                        property bool confirmingDelete: false
                        Layout.fillWidth: true
                        spacing: 6

                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 50
                            buttonRadius: Appearance.rounding.small
                            buttonRadiusPressed: Appearance.rounding.verysmall
                            colBackground: "transparent"
                            onClicked: root.openEditor(profileRow.modelData.uuid, 0)
                            StyledToolTip {
                                text: Translation.tr("Configure this profile")
                            }
                            contentItem: RowLayout {
                                spacing: 10
                                MaterialSymbol {
                                    text: "lan"
                                    iconSize: Appearance.font.pixelSize.huge
                                    color: profileRow.modelData.active ? Appearance.colors.colPrimary : Appearance.colors.colOnSecondaryContainer
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: profileRow.modelData.name
                                        elide: Text.ElideRight
                                        color: Appearance.colors.colOnSecondaryContainer
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                        text: {
                                            let parts = [];
                                            parts.push(profileRow.modelData.active ? Translation.tr("Connected") : Translation.tr("Saved"));
                                            if (profileRow.modelData.device !== "")
                                                parts.push(profileRow.modelData.device);
                                            if (!profileRow.modelData.autoconnect)
                                                parts.push(Translation.tr("Auto-connect off"));
                                            return parts.join(" • ");
                                        }
                                    }
                                }
                                MaterialSymbol {
                                    text: "chevron_right"
                                    iconSize: Appearance.font.pixelSize.larger
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        RippleButtonWithIcon {
                            visible: !profileRow.confirmingDelete
                            materialIcon: profileRow.modelData.active ? "link_off" : "link"
                            mainText: profileRow.modelData.active ? Translation.tr("Disconnect") : Translation.tr("Connect")
                            onClicked: {
                                if (profileRow.modelData.active)
                                    NetworkExtras.connectionDown(profileRow.modelData.uuid);
                                else
                                    NetworkExtras.connectionUp(profileRow.modelData.uuid);
                            }
                        }

                        RippleButtonWithIcon {
                            visible: !profileRow.confirmingDelete
                            materialIcon: "delete"
                            mainText: ""
                            onClicked: profileRow.confirmingDelete = true
                            StyledToolTip {
                                text: Translation.tr("Delete this profile")
                            }
                        }

                        DialogButton {
                            visible: profileRow.confirmingDelete
                            buttonText: Translation.tr("Delete?")
                            colText: Appearance.m3colors.m3error
                            onClicked: {
                                profileRow.confirmingDelete = false;
                                const uuid = profileRow.modelData.uuid;
                                if (root.editingUuid === uuid)
                                    root.editingUuid = "";
                                NetworkExtras.forgetConnection(uuid);
                            }
                        }

                        DialogButton {
                            visible: profileRow.confirmingDelete
                            buttonText: Translation.tr("Cancel")
                            onClicked: profileRow.confirmingDelete = false
                        }
                    }
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Add profile")

            GroupedList {
                ConfigTextArea {
                    id: newProfileNameField
                    buttonIcon: "badge"
                    text: Translation.tr("Profile name")
                    placeholderText: Translation.tr("e.g. Lab Static (optional)")
                }
                ConfigComboBox {
                    id: newProfileIfaceCombo
                    property string selectedIface: NetworkExtras.ethernetDevices.length === 1 ? NetworkExtras.ethernetDevices[0].iface : ""
                    buttonIcon: "settings_ethernet"
                    text: Translation.tr("Device interface")
                    model: [{ displayName: Translation.tr("Any"), value: "" }].concat(
                        NetworkExtras.ethernetDevices.map(d => ({ displayName: d.iface, value: d.iface })))
                    currentValue: selectedIface
                    onSelected: newValue => selectedIface = newValue
                }
                RowLayout {
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 10

                    RippleButtonWithIcon {
                        materialIcon: "add"
                        mainText: Translation.tr("Create and configure IP")
                        onClicked: {
                            root.awaitingCreatedProfile = true;
                            NetworkExtras.createEthernetConnection(newProfileNameField.value, newProfileIfaceCombo.selectedIface);
                        }
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }

        StyledText {
            visible: NetworkExtras.lastActionOutput !== ""
            Layout.leftMargin: 8
            Layout.fillWidth: true
            text: NetworkExtras.lastActionOutput
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
    }

    // Shown while nmcli is reading the profile the editor is about to build from
    ColumnLayout {
        visible: root.editing && !editorLoader.active
        Layout.fillWidth: true
        spacing: 14

        MaterialLoadingIndicator {
            Layout.alignment: Qt.AlignHCenter
            visible: WifiProfile.lastError === ""
            loading: root.editing && !editorLoader.active && WifiProfile.lastError === ""
        }
        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: WifiProfile.lastError === "" ? Translation.tr("Reading connection…") : WifiProfile.lastError
            color: WifiProfile.lastError === "" ? Appearance.colors.colSubtext : Appearance.m3colors.m3error
            wrapMode: Text.Wrap
        }
        DialogButton {
            Layout.alignment: Qt.AlignHCenter
            buttonText: Translation.tr("Back")
            onClicked: root.editingUuid = ""
        }
    }

    // Loaded only after WifiProfile is ready because editor fields snapshot
    // initial values at build time.
    Loader {
        id: editorLoader
        Layout.fillWidth: true
        active: root.editing && WifiProfile.ready && WifiProfile.uuid === root.editingUuid
        visible: active
        source: Qt.resolvedUrl("EthernetProfileEditor.qml")
        onLoaded: {
            item.uuid = root.editingUuid;
            item.initialTab = root.editorInitialTab;
            item.closeRequested.connect(() => root.editingUuid = "");
        }
    }
}
