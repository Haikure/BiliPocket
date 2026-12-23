import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: dynamicPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary
    clip: true

    property var controller: null
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property var dynamicModel: controller ? controller.feed.dynamicModel() : null
    property bool initialRequested: false
    property bool dynamicModelAttached: false
    property bool revealReady: false
    property bool imagesUnlocked: false
    readonly property bool imagesActive: visible && imagesUnlocked

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }

    signal backClicked()
    signal homeRequested()
    signal videoSelected(string bvid)
    signal dynamicSelected(var dynamicData)

    function contentYValue() {
        return dynamicList ? dynamicList.contentY : 0
    }

    function restoreContentY(y) {
        if (!dynamicList) return
        Qt.callLater(function() {
            dynamicList.contentY = Math.max(0, y)
            Qt.callLater(function() { dynamicList.contentY = Math.max(0, y) })
        })
    }

    function requestInitial(force) {
        if (!controller || (!force && (initialRequested || pageTransitionActive || !visible))) return
        initialRequested = true
        dynamicModelAttached = true
        revealReady = true
        controller.feed.fetchDynamic("all")
    }

    onPageTransitionActiveChanged: {
        syncImagesUnlocked()
        if (!pageTransitionActive && visible && !initialRequested) {
            Qt.callLater(function() { dynamicPage.requestInitial(false) })
        }
    }

    function dynamicDataFromModel(m) {
        return {
            idStr: m.idStr || "",
            type: m.type || "",
            authorName: m.authorName || "",
            authorFace: m.authorFace || "",
            authorMid: m.authorMid || 0,
            pubAction: m.pubAction || "",
            pubTime: m.pubTime || "",
            pubTs: m.pubTs || 0,
            text: m.text || "",
            majorTitle: m.majorTitle || "",
            majorCover: m.majorCover || "",
            majorBvid: m.majorBvid || "",
            majorAid: m.majorAid || 0,
            majorDurationText: m.majorDurationText || "",
            pictures: m.pictures || [],
            origSummary: m.origSummary || "",
            origTitle: m.origTitle || "",
            origCover: m.origCover || "",
            origBvid: m.origBvid || "",
            origAid: m.origAid || 0,
            repostCountText: m.repostCountText || "0",
            commentCountText: m.commentCountText || "0",
            likeCountText: m.likeCountText || "0",
            commentOid: m.commentOid || "",
            commentType: m.commentType || 0,
            isVideo: m.isVideo || false,
            isImage: m.isImage || false,
            isArticle: m.isArticle || false,
            isLive: m.isLive || false,
            isForward: m.isForward || false
        }
    }

    Components.TitleBar {
        id: titleBar
        title: "关注动态"
        titleRightReserve: Theme.px(76)
        onBackClicked: dynamicPage.backClicked()
        onHomeClicked: dynamicPage.homeRequested()
    }
    Components.Action {
        anchors.right: parent.right; anchors.rightMargin: Theme.px(40)
        anchors.verticalCenter: titleBar.verticalCenter
        width: Theme.px(28); height: Math.max(Theme.py(24), titleBar.height - 2); z: titleBar.z + 1
        icon: "refresh-cw"; iconSize: Theme.py(15); flat: true
        enabled: !(dynamicModel && dynamicModel.loading)
        Accessible.name: "刷新动态"
        onClicked: dynamicPage.requestInitial(true)
    }
    Components.LoadMoreListView {
        id: dynamicList
        anchors.top: titleBar.bottom
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Theme.readableW
        anchors.topMargin: Theme.py(4)
        anchors.bottomMargin: Theme.py(4)
        model: dynamicPage.dynamicModelAttached ? dynamicModel : null
        orientation: ListView.Vertical
        spacing: Theme.py(5)
        // 纵向流：cacheBuffer/displayMargin 需覆盖横向默认值
        cacheBuffer: Theme.py(360)
        displayMarginBeginning: Theme.py(120)
        displayMarginEnd: Theme.listDisplayMargin



        delegate: Components.DynamicFeedCard {
            width: dynamicList.width
            authorName: model.authorName || ""
            authorFace: model.authorFace || ""
            pubAction: model.pubAction || ""
            pubTime: model.pubTime || ""
            text: model.text || ""
            majorTitle: model.majorTitle || ""
            majorCover: model.majorCover || ""
            majorBvid: model.majorBvid || ""
            majorDurationText: model.majorDurationText || ""
            pictures: model.pictures || []
            origSummary: model.origSummary || ""
            origTitle: model.origTitle || ""
            origCover: model.origCover || ""
            repostCountText: model.repostCountText || "0"
            commentCountText: model.commentCountText || "0"
            likeCountText: model.likeCountText || "0"
            isVideo: model.isVideo || false
            isImage: model.isImage || false
            isArticle: model.isArticle || false
            isLive: model.isLive || false
            isForward: model.isForward || false
            imageActive: dynamicPage.imagesActive
            onClicked: {
                if (bvid && bvid.length > 0) {
                    dynamicPage.videoSelected(bvid)
                } else {
                    dynamicPage.dynamicSelected(dynamicPage.dynamicDataFromModel(model))
                }
            }
        }

        footer: Item {
            width: dynamicList.width
            height: (dynamicModel && dynamicModel.count > 0) ? Theme.py(22) : 2
            Text {
                anchors.centerIn: parent
                visible: dynamicModel && dynamicModel.count > 0
                text: dynamicModel && dynamicModel.loading ? "正在加载更多" : (dynamicModel && dynamicModel.hasMore ? "继续上滑加载" : "没有更多了")
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSmall
            }
        }

        onLoadMoreRequested: {
            if (controller && controller.feed) controller.feed.fetchMoreDynamic()
        }
    }





    Components.ListSkeleton {
        anchors.fill: dynamicList
        variant: "feed"
        count: 2
        visible: (!dynamicModel || dynamicModel.count === 0)
                 && (!initialRequested || (dynamicModel && dynamicModel.loading))
    }

    Column {
        visible: dynamicModel && dynamicModel.count === 0 && !dynamicModel.loading && initialRequested
        anchors.centerIn: dynamicList
        width: Math.min(dynamicList.width - Theme.px(16), Theme.px(288))
        spacing: Theme.py(7)
        Components.EmptyState {
            anchors.horizontalCenter: parent.horizontalCenter
            icon: "activity"
            title: dynamicModel && dynamicModel.errorMessage ? dynamicModel.errorMessage : "暂无关注动态"
            detail: "关注的 UP 主更新会出现在这里"
        }
        Components.Action {
            anchors.horizontalCenter: parent.horizontalCenter
            label: "重新加载"; icon: "refresh-cw"; textSize: Theme.fontNormal
            onClicked: dynamicPage.requestInitial(true)
        }
    }

    Components.LoadingIndicator {
        anchors.centerIn: parent
        running: false
        onCancelRequested: {
            if (controller) controller.cancelAll()
        }
    }

    Component.onCompleted: {
        syncImagesUnlocked()
        if (visible && !pageTransitionActive) Qt.callLater(function() { dynamicPage.requestInitial(false) })
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible) {
            if (!initialRequested && !pageTransitionActive) Qt.callLater(function() { dynamicPage.requestInitial(false) })
            if (rootRef && rootRef.restoreDynamicPageOnShow) {
                restoreContentY(rootRef.dynamicPageY)
                rootRef.restoreDynamicPageOnShow = false
            }
        }
    }
}
