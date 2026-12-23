import QtQuick 2.12
import ".."

Item {
    id: loadingRoot
    width: parent ? parent.width : Theme.px(190)
    height: contentColumn.implicitHeight + Theme.py(20)
    visible: opacity > 0
    enabled: running
    opacity: running ? 1 : 0
    scale: running ? 1.0 : 0.94
    z: 50
    property bool running: false
    property string message: "加载中…"
    property bool cancelEnabled: true
    property string cancelText: "取消"
    signal cancelRequested()

    Behavior on opacity { NumberAnimation { duration: loadingRoot.running ? 150 : 120; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: loadingRoot.running ? 180 : 120; easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.px(16), Theme.px(180))
        height: parent.height
        radius: Theme.px(10)
        color: Theme.withAlpha(Theme.bgSecondary, 0.96)
        border.color: Theme.borderLight
    }
    Column {
        id: contentColumn
        anchors.centerIn: parent
        spacing: Theme.py(6)
        Glyph {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.px(22); name: "loader-circle"; ink: Theme.primaryLight
            spinning: loadingRoot.visible
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: loadingRoot.message
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
        }
        Action {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: loadingRoot.cancelEnabled
            label: loadingRoot.cancelText
            height: Theme.py(22); textSize: Theme.fontBody; flat: true
            onClicked: loadingRoot.cancelRequested()
        }
    }
}
