import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: seasonPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary

    property var controller: null
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property bool imagesUnlocked: false

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }
    property var seasonMid: 0
    property var seasonId: 0
    property real _activeSeasonMid: 0
    property real _activeSeasonId: 0
    property string seasonTitle: ""
    property string seasonCover: ""
    property int seasonTotal: 0
    property string currentBvid: ""
    property real initialContentX: 0
    property real savedContentX: 0
    property bool hasSavedContentX: false
    property bool pendingRestoreAfterReload: false
    property string loadedKey: ""
    property bool seasonLoadingMore: false
    property bool seasonSortOldestFirst: false
    property bool locatingLastWatched: false
    property int locatingLastWatchedFetches: 0
    property int locatedLastWatchedIndex: -1
    readonly property bool locateAvailable: currentBvid.length > 0
    property var seasonModel: controller ? controller.season.seasonVideoModel() : null
    readonly property string expectedKey: (Number(seasonMid) > 0 && Number(seasonId) > 0)
        ? (Number(seasonMid) + "#" + Number(seasonId) + "#" + (seasonSortOldestFirst ? "old" : "new"))
        : ""
    readonly property bool awaitingFreshData: expectedKey.length > 0 && loadedKey !== expectedKey
    readonly property bool sortBusy: awaitingFreshData || !!(seasonModel && seasonModel.loading)
    readonly property bool isBusy: awaitingFreshData || !!(seasonModel && seasonModel.loading) || !!(controller && controller.isLoading)

    signal backClicked()
    signal homeRequested()
    signal videoSelected(string bvid)

    function totalText() {
        var total = controller && controller.seasonVideoTotal > 0
            ? controller.seasonVideoTotal
            : seasonTotal
        return total > 0 ? "共 " + total + " 个视频" : ""
    }

    function refresh() {
        var midVal = Number(seasonMid)
        var sidVal = Number(seasonId)
        if (!controller || !midVal || !sidVal || midVal <= 0 || sidVal <= 0) return
        if (pageTransitionActive) return
        if (seasonModel && seasonModel.loading) return
        var key = midVal + "#" + sidVal + "#" + (seasonSortOldestFirst ? "old" : "new")
        if (loadedKey === key) return
        loadedKey = key
        controller.season.fetchSeasonVideos(midVal, sidVal, 1, 30, seasonSortOldestFirst)
    }

    onPageTransitionActiveChanged: {
        syncImagesUnlocked()
        if (!pageTransitionActive && visible) Qt.callLater(refresh)
    }

    function contentXValue() {
        return seasonVideoList ? seasonVideoList.contentX : 0
    }

    function captureScrollPosition() {
        if (!seasonVideoList) return
        savedContentX = seasonVideoList.contentX
        hasSavedContentX = true
    }

    function applySavedScrollPosition() {
        if (!hasSavedContentX || !seasonVideoList || seasonVideoList.count <= 0) return
        var minX = seasonVideoList.originX - seasonVideoList.leftMargin
        var maxX = Math.max(minX, seasonVideoList.originX + seasonVideoList.contentWidth + seasonVideoList.rightMargin - seasonVideoList.width)
        seasonVideoList.contentX = Math.max(minX, Math.min(savedContentX, maxX))
    }

    function restoreScrollPosition() {
        if (!hasSavedContentX) return
        applySavedScrollPosition()
        Qt.callLater(function() {
            if (!seasonPage.visible || !seasonPage.hasSavedContentX) return
            seasonPage.applySavedScrollPosition()
            Qt.callLater(function() {
                if (!seasonPage.visible || !seasonPage.hasSavedContentX) return
                seasonPage.applySavedScrollPosition()
            })
        })
    }

    function selectSort(oldestFirst) {
        if (sortBusy || seasonSortOldestFirst === oldestFirst) return
        seasonSortOldestFirst = oldestFirst
        loadedKey = ""
        seasonLoadingMore = false
        savedContentX = 0
        hasSavedContentX = false
        pendingRestoreAfterReload = false
        seasonVideoList.contentX = seasonVideoList.originX - seasonVideoList.leftMargin
        refresh()
    }

    function toggleSort() {
        selectSort(!seasonSortOldestFirst)
    }

    function resetLocateState() {
        locatingLastWatched = false
        locatingLastWatchedFetches = 0
        locatedLastWatchedIndex = -1
    }

    function positionLastWatchedIndex(idx) {
        if (idx < 0 || idx >= seasonVideoList.count) return
        seasonVideoList.forceLayout()
        seasonVideoList.positionViewAtIndex(idx, ListView.Center)
        locatedLastWatchedIndex = idx
        savedContentX = seasonVideoList.contentX
        hasSavedContentX = true
        pendingRestoreAfterReload = false
    }

    function tryScrollToLastWatched() {
        if (!locatingLastWatched || !controller || !controller.season) return
        if (!currentBvid || currentBvid.length === 0) {
            locatingLastWatched = false
            return
        }
        var modelObj = seasonPage.seasonModel
        if (!modelObj) return

        var idx = modelObj.indexOfBvid ? modelObj.indexOfBvid(currentBvid) : -1
        if (idx >= 0) {
            Qt.callLater(function() {
                seasonPage.positionLastWatchedIndex(idx)
            })
            locatingLastWatched = false
            return
        }

        if (modelObj.loading) return
        if (modelObj.hasMore && locatingLastWatchedFetches < 20) {
            locatingLastWatchedFetches += 1
            seasonLoadingMore = true
            controller.season.fetchMoreSeasonVideos()
        } else {
            locatingLastWatched = false
            if (controller) controller.toastMessage("未找到上次观看")
        }
    }

    function locateLastWatched() {
        if (!currentBvid || currentBvid.length === 0) {
            if (controller) controller.toastMessage("暂无上次观看记录")
            return
        }
        locatingLastWatched = true
        locatingLastWatchedFetches = 0
        Qt.callLater(tryScrollToLastWatched)
    }

    onSeasonMidChanged: {
        var midVal = Number(seasonMid || 0)
        if (midVal === _activeSeasonMid) return
        _activeSeasonMid = midVal
        loadedKey = ""
        savedContentX = initialContentX
        hasSavedContentX = initialContentX > 0
        pendingRestoreAfterReload = initialContentX > 0
        resetLocateState()
        Qt.callLater(refresh)
    }

    onSeasonIdChanged: {
        var sidVal = Number(seasonId || 0)
        if (sidVal === _activeSeasonId) return
        _activeSeasonId = sidVal
        loadedKey = ""
        savedContentX = initialContentX
        hasSavedContentX = initialContentX > 0
        pendingRestoreAfterReload = initialContentX > 0
        resetLocateState()
        Qt.callLater(refresh)
    }

    onCurrentBvidChanged: resetLocateState()

    onSeasonSortOldestFirstChanged: {
        loadedKey = ""
        savedContentX = 0
        hasSavedContentX = false
        pendingRestoreAfterReload = false
        resetLocateState()
        Qt.callLater(refresh)
    }

    Component.onCompleted: {
        _activeSeasonMid = Number(seasonMid || 0)
        _activeSeasonId = Number(seasonId || 0)
        syncImagesUnlocked()
        if (initialContentX > 0) {
            savedContentX = initialContentX
            hasSavedContentX = true
            pendingRestoreAfterReload = true
        }
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible) {
            refresh()
            if (!awaitingFreshData && hasSavedContentX) restoreScrollPosition()
        } else {
            captureScrollPosition()
        }
    }



    Components.TitleBar {
        id: titleBar
        title: seasonTitle.length > 0 ? seasonTitle : "合集"
        titleSuffix: seasonPage.totalText()
        showBack: true
        titleSideReserve: Theme.px(42)
        titleRightReserve: Theme.px(108)
        anchors.top: parent.top
        onBackClicked: seasonPage.backClicked()
        onHomeClicked: seasonPage.homeRequested()
    }

    Components.Action {
        id: sortTitleButton
        width: Theme.px(30); height: Math.max(Theme.py(24), titleBar.height - 2)
        anchors.verticalCenter: titleBar.verticalCenter
        anchors.right: parent.right; anchors.rightMargin: Theme.px(40)
        z: titleBar.z + 1
        icon: seasonPage.seasonSortOldestFirst ? "sort-ascending" : "sort-descending"
        iconSize: Theme.py(17)
        flat: true
        enabled: !seasonPage.sortBusy
        Accessible.name: seasonPage.seasonSortOldestFirst ? "切换为倒序" : "切换为正序"
        onClicked: seasonPage.toggleSort()
    }

    Components.Action {
        id: locateTitleButton
        width: Theme.px(30); height: Math.max(Theme.py(24), titleBar.height - 2)
        anchors.verticalCenter: titleBar.verticalCenter
        anchors.right: sortTitleButton.left
        z: titleBar.z + 1
        icon: "locate-fixed"; iconSize: Theme.py(17)
        flat: true
        busy: seasonPage.locatingLastWatched
        enabled: seasonPage.locateAvailable
        Accessible.name: "定位上次观看"
        onClicked: seasonPage.locateLastWatched()
    }



    Components.LoadMoreListView {
        id: seasonVideoList
        anchors.top: titleBar.bottom
        anchors.topMargin: Theme.py(4)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.py(8)
        spacing: Theme.spacingNormal
        leftMargin: Theme.spacingMedium
        rightMargin: Theme.spacingMedium
        model: seasonPage.awaitingFreshData ? null : seasonPage.seasonModel
        // 页面级 seasonLoadingMore 兼作"定位上次观看"连拉链路的守卫，需并入 loading
        loading: seasonPage.isBusy || seasonPage.seasonLoadingMore

        onLoadMoreRequested: {
            if (!controller) return
            seasonPage.seasonLoadingMore = true
            controller.season.fetchMoreSeasonVideos()
        }

        delegate: Item {
            width: Theme.cardWidth
            height: seasonVideoList.height
            property bool current: (model.bvid || "") === seasonPage.currentBvid
            property bool located: index === seasonPage.locatedLastWatchedIndex

            Components.VideoCardCompact {
                anchors.fill: parent
                videoTitle: model.title || ""
                coverUrl: model.pic || ""
                imageActive: seasonPage.visible && seasonPage.imagesUnlocked
                preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
                upName: model.ownerName || ""
                viewCount: model.views || ""
                durationText: model.durationText || ""
                bvid: model.bvid || ""
                isLastWatched: parent.located
                partCount: model.partCount || 1
                titleScale: 0.9
                subScale: 0.85
                onClicked: {
                    if (!bvid || bvid === seasonPage.currentBvid) return
                    seasonPage.captureScrollPosition()
                    seasonPage.videoSelected(bvid)
                }
            }

            Rectangle {
                anchors.fill: parent
                visible: parent.current
                radius: Theme.radiusMedium
                color: "transparent"
                border.color: Theme.primary
                border.width: 2
                z: 2
            }

            Rectangle {
                visible: parent.current
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: Theme.py(4)
                anchors.rightMargin: Theme.px(4)
                width: currentText.implicitWidth + Theme.px(10)
                height: Theme.py(16)
                radius: height / 2
                color: Theme.primary
                z: 3

                Text {
                    id: currentText
                    anchors.centerIn: parent
                    text: "当前"
                    color: Theme.textOnPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                }
            }
        }

        Row {
            visible: seasonVideoList.count === 0 && seasonPage.isBusy
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingMedium
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingNormal
            Repeater {
                model: Theme.horizontalSkeletonCount
                Components.VideoCardCompact {
                    height: seasonVideoList.height
                    placeholder: true
                    titleScale: 0.9
                    subScale: 0.85
                }
            }
        }
    }

    Connections {
        target: seasonPage.seasonModel
        function onLoadingChanged() {
            if (!target || !target.loading) seasonPage.seasonLoadingMore = false
            if (target && !target.loading) {
                if (seasonPage.pendingRestoreAfterReload && !seasonPage.locatingLastWatched && target.count > 0) {
                    seasonPage.pendingRestoreAfterReload = false
                    seasonPage.restoreScrollPosition()
                }
                Qt.callLater(seasonPage.refresh)
                Qt.callLater(seasonPage.tryScrollToLastWatched)
            }
        }
        function onCountChanged() {
            seasonPage.seasonLoadingMore = false
            if (seasonPage.pendingRestoreAfterReload && !seasonPage.locatingLastWatched && target && target.count > 0) {
                seasonPage.pendingRestoreAfterReload = false
                seasonPage.restoreScrollPosition()
            }
            seasonPage.tryScrollToLastWatched()
        }
    }

    Text {
        anchors.centerIn: seasonVideoList
        visible: seasonVideoList.count === 0 && controller && !seasonPage.isBusy
        text: "该合集暂无视频"
        color: Theme.textTertiary
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontBody
    }
}
