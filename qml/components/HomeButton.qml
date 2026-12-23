import QtQuick 2.12
import ".."
import "." as Components

Item {
    id: button
    width: Theme.px(32)
    height: Theme.py(28)
    property color backgroundColor: Theme.bgSecondary
    signal clicked()

    Accessible.role: Accessible.Button
    Accessible.name: "返回主页"
    Accessible.onPressAction: button.clicked()

    Rectangle {
        id: core
        anchors.centerIn: parent
        width: Theme.px(30)
        height: Math.max(Theme.py(24), button.height - 2)
        radius: height / 2
        color: touch.pressed ? Theme.withAlpha(Theme.primary, 0.22) : button.backgroundColor
        border.color: touch.pressed ? Theme.primary : Theme.border
        border.width: 1
        scale: touch.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

        Components.Glyph {
            anchors.centerIn: parent
            width: Theme.py(16)
            name: "home"
            ink: Theme.primaryLight
        }
    }

    MouseArea {
        id: touch
        anchors.fill: parent
        anchors.margins: -Theme.px(3)
        onClicked: button.clicked()
    }
}
