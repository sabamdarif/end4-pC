import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services as Services
import qs.modules.common

Scope {
    PanelWindow {
        id: mirrorWindow
        screen: Services.ScreenProject.targetScreen
        visible: Services.ScreenProject.mirroring
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:screenProject"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {}
        color: Appearance.colors.colLayer0

        ScreencopyView {
            id: capture
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height * (sourceSize.width / Math.max(1, sourceSize.height)))
            height: width * sourceSize.height / Math.max(1, sourceSize.width)
            captureSource: mirrorWindow.visible && !GlobalStates.screenLocked ? Services.ScreenProject.sourceScreen : null
            live: true
            paintCursor: true
            onStopped: {
                if (captureSource) Services.ScreenProject.mirrorFailed();
            }
        }

        Timer {
            interval: 5000
            running: mirrorWindow.visible && !GlobalStates.screenLocked && !capture.hasContent
            onTriggered: Services.ScreenProject.mirrorFailed()
        }
    }
}
