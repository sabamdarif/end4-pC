pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "ScreenProjection.js" as Projection

Singleton {
    id: root

    property var outputs: []
    property string sourceName: ""
    property string targetName: ""
    property string mode: ""
    property string error: ""
    property bool busy: false
    property bool refreshing: false
    property int secondsRemaining: 0
    readonly property bool confirming: secondsRemaining > 0
    readonly property var targets: outputs.filter(o => o.name !== sourceName)
    readonly property var sourceScreen: Quickshell.screens.find(s => s.name === sourceName) ?? null
    readonly property var targetScreen: Quickshell.screens.find(s => s.name === targetName) ?? null
    readonly property bool mirroring: mode === "duplicate" && !!sourceScreen && !!targetScreen
    property var savedOutputs: []
    property string savedMode: ""
    property var commands: []
    property var request: null
    property bool restoring: false
    property bool refreshPending: false

    function load() { refresh(); }

    function refresh() {
        if (!NiriData.isNiri) return;
        if (refreshing || commandProcess.running) {
            refreshPending = true;
            return;
        }
        refreshing = true;
        outputProcess.running = true;
        outputTimeout.restart();
    }

    function apply(nextMode) {
        if (busy || confirming || refreshing) return;
        if (!NiriData.isNiri) {
            error = Translation.tr("Screen projection requires niri.");
            return;
        }
        error = "";
        busy = true;
        request = { mode: nextMode, source: sourceName, target: targetName };
        refresh();
    }

    function keep() {
        secondsRemaining = 0;
        savedOutputs = [];
        savedMode = "";
    }

    function revert() {
        if (busy || !savedOutputs.length) return;
        secondsRemaining = 0;
        mode = "";
        restoring = true;
        busy = true;
        refresh();
    }

    function mirrorFailed() {
        if (mode !== "duplicate") return;
        error = Translation.tr("Screen capture stopped or is unavailable.");
        mode = "";
        savedMode = "";
        if (savedOutputs.length && !busy) revert();
    }

    function startCommands(desired) {
        try {
            commands = Projection.outputCommands(outputs, desired);
            runNext();
        } catch (e) {
            error = Translation.tr("Cannot change displays: %1").arg(e.message);
            busy = false;
            request = null;
            restoring = false;
        }
    }

    function runNext() {
        if (commands.length) {
            commandProcess.command = commands[0];
            commands = commands.slice(1);
            commandProcess.running = true;
            commandTimeout.restart();
            return;
        }
        if (restoring) {
            mode = savedMode;
            savedMode = "";
            savedOutputs = [];
            restoring = false;
        } else if (request) {
            mode = request.mode;
            sourceName = request.source;
            targetName = request.target;
            secondsRemaining = 15;
        }
        request = null;
        busy = false;
        refresh();
    }

    function commandExited(code) {
        commandTimeout.stop();
        if (code !== 0) {
            error = Translation.tr("Display change failed: %1").arg(commandError.text.trim() || Translation.tr("Command unavailable or timed out"));
            commands = [];
            request = null;
            mode = "";
            busy = false;
            if (!restoring) revert();
            else {
                restoring = false;
                refresh();
            }
        } else runNext();
    }

    Connections {
        target: NiriData
        function onRawEvent(line) {
            if (line.includes("OutputsChanged")) root.refresh();
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.confirming
        onTriggered: {
            if (root.secondsRemaining === 1) root.revert();
            else root.secondsRemaining--;
        }
    }

    Timer {
        id: commandTimeout
        interval: 5000
        onTriggered: {
            if (commandProcess.running) commandProcess.signal(9);
            else root.commandExited(-1);
        }
    }

    Timer {
        id: outputTimeout
        interval: 5000
        onTriggered: {
            if (outputProcess.running) outputProcess.signal(9);
            else {
                root.error = Translation.tr("Cannot read displays. The command is unavailable or timed out.");
                root.refreshing = false;
                root.busy = false;
                root.request = null;
                root.restoring = false;
            }
        }
    }

    Process {
        id: outputProcess
        command: ["niri", "msg", "-j", "outputs"]
        stdout: StdioCollector { id: outputText }
        stderr: StdioCollector { id: outputError }
        onExited: code => {
            outputTimeout.stop();
            root.refreshing = false;
            try {
                if (code !== 0) throw new Error(outputError.text.trim());
                root.outputs = Projection.outputList(JSON.parse(outputText.text));
                const mirrorLost = root.mode === "duplicate" && (!root.outputs.some(o => o.name === root.sourceName && o.enabled)
                    || !root.outputs.some(o => o.name === root.targetName && o.enabled));
                if (mirrorLost) root.mode = "";
                if (!root.outputs.some(o => o.name === root.sourceName))
                    root.sourceName = Projection.defaultSource(root.outputs, NiriData.currentOutput);
                if (!root.targets.some(o => o.name === root.targetName))
                    root.targetName = root.targets[0]?.name ?? "";
                if (root.restoring) {
                    let desired = root.savedOutputs.filter(o => root.outputs.some(c => c.name === o.name));
                    if (!desired.some(o => o.enabled) && root.outputs.length)
                        desired = [{ name: root.sourceName, enabled: true }];
                    root.startCommands(desired);
                } else if (root.request) {
                    const desired = Projection.desiredOutputs(root.outputs, root.request.mode,
                        root.request.source, root.request.target);
                    root.savedOutputs = root.outputs.map(o => ({ name: o.name, enabled: o.enabled }));
                    root.savedMode = root.mode;
                    root.mode = "";
                    root.startCommands(desired);
                } else if (mirrorLost) {
                    root.error = Translation.tr("A projected display was disconnected or disabled.");
                    root.savedMode = "";
                    if (root.savedOutputs.length && !root.busy) root.revert();
                }
            } catch (e) {
                root.error = Translation.tr("Cannot read or configure displays: %1").arg(e.message);
                root.request = null;
                root.busy = false;
                root.restoring = false;
            }
            if (root.refreshPending) {
                root.refreshPending = false;
                Qt.callLater(root.refresh);
            }
        }
    }

    Process {
        id: commandProcess
        stderr: StdioCollector { id: commandError }
        onExited: code => root.commandExited(code)
    }
}
