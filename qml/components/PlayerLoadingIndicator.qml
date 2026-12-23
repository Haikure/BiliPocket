import QtQuick 2.12
import ".."

Item {
    id: indicator
    objectName: "playerLoadingIndicator"

    property bool active: false
    property string message: ""
    property real progress: -1
    property real downloadSpeed: -1
    property bool cancelEnabled: false
    property color accentColor: Theme.primaryLight
    property string fontFamily: "sans-serif"
    property bool revealed: false
    property string displayedMessage: ""
    readonly property bool progressAvailable: isFinite(progress) && progress >= 0
    readonly property int percentage: Math.round(Math.max(0, Math.min(1, progress)) * 100)

    signal cancelRequested()

    width: Theme.px(152)
    implicitHeight: content.implicitHeight
    height: implicitHeight
    visible: opacity > 0
    opacity: revealed ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 120 } }

    function formatSpeed(bytesPerSecond) {
        if (!isFinite(bytesPerSecond) || bytesPerSecond < 0) return ""
        if (bytesPerSecond === 0) return "0 KB/s"
        return bytesPerSecond >= 1024 * 1024
                ? (bytesPerSecond / (1024 * 1024)).toFixed(1) + " MB/s"
                : (bytesPerSecond / 1024).toFixed(1) + " KB/s"
    }

    function updateVisibility() {
        if (active) {
            if (!revealed && !revealTimer.running) revealTimer.start()
        } else {
            revealTimer.stop()
            revealed = false
        }
    }

    onActiveChanged: updateVisibility()
    onMessageChanged: if (message.length) displayedMessage = message
    Component.onCompleted: {
        displayedMessage = message
        updateVisibility()
    }

    Timer {
        id: revealTimer
        interval: 300
        onTriggered: if (indicator.active) indicator.revealed = true
    }

    Column {
        id: content
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Theme.py(5)

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.px(6)

            Glyph {
                objectName: "loadingSpinner"
                width: Theme.px(18)
                name: "loader-circle"
                ink: indicator.accentColor
                spinning: indicator.visible && indicator.opacity > 0
            }

            Text {
                objectName: "loadingMessage"
                height: Theme.px(18)
                text: indicator.displayedMessage + (indicator.progressAvailable ? " " + indicator.percentage + "%" : "")
                textFormat: Text.PlainText
                color: "#f4f6f8"
                font.family: indicator.fontFamily
                font.pixelSize: Theme.sp(12)
                verticalAlignment: Text.AlignVCenter
                style: Text.Outline
                styleColor: "#c0000000"
            }
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.px(120)
            height: Math.max(3, Theme.py(3))
            radius: height / 2
            color: "#70000000"
            visible: indicator.progressAvailable

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, indicator.progress))
                height: parent.height
                radius: parent.radius
                color: indicator.accentColor
            }
        }

        Text {
            objectName: "loadingSpeed"
            anchors.horizontalCenter: parent.horizontalCenter
            text: indicator.formatSpeed(indicator.downloadSpeed)
            visible: text.length > 0
            color: "#e6eaf0"
            font.family: indicator.fontFamily
            font.pixelSize: Theme.fontMedium
            style: Text.Outline
            styleColor: "#c0000000"
        }

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.px(56)
            height: Theme.py(24)
            visible: indicator.cancelEnabled

            Text {
                anchors.centerIn: parent
                text: "取消"
                color: cancelArea.pressed ? indicator.accentColor : "#e6eaf0"
                font.family: indicator.fontFamily
                font.pixelSize: Theme.fontMedium
                style: Text.Outline
                styleColor: "#c0000000"
            }
            MouseArea {
                id: cancelArea
                objectName: "cancelLoadingArea"
                anchors.fill: parent
                enabled: indicator.active && indicator.cancelEnabled
                onClicked: indicator.cancelRequested()
            }
        }
    }
}
