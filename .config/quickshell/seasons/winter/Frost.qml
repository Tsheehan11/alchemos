// WINTER: frost on the bar and the HUD panels (through SeasonFrost.qml in Bar / HudFrame). A cold
// gradient creeping in from the edges and a rime of small crystals along the top edge: drawn once per
// size, never animated. engraved skins (ALCHEMOS) get it paler and finer; holo (LEGACY) in the
// look's frost colour.
import QtQuick
import "../.."

Item {
    id: fr
    property string edge: "panel"
    readonly property color ice: Season.color("frost", "#dbe9ff")
    readonly property color rime: Season.color("rime", "#ffffff")
    readonly property real depth: Season.param("frostDepth", 6)
    readonly property bool fine: Season.look.frostStyle === "engraved"
    readonly property real strength: fine ? 0.22 : 0.3

    function c(a) { return Qt.rgba(ice.r, ice.g, ice.b, a); }

    // static: flattened into one texture, so a host that redraws every frame (graphs, the visualizer) draws
    // one quad for it instead of five items
    layer.enabled: true

    // panel: all four inner edges, the top one deepest (frost gathers where the cold air sits)
    Rectangle {
        visible: fr.edge === "panel"
        width: parent.width; height: fr.depth * 1.6
        gradient: Gradient { GradientStop { position: 0; color: fr.c(fr.strength) } GradientStop { position: 1; color: fr.c(0) } }
    }
    Rectangle {
        visible: fr.edge === "panel"
        anchors.bottom: parent.bottom
        width: parent.width; height: fr.depth * 0.7
        gradient: Gradient { GradientStop { position: 0; color: fr.c(0) } GradientStop { position: 1; color: fr.c(fr.strength * 0.6) } }
    }
    Rectangle {
        visible: fr.edge === "panel"
        width: fr.depth * 0.8; height: parent.height
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: fr.c(fr.strength * 0.7) } GradientStop { position: 1; color: fr.c(0) } }
    }
    Rectangle {
        visible: fr.edge === "panel"
        anchors.right: parent.right
        width: fr.depth * 0.8; height: parent.height
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: fr.c(0) } GradientStop { position: 1; color: fr.c(fr.strength * 0.7) } }
    }
    // bar: frost along its lower edge, the side that meets the desktop
    Rectangle {
        visible: fr.edge === "bar"
        anchors.bottom: parent.bottom
        width: parent.width; height: fr.depth
        gradient: Gradient { GradientStop { position: 0; color: fr.c(0) } GradientStop { position: 1; color: fr.c(fr.strength * 0.8) } }
    }

    // rime: small crystals (a stem and two short arms), seeded by position so it's the same every paint
    Canvas {
        id: crystals
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections { target: fr; function onIceChanged() { crystals.requestPaint(); } function onEdgeChanged() { crystals.requestPaint(); } }
        onPaint: {
            const g = getContext("2d");
            g.reset();
            if (width < 20) return;
            const rnd = i => { const v = Math.sin(i * 91.7 + width * 0.013) * 43758.5453; return v - Math.floor(v); };
            const bar = fr.edge === "bar";
            const y0 = bar ? height : 0, dir = bar ? -1 : 1;
            g.strokeStyle = Qt.rgba(fr.rime.r, fr.rime.g, fr.rime.b, fr.fine ? 0.35 : 0.5);
            g.lineWidth = fr.fine ? 0.7 : 0.9;
            const step = fr.fine ? 14 : 11;
            for (let i = 0, x = 4; x < width - 4; i++, x += step * (0.6 + rnd(i) * 0.8)) {
                const L = (fr.fine ? 2 : 2.5) + rnd(i + 0.5) * (fr.fine ? 3 : 4);
                const lean = (rnd(i + 0.7) - 0.5) * 1.2;
                g.beginPath();
                g.moveTo(x, y0); g.lineTo(x + lean * L, y0 + dir * L);
                const mx = x + lean * L * 0.55, my = y0 + dir * L * 0.55;
                g.moveTo(mx, my); g.lineTo(mx - L * 0.35, my + dir * L * 0.2);
                g.moveTo(mx, my); g.lineTo(mx + L * 0.35, my + dir * L * 0.2);
                g.stroke();
            }
        }
    }
}
