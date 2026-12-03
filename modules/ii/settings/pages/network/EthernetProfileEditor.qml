import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking as QsNetworking
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "EthernetConfigUtils.js" as EthUtils

/**
 * nmcli profile editor for one wired (802-3-ethernet) connection, shown by
 * EthernetConfig in place of its device and profile lists once WifiProfile.ready
 * is true.
 */
ColumnLayout {
    id: editor

    property string uuid: ""
    property int initialTab: 0
    readonly property var connection: NetworkExtras.connections.find(c => c.uuid === editor.uuid) ?? null
    readonly property var activeDevice: {
        const iface = editor.connection?.device || WifiProfile.get("connection.interface-name");
        if (iface !== "")
            return NetworkExtras.ethernetDevices.find(d => d.iface === iface) ?? null;
        return NetworkExtras.ethernetDevices.find(d => d.connectionUuid === editor.uuid) ?? null;
    }
    readonly property var nativeDev: activeDevice
        ? (QsNetworking.Networking.devices.values.find(d => d.name === activeDevice.iface) ?? null)
        : null

    property var fields: []
    property string errorText: ""

    // IPv4 state
    readonly property string initialIpv4Method: WifiProfile.get("ipv4.method", "auto")
    readonly property string initialIpv4Addresses: WifiProfile.get("ipv4.addresses")
    readonly property string initialIpv4Gateway: WifiProfile.get("ipv4.gateway")
    readonly property string initialIpv4Dns: EthUtils.parseDnsList(WifiProfile.get("ipv4.dns")).split(", ").filter(Boolean).join(",")
    readonly property string initialIpv4IgnoreAutoDns: WifiProfile.get("ipv4.ignore-auto-dns", "no")
    readonly property string initialIpv4IgnoreAutoRoutes: WifiProfile.get("ipv4.ignore-auto-routes", "no")
    readonly property string initialIpv4RoutesFormatted: EthUtils.formatRoutes(EthUtils.parseRoutes(WifiProfile.get("ipv4.routes"), false), false).routes

    property string ipv4Method: initialIpv4Method
    property bool ipv4AutoDns: initialIpv4IgnoreAutoDns !== "yes"
    property string ipv4DnsText: EthUtils.parseDnsList(WifiProfile.get("ipv4.dns"))
    property bool ipv4AutoRoutes: initialIpv4IgnoreAutoRoutes !== "yes"
    property int ipv4InvalidAddrRow: -1
    property string ipv4InvalidAddrField: ""
    property int ipv4InvalidRouteRow: -1
    property string ipv4InvalidRouteField: ""
    property bool ipv4DnsError: false

    // IPv6 state
    readonly property string initialIpv6Method: WifiProfile.get("ipv6.method", "auto")
    readonly property string initialIpv6Addresses: WifiProfile.get("ipv6.addresses")
    readonly property string initialIpv6Gateway: WifiProfile.get("ipv6.gateway")
    readonly property string initialIpv6Dns: EthUtils.parseDnsList(WifiProfile.get("ipv6.dns")).split(", ").filter(Boolean).join(",")
    readonly property string initialIpv6IgnoreAutoDns: WifiProfile.get("ipv6.ignore-auto-dns", "no")
    readonly property string initialIpv6IgnoreAutoRoutes: WifiProfile.get("ipv6.ignore-auto-routes", "no")
    readonly property string initialIpv6RoutesFormatted: EthUtils.formatRoutes(EthUtils.parseRoutes(WifiProfile.get("ipv6.routes"), true), true).routes

    property string ipv6Method: initialIpv6Method
    property bool ipv6AutoDns: initialIpv6IgnoreAutoDns !== "yes"
    property string ipv6DnsText: EthUtils.parseDnsList(WifiProfile.get("ipv6.dns"))
    property bool ipv6AutoRoutes: initialIpv6IgnoreAutoRoutes !== "yes"
    property int ipv6InvalidAddrRow: -1
    property string ipv6InvalidAddrField: ""
    property int ipv6InvalidRouteRow: -1
    property string ipv6InvalidRouteField: ""
    property bool ipv6DnsError: false

    // 802.1X security state
    readonly property bool initialSecurityEnabled: WifiProfile.get("802-1x.eap") !== ""
    property bool securityEnabled: initialSecurityEnabled

    Layout.fillWidth: true
    spacing: 20

    signal closeRequested()

    ListModel { id: ipv4AddrModel }
    ListModel { id: ipv4RouteModel }
    ListModel { id: ipv6AddrModel }
    ListModel { id: ipv6RouteModel }

    Component.onCompleted: {
        tabBar.setCurrentIndex(editor.initialTab);
        const v4Addrs = EthUtils.parseIpv4Addresses(editor.initialIpv4Addresses, editor.initialIpv4Gateway);
        for (const row of v4Addrs)
            ipv4AddrModel.append(row);
        if (editor.ipv4Method === "manual" && ipv4AddrModel.count === 0)
            ipv4AddrModel.append({ address: "", netmask: "255.255.255.0", gateway: "" });

        const v4Routes = EthUtils.parseRoutes(WifiProfile.get("ipv4.routes"), false);
        for (const row of v4Routes)
            ipv4RouteModel.append(row);

        const v6Addrs = EthUtils.parseIpv6Addresses(editor.initialIpv6Addresses, editor.initialIpv6Gateway);
        for (const row of v6Addrs)
            ipv6AddrModel.append(row);
        if (editor.ipv6Method === "manual" && ipv6AddrModel.count === 0)
            ipv6AddrModel.append({ address: "", prefix: "64", gateway: "" });

        const v6Routes = EthUtils.parseRoutes(WifiProfile.get("ipv6.routes"), true);
        for (const row of v6Routes)
            ipv6RouteModel.append(row);
    }

    onIpv4MethodChanged: {
        if (ipv4Method === "manual" && ipv4AddrModel.count === 0)
            ipv4AddrModel.append({ address: "", netmask: "255.255.255.0", gateway: "" });
    }

    onIpv6MethodChanged: {
        if (ipv6Method === "manual" && ipv6AddrModel.count === 0)
            ipv6AddrModel.append({ address: "", prefix: "64", gateway: "" });
    }

    function register(field) {
        editor.fields.push(field);
    }

    function modelRows(listModel) {
        const rows = [];
        for (let i = 0; i < listModel.count; i++)
            rows.push(listModel.get(i));
        return rows;
    }

    function clearErrors() {
        editor.errorText = "";
        editor.ipv4InvalidAddrRow = -1;
        editor.ipv4InvalidAddrField = "";
        editor.ipv4InvalidRouteRow = -1;
        editor.ipv4InvalidRouteField = "";
        editor.ipv4DnsError = false;
        editor.ipv6InvalidAddrRow = -1;
        editor.ipv6InvalidAddrField = "";
        editor.ipv6InvalidRouteRow = -1;
        editor.ipv6InvalidRouteField = "";
        editor.ipv6DnsError = false;
    }

    function save() {
        editor.clearErrors();
        let changes = ({});
        let removeSettings = [];

        for (const field of editor.fields) {
            if (!field.applies || !field.changed)
                continue;
            changes[field.fieldKey] = field.current;
        }

        // IPv4 validation & diff
        if (editor.ipv4Method === "manual") {
            const addrRes = EthUtils.formatIpv4Addresses(editor.modelRows(ipv4AddrModel));
            if (!addrRes.ok) {
                editor.ipv4InvalidAddrRow = addrRes.invalidRow;
                editor.ipv4InvalidAddrField = addrRes.invalidField;
                editor.errorText = Translation.tr(addrRes.error);
                tabBar.setCurrentIndex(2);
                return;
            }
            if (addrRes.addresses === "") {
                editor.ipv4InvalidAddrRow = 0;
                editor.ipv4InvalidAddrField = "address";
                editor.errorText = Translation.tr("Enter at least one IPv4 address for manual configuration");
                tabBar.setCurrentIndex(2);
                return;
            }
            if (editor.ipv4Method !== editor.initialIpv4Method)
                changes["ipv4.method"] = editor.ipv4Method;
            if (addrRes.addresses !== editor.initialIpv4Addresses)
                changes["ipv4.addresses"] = addrRes.addresses;
            if (addrRes.gateway !== editor.initialIpv4Gateway)
                changes["ipv4.gateway"] = addrRes.gateway;
        } else {
            if (editor.initialIpv4Addresses !== "")
                changes["ipv4.addresses"] = "";
            if (editor.initialIpv4Gateway !== "")
                changes["ipv4.gateway"] = "";
            if (editor.ipv4Method !== editor.initialIpv4Method)
                changes["ipv4.method"] = editor.ipv4Method;
        }

        const v4DnsRes = EthUtils.formatDnsList(editor.ipv4DnsText, false);
        if (!v4DnsRes.ok) {
            editor.ipv4DnsError = true;
            editor.errorText = Translation.tr(v4DnsRes.error);
            tabBar.setCurrentIndex(2);
            return;
        }
        if (v4DnsRes.value !== editor.initialIpv4Dns)
            changes["ipv4.dns"] = v4DnsRes.value;

        const v4IgnoreDns = editor.ipv4AutoDns ? "no" : "yes";
        if (v4IgnoreDns !== editor.initialIpv4IgnoreAutoDns)
            changes["ipv4.ignore-auto-dns"] = v4IgnoreDns;

        const v4RoutesRes = EthUtils.formatRoutes(editor.modelRows(ipv4RouteModel), false);
        if (!v4RoutesRes.ok) {
            editor.ipv4InvalidRouteRow = v4RoutesRes.invalidRow;
            editor.ipv4InvalidRouteField = v4RoutesRes.invalidField;
            editor.errorText = Translation.tr(v4RoutesRes.error);
            tabBar.setCurrentIndex(2);
            return;
        }
        if (v4RoutesRes.routes !== editor.initialIpv4RoutesFormatted)
            changes["ipv4.routes"] = v4RoutesRes.routes;

        const v4IgnoreRoutes = editor.ipv4AutoRoutes ? "no" : "yes";
        if (v4IgnoreRoutes !== editor.initialIpv4IgnoreAutoRoutes)
            changes["ipv4.ignore-auto-routes"] = v4IgnoreRoutes;

        // IPv6 validation & diff
        if (editor.ipv6Method === "manual") {
            const addr6Res = EthUtils.formatIpv6Addresses(editor.modelRows(ipv6AddrModel));
            if (!addr6Res.ok) {
                editor.ipv6InvalidAddrRow = addr6Res.invalidRow;
                editor.ipv6InvalidAddrField = addr6Res.invalidField;
                editor.errorText = Translation.tr(addr6Res.error);
                tabBar.setCurrentIndex(3);
                return;
            }
            if (addr6Res.addresses === "") {
                editor.ipv6InvalidAddrRow = 0;
                editor.ipv6InvalidAddrField = "address";
                editor.errorText = Translation.tr("Enter at least one IPv6 address for manual configuration");
                tabBar.setCurrentIndex(3);
                return;
            }
            if (editor.ipv6Method !== editor.initialIpv6Method)
                changes["ipv6.method"] = editor.ipv6Method;
            if (addr6Res.addresses !== editor.initialIpv6Addresses)
                changes["ipv6.addresses"] = addr6Res.addresses;
            if (addr6Res.gateway !== editor.initialIpv6Gateway)
                changes["ipv6.gateway"] = addr6Res.gateway;
        } else {
            if (editor.initialIpv6Addresses !== "")
                changes["ipv6.addresses"] = "";
            if (editor.initialIpv6Gateway !== "")
                changes["ipv6.gateway"] = "";
            if (editor.ipv6Method !== editor.initialIpv6Method)
                changes["ipv6.method"] = editor.ipv6Method;
        }

        const v6DnsRes = EthUtils.formatDnsList(editor.ipv6DnsText, true);
        if (!v6DnsRes.ok) {
            editor.ipv6DnsError = true;
            editor.errorText = Translation.tr(v6DnsRes.error);
            tabBar.setCurrentIndex(3);
            return;
        }
        if (v6DnsRes.value !== editor.initialIpv6Dns)
            changes["ipv6.dns"] = v6DnsRes.value;

        const v6IgnoreDns = editor.ipv6AutoDns ? "no" : "yes";
        if (v6IgnoreDns !== editor.initialIpv6IgnoreAutoDns)
            changes["ipv6.ignore-auto-dns"] = v6IgnoreDns;

        const v6RoutesRes = EthUtils.formatRoutes(editor.modelRows(ipv6RouteModel), true);
        if (!v6RoutesRes.ok) {
            editor.ipv6InvalidRouteRow = v6RoutesRes.invalidRow;
            editor.ipv6InvalidRouteField = v6RoutesRes.invalidField;
            editor.errorText = Translation.tr(v6RoutesRes.error);
            tabBar.setCurrentIndex(3);
            return;
        }
        if (v6RoutesRes.routes !== editor.initialIpv6RoutesFormatted)
            changes["ipv6.routes"] = v6RoutesRes.routes;

        const v6IgnoreRoutes = editor.ipv6AutoRoutes ? "no" : "yes";
        if (v6IgnoreRoutes !== editor.initialIpv6IgnoreAutoRoutes)
            changes["ipv6.ignore-auto-routes"] = v6IgnoreRoutes;

        // 802.1X security
        if (!editor.securityEnabled) {
            for (const key in changes) {
                if (key.startsWith("802-1x."))
                    delete changes[key];
            }
            if (editor.initialSecurityEnabled)
                removeSettings.push("802-1x");
        } else {
            if (!editor.initialSecurityEnabled) {
                for (const field of editor.fields) {
                    if (!field.applies || !field.fieldKey.startsWith("802-1x."))
                        continue;
                    if (String(field.current) !== "")
                        changes[field.fieldKey] = field.current;
                }
            }
            if ((changes["802-1x.eap"] ?? WifiProfile.get("802-1x.eap")) === "")
                changes["802-1x.eap"] = eapCombo.current;
        }

        WifiProfile.applyChanges(changes, false, editor.connection?.active ?? false, removeSettings);
    }

    Connections {
        target: WifiProfile
        function onApplied(ok) {
            if (!ok) {
                editor.errorText = WifiProfile.lastError;
                return;
            }
            NetworkExtras.refresh();
            editor.closeRequested();
        }
    }

    component FormCard: Rectangle {
        default property alias content: cardColumn.data
        Layout.fillWidth: true
        implicitHeight: cardColumn.implicitHeight + 24
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1

        ColumnLayout {
            id: cardColumn
            anchors { fill: parent; margins: 12 }
            spacing: 8
        }
    }

    component FieldText: ConfigTextArea {
        required property string fieldKey
        property bool applies: true
        property string initial: WifiProfile.get(fieldKey)
        readonly property string current: value
        readonly property bool changed: current !== initial
        visible: applies
        value: initial
        fieldWidth: 250
        Component.onCompleted: editor.register(this)
    }

    component FieldSwitch: ConfigSwitch {
        required property string fieldKey
        property bool applies: true
        property string onValue: "yes"
        property string offValue: "no"
        property string initial: WifiProfile.get(fieldKey)
        readonly property string current: checked ? onValue : offValue
        readonly property bool changed: current !== initial
        visible: applies
        checked: initial === onValue
        Component.onCompleted: editor.register(this)
    }

    component FieldCombo: ConfigComboBox {
        required property string fieldKey
        property bool applies: true
        property string initial: WifiProfile.get(fieldKey)
        property string current: initial
        readonly property bool changed: current !== initial
        visible: applies
        currentValue: current
        onSelected: newValue => current = newValue
        Component.onCompleted: editor.register(this)
    }

    component FieldSpin: ConfigSpinBox {
        required property string fieldKey
        property bool applies: true
        property int defaultValue: 0
        property string initial: WifiProfile.get(fieldKey)
        readonly property int initialValue: isNaN(parseInt(initial)) ? defaultValue : parseInt(initial)
        readonly property string current: String(value)
        readonly property bool changed: value !== initialValue
        visible: applies
        value: initialValue
        Component.onCompleted: editor.register(this)
    }

    component FieldPassword: RowLayout {
        id: passwordRow
        required property string fieldKey
        property bool applies: true
        property string label: ""
        property string initial: WifiProfile.get(fieldKey)
        readonly property string current: passwordInput.text
        readonly property bool changed: current !== initial
        visible: applies
        spacing: 10
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        Component.onCompleted: editor.register(this)

        StyledText {
            Layout.fillWidth: true
            text: passwordRow.label
            color: Appearance.colors.colOnSecondaryContainer
        }

        MaterialTextField {
            id: passwordInput
            Layout.preferredWidth: 250
            text: passwordRow.initial
            echoMode: revealButton.toggled ? TextInput.Normal : TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData
            selectByMouse: true
            placeholderText: Translation.tr("Not set")
        }

        RippleButton {
            id: revealButton
            implicitWidth: 36
            implicitHeight: 36
            buttonRadius: Appearance.rounding.full
            buttonRadiusPressed: Appearance.rounding.verysmall
            colBackground: toggled ? Appearance.colors.colSecondaryContainer : "transparent"
            colBackgroundHover: toggled ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer1Hover
            colRipple: toggled ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer1Active
            onClicked: toggled = !toggled
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: revealButton.toggled ? "visibility_off" : "visibility"
                iconSize: Appearance.font.pixelSize.larger
                color: revealButton.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
            }
            StyledToolTip {
                text: revealButton.toggled ? Translation.tr("Hide password") : Translation.tr("Show password")
            }
        }
    }

    component TableCellField: Rectangle {
        id: cellRoot
        property alias text: input.text
        property string placeholderText: ""
        property bool invalid: false
        property bool tabular: true
        signal textEdited(string newText)

        Layout.fillWidth: true
        implicitHeight: 38
        radius: Appearance.rounding.small
        color: input.activeFocus ? Appearance.colors.colLayer3 : Appearance.colors.colLayer2
        border.width: cellRoot.invalid ? 2 : (input.activeFocus ? 2 : (cellHover.hovered ? 1 : 0))
        border.color: cellRoot.invalid
            ? Appearance.m3colors.m3error
            : (input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant)

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
        Behavior on border.color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        HoverHandler { id: cellHover }

        TextInput {
            id: input
            anchors {
                fill: parent
                leftMargin: 10
                rightMargin: 10
            }
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            selectByMouse: true
            color: Appearance.colors.colOnLayer1
            selectedTextColor: Appearance.colors.colOnSecondaryContainer
            selectionColor: Appearance.colors.colSecondaryContainer
            font {
                family: cellRoot.tabular ? Appearance.font.family.numbers : Appearance.font.family.main
                pixelSize: Appearance.font.pixelSize.small
                hintingPreference: Font.PreferFullHinting
            }
            onTextEdited: cellRoot.textEdited(text)

            StyledText {
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                }
                visible: input.text === ""
                text: cellRoot.placeholderText
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
                elide: Text.ElideRight
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                cursorShape: Qt.IBeamCursor
            }
        }
    }

    component DetailRow: RowLayout {
        id: detailRoot
        required property string label
        required property string value
        property bool tabular: false
        visible: detailRoot.value !== ""
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        spacing: 12

        StyledText {
            Layout.preferredWidth: 160
            text: detailRoot.label
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.small
        }
        StyledText {
            Layout.fillWidth: true
            text: detailRoot.value
            tabularNums: detailRoot.tabular
            color: Appearance.colors.colOnSecondaryContainer
            elide: Text.ElideRight
            wrapMode: Text.Wrap
        }
    }

    // Header bar
    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        RippleButton {
            implicitWidth: 40
            implicitHeight: 40
            buttonRadius: Appearance.rounding.full
            buttonRadiusPressed: Appearance.rounding.verysmall
            onClicked: editor.closeRequested()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: "arrow_back"
                iconSize: Appearance.font.pixelSize.huge
                color: Appearance.colors.colOnLayer1
            }
            StyledToolTip {
                text: Translation.tr("Back to Ethernet")
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: editor.connection?.name ?? editor.uuid
                font.pixelSize: Appearance.font.pixelSize.larger
                font.weight: Font.Medium
                color: Appearance.colors.colOnLayer1
                elide: Text.ElideRight
            }
            StyledText {
                Layout.fillWidth: true
                text: (editor.connection?.active ?? false)
                    ? Translation.tr("Connected. Applying reconnects this network.")
                    : Translation.tr("Saved wired profile")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }

        DialogButton {
            buttonText: Translation.tr("Cancel")
            onClicked: editor.closeRequested()
        }

        RippleButtonWithIcon {
            materialIcon: "check"
            mainText: WifiProfile.applying ? Translation.tr("Applying…") : Translation.tr("Apply")
            enabled: !WifiProfile.applying
            colBackground: Appearance.colors.colPrimary
            colBackgroundHover: Appearance.colors.colPrimaryHover
            colRipple: Appearance.colors.colPrimaryActive
            mainContentComponent: Component {
                StyledText {
                    text: WifiProfile.applying ? Translation.tr("Applying…") : Translation.tr("Apply")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnPrimary
                }
            }
            onClicked: editor.save()
        }
    }

    // Section tabs (Details, Identity, IPv4, IPv6, Security)
    SecondaryTabBar {
        id: tabBar
        Layout.fillWidth: true

        SecondaryTabButton {
            buttonIcon: "info"
            buttonText: Translation.tr("Details")
        }
        SecondaryTabButton {
            buttonIcon: "badge"
            buttonText: Translation.tr("Identity")
        }
        SecondaryTabButton {
            buttonIcon: "lan"
            buttonText: Translation.tr("IPv4")
        }
        SecondaryTabButton {
            buttonIcon: "public"
            buttonText: Translation.tr("IPv6")
        }
        SecondaryTabButton {
            buttonIcon: "lock"
            buttonText: Translation.tr("Security")
        }
    }

    // Tab 0: Details
    ColumnLayout {
        visible: tabBar.currentIndex === 0
        Layout.fillWidth: true
        spacing: 20

        ContentSection {
            icon: "info"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("Connection details")

            FormCard {
                DetailRow {
                    label: Translation.tr("Status")
                    value: (editor.connection?.active ?? false)
                        ? Translation.tr("Connected")
                        : Translation.tr("Disconnected")
                }
                DetailRow {
                    label: Translation.tr("Interface")
                    value: editor.activeDevice?.iface || editor.connection?.device || WifiProfile.get("connection.interface-name") || Translation.tr("Any")
                }
                DetailRow {
                    label: Translation.tr("Link speed")
                    value: (editor.nativeDev && editor.nativeDev.linkSpeed > 0)
                        ? Translation.tr("%1 Mb/s").arg(editor.nativeDev.linkSpeed)
                        : ""
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("Hardware address")
                    value: editor.activeDevice?.mac ?? ""
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("IPv4 addresses")
                    value: (editor.activeDevice?.ip4 ?? []).join(", ")
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("IPv4 default route")
                    value: editor.activeDevice?.ip4Gateway ?? ""
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("IPv4 DNS")
                    value: (editor.activeDevice?.ip4Dns ?? []).join(", ")
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("IPv6 addresses")
                    value: (editor.activeDevice?.ip6 ?? []).join(", ")
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("IPv6 default route")
                    value: editor.activeDevice?.ip6Gateway ?? ""
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("IPv6 DNS")
                    value: (editor.activeDevice?.ip6Dns ?? []).join(", ")
                    tabular: true
                }
                DetailRow {
                    label: Translation.tr("Profile UUID")
                    value: editor.uuid
                    tabular: true
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                RippleButtonWithIcon {
                    materialIcon: (editor.connection?.active ?? false) ? "link_off" : "link"
                    mainText: (editor.connection?.active ?? false) ? Translation.tr("Disconnect") : Translation.tr("Connect")
                    onClicked: {
                        if (editor.connection?.active ?? false)
                            NetworkExtras.connectionDown(editor.uuid);
                        else
                            NetworkExtras.connectionUp(editor.uuid);
                    }
                }
                Item { Layout.fillWidth: true }
            }
        }
    }

    // Tab 1: Identity
    ColumnLayout {
        visible: tabBar.currentIndex === 1
        Layout.fillWidth: true
        spacing: 24

        ContentSection {
            icon: "tune"
            shape: MaterialShape.Shape.Cookie4Sided
            title: Translation.tr("General")

            FormCard {
                FieldText {
                    fieldKey: "connection.id"
                    text: Translation.tr("Connection name")
                }
                FieldSwitch {
                    fieldKey: "connection.autoconnect"
                    buttonIcon: "autorenew"
                    text: Translation.tr("Connect automatically")
                }
                FieldSpin {
                    fieldKey: "connection.autoconnect-priority"
                    icon: "low_priority"
                    text: Translation.tr("Autoconnect priority")
                    from: -999
                    to: 999
                }
                FieldSwitch {
                    fieldKey: "connection.permissions"
                    buttonIcon: "group"
                    text: Translation.tr("Make available to other users")
                    onValue: ""
                    offValue: "user:" + SystemInfo.username
                }
                FieldCombo {
                    fieldKey: "connection.metered"
                    buttonIcon: "data_usage"
                    text: Translation.tr("Metered connection")
                    model: [
                        { displayName: Translation.tr("Automatic"), value: "unknown" },
                        { displayName: Translation.tr("Yes"), value: "yes" },
                        { displayName: Translation.tr("No"), value: "no" },
                    ]
                }
                FieldCombo {
                    fieldKey: "connection.secondaries"
                    buttonIcon: "vpn_key"
                    text: Translation.tr("Automatically connect to VPN")
                    model: [{ displayName: Translation.tr("None"), value: "" }].concat(
                        NetworkExtras.vpnConnections.map(c => ({ displayName: c.name, value: c.uuid })))
                }
            }
        }

        ContentSection {
            icon: "settings_ethernet"
            shape: MaterialShape.Shape.Arch
            title: Translation.tr("Hardware & Link")

            FormCard {
                FieldText {
                    fieldKey: "connection.interface-name"
                    text: Translation.tr("Device interface")
                    description: NetworkExtras.ethernetDevices.length > 0
                        ? Translation.tr("Detected: %1").arg(NetworkExtras.ethernetDevices.map(d => d.iface).join(", "))
                        : ""
                    placeholderText: Translation.tr("Any")
                }
                FieldText {
                    fieldKey: "802-3-ethernet.mac-address"
                    text: Translation.tr("MAC address")
                    placeholderText: Translation.tr("Any")
                }
                FieldText {
                    fieldKey: "802-3-ethernet.cloned-mac-address"
                    text: Translation.tr("Cloned MAC address")
                    description: Translation.tr("permanent, preserve, random, stable, or a MAC address")
                    placeholderText: Translation.tr("Default")
                }
                FieldSpin {
                    fieldKey: "802-3-ethernet.mtu"
                    text: Translation.tr("MTU in bytes (0 for automatic)")
                    from: 0
                    to: 10000
                }
                FieldSwitch {
                    fieldKey: "802-3-ethernet.auto-negotiate"
                    buttonIcon: "sync"
                    text: Translation.tr("Link auto-negotiation")
                }
                FieldCombo {
                    fieldKey: "802-3-ethernet.speed"
                    text: Translation.tr("Link speed (Mb/s)")
                    model: [
                        { displayName: Translation.tr("Automatic"), value: "0" },
                        { displayName: "10 Mb/s", value: "10" },
                        { displayName: "100 Mb/s", value: "100" },
                        { displayName: "1000 Mb/s (1 Gb/s)", value: "1000" },
                        { displayName: "2500 Mb/s (2.5 Gb/s)", value: "2500" },
                        { displayName: "5000 Mb/s (5 Gb/s)", value: "5000" },
                        { displayName: "10000 Mb/s (10 Gb/s)", value: "10000" },
                    ]
                }
                FieldCombo {
                    fieldKey: "802-3-ethernet.duplex"
                    text: Translation.tr("Duplex")
                    model: [
                        { displayName: Translation.tr("Automatic"), value: "" },
                        { displayName: Translation.tr("Full"), value: "full" },
                        { displayName: Translation.tr("Half"), value: "half" },
                    ]
                }
                FieldCombo {
                    fieldKey: "802-3-ethernet.wake-on-lan"
                    text: Translation.tr("Wake-on-LAN")
                    model: [
                        { displayName: Translation.tr("Default"), value: "default" },
                        { displayName: Translation.tr("Ignore"), value: "ignore" },
                        { displayName: Translation.tr("Magic packet"), value: "magic" },
                        { displayName: Translation.tr("PHY activity"), value: "phy" },
                        { displayName: Translation.tr("Unicast"), value: "unicast" },
                        { displayName: Translation.tr("Multicast"), value: "multicast" },
                        { displayName: Translation.tr("Broadcast"), value: "broadcast" },
                        { displayName: Translation.tr("ARP"), value: "arp" },
                    ]
                }
            }
        }

        ContentSection {
            icon: "captive_portal"
            shape: MaterialShape.Shape.Pill
            title: Translation.tr("Proxy")

            FormCard {
                FieldCombo {
                    id: proxyMethodCombo
                    fieldKey: "proxy.method"
                    text: Translation.tr("Method")
                    model: [
                        { displayName: Translation.tr("None"), value: "none" },
                        { displayName: Translation.tr("Automatic"), value: "auto" },
                    ]
                }
                FieldSwitch {
                    fieldKey: "proxy.browser-only"
                    buttonIcon: "public"
                    text: Translation.tr("For browser only")
                    applies: proxyMethodCombo.current === "auto"
                }
                FieldText {
                    fieldKey: "proxy.pac-url"
                    text: Translation.tr("PAC URL")
                    applies: proxyMethodCombo.current === "auto"
                }
                FieldText {
                    fieldKey: "proxy.pac-script"
                    text: Translation.tr("PAC script")
                    applies: proxyMethodCombo.current === "auto"
                }
            }
        }
    }

    // Tab 2: IPv4
    ColumnLayout {
        visible: tabBar.currentIndex === 2
        Layout.fillWidth: true
        spacing: 24

        ContentSection {
            icon: "lan"
            shape: MaterialShape.Shape.Arch
            title: Translation.tr("IPv4 Method")

            FormCard {
                GridLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    columns: 2
                    columnSpacing: 16
                    rowSpacing: 4

                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Automatic (DHCP)")
                        checked: editor.ipv4Method === "auto"
                        onClicked: editor.ipv4Method = "auto"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Link-Local Only")
                        checked: editor.ipv4Method === "link-local"
                        onClicked: editor.ipv4Method = "link-local"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Manual")
                        checked: editor.ipv4Method === "manual"
                        onClicked: editor.ipv4Method = "manual"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Disable")
                        checked: editor.ipv4Method === "disabled"
                        onClicked: editor.ipv4Method = "disabled"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Shared to other computers")
                        checked: editor.ipv4Method === "shared"
                        onClicked: editor.ipv4Method = "shared"
                    }
                }
            }
        }

        ContentSection {
            visible: editor.ipv4Method === "manual"
            icon: "dns"
            shape: MaterialShape.Shape.Cookie4Sided
            title: Translation.tr("Addresses")

            FormCard {
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Address")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Netmask")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Gateway")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    Item { Layout.preferredWidth: 36 }
                }

                Repeater {
                    model: ipv4AddrModel
                    delegate: RowLayout {
                        id: v4AddrRow
                        required property int index
                        required property string address
                        required property string netmask
                        required property string gateway
                        Layout.fillWidth: true
                        spacing: 8

                        TableCellField {
                            text: v4AddrRow.address
                            placeholderText: "10.0.8.220"
                            invalid: editor.ipv4InvalidAddrRow === v4AddrRow.index && editor.ipv4InvalidAddrField === "address"
                            onTextEdited: val => ipv4AddrModel.setProperty(v4AddrRow.index, "address", val)
                        }
                        TableCellField {
                            text: v4AddrRow.netmask
                            placeholderText: "255.0.0.0"
                            invalid: editor.ipv4InvalidAddrRow === v4AddrRow.index && editor.ipv4InvalidAddrField === "netmask"
                            onTextEdited: val => ipv4AddrModel.setProperty(v4AddrRow.index, "netmask", val)
                        }
                        TableCellField {
                            text: v4AddrRow.gateway
                            placeholderText: v4AddrRow.index === 0 ? "10.0.0.2" : Translation.tr("Optional")
                            invalid: editor.ipv4InvalidAddrRow === v4AddrRow.index && editor.ipv4InvalidAddrField === "gateway"
                            onTextEdited: val => ipv4AddrModel.setProperty(v4AddrRow.index, "gateway", val)
                        }
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.verysmall
                            colBackground: "transparent"
                            onClicked: {
                                if (ipv4AddrModel.count > 1) {
                                    ipv4AddrModel.remove(v4AddrRow.index);
                                } else {
                                    ipv4AddrModel.setProperty(0, "address", "");
                                    ipv4AddrModel.setProperty(0, "netmask", "");
                                    ipv4AddrModel.setProperty(0, "gateway", "");
                                }
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "delete"
                                iconSize: Appearance.font.pixelSize.larger
                                color: Appearance.colors.colSubtext
                            }
                            StyledToolTip {
                                text: Translation.tr("Remove address")
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    RippleButtonWithIcon {
                        materialIcon: "add"
                        mainText: Translation.tr("Add address")
                        onClicked: ipv4AddrModel.append({ address: "", netmask: "255.255.255.0", gateway: "" })
                    }
                    Item { Layout.fillWidth: true }
                    StyledText {
                        text: Translation.tr("Netmask accepts 255.0.0.0 or prefix 8")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }

        ContentSection {
            visible: editor.ipv4Method !== "disabled"
            icon: "dns"
            shape: MaterialShape.Shape.Clover4Leaf
            title: Translation.tr("DNS")

            FormCard {
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 10

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Automatic DNS")
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledSwitch {
                        checked: editor.ipv4AutoDns
                        onClicked: editor.ipv4AutoDns = checked
                    }
                }

                TableCellField {
                    Layout.fillWidth: true
                    text: editor.ipv4DnsText
                    placeholderText: Translation.tr("e.g. 8.8.8.8, 1.1.1.1")
                    invalid: editor.ipv4DnsError
                    onTextEdited: val => editor.ipv4DnsText = val
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    text: Translation.tr("Separate IP addresses with commas")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                FieldText {
                    fieldKey: "ipv4.dns-search"
                    text: Translation.tr("Search domains")
                    placeholderText: Translation.tr("Comma-separated")
                }
            }
        }

        ContentSection {
            visible: editor.ipv4Method !== "disabled"
            icon: "route"
            shape: MaterialShape.Shape.Fan
            title: Translation.tr("Routes")

            FormCard {
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 10

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Automatic routes")
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledSwitch {
                        checked: editor.ipv4AutoRoutes
                        onClicked: editor.ipv4AutoRoutes = checked
                    }
                }

                RowLayout {
                    visible: ipv4RouteModel.count > 0
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Address")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Netmask")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Gateway")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.preferredWidth: 80
                        text: Translation.tr("Metric")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    Item { Layout.preferredWidth: 36 }
                }

                Repeater {
                    model: ipv4RouteModel
                    delegate: RowLayout {
                        id: v4RouteRow
                        required property int index
                        required property string address
                        required property string netmask
                        required property string gateway
                        required property string metric
                        Layout.fillWidth: true
                        spacing: 8

                        TableCellField {
                            text: v4RouteRow.address
                            placeholderText: "10.0.0.0"
                            invalid: editor.ipv4InvalidRouteRow === v4RouteRow.index && editor.ipv4InvalidRouteField === "address"
                            onTextEdited: val => ipv4RouteModel.setProperty(v4RouteRow.index, "address", val)
                        }
                        TableCellField {
                            text: v4RouteRow.netmask
                            placeholderText: "255.0.0.0"
                            invalid: editor.ipv4InvalidRouteRow === v4RouteRow.index && editor.ipv4InvalidRouteField === "netmask"
                            onTextEdited: val => ipv4RouteModel.setProperty(v4RouteRow.index, "netmask", val)
                        }
                        TableCellField {
                            text: v4RouteRow.gateway
                            placeholderText: "10.0.0.1"
                            invalid: editor.ipv4InvalidRouteRow === v4RouteRow.index && editor.ipv4InvalidRouteField === "gateway"
                            onTextEdited: val => ipv4RouteModel.setProperty(v4RouteRow.index, "gateway", val)
                        }
                        TableCellField {
                            Layout.fillWidth: false
                            Layout.preferredWidth: 80
                            text: v4RouteRow.metric
                            placeholderText: "100"
                            invalid: editor.ipv4InvalidRouteRow === v4RouteRow.index && editor.ipv4InvalidRouteField === "metric"
                            onTextEdited: val => ipv4RouteModel.setProperty(v4RouteRow.index, "metric", val)
                        }
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.verysmall
                            colBackground: "transparent"
                            onClicked: ipv4RouteModel.remove(v4RouteRow.index)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "delete"
                                iconSize: Appearance.font.pixelSize.larger
                                color: Appearance.colors.colSubtext
                            }
                            StyledToolTip {
                                text: Translation.tr("Remove route")
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    RippleButtonWithIcon {
                        materialIcon: "add"
                        mainText: Translation.tr("Add route")
                        onClicked: ipv4RouteModel.append({ address: "", netmask: "255.255.255.0", gateway: "", metric: "" })
                    }
                    Item { Layout.fillWidth: true }
                }

                FieldText {
                    fieldKey: "ipv4.dhcp-client-id"
                    text: Translation.tr("DHCP client ID")
                    applies: editor.ipv4Method === "auto"
                }
                FieldSpin {
                    fieldKey: "ipv4.route-metric"
                    text: Translation.tr("Default route metric (-1 for automatic)")
                    defaultValue: -1
                    from: -1
                    to: 999999
                }
                FieldSwitch {
                    fieldKey: "ipv4.never-default"
                    buttonIcon: "alt_route"
                    text: Translation.tr("Use this connection only for resources on its network")
                }
                FieldSwitch {
                    fieldKey: "ipv4.may-fail"
                    buttonIcon: "check_circle"
                    text: Translation.tr("Require IPv4 addressing to complete")
                    onValue: "no"
                    offValue: "yes"
                }
            }
        }
    }

    // Tab 3: IPv6
    ColumnLayout {
        visible: tabBar.currentIndex === 3
        Layout.fillWidth: true
        spacing: 24

        ContentSection {
            icon: "public"
            shape: MaterialShape.Shape.Fan
            title: Translation.tr("IPv6 Method")

            FormCard {
                GridLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    columns: 2
                    columnSpacing: 16
                    rowSpacing: 4

                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Automatic")
                        checked: editor.ipv6Method === "auto"
                        onClicked: editor.ipv6Method = "auto"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Link-Local Only")
                        checked: editor.ipv6Method === "link-local"
                        onClicked: editor.ipv6Method = "link-local"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Automatic, DHCP only")
                        checked: editor.ipv6Method === "dhcp"
                        onClicked: editor.ipv6Method = "dhcp"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Ignore")
                        checked: editor.ipv6Method === "ignore"
                        onClicked: editor.ipv6Method = "ignore"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Manual")
                        checked: editor.ipv6Method === "manual"
                        onClicked: editor.ipv6Method = "manual"
                    }
                    StyledRadioButton {
                        Layout.fillWidth: true
                        description: Translation.tr("Disable")
                        checked: editor.ipv6Method === "disabled"
                        onClicked: editor.ipv6Method = "disabled"
                    }
                }
            }
        }

        ContentSection {
            visible: editor.ipv6Method === "manual"
            icon: "dns"
            shape: MaterialShape.Shape.Cookie4Sided
            title: Translation.tr("Addresses")

            FormCard {
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Address")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.preferredWidth: 90
                        text: Translation.tr("Prefix")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Gateway")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    Item { Layout.preferredWidth: 36 }
                }

                Repeater {
                    model: ipv6AddrModel
                    delegate: RowLayout {
                        id: v6AddrRow
                        required property int index
                        required property string address
                        required property string prefix
                        required property string gateway
                        Layout.fillWidth: true
                        spacing: 8

                        TableCellField {
                            text: v6AddrRow.address
                            placeholderText: "fd00::5"
                            invalid: editor.ipv6InvalidAddrRow === v6AddrRow.index && editor.ipv6InvalidAddrField === "address"
                            onTextEdited: val => ipv6AddrModel.setProperty(v6AddrRow.index, "address", val)
                        }
                        TableCellField {
                            Layout.fillWidth: false
                            Layout.preferredWidth: 90
                            text: v6AddrRow.prefix
                            placeholderText: "64"
                            invalid: editor.ipv6InvalidAddrRow === v6AddrRow.index && editor.ipv6InvalidAddrField === "prefix"
                            onTextEdited: val => ipv6AddrModel.setProperty(v6AddrRow.index, "prefix", val)
                        }
                        TableCellField {
                            text: v6AddrRow.gateway
                            placeholderText: v6AddrRow.index === 0 ? "fd00::1" : Translation.tr("Optional")
                            invalid: editor.ipv6InvalidAddrRow === v6AddrRow.index && editor.ipv6InvalidAddrField === "gateway"
                            onTextEdited: val => ipv6AddrModel.setProperty(v6AddrRow.index, "gateway", val)
                        }
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.verysmall
                            colBackground: "transparent"
                            onClicked: {
                                if (ipv6AddrModel.count > 1) {
                                    ipv6AddrModel.remove(v6AddrRow.index);
                                } else {
                                    ipv6AddrModel.setProperty(0, "address", "");
                                    ipv6AddrModel.setProperty(0, "prefix", "64");
                                    ipv6AddrModel.setProperty(0, "gateway", "");
                                }
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "delete"
                                iconSize: Appearance.font.pixelSize.larger
                                color: Appearance.colors.colSubtext
                            }
                            StyledToolTip {
                                text: Translation.tr("Remove address")
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    RippleButtonWithIcon {
                        materialIcon: "add"
                        mainText: Translation.tr("Add address")
                        onClicked: ipv6AddrModel.append({ address: "", prefix: "64", gateway: "" })
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }

        ContentSection {
            visible: editor.ipv6Method !== "disabled" && editor.ipv6Method !== "ignore"
            icon: "dns"
            shape: MaterialShape.Shape.Clover4Leaf
            title: Translation.tr("DNS")

            FormCard {
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 10

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Automatic DNS")
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledSwitch {
                        checked: editor.ipv6AutoDns
                        onClicked: editor.ipv6AutoDns = checked
                    }
                }

                TableCellField {
                    Layout.fillWidth: true
                    text: editor.ipv6DnsText
                    placeholderText: Translation.tr("e.g. 2606:4700:4700::1111, 2606:4700:4700::1001")
                    invalid: editor.ipv6DnsError
                    onTextEdited: val => editor.ipv6DnsText = val
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    text: Translation.tr("Separate IP addresses with commas")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                FieldText {
                    fieldKey: "ipv6.dns-search"
                    text: Translation.tr("Search domains")
                    placeholderText: Translation.tr("Comma-separated")
                }
            }
        }

        ContentSection {
            visible: editor.ipv6Method !== "disabled" && editor.ipv6Method !== "ignore"
            icon: "route"
            shape: MaterialShape.Shape.Arch
            title: Translation.tr("Routes & Privacy")

            FormCard {
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 10

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Automatic routes")
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledSwitch {
                        checked: editor.ipv6AutoRoutes
                        onClicked: editor.ipv6AutoRoutes = checked
                    }
                }

                RowLayout {
                    visible: ipv6RouteModel.count > 0
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Address")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.preferredWidth: 80
                        text: Translation.tr("Prefix")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Gateway")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.preferredWidth: 80
                        text: Translation.tr("Metric")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    Item { Layout.preferredWidth: 36 }
                }

                Repeater {
                    model: ipv6RouteModel
                    delegate: RowLayout {
                        id: v6RouteRow
                        required property int index
                        required property string address
                        required property string prefix
                        required property string gateway
                        required property string metric
                        Layout.fillWidth: true
                        spacing: 8

                        TableCellField {
                            text: v6RouteRow.address
                            placeholderText: "fd01::"
                            invalid: editor.ipv6InvalidRouteRow === v6RouteRow.index && editor.ipv6InvalidRouteField === "address"
                            onTextEdited: val => ipv6RouteModel.setProperty(v6RouteRow.index, "address", val)
                        }
                        TableCellField {
                            Layout.fillWidth: false
                            Layout.preferredWidth: 80
                            text: v6RouteRow.prefix
                            placeholderText: "64"
                            invalid: editor.ipv6InvalidRouteRow === v6RouteRow.index && editor.ipv6InvalidRouteField === "prefix"
                            onTextEdited: val => ipv6RouteModel.setProperty(v6RouteRow.index, "prefix", val)
                        }
                        TableCellField {
                            text: v6RouteRow.gateway
                            placeholderText: "fd00::1"
                            invalid: editor.ipv6InvalidRouteRow === v6RouteRow.index && editor.ipv6InvalidRouteField === "gateway"
                            onTextEdited: val => ipv6RouteModel.setProperty(v6RouteRow.index, "gateway", val)
                        }
                        TableCellField {
                            Layout.fillWidth: false
                            Layout.preferredWidth: 80
                            text: v6RouteRow.metric
                            placeholderText: "100"
                            invalid: editor.ipv6InvalidRouteRow === v6RouteRow.index && editor.ipv6InvalidRouteField === "metric"
                            onTextEdited: val => ipv6RouteModel.setProperty(v6RouteRow.index, "metric", val)
                        }
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.verysmall
                            colBackground: "transparent"
                            onClicked: ipv6RouteModel.remove(v6RouteRow.index)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "delete"
                                iconSize: Appearance.font.pixelSize.larger
                                color: Appearance.colors.colSubtext
                            }
                            StyledToolTip {
                                text: Translation.tr("Remove route")
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    RippleButtonWithIcon {
                        materialIcon: "add"
                        mainText: Translation.tr("Add route")
                        onClicked: ipv6RouteModel.append({ address: "", prefix: "64", gateway: "", metric: "" })
                    }
                    Item { Layout.fillWidth: true }
                }

                FieldCombo {
                    fieldKey: "ipv6.ip6-privacy"
                    text: Translation.tr("Privacy extensions")
                    model: [
                        { displayName: Translation.tr("Default"), value: "-1" },
                        { displayName: Translation.tr("Disabled"), value: "0" },
                        { displayName: Translation.tr("Prefer public address"), value: "1" },
                        { displayName: Translation.tr("Prefer temporary address"), value: "2" },
                    ]
                }
                FieldCombo {
                    fieldKey: "ipv6.addr-gen-mode"
                    text: Translation.tr("Address generation mode")
                    model: [
                        { displayName: Translation.tr("Default"), value: "default" },
                        { displayName: Translation.tr("Stable privacy"), value: "stable-privacy" },
                        { displayName: "EUI64", value: "eui64" },
                    ]
                }
                FieldSwitch {
                    fieldKey: "ipv6.never-default"
                    buttonIcon: "alt_route"
                    text: Translation.tr("Use this connection only for resources on its network")
                }
                FieldSwitch {
                    fieldKey: "ipv6.may-fail"
                    buttonIcon: "check_circle"
                    text: Translation.tr("Require IPv6 addressing to complete")
                    onValue: "no"
                    offValue: "yes"
                }
            }
        }
    }

    // Tab 4: Security (802.1X)
    ColumnLayout {
        visible: tabBar.currentIndex === 4
        Layout.fillWidth: true
        spacing: 24

        ContentSection {
            icon: "lock"
            shape: MaterialShape.Shape.Diamond
            title: Translation.tr("802.1X Security")

            FormCard {
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 10

                    MaterialSymbol {
                        text: "verified_user"
                        iconSize: Appearance.font.pixelSize.larger
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Enable IEEE 802.1X authentication")
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                    StyledSwitch {
                        checked: editor.securityEnabled
                        onClicked: editor.securityEnabled = checked
                    }
                }

                FieldCombo {
                    id: eapCombo
                    fieldKey: "802-1x.eap"
                    text: Translation.tr("Authentication")
                    applies: editor.securityEnabled
                    initial: WifiProfile.get("802-1x.eap") || "peap"
                    model: [
                        { displayName: "Protected EAP (PEAP)", value: "peap" },
                        { displayName: "Tunneled TLS (TTLS)", value: "ttls" },
                        { displayName: "TLS", value: "tls" },
                        { displayName: "PWD", value: "pwd" },
                        { displayName: "LEAP", value: "leap" },
                        { displayName: "FAST", value: "fast" },
                    ]
                }
                FieldCombo {
                    fieldKey: "802-1x.phase2-auth"
                    text: Translation.tr("Inner authentication")
                    applies: editor.securityEnabled && (eapCombo.current === "peap" || eapCombo.current === "ttls" || eapCombo.current === "fast")
                    model: [
                        { displayName: Translation.tr("None"), value: "" },
                        { displayName: "MSCHAPv2", value: "mschapv2" },
                        { displayName: "PAP", value: "pap" },
                        { displayName: "CHAP", value: "chap" },
                        { displayName: "MSCHAP", value: "mschap" },
                        { displayName: "GTC", value: "gtc" },
                        { displayName: "MD5", value: "md5" },
                    ]
                }
                FieldText {
                    fieldKey: "802-1x.identity"
                    text: Translation.tr("Username / Identity")
                    applies: editor.securityEnabled
                }
                FieldText {
                    fieldKey: "802-1x.anonymous-identity"
                    text: Translation.tr("Anonymous identity")
                    applies: editor.securityEnabled
                }
                FieldPassword {
                    fieldKey: "802-1x.password"
                    label: Translation.tr("Password")
                    applies: editor.securityEnabled && eapCombo.current !== "tls"
                }
                FieldText {
                    fieldKey: "802-1x.ca-cert"
                    text: Translation.tr("CA certificate")
                    placeholderText: Translation.tr("/path/to/ca.pem")
                    applies: editor.securityEnabled
                }
                FieldText {
                    fieldKey: "802-1x.client-cert"
                    text: Translation.tr("User certificate")
                    placeholderText: Translation.tr("/path/to/client.crt")
                    applies: editor.securityEnabled && eapCombo.current === "tls"
                }
                FieldText {
                    fieldKey: "802-1x.private-key"
                    text: Translation.tr("Private key")
                    placeholderText: Translation.tr("/path/to/client.key")
                    applies: editor.securityEnabled && eapCombo.current === "tls"
                }
                FieldPassword {
                    fieldKey: "802-1x.private-key-password"
                    label: Translation.tr("Private key password")
                    applies: editor.securityEnabled && eapCombo.current === "tls"
                }
            }
        }
    }

    // Error + Bottom buttons
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8

        StyledText {
            visible: editor.errorText !== ""
            Layout.fillWidth: true
            Layout.leftMargin: 8
            text: editor.errorText
            color: Appearance.m3colors.m3error
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item {
                Layout.fillWidth: true
            }
            DialogButton {
                buttonText: Translation.tr("Cancel")
                onClicked: editor.closeRequested()
            }
            DialogButton {
                buttonText: WifiProfile.applying ? Translation.tr("Applying…") : Translation.tr("Apply")
                enabled: !WifiProfile.applying
                onClicked: editor.save()
            }
        }
    }
}
