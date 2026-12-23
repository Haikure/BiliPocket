// reuseItems 需要 QtQuick 2.15（Qt 5.15）
import QtQuick 2.15
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: weeklyPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary

    property var controller: null
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property bool initialWeeklyRequested: false
    property bool weeklyModelAttached: false
    property bool imagesUnlocked: false
    readonly property var feedMod: controller ? controller.feed : null
    readonly property var weeklyVideoModel: feedMod && weeklyModelAttached ? feedMod.weeklyModel() : null
    readonly property bool isBusy: !!(feedMod && feedMod.weeklySeriesLoading)
                                   || !!(weeklyVideoModel && weeklyVideoModel.loading)
                                   || !!(controller && controller.isLoading)

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }

    signal backClicked()
    signal homeRequested()
    signal videoSelected(string bvid)

    function contentXValue() {
        return weeklyList ? weeklyList.contentX : 0
    }

    function restoreContentX(x) {
        if (!weeklyList) return
        Qt.callLater(function() {
            var minX = weeklyList.originX - weeklyList.leftMargin
            var maxX = Math.max(minX, weeklyList.originX + weeklyList.contentWidth + weeklyList.rightMargin - weeklyList.width)
            weeklyList.contentX = Math.max(minX, Math.min(x, maxX))
        })
    }

    function requestInitialWeekly() {
        if (!controller || !controller.feed || initialWeeklyRequested || pageTransitionActive || !visible) return
        initialWeeklyRequested = true
        weeklyModelAttached = true
        controller.feed.fetchWeeklySeriesList(true)
    }

    onPageTransitionActiveChanged: {
        syncImagesUnlocked()
        if (!pageTransitionActive && visible && !initialWeeklyRequested) {
            Qt.callLater(requestInitialWeekly)
        }
    }

    Components.TitleBar {
        id: titleBar
        title: "每周必看"
        titleSuffix: feedMod && feedMod.currentWeeklyNumber > 0 ? ("第" + feedMod.currentWeeklyNumber + "期") : ""
        showBack: true
        anchors.top: parent.top
        onBackClicked: weeklyPage.backClicked()
        onHomeClicked: weeklyPage.homeRequested()
    }

    // ── 期数选择条 ──
    Rectangle {
        id: episodeBar
        width: parent.width
        height: Theme.py(28)
        anchors.top: titleBar.bottom
        color: "transparent"

        ListView {
            id: episodeList
            anchors.fill: parent
            anchors.leftMargin: Theme.spacingSmall
            anchors.rightMargin: Theme.spacingSmall
            orientation: ListView.Horizontal
            spacing: Theme.spacingSmall
            clip: true
            reuseItems: true
            model: feedMod ? feedMod.weeklySeriesList : []

            delegate: Rectangle {
                readonly property int epNumber: Number(modelData.number || 0)
                readonly property bool selected: !!(feedMod && feedMod.currentWeeklyNumber === epNumber)
                width: Math.min(Theme.wide ? Theme.px(210) : Theme.px(156), epLabel.implicitWidth + Theme.px(14))
                height: Theme.py(22)
                radius: Theme.px(7)
                anchors.verticalCenter: parent.verticalCenter
                color: selected
                       ? Theme.accentTint
                       : (epArea.pressed ? Theme.bgCardHover : "transparent")

                Behavior on color { ColorAnimation { duration: Theme.animNormal } }

                Text {
                    id: epLabel
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Theme.px(7)
                    anchors.rightMargin: Theme.px(7)
                    text: "第" + parent.epNumber + "期" + (modelData.subject ? " · " + modelData.subject : "")
                    color: parent.selected ? Theme.primaryLight : Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontNormal
                    font.bold: parent.selected
                    elide: Text.ElideRight
                }

                MouseArea {
                    id: epArea
                    anchors.fill: parent
                    anchors.margins: -Theme.px(2)
                    onClicked: {
                        if (!controller || !controller.feed || parent.epNumber <= 0) return
                        if (parent.selected) return
                        weeklyPage.initialWeeklyRequested = true
                        weeklyPage.weeklyModelAttached = true
                        weeklyList.contentX = weeklyList.originX - weeklyList.leftMargin
                        controller.feed.fetchWeeklyEpisode(parent.epNumber)
                    }
                }
            }
        }

        // 期数条加载占位
        Row {
            visible: episodeList.count === 0 && (!initialWeeklyRequested || (feedMod && feedMod.weeklySeriesLoading))
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingSmall
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingSmall
            Repeater {
                model: Theme.wide ? 6 : 3
                Rectangle {
                    width: Theme.px(84); height: Theme.py(18); radius: Theme.px(7)
                    color: Theme.bgSecondary
                }
            }
        }

        Rectangle {
            width: parent.width; height: 1
            anchors.bottom: parent.bottom
            color: Theme.divider
        }
    }

    ListView {
        id: weeklyList
        anchors.top: episodeBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacingSmall
        anchors.rightMargin: Theme.spacingSmall
        anchors.topMargin: Theme.spacingSmall
        anchors.bottomMargin: Math.max(0, Theme.spacingSmall - Theme.py(3))
        model: weeklyPage.weeklyVideoModel
        orientation: ListView.Horizontal
        spacing: Theme.spacingMedium
        clip: true
        reuseItems: true
        cacheBuffer: Theme.listCacheBuffer
        displayMarginBeginning: Theme.listDisplayMargin
        displayMarginEnd: Theme.listDisplayMargin

        delegate: Components.VideoCardCompact {
            height: weeklyList.height
            titleScale: 0.9
            titleBold: true
            subScale: 0.86
            infoSpacing: -1
            subYOffset: -10
            videoTitle: model.title || ""
            coverUrl: model.pic || ""
            imageActive: weeklyPage.visible && weeklyPage.imagesUnlocked
            preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
            upName: model.ownerName || ""
            viewCount: model.views || ""
            durationText: model.durationText || ""
            bvid: model.bvid || ""
            partCount: model.partCount || 1
            onClicked: weeklyPage.videoSelected(bvid)
        }

        Row {
            visible: weeklyList.count === 0 && (!initialWeeklyRequested || weeklyPage.isBusy)
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingMedium
            Repeater {
                model: Theme.horizontalSkeletonCount
                Components.VideoCardCompact {
                    height: weeklyList.height
                    placeholder: true
                    titleScale: 0.9
                    titleBold: true
                    subScale: 0.86
                    infoSpacing: -1
                    subYOffset: -10
                }
            }
        }

        Column {
            visible: initialWeeklyRequested && weeklyList.count === 0 && !weeklyPage.isBusy
            anchors.centerIn: parent
            spacing: Theme.spacingSmall

            Components.Glyph {
                width: Theme.px(20)
                name: "flame"
                ink: Theme.primaryLight
                anchors.horizontalCenter: parent.horizontalCenter
                opacity: 0.4
            }
            Text {
                text: weeklyPage.weeklyVideoModel && weeklyPage.weeklyVideoModel.errorMessage
                      ? weeklyPage.weeklyVideoModel.errorMessage : "暂无每周必看视频"
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    Components.LoadingIndicator {
        anchors.centerIn: parent
        running: weeklyPage.isBusy && weeklyList.count > 0
        onCancelRequested: {
            if (controller) controller.cancelAll()
        }
    }

    Component.onCompleted: {
        syncImagesUnlocked()
        if (visible && !pageTransitionActive) Qt.callLater(requestInitialWeekly)
        if (rootRef && rootRef.restoreWeeklyPageOnShow) {
            restoreContentX(rootRef.weeklyPageX)
            rootRef.restoreWeeklyPageOnShow = false
        }
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible) {
            if (!initialWeeklyRequested && !pageTransitionActive) Qt.callLater(requestInitialWeekly)
            if (rootRef && rootRef.restoreWeeklyPageOnShow) {
                restoreContentX(rootRef.weeklyPageX)
                rootRef.restoreWeeklyPageOnShow = false
            }
        }
    }
}
