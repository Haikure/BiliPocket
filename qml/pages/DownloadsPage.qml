import QtQuick 2.15
import "../components" as Components
import ".."

Item {
    id: page
    property var queue: null
    signal playRequested(var mediaTask)
    clip: true
    Component.onCompleted: {
        if (queue) { queue.setViewVisible(page, visible); queue.refresh() }
    }
    onVisibleChanged: if (queue) queue.setViewVisible(page, visible)
    onQueueChanged: if (queue) queue.setViewVisible(page, visible)
    Component.onDestruction: if (queue) queue.setViewVisible(page, false)
    Row {
        id: toolbar
        x: Theme.s * 8; y: Theme.s * 2; spacing: Theme.s * 6
        height: Theme.s * 24
        Text {
            width: Math.max(0, page.width-Theme.s * 210); height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: queue && queue.error ? queue.error : queue ? (queue.paused ? "仅排队 · " : "缓存 · ") + queue.count + " 项" : "缓存"
            elide: Text.ElideRight
            color: Theme.textSecondary; font.family: Theme.fontFamily; font.pixelSize: Theme.fontNormal
        }
        Repeater {
            model: ["全部开始", "全部暂停", "清除完成"]
            Rectangle {
                width: Theme.s * 58; height: toolbar.height; radius: Theme.s * 7
                enabled: !!page.queue && (index !== 2 || page.queue.completedCount > 0)
                opacity: enabled ? 1 : 0.4
                color: control.pressed ? Theme.primaryDark : Theme.bgTertiary
                Text { anchors.centerIn: parent; text: modelData; color: Theme.textPrimary; font.family: Theme.fontFamily; font.pixelSize: Theme.fontBody }
                MouseArea {
                    id: control
                    anchors.fill: parent
                    onClicked: {
                        if (index === 0) page.queue.startAll()
                        else if (index === 1) page.queue.pauseAll()
                        else page.queue.clearCompleted()
                    }
                }
            }
        }
    }
    ListView {
        id: list
        anchors.top: toolbar.bottom; anchors.topMargin: Theme.s * 5
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s * 4
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: Theme.s * 8; anchors.rightMargin: Theme.s * 8
        spacing: Theme.s * 5; clip: true; boundsBehavior: Flickable.StopAtBounds
        model: page.queue
        cacheBuffer: 60
        delegate: Components.DownloadRow {
            width: list.width
            task: model.task
            queuePaused: page.queue ? page.queue.paused : false
            onRemoveRequested: if (page.queue) page.queue.remove(taskId)
            onPauseRequested: if (page.queue) page.queue.pauseTask(taskId)
            onResumeRequested: if (page.queue) page.queue.resumeTask(taskId)
            onPlayRequested: page.playRequested(mediaTask)
        }
        Text {
            anchors.centerIn: parent
            width: parent.width-Theme.s * 24
            visible: list.count===0
            text: page.queue && page.queue.error ? page.queue.error : "暂无缓存\n在视频详情页点击下载"
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            color: Theme.textSecondary; font.family: Theme.fontFamily; font.pixelSize: Theme.fontMedium
            lineHeight: 1.5
        }
    }
}
