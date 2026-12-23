import QtQuick 2.12
import ".."

Rectangle {
    id: control
    property string label: ""
    property string description: ""
    property var checked: false
    signal toggled(bool value)

    height: description.length ? Theme.py(50) : Theme.py(36)
    radius: Theme.px(9)
    color: hit.pressed ? Theme.bgCardHover : Theme.bgSecondary
    border.color: Theme.border
    Behavior on color { ColorAnimation { duration: 95 } }

    Column {
        anchors.left: parent.left; anchors.leftMargin: Theme.px(10)
        anchors.right: switchTrack.left; anchors.rightMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.py(3)
        Text {
            width: parent.width
            text: control.label
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMedium
            elide: Text.ElideRight
        }
        Text {
            visible: control.description.length > 0
            width: parent.width
            text: control.description
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            elide: Text.ElideRight
        }
    }
    Rectangle {
        id: switchTrack
        anchors.right: parent.right; anchors.rightMargin: Theme.px(10)
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(38); height: Theme.py(22); radius: height / 2
        color: control.checked === true ? Theme.primary : Theme.bgTertiary
        border.color: control.checked === true ? Theme.accentLine : Theme.borderLight
        opacity: control.checked === undefined ? 0.45 : 1
        Behavior on color { ColorAnimation { duration: 140 } }
        Rectangle {
            readonly property int knobSize: Math.max(Theme.py(14), parent.height - Theme.py(6))
            readonly property int pad: Math.round((parent.height - knobSize) / 2)
            x: control.checked === true ? parent.width - knobSize - pad : pad
            y: pad; width: knobSize; height: knobSize; radius: knobSize / 2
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
