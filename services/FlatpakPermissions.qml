pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    property var state: ({ apps: [], groups: [], selected: "global", revision: "missing", canUndo: false, changed: false, raw: "" })
    property var schema: []
    property string lastError: ""
    property bool ready: false
    property bool busy: false
    property int nextRequest: 0
    property int pendingRequest: 0
    readonly property var selectedApp: state.apps.find(app => app.id === state.selected) ?? ({})

    signal completed(string field, bool success)
    property string pendingField: ""

    function start() {
        if (!worker.running) {
            lastError = ""
            busy = true
            worker.running = true
        }
    }

    function send(command, extra) {
        if (!ready || busy) return
        pendingRequest = ++nextRequest
        pendingField = extra?.field ?? ""
        busy = true
        lastError = ""
        worker.write(JSON.stringify(Object.assign({ command: command, request: pendingRequest,
            app: state.selected, revision: state.revision }, extra ?? {})) + "\n")
    }

    function edit(field, value, key, policy, action) {
        send("edit", { field: field, value: value, key: key, policy: policy, action: action ?? "set" })
    }

    function receive(line) {
        try {
            const response = JSON.parse(line)
            if (response.state) {
                state = response.state
                if (!schema.length) schema = response.state.groups
                ready = true
            }
            if (response.error) lastError = response.error
            if (!pendingRequest || response.request === pendingRequest) {
                busy = false
                if (pendingRequest) completed(pendingField, !response.error)
                pendingRequest = 0
            }
        } catch (error) {
            lastError = Translation.tr("Invalid response from the Flatpak permission helper")
            busy = false
        }
    }

    Process {
        id: worker
        command: ["python3", FileUtils.trimFileProtocol(Qt.resolvedUrl("../scripts/flatpak/permissions.py"))]
        stdinEnabled: true
        stdout: SplitParser { onRead: data => root.receive(data) }
        stderr: StdioCollector { onStreamFinished: { if (text.trim()) root.lastError = text.trim() } }
        onExited: (exitCode, exitStatus) => {
            root.busy = false
            root.ready = false
            root.pendingRequest = 0
            if (exitCode !== 0 && !root.lastError)
                root.lastError = Translation.tr("The Flatpak permission helper stopped unexpectedly")
        }
    }

    // A stalled helper must never leave the page disabled forever.
    Timer {
        interval: 20000
        running: root.busy
        onTriggered: {
            root.busy = false
            root.pendingRequest = 0
            root.lastError = Translation.tr("The Flatpak permission helper did not respond")
        }
    }
}
