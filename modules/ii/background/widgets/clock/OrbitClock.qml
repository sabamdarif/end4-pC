pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Item {
    id: root

    implicitWidth: 280
    implicitHeight: 290

    SystemClock {
        id: liveClock
        precision: SystemClock.Seconds
    }

    readonly property color colMainBg: Appearance.m3colors.m3primaryFixed
    readonly property color colMainText: Appearance.m3colors.m3onPrimaryFixed
    readonly property color colSatelliteBg: ColorUtils.mix(Appearance.m3colors.m3primaryFixedDim, Appearance.m3colors.m3surfaceVariant, 0.55)
    readonly property color colSecondsText: ColorUtils.mix("#FFFFFF", Appearance.m3colors.m3primaryFixed, 0.45)
    readonly property color colOrbitRing: ColorUtils.mix(Appearance.m3colors.m3outline, Appearance.m3colors.m3primaryFixedDim, 0.35)

    readonly property real orbitCx: width * 0.52
    readonly property real orbitCy: height * 0.47
    readonly property real orbitRadius: width * 0.33

    readonly property string secondStr: String(liveClock.date.getSeconds()).padStart(2, "0")
    readonly property string dateBadgeStr: Qt.locale().toString(liveClock.date, "dd MMM").toUpperCase()

    StyledDropShadow {
        target: orbitStage
        visible: Config.options.background.widgets.enableShadows ?? false
    }

    Item {
        id: orbitStage
        anchors.fill: parent

        Rectangle {
            x: root.orbitCx - root.orbitRadius
            y: root.orbitCy - root.orbitRadius
            width: root.orbitRadius * 2
            height: root.orbitRadius * 2
            radius: root.orbitRadius
            color: "transparent"
            border.width: 1.5
            border.color: root.colOrbitRing
        }

        Rectangle {
            id: mainCircle
            readonly property real diameter: root.width * 0.64
            x: root.width * 0.40 - diameter / 2
            y: root.height * 0.34 - diameter / 2
            width: diameter
            height: diameter
            radius: diameter / 2
            color: root.colMainBg

            RowLayout {
                anchors.centerIn: parent
                spacing: 6

                Text {
                    text: DateTime.hourStr
                    color: root.colMainText
                    Layout.alignment: Qt.AlignBaseline
                    font {
                        family: Appearance.font.family.numbers
                        pixelSize: mainCircle.diameter * 0.41
                        weight: 850
                        bold: true
                        features: ({ "tnum": 1 })
                        variableAxes: ({ "wght": 850, "ROND": 40 })
                    }
                }

                Text {
                    text: DateTime.minuteStr
                    color: root.colMainText
                    Layout.alignment: Qt.AlignBaseline
                    font {
                        family: Appearance.font.family.numbers
                        pixelSize: mainCircle.diameter * 0.21
                        weight: 850
                        bold: true
                        features: ({ "tnum": 1 })
                        variableAxes: ({ "wght": 850, "ROND": 40 })
                    }
                }
            }
        }

        Rectangle {
            id: secondsCircle
            readonly property real diameter: root.width * 0.165
            readonly property real angleRad: -12 * Math.PI / 180
            x: root.orbitCx + Math.cos(angleRad) * root.orbitRadius - diameter / 2
            y: root.orbitCy + Math.sin(angleRad) * root.orbitRadius - diameter / 2
            width: diameter
            height: diameter
            radius: diameter / 2
            color: root.colSatelliteBg

            Text {
                anchors.centerIn: parent
                text: root.secondStr
                color: root.colSecondsText
                font {
                    family: Appearance.font.family.numbers
                    pixelSize: secondsCircle.diameter * 0.36
                    weight: 700
                    bold: true
                    features: ({ "tnum": 1 })
                    variableAxes: ({ "wght": 700, "ROND": 40 })
                }
            }
        }

        Rectangle {
            id: dateCircle
            readonly property real diameter: root.width * 0.285
            readonly property real angleRad: 78 * Math.PI / 180
            x: root.orbitCx + Math.cos(angleRad) * root.orbitRadius - diameter / 2
            y: root.orbitCy + Math.sin(angleRad) * root.orbitRadius - diameter / 2
            width: diameter
            height: diameter
            radius: diameter / 2
            color: root.colSatelliteBg

            Text {
                anchors.centerIn: parent
                text: root.dateBadgeStr
                color: root.colMainText
                font {
                    family: Appearance.font.family.numbers
                    pixelSize: dateCircle.diameter * 0.165
                    weight: 850
                    bold: true
                    features: ({ "tnum": 1 })
                    variableAxes: ({ "wght": 850, "ROND": 40 })
                }
            }
        }
    }
}
