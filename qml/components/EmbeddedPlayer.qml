import QtQuick 2.15
import QtQuick.Window 2.15
import FFmpegPlayer 1.0 as FFmpegPlayer
import ".."

// Adapted from ffmpeg_mod/examples/Player.qml (2026-10-07).
// Window lifecycle is supplied by PlayerPage; controls and gestures follow upstream.
Rectangle {
    id: app
    clip: true
    color: "black"

    // 由宿主传入 MP4/.mpd URL；独立音轨通过 audioUrl 传入。
    property url subtitleUrl: ""
    property url subtitleFontUrl: ""
    property alias subtitlesEnabled: player.subtitlesEnabled
    property string displayTitle: ""
    property url coverSource: ""
    property bool showCover: true
    property real seekPreviewPosition: 0
    property real uiScale: Math.max(0.5, Math.min(width / Theme.designW, height / Theme.designH))
    // 三代横条屏沿用 Theme 的宽屏规则，压缩纵向堆叠，字号仍按高度等比缩放。
    readonly property real uiVerticalScale: width > height * (Theme.designW / Theme.designH) * 1.25
                                            ? uiScale * 0.9 : uiScale
    property bool zoomMode: false
    property real zoomLevel: 0
    property real panX: 0
    property real panY: 0
    property bool tapToToggle: true
    property bool holdToBoost: true
    property alias holdPlaybackRate: player.boostRate
    property real seekSecondsPerWidth: 60
    property bool edgeProgressEnabled: true
    property alias edgeProgressColor: player.progressBarColor
    property alias edgeProgressBackgroundColor: player.progressBarBackgroundColor
    property alias edgeProgressHeight: player.progressBarHeight
    readonly property bool swipeSeeking: gestureArea.pressed && gestureArea.gestureValid && gestureArea.dragMode === 1
    readonly property bool previewSeeking: swipeSeeking || seekMouseArea.pressed
    property real initialPosition: 0
    property real initialDuration: 0
    readonly property real displayedPosition: previewSeeking ? seekPreviewPosition
            : (!sessionActive ? initialPosition : resumePending ? resumePosition : player.position)
    readonly property real displayedDuration: player.duration > 0 && sessionActive ? player.duration : initialDuration
    property bool osdVisible: true
    property bool hideOsdAfterPlaybackStarts: false
    readonly property bool controlPressed: gestureArea.pressed || seekMouseArea.pressed || resetZoomButton.pressed ||
            zoomInButton.pressed || zoomOutButton.pressed || closeButton.pressed ||
            backwardButton.pressed || playButton.pressed || forwardButton.pressed

    readonly property bool playing: player.playbackState === FFmpegPlayer.VideoPlayer.PlayingState
    readonly property bool paused: player.playbackState === FFmpegPlayer.VideoPlayer.PausedState
    readonly property bool loading: player.loading || player.seeking
    readonly property bool connecting: player.loading
    readonly property bool seeking: player.seeking
    // Optional properties are read individually so older host modules still load.
    readonly property bool buffering: typeof player.buffering === "boolean" && player.buffering
    readonly property real bufferProgress: typeof player.bufferProgress === "number" && isFinite(player.bufferProgress)
            ? Math.max(0, Math.min(1, player.bufferProgress)) : -1
    readonly property real downloadSpeed: typeof player.downloadSpeed === "number" && isFinite(player.downloadSpeed)
            && player.downloadSpeed >= 0 ? player.downloadSpeed : -1
    readonly property real bufferedPosition: typeof player.bufferedPosition === "number" && isFinite(player.bufferedPosition)
            && player.bufferedPosition >= 0 ? player.bufferedPosition : -1
    property bool preparingPlayback: false
    readonly property bool waiting: preparingPlayback || (sessionActive && (loading || buffering))
    readonly property real controlsHeight: controls.visible && osdVisible ? controls.height : 0
    readonly property real position: player.position
    readonly property real duration: player.duration
    property bool hasSubtitle: false
    property bool sessionActive: false
    property real resumePosition: 0
    property bool resumePending: false

    signal failed(string message)
    signal subtitleFailed(string message)
    signal progressReport(real position, real duration, bool finished)

    function openSelection(videoUrl, audioUrl, subtitleUrl, startSeconds) {
        stopAndReport()
        hasSubtitle = !!subtitleUrl && subtitleUrl.length > 0
        app.subtitleUrl = subtitleUrl
        player.subtitlesEnabled = hasSubtitle
        resumePosition = Math.max(0, startSeconds)
        resumePending = resumePosition > 0
        sessionActive = true
        resetZoom()
        var headers = /^https?:/i.test(String(videoUrl)) ? {
            "Referer": "https://www.bilibili.com/",
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        } : ({})
        player.open(videoUrl, audioUrl, headers)
        showOsdForPlayback(true)
    }

    function reportProgress(finished) {
        if (sessionActive && !resumePending && !player.loading)
            progressReport(player.position, player.duration, finished)
    }

    function stopAndReport() {
        reportProgress(false)
        sessionActive = false
        resumePending = false
        osdHideTimer.stop()
        gestureArea.cancelGesture()
        player.stop()
        app.subtitleUrl = ""
        player.clearSubtitles()
    }

    function togglePlayback() {
        if (playing) {
            player.pause()
        } else if (paused) {
            player.play()
        }
    }

    function seekTo(seconds) {
        if (sessionActive && player.duration > 0 && !player.loading)
            player.seek(Math.max(0, Math.min(player.duration, seconds)))
    }

    signal closeRequested()
    signal playbackRequested()

    function requestTogglePlayback() {
        if (sessionActive) togglePlayback()
        else playbackRequested()
    }

    onControlPressedChanged: {
        if (controlPressed)
            osdHideTimer.stop()
        else
            Qt.callLater(restartOsdTimer)
    }
    onWaitingChanged: restartOsdTimer()
    onVisibleChanged: if (!visible) stopAndReport()
    Component.onDestruction: stopAndReport()

    function restartOsdTimer() {
        osdHideTimer.stop()
        if (osdVisible && !zoomMode && !controlPressed && !waiting &&
                player.playbackState === FFmpegPlayer.VideoPlayer.PlayingState)
            osdHideTimer.start()
    }

    function setOsdVisible(visible) {
        osdHideTimer.stop()
        hideOsdAfterPlaybackStarts = false
        osdVisible = visible || zoomMode
    }

    function showOsdForPlayback(initiatedPlayback) {
        osdHideTimer.stop()
        hideOsdAfterPlaybackStarts = false
        osdVisible = true
        if (player.playbackState === FFmpegPlayer.VideoPlayer.PlayingState)
            restartOsdTimer()
        else
            hideOsdAfterPlaybackStarts = initiatedPlayback &&
                    player.playbackState === FFmpegPlayer.VideoPlayer.LoadingState
    }

    function zoomIn() {
        gestureArea.cancelGesture()
        zoomMode = true
        setOsdVisible(true)
        zoomLevel += 0.25
    }

    function zoomOut() {
        zoomLevel = Math.max(0, zoomLevel - 0.25)
        if (zoomLevel === 0)
            resetZoom()
    }

    function resetZoom() {
        zoomMode = false
        zoomLevel = 0
        panX = 0
        panY = 0
        showOsdForPlayback(false)
    }

    function resolvedTitle() {
        if (displayTitle.trim().length)
            return displayTitle
        var sourceText = player.source.toString()
        if (!sourceText.length)
            return "FFmpeg Player"
        var path = sourceText.split(/[?#]/)[0]
        var name = path.substring(path.lastIndexOf("/") + 1)
        try { name = decodeURIComponent(name) } catch (e) {}
        return name || path || "FFmpeg Player"
    }

    function formatTime(value) {
        var seconds = Math.max(0, Math.floor(value || 0))
        var hours = Math.floor(seconds / 3600)
        var minutes = Math.floor((seconds % 3600) / 60)
        var remainder = seconds % 60
        function twoDigits(number) { return number < 10 ? "0" + number : "" + number }
        return hours > 0
                ? hours + ":" + twoDigits(minutes) + ":" + twoDigits(remainder)
                : twoDigits(minutes) + ":" + twoDigits(remainder)
    }

    Item {
        id: videoViewport
        anchors.fill: parent
        clip: true

        FFmpegPlayer.VideoPlayer {
            id: player
            objectName: "embeddedVideoPlayer"
            subtitleSource: app.subtitleUrl
            subtitleFontFile: app.subtitleFontUrl
            // The edge bar is drawn by app.edgeProgressOverlay so it can show
            // the buffered range independently from the played range.
            progressBarEnabled: false
            progressBarPosition: app.previewSeeking ? app.seekPreviewPosition : -1
            anchors.fill: parent
            scale: Math.pow(2, app.zoomLevel)
            transformOrigin: Item.Center
            transform: Translate { x: app.panX; y: app.panY }
            onSourceChanged: {
                gestureArea.cancelGesture()
                app.resetZoom()
                app.setOsdVisible(true)
            }
            onPlaybackStateChanged: {
                if (app.resumePending && playbackState === FFmpegPlayer.VideoPlayer.PlayingState) {
                    app.resumePending = false
                    if (duration <= 0 || app.resumePosition < duration)
                        seek(app.resumePosition)
                }
                if (playbackState === FFmpegPlayer.VideoPlayer.PausedState)
                    app.reportProgress(false)

                if (player.loading || player.playbackState === FFmpegPlayer.VideoPlayer.StoppedState ||
                        (player.playbackState !== FFmpegPlayer.VideoPlayer.PlayingState && player.boosted))
                    gestureArea.cancelGesture()
                if (app.hideOsdAfterPlaybackStarts && player.playbackState === FFmpegPlayer.VideoPlayer.PlayingState) {
                    app.hideOsdAfterPlaybackStarts = false
                    app.restartOsdTimer()
                } else if (app.hideOsdAfterPlaybackStarts && player.playbackState === FFmpegPlayer.VideoPlayer.StoppedState) {
                    app.hideOsdAfterPlaybackStarts = false
                }
            }
            onEndOfMedia: {
                app.reportProgress(true)
                app.sessionActive = false
            }
            onErrorOccurred: {
                app.sessionActive = false
                app.resumePending = false
                app.failed(error)
            }
            onSubtitleErrorChanged: {
                if (subtitleErrorString.length > 0)
                    app.subtitleFailed(subtitleErrorString)
            }
            onVisibleChanged: if (!visible) gestureArea.cancelGesture()
            onEnabledChanged: if (!enabled) gestureArea.cancelGesture()
            Component.onDestruction: endBoost()
        }

        Image {
            anchors.fill: parent
            source: app.coverSource
            visible: app.showCover
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }

        Item {
            id: edgeProgressOverlay
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.max(0, app.edgeProgressHeight)
            visible: app.edgeProgressEnabled && !app.zoomMode && app.sessionActive &&
                     app.duration > 0 && (app.playing || app.paused) && height > 0
            z: 1

            Rectangle {
                anchors.fill: parent
                color: app.edgeProgressBackgroundColor
            }

            Rectangle {
                id: edgeBufferedProgress
                anchors.verticalCenter: parent.verticalCenter
                readonly property real startFraction: app.sessionActive && player.duration > 0 &&
                        isFinite(player.duration) && isFinite(player.position)
                        ? Math.max(0, Math.min(1, player.position / player.duration)) : 0
                readonly property real endFraction: app.bufferedPosition >= 0 && player.duration > 0 &&
                        isFinite(player.duration)
                        ? Math.max(startFraction, Math.min(1, app.bufferedPosition / player.duration)) : startFraction
                x: parent.width * startFraction
                width: parent.width * (endFraction - startFraction)
                height: parent.height
                color: "#8d969f"
            }

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: player.duration > 0
                       ? parent.width * Math.max(0, Math.min(1, app.displayedPosition / player.duration))
                       : 0
                height: parent.height
                color: app.edgeProgressColor
            }
        }

        MouseArea {
            id: gestureArea
            objectName: "gestureArea"
            anchors.fill: parent
            enabled: !app.zoomMode
            pressAndHoldInterval: 400
            property bool held: false
            property bool moved: false
            property bool gestureValid: false
            // 0：未定方向；1：横向跳转；2：纵向控制层手势。
            property int dragMode: 0
            property real startX: 0
            property real startY: 0
            property real startPosition: 0

            function cancelGesture() {
                gestureValid = false
                moved = true
                dragMode = 0
                player.endBoost()
            }

            function updateSeekPreview(x) {
                var seconds = isFinite(app.seekSecondsPerWidth) && app.seekSecondsPerWidth > 0
                        ? app.seekSecondsPerWidth : 60
                app.seekPreviewPosition = Math.max(0, Math.min(player.duration,
                        startPosition + (x - startX) / Math.max(1, width) * seconds))
            }

            onEnabledChanged: if (!enabled) cancelGesture()
            onPressed: {
                held = false
                moved = false
                gestureValid = true
                dragMode = 0
                startX = mouse.x
                startY = mouse.y
                startPosition = player.position
            }
            onPositionChanged: {
                if (!pressed || !gestureValid)
                    return
                var dx = Math.abs(mouse.x - startX)
                var dy = Math.abs(mouse.y - startY)
                var threshold = Qt.styleHints.startDragDistance
                if (dx > threshold || dy > threshold) {
                    moved = true
                    if (held) {
                        cancelGesture()
                        return
                    }
                    if (dragMode === 0) {
                        if (dx > dy * 1.25 && !player.loading && player.duration > 0 &&
                                (player.playbackState === FFmpegPlayer.VideoPlayer.PlayingState ||
                                 player.playbackState === FFmpegPlayer.VideoPlayer.PausedState))
                            dragMode = 1
                        else if (dy > dx * 1.25)
                            dragMode = 2
                    }
                }
                if (dragMode === 1)
                    updateSeekPreview(mouse.x)
            }
            onPressAndHold: {
                if (app.holdToBoost && gestureValid && !moved &&
                        player.playbackState === FFmpegPlayer.VideoPlayer.PlayingState) {
                    held = true
                    player.beginBoost()
                }
            }
            onReleased: {
                player.endBoost()
                if (!gestureValid)
                    return
                if (dragMode === 1) {
                    updateSeekPreview(mouse.x)
                    player.seek(app.seekPreviewPosition)
                    dragMode = 0
                    return
                }
                var deltaX = mouse.x - startX
                var deltaY = mouse.y - startY
                if (!held && dragMode === 2 && Math.abs(deltaY) >= Math.max(40, height * 0.07) &&
                        Math.abs(deltaY) > Math.abs(deltaX) * 1.25)
                    app.setOsdVisible(deltaY > 0)
            }
            onCanceled: cancelGesture()
            onClicked: {
                if (app.tapToToggle && gestureValid && !held && !moved) {
                    app.requestTogglePlayback()
                    app.setOsdVisible(!app.osdVisible)
                }
            }
        }
    }

    Connections {
        target: app.Window.window
        function onActiveChanged() {
            if (app.Window.window && !app.Window.window.active)
                gestureArea.cancelGesture()
        }
    }

    Timer {
        id: osdHideTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (!app.zoomMode && !app.controlPressed && !app.waiting &&
                    player.playbackState === FFmpegPlayer.VideoPlayer.PlayingState)
                app.osdVisible = false
        }
    }

    MouseArea {
        id: zoomPanArea
        anchors.fill: parent
        enabled: app.zoomMode
        z: 1
        property real lastX: 0
        property real lastY: 0
        onPressed: {
            lastX = mouse.x
            lastY = mouse.y
        }
        onPositionChanged: {
            if (!pressed)
                return
            app.panX += mouse.x - lastX
            app.panY += mouse.y - lastY
            lastX = mouse.x
            lastY = mouse.y
        }
    }

    Timer {
        interval: 15000
        repeat: true
        running: app.sessionActive && app.playing
        onTriggered: app.reportProgress(false)
    }

    Text {
        id: gestureIndicator
        objectName: "gestureIndicator"
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 12 * app.uiScale
        anchors.topMargin: 6 * app.uiVerticalScale
        // 保留 BiliPocket 当前的长按倍速提示样式。
        visible: player.boosted
        text: Number(player.playbackRate).toString() + "×"
        z: 4
        color: "white"
        font.family: Theme.fontFamily
        font.pixelSize: 14 * app.uiScale
        style: Text.Outline
        styleColor: "#aa000000"
    }

    Rectangle {
        id: seekPreviewPill
        anchors.top: parent.top
        anchors.topMargin: 8 * app.uiVerticalScale
        anchors.horizontalCenter: parent.horizontalCenter
        visible: app.swipeSeeking
        width: seekPreviewText.implicitWidth + 18 * app.uiScale
        height: 24 * app.uiScale
        radius: 12 * app.uiScale
        color: "black"
        opacity: 0.75
        z: 4

        Text {
            id: seekPreviewText
            anchors.centerIn: parent
            color: "white"
            font.family: Theme.fontFamily
            font.pixelSize: 14 * app.uiScale
            text: app.formatTime(app.seekPreviewPosition) + " / " + app.formatTime(player.duration)
        }
    }

    Rectangle {
        id: errorLabel
        objectName: "errorLabel"
        property string message: {
            var messages = []
            if (!player.loading && player.errorString.length)
                messages.push(player.errorString)
            if (player.subtitleErrorString.length)
                messages.push("字幕：" + player.subtitleErrorString)
            return messages.join("\n")
        }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: controls.top
        anchors.bottomMargin: (player.boosted ? 38 : 10) * app.uiVerticalScale
        width: Math.min(parent.width - 80 * app.uiScale, errorText.implicitWidth + 18 * app.uiScale)
        height: Math.max(24 * app.uiVerticalScale, errorText.implicitHeight + 8 * app.uiVerticalScale)
        visible: message.length > 0
        z: 4
        radius: 12 * app.uiScale
        color: "#333333"
        opacity: 0.85

        Text {
            id: errorText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 9 * app.uiScale
            anchors.rightMargin: 9 * app.uiScale
            anchors.verticalCenter: parent.verticalCenter
            text: errorLabel.message
            textFormat: Text.PlainText
            color: "white"
            font.family: Theme.fontFamily
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 13 * app.uiScale
        }
    }

    Column {
        id: zoomControls
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 16 * app.uiScale
        anchors.topMargin: 10 * app.uiVerticalScale
        spacing: 8 * app.uiVerticalScale
        z: 3
        opacity: app.osdVisible ? 1 : 0
        enabled: app.osdVisible
        Behavior on opacity { NumberAnimation { duration: 250 } }

        PlayerButton {
            id: resetZoomButton
            objectName: "resetZoomButton"
            width: 28 * app.uiScale
            height: 28 * app.uiScale
            onClicked: app.resetZoom()
            contentItem: Text {
                text: "↺"
                color: "#f4f6f8"
                font.family: Theme.fontFamily
                font.pixelSize: 18 * app.uiScale
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 5 * app.uiScale
                color: resetZoomButton.pressed ? "#dc263548" : "#a6101620"
            }
        }

        PlayerButton {
            id: zoomInButton
            objectName: "zoomInButton"
            width: 28 * app.uiScale
            height: 28 * app.uiScale
            onClicked: app.zoomIn()
            contentItem: Text {
                text: "+"
                color: "#f4f6f8"
                font.family: Theme.fontFamily
                font.pixelSize: 18 * app.uiScale
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 5 * app.uiScale
                color: zoomInButton.pressed ? "#dc263548" : "#a6101620"
            }
        }

        PlayerButton {
            id: zoomOutButton
            objectName: "zoomOutButton"
            visible: app.zoomMode && app.zoomLevel > 0
            width: 28 * app.uiScale
            height: 28 * app.uiScale
            onClicked: app.zoomOut()
            contentItem: Text {
                text: "−"
                color: "#f4f6f8"
                font.family: Theme.fontFamily
                font.pixelSize: 18 * app.uiScale
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 5 * app.uiScale
                color: zoomOutButton.pressed ? "#dc263548" : "#a6101620"
            }
        }
    }

    Item {
        id: closeOverlay
        anchors.fill: parent
        z: 3
        opacity: app.osdVisible ? 1 : 0
        enabled: app.osdVisible
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 250 } }

        PlayerButton {
            id: closeButton
            objectName: "closeButton"
            x: 10 * app.uiScale
            y: 10 * app.uiVerticalScale
            width: 28 * app.uiScale
            height: width
            onClicked: { app.stopAndReport(); app.closeRequested() }
            contentItem: Text {
                text: "‹"
                color: "#e8edf2"
                font.family: Theme.fontFamily
                font.pixelSize: 24 * app.uiScale
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 5 * app.uiScale
                color: closeButton.pressed ? "#dc263548" : "#a6101620"
            }
        }
    }

    Rectangle {
        id: controls
        objectName: "controls"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 92 * app.uiVerticalScale
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#00151c26" }
            GradientStop { position: 0.35; color: "#80151c26" }
            GradientStop { position: 1.0; color: "#dc101620" }
        }
        z: 2
        visible: !app.zoomMode
        opacity: app.osdVisible ? 1 : 0
        enabled: app.osdVisible
        Behavior on opacity { NumberAnimation { duration: 250 } }

        Column {
            id: controlContent
            anchors.fill: parent
            anchors.leftMargin: Math.max(8 * app.uiScale, parent.width * 0.025)
            anchors.rightMargin: Math.max(8 * app.uiScale, parent.width * 0.025)
            anchors.topMargin: 6 * app.uiVerticalScale
            anchors.bottomMargin: 6 * app.uiVerticalScale
            spacing: 3 * app.uiVerticalScale

            Item {
                id: titleRow
                width: parent.width
                height: 18 * app.uiVerticalScale

                Text {
                    anchors.fill: parent
                    text: app.resolvedTitle()
                    color: "#f4f6f8"
                    font.family: Theme.fontFamily
                    font.pixelSize: 12 * app.uiScale
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Item {
                id: seekRow
                width: parent.width
                height: 20 * app.uiVerticalScale

                Text {
                    id: elapsedLabel
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(36 * app.uiScale, implicitWidth)
                    text: app.formatTime(app.displayedPosition)
                    color: "#e6eaf0"
                    font.pixelSize: 10 * app.uiScale
                    font.family: "monospace"
                    verticalAlignment: Text.AlignVCenter
                }

                Item {
                    id: seekTrack
                    anchors.left: elapsedLabel.right
                    anchors.right: remainingLabel.left
                    anchors.leftMargin: 12 * app.uiScale
                    anchors.rightMargin: 12 * app.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 3 * app.uiVerticalScale
                        radius: 2 * app.uiScale
                        color: "#70dbe4ee"
                    }

                    Rectangle {
                        id: bufferedTrack
                        objectName: "bufferedTrack"
                        anchors.verticalCenter: parent.verticalCenter
                        // Keep the cache tied to the actual position during drag previews.
                        readonly property real startFraction: app.sessionActive && player.duration > 0 &&
                                isFinite(player.duration) && isFinite(player.position)
                                ? Math.max(0, Math.min(1, player.position / player.duration)) : 0
                        readonly property real endFraction: app.bufferedPosition >= 0 && player.duration > 0 &&
                                isFinite(player.duration)
                                ? Math.max(startFraction, Math.min(1, app.bufferedPosition / player.duration)) : startFraction
                        x: parent.width * startFraction
                        width: app.sessionActive ? parent.width * (endFraction - startFraction) : 0
                        height: 3 * app.uiVerticalScale
                        radius: 2 * app.uiScale
                        color: "#c0dbe4ee"
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: app.displayedDuration > 0
                               ? parent.width * Math.max(0, Math.min(1, app.displayedPosition / app.displayedDuration))
                               : 0
                        height: 3 * app.uiVerticalScale
                        radius: 2 * app.uiScale
                        color: "#39a9ff"
                    }

                    Rectangle {
                        width: 8 * app.uiScale
                        height: width
                        radius: width / 2
                        y: (parent.height - height) / 2
                        x: {
                            var fraction = app.displayedDuration > 0
                                    ? Math.max(0, Math.min(1, app.displayedPosition / app.displayedDuration))
                                    : 0
                            return Math.max(0, Math.min(parent.width - width, fraction * parent.width - width / 2))
                        }
                        color: "#39a9ff"
                    }

                    MouseArea {
                        id: seekMouseArea
                        objectName: "seekMouseArea"
                        anchors.fill: parent
                        enabled: !player.loading && player.duration > 0
                        onPressed: app.seekPreviewPosition = Math.max(0, Math.min(1, mouse.x / width)) * player.duration
                        onPositionChanged: {
                            if (pressed)
                                app.seekPreviewPosition = Math.max(0, Math.min(1, mouse.x / width)) * player.duration
                        }
                        onReleased: player.seek(app.seekPreviewPosition)
                    }
                }

                Text {
                    id: remainingLabel
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(36 * app.uiScale, implicitWidth)
                    text: app.formatTime(app.displayedDuration)
                    color: "#e6eaf0"
                    font.pixelSize: 10 * app.uiScale
                    font.family: "monospace"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Item {
                id: transportRow
                width: parent.width
                height: parent.height - titleRow.height - seekRow.height - parent.spacing * 2

                Row {
                    anchors.centerIn: parent
                    spacing: 8 * app.uiScale

                    PlayerButton {
                        id: backwardButton
                        width: 36 * app.uiScale
                        height: 32 * app.uiVerticalScale
                        onClicked: player.seekBackward(10)
                        contentItem: PlayerTransportIcon { direction: -1; iconSize: 20 * app.uiScale }
                        background: Rectangle {
                            radius: 5 * app.uiScale
                            color: backwardButton.pressed ? "#dc263548" : "transparent"
                        }
                    }

                    PlayerButton {
                        id: playButton
                        objectName: "playButton"
                        width: 36 * app.uiScale
                        height: 32 * app.uiVerticalScale
                        onClicked: {
                            var startsPlayback = player.playbackState === FFmpegPlayer.VideoPlayer.PausedState ||
                                    player.playbackState === FFmpegPlayer.VideoPlayer.StoppedState
                            app.requestTogglePlayback()
                            app.showOsdForPlayback(startsPlayback)
                        }
                        contentItem: PlayerTransportIcon {
                            playing: app.playing
                            iconSize: 20 * app.uiScale
                        }
                        background: Rectangle {
                            radius: 5 * app.uiScale
                            color: playButton.pressed ? "#dc263548" : "transparent"
                        }
                    }

                    PlayerButton {
                        id: forwardButton
                        width: 36 * app.uiScale
                        height: 32 * app.uiVerticalScale
                        onClicked: player.seekForward(10)
                        contentItem: PlayerTransportIcon { direction: 1; iconSize: 20 * app.uiScale }
                        background: Rectangle {
                            radius: 5 * app.uiScale
                            color: forwardButton.pressed ? "#dc263548" : "transparent"
                        }
                    }
                }

                PlayerButton {
                    id: subtitleButton
                    objectName: "subtitleButton"
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48 * app.uiScale
                    height: 28 * app.uiVerticalScale
                    checked: app.hasSubtitle && app.subtitlesEnabled
                    enabled: app.hasSubtitle
                    Accessible.name: checked ? "关闭字幕" : "开启字幕"
                    onClicked: {
                        app.subtitlesEnabled = !app.subtitlesEnabled
                        app.restartOsdTimer()
                    }
                    contentItem: Text {
                        text: "字幕"
                        color: !subtitleButton.enabled ? "#777f89" : subtitleButton.checked ? "#39a9ff" : "#edf1f5"
                        font.family: Theme.fontFamily
                        font.pixelSize: 12 * app.uiScale
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle { radius: 4 * app.uiScale; color: "transparent" }
                }

                PlayerButton {
                    id: speedButton
                    objectName: "speedButton"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 46 * app.uiScale
                    height: 28 * app.uiVerticalScale
                    onClicked: {
                        var rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                        var index = 0
                        for (var i = 0; i < rates.length; ++i) {
                            if (Math.abs(rates[i] - player.playbackRate) < 0.001) {
                                index = i
                                break
                            }
                        }
                        player.playbackRate = rates[(index + 1) % rates.length]
                        app.restartOsdTimer()
                    }
                    contentItem: Text {
                        text: Number(player.playbackRate).toString() + "×"
                        color: player.playbackRate !== 1.0 ? "#39a9ff" : "#edf1f5"
                        font.family: Theme.fontFamily
                        font.pixelSize: 12 * app.uiScale
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle { radius: 4 * app.uiScale; color: "transparent" }
                }
            }
        }
    }
}
