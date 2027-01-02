// A small metal stud (engraved toggles and sliders): a domed disc in `metal`, its rim in shadow, a rivet dimple.
import QtQuick

Rectangle {
    id: m
    property color metal: Theme.primary
    width: 18; height: 18; radius: width / 2
    border.color: Style.painted ? m.metal : Qt.rgba(0, 0, 0, 0.6)
    border.width: Style.painted ? 2 : 1
    gradient: Gradient {
        GradientStop { position: 0; color: Style.painted ? "#fffdf8" : Theme.mix(m.metal, "#ffffff", 0.45) }
        GradientStop { position: 0.55; color: Style.painted ? "#fffdf8" : m.metal }
        GradientStop { position: 1; color: Style.painted ? Theme.mix("#fffdf8", m.metal, 0.25) : Theme.mix(m.metal, "#000000", 0.45) }
    }
    Rectangle { anchors.centerIn: parent; width: 5; height: 5; radius: 3; color: Style.painted ? m.metal : Qt.rgba(0, 0, 0, 0.3) }
}
