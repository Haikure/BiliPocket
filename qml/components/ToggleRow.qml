import QtQuick 2.12
import ".."

Rectangle {
    id: control
    property string label: ""
    property string description: ""
    property var checked: false
    signal toggled(bool value)

    height: description.length ? 50 : 36
    radius: 9
    color: hit.pressed ? Theme.bgCardHover : Theme.bgSecondary
    border.color: Theme.border
    Behavior on color { ColorAnimation { duration: 95 } }

    Column {
        anchors.left: parent.left; anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, parent.width - 74)
        spacing: 3
        Text {
            width: parent.width
            text: control.label
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: 11
            elide: Text.ElideRight
        }
        Text {
            visible: control.description.length > 0
            width: parent.width
            text: control.description
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: 9
            elide: Text.ElideRight
        }
    }
    Rectangle {
        anchors.right: parent.right; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: 38; height: 22; radius: 11
        color: control.checked === true ? Theme.primary : Theme.bgTertiary
        border.color: control.checked === true ? Theme.accentLine : Theme.borderLight
        opacity: control.checked === undefined ? 0.45 : 1
        Behavior on color { ColorAnimation { duration: 140 } }
        Rectangle {
            x: control.checked === true ? 19 : 3
            y: 3; width: 16; height: 16; radius: 8
            color: control.checked === true ? Theme.bright : Theme.textSecondary
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }
    }
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.checked: checked === true
    Accessible.onToggleAction: control.toggled(control.checked !== true)
    MouseArea { id: hit; anchors.fill: parent; onClicked: control.toggled(control.checked !== true) }
}
