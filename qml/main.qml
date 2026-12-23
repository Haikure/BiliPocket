import QtQuick 2.12
import BiliPlugin 1.0
import "pages" as Pages
import "components" as Components

Rectangle {
    id: root
    width: parent && parent.width > 0 ? parent.width : Theme.designW
    height: parent && parent.height > 0 ? parent.height : Theme.designH
    color: Theme.bgPrimary
    clip: true

    property bool _metricsReady: false
    function syncThemeMetrics() {
        var w = width > 0 ? width : Theme.designW
        var h = height > 0 ? height : Theme.designH
        if (Theme.screenW !== w) Theme.screenW = w
        if (Theme.screenH !== h) Theme.screenH = h
        var nextScale = Math.max(0.5, h / Theme.designH)
        if (Math.abs(Theme.s - nextScale) > 0.0001) Theme.s = nextScale
    }
    onWidthChanged: if (_metricsReady) syncThemeMetrics()
    onHeightChanged: if (_metricsReady) syncThemeMetrics()

    signal backButtonClicked()

    BiliController {
        id: controller
    }

    property var rootController: controller

    // ── 页面管理 ──
    property string currentPage: "home"
    property var pageStack: []
    property string detailBvid: ""
    property string commentsBvid: ""
    property string commentsOid: ""
    property int commentsType: 1
    property string commentsKey: ""
    property string commentsTitle: ""
    property int detailSessionId: 0
    property int nextDetailSessionId: 1
    property var reportedDetailSessions: ({})
    property var detailCacheBvids: ({})
    property string lastPage: "home"
    property var upUserMid: 0
    property var upFromViewAid: 0
    property var dynamicDetailData: ({})
    property var seasonMid: 0
    property var seasonId: 0
    property string seasonTitle: ""
    property string seasonCover: ""
    property int seasonTotal: 0
    property string seasonCurrentBvid: ""
    property real seasonSavedContentX: 0
    property bool _animating: false
    property real rankingPageX: 0
    property bool restoreRankingPageOnShow: false
    property real weeklyPageX: 0
    property bool restoreWeeklyPageOnShow: false
    property real dynamicPageY: 0
    property bool restoreDynamicPageOnShow: false

    // 播放清晰度（由详情页选择）
    property int playQualitySelected: 16
    property var localPlaybackMedia: ({})

    // 首页列表滚动位置缓存（仅从详情页返回时恢复）
    property real homePopularX: 0
    property bool restoreHomePopularOnShow: false

    // SearchPage 搜索结果横向滚动位置（用于跨页面/跨销毁恢复）
    property real searchSavedResultX: 0

    // 详情页分P列表滚动位置缓存：key=bvid, value=contentX
    property var detailPartListXCache: ({})

    // 首页 Tab 记录（0=推荐）
    property int homeTabIndex: 0

    function stackContains(page) {
        for (var i = 0; i < pageStack.length; ++i) {
            var entry = pageStack[i]
            if (entry && entry.page === page) return true
        }
        return false
    }

    function capturePageProps(page) {
        if (page === "detail") {
            captureCurrentDetailSnapshot()
            return { bvid: detailBvid, sessionId: detailSessionId }
        }
        if (page === "comments") {
            return {
                bvid: commentsBvid || controller.videoBvid || detailBvid,
                oid: commentsOid,
                type: commentsType,
                key: commentsKey,
                title: commentsTitle
            }
        }
        if (page === "up") {
            return { mid: upUserMid, fromViewAid: upFromViewAid }
        }
        if (page === "dynamicDetail") {
            return { item: dynamicDetailData }
        }
        if (page === "season") {
            return {
                mid: seasonMid,
                seasonId: seasonId,
                title: seasonTitle,
                cover: seasonCover,
                total: seasonTotal,
                currentBvid: seasonCurrentBvid,
                contentX: seasonPageLoader.item ? seasonPageLoader.item.contentXValue() : seasonSavedContentX
            }
        }
        return {}
    }

    function applyPageProps(page, props) {
        if (!props) return
        if (page === "player") localPlaybackMedia = props.localMedia || ({})
        if (page === "detail" && props.bvid) {
            detailSessionId = props.sessionId || nextDetailSessionId++
            detailBvid = props.bvid
        }
        if (page === "comments") {
            commentsBvid = (props && props.bvid) ? props.bvid : (controller.videoBvid || detailBvid)
            commentsOid = (props && props.oid) ? String(props.oid) : ""
            commentsType = (props && props.type) ? props.type : 1
            commentsKey = (props && props.key) ? props.key : ""
            commentsTitle = (props && props.title) ? props.title : ""
            if (commentsBvid && !commentsOid && controller && controller.video && controller.videoBvid !== commentsBvid) {
                controller.video.restoreCachedVideoDetail(commentsBvid)
            }
        }
        if (page === "up") {
            var nextMid = props.mid || 0
            var nextFromAid = props.fromViewAid || 0
            if (Number(upUserMid || 0) !== Number(nextMid)) upUserMid = nextMid
            if (Number(upFromViewAid || 0) !== Number(nextFromAid)) upFromViewAid = nextFromAid
        }
        if (page === "dynamicDetail") {
            dynamicDetailData = (props && props.item) ? props.item : ({})
        }
        if (page === "season") {
            seasonSavedContentX = props.contentX || 0
            var nextSeasonMid = props.mid || 0
            var nextSeasonId = props.seasonId || 0
            if (Number(seasonMid || 0) !== Number(nextSeasonMid)) seasonMid = nextSeasonMid
            if (Number(seasonId || 0) !== Number(nextSeasonId)) seasonId = nextSeasonId
            if (seasonTitle !== (props.title || "")) seasonTitle = props.title || ""
            if (seasonCover !== (props.cover || "")) seasonCover = props.cover || ""
            if (seasonTotal !== (props.total || 0)) seasonTotal = props.total || 0
            if (seasonCurrentBvid !== (props.currentBvid || "")) seasonCurrentBvid = props.currentBvid || ""
        }
    }

    function pruneReportedDetailSessions() {
        var keep = ({})
        if (currentPage === "detail" && detailSessionId > 0) keep[detailSessionId] = true
        for (var i = 0; i < pageStack.length; ++i) {
            var entry = pageStack[i]
            if (entry && entry.page === "detail" && entry.props && entry.props.sessionId > 0) {
                keep[entry.props.sessionId] = true
            }
        }

        var nextReported = ({})
        var reported = reportedDetailSessions || ({})
        for (var id in reported) {
            if (keep[id]) nextReported[id] = reported[id]
        }
        reportedDetailSessions = nextReported
    }

    function captureCurrentDetailSnapshot() {
        if (currentPage !== "detail") return
        if (!controller || !controller.video || !controller.video.captureCurrentVideoDetail) return
        controller.video.captureCurrentVideoDetail()
    }

    function collectActiveDetailBvids() {
        var keep = ({})
        if (currentPage === "detail" && detailBvid && detailBvid.length > 0) {
            keep[detailBvid] = true
        }
        for (var i = 0; i < pageStack.length; ++i) {
            var entry = pageStack[i]
            if (entry && entry.page === "detail" && entry.props && entry.props.bvid) {
                keep[entry.props.bvid] = true
            }
        }
        return keep
    }

    function syncDetailCacheWithPageStack() {
        if (!controller || !controller.video) return
        var keep = collectActiveDetailBvids()
        var known = detailCacheBvids || ({})
        for (var bvid in known) {
            if (!keep[bvid] && controller.video.dropCachedVideoDetail) {
                controller.video.dropCachedVideoDetail(bvid)
            }
        }
        detailCacheBvids = keep
    }

    function navigateTo(page, props) {
        if (_animating) return;
        retiringPagesFlushTimer.stop()
        if (retiringPages && Object.keys(retiringPages).length > 0) retiringPages = ({});
        var newStack = pageStack.slice(0); // Create a copy
        newStack.push({
            page: currentPage,
            props: capturePageProps(currentPage)
        });
        console.log("[navigateTo] from=", currentPage, "to=", page, "depth=", newStack.length);
        pageStack = newStack; // Assign the new array
        lastPage = currentPage;
        applyPageProps(page, props || {})
        beginPageSwitch(page, false, function() {
            currentPage = page;
            Qt.callLater(function() {
                root.pruneReportedDetailSessions()
                root.syncDetailCacheWithPageStack()
            })
        })
    }

    // ── 预加载后再切页：目标 Loader Ready 之前保持旧页可见，避免异步创建期间黑屏 ──
    property string pendingPage: ""
    property var _pendingSwitch: null
    // 返回/回首页时暂留即将出栈的页面，待切页动画结束后错峰销毁
    property var retiringPages: ({})
    property bool _backScheduled: false

    Timer {
        id: retiringPagesFlushTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root._animating && root.retiringPages && Object.keys(root.retiringPages).length > 0) {
                root.retiringPages = ({})
            }
        }
    }

    function isRetiring(page) {
        return !!(retiringPages && retiringPages[page])
    }

    function scheduleFlushRetiringPages() {
        if (root.retiringPages && Object.keys(root.retiringPages).length > 0) {
            retiringPagesFlushTimer.restart()
        }
    }

    function requestGoBack() {
        if (_animating || _backScheduled) return
        _backScheduled = true
        Qt.callLater(function() {
            root._backScheduled = false
            root.goBack()
        })
    }

    function loaderFor(page) {
        var kids = pageContainer.children
        for (var i = 0; i < kids.length; ++i) {
            if (kids[i].pageName === page) return kids[i]
        }
        return null
    }

    function beginPageSwitch(page, back, commit) {
        _animating = true
        _pendingSwitch = { commit: commit, back: back }
        pendingPage = page   // 触发目标 Loader active，开始异步创建
        var l = loaderFor(page)
        if (!l || l.status === Loader.Ready || l.status === Loader.Error) {
            finishPageSwitch()
            return
        }
        pendingSwitchTimer.restart()
    }

    function finishPageSwitch() {
        var sw = _pendingSwitch
        if (!sw) return
        _pendingSwitch = null
        pendingSwitchTimer.stop()
        sw.commit()
        pendingPage = ""
        if (sw.back) pageTransitionBack.restart()
        else pageTransition.restart()
    }

    Timer {
        id: pendingSwitchTimer
        interval: 600   // 兜底：加载过慢或失败也强制切换
        repeat: false
        onTriggered: {
            console.log("[navigate] preload timeout, page=", root.pendingPage)
            root.finishPageSwitch()
        }
    }

    function playDownloadedMedia(task) {
        if (_animating || !task || task.state !== "complete") return
        var media = controller.playback.localMediaSource(task.output || "")
        if (!media.url) return
        media.title = task.title || media.title
        if (controller.useEmbeddedPlayer)
            navigateTo("player", {localMedia: media})
        else
            controller.playback.launchLocalFile(media.path, media.title)
    }

    function goHome() {
        if (_animating || currentPage === "home") return
        retiringPagesFlushTimer.stop()
        var retiring = ({})
        if (currentPage && currentPage !== "home") {
            retiring[currentPage] = true
        }
        for (var i = 0; i < pageStack.length; ++i) {
            var entry = pageStack[i]
            var p = (entry && entry.page) ? entry.page : entry
            if (p && p !== "home") retiring[p] = true
        }
        retiringPages = retiring
        _animating = true
        lastPage = currentPage
        restoreHomePopularOnShow = homeTabIndex === 0
        currentPage = "home"
        pageStack = []
        searchSavedResultX = 0
        Qt.callLater(function() {
            root.pruneReportedDetailSessions()
            root.syncDetailCacheWithPageStack()
            if (controller && controller.search) {
                var model = controller.search.searchModel()
                if (model && model.clear) model.clear()
            }
        })
        pageTransitionBack.restart()
    }

    function goBack() {
        if (_animating) return;
        retiringPagesFlushTimer.stop()

        console.log("[goBack] currentPage=", currentPage,
                    "depth=", pageStack.length,
                    "lastPage=", lastPage);

        if (pageStack.length > 0) {
            var newStack = pageStack.slice(0); // Create a copy
            var prevEntry = newStack.pop();
            var prev = (prevEntry && prevEntry.page) ? prevEntry.page : prevEntry;
            var fromPage = currentPage;
            console.log("[goBack] pop prev=", prev, "newDepth=", newStack.length);

            // 仅当返回后仍保留其它 detail 实例时才捕获当前快照，避免出栈销毁前白拷贝
            var keepDetail = (prev === "detail")
            if (!keepDetail) {
                for (var i = 0; i < newStack.length; ++i) {
                    if (newStack[i] && newStack[i].page === "detail") {
                        keepDetail = true
                        break
                    }
                }
            }
            if (fromPage === "detail" && keepDetail) {
                captureCurrentDetailSnapshot()
            }

            if (prevEntry && prevEntry.props) {
                applyPageProps(prev, prevEntry.props)
            }
            var retiring = ({})
            if (fromPage && fromPage !== prev && fromPage !== "home") {
                retiring[fromPage] = true
            }
            retiringPages = retiring
            _animating = true;
            // 先切回目标页，再更新栈，避免依赖 stackContains(prev) 的 Loader
            // 在 currentPage 仍是旧页时被短暂销毁，导致子页面状态丢失。
            currentPage = prev;
            pageStack = newStack; // Assign the new array

            // 从详情页返回时恢复对应页面滚动位置
            if (fromPage === "detail" || fromPage === "dynamicDetail") {
                if (prev === "home") {
                    if (root.homeTabIndex === 0) {
                        restoreHomePopularOnShow = true;
                    }
                } else if (prev === "ranking") {
                    restoreRankingPageOnShow = true;
                } else if (prev === "weekly") {
                    restoreWeeklyPageOnShow = true;
                } else if (prev === "dynamic") {
                    restoreDynamicPageOnShow = true;
                }
            }

            Qt.callLater(function() {
                root.pruneReportedDetailSessions()
                root.syncDetailCacheWithPageStack()
            })

            pageTransitionBack.restart();
        } else {
            console.log("[goBack] stack empty, currentPage=", currentPage);
            if (currentPage !== "home") {
                var fromPage2 = currentPage;
                var retiring2 = ({})
                if (fromPage2 && fromPage2 !== "home") {
                    retiring2[fromPage2] = true
                }
                retiringPages = retiring2
                _animating = true;
                currentPage = "home";
                lastPage = fromPage2;
                Qt.callLater(function() {
                    root.pruneReportedDetailSessions()
                    root.syncDetailCacheWithPageStack()
                })
                pageTransitionBack.restart();
                return;
            }
            // 只有在首页且没有任何弹层/页面跳转上下文时才允许退出插件
            if (currentPage === "home") {
                console.log("[goBack] triggering plugin exit");
                backButtonClicked();
            }
        }
    }

    // ── 页面切换动画容器 ──
    Item {
        id: pageContainer
        anchors.fill: parent
        transform: Translate { id: pageTranslate; x: 0 }

        SequentialAnimation {
            id: pageTransition
            ScriptAction {
                script: {
                    pageTranslate.x = Theme.pageShift
                }
            }
            NumberAnimation {
                target: pageTranslate; property: "x"
                from: Theme.pageShift; to: 0; duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
            onFinished: {
                root._animating = false
                root.scheduleFlushRetiringPages()
            }
        }

        SequentialAnimation {
            id: pageTransitionBack
            ScriptAction {
                script: {
                    pageTranslate.x = -Theme.pageShift
                }
            }
            NumberAnimation {
                target: pageTranslate; property: "x"
                from: -Theme.pageShift; to: 0; duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
            onFinished: {
                root._animating = false
                root.scheduleFlushRetiringPages()
            }
        }

        // ── 页面加载器 ──
        Loader {
            id: homeLoader
            asynchronous: true
            active: true
            visible: currentPage === "home" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.HomePage {
                    id: homePage
                    controller: root.rootController
                    rootRef: root
                    initialTabIndex: root.homeTabIndex
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        if (homeLoader.item) {
                            root.homePopularX = homeLoader.item.popularContentX();
                            root.homeTabIndex = homeLoader.item.tabIndex;
                        }
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                    onSearchRequested: Qt.callLater(function() { root.navigateTo("search") })
                    onLoginRequested: Qt.callLater(function() { root.navigateTo("user") })
                    onRankingRequested: Qt.callLater(function() { root.navigateTo("ranking") })
                    onWeeklyRequested: Qt.callLater(function() { root.navigateTo("weekly") })
                    onDynamicRequested: Qt.callLater(function() { root.navigateTo("dynamic") })
                    onBackButtonClicked: root.backButtonClicked()
                }
            }
        }

        Loader {
            asynchronous: true
            id: searchLoader
            // 仅在“搜索页自身”或“从搜索页进入的下级页面(栈内仍包含 search)”时保持实例
            // 这样只有在真正退出搜索页（search 出栈）时才会销毁 SearchPage
            property string pageName: "search"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "search" || root.pendingPage === "search" || root.stackContains("search") || root.isRetiring("search")
            visible: currentPage === "search" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.SearchPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    onBackClicked: {
                        // 退出搜索页：先发起返回，延后清空结果避免阻塞返回首帧
                        root.searchSavedResultX = 0
                        root.requestGoBack();
                        Qt.callLater(function() {
                            if (root.rootController && root.rootController.search) {
                                var model = root.rootController.search.searchModel()
                                if (model && model.clear) model.clear()
                            }
                        })
                    }
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            id: detailLoader
            // 仅在“详情页自身”或“从详情页进入的下级页面(栈内仍包含detail)”时保持实例
            // 这样只有在从详情页返回(goBack 导致 detail 出栈)时才会销毁
            property string pageName: "detail"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "detail" || root.pendingPage === "detail" || root.stackContains("detail") || root.isRetiring("detail")
            visible: currentPage === "detail" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.VideoDetailPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    bvid: root.detailBvid
                    detailSessionId: root.detailSessionId
                    rootRef: root
                    onBackClicked: root.requestGoBack()
                    onPlayRequested: {
                        root.playQualitySelected = quality;
                        root.navigateTo("player")
                    }
                    onCommentsRequested: root.navigateTo("comments", { bvid: root.detailBvid || controller.videoBvid })
                    onDownloadsRequested: root.navigateTo("downloads")
                    onUpRequested: {
                        if (mid > 0) root.navigateTo("up", { mid: mid, fromViewAid: aid });
                    }
                    onSeasonRequested: {
                        if (props && props.seasonId > 0) root.navigateTo("season", props)
                    }
                    onVideoSelected: {
                        if (bvid) root.navigateTo("detail", { bvid: bvid })
                    }
                }
            }
        }

        Loader {
            property string pageName: "player"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "player" || root.pendingPage === "player" || root.isRetiring("player")
            visible: currentPage === "player" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.PlayerPage {
                    controller: root.rootController
                    playQuality: root.playQualitySelected
                    localMedia: root.localPlaybackMedia
                    onBackClicked: root.requestGoBack()
                }
            }
        }

        Loader {
            asynchronous: true
            property string pageName: "comments"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "comments" || root.pendingPage === "comments" || root.stackContains("comments") || root.isRetiring("comments")
            visible: currentPage === "comments" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.CommentsPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    contextBvid: root.commentsBvid
                    contextOid: root.commentsOid
                    contextType: root.commentsType
                    contextKey: root.commentsKey
                    contextTitle: root.commentsTitle
                    onBackClicked: root.requestGoBack()
                    onUpRequested: {
                        if (mid > 0) root.navigateTo("up", { mid: mid, fromViewAid: 0 })
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            id: rankingLoader
            // 在排行榜页或从排行榜进入详情页时保持实例
            property string pageName: "ranking"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "ranking" || root.pendingPage === "ranking" || root.stackContains("ranking") || root.isRetiring("ranking")
            visible: currentPage === "ranking" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.RankingPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        if (rankingLoader.item) {
                            root.rankingPageX = rankingLoader.item.contentXValue();
                        }
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            id: weeklyLoader
            property string pageName: "weekly"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "weekly" || root.pendingPage === "weekly" || root.stackContains("weekly") || root.isRetiring("weekly")
            visible: currentPage === "weekly" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.WeeklyPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        if (weeklyLoader.item) {
                            root.weeklyPageX = weeklyLoader.item.contentXValue();
                        }
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            id: dynamicLoader
            property string pageName: "dynamic"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "dynamic" || root.pendingPage === "dynamic" || root.stackContains("dynamic") || root.isRetiring("dynamic")
            visible: currentPage === "dynamic" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.DynamicPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        if (dynamicLoader.item) {
                            root.dynamicPageY = dynamicLoader.item.contentYValue();
                        }
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                    onDynamicSelected: {
                        if (dynamicLoader.item) {
                            root.dynamicPageY = dynamicLoader.item.contentYValue();
                        }
                        Qt.callLater(function() {
                            root.navigateTo("dynamicDetail", { item: dynamicData || ({}) })
                        });
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            id: dynamicDetailLoader
            property string pageName: "dynamicDetail"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "dynamicDetail" || root.pendingPage === "dynamicDetail" || root.stackContains("dynamicDetail") || root.isRetiring("dynamicDetail")
            visible: currentPage === "dynamicDetail" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.DynamicDetailPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    dynamicData: root.dynamicDetailData
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return
                        root.navigateTo("detail", { bvid: bvid })
                    }
                    onUpRequested: {
                        if (mid > 0) root.navigateTo("up", { mid: mid, fromViewAid: 0 })
                    }
                    onCommentsRequested: {
                        if (context && String(context.oid || "").length > 0
                                && context.oid !== "0" && context.type > 0) {
                            root.navigateTo("comments", context)
                        } else {
                            controller.toastMessage("暂不支持查看该动态评论")
                        }
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            property string pageName: "downloads"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "downloads" || root.pendingPage === "downloads" || root.stackContains("downloads") || root.isRetiring("downloads")
            visible: currentPage === "downloads" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Rectangle {
                    color: Theme.bgPrimary
                    Components.TitleBar {
                        id: downloadsTitleBar
                        anchors.top: parent.top
                        title: "我的缓存"
                        onBackClicked: {
                            if (downloadsPageView.deleteWithFilesConfirmVisible) {
                                downloadsPageView.deleteWithFilesConfirmVisible = false
                                return
                            }
                            root.requestGoBack()
                        }
                        onHomeClicked: root.goHome()
                    }
                    Pages.DownloadsPage {
                        id: downloadsPageView
                        anchors.top: downloadsTitleBar.bottom
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left; anchors.right: parent.right
                        queue: root.rootController ? root.rootController.downloadQueue : null
                        onPlayRequested: root.playDownloadedMedia(mediaTask)
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            // 仅在用户页或从用户页进入详情时保持实例
            property string pageName: "user"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "user" || root.pendingPage === "user" || root.stackContains("user") || root.isRetiring("user")
            visible: currentPage === "user" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.UserPage {
                    onHomeRequested: root.goHome()
                    onLocalPlaybackRequested: root.playDownloadedMedia(mediaTask)
                    controller: root.rootController
                    rootRef: root
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                    onWatchLaterRequested: root.navigateTo("watchLater")
                }
            }
        }

        Loader {
            asynchronous: true
            property string pageName: "watchLater"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "watchLater" || root.pendingPage === "watchLater" || root.stackContains("watchLater") || root.isRetiring("watchLater")
            visible: currentPage === "watchLater" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.WatchLaterPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            property string pageName: "up"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "up" || root.pendingPage === "up" || root.stackContains("up") || root.isRetiring("up")
            visible: currentPage === "up" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.UpUserPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    upMid: root.upUserMid
                    upFromViewAid: root.upFromViewAid
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                    onDynamicSelected: {
                        Qt.callLater(function() {
                            root.navigateTo("dynamicDetail", { item: dynamicData || ({}) })
                        });
                    }
                }
            }
        }

        Loader {
            asynchronous: true
            id: seasonPageLoader
            property string pageName: "season"
            onStatusChanged: if (status === Loader.Ready && root.pendingPage === pageName) root.finishPageSwitch()
            active: currentPage === "season" || root.pendingPage === "season" || root.stackContains("season") || root.isRetiring("season")
            visible: currentPage === "season" && status === Loader.Ready
            enabled: visible
            anchors.fill: parent
            sourceComponent: Component {
                Pages.VideoSeasonPage {
                    onHomeRequested: root.goHome()
                    controller: root.rootController
                    rootRef: root
                    seasonMid: root.seasonMid
                    seasonId: root.seasonId
                    seasonTitle: root.seasonTitle
                    seasonCover: root.seasonCover
                    seasonTotal: root.seasonTotal
                    currentBvid: root.seasonCurrentBvid
                    initialContentX: root.seasonSavedContentX
                    onBackClicked: root.requestGoBack()
                    onVideoSelected: {
                        if (!bvid || bvid.length < 2) return;
                        Qt.callLater(function() {
                            root.navigateTo("detail", { bvid: bvid })
                        });
                    }
                }
            }
        }
    }

    // ── 全局错误遮罩 ──
    Components.ErrorOverlay {
        anchors.fill: parent
        errorMessage: controller.globalError
        retryText: controller.backendRestartRequired ? "刷新" : "重试"
        dismissText: controller.backendRestartRequired ? "取消" : "关闭"
        onRetryClicked: {
            if (controller.backendRestartRequired) {
                controller.up.refreshBackend();
                return;
            }
            controller.clearError();
            if (currentPage === "home") controller.feed.fetchPopular();
            else if (currentPage === "weekly") controller.feed.fetchWeeklySeriesList(true);
            else if (currentPage === "dynamic") controller.feed.fetchDynamic("all");
            else if (currentPage === "detail") controller.video.fetchVideoDetail(root.detailBvid);
            else if (currentPage === "season") controller.season.fetchSeasonVideos(
                root.seasonMid, root.seasonId, 1, 30,
                seasonPageLoader.item ? seasonPageLoader.item.seasonSortOldestFirst : false);
        }
        onDismissed: controller.clearError()
    }

    // ── Toast ──
    Components.Toast {
        id: globalToast
    }

    Timer {
        id: loginSuccessTimer
        interval: 3000  // 等待 3 秒，让用户信息完全加载并保存
        running: false
        onTriggered: {
            if (controller && controller.loggedIn && root.currentPage === "user") {
                console.log("[UserPage] Timer expired, going back to home");
                root.goBack();
            }
        }
    }

    Connections {
        target: controller
        function onToastMessage(message) { globalToast.show(message); }
        function onQrcodeLoginSuccess() {
            console.log("[UserPage] QR login success, waiting for user info...");
            globalToast.show("登录成功", 3000);
            // 延迟返回，等待 checkLoginStatus() 回调更新用户信息
            loginSuccessTimer.start();
        }
        function onQrcodeNeedRefresh() {
            globalToast.show("二维码已过期，请重新获取", 2500);
        }
        function onLoginStateChanged() {
            console.log("[UserPage] loginStateChanged:", controller.loggedIn, "userName:", controller.userName);
        }
    }

    Connections {
        target: controller && controller.video ? controller.video : null
        function onVideoLinkResolved(bvid) {
            if (!bvid || bvid.length < 2) return
            if (root.currentPage === "detail" && bvid === root.detailBvid) return
            if (root.currentPage === "comments" && bvid === root.detailBvid) {
                root.goBack()
                return
            }
            root.navigateTo("detail", { bvid: bvid })
        }
    }

    Component.onCompleted: {
        _metricsReady = true
        syncThemeMetrics()
        console.log("=== BiliPlugin Loaded ===", width, "x", height,
                    "scale=", Theme.s, "sv=", Theme.sv, "wide=", Theme.wide);
    }
}
