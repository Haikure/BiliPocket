import QtQuick 2.15
import QtGraphicalEffects 1.12
import ".."
import "." as Components
import "../js/ImageUrl.js" as ImageUrl

Item {
    id: row
    height: 52
    property var task: ({})
    property bool queuePaused: false
    property real reveal: 0
    readonly property bool hasSourceFile: task.state === "complete" || !!(task.output && String(task.output).length > 0)
    readonly property real maxReveal: hasSourceFile ? 108 : 54
    readonly property bool taskPaused: !!task.paused || (queuePaused && !task.runWhilePaused)
    readonly property bool controllable: task.state !== "complete" && task.state !== "deleting"
    readonly property bool transferring: task.state === "downloading" && !taskPaused
    readonly property bool merging: task.state === "merging" && !taskPaused
    readonly property string downloadKind: task.kind || "DASH"
    readonly property int downloadQuality: task.actualQuality || task.quality || 0
    readonly property real downloadProgress: Math.max(0, Math.min(1, task.progress || 0))
    readonly property string progressLabel: Math.floor(downloadProgress * 100) + "%"
    readonly property string sizeLabel: byteSize(task.received || 0) + " / " + (task.total > 0 ? byteSize(task.total) : "--")
    readonly property bool showProgress: downloadProgress > 0 &&
        (task.state === "downloading" || task.state === "paused" || task.state === "queued" ||
         task.state === "resolving" || task.state === "error")
    signal removeRequested(string taskId)
    signal removeWithFilesRequested(string taskId, string taskTitle)
    signal pauseRequested(string taskId)
    signal resumeRequested(string taskId)
    signal playRequested(var mediaTask)

    onMaxRevealChanged: if (reveal > maxReveal) reveal = maxReveal

    function qualityLabel(q) {
        return ({16:"360P",32:"480P",64:"720P",80:"1080P",112:"1080P+",116:"1080P60",120:"4K",125:"HDR"})[q] || "音频"
    }
    function speedLabel(bytes) {
        return bytes >= 1048576 ? (bytes / 1048576).toFixed(1) + " MB/s" : Math.round(bytes / 1024) + " KB/s"
    }
    function byteSize(bytes) {
        if (bytes >= 1073741824) return (bytes / 1073741824).toFixed(1) + " GB"
        if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + " MB"
        if (bytes >= 1024) return (bytes / 1024).toFixed(1) + " KB"
        return Math.round(bytes) + " B"
    }
    onDownloadProgressChanged: if (showProgress) progressMask.requestPaint()
    Behavior on reveal { enabled: !swipe.pressed; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    Row {
        anchors.right: parent.right
        height: parent.height
        spacing: 4
        visible: row.reveal > 0

        Rectangle {
            objectName: "downloadRemoveRecordBtn"
            visible: row.hasSourceFile
            width: 48; height: parent.height; radius: 9
            color: removeRecordArea.pressed ? Theme.border : Theme.bgTertiary
            border.color: Theme.borderLight
            border.width: 1
            Column {
                anchors.centerIn: parent
                spacing: 2
                Components.Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 14
                    name: "x"
                    ink: Theme.textPrimary
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "移出"
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: 8
                }
            }
            MouseArea {
                id: removeRecordArea
                anchors.fill: parent
                enabled: row.hasSourceFile && row.reveal > row.maxReveal * 0.6
                onClicked: {
                    row.reveal = 0
                    row.removeRequested(row.task.id)
                }
            }
        }

        Rectangle {
            objectName: "downloadRemoveWithFilesBtn"
            visible: row.hasSourceFile
            width: 52; height: parent.height; radius: 9
            color: removeFilesArea.pressed ? Theme.error : Theme.withAlpha(Theme.error, 0.85)
            Column {
                anchors.centerIn: parent
                spacing: 2
                Components.Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 14
                    name: "trash-2"
                    ink: Theme.textOnPrimary
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "删文件"
                    color: Theme.textOnPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: 8
                }
            }
            MouseArea {
                id: removeFilesArea
                anchors.fill: parent
                enabled: row.hasSourceFile && row.reveal > row.maxReveal * 0.6
                onClicked: {
                    row.reveal = 0
                    row.removeWithFilesRequested(row.task.id, row.task.title || "视频")
                }
            }
        }

        Rectangle {
            objectName: "downloadRemoveBtn"
            visible: !row.hasSourceFile
            width: 48; height: parent.height; radius: 9
            color: trashArea.pressed ? Theme.error : Theme.withAlpha(Theme.error, 0.82)
            Components.Glyph {
                anchors.centerIn: parent
                width: 17
                name: "trash-2"
                ink: Theme.textOnPrimary
            }
            MouseArea {
                id: trashArea
                anchors.fill: parent
                enabled: !row.hasSourceFile && row.reveal > 28
                onClicked: {
                    row.reveal = 0
                    row.removeRequested(row.task.id)
                }
            }
        }
    }

    Rectangle {
        id: card
        x: -row.reveal
        width: row.width; height: row.height; radius: 9
        color: swipe.pressed && !swipe.moved ? Theme.bgCardHover : Theme.bgCard
        border.color: Theme.border
        border.width: 1
        antialiasing: true

        Rectangle {
            id: coverBox
            x: 5; y: 5; width: 72; height: 42; radius: 6
            color: Theme.bgTertiary
            Components.Glyph {
                anchors.centerIn: parent
                width: 20; name: "clapperboard"; ink: Theme.textTertiary
                visible: cover.status !== Image.Ready
            }
            Image {
                id: cover
                anchors.fill: parent
                source: ImageUrl.sizedProviderSource(row.task.cover, 144, 84)
                sourceSize: Qt.size(144,84)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true; smooth: true; mipmap: true
                visible: false
            }
            OpacityMask {
                anchors.fill: parent
                source: cover
                maskSource: Rectangle { width: 72; height: 42; radius: 6; antialiasing: true }
            }
        }
        Text {
            x: 84; y: 5; width: parent.width - 92; height: 16
            text: row.task.title || "视频"
            color: Theme.textPrimary; font.family: Theme.fontFamily; font.pixelSize: 11
            elide: Text.ElideRight
        }
        Row {
            id: badges
            x: 84; y: 22; height: 13
            spacing: 4
            Repeater {
                model: [row.downloadKind, row.qualityLabel(row.downloadQuality)]
                Rectangle {
                    width: badgeText.implicitWidth + 8; height: 13; radius: 3
                    color: index === 0 ? Theme.accentTint : Theme.bgTertiary
                    Text {
                        id: badgeText
                        anchors.centerIn: parent
                        text: modelData
                        color: index === 0 ? Theme.primaryLight : Theme.textSecondary
                        font.family: Theme.fontFamily; font.pixelSize: 8
                    }
                }
            }
        }
        Text {
            anchors.left: badges.right; anchors.leftMargin: 4
            anchors.right: parent.right; anchors.rightMargin: 8
            y: 22; height: 13
            visible: row.task.received > 0 || row.task.total > 0
            text: row.sizeLabel
            horizontalAlignment: Text.AlignRight
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            color: Theme.textSecondary
            font.family: Theme.fontFamily; font.pixelSize: 8
        }
        Text {
            x: 84; y: 36; width: parent.width - 92; height: 12
            text: {
                if (row.task.state === "complete") return "点击播放 · " + (row.task.status || "已完成")
                if (!row.controllable) return row.task.status || "已完成"
                if (row.taskPaused || row.task.state === "paused") return "已暂停" + (row.showProgress ? " · " + row.progressLabel : "") + " · 点击继续"
                if (row.task.state === "error") return "点击重试 · " + (row.showProgress ? row.progressLabel + " · " : "") + (row.task.status || "下载失败")
                if (row.transferring) return (row.task.status || "下载中") + "  " + row.progressLabel + "  " + row.speedLabel(row.task.speed || 0)
                return (row.task.status || "等待下载") + (row.showProgress ? "  " + row.progressLabel : "")
            }
            elide: Text.ElideRight
            color: row.task.state === "error" ? Theme.error : Theme.textSecondary
            font.family: Theme.fontFamily; font.pixelSize: 8
        }

        // Draw the overlay inside the same rounded path. Rectangle.clip only
        // clips a rectangle and would leave square green corners on the card.
        Canvas {
            id: progressMask
            anchors.fill: parent
            visible: row.showProgress
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                var c = getContext("2d"); c.clearRect(0,0,width,height)
                c.save(); c.beginPath(); c.roundedRect(0,0,width,height,9,9); c.clip()
                c.fillStyle = Theme.withAlpha(Theme.success, 0.16)
                c.fillRect(0,0,width*row.downloadProgress,height)
                c.restore()
            }
        }
        Item {
            x: 9; y: parent.height-3; width: parent.width-18; height: 2
            visible: row.merging
            clip: true
            Rectangle {
                id: mergeBar
                width: 62; height: 2; radius: 1; color: Theme.success
                SequentialAnimation on x {
                    running: row.merging && row.visible
                    loops: Animation.Infinite
                    NumberAnimation { from: 0; to: card.width-80; duration: 650; easing.type: Easing.InOutSine }
                    NumberAnimation { from: card.width-80; to: 0; duration: 650; easing.type: Easing.InOutSine }
                }
            }
        }
        MouseArea {
            id: swipe
            objectName: "downloadSwipe"
            anchors.fill: parent
            property real startX: 0
            property real startY: 0
            property real startReveal: 0
            property bool horizontal: false
            property bool moved: false
            preventStealing: horizontal
            onPressed: { startX=mapToItem(row,mouse.x,mouse.y).x; startY=mouse.y; startReveal=row.reveal; horizontal=false; moved=false }
            onPositionChanged: {
                if (!pressed) return
                // Map through the moving card so the drag does not feed back on itself.
                var dx = mapToItem(row,mouse.x,mouse.y).x - startX
                var dy = mouse.y - startY
                if (Math.abs(dx)>10 || Math.abs(dy)>10) moved=true
                if (!horizontal && Math.abs(dx)>10 && Math.abs(dx)>Math.abs(dy)*1.4) horizontal=true
                if (horizontal) row.reveal=Math.max(0,Math.min(row.maxReveal,startReveal-dx))
            }
            onReleased: { row.reveal=row.reveal>(row.maxReveal*0.42) ? row.maxReveal : 0; horizontal=false }
            onCanceled: { row.reveal=row.reveal>(row.maxReveal*0.42) ? row.maxReveal : 0; horizontal=false }
            onClicked: {
                if (moved) return
                if (row.reveal>0) { row.reveal=0; return }
                if (row.task.state === "complete") { row.playRequested(row.task); return }
                if (!row.controllable) return
                if (row.taskPaused || row.task.state === "paused" || row.task.state === "error")
                    row.resumeRequested(row.task.id)
                else
                    row.pauseRequested(row.task.id)
            }
        }
    }
}
