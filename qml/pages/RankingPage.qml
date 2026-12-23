// reuseItems 需要 QtQuick 2.15（Qt 5.15）
import QtQuick 2.15
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: rankingPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary

    property var controller: null
    property var rootRef: null
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false
    property bool initialRankingRequested: false
    property bool rankingModelAttached: false
    property bool imagesUnlocked: false

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }

    signal backClicked()
    signal homeRequested()
    signal videoSelected(string bvid)

    function contentXValue() {
        return rankList ? rankList.contentX : 0
    }

    function restoreContentX(x) {
        if (rankList) {
            Qt.callLater(function() { rankList.contentX = x; })
        }
    }

    function requestInitialRanking() {
        if (!controller || initialRankingRequested || pageTransitionActive || !visible) return
        initialRankingRequested = true
        controller.feed.fetchRanking(categoryBar.selectedRid)
        rankingModelAttached = true
    }

    onPageTransitionActiveChanged: {
        syncImagesUnlocked()
        if (!pageTransitionActive && visible && !initialRankingRequested) {
            Qt.callLater(requestInitialRanking)
        }
    }

    Components.TitleBar {
        id: titleBar
        title: "排行榜"
        showBack: true
        anchors.top: parent.top
        onBackClicked: rankingPage.backClicked()
        onHomeClicked: rankingPage.homeRequested()
    }

    // ── 分区标签 ──
    Rectangle {
        id: categoryBar
        width: parent.width
        height: Theme.py(28)
        anchors.top: titleBar.bottom
        color: "transparent"

        property int selectedRid: 0

        ListView {
            anchors.fill: parent
            anchors.leftMargin: Theme.spacingSmall
            anchors.rightMargin: Theme.spacingSmall
            orientation: ListView.Horizontal
            spacing: Theme.spacingSmall
            clip: true

            model: ListModel {
                ListElement { name: "全站"; rid: 0 }
                ListElement { name: "动画"; rid: 1 }
                ListElement { name: "音乐"; rid: 3 }
                ListElement { name: "游戏"; rid: 4 }
                ListElement { name: "娱乐"; rid: 5 }
                ListElement { name: "鬼畜"; rid: 119 }
                ListElement { name: "国创"; rid: 168 }
                ListElement { name: "科技"; rid: 188 }
                ListElement { name: "知识"; rid: 36 }
                ListElement { name: "生活"; rid: 160 }
                ListElement { name: "美食"; rid: 211 }
                ListElement { name: "运动"; rid: 234 }
                ListElement { name: "影视"; rid: 181 }
            }

            delegate: Rectangle {
                width: Math.max(Theme.px(42), catLabel.implicitWidth + Theme.px(16))
                height: Theme.py(22)
                radius: Theme.px(7)
                anchors.verticalCenter: parent.verticalCenter
                color: categoryBar.selectedRid === rid
                ? Theme.accentTint
                : (catArea.pressed ? Theme.bgCardHover : "transparent")

                Behavior on color { ColorAnimation { duration: Theme.animNormal } }

                Text {
                    id: catLabel
                    anchors.centerIn: parent
                    text: name
                    color: categoryBar.selectedRid === rid
                    ? Theme.primaryLight : Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontNormal
                    font.bold: categoryBar.selectedRid === rid
                }

                MouseArea {
                    id: catArea
                    anchors.fill: parent
                    anchors.margins: -Theme.px(2)
                    onClicked: {
                        categoryBar.selectedRid = rid;
                        initialRankingRequested = true;
                        if (controller) {
                            controller.feed.fetchRanking(rid);
                            rankingModelAttached = true;
                        }
                    }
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
        id: rankList
        anchors.top: categoryBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.spacingSmall
        anchors.rightMargin: Theme.spacingSmall
        anchors.topMargin: Theme.spacingSmall
        anchors.bottomMargin: Math.max(0, Theme.spacingSmall - Theme.py(3))
        model: controller && rankingPage.rankingModelAttached ? controller.feed.rankingModel() : null
        orientation: ListView.Horizontal
        spacing: Theme.spacingMedium
        clip: true
        reuseItems: true
        cacheBuffer: Theme.listCacheBuffer
        displayMarginBeginning: Theme.listDisplayMargin
        displayMarginEnd: Theme.listDisplayMargin

        delegate: Components.VideoCardCompact {
            height: rankList.height
            titleScale: 0.9
            titleBold: true
            subScale: 0.86
            // 减少标题与UP信息的空隙 3px（默认 infoSpacing=2）
            infoSpacing: -1
            subYOffset: -10
            videoTitle: model.title || ""
            coverUrl: model.pic || ""
            imageActive: rankingPage.visible && rankingPage.imagesUnlocked
            preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
            upName: model.ownerName || ""
            viewCount: model.views || ""
            durationText: model.durationText || ""
            bvid: model.bvid || ""
            partCount: model.partCount || 1
            onClicked: rankingPage.videoSelected(bvid)
        }

        Row {
            visible: rankList.count === 0 && (!initialRankingRequested || (controller && controller.isLoading))
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingMedium
            Repeater {
                model: Theme.horizontalSkeletonCount
                Components.VideoCardCompact {
                    height: rankList.height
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
            visible: initialRankingRequested && rankList.count === 0 && controller && !controller.isLoading
            anchors.centerIn: parent
            spacing: Theme.spacingSmall

            Components.Glyph {
                width: Theme.px(20)
                name: "trophy"
                ink: Theme.primaryLight
                anchors.horizontalCenter: parent.horizontalCenter
                opacity: 0.4
            }
            Text {
                text: "暂无数据"
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    Components.LoadingIndicator {
        anchors.centerIn: parent
        running: controller && controller.isLoading && rankList.count > 0
        onCancelRequested: {
            if (controller) controller.cancelAll();
        }
    }

    Component.onCompleted: {
        syncImagesUnlocked()
        if (visible && !pageTransitionActive) Qt.callLater(requestInitialRanking)
        if (rootRef && rootRef.restoreRankingPageOnShow) {
            restoreContentX(rootRef.rankingPageX)
            rootRef.restoreRankingPageOnShow = false
        }
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible) {
            if (!initialRankingRequested && !pageTransitionActive) Qt.callLater(requestInitialRanking)
            if (rootRef && rootRef.restoreRankingPageOnShow) {
                restoreContentX(rootRef.rankingPageX)
                rootRef.restoreRankingPageOnShow = false
            }
        }
    }
}
