.pragma library

function drawPixelDigit(ctx, d, x, y, w, h, narrowOne) {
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
        if (narrowOne) {
            ctx.moveTo(mx(42), my(3));
            ctx.lineTo(mx(78), my(3));
            ctx.lineTo(mx(78), my(98));
            ctx.lineTo(mx(40), my(98));
            ctx.lineTo(mx(40), my(35));
            ctx.lineTo(mx(16), my(45));
            ctx.lineTo(mx(9), my(22));
            ctx.closePath();
        } else {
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
        }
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
        rrectCCW(40, 55, 20, 24, 10);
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
        rrectCCW(40, 21, 20, 24, 10);
        break;
    }
}

function drawBubbleDigit(ctx, d, x, y, w, h, fillColor, strokeColor, lineWidth) {
    const sx = w / 100.0;
    const sy = h / 100.0;
    function mx(px) { return x + px * sx; }
    function my(py) { return y + py * sy; }

    ctx.beginPath();
    switch (d) {
    case "0":
        ctx.moveTo(mx(50), my(4));
        ctx.bezierCurveTo(mx(84), my(4), mx(95), my(24), mx(95), my(50));
        ctx.bezierCurveTo(mx(95), my(77), mx(83), my(96), mx(50), my(96));
        ctx.bezierCurveTo(mx(17), my(96), mx(5), my(77), mx(5), my(50));
        ctx.bezierCurveTo(mx(5), my(24), mx(16), my(4), mx(50), my(4));
        ctx.closePath();
        break;
    case "1":
        ctx.moveTo(mx(56), my(4));
        ctx.bezierCurveTo(mx(71), my(4), mx(78), my(11), mx(78), my(24));
        ctx.lineTo(mx(78), my(73));
        ctx.bezierCurveTo(mx(88), my(74), mx(93), my(80), mx(93), my(86));
        ctx.bezierCurveTo(mx(93), my(93), mx(86), my(96), mx(74), my(96));
        ctx.lineTo(mx(26), my(96));
        ctx.bezierCurveTo(mx(14), my(96), mx(9), my(91), mx(9), my(85));
        ctx.bezierCurveTo(mx(9), my(78), mx(16), my(73), mx(32), my(73));
        ctx.lineTo(mx(32), my(36));
        ctx.bezierCurveTo(mx(22), my(41), mx(12), my(38), mx(10), my(29));
        ctx.bezierCurveTo(mx(8), my(20), mx(15), my(14), mx(28), my(9));
        ctx.bezierCurveTo(mx(39), my(5), mx(46), my(4), mx(56), my(4));
        ctx.closePath();
        break;
    case "2":
        ctx.moveTo(mx(52), my(4));
        ctx.bezierCurveTo(mx(81), my(4), mx(93), my(18), mx(93), my(35));
        ctx.bezierCurveTo(mx(93), my(52), mx(78), my(62), mx(56), my(71));
        ctx.bezierCurveTo(mx(76), my(71), mx(94), my(72), mx(94), my(84));
        ctx.bezierCurveTo(mx(94), my(93), mx(84), my(96), mx(68), my(96));
        ctx.lineTo(mx(24), my(96));
        ctx.bezierCurveTo(mx(10), my(96), mx(6), my(89), mx(6), my(80));
        ctx.bezierCurveTo(mx(6), my(70), mx(16), my(60), mx(35), my(47));
        ctx.bezierCurveTo(mx(42), my(42), mx(47), my(38), mx(47), my(35));
        ctx.bezierCurveTo(mx(47), my(31), mx(41), my(31), mx(35), my(34));
        ctx.bezierCurveTo(mx(24), my(39), mx(11), my(36), mx(9), my(26));
        ctx.bezierCurveTo(mx(7), my(14), mx(24), my(4), mx(52), my(4));
        ctx.closePath();
        break;
    case "3":
        ctx.moveTo(mx(52), my(4));
        ctx.bezierCurveTo(mx(81), my(4), mx(92), my(16), mx(92), my(30));
        ctx.bezierCurveTo(mx(92), my(40), mx(85), my(46), mx(76), my(49));
        ctx.bezierCurveTo(mx(88), my(53), mx(95), my(61), mx(95), my(73));
        ctx.bezierCurveTo(mx(95), my(88), mx(79), my(96), mx(50), my(96));
        ctx.bezierCurveTo(mx(20), my(96), mx(7), my(86), mx(7), my(75));
        ctx.bezierCurveTo(mx(7), my(66), mx(17), my(62), mx(29), my(65));
        ctx.bezierCurveTo(mx(38), my(68), mx(45), my(68), mx(51), my(65));
        ctx.bezierCurveTo(mx(54), my(63), mx(54), my(59), mx(47), my(59));
        ctx.lineTo(mx(34), my(59));
        ctx.bezierCurveTo(mx(22), my(59), mx(20), my(54), mx(20), my(49));
        ctx.bezierCurveTo(mx(20), my(44), mx(23), my(39), mx(34), my(39));
        ctx.lineTo(mx(46), my(39));
        ctx.bezierCurveTo(mx(52), my(39), mx(53), my(35), mx(49), my(32));
        ctx.bezierCurveTo(mx(43), my(29), mx(35), my(32), mx(27), my(33));
        ctx.bezierCurveTo(mx(16), my(34), mx(9), my(28), mx(10), my(19));
        ctx.bezierCurveTo(mx(12), my(9), mx(29), my(4), mx(52), my(4));
        ctx.closePath();
        break;
    case "4":
        ctx.moveTo(mx(58), my(4));
        ctx.bezierCurveTo(mx(72), my(4), mx(81), my(13), mx(81), my(28));
        ctx.lineTo(mx(81), my(58));
        ctx.bezierCurveTo(mx(91), my(58), mx(96), my(64), mx(96), my(71));
        ctx.bezierCurveTo(mx(96), my(78), mx(91), my(83), mx(81), my(83));
        ctx.bezierCurveTo(mx(81), my(92), mx(74), my(96), mx(64), my(96));
        ctx.bezierCurveTo(mx(53), my(96), mx(46), my(92), mx(46), my(83));
        ctx.lineTo(mx(23), my(83));
        ctx.bezierCurveTo(mx(10), my(83), mx(5), my(76), mx(5), my(64));
        ctx.bezierCurveTo(mx(5), my(54), mx(13), my(40), mx(32), my(17));
        ctx.bezierCurveTo(mx(41), my(6), mx(48), my(4), mx(58), my(4));
        ctx.closePath();
        break;
    case "5":
        ctx.moveTo(mx(24), my(4));
        ctx.lineTo(mx(78), my(4));
        ctx.bezierCurveTo(mx(89), my(4), mx(93), my(10), mx(93), my(17));
        ctx.bezierCurveTo(mx(93), my(24), mx(87), my(29), mx(75), my(29));
        ctx.lineTo(mx(46), my(29));
        ctx.lineTo(mx(45), my(36));
        ctx.bezierCurveTo(mx(51), my(34), mx(57), my(33), mx(63), my(33));
        ctx.bezierCurveTo(mx(83), my(33), mx(95), my(47), mx(95), my(65));
        ctx.bezierCurveTo(mx(95), my(84), mx(79), my(96), mx(51), my(96));
        ctx.bezierCurveTo(mx(23), my(96), mx(9), my(86), mx(9), my(74));
        ctx.bezierCurveTo(mx(9), my(66), mx(17), my(61), mx(28), my(64));
        ctx.bezierCurveTo(mx(37), my(67), mx(45), my(69), mx(51), my(67));
        ctx.bezierCurveTo(mx(56), my(65), mx(56), my(58), mx(48), my(58));
        ctx.bezierCurveTo(mx(38), my(58), mx(29), my(60), mx(21), my(57));
        ctx.bezierCurveTo(mx(12), my(53), mx(10), my(46), mx(12), my(34));
        ctx.lineTo(mx(14), my(16));
        ctx.bezierCurveTo(mx(15), my(8), mx(18), my(4), mx(24), my(4));
        ctx.closePath();
        break;
    case "6":
        ctx.moveTo(mx(54), my(4));
        ctx.bezierCurveTo(mx(73), my(4), mx(85), my(11), mx(87), my(21));
        ctx.bezierCurveTo(mx(89), my(30), mx(79), my(36), mx(69), my(34));
        ctx.bezierCurveTo(mx(57), my(31), mx(46), my(33), mx(43), my(40));
        ctx.bezierCurveTo(mx(50), my(36), mx(57), my(35), mx(65), my(36));
        ctx.bezierCurveTo(mx(85), my(38), mx(95), my(51), mx(95), my(67));
        ctx.bezierCurveTo(mx(95), my(85), mx(79), my(96), mx(50), my(96));
        ctx.bezierCurveTo(mx(20), my(96), mx(6), my(80), mx(6), my(52));
        ctx.bezierCurveTo(mx(6), my(22), mx(22), my(4), mx(54), my(4));
        ctx.closePath();
        break;
    case "7":
        ctx.moveTo(mx(18), my(4));
        ctx.lineTo(mx(80), my(4));
        ctx.bezierCurveTo(mx(92), my(4), mx(95), my(12), mx(92), my(22));
        ctx.bezierCurveTo(mx(84), my(46), mx(71), my(72), mx(61), my(88));
        ctx.bezierCurveTo(mx(55), my(96), mx(44), my(97), mx(36), my(94));
        ctx.bezierCurveTo(mx(26), my(90), mx(24), my(80), mx(30), my(68));
        ctx.bezierCurveTo(mx(37), my(54), mx(45), my(40), mx(52), my(29));
        ctx.lineTo(mx(20), my(29));
        ctx.bezierCurveTo(mx(10), my(29), mx(6), my(23), mx(6), my(16));
        ctx.bezierCurveTo(mx(6), my(9), mx(10), my(4), mx(18), my(4));
        ctx.closePath();
        break;
    case "8":
        ctx.moveTo(mx(50), my(4));
        ctx.bezierCurveTo(mx(77), my(4), mx(90), my(15), mx(90), my(29));
        ctx.bezierCurveTo(mx(90), my(38), mx(84), my(44), mx(77), my(48));
        ctx.bezierCurveTo(mx(88), my(53), mx(95), my(61), mx(95), my(73));
        ctx.bezierCurveTo(mx(95), my(87), mx(79), my(96), mx(50), my(96));
        ctx.bezierCurveTo(mx(21), my(96), mx(5), my(87), mx(5), my(73));
        ctx.bezierCurveTo(mx(5), my(61), mx(12), my(53), mx(23), my(48));
        ctx.bezierCurveTo(mx(16), my(44), mx(10), my(38), mx(10), my(29));
        ctx.bezierCurveTo(mx(10), my(15), mx(23), my(4), mx(50), my(4));
        ctx.closePath();
        break;
    case "9":
        ctx.moveTo(mx(46), my(96));
        ctx.bezierCurveTo(mx(27), my(96), mx(15), my(89), mx(13), my(79));
        ctx.bezierCurveTo(mx(11), my(70), mx(21), my(64), mx(31), my(66));
        ctx.bezierCurveTo(mx(43), my(69), mx(54), my(67), mx(57), my(60));
        ctx.bezierCurveTo(mx(50), my(64), mx(43), my(65), mx(35), my(64));
        ctx.bezierCurveTo(mx(15), my(62), mx(5), my(49), mx(5), my(33));
        ctx.bezierCurveTo(mx(5), my(15), mx(21), my(4), mx(50), my(4));
        ctx.bezierCurveTo(mx(80), my(4), mx(94), my(20), mx(94), my(48));
        ctx.bezierCurveTo(mx(94), my(78), mx(78), my(96), mx(46), my(96));
        ctx.closePath();
        break;
    default:
        return;
    }

    ctx.lineJoin = "round";
    ctx.lineCap = "round";
    ctx.lineWidth = lineWidth;
    ctx.strokeStyle = strokeColor.toString();
    ctx.fillStyle = fillColor.toString();
    ctx.stroke();
    ctx.fill();

    // Inner vertical pill slits match the stroke color on closed-bowl digits
    if (d === "0" || d === "4" || d === "6" || d === "8" || d === "9") {
        ctx.lineCap = "round";
        ctx.lineWidth = lineWidth * 0.65;
        ctx.strokeStyle = strokeColor.toString();
        ctx.beginPath();
        if (d === "0") {
            ctx.moveTo(mx(50), my(39));
            ctx.lineTo(mx(50), my(61));
        } else if (d === "4") {
            ctx.moveTo(mx(49), my(53));
            ctx.lineTo(mx(49), my(59));
        } else if (d === "6") {
            ctx.moveTo(mx(50), my(62));
            ctx.lineTo(mx(50), my(72));
        } else if (d === "8") {
            ctx.moveTo(mx(50), my(25));
            ctx.lineTo(mx(50), my(33));
            ctx.moveTo(mx(50), my(64));
            ctx.lineTo(mx(50), my(74));
        } else if (d === "9") {
            ctx.moveTo(mx(50), my(28));
            ctx.lineTo(mx(50), my(38));
        }
        ctx.stroke();
    }
}

function vibrantAccent(baseColor, fallbackColor) {
    const c = Qt.color(baseColor);
    const f = Qt.color(fallbackColor);
    const src = c.hslSaturation >= 0.05 ? c : f;
    const sat = src.hslSaturation >= 0.05 ? Math.max(0.58, src.hslSaturation) : src.hslSaturation;
    return Qt.hsla(src.hslHue, sat, 0.63, 1.0);
}
