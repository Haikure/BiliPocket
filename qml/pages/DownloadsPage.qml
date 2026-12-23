import QtQuick 2.15
import "../components" as Components
import ".."

Item {
    id: page
    width: Theme.screenW
    height: Math.max(0, Theme.screenH - Theme.titleBarHeight)
    property var queue: null
    property bool deleteWithFilesConfirmVisible: false
    property string pendingDeleteTaskId: ""
    property string pendingDeleteTaskTitle: ""
    readonly property int contentMarginX: Theme.wide ? Math.max(Theme.px(16), Math.round((width - Math.min(width - Theme.px(24), 720)) / 2)) : 8
    signal playRequested(var mediaTask)
    clip: true
    Component.onCompleted: {
        if (queue) { queue.setViewVisible(page, visible); queue.refresh() }
    }
    onVisibleChanged: if (queue) queue.setViewVisible(page, visible)
    onQueueChanged: if (queue) queue.setViewVisible(page, visible)
    Component.onDestruction: if (queue) queue.setViewVisible(page, false)
    Item {
        id: toolbar
        anchors.top: parent.top; anchors.topMargin: Theme.py(2)
        anchors.left: parent.left; anchors.leftMargin: page.contentMarginX
        anchors.right: parent.right; anchors.rightMargin: page.contentMarginX
        height: Theme.py(28)
        Text {
            anchors.left: parent.left
            anchors.right: actionRow.left
            anchors.rightMargin: Theme.px(4)
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: queue && queue.error ? queue.error : queue ? (queue.paused ? "已暂停 · " : "缓存 · ") + queue.count + " 项" : "缓存"
            elide: Text.ElideRight
            color: Theme.textSecondary; font.family: Theme.fontFamily; font.pixelSize: Theme.fontNormal
        }
        Row {
            id: actionRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(4)
            Components.Action {
                width: Theme.px(52); height: Theme.py(28); iconSize: Theme.px(12); textSize: Theme.fontNormal
                label: "开始"; icon: "play"
                enabled: !!page.queue
                Accessible.name: "全部开始"
                onClicked: if (page.queue) page.queue.startAll()
            }
            Components.Action {
                width: Theme.px(52); height: Theme.py(28); iconSize: Theme.px(12); textSize: Theme.fontNormal
                label: "暂停"; icon: "pause"
                enabled: !!page.queue
                Accessible.name: "全部暂停"
                onClicked: if (page.queue) page.queue.pauseAll()
            }
            Components.Action {
                width: Theme.px(52); height: Theme.py(28); iconSize: Theme.px(12); textSize: Theme.fontNormal
                label: "清理"; icon: "trash-2"
                enabled: !!page.queue && page.queue.completedCount > 0
                Accessible.name: "清理已完成记录"
                onClicked: if (page.queue) page.queue.clearCompleted()
            }
        }
    }
    ListView {
        id: list
        anchors.top: toolbar.bottom; anchors.topMargin: Theme.py(5)
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.py(4)
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: page.contentMarginX; anchors.rightMargin: page.contentMarginX
        spacing: Theme.py(5); clip: true; boundsBehavior: Flickable.StopAtBounds
        model: page.queue
        cacheBuffer: Theme.py(60)
        delegate: Components.DownloadRow {
            width: list.width
            task: model.task
            queuePaused: page.queue ? page.queue.paused : false
            onRemoveRequested: if (page.queue) page.queue.remove(taskId)
            onRemoveWithFilesRequested: {
                page.pendingDeleteTaskId = taskId
                page.pendingDeleteTaskTitle = taskTitle
                page.deleteWithFilesConfirmVisible = true
            }
            onPauseRequested: if (page.queue) page.queue.pauseTask(taskId)
            onResumeRequested: if (page.queue) page.queue.resumeTask(taskId)
            onPlayRequested: page.playRequested(mediaTask)
        }
        Column {
            anchors.centerIn: parent
            visible: list.count===0
            spacing: Theme.py(5)
            Components.Glyph { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.px(22); name: "inbox"; ink: Theme.textTertiary }
            Text {
                width: Math.min(page.width - Theme.px(24), Theme.px(260))
                text: page.queue && page.queue.error ? page.queue.error : "暂无缓存\n在视频详情页点击下载"
                horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                color: Theme.textSecondary; font.family: Theme.fontFamily; font.pixelSize: Theme.fontNormal
                lineHeight: 1.4
            }
        }
    }

    Components.ConfirmDialog {
        id: deleteWithFilesDialog
        objectName: "deleteWithFilesDialog"
        z: 40
        open: page.deleteWithFilesConfirmVisible
        danger: true
        icon: "trash-2"
        title: "连同源文件一起删除？"
        detail: page.pendingDeleteTaskTitle
        confirmText: "删除"
        cancelText: "取消"
        onClosed: page.deleteWithFilesConfirmVisible = false
        onConfirmed: {
            page.deleteWithFilesConfirmVisible = false
            if (page.queue && page.pendingDeleteTaskId.length > 0) {
                page.queue.removeWithFiles(page.pendingDeleteTaskId)
            }
            page.pendingDeleteTaskId = ""
        }
    }
}
