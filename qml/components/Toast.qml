import QtQuick 2.12
import BiliPlugin 1.0
import ".."

Rectangle {
    id: toast
    width: Math.min(Math.ceil(toastTextMetrics.advanceWidth) + Theme.px(24),
                    parent ? Math.max(0, parent.width - Theme.px(24)) : Theme.px(200))
    height: Theme.py(26)
    radius: Theme.px(8)
    color: Theme.withAlpha(Theme.bgSecondary, 0.96)
    border.color: Theme.borderLight
    border.width: 1
    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
    anchors.bottom: parent ? parent.bottom : undefined
    anchors.bottomMargin: Theme.py(10)
    visible: false
    opacity: 0
    z: 220
    scale: 0.94

    property real offsetY: Theme.py(6)
    transform: Translate { y: toast.offsetY }

    TextMetrics {
        id: toastTextMetrics
        font: toastText.font
        text: toastText.text
    }

    Text {
        id: toastText
        anchors.centerIn: parent
        color: Theme.bright
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontNormal
        text: ""
        elide: Text.ElideRight
        width: parent.width - Theme.px(18)
        horizontalAlignment: Text.AlignHCenter
    }

    // 消息队列（最多滞留 2 条）：正在显示时新消息入队，避免连续操作互相顶掉
    property var queue: []

    function display(message, duration) {
        // 先停掉上一条的淡出动画，否则其 onFinished 会立刻隐藏新 toast
        hideAnim.stop()
        toastText.text = message
        toast.visible = true
        showAnim.restart()
        hideTimer.interval = duration
        hideTimer.restart()
    }

    function show(message, duration) {
        if (!duration) duration = 2000
        if (toast.visible) {
            // 正在显示：入队等待；队列满则丢弃最旧的一条
            queue.push({message: message, duration: duration})
            if (queue.length > 2) queue.shift()
            return
        }
        display(message, duration)
    }

    ParallelAnimation {
        id: showAnim
        NumberAnimation {
            target: toast; property: "opacity"
            from: 0; to: 1; duration: 155
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: toast; property: "scale"
            from: 0.94; to: 1.0; duration: 185
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: toast; property: "offsetY"
            from: Theme.py(6); to: 0; duration: 185
            easing.type: Easing.OutCubic
        }
    }

    Timer {
        id: hideTimer
        onTriggered: hideAnim.start()
    }

    ParallelAnimation {
        id: hideAnim
        NumberAnimation {
            target: toast; property: "opacity"
            from: 1; to: 0; duration: 145
            easing.type: Easing.InQuad
        }
        NumberAnimation {
            target: toast; property: "scale"
            from: 1.0; to: 0.95; duration: 145
            easing.type: Easing.InQuad
        }
        NumberAnimation {
            target: toast; property: "offsetY"
            from: 0; to: Theme.py(4); duration: 145
            easing.type: Easing.InQuad
        }
        onFinished: {
            toast.visible = false
            // 队列非空则继续显示下一条
            if (queue.length > 0) {
                var next = queue.shift()
                display(next.message, next.duration)
            }
        }
    }
}
