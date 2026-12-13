pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    readonly property string scriptPath: FileUtils.trimFileProtocol(Qt.resolvedUrl("../scripts/privacy/firewall.py"))

    property bool ready: false
    property bool busy: false
    property bool portsBusy: false
    property bool logsBusy: false
    property bool actionRunning: false
    property string lastError: ""
    property string lastActionOutput: ""

    property var tools: ({ ufw: false, ss: false, ip: false, sysctl: false, systemctl: false, journalctl: false })
    property var ufw: ({
        installed: false,
        enabled: false,
        serviceActive: false,
        serviceEnabled: false,
        logLevel: "low",
        ipv6: true,
        defaultIncoming: "deny",
        defaultOutgoing: "allow",
        defaultForward: "deny",
        rules: []
    })
    property var interfaces: ({ interfaces: [], defaultGateway: "", defaultInterface: "" })
    property var apps: []
    property var security: []
    property var ports: []
    property var logs: ({ available: false, error: "", entries: [] })

    readonly property var listeningPorts: (root.ports ?? []).filter(p => p.isListening)
    readonly property var activeConnections: (root.ports ?? []).filter(p => !p.isListening)
    readonly property int exposedPortCount: root.listeningPorts.filter(p => p.exposure === "exposed").length
    readonly property var detectedSubnets: {
        const out = []
        const list = root.interfaces?.interfaces ?? []
        for (const item of list) {
            if (!item || item.name === "lo") continue
            for (const subnet of (item.subnets ?? [])) {
                out.push({ iface: item.name, state: item.state, subnet: subnet })
            }
        }
        return out
    }
    readonly property bool isLockdownActive: (root.ufw?.enabled ?? false)
        && (root.ufw?.defaultIncoming === "deny")
        && (root.ufw?.defaultOutgoing === "deny")

    signal actionCompleted(bool success, string message)

    function _applySnapshotData(data) {
        if (!data || typeof data !== "object") return
        if (data.tools) root.tools = data.tools
        if (data.ufw) root.ufw = data.ufw
        if (data.interfaces) root.interfaces = data.interfaces
        if (data.apps) root.apps = data.apps
        if (data.security) root.security = data.security
        if (data.ports) root.ports = data.ports
        if (data.logs) root.logs = data.logs
        root.ready = true
    }

    function refresh() {
        if (snapshotProc.running) return
        root.busy = true
        root.lastError = ""
        snapshotProc.collected = ""
        snapshotProc.errCollected = ""
        snapshotProc.running = true
    }

    function refreshPorts() {
        if (portsProc.running || snapshotProc.running) return
        root.portsBusy = true
        portsProc.collected = ""
        portsProc.running = true
    }

    function refreshLogs() {
        if (logsProc.running || snapshotProc.running) return
        root.logsBusy = true
        logsProc.collected = ""
        logsProc.running = true
    }

    function isValidPortSpec(raw) {
        const text = String(raw ?? "").trim()
        if (text === "" || text.toLowerCase() === "any") return true
        if (!/^\d{1,5}(:\d{1,5})?$/.test(text)) return false
        if (text.includes(":")) {
            const parts = text.split(":")
            const a = parseInt(parts[0], 10)
            const b = parseInt(parts[1], 10)
            return a >= 1 && b <= 65535 && a < b
        }
        const n = parseInt(text, 10)
        return n >= 1 && n <= 65535
    }

    function isValidIpOrCidr(raw) {
        const text = String(raw ?? "").trim()
        if (text === "" || text.toLowerCase() === "any") return true
        const slashIdx = text.indexOf("/")
        const ipPart = slashIdx >= 0 ? text.slice(0, slashIdx) : text
        const prefixPart = slashIdx >= 0 ? text.slice(slashIdx + 1) : ""
        if (slashIdx >= 0 && !/^\d{1,3}$/.test(prefixPart)) return false

        // IPv4 check
        if (/^(\d{1,3}\.){3}\d{1,3}$/.test(ipPart)) {
            const octets = ipPart.split(".").map(n => parseInt(n, 10))
            if (octets.some(o => o < 0 || o > 255)) return false
            if (slashIdx >= 0) {
                const p = parseInt(prefixPart, 10)
                return p >= 0 && p <= 32
            }
            return true
        }
        // IPv6 check (structural check; backend validates exact ipaddress.ip_network)
        if (ipPart.includes(":") && /^[0-9a-fA-F:]+$/.test(ipPart)) {
            if (slashIdx >= 0) {
                const p = parseInt(prefixPart, 10)
                return p >= 0 && p <= 128
            }
            return true
        }
        return false
    }

    function isValidInterface(raw) {
        const text = String(raw ?? "").trim()
        if (text === "" || text.toLowerCase() === "any") return true
        return /^[a-zA-Z0-9_.:-]{1,15}$/.test(text)
    }

    function sanitizeComment(raw) {
        return String(raw ?? "").trim().replace(/'/g, "").slice(0, 120)
    }

    function buildCliPreview(spec, insertPos, prepend) {
        const action = String(spec?.action ?? "allow").toLowerCase()
        const direction = String(spec?.direction ?? "in").toLowerCase()
        const logMode = String(spec?.logMode ?? "").toLowerCase()
        const inIface = String(spec?.inIface ?? "").trim()
        const outIface = String(spec?.outIface ?? "").trim()
        const srcAddr = String(spec?.srcAddr ?? "").trim() || "any"
        const dstAddr = String(spec?.dstAddr ?? "").trim() || "any"
        const srcPort = String(spec?.srcPort ?? "").trim()
        const dstPort = String(spec?.dstPort ?? "").trim()
        const proto = String(spec?.proto ?? "any").toLowerCase()
        const app = String(spec?.app ?? "").trim()
        const comment = sanitizeComment(spec?.comment ?? "")

        const args = ["ufw"]
        if (direction === "route") {
            args.push("route")
            if (insertPos && insertPos > 0) args.push("insert", String(insertPos))
            else if (prepend) args.push("prepend")
            args.push(action)
            if (inIface) args.push("in", "on", inIface)
            if (outIface) args.push("out", "on", outIface)
        } else {
            if (prepend) args.push("prepend")
            else if (insertPos && insertPos > 0) args.push("insert", String(insertPos))
            args.push(action, direction)
            const iface = direction === "in" ? inIface : (outIface || inIface)
            if (iface) args.push("on", iface)
        }
        if (logMode) args.push(logMode)

        const hasIface = Boolean(inIface || outIface)
        if (app) {
            if (srcAddr === "any" && dstAddr === "any" && !hasIface) {
                args.push(app.includes(" ") ? `'${app}'` : app)
            } else {
                args.push("from", srcAddr, "to", dstAddr, "app", app.includes(" ") ? `'${app}'` : app)
            }
        } else if (srcAddr === "any" && dstAddr === "any" && !srcPort && !hasIface && dstPort) {
            args.push(proto !== "any" ? `${dstPort}/${proto}` : dstPort)
        } else {
            args.push("from", srcAddr)
            if (srcPort) args.push("port", srcPort)
            args.push("to", dstAddr)
            if (dstPort) args.push("port", dstPort)
            if (proto !== "any") args.push("proto", proto)
        }

        if (comment) args.push("comment", `'${comment}'`)
        return args.join(" ")
    }

    function runBatch(actions) {
        if (root.actionRunning) return false
        if (!Array.isArray(actions) || actions.length === 0) return false
        root.actionRunning = true
        root.lastError = ""
        root.lastActionOutput = ""
        applyProc.collected = ""
        applyProc.errCollected = ""
        applyProc.exec({
            "command": ["pkexec", "python3", root.scriptPath, "--apply-json", JSON.stringify({ actions: actions })]
        })
        return true
    }

    function setEnabled(enabled) {
        return runBatch([{ op: "set_enabled", enabled: Boolean(enabled) }])
    }

    function addRule(ruleSpec, insertPos, prepend) {
        const actionObj = { op: "add_rule", rule: ruleSpec }
        if (prepend) actionObj.prepend = true
        else if (insertPos && insertPos > 0) actionObj.insertPos = insertPos
        return runBatch([actionObj])
    }

    function deleteRule(number, expectedTuple) {
        return runBatch([{ op: "delete_rule", number: number, expectedTuple: expectedTuple ?? "" }])
    }

    function moveRule(fromNumber, toNumber) {
        return runBatch([{ op: "move_rule", fromNumber: fromNumber, toNumber: toNumber }])
    }

    function applySecurityAndPolicies(actions) {
        return runBatch(actions)
    }

    function resetSecurity() {
        return runBatch([{ op: "reset_security" }])
    }

    function resetFirewall() {
        if (Config.ready) Config.options.firewall.lockdownActive = false
        return runBatch([{ op: "reset_ufw" }])
    }

    function enableLockdown() {
        if (Config.ready) {
            Config.options.firewall.lockdownSavedIncoming = root.ufw?.defaultIncoming ?? "deny"
            Config.options.firewall.lockdownSavedOutgoing = root.ufw?.defaultOutgoing ?? "allow"
            Config.options.firewall.lockdownSavedRouted = root.ufw?.defaultForward ?? "deny"
            Config.options.firewall.lockdownActive = true
        }
        const actions = [
            { op: "set_defaults", incoming: "deny", outgoing: "deny", routed: "deny" }
        ]
        if (!root.ufw?.enabled) actions.push({ op: "set_enabled", enabled: true })
        return runBatch(actions)
    }

    function restoreFromLockdown() {
        const inc = Config.options?.firewall?.lockdownSavedIncoming || "deny"
        const out = Config.options?.firewall?.lockdownSavedOutgoing || "allow"
        const fwd = Config.options?.firewall?.lockdownSavedRouted || "deny"
        if (Config.ready) Config.options.firewall.lockdownActive = false
        return runBatch([{ op: "set_defaults", incoming: inc, outgoing: out, routed: fwd }])
    }

    function killProcess(pid, force) {
        const numPid = parseInt(pid, 10)
        if (!isFinite(numPid) || numPid <= 1 || userKillProc.running || root.actionRunning) return false
        userKillProc.targetPid = numPid
        userKillProc.forceKill = Boolean(force)
        userKillProc.errCollected = ""
        userKillProc.exec({
            "command": ["kill", force ? "-KILL" : "-TERM", String(numPid)]
        })
        return true
    }

    Process {
        id: snapshotProc
        property string collected: ""
        property string errCollected: ""
        command: ["python3", root.scriptPath, "snapshot"]
        stdout: StdioCollector { onStreamFinished: snapshotProc.collected = text }
        stderr: StdioCollector { onStreamFinished: snapshotProc.errCollected = text }
        onExited: exitCode => {
            root.busy = false
            if (exitCode !== 0) {
                root.lastError = snapshotProc.errCollected.trim() || Translation.tr("Failed to inspect firewall state")
                return
            }
            try {
                root._applySnapshotData(JSON.parse(snapshotProc.collected))
            } catch (e) {
                root.lastError = Translation.tr("Invalid response from firewall helper")
            }
        }
    }

    Process {
        id: portsProc
        property string collected: ""
        command: ["python3", root.scriptPath, "ports"]
        stdout: StdioCollector { onStreamFinished: portsProc.collected = text }
        onExited: exitCode => {
            root.portsBusy = false
            if (exitCode !== 0) return
            try {
                const parsed = JSON.parse(portsProc.collected)
                if (parsed && parsed.ports) root.ports = parsed.ports
            } catch (e) {}
        }
    }

    Process {
        id: logsProc
        property string collected: ""
        command: ["python3", root.scriptPath, "logs"]
        stdout: StdioCollector { onStreamFinished: logsProc.collected = text }
        onExited: exitCode => {
            root.logsBusy = false
            if (exitCode !== 0) return
            try {
                const parsed = JSON.parse(logsProc.collected)
                if (parsed && parsed.logs) root.logs = parsed.logs
            } catch (e) {}
        }
    }

    Process {
        id: applyProc
        property string collected: ""
        property string errCollected: ""
        stdout: StdioCollector { onStreamFinished: applyProc.collected = text }
        stderr: StdioCollector { onStreamFinished: applyProc.errCollected = text }
        onExited: exitCode => {
            root.actionRunning = false
            if (exitCode === 126 || exitCode === 127) {
                const msg = Translation.tr("Authentication cancelled or denied")
                root.lastError = msg
                root.actionCompleted(false, msg)
                return
            }
            if (exitCode !== 0) {
                let errMsg = applyProc.errCollected.trim()
                try {
                    const parsedErr = JSON.parse(errMsg)
                    if (parsedErr?.error) errMsg = parsedErr.error
                } catch (e) {}
                if (!errMsg) errMsg = Translation.tr("Firewall command failed (exit code %1)").arg(exitCode)
                root.lastError = errMsg
                root.actionCompleted(false, errMsg)
                root.refresh()
                return
            }
            try {
                const res = JSON.parse(applyProc.collected)
                if (res?.snapshot) root._applySnapshotData(res.snapshot)
                else root.refresh()
                const msg = Array.isArray(res?.messages) && res.messages.length > 0
                    ? res.messages.join(" • ")
                    : Translation.tr("Changes applied")
                root.lastActionOutput = msg
                root.actionCompleted(true, msg)
            } catch (e) {
                root.lastActionOutput = Translation.tr("Changes applied")
                root.refresh()
                root.actionCompleted(true, root.lastActionOutput)
            }
        }
    }

    Process {
        id: userKillProc
        property int targetPid: 0
        property bool forceKill: false
        property string errCollected: ""
        stderr: StdioCollector { onStreamFinished: userKillProc.errCollected = text }
        onExited: exitCode => {
            if (exitCode === 0) {
                root.lastActionOutput = Translation.tr("Terminated process PID %1").arg(userKillProc.targetPid)
                root.actionCompleted(true, root.lastActionOutput)
                root.refreshPorts()
                return
            }
            if (userKillProc.errCollected.toLowerCase().includes("operation not permitted")
                || userKillProc.errCollected.toLowerCase().includes("permission")) {
                root.runBatch([{ op: "kill_pid", pid: userKillProc.targetPid, force: userKillProc.forceKill }])
                return
            }
            const msg = userKillProc.errCollected.trim() || Translation.tr("Failed to terminate process PID %1").arg(userKillProc.targetPid)
            root.lastError = msg
            root.actionCompleted(false, msg)
            root.refreshPorts()
        }
    }
}
