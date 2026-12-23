import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import ".."

// ══════════════════════════════════════════
//  修复：调整整体布局的 z 层级
// ══════════════════════════════════════════

Rectangle {
    id: playerPage
    width: Theme.screenW
    height: Theme.screenH
    color: "#000000"

    property var controller: null
    property int playQuality: 16
    property var localMedia: ({})
    readonly property bool localMode: !!localMedia.url
    property bool localAutoStarted: false
    readonly property string mediaTitle: localMode ? (localMedia.title || "本地媒体") : (controller ? controller.videoTitle : "")
    signal backClicked()

    property bool controlsVisible: true
    property bool launchRequested: false
    property bool preparingEmbedded: false
    property bool playbackStarted: false
    property bool externalFallback: false
    property string playbackError: ""
    readonly property bool embeddedMode: !!controller && controller.useEmbeddedPlayer && !externalFallback
    readonly property var embeddedPlayer: embeddedLoader.item
    readonly property bool embeddedBusy: preparingEmbedded || (!!embeddedPlayer && embeddedPlayer.loading)
    readonly property string loadingStage: {
        if (!visible || playbackError.length) return ""
        if (!localMode && controller && controller.playback.recoveringPlayback) return "reconnecting"
        if (!localMode && controller && controller.playback.selectingCdn) return "source"
        if (launchRequested) return "address"
        if (preparingEmbedded) return "preparing"
        if (!embeddedMode || !embeddedPlayer || !embeddedPlayer.sessionActive) return ""
        if (embeddedPlayer.seeking) return "seeking"
        if (embeddedPlayer.connecting) return "connecting"
        if (embeddedPlayer.buffering) return "buffering"
        return ""
    }
    readonly property bool loadingActive: loadingStage.length > 0

    onLoadingActiveChanged: restartControlsTimer()

    function restartControlsTimer() {
        hideControlsTimer.stop()
        if (visible && controlsVisible && !loadingActive) hideControlsTimer.start()
    }

    function formatTime(value) {
        var seconds = Math.max(0, Math.floor(value || 0))
        var minutes = Math.floor(seconds / 60)
        var remainder = seconds % 60
        return (minutes < 10 ? "0" : "") + minutes + ":" + (remainder < 10 ? "0" : "") + remainder
    }

    function startSelection() {
        if (!controller) return
        if (embeddedMode) {
            if (!embeddedPlayer) return
            preparingEmbedded = true
            launchRequested = false
            controller.playback.prepareEmbeddedPlayback()
        } else {
            controller.playback.launchExternalPlayerCurrentSelection()
            playbackStarted = true
            launchRequested = false
        }
    }

    function autoPlayLocal() {
        if (!localMode || localAutoStarted || !visible || (embeddedMode && !embeddedPlayer)) return
        localAutoStarted = true
        if (embeddedPlayer) embeddedPlayer.setOsdVisible(false)
        requestPlayback()
    }

    function requestPlayback() {
        if (!controller) return
        if (embeddedMode && embeddedPlayer && embeddedPlayer.sessionActive
                && (embeddedPlayer.playing || embeddedPlayer.paused)) {
            embeddedPlayer.togglePlayback()
            restartControlsTimer()
            return
        }
        if ((!localMode && controller.isLoading) || launchRequested || embeddedBusy) return
        if (controller.playback.externalPlayerRunning()) {
            controller.toastMessage("播放器已在运行，请先关闭当前窗口")
            return
        }
        if (embeddedMode && !embeddedPlayer) return
        playbackError = ""
        if (localMode) {
            var media = controller.playback.localMediaSource(localMedia.path)
            if (!media.url) {
                playbackError = "本地文件不可用，可能已移动或删除"
                return
            }
            if (embeddedMode) {
                controller.playback.cancelEmbeddedPlayback()
                embeddedPlayer.openSelection(media.url, "", media.subtitleUrl || "", 0)
            } else {
                playbackStarted = controller.playback.launchLocalFile(media.path, mediaTitle)
                if (!playbackStarted) playbackError = "本地播放器启动失败"
            }
            restartControlsTimer()
            playPauseIcon.refresh()
            return
        }
        launchRequested = true
        if (controller.playUrl && controller.playUrl.length > 0 && controller.playQuality === playQuality)
            startSelection()
        else
            controller.playback.fetchPlayUrl(playQuality)
        if (!controller.isLoading) {
            launchRequested = false
            if (!preparingEmbedded && !playbackStarted && embeddedPlayer && !embeddedPlayer.sessionActive) {
                embeddedPlayer.setOsdVisible(true)
            }
        }
        restartControlsTimer()
        playPauseIcon.refresh()
    }

    function stopPlayback() {
        launchRequested = false
        preparingEmbedded = false
        playbackStarted = false
        hideControlsTimer.stop()
        if (embeddedPlayer) embeddedPlayer.stopAndReport()
        if (controller) controller.playback.cancelEmbeddedPlayback()
    }

    readonly property int btnSize: Theme.px(36)
    readonly property int iconSize: Theme.px(20)
    readonly property int barHeight: Theme.py(36)
    readonly property color accentColor: Theme.primary

    Connections {
        target: controller
        function onPlaybackReady(url) {
            if (localMode || !launchRequested || !url || url.length === 0 || !controller) return
            startSelection()
        }
        function onIsLoadingChanged() {
            // Failed or cancelled URL requests must allow another attempt.
            if (!localMode && controller && !controller.isLoading && launchRequested) {
                Qt.callLater(function() {
                    if (controller && !controller.isLoading) {
                        launchRequested = false
                        if (!preparingEmbedded && !playbackStarted && embeddedPlayer && !embeddedPlayer.sessionActive) {
                            embeddedPlayer.setOsdVisible(true)
                        }
                    }
                })
            }
        }
    }

    Connections {
        target: controller ? controller.playback : null
        function onEmbeddedPlaybackReady(videoUrl, audioUrl, subtitleUrl, startSeconds) {
            if (localMode || !preparingEmbedded || !embeddedMode || !embeddedPlayer) return
            embeddedPlayer.openSelection(videoUrl, audioUrl, subtitleUrl, startSeconds)
            preparingEmbedded = false
        }
        function onEmbeddedPlaybackFailed(message) {
            if (localMode) return
            preparingEmbedded = false
            playbackError = message
            controlsVisible = true
            if (embeddedPlayer) embeddedPlayer.setOsdVisible(true)
        }
    }

    Connections {
        target: embeddedPlayer
        function onPlaybackRequested() { playerPage.requestPlayback() }
        function onCloseRequested() {
            stopPlayback()
            playerPage.backClicked()
        }
        function onFailed(message) {
            if (!localMode && controller && embeddedPlayer &&
                    controller.playback.retryEmbeddedPlayback(message, embeddedPlayer.recoveryPosition)) {
                preparingEmbedded = true
                playbackError = ""
                controlsVisible = true
                restartControlsTimer()
                return
            }
            playbackError = "播放失败：" + message
            controlsVisible = true
            if (embeddedPlayer) embeddedPlayer.setOsdVisible(true)
        }
        function onSubtitleFailed(message) {
            if (controller) controller.toastMessage("字幕加载失败：" + message)
        }
        function onProgressReport(position, duration, finished) {
            if (!localMode && controller) controller.playback.reportEmbeddedProgress(position, duration, finished)
        }
        function onPlayingChanged() {
            playPauseIcon.refresh()
            if (embeddedPlayer && embeddedPlayer.playing) {
                playbackStarted = true
                restartControlsTimer()
            }
            else controlsVisible = true
        }
    }

    // ══════════════════════════════════════════
    //  第1层：占位画面（最底层 z: 0）
    // ══════════════════════════════════════════
    Rectangle {
        id: videoContainer
        anchors.fill: parent
        color: "#000000"
        z: 0

        Image {
            anchors.fill: parent
            source: !localMode && controller && controller.videoPic
                    ? (Theme.wide ? "image://bili/size/800x400/" : "image://bili/size/640x320/") + encodeURIComponent(controller.videoPic)
                    : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            opacity: 1
            visible: !localMode && controller && controller.videoPic && controller.videoPic.length > 0
                     && !embeddedPlayer
        }

        Loader {
            id: embeddedLoader
            anchors.fill: parent
            active: playerPage.embeddedMode
            source: active ? "../components/EmbeddedPlayer.qml" : ""
            onLoaded: {
                item.initialPosition = Qt.binding(function() {
                    return !playerPage.localMode && controller ? Math.max(0, controller.playbackProgressSeconds) : 0
                })
                item.initialDuration = Qt.binding(function() {
                    return !playerPage.localMode && controller ? Math.max(0, controller.videoDurationSeconds) : 0
                })
                item.preparingPlayback = Qt.binding(function() { return playerPage.launchRequested || playerPage.preparingEmbedded })
                item.networkBufferSeconds = Qt.binding(function() {
                    return controller ? controller.playback.networkBufferSeconds : 8
                })
                item.displayTitle = Qt.binding(function() {
                    return playerPage.mediaTitle
                })
                item.coverSource = Qt.binding(function() {
                    return !playerPage.localMode && controller && controller.videoPic
                            ? (Theme.wide ? "image://bili/size/800x400/" : "image://bili/size/640x320/") + encodeURIComponent(controller.videoPic) : ""
                })
                item.showCover = Qt.binding(function() {
                    return !playerPage.playbackStarted
                           && !playerPage.launchRequested
                           && !playerPage.preparingEmbedded
                           && playerPage.playbackError.length === 0
                           && !(playerPage.embeddedPlayer && playerPage.embeddedPlayer.sessionActive)
                })
                Qt.callLater(playerPage.autoPlayLocal)
            }
            onStatusChanged: {
                if (status === Loader.Error) {
                    playbackError = "嵌入播放器加载失败，可使用外部播放器"
                    controlsVisible = true
                }
            }
        }

        // 无视频时的占位提示
        Text {
            id: placeholderText
            anchors.centerIn: parent
            visible: {
                if (!controller) return true;
                return !embeddedPlayer && controlsVisible && !playbackError.length && !embeddedBusy
                        && !(embeddedMode && embeddedPlayer && embeddedPlayer.sessionActive);
            }
            text: controller ? "点击播放按钮以开始" : "正在初始化..."
            color: "#999999"
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontLarge
            horizontalAlignment: Text.AlignHCenter
            lineHeight: 1.4
        }
    }

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.px(24), Theme.contentW)
        spacing: Theme.py(4)
        z: 30
        visible: playbackError.length > 0
        Text {
            width: parent.width
            text: playbackError
            color: "#ffd2d2"
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMedium
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
        }
        Rectangle {
            width: Theme.px(112)
            height: Theme.py(28)
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#333333"
            radius: Theme.px(4)
            visible: embeddedMode
            Text {
                anchors.centerIn: parent
                text: "使用外部播放器"
                color: "white"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMedium
            }
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    stopPlayback()
                    externalFallback = true
                    playbackError = ""
                    requestPlayback()
                }
            }
        }
    }

    // ========
    //  第2层：点击区域（z: 10，在视频上方，控制栏下方）
    // ══════════════════════════════════════════
    MouseArea {
        id: videoClickArea
        anchors.fill: parent
        enabled: !embeddedPlayer
        z: 10
        onClicked: {
            controlsVisible = !controlsVisible;
            playPauseIcon.refresh(); // 重新核对播放器状态，更新暂停/播放图标
            if (controlsVisible) restartControlsTimer();
        }
    }

    // ══════════════════════════════════════════
    //  第3层：顶部控制栏（z: 20）
    // ══════════════════════════════════════════
    Rectangle {
        id: topBar
        width: parent.width
        height: barHeight
        anchors.top: parent.top
        z: 20
        visible: controlsVisible && !embeddedPlayer
        opacity: controlsVisible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.85) }
            GradientStop { position: 1.0; color: "transparent" }
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: Theme.px(6)
            anchors.rightMargin: Theme.px(10)
            spacing: Theme.px(8)

            Item {
                width: btnSize
                height: barHeight
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.px(30)
                    height: Theme.py(26)
                    radius: Theme.px(4)
                    color: backBtnArea.pressed ? Qt.rgba(1, 1, 1, 0.2) : "transparent"

                    Components.Glyph {
                        anchors.centerIn: parent
                        width: Theme.px(18); name: "chevron-left"; ink: Theme.textOnPrimary
                    }
                }

                MouseArea {
                    id: backBtnArea
                    anchors.fill: parent
                    onClicked: {
                        stopPlayback();
                        playerPage.backClicked();
                    }
                }
            }

            Text {
                text: playerPage.mediaTitle
                color: "#FFFFFF"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontLarge
                font.bold: true
                elide: Text.ElideRight
                width: Math.max(0, parent.width - btnSize - Theme.px(24))
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    // ══════════════════════════════════════════
    //  第3层：底部控制栏（z: 20）
    // ══════════════════════════════════════════
    Rectangle {
        id: bottomBar
        width: parent.width
        height: barHeight
        anchors.bottom: parent.bottom
        z: 20
        visible: controlsVisible && !embeddedPlayer
        opacity: controlsVisible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.85) }
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: Theme.px(6)
            anchors.rightMargin: Theme.px(10)
            spacing: Theme.px(10)

            Item {
                width: btnSize
                height: barHeight
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.px(30)
                    height: Theme.py(26)
                    radius: Theme.px(4)
                    color: playBtnArea.pressed ? Qt.rgba(1, 1, 1, 0.2) : "transparent"

                    Components.Glyph {
                        id: playPauseIcon
                        anchors.centerIn: parent
                        width: iconSize
                        name: playing ? "pause" : "play"
                        ink: Theme.textOnPrimary
                        property bool playing: false
                        function refresh() {
                            playing = embeddedMode ? !!embeddedPlayer && embeddedPlayer.playing
                                                   : !!controller && controller.playback.externalPlayerRunning()
                        }
                        Component.onCompleted: refresh()
                    }
                }

                MouseArea {
                    id: playBtnArea
                    anchors.fill: parent
                    onClicked: {
                        requestPlayback();
                    }
                }
            }

            Text {
                id: currentTimeText
                text: embeddedMode && embeddedPlayer
                      ? formatTime(embeddedPlayer.position) + " / " + formatTime(embeddedPlayer.duration)
                      : controller ? controller.playbackProgressText : "00:00 / 00:00"
                color: "#FFFFFF"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.sp(12)
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(112)
                elide: Text.ElideRight
            }

            Repeater {
                model: embeddedMode ? [
                    { icon: "rewind", label: "10" },
                    { icon: "fast-forward", label: "10" },
                    { icon: "captions", label: "" }
                ] : []
                delegate: Rectangle {
                    width: Theme.px(30)
                    height: Theme.py(30)
                    anchors.verticalCenter: parent.verticalCenter
                    radius: Theme.px(4)
                    color: seekButtonArea.pressed ? "#66555555" : "transparent"
                    opacity: index === 2 && (!embeddedPlayer || !embeddedPlayer.hasSubtitle) ? 0.4 : 1
                    Components.Glyph {
                        anchors.centerIn: parent
                        width: Theme.px(16)
                        name: modelData.icon
                        ink: Theme.textOnPrimary
                    }
                    MouseArea {
                        id: seekButtonArea
                        anchors.fill: parent
                        onClicked: {
                            if (!embeddedPlayer) return
                            if (index === 2) {
                                if (embeddedPlayer.hasSubtitle)
                                    embeddedPlayer.subtitlesEnabled = !embeddedPlayer.subtitlesEnabled
                            } else {
                                embeddedPlayer.seekTo(embeddedPlayer.position + (index === 0 ? -10 : 10))
                            }
                            restartControlsTimer()
                        }
                    }
                }
            }

        }
    }

    MouseArea {
        id: seekArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: bottomBar.top
        anchors.leftMargin: Theme.px(10)
        anchors.rightMargin: Theme.px(10)
        height: Theme.py(18)
        z: 25
        visible: false // EmbeddedPlayer owns the upstream seek controls.
        enabled: visible && !embeddedBusy
        property real preview: 0
        function updatePreview(x) { preview = Math.max(0, Math.min(1, x / width)) }
        onPressed: { updatePreview(mouse.x); hideControlsTimer.stop() }
        onPositionChanged: if (pressed) updatePreview(mouse.x)
        onReleased: {
            embeddedPlayer.seekTo(preview * embeddedPlayer.duration)
            restartControlsTimer()
        }
        onCanceled: restartControlsTimer()
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: Theme.py(4)
            radius: height / 2
            color: "#88ffffff"
            Rectangle {
                width: parent.width * (seekArea.pressed ? seekArea.preview
                       : embeddedPlayer && embeddedPlayer.duration > 0 ? embeddedPlayer.position / embeddedPlayer.duration : 0)
                height: parent.height
                radius: height / 2
                color: accentColor
            }
        }
    }

    // ══════════════════════════════════════════
    //  Loading 指示器
    // ══════════════════════════════════════════
    Components.PlayerLoadingIndicator {
        id: loadingIndicator
        anchors.horizontalCenter: parent.horizontalCenter
        y: ((embeddedPlayer ? playerPage.height - embeddedPlayer.controlsHeight
                            : controlsVisible ? bottomBar.y - topBar.height : playerPage.height) - height) / 2
           + (!embeddedPlayer && controlsVisible ? topBar.height : 0)
        z: 50
        active: playerPage.loadingActive
        message: {
            switch (playerPage.loadingStage) {
            case "source": return "正在选择播放线路"
            case "reconnecting": return "正在切换播放线路"
            case "address": return "获取播放地址…"
            case "preparing": return "准备播放…"
            case "seeking": return "正在定位…"
            case "connecting": return "正在连接…"
            case "buffering": return "正在缓冲…"
            default: return ""
            }
        }
        progress: (playerPage.loadingStage === "seeking" || playerPage.loadingStage === "buffering") && embeddedPlayer
                  ? embeddedPlayer.bufferProgress : -1
        downloadSpeed: (playerPage.loadingStage === "seeking" || playerPage.loadingStage === "buffering") && embeddedPlayer
                       ? embeddedPlayer.downloadSpeed : -1
        cancelEnabled: playerPage.loadingStage === "address" || playerPage.loadingStage === "source" || playerPage.loadingStage === "reconnecting"
        fontFamily: Theme.fontFamily
        onCancelRequested: {
            stopPlayback()
            if (embeddedPlayer) embeddedPlayer.setOsdVisible(true)
            if (controller) controller.cancelAll()
        }
    }

    // ══════════════════════════════════════════
    //  自动隐藏计时器
    // ══════════════════════════════════════════
    Timer {
        id: hideControlsTimer
        interval: 3500
        onTriggered: {
            if (!loadingActive && !playbackError.length && (!embeddedMode || (embeddedPlayer && embeddedPlayer.playing)))
                controlsVisible = false
        }
    }


    Component.onCompleted: {
        restartControlsTimer();
        if (localMode) Qt.callLater(autoPlayLocal)
        else if (controller) controller.video.reportCurrentVideoAsRecentViewIfNeeded();
    }

    Component.onDestruction: {
        stopPlayback();
        if (!localMode && controller) controller.playback.cleanupTempSubtitle();
    }

    onVisibleChanged: if (!visible) stopPlayback()
}
