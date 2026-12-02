pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "ClockGlyphs.js" as ClockGlyphs

Item {
    id: root

    implicitWidth: 250
    implicitHeight: 292

    readonly property string glyphTopLeft: DateTime.digitH0
    readonly property string glyphTopRight: DateTime.digitH1
    readonly property string glyphBottomLeft: DateTime.digitM0
    readonly property string glyphBottomRight: DateTime.digitM1

    readonly property color lightTone: Appearance.m3colors.m3primaryFixed
    readonly property color darkStroke: ColorUtils.colorWithLightness(Appearance.m3colors.m3onPrimaryFixed, 0.13)
    readonly property color tlFill: ColorUtils.colorWithLightness(ColorUtils.mix(Appearance.m3colors.m3primaryContainer, Appearance.m3colors.m3primaryFixedDim, 0.3), 0.30)
    readonly property color trFill: lightTone
    readonly property color blFill: ClockGlyphs.vibrantAccent(Appearance.m3colors.m3primary, Appearance.m3colors.m3tertiary)
    readonly property color brFill: ColorUtils.colorWithLightness(ColorUtils.mix(Appearance.m3colors.m3secondaryContainer, Appearance.m3colors.m3primaryFixedDim, 0.35), 0.38)

    StyledDropShadow {
        target: glyphCanvas
        visible: Config.options.background.widgets.enableShadows ?? false
    }

    Canvas {
        id: glyphCanvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            const ctx = getContext("2d");
            ctx.save();
            ctx.clearRect(0, 0, width, height);

            const dw = width * 0.56;
            const dh = height * 0.53;
            const lw = width * 0.045;
            const pad = lw * 0.4;

            const tiles = [
                { d: root.glyphTopLeft, x: 0, y: 0, fill: root.tlFill, stroke: root.lightTone },
                { d: root.glyphTopRight, x: width * 0.43, y: 0, fill: root.trFill, stroke: root.darkStroke },
                { d: root.glyphBottomLeft, x: width * 0.01, y: height * 0.465, fill: root.blFill, stroke: root.darkStroke },
                { d: root.glyphBottomRight, x: width * 0.43, y: height * 0.465, fill: root.brFill, stroke: root.lightTone }
            ];
            for (let i = 0; i < tiles.length; i++) {
                const t = tiles[i];
                ClockGlyphs.drawBubbleDigit(ctx, t.d, t.x + pad, t.y + pad, dw - pad * 2, dh - pad * 2, t.fill, t.stroke, lw);
            }
            ctx.restore();
        }

        Connections {
            target: root
            function onGlyphTopLeftChanged() { glyphCanvas.requestPaint(); }
            function onGlyphTopRightChanged() { glyphCanvas.requestPaint(); }
            function onGlyphBottomLeftChanged() { glyphCanvas.requestPaint(); }
            function onGlyphBottomRightChanged() { glyphCanvas.requestPaint(); }
            function onLightToneChanged() { glyphCanvas.requestPaint(); }
            function onDarkStrokeChanged() { glyphCanvas.requestPaint(); }
            function onTlFillChanged() { glyphCanvas.requestPaint(); }
            function onBlFillChanged() { glyphCanvas.requestPaint(); }
            function onBrFillChanged() { glyphCanvas.requestPaint(); }
        }

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
}
