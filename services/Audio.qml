pragma Singleton
pragma ComponentBehavior: Bound
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

/**
 * A nice wrapper for default Pipewire audio sink and source.
 */
Singleton {
    id: root

    // Misc props
    property bool ready: Pipewire.defaultAudioSink?.ready ?? false
    property PwNode sink: Pipewire.defaultAudioSink
    property PwNode source: Pipewire.defaultAudioSource
    readonly property real hardMaxValue: 2.00 // People keep joking about setting volume to 5172% so...
    readonly property real maxVolume: Config.options.audio.overamplify ? 1.5 : 1.0
    property string audioTheme: Config.options.sounds.theme
    property real value: sink?.audio.volume ?? 0
    
    function friendlyDeviceName(node) {
        return (node.nickname || node.description || Translation.tr("Unknown"));
    }
    function appNodeDisplayName(node) {
        return (node.properties["application.name"] || node.description || node.name)
    }

    // Lists
    function correctType(node, isSink) {
        return (node.isSink === isSink) && node.audio
    }
    function appNodes(isSink) {
        return Pipewire.nodes.values.filter((node) => { // Should be list<PwNode> but it breaks ScriptModel
            return root.correctType(node, isSink) && node.isStream
        })
    }
    function devices(isSink) {
        return Pipewire.nodes.values.filter(node => {
            return root.correctType(node, isSink) && !node.isStream
        })
    }
    readonly property list<var> outputAppNodes: root.appNodes(true)
    readonly property list<var> inputAppNodes: root.appNodes(false)
    readonly property list<var> outputDevices: root.devices(true)
    readonly property list<var> inputDevices: root.devices(false)
    // Device sources only; a sink's monitor source is not a microphone.
    readonly property list<var> microphoneDevices: root.inputDevices.filter(node => !(node.name ?? "").endsWith(".monitor"))
    readonly property bool micUnmuted: root.microphoneDevices.some(node => node.ready && node.audio && !node.audio.muted)
    readonly property bool micMuted: root.microphoneDevices.length > 0 && !root.micUnmuted
    property bool micMutePersistenceReady: Persistent.ready
    property var persistedAudioState: Persistent.states?.audio ?? null
    property var _syncedMicNodes: new Set()
    property var _pendingMicMutes: new Map()

    onMicMutePersistenceReadyChanged: {
        if (root.micMutePersistenceReady)
            root.syncPersistedMicMute();
    }

    onMicrophoneDevicesChanged: {
        const current = new Set(root.microphoneDevices);
        for (const node of Array.from(root._syncedMicNodes)) {
            if (!current.has(node))
                root._syncedMicNodes.delete(node);
        }
        for (const node of Array.from(root._pendingMicMutes.keys())) {
            if (!current.has(node))
                root._pendingMicMutes.delete(node);
        }
        root.syncPersistedMicMute();
    }

    Component.onCompleted: root.syncPersistedMicMute()

    // Signals
    signal sinkProtectionTriggered(string reason);

    // Controls
    function toggleMute() {
        if (root.sink?.ready && root.sink?.audio)
            root.sink.audio.muted = !root.sink.audio.muted
    }

    function setMicMuted(muted) {
        const target = Boolean(muted);
        if (root.micMutePersistenceReady && root.persistedAudioState)
            root.persistedAudioState.micMuted = target;
        const mics = root.microphoneDevices.filter(node => node.ready && node.audio);
        for (const node of mics) {
            root._syncedMicNodes.add(node);
            if (node.audio.muted !== target) {
                root._pendingMicMutes.set(node, target);
                node.audio.muted = target;
            } else {
                root._pendingMicMutes.delete(node);
            }
        }
    }

    function toggleMicMute() {
        const mics = root.microphoneDevices.filter(node => node.ready && node.audio);
        if (mics.length === 0) return;
        // Mute every microphone when any is live, otherwise unmute them all.
        const mute = mics.some(node => !node.audio.muted);
        root.setMicMuted(mute);
    }

    function syncPersistedMicMute() {
        if (!root.micMutePersistenceReady || !root.persistedAudioState)
            return;
        const persistMuted = Boolean(root.persistedAudioState.micMuted);
        for (const node of root.microphoneDevices) {
            if (!node?.ready || !node?.audio || root._syncedMicNodes.has(node))
                continue;
            root._syncedMicNodes.add(node);
            if (persistMuted && !node.audio.muted) {
                root._pendingMicMutes.set(node, true);
                node.audio.muted = true;
            }
        }
    }

    function handleMicNodeMutedChanged(node) {
        if (!root.micMutePersistenceReady || !root.persistedAudioState || !node?.ready || !node?.audio)
            return;
        if (!root._syncedMicNodes.has(node))
            return;
        if (root._pendingMicMutes.has(node)) {
            if (node.audio.muted === root._pendingMicMutes.get(node))
                root._pendingMicMutes.delete(node);
            return;
        }
        root.persistedAudioState.micMuted = root.micMuted;
    }

    function incrementVolume() {
        const currentVolume = Audio.value;
        const step = currentVolume < 0.1 ? 0.01 : 0.02 || 0.2;
        Audio.sink.audio.volume = Math.min(root.maxVolume, Audio.sink.audio.volume + step);
    }
    
    function decrementVolume() {
        const currentVolume = Audio.value;
        const step = currentVolume < 0.1 ? 0.01 : 0.02 || 0.2;
        Audio.sink.audio.volume -= step;
    }

    function setDefaultSink(node) {
        Pipewire.preferredDefaultAudioSink = node;
    }

    function setDefaultSource(node) {
        Pipewire.preferredDefaultAudioSource = node;
    }

    // Internals
    PwObjectTracker {
        objects: Array.from(new Set([root.sink, root.source, ...root.microphoneDevices].filter(Boolean)))
    }

    Instantiator {
        model: root.microphoneDevices
        delegate: Connections {
            required property var modelData
            target: modelData ?? null
            function onReadyChanged() {
                if (modelData?.ready)
                    root.syncPersistedMicMute();
            }
        }
    }

    Instantiator {
        model: root.microphoneDevices
        delegate: Connections {
            required property var modelData
            target: modelData?.audio ?? null
            function onMutedChanged() {
                root.handleMicNodeMutedChanged(modelData);
            }
        }
    }

    Connections { // Protection against sudden volume changes
        target: sink?.audio ?? null
        property bool lastReady: false
        property real lastVolume: 0
        function onVolumeChanged() {
            if (!Config.options.audio.protection.enable) return;
            const newVolume = sink.audio.volume;
            // when resuming from suspend, we should not write volume to avoid pipewire volume reset issues
            if (isNaN(newVolume) || newVolume === undefined || newVolume === null) {
                lastReady = false;
                lastVolume = 0;
                return;
            }
            if (!lastReady) {
                lastVolume = newVolume;
                lastReady = true;
                return;
            }
            const maxAllowedIncrease = Config.options.audio.protection.maxAllowedIncrease / 100; 
            const maxAllowed = Config.options.audio.protection.maxAllowed / 100;

            if (newVolume - lastVolume > maxAllowedIncrease) {
                sink.audio.volume = lastVolume;
                root.sinkProtectionTriggered(Translation.tr("Illegal increment"));
            } else if (newVolume > maxAllowed || newVolume > root.hardMaxValue) {
                root.sinkProtectionTriggered(Translation.tr("Exceeded max allowed"));
                sink.audio.volume = Math.min(lastVolume, maxAllowed);
            }
            lastVolume = sink.audio.volume;
        }
    }

    Timer { // Debounce so scrolling doesn't spam the sound
        id: volumeChangedSoundTimer
        interval: 90
        onTriggered: root.playSystemSound("audio-volume-change")
    }

    Connections { // Volume changed feedback sound
        target: sink?.audio ?? null
        property bool lastReady: false
        function onVolumeChanged() {
            const newVolume = sink.audio.volume;
            if (isNaN(newVolume) || newVolume === undefined || newVolume === null) {
                lastReady = false;
                return;
            }
            if (!lastReady) { // Skip startup/initial value
                lastReady = true;
                return;
            }
            if (!Config.options.sounds.volumeChanged) return;
            volumeChangedSoundTimer.restart();
        }
    }

    function overrideFor(soundName) {
        const overrides = {
            "dialog-warning": Config.options.sounds.batteryOverride,
            "suspend-error": Config.options.sounds.batteryOverride,
            "alarm-clock-elapsed": Config.options.sounds.pomodoroOverride,
            "message-new-instant": Config.options.sounds.notificationOverride,
            "audio-volume-change": Config.options.sounds.volumeChangedOverride
        };
        return overrides[soundName] || "";
    }

    function playSystemSound(soundName) {
        // Prefer a user override, then resolve the configured system theme.
        const script = `
snd="$1"; theme="$2"; override="$3"
if [ -n "$override" ] && [ -f "$override" ]; then
    if command -v pw-play >/dev/null 2>&1; then exec pw-play "$override"; fi
    if command -v paplay >/dev/null 2>&1; then exec paplay "$override"; fi
    if command -v ffplay >/dev/null 2>&1; then exec ffplay -nodisp -autoexit -loglevel quiet "$override"; fi
fi
if command -v canberra-gtk-play >/dev/null 2>&1; then
    if [ -n "$theme" ]; then
        exec canberra-gtk-play -i "$snd" --property=canberra.xdg-theme.name="$theme"
    fi
    exec canberra-gtk-play -i "$snd"
fi
[ -d "/usr/share/sounds/$theme/stereo" ] || theme="$(gsettings get org.gnome.desktop.sound theme-name 2>/dev/null | tr -d \\')"
[ -d "/usr/share/sounds/$theme/stereo" ] || theme="freedesktop"
for f in "/usr/share/sounds/$theme/stereo/$snd.oga" "/usr/share/sounds/$theme/stereo/$snd.ogg" "/usr/share/sounds/freedesktop/stereo/$snd.oga"; do
    if [ -f "$f" ]; then
        if command -v ffplay >/dev/null 2>&1; then exec ffplay -nodisp -autoexit -loglevel quiet "$f"; fi
        if command -v pw-play >/dev/null 2>&1; then exec pw-play "$f"; fi
        if command -v paplay >/dev/null 2>&1; then exec paplay "$f"; fi
    fi
done
`;
        Quickshell.execDetached(["bash", "-c", script, "playSystemSound", soundName, root.audioTheme, root.overrideFor(soundName)]);
    }
}
