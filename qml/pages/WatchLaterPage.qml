import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: watchLaterPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary

    property var controller: null
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property var watchLaterModel: controller ? controller.history.watchLaterModel() : null
    property real watchLaterContentX: 0
    property bool restoreWatchLaterOnShow: false
    property bool watchLaterForceStart: false
    property bool watchLaterInitialLoadPending: true
    property bool watchLaterContentReady: false
    property bool watchLaterRevealPlayed: false
    property bool watchLaterModelAttached: false
    property bool watchLaterFetchDispatched: false
    property bool imagesUnlocked: false
    readonly property bool watchLaterImagesActive: visible && imagesUnlocked

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }

    // 长按删除
    property int pendingDeleteIndex: -1
    property string pendingDeleteTitle: ""
    property var pendingDeleteAid: 0
    property bool deleteConfirmVisible: false

    signal backClicked()
    signal homeRequested()
    signal videoSelected(string bvid)

    function resetPosition() {
        watchLaterList.contentX = 0
        Qt.callLater(function() {
            watchLaterList.contentX = 0
            Qt.callLater(function() { watchLaterList.contentX = 0 })
        })
    }

    function restorePosition() {
        if (watchLaterForceStart) {
            resetPosition()
            return
        }
        if (visible && restoreWatchLaterOnShow && watchLaterContentX > 0) {
            watchLaterList.contentX = watchLaterContentX
        } else {
            resetPosition()
        }
    }

    function finishInitialLoad() {
        if (!watchLaterInitialLoadPending) return
        watchLaterInitialLoadPending = false
        watchLaterContentReady = true
        if (!watchLaterRevealPlayed) watchLaterRevealPlayed = true
        Qt.callLater(function() { restorePosition() })
    }

    Components.TitleBar {
        id: titleBar
        title: "稍后再看"
        showBack: true
        anchors.top: parent.top
        onBackClicked: {
            if (watchLaterPage.deleteConfirmVisible) {
                watchLaterPage.deleteConfirmVisible = false
                return
            }
            watchLaterPage.backClicked()
        }
        onHomeClicked: watchLaterPage.homeRequested()
    }

    Connections {
        target: watchLaterModel
        function onLoadingChanged() {
            if (!target) return
            if (watchLaterPage.watchLaterInitialLoadPending) {
                if (target.loading) {
                    watchLaterPage.watchLaterForceStart = true
                    resetPosition()
                } else {
                    finishInitialLoad()
                }
            }
        }
        function onCountChanged() {
            if (watchLaterPage.watchLaterInitialLoadPending && watchLaterPage.watchLaterForceStart) {
                resetPosition()
            }
        }
    }

    Item {
        id: contentLayer
        anchors.top: titleBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        opacity: watchLaterContentReady ? 1 : 0
        enabled: watchLaterContentReady

        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuad } }

        Components.LoadMoreListView {
            id: watchLaterList
            anchors.fill: parent
            anchors.margins: Theme.spacingSmall
            model: watchLaterPage.watchLaterModelAttached ? watchLaterModel : null
            spacing: Theme.spacingMedium
            interactive: watchLaterContentReady
            onContentWidthChanged: {
                if (watchLaterInitialLoadPending && !watchLaterPage.restoreWatchLaterOnShow && watchLaterPage.watchLaterForceStart) contentX = 0
            }
            onCountChanged: {
                if (watchLaterInitialLoadPending && !watchLaterPage.restoreWatchLaterOnShow && watchLaterPage.watchLaterForceStart) {
                    contentX = 0
                    if (count > 0) {
                        Qt.callLater(function() {
                            contentX = 0
                            watchLaterPage.watchLaterForceStart = false
                        })
                    }
                }
            }

            onLoadMoreRequested: if (controller) controller.history.fetchMoreWatchLater()

            // MouseArea 作为卡片子项覆盖在最上层，保持 VideoCardCompact 仍是 delegate 根
            // （reuseItems 的 ListView.onPooled/onReused 只在 delegate 根上生效）
            delegate: Components.VideoCardCompact {
                height: watchLaterList.height
                videoTitle: model.title || ""
                coverUrl: model.pic || ""
                imageActive: watchLaterPage.watchLaterImagesActive
                preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
                upName: model.ownerName || ""
                viewCount: ""
                durationText: model.durationText || ""
                bvid: model.bvid || ""
                partCount: model.partCount || 1

                MouseArea {
                    anchors.fill: parent
                    pressAndHoldInterval: 550
                    onClicked: {
                        watchLaterPage.watchLaterContentX = watchLaterList.contentX
                        watchLaterPage.restoreWatchLaterOnShow = true
                        watchLaterPage.watchLaterForceStart = false
                        watchLaterPage.videoSelected(model.bvid || "")
                    }
                    onPressAndHold: {
                        watchLaterPage.pendingDeleteIndex = index
                        watchLaterPage.pendingDeleteTitle = model.title || ""
                        watchLaterPage.pendingDeleteAid = model.aid || 0
                        watchLaterPage.deleteConfirmVisible = true
                    }
                }
            }
        }

        Components.EmptyState {
            visible: watchLaterContentReady && watchLaterList.count === 0 && watchLaterModel && !watchLaterModel.loading
            icon: "clock-fading"
            title: "暂无稍后再看"
            detail: "在视频详情页添加，留到有空时再看"
            anchors.centerIn: parent
        }

        // 长按删除确认框
        Components.ConfirmDialog {
            id: deleteWatchLaterDialog
            objectName: "deleteWatchLaterDialog"
            z: 40
            open: watchLaterPage.deleteConfirmVisible
            danger: true
            icon: "trash-2"
            title: "从稍后再看移除？"
            detail: watchLaterPage.pendingDeleteTitle
            confirmText: "移除"
            cancelText: "取消"
            onClosed: watchLaterPage.deleteConfirmVisible = false
            onConfirmed: {
                watchLaterPage.deleteConfirmVisible = false
                if (controller && controller.history) {
                    controller.history.deleteWatchLaterItem(watchLaterPage.pendingDeleteIndex, Number(watchLaterPage.pendingDeleteAid))
                }
            }
        }
    }

    // 骨架置于 contentLayer 外部，避免 contentLayer opacity=0 时首帧黑屏
    Row {
        visible: !watchLaterContentReady
                 || (watchLaterList.count === 0 && (watchLaterInitialLoadPending || (watchLaterModel && watchLaterModel.loading)))
        anchors.top: titleBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.margins: Theme.spacingSmall
        anchors.leftMargin: Theme.spacingSmall + Theme.px(2)
        spacing: Theme.spacingMedium
        Repeater {
            model: Theme.horizontalSkeletonCount
            Components.VideoCardCompact {
                height: Math.max(Theme.py(80), watchLaterPage.height - titleBar.height - Theme.spacingSmall * 2)
                placeholder: true
            }
        }
    }

    Components.LoadingIndicator {
        anchors.centerIn: parent
        running: false
        onCancelRequested: {
            if (controller) controller.cancelAll();
        }
    }

    function dispatchInitialWatchLater() {
        if (!controller || watchLaterFetchDispatched || pageTransitionActive || !visible) return
        watchLaterFetchDispatched = true
        watchLaterModelAttached = true
        controller.history.fetchWatchLater(1, 20)
    }

    onPageTransitionActiveChanged: {
        syncImagesUnlocked()
        if (!pageTransitionActive && visible && !watchLaterFetchDispatched) {
            Qt.callLater(dispatchInitialWatchLater)
        }
    }

    Component.onCompleted: {
        syncImagesUnlocked()
        watchLaterInitialLoadPending = true
        watchLaterContentReady = false
        watchLaterRevealPlayed = false
        watchLaterForceStart = true
        restoreWatchLaterOnShow = false
        if (visible && !pageTransitionActive) Qt.callLater(dispatchInitialWatchLater)
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible) {
            if (!watchLaterFetchDispatched && !pageTransitionActive) Qt.callLater(dispatchInitialWatchLater)
            if (watchLaterContentReady) Qt.callLater(function() { restorePosition() })
        }
    }
}
