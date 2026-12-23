import QtQuick 2.12
import ".."
import "." as Components

Rectangle {
    id: btn
    width: Theme.px(36)
    height: Theme.py(28)
    radius: height / 2
    color: btnArea.pressed
           ? Theme.withAlpha(Theme.primary, 0.18)
           : (active ? Theme.withAlpha(Theme.primary, 0.1) : "transparent")
    border.color: active ? Theme.withAlpha(Theme.primary, 0.32) : "transparent"
    border.width: 1
    scale: btnArea.pressed ? 0.92 : 1

    Behavior on color { ColorAnimation { duration: Theme.animFast } }
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

    property string icon: ""
    property string label: ""
    property string value: ""
    property bool active: false

    signal clicked()

    Row {
        anchors.centerIn: parent
        spacing: Theme.px(3)

        Components.Glyph {
            width: Theme.px(14)
            name: btn.icon
            ink: btn.active ? Theme.primaryLight : Theme.textTertiary
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: value.length > 0 ? value : label
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontTiny
            color: active ? Theme.primaryLight : Theme.textSecondary
            anchors.verticalCenter: parent.verticalCenter
            visible: text.length > 0
        }
    }

    MouseArea {
        id: btnArea
        anchors.fill: parent
        anchors.margins: -Theme.px(2)
        onClicked: btn.clicked()
    }
}
