import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page

    Component.onCompleted: {
        if (!KeyringStorage.loaded) {
            KeyringStorage.fetchKeyringData();
        }
    }

    ContentSection {
        icon: "notifications"
        shape: MaterialShape.Shape.Bun
        title: Translation.tr("Notifications")

        GroupedList {
            ConfigComboBox {
                text: Translation.tr("Popup position")
                buttonIcon: "my_location"
                currentValue: Config.options.notifications.position
                onSelected: newValue => {
                    Config.options.notifications.position = newValue;
                }
                model: [
                    { displayName: Translation.tr("Top left"),      value: "top_left" },
                    { displayName: Translation.tr("Top center"),    value: "top_center" },
                    { displayName: Translation.tr("Top right"),     value: "top_right" },
                    { displayName: Translation.tr("Bottom left"),   value: "bottom_left" },
                    { displayName: Translation.tr("Bottom center"), value: "bottom_center" },
                    { displayName: Translation.tr("Bottom right"),  value: "bottom_right" }
                ]
            }

            ConfigSwitch {
                buttonIcon: "counter_2"
                text: Translation.tr("Unread indicator: show count")
                checked: Config.options.bar.indicators.notifications.showUnreadCount
                onCheckedChanged: { Config.options.bar.indicators.notifications.showUnreadCount = checked; }
            }

            ConfigSpinBox {
                icon: "av_timer"
                text: Translation.tr("Timeout duration (if not defined by notification) (ms)")
                value: Config.options.notifications.timeout
                from: 1000
                to: 60000
                stepSize: 1000
                onValueModified: {
                    Config.options.notifications.timeout = value;
                }
            }
        }
    }

    ContentSection {
        icon: "voting_chip"
        shape: MaterialShape.Shape.Sunny
        title: Translation.tr("On-screen display (OSD)")

        GroupedList {
            ConfigSpinBox {
                icon: "av_timer"
                text: Translation.tr("Timeout (ms)")
                value: Config.options.osd.timeout
                from: 100
                to: 3000
                stepSize: 100
                onValueModified: {
                    Config.options.osd.timeout = value;
                }
            }
        }
    }

    ContentSection {
        icon: "toggle_on"
        shape: MaterialShape.Shape.Circle
        title: Translation.tr("Show OSD for")

        GroupedList {
            ConfigSwitch {
                buttonIcon: "volume_up"
                text: Translation.tr("Sound")
                checked: Config.options.osd.enableVolume
                onCheckedChanged: { Config.options.osd.enableVolume = checked; }
            }
            ConfigSwitch {
                buttonIcon: "mic_off"
                text: Translation.tr("Microphone mute")
                checked: Config.options.osd.enableMicMute
                onCheckedChanged: { Config.options.osd.enableMicMute = checked; }
            }
            ConfigSwitch {
                buttonIcon: "brightness_medium"
                text: Translation.tr("Brightness")
                checked: Config.options.osd.enableBrightness
                onCheckedChanged: { Config.options.osd.enableBrightness = checked; }
            }
            ConfigSwitch {
                buttonIcon: "keyboard_capslock"
                text: Translation.tr("Caps Lock")
                checked: Config.options.osd.enableCapsLock
                onCheckedChanged: { Config.options.osd.enableCapsLock = checked; }
            }
            ConfigSwitch {
                buttonIcon: "pin"
                text: Translation.tr("Num Lock")
                checked: Config.options.osd.enableNumLock
                onCheckedChanged: { Config.options.osd.enableNumLock = checked; }
            }
        }
    }

    ContentSection {
        icon: "mark_email_unread"
        shape: MaterialShape.Shape.Cookie7Sided
        title: Translation.tr("GitHub notifications")

        GroupedList {
            ConfigSwitch {
                buttonIcon: "notifications_active"
                text: Translation.tr("Enable GitHub notifications")
                description: Translation.tr("Poll GitHub for unread inbox notifications")
                checked: Config.options.notifications.github.enable
                onCheckedChanged: { Config.options.notifications.github.enable = checked; }
            }

            RowLayout {
                id: githubStatusRow
                visible: Config.options.notifications.github.enable
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 10

                readonly property bool hasError: ["no_token", "unauthorized", "forbidden", "rate_limited", "network", "error"].includes(GitHubNotifications.status)

                MaterialSymbol {
                    text: GitHubNotifications.checking
                        ? "sync"
                        : (githubStatusRow.hasError ? "error" : (GitHubNotifications.status === "ok" ? "check_circle" : "schedule"))
                    iconSize: Appearance.font.pixelSize.larger
                    color: githubStatusRow.hasError
                        ? Appearance.colors.colError
                        : (GitHubNotifications.status === "ok" ? Appearance.colors.colPrimary : Appearance.colors.colOnSecondaryContainer)
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        color: githubStatusRow.hasError ? Appearance.colors.colError : Appearance.colors.colOnSecondaryContainer
                        font.pixelSize: Appearance.font.pixelSize.small
                        elide: Text.ElideRight
                        text: {
                            if (GitHubNotifications.checking) return Translation.tr("Checking GitHub notifications...");
                            if (GitHubNotifications.status === "ok") {
                                const who = GitHubNotifications.username !== "" ? `@${GitHubNotifications.username}` : Translation.tr("Connected");
                                return Translation.tr("%1 • %2 unread").arg(who).arg(GitHubNotifications.unreadCount);
                            }
                            if (githubStatusRow.hasError) return Translation.tr("Sync issue");
                            return Translation.tr("Waiting for first sync");
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: githubStatusRow.hasError ? Appearance.colors.colError : Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                        visible: text !== ""
                        text: {
                            if (GitHubNotifications.statusMessage !== "") return GitHubNotifications.statusMessage;
                            if (GitHubNotifications.lastSyncTime > 0) {
                                const sourceLabel = GitHubNotifications.resolvedAuthSource === "gh"
                                    ? Translation.tr("gh CLI")
                                    : (GitHubNotifications.resolvedAuthSource === "keyring" ? Translation.tr("Keyring") : "");
                                const timeLabel = Qt.formatDateTime(new Date(GitHubNotifications.lastSyncTime), "hh:mm:ss");
                                return sourceLabel !== ""
                                    ? Translation.tr("Last synced at %1 via %2").arg(timeLabel).arg(sourceLabel)
                                    : Translation.tr("Last synced at %1").arg(timeLabel);
                            }
                            return "";
                        }
                    }
                }

                RippleButton {
                    Layout.preferredHeight: 36
                    leftPadding: 14
                    rightPadding: 14
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    enabled: !GitHubNotifications.verifying
                    buttonText: GitHubNotifications.verifying ? Translation.tr("Checking...") : Translation.tr("Verify")
                    contentItem: StyledText {
                        text: parent.buttonText
                        color: Appearance.colors.colOnLayer2
                        font.pixelSize: Appearance.font.pixelSize.small
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    onClicked: GitHubNotifications.verify()
                }

                RippleButton {
                    Layout.preferredHeight: 36
                    leftPadding: 14
                    rightPadding: 14
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: Appearance.colors.colPrimaryContainer
                    colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                    colRipple: Appearance.colors.colPrimaryContainerActive
                    enabled: !GitHubNotifications.checking
                    buttonText: GitHubNotifications.checking ? Translation.tr("Syncing...") : Translation.tr("Sync now")
                    contentItem: StyledText {
                        text: parent.buttonText
                        color: Appearance.colors.colOnPrimaryContainer
                        font.pixelSize: Appearance.font.pixelSize.small
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    onClicked: GitHubNotifications.refreshNow()
                }
            }

            ConfigComboBox {
                buttonIcon: "passkey"
                text: Translation.tr("Authentication source")
                currentValue: Config.options.notifications.github.authSource
                onSelected: newValue => {
                    Config.options.notifications.github.authSource = newValue;
                }
                model: [
                    { displayName: Translation.tr("Automatic (Keyring, then gh CLI)"), value: "auto" },
                    { displayName: Translation.tr("Personal Access Token (Keyring)"), value: "keyring" },
                    { displayName: Translation.tr("GitHub CLI (gh)"), value: "gh" }
                ]
            }

            RowLayout {
                id: githubTokenRow
                visible: Config.options.notifications.github.authSource !== "gh"
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 10

                property bool showToken: false

                OptionalMaterialSymbol {
                    icon: "key"
                    iconSize: Appearance.font.pixelSize.larger
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Personal Access Token")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSecondaryContainer
                    }

                    StyledText {
                        Layout.fillWidth: true
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                        text: KeyringStorage.loaded
                            ? Translation.tr("Classic token with 'notifications' scope, saved in system keyring.")
                            : Translation.tr("System keyring is locked or secret-tool is unavailable.")
                    }
                }

                MaterialTextField {
                    id: githubTokenField
                    Layout.preferredWidth: 210
                    enabled: KeyringStorage.loaded
                    echoMode: githubTokenRow.showToken ? TextInput.Normal : TextInput.Password
                    wrapMode: TextEdit.NoWrap
                    placeholderText: GitHubNotifications.hasKeyringToken
                        ? Translation.tr("Saved (enter to replace)")
                        : "ghp_..."
                    onAccepted: {
                        if (KeyringStorage.loaded && text.trim() !== "") {
                            GitHubNotifications.saveToken(text);
                            text = "";
                        }
                    }
                }

                RippleButton {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    onClicked: githubTokenRow.showToken = !githubTokenRow.showToken
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: githubTokenRow.showToken ? "visibility_off" : "visibility"
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnLayer2
                    }
                    StyledToolTip {
                        text: githubTokenRow.showToken ? Translation.tr("Hide token") : Translation.tr("Show token")
                    }
                }

                RippleButton {
                    Layout.preferredHeight: 36
                    leftPadding: 14
                    rightPadding: 14
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: Appearance.colors.colPrimaryContainer
                    colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                    colRipple: Appearance.colors.colPrimaryContainerActive
                    enabled: KeyringStorage.loaded && githubTokenField.text.trim() !== ""
                    buttonText: Translation.tr("Save")
                    contentItem: StyledText {
                        text: parent.buttonText
                        color: Appearance.colors.colOnPrimaryContainer
                        font.pixelSize: Appearance.font.pixelSize.small
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    onClicked: {
                        GitHubNotifications.saveToken(githubTokenField.text);
                        githubTokenField.text = "";
                    }
                }

                RippleButton {
                    visible: GitHubNotifications.hasKeyringToken
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: Appearance.colors.colErrorContainer
                    colBackgroundHover: Appearance.colors.colErrorContainer
                    colRipple: Appearance.colors.colErrorContainer
                    enabled: KeyringStorage.loaded
                    onClicked: GitHubNotifications.saveToken("")
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "delete"
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnErrorContainer
                    }
                    StyledToolTip {
                        text: Translation.tr("Remove saved token")
                    }
                }
            }

            ConfigSpinBox {
                icon: "av_timer"
                text: Translation.tr("Poll interval (seconds)")
                value: Config.options.notifications.github.pollIntervalSec
                from: 60
                to: 3600
                stepSize: 30
                onValueModified: {
                    Config.options.notifications.github.pollIntervalSec = value;
                }
            }

            ConfigSwitch {
                buttonIcon: "alternate_email"
                text: Translation.tr("Only participating and mentions")
                description: Translation.tr("Notify only for direct mentions, review requests, assignments, and authored threads")
                checked: Config.options.notifications.github.participatingOnly
                onCheckedChanged: { Config.options.notifications.github.participatingOnly = checked; }
            }

            ConfigSwitch {
                buttonIcon: "drafts"
                text: Translation.tr("Mark as read when opened")
                description: Translation.tr("Clear the unread dot on GitHub after opening a notification")
                checked: Config.options.notifications.github.markReadOnOpen
                onCheckedChanged: { Config.options.notifications.github.markReadOnOpen = checked; }
            }

            ConfigSwitch {
                buttonIcon: "sync"
                text: Translation.tr("Auto-dismiss read notifications")
                description: Translation.tr("Remove shell notifications once marked read or done on GitHub")
                checked: Config.options.notifications.github.autoDismissRead
                onCheckedChanged: { Config.options.notifications.github.autoDismissRead = checked; }
            }

            ConfigSwitch {
                buttonIcon: "mark_chat_unread"
                text: Translation.tr("Notify existing unread threads on startup")
                description: Translation.tr("Show popups for already-unread threads when the shell starts")
                checked: Config.options.notifications.github.notifyExistingOnStartup
                onCheckedChanged: { Config.options.notifications.github.notifyExistingOnStartup = checked; }
            }
        }
    }
}
