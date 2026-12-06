import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

/**
 * Standalone emoji picker overlay triggered via IPC (Super+Period).
 */
Scope {
    id: root

    PanelWindow {
        id: panelWindow
        visible: GlobalStates.emojiPickerOpen

        WlrLayershell.namespace: "quickshell:emoji"
        WlrLayershell.layer: WlrLayer.Overlay
        // niri has no focus-grab protocol, so OnDemand never routes keys to the layer surface.
        WlrLayershell.keyboardFocus: GlobalStates.emojiPickerOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: "transparent"

        BackgroundEffect.blurRegion: (Appearance.blurActive && GlobalStates.emojiPickerOpen && contentLoader.item)
            ? emojiBlurRegion : null
        Region {
            id: emojiBlurRegion
            x: Math.round(contentLoader.x + Appearance.sizes.elevationMargin)
            y: Math.round(contentLoader.y + Appearance.sizes.elevationMargin)
            width: Math.max(0, contentLoader.width - Appearance.sizes.elevationMargin * 2)
            height: Math.max(0, contentLoader.height - Appearance.sizes.elevationMargin * 2)
            radius: Appearance.rounding.screenRounding + 5
        }

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        MouseArea {
            anchors.fill: parent
            enabled: GlobalStates.emojiPickerOpen
            onClicked: GlobalStates.emojiPickerOpen = false
        }

        Connections {
            target: GlobalStates
            function onEmojiPickerOpenChanged() {
                if (!GlobalStates.emojiPickerOpen) {
                    GlobalFocusGrab.dismiss();
                    return;
                }
                GlobalFocusGrab.addDismissable(panelWindow);
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                GlobalStates.emojiPickerOpen = false;
            }
        }

        Loader {
            id: contentLoader
            width: Appearance.sizes.emojiPickerWidth
            height: Appearance.sizes.emojiPickerHeight
            anchors.centerIn: parent
            active: GlobalStates.emojiPickerOpen
            sourceComponent: EmojiPickerContent {
                anchors.fill: parent
                Component.onCompleted: reset()
            }
        }
    }

    IpcHandler {
        target: "emoji"

        function toggle(): void {
            GlobalStates.emojiPickerOpen = !GlobalStates.emojiPickerOpen;
        }

        function open(): void {
            GlobalStates.emojiPickerOpen = true;
        }

        function close(): void {
            GlobalStates.emojiPickerOpen = false;
        }
    }
}
