pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "ClockGlyphs.js" as ClockGlyphs

Item {
    id: root

    readonly property bool isVertical: Config.options.background.widgets.clock.pixel.orientation === "vertical"

    implicitWidth: isVertical ? 260 : 420
    implicitHeight: isVertical ? 290 : 150

    readonly property string glyphTopLeft: DateTime.digitH0
    readonly property string glyphTopRight: DateTime.digitH1
    readonly property string glyphBottomLeft: DateTime.digitM0
    readonly property string glyphBottomRight: DateTime.digitM1
    readonly property color tintSoft: Appearance.m3colors.m3primaryFixed
    readonly property color tintBold: Appearance.m3colors.m3primaryFixedDim

    StyledDropShadow {
        id: glyphShadow
        target: glyphCanvas
        visible: Config.options.background.widgets.enableShadows ?? false
    }

    Canvas {
        id: glyphCanvas
        anchors.fill: parent
        antialiasing: true

        function drawTile(ctx, glyph, x, y, w, h, fillColor, punchGap) {
            if (punchGap > 0) {
                ctx.globalCompositeOperation = "destination-out";
                ctx.lineWidth = punchGap * 2;
                ctx.lineJoin = "round";
                ctx.lineCap = "round";
                ctx.strokeStyle = "#000000";
                ctx.fillStyle = "#000000";
                ClockGlyphs.drawPixelDigit(ctx, glyph, x, y, w, h, false);
                ctx.stroke();
                ctx.fill();
            }
            ctx.globalCompositeOperation = "source-over";
            ctx.fillStyle = fillColor.toString();
            ClockGlyphs.drawPixelDigit(ctx, glyph, x, y, w, h, false);
            ctx.fill();
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.save();
            ctx.clearRect(0, 0, width, height);

            if (root.isVertical) {
                const dw = width * 0.58;
                const dh = height * 0.535;
                const gap = width * 0.029;
                drawTile(ctx, root.glyphTopLeft, 0, 0, dw, dh, root.tintSoft, 0);
                drawTile(ctx, root.glyphTopRight, width * 0.42, 0, dw, dh, root.tintBold, gap);
                drawTile(ctx, root.glyphBottomLeft, width * 0.015, height * 0.465, dw, dh, root.tintBold, gap);
                drawTile(ctx, root.glyphBottomRight, width * 0.42, height * 0.465, dw, dh, root.tintSoft, gap);
            } else {
                const dh = height * 0.86;
                const dw = dh * 0.82;
                const y0 = (height - dh) / 2;
                const gap = dh * 0.055;
                drawTile(ctx, root.glyphTopLeft, 0, y0, dw, dh, root.tintSoft, 0);
                drawTile(ctx, root.glyphTopRight, dw * 0.72, y0, dw, dh, root.tintBold, gap);
                drawTile(ctx, root.glyphBottomLeft, width - dw * 1.72, y0, dw, dh, root.tintBold, 0);
                drawTile(ctx, root.glyphBottomRight, width - dw, y0, dw, dh, root.tintSoft, gap);

                const dotR = dh * 0.10;
                const cx = width / 2;
                ctx.globalCompositeOperation = "source-over";
                ctx.fillStyle = root.tintBold.toString();
                ctx.beginPath();
                ctx.arc(cx, height / 2 - dotR * 1.65, dotR, 0, Math.PI * 2);
                ctx.arc(cx, height / 2 + dotR * 1.65, dotR, 0, Math.PI * 2);
                ctx.fill();
            }
            ctx.restore();
        }

        Connections {
            target: root
            function onGlyphTopLeftChanged() { glyphCanvas.requestPaint(); }
            function onGlyphTopRightChanged() { glyphCanvas.requestPaint(); }
            function onGlyphBottomLeftChanged() { glyphCanvas.requestPaint(); }
            function onGlyphBottomRightChanged() { glyphCanvas.requestPaint(); }
            function onIsVerticalChanged() { glyphCanvas.requestPaint(); }
            function onTintSoftChanged() { glyphCanvas.requestPaint(); }
            function onTintBoldChanged() { glyphCanvas.requestPaint(); }
        }

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
}
