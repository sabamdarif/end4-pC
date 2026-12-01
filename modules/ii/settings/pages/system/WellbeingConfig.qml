import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.sidebarRight.screentime
import "../../../../../services/Wellbeing.js" as Wellbeing

ContentPage {
    id: page

    property string period: "day"
    property bool showAllApps: false

    readonly property bool wideLayout: page.width >= 760
    readonly property int dailyLimitSeconds: Config.options.wellbeing.dailyLimit * 60
    readonly property var activeDays: Wellbeing.periodDays(
        ScreenTime.days,
        chart.selectedDate
            ? Wellbeing.parseKey(chart.selectedDate)
            : (page.period === "day" && chart.weekOffset === 0 ? chart.today : chart.anchor),
        chart.firstDayOfWeek,
        chart.selectedDate ? "day" : page.period,
        chart.today
    )
    readonly property var apps: Wellbeing.topApps(page.activeDays)
    readonly property var visibleApps: page.showAllApps ? page.apps : page.apps.slice(0, 8)
    readonly property real periodTotal: Wellbeing.totalSeconds(page.activeDays)
    readonly property real dailyAverage: {
        const elapsed = chart.week.filter(day => !day.future);
        return elapsed.length > 0 ? Wellbeing.totalSeconds(elapsed) / elapsed.length : 0;
    }
    readonly property var appLimitEntries: Object.keys(ScreenTime.appLimits).sort((a, b) =>
        ScreenTime.formatAppName(a).localeCompare(ScreenTime.formatAppName(b))
    )
    readonly property string periodLabel: {
        if (chart.selectedDate)
            return Qt.formatDate(Wellbeing.parseKey(chart.selectedDate), "dddd, MMM d");
        if (page.period === "day")
            return chart.weekOffset === 0 ? Translation.tr("Today") : Qt.formatDate(chart.anchor, "dddd, MMM d");
        if (page.period === "week") {
            return chart.weekOffset === 0
                ? Translation.tr("This week")
                : Qt.formatDate(Wellbeing.parseKey(chart.week[0].date), "MMM d") + " / " + Qt.formatDate(Wellbeing.parseKey(chart.week[6].date), "MMM d");
        }
        return Translation.tr("Past 30 days");
    }

    AppLimitSheet { id: limitSheet }

    ContentSection {
        icon: "digital_wellbeing"
        shape: MaterialShape.Shape.Cookie4Sided
        title: Translation.tr("Digital wellbeing")

        GroupedList {
            ConfigSwitch {
                buttonIcon: "digital_wellbeing"
                text: Translation.tr("Track screen time")
                description: Translation.tr("History stays on this device for 92 days. Time while locked or idle for five minutes is not counted.")
                checked: Config.options.wellbeing.enable
                onCheckedChanged: Config.options.wellbeing.enable = checked
            }
        }

        Rectangle {
            visible: ScreenTime.lastError !== "" || (ScreenTime.isEnabled && !NiriData.isNiri)
            Layout.fillWidth: true
            implicitHeight: statusRow.implicitHeight + 24
            radius: Appearance.rounding.normal
            color: ScreenTime.lastError !== "" ? Appearance.colors.colErrorContainer : Appearance.colors.colLayer1

            RowLayout {
                id: statusRow
                anchors { fill: parent; margins: 12 }
                spacing: 10
                MaterialSymbol {
                    text: ScreenTime.lastError !== "" ? "error" : "info"
                    iconSize: Appearance.font.pixelSize.larger
                    color: ScreenTime.lastError !== "" ? Appearance.colors.colOnErrorContainer : Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: ScreenTime.lastError || Translation.tr("Tracking needs a running niri session.")
                    color: ScreenTime.lastError !== "" ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnLayer1
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    wrapMode: Text.Wrap
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: heroLayout.implicitHeight + 40
                color: Appearance.colors.colLayer1
                topLeftRadius: Appearance.rounding.normal
                topRightRadius: Appearance.rounding.normal
                bottomLeftRadius: Appearance.rounding.unsharpenmore
                bottomRightRadius: Appearance.rounding.unsharpenmore

                GridLayout {
                    id: heroLayout
                    anchors { fill: parent; margins: 20 }
                    columns: page.wideLayout ? 3 : 1
                    columnSpacing: 24
                    rowSpacing: 18

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: page.wideLayout ? 260 : -1
                        Layout.maximumWidth: page.wideLayout ? 310 : Number.POSITIVE_INFINITY
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                text: page.periodLabel
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnSecondaryContainer
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: ScreenTime.formatTime(page.periodTotal)
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: Appearance.font.pixelSize.hugeass * 1.6
                                font.weight: Font.Medium
                                tabularNums: true
                                animateChange: true
                                color: Appearance.colors.colPrimary
                            }
                        }

                        ColumnLayout {
                            visible: page.dailyLimitSeconds > 0
                            Layout.fillWidth: true
                            spacing: 6
                            StyledProgressBar {
                                Layout.fillWidth: true
                                valueBarHeight: 6
                                value: Math.min(1, ScreenTime.totalScreentime / Math.max(1, page.dailyLimitSeconds))
                                highlightColor: ScreenTime.totalScreentime >= page.dailyLimitSeconds
                                    ? Appearance.m3colors.m3error
                                    : Appearance.colors.colPrimary
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText {
                                    text: Translation.tr("Today: %1 / %2")
                                        .arg(ScreenTime.formatTime(ScreenTime.totalScreentime))
                                        .arg(ScreenTime.formatTime(page.dailyLimitSeconds))
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                    tabularNums: true
                                }
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    readonly property int diff: Math.abs(page.dailyLimitSeconds - ScreenTime.totalScreentime)
                                    text: ScreenTime.totalScreentime >= page.dailyLimitSeconds
                                        ? Translation.tr("Over by %1").arg(ScreenTime.formatTime(diff))
                                        : Translation.tr("%1 left").arg(ScreenTime.formatTime(diff))
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.Medium
                                    tabularNums: true
                                    color: ScreenTime.totalScreentime >= page.dailyLimitSeconds
                                        ? Appearance.m3colors.m3error
                                        : Appearance.colors.colOnLayer1
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: Appearance.colors.colOutlineVariant
                            opacity: 0.4
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 20

                            ColumnLayout {
                                spacing: 2
                                StyledText {
                                    text: Translation.tr("Today")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                                StyledText {
                                    text: ScreenTime.formatTime(ScreenTime.totalScreentime)
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer1
                                    tabularNums: true
                                }
                            }

                            ColumnLayout {
                                spacing: 2
                                StyledText {
                                    text: Translation.tr("Daily avg")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                                StyledText {
                                    text: ScreenTime.formatTime(page.dailyAverage)
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer1
                                    tabularNums: true
                                }
                            }

                            ColumnLayout {
                                spacing: 2
                                StyledText {
                                    text: Translation.tr("Weekly total")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                                StyledText {
                                    text: ScreenTime.formatTime(chart.total)
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer1
                                    tabularNums: true
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillHeight: page.wideLayout
                        Layout.fillWidth: !page.wideLayout
                        implicitWidth: page.wideLayout ? 1 : 0
                        implicitHeight: page.wideLayout ? 0 : 1
                        color: Appearance.colors.colOutlineVariant
                        opacity: 0.4
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.maximumWidth: 500
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 6

                            IconToolbarButton {
                                Layout.fillHeight: false
                                implicitWidth: 36
                                implicitHeight: 36
                                buttonRadiusPressed: Appearance.rounding.small
                                text: "chevron_left"
                                enabled: chart.weekOffset > chart.oldestOffset
                                onClicked: chart.weekOffset--
                                StyledToolTip { text: Translation.tr("Previous week") }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Qt.formatDate(Wellbeing.parseKey(chart.week[0].date), "MMM d") + " / " + Qt.formatDate(Wellbeing.parseKey(chart.week[6].date), "MMM d")
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer1
                            }

                            DialogButton {
                                visible: chart.weekOffset < 0 || chart.selectedDate !== ""
                                implicitHeight: 34
                                buttonText: Translation.tr("Today")
                                onClicked: {
                                    chart.weekOffset = 0;
                                    chart.selectedDate = "";
                                    page.period = "day";
                                }
                            }

                            IconToolbarButton {
                                Layout.fillHeight: false
                                implicitWidth: 36
                                implicitHeight: 36
                                buttonRadiusPressed: Appearance.rounding.small
                                text: "chevron_right"
                                enabled: chart.weekOffset < 0
                                onClicked: chart.weekOffset++
                                StyledToolTip { text: Translation.tr("Next week") }
                            }
                        }

                        WeeklyChart {
                            id: chart
                            Layout.fillWidth: true
                            Layout.maximumWidth: 500
                            Layout.alignment: Qt.AlignHCenter
                            showHeader: false
                            plotHeight: 168
                            maxChartWidth: 500
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(60, rangeSelector.implicitHeight + 24)
                color: Appearance.colors.colLayer1
                topLeftRadius: Appearance.rounding.unsharpenmore
                topRightRadius: Appearance.rounding.unsharpenmore
                bottomLeftRadius: Appearance.rounding.normal
                bottomRightRadius: Appearance.rounding.normal

                ConfigSelectionArray {
                    id: rangeSelector
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 16
                        rightMargin: 16
                    }
                    icon: "date_range"
                    text: Translation.tr("Time range")
                    currentValue: page.period
                    onSelected: value => {
                        page.period = value;
                        chart.selectedDate = "";
                    }
                    options: [
                        { displayName: Translation.tr("Day"), value: "day" },
                        { displayName: Translation.tr("Week"), value: "week" },
                        { displayName: Translation.tr("Month"), value: "month" }
                    ]
                }
            }
        }
    }

    ContentSection {
        icon: "apps"
        shape: MaterialShape.Shape.Puffy
        title: Translation.tr("Most used apps")

        RowLayout {
            visible: page.apps.length > 0 || chart.selectedDate !== ""
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: chart.selectedDate
                    ? Translation.tr("Filtered to %1").arg(Qt.formatDate(Wellbeing.parseKey(chart.selectedDate), "ddd, MMM d"))
                    : Translation.tr("%1 apps tracked").arg(page.apps.length)
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            DialogButton {
                visible: chart.selectedDate !== ""
                implicitHeight: 32
                buttonText: Translation.tr("Show all days")
                onClicked: chart.selectedDate = ""
            }
        }

        Rectangle {
            visible: page.apps.length === 0
            Layout.fillWidth: true
            implicitHeight: 72
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1

            RowLayout {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol {
                    text: "hourglass_empty"
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    text: Translation.tr("Nothing tracked yet")
                    color: Appearance.colors.colSubtext
                }
            }
        }

        ColumnLayout {
            visible: page.apps.length > 0
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: page.visibleApps
                delegate: Rectangle {
                    id: appCard
                    required property var modelData
                    required property int index
                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === page.visibleApps.length - 1
                    readonly property int appLimit: ScreenTime.appLimits[modelData.appId] || 0
                    readonly property int todayUsed: ScreenTime.appsData[modelData.appId] || 0
                    readonly property bool overTodayLimit: appLimit > 0 && todayUsed >= appLimit * 60
                    readonly property int sharePct: page.periodTotal > 0 ? Math.round((modelData.seconds / page.periodTotal) * 100) : 0

                    Layout.fillWidth: true
                    implicitHeight: Math.max(64, appRow.implicitHeight + 22)
                    color: Appearance.colors.colLayer1
                    topLeftRadius: isFirst ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                    bottomRightRadius: bottomLeftRadius

                    RowLayout {
                        id: appRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 16
                            rightMargin: 12
                        }
                        spacing: 14

                        IconImage {
                            implicitSize: 28
                            source: Quickshell.iconPath(AppService.guessIcon(appCard.modelData.appId), "image-missing")
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                StyledText {
                                    Layout.fillWidth: true
                                    text: ScreenTime.formatAppName(appCard.modelData.appId)
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer1
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    visible: appCard.appLimit > 0
                                    implicitWidth: limitPillRow.implicitWidth + 14
                                    implicitHeight: limitPillRow.implicitHeight + 6
                                    radius: Appearance.rounding.full
                                    color: appCard.overTodayLimit
                                        ? Appearance.colors.colErrorContainer
                                        : Appearance.colors.colSecondaryContainer

                                    RowLayout {
                                        id: limitPillRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            text: "timer"
                                            iconSize: Appearance.font.pixelSize.smaller
                                            color: appCard.overTodayLimit
                                                ? Appearance.colors.colOnErrorContainer
                                                : Appearance.colors.colOnSecondaryContainer
                                        }
                                        StyledText {
                                            text: ScreenTime.formatTime(appCard.appLimit * 60)
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.Medium
                                            tabularNums: true
                                            color: appCard.overTodayLimit
                                                ? Appearance.colors.colOnErrorContainer
                                                : Appearance.colors.colOnSecondaryContainer
                                        }
                                    }
                                }

                                StyledText {
                                    text: appCard.sharePct > 0
                                        ? ScreenTime.formatTime(appCard.modelData.seconds) + " · " + appCard.sharePct + "%"
                                        : ScreenTime.formatTime(appCard.modelData.seconds)
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                    tabularNums: true
                                }
                            }

                            StyledProgressBar {
                                Layout.fillWidth: true
                                valueBarHeight: 5
                                value: appCard.modelData.seconds / Math.max(1, page.apps[0]?.seconds || 0)
                                highlightColor: appCard.overTodayLimit
                                    ? Appearance.m3colors.m3error
                                    : Appearance.colors.colPrimary
                            }
                        }

                        IconToolbarButton {
                            Layout.fillHeight: false
                            implicitWidth: 38
                            implicitHeight: 38
                            buttonRadiusPressed: Appearance.rounding.small
                            toggled: appCard.appLimit > 0
                            text: "timer"
                            onClicked: limitSheet.presentFor(appCard.modelData.appId)
                            StyledToolTip {
                                text: appCard.appLimit > 0 ? Translation.tr("Edit daily limit") : Translation.tr("Set daily limit")
                            }
                        }
                    }
                }
            }
        }

        DialogButton {
            visible: page.apps.length > 8
            Layout.alignment: Qt.AlignRight
            buttonText: page.showAllApps
                ? Translation.tr("Show less")
                : Translation.tr("Show all (%1)").arg(page.apps.length)
            onClicked: page.showAllApps = !page.showAllApps
        }
    }

    ContentSection {
        icon: "timer"
        shape: MaterialShape.Shape.Gem
        title: Translation.tr("Daily & app limits")

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(64, dailyLimitRow.implicitHeight + 24)
                color: Appearance.colors.colLayer1
                topLeftRadius: Appearance.rounding.normal
                topRightRadius: Appearance.rounding.normal
                bottomLeftRadius: Appearance.rounding.unsharpenmore
                bottomRightRadius: Appearance.rounding.unsharpenmore

                RowLayout {
                    id: dailyLimitRow
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 16
                        rightMargin: 12
                    }
                    spacing: 12

                    MaterialSymbol {
                        text: "hourglass_top"
                        iconSize: Appearance.font.pixelSize.larger
                        color: Config.options.wellbeing.dailyLimit > 0
                            ? Appearance.colors.colPrimary
                            : Appearance.colors.colOnLayer1
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Daily screen time limit")
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Config.options.wellbeing.dailyLimit > 0
                                ? Translation.tr("%1 per day · Reminders only").arg(ScreenTime.formatTime(Config.options.wellbeing.dailyLimit * 60))
                                : Translation.tr("Not set · Limits send reminders, not restrictions")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.Wrap
                            tabularNums: true
                        }
                    }

                    RippleButtonWithIcon {
                        materialIcon: Config.options.wellbeing.dailyLimit > 0 ? "edit" : "add"
                        mainText: Config.options.wellbeing.dailyLimit > 0 ? Translation.tr("Edit") : Translation.tr("Set limit")
                        toggled: Config.options.wellbeing.dailyLimit === 0
                        onClicked: limitSheet.presentFor("")
                    }

                    IconToolbarButton {
                        visible: Config.options.wellbeing.dailyLimit > 0
                        Layout.fillHeight: false
                        implicitWidth: 38
                        implicitHeight: 38
                        buttonRadiusPressed: Appearance.rounding.small
                        text: "delete"
                        onClicked: Config.options.wellbeing.dailyLimit = 0
                        StyledToolTip { text: Translation.tr("Remove limit") }
                    }
                }
            }

            Repeater {
                model: page.appLimitEntries
                delegate: Rectangle {
                    id: limitRowCard
                    required property string modelData
                    required property int index
                    readonly property bool isLast: index === page.appLimitEntries.length - 1
                    readonly property int limitMinutes: ScreenTime.appLimits[modelData] || 0
                    readonly property int todayUsed: ScreenTime.appsData[modelData] || 0
                    readonly property bool overLimit: limitMinutes > 0 && todayUsed >= limitMinutes * 60

                    Layout.fillWidth: true
                    implicitHeight: Math.max(60, appLimitRow.implicitHeight + 20)
                    color: Appearance.colors.colLayer1
                    topLeftRadius: Appearance.rounding.unsharpenmore
                    topRightRadius: Appearance.rounding.unsharpenmore
                    bottomLeftRadius: isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                    bottomRightRadius: bottomLeftRadius

                    RowLayout {
                        id: appLimitRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 16
                            rightMargin: 12
                        }
                        spacing: 12

                        IconImage {
                            implicitSize: 24
                            source: Quickshell.iconPath(AppService.guessIcon(limitRowCard.modelData), "image-missing")
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                text: ScreenTime.formatAppName(limitRowCard.modelData)
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer1
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("%1 per day").arg(ScreenTime.formatTime(limitRowCard.limitMinutes * 60))
                                    + (limitRowCard.todayUsed > 0 ? " · " + Translation.tr("%1 today").arg(ScreenTime.formatTime(limitRowCard.todayUsed)) : "")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: limitRowCard.overLimit ? Appearance.m3colors.m3error : Appearance.colors.colSubtext
                                tabularNums: true
                                elide: Text.ElideRight
                            }
                        }

                        IconToolbarButton {
                            Layout.fillHeight: false
                            implicitWidth: 38
                            implicitHeight: 38
                            buttonRadiusPressed: Appearance.rounding.small
                            text: "edit"
                            onClicked: limitSheet.presentFor(limitRowCard.modelData)
                            StyledToolTip { text: Translation.tr("Edit limit") }
                        }

                        IconToolbarButton {
                            Layout.fillHeight: false
                            implicitWidth: 38
                            implicitHeight: 38
                            buttonRadiusPressed: Appearance.rounding.small
                            text: "delete"
                            onClicked: ScreenTime.removeAppLimit(limitRowCard.modelData)
                            StyledToolTip { text: Translation.tr("Remove limit") }
                        }
                    }
                }
            }

            Rectangle {
                visible: page.appLimitEntries.length === 0
                Layout.fillWidth: true
                implicitHeight: Math.max(52, emptyLimitsText.implicitHeight + 24)
                color: Appearance.colors.colLayer1
                topLeftRadius: Appearance.rounding.unsharpenmore
                topRightRadius: Appearance.rounding.unsharpenmore
                bottomLeftRadius: Appearance.rounding.normal
                bottomRightRadius: Appearance.rounding.normal

                StyledText {
                    id: emptyLimitsText
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 16
                        rightMargin: 16
                    }
                    text: Translation.tr("No app limits set. Use the timer button on an app above to add one.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
