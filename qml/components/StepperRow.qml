import QtQuick 2.12
import ".."

Rectangle {
    id: control
    property string label: ""
    property string valueText: ""
    property int valueWidth: 30
    signal decreased()
    signal increased()

    height: 36
    radius: 9
    color: Theme.bgSecondary
    border.color: Theme.border

    Text {
        anchors.left: parent.left; anchors.leftMargin: 10
        anchors.right: buttons.left; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: control.label
        color: Theme.textPrimary
        font.family: Theme.fontFamily
        font.pixelSize: 11
        elide: Text.ElideRight
    }
    Row {
        id: buttons
        anchors.right: parent.right; anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        Action {
            width: 28; height: 28
            icon: "minus"
            iconSize: 14
            flat: true
            Accessible.name: control.label + "减少"
            onClicked: control.decreased()
        }
        Text {
            width: control.valueWidth; height: 28
            text: control.valueText
            color: Theme.primaryLight
            font.family: Theme.fontFamily
            font.pixelSize: 11
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        Action {
            width: 28; height: 28
            icon: "plus"
            iconSize: 14
            flat: true
            Accessible.name: control.label + "增加"
            onClicked: control.increased()
        }
    }
}
