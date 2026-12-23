import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: userPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary

    property var controller: null
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    signal backClicked()
    signal homeRequested()
    signal localPlaybackRequested(var mediaTask)
    signal videoSelected(string bvid)
    signal watchLaterRequested()

    // 0=个人中心, 1=收藏夹列表, 2=收藏夹详情, 3=最近观看, 4=设置, 5=字幕设置, 6=偏好设置, 7=缓存, 8=播放线路
    property int favView: 0
    property bool settingsCreated: false
    property string currentFavTitle: ""
    property int currentFavId: 0
    property real recentHistoryContentX: 0
    property bool recentHistoryForceStart: false
    property bool recentHistorySearchMode: false
    property string recentHistoryKeyword: ""
    property bool loginPanelVisible: false
    property bool smsUrlPopupVisible: false
    property bool qrZoomVisible: false
    property int _lastViewDepth: 0
    property int _lastNormalizedView: 0
    property int retiringSubView: -1
    property real subViewOffsetX: 0

    Timer {
        id: subViewRetireTimer
        interval: 120
        repeat: false
        onTriggered: userPage.retiringSubView = -1
    }

    function currentViewDepth(view, loginOpen) {
        if (loginOpen) return 1
        if (view === 2 || view === 5 || view === 6 || view === 8) return 2
        if (view === 1 || view === 3 || view === 4 || view === 7) return 1
        return 0
    }

    function playSubViewTransition(forward) {
        subViewTransition.stop()
        subViewOffsetX = forward ? Theme.pageShift : -Theme.pageShift
        subViewTransition.from = subViewOffsetX
        subViewTransition.start()
    }

    NumberAnimation {
        id: subViewTransition
        target: userPage
        property: "subViewOffsetX"
        to: 0
        duration: Theme.animNormal
        easing.type: Easing.OutCubic
        onFinished: {
            if (userPage.retiringSubView >= 0) subViewRetireTimer.restart()
        }
    }
    property bool imagesUnlocked: false
    readonly property bool profileImagesActive: visible && imagesUnlocked && isManagedViewCurrent(0)
    readonly property bool favoriteFolderImagesActive: visible && imagesUnlocked && isManagedViewCurrent(1)
    readonly property bool favoriteItemImagesActive: visible && imagesUnlocked && isManagedViewCurrent(2)
    readonly property bool recentHistoryImagesActive: visible && imagesUnlocked && isManagedViewCurrent(3)
    readonly property bool loginImagesActive: visible && imagesUnlocked && loginArea.visible

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }

    onPageTransitionActiveChanged: syncImagesUnlocked()

    function bumpFont(size) {
        return size + Theme.px(1)
    }

    function dispatchProfileAction(action) {
        if (action === "downloads") favView = 7
        else if (action === "settings") favView = 4
        else if (action === "favorites") openFavorites()
        else if (action === "watchLater") watchLaterRequested()
        else if (action === "logout") { if (controller) controller.auth.logout() }
        else if (action === "history") {
            recentHistoryContentX = 0
            recentHistoryForceStart = true
            recentHistorySearchMode = false
            recentHistoryKeyword = ""
            if (controller && controller.history) {
                controller.history.clearHistorySearch()
                controller.history.fetchRecentHistory()
            }
            if (recentLoader.item && recentLoader.item.resetPosition) recentLoader.item.resetPosition()
            favView = 3
        }
    }

    function normalizedFavView(view) {
        return (view === 5 || view === 6 || view === 8) ? 4 : view
    }

    function isManagedViewCurrent(viewId) {
        return normalizedFavView(favView) === viewId
    }

    function shouldShowManagedView(viewId) {
        return normalizedFavView(favView) === viewId
    }

    function openFavorites() {
        if (controller && controller.favorite) controller.favorite.fetchFavoriteFolders()
        favView = 1
    }

    function openFavoriteDetail(fid, title) {
        currentFavId = fid
        currentFavTitle = title
        if (controller && controller.favorite) controller.favorite.fetchFavoriteItems(fid, 1, 20)
        favView = 2
    }

    function doHistorySearch(keyword) {
        var kw = keyword.trim()
        recentHistoryKeyword = kw
        recentHistorySearchMode = kw.length > 0
        recentHistoryContentX = 0
        recentHistoryForceStart = true
        if (!controller || !controller.history) return
        if (kw.length === 0) {
            controller.history.clearHistorySearch()
            controller.history.fetchRecentHistory()
        } else {
            controller.history.searchHistory(kw, 1)
        }
    }

    function clearHistorySearchMode() {
        recentHistoryKeyword = ""
        recentHistorySearchMode = false
        recentHistoryForceStart = true
        recentHistoryContentX = 0
        if (controller && controller.history) {
            controller.history.clearHistorySearch()
            controller.history.fetchRecentHistory()
        }
    }

    function openLoginPanel() {
        loginPanelVisible = true
    }

    onLoginImagesActiveChanged: {
        if (!controller) return
        if (loginImagesActive) controller.auth.generateQrcode()
        else controller.auth.cancelLogin()
    }

    function backInternal() {
        if (qrZoomVisible) {
            qrZoomVisible = false
            return
        }
        if (smsUrlPopupVisible) {
            smsUrlPopupVisible = false
            return
        }
        if (favView === 3 && recentLoader.item && recentLoader.item.deleteConfirmVisible) {
            recentLoader.item.deleteConfirmVisible = false
            return
        }
        if (settingsLoader.item && settingsLoader.item.restartConfirmVisible) {
            settingsLoader.item.restartConfirmVisible = false
            return
        }
        if (favView === 7) {
            if (downloadsLoader.item && downloadsLoader.item.deleteWithFilesConfirmVisible) {
                downloadsLoader.item.deleteWithFilesConfirmVisible = false
                return
            }
            favView = 0
            return
        }
        if (loginPanelVisible && (!controller || !controller.loggedIn)) {
            loginPanelVisible = false
            return
        }
        if (favView === 4 && (!controller || !controller.loggedIn)) {
            favView = 0
            return
        }
        if ((favView === 5 || favView === 6 || favView === 8) && (!controller || !controller.loggedIn)) {
            favView = 4
            return
        }
        if (favView === 2) {
            favView = 1
            return
        }
        if (favView === 1) {
            favView = 0
            return
        }
        if (favView === 3) {
            if (recentHistorySearchMode) {
                clearHistorySearchMode()
                return
            }
            favView = 0
            return
        }
        if (favView === 4) {
            favView = 0
            return
        }
        if (favView === 5 || favView === 6 || favView === 8) {
            favView = 4
            return
        }
        backClicked()
    }

    Component.onCompleted: {
        syncImagesUnlocked()
        if (controller && controller.loggedIn && controller.auth) {
            controller.auth.refreshUserInfoIfStale()
        }
        console.log("[UserPage] Created");
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible && controller && controller.loggedIn) {
            Qt.callLater(function() {
                if (visible && controller && controller.loggedIn) {
                    controller.auth.refreshUserInfoIfStale()
                }
                if (favView === 3 && recentLoader.item && recentLoader.item.restorePosition) {
                    recentLoader.item.restorePosition()
                }
            })
        }
    }

    onFavViewChanged: {
        var prevView = _lastNormalizedView
        var nextView = normalizedFavView(favView)
        _lastNormalizedView = nextView
        if (nextView === 4) settingsCreated = true
        subViewRetireTimer.stop()
        if (prevView !== nextView && (prevView === 1 || prevView === 2 || prevView === 3 || prevView === 7)) {
            retiringSubView = prevView
        } else {
            retiringSubView = -1
        }
        var nextDepth = currentViewDepth(favView, loginPanelVisible)
        var forward = nextDepth >= _lastViewDepth
        _lastViewDepth = nextDepth
        if (!visible || pageTransitionActive) {
            if (retiringSubView >= 0) subViewRetireTimer.restart()
            return
        }
        playSubViewTransition(forward)
    }

    onLoginPanelVisibleChanged: {
        if (!loginPanelVisible) {
            smsUrlPopupVisible = false
            qrZoomVisible = false
        }
        var nextDepth = currentViewDepth(favView, loginPanelVisible)
        var forward = nextDepth >= _lastViewDepth
        _lastViewDepth = nextDepth
        if (visible && !pageTransitionActive) {
            playSubViewTransition(forward)
        }
    }

    Component.onDestruction: {
        console.log("[UserPage] Destroyed, cleaning up");
        // 页面销毁时清空图片源，防止后台线程继续访问
        if (qrcodeImg) qrcodeImg.source = "";
        if (zoomQrcodeImg) zoomQrcodeImg.source = "";
        // 取消轮询
        if (qrcodePollTimer) qrcodePollTimer.running = false;
        if (controller && loginPanelVisible) controller.auth.cancelLogin()
    }

    Connections {
        target: controller
        function onLoginStateChanged() {
            if (controller && controller.loggedIn) {
                loginPanelVisible = false
                smsUrlPopupVisible = false
                qrZoomVisible = false
                if (controller.auth) controller.auth.refreshUserInfoIfStale()
            } else {
                favView = 0
            }
        }
        function onQrcodeChanged() {
            if (!controller || !controller.qrcodeUrl) qrZoomVisible = false
        }
    }

    Components.TitleBar {
        id: titleBar
        title: {
            if (favView === 7) return "我的缓存"
            if (favView === 1) return "我的收藏夹"
            if (favView === 2) return currentFavTitle.length > 0 ? currentFavTitle : "收藏夹"
            if (favView === 3) return "最近观看"
            if (favView === 4) return "设置"
            if (favView === 5) return "字幕设置"
            if (favView === 6) return "偏好设置"
            if (favView === 8) return "播放线路"
            if (!controller || !controller.loggedIn) return loginPanelVisible ? "扫码登录" : "个人中心"
            return "个人中心"
        }
        showBack: true
        showSearch: controller && controller.loggedIn && favView === 3
        anchors.top: parent.top
        onBackClicked: userPage.backInternal()
        onHomeClicked: userPage.homeRequested()
        onSearchClicked: historySearchKeyboard.open(userPage.recentHistoryKeyword)
    }

    Item {
        id: downloadsViewContainer
        anchors.top: titleBar.bottom; anchors.bottom: parent.bottom
        anchors.left: parent.left; anchors.right: parent.right
        visible: userPage.favView === 7
        enabled: visible
        z: 5
        transform: Translate { x: userPage.subViewOffsetX }

        Loader {
            id: downloadsLoader
            anchors.fill: parent
            active: userPage.favView === 7 || userPage.retiringSubView === 7
            asynchronous: true
            visible: userPage.favView === 7 && status === Loader.Ready
            sourceComponent: Component {
                DownloadsPage {
                    queue: controller ? controller.downloadQueue : null
                    onPlayRequested: userPage.localPlaybackRequested(mediaTask)
                }
            }
        }

        Components.ListSkeleton {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: Theme.py(2); anchors.bottomMargin: Theme.py(4)
            width: Theme.wide ? Math.min(parent.width - Theme.px(24), 720) : Math.max(0, parent.width - 16)
            variant: "downloads"
            count: 2
            visible: downloadsViewContainer.visible && downloadsLoader.status !== Loader.Ready
        }
    }

    // ====== 未登录：扫码 / 浏览器短信登录 ======
    Item {
        id: loginArea
        visible: (!controller || !controller.loggedIn) && loginPanelVisible
        anchors.top: titleBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        transform: Translate { x: userPage.subViewOffsetX }

        readonly property bool qrGenerating: !!(controller && controller.auth && controller.auth.generatingQrcode)
        readonly property string smsUrl: controller && controller.auth && controller.auth.smsLoginUrl
                                         ? controller.auth.smsLoginUrl : ""

        Row {
            id: loginRow
            anchors.centerIn: parent
            width: Theme.wide ? Math.min(parent.width - Theme.px(32), 580) : Math.max(0, parent.width - 14)
            spacing: Theme.wide ? Theme.px(14) : 8

            Rectangle {
                id: qrCodeCard
                objectName: "qrCodeCard"
                readonly property int cardSize: Theme.wide
                                                ? Math.min(Theme.py(134), Math.max(120, loginArea.height - Theme.py(18)))
                                                : 128
                width: cardSize; height: cardSize; radius: Theme.px(8)
                anchors.verticalCenter: parent.verticalCenter
                color: "white"
                scale: qrHit.pressed ? 0.96 : 1.0
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                Image {
                    id: qrcodeImg
                    anchors.fill: parent; anchors.margins: Theme.px(3)
                    source: userPage.loginImagesActive && controller ? controller.qrcodeUrl : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    visible: controller ? controller.qrcodeUrl !== "" : false
                }
                Column {
                    anchors.centerIn: parent
                    spacing: Theme.py(8)
                    visible: !qrcodeImg.visible
                    Components.Glyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: loginArea.qrGenerating ? Theme.px(36) : Theme.px(52)
                        name: loginArea.qrGenerating ? "loader-circle" : "qr-code"
                        ink: loginArea.qrGenerating ? Theme.primary : Theme.textTertiary
                        spinning: visible && loginArea.qrGenerating
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: loginArea.qrGenerating ? "正在获取…" : "点击获取二维码"
                        font.family: Theme.fontFamily; font.pixelSize: Theme.fontBody
                        color: Theme.bgTertiary
                    }
                }
                MouseArea {
                    id: qrHit
                    anchors.fill: parent
                    onClicked: {
                        if (!controller) return
                        if (controller.qrcodeUrl && controller.qrcodeUrl.length > 0) {
                            userPage.qrZoomVisible = true
                        } else if (!loginArea.qrGenerating) {
                            controller.auth.generateQrcode()
                        }
                    }
                }
            }

            Column {
                width: Math.max(0, parent.width - qrCodeCard.width - parent.spacing)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.py(5)

                Item {
                    width: parent.width
                    height: Theme.py(22)

                    Text {
                        anchors.left: parent.left
                        anchors.right: qrRefreshBtn.left
                        anchors.rightMargin: Theme.px(6)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "扫码登录"
                        font.family: Theme.fontFamily; font.pixelSize: Theme.sp(12)
                        font.weight: Font.Medium
                        color: Theme.bright
                        elide: Text.ElideRight
                    }

                    Components.Action {
                        id: qrRefreshBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.px(56); height: Theme.py(22)
                        icon: "refresh-cw"; iconSize: Theme.px(11); textSize: Theme.fontBody
                        label: controller && controller.qrcodeUrl ? "刷新" : "获取"
                        selected: true
                        onClicked: if (controller) controller.auth.generateQrcode()
                    }
                }

                Text {
                    width: parent.width
                    text: "B 站 APP 扫一扫 · 点码放大"
                    font.family: Theme.fontFamily; font.pixelSize: Theme.fontBody
                    color: Theme.textSecondary
                    elide: Text.ElideRight
                }

                Rectangle {
                    objectName: "smsLoginHintCard"
                    width: parent.width
                    height: Theme.py(68)
                    radius: Theme.px(8)
                    color: smsHintHit.pressed ? Theme.bgCardHover : Theme.bgSecondary
                    border.color: smsHintHit.pressed ? Theme.primaryLight : Theme.accentLine
                    border.width: 1

                    Column {
                        anchors.fill: parent
                        anchors.margins: Theme.px(6)
                        spacing: Theme.py(3)

                        Item {
                            width: parent.width
                            height: Theme.py(12)

                            Row {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.px(4)
                                Components.Glyph {
                                    width: Theme.px(11); name: "compass"; ink: Theme.primaryLight
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: "浏览器短信登录"
                                    font.family: Theme.fontFamily; font.pixelSize: Theme.fontBody
                                    font.weight: Font.Medium
                                    color: Theme.primaryLight
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: "放大"
                                font.family: Theme.fontFamily; font.pixelSize: Theme.fontSmall
                                color: Theme.textTertiary
                            }
                        }

                        Text {
                            objectName: "smsLoginUrlText"
                            width: parent.width
                            text: loginArea.smsUrl.length > 0 ? loginArea.smsUrl : "正在启动本地短信服务…"
                            font.family: Theme.fontFamily; font.pixelSize: Theme.fontBody
                            font.bold: true
                            color: Theme.bright
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            lineHeight: 1.15
                        }

                        Text {
                            width: parent.width
                            text: "同 Wi-Fi 下手机浏览器打开"
                            font.family: Theme.fontFamily; font.pixelSize: Theme.fontSmall
                            color: Theme.textTertiary
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: smsHintHit
                        anchors.fill: parent
                        onClicked: {
                            if (controller && controller.auth) controller.auth.refreshSmsLoginUrl()
                            userPage.smsUrlPopupVisible = true
                        }
                    }
                }
            }
        }

        // 轮询定时器
        Timer {
            id: qrcodePollTimer
            interval: 3000
            repeat: true
            running: userPage.loginImagesActive && !!controller && controller.qrcodeUrl !== ""
            onTriggered: {
                if (controller) controller.auth.pollQrcode();
            }
        }
    }

    Components.PopupSheet {
        id: smsLoginSheet
        objectName: "smsLoginSheet"
        z: 96
        open: userPage.smsUrlPopupVisible && loginArea.visible
        cardWidth: Theme.wide ? 420 : Theme.px(280)
        icon: "compass"
        title: "浏览器短信登录"
        onClosed: userPage.smsUrlPopupVisible = false

        Column {
            width: parent.width
            spacing: Theme.py(7)

            Rectangle {
                width: parent.width
                height: smsSheetUrlText.implicitHeight + Theme.py(12)
                radius: Theme.px(8)
                color: Theme.bgTertiary
                border.color: Theme.accentLine
                border.width: 1

                Text {
                    id: smsSheetUrlText
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Theme.px(8); anchors.rightMargin: Theme.px(8)
                    text: loginArea.smsUrl.length > 0 ? loginArea.smsUrl : "本地短信登录服务未就绪"
                    color: Theme.bright
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontMedium
                    font.bold: true
                    wrapMode: Text.WrapAnywhere
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            Text {
                width: parent.width
                text: "1. 手机与词典笔连接同一 Wi-Fi\n2. 在手机浏览器输入上方网址完成短信登录"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                lineHeight: 1.35
                wrapMode: Text.Wrap
            }

            Components.Action {
                anchors.right: parent.right
                width: Theme.px(88); height: Theme.py(24)
                icon: "refresh-cw"; iconSize: Theme.px(11); textSize: Theme.fontBody
                label: "刷新地址"
                onClicked: if (controller && controller.auth) controller.auth.refreshSmsLoginUrl()
            }
        }
    }

    // ── 二维码全屏放大弹层（覆盖标题栏，最大化扫码尺寸） ──
    Rectangle {
        id: qrZoomOverlay
        objectName: "qrZoomOverlay"
        anchors.fill: parent
        z: 98
        readonly property bool active: userPage.qrZoomVisible && loginArea.visible
                                       && !!controller && controller.qrcodeUrl !== ""
        visible: opacity > 0
        enabled: active
        opacity: active ? 1 : 0
        color: Theme.withAlpha(Theme.bgPrimary, 0.94)

        Behavior on opacity {
            NumberAnimation {
                duration: qrZoomOverlay.active ? 160 : 120
                easing.type: qrZoomOverlay.active ? Easing.OutQuad : Easing.InQuad
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: userPage.qrZoomVisible = false
        }

        Rectangle {
            id: qrZoomCard
            objectName: "qrZoomCard"
            readonly property int qrSize: Math.min(parent.width - Theme.px(16), parent.height - Theme.py(10))
            width: qrSize
            height: qrSize
            radius: Theme.px(8)
            color: "white"
            anchors.centerIn: parent
            scale: qrZoomOverlay.active ? 1.0 : 0.92
            Behavior on scale {
                NumberAnimation {
                    duration: qrZoomOverlay.active ? 180 : 120
                    easing.type: qrZoomOverlay.active ? Easing.OutCubic : Easing.InQuad
                }
            }

            Image {
                id: zoomQrcodeImg
                anchors.fill: parent
                anchors.margins: Theme.px(2)
                source: qrZoomOverlay.visible && userPage.loginImagesActive && controller ? controller.qrcodeUrl : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
            }
        }

        Rectangle {
            objectName: "qrZoomCloseButton"
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: Theme.py(6)
            anchors.rightMargin: Theme.px(8)
            width: Theme.px(26)
            height: Theme.py(26)
            radius: Theme.px(8)
            color: qrZoomCloseHit.pressed ? Theme.border : Theme.bgSecondary
            border.color: Theme.borderLight
            border.width: 1

            Components.Glyph {
                anchors.centerIn: parent
                width: Theme.px(13)
                name: "x"
                ink: Theme.textPrimary
            }

            MouseArea {
                id: qrZoomCloseHit
                anchors.fill: parent
                anchors.margins: -Theme.px(4)
                onClicked: userPage.qrZoomVisible = false
            }
        }
    }

    // ====== 个人资料和子页面 ======
    Item {
        visible: !loginPanelVisible && favView !== 7
        anchors.top: titleBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        transform: Translate { x: userPage.subViewOffsetX }

        // ── 个人中心（已登录与未登录复用单个 ProfilePanel） ──
        Components.ProfilePanel {
            id: profileView
            controller: userPage.controller
            imagesActive: userPage.profileImagesActive
            anchors.fill: parent
            visible: userPage.shouldShowManagedView(0)
            enabled: userPage.isManagedViewCurrent(0)
            z: userPage.isManagedViewCurrent(0) ? 1 : 0
            onLoginRequested: userPage.openLoginPanel()
            onActionRequested: userPage.dispatchProfileAction(action)
        }

        // ── 收藏夹列表（延迟按需加载，进入个人中心时不预先构建） ──
        Item {
            id: favListView
            anchors.fill: parent
            visible: userPage.shouldShowManagedView(1)
            enabled: userPage.isManagedViewCurrent(1)
            z: userPage.isManagedViewCurrent(1) ? 1 : 0

            Loader {
                id: favListLoader
                anchors.fill: parent
                active: favListView.visible || userPage.favView === 2 || userPage.retiringSubView === 1
                asynchronous: true
                visible: favListView.visible && status === Loader.Ready
                sourceComponent: Component {
                    Item {
                        anchors.fill: parent

                        ListView {
                            id: favList
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.topMargin: Theme.spacingSmall
                            anchors.bottomMargin: Theme.spacingSmall
                            width: Theme.wide ? Math.min(parent.width - Theme.px(24), 680) : Math.max(0, parent.width - Theme.spacingSmall * 2)
                            model: controller ? controller.favorite.favoriteFolderModel() : null
                            spacing: Theme.spacingSmall
                            clip: true

                            delegate: Rectangle {
                                width: favList.width
                                height: Theme.py(54)
                                radius: Theme.radiusMedium
                                color: Theme.bgSecondary
                                border.color: Theme.withAlpha(Theme.primary, 0.15)
                                border.width: 1

                                Row {
                                    anchors.fill: parent
                                    anchors.margins: Theme.px(6)
                                    spacing: Theme.px(8)

                                    Rectangle {
                                        id: folderCoverBox
                                        width: Theme.px(72)
                                        height: parent.height - 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        radius: Theme.radiusSmall
                                        color: Theme.bgTertiary
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            sourceSize: Theme.wide ? Qt.size(216, 144) : Qt.size(144, 104)
                                            source: model.cover && userPage.favoriteFolderImagesActive ? "image://bili/" + encodeURIComponent(model.cover) : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                        }
                                    }

                                    Column {
                                        width: Math.max(0, parent.width - folderCoverBox.width - parent.spacing)
                                        spacing: Theme.py(4)
                                        anchors.verticalCenter: parent.verticalCenter

                                        Text {
                                            width: parent.width
                                            text: model.title || ""
                                            color: Theme.textPrimary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: userPage.bumpFont(Theme.fontBody)
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: "共" + (model.mediaCount || 0) + "个视频"
                                            color: Theme.textSecondary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: userPage.bumpFont(Theme.fontSmall)
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: userPage.openFavoriteDetail(model.id, model.title)
                                }
                            }
                        }

                        Text {
                            visible: favList.count === 0 && controller && !controller.isLoading && !(favList.model && favList.model.loading)
                            text: "暂无收藏夹"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            anchors.centerIn: parent
                        }
                    }
                }
            }

            Components.ListSkeleton {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: Theme.spacingSmall
                anchors.bottomMargin: Theme.spacingSmall
                width: Theme.wide ? Math.min(parent.width - Theme.px(24), 680) : Math.max(0, parent.width - Theme.spacingSmall * 2)
                variant: "folder"
                count: 2
                readonly property var folderModel: controller && controller.favorite ? controller.favorite.favoriteFolderModel() : null
                visible: favListView.visible && (favListLoader.status !== Loader.Ready
                         || (folderModel && folderModel.count === 0 && (folderModel.loading || (controller && controller.isLoading))))
            }
        }

        // ── 最近观看 ──
        Item {
            id: recentHistoryView
            anchors.fill: parent
            visible: userPage.shouldShowManagedView(3)
            enabled: userPage.isManagedViewCurrent(3)
            z: userPage.isManagedViewCurrent(3) ? 1 : 0

            // 用 Loader 延迟创建 ListView，避免 UserPage 被加载时就构建大量 delegate 导致卡顿
            Loader {
                id: recentLoader
                anchors.fill: parent
                active: recentHistoryView.visible || userPage.retiringSubView === 3
                asynchronous: true
                visible: recentHistoryView.visible && status === Loader.Ready
                sourceComponent: Component {
                    Item {
                        anchors.fill: parent
                        property int pendingDeleteIndex: -1
                        property string pendingDeleteTitle: ""
                        property string pendingDeleteBusiness: "archive"
                        property var pendingDeleteKid: 0
                        property bool deleteConfirmVisible: false

                        function resetPosition() {
                            recentList.contentX = 0
                            Qt.callLater(function() {
                                recentList.contentX = 0
                                Qt.callLater(function() { recentList.contentX = 0 })
                            })
                        }

                        function restorePosition() {
                            if (userPage.recentHistoryForceStart) {
                                resetPosition()
                                return
                            }
                            if (recentHistoryView.visible && userPage.recentHistoryContentX > 0) {
                                recentList.contentX = userPage.recentHistoryContentX
                            } else {
                                resetPosition()
                            }
                        }

                        Components.LoadMoreListView {
                            id: recentList
                            anchors.fill: parent
                            anchors.margins: Theme.spacingSmall
                            model: controller ? controller.history.recentHistoryModel() : null
                            spacing: Theme.spacingMedium
                            onContentWidthChanged: {
                                if (userPage.recentHistoryForceStart) contentX = 0
                            }
                            onCountChanged: {
                                if (!userPage.recentHistoryForceStart) return
                                contentX = 0
                                if (count > 0) {
                                    Qt.callLater(function() {
                                        contentX = 0
                                        userPage.recentHistoryForceStart = false
                                    })
                                }
                            }

                            onLoadMoreRequested: {
                                if (!controller || !controller.history) return
                                if (userPage.recentHistorySearchMode)
                                    controller.history.searchMoreHistory()
                                else
                                    controller.history.fetchMoreRecentHistory()
                            }

                            delegate: Item {
                                width: Theme.cardWidth
                                height: recentList.height

                                Components.VideoCardCompact {
                                    id: recentCard
                                    anchors.fill: parent
                                    videoTitle: model.title || ""
                                    // 与 HomePage 保持一致：直接使用 model.pic，避免重复 encode 带来额外开销/错误
                                    coverUrl: model.pic || ""
                                    imageActive: userPage.recentHistoryImagesActive
                                    preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
                                    upName: model.ownerName || ""
                                    viewCount: ""
                                    durationText: model.durationText || ""
                                    bvid: model.bvid || ""
                                    partCount: model.partCount || 1
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    pressAndHoldInterval: 550
                                    onClicked: {
                                        userPage.recentHistoryContentX = recentList.contentX
                                        userPage.recentHistoryForceStart = false
                                        userPage.videoSelected(model.bvid || "")
                                    }
                                    onPressAndHold: {
                                        pendingDeleteIndex = index
                                        pendingDeleteTitle = model.title || ""
                                        pendingDeleteBusiness = model.historyBusiness || "archive"
                                        pendingDeleteKid = model.historyKid || model.aid || 0
                                        deleteConfirmVisible = true
                                    }
                                }
                            }
                        }

                        Text {
                            visible: recentList.count === 0 && !(recentList.model && recentList.model.loading) && !(controller && controller.isLoading)
                            text: userPage.recentHistorySearchMode ? "未找到相关历史" : "暂无最近观看"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            anchors.centerIn: parent
                        }

                        Rectangle {
                            visible: userPage.recentHistorySearchMode
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: Theme.py(4)
                            anchors.rightMargin: Theme.px(6)
                            width: Math.min(parent.width - Theme.px(12), searchLabel.implicitWidth + Theme.px(36))
                            height: Theme.py(22)
                            radius: height / 2
                            color: Theme.withAlpha(Theme.primary, 0.16)
                            border.color: Theme.withAlpha(Theme.primary, 0.45)
                            z: 20

                            Text {
                                id: searchLabel
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.px(8)
                                anchors.right: searchClearGlyph.left
                                anchors.rightMargin: Theme.px(4)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "搜索：" + userPage.recentHistoryKeyword
                                color: Theme.primary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSmall
                                elide: Text.ElideRight
                            }

                            Components.Glyph {
                                id: searchClearGlyph
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.px(7)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.px(12); name: "x"; ink: Theme.textSecondary
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: userPage.clearHistorySearchMode()
                            }
                        }

                        Components.ConfirmDialog {
                            id: deleteHistoryDialog
                            objectName: "deleteHistoryDialog"
                            z: 40
                            open: deleteConfirmVisible
                            danger: true
                            icon: "trash-2"
                            title: "删除这条历史？"
                            detail: pendingDeleteTitle
                            confirmText: "删除"
                            cancelText: "取消"
                            onClosed: deleteConfirmVisible = false
                            onConfirmed: {
                                deleteConfirmVisible = false
                                if (controller && controller.history) {
                                    controller.history.deleteRecentHistoryItem(pendingDeleteIndex, pendingDeleteBusiness, Number(pendingDeleteKid))
                                }
                            }
                        }

                        Component.onCompleted: {
                            Qt.callLater(function() { restorePosition() })
                        }
                    }
                }
            }

            Row {
                readonly property var histModel: controller && controller.history ? controller.history.recentHistoryModel() : null
                visible: recentHistoryView.visible && (recentLoader.status !== Loader.Ready
                         || (histModel && histModel.count === 0 && (histModel.loading || (controller && controller.isLoading))))
                anchors.left: parent.left
                anchors.leftMargin: Theme.spacingSmall + Theme.spacingSmall
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingMedium
                Repeater {
                    model: Theme.horizontalSkeletonCount
                    Components.VideoCardCompact {
                        height: Math.max(Theme.py(80), recentHistoryView.height - Theme.spacingSmall * 2)
                        placeholder: true
                    }
                }
            }
        }

        // ── 设置页 ──
        Item {
            id: settingsViewContainer
            anchors.fill: parent
            visible: userPage.shouldShowManagedView(4)
            enabled: userPage.isManagedViewCurrent(4)
            z: userPage.isManagedViewCurrent(4) ? 1 : 0

            Loader {
                id: settingsLoader
                anchors.fill: parent
                active: userPage.settingsCreated
                asynchronous: true
                visible: settingsViewContainer.visible && status === Loader.Ready
                sourceComponent: Component {
                    SettingsPage {
                        controller: userPage.controller
                        viewMode: userPage.favView
                        onRequestSubtitleSettings: userPage.favView = 5
                        onRequestPreferenceSettings: userPage.favView = 6
                        onRequestCdnSettings: userPage.favView = 8
                    }
                }
            }

            Components.ListSkeleton {
                anchors.centerIn: parent
                width: Theme.wide ? Math.min(parent.width - Theme.px(24), 720) : Math.max(0, parent.width - 12)
                height: Math.max(0, parent.height - Theme.py(12))
                variant: userPage.favView === 4 ? "settingsGrid" : "settingsList"
                count: userPage.favView === 4 ? 4 : 3
                visible: settingsViewContainer.visible && settingsLoader.status !== Loader.Ready
            }
        }

        // ── 收藏夹详情 ──
        Item {
            id: favDetailView
            anchors.fill: parent
            visible: userPage.shouldShowManagedView(2)
            enabled: userPage.isManagedViewCurrent(2)
            z: userPage.isManagedViewCurrent(2) ? 1 : 0

            Loader {
                id: favDetailLoader
                anchors.fill: parent
                active: favDetailView.visible || userPage.retiringSubView === 2
                asynchronous: true
                visible: favDetailView.visible && status === Loader.Ready
                sourceComponent: Component {
                    Item {
                        anchors.fill: parent

                        Components.LoadMoreListView {
                            id: favItems
                            anchors.fill: parent
                            anchors.margins: Theme.spacingSmall
                            model: controller ? controller.favorite.favoriteItemModel() : null
                            spacing: Theme.spacingMedium

                            onLoadMoreRequested: {
                                if (controller && controller.favorite) controller.favorite.fetchMoreFavoriteItems()
                            }

                            delegate: Components.VideoCardCompact {
                                height: favItems.height
                                videoTitle: model.title || ""
                                coverUrl: model.pic || ""
                                imageActive: userPage.favoriteItemImagesActive
                                preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
                                upName: model.ownerName || ""
                                viewCount: model.views || ""
                                durationText: model.durationText || ""
                                bvid: model.bvid || ""
                                partCount: model.partCount || 1
                                onClicked: userPage.videoSelected(bvid)
                            }
                        }

                        Text {
                            visible: favItems.count === 0 && controller && !controller.isLoading && !(favItems.model && favItems.model.loading)
                            text: "收藏夹为空"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            anchors.centerIn: parent
                        }
                    }
                }
            }

            Row {
                readonly property var itemModel: controller && controller.favorite ? controller.favorite.favoriteItemModel() : null
                visible: favDetailView.visible && (favDetailLoader.status !== Loader.Ready
                         || (itemModel && itemModel.count === 0 && (itemModel.loading || (controller && controller.isLoading))))
                anchors.left: parent.left
                anchors.leftMargin: Theme.spacingSmall + Theme.spacingSmall
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingMedium
                Repeater {
                    model: Theme.horizontalSkeletonCount
                    Components.VideoCardCompact {
                        height: Math.max(Theme.py(80), favDetailView.height - Theme.spacingSmall * 2)
                        placeholder: true
                    }
                }
            }
        }
    }

    Components.VirtualKeyboardInput {
        id: historySearchKeyboard
        objectName: "from_UserPage_history_search"
        // 空串也有效（用于清空搜索），故不做 trim/空判断
        onAccepted: userPage.doHistorySearch(content)
    }

}
