pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    required property var permission
    readonly property bool busPolicy: permission.id === "session" || permission.id === "system"
    property string editingKey: ""
    property bool editing: false
    property bool submitted: false
    property string draftApp: FlatpakPermissions.state.selected
    Layout.fillWidth: true
    spacing: 8

    StyledText {
        Layout.fillWidth: true
        text: Translation.tr(root.permission.label)
        font.pixelSize: Appearance.font.pixelSize.normal
        font.variableAxes: Appearance.font.variableAxes.title
    }

    Repeater {
        model: root.permission.entries
        delegate: Rectangle {
            id: row
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: entryLayout.implicitHeight + 16
            color: Appearance.colors.colLayer1
            radius: Appearance.rounding.small

            RowLayout {
                id: entryLayout
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                spacing: 8
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        Layout.fillWidth: true
                        text: root.permission.id === "environment"
                            ? row.modelData.key + (row.modelData.value === null ? " (" + Translation.tr("Unset") + ")" : "=" + row.modelData.value)
                            : root.busPolicy ? row.modelData.key + " (" + Translation.tr(row.modelData.value) + ")" : row.modelData.value
                        wrapMode: Text.WrapAnywhere
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr(row.modelData.source)
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
                RippleButton {
                    objectName: "flatpakEdit_" + root.permission.id + "_" + row.modelData.key
                    implicitWidth: 40
                    implicitHeight: 40
                    enabled: row.modelData.editable && !FlatpakPermissions.busy
                    onClicked: {
                        root.editing = true
                        root.editingKey = row.modelData.key
                        input.text = root.permission.id === "environment" ? row.modelData.key + "=" + (row.modelData.value ?? "")
                            : root.busPolicy ? row.modelData.key : row.modelData.value
                        policy.currentIndex = Math.max(0, ["talk", "own", "none"].indexOf(row.modelData.value))
                        input.forceActiveFocus()
                    }
                    contentItem: MaterialSymbol { text: "edit"; iconSize: Appearance.font.pixelSize.larger }
                    StyledToolTip { text: Translation.tr("Edit"); visible: parent.hovered }
                }
                RippleButton {
                    objectName: "flatpakRemove_" + root.permission.id + "_" + row.modelData.key
                    implicitWidth: 40
                    implicitHeight: 40
                    enabled: row.modelData.editable && !FlatpakPermissions.busy
                    onClicked: FlatpakPermissions.edit(root.permission.id, "", row.modelData.key, "none", "remove")
                    contentItem: MaterialSymbol { text: "remove"; iconSize: Appearance.font.pixelSize.larger }
                    StyledToolTip { text: Translation.tr("Remove permission"); visible: parent.hovered }
                }
                RippleButton {
                    objectName: "flatpakInherit_" + root.permission.id + "_" + row.modelData.key
                    implicitWidth: 40
                    implicitHeight: 40
                    enabled: row.modelData.overridden && !FlatpakPermissions.busy
                    onClicked: FlatpakPermissions.edit(root.permission.id, "", row.modelData.key, "talk", "revert")
                    contentItem: MaterialSymbol { text: "undo"; iconSize: Appearance.font.pixelSize.larger }
                    StyledToolTip { text: Translation.tr("Use inherited permission"); visible: parent.hovered }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        MaterialTextField {
            id: input
            objectName: "flatpakInput_" + root.permission.id
            Layout.fillWidth: true
            enabled: root.permission.supported && !FlatpakPermissions.busy
            placeholderText: root.permission.example
            onAccepted: apply.click()
        }
        StyledComboBox {
            id: policy
            objectName: "flatpakPolicy_" + root.permission.id
            visible: root.busPolicy
            enabled: !FlatpakPermissions.busy
            model: [Translation.tr("Talk"), Translation.tr("Own"), Translation.tr("Block")]
            Layout.fillWidth: false
            Layout.preferredWidth: 120
        }
        DialogButton {
            id: apply
            objectName: "flatpakAdd_" + root.permission.id
            buttonText: root.editing ? Translation.tr("Apply") : Translation.tr("Add")
            enabled: root.permission.supported && !FlatpakPermissions.busy && input.text.length > 0
            onClicked: {
                root.submitted = true
                FlatpakPermissions.edit(root.permission.id, input.text, root.editing ? root.editingKey : undefined,
                    root.busPolicy ? ["talk", "own", "none"][policy.currentIndex] : undefined)
            }
        }
    }
    DialogButton {
        visible: root.editing
        buttonText: Translation.tr("Cancel edit")
        onClicked: { root.editing = false; root.editingKey = ""; input.clear() }
    }
    StyledText {
        Layout.fillWidth: true
        visible: !root.permission.supported
        text: Translation.tr("Requires Flatpak %1 or newer").arg(root.permission.minimum)
        color: Appearance.colors.colSubtext
        font.pixelSize: Appearance.font.pixelSize.smaller
        wrapMode: Text.Wrap
    }
    Connections {
        target: FlatpakPermissions
        function onStateChanged() {
            if (root.draftApp === FlatpakPermissions.state.selected) return
            root.draftApp = FlatpakPermissions.state.selected
            input.clear()
            root.editing = false
            root.editingKey = ""
            root.submitted = false
        }
        function onCompleted(field, success) {
            if (!root.submitted || field !== root.permission.id) return
            root.submitted = false
            if (success) { input.clear(); root.editing = false; root.editingKey = "" }
        }
    }
}
