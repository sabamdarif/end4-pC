import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "services"

ShellRoot {
    id: test
    property int cursor: 0
    property var actions: []
    property var verification: null
    property bool started: false
    property bool waitingExternal: false

    function check(condition, message) {
        if (!condition) {
            console.error("ASSERTION_FAILED", message)
            Qt.quit()
        }
    }
    function find(item, name) {
        if (item.objectName === name) return item
        for (const child of item.children || []) {
            const result = find(child, name)
            if (result) return result
        }
        return null
    }
    function control(name) {
        const result = find(page.item, name)
        check(result !== null, "Missing control " + name)
        return result
    }
    function row(id) {
        for (const group of FlatpakPermissions.state.groups)
            for (const item of group.rows)
                if (item.id === id) return item
        return null
    }
    function prepare() {
        check(page.item.appOptions.length === 2, "Offline fixture discovery")
        function descendant(item, test) {
            if (test(item)) return item
            for (const child of item.children || []) {
                const result = descendant(child, test)
                if (result) return result
            }
            return null
        }
        function searchFieldOf(combo) {
            return descendant(combo.popup.contentItem, child => typeof child.text === "string"
                && typeof child.placeholderText === "string" && child.readOnly === false)
        }
        for (let i = 0; i < 3; i++) {
            actions.push({ run: () => {
                const combo = control("flatpakAppSelector").comboBox
                combo.popup.open()
                const index = combo.model.findIndex(item => item.value === "org.test.PermissionFixture")
                combo.currentIndex = index
                combo.activated(index)
                combo.popup.close()
            }, verify: () => check(FlatpakPermissions.state.selected === "org.test.PermissionFixture", "Popup select app " + i) })
            actions.push({ run: () => {
                const combo = control("flatpakAppSelector").comboBox
                combo.popup.open()
                const index = combo.model.findIndex(item => item.value === "global")
                combo.currentIndex = index
                combo.activated(index)
                combo.popup.close()
            }, verify: () => check(FlatpakPermissions.state.selected === "global", "Popup select global " + i) })
        }
        for (let i = 0; i < 2; i++) {
            actions.push({ run: () => {
                const combo = control("flatpakAppSelector").comboBox
                combo.popup.open()
                const field = searchFieldOf(combo)
                check(field !== null, "Popup search field")
                field.text = "Permission"
                combo.acceptSelection()
            }, verify: () => check(FlatpakPermissions.state.selected === "org.test.PermissionFixture", "Search select app " + i) })
            actions.push({ run: () => {
                const combo = control("flatpakAppSelector").comboBox
                combo.popup.open()
                searchFieldOf(combo).text = ""
                combo.acceptSelection()
            }, verify: () => check(FlatpakPermissions.state.selected === "global", "Search select global " + i) })
        }
        check(!control("flatpakAppInfoCard").visible, "App info hidden on global")
        check(control("flatpakPolicy_session").width <= 130, "Compact bus policy dropdown")
        actions.push({ run: () => control("flatpakAppSelector").selected("org.test.PermissionFixture"),
                       verify: () => {
                           check(FlatpakPermissions.state.selected === "org.test.PermissionFixture", "App selector")
                           check(control("flatpakAppInfoCard").visible, "App info visible on app")
                           check(control("flatpakAppIcon").source !== "", "App icon resolved")
                       } })
        for (const group of FlatpakPermissions.state.groups) {
            for (const permission of group.rows) {
                const id = permission.id
                if (permission.type === "toggle" && permission.supported) {
                    for (const value of [true, false]) {
                        actions.push({ run: () => control("flatpakToggle_" + id).click(),
                            verify: () => check(row(id).value === value && control("flatpakToggle_" + id).checked === value, "Switch " + id + " " + value) })
                    }
                }
            }
        }
        const values = { files: "~/fixture:ro", persistent: ".fixture", environment: "FIXTURE=value;with=equals",
                         session: "org.test.Fixture", system: "org.test.Fixture", usb: "vnd:0123+dev:4567", "usb-hidden": "cls:03:*" }
        for (const id of Object.keys(values)) {
            const value = values[id]
            const key = id === "environment" ? "FIXTURE" : id === "files" ? "~/fixture" : value
            actions.push({ run: () => { control("flatpakInput_" + id).text = value; control("flatpakAdd_" + id).click() },
                verify: () => {
                    check(row(id).entries.some(entry => entry.key === key), "Add " + id)
                    check(control("flatpakInput_" + id).text === "", "Successful add clears " + id)
                } })
            actions.push({ run: () => {
                control("flatpakEdit_" + id + "_" + key).click()
                check(control("flatpakInput_" + id).text.length > 0, "Edit loads " + id)
                if (id === "environment") control("flatpakInput_" + id).text = "FIXTURE=updated"
                if (id === "files") control("flatpakInput_" + id).text = "~/fixture:create"
                if (id === "session" || id === "system") control("flatpakPolicy_" + id).currentIndex = 1
                control("flatpakAdd_" + id).click()
            }, verify: () => {
                const entry = row(id).entries.find(entry => entry.key === key)
                check(entry !== undefined, "Edit retains " + id)
                if (id === "environment") check(entry.value === "updated", "Environment edit")
                if (id === "files") check(entry.value === "~/fixture:create", "Filesystem edit")
                if (id === "session" || id === "system") check(entry.value === "own", "Bus own " + id)
            } })
            actions.push({ run: () => control("flatpakRemove_" + id + "_" + key).click(),
                verify: () => {
                    const entry = row(id).entries.find(entry => entry.key === key)
                    if (["persistent", "usb", "usb-hidden"].includes(id)) check(!entry, "Remove " + id)
                    else {
                        check(entry !== undefined, "Explicit denial " + id)
                        if (id === "files") check(entry.value.startsWith("!"), "Filesystem denial")
                        if (id === "environment") check(entry.value === null, "Environment unset")
                        if (id === "session" || id === "system") check(entry.value === "none", "Bus block " + id)
                    }
                } })
            if (!["persistent", "usb", "usb-hidden"].includes(id)) {
                actions.push({ run: () => control("flatpakInherit_" + id + "_" + key).click(),
                    verify: () => check(!row(id).entries.some(entry => entry.key === key), "Revert " + id) })
            }
        }
        for (const name of ["background", "notification", "microphone", "speakers", "camera", "location"]) {
            for (const value of ["allow", "deny", "unset"]) {
                const id = "portal/" + name
                actions.push({ run: () => control("flatpakPortal_" + id).selected(value),
                    verify: () => check(row(id).value === value, "Portal " + id + " " + value) })
            }
        }
        actions.push({ run: () => { control("flatpakInput_files").text = "~/fixture:invalid"; control("flatpakAdd_files").click() },
            verify: () => {
                check(FlatpakPermissions.lastError !== "", "Validation error surfaced")
                check(control("flatpakInput_files").text === "~/fixture:invalid", "Invalid text preserved")
                control("flatpakInput_files").clear()
            } })
        actions.push({ run: () => { control("flatpakInput_environment").text = "BAD NAME=1"; control("flatpakAdd_environment").click() },
            verify: () => {
                check(FlatpakPermissions.lastError !== "", "Environment validation surfaced")
                check(control("flatpakInput_environment").text === "BAD NAME=1", "Invalid environment text preserved")
                control("flatpakInput_environment").clear()
            } })
        actions.push({ run: () => control("flatpakToggle_shared/network").click(), verify: () => check(row("shared/network").value, "Before reset") })
        actions.push({ run: () => {
            control("flatpakResetRequest").click()
            check(page.item.confirmReset, "Reset confirmation")
            control("flatpakConfirmReset").click()
        }, verify: () => check(!row("shared/network").value && FlatpakPermissions.state.canUndo, "Reset") })
        actions.push({ run: () => control("flatpakUndoReset").click(), verify: () => check(row("shared/network").value, "Undo reset") })
        actions.push({ run: () => control("flatpakToggle_shared/network").click(), verify: () => check(!row("shared/network").value, "Before external change") })
        actions.push({ run: () => {
            control("flatpakInput_environment").text = "UNSAVED=draft"
            external.running = true
            test.waitingExternal = true
        }, verify: () => {
            check(row("shared/network").value, "External override watcher")
            check(control("flatpakInput_environment").text === "UNSAVED=draft", "External refresh preserves draft")
        } })
    }

    Window {
        id: window
        width: 980
        height: 700
        visible: true
        Loader {
            id: page
            anchors.fill: parent
            source: Qt.resolvedUrl("modules/ii/settings/pages/apps/FlatpakPermissionsConfig.qml")
        }
    }
    Process {
        id: external
        command: ["flatpak", "override", "--user", "--share=network", "org.test.PermissionFixture"]
    }
    Timer {
        interval: 15
        running: true
        repeat: true
        onTriggered: {
            if (!page.item || !FlatpakPermissions.ready || FlatpakPermissions.busy) return
            if (!test.started) { test.prepare(); test.started = true; return }
            if (test.waitingExternal && (!test.row("shared/network").value || external.running)) return
            test.waitingExternal = false
            if (test.verification) { test.verification(); test.verification = null }
            if (test.cursor === test.actions.length) {
                window.width = 600
                test.check(page.item.width === 600, "Narrow responsive page")
                console.log("FLATPAK_PAGE_TEST_DONE", test.cursor)
                Qt.quit()
                return
            }
            const action = test.actions[test.cursor++]
            test.verification = action.verify
            action.run()
        }
    }
    Timer {
        interval: 60000
        running: true
        onTriggered: {
            console.error("ASSERTION_FAILED", "Page test timed out", test.cursor, FlatpakPermissions.lastError)
            Qt.quit()
        }
    }
}
