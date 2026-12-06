// WINTER: a snowman's face, stick arms, buttons and hat, painted once when the snowman forms (and again
// only if the theme's colours or the skin's hat change). The hat comes from the skin: Season.look.hat,
// set per skin in the pack's manifest variants or a skin's own skin.json seasons.winter.hat:
//   plain      a top hat with a band in the theme's colour (the default; _template)
//   alchemist  a tall, slightly bent cone with a crescent and a star (ALCHEMOS)
//   tech       a visor cap with a glowing band and an antenna light (LEGACY)
// cx = the snowman's centre line, ys = [base, middle, head] centres, rs = their radii (canvas coordinates).
// tilt (0..1, melting): the hat tips over to one side and slides down the head (repainted once per change).
import QtQuick
import "../.."

Canvas {
    id: deco
    property real cx: 0
    property var ys: [0, 0, 0]
    property var rs: [1, 1, 1]
    property string hat: "plain"
    property real tilt: 0
    readonly property color main: Theme.primary
    readonly property color accent: Theme.secondary
    readonly property color dark: Theme.bg
    renderStrategy: Canvas.Cooperative
    onHatChanged: requestPaint()
    onMainChanged: requestPaint()
    onAccentChanged: requestPaint()
    onRsChanged: requestPaint()
    onTiltChanged: requestPaint()
    Component.onCompleted: requestPaint()

    function mixed(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1); }

    onPaint: {
        const g = getContext("2d");
        g.reset();
        const x = cx, y1 = ys[1], r1 = rs[1], y2 = ys[2], r2 = rs[2];
        // stick arms from the middle ball, each with a twig
        g.strokeStyle = "#5b3a1e";
        g.lineCap = "round";
        g.lineWidth = Math.max(1.6, r1 * 0.09);
        for (const s of [-1, 1]) {
            const x0 = x + s * r1 * 0.85, y0 = y1 - r1 * 0.25;
            const x1 = x + s * r1 * 2.25, yA = y1 - r1 * (s < 0 ? 0.95 : 0.7);
            g.beginPath(); g.moveTo(x0, y0); g.lineTo(x1, yA); g.stroke();
            const tx = x0 + (x1 - x0) * 0.7, ty = y0 + (yA - y0) * 0.7;
            g.beginPath(); g.moveTo(tx, ty); g.lineTo(tx + s * r1 * 0.25, ty - r1 * 0.38); g.stroke();
        }
        // buttons
        g.fillStyle = "#26282c";
        for (const k of [-0.35, 0.12]) { g.beginPath(); g.arc(x, y1 + r1 * k, Math.max(1.2, r1 * 0.075), 0, Math.PI * 2); g.fill(); }
        // eyes, a carrot nose, a smile of coal
        for (const s of [-1, 1]) { g.beginPath(); g.arc(x + s * r2 * 0.32, y2 - r2 * 0.2, Math.max(1.1, r2 * 0.09), 0, Math.PI * 2); g.fill(); }
        g.fillStyle = "#f08a24";
        g.beginPath(); g.moveTo(x - r2 * 0.05, y2 - r2 * 0.06); g.lineTo(x + r2 * 0.78, y2 + r2 * 0.1); g.lineTo(x - r2 * 0.02, y2 + r2 * 0.12); g.closePath(); g.fill();
        g.fillStyle = "#26282c";
        for (let i = -2; i <= 2; i++) {
            const a = Math.PI / 2 + i * 0.32;
            g.beginPath(); g.arc(x + Math.cos(a) * r2 * 0.5 - r2 * 0.05, y2 + Math.sin(a) * r2 * 0.42 - r2 * 0.02, Math.max(0.8, r2 * 0.055), 0, Math.PI * 2); g.fill();
        }
        // the hat (tipped and slid down the head's side while it melts)
        const top = y2 - r2 * 0.78;
        g.save();
        if (tilt > 0) {
            g.translate(x + r2 * 0.55 * tilt, top + r2 * 0.3 * tilt);
            g.rotate(tilt * 0.6);
            g.translate(-x, -top);
        }
        if (hat === "alchemist") {
            const body = mixed(dark, accent, 0.28), trim = accent;
            g.fillStyle = body;
            g.beginPath(); g.ellipse(x - r2 * 1.05, top - r2 * 0.14, r2 * 2.1, r2 * 0.32); g.fill();          // brim
            g.beginPath();
            g.moveTo(x - r2 * 0.68, top); g.lineTo(x + r2 * 0.68, top);
            g.quadraticCurveTo(x + r2 * 0.5, top - r2 * 1.4, x + r2 * 0.95, top - r2 * 2.25);                // the bent tip
            g.quadraticCurveTo(x - r2 * 0.05, top - r2 * 1.55, x - r2 * 0.68, top);
            g.closePath(); g.fill();
            g.fillStyle = trim;                                                                                // crescent and star
            g.beginPath(); g.arc(x - r2 * 0.12, top - r2 * 0.75, r2 * 0.2, 0, Math.PI * 2); g.fill();
            g.fillStyle = body;
            g.beginPath(); g.arc(x - r2 * 0.04, top - r2 * 0.8, r2 * 0.17, 0, Math.PI * 2); g.fill();
            g.fillStyle = trim;
            const sx = x + r2 * 0.25, sy = top - r2 * 1.25, so = r2 * 0.16, si = so * 0.42;
            g.beginPath();
            for (let i = 0; i < 10; i++) { const a = -Math.PI / 2 + i * Math.PI / 5, rr = i % 2 ? si : so; g.lineTo(sx + Math.cos(a) * rr, sy + Math.sin(a) * rr); }
            g.closePath(); g.fill();
            g.strokeStyle = trim; g.lineWidth = Math.max(1, r2 * 0.06);
            g.beginPath(); g.moveTo(x - r2 * 0.66, top - r2 * 0.12); g.lineTo(x + r2 * 0.66, top - r2 * 0.12); g.stroke();   // band
        } else if (hat === "tech") {
            const metal = mixed(dark, "#8a96a8", 0.55);
            g.fillStyle = metal;
            g.beginPath(); g.arc(x, y2 - r2 * 0.15, r2 * 1.04, Math.PI * 1.08, Math.PI * 1.92); g.closePath(); g.fill();   // cap
            g.strokeStyle = main; g.lineWidth = Math.max(1.5, r2 * 0.12);                                                     // glowing band
            g.beginPath(); g.arc(x, y2 - r2 * 0.15, r2 * 0.98, Math.PI * 1.1, Math.PI * 1.9); g.stroke();
            g.fillStyle = Qt.rgba(main.r, main.g, main.b, 0.35);                                                              // visor
            g.beginPath(); g.ellipse(x - r2 * 0.75, y2 - r2 * 0.42, r2 * 1.5, r2 * 0.36); g.fill();
            g.strokeStyle = metal; g.lineWidth = Math.max(1, r2 * 0.06);                                                       // antenna
            g.beginPath(); g.moveTo(x + r2 * 0.35, y2 - r2 * 1.05); g.lineTo(x + r2 * 0.55, y2 - r2 * 1.75); g.stroke();
            g.fillStyle = main;
            g.beginPath(); g.arc(x + r2 * 0.55, y2 - r2 * 1.8, Math.max(1.5, r2 * 0.12), 0, Math.PI * 2); g.fill();
        } else {
            g.fillStyle = "#1d1f24";
            g.fillRect(x - r2 * 0.85, top - r2 * 0.1, r2 * 1.7, r2 * 0.16);                                   // brim
            g.fillRect(x - r2 * 0.55, top - r2 * 1.15, r2 * 1.1, r2 * 1.08);                                  // crown
            g.fillStyle = main;
            g.fillRect(x - r2 * 0.55, top - r2 * 0.36, r2 * 1.1, r2 * 0.2);                                   // band
        }
        g.restore();
    }
}
