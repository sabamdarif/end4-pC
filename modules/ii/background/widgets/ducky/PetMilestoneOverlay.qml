import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets

PanelWindow {
    id: root
    required property string milestoneText
    signal dismissed()

    visible: true
    color: "#e6000000"
    WlrLayershell.layer: WlrLayer.Overlay
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.dismissed()
    }

    Item {
        anchors.centerIn: parent

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 20

            StyledText {
                text: root.milestoneText
                font.pixelSize: 68
                font.weight: Font.Black
                color: Appearance.colors.colPrimary
                horizontalAlignment: Text.AlignHCenter
            }

            StyledText {
                text: "~ :)"
                font.pixelSize: 44
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}
