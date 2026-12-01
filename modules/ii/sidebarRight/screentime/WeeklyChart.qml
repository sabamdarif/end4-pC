import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../../../services/Wellbeing.js" as Wellbeing

ColumnLayout {
    id: root
    property bool compact: false
    property bool showHeader: !compact
    property int plotHeight: compact ? 46 : 120
    property int maxChartWidth: compact ? -1 : 500
    property var days: ScreenTime.days
    property date today: Wellbeing.parseKey(ScreenTime.todayKey)
    property int firstDayOfWeek: Qt.locale().firstDayOfWeek % 7
    property int weekOffset: 0
    property string selectedDate: ""
    readonly property date anchor: Wellbeing.addDays(today, weekOffset * 7)
    readonly property var week: Wellbeing.weekDays(days, anchor, firstDayOfWeek, today)
    readonly property int oldestOffset: Wellbeing.oldestWeekOffset(today, firstDayOfWeek)
    readonly property real limitSeconds: Config.options.wellbeing.dailyLimit * 60
    readonly property var axis: Wellbeing.axis(Math.max(root.compact ? 0 : limitSeconds, ...week.map(day => day.active)))
    readonly property real total: Wellbeing.totalSeconds(week)
    spacing: compact ? 2 : 8
    onWeekOffsetChanged: root.selectedDate = ""

    RowLayout {
        visible: root.showHeader
        Layout.fillWidth: true
        RippleButtonWithIcon {
            materialIcon: "chevron_left"
            mainText: ""
            enabled: root.weekOffset > root.oldestOffset
            onClicked: root.weekOffset--
            StyledToolTip { text: Translation.tr("Previous week") }
        }
        StyledText {
            Layout.fillWidth: true
            text: Qt.formatDate(Wellbeing.parseKey(root.week[0].date), "MMM d") + " / " + Qt.formatDate(Wellbeing.parseKey(root.week[6].date), "MMM d")
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        RippleButtonWithIcon {
            materialIcon: "chevron_right"
            mainText: ""
            enabled: root.weekOffset < 0
            onClicked: root.weekOffset++
            StyledToolTip { text: Translation.tr("Next week") }
        }
    }
    StyledText {
        visible: root.showHeader
        text: Translation.tr("Weekly total: %1").arg(ScreenTime.formatTime(root.total))
        font.weight: Font.Medium
        tabularNums: true
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.maximumWidth: root.maxChartWidth > 0 ? root.maxChartWidth : Number.POSITIVE_INFINITY
        Layout.alignment: Qt.AlignHCenter
        spacing: root.compact ? 4 : 10
        ColumnLayout {
            visible: !root.compact
            Layout.alignment: Qt.AlignTop
            Layout.minimumWidth: implicitWidth
            Layout.preferredWidth: implicitWidth
            Layout.preferredHeight: root.plotHeight - 20
            spacing: 0
            StyledText {
                text: ScreenTime.formatTime(root.axis.top)
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                tabularNums: true
            }
            Item { Layout.fillHeight: true }
            StyledText {
                visible: root.plotHeight >= 110
                text: ScreenTime.formatTime(root.axis.top / 2)
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                tabularNums: true
            }
            Item { Layout.fillHeight: true; visible: root.plotHeight >= 110 }
            StyledText {
                text: ScreenTime.formatTime(0)
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                tabularNums: true
            }
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: root.plotHeight
            // Reference gridlines keep bar heights readable without cluttering the plot
            Rectangle {
                visible: !root.compact
                width: parent.width
                height: 1
                y: 0
                color: Appearance.colors.colOutlineVariant
                opacity: 0.3
            }
            Rectangle {
                visible: !root.compact && root.plotHeight >= 110
                width: parent.width
                height: 1
                y: (parent.height - 20) / 2
                color: Appearance.colors.colOutlineVariant
                opacity: 0.25
            }
            Rectangle {
                visible: !root.compact
                width: parent.width
                height: 1
                y: parent.height - 20
                color: Appearance.colors.colOutlineVariant
                opacity: 0.45
            }
            Rectangle {
                visible: !root.compact && root.limitSeconds > 0
                width: parent.width
                height: 1
                y: (parent.height - 20) * (1 - Math.min(1, root.limitSeconds / root.axis.top))
                color: Appearance.m3colors.m3error
                opacity: 0.8
            }
            RowLayout {
                anchors.fill: parent
                spacing: root.compact ? 4 : 8
                Repeater {
                    model: root.week.length
                    delegate: ColumnLayout {
                        id: day
                        required property int index
                        readonly property var modelData: root.week[index] ?? ({ date: "", weekday: 0, active: 0, today: false, future: false })
                        readonly property bool isSelected: root.selectedDate === day.modelData.date
                        readonly property bool isActiveBar: isSelected || (root.selectedDate === "" && day.modelData.today)
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 3
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Rectangle {
                                id: barRect
                                // Animate the data ratio rather than pixel height so initial layout
                                // and resizes never drop bars to the baseline and bounce back up.
                                property real normalizedRatio: root.axis.top > 0
                                    ? Math.min(1, day.modelData.active / root.axis.top)
                                    : 0
                                Behavior on normalizedRatio {
                                    animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
                                }
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(Math.max(root.compact ? 14 : 22, parent.width * 0.58), root.compact ? 22 : 38)
                                height: day.modelData.active > 0
                                    ? Math.max(6, parent.height * normalizedRatio)
                                    : 4
                                topLeftRadius: width / 2
                                topRightRadius: width / 2
                                bottomLeftRadius: day.modelData.active > 0 ? Math.min(width / 2, Appearance.rounding.unsharpenmore) : width / 2
                                bottomRightRadius: bottomLeftRadius
                                opacity: day.modelData.future ? 0.25 : (day.modelData.active > 0 ? 1 : 0.4)
                                color: root.limitSeconds > 0 && day.modelData.active >= root.limitSeconds
                                    ? Appearance.m3colors.m3error
                                    : day.isActiveBar
                                        ? Appearance.colors.colPrimary
                                        : (day.modelData.today ? Appearance.colors.colTertiary : Appearance.colors.colSecondaryContainer)
                                Behavior on color {
                                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                }
                            }
                            MouseArea {
                                id: chartArea
                                anchors.fill: parent
                                hoverEnabled: !root.compact
                                enabled: !root.compact && !day.modelData.future
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root.selectedDate = root.selectedDate === day.modelData.date ? "" : day.modelData.date
                                StyledToolTip {
                                    extraVisibleCondition: chartArea.containsMouse
                                    text: Qt.formatDate(Wellbeing.parseKey(day.modelData.date), "ddd, MMM d") + ": " + ScreenTime.formatTime(day.modelData.active)
                                }
                            }
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Qt.locale().dayName(day.modelData.weekday || 7, Locale.ShortFormat)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: (day.isSelected || day.modelData.today) ? Font.DemiBold : Font.Normal
                            color: day.isActiveBar ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
    }
}
