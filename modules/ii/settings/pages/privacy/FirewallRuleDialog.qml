pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Dialog {
    id: root
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(720, Math.max(320, (parent?.width ?? 720) - 32))
    height: Math.min(780, Math.max(420, (parent?.height ?? 780) - 32))
    modal: true
    padding: 24

    property string mode: "port" // "port" | "ip" | "app" | "advanced"
    property string actionValue: "allow"
    property string directionValue: "in"
    property string protoValue: "tcp"
    property string dstPortValue: ""
    property string srcPortValue: ""
    property string srcAddrValue: ""
    property string dstAddrValue: ""
    property string inIfaceValue: ""
    property string outIfaceValue: ""
    property string appValue: ""
    property string logModeValue: ""
    property string priorityMode: "append" // "append" | "prepend" | "insert"
    property int insertPosValue: 1
    property string commentValue: ""
    property string validationError: ""

    readonly property var currentSpec: ({
        action: root.actionValue,
        direction: root.mode === "advanced" ? root.directionValue : (root.directionValue === "route" ? "in" : root.directionValue),
        proto: root.mode === "app" ? "any" : root.protoValue,
        dstPort: root.mode === "app" ? "" : root.dstPortValue.trim(),
        srcPort: root.mode === "advanced" ? root.srcPortValue.trim() : "",
        srcAddr: (root.mode === "port" ? "" : root.srcAddrValue.trim()) || "any",
        dstAddr: (root.mode === "ip" || root.mode === "advanced" ? root.dstAddrValue.trim() : "") || "any",
        inIface: root.inIfaceValue,
        outIface: root.mode === "advanced" && root.directionValue === "route" ? root.outIfaceValue : "",
        app: root.mode === "app" ? root.appValue : "",
        logMode: root.logModeValue,
        comment: root.commentValue.trim()
    })

    function openNew(preset) {
        const p = preset ?? ({})
        root.mode = p.mode ?? "port"
        root.actionValue = p.action ?? "allow"
        root.directionValue = p.direction ?? "in"
        root.protoValue = p.proto ?? "tcp"
        root.dstPortValue = p.dstPort ?? ""
        root.srcPortValue = p.srcPort ?? ""
        root.srcAddrValue = p.srcAddr ?? ""
        root.dstAddrValue = p.dstAddr ?? ""
        root.inIfaceValue = p.inIface ?? ""
        root.outIfaceValue = p.outIface ?? ""
        root.appValue = p.app ?? (Firewall.apps.length > 0 ? Firewall.apps[0].name : "")
        root.logModeValue = p.logMode ?? ""
        root.priorityMode = p.prepend ? "prepend" : (p.insertPos ? "insert" : "append")
        root.insertPosValue = p.insertPos ?? 1
        root.commentValue = p.comment ?? ""
        root.validationError = ""

        dstPortField.value = root.dstPortValue
        srcPortField.value = root.srcPortValue
        srcAddrField.value = root.srcAddrValue
        dstAddrField.value = root.dstAddrValue
        commentField.value = root.commentValue
        root.open()
    }

    function validateAndSubmit() {
        root.validationError = ""
        const s = root.currentSpec

        if (root.mode === "app") {
            if (!s.app) {
                root.validationError = Translation.tr("Select an application profile")
                return
            }
        } else {
            if (!Firewall.isValidPortSpec(s.dstPort)) {
                root.validationError = Translation.tr("Invalid destination port or range (use 1-65535 or start:end)")
                return
            }
            if (!Firewall.isValidPortSpec(s.srcPort)) {
                root.validationError = Translation.tr("Invalid source port or range (use 1-65535 or start:end)")
                return
            }
            if (!Firewall.isValidIpOrCidr(s.srcAddr)) {
                root.validationError = Translation.tr("Invalid source IP or CIDR notation")
                return
            }
            if (!Firewall.isValidIpOrCidr(s.dstAddr)) {
                root.validationError = Translation.tr("Invalid destination IP or CIDR notation")
                return
            }
            if (root.mode === "port" && s.dstPort === "" && s.proto === "any") {
                root.validationError = Translation.tr("Specify a port, port range, or protocol")
                return
            }
            if (root.mode === "ip" && s.srcAddr === "any" && s.dstAddr === "any") {
                root.validationError = Translation.tr("Specify a source or destination IP / CIDR")
                return
            }
            if ((s.dstPort.includes(":") || s.srcPort.includes(":")) && s.proto === "any") {
                root.validationError = Translation.tr("Port ranges require TCP or UDP protocol")
                return
            }
        }

        if (!Firewall.isValidInterface(s.inIface) || !Firewall.isValidInterface(s.outIface)) {
            root.validationError = Translation.tr("Invalid network interface name")
            return
        }

        const insertPos = root.priorityMode === "insert" ? root.insertPosValue : 0
        const prepend = root.priorityMode === "prepend"
        if (Firewall.addRule(s, insertPos, prepend)) {
            root.close()
        }
    }

    enter: Transition {
        NumberAnimation {
            property: "opacity"
            from: 0
            to: 1
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
    exit: Transition {
        NumberAnimation {
            property: "opacity"
            from: 1
            to: 0
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }

    background: Item {
        StyledRectangularShadow { target: dialogBg }
        Rectangle {
            id: dialogBg
            anchors.fill: parent
            color: Appearance.colors.colLayer1
            radius: Appearance.rounding.large
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
        }
    }

    contentItem: ColumnLayout {
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            MaterialShapeWrappedMaterialSymbol {
                text: "add_moderator"
                iconSize: Appearance.font.pixelSize.larger
                wrappedShape: MaterialShape.Shape.Cookie6Sided
                color: Appearance.colors.colPrimaryContainer
                colSymbol: Appearance.colors.colOnPrimaryContainer
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    text: Translation.tr("Add firewall rule")
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    text: Translation.tr("Create a UFW rule graphically")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }

        ConfigSelectionArray {
            Layout.fillWidth: true
            currentValue: root.mode
            options: [
                { displayName: Translation.tr("Port"), icon: "lan", value: "port" },
                { displayName: Translation.tr("IP / Subnet"), icon: "public", value: "ip" },
                { displayName: Translation.tr("App profile"), icon: "apps", value: "app" },
                { displayName: Translation.tr("Advanced"), icon: "tune", value: "advanced" }
            ]
            onSelected: val => {
                root.mode = val
                root.validationError = ""
            }
        }

        StyledFlickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentHeight: formCol.implicitHeight + 8

            ColumnLayout {
                id: formCol
                width: parent.width
                spacing: 12

                GroupedList {
                    ConfigSelectionArray {
                        icon: "gavel"
                        text: Translation.tr("Action")
                        currentValue: root.actionValue
                        options: [
                            { displayName: Translation.tr("Allow"), icon: "check_circle", value: "allow" },
                            { displayName: Translation.tr("Deny"), icon: "block", value: "deny" },
                            { displayName: Translation.tr("Reject"), icon: "cancel", value: "reject" },
                            { displayName: Translation.tr("Limit"), icon: "speed", value: "limit" }
                        ]
                        onSelected: val => root.actionValue = val
                    }

                    ConfigSelectionArray {
                        icon: "swap_horiz"
                        text: Translation.tr("Direction")
                        currentValue: root.directionValue
                        options: root.mode === "advanced"
                            ? [
                                { displayName: Translation.tr("Incoming"), icon: "south_west", value: "in" },
                                { displayName: Translation.tr("Outgoing"), icon: "north_east", value: "out" },
                                { displayName: Translation.tr("Route"), icon: "alt_route", value: "route" }
                              ]
                            : [
                                { displayName: Translation.tr("Incoming"), icon: "south_west", value: "in" },
                                { displayName: Translation.tr("Outgoing"), icon: "north_east", value: "out" }
                              ]
                        onSelected: val => root.directionValue = val
                    }
                }

                // App profile picker (App mode)
                GroupedList {
                    visible: root.mode === "app"
                    ConfigComboBox {
                        buttonIcon: "apps"
                        text: Translation.tr("Application profile")
                        description: Translation.tr("Profiles loaded from /etc/ufw/applications.d")
                        searchable: true
                        model: Firewall.apps.map(a => ({
                            displayName: a.name + (a.ports ? ` (${a.ports})` : ""),
                            value: a.name
                        }))
                        currentValue: root.appValue
                        onSelected: val => root.appValue = val
                    }
                }

                // Port & Protocol section (non-App modes)
                GroupedList {
                    visible: root.mode !== "app"

                    ConfigSelectionArray {
                        icon: "settings_ethernet"
                        text: Translation.tr("Protocol")
                        currentValue: root.protoValue
                        options: [
                            { displayName: Translation.tr("TCP"), value: "tcp" },
                            { displayName: Translation.tr("UDP"), value: "udp" },
                            { displayName: Translation.tr("Any"), value: "any" }
                        ]
                        onSelected: val => root.protoValue = val
                    }

                    ConfigTextArea {
                        id: dstPortField
                        buttonIcon: "tag"
                        text: root.mode === "ip"
                            ? Translation.tr("Port (optional)")
                            : Translation.tr("Port or range")
                        description: Translation.tr("Single port (e.g. 22) or range (e.g. 1714:1764)")
                        placeholderText: root.mode === "ip" ? Translation.tr("any") : "e.g. 22 or 8000:8100"
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundFocused: Appearance.colors.colLayer2
                        onValueChanged: {
                            root.dstPortValue = value
                            root.validationError = ""
                        }
                    }

                    Flow {
                        visible: root.mode === "port" || root.mode === "advanced"
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        spacing: 6

                        Repeater {
                            model: [
                                { label: "SSH 22", port: "22", proto: "tcp", action: "limit" },
                                { label: "HTTP 80", port: "80", proto: "tcp", action: "allow" },
                                { label: "HTTPS 443", port: "443", proto: "tcp", action: "allow" },
                                { label: "DNS 53", port: "53", proto: "any", action: "allow" },
                                { label: "LocalSend 53317", port: "53317", proto: "tcp", action: "allow" },
                                { label: "KDE Connect 1714:1764", port: "1714:1764", proto: "tcp", action: "allow" },
                                { label: "Syncthing 22000", port: "22000", proto: "tcp", action: "allow" }
                            ]
                            delegate: RippleButton {
                                required property var modelData
                                implicitHeight: 30
                                horizontalPadding: 10
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: {
                                    dstPortField.value = modelData.port
                                    root.dstPortValue = modelData.port
                                    root.protoValue = modelData.proto
                                    if (!root.commentValue) {
                                        commentField.value = modelData.label
                                        root.commentValue = modelData.label
                                    }
                                }
                                contentItem: StyledText {
                                    text: modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }

                    ConfigTextArea {
                        id: srcPortField
                        visible: root.mode === "advanced"
                        buttonIcon: "output"
                        text: Translation.tr("Source port (optional)")
                        placeholderText: Translation.tr("any")
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundFocused: Appearance.colors.colLayer2
                        onValueChanged: root.srcPortValue = value
                    }
                }

                // IP / Subnet section
                GroupedList {
                    visible: root.mode !== "port"

                    ConfigTextArea {
                        id: srcAddrField
                        buttonIcon: "login"
                        text: Translation.tr("Source IP or CIDR")
                        description: Translation.tr("Remote address or subnet (leave blank for any)")
                        placeholderText: "e.g. 192.168.1.0/24"
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundFocused: Appearance.colors.colLayer2
                        onValueChanged: {
                            root.srcAddrValue = value
                            root.validationError = ""
                        }
                    }

                    Flow {
                        visible: Firewall.detectedSubnets.length > 0 || root.mode === "ip"
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        spacing: 6

                        Repeater {
                            model: Firewall.detectedSubnets.map(s => ({ label: `${s.iface}: ${s.subnet}`, value: s.subnet })).concat([
                                { label: "LAN 192.168.0.0/16", value: "192.168.0.0/16" },
                                { label: "LAN 10.0.0.0/8", value: "10.0.0.0/8" },
                                { label: "CGNAT 100.64.0.0/10", value: "100.64.0.0/10" }
                            ])
                            delegate: RippleButton {
                                required property var modelData
                                implicitHeight: 30
                                horizontalPadding: 10
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                onClicked: {
                                    srcAddrField.value = modelData.value
                                    root.srcAddrValue = modelData.value
                                }
                                contentItem: StyledText {
                                    text: modelData.label
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer2
                                }
                            }
                        }
                    }

                    ConfigTextArea {
                        id: dstAddrField
                        visible: root.mode === "ip" || root.mode === "advanced"
                        buttonIcon: "logout"
                        text: Translation.tr("Destination IP or CIDR")
                        description: Translation.tr("Optional local/target address or subnet")
                        placeholderText: Translation.tr("any")
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundFocused: Appearance.colors.colLayer2
                        onValueChanged: {
                            root.dstAddrValue = value
                            root.validationError = ""
                        }
                    }
                }

                // Interface, Priority, Logging & Comment
                GroupedList {
                    ConfigComboBox {
                        buttonIcon: "router"
                        text: root.directionValue === "route"
                            ? Translation.tr("Incoming interface")
                            : Translation.tr("Network interface")
                        model: [{ displayName: Translation.tr("Any interface"), value: "" }].concat(
                            (Firewall.interfaces?.interfaces ?? []).map(i => ({
                                displayName: `${i.name} (${i.state})`,
                                value: i.name
                            }))
                        )
                        currentValue: root.inIfaceValue
                        onSelected: val => root.inIfaceValue = val
                    }

                    ConfigComboBox {
                        visible: root.mode === "advanced" && root.directionValue === "route"
                        buttonIcon: "router"
                        text: Translation.tr("Outgoing interface")
                        model: [{ displayName: Translation.tr("Any interface"), value: "" }].concat(
                            (Firewall.interfaces?.interfaces ?? []).map(i => ({
                                displayName: `${i.name} (${i.state})`,
                                value: i.name
                            }))
                        )
                        currentValue: root.outIfaceValue
                        onSelected: val => root.outIfaceValue = val
                    }

                    ConfigSelectionArray {
                        icon: "vertical_align_top"
                        text: Translation.tr("Rule priority")
                        currentValue: root.priorityMode
                        options: [
                            { displayName: Translation.tr("Append"), value: "append" },
                            { displayName: Translation.tr("Top (#1)"), value: "prepend" },
                            { displayName: Translation.tr("At index"), value: "insert" }
                        ]
                        onSelected: val => root.priorityMode = val
                    }

                    ConfigSpinBox {
                        visible: root.priorityMode === "insert"
                        icon: "format_list_numbered"
                        text: Translation.tr("Insert position")
                        from: 1
                        to: Math.max(1, (Firewall.ufw?.rules?.length ?? 0) + 1)
                        value: root.insertPosValue
                        onValueModified: root.insertPosValue = value
                    }

                    ConfigSelectionArray {
                        icon: "receipt_long"
                        text: Translation.tr("Packet logging")
                        currentValue: root.logModeValue
                        options: [
                            { displayName: Translation.tr("Off"), value: "" },
                            { displayName: Translation.tr("New"), value: "log" },
                            { displayName: Translation.tr("All"), value: "log-all" }
                        ]
                        onSelected: val => root.logModeValue = val
                    }

                    ConfigTextArea {
                        id: commentField
                        buttonIcon: "comment"
                        text: Translation.tr("Comment (optional)")
                        placeholderText: Translation.tr("Label for this rule")
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundFocused: Appearance.colors.colLayer2
                        onValueChanged: root.commentValue = value
                    }
                }
            }
        }

        StyledText {
            visible: root.validationError !== ""
            Layout.fillWidth: true
            text: root.validationError
            color: Appearance.colors.colError
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Applying a rule prompts for authentication via pkexec")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                wrapMode: Text.Wrap
            }

            DialogButton {
                buttonText: Translation.tr("Cancel")
                onClicked: root.close()
            }

            DialogButton {
                buttonText: Translation.tr("Add rule")
                enabled: !Firewall.actionRunning
                onClicked: root.validateAndSubmit()
            }
        }
    }
}
