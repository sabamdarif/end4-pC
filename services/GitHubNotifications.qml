pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Polls GitHub unread ("blue dot") notification threads and surfaces newly
 * arrived or updated items through the shell Notifications service.
 */
Singleton {
    id: root

    readonly property var cfg: Config.options.notifications.github
    readonly property bool enabled: Config.ready && (cfg?.enable ?? false)
    readonly property string authSource: cfg?.authSource ?? "auto"
    readonly property string keyringToken: String(KeyringStorage.keyringData?.apiKeys?.github ?? "").trim()
    readonly property bool hasKeyringToken: keyringToken.length > 0

    property string scriptPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/notifications/github_notifications.py"))
    property string stateFilePath: Directories.githubNotificationsStatePath
    property string cacheDirPath: Directories.githubCachePath
    property string apiBase: ""

    property bool checking: pollProc.running
    property bool verifying: verifyProc.running
    property string status: "idle" // "idle" | "ok" | "no_token" | "unauthorized" | "forbidden" | "rate_limited" | "network" | "error"
    property string statusMessage: ""
    property string username: ""
    property string resolvedAuthSource: ""
    property int unreadCount: 0
    property var unreadThreads: []
    property double lastSyncTime: 0
    property int serverPollIntervalSec: 60
    property double backoffUntilMs: 0

    property bool stateLoaded: false
    property bool stateWritable: true
    property bool initialized: false
    property string lastModified: ""
    property var seenThreads: ({})
    property var threadDetailsCache: ({})

    property bool _startupCompleted: false
    property bool _pendingForcePoll: false
    property var _pollStdinPayload: ({})
    property var _verifyStdinPayload: ({})
    property var _actionQueue: []
    property var _activeAction: null

    readonly property int effectivePollIntervalSec: Math.max(
        60,
        Number(root.cfg?.pollIntervalSec) || 60,
        root.serverPollIntervalSec
    )

    function load() {
        stateFileView.reload();
        if (root.enabled && root.authSource !== "gh" && !KeyringStorage.loaded) {
            KeyringStorage.fetchKeyringData();
            keyringFallbackTimer.restart();
        }
    }

    function buildCommand(action) {
        const cmd = ["python3", root.scriptPath, "--action", action];
        if (root.apiBase !== "") {
            cmd.push("--api-base", root.apiBase);
        }
        return cmd;
    }

    function baseAuthPayload() {
        return {
            "token": root.keyringToken,
            "authSource": root.authSource,
        };
    }

    function poll(force) {
        if (!root.enabled || !root.stateLoaded) return;
        const forcePoll = Boolean(force);
        if (pollProc.running) {
            root._pendingForcePoll = root._pendingForcePoll || forcePoll;
            return;
        }
        if (!forcePoll && root.backoffUntilMs > Date.now()) return;
        if (!forcePoll && root.authSource !== "gh" && !KeyringStorage.loaded && keyringFallbackTimer.running) return;

        root._pendingForcePoll = false;
        const payload = root.baseAuthPayload();
        payload.ifModifiedSince = forcePoll ? "" : root.lastModified;
        payload.participating = Boolean(root.cfg?.participatingOnly ?? false);
        payload.cacheDir = root.cacheDirPath;

        root._pollStdinPayload = payload;
        pollProc.command = root.buildCommand("poll");
        pollProc.stdinEnabled = true;
        pollProc.running = true;
    }

    function verify() {
        if (verifyProc.running) return;
        root._verifyStdinPayload = root.baseAuthPayload();
        verifyProc.command = root.buildCommand("verify");
        verifyProc.stdinEnabled = true;
        verifyProc.running = true;
    }

    function refreshNow() {
        root.backoffUntilMs = 0;
        if (!root.stateLoaded) {
            stateFileView.reload();
            return;
        }
        root.poll(true);
    }

    function saveToken(tokenText) {
        if (!KeyringStorage.loaded) return;
        const trimmed = String(tokenText ?? "").trim();
        KeyringStorage.setNestedField(["apiKeys", "github"], trimmed);
        root.backoffUntilMs = 0;
        root.lastModified = "";
        if (trimmed !== "") {
            root.verify();
            if (root.enabled) root.poll(true);
        } else {
            root.username = "";
            if (root.enabled) root.poll(true);
        }
    }

    function markRead(threadId) {
        if (!threadId) return;
        root.enqueueAction({
            "action": "mark-read",
            "threadId": String(threadId),
        });
    }

    function markDone(threadId) {
        if (!threadId) return;
        root.enqueueAction({
            "action": "mark-done",
            "threadId": String(threadId),
        });
    }

    function openThread(threadId) {
        const id = String(threadId ?? "");
        const details = root.threadDetailsCache[id] ?? root.unreadThreads.find(t => t.id === id) ?? null;
        const fallbackUrl = details?.htmlUrl || details?.repoHtmlUrl || "https://github.com/notifications";
        const subjectUrl = details?.subjectUrl ?? "";
        const latestCommentUrl = details?.latestCommentUrl ?? "";
        const subjectType = details?.subjectType ?? "";
        const repoFullName = details?.repoFullName ?? "";
        const subjectTitle = details?.subjectTitle ?? "";
        const updatedAt = details?.updatedAt ?? "";

        if (latestCommentUrl !== ""
            || subjectUrl.indexOf("/releases/") !== -1
            || subjectType === "CheckSuite"
            || subjectType === "WorkflowRun") {
            root.enqueueAction({
                "action": "resolve-url",
                "threadId": id,
                "subjectUrl": subjectUrl,
                "latestCommentUrl": latestCommentUrl,
                "subjectType": subjectType,
                "repoFullName": repoFullName,
                "subjectTitle": subjectTitle,
                "updatedAt": updatedAt,
                "fallbackUrl": fallbackUrl,
                "markReadAfter": Boolean(root.cfg?.markReadOnOpen ?? true),
            });
            return;
        }

        Quickshell.execDetached(["xdg-open", fallbackUrl]);
        if (Boolean(root.cfg?.markReadOnOpen ?? true) && id !== "") {
            root.markRead(id);
        }
    }

    function enqueueAction(job) {
        root._actionQueue = [...root._actionQueue, job];
        root.processNextAction();
    }

    function processNextAction() {
        if (actionProc.running || root._actionQueue.length === 0) return;
        const next = root._actionQueue[0];
        root._actionQueue = root._actionQueue.slice(1);
        root._activeAction = next;

        const payload = root.baseAuthPayload();
        payload.threadId = next.threadId ?? "";
        if (next.subjectUrl !== undefined) payload.subjectUrl = next.subjectUrl;
        if (next.latestCommentUrl !== undefined) payload.latestCommentUrl = next.latestCommentUrl;
        if (next.fallbackUrl !== undefined) payload.fallbackUrl = next.fallbackUrl;

        actionProc.command = root.buildCommand(next.action);
        actionProc.stdinEnabled = true;
        actionProc.running = true;
    }

    function saveState() {
        if (!root.stateLoaded || !root.stateWritable) return;
        const payload = {
            "version": 1,
            "initialized": root.initialized,
            "lastModified": root.lastModified,
            "seen": root.seenThreads,
            "threads": root.threadDetailsCache,
        };
        stateFileView.setText(JSON.stringify(payload, null, 2));
    }

    function friendlyError(res) {
        switch (res?.errorCode) {
            case "no_token":
                return Translation.tr("No GitHub token configured. Add a classic PAT or sign in with gh CLI.");
            case "unauthorized":
                return Translation.tr("GitHub token is invalid or expired.");
            case "forbidden":
                return Translation.tr("Token lacks the 'notifications' scope.");
            case "rate_limited":
                return Translation.tr("GitHub API rate limit reached; backing off.");
            case "network":
                return Translation.tr("Could not reach GitHub API.");
            default:
                return String(res?.error || Translation.tr("Failed to fetch GitHub notifications."));
        }
    }

    function formatTypeTag(subjectType, subjectUrl) {
        const numMatch = /\/(\d+)$/.exec(subjectUrl || "");
        const num = numMatch ? `#${numMatch[1]}` : "";
        switch (subjectType) {
            case "PullRequest":
                return num ? `PR ${num}` : Translation.tr("PR");
            case "Issue":
                return num ? `Issue ${num}` : Translation.tr("Issue");
            case "Discussion":
                return num ? `Discussion ${num}` : Translation.tr("Discussion");
            case "Release":
                return Translation.tr("Release");
            case "Commit":
                return Translation.tr("Commit");
            case "CheckSuite":
                return Translation.tr("CI");
            case "RepositoryVulnerabilityAlert":
                return Translation.tr("Security alert");
            case "RepositoryInvitation":
                return Translation.tr("Invitation");
            default:
                return subjectType || "";
        }
    }

    function formatReason(reason) {
        switch (reason) {
            case "mention":
                return Translation.tr("Mentioned");
            case "team_mention":
                return Translation.tr("Team mention");
            case "review_requested":
                return Translation.tr("Review requested");
            case "assign":
                return Translation.tr("Assigned");
            case "author":
                return Translation.tr("Author");
            case "comment":
                return Translation.tr("Comment");
            case "ci_activity":
                return Translation.tr("CI activity");
            case "state_change":
                return Translation.tr("State change");
            case "security_alert":
                return Translation.tr("Security alert");
            case "security_advisory_credit":
                return Translation.tr("Security advisory");
            case "invitation":
                return Translation.tr("Invitation");
            case "manual":
                return Translation.tr("Subscribed");
            case "subscribed":
                return Translation.tr("Watching");
            default:
                return reason || "";
        }
    }

    function emitThreadNotification(thread) {
        const tag = root.formatTypeTag(thread.subjectType, thread.subjectUrl);
        const repoPart = tag !== ""
            ? `${thread.repoFullName} (${tag})`
            : thread.repoFullName;
        const reasonPart = root.formatReason(thread.reason);
        const body = [repoPart, reasonPart].filter(Boolean).join(" • ");
        const isCritical = thread.reason === "security_alert" || thread.subjectType === "RepositoryVulnerabilityAlert";

        Notifications.postPluginNotification({
            "sourcePlugin": "github",
            "externalId": thread.id,
            "appName": "GitHub",
            "appIcon": "",
            "summary": thread.subjectTitle || Translation.tr("GitHub notification"),
            "body": body,
            "image": thread.avatarPath || "",
            "urgency": isCritical ? NotificationUrgency.Critical.toString() : NotificationUrgency.Normal.toString(),
            "actions": [
                { "identifier": "default", "text": Translation.tr("Open") },
                { "identifier": "mark_read", "text": Translation.tr("Mark read") },
                { "identifier": "done", "text": Translation.tr("Done") },
            ],
        });
    }

    function handlePollResult(res) {
        if (!res || typeof res !== "object") {
            root.status = "error";
            root.statusMessage = Translation.tr("Invalid response from GitHub helper.");
            return;
        }

        if (!res.ok) {
            root.status = String(res.errorCode || "error");
            root.statusMessage = root.friendlyError(res);
            root.resolvedAuthSource = String(res.resolvedAuthSource || "");
            if (res.errorCode === "rate_limited") {
                const retrySec = Math.max(60, Number(res.retryAfterSec) || 120);
                root.backoffUntilMs = Date.now() + retrySec * 1000;
            } else if (res.errorCode === "unauthorized" || res.errorCode === "forbidden" || res.errorCode === "no_token") {
                root.backoffUntilMs = Date.now() + 5 * 60 * 1000;
            }
            return;
        }

        root.status = "ok";
        root.statusMessage = "";
        root.backoffUntilMs = 0;
        root.lastSyncTime = Date.now();
        root.resolvedAuthSource = String(res.resolvedAuthSource || "");
        root.serverPollIntervalSec = Math.max(60, Number(res.pollInterval) || 60);

        if (res.notModified) {
            return;
        }

        const threads = Array.isArray(res.threads) ? res.threads : [];
        root.lastModified = String(res.lastModified || "");
        root.unreadThreads = threads;
        root.unreadCount = threads.length;

        const notifyExisting = Boolean(root.cfg?.notifyExistingOnStartup ?? false);
        const isFirstSessionPoll = !root._startupCompleted;
        const isInitialSeed = isFirstSessionPoll && !root.initialized && !notifyExisting;
        root._startupCompleted = true;

        const nextSeen = ({});
        const nextDetails = ({});
        const activeIds = new Set();

        for (let i = 0; i < threads.length; i++) {
            const thread = threads[i];
            if (!thread || !thread.id) continue;
            const tid = String(thread.id);
            const updatedAt = String(thread.updatedAt || "");
            activeIds.add(tid);
            nextSeen[tid] = updatedAt;
            nextDetails[tid] = {
                "htmlUrl": String(thread.htmlUrl || ""),
                "repoHtmlUrl": String(thread.repoHtmlUrl || ""),
                "repoFullName": String(thread.repoFullName || ""),
                "subjectType": String(thread.subjectType || ""),
                "subjectTitle": String(thread.subjectTitle || ""),
                "updatedAt": updatedAt,
                "subjectUrl": String(thread.subjectUrl || ""),
                "latestCommentUrl": String(thread.latestCommentUrl || ""),
            };

            if (isInitialSeed) continue;

            const prevUpdatedAt = root.seenThreads[tid];
            const alreadyInNotifList = Notifications.list.some(
                n => n.sourcePlugin === "github" && n.externalId === tid
            );

            if (isFirstSessionPoll && notifyExisting) {
                if (!alreadyInNotifList) root.emitThreadNotification(thread);
            } else if (prevUpdatedAt === undefined || (updatedAt !== "" && prevUpdatedAt !== updatedAt)) {
                root.emitThreadNotification(thread);
            }
        }

        if (Boolean(root.cfg?.autoDismissRead ?? true)) {
            const staleIds = Notifications.list
                .filter(n => n.sourcePlugin === "github" && n.externalId !== "" && !activeIds.has(n.externalId))
                .map(n => n.externalId);
            staleIds.forEach(id => Notifications.discardByExternalId("github", id));
        } else {
            // Retain URL details for unread notifications kept in the local list.
            for (const notif of Notifications.list) {
                if (notif.sourcePlugin === "github" && notif.externalId !== "" && !nextDetails[notif.externalId]) {
                    const cached = root.threadDetailsCache[notif.externalId];
                    if (cached) nextDetails[notif.externalId] = cached;
                }
            }
        }

        root.initialized = true;
        root.seenThreads = nextSeen;
        root.threadDetailsCache = nextDetails;
        root.saveState();
    }

    function removeThreadLocally(threadId) {
        const id = String(threadId ?? "");
        if (!id) return;
        root.unreadThreads = root.unreadThreads.filter(t => String(t.id) !== id);
        root.unreadCount = root.unreadThreads.length;
        Notifications.discardByExternalId("github", id);
    }

    onEnabledChanged: {
        if (root.enabled) {
            root.backoffUntilMs = 0;
            root._startupCompleted = false;
            root.load();
            if (root.stateLoaded) root.poll(true);
        } else {
            pollTimer.stop();
            root.status = "idle";
            root.statusMessage = "";
        }
    }

    onAuthSourceChanged: {
        root.backoffUntilMs = 0;
        root.lastModified = "";
        if (root.enabled) {
            if (root.authSource !== "gh" && !KeyringStorage.loaded) {
                KeyringStorage.fetchKeyringData();
                keyringFallbackTimer.restart();
            } else {
                root.poll(true);
            }
        }
    }

    Connections {
        target: root.cfg
        function onParticipatingOnlyChanged() {
            root.lastModified = "";
            root.backoffUntilMs = 0;
            if (root.enabled) root.poll(true);
        }
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            if (KeyringStorage.loaded) {
                keyringFallbackTimer.stop();
                if (root.enabled && root.authSource !== "gh") root.poll(true);
            }
        }
        function onDataChanged() {
            root.backoffUntilMs = 0;
            root.lastModified = "";
            if (root.enabled && root.authSource !== "gh") root.poll(true);
        }
    }

    Connections {
        target: Notifications
        function onPluginActionInvoked(sourcePlugin, externalId, actionId) {
            if (sourcePlugin !== "github") return;
            if (actionId === "default" || actionId === "open") {
                root.openThread(externalId);
            } else if (actionId === "mark_read") {
                root.markRead(externalId);
            } else if (actionId === "done") {
                root.markDone(externalId);
            }
        }
    }

    Timer {
        id: keyringFallbackTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (root.enabled) root.poll(false);
        }
    }

    Timer {
        id: pollTimer
        interval: root.effectivePollIntervalSec * 1000
        repeat: true
        running: root.enabled && root.stateLoaded
        onTriggered: root.poll(false)
    }

    Process {
        id: pollProc
        onStarted: {
            write(JSON.stringify(root._pollStdinPayload));
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (raw === "") return;
                try {
                    root.handlePollResult(JSON.parse(raw));
                } catch (e) {
                    root.status = "error";
                    root.statusMessage = Translation.tr("Failed to parse GitHub helper output.");
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (root._pendingForcePoll) {
                root._pendingForcePoll = false;
                Qt.callLater(() => root.poll(true));
            }
        }
    }

    Process {
        id: verifyProc
        onStarted: {
            write(JSON.stringify(root._verifyStdinPayload));
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (raw === "") return;
                try {
                    const res = JSON.parse(raw);
                    if (res.ok) {
                        root.username = String(res.username || "");
                        root.resolvedAuthSource = String(res.resolvedAuthSource || "");
                        if (root.status !== "ok") {
                            root.status = "ok";
                            root.statusMessage = "";
                        }
                    } else {
                        root.username = String(res.username || "");
                        root.status = String(res.errorCode || "error");
                        root.statusMessage = root.friendlyError(res);
                    }
                } catch (e) {
                    root.status = "error";
                    root.statusMessage = Translation.tr("Failed to verify GitHub token.");
                }
            }
        }
    }

    Process {
        id: actionProc
        onStarted: {
            const job = root._activeAction;
            const payload = root.baseAuthPayload();
            payload.threadId = job?.threadId ?? "";
            if (job?.subjectUrl !== undefined) payload.subjectUrl = job.subjectUrl;
            if (job?.latestCommentUrl !== undefined) payload.latestCommentUrl = job.latestCommentUrl;
            if (job?.subjectType !== undefined) payload.subjectType = job.subjectType;
            if (job?.repoFullName !== undefined) payload.repoFullName = job.repoFullName;
            if (job?.subjectTitle !== undefined) payload.subjectTitle = job.subjectTitle;
            if (job?.updatedAt !== undefined) payload.updatedAt = job.updatedAt;
            if (job?.fallbackUrl !== undefined) payload.fallbackUrl = job.fallbackUrl;
            write(JSON.stringify(payload));
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const job = root._activeAction;
                const raw = text.trim();
                if (!job || raw === "") return;
                try {
                    const res = JSON.parse(raw);
                    if (job.action === "resolve-url") {
                        const targetUrl = String(res.url || job.fallbackUrl || "https://github.com/notifications");
                        Quickshell.execDetached(["xdg-open", targetUrl]);
                        if (job.markReadAfter && job.threadId) {
                            root.markRead(job.threadId);
                        }
                    } else if ((job.action === "mark-read" || job.action === "mark-done") && res.ok) {
                        root.removeThreadLocally(job.threadId);
                        root.lastModified = "";
                    } else if (!res.ok) {
                        root.status = String(res.errorCode || "error");
                        root.statusMessage = root.friendlyError(res);
                    }
                } catch (e) {
                    console.warn("[GitHubNotifications] Action parse error:", e);
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            root._activeAction = null;
            root.processNextAction();
        }
    }

    FileView {
        id: stateFileView
        path: Qt.resolvedUrl(root.stateFilePath)
        printErrors: false
        onLoaded: {
            const raw = stateFileView.text();
            try {
                const parsed = JSON.parse(raw);
                if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
                    throw new Error("Invalid state root");
                if (parsed.seen !== undefined && (typeof parsed.seen !== "object" || Array.isArray(parsed.seen)))
                    throw new Error("Invalid seen map");
                if (parsed.threads !== undefined && (typeof parsed.threads !== "object" || Array.isArray(parsed.threads)))
                    throw new Error("Invalid threads cache");

                root.initialized = Boolean(parsed.initialized ?? false);
                root.lastModified = String(parsed.lastModified ?? "");
                root.seenThreads = parsed.seen ?? ({});
                root.threadDetailsCache = parsed.threads ?? ({});
                root.stateLoaded = true;
                root.stateWritable = true;
            } catch (e) {
                root.stateLoaded = true;
                root.stateWritable = false;
                console.error("[GitHubNotifications] Preserving unreadable state file:", root.stateFilePath, e);
            }
            if (root.enabled) root.poll(false);
        }
        onLoadFailed: (error) => {
            if (error == FileViewError.FileNotFound) {
                root.initialized = false;
                root.lastModified = "";
                root.seenThreads = ({});
                root.threadDetailsCache = ({});
                root.stateLoaded = true;
                root.stateWritable = true;
                if (root.enabled) root.poll(false);
            } else {
                root.stateLoaded = true;
                root.stateWritable = false;
                console.error("[GitHubNotifications] Error loading state file:", error);
                if (root.enabled) root.poll(false);
            }
        }
    }
}
