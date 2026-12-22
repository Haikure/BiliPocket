import QtQuick 2.12
import ".."
import "." as Components

Item {
    id: button
    width: 32
    height: 28
    property color backgroundColor: Theme.bgSecondary
    signal clicked()

    Accessible.role: Accessible.Button
    Accessible.name: "返回主页"
    Accessible.onPressAction: button.clicked()

    Rectangle {
        id: core
        anchors.centerIn: parent
        width: 30
        height: 26
        radius: 13
        color: touch.pressed ? Theme.withAlpha(Theme.primary, 0.22) : button.backgroundColor
        border.color: touch.pressed ? Theme.primary : Theme.border
        border.width: 1
        scale: touch.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

        Components.Glyph {
            anchors.centerIn: parent
            width: 16
            name: "home"
            ink: Theme.primaryLight
        }
    }

    MouseArea {
        id: touch
        anchors.fill: parent
        anchors.margins: -3
        onClicked: button.clicked()
    }
}
