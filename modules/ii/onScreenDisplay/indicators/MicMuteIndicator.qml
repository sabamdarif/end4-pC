import qs.services
import QtQuick
import qs.modules.ii.onScreenDisplay

OsdStatusIndicator {
    id: root
    active: !Audio.micMuted
    icon: active ? "mic" : "mic_off"
    title: Translation.tr("Microphone")
    activeText: Translation.tr("ON")
    inactiveText: Translation.tr("MUTED")
}
