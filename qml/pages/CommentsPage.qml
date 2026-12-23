import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import "../js/ImageUrl.js" as ImageUrl
import "../js/RichText.js" as RichText
import ".."

Rectangle {
    id: commentsPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary

    // 字体清晰度：在小字号+深色背景下，NativeRendering+强 Hinting 容易出现横竖笔画粗细不一致。
    // 这里统一改为 QtRendering 并关闭 Hinting，让抗锯齿更均匀。
    readonly property int _textRenderType: Text.QtRendering
    readonly property int _hinting: Font.PreferNoHinting
    readonly property bool _textAA: true
    readonly property int _commentBodyFontSize: Theme.fontBody + Theme.px(2)
    readonly property color _pageTopGlow: Theme.bgPrimary
    readonly property color _pageBottomGlow: Theme.bgPrimary
    readonly property color _panelFill: Theme.bgSecondary
    readonly property color _panelBorder: Theme.border
    readonly property color _cardFill: Theme.bgSecondary
    readonly property color _cardFillStrong: Theme.bgCardHover
    readonly property color _chipFill: Theme.accentTint
    readonly property color _mutedText: Theme.textTertiary
    readonly property int _headerHeight: Theme.py(30)
    readonly property int _metaStripHeight: Theme.py(22)
    readonly property int _commentPictureWidth: Theme.px(96)
    readonly property int _commentPictureHeight: Theme.py(51)
    readonly property int _listContentW: Theme.wide ? Math.min(width - Theme.px(24), 680) : Math.max(0, width - 12)

    property var controller: null
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property string contextBvid: ""
    property var contextOid: 0
    property int contextType: 1
    property string contextKey: ""
    property string contextTitle: ""
    property string loadedCommentsBvid: ""
    property int viewMode: 0 // 0=主评论列表,1=子评论详情
    property real mainCommentContentY: 0
    property var selectedComment: null
    property bool imageFullscreenVisible: false
    property bool imageOpenPending: false
    property string fullscreenImageUrl: ""
    property bool autoLoadingComments: false
    property bool autoLoadingReplies: false
    property bool commentLoadMoreCooling: false
    property bool replyLoadMoreCooling: false
    property bool initialCommentsRequested: false
    property bool commentsModelAttached: false
    property bool commentImagesDeferred: false
    property bool commentLoadingMaskVisible: false
    signal backClicked()
    signal homeRequested()
    signal upRequested(var mid)

    function openUserProfile(mid) {
        var m = Number(mid || 0)
        if (m > 0) commentsPage.upRequested(m)
    }

    function deferCommentImages() {
        commentImageResumeTimer.stop()
        commentImagesDeferred = true
    }

    function resumeCommentImagesSoon() {
        commentImageResumeTimer.restart()
    }

    Timer {
        id: commentImageResumeTimer
        interval: 120
        repeat: false
        onTriggered: commentsPage.commentImagesDeferred = false
    }

    Timer {
        id: commentLoadingMaskTimer
        interval: 320
        repeat: false
        onTriggered: commentsPage.commentLoadingMaskVisible = false
    }

    Timer {
        id: commentLoadMoreCooldownTimer
        interval: 650
        repeat: false
        onTriggered: commentsPage.commentLoadMoreCooling = false
    }

    Timer {
        id: replyLoadMoreCooldownTimer
        interval: 650
        repeat: false
        onTriggered: commentsPage.replyLoadMoreCooling = false
    }

    function showCommentLoadingMask() {
        commentLoadingMaskTimer.stop()
        commentLoadingMaskVisible = true
    }

    function hideCommentLoadingMaskSoon() {
        Qt.callLater(function() {
            Qt.callLater(function() {
                Qt.callLater(function() {
                    commentLoadingMaskTimer.restart()
                })
            })
        })
    }

    function currentContextBvid() {
        if (contextBvid && contextBvid.length > 0) return contextBvid
        return controller ? (controller.videoBvid || "") : ""
    }

    function currentCommentOid() {
        var oid = String(contextOid || "").trim()
        if (oid.length > 0 && oid !== "0") return oid
        return controller ? String(controller.videoAid || 0) : ""
    }

    function currentCommentType() {
        var typ = Number(contextType || 0)
        return typ > 0 ? typ : 1
    }

    function currentCommentKey() {
        if (contextKey && contextKey.length > 0) return contextKey
        var bvid = currentContextBvid()
        if (bvid && bvid.length > 0) return bvid
        var oid = currentCommentOid()
        var typ = currentCommentType()
        return hasValidCommentOid(oid) ? "comment:" + typ + ":" + oid : ""
    }

    function hasValidCommentOid(oid) {
        return oid && oid.length > 0 && oid !== "0"
    }

    function syncCommentContext() {
        var key = currentCommentKey()
        if (!key || key.length === 0) return false
        if (loadedCommentsBvid === key) return true

        viewMode = 0
        selectedComment = null
        mainCommentContentY = 0
        autoLoadingComments = false
        autoLoadingReplies = false
        commentLoadMoreCooling = false
        replyLoadMoreCooling = false
        initialCommentsRequested = false
        commentsModelAttached = false
        commentLoadingMaskVisible = false
        loadedCommentsBvid = key
        return true
    }

    function queueInitialCommentsIfNeeded() {
        if (!syncCommentContext()) return
        if (initialCommentsRequested && controller && !hasReusableCurrentComments()) {
            var cm = controller.comments.commentModel()
            if (!cm || (!cm.loading && cm.count === 0)) {
                initialCommentsRequested = false
                commentsModelAttached = false
            }
        }
        if (initialCommentsRequested) return
        showInitialCommentLoadingIfNeeded()
        if (!visible || pageTransitionActive) return
        Qt.callLater(requestInitialComments)
    }

    onPageTransitionActiveChanged: {
        if (!pageTransitionActive && visible && !initialCommentsRequested) {
            Qt.callLater(requestInitialComments)
        }
    }

    function hasReusableCurrentComments() {
        if (!controller || !controller.comments) return false
        if (controller.comments.commentsReadyForContext) {
            return controller.comments.commentsReadyForContext(currentCommentKey())
        }
        return !!controller.comments.commentsReady
    }

    function showInitialCommentLoadingIfNeeded() {
        if (!controller || viewMode !== 0 || initialCommentsRequested) return
        if (!hasValidCommentOid(currentCommentOid()) || currentCommentType() <= 0) return
        if (hasReusableCurrentComments()) return
        showCommentLoadingMask()
    }

    function updateCommentLoadingMask() {
        if (viewMode !== 0) {
            commentLoadingMaskVisible = false
            return
        }
        if (hasReusableCurrentComments()) {
            commentLoadingMaskVisible = false
            return
        }
        var cm = controller ? controller.comments.commentModel() : null
        if (!initialCommentsRequested || (cm && cm.loading && commentList.count === 0)) {
            showCommentLoadingMask()
        } else {
            hideCommentLoadingMaskSoon()
        }
    }

    property real viewOffsetX: 0

    NumberAnimation {
        id: viewModeTransition
        target: commentsPage
        property: "viewOffsetX"
        to: 0
        duration: Theme.animNormal
        easing.type: Easing.OutCubic
    }

    function playViewModeTransition(forward) {
        viewModeTransition.stop()
        viewOffsetX = forward ? Theme.pageShift : -Theme.pageShift
        viewModeTransition.from = viewOffsetX
        viewModeTransition.start()
    }

    onViewModeChanged: {
        updateCommentLoadingMask()
        if (visible && !pageTransitionActive) {
            playViewModeTransition(viewMode === 1)
        }
    }
    onControllerChanged: queueInitialCommentsIfNeeded()
    onContextBvidChanged: {
        if (visible) queueInitialCommentsIfNeeded()
    }
    onContextOidChanged: {
        if (visible) queueInitialCommentsIfNeeded()
    }
    onContextTypeChanged: {
        if (visible) queueInitialCommentsIfNeeded()
    }
    onContextKeyChanged: {
        if (visible) queueInitialCommentsIfNeeded()
    }

    function requestInitialComments() {
        if (!controller || initialCommentsRequested || !visible || pageTransitionActive) return
        var oid = currentCommentOid()
        var typ = currentCommentType()
        var key = currentCommentKey()
        if (!hasValidCommentOid(oid) || typ <= 0 || key.length === 0) return
        initialCommentsRequested = true
        commentsModelAttached = true
        if (hasReusableCurrentComments()) {
            commentLoadingMaskVisible = false
            return
        }
        showCommentLoadingMask()
        if (controller.comments.fetchCommentsForContext) {
            controller.comments.fetchCommentsForContext(oid, typ, key, 1, false)
        } else {
            controller.comments.fetchComments()
        }
        updateCommentLoadingMask()
    }

    function openCommentDetail(commentObj) {
        selectedComment = commentObj
        mainCommentContentY = commentList.contentY
        viewMode = 1
        if (controller && controller.comments.fetchCommentRepliesForContext) {
            controller.comments.fetchCommentRepliesForContext(currentCommentOid(), currentCommentType(),
                                                              currentCommentKey(), commentObj.rpid)
        } else if (controller) {
            controller.comments.fetchCommentReplies(commentObj.rpid)
        }
    }

    function toggleCommentLike(rpid, liked) {
        if (!controller || !controller.comments || !controller.comments.toggleCommentLike) return
        controller.comments.toggleCommentLike(currentCommentOid(), currentCommentType(),
                                              Number(rpid || 0), !!liked)
    }

    function commentImageSource(url) {
        return ImageUrl.prioritizedSource(ImageUrl.originalImageSource(url), true)
    }

    function commentThumbSource(url, priority) {
        return ImageUrl.prioritizedSource(ImageUrl.rawImageSource(url), priority !== false)
    }

    // 圆形裁剪由 image provider 的 round/ 前缀完成，无需 OpacityMask
    // 统一取 48x48（页内显示 20/22/24px），与其他页面头像共用缓存键
    function avatarImageSource(url) {
        if (!url) return ""
        var s = String(url)
        if (s.indexOf("image://") === 0 || s.indexOf("data:image/") === 0) return s
        return "image://bili/round/size/48x48/" + encodeURIComponent(s)
    }

    function openVideoLink(link) {
        if (!link || !controller || !controller.video || !controller.video.resolveVideoLink) return
        controller.video.resolveVideoLink(link)
    }

    function firstPicture(pictures) {
        if (!pictures || pictures.length === 0) return ""
        return pictures[0] || ""
    }

    function compactCount(value) {
        var n = Number(value || 0)
        if (n <= 0) return ""
        if (n >= 10000) return (n / 10000.0).toFixed(n >= 100000 ? 0 : 1) + "w"
        if (n >= 1000) return (n / 1000.0).toFixed(n >= 10000 ? 0 : 1) + "k"
        return n.toString()
    }

    function levelAccent(level) {
        switch (Number(level || 0)) {
        case 1: return "#60a5fa"
        case 2: return "#34d399"
        case 3: return "#f59e0b"
        case 4: return "#fb7185"
        case 5: return "#a78bfa"
        case 6: return "#f472b6"
        default: return Theme.primary
        }
    }

    function isOwner(mid) {
        return controller && mid && controller.videoOwnerMid > 0 && (Number(mid) === Number(controller.videoOwnerMid))
    }

    function openCommentImage(url) {
        if (!url) return
        if (controller) controller.toastMessage("正在打开图片...")
        // 系统 FileManagerImageViewer 只能打开本地文件；让 C++ 先下载到 /tmp 后发回本地路径。
        if (controller && typeof imageViewer !== "undefined" && imageViewer) {
            imageOpenPending = true
            controller.viewer.prepareImageForViewer(ImageUrl.originalUrl(url), commentThumbSource(url),
                                                     Qt.size(_commentPictureWidth * 2, _commentPictureHeight * 2))
            return
        }
        // 兜底：宿主未注入 imageViewer 时使用旧预览。
        commentsPage.fullscreenImageUrl = url
        commentsPage.imageFullscreenVisible = !!commentsPage.fullscreenImageUrl
    }

    function openSystemImageViewer(localPath) {
        if (!localPath) return
        if (typeof imageViewer !== "undefined" && imageViewer) {
            imageViewer.open(localPath)
            id_pop_container.show("qrc:/qml/audiopages/FileManagerImageViewer.qml")
        } else {
            commentsPage.fullscreenImageUrl = localPath
            commentsPage.imageFullscreenVisible = true
        }
    }

    function internalBack() {
        if (imageFullscreenVisible) {
            imageFullscreenVisible = false
            fullscreenImageUrl = ""
            return
        }
        if (viewMode === 1) {
            viewMode = 0
            Qt.callLater(function() {
                commentList.contentY = mainCommentContentY
            })
            return
        }
        commentsPage.backClicked()
    }

    function requestMoreCommentsIfNeeded() {
        if (!controller || viewMode !== 0) return
        if (controller.comments && controller.comments.hasMore === false) return
        var cm = controller.comments.commentModel()
        if (!cm || cm.loading || autoLoadingComments || commentLoadMoreCooling || commentList.count <= 0) return
        if (commentList.contentHeight <= commentList.height) return
        autoLoadingComments = true
        commentLoadMoreCooling = true
        commentLoadMoreCooldownTimer.restart()
        if (controller.comments.fetchMoreCommentsForContext) {
            controller.comments.fetchMoreCommentsForContext(currentCommentOid(), currentCommentType(),
                                                            currentCommentKey())
        } else {
            controller.comments.fetchMoreComments()
        }
    }

    function requestMoreRepliesIfNeeded() {
        if (!controller || viewMode !== 1 || !controller.comments.replyHasMore) return
        var rm = controller.comments.commentReplyModel()
        if (!rm || rm.loading || autoLoadingReplies || replyLoadMoreCooling || rm.count <= 0) return
        // 内容未撑满视口时无法滚动触底，仍应继续拉取下一页。
        autoLoadingReplies = true
        replyLoadMoreCooling = true
        replyLoadMoreCooldownTimer.restart()
        if (controller.comments.fetchMoreCommentRepliesForContext) {
            controller.comments.fetchMoreCommentRepliesForContext(currentCommentOid(), currentCommentType(),
                                                                  currentCommentKey())
        } else {
            controller.comments.fetchMoreCommentReplies()
        }
    }

    function maybeAutoLoadMoreReplies() {
        if (viewMode !== 1) return
        if (!controller || !controller.comments.replyHasMore) return
        var rm = controller.comments.commentReplyModel()
        if (!rm || rm.loading || rm.count <= 0) return
        if (replyDetailFlick.contentHeight <= replyDetailFlick.height + 2
                || replyDetailFlick.contentY + replyDetailFlick.height >= replyDetailFlick.contentHeight - 18) {
            requestMoreRepliesIfNeeded()
        }
    }

    function isAnyCommentLoading() {
        if (!controller) return false
        var cm = controller.comments.commentModel()
        var rm = controller.comments.commentReplyModel()
        return (cm && cm.loading) || (rm && rm.loading)
    }





    Components.TitleBar {
        id: headerWrap
        title: viewMode === 1 ? "评论详情" : "评论区"
        titleSuffix: {
            if (viewMode === 1) {
                var n = selectedComment ? Number(selectedComment.rcount || 0) : 0
                var rm = controller ? controller.comments.commentReplyModel() : null
                return String(n || (rm && rm.totalCount) || (rm && rm.count) || 0) + " 条回复"
            }
            var cm = controller ? controller.comments.commentModel() : null
            return String((cm && cm.totalCount) || 0) + " 条"
        }
        onBackClicked: commentsPage.internalBack()
        onHomeClicked: commentsPage.homeRequested()
    }

    ListView {
        id: commentList
        anchors.top: headerWrap.bottom
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: commentsPage._listContentW
        anchors.bottomMargin: Theme.py(4)
        model: controller && commentsPage.commentsModelAttached ? controller.comments.commentModel() : null
        spacing: Theme.py(5)
        clip: true
        // 不开 reuseItems（默认即 false）：每条有独立的 bodyExpanded 状态，复用会串
        cacheBuffer: Theme.py(360)
        displayMarginBeginning: Theme.py(120)
        displayMarginEnd: Theme.py(240)
        visible: viewMode === 0
        transform: Translate { x: commentsPage.viewOffsetX }
        onMovementStarted: commentsPage.deferCommentImages()
        onFlickStarted: commentsPage.deferCommentImages()
        onFlickEnded: commentsPage.resumeCommentImagesSoon()
        onMovementEnded: {
            commentsPage.resumeCommentImagesSoon()
            if (contentY + height >= contentHeight - Theme.py(18)) {
                commentsPage.requestMoreCommentsIfNeeded()
            }
        }
        onCountChanged: commentsPage.updateCommentLoadingMask()

        delegate: Rectangle {
            id: commentDelegate
            property bool imagesInViewport: false
            property bool pinned: (typeof isTop !== "undefined" && !!isTop)
                                  || (typeof is_top !== "undefined" && !!is_top)
                                  || (!!model && !!model.isTop)
                                  || (!!model && !!model.is_top)
            property bool maybeHasPicture: !!(model.pictures && model.pictures.length > 0)
            property string cachedAvatarSource: model.avatar
                ? ImageUrl.prioritizedSource(commentsPage.avatarImageSource(model.avatar), imagesInViewport) : ""
            property bool bodyExpanded: false
            property string cachedPictureUrl: commentsPage.firstPicture(model.pictures)
            property string cachedPictureSource: cachedPictureUrl
                ? commentsPage.commentThumbSource(cachedPictureUrl, imagesInViewport) : ""
            property bool liked: !!model.liked

            function updateImagePriority() {
                imagesInViewport = y + height >= commentList.contentY && y <= commentList.contentY + commentList.height
            }
            Component.onCompleted: updateImagePriority()
            onYChanged: updateImagePriority()
            onHeightChanged: updateImagePriority()
            Connections {
                target: commentList
                function onMovementEnded() { commentDelegate.updateImagePriority() }
                function onContentYChanged() {
                    if (!commentList.moving) commentDelegate.updateImagePriority()
                }
            }

            width: commentList.width
            height: realRow.height + Theme.py(12)
            radius: Theme.px(12)
            color: pinned ? Theme.withAlpha(_cardFillStrong, 0.98) : Theme.withAlpha(_cardFill, 0.98)
            border.color: pinned ? Theme.withAlpha(Theme.primary, 0.34) : Theme.withAlpha(_panelBorder, 0.9)
            border.width: 1

            Item {
                id: realContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Theme.px(6)
                anchors.rightMargin: Theme.px(6)
                anchors.topMargin: Theme.py(6)
                height: realRow.height

                Row {
                    id: realRow
                    width: parent.width
                    spacing: Theme.px(6)

                        Rectangle {
                            id: commentAvatarBox
                            objectName: "commentAvatar_" + index
                            width: Theme.py(22)
                            height: Theme.py(22)
                            radius: height / 2
                            color: Theme.bgTertiary

                            Image {
                                anchors.fill: parent
                                source: commentDelegate.cachedAvatarSource
                                sourceSize: Qt.size(48, 48)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                mipmap: true
                                opacity: status === Image.Ready ? 1 : 0
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -Theme.px(4)
                                enabled: Number(model.mid || 0) > 0
                                onClicked: commentsPage.openUserProfile(model.mid)
                            }
                        }

                        Column {
                            id: commentBodyColumn
                            width: Math.max(0, parent.width - commentAvatarBox.width - parent.spacing)
                            spacing: Theme.py(4)

                            Row {
                                width: parent.width
                                spacing: Theme.px(4)

                                Text {
                                    width: Math.min(Theme.wide ? Theme.px(180) : Theme.px(90), implicitWidth)
                                    text: model.userName || ""
                                    color: model.isVip ? Theme.accent : Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    elide: Text.ElideRight
                                    anchors.verticalCenter: parent.verticalCenter
                                    renderType: commentsPage._textRenderType
                                    font.hintingPreference: commentsPage._hinting
                                    antialiasing: commentsPage._textAA
                                }

                                Rectangle {
                                    visible: commentsPage.isOwner(model.mid)
                                    width: ownerTagText.implicitWidth + Theme.px(8)
                                    height: Theme.py(12)
                                    radius: height / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.withAlpha(Theme.accent, 0.18)
                                    border.color: Theme.withAlpha(Theme.accent, 0.28)
                                    border.width: 1

                                    Text {
                                        id: ownerTagText
                                        anchors.centerIn: parent
                                        text: "UP"
                                        color: Theme.accent
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontTiny
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    visible: (model.level || 0) > 0
                                    width: levelText.implicitWidth + Theme.px(8)
                                    height: Theme.py(12)
                                    radius: height / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.withAlpha(commentsPage.levelAccent(model.level || 0), 0.16)
                                    border.color: Theme.withAlpha(commentsPage.levelAccent(model.level || 0), 0.30)
                                    border.width: 1

                                    Text {
                                        id: levelText
                                        anchors.centerIn: parent
                                        text: "Lv" + (model.level || 0)
                                        color: commentsPage.levelAccent(model.level || 0)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontTiny
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    visible: commentDelegate.pinned
                                    width: topTagText.implicitWidth + Theme.px(10)
                                    height: Theme.py(13)
                                    radius: height / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Qt.rgba(0.23, 0.51, 0.96, 0.18)
                                    border.color: Qt.rgba(0.38, 0.70, 1.0, 0.36)
                                    border.width: 1

                                    Text {
                                        id: topTagText
                                        anchors.centerIn: parent
                                        text: "TOP"
                                        color: Theme.primaryLight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontTiny
                                        font.bold: true
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                text: model.ctimeText || ""
                                color: _mutedText
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontTiny
                                elide: Text.ElideRight
                                renderType: commentsPage._textRenderType
                                font.hintingPreference: commentsPage._hinting
                                antialiasing: commentsPage._textAA
                            }

                            Column {
                                id: commentBodyPreview
                                property string richContent: RichText.emoteRichText(model.content || "", model.emotes || ({}),
                                                                                    commentsPage._commentBodyFontSize || Theme.fontBody)
                                property real previewHeight: Math.ceil(commentsPage._commentBodyFontSize * 1.22 * 5 + 2)
                                // 正文 Text 始终完整排版（折叠只靠外层 clip），直接用它的
                                // paintedHeight 判断，省掉原先仅用于测高的隐藏 Text
                                property bool hasMore: commentBodyText.paintedHeight > previewHeight + 1
                                width: parent.width
                                spacing: Theme.py(2)

                                Item {
                                    width: parent.width
                                    height: commentDelegate.bodyExpanded || !commentBodyPreview.hasMore
                                            ? commentBodyText.paintedHeight
                                            : commentBodyPreview.previewHeight
                                    clip: !commentDelegate.bodyExpanded && commentBodyPreview.hasMore

                                    Text {
                                        id: commentBodyText
                                        width: parent.width
                                        text: commentBodyPreview.richContent
                                        textFormat: Text.RichText
                                        color: Theme.textPrimary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: commentsPage._commentBodyFontSize
                                        wrapMode: Text.Wrap
                                        elide: Text.ElideNone
                                        lineHeight: 1.22
                                        linkColor: Theme.richTextLinkColor
                                        renderType: commentsPage._textRenderType
                                        font.hintingPreference: commentsPage._hinting
                                        antialiasing: commentsPage._textAA
                                        onLinkActivated: commentsPage.openVideoLink(link)
                                    }
                                }

                                Text {
                                    visible: commentBodyPreview.hasMore
                                    text: commentDelegate.bodyExpanded ? "收起" : "展开更多..."
                                    color: Theme.primaryLight
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontTiny
                                    font.bold: true
                                    renderType: commentsPage._textRenderType
                                    font.hintingPreference: commentsPage._hinting
                                    antialiasing: commentsPage._textAA

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -Theme.px(4)
                                        onClicked: commentDelegate.bodyExpanded = !commentDelegate.bodyExpanded
                                    }
                                }
                            }

                            Row {
                                width: parent.width
                                spacing: Theme.px(6)

                                Rectangle {
                                    visible: !!commentDelegate.cachedPictureUrl
                                    width: commentsPage._commentPictureWidth
                                    height: commentsPage._commentPictureHeight
                                    radius: Theme.px(8)
                                    color: Theme.bgTertiary
                                    border.color: Theme.withAlpha(_panelBorder, 0.95)
                                    border.width: 1
                                    clip: true


                                    Image {
                                        id: commentPictureImage
                                        anchors.fill: parent
                                        source: commentDelegate.cachedPictureSource
                                        sourceSize: Qt.size(commentsPage._commentPictureWidth * 2, commentsPage._commentPictureHeight * 2)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        smooth: false
                                        mipmap: false
                                        opacity: status === Image.Ready ? 1 : 0
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: commentsPage.openCommentImage(commentDelegate.cachedPictureUrl)
                                    }
                                }

                                Item {
                                    width: Math.max(0, parent.width - (commentDelegate.cachedPictureUrl ? commentsPage._commentPictureWidth + Theme.px(6) : 0) - actionButtons.width - parent.spacing)
                                    height: 1
                                }

                                Row {
                                    id: actionButtons
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.px(4)

                                    Rectangle {
                                        width: Math.max(Theme.px(30), likeBtnRow.implicitWidth + Theme.px(10))
                                        height: Theme.py(28)
                                        radius: Theme.radiusMedium
                                        color: likeArea.pressed ? Theme.withAlpha(Theme.primary, 0.15) : "transparent"

                                        Row {
                                            id: likeBtnRow
                                            anchors.centerIn: parent
                                            spacing: Theme.px(3)

                                            Components.Glyph {
                                                width: Theme.px(13); name: "thumbs-up"
                                                ink: commentDelegate.liked ? Theme.primaryLight : Theme.textTertiary
                                                anchors.verticalCenter: parent.verticalCenter
                                            }



                                            Text {
                                                text: commentsPage.compactCount(model.likes || 0)
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fontTiny
                                                color: commentDelegate.liked ? Theme.primary : Theme.textSecondary
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: text.length > 0
                                            }
                                        }

                                        MouseArea {
                                            id: likeArea
                                            anchors.fill: parent
                                            anchors.margins: -Theme.px(2)
                                            onClicked: commentsPage.toggleCommentLike(model.rpid, model.liked)
                                        }
                                    }

                                    Rectangle {
                                        width: Math.max(Theme.px(32), replyBtnRow.implicitWidth + Theme.px(10))
                                        height: Theme.py(28)
                                        radius: Theme.radiusMedium
                                        color: replyArea.pressed ? Theme.withAlpha(Theme.primary, 0.15) : "transparent"

                                        Row {
                                            id: replyBtnRow
                                            anchors.centerIn: parent
                                            spacing: Theme.px(3)

                                            Components.Glyph {
                                                width: Theme.px(13); name: "messages-square"; ink: Theme.textTertiary
                                                anchors.verticalCenter: parent.verticalCenter
                                            }

                                            Text {
                                                text: commentsPage.compactCount(model.rcount || 0)
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fontTiny
                                                color: Theme.textSecondary
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: text.length > 0
                                            }
                                        }

                                        MouseArea {
                                            id: replyArea
                                            anchors.fill: parent
                                            anchors.margins: -Theme.px(2)
                                            onClicked: {
                                                commentsPage.openCommentDetail({
                                                    rpid: model.rpid || 0,
                                                    mid: model.mid || 0,
                                                    userName: model.userName || "",
                                                    avatar: model.avatar || "",
                                                    level: model.level || 0,
                                                    content: model.content || "",
                                                    emotes: model.emotes || ({}),
                                                    pictures: model.pictures || [],
                                                    likes: model.likes || 0,
                                                    liked: model.liked || false,
                                                    rcount: model.rcount || 0,
                                                    ctimeText: model.ctimeText || "",
                                                    isVip: model.isVip || false,
                                                    pinned: commentDelegate.pinned
                                                })
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
        }
        footer: Item {
            width: commentList.width
            readonly property var cm: controller && controller.comments ? controller.comments.commentModel() : null
            readonly property bool loadingMore: !!(cm && cm.loading)
            readonly property bool guestLimited: !!(controller && !controller.loggedIn
                                                    && controller.comments && controller.comments.hasMore === false)
            readonly property bool noMore: !!(controller && controller.comments && controller.comments.hasMore === false)
            visible: commentList.count > 0 && (loadingMore || noMore)
            height: visible ? Theme.py(24) : 0

            Text {
                anchors.centerIn: parent
                text: parent.loadingMore
                      ? "正在加载更多评论..."
                      : (parent.guestLimited ? "未登录仅展示部分热门评论，登录后查看全部" : "没有更多评论了")
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSmall
            }
        }

        Column {
            visible: commentsPage.initialCommentsRequested && commentList.count === 0 && controller && !commentsPage.isAnyCommentLoading()
            anchors.centerIn: parent
            spacing: Theme.py(2)

            Text {
                text: "评论还没刷出来"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                anchors.horizontalCenter: parent.horizontalCenter
            }

            Text {
                text: "稍后再试"
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontTiny
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    Item {
        anchors.top: headerWrap.bottom
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: commentsPage._listContentW
        anchors.bottomMargin: Theme.py(4)
        visible: viewMode === 1
        transform: Translate { x: commentsPage.viewOffsetX }

        ListView {
            id: replyDetailFlick
            anchors.fill: parent
            clip: true
            boundsBehavior: Flickable.DragOverBounds
            // 不开 reuseItems（默认即 false）：delegate 用 Component.onCompleted 命令式加载图片，复用不会重跑、会残留旧项
            cacheBuffer: Theme.py(60)
            spacing: Theme.py(5)
            model: controller ? controller.comments.commentReplyModel() : null

            onMovementStarted: commentsPage.deferCommentImages()
            onFlickStarted: commentsPage.deferCommentImages()
            onFlickEnded: {
                commentsPage.resumeCommentImagesSoon()
                if (atYEnd || contentY + height >= contentHeight - Theme.py(18)) {
                    commentsPage.requestMoreRepliesIfNeeded()
                }
            }
            onMovementEnded: {
                commentsPage.resumeCommentImagesSoon()
                if (atYEnd || contentY + height >= contentHeight - Theme.py(18)) {
                    commentsPage.requestMoreRepliesIfNeeded()
                }
            }
            onAtYEndChanged: {
                if (atYEnd) commentsPage.requestMoreRepliesIfNeeded()
            }
            onContentHeightChanged: {
                if (viewMode === 1) Qt.callLater(commentsPage.maybeAutoLoadMoreReplies)
            }
            onCountChanged: {
                if (viewMode === 1) Qt.callLater(commentsPage.maybeAutoLoadMoreReplies)
            }

            header: Column {
                width: replyDetailFlick.width
                spacing: Theme.py(5)

                Rectangle {
                    width: parent.width
                    height: detailHeaderColumn.height + Theme.py(12)
                    radius: Theme.px(12)
                    color: Theme.withAlpha(_cardFillStrong, 0.98)
                    border.color: Theme.withAlpha(Theme.primary, 0.24)
                    border.width: 1

                    Row {
                        anchors.fill: parent
                        anchors.margins: Theme.px(6)
                        spacing: Theme.px(6)

                        Rectangle {
                            id: replyRootAvatarBox
                            objectName: "replyRootAvatar"
                            width: Theme.py(24)
                            height: Theme.py(24)
                            radius: height / 2
                            color: Theme.bgTertiary

                            Image {
                                anchors.fill: parent
                                source: selectedComment && selectedComment.avatar
                                        ? commentsPage.avatarImageSource(selectedComment.avatar) : ""
                                sourceSize: Qt.size(48, 48)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                mipmap: true
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -Theme.px(4)
                                enabled: !!(selectedComment && Number(selectedComment.mid || 0) > 0)
                                onClicked: commentsPage.openUserProfile(selectedComment ? selectedComment.mid : 0)
                            }
                        }

                        Column {
                            id: detailHeaderColumn
                            width: Math.max(0, parent.width - replyRootAvatarBox.width - parent.spacing)
                            spacing: Theme.py(4)

                            Row {
                                width: parent.width
                                spacing: Theme.px(4)

                                Text {
                                    id: detailUserNameText
                                    width: Math.min(Theme.wide ? Theme.px(180) : Theme.px(88), implicitWidth)
                                    text: selectedComment ? selectedComment.userName : ""
                                    color: selectedComment && selectedComment.isVip ? Theme.accent : Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    elide: Text.ElideRight
                                    anchors.verticalCenter: parent.verticalCenter
                                    renderType: commentsPage._textRenderType
                                    font.hintingPreference: commentsPage._hinting
                                    antialiasing: commentsPage._textAA
                                }

                                Rectangle {
                                    id: detailTopTag
                                    visible: selectedComment && selectedComment.pinned
                                    width: detailTopTagText.implicitWidth + Theme.px(10)
                                    height: Theme.py(13)
                                    radius: height / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Qt.rgba(0.23, 0.51, 0.96, 0.18)
                                    border.color: Qt.rgba(0.38, 0.70, 1.0, 0.36)
                                    border.width: 1

                                    Text {
                                        id: detailTopTagText
                                        anchors.centerIn: parent
                                        text: "TOP"
                                        color: Theme.primaryLight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontTiny
                                        font.bold: true
                                    }
                                }

                                Text {
                                    id: detailTimeText
                                    width: Math.min(Theme.px(80), Math.max(Theme.px(50), implicitWidth))
                                    horizontalAlignment: Text.AlignRight
                                    text: selectedComment ? selectedComment.ctimeText : ""
                                    color: _mutedText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontTiny
                                    anchors.verticalCenter: parent.verticalCenter
                                    renderType: commentsPage._textRenderType
                                    font.hintingPreference: commentsPage._hinting
                                    antialiasing: commentsPage._textAA
                                }

                                Item {
                                    width: Math.max(0, parent.width
                                                    - detailUserNameText.width
                                                    - (detailTopTag.visible ? detailTopTag.width : 0)
                                                    - detailTimeText.width
                                                    - detailLikeBadge.width
                                                    - (detailTopTag.visible ? parent.spacing * 4 : parent.spacing * 3))
                                    height: 1
                                }

                                Rectangle {
                                    id: detailLikeBadge
                                    width: detailLikeText.implicitWidth + Theme.px(10)
                                    height: Theme.py(14)
                                    radius: height / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: selectedComment && selectedComment.liked
                                           ? Theme.withAlpha(Theme.primary, 0.25)
                                           : Theme.withAlpha(Theme.primary, 0.12)
                                    border.color: Theme.withAlpha(Theme.primary, 0.2)
                                    border.width: 1

                                    Text {
                                        id: detailLikeText
                                        anchors.centerIn: parent
                                        text: "赞 " + commentsPage.compactCount(selectedComment ? selectedComment.likes : 0)
                                        color: selectedComment && selectedComment.liked ? Theme.primary : Theme.primaryLight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontTiny
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -Theme.px(2)
                                        onClicked: {
                                            if (selectedComment)
                                                commentsPage.toggleCommentLike(selectedComment.rpid, selectedComment.liked)
                                        }
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                text: selectedComment ? RichText.emoteRichText(selectedComment.content || "", selectedComment.emotes || ({}),
                                                                               commentsPage._commentBodyFontSize || Theme.fontBody) : ""
                                textFormat: Text.RichText
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: commentsPage._commentBodyFontSize
                                wrapMode: Text.Wrap
                                lineHeight: 1.24
                                linkColor: Theme.richTextLinkColor
                                renderType: commentsPage._textRenderType
                                font.hintingPreference: commentsPage._hinting
                                antialiasing: commentsPage._textAA
                                onLinkActivated: commentsPage.openVideoLink(link)
                            }

                            Rectangle {
                                visible: selectedComment && !!commentsPage.firstPicture(selectedComment.pictures)
                                width: commentsPage._commentPictureWidth
                                height: commentsPage._commentPictureHeight
                                radius: Theme.px(8)
                                color: Theme.bgTertiary
                                border.color: Theme.withAlpha(_panelBorder, 0.95)
                                border.width: 1
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    source: selectedComment
                                            ? commentsPage.commentThumbSource(commentsPage.firstPicture(selectedComment.pictures)) : ""
                                    sourceSize: Qt.size(commentsPage._commentPictureWidth * 2, commentsPage._commentPictureHeight * 2)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    mipmap: true
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        if (selectedComment)
                                            commentsPage.openCommentImage(commentsPage.firstPicture(selectedComment.pictures))
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: Theme.py(18)
                    radius: height / 2
                    color: Theme.withAlpha(_chipFill, 0.92)
                    border.color: Theme.withAlpha(_panelBorder, 0.8)
                    border.width: 1

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.px(8)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.px(6)

                        Text {
                            text: "回复列表"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontTiny
                        }

                        Text {
                            text: {
                                var totalReplies = selectedComment ? Number(selectedComment.rcount || 0) : 0
                                var rm = controller ? controller.comments.commentReplyModel() : null
                                var apiTotal = rm && rm.totalCount ? Number(rm.totalCount) : 0
                                var loaded = rm ? rm.count : 0
                                return (totalReplies > 0 ? totalReplies : (apiTotal > 0 ? apiTotal : loaded)) + " 条"
                            }
                            color: _mutedText
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontTiny
                        }
                    }
                }
            }

            delegate: Rectangle {
                width: replyDetailFlick.width
                height: Math.max(replyAvatarBox.height, replyContent.height) + Theme.py(12)
                radius: Theme.px(12)
                color: Theme.withAlpha(_cardFill, 0.98)
                border.color: Theme.withAlpha(_panelBorder, 0.9)
                border.width: 1
                property string replyAvatarSource: ""
                property string replyPictureSource: ""

                function loadReplyImages() {
                    if (commentsPage.commentImagesDeferred) return
                    if (!replyAvatarSource && model.avatar) {
                        replyAvatarSource = commentsPage.avatarImageSource(model.avatar)
                    }
                    if (!replyPictureSource) {
                        var pic = commentsPage.firstPicture(model.pictures)
                        if (pic) replyPictureSource = commentsPage.commentThumbSource(pic)
                    }
                }

                Component.onCompleted: Qt.callLater(loadReplyImages)

                Connections {
                    target: commentsPage
                    function onCommentImagesDeferredChanged() {
                        if (!commentsPage.commentImagesDeferred) Qt.callLater(loadReplyImages)
                    }
                }

                Row {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: Theme.px(6)
                    anchors.rightMargin: Theme.px(6)
                    anchors.topMargin: Theme.py(6)
                    spacing: Theme.px(6)

                    Rectangle {
                        id: replyAvatarBox
                        objectName: "replyItemAvatar_" + index
                        width: Theme.py(20)
                        height: Theme.py(20)
                        radius: height / 2
                        color: Theme.bgTertiary

                        Image {
                            anchors.fill: parent
                            source: replyAvatarSource
                            sourceSize: Qt.size(48, 48)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                            mipmap: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -Theme.px(4)
                            enabled: Number(model.mid || 0) > 0
                            onClicked: commentsPage.openUserProfile(model.mid)
                        }
                    }

                    Column {
                        id: replyContent
                        width: Math.max(0, parent.width - replyAvatarBox.width - parent.spacing)
                        spacing: Theme.py(4)

                        Row {
                            width: parent.width
                            spacing: Theme.px(4)

                            Text {
                                width: Math.min(Theme.wide ? Theme.px(160) : Theme.px(84), implicitWidth)
                                text: model.userName || ""
                                color: model.isVip ? Theme.accent : Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSmall
                                font.bold: true
                                elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                                renderType: commentsPage._textRenderType
                                font.hintingPreference: commentsPage._hinting
                                antialiasing: commentsPage._textAA
                            }

                            Rectangle {
                                visible: commentsPage.isOwner(model.mid)
                                width: replyUpTagText.implicitWidth + Theme.px(8)
                                height: Theme.py(12)
                                radius: height / 2
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.withAlpha(Theme.accent, 0.18)
                                border.color: Theme.withAlpha(Theme.accent, 0.28)
                                border.width: 1

                                Text {
                                    id: replyUpTagText
                                    anchors.centerIn: parent
                                    text: "UP"
                                    color: Theme.accent
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontTiny
                                    font.bold: true
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: model.ctimeText || ""
                            color: _mutedText
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontTiny
                            elide: Text.ElideRight
                            renderType: commentsPage._textRenderType
                            font.hintingPreference: commentsPage._hinting
                            antialiasing: commentsPage._textAA
                        }

                        Text {
                            width: parent.width
                            text: RichText.emoteRichText(model.content || "", model.emotes || ({}),
                                                         commentsPage._commentBodyFontSize || Theme.fontBody)
                            textFormat: Text.RichText
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: commentsPage._commentBodyFontSize
                            wrapMode: Text.Wrap
                            lineHeight: 1.22
                            linkColor: Theme.richTextLinkColor
                            renderType: commentsPage._textRenderType
                            font.hintingPreference: commentsPage._hinting
                            antialiasing: commentsPage._textAA
                            onLinkActivated: commentsPage.openVideoLink(link)
                        }

                        Row {
                            width: parent.width
                            spacing: Theme.px(6)

                            Rectangle {
                                visible: !!commentsPage.firstPicture(model.pictures)
                                width: commentsPage._commentPictureWidth
                                height: commentsPage._commentPictureHeight
                                radius: Theme.px(8)
                                color: Theme.bgTertiary
                                border.color: Theme.withAlpha(_panelBorder, 0.95)
                                border.width: 1
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    source: replyPictureSource
                                    sourceSize: Qt.size(commentsPage._commentPictureWidth * 2, commentsPage._commentPictureHeight * 2)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    mipmap: true
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: commentsPage.openCommentImage(commentsPage.firstPicture(model.pictures))
                                }
                            }

                            Components.IconButton {
                                icon: "thumbs-up"
                                value: commentsPage.compactCount(model.likes || 0)
                                active: !!model.liked
                                width: Theme.px(38)
                                anchors.verticalCenter: parent.verticalCenter
                                onClicked: commentsPage.toggleCommentLike(model.rpid, model.liked)
                            }
                        }
                    }
                }
            }

            footer: Column {
                width: replyDetailFlick.width
                spacing: Theme.py(5)

                Components.ListSkeleton {
                    width: parent.width
                    height: Theme.py(130)
                    variant: "comment"
                    count: 2
                    visible: controller && controller.comments.commentReplyModel()
                             && controller.comments.commentReplyModel().count === 0
                             && commentsPage.isAnyCommentLoading()
                }

                Text {
                    visible: controller && controller.comments.commentReplyModel() && controller.comments.commentReplyModel().count === 0 && !commentsPage.isAnyCommentLoading()
                    text: "这条评论还没有回复"
                    color: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Text {
                    visible: controller && controller.comments.replyHasMore
                             && controller.comments.commentReplyModel()
                             && controller.comments.commentReplyModel().count > 0
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: (controller && controller.comments.commentReplyModel() && controller.comments.commentReplyModel().loading)
                          ? "正在加载更多回复..."
                          : "上滑加载更多回复"
                    color: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSmall
                    topPadding: Theme.py(2)
                    bottomPadding: Theme.py(4)
                }
            }
        }
    }

    // ── 图片全屏查看：仅全屏预览（移除缩放/拖动/手势） ──
    Rectangle {
        id: fullscreenOverlay
        anchors.fill: parent
        visible: opacity > 0
        enabled: commentsPage.imageFullscreenVisible
        opacity: commentsPage.imageFullscreenVisible ? 1 : 0
        z: 1000
        color: Theme.withAlpha(Theme.bgPrimary, 0.94)
        Behavior on opacity {
            NumberAnimation {
                duration: commentsPage.imageFullscreenVisible ? 165 : 130
                easing.type: commentsPage.imageFullscreenVisible ? Easing.OutQuad : Easing.InQuad
            }
        }
        onVisibleChanged: {
            if (!visible && !commentsPage.imageFullscreenVisible) commentsPage.fullscreenImageUrl = ""
        }

        function close() {
            commentsPage.imageFullscreenVisible = false
        }

        MouseArea {
            anchors.fill: parent
            z: 1
            onClicked: fullscreenOverlay.close()
        }

        // 全屏图片：按实际屏幕尺寸解码
        Image {
            id: fullImage
            anchors.fill: parent
            anchors.margins: Theme.px(4)
            z: 2
            scale: commentsPage.imageFullscreenVisible ? 1.0 : 0.94
            Behavior on scale {
                NumberAnimation {
                    duration: commentsPage.imageFullscreenVisible ? 190 : 130
                    easing.type: commentsPage.imageFullscreenVisible ? Easing.OutCubic : Easing.InQuad
                }
            }
            source: commentsPage.commentImageSource(commentsPage.fullscreenImageUrl)
            sourceSize: Qt.size(Math.round(Theme.screenW), Math.round(Theme.screenH))
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            mipmap: true
            smooth: true
        }

        Rectangle {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: Theme.py(6)
            anchors.rightMargin: Theme.px(8)
            width: Theme.px(28)
            height: Theme.py(26)
            radius: Theme.px(8)
            z: 20
            color: closeArea.pressed
                   ? Theme.border
                   : Theme.withAlpha(Theme.bgSecondary, 0.9)
            border.color: Theme.borderLight
            border.width: 1
            scale: closeArea.pressed ? 0.92 : 1.0
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 95 } }

            Components.Glyph {
                anchors.centerIn: parent
                width: Theme.px(14)
                name: "x"
                ink: Theme.textPrimary
            }

            MouseArea {
                id: closeArea
                anchors.fill: parent
                anchors.margins: -Theme.px(4)
                onClicked: fullscreenOverlay.close()
            }
        }
    }

    // ── 初始加载骨架遮罩：首帧铺好评论卡片骨架，待评论就绪后淡出 ──
    Rectangle {
        visible: opacity > 0
        opacity: commentsPage.commentLoadingMaskVisible ? 1 : 0
        anchors.top: headerWrap.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        color: Theme.bgPrimary
        z: 200
        Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

        Components.ListSkeleton {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            width: commentsPage._listContentW
            anchors.topMargin: Theme.py(2)
            anchors.bottomMargin: Theme.py(4)
            variant: "comment"
            count: 2
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.py(6)
            height: Theme.py(18)
            width: cancelTextItem.implicitWidth + Theme.px(14)
            radius: height / 2
            color: cancelArea.pressed
                   ? Theme.withAlpha(Theme.bgSecondary, 0.96)
                   : Theme.withAlpha(Theme.bgSecondary, 0.88)
            border.color: Theme.border
            border.width: 1

            Text {
                id: cancelTextItem
                anchors.centerIn: parent
                text: "取消"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
            }

            MouseArea {
                id: cancelArea
                anchors.fill: parent
                onClicked: {
                    if (controller) controller.cancelAll()
                    commentsPage.hideCommentLoadingMaskSoon()
                }
            }
        }
    }

    Connections {
        target: controller ? controller.comments : null
        function onCommentsReadyChanged() {
            commentsPage.updateCommentLoadingMask()
        }
        function onCommentLikeChanged(rpid, liked, likes) {
            if (!commentsPage.selectedComment ||
                    Number(commentsPage.selectedComment.rpid) !== Number(rpid)) return
            var updated = {}
            for (var key in commentsPage.selectedComment)
                updated[key] = commentsPage.selectedComment[key]
            updated.liked = liked
            updated.likes = likes
            commentsPage.selectedComment = updated
        }
    }

    Connections {
        target: controller ? controller.comments.commentModel() : null
        function onLoadingChanged() {
            if (!target || !target.loading) commentsPage.autoLoadingComments = false
            commentsPage.updateCommentLoadingMask()
        }
        function onCountChanged() {
            commentsPage.updateCommentLoadingMask()
        }
    }

    Connections {
        target: controller ? controller.comments.commentReplyModel() : null
        function onLoadingChanged() {
            if (!target || !target.loading) {
                commentsPage.autoLoadingReplies = false
                if (commentsPage.viewMode === 1)
                    Qt.callLater(commentsPage.maybeAutoLoadMoreReplies)
            }
            commentsPage.updateCommentLoadingMask()
        }
        function onCountChanged() {
            commentsPage.updateCommentLoadingMask()
            if (commentsPage.viewMode === 1)
                Qt.callLater(commentsPage.maybeAutoLoadMoreReplies)
        }
    }

    Connections {
        target: controller ? controller.comments : null
        ignoreUnknownSignals: true
        function onReplyHasMoreChanged() {
            if (commentsPage.viewMode === 1)
                Qt.callLater(commentsPage.maybeAutoLoadMoreReplies)
        }
    }

    // 系统图片查看器弹出容器
    Components.PopupStack { id: id_pop_container }

    Connections {
        target: controller
        ignoreUnknownSignals: true
        function onCommentImageReadyForViewer(localPath) {
            if (!commentsPage.visible || !commentsPage.imageOpenPending) return
            commentsPage.imageOpenPending = false
            commentsPage.openSystemImageViewer(localPath)
        }
    }

    Component.onCompleted: {
        queueInitialCommentsIfNeeded()
    }

    onVisibleChanged: {
        if (visible) {
            queueInitialCommentsIfNeeded()
        } else {
            imageOpenPending = false
        }
    }
}
