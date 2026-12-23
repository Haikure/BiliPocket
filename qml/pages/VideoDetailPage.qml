// reuseItems 需要 QtQuick 2.15（Qt 5.15）
import QtQuick 2.15
// 封面圆角矩形仍用 OpacityMask：provider 的 round/ 只支持圆形裁剪
import QtGraphicalEffects 1.12
import BiliPlugin 1.0
import "../components" as Components
import "../js/RichText.js" as RichText
import "../js/ImageUrl.js" as ImageUrl
import ".."

Rectangle {
    id: detailPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.detailBg
    readonly property int contentInset: Theme.wide ? Theme.px(12) : 8
    readonly property int contentInnerW: Math.max(0, width - contentInset * 2)

    property var controller: null
    property string bvid: ""
    property int detailSessionId: 0
    property bool fullTitleVisible: false
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property bool _heroImagesReady: false
    property bool fullPartTitleVisible: false
    property string fullPartTitleText: ""
    property bool _titleSheetIsPart: false
    property bool relatedExpanded: false
    property bool relatedImagesDeferred: false
    property bool relatedSectionNearViewport: false
    property bool relatedSectionReady: false

    // 清晰度选择（默认16）
    property int selectedQuality: 16
    property var availableQualities: [16, 32, 64]

    function qualityLabel(qn) {
        switch (qn) {
        case 0: return "仅音频";
        case 16: return "360P";
        case 32: return "480P";
        case 64: return "720P";
        case 80: return "1080P";
        case 112: return "1080P+";
        case 116: return "1080P60";
        case 120: return "4K";
        case 125: return "HDR";
        default: return qn + "P";
        }
    }

    function openVideoLink(link) {
        if (!link || !controller || !controller.video || !controller.video.resolveVideoLink) return
        controller.video.resolveVideoLink(link)
    }

    // 圆形裁剪由 image provider 的 round/ 前缀完成，无需 OpacityMask
    // 统一取 48x48，与其他页面头像共用缓存键
    function avatarImageSource(url) {
        if (!url) return ""
        var s = String(url)
        if (s.indexOf("image://") === 0 || s.indexOf("data:image/") === 0) return s
        return "image://bili/round/size/48x48/" + encodeURIComponent(s)
    }

    function updateQualities() {
        if (controller && controller.acceptQualities && controller.acceptQualities.length > 0) {
            availableQualities = controller.acceptQualities;
        } else {
            availableQualities = [16, 32, 64, 0];
        }
        if (availableQualities.indexOf(selectedQuality) < 0) {
            selectedQuality = availableQualities[0];
        }
        if (rootRef) {
            rootRef.playQualitySelected = selectedQuality;
        }
    }

    signal backClicked()
    signal homeRequested()
    signal playRequested(int quality)
    signal commentsRequested()
    signal downloadsRequested()
    signal upRequested(var mid, var aid)
    signal seasonRequested(var props)
    signal videoSelected(string bvid)

    function reportRecentViewForCurrentSession() {
        if (!rootRef || !controller || detailSessionId <= 0) return
        if (rootRef.reportedDetailSessions[detailSessionId]) return
        var reported = rootRef.reportedDetailSessions
        reported[detailSessionId] = true
        rootRef.reportedDetailSessions = reported
        controller.video.reportCurrentVideoAsRecentViewIfNeeded()
    }

    function captureLoadedDetailSnapshot() {
        if (!controller || !controller.video || !controller.video.captureCurrentVideoDetail) return
        if (!controller.videoBvid || controller.videoBvid.length === 0) return
        controller.video.captureCurrentVideoDetail()
    }

    function restoreCachedDetailIfAvailable() {
        if (!controller || !controller.video || !controller.video.restoreCachedVideoDetail) return false
        if (!bvid || bvid.length === 0) return false
        _restoringCachedDetail = true
        var restored = controller.video.restoreCachedVideoDetail(bvid)
        _restoringCachedDetail = false
        if (restored) {
            _pendingRefreshBvid = ""
            _refreshDispatchQueued = false
            _needRestorePartAfterRefresh = false
            if (controller.videoCid > 0 && (!controller.acceptQualities || controller.acceptQualities.length === 0)) {
                controller.playback.fetchAcceptQualities(detailPage.selectedQuality)
                controller.favorite.fetchFavoriteStatus()
                controller.favorite.fetchCoinStatus()
                controller.favorite.fetchLikeStatus()
                controller.favorite.fetchWatchLaterStatus()
                detailPage.reportRecentViewForCurrentSession()
            }
        }
        return restored
    }

    // 分P列表横向滚动位置
    property real savedPartListX: (rootRef && bvid && rootRef.detailPartListXCache && rootRef.detailPartListXCache[bvid] !== undefined)
                              ? rootRef.detailPartListXCache[bvid]
                              : 0

    property int savedPartIndex: 0
    property int savedPartCid: 0
    property bool _needRestorePartAfterRefresh: false
    property bool _restoringPartNow: false
    property bool _restoringCachedDetail: false
    property bool _completed: false
    property int skeletonPaintToken: 0

    onBvidChanged: {
        _heroImagesReady = _completed && visible && !pageTransitionActive
        captureLoadedDetailSnapshot()
        skeletonPaintToken += 1
        savedPartListX = (rootRef && bvid && rootRef.detailPartListXCache && rootRef.detailPartListXCache[bvid] !== undefined)
                         ? rootRef.detailPartListXCache[bvid]
                         : 0
        savedPartIndex = 0
        savedPartCid = 0
        _needRestorePartAfterRefresh = false
        _restoringPartNow = false
        fullTitleVisible = false
        fullPartTitleVisible = false
        relatedExpanded = false
        if (!restoreCachedDetailIfAvailable()) {
            refreshDetail(true)
        }
        syncDownloadPublishedStatus()
    }

    onSavedPartListXChanged: {
        if (rootRef && bvid && rootRef.detailPartListXCache) {
            rootRef.detailPartListXCache[bvid] = savedPartListX
        }
    }
    property bool favoritePickerVisible: false
    property bool subtitlePickerVisible: false
    property bool coinPickerVisible: false
    property bool coinSelectLike: false
    readonly property bool heroImagesActive: visible && _heroImagesReady
    readonly property bool relatedImagesActive: heroImagesActive && relatedExpanded && !relatedImagesDeferred && relatedSectionNearViewport
    readonly property bool detailContentReady: controller && controller.videoBvid === detailPage.bvid && controller.videoTitle.length > 0
    readonly property var downloadQueueObj: controller ? controller.downloadQueue : null
    readonly property int downloadQueueRevision: downloadQueueObj && downloadQueueObj.revision !== undefined
                                                 ? downloadQueueObj.revision : 0
    readonly property string activeDownloadVideoKey: detailContentReady && controller
                                                     ? (detailPage.bvid + ":" + (controller.videoCid || 0) + ":" + detailPage.selectedQuality)
                                                     : ""
    readonly property var downloadStatus: {
        // 依赖 downloadQueueRevision 实现队列/磁盘状态实时同步；
        // 不以 visible 短路，避免异步预加载阶段（visible=false）先落为 none，
        // 切入可见首帧再触发 ColorAnimation 导致已下载底色闪烁。
        var _rev = downloadQueueRevision
        if (!detailContentReady || !controller || !downloadQueueObj || !downloadQueueObj.taskStatusForVideo) {
            return ({
                state: "none",
                taskId: "",
                inQueue: false,
                exactMatch: false,
                quality: detailPage.selectedQuality,
                progress: 0,
                visualProgress: 0,
                status: "",
                kind: ""
            })
        }
        var cid = controller.videoCid || 0
        if (!detailPage.bvid || cid <= 0) {
            return ({
                state: "none",
                taskId: "",
                inQueue: false,
                exactMatch: false,
                quality: detailPage.selectedQuality,
                progress: 0,
                visualProgress: 0,
                status: "",
                kind: ""
            })
        }
        return downloadQueueObj.taskStatusForVideo(detailPage.bvid, cid, detailPage.selectedQuality)
    }

    function syncDownloadPublishedStatus() {
        if (downloadQueueObj && downloadQueueObj.syncPublished) {
            downloadQueueObj.syncPublished()
        }
    }

    function handleDownloadButtonClicked() {
        if (!controller || !detailContentReady) return
        var st = downloadStatus
        var state = st ? (st.state || "none") : "none"
        var taskId = st ? (st.taskId || "") : ""
        var exact = st ? !!st.exactMatch : false
        var inQueue = st ? !!st.inQueue : false

        if (state === "error") {
            if (inQueue && taskId.length > 0 && downloadQueueObj && downloadQueueObj.resumeTask) {
                downloadQueueObj.resumeTask(taskId)
                controller.toastMessage("正在重试下载")
            } else {
                controller.up.downloadVideoToDisk(detailPage.selectedQuality)
            }
            return
        }
        if (state === "paused") {
            if (inQueue && taskId.length > 0 && downloadQueueObj && downloadQueueObj.resumeTask) {
                downloadQueueObj.resumeTask(taskId)
                controller.toastMessage("已继续下载")
            } else {
                controller.up.downloadVideoToDisk(detailPage.selectedQuality)
            }
            return
        }
        if (state === "complete") {
            if (!exact) {
                controller.up.downloadVideoToDisk(detailPage.selectedQuality)
            } else {
                controller.toastMessage("该视频已下载，长按管理缓存")
            }
            return
        }
        if (state === "queued" || state === "resolving" || state === "downloading"
                || state === "merging" || state === "subtitle" || state === "saving") {
            if (!exact) {
                controller.up.downloadVideoToDisk(detailPage.selectedQuality)
            } else {
                controller.toastMessage("正在下载中，长按查看队列")
            }
            return
        }
        controller.up.downloadVideoToDisk(detailPage.selectedQuality)
    }

    onRelatedExpandedChanged: {
        if (!relatedExpanded) {
            relatedImagesDeferred = false
            relatedSectionNearViewport = false
            relatedImageResumeTimer.stop()
            return
        }
        updateRelatedSectionNearViewport()
        if (mainFlick && mainFlick.moving) {
            deferRelatedImages()
        } else {
            relatedImagesDeferred = false
            relatedImageResumeTimer.stop()
        }
        Qt.callLater(function() {
            detailPage.updateRelatedSectionNearViewport()
            if (mainFlick && mainFlick.moving) {
                detailPage.deferRelatedImages()
            } else {
                detailPage.relatedImagesDeferred = false
            }
        })
    }

    function updateRelatedSectionNearViewport() {
        if (!relatedExpanded || !relatedSectionReady) {
            relatedSectionNearViewport = false
            return
        }

        var sectionTop = relatedSection.y
        var sectionBottom = sectionTop + relatedSection.height
        var viewportTop = mainFlick.contentY - 120
        var viewportBottom = mainFlick.contentY + mainFlick.height + 160
        relatedSectionNearViewport = sectionBottom >= viewportTop && sectionTop <= viewportBottom
    }

    function deferRelatedImages() {
        if (!relatedExpanded) return
        relatedImageResumeTimer.stop()
        relatedImagesDeferred = true
    }

    function resumeRelatedImagesSoon() {
        if (!relatedExpanded) return
        updateRelatedSectionNearViewport()
        relatedImageResumeTimer.restart()
    }

    function restorePartListPosition() {
        if (!videoPartList || !videoPartList.visible) return;
        if (savedPartListX <= 0) return;
        Qt.callLater(function() {
            videoPartList.contentX = savedPartListX;
            Qt.callLater(function() {
                videoPartList.contentX = savedPartListX;
                Qt.callLater(function() {
                    videoPartList.contentX = savedPartListX;
                })
            })
        })
    }

    readonly property color primaryColor: Theme.detailAccent
    readonly property color primaryLight: Theme.detailAccentLight
    readonly property color primaryDark: Theme.detailAccentDark
    readonly property color surfaceColor: Theme.bgSecondary
    readonly property color surfaceBorder: Theme.border

    // ═══════════════════════════════════════════════════════════
    // 背景渐变
    // ═══════════════════════════════════════════════════════════
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.detailBg }
            GradientStop { position: 0.5; color: Theme.bgPrimary }
            GradientStop { position: 1.0; color: Theme.detailBg }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 顶部浮动返回控件
    // ═══════════════════════════════════════════════════════════
    function dismissActivePopup() {
        if (fullPartTitleVisible) { fullPartTitleVisible = false; return true }
        if (fullTitleVisible) { fullTitleVisible = false; return true }
        if (coinPickerVisible) { coinPickerVisible = false; return true }
        if (favoritePickerVisible) { favoritePickerVisible = false; return true }
        if (subtitlePickerVisible) { subtitlePickerVisible = false; return true }
        return false
    }

    Components.TitleBar {
        id: topBar
        title: "视频详情"
        onBackClicked: {
            if (!detailPage.dismissActivePopup()) detailPage.backClicked()
        }
        onHomeClicked: detailPage.homeRequested()
    }

    // ═══════════════════════════════════════════════════════════
    // 主内容区（垂直滑动）
    // ═══════════════════════════════════════════════════════════
    Flickable {
        id: mainFlick
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: topBar.bottom
        anchors.bottom: parent.bottom
        contentHeight: mainColumn.height
        flickableDirection: Flickable.VerticalFlick
        clip: true
        boundsBehavior: Flickable.DragOverBounds
        onContentYChanged: detailPage.updateRelatedSectionNearViewport()
        onMovementStarted: detailPage.deferRelatedImages()
        onFlickStarted: detailPage.deferRelatedImages()
        onMovementEnded: detailPage.resumeRelatedImagesSoon()
        onFlickEnded: detailPage.resumeRelatedImagesSoon()

        Column {
            id: mainColumn
            width: parent.width
            spacing: Theme.py(5)
            topPadding: Theme.py(5)

            // ─────────────────────────────────────────────
            // Hero 区: 封面 + 主信息
            // ─────────────────────────────────────────────
            Item {
                width: detailPage.contentInnerW
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property int heroCoverW: Theme.px(110)
                readonly property int heroCoverH: Theme.py(66)
                height: Math.max(heroCoverH, heroInfoColumn.implicitHeight + Theme.py(2))

                Item {
                    id: heroSkeleton
                    anchors.fill: parent
                    visible: opacity > 0
                    opacity: detailPage.detailContentReady ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                    Rectangle {
                        width: parent.parent.heroCoverW
                        height: parent.parent.heroCoverH
                        radius: Theme.px(8)
                        color: Theme.detailSurface
                        anchors.left: parent.left
                        clip: true

                        Canvas {
                            anchors.fill: parent
                            smooth: true
                            antialiasing: true
                            property int paintToken: detailPage.skeletonPaintToken
                            Component.onCompleted: requestPaint()
                            onPaintTokenChanged: requestPaint()
                            onVisibleChanged: if (visible) requestPaint()
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.fillStyle = Qt.rgba(1, 1, 1, 0.045)
                                ctx.fillRect(0, 0, width, height)
                                ctx.strokeStyle = Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.26)
                                ctx.lineWidth = Math.max(1.4, width / 78)
                                ctx.lineCap = "round"
                                ctx.lineJoin = "round"
                                ctx.beginPath()
                                ctx.moveTo(width * 0.25, height * 0.65)
                                ctx.lineTo(width * 0.41, height * 0.44)
                                ctx.lineTo(width * 0.53, height * 0.61)
                                ctx.lineTo(width * 0.64, height * 0.47)
                                ctx.lineTo(width * 0.80, height * 0.68)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.arc(width * 0.71, height * 0.30, Math.min(width, height) * 0.06, 0, Math.PI * 2, false)
                                ctx.stroke()
                            }
                        }
                    }

                    Components.SkeletonPill {
                        anchors.left: parent.left
                        anchors.leftMargin: parent.parent.heroCoverW + Theme.px(9)
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: Theme.py(2)
                        height: Theme.py(62)
                        paintToken: detailPage.skeletonPaintToken
                        // x/w ≤1 为宽度比例，>1 为绝对像素
                        pills: [
                            { x: 0, y: 0, w: 0.94, h: Theme.py(9), color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.20) },
                            { x: 0, y: Theme.py(13), w: 0.70, h: Theme.py(9), color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.16) },
                            { x: 0, y: Theme.py(31), w: 0.48, h: Theme.py(14), color: Qt.rgba(96 / 255, 165 / 255, 250 / 255, 0.16) },
                            { x: 0, y: Theme.py(52), w: 0.28, h: Theme.py(7), color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.13) },
                            { x: 0.34, y: Theme.py(52), w: 0.24, h: Theme.py(7), color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.13) }
                        ]
                    }
                }

                // 封面容器
                Rectangle {
                    id: coverContainer
                    visible: opacity > 0
                    opacity: detailPage.detailContentReady ? 1 : 0
                    transform: Translate {
                        y: detailPage.detailContentReady ? 0 : Theme.py(3)
                        Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuad } }
                    width: parent.heroCoverW
                    height: parent.heroCoverH
                    radius: Theme.px(8)
                    color: Theme.detailSurface
                    anchors.left: parent.left
                    clip: true

                    Components.Glyph {
                        anchors.centerIn: parent
                        width: Theme.px(24); name: "clapperboard"; ink: Theme.textTertiary
                        visible: coverImage.status !== Image.Ready
                    }

                    Image {
                        id: coverImage
                        anchors.fill: parent
                        source: controller && controller.videoPic && detailPage.heroImagesActive
                        ? ImageUrl.sizedProviderSource(controller.videoPic, 320, 170) : ""
                        // 与 VideoCardCompact 封面同解码尺寸，同 URL 共享内存缓存
                        sourceSize: Theme.wide ? Qt.size(320, 180) : Qt.size(210, 140)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        visible: false
                    }

                    OpacityMask {
                        anchors.fill: coverImage
                        source: coverImage
                        opacity: coverImage.status === Image.Ready ? 1 : 0
                        maskSource: Rectangle {
                            width: coverImage.width
                            height: coverImage.height
                            radius: coverContainer.radius
                            antialiasing: true
                            visible: false
                        }
                        Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                    }

                    // 渐变遮罩
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.5; color: "transparent" }
                            GradientStop { position: 1.0; color: Theme.bgOverlay }
                        }
                    }

                    // 时长（左下）
                    Text {
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: Theme.px(5)
                        anchors.bottomMargin: Theme.py(4)
                        text: controller ? controller.videoDuration : "00:00"
                        color: "white"
                        font.pixelSize: Theme.fontBody
                        font.family: Theme.fontFamily
                        font.bold: true
                        style: Text.Outline
                        styleColor: Qt.rgba(0, 0, 0, 0.6)
                    }

                    // 选集标签（右下）
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: Theme.px(5)
                        anchors.bottomMargin: Theme.py(4)
                        height: Theme.py(13)
                        width: collectionText.implicitWidth + Theme.px(8)
                        radius: height / 2
                        color: Qt.rgba(0, 0, 0, 0.58)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.18)
                        visible: controller && controller.video.videoPartModel() && controller.video.videoPartModel().count > 1

                        Text {
                            id: collectionText
                            anchors.centerIn: parent
                            text: "选集 " + (controller && controller.video.videoPartModel() ? controller.video.videoPartModel().count : 0) + "P"
                            color: "#F8FAFC"
                            font.pixelSize: Theme.fontSmall
                            font.family: Theme.fontFamily
                            font.bold: true
                        }
                    }
                }

                // 播放按钮（封面正中）
                Rectangle {
                    visible: detailPage.detailContentReady && opacity > 0
                    anchors.centerIn: coverContainer
                    width: Theme.py(30)
                    height: Theme.py(30)
                    radius: height / 2
                    antialiasing: true
                    color: playArea.pressed ? primaryDark : primaryColor
                    border.color: Qt.rgba(1, 1, 1, 0.4)
                    border.width: 2

                    scale: playArea.pressed ? 0.82 : 1.0
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Components.Glyph {
                        width: Theme.py(16); name: "play"; ink: Theme.textOnPrimary
                        anchors.centerIn: parent
                    }

                    MouseArea {
                        id: playArea
                        anchors.fill: parent
                        anchors.margins: -Theme.px(8)
                        onClicked: detailPage.playRequested(detailPage.selectedQuality)
                    }
                }

                // 右侧信息列
                Column {
                    id: heroInfoColumn
                    visible: opacity > 0
                    opacity: detailPage.detailContentReady ? 1 : 0
                    transform: Translate {
                        y: detailPage.detailContentReady ? 0 : Theme.py(3)
                        Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuad } }
                    anchors.left: coverContainer.right
                    anchors.leftMargin: Theme.px(9)
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: Theme.py(1)
                    spacing: Theme.py(4)

                    // 标题
                    Text {
                        id: titleText
                        width: parent.width
                        text: controller ? controller.videoTitle : ""
                        color: Theme.bright
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.sp(12)
                        font.bold: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        lineHeight: 1.15

                        opacity: controller ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 300 } }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                detailPage._titleSheetIsPart = false
                                detailPage.fullTitleVisible = true
                            }
                        }
                    }

                    // UP 主行（合作视频可横向显示多个 UP）
                    Flickable {
                        id: upStaffFlick
                        width: parent.width
                        height: Theme.py(18)
                        contentWidth: upStaffRow.width
                        contentHeight: height
                        flickableDirection: Flickable.HorizontalFlick
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        Row {
                            id: upStaffRow
                            height: parent.height
                            spacing: Theme.px(5)

                            Repeater {
                                model: controller ? controller.videoStaff : []

                                delegate: Rectangle {
                                    id: upChip
                                    property var staffItem: modelData
                                    property var staffMid: Number(staffItem.mid || 0)
                                    height: upStaffFlick.height
                                    width: Math.min(upRow.implicitWidth + Theme.px(10), upStaffFlick.width)
                                    radius: height / 2
                                    color: upArea.pressed ? Theme.accentTint : Theme.accentTint
                                    border.color: Theme.accentLine
                                    border.width: 1

                                    scale: upArea.pressed ? 0.92 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Row {
                                        id: upRow
                                        anchors.left: parent.left
                                        anchors.leftMargin: Theme.px(4)
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Theme.px(5)

                                        Rectangle {
                                            width: Theme.py(14)
                                            height: Theme.py(14)
                                            radius: height / 2
                                            color: Theme.detailSurface
                                            anchors.verticalCenter: parent.verticalCenter

                                            Image {
                                                anchors.fill: parent
                                                smooth: true
                                                mipmap: true
                                                source: staffItem.face && detailPage.heroImagesActive
                                                        ? detailPage.avatarImageSource(staffItem.face) : ""
                                                sourceSize: Qt.size(48, 48)
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                            }
                                        }

                                        Text {
                                            text: staffItem.name || "UP主"
                                            color: primaryLight
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            anchors.verticalCenter: parent.verticalCenter
                                            elide: Text.ElideRight
                                            width: Math.min(implicitWidth, Theme.wide ? Theme.px(160) : Theme.px(84))
                                        }
                                    }

                                    MouseArea {
                                        id: upArea
                                        anchors.fill: parent
                                        onClicked: {
                                            if (staffMid > 0) {
                                                detailPage.upRequested(staffMid, controller ? controller.videoAid : 0)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 统计信息行：播放 · 弹幕 · 日期
                    Row {
                        spacing: Theme.px(8)
                        height: Theme.py(12)

                        Row {
                            spacing: Theme.px(3)
                            anchors.verticalCenter: parent.verticalCenter

                            Components.Glyph {
                                width: Theme.py(12); name: "play"; ink: Theme.textTertiary
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: controller ? controller.videoViews : "0"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Row {
                            spacing: Theme.px(3)
                            anchors.verticalCenter: parent.verticalCenter

                            Components.Glyph {
                                width: Theme.py(12); name: "danmaku"; ink: Theme.textTertiary
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: controller ? controller.videoDanmaku : "0"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Text {
                            text: controller ? controller.videoPubDate : ""
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, Theme.wide ? Theme.px(140) : Theme.px(80))
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────
            // 主操作行 + 工具行：
            //   - 320x170 窄屏：上下分两行（4 操作 + 3 工具）
            //   - 800x254 宽屏：合并为单行 7 键并排，避免按钮过长且让清晰度同屏可见
            // ─────────────────────────────────────────────
            Item {
                id: controlsStrip
                width: detailPage.contentInnerW
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property int rowGap: Theme.px(6)
                readonly property int actionH: Theme.py(32)
                readonly property int toolH: Theme.wide ? actionH : Theme.py(26)
                readonly property real wideActionW: Math.floor((width - rowGap) * 4 / 7)
                height: Theme.wide ? actionH : (actionH + Theme.py(5) + toolH)

                Item {
                    id: actionRowWrap
                    x: 0
                    y: 0
                    width: Theme.wide ? controlsStrip.wideActionW : parent.width
                    height: controlsStrip.actionH

                    Row {
                        visible: detailPage.detailContentReady && opacity > 0
                        id: actionRow
                        anchors.fill: parent
                        spacing: Theme.px(6)

                        ActionButton {
                            width: (parent.width - parent.spacing * 3) / 4
                            height: actionRowWrap.height
                            iconType: "like"
                            label: controller ? controller.videoLikes : "0"
                            active: controller && controller.isLiked
                            activeColor: Theme.primaryLight
                            onTriggered: {
                                if (controller) controller.favorite.toggleLike()
                            }
                        }

                        ActionButton {
                            width: (parent.width - parent.spacing * 3) / 4
                            height: actionRowWrap.height
                            iconType: "coin"
                            label: controller ? controller.videoCoins : "0"
                            active: controller && controller.isCoined
                            activeColor: Theme.warning
                            onTriggered: {
                                if (!controller) return
                                if (controller.loggedIn === false) {
                                    controller.toastMessage("请先登录后再投币")
                                } else if (controller.isCoined) {
                                    controller.toastMessage("已经投过币了")
                                } else {
                                    detailPage.coinSelectLike = true
                                    detailPage.coinPickerVisible = true
                                }
                            }
                        }

                        ActionButton {
                            width: (parent.width - parent.spacing * 3) / 4
                            height: actionRowWrap.height
                            iconType: "star"
                            label: controller ? controller.videoFavorites : "0"
                            active: controller && controller.isFavorited
                            activeColor: Theme.primaryLight
                            onTriggered: {
                                if (!controller) return
                                if (controller.loggedIn === false) {
                                    controller.toastMessage("请先登录后再收藏")
                                } else if (controller.isFavorited) {
                                    controller.favorite.toggleFavorite()
                                } else {
                                    controller.favorite.fetchFavoriteFolders()
                                    detailPage.favoritePickerVisible = true
                                }
                            }
                        }

                        ActionButton {
                            width: (parent.width - parent.spacing * 3) / 4
                            height: actionRowWrap.height
                            iconType: "watchlater"
                            label: controller && controller.isWatchLater ? "已加" : "稍后"
                            active: controller && controller.isWatchLater
                            activeColor: primaryLight
                            onTriggered: {
                                if (controller) controller.favorite.toggleWatchLater()
                            }
                        }
                    }

                    Row {
                        visible: !detailPage.detailContentReady
                        anchors.fill: parent
                        spacing: Theme.px(6)
                        Repeater {
                            model: 4
                            Rectangle {
                                width: (parent.width - parent.spacing * 3) / 4
                                height: actionRowWrap.height
                                radius: Theme.px(8)
                                color: Qt.rgba(1, 1, 1, 0.05)
                                border.color: Qt.rgba(1, 1, 1, 0.08)
                                border.width: 1
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width * 0.6, Theme.px(42))
                                    height: Theme.py(8)
                                    radius: height / 2
                                    color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.16)
                                }
                            }
                        }
                    }
                }

                Item {
                    id: toolRowWrap
                    x: Theme.wide ? (controlsStrip.wideActionW + controlsStrip.rowGap) : 0
                    y: Theme.wide ? 0 : (controlsStrip.actionH + Theme.py(5))
                    width: Theme.wide ? Math.max(0, parent.width - x) : parent.width
                    height: controlsStrip.toolH

                    Row {
                        id: toolRow
                        anchors.fill: parent
                        spacing: Theme.px(6)
                        visible: detailPage.detailContentReady

                        ToolButton {
                            width: (parent.width - parent.spacing * 2) / 3
                            height: toolRowWrap.height
                            iconType: "comment"
                            label: "评论"
                            onTriggered: detailPage.commentsRequested()
                        }

                        DownloadButton {
                            id: detailDownloadButton
                            objectName: "detailDownloadButton"
                            width: (parent.width - parent.spacing * 2) / 3
                            height: toolRowWrap.height
                            statusInfo: detailPage.downloadStatus
                            videoKey: detailPage.activeDownloadVideoKey
                            onLongPressed: detailPage.downloadsRequested()
                            onTriggered: detailPage.handleDownloadButtonClicked()
                        }

                        ToolButton {
                            width: (parent.width - parent.spacing * 2) / 3
                            height: toolRowWrap.height
                            iconType: "subtitle"
                            label: {
                                if (controller && controller.selectedSubtitleLabel && controller.selectedSubtitleLabel.length > 0) {
                                    return "字幕·" + controller.selectedSubtitleLabel
                                }
                                return "字幕"
                            }
                            onTriggered: {
                                if (controller) controller.playback.fetchSubtitleList()
                                detailPage.subtitlePickerVisible = true
                            }
                        }
                    }

                    Row {
                        visible: !detailPage.detailContentReady
                        anchors.fill: parent
                        spacing: Theme.px(6)
                        Repeater {
                            model: 3
                            Rectangle {
                                width: (parent.width - parent.spacing * 2) / 3
                                height: toolRowWrap.height
                                radius: Theme.px(8)
                                color: Qt.rgba(1, 1, 1, 0.05)
                                border.color: Qt.rgba(1, 1, 1, 0.08)
                                border.width: 1
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width * 0.56, Theme.px(46))
                                    height: Theme.py(7)
                                    radius: height / 2
                                    color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.16)
                                }
                            }
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────
            // 清晰度选择
            // ─────────────────────────────────────────────
            Item {
                width: detailPage.contentInnerW
                anchors.horizontalCenter: parent.horizontalCenter
                height: detailPage.detailContentReady ? Theme.py(24) : 0
                visible: detailPage.detailContentReady
                clip: true

                Text {
                    id: qualityHeader
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "清晰度"
                    color: primaryLight
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontNormal
                    font.bold: true
                }

                Rectangle {
                    id: refreshChip
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.py(18)
                    width: Math.max(Theme.px(36), refreshRow.implicitWidth + Theme.px(10))
                    radius: height / 2
                    color: refreshArea.pressed ? primaryDark : Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.1)

                    scale: refreshArea.pressed ? 0.9 : 1.0
                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 100 } }

                    Row {
                        id: refreshRow
                        anchors.centerIn: parent
                        spacing: Theme.px(3)
                        Components.Glyph { width: Theme.py(10); name: "refresh-cw"; ink: Theme.detailTextBright; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "刷新"; color: Theme.detailTextBright; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSmall; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                    }

                    MouseArea {
                        id: refreshArea
                        anchors.fill: parent
                        onClicked: {
                            if (controller) controller.playback.fetchAcceptQualities(detailPage.selectedQuality)
                        }
                    }
                }

                Flickable {
                    id: qualityFlick
                    anchors.left: qualityHeader.right
                    anchors.leftMargin: Theme.px(8)
                    anchors.right: refreshChip.left
                    anchors.rightMargin: Theme.px(6)
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.py(22)
                    contentWidth: qualityRow.implicitWidth
                    contentHeight: height
                    flickableDirection: Flickable.HorizontalFlick
                    clip: true
                    boundsBehavior: Flickable.DragOverBounds

                    Row {
                        id: qualityRow
                        spacing: Theme.px(4)
                        anchors.verticalCenter: parent.verticalCenter

                        Repeater {
                            model: detailPage.availableQualities

                            Rectangle {
                                id: qualityItem
                                height: Theme.py(18)
                                width: Math.max(Theme.px(34), qItemText.implicitWidth + Theme.px(10))
                                radius: height / 2
                                // 选中项使用半透明主题色背景（与首页导航底栏选中态一致），替代实心填充
                                color: detailPage.selectedQuality === modelData
                                       ? Theme.withAlpha(primaryColor, 0.15)
                                       : Qt.rgba(1, 1, 1, 0.06)
                                border.width: 1
                                border.color: detailPage.selectedQuality === modelData
                                               ? Theme.withAlpha(primaryLight, 0.4)
                                               : Qt.rgba(1, 1, 1, 0.1)

                                scale: qualityArea.pressed ? 0.9 : 1.0
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 100 } }

                                Text {
                                    id: qItemText
                                    anchors.centerIn: parent
                                    text: qualityLabel(modelData)
                                    color: detailPage.selectedQuality === modelData
                                           ? primaryLight
                                           : Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                    font.bold: detailPage.selectedQuality === modelData
                                }

                                MouseArea {
                                    id: qualityArea
                                    anchors.fill: parent
                                    onClicked: {
                                        detailPage.selectedQuality = modelData
                                        if (detailPage.rootRef) {
                                            detailPage.rootRef.playQualitySelected = modelData
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────
            // 选集（仅多P视频）
            // ─────────────────────────────────────────────
            Item {
                id: partsSection
                width: parent.width
                height: visible ? Theme.py(84) : 0
                visible: detailPage.detailContentReady
                         && controller.video.videoPartModel() && controller.video.videoPartModel().count > 1
                clip: true

                Row {
                    id: partsHeader
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: detailPage.contentInset
                    spacing: Theme.px(5)
                    height: Theme.py(12)

                    Components.Glyph {
                        width: Theme.py(12)
                        name: "list-video"
                        ink: primaryLight
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: "选集"
                        color: primaryLight
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontNormal
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: controller && controller.video.videoPartModel()
                              ? controller.video.videoPartModel().count + "P"
                              : ""
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                ListView {
                    id: videoPartList
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: partsHeader.bottom
                    anchors.topMargin: Theme.py(5)
                    height: Theme.py(60)
                    orientation: ListView.Horizontal
                    clip: true
                    // VideoPartCard 纯属性驱动、无瞬态状态，复用安全（多P可达数百项）
                    reuseItems: true
                    spacing: Theme.spacingNormal
                    leftMargin: detailPage.contentInset
                    rightMargin: detailPage.contentInset

                    model: controller ? controller.video.videoPartModel() : null
                    visible: model && model.count > 0

                    delegate: Components.VideoPartCard {
                        pNumber: model.page
                        partTitle: model.part
                        durationText: model.durationText
                        isCurrent: controller && controller.videoCid === model.cid

                        onClicked: {
                            if (!controller) return
                            detailPage.savedPartListX = videoPartList.contentX
                            detailPage.savedPartIndex = index
                            if (controller.videoCid === model.cid) {
                                detailPage._titleSheetIsPart = true
                                detailPage.fullPartTitleText = model.part || ""
                                detailPage.fullPartTitleVisible = true
                            } else {
                                controller.up.playVideoPart(index)
                                detailPage.restorePartListPosition()
                            }
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────
            // 简介
            // ─────────────────────────────────────────────
            Rectangle {
                id: descCard
                width: detailPage.contentInnerW
                anchors.horizontalCenter: parent.horizontalCenter
                radius: Theme.px(10)
                color: surfaceColor
                border.color: surfaceBorder
                border.width: 1
                height: detailPage.detailContentReady ? descColumn.implicitHeight + Theme.py(18) : Theme.py(48)

                Canvas {
                    visible: !detailPage.detailContentReady
                    anchors.fill: parent
                    anchors.margins: Theme.px(9)
                    smooth: true
                    antialiasing: true
                    property int paintToken: detailPage.skeletonPaintToken
                    Component.onCompleted: requestPaint()
                    onPaintTokenChanged: requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        var h = Math.max(4, height * 0.26)
                        var r = h / 2
                        var headW = Math.min(width * 0.25, Theme.px(46))
                        ctx.fillStyle = Qt.rgba(96 / 255, 165 / 255, 250 / 255, 0.18)
                        ctx.beginPath()
                        ctx.roundedRect(0, 0, headW, h, r, r)
                        ctx.fill()
                        ctx.fillStyle = Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.14)
                        var widths = [width * 0.92, width * 0.76]
                        for (var i = 0; i < widths.length; ++i) {
                            var y = height * 0.42 + i * (h + height * 0.12)
                            ctx.beginPath()
                            ctx.roundedRect(0, y, widths[i], h, r, r)
                            ctx.fill()
                        }
                    }
                }

                Column {
                    visible: detailPage.detailContentReady && opacity > 0
                    id: descColumn
                    anchors.fill: parent
                    anchors.margins: Theme.px(9)
                    spacing: Theme.py(6)

                    Row {
                        spacing: Theme.px(5)
                        height: Theme.py(12)

                        Components.Glyph {
                            width: Theme.py(12); name: "book-open"; ink: Theme.primaryLight
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: "简介"
                            color: primaryLight
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontNormal
                            font.bold: true
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: detailPage.bvid && detailPage.bvid.length > 0
                                  ? "· " + detailPage.bvid
                                  : ""
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Qt.rgba(1, 1, 1, 0.06)
                    }

                    Flickable {
                        id: descFlick
                        width: parent.width
                        height: Math.min(descText.implicitHeight, Theme.py(80))
                        contentHeight: descText.implicitHeight
                        flickableDirection: Flickable.VerticalFlick
                        clip: true
                        boundsBehavior: Flickable.DragOverBounds

                        Text {
                            id: descText
                            width: parent.width
                            // 简介正文，末尾追加 #标签 行；标签未返回或为空时仅显示简介
                            text: {
                                var tags = controller ? controller.videoTagNames : []
                                var tagLine = ""
                                if (tags && tags.length > 0) {
                                    var parts = []
                                    for (var i = 0; i < tags.length; i++) {
                                        var name = String(tags[i] || "").trim()
                                        if (name.length > 0) parts.push("#" + name)
                                    }
                                    if (parts.length > 0) {
                                        tagLine = "<font color=\"" + Theme.detailAccentLight + "\">"
                                                  + RichText.escapeRichText(parts.join(" ")) + "</font>"
                                    }
                                }
                                var desc = RichText.linkifyVideoLinks(
                                    controller ? controller.videoDesc : "",
                                    tagLine ? "" : "暂无简介")
                                if (!tagLine) return desc
                                // 去掉正文结尾多余的换行，避免标签行前出现空行
                                desc = desc.replace(/(?:<br>)+$/g, "")
                                return desc ? desc + "<br>" + tagLine : tagLine
                            }
                            textFormat: Text.RichText
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontNormal
                            wrapMode: Text.Wrap
                            lineHeight: 1.35
                            linkColor: Theme.richTextLinkColor
                            onLinkActivated: detailPage.openVideoLink(link)
                        }
                    }
                }
            }

            Rectangle {
                id: seasonEntryCard
                width: detailPage.contentInnerW
                anchors.horizontalCenter: parent.horizontalCenter
                visible: detailPage.detailContentReady && controller && controller.videoSeasonId > 0
                height: visible ? Math.max(Theme.py(42), seasonEntryCol.implicitHeight + Theme.py(14)) : 0
                clip: true
                radius: Theme.px(10)
                color: seasonEntryArea.pressed ? Qt.rgba(0.23, 0.51, 0.96, 0.16) : surfaceColor
                border.color: seasonEntryArea.pressed ? Qt.rgba(0.38, 0.70, 1.0, 0.36) : surfaceBorder
                border.width: 1

                Behavior on color { ColorAnimation { duration: 120 } }
                Behavior on border.color { ColorAnimation { duration: 120 } }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.px(10)
                    anchors.rightMargin: Theme.px(10)
                    spacing: Theme.px(8)

                    Rectangle {
                        id: seasonIconBadge
                        width: Theme.py(24)
                        height: Theme.py(24)
                        radius: height / 2
                        antialiasing: true
                        color: Qt.rgba(0.23, 0.51, 0.96, 0.16)
                        border.color: Qt.rgba(0.38, 0.70, 1.0, 0.24)
                        border.width: 1
                        anchors.verticalCenter: parent.verticalCenter

                        Item {
                            width: Theme.py(12)
                            height: Theme.py(12)
                            anchors.centerIn: parent

                            Rectangle {
                                width: Theme.py(8)
                                height: Theme.py(8)
                                radius: Theme.px(2)
                                antialiasing: true
                                color: "transparent"
                                border.color: primaryLight
                                border.width: 1
                                x: 0
                                y: Theme.py(4)
                            }
                            Rectangle {
                                width: Theme.py(8)
                                height: Theme.py(8)
                                radius: Theme.px(2)
                                antialiasing: true
                                color: primaryLight
                                x: Theme.py(4)
                                y: 0
                            }
                        }
                    }

                    Column {
                        id: seasonEntryCol
                        width: Math.max(0, parent.width - seasonIconBadge.width - seasonChevron.width - parent.spacing * 2)
                        spacing: Theme.py(3)
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                            width: parent.width
                            text: "合集·" + (controller && controller.videoSeasonTitle ? controller.videoSeasonTitle : "合集")
                            color: Theme.bright
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMedium
                            font.bold: true
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: controller && controller.videoSeasonTotal > 0
                                  ? "共 " + controller.videoSeasonTotal + " 个视频"
                                  : "点击查看合集视频"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            elide: Text.ElideRight
                        }
                    }

                    Components.Glyph {
                        id: seasonChevron
                        width: Theme.px(14)
                        name: "chevron-right"
                        ink: Theme.detailAccentLight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: seasonEntryArea
                    anchors.fill: parent
                    onClicked: {
                        if (!controller || controller.videoSeasonId <= 0) return
                        detailPage.seasonRequested({
                            mid: controller.videoSeasonMid,
                            seasonId: controller.videoSeasonId,
                            title: controller.videoSeasonTitle,
                            cover: controller.videoSeasonCover,
                            total: controller.videoSeasonTotal,
                            currentBvid: detailPage.bvid
                        })
                    }
                }
            }

            Column {
                id: relatedSection
                width: detailPage.contentInnerW
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.py(6)
                visible: detailPage.detailContentReady && controller && controller.videoBvid === detailPage.bvid
                readonly property var relatedModel: controller ? controller.season.relatedVideoModel() : null
                Component.onCompleted: {
                    detailPage.relatedSectionReady = true
                    detailPage.updateRelatedSectionNearViewport()
                }

                Rectangle {
                    id: relatedEntryCard
                    width: parent.width
                    height: Math.max(Theme.py(42), relatedEntryCol.implicitHeight + Theme.py(14))
                    radius: Theme.px(10)
                    color: relatedArea.pressed ? Theme.bgCardHover : surfaceColor
                    border.color: relatedArea.pressed ? Theme.accentLine : surfaceBorder
                    border.width: 1

                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.px(10)
                        anchors.rightMargin: Theme.px(10)
                        spacing: Theme.px(8)

                        Components.Glyph {
                            id: relatedIcon
                            width: Theme.py(22); name: "clapperboard"; ink: Theme.primaryLight
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Column {
                            id: relatedEntryCol
                            width: Math.max(0, parent.width - relatedIcon.width - relatedChevron.width - parent.spacing * 2)
                            spacing: Theme.py(3)
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                width: parent.width
                                text: "更多推荐"
                                color: Theme.bright
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontMedium
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                text: relatedSection.relatedModel && relatedSection.relatedModel.loading
                                      ? "正在加载相关视频"
                                      : (relatedSection.relatedModel && relatedSection.relatedModel.count > 0
                                         ? "为你找到 " + relatedSection.relatedModel.count + " 个相关视频"
                                         : (detailPage.relatedExpanded ? "暂无推荐" : "点击加载相关视频"))
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                elide: Text.ElideRight
                            }
                        }

                        Components.Glyph {
                            id: relatedChevron
                            width: Theme.px(14); name: "chevron-right"; ink: Theme.primaryLight
                            anchors.verticalCenter: parent.verticalCenter
                            rotation: detailPage.relatedExpanded ? 90 : 0
                            Behavior on rotation { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        }
                    }

                    MouseArea {
                        id: relatedArea
                        anchors.fill: parent
                        onClicked: {
                            if (!controller || controller.videoBvid !== detailPage.bvid) return
                            var model = relatedSection.relatedModel
                            if (!model || (model.count === 0 && !model.loading)) {
                                controller.season.fetchRelatedVideos()
                            }
                            detailPage.relatedExpanded = true
                        }
                    }
                }

                Item {
                    width: parent.width
                    height: detailPage.relatedExpanded ? Theme.py(135) : 0
                    visible: detailPage.relatedExpanded
                    clip: true

                    ListView {
                        id: relatedList
                        anchors.fill: parent
                        orientation: ListView.Horizontal
                        spacing: Theme.spacingNormal
                        clip: true
                        // VideoCardCompact 已适配 pooled/reused，可安全复用
                        reuseItems: true
                        cacheBuffer: Theme.wide ? 480 : 240
                        displayMarginBeginning: Theme.px(80)
                        displayMarginEnd: Theme.px(80)
                        model: relatedSection.relatedModel
                        leftMargin: Theme.px(2)
                        rightMargin: Theme.px(2)
                        visible: relatedSection.relatedModel && relatedSection.relatedModel.count > 0

                        delegate: Components.VideoCardCompact {
                            width: Theme.cardWidth
                            height: relatedList.height
                            videoTitle: model.title || ""
                            coverUrl: model.pic || ""
                            imageActive: detailPage.relatedImagesActive
                            preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
                            upName: model.ownerName || ""
                            viewCount: model.views || ""
                            durationText: model.durationText || ""
                            bvid: model.bvid || ""
                            partCount: model.partCount || 1
                            titleScale: 0.9
                            subScale: 0.85
                            onClicked: {
                                if (bvid && bvid !== detailPage.bvid) detailPage.videoSelected(bvid)
                            }
                        }
                    }

                    Row {
                        visible: relatedSection.relatedModel && relatedSection.relatedModel.loading && relatedSection.relatedModel.count === 0
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.px(2)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingNormal
                        Repeater {
                            model: Theme.horizontalSkeletonCount
                            Components.VideoCardCompact {
                                width: Theme.cardWidth
                                height: Theme.py(135)
                                placeholder: true
                                titleScale: 0.9
                                subScale: 0.85
                            }
                        }
                    }

                    Text {
                        visible: relatedSection.relatedModel && !relatedSection.relatedModel.loading && relatedSection.relatedModel.count === 0
                        anchors.centerIn: parent
                        text: "暂无推荐"
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                    }
                }
            }

            // 底部保留轻微呼吸感
            Item {
                width: parent.width
                height: Theme.py(3)
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // ActionButton 组件 - 主操作按钮（图标与数量并排）
    // ═══════════════════════════════════════════════════════════
    component ActionButton: Components.Action {
        property string iconType: ""
        property bool active: false
        property color activeColor: Theme.primaryLight
        readonly property bool tripleAction: iconType === "like" || iconType === "coin" || iconType === "star"
        signal triggered()
        height: Theme.py(32)
        icon: ({ like: "thumbs-up", coin: "coin", star: "star", watchlater: "clock-fading" })[iconType] || ""
        iconSize: Theme.py(18)
        textSize: Theme.fontNormal
        selected: active
        iconFilled: active && (iconType === "like" || iconType === "star")
        ink: active ? (tripleAction ? Theme.biliPink : activeColor) : Theme.textSecondary
        color: pressed ? Theme.border : active ? (tripleAction ? Theme.biliPinkTint
                                                              : Theme.accentTint) : Theme.bgSecondary
        border.color: active ? (tripleAction ? Theme.biliPinkLine
                                           : Theme.accentLine) : "transparent"
        Accessible.name: (({ like: "点赞", coin: "投币", star: "收藏", watchlater: "稍后再看" })[iconType] || "")
                         + (active ? "，已选中" : "") + "，" + label
        onClicked: triggered()
    }

    // ═══════════════════════════════════════════════════════════
    // ToolButton 组件 - 工具按钮（图标 + 横向文本）
    // ═══════════════════════════════════════════════════════════
    component ToolButton: Components.Action {
        property string iconType: ""
        signal triggered()
        height: Theme.py(26)
        icon: ({ comment: "messages-square", download: "download", subtitle: "captions" })[iconType] || ""
        iconSize: Theme.py(14)
        textSize: Theme.fontNormal
        onClicked: triggered()
    }

    // ═══════════════════════════════════════════════════════════
    // DownloadButton 组件 - 详情页下载按钮（进度绿遮罩 / 失败红遮罩重试 / 完成打钩已下载）
    // ═══════════════════════════════════════════════════════════
    component DownloadButton: Rectangle {
        id: btn
        property var statusInfo: ({})
        property string videoKey: ""
        signal triggered()
        signal longPressed()

        readonly property string dlState: (statusInfo && statusInfo.state) ? String(statusInfo.state) : "none"
        readonly property bool isComplete: dlState === "complete"
        readonly property bool isError: dlState === "error"
        readonly property bool isPaused: dlState === "paused"
        readonly property bool isActiveProgress: dlState === "queued" || dlState === "resolving"
                                                 || dlState === "downloading" || dlState === "merging"
                                                 || dlState === "subtitle" || dlState === "saving"
        readonly property bool showProgressMask: isActiveProgress || isPaused
        readonly property real targetProgress: (statusInfo && statusInfo.visualProgress !== undefined)
                                               ? Math.max(0, Math.min(1, Number(statusInfo.visualProgress)))
                                               : 0
        readonly property real rawProgress: (statusInfo && statusInfo.progress !== undefined)
                                            ? Math.max(0, Math.min(1, Number(statusInfo.progress)))
                                            : 0
        readonly property int iconSize: Theme.py(14)
        readonly property string iconName: isComplete ? "download-check" : "download"
        readonly property string label: {
            if (isComplete) return "已下载"
            if (isError) return "重试"
            if (isPaused) return "已暂停"
            if (dlState === "queued") return "排队中"
            if (dlState === "resolving") return "解析中"
            if (dlState === "merging") return "合并中"
            if (dlState === "subtitle" || dlState === "saving") return "保存中"
            if (dlState === "downloading") {
                return Math.min(99, Math.max(1, Math.round(targetProgress * 100))) + "%"
            }
            return "下载"
        }
        readonly property color ink: isComplete ? Theme.success
                                   : isError ? "#FF8A80"
                                   : isActiveProgress ? Theme.bright
                                   : Theme.textPrimary

        property real displayProgress: 0
        property bool _animateProgress: false
        property bool _allowColorAnim: false
        Timer {
            id: colorAnimUnlockTimer
            interval: 0
            repeat: false
            onTriggered: btn._allowColorAnim = true
        }

        height: Theme.py(26)
        radius: Theme.px(8)
        antialiasing: true
        color: dlHit.pressed
               ? (isError ? Theme.withAlpha(Theme.error, 0.18)
                  : isComplete ? Theme.withAlpha(Theme.success, 0.20)
                  : Theme.border)
               : (isComplete ? Theme.withAlpha(Theme.success, 0.12) : Theme.bgSecondary)
        border.width: 1
        border.color: isError ? Theme.withAlpha(Theme.error, 0.55)
                    : isComplete ? Theme.withAlpha(Theme.success, 0.36)
                    : isActiveProgress ? Theme.withAlpha(Theme.success, 0.42)
                    : isPaused ? Theme.withAlpha(Theme.success, 0.28)
                    : "transparent"

        scale: dlHit.pressed ? (width > Theme.px(100) ? 0.98 : 0.93) : 1
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        Behavior on color { enabled: btn._allowColorAnim; ColorAnimation { duration: 95 } }
        Behavior on border.color { enabled: btn._allowColorAnim; ColorAnimation { duration: 120 } }
        Behavior on displayProgress {
            enabled: btn._animateProgress
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        Component.onCompleted: {
            _allowColorAnim = false
            _animateProgress = false
            displayProgress = showProgressMask ? targetProgress : 0
            maskCanvas.requestPaint()
            if (visible) colorAnimUnlockTimer.restart()
        }
        onVisibleChanged: {
            if (visible) {
                colorAnimUnlockTimer.restart()
            } else {
                colorAnimUnlockTimer.stop()
                _allowColorAnim = false
            }
        }
        onVideoKeyChanged: {
            colorAnimUnlockTimer.stop()
            _allowColorAnim = false
            _animateProgress = false
            displayProgress = showProgressMask ? targetProgress : 0
            maskCanvas.requestPaint()
            if (visible) colorAnimUnlockTimer.restart()
        }
        onTargetProgressChanged: {
            _animateProgress = showProgressMask && targetProgress >= displayProgress
            displayProgress = showProgressMask ? targetProgress : 0
        }
        onShowProgressMaskChanged: {
            if (!showProgressMask) {
                _animateProgress = false
                displayProgress = 0
            } else {
                _animateProgress = targetProgress >= displayProgress
                displayProgress = targetProgress
            }
            maskCanvas.requestPaint()
        }
        onDisplayProgressChanged: if (showProgressMask) maskCanvas.requestPaint()
        onIsErrorChanged: maskCanvas.requestPaint()
        onIsPausedChanged: maskCanvas.requestPaint()
        onRawProgressChanged: if (isError) maskCanvas.requestPaint()

        Accessible.role: Accessible.Button
        Accessible.name: isComplete ? "已下载"
                         : isError ? "下载失败，点击重试"
                         : isPaused ? "下载已暂停，点击继续"
                         : isActiveProgress ? ("下载进度，" + label)
                         : "下载"
        Accessible.onPressAction: btn.triggered()

        Canvas {
            id: maskCanvas
            anchors.fill: parent
            anchors.margins: 1
            visible: btn.showProgressMask || btn.isError
            onVisibleChanged: if (visible) requestPaint()
            onWidthChanged: if (visible) requestPaint()
            onHeightChanged: if (visible) requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                if (width <= 0 || height <= 0) return
                var r = Math.max(0, Math.min(btn.radius - 1, height / 2))
                ctx.save()
                ctx.beginPath()
                ctx.roundedRect(0, 0, width, height, r, r)
                ctx.clip()
                if (btn.isError) {
                    ctx.fillStyle = Theme.withAlpha(Theme.error, 0.24)
                    ctx.fillRect(0, 0, width, height)
                    if (btn.rawProgress > 0.02) {
                        ctx.fillStyle = Theme.withAlpha(Theme.error, 0.14)
                        ctx.fillRect(0, 0, width * Math.min(1, btn.rawProgress), height)
                    }
                } else if (btn.showProgressMask) {
                    var fillW = Math.max(0, Math.min(width, width * btn.displayProgress))
                    if (fillW > 0) {
                        ctx.fillStyle = btn.isPaused
                                        ? Theme.withAlpha(Theme.success, 0.16)
                                        : Theme.withAlpha(Theme.success, 0.28)
                        ctx.fillRect(0, 0, fillW, height)
                        if (!btn.isPaused && fillW > 2 && fillW < width - 1) {
                            ctx.fillStyle = Theme.withAlpha(Theme.success, 0.55)
                            ctx.fillRect(Math.max(0, fillW - 1), 0, 1, height)
                        }
                    }
                }
                ctx.restore()
            }
        }

        TextMetrics { id: dlLabelMetrics; text: btn.label; font: dlCaption.font }
        Row {
            anchors.centerIn: parent
            spacing: Theme.px(5)
            Components.Glyph {
                width: btn.iconSize
                name: btn.iconName
                ink: btn.ink
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: dlCaption
                width: Math.max(0, Math.min(Math.ceil(dlLabelMetrics.advanceWidth),
                                            btn.width - btn.iconSize - Theme.px(15)))
                text: btn.label
                textFormat: Text.PlainText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontNormal
                font.weight: btn.isComplete || btn.isError ? Font.Medium : Font.Normal
                color: btn.ink
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        MouseArea {
            id: dlHit
            anchors.fill: parent
            pressAndHoldInterval: 550
            property bool holdTriggered: false
            onPressed: holdTriggered = false
            onPressAndHold: {
                holdTriggered = true
                btn.longPressed()
            }
            onClicked: if (!holdTriggered) btn.triggered()
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 完整标题弹出层（视频标题 / 分集标题共用统一弹出壳）
    // ═══════════════════════════════════════════════════════════
    Components.PopupSheet {
        id: fullTitleSheet
        objectName: "fullTitleSheet"
        z: 200
        open: detailPage.fullTitleVisible || detailPage.fullPartTitleVisible
        cardWidth: Theme.wide ? 460 : Theme.px(268)
        icon: detailPage._titleSheetIsPart ? "list-video" : "clapperboard"
        title: detailPage._titleSheetIsPart ? "分集标题" : "视频标题"
        subtitle: !detailPage._titleSheetIsPart && detailPage.bvid.length > 0 ? detailPage.bvid : ""
        onClosed: {
            detailPage.fullTitleVisible = false
            detailPage.fullPartTitleVisible = false
        }

        Flickable {
            width: parent.width
            height: Math.min(Theme.py(96), Math.max(Theme.py(24), fullTitleContent.implicitHeight))
            contentHeight: fullTitleContent.implicitHeight
            flickableDirection: Flickable.VerticalFlick
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Text {
                id: fullTitleContent
                width: parent.width
                text: detailPage._titleSheetIsPart
                      ? detailPage.fullPartTitleText
                      : (controller ? controller.videoTitle : "")
                color: Theme.bright
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMedium
                wrapMode: Text.Wrap
                lineHeight: 1.35
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 字幕选择弹窗
    // ═══════════════════════════════════════════════════════════
    Loader {
        id: subtitlePickerLoader
        anchors.fill: parent
        asynchronous: true
        property bool initialized: false
        active: detailPage.subtitlePickerVisible || initialized
        visible: status === Loader.Ready && !!item && item.showing
        z: 94
        onLoaded: initialized = true
        sourceComponent: Component {
            Components.PopupSheet {
                id: subtitlePickerSheet
                objectName: "subtitlePickerSheet"
                open: detailPage.subtitlePickerVisible
                cardWidth: Theme.wide ? 380 : Theme.px(236)
                cardHeight: Theme.py(148)
                icon: "captions"
                title: "选择字幕"
                subtitle: controller && controller.subtitleList && controller.subtitleList.length > 0
                          ? (controller.subtitleList.length + " 项") : ""
                onClosed: detailPage.subtitlePickerVisible = false

                ListView {
                    id: subtitleListDialog
                    anchors.fill: parent
                    model: controller ? controller.subtitleList : []
                    clip: true
                    spacing: Theme.py(4)
                    boundsBehavior: Flickable.StopAtBounds

                    header: Item {
                        width: subtitleListDialog.width
                        height: Theme.py(34)
                        readonly property bool noneSelected: !controller || controller.selectedSubtitleId <= 0

                        Rectangle {
                            objectName: "subtitleOptionNone"
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: Theme.py(30)
                            radius: Theme.px(8)
                            color: noSubArea.pressed ? Theme.border
                                 : parent.noneSelected ? Theme.accentTint : Theme.bgTertiary
                            border.color: parent.noneSelected ? Theme.accentLine : "transparent"
                            border.width: 1
                            scale: noSubArea.pressed ? 0.97 : 1.0
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 95 } }

                            Components.Glyph {
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.px(9)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.py(14)
                                name: parent.parent.noneSelected ? "check" : "circle"
                                ink: parent.parent.noneSelected ? Theme.primaryLight : Theme.textTertiary
                            }

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.px(28)
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.px(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "不使用字幕"
                                color: parent.parent.noneSelected ? Theme.bright : Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontNormal
                                font.weight: parent.parent.noneSelected ? Font.Medium : Font.Normal
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                id: noSubArea
                                anchors.fill: parent
                                onClicked: {
                                    if (controller) controller.playback.clearSelectedSubtitle()
                                    detailPage.subtitlePickerVisible = false
                                }
                            }
                        }
                    }

                    footer: Item {
                        width: subtitleListDialog.width
                        readonly property bool noSubs: !controller || !controller.subtitleList || controller.subtitleList.length === 0
                        visible: noSubs
                        height: noSubs ? Theme.py(44) : 0

                        Text {
                            anchors.centerIn: parent
                            text: "该视频暂无外挂字幕"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                        }
                    }

                    delegate: Rectangle {
                        objectName: "subtitleOption_" + index
                        width: subtitleListDialog.width
                        height: Theme.py(30)
                        radius: Theme.px(8)
                        readonly property var subtitleId: modelData.subtitleId || modelData.id || 0
                        readonly property bool isSelected: !!controller && subtitleId > 0 && controller.selectedSubtitleId === subtitleId
                        readonly property bool isAi: String(modelData.lan || "").indexOf("ai-") === 0
                        color: subChooseArea.pressed ? Theme.border
                             : isSelected ? Theme.accentTint : Theme.bgTertiary
                        border.color: isSelected ? Theme.accentLine : "transparent"
                        border.width: 1
                        scale: subChooseArea.pressed ? 0.97 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 95 } }

                        Components.Glyph {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.px(9)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.py(14)
                            name: parent.isSelected ? "check" : "captions"
                            ink: parent.isSelected ? Theme.primaryLight : Theme.textSecondary
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.px(28)
                            anchors.right: aiTag.visible ? aiTag.left : parent.right
                            anchors.rightMargin: aiTag.visible ? Theme.px(6) : Theme.px(10)
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.lan_doc || modelData.lan || ("字幕 " + (index + 1))
                            color: parent.isSelected ? Theme.bright : Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontNormal
                            font.weight: parent.isSelected ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            id: aiTag
                            visible: parent.isAi
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.px(8)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.px(22)
                            height: Theme.py(14)
                            radius: Theme.px(4)
                            color: Theme.bgSecondary
                            border.color: Theme.border

                            Text {
                                anchors.centerIn: parent
                                text: "AI"
                                color: Theme.textTertiary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSmall
                            }
                        }

                        MouseArea {
                            id: subChooseArea
                            anchors.fill: parent
                            onClicked: {
                                if (controller) {
                                    var label = modelData.lan_doc || modelData.lan || ("字幕 " + (index + 1))
                                    controller.playback.selectSubtitle(parent.subtitleId, label)
                                }
                                detailPage.subtitlePickerVisible = false
                            }
                        }
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 投币选择弹窗
    // ═══════════════════════════════════════════════════════════
    Loader {
        id: coinPickerLoader
        anchors.fill: parent
        asynchronous: true
        property bool initialized: false
        active: detailPage.coinPickerVisible || initialized
        visible: status === Loader.Ready && !!item && item.showing
        z: 95
        onLoaded: initialized = true
        sourceComponent: Component {
            Components.PopupSheet {
                id: coinPickerSheet
                objectName: "coinPickerSheet"
                open: detailPage.coinPickerVisible
                cardWidth: Theme.wide ? 360 : Theme.px(222)
                icon: "coin"
                title: "投币支持"
                subtitle: controller && controller.loggedIn && controller.userCoins !== undefined
                          ? ("硬币 " + controller.userCoins) : ""
                onClosed: detailPage.coinPickerVisible = false

                Column {
                    width: parent.width
                    spacing: Theme.py(6)

                    Row {
                        width: parent.width
                        spacing: Theme.px(6)

                        Repeater {
                            model: [1, 2]

                            Rectangle {
                                id: coinOptionCard
                                objectName: "coinOption_" + modelData
                                width: (parent.width - parent.spacing) / 2
                                height: Theme.py(54)
                                radius: Theme.px(9)
                                color: coinChooseArea.pressed ? Theme.accentTint : Theme.bgTertiary
                                border.color: coinChooseArea.pressed ? Theme.accentLine : Theme.border
                                border.width: 1
                                scale: coinChooseArea.pressed ? 0.95 : 1.0
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 95 } }
                                Behavior on border.color { ColorAnimation { duration: 95 } }

                                Components.Glyph {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: modelData > 1 ? Theme.py(7) : Theme.py(8)
                                    width: modelData > 1 ? Theme.py(24) : Theme.py(22)
                                    name: modelData > 1 ? "coins" : "coin"
                                    ink: Theme.primaryLight
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    y: Theme.py(34)
                                    text: modelData + " 枚硬币"
                                    color: Theme.bright
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontNormal
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignHCenter
                                }

                                MouseArea {
                                    id: coinChooseArea
                                    anchors.fill: parent
                                    Accessible.role: Accessible.Button
                                    Accessible.name: "投 " + modelData + " 枚硬币"
                                    onClicked: {
                                        if (controller) controller.favorite.addCoin(modelData, detailPage.coinSelectLike)
                                        detailPage.coinPickerVisible = false
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        objectName: "coinAlsoLikeToggle"
                        width: parent.width
                        height: Theme.py(26)
                        radius: Theme.px(8)
                        color: coinLikeArea.pressed
                               ? Theme.border
                               : (detailPage.coinSelectLike ? Theme.accentTint : Theme.bgTertiary)
                        border.color: detailPage.coinSelectLike ? Theme.accentLine : "transparent"
                        border.width: 1
                        scale: coinLikeArea.pressed ? 0.97 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 95 } }

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.px(9)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.px(6)

                            Components.Glyph {
                                width: Theme.py(13)
                                name: "thumbs-up"
                                filled: detailPage.coinSelectLike
                                ink: detailPage.coinSelectLike ? Theme.primaryLight : Theme.textTertiary
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                text: "同时点赞视频"
                                color: detailPage.coinSelectLike ? Theme.textPrimary : Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontNormal
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Rectangle {
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.px(9)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.py(14)
                            height: Theme.py(14)
                            radius: Theme.px(4)
                            color: detailPage.coinSelectLike ? Theme.primary : "transparent"
                            border.color: detailPage.coinSelectLike ? Theme.primary : Theme.borderLight
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Components.Glyph {
                                anchors.centerIn: parent
                                width: Theme.py(10)
                                name: "check"
                                ink: Theme.textOnPrimary
                                visible: detailPage.coinSelectLike
                            }
                        }

                        MouseArea {
                            id: coinLikeArea
                            anchors.fill: parent
                            Accessible.role: Accessible.CheckBox
                            Accessible.name: "同时点赞视频"
                            Accessible.checked: detailPage.coinSelectLike
                            onClicked: detailPage.coinSelectLike = !detailPage.coinSelectLike
                        }
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 收藏夹选择弹窗
    // ═══════════════════════════════════════════════════════════
    Loader {
        id: favoritePickerLoader
        anchors.fill: parent
        asynchronous: true
        property bool initialized: false
        active: detailPage.favoritePickerVisible || initialized
        visible: status === Loader.Ready && !!item && item.showing
        z: 95
        onLoaded: initialized = true
        sourceComponent: Component {
            Components.PopupSheet {
                id: favoritePickerSheet
                objectName: "favoritePickerSheet"
                readonly property var folderModel: controller && controller.favorite
                                                   ? controller.favorite.favoriteFolderModel() : null
                readonly property int folderCount: !folderModel ? 0
                                                 : (folderModel.count !== undefined ? folderModel.count
                                                    : (folderModel.length !== undefined ? folderModel.length : 0))
                open: detailPage.favoritePickerVisible
                cardWidth: Theme.wide ? 380 : Theme.px(236)
                cardHeight: Theme.py(148)
                icon: "star"
                title: "收藏到"
                subtitle: folderCount > 0 ? (folderCount + " 个") : ""
                onClosed: detailPage.favoritePickerVisible = false

                ListView {
                    id: favoriteFolderListDialog
                    anchors.fill: parent
                    model: favoritePickerSheet.folderModel
                    clip: true
                    spacing: Theme.py(4)
                    boundsBehavior: Flickable.StopAtBounds
                    visible: count > 0

                    delegate: Rectangle {
                        objectName: "favoriteFolderOption_" + index
                        width: favoriteFolderListDialog.width
                        height: Theme.py(32)
                        radius: Theme.px(8)
                        color: favChooseArea.pressed ? Theme.accentTint : Theme.bgTertiary
                        border.color: favChooseArea.pressed ? Theme.accentLine : "transparent"
                        border.width: 1
                        scale: favChooseArea.pressed ? 0.97 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 95 } }

                        readonly property var folderId: (typeof model !== "undefined" && model.id !== undefined)
                                                        ? model.id
                                                        : (modelData && modelData.id !== undefined ? modelData.id : 0)
                        readonly property string folderTitle: (typeof model !== "undefined" && model.title !== undefined)
                                                              ? model.title
                                                              : (modelData && modelData.title ? modelData.title : "")
                        readonly property int folderMediaCount: (typeof model !== "undefined" && model.mediaCount !== undefined)
                                                                ? (model.mediaCount || 0)
                                                                : (modelData && modelData.mediaCount ? modelData.mediaCount : 0)

                        Components.Glyph {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.px(9)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.py(14)
                            name: "folder-open"
                            ink: Theme.primaryLight
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.px(28)
                            anchors.right: folderCountText.left
                            anchors.rightMargin: Theme.px(6)
                            anchors.verticalCenter: parent.verticalCenter
                            text: parent.folderTitle || "默认收藏夹"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontNormal
                            elide: Text.ElideRight
                        }

                        Text {
                            id: folderCountText
                            anchors.right: folderAddGlyph.left
                            anchors.rightMargin: Theme.px(4)
                            anchors.verticalCenter: parent.verticalCenter
                            text: parent.folderMediaCount + " 项"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                        }

                        Components.Glyph {
                            id: folderAddGlyph
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.px(8)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.py(12)
                            name: "plus"
                            ink: favChooseArea.pressed ? Theme.primaryLight : Theme.textTertiary
                        }

                        MouseArea {
                            id: favChooseArea
                            anchors.fill: parent
                            onClicked: {
                                if (controller) controller.favorite.toggleFavoriteTo(parent.folderId)
                                detailPage.favoritePickerVisible = false
                            }
                        }
                    }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: Theme.py(6)
                    visible: favoriteFolderListDialog.count === 0

                    Components.Glyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.px(18)
                        name: favoritePickerSheet.folderModel && favoritePickerSheet.folderModel.loading
                              ? "loader-circle" : "folder-open"
                        ink: favoritePickerSheet.folderModel && favoritePickerSheet.folderModel.loading
                             ? Theme.primaryLight : Theme.textTertiary
                        spinning: visible && !!(favoritePickerSheet.folderModel && favoritePickerSheet.folderModel.loading)
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: favoritePickerSheet.folderModel && favoritePickerSheet.folderModel.loading
                              ? "正在加载收藏夹…" : "暂无可用收藏夹"
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontNormal
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 入场动画 + 生命周期
    // ═══════════════════════════════════════════════════════════
    property double _lastRefreshMs: 0
    property string _pendingRefreshBvid: ""
    property bool _refreshDispatchQueued: false

    onPageTransitionActiveChanged: {
        if (!pageTransitionActive) {
            if (_completed && visible) _heroImagesReady = true
            schedulePendingRefresh()
        }
    }

    function schedulePendingRefresh() {
        if (_refreshDispatchQueued) return
        _refreshDispatchQueued = true
        Qt.callLater(function() {
            detailPage._refreshDispatchQueued = false
            detailPage.runPendingRefresh()
        })
    }

    Timer {
        id: relatedImageResumeTimer
        interval: 120
        repeat: false
        onTriggered: {
            detailPage.updateRelatedSectionNearViewport()
            detailPage.relatedImagesDeferred = false
        }
    }

    function runPendingRefresh() {
        if (!controller || _pendingRefreshBvid.length === 0) return
        if (_pendingRefreshBvid !== bvid) {
            _pendingRefreshBvid = ""
            return
        }
        if (!_completed || !visible || pageTransitionActive) return
        var requestBvid = _pendingRefreshBvid
        _pendingRefreshBvid = ""
        controller.video.fetchVideoDetail(requestBvid)
    }

    function refreshDetail(force) {
        if (!controller || bvid.length === 0) return;
        var nowMs = Date.now();
        var hasPendingRefresh = _pendingRefreshBvid.length > 0
        if (!force && !hasPendingRefresh && (nowMs - _lastRefreshMs) < 400) return;
        _lastRefreshMs = nowMs;
        _pendingRefreshBvid = bvid;
        if (visible && !pageTransitionActive) {
            schedulePendingRefresh()
        }
    }

    Component.onCompleted: {
        _completed = true
        _heroImagesReady = visible && !pageTransitionActive
        skeletonPaintToken += 1

        if (rootRef && rootRef.playQualitySelected > 0) {
            selectedQuality = rootRef.playQualitySelected
        }
        updateQualities()

        if (controller && bvid.length > 0 && !detailContentReady) {
            if (!restoreCachedDetailIfAvailable()) {
                refreshDetail(true)
            }
        }

        schedulePendingRefresh()
        syncDownloadPublishedStatus()
    }

    onVisibleChanged: {
        if (visible) {
            if (_completed && !pageTransitionActive) _heroImagesReady = true
            restorePartListPosition()
            syncDownloadPublishedStatus()

            if (controller) {
                savedPartCid = controller.videoCid || 0
            }
            if (_completed && controller && controller.videoBvid !== detailPage.bvid) {
                skeletonPaintToken += 1
                if (!restoreCachedDetailIfAvailable()) {
                    _needRestorePartAfterRefresh = true
                    refreshDetail(false)
                }
            } else if (_completed && _pendingRefreshBvid.length > 0) {
                schedulePendingRefresh()
            }
        } else {
            if (videoPartList) savedPartListX = videoPartList.contentX
            if (controller) savedPartCid = controller.videoCid || 0
            if (!(rootRef && rootRef.isRetiring && rootRef.isRetiring("detail"))) {
                captureLoadedDetailSnapshot()
            }
        }
    }

    Connections {
        target: controller
        function onAcceptQualitiesChanged() {
            detailPage.updateQualities();
            detailPage.captureLoadedDetailSnapshot();
        }
        function onVideoDetailChanged() {
            if (controller && controller.videoCid > 0 && controller.videoBvid === detailPage.bvid) {
                if (!detailPage._restoringCachedDetail) {
                    controller.playback.fetchAcceptQualities(detailPage.selectedQuality)
                    controller.favorite.fetchFavoriteStatus()
                    controller.favorite.fetchCoinStatus()
                    controller.favorite.fetchLikeStatus()
                    controller.favorite.fetchWatchLaterStatus()
                    detailPage.reportRecentViewForCurrentSession()
                }
                detailPage.captureLoadedDetailSnapshot()
            }

            if (detailPage._needRestorePartAfterRefresh && !detailPage._restoringPartNow) {
                detailPage._needRestorePartAfterRefresh = false

                var partModel = controller ? controller.video.videoPartModel() : null
                var canRestore = partModel && partModel.count > detailPage.savedPartIndex

                if (canRestore && detailPage.savedPartIndex > 0
                        && (controller.videoCid || 0) !== (detailPage.savedPartCid || 0)) {
                    detailPage._restoringPartNow = true
                    Qt.callLater(function() {
                        controller.up.playVideoPart(detailPage.savedPartIndex)
                        Qt.callLater(function() {
                            detailPage._restoringPartNow = false
                            detailPage.restorePartListPosition()
                        })
                    })
                }
            }

            detailPage.restorePartListPosition()
        }
        function onLoginStateChanged() {
            if (controller && controller.loggedIn && controller.videoCid > 0) {
                controller.favorite.fetchFavoriteStatus()
                controller.favorite.fetchCoinStatus()
                controller.favorite.fetchLikeStatus()
                controller.favorite.fetchWatchLaterStatus()
            }
        }
        function onFavoriteStatusChanged() { detailPage.captureLoadedDetailSnapshot(); }
        function onCoinStatusChanged() { detailPage.captureLoadedDetailSnapshot(); }
        function onLikeStatusChanged() { detailPage.captureLoadedDetailSnapshot(); }
        function onWatchLaterStatusChanged() { detailPage.captureLoadedDetailSnapshot(); }
        function onSubtitleListChanged() { detailPage.captureLoadedDetailSnapshot(); }
        function onSelectedSubtitleChanged() { detailPage.captureLoadedDetailSnapshot(); }
    }

}
