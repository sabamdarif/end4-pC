pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "ClockGlyphs.js" as ClockGlyphs

Item {
    id: root

    implicitWidth: 260
    implicitHeight: 260

    readonly property color colNumbers: Appearance.m3colors.m3primaryFixed
    readonly property color colHourHand: ClockGlyphs.vibrantAccent(Appearance.m3colors.m3primary, Appearance.m3colors.m3tertiary)
    readonly property color colMinuteHand: ColorUtils.mix("#FFFFFF", Appearance.m3colors.m3primaryFixed, 0.15)
    readonly property color colSecondHand: Appearance.m3colors.m3onPrimaryFixed

    SystemClock {
        id: liveClock
        precision: SystemClock.Seconds
    }

    readonly property int clockHours: liveClock.date.getHours() % 12
    readonly property int clockMinutes: liveClock.date.getMinutes()
    readonly property int clockSeconds: liveClock.date.getSeconds()

    readonly property real hourAngle: (clockHours + clockMinutes / 60.0) * 30.0
    readonly property real minuteAngle: (clockMinutes + clockSeconds / 60.0) * 6.0
    readonly property real secondAngle: clockSeconds * 6.0

    StyledDropShadow {
        target: clockStage
        visible: Config.options.background.widgets.enableShadows ?? false
    }

    Item {
        id: clockStage
        anchors.fill: parent

        Canvas {
            id: dialCanvas
            anchors.fill: parent
            antialiasing: true

            onPaint: {
                const ctx = getContext("2d");
                ctx.save();
                ctx.clearRect(0, 0, width, height);
                ctx.fillStyle = root.colNumbers.toString();

                const h12 = height * 0.34;
                ClockGlyphs.drawPixelDigit(ctx, "1", width * 0.29, height * 0.02, width * 0.20, h12, true);
                ctx.fill();
                ClockGlyphs.drawPixelDigit(ctx, "2", width * 0.48, height * 0.02, width * 0.24, h12, false);
                ctx.fill();

                const wSide = width * 0.25;
                const hSide = height * 0.35;
                ClockGlyphs.drawPixelDigit(ctx, "9", width * 0.02, (height - hSide) / 2, wSide, hSide, false);
                ctx.fill();
                ClockGlyphs.drawPixelDigit(ctx, "3", width * 0.73, (height - hSide) / 2, wSide, hSide, false);
                ctx.fill();
                ClockGlyphs.drawPixelDigit(ctx, "6", (width - wSide) / 2, height * 0.64, wSide, hSide, false);
                ctx.fill();
                ctx.restore();
            }

            Connections {
                target: root
                function onColNumbersChanged() { dialCanvas.requestPaint(); }
            }

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
        }

        // Hour hand (thick capsule)
        Item {
            anchors.centerIn: parent
            rotation: root.hourAngle
            Behavior on rotation {
                RotationAnimation {
                    direction: RotationAnimation.Clockwise
                    duration: 300
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                readonly property real thickness: root.width * 0.10
                readonly property real length: root.width * 0.415
                width: thickness
                height: length
                radius: thickness / 2
                x: -width / 2
                y: -height + root.width * 0.06
                color: root.colHourHand
            }
        }

        // Minute hand (long thin white bar)
        Item {
            anchors.centerIn: parent
            rotation: root.minuteAngle
            Behavior on rotation {
                RotationAnimation {
                    direction: RotationAnimation.Clockwise
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                readonly property real thickness: root.width * 0.027
                readonly property real length: root.width * 0.51
                width: thickness
                height: length
                radius: thickness / 2
                x: -width / 2
                y: -height + root.width * 0.055
                color: root.colMinuteHand
            }
        }

        // Second hand (hairline + center pivot)
        Item {
            anchors.centerIn: parent
            rotation: root.secondAngle
            Behavior on rotation {
                RotationAnimation {
                    direction: RotationAnimation.Clockwise
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                width: Math.max(1.5, root.width * 0.008)
                height: root.width * 0.585
                radius: width / 2
                x: -width / 2
                y: -height + root.width * 0.13
                color: root.colSecondHand
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.max(5, root.width * 0.027)
            height: width
            radius: width / 2
            color: root.colSecondHand
        }
    }
}
