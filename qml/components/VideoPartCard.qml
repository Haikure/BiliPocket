import QtQuick 2.12
import ".."

Item {
    id: card
    width: Theme.cardWidth
    height: Theme.py(60)

    property int pNumber: 1
    property string partTitle: "分P标题"
    property string durationText: "00:00"
    property bool isCurrent: false

    signal clicked()

    Rectangle {
        id: background
        anchors.fill: parent
        radius: Theme.px(8)

        color: card.isCurrent ? Theme.detailAccentDark : Qt.rgba(1, 1, 1, 0.07)
        border.color: card.isCurrent ? Theme.detailAccent : (mouseArea.pressed ? Theme.detailAccent : "transparent")
        border.width: 1.5

        Behavior on color { ColorAnimation { duration: 150 } }
        Behavior on border.color { ColorAnimation { duration: 120 } }

        Column {
            anchors.fill: parent
            anchors.leftMargin: Theme.px(8)
            anchors.rightMargin: Theme.px(8)
            anchors.top: parent.top
            anchors.topMargin: Theme.py(7)
            spacing: Theme.py(3)

            Text {
                text: "P" + card.pNumber
                color: card.isCurrent ? "white" : Theme.detailAccentLight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontNormal
                font.bold: true
            }

            Text {
                width: parent.width
                text: card.partTitle
                color: card.isCurrent ? "white" : Theme.detailTextBright
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMedium
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
                lineHeight: 1.18
            }
        }

        Text {
            text: card.durationText
            color: card.isCurrent ? Qt.rgba(255,255,255,0.7) : Theme.detailTextSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: Theme.px(8)
            anchors.bottomMargin: Theme.py(5)
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            onClicked: card.clicked()
        }
    }
}
