// reuseItems 需要 QtQuick 2.15（Qt 5.15）
import QtQuick 2.15
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: homePage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary

    property var controller: null
    property var rootRef: null
    property int initialTabIndex: 0

    signal videoSelected(string bvid)
    signal searchRequested()
    signal loginRequested()
    signal rankingRequested()
    signal weeklyRequested()
    signal dynamicRequested()
    signal backButtonClicked()

    // ── 内容区状态 ──
    property int tabIndex: 0
    property bool moreMenuVisible: false
    property bool isLoading: controller ? controller.isLoading : false
    property int recommendDebounceMs: 3500
    property double lastRecommendRefreshMs: 0
    property bool initialPopularRequested: false
    property bool popularModelAttached: false
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property bool imagesUnlocked: true
    readonly property bool popularImagesActive: visible && imagesUnlocked && tabIndex === 0
    readonly property bool profileImagesActive: visible && imagesUnlocked && tabIndex === 3

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }

    onPageTransitionActiveChanged: syncImagesUnlocked()

    // 无缓存时首帧即显示 3 张轻量骨架卡片，避免冷启动前 400ms 露纯黑空屏
    readonly property bool skeletonVisible: popularList.count === 0 && (!initialPopularRequested || isLoading)
    property bool loadingPillVisible: false
    onIsLoadingChanged: {
        if (isLoading) {
            loadingPillDelayTimer.restart()
        } else {
            loadingPillDelayTimer.stop()
            loadingPillVisible = false
        }
    }

    function requestInitialPopular() {
        if (!controller || initialPopularRequested) return
        var model = controller.feed.popularModel()
        if (model && model.count > 0) {
            initialPopularRequested = true
            popularModelAttached = true
            return
        }
        initialPopularRequested = true
        controller.feed.fetchPopular()
        popularModelAttached = true
    }

    Timer {
        id: initialPopularTimer
        interval: 50
        repeat: false
        onTriggered: homePage.requestInitialPopular()
    }

    Timer {
        id: loadingPillDelayTimer
        interval: 350
        repeat: false
        onTriggered: if (homePage.isLoading) homePage.loadingPillVisible = true
    }

    function switchTab(index) {
        // index: 0=推荐, 1=排行, 2=搜索, 3=我的, 4=更多
        if (index === 4) {
            moreMenuVisible = !moreMenuVisible
            return
        }

        moreMenuVisible = false

        if (index === 1) {
            rankingRequested()
            return
        }

        if (index === 2) {
            searchRequested()
            return
        }

        // 已登录时，点击“我的”直接进入 UserPage
        if (index === 3) {
            loginRequested()
            return
        }

        // 只有在“推荐”页内再次点击时才刷新
        if (index === 0 && tabIndex === 0 && controller) {
            var nowMs = Date.now();
            if (nowMs - lastRecommendRefreshMs < recommendDebounceMs) {
                controller.toastMessage("操作过快，请稍后再试")
                return
            }
            lastRecommendRefreshMs = nowMs
            initialPopularTimer.stop()
            initialPopularRequested = true
            popularModelAttached = true
            controller.feed.fetchPopular(1, 10)
            controller.toastMessage("已刷新推荐")
            return
        }

        if (tabIndex === index) return
        tabIndex = index
        if (rootRef) rootRef.homeTabIndex = tabIndex

    }

    Connections {
        target: Theme
        function onWideChanged() {
            if (Theme.wide) homePage.moreMenuVisible = false
        }
    }

    Rectangle {
        id: tabBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Theme.py(32)
        color: Theme.bgSecondary
        z: 40

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.border
        }

        Components.Action {
            id: homeExitBtn
            x: Theme.px(4)
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.px(28)
            height: Math.max(Theme.py(24), parent.height - Theme.py(4))
            objectName: "homeExit"
            flat: true
            icon: "chevron-left"
            iconSize: Theme.py(18)
            onClicked: { homePage.moreMenuVisible = false; homePage.backButtonClicked() }
            Accessible.name: "退出插件"
        }
        Row {
            id: tabRow
            anchors.left: homeExitBtn.right
            anchors.leftMargin: Theme.px(6)
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(4)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            readonly property int tabCount: Theme.wide ? 6 : 4
            readonly property real tabWidth: Math.max(0, (width - spacing * (tabCount - 1)) / tabCount)
            readonly property int tabHeight: Math.max(Theme.py(24), tabBar.height - Theme.py(4))
            Components.Action {
                width: tabRow.tabWidth; height: tabRow.tabHeight
                label: "推荐"; icon: "home"; iconSize: Theme.py(14); flat: true
                selected: 0 === (homePage.moreMenuVisible ? 4 : homePage.tabIndex)
                onClicked: homePage.switchTab(0)
            }
            Components.Action {
                visible: Theme.wide
                width: visible ? tabRow.tabWidth : 0; height: tabRow.tabHeight
                label: "排行"; icon: "trophy"; iconSize: Theme.py(14); flat: true
                onClicked: homePage.switchTab(1)
            }
            Components.Action {
                visible: Theme.wide
                width: visible ? tabRow.tabWidth : 0; height: tabRow.tabHeight
                label: "每周必看"; icon: "flame"; iconSize: Theme.py(14); flat: true
                onClicked: { homePage.moreMenuVisible = false; homePage.weeklyRequested() }
            }
            Components.Action {
                visible: Theme.wide
                width: visible ? tabRow.tabWidth : 0; height: tabRow.tabHeight
                label: "动态"; icon: "activity"; iconSize: Theme.py(14); flat: true
                onClicked: { homePage.moreMenuVisible = false; homePage.dynamicRequested() }
            }
            Components.Action {
                width: tabRow.tabWidth; height: tabRow.tabHeight
                label: "搜索"; icon: "search"; iconSize: Theme.py(14); flat: true
                selected: 2 === (homePage.moreMenuVisible ? 4 : homePage.tabIndex)
                onClicked: homePage.switchTab(2)
            }
            Components.Action {
                width: tabRow.tabWidth; height: tabRow.tabHeight
                label: "我的"; icon: "user-round"; iconSize: Theme.py(14); flat: true
                selected: 3 === (homePage.moreMenuVisible ? 4 : homePage.tabIndex)
                onClicked: homePage.switchTab(3)
            }
            Components.Action {
                visible: !Theme.wide
                width: visible ? tabRow.tabWidth : 0; height: tabRow.tabHeight
                label: "更多"; icon: "more-horizontal"; iconSize: Theme.py(14); flat: true
                selected: 4 === (homePage.moreMenuVisible ? 4 : homePage.tabIndex)
                onClicked: homePage.switchTab(4)
            }
        }
    }

    Item {
        id: contentArea
        anchors.top: parent.top
        anchors.bottom: tabBar.top
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true

        Components.LoadMoreListView {
            id: popularList
            anchors.fill: parent
            anchors.leftMargin: Theme.spacingMedium; anchors.rightMargin: Theme.spacingMedium
            anchors.topMargin: Theme.py(5)
            anchors.bottomMargin: Theme.py(5)
            model: controller && homePage.popularModelAttached ? controller.feed.popularModel() : null
            spacing: Theme.spacingNormal
            loading: controller ? controller.isLoading : false

            delegate: Components.VideoCardCompact {
                height: popularList.height
                videoTitle: model.title || ""
                coverUrl: model.pic || ""
                imageActive: homePage.popularImagesActive
                preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
                upName: model.ownerName || ""
                viewCount: model.views || ""
                durationText: model.durationText || ""
                bvid: model.bvid || ""
                partCount: model.partCount || 1
                onClicked: homePage.videoSelected(bvid)
            }
            onLoadMoreRequested: if (controller) controller.feed.fetchMorePopular()

            Row {
                visible: homePage.skeletonVisible
                spacing: Theme.spacingNormal
                Repeater {
                    model: Theme.horizontalSkeletonCount
                    Components.VideoCardCompact { height: popularList.height; placeholder: true }
                }
            }
            Components.EmptyState {
                anchors.centerIn: parent
                visible: homePage.initialPopularRequested && popularList.count === 0 && !homePage.isLoading
                icon: "clapperboard"
                title: "还没有推荐视频"
                detail: "点一下推荐，重新加载"
            }
        }
        Components.LoadingIndicator {
            anchors.centerIn: parent
            running: homePage.visible && homePage.loadingPillVisible && popularList.count > 0
            onCancelRequested: if (controller) controller.cancelAll()
        }
    }

    MouseArea {
        anchors.fill: parent
        visible: homePage.moreMenuVisible
        z: 20
        onClicked: homePage.moreMenuVisible = false
    }
    Rectangle {
        id: moreMenu
        anchors.right: parent.right; anchors.rightMargin: Theme.px(4)
        anchors.bottom: tabBar.top; anchors.bottomMargin: Theme.py(4)
        width: Theme.px(116); height: Theme.py(104)
        radius: Theme.px(10)
        color: Theme.bgSecondary
        border.color: Theme.borderLight
        z: 30
        visible: opacity > 0
        enabled: homePage.moreMenuVisible
        opacity: homePage.moreMenuVisible ? 1 : 0
        scale: homePage.moreMenuVisible ? 1 : 0.94
        transformOrigin: Item.BottomRight
        transform: Translate {
            y: homePage.moreMenuVisible ? 0 : Theme.py(4)
            Behavior on y { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        }
        Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutQuad } }
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Column {
            anchors.fill: parent; anchors.margins: Theme.px(4)
            spacing: Theme.py(2)
            Components.Action {
                width: parent.width; height: Theme.py(30)
                flat: true; icon: "activity"; label: "关注动态"
                onClicked: { homePage.moreMenuVisible = false; homePage.dynamicRequested() }
            }
            Components.Action {
                width: parent.width; height: Theme.py(30)
                flat: true; icon: "flame"; label: "每周必看"
                onClicked: { homePage.moreMenuVisible = false; homePage.weeklyRequested() }
            }
            Components.Action {
                width: parent.width; height: Theme.py(30)
                flat: true; icon: "trophy"; label: "排行榜"
                onClicked: { homePage.moreMenuVisible = false; homePage.rankingRequested() }
            }
        }
    }

    // 首页首次加载由 main.qml 统一触发，避免返回时重复刷新
    function popularContentX() {
        return popularList ? popularList.contentX : 0
    }

    function restorePopularContentX(x) {
        if (!popularList) return
        var maxX = Math.max(0, popularList.contentWidth - popularList.width)
        var targetX = Math.max(0, Math.min(x, maxX))
        if (Math.abs(popularList.contentX - targetX) > 1) {
            popularList.contentX = targetX
        }
    }

    function tryRestoreHomePosition() {
        if (!rootRef) return
        if (rootRef.restoreHomePopularOnShow && tabIndex === 0) {
            restorePopularContentX(rootRef.homePopularX)
            Qt.callLater(function() {
                restorePopularContentX(rootRef.homePopularX)
                rootRef.restoreHomePopularOnShow = false
            })
        }
    }

    Component.onCompleted: {
        tabIndex = 0
        if (rootRef) rootRef.homeTabIndex = tabIndex
        syncImagesUnlocked()
        tryRestoreHomePosition()
        initialPopularTimer.restart()
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible) {
            tryRestoreHomePosition()
            if (!initialPopularRequested) initialPopularTimer.restart()
        }
    }
}
