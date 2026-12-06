pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.services
import qs
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

/**
 * Provides extra features not in Quickshell.Services.Notifications:
 *  - Persistent storage
 *  - Popup notifications, with timeout
 *  - Notification groups by app
 */
Singleton {
	id: root
    component Notif: QtObject {
        id: wrapper
        required property int notificationId // Could just be `id` but it conflicts with the default prop in QtObject
        property Notification notification
        property list<var> actions: notification?.actions.map((action) => ({
            "identifier": action.identifier,
            "text": action.text,
        })) ?? []
        property bool popup: false
        property bool isTransient: notification?.hints.transient ?? false
        property string appIcon: notification?.appIcon ?? ""
        property string appName: notification?.appName ?? ""
        property string body: notification?.body ?? ""
        property string image: notification?.image ?? ""
        property string summary: notification?.summary ?? ""
        property double time
        property string urgency: notification?.urgency.toString() ?? "normal"
        property string sourcePlugin: ""
        property string externalId: ""
        property Timer timer

        onNotificationChanged: {
            if (notification === null && root.list.some(notif => notif === wrapper)) {
                root.discardNotification(notificationId);
            }
        }
    }

    function notifToJSON(notif) {
        return {
            "notificationId": notif.notificationId,
            "actions": notif.actions,
            "appIcon": persistentImage(notif.appIcon),
            "appName": notif.appName,
            "body": notif.body,
            "image": persistentImage(notif.image),
            "summary": notif.summary,
            "time": notif.time,
            "urgency": notif.urgency,
            "sourcePlugin": notif.sourcePlugin ?? "",
            "externalId": notif.externalId ?? "",
        }
    }
    function notifToString(notif) {
        return JSON.stringify(notifToJSON(notif), null, 2);
    }

    function persistentImage(source) {
        // Quickshell image handles only exist in the process that received the notification.
        return (source ?? "").startsWith("image://qsimage/") ? "" : (source ?? "");
    }

    component NotifTimer: Timer {
        required property int notificationId
        interval: 7000
        running: true
        onTriggered: () => {
            const index = root.list.findIndex((notif) => notif.notificationId === notificationId);
            const notifObject = root.list[index];
            print("[Notifications] Notification timer triggered for ID: " + notificationId + ", transient: " + notifObject?.isTransient);
            if (notifObject?.isTransient) root.discardNotification(notificationId);
            else root.timeoutNotification(notificationId);
            destroy()
        }
    }

    property bool silent: false
    onSilentChanged: {
        // When entering silent (DND) mode, close any currently shown popups
        if (silent) {
            const shown = root.list.filter((notif) => notif.popup);
            shown.forEach((notif) => { notif.popup = false; });
        }
    }
    property int unread: 0
    property var filePath: Directories.notificationsPath
    property bool storageReady: false
    property list<Notif> list: []
    property var popupList: list.filter((notif) => notif.popup);
    property bool popupInhibited: (GlobalStates?.sidebarRightOpen ?? false) || silent
    property var latestTimeForApp: ({})
    Component {
        id: notifComponent
        Notif {}
    }
    Component {
        id: notifTimerComponent
        NotifTimer {}
    }

    function stringifyList(list) {
        return JSON.stringify(list.map((notif) => notifToJSON(notif)), null, 2);
    }

    function saveNotifications() {
        if (root.storageReady) notifFileView.setText(stringifyList(root.list));
    }
    
    onListChanged: {
        // Update latest time for each app
        root.list.forEach((notif) => {
            if (!root.latestTimeForApp[notif.appName] || notif.time > root.latestTimeForApp[notif.appName]) {
                root.latestTimeForApp[notif.appName] = Math.max(root.latestTimeForApp[notif.appName] || 0, notif.time);
            }
        });
        // Remove apps that no longer have notifications
        Object.keys(root.latestTimeForApp).forEach((appName) => {
            if (!root.list.some((notif) => notif.appName === appName)) {
                delete root.latestTimeForApp[appName];
            }
        });
    }

    function appNameListForGroups(groups) {
        return Object.keys(groups).sort((a, b) => {
            // Sort by time, descending
            return groups[b].time - groups[a].time;
        });
    }

    function groupsForList(list) {
        const groups = {};
        list.forEach((notif) => {
            if (!groups[notif.appName]) {
                groups[notif.appName] = {
                    appName: notif.appName,
                    appIcon: notif.appIcon,
                    notifications: [],
                    time: 0
                };
            }
            groups[notif.appName].notifications.push(notif);
            // Always set to the latest time in the group
            groups[notif.appName].time = latestTimeForApp[notif.appName] || notif.time;
        });
        return groups;
    }

    property var groupsByAppName: groupsForList(root.list)
    property var popupGroupsByAppName: groupsForList(root.popupList)
    property list<string> appNameList: appNameListForGroups(root.groupsByAppName)
    property list<string> popupAppNameList: appNameListForGroups(root.popupGroupsByAppName)

    // Quickshell's notification IDs starts at 1 on each run, while saved notifications
    // can already contain higher IDs. This is for avoiding id collisions
    property int idOffset
    property int nextNotificationId: 1
    property var serverIdMap: ({})
    signal initDone();
    signal notify(notification: var);
    signal discard(id: int);
    signal discardAll();
    signal timeout(id: var);
    signal pluginActionInvoked(string sourcePlugin, string externalId, string actionId);

    // IPC: toggle silent/DND from CLI or keybind
    IpcHandler {
        target: "notifications"
        function toggleSilent(): void { root.silent = !root.silent; }
        function setSilent(value: bool): void { root.silent = value; }
        function getSilent(): bool { return root.silent; }
    }

	NotificationServer {
        id: notifServer
        // actionIconsSupported: true
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        bodySupported: true
        imageSupported: true
        keepOnReload: false
        persistenceSupported: true

        onNotification: (notification) => {
            // Silent (DND) mode: reject the notification immediately so the
            // sender knows it was suppressed and skips its client-side sound
            if (root.silent) {
                notifServer.closeNotification(notification.id);
                return;
            }
            notification.tracked = true
            const assignedId = root.nextNotificationId++;
            root.serverIdMap[notification.id] = assignedId;
            const newNotifObject = notifComponent.createObject(root, {
                "notificationId": assignedId,
                "notification": notification,
                "time": Date.now(),
            });
			root.list = [...root.list, newNotifObject];

            // Popup
            if (!root.popupInhibited) {
                newNotifObject.popup = true;
                if (notification.expireTimeout != 0) {
                    newNotifObject.timer = notifTimerComponent.createObject(root, {
                        "notificationId": newNotifObject.notificationId,
                        "interval": notification.expireTimeout < 0 ? (Config?.options.notifications.timeout ?? 7000) : notification.expireTimeout,
                    });
                }
                root.unread++;
                if (Config.options.sounds.notification && !notification.hints["suppress-sound"])
                    Audio.playSystemSound("message-new-instant");
            }
            root.notify(newNotifObject);
            // console.log(notifToString(newNotifObject));
            root.saveNotifications();
        }
    }

    function markAllRead() {
        root.unread = 0;
    }

    function postPluginNotification(payload) {
        if (!payload) return -1;
        const sourcePlugin = String(payload.sourcePlugin ?? "");
        const externalId = String(payload.externalId ?? "");
        const actions = Array.isArray(payload.actions) ? payload.actions.map(a => ({
            "identifier": String(a?.identifier ?? ""),
            "text": String(a?.text ?? ""),
        })) : [];
        const urgency = String(payload.urgency ?? "normal");
        const notifyPopup = payload.notifyPopup !== false;
        const timeoutMs = Number.isFinite(payload.timeout) ? payload.timeout : (Config?.options.notifications.timeout ?? 7000);

        let notifObject = null;
        if (sourcePlugin !== "" && externalId !== "") {
            notifObject = root.list.find(n => n.sourcePlugin === sourcePlugin && n.externalId === externalId) ?? null;
        }

        if (notifObject) {
            notifObject.timer?.destroy();
            notifObject.timer = null;
            notifObject.appIcon = String(payload.appIcon ?? "");
            notifObject.appName = String(payload.appName ?? "");
            notifObject.body = String(payload.body ?? "");
            notifObject.image = String(payload.image ?? "");
            notifObject.summary = String(payload.summary ?? "");
            notifObject.urgency = urgency;
            notifObject.actions = actions;
            notifObject.time = Number.isFinite(payload.time) ? payload.time : Date.now();
            root.triggerListChange();
        } else {
            notifObject = notifComponent.createObject(root, {
                "notificationId": root.nextNotificationId++,
                "sourcePlugin": sourcePlugin,
                "externalId": externalId,
                "actions": actions,
                "appIcon": String(payload.appIcon ?? ""),
                "appName": String(payload.appName ?? ""),
                "body": String(payload.body ?? ""),
                "image": String(payload.image ?? ""),
                "summary": String(payload.summary ?? ""),
                "time": Number.isFinite(payload.time) ? payload.time : Date.now(),
                "urgency": urgency,
            });
            root.list = [...root.list, notifObject];
        }

        if (notifyPopup && !root.popupInhibited) {
            notifObject.popup = true;
            if (timeoutMs !== 0) {
                notifObject.timer = notifTimerComponent.createObject(root, {
                    "notificationId": notifObject.notificationId,
                    "interval": timeoutMs > 0 ? timeoutMs : (Config?.options.notifications.timeout ?? 7000),
                });
            }
            root.unread++;
            if ((payload.sound !== false) && Config.options.sounds.notification)
                Audio.playSystemSound("message-new-instant");
        }

        root.notify(notifObject);
        root.saveNotifications();
        return notifObject.notificationId;
    }

    function discardByExternalId(sourcePlugin, externalId) {
        if (!sourcePlugin || !externalId) return;
        const matches = root.list
            .filter(n => n.sourcePlugin === sourcePlugin && n.externalId === externalId)
            .map(n => n.notificationId);
        matches.forEach(id => root.discardNotification(id));
    }

    function discardNotification(id) {
        console.log("[Notifications] Discarding notification with ID: " + id);
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        const notifServerIndex = notifServer.trackedNotifications.values.findIndex((notif) => (root.serverIdMap[notif.id] ?? (notif.id + root.idOffset)) === id);
        if (index !== -1) {
            const wrapper = root.list[index];
            root.list.splice(index, 1);
            wrapper.timer?.destroy();
            wrapper.destroy();
            root.saveNotifications();
            triggerListChange()
        }
        if (notifServerIndex !== -1) {
            const serverNotif = notifServer.trackedNotifications.values[notifServerIndex];
            delete root.serverIdMap[serverNotif.id];
            serverNotif.dismiss();
        }
        root.discard(id); // Emit signal
    }

    function discardAllNotifications() {
        const wrappers = root.list.slice();
        const tracked = notifServer.trackedNotifications.values.slice();
        root.list = []
        root.serverIdMap = ({});
        triggerListChange()
        root.saveNotifications();
        wrappers.forEach(notif => {
            notif.timer?.destroy();
            notif.destroy();
        });
        tracked.forEach((notif) => {
            notif.dismiss()
        })
        root.discardAll();
    }

    function cancelTimeout(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (root.list[index] != null)
            root.list[index].timer?.destroy();
    }

    function timeoutNotification(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (root.list[index] != null)
            root.list[index].popup = false;
        root.timeout(id);
    }

    function timeoutAll() {
        root.popupList.forEach((notif) => {
            root.timeout(notif.notificationId);
        })
        root.popupList.forEach((notif) => {
            notif.popup = false;
        });
    }

    function attemptInvokeAction(id, notifIdentifier) {
        console.log("[Notifications] Attempting to invoke action with identifier: " + notifIdentifier + " for notification ID: " + id);
        const wrapper = root.list.find((notif) => notif.notificationId === id);
        if (wrapper && wrapper.sourcePlugin !== "") {
            root.pluginActionInvoked(wrapper.sourcePlugin, wrapper.externalId, notifIdentifier);
            root.discardNotification(id);
            return;
        }
        const notifServerIndex = notifServer.trackedNotifications.values.findIndex((notif) => (root.serverIdMap[notif.id] ?? (notif.id + root.idOffset)) === id);
        console.log("Notification server index: " + notifServerIndex);
        if (notifServerIndex !== -1) {
            const notifServerNotif = notifServer.trackedNotifications.values[notifServerIndex];
            const action = notifServerNotif.actions.find((action) => action.identifier === notifIdentifier);
            // console.log("Action found: " + JSON.stringify(action));
            action?.invoke()
        } 
        else {
            console.log("Notification not found in server: " + id)
        }
        root.discardNotification(id);
    }

    function triggerListChange() {
        root.list = root.list.slice(0)
    }

    function refresh() {
        root.storageReady = false;
        notifFileView.reload()
    }

    Component.onCompleted: {
        refresh()
    }

    FileView {
        id: notifFileView
        path: Qt.resolvedUrl(filePath)
        onLoaded: {
            const fileContents = notifFileView.text()
            let parsed;
            try {
                parsed = JSON.parse(fileContents);
                const stringFields = ["appIcon", "appName", "body", "image", "summary", "urgency", "sourcePlugin", "externalId"];
                if (!Array.isArray(parsed) || !parsed.every(notif => notif
                    && Number.isInteger(notif.notificationId) && notif.notificationId > 0
                    && Number.isFinite(notif.time)
                    && stringFields.every(key => notif[key] === undefined || typeof notif[key] === "string")))
                    throw new Error("Invalid notification history format");
            } catch (e) {
                root.storageReady = false;
                console.error("[Notifications] Preserving unreadable file:", root.filePath, e);
                return;
            }
            const previous = root.list.slice();
            root.list = parsed.map((notif) => {
                const sourcePlugin = notif.sourcePlugin ?? "";
                const restoredActions = (sourcePlugin !== "" && Array.isArray(notif.actions))
                    ? notif.actions
                        .filter(a => a && typeof a.identifier === "string" && typeof a.text === "string")
                        .map(a => ({ "identifier": a.identifier, "text": a.text }))
                    : []; // Regular server actions are meaningless after sender disconnect
                return notifComponent.createObject(root, {
                    "notificationId": notif.notificationId,
                    "actions": restoredActions,
                    "appIcon": root.persistentImage(notif.appIcon),
                    "appName": notif.appName ?? "",
                    "body": notif.body ?? "",
                    "image": root.persistentImage(notif.image),
                    "summary": notif.summary ?? "",
                    "time": notif.time,
                    "urgency": notif.urgency ?? "normal",
                    "sourcePlugin": sourcePlugin,
                    "externalId": notif.externalId ?? "",
                });
            });
            previous.forEach(notif => {
                notif.timer?.destroy();
                notif.destroy();
            });
            root.storageReady = true;
            // Find largest notificationId
            let maxId = 0
            root.list.forEach((notif) => {
                maxId = Math.max(maxId, notif.notificationId)
            })

            console.log("[Notifications] File loaded")
            root.idOffset = maxId
            root.nextNotificationId = Math.max(root.nextNotificationId, maxId + 1)
            root.initDone()
        }
        onLoadFailed: (error) => {
            if(error == FileViewError.FileNotFound) {
                console.log("[Notifications] File not found, creating new file.")
                root.list = []
                root.storageReady = true;
                root.saveNotifications();
            } else {
                root.storageReady = false;
                console.error("[Notifications] Error loading file: " + error)
            }
        }
    }
}
