// The cursor trail on one screen (Trail.qml): one filled shape, click-through, redrawn only while the cursor
// moves. Top layer, so the doors, pop-ups and a fullscreen window stay above it. shell.qml creates these only
// while the trail is switched on and the laptop is docked.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import "trail.js" as Stroke

PanelWindow {
    id: win
    required property var modelData
    screen: modelData

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "alchemos-trail"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    mask: Region {}
    color: "transparent"

    Binding { target: win.contentItem; property: "opacity"; value: Shot.hiding ? 0 : 1 }      // out of screenshots
    readonly property var poly: Trail.screen === modelData.name ? Stroke.outline(Trail.pts, Style.trail.width) : []
    Shape {
        anchors.fill: parent
        visible: win.poly.length > 3
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillRule: ShapePath.WindingFill
            fillColor: Qt.alpha(Theme.primary, Style.trail.opacity)
            PathPolyline { path: win.poly.length > 3 ? win.poly.map(p => Qt.point(p.x, p.y)) : [Qt.point(0, 0), Qt.point(0, 0)] }
        }
    }
}
