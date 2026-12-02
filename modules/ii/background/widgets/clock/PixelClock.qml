pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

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

        function drawDigitPath(ctx, d, x, y, w, h) {
            const sx = w / 100.0;
            const sy = h / 100.0;
            function mx(px) { return x + px * sx; }
            function my(py) { return y + py * sy; }
            // Counter-clockwise rounded rect so non-zero winding always cuts out the inner counter
            function rrectCCW(rx, ry, rw, rh, rad) {
                const x0 = mx(rx), y0 = my(ry), x1 = mx(rx + rw), y1 = my(ry + rh);
                const r = Math.min(rad * sx, rad * sy, (x1 - x0) / 2, (y1 - y0) / 2);
                ctx.moveTo(x0 + r, y0);
                ctx.quadraticCurveTo(x0, y0, x0, y0 + r);
                ctx.lineTo(x0, y1 - r);
                ctx.quadraticCurveTo(x0, y1, x0 + r, y1);
                ctx.lineTo(x1 - r, y1);
                ctx.quadraticCurveTo(x1, y1, x1, y1 - r);
                ctx.lineTo(x1, y0 + r);
                ctx.quadraticCurveTo(x1, y0, x1 - r, y0);
                ctx.closePath();
            }

            ctx.beginPath();
            switch (d) {
            case "0":
                ctx.moveTo(mx(50), my(2));
                ctx.bezierCurveTo(mx(80), my(2), mx(97), my(20), mx(97), my(50));
                ctx.bezierCurveTo(mx(97), my(80), mx(80), my(98), mx(50), my(98));
                ctx.bezierCurveTo(mx(20), my(98), mx(3), my(80), mx(3), my(50));
                ctx.bezierCurveTo(mx(3), my(20), mx(20), my(2), mx(50), my(2));
                ctx.closePath();
                rrectCCW(41, 31, 18, 38, 9);
                break;
            case "1":
                ctx.moveTo(mx(42), my(3));
                ctx.lineTo(mx(74), my(3));
                ctx.lineTo(mx(74), my(74));
                ctx.lineTo(mx(90), my(74));
                ctx.lineTo(mx(90), my(98));
                ctx.lineTo(mx(14), my(98));
                ctx.lineTo(mx(14), my(74));
                ctx.lineTo(mx(36), my(74));
                ctx.lineTo(mx(36), my(34));
                ctx.lineTo(mx(16), my(43));
                ctx.lineTo(mx(10), my(21));
                ctx.closePath();
                break;
            case "2":
                ctx.moveTo(mx(51), my(2));
                ctx.bezierCurveTo(mx(81), my(2), mx(95), my(16), mx(95), my(35));
                ctx.bezierCurveTo(mx(95), my(50), mx(83), my(60), mx(56), my(73));
                ctx.lineTo(mx(96), my(73));
                ctx.lineTo(mx(96), my(98));
                ctx.lineTo(mx(5), my(98));
                ctx.lineTo(mx(5), my(75));
                ctx.bezierCurveTo(mx(22), my(61), mx(40), my(51), mx(49), my(44));
                ctx.bezierCurveTo(mx(56), my(39), mx(57), my(32), mx(50), my(32));
                ctx.bezierCurveTo(mx(43), my(32), mx(39), my(37), mx(35), my(43));
                ctx.lineTo(mx(9), my(26));
                ctx.bezierCurveTo(mx(16), my(10), mx(32), my(2), mx(51), my(2));
                ctx.closePath();
                break;
            case "3":
                ctx.moveTo(mx(51), my(2));
                ctx.bezierCurveTo(mx(80), my(2), mx(94), my(15), mx(94), my(30));
                ctx.bezierCurveTo(mx(94), my(40), mx(87), my(47), mx(77), my(50));
                ctx.bezierCurveTo(mx(89), my(53), mx(97), my(61), mx(97), my(73));
                ctx.bezierCurveTo(mx(97), my(88), mx(80), my(98), mx(51), my(98));
                ctx.bezierCurveTo(mx(26), my(98), mx(11), my(89), mx(6), my(77));
                ctx.lineTo(mx(34), my(67));
                ctx.bezierCurveTo(mx(38), my(73), mx(43), my(75), mx(50), my(75));
                ctx.bezierCurveTo(mx(57), my(75), mx(61), my(72), mx(61), my(67));
                ctx.bezierCurveTo(mx(61), my(62), mx(56), my(60), mx(46), my(60));
                ctx.lineTo(mx(24), my(60));
                ctx.lineTo(mx(24), my(40));
                ctx.lineTo(mx(45), my(40));
                ctx.bezierCurveTo(mx(54), my(40), mx(59), my(38), mx(59), my(33));
                ctx.bezierCurveTo(mx(59), my(29), mx(55), my(26), mx(49), my(26));
                ctx.bezierCurveTo(mx(43), my(26), mx(38), my(28), mx(35), my(34));
                ctx.lineTo(mx(9), my(23));
                ctx.bezierCurveTo(mx(15), my(10), mx(31), my(2), mx(51), my(2));
                ctx.closePath();
                break;
            case "4":
                ctx.moveTo(mx(44), my(2));
                ctx.lineTo(mx(79), my(2));
                ctx.lineTo(mx(79), my(63));
                ctx.lineTo(mx(97), my(63));
                ctx.lineTo(mx(97), my(86));
                ctx.lineTo(mx(79), my(86));
                ctx.lineTo(mx(79), my(98));
                ctx.lineTo(mx(49), my(98));
                ctx.lineTo(mx(49), my(86));
                ctx.lineTo(mx(3), my(86));
                ctx.lineTo(mx(3), my(68));
                ctx.closePath();
                ctx.moveTo(mx(49), my(40));
                ctx.lineTo(mx(31), my(63));
                ctx.lineTo(mx(49), my(63));
                ctx.closePath();
                break;
            case "5":
                ctx.moveTo(mx(14), my(3));
                ctx.lineTo(mx(89), my(3));
                ctx.lineTo(mx(89), my(27));
                ctx.lineTo(mx(41), my(27));
                ctx.lineTo(mx(40), my(37));
                ctx.bezierCurveTo(mx(45), my(35), mx(51), my(34), mx(57), my(34));
                ctx.bezierCurveTo(mx(82), my(34), mx(96), my(48), mx(96), my(66));
                ctx.bezierCurveTo(mx(96), my(86), mx(79), my(98), mx(51), my(98));
                ctx.bezierCurveTo(mx(26), my(98), mx(11), my(89), mx(6), my(76));
                ctx.lineTo(mx(34), my(66));
                ctx.bezierCurveTo(mx(38), my(72), mx(43), my(75), mx(51), my(75));
                ctx.bezierCurveTo(mx(58), my(75), mx(62), my(71), mx(62), my(65));
                ctx.bezierCurveTo(mx(62), my(59), mx(57), my(56), mx(48), my(56));
                ctx.bezierCurveTo(mx(40), my(56), mx(35), my(57), mx(31), my(60));
                ctx.lineTo(mx(11), my(53));
                ctx.closePath();
                break;
            case "6":
                ctx.moveTo(mx(54), my(2));
                ctx.bezierCurveTo(mx(71), my(2), mx(83), my(8), mx(90), my(19));
                ctx.lineTo(mx(63), my(33));
                ctx.bezierCurveTo(mx(60), my(28), mx(55), my(25), mx(49), my(25));
                ctx.bezierCurveTo(mx(40), my(25), mx(35), my(31), mx(34), my(41));
                ctx.bezierCurveTo(mx(40), my(37), mx(48), my(35), mx(57), my(35));
                ctx.bezierCurveTo(mx(82), my(35), mx(96), my(49), mx(96), my(67));
                ctx.bezierCurveTo(mx(96), my(86), mx(79), my(98), mx(50), my(98));
                ctx.bezierCurveTo(mx(19), my(98), mx(4), my(80), mx(4), my(51));
                ctx.bezierCurveTo(mx(4), my(20), mx(21), my(2), mx(54), my(2));
                ctx.closePath();
                rrectCCW(41, 56, 18, 22, 9);
                break;
            case "7":
                ctx.moveTo(mx(6), my(3));
                ctx.lineTo(mx(94), my(3));
                ctx.lineTo(mx(94), my(26));
                ctx.bezierCurveTo(mx(74), my(52), mx(61), my(76), mx(56), my(98));
                ctx.lineTo(mx(22), my(98));
                ctx.bezierCurveTo(mx(28), my(72), mx(41), my(48), mx(58), my(28));
                ctx.lineTo(mx(6), my(28));
                ctx.closePath();
                break;
            case "8":
                ctx.moveTo(mx(50), my(2));
                ctx.bezierCurveTo(mx(78), my(2), mx(92), my(14), mx(92), my(29));
                ctx.bezierCurveTo(mx(92), my(39), mx(86), my(45), mx(78), my(49));
                ctx.bezierCurveTo(mx(89), my(53), mx(96), my(61), mx(96), my(73));
                ctx.bezierCurveTo(mx(96), my(88), mx(79), my(98), mx(50), my(98));
                ctx.bezierCurveTo(mx(21), my(98), mx(4), my(88), mx(4), my(73));
                ctx.bezierCurveTo(mx(4), my(61), mx(11), my(53), mx(22), my(49));
                ctx.bezierCurveTo(mx(14), my(45), mx(8), my(39), mx(8), my(29));
                ctx.bezierCurveTo(mx(8), my(14), mx(22), my(2), mx(50), my(2));
                ctx.closePath();
                rrectCCW(42, 20, 16, 20, 8);
                rrectCCW(41, 57, 18, 23, 9);
                break;
            case "9":
                ctx.moveTo(mx(46), my(98));
                ctx.bezierCurveTo(mx(29), my(98), mx(17), my(92), mx(10), my(81));
                ctx.lineTo(mx(37), my(67));
                ctx.bezierCurveTo(mx(40), my(72), mx(45), my(75), mx(51), my(75));
                ctx.bezierCurveTo(mx(60), my(75), mx(65), my(69), mx(66), my(59));
                ctx.bezierCurveTo(mx(60), my(63), mx(52), my(65), mx(43), my(65));
                ctx.bezierCurveTo(mx(18), my(65), mx(4), my(51), mx(4), my(33));
                ctx.bezierCurveTo(mx(4), my(14), mx(21), my(2), mx(50), my(2));
                ctx.bezierCurveTo(mx(81), my(2), mx(96), my(20), mx(96), my(49));
                ctx.bezierCurveTo(mx(96), my(80), mx(79), my(98), mx(46), my(98));
                ctx.closePath();
                rrectCCW(41, 22, 18, 22, 9);
                break;
            }
        }

        function drawTile(ctx, glyph, x, y, w, h, fillColor, punchGap) {
            if (punchGap > 0) {
                ctx.globalCompositeOperation = "destination-out";
                ctx.lineWidth = punchGap * 2;
                ctx.lineJoin = "round";
                ctx.lineCap = "round";
                ctx.strokeStyle = "#000000";
                ctx.fillStyle = "#000000";
                drawDigitPath(ctx, glyph, x, y, w, h);
                ctx.stroke();
                ctx.fill();
            }
            ctx.globalCompositeOperation = "source-over";
            ctx.fillStyle = fillColor.toString();
            drawDigitPath(ctx, glyph, x, y, w, h);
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
