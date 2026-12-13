pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root

    // Filter / UI state
    property string ruleSearch: ""
    property string ruleFilter: "all" // "all" | "allow" | "deny" | "limit" | "v4" | "v6"

    property string quickIpAddr: ""
    property string quickIpAction: "deny"
    property string quickIpDirection: "in"
    property string quickIpPort: ""
    property string quickIpProto: "any"
    property string quickIpIface: ""
    property bool quickIpPrepend: true
    property string quickIpComment: ""
    property string quickIpError: ""

    property string portViewMode: "listening" // "listening" | "connections" | "all"
    property string portSearch: ""
    property string portProtoFilter: "all" // "all" | "tcp" | "udp"
    property string portExposureFilter: "all" // "all" | "exposed" | "loopback"

    property string appSearch: ""
    property bool appOnlyConfigured: false

    property string logSearch: ""
    property string logFilter: "all" // "all" | "block" | "allow"

    property bool confirmResetInline: false

    // Staged policy & security changes (batched into one pkexec prompt)
    property string stagedIncoming: "deny"
    property string stagedOutgoing: "allow"
    property string stagedRouted: "deny"
    property string stagedLogLevel: "low"
    property bool stagedIpv6: true
    property var stagedSecurity: ({})

    // Confirm dialog targets
    property string pendingConfirmKind: "" // "reset_ufw" | "lockdown" | "kill_pid" | "reset_security"
    property int pendingKillPid: 0
    property string pendingKillName: ""

    readonly property var quickIpSpec: ({
        action: root.quickIpAction,
        direction: root.quickIpDirection,
        srcAddr: root.quickIpDirection === "in" ? (root.quickIpAddr.trim() || "any") : "any",
        dstAddr: root.quickIpDirection === "out" ? (root.quickIpAddr.trim() || "any") : "any",
        dstPort: root.quickIpPort.trim(),
        proto: root.quickIpProto,
        inIface: root.quickIpDirection === "in" ? root.quickIpIface : "",
        outIface: root.quickIpDirection === "out" ? root.quickIpIface : "",
        comment: root.quickIpComment.trim()
    })

    readonly property bool policiesChanged: Firewall.ready && (
        root.stagedIncoming !== (Firewall.ufw?.defaultIncoming ?? "deny")
        || root.stagedOutgoing !== (Firewall.ufw?.defaultOutgoing ?? "allow")
        || root.stagedRouted !== (Firewall.ufw?.defaultForward ?? "deny")
    )
    readonly property bool logLevelChanged: Firewall.ready && root.stagedLogLevel !== (Firewall.ufw?.logLevel ?? "low")
    readonly property bool ipv6Changed: Firewall.ready && root.stagedIpv6 !== Boolean(Firewall.ufw?.ipv6 ?? true)

    readonly property int changedSecurityCount: {
        if (!Firewall.ready) return 0
        let count = 0
        for (const item of (Firewall.security ?? [])) {
            const staged = root.stagedSecurity[item.id]
            if (staged !== undefined && Boolean(staged) !== Boolean(item.enabled)) count++
        }
        return count
    }

    readonly property bool hasStagedChanges: root.policiesChanged || root.logLevelChanged || root.ipv6Changed || root.changedSecurityCount > 0

    readonly property var filteredRules: {
        const q = root.ruleSearch.toLowerCase().trim()
        const list = Firewall.ufw?.rules ?? []
        return list.filter(rule => {
            if (root.ruleFilter === "allow" && rule.action !== "allow") return false
            if (root.ruleFilter === "deny" && rule.action !== "deny" && rule.action !== "reject") return false
            if (root.ruleFilter === "limit" && rule.action !== "limit") return false
            if (root.ruleFilter === "v4" && rule.v6) return false
            if (root.ruleFilter === "v6" && !rule.v6) return false
            if (!q) return true
            const hay = `${rule.number} ${rule.action} ${rule.proto} ${rule.dstPort} ${rule.srcAddr} ${rule.dstAddr} ${rule.dapp} ${rule.inIface} ${rule.outIface} ${rule.comment} ${rule.summary}`.toLowerCase()
            return hay.includes(q)
        })
    }

    readonly property var ipRules: (Firewall.ufw?.rules ?? []).filter(r => r.isIpRule)

    readonly property var filteredPorts: {
        const q = root.portSearch.toLowerCase().trim()
        const list = Firewall.ports ?? []
        return list.filter(sock => {
            if (root.portViewMode === "listening" && !sock.isListening) return false
            if (root.portViewMode === "connections" && sock.isListening) return false
            if (root.portProtoFilter !== "all" && sock.proto !== root.portProtoFilter) return false
            if (root.portExposureFilter !== "all" && sock.exposure !== root.portExposureFilter) return false
            if (!q) return true
            const hay = `${sock.proto} ${sock.localPort} ${sock.localAddr} ${sock.peerAddr} ${sock.peerPort} ${sock.process} ${sock.pid} ${sock.state} ${sock.ufwVerdict}`.toLowerCase()
            return hay.includes(q)
        })
    }

    readonly property var filteredApps: {
        const q = root.appSearch.toLowerCase().trim()
        const list = Firewall.apps ?? []
        return list.filter(app => {
            if (root.appOnlyConfigured && !app.hasRule) return false
            if (!q) return true
            const hay = `${app.name} ${app.title} ${app.description} ${app.ports}`.toLowerCase()
            return hay.includes(q)
        })
    }

    readonly property var filteredLogs: {
        const q = root.logSearch.toLowerCase().trim()
        const list = Firewall.logs?.entries ?? []
        return list.filter(entry => {
            const act = String(entry.action ?? "").toUpperCase()
            if (root.logFilter === "block" && !act.includes("BLOCK")) return false
            if (root.logFilter === "allow" && !act.includes("ALLOW")) return false
            if (!q) return true
            const hay = `${entry.timeLabel} ${entry.action} ${entry.proto} ${entry.src} ${entry.dst} ${entry.spt} ${entry.dpt} ${entry.inIface} ${entry.outIface}`.toLowerCase()
            return hay.includes(q)
        })
    }

    function syncStagedFromService() {
        root.stagedIncoming = Firewall.ufw?.defaultIncoming ?? "deny"
        root.stagedOutgoing = Firewall.ufw?.defaultOutgoing ?? "allow"
        root.stagedRouted = Firewall.ufw?.defaultForward ?? "deny"
        root.stagedLogLevel = Firewall.ufw?.logLevel ?? "low"
        root.stagedIpv6 = Boolean(Firewall.ufw?.ipv6 ?? true)
        const secMap = {}
        for (const item of (Firewall.security ?? [])) {
            secMap[item.id] = Boolean(item.enabled)
        }
        root.stagedSecurity = secMap
    }

    function applySecurityPreset(mode) {
        const next = Object.assign({}, root.stagedSecurity)
        for (const item of (Firewall.security ?? [])) {
            if (!item.available) continue
            if (mode === "recommended") next[item.id] = Boolean(item.recommended)
            else if (mode === "strict") next[item.id] = Boolean(item.strict)
        }
        root.stagedSecurity = next
    }

    function applyStagedBatch() {
        const actions = []
        if (root.policiesChanged) {
            actions.push({
                op: "set_defaults",
                incoming: root.stagedIncoming,
                outgoing: root.stagedOutgoing,
                routed: root.stagedRouted
            })
        }
        if (root.logLevelChanged) {
            actions.push({ op: "set_logging", level: root.stagedLogLevel })
        }
        if (root.ipv6Changed) {
            actions.push({ op: "set_ipv6", enabled: root.stagedIpv6 })
        }
        if (root.changedSecurityCount > 0) {
            const toggles = {}
            for (const item of (Firewall.security ?? [])) {
                const staged = root.stagedSecurity[item.id]
                if (staged !== undefined && Boolean(staged) !== Boolean(item.enabled)) {
                    toggles[item.id] = Boolean(staged)
                }
            }
            actions.push({ op: "apply_security", toggles: toggles })
        }
        if (actions.length > 0) Firewall.applySecurityAndPolicies(actions)
    }

    function submitQuickIpRule() {
        root.quickIpError = ""
        const addr = root.quickIpAddr.trim()
        if (!addr || !Firewall.isValidIpOrCidr(addr) || addr.toLowerCase() === "any") {
            root.quickIpError = Translation.tr("Enter a valid IPv4/IPv6 address or CIDR subnet")
            return
        }
        const port = root.quickIpPort.trim()
        if (!Firewall.isValidPortSpec(port)) {
            root.quickIpError = Translation.tr("Invalid port or range")
            return
        }
        if (port.includes(":") && root.quickIpProto === "any") {
            root.quickIpError = Translation.tr("Port ranges require TCP or UDP protocol")
            return
        }
        Firewall.addRule(root.quickIpSpec, 0, root.quickIpPrepend)
    }

    function actionBadgeColor(action) {
        if (action === "allow") return Appearance.colors.colPrimaryContainer
        if (action === "limit") return Appearance.colors.colTertiaryContainer
        if (action === "deny" || action === "reject") return Appearance.colors.colErrorContainer
        return Appearance.colors.colSecondaryContainer
    }

    function actionTextColor(action) {
        if (action === "allow") return Appearance.colors.colOnPrimaryContainer
        if (action === "limit") return Appearance.colors.colOnTertiaryContainer
        if (action === "deny" || action === "reject") return Appearance.colors.colOnErrorContainer
        return Appearance.colors.colOnSecondaryContainer
    }

    function verdictLabel(verdict, ruleNum) {
        switch (verdict) {
            case "allowed": return ruleNum > 0 ? Translation.tr("Allowed (#%1)").arg(ruleNum) : Translation.tr("Allowed")
            case "allowed_scoped": return ruleNum > 0 ? Translation.tr("Allowed scoped (#%1)").arg(ruleNum) : Translation.tr("Allowed scoped")
            case "limited": return ruleNum > 0 ? Translation.tr("Rate limited (#%1)").arg(ruleNum) : Translation.tr("Rate limited")
            case "denied": return ruleNum > 0 ? Translation.tr("Blocked (#%1)").arg(ruleNum) : Translation.tr("Blocked")
            case "rejected": return ruleNum > 0 ? Translation.tr("Rejected (#%1)").arg(ruleNum) : Translation.tr("Rejected")
            case "default_deny": return Translation.tr("Blocked by default")
            case "default_reject": return Translation.tr("Rejected by default")
            case "default_allow": return Translation.tr("Allowed by default")
            case "loopback": return Translation.tr("Localhost only")
            case "inactive": return Translation.tr("UFW inactive")
            default: return Translation.tr("Active connection")
        }
    }

    function isMoveAllowed(index, delta) {
        const rules = Firewall.ufw?.rules ?? []
        const targetIdx = index + delta
        if (targetIdx < 0 || targetIdx >= rules.length) return false
        return Boolean(rules[index].v6) === Boolean(rules[targetIdx].v6)
    }

    Component.onCompleted: Firewall.refresh()

    Connections {
        target: Firewall
        function onReadyChanged() {
            if (Firewall.ready) root.syncStagedFromService()
        }
        function onUfwChanged() {
            if (Firewall.ready) root.syncStagedFromService()
        }
        function onSecurityChanged() {
            if (Firewall.ready) root.syncStagedFromService()
        }
    }

    Timer {
        id: portWatchTimer
        interval: Math.max(1500, Config.options?.firewall?.portWatchIntervalMs ?? 5000)
        repeat: true
        running: root.visible && Boolean(Config.options?.firewall?.portWatchAutoRefresh) && Firewall.ready
        onTriggered: Firewall.refreshPorts()
    }

    Loader {
        id: ruleDialogLoader
        source: Qt.resolvedUrl("FirewallRuleDialog.qml")
    }

    Dialog {
        id: confirmDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(440, Math.max(300, (parent?.width ?? 440) - 32))
        modal: true
        padding: 24
        property string message: ""
        property string confirmText: Translation.tr("Confirm")
        property bool isDestructive: true

        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Appearance.animation.elementMoveFast.duration; easing.type: Appearance.animation.elementMoveFast.type; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Appearance.animation.elementMoveFast.duration; easing.type: Appearance.animation.elementMoveFast.type; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
        }
        background: Item {
            StyledRectangularShadow { target: confirmDialogBg }
            Rectangle {
                id: confirmDialogBg
                anchors.fill: parent
                color: Appearance.colors.colLayer1
                radius: Appearance.rounding.large
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
            }
        }
        contentItem: ColumnLayout {
            spacing: 16
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Rectangle {
                    width: 36
                    height: 36
                    radius: Appearance.rounding.small
                    color: confirmDialog.isDestructive ? Appearance.colors.colErrorContainer : Appearance.colors.colSecondaryContainer
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: confirmDialog.isDestructive ? "warning" : "info"
                        iconSize: Appearance.font.pixelSize.large
                        color: confirmDialog.isDestructive ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    text: confirmDialog.title
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                    wrapMode: Text.Wrap
                }
            }
            StyledText {
                Layout.fillWidth: true
                text: confirmDialog.message
                color: Appearance.colors.colSubtext
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: {
                        root.pendingConfirmKind = ""
                        root.pendingKillPid = 0
                        root.pendingKillName = ""
                        confirmDialog.close()
                    }
                }
                DialogButton {
                    buttonText: confirmDialog.confirmText
                    colText: confirmDialog.isDestructive ? Appearance.colors.colError : Appearance.colors.colPrimary
                    onClicked: {
                        if (root.pendingConfirmKind === "reset_ufw") {
                            Firewall.resetFirewall()
                        } else if (root.pendingConfirmKind === "lockdown") {
                            Firewall.enableLockdown()
                        } else if (root.pendingConfirmKind === "reset_security") {
                            Firewall.resetSecurity()
                        } else if (root.pendingConfirmKind === "kill_pid" && root.pendingKillPid > 1) {
                            Firewall.killProcess(root.pendingKillPid, false)
                        }
                        root.pendingConfirmKind = ""
                        root.pendingKillPid = 0
                        root.pendingKillName = ""
                        confirmDialog.close()
                    }
                }
            }
        }
    }

    component FilterPill: RippleButton {
        id: pillRoot
        property string pillText: ""
        property string pillIcon: ""
        implicitHeight: 34
        horizontalPadding: 12
        buttonRadius: Appearance.rounding.full
        buttonRadiusPressed: Appearance.rounding.small
        colBackground: Appearance.colors.colLayer2
        colBackgroundHover: Appearance.colors.colLayer2Hover
        colRipple: Appearance.colors.colLayer2Active
        colBackgroundToggled: Appearance.colors.colPrimary
        colBackgroundToggledHover: Appearance.colors.colPrimaryHover
        colRippleToggled: Appearance.colors.colPrimaryActive
        contentItem: RowLayout {
            spacing: 6
            OptionalMaterialSymbol {
                icon: pillRoot.pillIcon
                iconSize: Appearance.font.pixelSize.normal
                color: pillRoot.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
            }
            StyledText {
                text: pillRoot.pillText
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: pillRoot.toggled ? Font.DemiBold : Font.Medium
                color: pillRoot.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
            }
        }
    }

    component IconOnlyButton: RippleButton {
        id: iconBtnRoot
        property string symbolName: ""
        property real size: 32
        property real iconSize: Appearance.font.pixelSize.large
        property color iconColor: Appearance.colors.colOnLayer2
        implicitWidth: size
        implicitHeight: size
        padding: 0
        buttonRadius: width / 2
        buttonRadiusPressed: Appearance.rounding.verysmall
        colBackground: Appearance.colors.colLayer2
        colBackgroundHover: Appearance.colors.colLayer2Hover
        colRipple: Appearance.colors.colLayer2Active
        contentItem: Item {
            implicitWidth: iconBtnRoot.size
            implicitHeight: iconBtnRoot.size
            MaterialSymbol {
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: iconBtnRoot.symbolName
                iconSize: iconBtnRoot.iconSize
                color: iconBtnRoot.iconColor
            }
        }
    }

    component BadgeChip: Rectangle {
        id: badgeRoot
        property string label: ""
        property color colBg: Appearance.colors.colSecondaryContainer
        property color colFg: Appearance.colors.colOnSecondaryContainer
        implicitWidth: badgeText.implicitWidth + 14
        implicitHeight: badgeText.implicitHeight + 6
        radius: Appearance.rounding.full
        color: badgeRoot.colBg
        StyledText {
            id: badgeText
            anchors.centerIn: parent
            text: badgeRoot.label
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.DemiBold
            color: badgeRoot.colFg
            tabularNums: true
        }
    }

    // ── Section 1: Overview & Default Policies ─────────────────────────────
    ContentSection {
        icon: "shield"
        shape: MaterialShape.Shape.Cookie6Sided
        title: Translation.tr("Firewall")

        NoticeBox {
            visible: Firewall.ready && !Firewall.tools.ufw
            Layout.fillWidth: true
            materialIcon: "warning"
            text: Translation.tr("UFW is not installed on this system. Port Watch and kernel security inspection still work, while UFW rule management requires the ufw package.")
        }

        // Hero status card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroCol.implicitHeight + 28
            radius: Appearance.rounding.normal
            color: Firewall.isLockdownActive
                ? Appearance.colors.colErrorContainer
                : (Firewall.ufw?.enabled ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1)

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }

            ColumnLayout {
                id: heroCol
                anchors { fill: parent; margins: 14 }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        width: 46
                        height: 46
                        radius: Appearance.rounding.small
                        color: Firewall.isLockdownActive
                            ? Appearance.colors.colError
                            : (Firewall.ufw?.enabled ? Appearance.colors.colPrimary : Appearance.colors.colLayer2)

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: Firewall.isLockdownActive
                                ? "lock"
                                : (Firewall.ufw?.enabled ? "verified_user" : "gpp_maybe")
                            fill: 1
                            iconSize: Appearance.font.pixelSize.huge
                            color: Firewall.isLockdownActive
                                ? Appearance.colors.colOnError
                                : (Firewall.ufw?.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext)
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            StyledText {
                                text: {
                                    if (!Firewall.ready) return Translation.tr("Loading firewall status...")
                                    if (Firewall.isLockdownActive) return Translation.tr("Emergency lockdown active")
                                    return Firewall.ufw?.enabled
                                        ? Translation.tr("UFW firewall active")
                                        : Translation.tr("UFW firewall inactive")
                                }
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.DemiBold
                                color: Firewall.isLockdownActive
                                    ? Appearance.colors.colOnErrorContainer
                                    : (Firewall.ufw?.enabled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1)
                                animateChange: true
                            }

                            BadgeChip {
                                visible: Firewall.ready
                                label: Firewall.ufw?.enabled ? Translation.tr("ENABLED") : Translation.tr("DISABLED")
                                colBg: Firewall.ufw?.enabled ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                                colFg: Firewall.ufw?.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (!Firewall.ready) return Translation.tr("Inspecting rules, sockets, and kernel security...")
                                const rulesLen = (Firewall.ufw?.rules ?? []).length
                                const expPorts = Firewall.exposedPortCount
                                const inc = String(Firewall.ufw?.defaultIncoming ?? "deny").toUpperCase()
                                const out = String(Firewall.ufw?.defaultOutgoing ?? "allow").toUpperCase()
                                const iface = Firewall.interfaces?.defaultInterface
                                const gw = Firewall.interfaces?.defaultGateway
                                let summary = Translation.tr("%1 rules • %2 exposed ports • Default: IN %3 / OUT %4")
                                    .arg(rulesLen).arg(expPorts).arg(inc).arg(out)
                                if (iface) summary += ` • ${iface}`
                                if (gw) summary += ` (GW ${gw})`
                                return summary
                            }
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            tabularNums: true
                            color: Firewall.isLockdownActive
                                ? Appearance.colors.colOnErrorContainer
                                : (Firewall.ufw?.enabled ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext)
                            wrapMode: Text.Wrap
                        }
                    }

                    MaterialLoadingIndicator {
                        visible: Firewall.busy || Firewall.actionRunning
                        implicitSize: 28
                    }

                    StyledSwitch {
                        id: masterUfwSwitch
                        enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                        checked: Boolean(Firewall.ufw?.enabled)
                        onClicked: {
                            // Keep UI switch aligned with real state until pkexec finishes
                            const target = !Boolean(Firewall.ufw?.enabled)
                            masterUfwSwitch.checked = Boolean(Firewall.ufw?.enabled)
                            Firewall.setEnabled(target)
                        }
                        Connections {
                            target: Firewall
                            function onUfwChanged() {
                                masterUfwSwitch.checked = Boolean(Firewall.ufw?.enabled)
                            }
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButtonWithIcon {
                        materialIcon: "add"
                        mainText: Translation.tr("Add rule")
                        enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                        onClicked: ruleDialogLoader.item?.openNew({ mode: "port" })
                    }

                    RippleButtonWithIcon {
                        materialIcon: "refresh"
                        mainText: Translation.tr("Refresh")
                        enabled: !Firewall.busy
                        onClicked: Firewall.refresh()
                    }

                    RippleButtonWithIcon {
                        visible: !Firewall.isLockdownActive
                        materialIcon: "lock"
                        mainText: Translation.tr("Emergency lockdown")
                        enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                        onClicked: {
                            root.pendingConfirmKind = "lockdown"
                            confirmDialog.title = Translation.tr("Enable emergency lockdown?")
                            confirmDialog.message = Translation.tr("This enables UFW and sets both incoming and outgoing default policies to DENY, blocking all new network traffic until restored.")
                            confirmDialog.confirmText = Translation.tr("Lock down")
                            confirmDialog.isDestructive = true
                            confirmDialog.open()
                        }
                    }

                    RippleButtonWithIcon {
                        visible: Firewall.isLockdownActive
                        materialIcon: "lock_open"
                        mainText: Translation.tr("Restore from lockdown")
                        enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                        onClicked: Firewall.restoreFromLockdown()
                    }

                    RippleButtonWithIcon {
                        materialIcon: "restart_alt"
                        mainText: Translation.tr("Reset UFW")
                        enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                        onClicked: {
                            root.pendingConfirmKind = "reset_ufw"
                            confirmDialog.title = Translation.tr("Reset all UFW rules?")
                            confirmDialog.message = Translation.tr("This disables UFW and removes all custom firewall rules, restoring factory defaults.")
                            confirmDialog.confirmText = Translation.tr("Reset UFW")
                            confirmDialog.isDestructive = true
                            confirmDialog.open()
                        }
                    }
                }
            }
        }

        // Quick-jump bar to sections
        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { label: Translation.tr("Rules"), icon: "rule", term: Translation.tr("Firewall rules") },
                    { label: Translation.tr("IP rules"), icon: "public", term: Translation.tr("IP and subnet rules") },
                    { label: Translation.tr("Port watch"), icon: "radar", term: Translation.tr("Port watch") },
                    { label: Translation.tr("Security"), icon: "security", term: Translation.tr("Security and hardening") },
                    { label: Translation.tr("App profiles"), icon: "apps", term: Translation.tr("Application profiles") },
                    { label: Translation.tr("Logs"), icon: "receipt_long", term: Translation.tr("Firewall logs") }
                ]
                delegate: FilterPill {
                    required property var modelData
                    pillText: modelData.label
                    pillIcon: modelData.icon
                    onClicked: root.goTo(modelData.term)
                }
            }
        }

        // Default Policies & Global UFW Settings
        GroupedList {
            ConfigComboBox {
                buttonIcon: "south_west"
                text: Translation.tr("Default incoming policy")
                description: Translation.tr("Action for inbound connections not matching a rule (recommended: Deny)")
                enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                model: [
                    { displayName: Translation.tr("Deny (drop silently)"), value: "deny" },
                    { displayName: Translation.tr("Reject (send refusal)"), value: "reject" },
                    { displayName: Translation.tr("Allow"), value: "allow" }
                ]
                currentValue: root.stagedIncoming
                onSelected: val => root.stagedIncoming = val
            }

            ConfigComboBox {
                buttonIcon: "north_east"
                text: Translation.tr("Default outgoing policy")
                description: Translation.tr("Action for outbound connections from this machine (recommended: Allow)")
                enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                model: [
                    { displayName: Translation.tr("Allow"), value: "allow" },
                    { displayName: Translation.tr("Deny"), value: "deny" },
                    { displayName: Translation.tr("Reject"), value: "reject" }
                ]
                currentValue: root.stagedOutgoing
                onSelected: val => root.stagedOutgoing = val
            }

            ConfigComboBox {
                buttonIcon: "alt_route"
                text: Translation.tr("Default routed / forward policy")
                description: Translation.tr("Action for forwarded traffic between interfaces")
                enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                model: [
                    { displayName: Translation.tr("Deny"), value: "deny" },
                    { displayName: Translation.tr("Reject"), value: "reject" },
                    { displayName: Translation.tr("Allow"), value: "allow" }
                ]
                currentValue: root.stagedRouted
                onSelected: val => root.stagedRouted = val
            }

            ConfigComboBox {
                buttonIcon: "receipt_long"
                text: Translation.tr("UFW logging level")
                description: Translation.tr("Controls kernel log verbosity for blocked and allowed packets")
                enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                model: [
                    { displayName: Translation.tr("Off"), value: "off" },
                    { displayName: Translation.tr("Low (blocked packets)"), value: "low" },
                    { displayName: Translation.tr("Medium"), value: "medium" },
                    { displayName: Translation.tr("High"), value: "high" },
                    { displayName: Translation.tr("Full (all packets)"), value: "full" }
                ]
                currentValue: root.stagedLogLevel
                onSelected: val => root.stagedLogLevel = val
            }

            ConfigSwitch {
                id: ipv6Switch
                buttonIcon: "language"
                text: Translation.tr("IPv6 firewall rules")
                description: Translation.tr("Manage IPv6 rules alongside IPv4 rules in UFW")
                enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                checked: root.stagedIpv6
                onClicked: root.stagedIpv6 = ipv6Switch.checked
                Connections {
                    target: root
                    function onStagedIpv6Changed() {
                        ipv6Switch.checked = root.stagedIpv6
                    }
                }
            }
        }

        // Shared Staged Apply Bar (when policies or security settings have pending edits)
        Rectangle {
            visible: root.hasStagedChanges
            Layout.fillWidth: true
            implicitHeight: stagedBarRow.implicitHeight + 18
            radius: Appearance.rounding.normal
            color: Appearance.colors.colPrimaryContainer
            border.width: 1
            border.color: Appearance.colors.colPrimary

            RowLayout {
                id: stagedBarRow
                anchors { fill: parent; margins: 9; leftMargin: 14; rightMargin: 10 }
                spacing: 10

                MaterialSymbol {
                    text: "pending_actions"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnPrimaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Pending policy or security changes ready to apply in a single pkexec prompt")
                    color: Appearance.colors.colOnPrimaryContainer
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    wrapMode: Text.Wrap
                }

                DialogButton {
                    buttonText: Translation.tr("Discard")
                    onClicked: root.syncStagedFromService()
                }

                DialogButton {
                    buttonText: Translation.tr("Apply changes")
                    enabled: !Firewall.actionRunning
                    onClicked: root.applyStagedBatch()
                }
            }
        }
    }

    // ── Section 2: Firewall Rules ──────────────────────────────────────────
    ContentSection {
        icon: "rule"
        shape: MaterialShape.Shape.Arch
        title: Translation.tr("Firewall rules")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Rules are evaluated top to bottom (first match wins). Insert specific deny rules above broad allow rules.")
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ToolbarTextField {
                Layout.fillWidth: true
                implicitHeight: 40
                leadingIcon: "search"
                clearable: true
                placeholderText: Translation.tr("Filter rules by port, IP, protocol, or comment")
                text: root.ruleSearch
                onTextEdited: root.ruleSearch = text
                onCleared: root.ruleSearch = ""
            }

            RippleButtonWithIcon {
                materialIcon: "add"
                mainText: Translation.tr("New rule")
                enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                onClicked: ruleDialogLoader.item?.openNew({ mode: "port" })
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { label: Translation.tr("All"), value: "all" },
                    { label: Translation.tr("Allow"), value: "allow" },
                    { label: Translation.tr("Deny / Reject"), value: "deny" },
                    { label: Translation.tr("Limit"), value: "limit" },
                    { label: Translation.tr("IPv4"), value: "v4" },
                    { label: Translation.tr("IPv6"), value: "v6" }
                ]
                delegate: FilterPill {
                    required property var modelData
                    pillText: modelData.label
                    toggled: root.ruleFilter === modelData.value
                    onClicked: root.ruleFilter = modelData.value
                }
            }
        }

        // Quick Service Rule Templates
        Flow {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: Translation.tr("Quick templates:")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                height: 30
                verticalAlignment: Text.AlignVCenter
            }

            Repeater {
                model: [
                    { label: "SSH (Limit 22)", mode: "port", action: "limit", dstPort: "22", proto: "tcp", comment: "SSH rate limit" },
                    { label: "HTTPS (443)", mode: "port", action: "allow", dstPort: "443", proto: "tcp", comment: "HTTPS" },
                    { label: "HTTP (80)", mode: "port", action: "allow", dstPort: "80", proto: "tcp", comment: "HTTP" },
                    { label: "KDE Connect", mode: "port", action: "allow", dstPort: "1714:1764", proto: "tcp", comment: "KDE Connect" },
                    { label: "LocalSend", mode: "port", action: "allow", dstPort: "53317", proto: "tcp", comment: "LocalSend" },
                    { label: "mDNS (5353)", mode: "port", action: "allow", dstPort: "5353", proto: "udp", comment: "mDNS" }
                ]
                delegate: RippleButton {
                    required property var modelData
                    implicitHeight: 30
                    horizontalPadding: 10
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer1Hover
                    enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                    onClicked: ruleDialogLoader.item?.openNew(modelData)
                    contentItem: StyledText {
                        text: "+ " + modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        // Rules list container
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.max(76, rulesCol.implicitHeight + 20)
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1

            ColumnLayout {
                id: rulesCol
                anchors { fill: parent; margins: 10 }
                spacing: 4

                StyledText {
                    visible: root.filteredRules.length === 0
                    Layout.fillWidth: true
                    Layout.margins: 12
                    text: !Firewall.ready
                        ? Translation.tr("Loading...")
                        : ((Firewall.ufw?.rules ?? []).length === 0
                            ? Translation.tr("No UFW rules configured yet")
                            : Translation.tr("No rules match the current filter"))
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }

                Repeater {
                    model: root.filteredRules
                    delegate: Rectangle {
                        id: ruleCard
                        required property var modelData
                        readonly property int realIndex: (Firewall.ufw?.rules ?? []).findIndex(r => r.number === ruleCard.modelData.number)
                        readonly property bool canMoveUp: root.isMoveAllowed(realIndex, -1)
                        readonly property bool canMoveDown: root.isMoveAllowed(realIndex, 1)

                        Layout.fillWidth: true
                        implicitHeight: ruleRow.implicitHeight + 18
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer2

                        RowLayout {
                            id: ruleRow
                            anchors { fill: parent; margins: 9; leftMargin: 12; rightMargin: 10 }
                            spacing: 10

                            StyledText {
                                text: `#${ruleCard.modelData.number}`
                                font.family: Appearance.font.family.monospace
                                font.weight: Font.DemiBold
                                tabularNums: true
                                color: Appearance.colors.colSubtext
                                Layout.preferredWidth: 34
                            }

                            BadgeChip {
                                label: String(ruleCard.modelData.action).toUpperCase()
                                colBg: root.actionBadgeColor(ruleCard.modelData.action)
                                colFg: root.actionTextColor(ruleCard.modelData.action)
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: ruleCard.modelData.summary
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnLayer2
                                        elide: Text.ElideRight
                                    }

                                    BadgeChip {
                                        label: ruleCard.modelData.v6 ? "IPv6" : "IPv4"
                                        colBg: Appearance.colors.colLayer3
                                        colFg: Appearance.colors.colOnLayer3
                                    }

                                    BadgeChip {
                                        visible: ruleCard.modelData.direction !== ""
                                        label: String(ruleCard.modelData.direction).toUpperCase()
                                        colBg: Appearance.colors.colLayer3
                                        colFg: Appearance.colors.colOnLayer3
                                    }

                                    BadgeChip {
                                        visible: ruleCard.modelData.logMode !== ""
                                        label: String(ruleCard.modelData.logMode).toUpperCase()
                                        colBg: Appearance.colors.colSecondaryContainer
                                        colFg: Appearance.colors.colOnSecondaryContainer
                                    }
                                }

                                StyledText {
                                    visible: ruleCard.modelData.comment !== ""
                                    Layout.fillWidth: true
                                    text: Translation.tr("Comment: %1").arg(ruleCard.modelData.comment)
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                }
                            }

                            IconOnlyButton {
                                size: 32
                                symbolName: "arrow_upward"
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                colRipple: Appearance.colors.colLayer3Active
                                enabled: ruleCard.canMoveUp && !Firewall.actionRunning
                                onClicked: Firewall.moveRule(ruleCard.modelData.number, ruleCard.modelData.number - 1)
                                StyledToolTip { text: Translation.tr("Move rule up") }
                            }

                            IconOnlyButton {
                                size: 32
                                symbolName: "arrow_downward"
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                colRipple: Appearance.colors.colLayer3Active
                                enabled: ruleCard.canMoveDown && !Firewall.actionRunning
                                onClicked: Firewall.moveRule(ruleCard.modelData.number, ruleCard.modelData.number + 1)
                                StyledToolTip { text: Translation.tr("Move rule down") }
                            }

                            IconOnlyButton {
                                size: 32
                                symbolName: "content_copy"
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                colRipple: Appearance.colors.colLayer3Active
                                enabled: !Firewall.actionRunning
                                onClicked: ruleDialogLoader.item?.openNew({
                                    mode: ruleCard.modelData.dapp ? "app" : (ruleCard.modelData.isIpRule ? "ip" : "port"),
                                    action: ruleCard.modelData.action,
                                    direction: ruleCard.modelData.direction,
                                    proto: ruleCard.modelData.proto,
                                    dstPort: ruleCard.modelData.dstPort === "any" ? "" : ruleCard.modelData.dstPort,
                                    srcAddr: (ruleCard.modelData.srcAddr === "0.0.0.0/0" || ruleCard.modelData.srcAddr === "::/0") ? "" : ruleCard.modelData.srcAddr,
                                    dstAddr: (ruleCard.modelData.dstAddr === "0.0.0.0/0" || ruleCard.modelData.dstAddr === "::/0") ? "" : ruleCard.modelData.dstAddr,
                                    inIface: ruleCard.modelData.inIface,
                                    outIface: ruleCard.modelData.outIface,
                                    app: ruleCard.modelData.dapp,
                                    logMode: ruleCard.modelData.logMode,
                                    comment: ruleCard.modelData.comment
                                })
                                StyledToolTip { text: Translation.tr("Duplicate into new rule") }
                            }

                            IconOnlyButton {
                                size: 32
                                symbolName: "delete"
                                colBackground: Appearance.colors.colLayer3
                                colBackgroundHover: Appearance.colors.colLayer3Hover
                                colRipple: Appearance.colors.colLayer3Active
                                enabled: !Firewall.actionRunning
                                onClicked: Firewall.deleteRule(ruleCard.modelData.number, ruleCard.modelData.rawTuple)
                                StyledToolTip { text: Translation.tr("Delete rule") }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Section 3: IP and Subnet Rules ─────────────────────────────────────
    ContentSection {
        icon: "public"
        shape: MaterialShape.Shape.Clover8Leaf
        title: Translation.tr("IP and subnet rules")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Quickly block abusive peers, rate-limit hosts, or allow trusted LAN and VPN subnets without typing CLI commands.")
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.Wrap
        }

        GroupedList {
            ConfigTextArea {
                id: quickIpField
                buttonIcon: "lan"
                text: Translation.tr("IP address or CIDR subnet")
                description: Translation.tr("Supports IPv4 and IPv6 addresses or ranges (e.g. 203.0.113.5 or 192.168.1.0/24)")
                placeholderText: "e.g. 192.168.1.0/24"
                colBackground: Appearance.colors.colLayer2
                colBackgroundFocused: Appearance.colors.colLayer2
                colBorder: root.quickIpError !== "" ? Appearance.colors.colError : Appearance.colors.colOutlineVariant
                value: root.quickIpAddr
                onValueChanged: {
                    root.quickIpAddr = value
                    root.quickIpError = ""
                }
            }

            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 6

                Repeater {
                    model: Firewall.detectedSubnets.map(s => ({ label: Translation.tr("LAN %1 (%2)").arg(s.subnet).arg(s.iface), value: s.subnet, iface: s.iface })).concat([
                        { label: "RFC1918 192.168.0.0/16", value: "192.168.0.0/16", iface: "" },
                        { label: "RFC1918 10.0.0.0/8", value: "10.0.0.0/8", iface: "" },
                        { label: "RFC1918 172.16.0.0/12", value: "172.16.0.0/12", iface: "" },
                        { label: "Tailscale/CGNAT 100.64.0.0/10", value: "100.64.0.0/10", iface: "" }
                    ])
                    delegate: RippleButton {
                        required property var modelData
                        implicitHeight: 30
                        horizontalPadding: 10
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: {
                            quickIpField.value = modelData.value
                            root.quickIpAddr = modelData.value
                            if (modelData.iface) root.quickIpIface = modelData.iface
                            root.quickIpError = ""
                        }
                        contentItem: StyledText {
                            text: modelData.label
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                }
            }

            ConfigSelectionArray {
                icon: "gavel"
                text: Translation.tr("Action")
                currentValue: root.quickIpAction
                options: [
                    { displayName: Translation.tr("Deny"), icon: "block", value: "deny" },
                    { displayName: Translation.tr("Reject"), icon: "cancel", value: "reject" },
                    { displayName: Translation.tr("Limit"), icon: "speed", value: "limit" },
                    { displayName: Translation.tr("Allow"), icon: "check_circle", value: "allow" }
                ]
                onSelected: val => {
                    root.quickIpAction = val
                    root.quickIpPrepend = (val === "deny" || val === "reject" || val === "limit")
                }
            }

            ConfigSelectionArray {
                icon: "swap_horiz"
                text: Translation.tr("Direction")
                currentValue: root.quickIpDirection
                options: [
                    { displayName: Translation.tr("Incoming from IP"), value: "in" },
                    { displayName: Translation.tr("Outgoing to IP"), value: "out" }
                ]
                onSelected: val => root.quickIpDirection = val
            }

            ConfigRow {
                uniform: true

                ConfigTextArea {
                    id: quickIpPortField
                    buttonIcon: "tag"
                    text: Translation.tr("Port (optional)")
                    placeholderText: Translation.tr("any")
                    fieldWidth: 140
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundFocused: Appearance.colors.colLayer2
                    value: root.quickIpPort
                    onValueChanged: {
                        root.quickIpPort = value
                        root.quickIpError = ""
                    }
                }

                ConfigComboBox {
                    buttonIcon: "settings_ethernet"
                    text: Translation.tr("Protocol")
                    fieldWidth: 130
                    model: [
                        { displayName: Translation.tr("Any"), value: "any" },
                        { displayName: Translation.tr("TCP"), value: "tcp" },
                        { displayName: Translation.tr("UDP"), value: "udp" }
                    ]
                    currentValue: root.quickIpProto
                    onSelected: val => root.quickIpProto = val
                }
            }

            ConfigComboBox {
                buttonIcon: "router"
                text: Translation.tr("Interface (optional)")
                model: [{ displayName: Translation.tr("Any interface"), value: "" }].concat(
                    (Firewall.interfaces?.interfaces ?? []).map(i => ({
                        displayName: `${i.name} (${i.state})`,
                        value: i.name
                    }))
                )
                currentValue: root.quickIpIface
                onSelected: val => root.quickIpIface = val
            }

            ConfigSwitch {
                id: quickIpPrependSwitch
                buttonIcon: "vertical_align_top"
                text: Translation.tr("Insert at top priority (#1)")
                description: Translation.tr("Places this rule first so targeted IP blocks override broad allow rules")
                checked: root.quickIpPrepend
                onClicked: root.quickIpPrepend = quickIpPrependSwitch.checked
                Connections {
                    target: root
                    function onQuickIpPrependChanged() {
                        quickIpPrependSwitch.checked = root.quickIpPrepend
                    }
                }
            }

            ConfigTextArea {
                id: quickIpCommentField
                buttonIcon: "comment"
                text: Translation.tr("Comment (optional)")
                placeholderText: Translation.tr("Reason or host name")
                colBackground: Appearance.colors.colLayer2
                colBackgroundFocused: Appearance.colors.colLayer2
                value: root.quickIpComment
                onValueChanged: root.quickIpComment = value
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 8

                StyledText {
                    Layout.fillWidth: true
                    text: root.quickIpError !== ""
                        ? root.quickIpError
                        : (root.quickIpAddr.trim() === ""
                            ? Translation.tr("Enter an IP address or subnet above, then apply")
                            : Translation.tr("Ready to apply rule for %1").arg(root.quickIpAddr.trim()))
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: root.quickIpError !== "" ? Appearance.colors.colError : Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }

                DialogButton {
                    buttonText: Translation.tr("Apply IP rule")
                    enabled: Firewall.ready && Firewall.tools.ufw && !Firewall.actionRunning
                    onClicked: root.submitQuickIpRule()
                }
            }
        }

        // Active IP-scoped rules list
        ContentSubsection {
            title: Translation.tr("Active IP and subnet rules (%1)").arg(root.ipRules.length)

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(64, ipRulesCol.implicitHeight + 16)
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                ColumnLayout {
                    id: ipRulesCol
                    anchors { fill: parent; margins: 8 }
                    spacing: 4

                    StyledText {
                        visible: root.ipRules.length === 0
                        Layout.margins: 10
                        text: Translation.tr("No IP-specific rules configured")
                        color: Appearance.colors.colSubtext
                    }

                    Repeater {
                        model: root.ipRules
                        delegate: RowLayout {
                            id: ipRuleRow
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.leftMargin: 6
                            Layout.rightMargin: 6
                            spacing: 8

                            StyledText {
                                text: `#${ipRuleRow.modelData.number}`
                                font.family: Appearance.font.family.monospace
                                tabularNums: true
                                color: Appearance.colors.colSubtext
                            }

                            BadgeChip {
                                label: String(ipRuleRow.modelData.action).toUpperCase()
                                colBg: root.actionBadgeColor(ipRuleRow.modelData.action)
                                colFg: root.actionTextColor(ipRuleRow.modelData.action)
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: ipRuleRow.modelData.summary + (ipRuleRow.modelData.comment ? `  (${ipRuleRow.modelData.comment})` : "")
                                elide: Text.ElideRight
                                color: Appearance.colors.colOnLayer1
                            }

                            IconOnlyButton {
                                size: 30
                                symbolName: "delete"
                                enabled: !Firewall.actionRunning
                                onClicked: Firewall.deleteRule(ipRuleRow.modelData.number, ipRuleRow.modelData.rawTuple)
                                StyledToolTip { text: Translation.tr("Delete rule") }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Section 4: Port Watch ──────────────────────────────────────────────
    ContentSection {
        icon: "radar"
        shape: MaterialShape.Shape.Pentagon
        title: Translation.tr("Port watch")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Inspect live listening ports and active connections, check exposure against UFW, allow or block ports, or terminate owning processes.")
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            BadgeChip {
                label: Translation.tr("%1 listening").arg(Firewall.listeningPorts.length)
            }
            BadgeChip {
                label: Translation.tr("%1 exposed").arg(Firewall.exposedPortCount)
                colBg: Firewall.exposedPortCount > 0 ? Appearance.colors.colTertiaryContainer : Appearance.colors.colSecondaryContainer
                colFg: Firewall.exposedPortCount > 0 ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnSecondaryContainer
            }
            BadgeChip {
                label: Translation.tr("%1 active").arg(Firewall.activeConnections.length)
                colBg: Appearance.colors.colLayer2
                colFg: Appearance.colors.colOnLayer2
            }

            Item { Layout.fillWidth: true }

            MaterialLoadingIndicator {
                visible: Firewall.portsBusy
                implicitSize: 22
            }

            StyledComboBox {
                Layout.preferredWidth: 140
                model: [
                    { displayName: Translation.tr("Auto: Off"), value: 0 },
                    { displayName: Translation.tr("Auto: 2s"), value: 2000 },
                    { displayName: Translation.tr("Auto: 5s"), value: 5000 },
                    { displayName: Translation.tr("Auto: 10s"), value: 10000 }
                ]
                textRole: "displayName"
                currentIndex: {
                    if (!(Config.options?.firewall?.portWatchAutoRefresh ?? false)) return 0
                    const iv = Config.options?.firewall?.portWatchIntervalMs ?? 5000
                    if (iv === 2000) return 1
                    if (iv === 10000) return 3
                    return 2
                }
                onActivated: idx => {
                    const vals = [0, 2000, 5000, 10000]
                    const chosen = vals[idx] ?? 0
                    Config.options.firewall.portWatchAutoRefresh = chosen > 0
                    if (chosen > 0) Config.options.firewall.portWatchIntervalMs = chosen
                }
            }

            RippleButtonWithIcon {
                materialIcon: "refresh"
                mainText: Translation.tr("Scan")
                enabled: !Firewall.portsBusy
                onClicked: Firewall.refreshPorts()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ToolbarTextField {
                Layout.fillWidth: true
                implicitHeight: 40
                leadingIcon: "search"
                clearable: true
                placeholderText: Translation.tr("Search by port, process name, PID, or IP")
                text: root.portSearch
                onTextEdited: root.portSearch = text
                onCleared: root.portSearch = ""
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { label: Translation.tr("Listening"), value: "listening", kind: "view" },
                    { label: Translation.tr("Active connections"), value: "connections", kind: "view" },
                    { label: Translation.tr("All sockets"), value: "all", kind: "view" }
                ]
                delegate: FilterPill {
                    required property var modelData
                    pillText: modelData.label
                    toggled: root.portViewMode === modelData.value
                    onClicked: root.portViewMode = modelData.value
                }
            }

            Repeater {
                model: [
                    { label: "All proto", value: "all" },
                    { label: "TCP", value: "tcp" },
                    { label: "UDP", value: "udp" }
                ]
                delegate: FilterPill {
                    required property var modelData
                    pillText: modelData.label
                    toggled: root.portProtoFilter === modelData.value
                    onClicked: root.portProtoFilter = modelData.value
                }
            }

            Repeater {
                model: [
                    { label: Translation.tr("Any exposure"), value: "all" },
                    { label: Translation.tr("Exposed only"), value: "exposed" },
                    { label: Translation.tr("Localhost only"), value: "loopback" }
                ]
                delegate: FilterPill {
                    required property var modelData
                    pillText: modelData.label
                    toggled: root.portExposureFilter === modelData.value
                    onClicked: root.portExposureFilter = modelData.value
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: root.filteredPorts.length === 0 ? 72 : Math.min(460, Math.max(120, portListView.contentHeight + 16))
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            clip: true

            StyledText {
                visible: root.filteredPorts.length === 0
                anchors.centerIn: parent
                text: !Firewall.ready
                    ? Translation.tr("Loading...")
                    : (!Firewall.tools.ss
                        ? Translation.tr("ss (iproute2) is not installed")
                        : Translation.tr("No sockets match the current filter"))
                color: Appearance.colors.colSubtext
            }

            StyledListView {
                id: portListView
                visible: root.filteredPorts.length > 0
                anchors { fill: parent; margins: 8 }
                spacing: 6
                clip: true
                model: root.filteredPorts
                delegate: Rectangle {
                    id: portCard
                    required property var modelData
                    width: portListView.width
                    implicitHeight: portRow.implicitHeight + 16
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer2

                    RowLayout {
                        id: portRow
                        anchors { fill: parent; margins: 8; leftMargin: 12; rightMargin: 8 }
                        spacing: 10

                        BadgeChip {
                            label: `${String(portCard.modelData.proto).toUpperCase()} :${portCard.modelData.localPort}`
                            colBg: portCard.modelData.exposure === "exposed"
                                ? Appearance.colors.colTertiaryContainer
                                : Appearance.colors.colSecondaryContainer
                            colFg: portCard.modelData.exposure === "exposed"
                                ? Appearance.colors.colOnTertiaryContainer
                                : Appearance.colors.colOnSecondaryContainer
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                StyledText {
                                    text: portCard.modelData.process
                                        ? `${portCard.modelData.process} (PID ${portCard.modelData.pid})`
                                        : Translation.tr("System / unprivileged hidden")
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer2
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                BadgeChip {
                                    label: portCard.modelData.exposure === "exposed"
                                        ? Translation.tr("Exposed")
                                        : (portCard.modelData.exposure === "loopback" ? Translation.tr("Loopback") : Translation.tr("Interface"))
                                    colBg: portCard.modelData.exposure === "exposed"
                                        ? Appearance.colors.colErrorContainer
                                        : Appearance.colors.colLayer3
                                    colFg: portCard.modelData.exposure === "exposed"
                                        ? Appearance.colors.colOnErrorContainer
                                        : Appearance.colors.colOnLayer3
                                }

                                BadgeChip {
                                    visible: portCard.modelData.isListening
                                    label: root.verdictLabel(portCard.modelData.ufwVerdict, portCard.modelData.ufwRuleNumber)
                                    colBg: (portCard.modelData.ufwVerdict === "allowed" || portCard.modelData.ufwVerdict === "allowed_scoped")
                                        ? Appearance.colors.colPrimaryContainer
                                        : (portCard.modelData.ufwVerdict === "denied" || portCard.modelData.ufwVerdict === "rejected" || portCard.modelData.ufwVerdict === "default_deny"
                                            ? Appearance.colors.colSecondaryContainer
                                            : Appearance.colors.colLayer3)
                                    colFg: (portCard.modelData.ufwVerdict === "allowed" || portCard.modelData.ufwVerdict === "allowed_scoped")
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnLayer3
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: portCard.modelData.isListening
                                    ? `${portCard.modelData.state} • ${portCard.modelData.localEndpoint}`
                                    : `${portCard.modelData.state} • ${portCard.modelData.localEndpoint} -> ${portCard.modelData.peerEndpoint}`
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                tabularNums: true
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        RippleButtonWithIcon {
                            visible: portCard.modelData.isListening && portCard.modelData.localPort > 0 && Firewall.tools.ufw
                            implicitHeight: 32
                            horizontalPadding: 8
                            materialIcon: "add_moderator"
                            mainText: Translation.tr("Allow")
                            enabled: !Firewall.actionRunning
                            onClicked: ruleDialogLoader.item?.openNew({
                                mode: Firewall.detectedSubnets.length > 0 ? "ip" : "port",
                                action: "allow",
                                direction: "in",
                                proto: portCard.modelData.proto,
                                dstPort: String(portCard.modelData.localPort),
                                srcAddr: Firewall.detectedSubnets.length > 0 ? Firewall.detectedSubnets[0].subnet : "",
                                comment: portCard.modelData.process || `Port ${portCard.modelData.localPort}`
                            })
                            StyledToolTip { text: Translation.tr("Create UFW allow rule for this port") }
                        }

                        RippleButtonWithIcon {
                            visible: portCard.modelData.isListening && portCard.modelData.localPort > 0 && Firewall.tools.ufw
                            implicitHeight: 32
                            horizontalPadding: 8
                            materialIcon: "block"
                            mainText: Translation.tr("Block")
                            enabled: !Firewall.actionRunning
                            onClicked: ruleDialogLoader.item?.openNew({
                                mode: "port",
                                action: "deny",
                                direction: "in",
                                proto: portCard.modelData.proto,
                                dstPort: String(portCard.modelData.localPort),
                                prepend: true,
                                comment: portCard.modelData.process ? `Block ${portCard.modelData.process}` : `Block port ${portCard.modelData.localPort}`
                            })
                            StyledToolTip { text: Translation.tr("Block this port at top priority (#1)") }
                        }

                        RippleButtonWithIcon {
                            visible: !portCard.modelData.isListening && portCard.modelData.peerAddr && !portCard.modelData.peerAddr.startsWith("127.") && portCard.modelData.peerAddr !== "::1" && Firewall.tools.ufw
                            implicitHeight: 32
                            horizontalPadding: 8
                            materialIcon: "block"
                            mainText: Translation.tr("Block IP")
                            enabled: !Firewall.actionRunning
                            onClicked: ruleDialogLoader.item?.openNew({
                                mode: "ip",
                                action: "deny",
                                direction: "in",
                                srcAddr: portCard.modelData.peerAddr,
                                prepend: true,
                                comment: portCard.modelData.process ? `Peer of ${portCard.modelData.process}` : "Blocked peer"
                            })
                            StyledToolTip { text: Translation.tr("Block remote peer IP in UFW") }
                        }

                        IconOnlyButton {
                            visible: portCard.modelData.pid > 1
                            size: 32
                            symbolName: "dangerous"
                            colBackground: Appearance.colors.colLayer3
                            colBackgroundHover: Appearance.colors.colLayer3Hover
                            colRipple: Appearance.colors.colLayer3Active
                            enabled: !Firewall.actionRunning
                            onClicked: {
                                root.pendingConfirmKind = "kill_pid"
                                root.pendingKillPid = portCard.modelData.pid
                                root.pendingKillName = portCard.modelData.process || `PID ${portCard.modelData.pid}`
                                confirmDialog.title = Translation.tr("Terminate process?")
                                confirmDialog.message = Translation.tr("Send SIGTERM to %1 (PID %2) owning port %3?")
                                    .arg(root.pendingKillName)
                                    .arg(root.pendingKillPid)
                                    .arg(portCard.modelData.localPort)
                                confirmDialog.confirmText = Translation.tr("Terminate")
                                confirmDialog.isDestructive = true
                                confirmDialog.open()
                            }
                            StyledToolTip { text: Translation.tr("Terminate process owning this socket") }
                        }
                    }
                }
            }
        }
    }

    // ── Section 5: Security and Hardening ──────────────────────────────────
    ContentSection {
        icon: "security"
        shape: MaterialShape.Shape.Clover4Leaf
        title: Translation.tr("Security and hardening")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Kernel network and host hardening controls. Changes persist to /etc/ufw/sysctl.conf and /etc/sysctl.d/99-end4-firewall.conf and stage together for a single pkexec prompt.")
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.Wrap
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8

            RippleButtonWithIcon {
                materialIcon: "recommend"
                mainText: Translation.tr("Desktop recommended")
                enabled: Firewall.ready && !Firewall.actionRunning
                onClicked: root.applySecurityPreset("recommended")
            }

            RippleButtonWithIcon {
                materialIcon: "visibility_off"
                mainText: Translation.tr("Strict / stealth")
                enabled: Firewall.ready && !Firewall.actionRunning
                onClicked: root.applySecurityPreset("strict")
            }

            RippleButtonWithIcon {
                materialIcon: "restore"
                mainText: Translation.tr("Reset hardening")
                enabled: Firewall.ready && !Firewall.actionRunning
                onClicked: {
                    root.pendingConfirmKind = "reset_security"
                    confirmDialog.title = Translation.tr("Reset security hardening?")
                    confirmDialog.message = Translation.tr("Restore stock kernel and network sysctl defaults and remove the managed drop-in file?")
                    confirmDialog.confirmText = Translation.tr("Reset")
                    confirmDialog.isDestructive = true
                    confirmDialog.open()
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: Firewall.security
                delegate: Rectangle {
                    id: secCard
                    required property var modelData
                    required property int index
                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === (Firewall.security?.length ?? 0) - 1
                    readonly property bool stagedVal: root.stagedSecurity[modelData.id] !== undefined
                        ? Boolean(root.stagedSecurity[modelData.id])
                        : Boolean(modelData.enabled)

                    Layout.fillWidth: true
                    implicitHeight: Math.max(64, secSwitch.implicitHeight + 20)
                    color: Appearance.colors.colLayer1
                    topLeftRadius: isFirst ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                    bottomRightRadius: bottomLeftRadius

                    ConfigSwitch {
                        id: secSwitch
                        anchors { fill: parent; margins: 8; topMargin: 10; bottomMargin: 10 }
                        buttonIcon: secCard.modelData.category === "kernel" ? "memory" : "shield_lock"
                        text: secCard.modelData.title
                        description: {
                            let d = `${secCard.modelData.description} (${secCard.modelData.sysctlKey}=${secCard.modelData.rawValue || "?"})`
                            if (secCard.modelData.warning) d += ` • ${secCard.modelData.warning}`
                            return d
                        }
                        enabled: secCard.modelData.available && !Firewall.actionRunning
                        checked: secCard.stagedVal
                        onClicked: {
                            const next = Object.assign({}, root.stagedSecurity)
                            next[secCard.modelData.id] = secSwitch.checked
                            root.stagedSecurity = next
                        }
                        Connections {
                            target: root
                            function onStagedSecurityChanged() {
                                secSwitch.checked = secCard.stagedVal
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            visible: root.hasStagedChanges
            Layout.fillWidth: true
            implicitHeight: applyBottomRow.implicitHeight + 18
            radius: Appearance.rounding.normal
            color: Appearance.colors.colPrimaryContainer
            border.width: 1
            border.color: Appearance.colors.colPrimary

            RowLayout {
                id: applyBottomRow
                anchors { fill: parent; margins: 9; leftMargin: 14; rightMargin: 10 }
                spacing: 10

                MaterialSymbol {
                    text: "shield_lock"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnPrimaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("You have unapplied policy or security changes")
                    color: Appearance.colors.colOnPrimaryContainer
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    wrapMode: Text.Wrap
                }

                DialogButton {
                    buttonText: Translation.tr("Discard")
                    onClicked: root.syncStagedFromService()
                }

                DialogButton {
                    buttonText: Translation.tr("Apply changes")
                    enabled: !Firewall.actionRunning
                    onClicked: root.applyStagedBatch()
                }
            }
        }
    }

    // ── Section 6: Application Profiles ────────────────────────────────────
    ContentSection {
        icon: "apps"
        shape: MaterialShape.Shape.Flower
        title: Translation.tr("Application profiles")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Predefined port profiles installed in /etc/ufw/applications.d. Allow, rate-limit, or deny an application with one click.")
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ToolbarTextField {
                Layout.fillWidth: true
                implicitHeight: 40
                leadingIcon: "search"
                clearable: true
                placeholderText: Translation.tr("Search application profiles (e.g. KDEConnect, LocalSend, SSH)")
                text: root.appSearch
                onTextEdited: root.appSearch = text
                onCleared: root.appSearch = ""
            }

            FilterPill {
                pillText: Translation.tr("Active rules only")
                toggled: root.appOnlyConfigured
                onClicked: root.appOnlyConfigured = !root.appOnlyConfigured
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: root.filteredApps.length === 0 ? 72 : Math.min(360, Math.max(110, appsListView.contentHeight + 16))
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            clip: true

            StyledText {
                visible: root.filteredApps.length === 0
                anchors.centerIn: parent
                text: !Firewall.ready
                    ? Translation.tr("Loading...")
                    : Translation.tr("No UFW application profiles match your filter")
                color: Appearance.colors.colSubtext
            }

            StyledListView {
                id: appsListView
                visible: root.filteredApps.length > 0
                anchors { fill: parent; margins: 8 }
                spacing: 6
                clip: true
                model: root.filteredApps
                delegate: Rectangle {
                    id: appCard
                    required property var modelData
                    width: appsListView.width
                    implicitHeight: appCardRow.implicitHeight + 16
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer2

                    RowLayout {
                        id: appCardRow
                        anchors { fill: parent; margins: 8; leftMargin: 12; rightMargin: 8 }
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                StyledText {
                                    text: appCard.modelData.name
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer2
                                }

                                BadgeChip {
                                    visible: appCard.modelData.ports !== ""
                                    label: appCard.modelData.ports
                                    colBg: Appearance.colors.colLayer3
                                    colFg: Appearance.colors.colOnLayer3
                                }

                                BadgeChip {
                                    visible: appCard.modelData.hasRule
                                    label: Translation.tr("Configured")
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: appCard.modelData.description !== ""
                                text: appCard.modelData.description
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        RippleButtonWithIcon {
                            implicitHeight: 32
                            horizontalPadding: 8
                            materialIcon: "check_circle"
                            mainText: Translation.tr("Allow")
                            enabled: Firewall.tools.ufw && !Firewall.actionRunning
                            onClicked: Firewall.addRule({ action: "allow", direction: "in", app: appCard.modelData.name })
                        }

                        RippleButtonWithIcon {
                            implicitHeight: 32
                            horizontalPadding: 8
                            materialIcon: "speed"
                            mainText: Translation.tr("Limit")
                            enabled: Firewall.tools.ufw && !Firewall.actionRunning
                            onClicked: Firewall.addRule({ action: "limit", direction: "in", app: appCard.modelData.name })
                        }

                        IconOnlyButton {
                            size: 32
                            symbolName: "tune"
                            colBackground: Appearance.colors.colLayer3
                            colBackgroundHover: Appearance.colors.colLayer3Hover
                            colRipple: Appearance.colors.colLayer3Active
                            enabled: Firewall.tools.ufw && !Firewall.actionRunning
                            onClicked: ruleDialogLoader.item?.openNew({
                                mode: "app",
                                action: "allow",
                                app: appCard.modelData.name
                            })
                            StyledToolTip { text: Translation.tr("Customize rule for this profile") }
                        }
                    }
                }
            }
        }
    }

    // ── Section 7: Firewall Activity Logs ──────────────────────────────────
    ContentSection {
        icon: "receipt_long"
        shape: MaterialShape.Shape.Circle
        title: Translation.tr("Firewall logs")

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ToolbarTextField {
                Layout.fillWidth: true
                implicitHeight: 40
                leadingIcon: "search"
                clearable: true
                placeholderText: Translation.tr("Filter logs by IP, port, protocol, or interface")
                text: root.logSearch
                onTextEdited: root.logSearch = text
                onCleared: root.logSearch = ""
            }

            FilterPill {
                pillText: Translation.tr("All")
                toggled: root.logFilter === "all"
                onClicked: root.logFilter = "all"
            }

            FilterPill {
                pillText: Translation.tr("Blocked")
                toggled: root.logFilter === "block"
                onClicked: root.logFilter = "block"
            }

            FilterPill {
                pillText: Translation.tr("Allowed")
                toggled: root.logFilter === "allow"
                onClicked: root.logFilter = "allow"
            }

            MaterialLoadingIndicator {
                visible: Firewall.logsBusy
                implicitSize: 22
            }

            RippleButtonWithIcon {
                materialIcon: "refresh"
                mainText: Translation.tr("Refresh")
                enabled: !Firewall.logsBusy
                onClicked: Firewall.refreshLogs()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: root.filteredLogs.length === 0 ? 78 : Math.min(360, Math.max(110, logsListView.contentHeight + 16))
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            clip: true

            StyledText {
                visible: root.filteredLogs.length === 0
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 16 }
                horizontalAlignment: Text.AlignHCenter
                text: {
                    if (!Firewall.ready) return Translation.tr("Loading...")
                    if (!Firewall.logs?.available) return Firewall.logs?.error || Translation.tr("Kernel firewall logs unavailable")
                    if ((Firewall.logs?.entries ?? []).length === 0)
                        return Translation.tr("No UFW log entries found yet. Enable UFW and set logging to Low or higher to record traffic events.")
                    return Translation.tr("No log entries match the current filter")
                }
                color: Appearance.colors.colSubtext
                wrapMode: Text.Wrap
            }

            StyledListView {
                id: logsListView
                visible: root.filteredLogs.length > 0
                anchors { fill: parent; margins: 8 }
                spacing: 6
                clip: true
                model: root.filteredLogs
                delegate: Rectangle {
                    id: logCard
                    required property var modelData
                    width: logsListView.width
                    implicitHeight: logRow.implicitHeight + 14
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer2

                    RowLayout {
                        id: logRow
                        anchors { fill: parent; margins: 7; leftMargin: 12; rightMargin: 8 }
                        spacing: 10

                        BadgeChip {
                            label: logCard.modelData.action
                            colBg: String(logCard.modelData.action).includes("BLOCK")
                                ? Appearance.colors.colErrorContainer
                                : Appearance.colors.colPrimaryContainer
                            colFg: String(logCard.modelData.action).includes("BLOCK")
                                ? Appearance.colors.colOnErrorContainer
                                : Appearance.colors.colOnPrimaryContainer
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                text: `${logCard.modelData.proto || "IP"}  ${logCard.modelData.src}:${logCard.modelData.spt || "*"} -> ${logCard.modelData.dst}:${logCard.modelData.dpt || "*"}`
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                tabularNums: true
                                color: Appearance.colors.colOnLayer2
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: `${logCard.modelData.timeLabel}${logCard.modelData.inIface ? " • IN=" + logCard.modelData.inIface : ""}${logCard.modelData.outIface ? " • OUT=" + logCard.modelData.outIface : ""}`
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                tabularNums: true
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        RippleButtonWithIcon {
                            visible: logCard.modelData.src !== "" && Firewall.tools.ufw
                            implicitHeight: 30
                            horizontalPadding: 8
                            materialIcon: "block"
                            mainText: Translation.tr("Block IP")
                            enabled: !Firewall.actionRunning
                            onClicked: ruleDialogLoader.item?.openNew({
                                mode: "ip",
                                action: "deny",
                                direction: "in",
                                srcAddr: logCard.modelData.src,
                                prepend: true,
                                comment: "Blocked from firewall log"
                            })
                        }

                        RippleButtonWithIcon {
                            visible: logCard.modelData.dpt !== "" && Firewall.tools.ufw
                            implicitHeight: 30
                            horizontalPadding: 8
                            materialIcon: "add_moderator"
                            mainText: Translation.tr("Allow port")
                            enabled: !Firewall.actionRunning
                            onClicked: ruleDialogLoader.item?.openNew({
                                mode: "port",
                                action: "allow",
                                direction: "in",
                                dstPort: logCard.modelData.dpt,
                                proto: (String(logCard.modelData.proto).toLowerCase() === "udp") ? "udp" : "tcp",
                                comment: "Allowed from firewall log"
                            })
                        }
                    }
                }
            }
        }
    }
}
