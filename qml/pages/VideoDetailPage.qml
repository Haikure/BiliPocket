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
    width: 320
    height: 170
    color: Theme.detailBg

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
            spacing: 5
            topPadding: 5

            // ─────────────────────────────────────────────
            // Hero 区: 封面 + 主信息
            // ─────────────────────────────────────────────
            Item {
                width: parent.width - 16
                anchors.horizontalCenter: parent.horizontalCenter
                height: Math.max(66, heroInfoColumn.implicitHeight + 2)

                Item {
                    id: heroSkeleton
                    anchors.fill: parent
                    visible: opacity > 0
                    opacity: detailPage.detailContentReady ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                    Rectangle {
                        width: 110
                        height: 66
                        radius: 8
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
                                ctx.lineWidth = 1.4
                                ctx.lineCap = "round"
                                ctx.lineJoin = "round"
                                ctx.beginPath()
                                ctx.moveTo(28, 43)
                                ctx.lineTo(45, 29)
                                ctx.lineTo(58, 40)
                                ctx.lineTo(70, 31)
                                ctx.lineTo(88, 45)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.arc(78, 20, 4, 0, Math.PI * 2, false)
                                ctx.stroke()
                            }
                        }
                    }

                    Components.SkeletonPill {
                        anchors.left: parent.left
                        anchors.leftMargin: 119
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: 2
                        height: 62
                        paintToken: detailPage.skeletonPaintToken
                        // x/w ≤1 为宽度比例，>1 为绝对像素
                        pills: [
                            { x: 0, y: 0, w: 0.94, h: 9, color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.20) },
                            { x: 0, y: 13, w: 0.70, h: 9, color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.16) },
                            { x: 0, y: 31, w: 0.48, h: 14, color: Qt.rgba(96 / 255, 165 / 255, 250 / 255, 0.16) },
                            { x: 0, y: 52, w: 0.28, h: 7, color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.13) },
                            { x: 0.34, y: 52, w: 0.24, h: 7, color: Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.13) }
                        ]
                    }
                }

                // 封面容器
                Rectangle {
                    id: coverContainer
                    visible: opacity > 0
                    opacity: detailPage.detailContentReady ? 1 : 0
                    transform: Translate {
                        y: detailPage.detailContentReady ? 0 : 3
                        Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuad } }
                    width: 110
                    height: 66
                    radius: 8
                    color: Theme.detailSurface
                    anchors.left: parent.left
                    clip: true

                    Components.Glyph {
                        anchors.centerIn: parent
                        width: 24; name: "clapperboard"; ink: Theme.textTertiary
                        visible: coverImage.status !== Image.Ready
                    }

                    Image {
                        id: coverImage
                        anchors.fill: parent
                        source: controller && controller.videoPic && detailPage.heroImagesActive
                        ? ImageUrl.sizedProviderSource(controller.videoPic, 320, 170) : ""
                        // 与 VideoCardCompact 封面同解码尺寸，同 URL 共享内存缓存
                        sourceSize: Qt.size(210, 140)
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
                        anchors.leftMargin: 5
                        anchors.bottomMargin: 4
                        text: controller ? controller.videoDuration : "00:00"
                        color: "white"
                        font.pixelSize: 9
                        font.family: Theme.fontFamily
                        font.bold: true
                        style: Text.Outline
                        styleColor: Qt.rgba(0, 0, 0, 0.6)
                    }

                    // 选集标签（右下）
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: 5
                        anchors.bottomMargin: 4
                        height: 13
                        width: collectionText.implicitWidth + 8
                        radius: 6
                        color: Qt.rgba(0, 0, 0, 0.58)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.18)
                        visible: controller && controller.video.videoPartModel() && controller.video.videoPartModel().count > 1

                        Text {
                            id: collectionText
                            anchors.centerIn: parent
                            text: "选集 " + (controller && controller.video.videoPartModel() ? controller.video.videoPartModel().count : 0) + "P"
                            color: "#F8FAFC"
                            font.pixelSize: 8
                            font.family: Theme.fontFamily
                            font.bold: true
                        }
                    }
                }

                // 播放按钮（封面正中）
                Rectangle {
                    visible: detailPage.detailContentReady && opacity > 0
                    anchors.centerIn: coverContainer
                    width: 30
                    height: 30
                    radius: 15
                    antialiasing: true
                    color: playArea.pressed ? primaryDark : primaryColor
                    border.color: Qt.rgba(1, 1, 1, 0.4)
                    border.width: 2

                    scale: playArea.pressed ? 0.82 : 1.0
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                    Behavior on color { ColorAnimation { duration: 120 } }



                    Components.Glyph {
                        width: 16; name: "play"; ink: Theme.textOnPrimary
                        anchors.centerIn: parent
                    }

                    MouseArea {
                        id: playArea
                        anchors.fill: parent
                        anchors.margins: -8
                        onClicked: detailPage.playRequested(detailPage.selectedQuality)
                    }
                }

                // 右侧信息列
                Column {
                    id: heroInfoColumn
                    visible: opacity > 0
                    opacity: detailPage.detailContentReady ? 1 : 0
                    transform: Translate {
                        y: detailPage.detailContentReady ? 0 : 3
                        Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuad } }
                    anchors.left: coverContainer.right
                    anchors.leftMargin: 9
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 1
                    spacing: 4

                    // 标题
                    Text {
                        id: titleText
                        width: parent.width
                        text: controller ? controller.videoTitle : ""
                        color: Theme.bright
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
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
                        height: 18
                        contentWidth: upStaffRow.width
                        contentHeight: height
                        flickableDirection: Flickable.HorizontalFlick
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        Row {
                            id: upStaffRow
                            height: parent.height
                            spacing: 5

                            Repeater {
                                model: controller ? controller.videoStaff : []

                                delegate: Rectangle {
                                    id: upChip
                                    property var staffItem: modelData
                                    property var staffMid: Number(staffItem.mid || 0)
                                    height: upStaffFlick.height
                                    width: Math.min(upRow.implicitWidth + 10, upStaffFlick.width)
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
                                        anchors.leftMargin: 4
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 5

                                        Rectangle {
                                            width: 14
                                            height: 14
                                            radius: 7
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
                                            font.pixelSize: 9
                                            font.bold: true
                                            anchors.verticalCenter: parent.verticalCenter
                                            elide: Text.ElideRight
                                            width: Math.min(implicitWidth, 84)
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
                        spacing: 8
                        height: 12

                        Row {
                            spacing: 3
                            anchors.verticalCenter: parent.verticalCenter

                            Components.Glyph {
                                width: 12; name: "play"; ink: Theme.textTertiary
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: controller ? controller.videoViews : "0"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Row {
                            spacing: 3
                            anchors.verticalCenter: parent.verticalCenter

                            Components.Glyph {
                                width: 12; name: "danmaku"; ink: Theme.textTertiary
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: controller ? controller.videoDanmaku : "0"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Text {
                            text: controller ? controller.videoPubDate : ""
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 80)
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────
            // 主操作行: 点赞 · 投币 · 收藏 · 稍后再看
            // ─────────────────────────────────────────────
            Item {
                width: parent.width - 16
                anchors.horizontalCenter: parent.horizontalCenter
                height: 32

                Row {
                    visible: detailPage.detailContentReady && opacity > 0
                    id: actionRow
                    anchors.fill: parent
                    spacing: 6

                    ActionButton {
                        width: (parent.width - parent.spacing * 3) / 4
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
                    spacing: 6
                    Repeater {
                        model: 4
                        Rectangle {
                            width: (parent.width - parent.spacing * 3) / 4
                            height: 32
                            radius: 8
                            color: Qt.rgba(1, 1, 1, 0.05)
                            border.color: Qt.rgba(1, 1, 1, 0.08)
                            border.width: 1
                            Canvas {
                                anchors.centerIn: parent
                                width: 38
                                height: 22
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
                                    ctx.fillStyle = Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.16)
                                    ctx.beginPath()
                                    ctx.arc(width / 2, 7, 5, 0, Math.PI * 2, false)
                                    ctx.fill()
                                    ctx.beginPath()
                                    ctx.moveTo(4, 17)
                                    ctx.lineTo(width - 4, 17)
                                    ctx.quadraticCurveTo(width, 17, width, 20)
                                    ctx.quadraticCurveTo(width, 22, width - 4, 22)
                                    ctx.lineTo(4, 22)
                                    ctx.quadraticCurveTo(0, 22, 0, 20)
                                    ctx.quadraticCurveTo(0, 17, 4, 17)
                                    ctx.fill()
                                }
                            }
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────
            // 工具行: 评论 · 下载 · 字幕
            // ─────────────────────────────────────────────
            Item {
                width: parent.width - 16
                anchors.horizontalCenter: parent.horizontalCenter
                height: 26

                Row {
                    id: toolRow
                    anchors.fill: parent
                    spacing: 6
                    visible: detailPage.detailContentReady

                    ToolButton {
                        width: (parent.width - parent.spacing * 2) / 3
                        iconType: "comment"
                        label: "评论"
                        onTriggered: detailPage.commentsRequested()
                    }

                    ToolButton {
                        width: (parent.width - parent.spacing * 2) / 3
                        iconType: "download"
                        label: "下载"
                        holdEnabled: true
                        onLongPressed: detailPage.downloadsRequested()
                        onTriggered: {
                            if (controller) controller.up.downloadVideoToDisk(detailPage.selectedQuality)
                        }
                    }

                    ToolButton {
                        width: (parent.width - parent.spacing * 2) / 3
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
                    spacing: 6
                    Repeater {
                        model: 3
                        Rectangle {
                            width: (parent.width - parent.spacing * 2) / 3
                            height: 24
                            radius: 8
                            color: Qt.rgba(1, 1, 1, 0.05)
                            border.color: Qt.rgba(1, 1, 1, 0.08)
                            border.width: 1

                            Canvas {
                                anchors.centerIn: parent
                                width: 46
                                height: 16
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
                                    ctx.strokeStyle = Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.22)
                                    ctx.fillStyle = Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.16)
                                    ctx.lineWidth = 1.2
                                    ctx.lineCap = "round"
                                    ctx.lineJoin = "round"

                                    if (index === 0) {
                                        ctx.beginPath()
                                        ctx.moveTo(2, 3)
                                        ctx.lineTo(14, 3)
                                        ctx.quadraticCurveTo(17, 3, 17, 6)
                                        ctx.lineTo(17, 9)
                                        ctx.quadraticCurveTo(17, 12, 14, 12)
                                        ctx.lineTo(8, 12)
                                        ctx.lineTo(4, 15)
                                        ctx.lineTo(5, 12)
                                        ctx.lineTo(2, 12)
                                        ctx.quadraticCurveTo(0, 12, 0, 9)
                                        ctx.lineTo(0, 6)
                                        ctx.quadraticCurveTo(0, 3, 2, 3)
                                        ctx.stroke()
                                    } else if (index === 1) {
                                        ctx.beginPath()
                                        ctx.moveTo(8, 1)
                                        ctx.lineTo(8, 10)
                                        ctx.moveTo(4, 7)
                                        ctx.lineTo(8, 11)
                                        ctx.lineTo(12, 7)
                                        ctx.moveTo(2, 14)
                                        ctx.lineTo(14, 14)
                                        ctx.stroke()
                                    } else {
                                        ctx.beginPath()
                                        ctx.moveTo(1, 3)
                                        ctx.lineTo(15, 3)
                                        ctx.lineTo(15, 12)
                                        ctx.lineTo(1, 12)
                                        ctx.closePath()
                                        ctx.stroke()
                                        ctx.beginPath()
                                        ctx.moveTo(4, 6)
                                        ctx.lineTo(12, 6)
                                        ctx.moveTo(5, 9)
                                        ctx.lineTo(11, 9)
                                        ctx.stroke()
                                    }

                                    ctx.beginPath()
                                    ctx.moveTo(24, 5)
                                    ctx.lineTo(width - 4, 5)
                                    ctx.quadraticCurveTo(width, 5, width, 8)
                                    ctx.quadraticCurveTo(width, 11, width - 4, 11)
                                    ctx.lineTo(24, 11)
                                    ctx.quadraticCurveTo(20, 11, 20, 8)
                                    ctx.quadraticCurveTo(20, 5, 24, 5)
                                    ctx.fill()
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
                width: parent.width - 16
                anchors.horizontalCenter: parent.horizontalCenter
                height: detailPage.detailContentReady ? 24 : 0
                visible: detailPage.detailContentReady
                clip: true

                Text {
                    id: qualityHeader
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "清晰度"
                    color: primaryLight
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                }

                Rectangle {
                    id: refreshChip
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 18
                    width: 36
                    radius: 9
                    color: refreshArea.pressed ? primaryDark : Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.1)

                    scale: refreshArea.pressed ? 0.9 : 1.0
                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 100 } }

                    Row {
                        anchors.centerIn: parent
                        spacing: 3
                        Components.Glyph { width: 10; name: "refresh-cw"; ink: Theme.detailTextBright; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "刷新"; color: Theme.detailTextBright; font.family: Theme.fontFamily; font.pixelSize: 8; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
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
                    anchors.leftMargin: 8
                    anchors.right: refreshChip.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    height: 22
                    contentWidth: qualityRow.implicitWidth
                    contentHeight: height
                    flickableDirection: Flickable.HorizontalFlick
                    clip: true
                    boundsBehavior: Flickable.DragOverBounds

                    Row {
                        id: qualityRow
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter

                        Repeater {
                            model: detailPage.availableQualities

                            Rectangle {
                                id: qualityItem
                                height: 18
                                width: Math.max(34, qItemText.implicitWidth + 10)
                                radius: 9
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
                                    font.pixelSize: 9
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
                height: visible ? 84 : 0
                visible: detailPage.detailContentReady
                         && controller.video.videoPartModel() && controller.video.videoPartModel().count > 1
                clip: true

                Row {
                    id: partsHeader
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: 8
                    spacing: 5
                    height: 12

                    Components.Glyph {
                        width: 12
                        name: "list-video"
                        ink: primaryLight
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: "选集"
                        color: primaryLight
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: controller && controller.video.videoPartModel()
                              ? controller.video.videoPartModel().count + "P"
                              : ""
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                ListView {
                    id: videoPartList
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: partsHeader.bottom
                    anchors.topMargin: 5
                    height: 60
                    orientation: ListView.Horizontal
                    clip: true
                    // VideoPartCard 纯属性驱动、无瞬态状态，复用安全（多P可达数百项）
                    reuseItems: true
                    spacing: 6
                    leftMargin: 8
                    rightMargin: 8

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
                width: parent.width - 16
                anchors.horizontalCenter: parent.horizontalCenter
                radius: 10
                color: surfaceColor
                border.color: surfaceBorder
                border.width: 1
                height: detailPage.detailContentReady ? descColumn.implicitHeight + 18 : 48

                Canvas {
                    visible: !detailPage.detailContentReady
                    anchors.fill: parent
                    anchors.margins: 9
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
                        ctx.fillStyle = Qt.rgba(96 / 255, 165 / 255, 250 / 255, 0.18)
                        ctx.beginPath()
                        ctx.moveTo(4, 0)
                        ctx.lineTo(42, 0)
                        ctx.quadraticCurveTo(46, 0, 46, 4)
                        ctx.quadraticCurveTo(46, 8, 42, 8)
                        ctx.lineTo(4, 8)
                        ctx.quadraticCurveTo(0, 8, 0, 4)
                        ctx.quadraticCurveTo(0, 0, 4, 0)
                        ctx.fill()
                        ctx.fillStyle = Qt.rgba(148 / 255, 163 / 255, 184 / 255, 0.14)
                        var widths = [width * 0.92, width * 0.76]
                        for (var i = 0; i < widths.length; ++i) {
                            var y = 17 + i * 11
                            var w = widths[i]
                            ctx.beginPath()
                            ctx.moveTo(4, y)
                            ctx.lineTo(w - 4, y)
                            ctx.quadraticCurveTo(w, y, w, y + 4)
                            ctx.quadraticCurveTo(w, y + 8, w - 4, y + 8)
                            ctx.lineTo(4, y + 8)
                            ctx.quadraticCurveTo(0, y + 8, 0, y + 4)
                            ctx.quadraticCurveTo(0, y, 4, y)
                            ctx.fill()
                        }
                    }
                }

                Column {
                    visible: detailPage.detailContentReady && opacity > 0
                    id: descColumn
                    anchors.fill: parent
                    anchors.margins: 9
                    spacing: 6

                    Row {
                        spacing: 5
                        height: 12

                        Components.Glyph {
                            width: 12; name: "book-open"; ink: Theme.primaryLight
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: "简介"
                            color: primaryLight
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.bold: true
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: detailPage.bvid && detailPage.bvid.length > 0
                                  ? "· " + detailPage.bvid
                                  : ""
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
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
                        height: Math.min(descText.implicitHeight, 80)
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
                            font.pixelSize: 10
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
                width: parent.width - 16
                anchors.horizontalCenter: parent.horizontalCenter
                visible: detailPage.detailContentReady && controller && controller.videoSeasonId > 0
                height: visible ? 42 : 0
                clip: true
                radius: 10
                color: seasonEntryArea.pressed ? Qt.rgba(0.23, 0.51, 0.96, 0.16) : surfaceColor
                border.color: seasonEntryArea.pressed ? Qt.rgba(0.38, 0.70, 1.0, 0.36) : surfaceBorder
                border.width: 1

                Behavior on color { ColorAnimation { duration: 120 } }
                Behavior on border.color { ColorAnimation { duration: 120 } }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    Rectangle {
                        width: 24
                        height: 24
                        radius: 12
                        antialiasing: true
                        color: Qt.rgba(0.23, 0.51, 0.96, 0.16)
                        border.color: Qt.rgba(0.38, 0.70, 1.0, 0.24)
                        border.width: 1
                        anchors.verticalCenter: parent.verticalCenter

                        Item {
                            width: 12
                            height: 12
                            anchors.centerIn: parent

                            Rectangle {
                                width: 8
                                height: 8
                                radius: 2
                                antialiasing: true
                                color: "transparent"
                                border.color: primaryLight
                                border.width: 1
                                x: 0
                                y: 4
                            }
                            Rectangle {
                                width: 8
                                height: 8
                                radius: 2
                                antialiasing: true
                                color: primaryLight
                                x: 4
                                y: 0
                            }
                        }
                    }

                    Column {
                        width: parent.width - 60
                        spacing: 3
                        anchors.verticalCenter: parent.verticalCenter

                        Text {
                            width: parent.width
                            text: "合集·" + (controller && controller.videoSeasonTitle ? controller.videoSeasonTitle : "合集")
                            color: Theme.bright
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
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
                            font.pixelSize: 9
                            elide: Text.ElideRight
                        }
                    }

                    Components.Glyph {
                        width: 14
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
                width: parent.width - 16
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                visible: detailPage.detailContentReady && controller && controller.videoBvid === detailPage.bvid
                readonly property var relatedModel: controller ? controller.season.relatedVideoModel() : null
                Component.onCompleted: {
                    detailPage.relatedSectionReady = true
                    detailPage.updateRelatedSectionNearViewport()
                }

                Rectangle {
                    id: relatedEntryCard
                    width: parent.width
                    height: 42
                    radius: 10
                    color: relatedArea.pressed ? Theme.bgCardHover : surfaceColor
                    border.color: relatedArea.pressed ? Theme.accentLine : surfaceBorder
                    border.width: 1

                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Components.Glyph {
                            width: 22; name: "clapperboard"; ink: Theme.primaryLight
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Column {
                            width: parent.width - 60
                            spacing: 3
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                width: parent.width
                                text: "更多推荐"
                                color: Theme.bright
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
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
                                font.pixelSize: 9
                                elide: Text.ElideRight
                            }
                        }

                        Components.Glyph {
                            width: 14; name: "chevron-right"; ink: Theme.primaryLight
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
                    height: detailPage.relatedExpanded ? 135 : 0
                    visible: detailPage.relatedExpanded
                    clip: true

                    ListView {
                        id: relatedList
                        anchors.fill: parent
                        orientation: ListView.Horizontal
                        spacing: 6
                        clip: true
                        // VideoCardCompact 已适配 pooled/reused，可安全复用
                        reuseItems: true
                        cacheBuffer: 240
                        displayMarginBeginning: 80
                        displayMarginEnd: 80
                        model: relatedSection.relatedModel
                        leftMargin: 2
                        rightMargin: 2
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
                        anchors.leftMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Repeater {
                            model: 3
                            Components.VideoCardCompact {
                                width: Theme.cardWidth
                                height: 135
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
                        font.pixelSize: 9
                    }
                }
            }

            // 底部保留轻微呼吸感
            Item {
                width: parent.width
                height: 3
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
        height: 32
        icon: ({ like: "thumbs-up", coin: "coin", star: "star", watchlater: "clock-fading" })[iconType] || ""
        iconSize: 18
        textSize: 10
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
        height: 26
        icon: ({ comment: "messages-square", download: "download", subtitle: "captions" })[iconType] || ""
        iconSize: 14
        textSize: 10
        onClicked: triggered()
    }

    // ═══════════════════════════════════════════════════════════
    // 完整标题弹出层（视频标题 / 分集标题共用统一弹出壳）
    // ═══════════════════════════════════════════════════════════
    Components.PopupSheet {
        id: fullTitleSheet
        objectName: "fullTitleSheet"
        z: 200
        open: detailPage.fullTitleVisible || detailPage.fullPartTitleVisible
        cardWidth: 268
        icon: detailPage._titleSheetIsPart ? "list-video" : "clapperboard"
        title: detailPage._titleSheetIsPart ? "分集标题" : "视频标题"
        subtitle: !detailPage._titleSheetIsPart && detailPage.bvid.length > 0 ? detailPage.bvid : ""
        onClosed: {
            detailPage.fullTitleVisible = false
            detailPage.fullPartTitleVisible = false
        }

        Flickable {
            width: parent.width
            height: Math.min(96, Math.max(24, fullTitleContent.implicitHeight))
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
                cardWidth: 236
                cardHeight: 148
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
                    spacing: 4
                    boundsBehavior: Flickable.StopAtBounds

                    header: Item {
                        width: subtitleListDialog.width
                        height: 34
                        readonly property bool noneSelected: !controller || controller.selectedSubtitleId <= 0

                        Rectangle {
                            objectName: "subtitleOptionNone"
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 30
                            radius: 8
                            color: noSubArea.pressed ? Theme.border
                                 : parent.noneSelected ? Theme.accentTint : Theme.bgTertiary
                            border.color: parent.noneSelected ? Theme.accentLine : "transparent"
                            border.width: 1
                            scale: noSubArea.pressed ? 0.97 : 1.0
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 95 } }

                            Components.Glyph {
                                anchors.left: parent.left
                                anchors.leftMargin: 9
                                anchors.verticalCenter: parent.verticalCenter
                                width: 14
                                name: parent.parent.noneSelected ? "check" : "circle"
                                ink: parent.parent.noneSelected ? Theme.primaryLight : Theme.textTertiary
                            }

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 28
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: "不使用字幕"
                                color: parent.parent.noneSelected ? Theme.bright : Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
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
                        height: noSubs ? 44 : 0

                        Text {
                            anchors.centerIn: parent
                            text: "该视频暂无外挂字幕"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                        }
                    }

                    delegate: Rectangle {
                        objectName: "subtitleOption_" + index
                        width: subtitleListDialog.width
                        height: 30
                        radius: 8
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
                            anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14
                            name: parent.isSelected ? "check" : "captions"
                            ink: parent.isSelected ? Theme.primaryLight : Theme.textSecondary
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 28
                            anchors.right: aiTag.visible ? aiTag.left : parent.right
                            anchors.rightMargin: aiTag.visible ? 6 : 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.lan_doc || modelData.lan || ("字幕 " + (index + 1))
                            color: parent.isSelected ? Theme.bright : Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: parent.isSelected ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            id: aiTag
                            visible: parent.isAi
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            height: 14
                            radius: 4
                            color: Theme.bgSecondary
                            border.color: Theme.border

                            Text {
                                anchors.centerIn: parent
                                text: "AI"
                                color: Theme.textTertiary
                                font.family: Theme.fontFamily
                                font.pixelSize: 8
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
                cardWidth: 222
                icon: "coin"
                title: "投币支持"
                subtitle: controller && controller.loggedIn && controller.userCoins !== undefined
                          ? ("硬币 " + controller.userCoins) : ""
                onClosed: detailPage.coinPickerVisible = false

                Column {
                    width: parent.width
                    spacing: 6

                    Row {
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: [1, 2]

                            Rectangle {
                                id: coinOptionCard
                                objectName: "coinOption_" + modelData
                                width: (parent.width - 6) / 2
                                height: 54
                                radius: 9
                                color: coinChooseArea.pressed ? Theme.accentTint : Theme.bgTertiary
                                border.color: coinChooseArea.pressed ? Theme.accentLine : Theme.border
                                border.width: 1
                                scale: coinChooseArea.pressed ? 0.95 : 1.0
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 95 } }
                                Behavior on border.color { ColorAnimation { duration: 95 } }

                                Components.Glyph {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: modelData > 1 ? 7 : 8
                                    width: modelData > 1 ? 24 : 22
                                    name: modelData > 1 ? "coins" : "coin"
                                    ink: Theme.primaryLight
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    y: 34
                                    text: modelData + " 枚硬币"
                                    color: Theme.bright
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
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
                        height: 26
                        radius: 8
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
                            anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Components.Glyph {
                                width: 13
                                name: "thumbs-up"
                                filled: detailPage.coinSelectLike
                                ink: detailPage.coinSelectLike ? Theme.primaryLight : Theme.textTertiary
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                text: "同时点赞视频"
                                color: detailPage.coinSelectLike ? Theme.textPrimary : Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Rectangle {
                            anchors.right: parent.right
                            anchors.rightMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14
                            height: 14
                            radius: 4
                            color: detailPage.coinSelectLike ? Theme.primary : "transparent"
                            border.color: detailPage.coinSelectLike ? Theme.primary : Theme.borderLight
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Components.Glyph {
                                anchors.centerIn: parent
                                width: 10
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
                cardWidth: 236
                cardHeight: 148
                icon: "star"
                title: "收藏到"
                subtitle: folderCount > 0 ? (folderCount + " 个") : ""
                onClosed: detailPage.favoritePickerVisible = false

                ListView {
                    id: favoriteFolderListDialog
                    anchors.fill: parent
                    model: favoritePickerSheet.folderModel
                    clip: true
                    spacing: 4
                    boundsBehavior: Flickable.StopAtBounds
                    visible: count > 0

                    delegate: Rectangle {
                        objectName: "favoriteFolderOption_" + index
                        width: favoriteFolderListDialog.width
                        height: 32
                        radius: 8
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
                            anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14
                            name: "folder-open"
                            ink: Theme.primaryLight
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 28
                            anchors.right: folderCountText.left
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: parent.folderTitle || "默认收藏夹"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }

                        Text {
                            id: folderCountText
                            anchors.right: folderAddGlyph.left
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            text: parent.folderMediaCount + " 项"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                        }

                        Components.Glyph {
                            id: folderAddGlyph
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12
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
                    spacing: 6
                    visible: favoriteFolderListDialog.count === 0

                    Components.Glyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 18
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
                        font.pixelSize: 10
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
    }

    onVisibleChanged: {
        if (visible) {
            if (_completed && !pageTransitionActive) _heroImagesReady = true
            restorePartListPosition()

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
