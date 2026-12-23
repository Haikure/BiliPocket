import QtQuick 2.12
import ".."

Rectangle {
    id: control
    property string label: ""
    property string valueText: ""
    property int valueWidth: Theme.px(30)
    signal decreased()
    signal increased()

    height: Theme.py(36)
    radius: Theme.px(9)
    color: Theme.bgSecondary
    border.color: Theme.border

    Text {
        anchors.left: parent.left; anchors.leftMargin: Theme.px(10)
        anchors.right: buttons.left; anchors.rightMargin: Theme.px(8)
        anchors.verticalCenter: parent.verticalCenter
        text: control.label
        color: Theme.textPrimary
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontMedium
        elide: Text.ElideRight
    }
    Row {
        id: buttons
        anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(4)
        Action {
            width: Theme.py(28); height: Theme.py(28)
            icon: "minus"
            iconSize: Theme.px(14)
            flat: true
            Accessible.name: control.label + "减少"
            onClicked: control.decreased()
        }
        Text {
            width: control.valueWidth; height: Theme.py(28)
            text: control.valueText
            color: Theme.primaryLight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMedium
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        Action {
            width: Theme.py(28); height: Theme.py(28)
            icon: "plus"
            iconSize: Theme.px(14)
            flat: true
            Accessible.name: control.label + "增加"
            onClicked: control.increased()
        }
    }
}
